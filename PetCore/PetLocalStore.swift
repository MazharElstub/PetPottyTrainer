import Foundation

public actor PetLocalStore {
    public static let shared = PetLocalStore()

    private let decoder: JSONDecoder
    private let encoder: JSONEncoder
    private var cachedState: LocalStoreState?

    public init() {
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
    }

    public func snapshot() throws -> LocalStoreState {
        try loadState()
    }

    public func storeUser(_ user: UserProfile?) throws {
        var state = try loadState()
        state.user = user
        if user == nil {
            state.selectedPetID = nil
        }
        try saveState(state)
    }

    public func createHouseholdWithPet(
        householdName: String,
        petName: String,
        birthDate: Date,
        sex: PetSex,
        breed: String,
        weightKg: Double?
    ) throws -> (Household, PetProfile) {
        var state = try loadState()
        guard let user = state.user else {
            throw LocalStoreError.userNotConfigured
        }

        let household = Household(name: householdName, ownerUserID: user.id)
        let ownerMembership = HouseholdMember(householdID: household.id, userID: user.id, role: .owner)
        let pet = PetProfile(
            householdID: household.id,
            name: petName,
            birthDate: birthDate,
            sex: sex,
            breed: breed,
            weightKg: weightKg,
            trainingStartDate: .now,
            isActive: true
        )

        state.households.append(household)
        state.householdMembers.append(ownerMembership)
        state.pets.append(pet)
        state.selectedPetID = pet.id
        state.reminderConfigs.append(ReminderConfig(petID: pet.id))

        try saveState(state)
        return (household, pet)
    }

    public func addPet(
        householdID: UUID,
        name: String,
        birthDate: Date,
        sex: PetSex,
        breed: String,
        weightKg: Double?
    ) throws -> PetProfile {
        var state = try loadState()
        let pet = PetProfile(
            householdID: householdID,
            name: name,
            birthDate: birthDate,
            sex: sex,
            breed: breed,
            weightKg: weightKg,
            trainingStartDate: .now,
            isActive: true
        )
        state.pets.append(pet)
        state.reminderConfigs.append(ReminderConfig(petID: pet.id))
        if state.selectedPetID == nil {
            state.selectedPetID = pet.id
        }
        try saveState(state)
        return pet
    }

    public func updatePet(_ pet: PetProfile) throws {
        var state = try loadState()
        guard let index = state.pets.firstIndex(where: { $0.id == pet.id }) else {
            throw LocalStoreError.petNotFound
        }
        state.pets[index] = pet
        try saveState(state)
    }

    public func archivePet(_ petID: UUID) throws {
        var state = try loadState()
        guard let index = state.pets.firstIndex(where: { $0.id == petID }) else {
            throw LocalStoreError.petNotFound
        }
        state.pets[index].isActive = false
        if state.selectedPetID == petID {
            state.selectedPetID = state.pets.first(where: { $0.isActive })?.id
        }
        try saveState(state)
    }

    public func pets(activeOnly: Bool = true) throws -> [PetProfile] {
        let state = try loadState()
        let filtered = activeOnly ? state.pets.filter(\.isActive) : state.pets
        return filtered.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
    }

    public func selectedPetID() throws -> UUID? {
        try loadState().selectedPetID
    }

    public func setSelectedPet(_ petID: UUID) throws {
        var state = try loadState()
        guard state.pets.contains(where: { $0.id == petID && $0.isActive }) else {
            throw LocalStoreError.petNotFound
        }
        state.selectedPetID = petID
        try saveState(state)
    }

    public func selectedPet() throws -> PetProfile? {
        let state = try loadState()
        guard let selectedPetID = state.selectedPetID else { return nil }
        return state.pets.first(where: { $0.id == selectedPetID && $0.isActive })
    }

    public func reminderConfig(for petID: UUID) throws -> ReminderConfig {
        let state = try loadState()
        return state.reminderConfigs.first(where: { $0.petID == petID }) ?? ReminderConfig(petID: petID)
    }

    public func upsertReminderConfig(_ config: ReminderConfig) throws {
        var state = try loadState()
        if let index = state.reminderConfigs.firstIndex(where: { $0.petID == config.petID }) {
            state.reminderConfigs[index] = config
        } else {
            state.reminderConfigs.append(config)
        }
        try saveState(state)
    }

    public func events(for petID: UUID, includeDeleted: Bool = false) throws -> [PottyEventRecord] {
        let state = try loadState()
        let filtered = state.pottyEvents.filter { event in
            event.petID == petID && (includeDeleted || !event.isDeleted)
        }
        return filtered.sorted { $0.occurredAt > $1.occurredAt }
    }

    public func household(for petID: UUID) throws -> Household? {
        let state = try loadState()
        guard let pet = state.pets.first(where: { $0.id == petID }) else { return nil }
        return state.households.first(where: { $0.id == pet.householdID })
    }

    public func logEvent(input: PottyEventInput, userID: UUID) throws -> PottyEventRecord {
        var state = try loadState()

        guard state.pets.contains(where: { $0.id == input.petID }) else {
            throw LocalStoreError.petNotFound
        }

        let now = Date()
        let event = PottyEventRecord(
            petID: input.petID,
            householdID: input.householdID,
            createdByUserID: userID,
            eventType: input.eventType,
            occurredAt: input.occurredAt,
            source: input.source,
            note: input.note,
            isDeleted: false,
            createdAt: now,
            updatedAt: now,
            syncState: .pending,
            syncAttempts: 0,
            lastSyncError: nil
        )

        state.pottyEvents.append(event)
        try saveState(state)
        return event
    }

    public func updateEvent(
        eventID: UUID,
        eventType: PottyEventType,
        occurredAt: Date,
        note: String
    ) throws -> PottyEventRecord {
        var state = try loadState()

        guard let index = state.pottyEvents.firstIndex(where: { $0.id == eventID }) else {
            throw LocalStoreError.eventNotFound
        }

        state.pottyEvents[index].eventType = eventType
        state.pottyEvents[index].occurredAt = occurredAt
        state.pottyEvents[index].note = note
        state.pottyEvents[index].updatedAt = .now
        state.pottyEvents[index].syncState = .pending
        state.pottyEvents[index].lastSyncError = nil

        try saveState(state)
        return state.pottyEvents[index]
    }

    public func softDeleteEvent(eventID: UUID) throws -> PottyEventRecord {
        var state = try loadState()

        guard let index = state.pottyEvents.firstIndex(where: { $0.id == eventID }) else {
            throw LocalStoreError.eventNotFound
        }

        state.pottyEvents[index].isDeleted = true
        state.pottyEvents[index].updatedAt = .now
        state.pottyEvents[index].syncState = .pending
        state.pottyEvents[index].lastSyncError = nil

        try saveState(state)
        return state.pottyEvents[index]
    }

    public func dashboardSnapshot(for petID: UUID, now: Date = .now) throws -> DashboardSnapshot? {
        let state = try loadState()
        guard let pet = state.pets.first(where: { $0.id == petID && $0.isActive }) else { return nil }

        let petEvents = state.pottyEvents
            .filter { !$0.isDeleted && $0.petID == petID }
            .sorted { $0.occurredAt > $1.occurredAt }

        let lastPee = petEvents.first(where: { $0.eventType == .pee })?.occurredAt
        let lastPoo = petEvents.first(where: { $0.eventType == .poo })?.occurredAt

        let startOfDay = now.startOfDay()
        let todaysEvents = petEvents.filter { $0.occurredAt >= startOfDay && $0.occurredAt <= now }
        var daily = DailyCounts()
        for event in todaysEvents {
            switch event.eventType {
            case .pee:
                daily.pee += 1
            case .poo:
                daily.poo += 1
            case .accident:
                daily.accident += 1
            }
        }

        let reminderConfig = state.reminderConfigs.first(where: { $0.petID == petID }) ?? ReminderConfig(petID: petID)
        let recentIntervals = InsightsEngine.recentIntervalsMinutes(events: petEvents, petID: petID, type: .pee)
        let nextReminder = ReminderEngine.nextReminderDate(
            now: now,
            lastPottyAt: lastPee,
            ageWeeks: pet.ageWeeks,
            config: reminderConfig,
            recentIntervalsMinutes: recentIntervals
        )

        return DashboardSnapshot(
            petID: petID,
            minutesSinceLastPee: lastPee.map { now.minutesSince($0) },
            minutesSinceLastPoo: lastPoo.map { now.minutesSince($0) },
            todayCounts: daily,
            nextReminderAt: nextReminder
        )
    }

    public func pendingEvents(limit: Int = AppConstants.syncBatchSize) throws -> [PottyEventRecord] {
        let state = try loadState()
        return state.pottyEvents
            .filter { $0.syncState == .pending || $0.syncState == .failed }
            .sorted { $0.updatedAt < $1.updatedAt }
            .prefix(limit)
            .map { $0 }
    }

    public func markEventSyncState(
        eventID: UUID,
        syncState: SyncState,
        syncAttempts: Int? = nil,
        lastSyncError: String? = nil
    ) throws {
        var state = try loadState()
        guard let index = state.pottyEvents.firstIndex(where: { $0.id == eventID }) else {
            throw LocalStoreError.eventNotFound
        }

        state.pottyEvents[index].syncState = syncState
        state.pottyEvents[index].syncAttempts = syncAttempts ?? state.pottyEvents[index].syncAttempts
        state.pottyEvents[index].lastSyncError = lastSyncError
        state.pottyEvents[index].updatedAt = .now

        try saveState(state)
    }

    public func mergeRemoteEvents(_ remoteEvents: [PottyEventRecord]) throws {
        var state = try loadState()
        var byID = Dictionary(uniqueKeysWithValues: state.pottyEvents.map { ($0.id, $0) })

        for remote in remoteEvents {
            if let existing = byID[remote.id], existing.updatedAt > remote.updatedAt {
                continue
            }
            byID[remote.id] = remote
        }

        state.pottyEvents = Array(byID.values)
        state.lastSyncAt = .now
        try saveState(state)
    }

    public func setLastSyncDate(_ date: Date) throws {
        var state = try loadState()
        state.lastSyncAt = date
        try saveState(state)
    }

    public func clearAllLocalData() throws {
        cachedState = LocalStoreState()
        try saveState(LocalStoreState())
    }

    private func storeURL() -> URL {
        let fileManager = FileManager.default

        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroupID) {
            return groupURL.appendingPathComponent(AppConstants.storeFilename)
        }

        let fallback = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return fallback.appendingPathComponent(AppConstants.storeFilename)
    }

    private func loadState() throws -> LocalStoreState {
        if let cachedState {
            return cachedState
        }

        let url = storeURL()
        guard FileManager.default.fileExists(atPath: url.path) else {
            let empty = LocalStoreState()
            cachedState = empty
            return empty
        }

        let data = try Data(contentsOf: url)
        let decoded = try decoder.decode(LocalStoreState.self, from: data)
        cachedState = decoded
        return decoded
    }

    private func saveState(_ state: LocalStoreState) throws {
        let url = storeURL()
        let data = try encoder.encode(state)

        let directory = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        try data.write(to: url, options: [.atomic])
        cachedState = state
    }
}

public enum LocalStoreError: LocalizedError {
    case userNotConfigured
    case petNotFound
    case eventNotFound

    public var errorDescription: String? {
        switch self {
        case .userNotConfigured:
            return "User profile has not been set yet."
        case .petNotFound:
            return "Pet record not found."
        case .eventNotFound:
            return "Event record not found."
        }
    }
}
