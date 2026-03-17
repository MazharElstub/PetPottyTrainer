import Foundation

public actor PetLocalStore {
    public static let shared = PetLocalStore()

    private struct FileSignature: Equatable {
        let modificationTime: TimeInterval
        let fileSize: UInt64
        let fileIdentifier: UInt64?
    }

    private let decoder: JSONDecoder
    private let encoder: JSONEncoder
    private var cachedState: LocalStoreState?
    private var cachedFileSignature: FileSignature?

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
            state.knownUsers = []
            state.syncAnchors = SyncAnchorState()
        } else if let user {
            mergeKnownUsers([user], into: &state)
        }
        try saveState(state)
    }

    public func createHouseholdWithPet(
        householdName: String,
        petName: String,
        birthDate: Date,
        sex: PetSex,
        species: PetSpecies = .dog,
        breed: String,
        weightKg: Double?,
        householdID: UUID? = nil,
        petID: UUID? = nil
    ) throws -> (Household, PetProfile) {
        var state = try loadState()
        guard let user = state.user else {
            throw LocalStoreError.userNotConfigured
        }

        let household = Household(
            id: householdID ?? UUID(),
            name: householdName,
            billingOwnerUserID: user.id
        )
        let ownerMembership = HouseholdMember(householdID: household.id, userID: user.id, role: .admin)
        let pet = PetProfile(
            id: petID ?? UUID(),
            householdID: household.id,
            name: petName,
            birthDate: birthDate,
            sex: sex,
            species: species,
            breed: breed,
            weightKg: weightKg,
            trainingStartDate: .now,
            isActive: true
        )

        state.households.append(household)
        state.householdMembers.append(ownerMembership)
        state.pets.append(pet)
        mergeKnownUsers([user], into: &state)
        state.selectedPetID = pet.id
        provisionDefaultConfigs(for: pet, state: &state)

        try saveState(state)
        return (household, pet)
    }

    public func addPet(
        householdID: UUID,
        name: String,
        birthDate: Date,
        sex: PetSex,
        species: PetSpecies = .dog,
        breed: String,
        weightKg: Double?,
        petID: UUID? = nil
    ) throws -> PetProfile {
        var state = try loadState()
        let pet = PetProfile(
            id: petID ?? UUID(),
            householdID: householdID,
            name: name,
            birthDate: birthDate,
            sex: sex,
            species: species,
            breed: breed,
            weightKg: weightKg,
            trainingStartDate: .now,
            isActive: true
        )
        state.pets.append(pet)
        provisionDefaultConfigs(for: pet, state: &state)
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

        let previous = state.pets[index]
        var updatedPet = pet
        updatedPet.updatedAt = .now
        state.pets[index] = updatedPet

        if previous.species != updatedPet.species {
            if !updatedPet.careCapabilities.supportsReminderScheduling {
                state.reminderConfigs.removeAll { $0.petID == updatedPet.id }
            } else if !state.reminderConfigs.contains(where: { $0.petID == updatedPet.id }) {
                state.reminderConfigs.append(ReminderConfig(petID: updatedPet.id))
            }

            let supportedMetrics = Set(updatedPet.careCapabilities.statusMetrics)
            state.careStatusConfigs.removeAll { $0.petID == updatedPet.id && !supportedMetrics.contains($0.metricKey) }
            for metricKey in supportedMetrics where !state.careStatusConfigs.contains(where: { $0.petID == updatedPet.id && $0.metricKey == metricKey }) {
                state.careStatusConfigs.append(CareStatusConfig(petID: updatedPet.id, metricKey: metricKey))
            }
        }

        try saveState(state)
    }

    public func archivePet(_ petID: UUID) throws {
        var state = try loadState()
        guard let index = state.pets.firstIndex(where: { $0.id == petID }) else {
            throw LocalStoreError.petNotFound
        }
        state.pets[index].isActive = false
        state.pets[index].updatedAt = .now
        if state.selectedPetID == petID {
            state.selectedPetID = state.pets.first(where: { $0.isActive })?.id
        }
        try saveState(state)
    }

    public func restorePet(_ petID: UUID) throws {
        var state = try loadState()
        guard let index = state.pets.firstIndex(where: { $0.id == petID }) else {
            throw LocalStoreError.petNotFound
        }
        state.pets[index].isActive = true
        state.pets[index].updatedAt = .now
        if state.selectedPetID == nil {
            state.selectedPetID = petID
        }
        provisionDefaultConfigs(for: state.pets[index], state: &state)
        try saveState(state)
    }

    public func deletePet(_ petID: UUID) throws {
        var state = try loadState()
        guard state.pets.contains(where: { $0.id == petID }) else {
            throw LocalStoreError.petNotFound
        }

        state.pets.removeAll { $0.id == petID }
        state.reminderConfigs.removeAll { $0.petID == petID }
        state.careStatusConfigs.removeAll { $0.petID == petID }
        state.careEvents.removeAll { $0.petID == petID }
        state.careCoveragePeriods.removeAll { $0.petID == petID }

        if state.selectedPetID == petID {
            state.selectedPetID = state.pets.first(where: \.isActive)?.id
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

    public func households() throws -> [Household] {
        try loadState().households.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func householdMembers(for householdID: UUID) throws -> [HouseholdMember] {
        try loadState().householdMembers
            .filter { $0.householdID == householdID && $0.status == .active }
            .sorted { lhs, rhs in
                if lhs.role == rhs.role {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.role.canManageHousehold && !rhs.role.canManageHousehold
            }
    }

    public func invitations(for householdID: UUID, includeAccepted: Bool = false) throws -> [Invitation] {
        try loadState().invitations
            .filter { invitation in
                invitation.householdID == householdID && (includeAccepted || invitation.acceptedAt == nil)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    public func knownUser(for userID: UUID) throws -> UserProfile? {
        let state = try loadState()
        if state.user?.id == userID {
            return state.user
        }
        return state.knownUsers.first(where: { $0.id == userID })
    }

    public func knownUsers() throws -> [UserProfile] {
        try loadState().knownUsers
    }

    public func syncAnchors() throws -> SyncAnchorState {
        try loadState().syncAnchors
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

    public func careStatusConfigs(for petID: UUID) throws -> [CareStatusConfig] {
        let state = try loadState()
        return state.careStatusConfigs
            .filter { $0.petID == petID }
            .sorted { $0.metricKey.rawValue < $1.metricKey.rawValue }
    }

    public func careStatusConfig(for petID: UUID, metric: CareMetricKey) throws -> CareStatusConfig {
        let state = try loadState()
        return state.careStatusConfigs.first(where: { $0.petID == petID && $0.metricKey == metric })
            ?? CareStatusConfig(petID: petID, metricKey: metric)
    }

    public func upsertCareStatusConfig(_ config: CareStatusConfig) throws {
        var state = try loadState()
        if let index = state.careStatusConfigs.firstIndex(where: { $0.petID == config.petID && $0.metricKey == config.metricKey }) {
            state.careStatusConfigs[index] = config
        } else {
            state.careStatusConfigs.append(config)
        }
        try saveState(state)
    }

    public func careEvents(for petID: UUID, includeDeleted: Bool = false) throws -> [CareEventRecord] {
        let state = try loadState()
        let filtered = state.careEvents.filter { event in
            event.petID == petID && (includeDeleted || !event.isDeleted)
        }
        return filtered.sorted { $0.occurredAt > $1.occurredAt }
    }

    public func events(for petID: UUID, includeDeleted: Bool = false) throws -> [CareEventRecord] {
        try careEvents(for: petID, includeDeleted: includeDeleted)
    }

    public func careCoveragePeriods(for petID: UUID, includeDeleted: Bool = false) throws -> [CareCoveragePeriod] {
        let state = try loadState()
        let filtered = state.careCoveragePeriods.filter { period in
            period.petID == petID && (includeDeleted || !period.isDeleted)
        }
        return filtered.sorted { $0.startedAt > $1.startedAt }
    }

    public func household(for petID: UUID) throws -> Household? {
        let state = try loadState()
        guard let pet = state.pets.first(where: { $0.id == petID }) else { return nil }
        return state.households.first(where: { $0.id == pet.householdID })
    }

    public func logCareEvent(input: CareEventInput, userID: UUID) throws -> CareEventRecord {
        var state = try loadState()

        guard state.pets.contains(where: { $0.id == input.petID }) else {
            throw LocalStoreError.petNotFound
        }

        let now = Date()
        let event = CareEventRecord(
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

        state.careEvents.append(event)
        try saveState(state)
        return event
    }

    public func logEvent(input: CareEventInput, userID: UUID) throws -> CareEventRecord {
        try logCareEvent(input: input, userID: userID)
    }

    public func logCareCoverage(input: CareCoverageInput, userID: UUID) throws -> CareCoveragePeriod {
        var state = try loadState()
        guard let pet = state.pets.first(where: { $0.id == input.petID }) else {
            throw LocalStoreError.petNotFound
        }

        try validateCoverageInput(input, pet: pet, existing: state.careCoveragePeriods)

        let now = Date()
        let coverage = CareCoveragePeriod(
            petID: input.petID,
            householdID: input.householdID,
            createdByUserID: userID,
            category: input.category,
            startedAt: input.startedAt,
            endedAt: input.endedAt,
            note: input.note,
            isDeleted: false,
            createdAt: now,
            updatedAt: now,
            syncState: .pending,
            syncAttempts: 0,
            lastSyncError: nil
        )

        state.careCoveragePeriods.append(coverage)
        try saveState(state)
        return coverage
    }

    public func updateCareCoverage(
        periodID: UUID,
        category: CareCoverageCategory,
        startedAt: Date,
        endedAt: Date?,
        note: String
    ) throws -> CareCoveragePeriod {
        var state = try loadState()
        guard let index = state.careCoveragePeriods.firstIndex(where: { $0.id == periodID }) else {
            throw LocalStoreError.coverageNotFound
        }
        guard let pet = state.pets.first(where: { $0.id == state.careCoveragePeriods[index].petID }) else {
            throw LocalStoreError.petNotFound
        }

        let input = CareCoverageInput(
            petID: pet.id,
            householdID: state.careCoveragePeriods[index].householdID,
            category: category,
            startedAt: startedAt,
            endedAt: endedAt,
            note: note
        )
        try validateCoverageInput(input, pet: pet, existing: state.careCoveragePeriods, ignoring: periodID)

        state.careCoveragePeriods[index].category = category
        state.careCoveragePeriods[index].startedAt = startedAt
        state.careCoveragePeriods[index].endedAt = endedAt
        state.careCoveragePeriods[index].note = note
        state.careCoveragePeriods[index].updatedAt = .now
        state.careCoveragePeriods[index].syncState = .pending
        state.careCoveragePeriods[index].lastSyncError = nil

        try saveState(state)
        return state.careCoveragePeriods[index]
    }

    public func endActiveCareCoverage(for petID: UUID, endedAt: Date = .now) throws -> CareCoveragePeriod {
        var state = try loadState()
        guard let index = state.careCoveragePeriods.firstIndex(where: { period in
            period.petID == petID && !period.isDeleted && period.startedAt <= endedAt && (period.endedAt == nil || (period.endedAt ?? endedAt) > endedAt)
        }) else {
            throw LocalStoreError.coverageNotFound
        }

        guard endedAt > state.careCoveragePeriods[index].startedAt else {
            throw LocalStoreError.coverageInvalidRange
        }

        state.careCoveragePeriods[index].endedAt = endedAt
        state.careCoveragePeriods[index].updatedAt = .now
        state.careCoveragePeriods[index].syncState = .pending
        state.careCoveragePeriods[index].lastSyncError = nil

        try saveState(state)
        return state.careCoveragePeriods[index]
    }

    public func softDeleteCareCoverage(periodID: UUID) throws -> CareCoveragePeriod {
        var state = try loadState()
        guard let index = state.careCoveragePeriods.firstIndex(where: { $0.id == periodID }) else {
            throw LocalStoreError.coverageNotFound
        }

        state.careCoveragePeriods[index].isDeleted = true
        state.careCoveragePeriods[index].updatedAt = .now
        state.careCoveragePeriods[index].syncState = .pending
        state.careCoveragePeriods[index].lastSyncError = nil

        try saveState(state)
        return state.careCoveragePeriods[index]
    }

    public func updateCareEvent(
        eventID: UUID,
        eventType: CareEventType,
        occurredAt: Date,
        note: String
    ) throws -> CareEventRecord {
        var state = try loadState()

        guard let index = state.careEvents.firstIndex(where: { $0.id == eventID }) else {
            throw LocalStoreError.eventNotFound
        }

        state.careEvents[index].eventType = eventType
        state.careEvents[index].occurredAt = occurredAt
        state.careEvents[index].note = note
        state.careEvents[index].updatedAt = .now
        state.careEvents[index].syncState = .pending
        state.careEvents[index].lastSyncError = nil

        try saveState(state)
        return state.careEvents[index]
    }

    public func updateEvent(
        eventID: UUID,
        eventType: CareEventType,
        occurredAt: Date,
        note: String
    ) throws -> CareEventRecord {
        try updateCareEvent(eventID: eventID, eventType: eventType, occurredAt: occurredAt, note: note)
    }

    public func softDeleteCareEvent(eventID: UUID) throws -> CareEventRecord {
        var state = try loadState()

        guard let index = state.careEvents.firstIndex(where: { $0.id == eventID }) else {
            throw LocalStoreError.eventNotFound
        }

        state.careEvents[index].isDeleted = true
        state.careEvents[index].updatedAt = .now
        state.careEvents[index].syncState = .pending
        state.careEvents[index].lastSyncError = nil

        try saveState(state)
        return state.careEvents[index]
    }

    public func softDeleteEvent(eventID: UUID) throws -> CareEventRecord {
        try softDeleteCareEvent(eventID: eventID)
    }

    public func dashboardSnapshot(for petID: UUID, now: Date = .now) throws -> DashboardSnapshot? {
        let state = try loadState()
        guard let pet = state.pets.first(where: { $0.id == petID && $0.isActive }) else { return nil }

        let petEvents = state.careEvents
            .filter { !$0.isDeleted && $0.petID == petID }
            .sorted { $0.occurredAt > $1.occurredAt }
        let petCoveragePeriods = state.careCoveragePeriods
            .filter { !$0.isDeleted && $0.petID == petID }
            .sorted { $0.startedAt > $1.startedAt }

        let lastPee = petEvents.first(where: { $0.eventType == .pee })?.occurredAt
        let lastPoo = petEvents.first(where: { $0.eventType == .poo })?.occurredAt
        let lastAccident = petEvents.first(where: { $0.eventType == .accident })?.occurredAt
        let lastLitterClean = petEvents.first(where: { $0.eventType == .litterClean })?.occurredAt
        let activeCoveragePeriod = pet.careCapabilities.supportsCoverageTracking
            ? CareCoverageEngine.activePeriod(in: petCoveragePeriods, now: now)
            : nil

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
            case .litterClean:
                daily.litterClean += 1
            }
        }

        let nextReminder: Date?
        let nextPeeCriticalAt: Date?
        let nextPooCriticalAt: Date?
        let observedMinutesSinceLastPee = pet.careCapabilities.supportsCoverageTracking
            ? lastPee.map { CareCoverageEngine.observedMinutes(between: $0, and: now, excluding: petCoveragePeriods) }
            : lastPee.map { now.minutesSince($0) }
        let observedMinutesSinceLastPoo = pet.careCapabilities.supportsCoverageTracking
            ? lastPoo.map { CareCoverageEngine.observedMinutes(between: $0, and: now, excluding: petCoveragePeriods) }
            : lastPoo.map { now.minutesSince($0) }
        if pet.careCapabilities.supportsReminderScheduling {
            let reminderConfig = state.reminderConfigs.first(where: { $0.petID == petID }) ?? ReminderConfig(petID: petID)
            let peeStatusConfig = state.careStatusConfigs.first(where: { $0.petID == petID && $0.metricKey == .pee }) ?? CareStatusConfig(petID: petID, metricKey: .pee)
            let pooStatusConfig = state.careStatusConfigs.first(where: { $0.petID == petID && $0.metricKey == .poo }) ?? CareStatusConfig(petID: petID, metricKey: .poo)
            let recentIntervals = InsightsEngine.recentIntervalsMinutes(
                events: petEvents,
                coveragePeriods: petCoveragePeriods,
                petID: petID,
                type: .pee
            )
            nextReminder = ReminderEngine.nextReminderDate(
                now: now,
                lastPottyAt: lastPee,
                ageWeeks: pet.ageWeeks,
                config: reminderConfig,
                recentIntervalsMinutes: recentIntervals,
                coveragePeriods: petCoveragePeriods
            )
            nextPeeCriticalAt = ReminderEngine.nextStatusAlertDate(
                now: now,
                lastEventAt: lastPee,
                thresholdMinutes: peeStatusConfig.thresholds.normalized().criticalMinutes,
                coveragePeriods: petCoveragePeriods
            )
            .flatMap { peeStatusConfig.notificationsEnabled ? $0 : nil }
            nextPooCriticalAt = ReminderEngine.nextStatusAlertDate(
                now: now,
                lastEventAt: lastPoo,
                thresholdMinutes: pooStatusConfig.thresholds.normalized().criticalMinutes,
                coveragePeriods: petCoveragePeriods
            )
            .flatMap { pooStatusConfig.notificationsEnabled ? $0 : nil }
        } else {
            nextReminder = nil
            nextPeeCriticalAt = nil
            nextPooCriticalAt = nil
        }

        return DashboardSnapshot(
            petID: petID,
            minutesSinceLastPee: lastPee.map { now.minutesSince($0) },
            minutesSinceLastPoo: lastPoo.map { now.minutesSince($0) },
            minutesSinceLastAccident: lastAccident.map { now.minutesSince($0) },
            minutesSinceLastLitterClean: lastLitterClean.map { now.minutesSince($0) },
            observedMinutesSinceLastPee: observedMinutesSinceLastPee,
            observedMinutesSinceLastPoo: observedMinutesSinceLastPoo,
            lastPeeAt: lastPee,
            lastPooAt: lastPoo,
            lastAccidentAt: lastAccident,
            lastLitterCleanAt: lastLitterClean,
            activeCoveragePeriod: activeCoveragePeriod,
            todayCounts: daily,
            nextReminderAt: nextReminder,
            nextPeeCriticalAt: nextPeeCriticalAt,
            nextPooCriticalAt: nextPooCriticalAt
        )
    }

    public func pendingEvents(limit: Int = AppConstants.syncBatchSize) throws -> [CareEventRecord] {
        let state = try loadState()
        return state.careEvents
            .filter { $0.syncState == .pending || $0.syncState == .failed }
            .sorted { $0.updatedAt < $1.updatedAt }
            .prefix(limit)
            .map { $0 }
    }

    public func pendingCoveragePeriods(limit: Int = AppConstants.syncBatchSize) throws -> [CareCoveragePeriod] {
        let state = try loadState()
        return state.careCoveragePeriods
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
        guard let index = state.careEvents.firstIndex(where: { $0.id == eventID }) else {
            throw LocalStoreError.eventNotFound
        }

        state.careEvents[index].syncState = syncState
        state.careEvents[index].syncAttempts = syncAttempts ?? state.careEvents[index].syncAttempts
        state.careEvents[index].lastSyncError = lastSyncError
        state.careEvents[index].updatedAt = .now

        try saveState(state)
    }

    public func markCoverageSyncState(
        periodID: UUID,
        syncState: SyncState,
        syncAttempts: Int? = nil,
        lastSyncError: String? = nil
    ) throws {
        var state = try loadState()
        guard let index = state.careCoveragePeriods.firstIndex(where: { $0.id == periodID }) else {
            throw LocalStoreError.coverageNotFound
        }

        state.careCoveragePeriods[index].syncState = syncState
        state.careCoveragePeriods[index].syncAttempts = syncAttempts ?? state.careCoveragePeriods[index].syncAttempts
        state.careCoveragePeriods[index].lastSyncError = lastSyncError
        state.careCoveragePeriods[index].updatedAt = .now

        try saveState(state)
    }

    public func mergeRemoteEvents(_ remoteEvents: [CareEventRecord]) throws {
        var state = try loadState()
        var byID = Dictionary(uniqueKeysWithValues: state.careEvents.map { ($0.id, $0) })

        for remote in remoteEvents {
            if let existing = byID[remote.id], existing.updatedAt > remote.updatedAt {
                continue
            }
            byID[remote.id] = remote
        }

        state.careEvents = Array(byID.values)
        state.lastSyncAt = .now
        if let latestUpdatedAt = remoteEvents.map(\.updatedAt).max() {
            state.syncAnchors.careEventsUpdatedAt = max(latestUpdatedAt, state.syncAnchors.careEventsUpdatedAt ?? .distantPast)
        }
        try saveState(state)
    }

    public func mergeRemoteCoveragePeriods(_ remoteCoveragePeriods: [CareCoveragePeriod]) throws {
        var state = try loadState()
        var byID = Dictionary(uniqueKeysWithValues: state.careCoveragePeriods.map { ($0.id, $0) })

        for remote in remoteCoveragePeriods {
            if let existing = byID[remote.id], existing.updatedAt > remote.updatedAt {
                continue
            }
            byID[remote.id] = remote
        }

        state.careCoveragePeriods = Array(byID.values)
        state.lastSyncAt = .now
        if let latestUpdatedAt = remoteCoveragePeriods.map(\.updatedAt).max() {
            state.syncAnchors.careCoverageUpdatedAt = max(latestUpdatedAt, state.syncAnchors.careCoverageUpdatedAt ?? .distantPast)
        }
        try saveState(state)
    }

    public func replaceRemoteHouseholdData(
        users: [UserProfile],
        households: [Household],
        householdMembers: [HouseholdMember],
        pets: [PetProfile],
        reminderConfigs: [ReminderConfig],
        careStatusConfigs: [CareStatusConfig],
        invitations: [Invitation]
    ) throws {
        var state = try loadState()
        let householdIDs = Set(households.map(\.id))
        let petIDs = Set(pets.map(\.id))

        state.households = households
        state.householdMembers = householdMembers
        state.pets = pets
        state.reminderConfigs = reminderConfigs.filter { petIDs.contains($0.petID) }
        state.careStatusConfigs = careStatusConfigs.filter { petIDs.contains($0.petID) }
        state.invitations = invitations.filter { householdIDs.contains($0.householdID) }
        state.careEvents = state.careEvents.filter { householdIDs.contains($0.householdID) }
        state.careCoveragePeriods = state.careCoveragePeriods.filter { householdIDs.contains($0.householdID) }
        var mergedUsers = users
        if let localUser = state.user {
            if let index = mergedUsers.firstIndex(where: { $0.id == localUser.id }) {
                let remoteUser = mergedUsers[index]
                let resolvedUser = UserProfile(
                    id: localUser.id,
                    email: remoteUser.email.isEmpty ? localUser.email : remoteUser.email,
                    displayName: remoteUser.displayName.isEmpty ? localUser.displayName : remoteUser.displayName,
                    createdAt: min(localUser.createdAt, remoteUser.createdAt)
                )
                state.user = resolvedUser
                mergedUsers[index] = resolvedUser
            } else {
                mergedUsers.append(localUser)
            }
        }
        mergeKnownUsers(mergedUsers, into: &state)

        if let selectedPetID = state.selectedPetID,
           !state.pets.contains(where: { $0.id == selectedPetID && $0.isActive }) {
            state.selectedPetID = state.pets.first(where: \.isActive)?.id
        } else if state.selectedPetID == nil {
            state.selectedPetID = state.pets.first(where: \.isActive)?.id
        }

        state.lastSyncAt = .now
        try saveState(state)
    }

    public func setSyncAnchors(_ anchors: SyncAnchorState) throws {
        var state = try loadState()
        state.syncAnchors = anchors
        try saveState(state)
    }

    public func setLastSyncDate(_ date: Date) throws {
        var state = try loadState()
        state.lastSyncAt = date
        try saveState(state)
    }

    public func clearAllLocalData() throws {
        cachedState = LocalStoreState()
        cachedFileSignature = nil
        try saveState(LocalStoreState())
    }

    private func provisionDefaultConfigs(for pet: PetProfile, state: inout LocalStoreState) {
        if pet.careCapabilities.supportsReminderScheduling && !state.reminderConfigs.contains(where: { $0.petID == pet.id }) {
            state.reminderConfigs.append(ReminderConfig(petID: pet.id))
        }

        for metricKey in pet.careCapabilities.statusMetrics where !state.careStatusConfigs.contains(where: { $0.petID == pet.id && $0.metricKey == metricKey }) {
            state.careStatusConfigs.append(CareStatusConfig(petID: pet.id, metricKey: metricKey))
        }
    }

    private func mergeKnownUsers(_ users: [UserProfile], into state: inout LocalStoreState) {
        var byID = Dictionary(uniqueKeysWithValues: state.knownUsers.map { ($0.id, $0) })
        for user in users where !user.email.isEmpty || !user.displayName.isEmpty {
            if let existing = byID[user.id] {
                let preferredEmail = user.email.isEmpty ? existing.email : user.email
                let preferredDisplayName = user.displayName.isEmpty ? existing.displayName : user.displayName
                byID[user.id] = UserProfile(
                    id: user.id,
                    email: preferredEmail,
                    displayName: preferredDisplayName,
                    createdAt: min(existing.createdAt, user.createdAt)
                )
            } else {
                byID[user.id] = user
            }
        }
        state.knownUsers = Array(byID.values).sorted { lhs, rhs in
            if lhs.displayName == rhs.displayName {
                return lhs.email.localizedCaseInsensitiveCompare(rhs.email) == .orderedAscending
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    private func validateCoverageInput(
        _ input: CareCoverageInput,
        pet: PetProfile,
        existing: [CareCoveragePeriod],
        ignoring periodID: UUID? = nil
    ) throws {
        guard pet.species == .dog, pet.careCapabilities.supportsCoverageTracking else {
            throw LocalStoreError.coverageUnsupported
        }

        if let endedAt = input.endedAt, endedAt <= input.startedAt {
            throw LocalStoreError.coverageInvalidRange
        }

        if input.category == .other && input.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw LocalStoreError.coverageRequiresNote
        }

        let existingForPet = existing.filter { period in
            period.petID == input.petID && !period.isDeleted && period.id != periodID
        }

        if input.endedAt == nil && existingForPet.contains(where: { $0.endedAt == nil }) {
            throw LocalStoreError.coverageAlreadyActive
        }

        let candidateEnd = input.endedAt ?? .distantFuture
        let overlaps = existingForPet.contains { period in
            let existingEnd = period.endedAt ?? .distantFuture
            return input.startedAt < existingEnd && candidateEnd > period.startedAt
        }
        if overlaps {
            throw LocalStoreError.coverageOverlapsExisting
        }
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
        let url = storeURL()
        let fileExists = FileManager.default.fileExists(atPath: url.path)

        if let cachedState {
            guard fileExists else {
                self.cachedState = nil
                self.cachedFileSignature = nil
                return LocalStoreState()
            }

            let diskSignature = fileSignature(at: url)
            if diskSignature == cachedFileSignature {
                return cachedState
            }
        }

        guard fileExists else {
            let empty = LocalStoreState()
            cachedState = empty
            cachedFileSignature = nil
            return empty
        }

        let data = try Data(contentsOf: url)
        let decoded = try decoder.decode(LocalStoreState.self, from: data)
        cachedState = decoded
        cachedFileSignature = fileSignature(at: url)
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
        cachedFileSignature = fileSignature(at: url)
    }

    private func fileSignature(at url: URL) -> FileSignature? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return nil
        }
        guard let modifiedAt = attributes[.modificationDate] as? Date else {
            return nil
        }
        let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        let fileIdentifier = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
        return FileSignature(
            modificationTime: modifiedAt.timeIntervalSince1970,
            fileSize: size,
            fileIdentifier: fileIdentifier
        )
    }
}

public enum LocalStoreError: LocalizedError {
    case userNotConfigured
    case petNotFound
    case eventNotFound
    case coverageNotFound
    case coverageUnsupported
    case coverageInvalidRange
    case coverageOverlapsExisting
    case coverageAlreadyActive
    case coverageRequiresNote

    public var errorDescription: String? {
        switch self {
        case .userNotConfigured:
            return "User profile has not been set yet."
        case .petNotFound:
            return "Pet record not found."
        case .eventNotFound:
            return "Event record not found."
        case .coverageNotFound:
            return "Away-time record not found."
        case .coverageUnsupported:
            return "Away time is only available for dogs in this version."
        case .coverageInvalidRange:
            return "End time must be after the start time."
        case .coverageOverlapsExisting:
            return "This away-time period overlaps an existing one."
        case .coverageAlreadyActive:
            return "End the active away-time period before starting another."
        case .coverageRequiresNote:
            return "Add a short note when using Other."
        }
    }
}
