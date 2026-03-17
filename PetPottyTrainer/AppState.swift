import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif
import UserNotifications

enum ReminderAlertScope: String, CaseIterable, Identifiable, Hashable, Sendable {
    case selectedPet
    case allPets

    var id: String { rawValue }

    var title: String {
        switch self {
        case .selectedPet:
            return "Selected Pet"
        case .allPets:
            return "All Pets"
        }
    }

    var detail: String {
        switch self {
        case .selectedPet:
            return "Only the currently selected pet can trigger alerts."
        case .allPets:
            return "Every active pet can trigger alerts using its own settings."
        }
    }
}

enum AppAppearancePreference: String, CaseIterable, Identifiable, Hashable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system:
            return "System"
        case .light:
            return "Light"
        case .dark:
            return "Dark"
        }
    }
}

struct DashboardPetCardData: Identifiable, Equatable {
    let pet: PetProfile
    let events: [CareEventRecord]
    let coveragePeriods: [CareCoveragePeriod]
    let statusConfigsByMetric: [CareMetricKey: CareStatusConfig]

    var id: UUID { pet.id }

    func statusConfig(for metric: CareMetricKey) -> CareStatusConfig {
        statusConfigsByMetric[metric] ?? CareStatusConfig(petID: pet.id, metricKey: metric)
    }
}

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
    @Published var households: [Household] = []
    @Published var householdMembers: [HouseholdMember] = []
    @Published var invitations: [Invitation] = []
    @Published var pets: [PetProfile] = []
    @Published var archivedPets: [PetProfile] = []
    @Published var selectedPet: PetProfile?
    @Published var dashboard: DashboardSnapshot?
    @Published var dashboardPetCards: [DashboardPetCardData] = []
    @Published var dashboardPetOrder: [UUID] = []
    @Published var dashboardHiddenPetIDs: Set<UUID> = []
    @Published var events: [CareEventRecord] = []
    @Published var insightRangeDays = 14
    @Published var insights = InsightSnapshot(
        totals: DailyCounts(),
        averagePeeIntervalMinutes: nil,
        averagePooIntervalMinutes: nil,
        averageLitterCleanIntervalMinutes: nil,
        medianPeeIntervalMinutes: nil,
        medianPooIntervalMinutes: nil,
        medianLitterCleanIntervalMinutes: nil,
        averagePeesPerDay: nil,
        averagePoosPerDay: nil,
        averageLitterCleansPerDay: nil,
        longestGapMinutes: nil,
        accidentLikelyDaypart: nil,
        weeklyAccidentStats: [],
        trendPoints: [],
        dailyPeeTrend: [],
        dailyPooTrend: [],
        dailyLitterCleanTrend: [],
        accidentTrend: [],
        coverageMinutes: 0,
        equivalentTrackedDays: 0,
        coverageCategoryBreakdown: [],
        coverageTrend: [],
        bestAccidentTier: nil,
        mostTimeSpentAccidentTier: nil,
        accidentTierHistory: [],
        accidentTierTrend: [],
        accidentTierAverageScore: nil,
        previousAccidentTierAverageScore: nil,
        accidentTierScoreDelta: nil
    )
    @Published var appAppearancePreference: AppAppearancePreference = .system
    @Published var reminderAlertScope: ReminderAlertScope = .selectedPet
    @Published var reminderConfig: ReminderConfig?
    @Published var widgetDefaultPetID: UUID?
    @Published var householdInviteShareURL: URL?

    private let localStore: PetLocalStore
    private let authService: AuthServicing
    private let syncEngine: SupabaseSyncEngine
    private let notificationScheduler: NotificationScheduler
    private let defaults: UserDefaults
    private let sharedDefaults: UserDefaults
    private let petProfileImageStore: PetProfileImageStore

    private var authSession: AuthSession?
    private let realtimeService: HouseholdRealtimeService
    private var allDashboardPetCards: [DashboardPetCardData] = []
    private var reminderConfigsByPetID: [UUID: ReminderConfig] = [:]
    private var careStatusConfigsByPetID: [UUID: [CareMetricKey: CareStatusConfig]] = [:]
    private var dashboardSnapshotsByPetID: [UUID: DashboardSnapshot] = [:]
    private var knownUsersByID: [UUID: UserProfile] = [:]
    private var lastRealtimeSyncAt: Date?

    init(
        localStore: PetLocalStore = .shared,
        authService: AuthServicing = SupabaseAuthService(),
        syncEngine: SupabaseSyncEngine = SupabaseSyncEngine(),
        notificationScheduler: NotificationScheduler = NotificationScheduler(),
        realtimeService: HouseholdRealtimeService = HouseholdRealtimeService(),
        defaults: UserDefaults = .standard
    ) {
        self.localStore = localStore
        self.authService = authService
        self.syncEngine = syncEngine
        self.notificationScheduler = notificationScheduler
        self.realtimeService = realtimeService
        self.defaults = defaults
        self.sharedDefaults = AppConstants.sharedDefaults
        self.petProfileImageStore = PetProfileImageStore()
        self.appAppearancePreference = Self.persistedAppearancePreference(from: defaults)
    }

    func bootstrap() async {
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
        await acceptPendingInviteIfNeeded()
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
            await syncNow()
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
        let inviteUserID = currentUser?.id
        await realtimeService.stop()
        let token = authSession?.accessToken
        await authService.signOut(currentAccessToken: token)
        let activePetIDs = pets.map(\.id)
        if !activePetIDs.isEmpty {
            await notificationScheduler.clearPendingNotifications(for: activePetIDs)
        }

        do {
            try await localStore.storeUser(nil)
            try? await petProfileImageStore.clearAll()
        } catch {
            errorMessage = error.localizedDescription
        }

        authSession = nil
        currentUser = nil
        households = []
        householdMembers = []
        invitations = []
        pets = []
        selectedPet = nil
        dashboard = nil
        dashboardPetCards = []
        dashboardPetOrder = []
        dashboardHiddenPetIDs = []
        events = []
        phase = .signedOut
        allDashboardPetCards = []
        reminderConfigsByPetID = [:]
        careStatusConfigsByPetID = [:]
        dashboardSnapshotsByPetID = [:]
        reminderAlertScope = .selectedPet
        widgetDefaultPetID = nil
        householdInviteShareURL = nil
        knownUsersByID = [:]
        defaults.removeObject(forKey: pendingInviteTokenKey(userID: inviteUserID))
        defaults.removeObject(forKey: pendingInviteTokenKey(userID: nil))
    }

    func completeOnboarding(
        householdName: String,
        petName: String,
        birthDate: Date,
        sex: PetSex,
        species: PetSpecies,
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
            var remoteHouseholdID: UUID?
            var remotePetID: UUID?

            if let authSession = await resolveAuthSessionIfAvailable(),
               let remoteIDs = try await syncEngine.createHouseholdWithPetRemote(
                   householdName: householdName,
                   petName: petName,
                   birthDate: birthDate,
                   sex: sex,
                   species: species,
                   breed: breed,
                   weightKg: weightKg,
                   authSession: authSession
               ) {
                remoteHouseholdID = remoteIDs.householdID
                remotePetID = remoteIDs.petID
            }

            _ = try await localStore.createHouseholdWithPet(
                householdName: householdName,
                petName: petName,
                birthDate: birthDate,
                sex: sex,
                species: species,
                breed: breed,
                weightKg: weightKg,
                householdID: remoteHouseholdID,
                petID: remotePetID
            )
            let createdPetID: UUID?
            if let remotePetID {
                createdPetID = remotePetID
            } else {
                createdPetID = try await localStore.selectedPetID()
            }
            if let authSession = await resolveAuthSessionIfAvailable(),
               let createdPetID {
                for metric in PetCareRegistry.capabilities(for: species).statusMetrics {
                    try? await syncEngine.upsertCareStatusConfigRemote(
                        CareStatusConfig(petID: createdPetID, metricKey: metric),
                        authSession: authSession
                    )
                }
            }
            phase = .ready
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func joinHousehold(inviteInput: String) async {
        guard currentUser != nil else {
            errorMessage = "Please sign in first."
            return
        }

        guard let token = Self.inviteToken(fromInviteInput: inviteInput) else {
            errorMessage = "Enter a valid invite link or code."
            return
        }

        guard let session = await resolveAuthSessionIfAvailable() else {
            errorMessage = "Please sign in first."
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            let result = try await acceptInvite(token: token, authSession: session)
            infoMessage = result.message
        } catch let syncError as SyncError where syncError.isUnauthorized {
            await signOut()
            errorMessage = "Session expired. Please sign in again."
        } catch {
            if Self.isAlreadyAcceptedInviteError(error) {
                do {
                    try await refreshSharedHouseholds(authSession: session, requireHousehold: true)
                    infoMessage = "Household connected."
                    return
                } catch {
                    errorMessage = "This invite was already accepted, but the shared household could not be loaded yet. Please try refreshing again."
                    return
                }
            }
            errorMessage = error.localizedDescription
        }
    }

    func refreshSharedHouseholds() async {
        guard let session = await resolveAuthSessionIfAvailable() else {
            errorMessage = "Please sign in first."
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            try await refreshSharedHouseholds(authSession: session, requireHousehold: false)
            if households.isEmpty {
                infoMessage = "No shared households found yet."
            } else {
                infoMessage = "Shared households refreshed."
            }
        } catch let syncError as SyncError where syncError.isUnauthorized {
            await signOut()
            errorMessage = "Session expired. Please sign in again."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addPet(name: String, birthDate: Date, sex: PetSex, species: PetSpecies, breed: String, weightKg: Double?) async {
        guard let selectedPet else {
            errorMessage = "Create your first pet profile first."
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            var remotePetID: UUID?
            if let authSession = await resolveAuthSessionIfAvailable(),
               let createdPetID = try await syncEngine.createPetRemote(
                   householdID: selectedPet.householdID,
                   name: name,
                   birthDate: birthDate,
                   sex: sex,
                   species: species,
                   breed: breed,
                   weightKg: weightKg,
                   authSession: authSession
               ) {
                remotePetID = createdPetID
                if species == .dog {
                    try await syncEngine.upsertReminderConfigRemote(ReminderConfig(petID: createdPetID), authSession: authSession)
                }
                for metric in PetCareRegistry.capabilities(for: species).statusMetrics {
                    try? await syncEngine.upsertCareStatusConfigRemote(
                        CareStatusConfig(petID: createdPetID, metricKey: metric),
                        authSession: authSession
                    )
                }
            }

            let _ = try await localStore.addPet(
                householdID: selectedPet.householdID,
                name: name,
                birthDate: birthDate,
                sex: sex,
                species: species,
                breed: breed,
                weightKg: weightKg,
                petID: remotePetID
            )
            await refreshLocalData()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectPet(_ pet: PetProfile) async {
        do {
            try await localStore.setSelectedPet(pet.id)
            await refreshLocalData()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func logEvent(type: PottyEventType, source: PottyEventSource = .app, note: String = "") async {
        guard let selectedPet else {
            errorMessage = "Select a pet first."
            return
        }
        await logEvent(type: type, for: selectedPet.id, occurredAt: .now, source: source, note: note)
    }

    func logEvent(type: PottyEventType, for petID: UUID, source: PottyEventSource = .app, note: String = "") async {
        await logEvent(type: type, for: petID, occurredAt: .now, source: source, note: note)
    }

    func logEvent(
        type: PottyEventType,
        for petID: UUID,
        occurredAt: Date,
        source: PottyEventSource = .app,
        note: String = ""
    ) async {
        guard let pet = pets.first(where: { $0.id == petID }) else {
            errorMessage = "Pet not found."
            return
        }
        guard pet.careCapabilities.quickLogTypes.contains(type) else {
            errorMessage = "\(pet.name) does not support that log type."
            return
        }
        guard let user = currentUser else {
            errorMessage = "You need to be signed in."
            return
        }

        let input = PottyEventInput(
            petID: pet.id,
            householdID: pet.householdID,
            eventType: type,
            occurredAt: occurredAt,
            source: source,
            note: note
        )

        do {
            _ = try await localStore.logEvent(input: input, userID: user.id)
            if type == .accident {
                resetAccidentMilestoneAnnouncement(for: pet.id)
            }
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updatePetDetails(
        petID: UUID,
        name: String,
        birthDate: Date,
        sex: PetSex,
        species: PetSpecies,
        showsAccidentTimeline: Bool,
        breed: String,
        weightKg: Double?,
        profileImageChange: PetProfileImageChange = .unchanged
    ) async {
        guard let existing = pets.first(where: { $0.id == petID }) else {
            errorMessage = "Pet not found."
            return
        }

        do {
            var resolvedSession: AuthSession?
            var uploadedProfileImageData: Data?
            var photoUploadErrorMessage: String?
            var updated = existing
            updated.name = name
            updated.birthDate = birthDate
            updated.sex = sex
            updated.species = species
            updated.showsAccidentTimeline = species == .dog ? showsAccidentTimeline : false
            updated.breed = breed
            updated.weightKg = weightKg

            switch profileImageChange {
            case .unchanged:
                break
            case .remove:
                guard let session = await resolveAuthSessionIfAvailable() else {
                    errorMessage = "Sign in to remove a pet photo."
                    return
                }
                resolvedSession = session
                updated.profileImagePath = nil
            case let .replace(data):
                guard let session = await resolveAuthSessionIfAvailable() else {
                    errorMessage = "Sign in to upload a pet photo."
                    return
                }
                resolvedSession = session
                do {
                    let uploadedPath = try await syncEngine.uploadPetProfileImage(data, petID: petID, authSession: session)
                    updated.profileImagePath = uploadedPath
                    uploadedProfileImageData = data
                } catch {
                    updated.profileImagePath = existing.profileImagePath
                    photoUploadErrorMessage = Self.petPhotoUploadFailureMessage(from: error)
                }
            }

            try await localStore.updatePet(updated)
            if let uploadedProfileImageData, let newPath = updated.profileImagePath {
                try? await petProfileImageStore.store(uploadedProfileImageData, for: newPath)
            }
            if existing.profileImagePath != updated.profileImagePath {
                try? await petProfileImageStore.removeCachedData(for: existing.profileImagePath)
            }

            let authSession = if let resolvedSession {
                resolvedSession
            } else {
                await resolveAuthSessionIfAvailable()
            }

            if let authSession {
                let didSyncRemotePet: Bool
                do {
                    try await syncEngine.upsertPetRemote(updated, authSession: authSession)
                    didSyncRemotePet = true
                } catch {
                    didSyncRemotePet = false
                }

                if didSyncRemotePet,
                   let previousImagePath = existing.profileImagePath,
                   previousImagePath != updated.profileImagePath {
                    try? await syncEngine.deletePetProfileImage(path: previousImagePath, authSession: authSession)
                }
            }
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
            if let photoUploadErrorMessage {
                errorMessage = photoUploadErrorMessage
            } else {
                infoMessage = "Pet details saved."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func archivePet(_ petID: UUID) async {
        do {
            guard var pet = try await petRecord(for: petID) else {
                errorMessage = "Pet not found."
                return
            }

            pet.isActive = false
            pet.updatedAt = .now

            if let authSession = await resolveAuthSessionIfAvailable() {
                try await syncEngine.updatePetRemote(pet, authSession: authSession)
            }

            try await localStore.archivePet(petID)
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
            infoMessage = "\(pet.name) was archived."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restorePet(_ petID: UUID) async {
        do {
            guard var pet = try await petRecord(for: petID) else {
                errorMessage = "Pet not found."
                return
            }

            pet.isActive = true
            pet.updatedAt = .now

            if let authSession = await resolveAuthSessionIfAvailable() {
                try await syncEngine.updatePetRemote(pet, authSession: authSession)
            }

            try await localStore.restorePet(petID)
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
            infoMessage = "\(pet.name) was restored."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func permanentlyDeletePet(_ petID: UUID) async {
        do {
            guard let pet = try await petRecord(for: petID) else {
                errorMessage = "Pet not found."
                return
            }

            if let authSession = await resolveAuthSessionIfAvailable() {
                try await syncEngine.deletePetRemote(petID, authSession: authSession)
                if let profileImagePath = pet.profileImagePath {
                    try? await syncEngine.deletePetProfileImage(path: profileImagePath, authSession: authSession)
                }
            }

            try await localStore.deletePet(petID)
            try? await petProfileImageStore.removeCachedData(for: pet.profileImagePath)
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
            infoMessage = "\(pet.name) was deleted permanently."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateEvent(_ event: PottyEventRecord, newType: PottyEventType, occurredAt: Date, note: String) async {
        do {
            _ = try await localStore.updateEvent(eventID: event.id, eventType: newType, occurredAt: occurredAt, note: note)
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func logCoverage(
        category: CareCoverageCategory,
        for petID: UUID,
        startedAt: Date,
        endedAt: Date?,
        note: String
    ) async {
        guard let pet = pets.first(where: { $0.id == petID }) else {
            errorMessage = "Pet not found."
            return
        }
        guard pet.careCapabilities.supportsCoverageTracking else {
            errorMessage = "\(pet.name) does not support away-time tracking."
            return
        }
        guard let user = currentUser else {
            errorMessage = "You need to be signed in."
            return
        }

        let input = CareCoverageInput(
            petID: pet.id,
            householdID: pet.householdID,
            category: category,
            startedAt: startedAt,
            endedAt: endedAt,
            note: note
        )

        do {
            _ = try await localStore.logCareCoverage(input: input, userID: user.id)
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateCoverage(
        _ coverage: CareCoveragePeriod,
        category: CareCoverageCategory,
        startedAt: Date,
        endedAt: Date?,
        note: String
    ) async {
        do {
            _ = try await localStore.updateCareCoverage(
                periodID: coverage.id,
                category: category,
                startedAt: startedAt,
                endedAt: endedAt,
                note: note
            )
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func endActiveCoverage(for petID: UUID, endedAt: Date = .now) async {
        do {
            _ = try await localStore.endActiveCareCoverage(for: petID, endedAt: endedAt)
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteCoverage(_ coverage: CareCoveragePeriod) async {
        do {
            _ = try await localStore.softDeleteCareCoverage(periodID: coverage.id)
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteEvent(_ event: PottyEventRecord) async {
        do {
            _ = try await localStore.softDeleteEvent(eventID: event.id)
            await refreshLocalData()
            await syncNow()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reminderConfig(for petID: UUID) -> ReminderConfig {
        reminderConfigsByPetID[petID] ?? ReminderConfig(petID: petID)
    }

    func careStatusConfig(for petID: UUID, metric: CareMetricKey) -> CareStatusConfig {
        careStatusConfigsByPetID[petID]?[metric] ?? CareStatusConfig(petID: petID, metricKey: metric)
    }

    func pet(for petID: UUID?) -> PetProfile? {
        guard let petID else { return selectedPet ?? pets.first }
        return pets.first(where: { $0.id == petID }) ?? selectedPet ?? pets.first
    }

    func events(for petID: UUID?) -> [CareEventRecord] {
        guard let pet = self.pet(for: petID) else { return [] }
        return allDashboardPetCards.first(where: { $0.pet.id == pet.id })?.events ?? []
    }

    func coveragePeriods(for petID: UUID?) -> [CareCoveragePeriod] {
        guard let pet = self.pet(for: petID) else { return [] }
        return allDashboardPetCards.first(where: { $0.pet.id == pet.id })?.coveragePeriods ?? []
    }

    func insights(for petID: UUID?, rangeDays: Int) -> InsightSnapshot {
        guard let pet = self.pet(for: petID) else {
            return InsightSnapshot(
                totals: DailyCounts(),
                averagePeeIntervalMinutes: nil,
                averagePooIntervalMinutes: nil,
                averageLitterCleanIntervalMinutes: nil,
                medianPeeIntervalMinutes: nil,
                medianPooIntervalMinutes: nil,
                medianLitterCleanIntervalMinutes: nil,
                averagePeesPerDay: nil,
                averagePoosPerDay: nil,
                averageLitterCleansPerDay: nil,
                longestGapMinutes: nil,
                accidentLikelyDaypart: nil,
                weeklyAccidentStats: [],
                trendPoints: [],
                dailyPeeTrend: [],
                dailyPooTrend: [],
                dailyLitterCleanTrend: [],
                accidentTrend: [],
                coverageMinutes: 0,
                equivalentTrackedDays: 0,
                coverageCategoryBreakdown: [],
                coverageTrend: [],
                bestAccidentTier: nil,
                mostTimeSpentAccidentTier: nil,
                accidentTierHistory: [],
                accidentTierTrend: [],
                accidentTierAverageScore: nil,
                previousAccidentTierAverageScore: nil,
                accidentTierScoreDelta: nil
            )
        }

        let query = InsightRangeQuery(
            petID: pet.id,
            startDate: Calendar.pet.date(byAdding: .day, value: -max(1, rangeDays - 1), to: Date().startOfDay()) ?? Date().startOfDay(),
            endDate: .now,
            timezoneIdentifier: TimeZone.current.identifier
        )

        return InsightsEngine.snapshot(
            events: events(for: pet.id),
            coveragePeriods: coveragePeriods(for: pet.id),
            query: query
        )
    }

    func updateReminderConfig(_ update: (inout ReminderConfig) -> Void) async {
        guard let selectedPet else { return }
        await updateReminderConfig(for: selectedPet.id, update)
    }

    func updateReminderConfig(for petID: UUID, _ update: (inout ReminderConfig) -> Void) async {
        do {
            let previous = try await localStore.reminderConfig(for: petID)
            var config = try await localStore.reminderConfig(for: petID)
            update(&config)
            config.updatedAt = .now
            try await localStore.upsertReminderConfig(config)
            reminderConfigsByPetID[petID] = config
            if selectedPet?.id == petID {
                reminderConfig = config
            }
            if let authSession = await resolveAuthSessionIfAvailable() {
                try? await syncEngine.upsertReminderConfigRemote(config, authSession: authSession)
            }
            if config.enabled && !previous.enabled {
                _ = await notificationScheduler.requestAuthorizationIfNeeded()
            }
            await refreshLocalData()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateCareStatusConfig(for petID: UUID, metric: CareMetricKey, _ update: (inout CareStatusConfig) -> Void) async {
        do {
            var config = try await localStore.careStatusConfig(for: petID, metric: metric)
            update(&config)
            config.updatedAt = .now
            try await localStore.upsertCareStatusConfig(config)
            var configs = careStatusConfigsByPetID[petID] ?? [:]
            configs[metric] = config
            careStatusConfigsByPetID[petID] = configs
            if let authSession = await resolveAuthSessionIfAvailable() {
                try? await syncEngine.upsertCareStatusConfigRemote(config, authSession: authSession)
            }
            await refreshLocalData()
            reloadWidgets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setReminderAlertScope(_ scope: ReminderAlertScope) async {
        guard scope != reminderAlertScope else { return }
        reminderAlertScope = scope
        persistReminderAlertScope()
        await rescheduleRemindersForCurrentScope()
    }

    @discardableResult
    func requestNotificationAuthorizationIfNeeded() async -> UNAuthorizationStatus {
        await notificationScheduler.requestAuthorizationIfNeeded()
    }

    @discardableResult
    func notificationAuthorizationStatus() async -> UNAuthorizationStatus {
        await notificationScheduler.authorizationStatus()
    }

    @discardableResult
    func sendTestNotification() async -> Bool {
        let status = await notificationScheduler.authorizationStatus()
        let finalStatus: UNAuthorizationStatus
        if status == .notDetermined {
            finalStatus = await notificationScheduler.requestAuthorizationIfNeeded()
        } else {
            finalStatus = status
        }

        guard [.authorized, .provisional, .ephemeral].contains(finalStatus) else {
            errorMessage = "Notifications are not allowed for PetPottyTrainer on this device."
            return false
        }

        let scheduled = await notificationScheduler.scheduleTestNotification()
        if scheduled {
            infoMessage = "Test notification scheduled."
        }
        return scheduled
    }

    func setAppAppearancePreference(_ preference: AppAppearancePreference) {
        guard appAppearancePreference != preference else { return }
        appAppearancePreference = preference
        persistAppearancePreference()
    }

    func previewAccountDeletionImpact() async -> AccountDeletionImpact? {
        guard let session = await resolveAuthSessionIfAvailable() else {
            errorMessage = "Please sign in first."
            return nil
        }

        isBusy = true
        defer { isBusy = false }

        do {
            return try await syncEngine.accountDeletionImpact(authSession: session)
        } catch let syncError as SyncError where syncError.isUnauthorized {
            if let refreshed = await refreshAuthSessionAfterUnauthorized(previousSession: session) {
                do {
                    return try await syncEngine.accountDeletionImpact(authSession: refreshed)
                } catch {
                    errorMessage = error.localizedDescription
                    return nil
                }
            }
            errorMessage = syncError.errorDescription ?? "Could not validate your session for account deletion. Please sign in again."
            return nil
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    func deleteAccount(confirmationText: String) async -> Bool {
        guard confirmationText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "DELETE" else {
            errorMessage = "Type DELETE to confirm account removal."
            return false
        }
        guard let session = await resolveAuthSessionIfAvailable() else {
            errorMessage = "Please sign in first."
            return false
        }

        isBusy = true
        defer { isBusy = false }

        do {
            _ = try await syncEngine.deleteAccount(authSession: session)
            try? await localStore.clearAllLocalData()
            await signOut()
            return true
        } catch let syncError as SyncError where syncError.isUnauthorized {
            if let refreshed = await refreshAuthSessionAfterUnauthorized(previousSession: session) {
                do {
                    _ = try await syncEngine.deleteAccount(authSession: refreshed)
                    try? await localStore.clearAllLocalData()
                    await signOut()
                    return true
                } catch {
                    errorMessage = error.localizedDescription
                    return false
                }
            }
            errorMessage = syncError.errorDescription ?? "Could not validate your session for account deletion. Please sign in again."
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func syncNow() async {
        guard let authSession = await resolveAuthSessionIfAvailable() else {
            return
        }

        isSyncing = true
        defer { isSyncing = false }

        await syncEngine.syncPendingEvents(authSession: authSession, store: localStore)
        await refreshLocalData()
        await acceptPendingInviteIfNeeded()
        await refreshRealtimeSubscriptions()
    }

    @discardableResult
    func sendInvite(email: String, role: HouseholdRole) async -> InviteCreationResult? {
        guard let session = await resolveAuthSessionIfAvailable() else {
            errorMessage = "Please sign in first."
            return nil
        }
        guard let selectedPet else {
            errorMessage = "Select a pet first."
            return nil
        }

        do {
            let result = try await syncEngine.createInvite(
                householdID: selectedPet.householdID,
                email: email,
                role: role,
                authSession: session
            )
            householdInviteShareURL = result.shareURL
            infoMessage = result.message
            await syncNow()
            return result
        } catch let syncError as SyncError where syncError.isUnauthorized {
            if let refreshed = await refreshAuthSessionAfterUnauthorized(previousSession: session) {
                do {
                    let result = try await syncEngine.createInvite(
                        householdID: selectedPet.householdID,
                        email: email,
                        role: role,
                        authSession: refreshed
                    )
                    householdInviteShareURL = result.shareURL
                    infoMessage = result.message
                    await syncNow()
                    return result
                } catch {
                    errorMessage = error.localizedDescription
                    return nil
                }
            }
            errorMessage = syncError.errorDescription ?? "Session expired. Please sign in again."
        } catch {
            errorMessage = error.localizedDescription
        }
        return nil
    }

    func revokeInvite(_ invitation: Invitation) async {
        guard let session = await resolveAuthSessionIfAvailable() else {
            errorMessage = "Please sign in first."
            return
        }

        do {
            try await syncEngine.revokeInvite(invitationID: invitation.id, authSession: session)
            infoMessage = "Invite revoked."
            await syncNow()
        } catch let syncError as SyncError where syncError.isUnauthorized {
            if let refreshed = await refreshAuthSessionAfterUnauthorized(previousSession: session) {
                do {
                    try await syncEngine.revokeInvite(invitationID: invitation.id, authSession: refreshed)
                    infoMessage = "Invite revoked."
                    await syncNow()
                    return
                } catch {
                    errorMessage = error.localizedDescription
                    return
                }
            }
            errorMessage = syncError.errorDescription ?? "Session expired. Please sign in again."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func handleIncomingURL(_ url: URL) async {
        guard let token = Self.inviteToken(from: url) else {
            return
        }
        persistPendingInviteToken(token)
        if currentUser == nil {
            infoMessage = "Sign in to join this shared household."
            return
        }
        await acceptPendingInviteIfNeeded()
    }

    func exportCSVFile() async -> URL? {
        guard let selectedPet else { return nil }

        do {
            let petEvents = try await localStore.events(for: selectedPet.id)
            let csv = CSVExporter.exportEvents(petEvents)
            let filename = "\(selectedPet.name.replacingOccurrences(of: " ", with: "_"))_events.csv"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            guard let data = csv.data(using: .utf8) else {
                errorMessage = "Could not encode CSV export."
                return nil
            }
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func updateCurrentUserDisplayName(_ proposedDisplayName: String) async {
        let trimmedDisplayName = proposedDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDisplayName.isEmpty else {
            errorMessage = "Enter the name you want shown in the timeline."
            return
        }

        guard var user = currentUser else {
            errorMessage = "Please sign in first."
            return
        }

        guard user.displayName != trimmedDisplayName else {
            infoMessage = "Display name is already up to date."
            return
        }

        isBusy = true
        defer { isBusy = false }

        user.displayName = trimmedDisplayName

        do {
            try await localStore.storeUser(user)
            currentUser = user
            knownUsersByID[user.id] = user

            if let updatedSession = try await authService.updateStoredSessionDisplayName(trimmedDisplayName, currentSession: authSession) {
                authSession = updatedSession
            }

            let session = if let authSession {
                authSession
            } else {
                try await authService.restoreSession()
            }

            if let session {
                do {
                    try await syncEngine.updateProfileDisplayNameRemote(trimmedDisplayName, authSession: session)
                    authSession = session
                    infoMessage = "Display name updated."
                } catch let syncError as SyncError where syncError.isUnauthorized {
                    infoMessage = "Display name saved on this device."
                    errorMessage = "Sign in again to sync your updated name everywhere."
                } catch {
                    infoMessage = "Display name saved on this device."
                }
            } else {
                infoMessage = "Display name saved on this device."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearError() {
        errorMessage = nil
    }

    static func petPhotoUploadFailureMessage(from error: Error) -> String {
        let description = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDescription = description.lowercased()

        if normalizedDescription.contains("bucket not found") {
            return "Pet details were saved, but the photo couldn't be uploaded because the pet photo storage bucket is missing."
        }

        if normalizedDescription.contains("row-level security")
            || normalizedDescription.contains("violates")
            || normalizedDescription.contains("permission")
            || normalizedDescription.contains("not allowed") {
            return "Pet details were saved, but the photo couldn't be uploaded because the pet photo storage permissions are blocking this upload."
        }

        if normalizedDescription.contains("unauthorized") {
            return "Pet details were saved, but the photo couldn't be uploaded with the current sign-in. Please sign in again and try once more."
        }

        if description.isEmpty {
            return "Pet details were saved, but the photo couldn't be uploaded right now. Please try again."
        }

        return "Pet details were saved, but the photo couldn't be uploaded. Supabase said: \(description)"
    }

    func petAvatarData(for pet: PetProfile) async -> Data? {
        guard let path = pet.profileImagePath else {
            return nil
        }

        if let cached = try? await petProfileImageStore.cachedData(for: path) {
            return cached
        }

        guard let session = await resolveAuthSessionIfAvailable() else {
            return nil
        }

        do {
            let data = try await syncEngine.downloadPetProfileImage(path: path, authSession: session)
            try? await petProfileImageStore.store(data, for: path)
            return data
        } catch {
            return nil
        }
    }

    func memberProfile(for userID: UUID) -> UserProfile? {
        if currentUser?.id == userID {
            return currentUser
        }
        return knownUsersByID[userID]
    }

    func memberDisplayName(for userID: UUID) -> String {
        let profile = memberProfile(for: userID)
        let displayName = profile?.displayName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !displayName.isEmpty {
            return displayName
        }
        if let email = profile?.email, !email.isEmpty {
            return email
        }
        return "Household member"
    }

    func household(for householdID: UUID?) -> Household? {
        guard let householdID else {
            return selectedPet.flatMap { pet in households.first(where: { $0.id == pet.householdID }) } ?? households.first
        }
        return households.first(where: { $0.id == householdID })
    }

    func activeMembers(for householdID: UUID?) -> [HouseholdMember] {
        guard let householdID = household(for: householdID)?.id else { return [] }
        return householdMembers
            .filter { $0.householdID == householdID && $0.status == .active }
            .sorted { lhs, rhs in
                if lhs.role == rhs.role {
                    return memberDisplayName(for: lhs.userID).localizedCaseInsensitiveCompare(memberDisplayName(for: rhs.userID)) == .orderedAscending
                }
                return lhs.role.canManageHousehold && !rhs.role.canManageHousehold
            }
    }

    func pendingInvites(for householdID: UUID?) -> [Invitation] {
        guard let householdID = household(for: householdID)?.id else { return [] }
        return invitations
            .filter { $0.householdID == householdID && $0.acceptedAt == nil }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func membership(for householdID: UUID?) -> HouseholdMember? {
        guard let householdID = household(for: householdID)?.id, let currentUser else { return nil }
        return householdMembers.first(where: { $0.householdID == householdID && $0.userID == currentUser.id && $0.status == .active })
    }

    func inviteShareURL(for invitation: Invitation) -> URL? {
        guard !invitation.tokenHash.isEmpty else {
            return householdInviteShareURL
        }
        var components = URLComponents()
        components.scheme = SupabaseConfig.fromMainBundle()?.redirectURL?.scheme ?? "petpottytrainer"
        components.host = "invite"
        components.queryItems = [URLQueryItem(name: "token", value: invitation.tokenHash)]
        return components.url
    }

    func inviteCode(for invitation: Invitation) -> String? {
        if !invitation.tokenHash.isEmpty {
            return invitation.tokenHash
        }
        return inviteShareURL(for: invitation).flatMap(Self.inviteToken(from:))
    }

    var dashboardConfiguredPets: [PetProfile] {
        let petsByID = Dictionary(uniqueKeysWithValues: pets.map { ($0.id, $0) })
        return dashboardPetOrder.compactMap { petsByID[$0] }
    }

    var widgetDefaultPet: PetProfile? {
        if let widgetDefaultPetID {
            return pets.first(where: { $0.id == widgetDefaultPetID })
        }
        return selectedPet ?? pets.first
    }

    func setWidgetDefaultPet(_ petID: UUID) {
        guard pets.contains(where: { $0.id == petID }) else { return }
        widgetDefaultPetID = petID
        persistWidgetDefaultPetPreference()
        reloadWidgets()
    }

    func isDashboardPetVisible(_ petID: UUID) -> Bool {
        !dashboardHiddenPetIDs.contains(petID)
    }

    func setDashboardPetVisible(_ isVisible: Bool, petID: UUID) {
        if isVisible {
            dashboardHiddenPetIDs.remove(petID)
        } else {
            dashboardHiddenPetIDs.insert(petID)
        }
        persistDashboardPetPreferences()
        applyDashboardPetPreferences()
    }

    func moveDashboardPets(from source: IndexSet, to destination: Int) {
        var reordered = dashboardPetOrder
        let movingItems = source.sorted().map { reordered[$0] }
        for index in source.sorted(by: >) {
            reordered.remove(at: index)
        }
        let targetIndex = max(0, min(destination, reordered.count))
        reordered.insert(contentsOf: movingItems, at: targetIndex)
        dashboardPetOrder = reordered
        persistDashboardPetPreferences()
        applyDashboardPetPreferences()
    }

    func accidentMilestoneHitCount(for petID: UUID, milestoneDays: Int) -> Int {
        defaults.integer(forKey: accidentMilestoneHitCountKey(for: petID, milestoneDays: milestoneDays))
    }

    func resetLocalDataAndReOnboard() async {
        guard let user = currentUser else { return }

        do {
            try await localStore.clearAllLocalData()
            try await localStore.storeUser(user)
            await refreshLocalData()
            phase = .onboarding
            infoMessage = "Local data reset. Complete onboarding to reconnect with Supabase."
        } catch {
            errorMessage = error.localizedDescription
        }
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

    private func resolveAuthSessionIfAvailable() async -> AuthSession? {
        if let currentSession = authSession, !isSessionUsable(currentSession) {
            authSession = nil
        }

        let currentSession = authSession
        let currentIsNearExpiry: Bool = {
            guard let expiry = currentSession?.expiresAt else { return false }
            return expiry.timeIntervalSinceNow <= 120
        }()

        if let currentSession, !currentIsNearExpiry {
            return currentSession
        }

        do {
            if let restored = try await authService.restoreSession(),
               isSessionUsable(restored) {
                await applyRestoredSession(restored)
                return restored
            }

            // If keychain restore returns nil but we still have an in-memory non-expired
            // session (for example, a fresh post-login session), keep using it.
            if let currentSession, isSessionUsable(currentSession) {
                return currentSession
            }

            authSession = nil
            return nil
        } catch {
            if let currentSession, isSessionUsable(currentSession) {
                return currentSession
            }
            authSession = nil
            return nil
        }
    }

    private func refreshAuthSessionAfterUnauthorized(previousSession: AuthSession) async -> AuthSession? {
        do {
            guard let restored = try await authService.refreshSession(afterUnauthorized: previousSession),
                  isSessionUsable(restored)
            else {
                if authSession?.accessToken == previousSession.accessToken {
                    authSession = nil
                }
                return nil
            }

            await applyRestoredSession(restored)
            return restored
        } catch {
            if authSession?.accessToken == previousSession.accessToken {
                authSession = nil
            }
            return nil
        }
    }

    private func isSessionUsable(_ session: AuthSession) -> Bool {
        if let expiresAt = session.expiresAt, expiresAt.timeIntervalSinceNow <= 0 {
            return false
        }

        guard let config = SupabaseConfig.fromMainBundle() else {
            return true
        }

        if session.accessToken == "local-dev-token" {
            return false
        }

        guard let issuerHost = jwtIssuerHost(fromAccessToken: session.accessToken) else {
            // Supabase access tokens are JWTs; reject malformed/non-JWT tokens.
            return session.accessToken.split(separator: ".").count == 3
        }

        return issuerHost.caseInsensitiveCompare(config.url.host ?? "") == .orderedSame
    }

    private func jwtIssuerHost(fromAccessToken token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }

        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = payload.count % 4
        if remainder > 0 {
            payload += String(repeating: "=", count: 4 - remainder)
        }

        struct JWTClaims: Decodable {
            let iss: String?
        }

        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONDecoder().decode(JWTClaims.self, from: data),
              let issuer = claims.iss,
              let url = URL(string: issuer),
              let host = url.host
        else {
            return nil
        }

        return host
    }

    private func applyRestoredSession(_ session: AuthSession) async {
        authSession = session
        let profile = UserProfile(
            id: session.userID,
            email: session.email,
            displayName: session.displayName,
            createdAt: .now
        )
        currentUser = profile
        try? await localStore.storeUser(profile)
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

        phase = .loading
        await refreshLocalData()
    }

    private func refreshLocalData() async {
        do {
            let allPets = try await localStore.pets(activeOnly: false)
            let pets = allPets.filter(\.isActive)
            self.pets = pets
            archivedPets = allPets.filter { !$0.isActive }
            loadReminderAlertScope()
            let snapshot = try await localStore.snapshot()
            households = snapshot.households.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            householdMembers = snapshot.householdMembers.filter { $0.status == .active }
            invitations = snapshot.invitations.sorted { $0.createdAt > $1.createdAt }
            let allKnownUsers = snapshot.knownUsers + [snapshot.user].compactMap { $0 }
            knownUsersByID = Dictionary(
                allKnownUsers.map { ($0.id, $0) },
                uniquingKeysWith: { existing, incoming in
                    let email = incoming.email.isEmpty ? existing.email : incoming.email
                    let displayName = incoming.displayName.isEmpty ? existing.displayName : incoming.displayName
                    return UserProfile(
                        id: existing.id,
                        email: email,
                        displayName: displayName,
                        createdAt: min(existing.createdAt, incoming.createdAt)
                    )
                }
            )
            if let snapshotUser = snapshot.user {
                currentUser = snapshotUser
            } else if let currentUserID = currentUser?.id, let mergedUser = knownUsersByID[currentUserID] {
                currentUser = mergedUser
            }
            let activePetIDs = Set(pets.map(\.id))
            let persistedReminderByPet = Dictionary(uniqueKeysWithValues: snapshot.reminderConfigs.map { ($0.petID, $0) })
            let reminderByPet = Dictionary(uniqueKeysWithValues: pets.map { pet in
                (pet.id, persistedReminderByPet[pet.id] ?? ReminderConfig(petID: pet.id))
            })
            let statusByPet = Dictionary(grouping: snapshot.careStatusConfigs.filter { config in
                activePetIDs.contains(config.petID)
            }, by: \.petID)
            let normalizedStatusByPet = Dictionary(uniqueKeysWithValues: pets.map { pet in
                let configs = statusByPet[pet.id] ?? []
                let byMetric = Dictionary(uniqueKeysWithValues: configs.map { ($0.metricKey, $0) })
                return (pet.id, byMetric)
            })
            let eventsByPet = Dictionary(grouping: snapshot.careEvents.filter { event in
                !event.isDeleted && activePetIDs.contains(event.petID)
            }, by: \.petID)
            let coverageByPet = Dictionary(grouping: snapshot.careCoveragePeriods.filter { period in
                !period.isDeleted && activePetIDs.contains(period.petID)
            }, by: \.petID)

            let cards = pets.map { pet -> DashboardPetCardData in
                let petEvents = (eventsByPet[pet.id] ?? []).sorted { $0.occurredAt > $1.occurredAt }
                let petCoverage = (coverageByPet[pet.id] ?? []).sorted { $0.startedAt > $1.startedAt }
                return DashboardPetCardData(
                    pet: pet,
                    events: petEvents,
                    coveragePeriods: petCoverage,
                    statusConfigsByMetric: normalizedStatusByPet[pet.id] ?? [:]
                )
            }
            reminderConfigsByPetID = reminderByPet
            careStatusConfigsByPetID = normalizedStatusByPet
            var snapshotsByPetID: [UUID: DashboardSnapshot] = [:]
            for pet in pets {
                if let petSnapshot = try await localStore.dashboardSnapshot(for: pet.id) {
                    snapshotsByPetID[pet.id] = petSnapshot
                }
            }
            dashboardSnapshotsByPetID = snapshotsByPetID
            allDashboardPetCards = cards
            loadDashboardPetPreferences(for: pets)
            applyDashboardPetPreferences()

            if let selected = try await localStore.selectedPet() {
                selectedPet = selected
            } else {
                selectedPet = pets.first
                if let first = pets.first {
                    try await localStore.setSelectedPet(first.id)
                }
            }

            loadWidgetDefaultPetPreference(for: pets, selectedPetID: selectedPet?.id)

            guard let selectedPet else {
                dashboard = nil
                dashboardPetCards = []
                dashboardPetOrder = []
                dashboardHiddenPetIDs = []
                allDashboardPetCards = []
                events = []
                reminderConfig = nil
                reminderConfigsByPetID = [:]
                careStatusConfigsByPetID = [:]
                dashboardSnapshotsByPetID = [:]
                widgetDefaultPetID = nil
                phase = households.isEmpty ? .onboarding : .ready
                await notificationScheduler.clearPendingNotifications(for: pets.map(\.id))
                await refreshRealtimeSubscriptions()
                return
            }

            if let selectedCard = cards.first(where: { $0.pet.id == selectedPet.id }) {
                events = selectedCard.events
                reminderConfig = selectedPet.careCapabilities.supportsReminderScheduling
                    ? (reminderByPet[selectedPet.id] ?? ReminderConfig(petID: selectedPet.id))
                    : nil
            } else {
                events = try await localStore.events(for: selectedPet.id)
                reminderConfig = selectedPet.careCapabilities.supportsReminderScheduling
                    ? try await localStore.reminderConfig(for: selectedPet.id)
                    : nil
            }

            dashboard = dashboardSnapshotsByPetID[selectedPet.id]

            let query = InsightRangeQuery(
                petID: selectedPet.id,
                startDate: Calendar.pet.date(byAdding: .day, value: -max(1, insightRangeDays - 1), to: Date().startOfDay()) ?? Date().startOfDay(),
                endDate: .now,
                timezoneIdentifier: TimeZone.current.identifier
            )
            insights = InsightsEngine.snapshot(
                events: events,
                coveragePeriods: coveragePeriods(for: selectedPet.id),
                query: query
            )

            phase = .ready
            updateAccidentMilestones(now: .now, cards: cards, selectedPetID: selectedPet.id)
            await rescheduleRemindersForCurrentScope()
            await refreshRealtimeSubscriptions()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func petRecord(for petID: UUID) async throws -> PetProfile? {
        let snapshot = try await localStore.snapshot()
        return snapshot.pets.first(where: { $0.id == petID })
    }

    private func rescheduleRemindersForCurrentScope() async {
        let allPetIDs = pets.map(\.id)

        switch reminderAlertScope {
        case .selectedPet:
            guard let selectedPet else {
                await notificationScheduler.clearPendingNotifications(for: allPetIDs)
                return
            }

            guard selectedPet.careCapabilities.supportsReminderScheduling else {
                await notificationScheduler.clearPendingNotifications(for: allPetIDs)
                return
            }

            let nonSelectedIDs = allPetIDs.filter { $0 != selectedPet.id }
            await notificationScheduler.clearPendingNotifications(for: nonSelectedIDs)

            guard let snapshot = dashboardSnapshotsByPetID[selectedPet.id],
                  let config = reminderConfigsByPetID[selectedPet.id]
            else {
                return
            }

            await notificationScheduler.scheduleReminder(
                pet: selectedPet,
                snapshot: snapshot,
                config: config,
                statusConfigsByMetric: careStatusConfigsByPetID[selectedPet.id] ?? [:]
            )

        case .allPets:
            for pet in pets {
                guard pet.careCapabilities.supportsReminderScheduling else {
                    await notificationScheduler.clearPendingNotifications(for: [pet.id])
                    continue
                }

                guard let snapshot = dashboardSnapshotsByPetID[pet.id],
                      let config = reminderConfigsByPetID[pet.id]
                else {
                    await notificationScheduler.clearPendingNotifications(for: [pet.id])
                    continue
                }

                await notificationScheduler.scheduleReminder(
                    pet: pet,
                    snapshot: snapshot,
                    config: config,
                    statusConfigsByMetric: careStatusConfigsByPetID[pet.id] ?? [:]
                )
            }
        }
    }

    private func refreshRealtimeSubscriptions() async {
        guard let authSession, let config = SupabaseConfig.fromMainBundle() else {
            await realtimeService.stop()
            return
        }

        let householdIDs = households.map(\.id)
        let petIDs = pets.map(\.id)
        await realtimeService.start(
            config: config,
            accessToken: authSession.accessToken,
            householdIDs: householdIDs,
            petIDs: petIDs
        ) { [weak self] tableName in
            Task { @MainActor [weak self] in
                await self?.handleRealtimeChange(tableName: tableName)
            }
        }
    }

    private func handleRealtimeChange(tableName: String) async {
        let now = Date()
        if let lastRealtimeSyncAt, now.timeIntervalSince(lastRealtimeSyncAt) < 1.0 {
            return
        }
        lastRealtimeSyncAt = now
        await syncNow()
        if infoMessage == nil, tableName == "care_events" {
            infoMessage = "A household update was logged."
        }
    }

    private func acceptPendingInviteIfNeeded() async {
        guard let token = pendingInviteToken(), let session = await resolveAuthSessionIfAvailable() else {
            return
        }

        do {
            let result = try await acceptInvite(token: token, authSession: session)
            infoMessage = result.message
        } catch let syncError as SyncError where syncError.isUnauthorized {
            await signOut()
            errorMessage = "Session expired. Please sign in again."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func acceptInvite(token: String, authSession: AuthSession) async throws -> AcceptInviteResult {
        let result = try await syncEngine.acceptInvite(token: token, authSession: authSession)
        clearPendingInviteToken()
        try await refreshSharedHouseholds(authSession: authSession, requireHousehold: true)
        phase = .ready
        return result
    }

    private func refreshSharedHouseholds(authSession: AuthSession, requireHousehold: Bool) async throws {
        var lastError: Error?

        for attempt in 0..<3 {
            do {
                try await syncEngine.syncPendingEventsStrict(authSession: authSession, store: localStore)
                await refreshLocalData()
                await refreshRealtimeSubscriptions()

                if !requireHousehold || !households.isEmpty {
                    if !households.isEmpty {
                        phase = .ready
                    }
                    return
                }
            } catch {
                lastError = error
            }

            if attempt < 2 {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }

        if let lastError {
            throw lastError
        }

        if requireHousehold {
            phase = .onboarding
            throw SyncError.server("Invite was accepted, but the shared household could not be loaded yet. Please try again.")
        }
    }

    private static func inviteToken(from url: URL) -> String? {
        let loweredHost = url.host?.lowercased()
        let isInviteURL = loweredHost == "invite" || loweredHost == "household-invite" || url.path.contains("invite")
        guard isInviteURL else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        return components?.queryItems?.first(where: { $0.name == "token" })?.value
    }

    static func inviteToken(fromInviteInput input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed),
           let token = inviteToken(from: url) {
            return token
        }

        if let queryTokenRange = trimmed.range(of: "token=", options: .caseInsensitive) {
            let tokenStart = queryTokenRange.upperBound
            let remainder = trimmed[tokenStart...]
            let rawToken = remainder.split(whereSeparator: { $0 == "&" || $0 == "#" || $0 == " " }).first.map(String.init)
            if let rawToken {
                let decodedToken = rawToken.removingPercentEncoding ?? rawToken
                if !decodedToken.isEmpty {
                    return decodedToken
                }
            }
        }

        return trimmed
    }

    private static func isAlreadyAcceptedInviteError(_ error: Error) -> Bool {
        error.localizedDescription.lowercased().contains("invite already accepted")
    }

    private func pendingInviteToken() -> String? {
        defaults.string(forKey: pendingInviteTokenKey(userID: currentUser?.id))
            ?? defaults.string(forKey: pendingInviteTokenKey(userID: nil))
    }

    private func persistPendingInviteToken(_ token: String) {
        defaults.set(token, forKey: pendingInviteTokenKey(userID: currentUser?.id))
        defaults.set(token, forKey: pendingInviteTokenKey(userID: nil))
    }

    private func clearPendingInviteToken() {
        defaults.removeObject(forKey: pendingInviteTokenKey(userID: currentUser?.id))
        defaults.removeObject(forKey: pendingInviteTokenKey(userID: nil))
    }

    private func pendingInviteTokenKey(userID: UUID?) -> String {
        "household.pendingInviteToken.\(userID?.uuidString ?? "anonymous")"
    }

    private func loadReminderAlertScope() {
        let key = reminderAlertScopeKey(userID: currentUser?.id)
        guard let rawValue = defaults.string(forKey: key),
              let scope = ReminderAlertScope(rawValue: rawValue)
        else {
            reminderAlertScope = .selectedPet
            return
        }
        reminderAlertScope = scope
    }

    private func persistReminderAlertScope() {
        let key = reminderAlertScopeKey(userID: currentUser?.id)
        defaults.set(reminderAlertScope.rawValue, forKey: key)
    }

    private func reminderAlertScopeKey(userID: UUID?) -> String {
        "reminders.alertScope.\(userID?.uuidString ?? "anonymous")"
    }

    private static func persistedAppearancePreference(from defaults: UserDefaults) -> AppAppearancePreference {
        guard let rawValue = defaults.string(forKey: "app.appearancePreference"),
              let preference = AppAppearancePreference(rawValue: rawValue)
        else {
            return .system
        }
        return preference
    }

    private func persistAppearancePreference() {
        defaults.set(appAppearancePreference.rawValue, forKey: "app.appearancePreference")
    }

    private func loadWidgetDefaultPetPreference(for pets: [PetProfile], selectedPetID: UUID?) {
        let key = AppConstants.widgetDefaultPetKey(userID: currentUser?.id)
        let availableIDs = Set(pets.map(\.id))

        if let rawValue = sharedDefaults.string(forKey: key),
           let petID = UUID(uuidString: rawValue),
           availableIDs.contains(petID) {
            widgetDefaultPetID = petID
            return
        }

        widgetDefaultPetID = selectedPetID ?? pets.first?.id
        persistWidgetDefaultPetPreference()
    }

    private func persistWidgetDefaultPetPreference() {
        let key = AppConstants.widgetDefaultPetKey(userID: currentUser?.id)
        if let widgetDefaultPetID {
            sharedDefaults.set(widgetDefaultPetID.uuidString, forKey: key)
        } else {
            sharedDefaults.removeObject(forKey: key)
        }
    }

    private func updateAccidentMilestones(now: Date, cards: [DashboardPetCardData], selectedPetID: UUID?) {
        for card in cards {
            guard card.pet.careCapabilities.showsAccidentStreak else { continue }
            let petID = card.pet.id
            let streak = AccidentStreakEngine.snapshot(events: card.events, petID: petID, now: now)
            let announcementKey = accidentMilestoneAnnouncementKey(for: petID)

            guard streak.hasData else {
                defaults.removeObject(forKey: announcementKey)
                continue
            }

            guard let milestoneDays = streak.currentMilestoneDays else {
                defaults.removeObject(forKey: announcementKey)
                continue
            }

            let lastAnnounced = defaults.integer(forKey: announcementKey)
            guard milestoneDays > lastAnnounced else {
                continue
            }

            recordAccidentMilestoneHit(for: petID, milestoneDays: milestoneDays)
            defaults.set(milestoneDays, forKey: announcementKey)

            if selectedPetID == petID, infoMessage == nil {
                infoMessage = "\(card.pet.name) reached a \(milestoneDays)-day clean streak (\(streak.currentTier.displayName))."
            }
        }
    }

    private func resetAccidentMilestoneAnnouncement(for petID: UUID) {
        defaults.removeObject(forKey: accidentMilestoneAnnouncementKey(for: petID))
    }

    private func accidentMilestoneAnnouncementKey(for petID: UUID) -> String {
        "cleanStreak.lastAnnounced.\(petID.uuidString)"
    }

    private func recordAccidentMilestoneHit(for petID: UUID, milestoneDays: Int) {
        let key = accidentMilestoneHitCountKey(for: petID, milestoneDays: milestoneDays)
        let current = defaults.integer(forKey: key)
        defaults.set(current + 1, forKey: key)
    }

    private func accidentMilestoneHitCountKey(for petID: UUID, milestoneDays: Int) -> String {
        "cleanStreak.hitCount.\(petID.uuidString).\(milestoneDays)"
    }

    private func loadDashboardPetPreferences(for pets: [PetProfile]) {
        let availableIDs = pets.map(\.id)
        let availableSet = Set(availableIDs)

        let orderKey = dashboardPetOrderKey(userID: currentUser?.id)
        let hiddenKey = dashboardHiddenPetIDsKey(userID: currentUser?.id)

        let storedOrderIDs = (defaults.array(forKey: orderKey) as? [String] ?? [])
            .compactMap(UUID.init(uuidString:))
        let storedHiddenIDs = (defaults.array(forKey: hiddenKey) as? [String] ?? [])
            .compactMap(UUID.init(uuidString:))

        var normalizedOrder = storedOrderIDs.filter { availableSet.contains($0) }
        for id in availableIDs where !normalizedOrder.contains(id) {
            normalizedOrder.append(id)
        }

        let normalizedHidden = Set(storedHiddenIDs.filter { availableSet.contains($0) })

        dashboardPetOrder = normalizedOrder
        dashboardHiddenPetIDs = normalizedHidden
        persistDashboardPetPreferences()
    }

    private func applyDashboardPetPreferences() {
        let cardsByID = Dictionary(uniqueKeysWithValues: allDashboardPetCards.map { ($0.pet.id, $0) })
        dashboardPetCards = dashboardPetOrder
            .filter { !dashboardHiddenPetIDs.contains($0) }
            .compactMap { cardsByID[$0] }
    }

    private func persistDashboardPetPreferences() {
        let orderKey = dashboardPetOrderKey(userID: currentUser?.id)
        let hiddenKey = dashboardHiddenPetIDsKey(userID: currentUser?.id)
        defaults.set(dashboardPetOrder.map(\.uuidString), forKey: orderKey)
        defaults.set(dashboardHiddenPetIDs.map(\.uuidString), forKey: hiddenKey)
    }

    private func dashboardPetOrderKey(userID: UUID?) -> String {
        "dashboard.petOrder.\(userID?.uuidString ?? "anonymous")"
    }

    private func dashboardHiddenPetIDsKey(userID: UUID?) -> String {
        "dashboard.hiddenPets.\(userID?.uuidString ?? "anonymous")"
    }

    private func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
