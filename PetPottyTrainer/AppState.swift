import Foundation

@MainActor
final class AppState: ObservableObject {
    enum Phase {
        case loading
        case signedOut
        case onboarding
        case ready
    }

    @Published var phase: Phase = .loading
    @Published var isBusy = false
    @Published var isSyncing = false
    @Published var errorMessage: String?
    @Published var infoMessage: String?

    @Published var currentUser: UserProfile?
    @Published var pets: [PetProfile] = []
    @Published var selectedPet: PetProfile?
    @Published var dashboard: DashboardSnapshot?
    @Published var events: [PottyEventRecord] = []
    @Published var insightRangeDays = 14
    @Published var insights = InsightSnapshot(
        totals: DailyCounts(),
        averagePeeIntervalMinutes: nil,
        averagePooIntervalMinutes: nil,
        longestGapMinutes: nil,
        trendPoints: [],
        accidentTrend: []
    )
    @Published var reminderConfig: ReminderConfig?

    private let localStore: PetLocalStore
    private let authService: AuthServicing
    private let syncEngine: SupabaseSyncEngine
    private let notificationScheduler: NotificationScheduler

    private var authSession: AuthSession?

    init(
        localStore: PetLocalStore = .shared,
        authService: AuthServicing = SupabaseAuthService(),
        syncEngine: SupabaseSyncEngine = SupabaseSyncEngine(),
        notificationScheduler: NotificationScheduler = NotificationScheduler()
    ) {
        self.localStore = localStore
        self.authService = authService
        self.syncEngine = syncEngine
        self.notificationScheduler = notificationScheduler
    }

    func bootstrap() async {
        await notificationScheduler.requestAuthorizationIfNeeded()

        do {
            if let session = try await authService.restoreSession() {
                try await handleAuthenticatedSession(session)
                await syncNow()
            } else {
                phase = .signedOut
            }
        } catch {
            phase = .signedOut
            errorMessage = error.localizedDescription
        }
    }

    func appDidBecomeActive() async {
        guard phase == .ready || phase == .onboarding else { return }
        await refreshLocalData()
        await syncNow()
    }

    func signIn(email: String, password: String) async {
        await performAuth {
            let session = try await authService.signIn(email: email, password: password)
            try await handleAuthenticatedSession(session)
            await syncNow()
        }
    }

    func signUp(email: String, password: String, displayName: String) async {
        await performAuth {
            let session = try await authService.signUp(email: email, password: password, displayName: displayName)
            try await handleAuthenticatedSession(session)
        }
    }

    func signInWithApple(idToken: String, nonce: String?, fallbackDisplayName: String?) async {
        await performAuth {
            let session = try await authService.signInWithApple(idToken: idToken, nonce: nonce, displayName: fallbackDisplayName)
            try await handleAuthenticatedSession(session)
            await syncNow()
        }
    }

    func signOut() async {
        let token = authSession?.accessToken
        await authService.signOut(currentAccessToken: token)

        do {
            try await localStore.storeUser(nil)
        } catch {
            errorMessage = error.localizedDescription
        }

        authSession = nil
        currentUser = nil
        pets = []
        selectedPet = nil
        dashboard = nil
        events = []
        phase = .signedOut
    }

    func completeOnboarding(
        householdName: String,
        petName: String,
        birthDate: Date,
        sex: PetSex,
        breed: String,
        weightKg: Double?
    ) async {
        guard currentUser != nil else {
            errorMessage = "Please sign in first."
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            _ = try await localStore.createHouseholdWithPet(
                householdName: householdName,
                petName: petName,
                birthDate: birthDate,
                sex: sex,
                breed: breed,
                weightKg: weightKg
            )
            phase = .ready
            await refreshLocalData()
            await syncNow()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addPet(name: String, birthDate: Date, sex: PetSex, breed: String, weightKg: Double?) async {
        guard let selectedPet else {
            errorMessage = "Create your first pet profile first."
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            let _ = try await localStore.addPet(
                householdID: selectedPet.householdID,
                name: name,
                birthDate: birthDate,
                sex: sex,
                breed: breed,
                weightKg: weightKg
            )
            await refreshLocalData()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectPet(_ pet: PetProfile) async {
        do {
            try await localStore.setSelectedPet(pet.id)
            await refreshLocalData()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func logEvent(type: PottyEventType, source: PottyEventSource = .app, note: String = "") async {
        guard let selectedPet else {
            errorMessage = "Select a pet first."
            return
        }
        guard let user = currentUser else {
            errorMessage = "You need to be signed in."
            return
        }

        let input = PottyEventInput(
            petID: selectedPet.id,
            householdID: selectedPet.householdID,
            eventType: type,
            occurredAt: .now,
            source: source,
            note: note
        )

        do {
            _ = try await localStore.logEvent(input: input, userID: user.id)
            await refreshLocalData()
            await scheduleReminderForSelectedPet()
            await syncNow()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateEvent(_ event: PottyEventRecord, newType: PottyEventType, occurredAt: Date, note: String) async {
        do {
            _ = try await localStore.updateEvent(eventID: event.id, eventType: newType, occurredAt: occurredAt, note: note)
            await refreshLocalData()
            await syncNow()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteEvent(_ event: PottyEventRecord) async {
        do {
            _ = try await localStore.softDeleteEvent(eventID: event.id)
            await refreshLocalData()
            await syncNow()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateReminderConfig(_ update: (inout ReminderConfig) -> Void) async {
        guard let selectedPet else { return }

        do {
            var config = try await localStore.reminderConfig(for: selectedPet.id)
            update(&config)
            config.updatedAt = .now
            try await localStore.upsertReminderConfig(config)
            reminderConfig = config
            await scheduleReminderForSelectedPet()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func syncNow() async {
        guard let authSession else { return }

        isSyncing = true
        defer { isSyncing = false }

        await syncEngine.syncPendingEvents(authSession: authSession, store: localStore)
        await refreshLocalData()
    }

    func sendInvite(email: String, role: HouseholdRole) async {
        guard let session = authSession else {
            errorMessage = "Please sign in first."
            return
        }
        guard let selectedPet else {
            errorMessage = "Select a pet first."
            return
        }

        do {
            let message = try await syncEngine.createInvite(
                householdID: selectedPet.householdID,
                email: email,
                role: role,
                authSession: session
            )
            infoMessage = message
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func exportCSVFile() async -> URL? {
        guard let selectedPet else { return nil }

        do {
            let petEvents = try await localStore.events(for: selectedPet.id)
            let csv = CSVExporter.exportEvents(petEvents)
            let filename = "\(selectedPet.name.replacingOccurrences(of: " ", with: "_"))_events.csv"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try csv.data(using: .utf8)?.write(to: url)
            return url
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func clearError() {
        errorMessage = nil
    }

    private func performAuth(_ action: () async throws -> Void) async {
        isBusy = true
        defer { isBusy = false }

        do {
            try await action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleAuthenticatedSession(_ session: AuthSession) async throws {
        authSession = session

        let profile = UserProfile(
            id: session.userID,
            email: session.email,
            displayName: session.displayName,
            createdAt: .now
        )

        try await localStore.storeUser(profile)
        currentUser = profile

        await refreshLocalData()
        phase = pets.isEmpty ? .onboarding : .ready
    }

    private func refreshLocalData() async {
        do {
            let pets = try await localStore.pets(activeOnly: true)
            self.pets = pets

            if let selected = try await localStore.selectedPet() {
                selectedPet = selected
            } else {
                selectedPet = pets.first
                if let first = pets.first {
                    try await localStore.setSelectedPet(first.id)
                }
            }

            guard let selectedPet else {
                dashboard = nil
                events = []
                reminderConfig = nil
                phase = .onboarding
                return
            }

            events = try await localStore.events(for: selectedPet.id)
            dashboard = try await localStore.dashboardSnapshot(for: selectedPet.id)
            reminderConfig = try await localStore.reminderConfig(for: selectedPet.id)

            let query = InsightRangeQuery(
                petID: selectedPet.id,
                startDate: Calendar.pet.date(byAdding: .day, value: -max(1, insightRangeDays - 1), to: Date().startOfDay()) ?? Date().startOfDay(),
                endDate: .now,
                timezoneIdentifier: TimeZone.current.identifier
            )
            insights = InsightsEngine.snapshot(events: events, query: query)

            phase = .ready
            await scheduleReminderForSelectedPet()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func scheduleReminderForSelectedPet() async {
        guard let pet = selectedPet, let snapshot = dashboard, let config = reminderConfig else {
            return
        }
        await notificationScheduler.scheduleReminder(pet: pet, snapshot: snapshot, config: config)
    }
}
