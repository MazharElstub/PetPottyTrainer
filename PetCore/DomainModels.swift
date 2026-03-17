import Foundation

public enum HouseholdRole: String, Codable, CaseIterable, Sendable {
    case admin
    case logger
    case viewer

    public var displayTitle: String {
        switch self {
        case .admin:
            return "Admin"
        case .logger:
            return "Logger"
        case .viewer:
            return "Viewer"
        }
    }

    public var canManageHousehold: Bool {
        self == .admin
    }

    public var canLogCare: Bool {
        switch self {
        case .admin, .logger:
            return true
        case .viewer:
            return false
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        switch rawValue {
        case "admin", "owner":
            self = .admin
        case "logger", "caregiver":
            self = .logger
        case "viewer":
            self = .viewer
        default:
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown household role: \(rawValue)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum MembershipStatus: String, Codable, CaseIterable, Sendable {
    case active
    case invited
    case removed
}

public struct UserProfile: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var email: String
    public var displayName: String
    public var createdAt: Date

    public init(id: UUID, email: String, displayName: String, createdAt: Date = .now) {
        self.id = id
        self.email = email
        self.displayName = displayName
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case email
        case displayName
        case display_name
        case createdAt
        case created_at
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        let decodedDisplayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        let decodedLegacyDisplayName = try container.decodeIfPresent(String.self, forKey: .display_name)
        displayName = decodedDisplayName ?? decodedLegacyDisplayName ?? ""
        let decodedCreatedAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        let decodedLegacyCreatedAt = try container.decodeIfPresent(Date.self, forKey: .created_at)
        createdAt = decodedCreatedAt ?? decodedLegacyCreatedAt ?? .now
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(email, forKey: .email)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(createdAt, forKey: .createdAt)
    }
}

public struct Household: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var billingOwnerUserID: UUID
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        billingOwnerUserID: UUID,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.billingOwnerUserID = billingOwnerUserID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    @available(*, deprecated, renamed: "billingOwnerUserID")
    public var ownerUserID: UUID {
        get { billingOwnerUserID }
        set { billingOwnerUserID = newValue }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case billingOwnerUserID
        case billing_owner_user_id
        case ownerUserID
        case owner_user_id
        case createdAt
        case created_at
        case updatedAt
        case updated_at
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        if let decodedBillingOwner = try container.decodeIfPresent(UUID.self, forKey: .billingOwnerUserID) {
            billingOwnerUserID = decodedBillingOwner
        } else if let decodedLegacyBillingOwner = try container.decodeIfPresent(UUID.self, forKey: .billing_owner_user_id) {
            billingOwnerUserID = decodedLegacyBillingOwner
        } else if let decodedOwner = try container.decodeIfPresent(UUID.self, forKey: .ownerUserID) {
            billingOwnerUserID = decodedOwner
        } else {
            billingOwnerUserID = try container.decode(UUID.self, forKey: .owner_user_id)
        }
        let decodedCreatedAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        let decodedLegacyCreatedAt = try container.decodeIfPresent(Date.self, forKey: .created_at)
        createdAt = decodedCreatedAt ?? decodedLegacyCreatedAt ?? .now
        let decodedUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        let decodedLegacyUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updated_at)
        updatedAt = decodedUpdatedAt ?? decodedLegacyUpdatedAt ?? createdAt
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(billingOwnerUserID, forKey: .billingOwnerUserID)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

public struct HouseholdMember: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var householdID: UUID
    public var userID: UUID
    public var role: HouseholdRole
    public var status: MembershipStatus
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        householdID: UUID,
        userID: UUID,
        role: HouseholdRole,
        status: MembershipStatus = .active,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.householdID = householdID
        self.userID = userID
        self.role = role
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case householdID
        case household_id
        case userID
        case user_id
        case role
        case status
        case createdAt
        case created_at
        case updatedAt
        case updated_at
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        if let decodedHouseholdID = try container.decodeIfPresent(UUID.self, forKey: .householdID) {
            householdID = decodedHouseholdID
        } else {
            householdID = try container.decode(UUID.self, forKey: .household_id)
        }
        if let decodedUserID = try container.decodeIfPresent(UUID.self, forKey: .userID) {
            userID = decodedUserID
        } else {
            userID = try container.decode(UUID.self, forKey: .user_id)
        }
        role = try container.decode(HouseholdRole.self, forKey: .role)
        status = try container.decodeIfPresent(MembershipStatus.self, forKey: .status) ?? .active
        let decodedCreatedAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        let decodedLegacyCreatedAt = try container.decodeIfPresent(Date.self, forKey: .created_at)
        createdAt = decodedCreatedAt ?? decodedLegacyCreatedAt ?? .now
        let decodedUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        let decodedLegacyUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updated_at)
        updatedAt = decodedUpdatedAt ?? decodedLegacyUpdatedAt ?? createdAt
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(householdID, forKey: .householdID)
        try container.encode(userID, forKey: .userID)
        try container.encode(role, forKey: .role)
        try container.encode(status, forKey: .status)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

public enum PetSex: String, Codable, CaseIterable, Sendable {
    case female
    case male
    case unknown
}

public enum PetSpecies: String, Codable, CaseIterable, Sendable {
    case dog
    case cat
    case other

    public var displayName: String {
        rawValue.capitalized
    }
}

public struct PetProfile: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var householdID: UUID
    public var name: String
    public var profileImagePath: String?
    public var birthDate: Date
    public var sex: PetSex
    public var species: PetSpecies
    public var showsAccidentTimeline: Bool
    public var breed: String
    public var weightKg: Double?
    public var trainingStartDate: Date
    public var isActive: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        householdID: UUID,
        name: String,
        profileImagePath: String? = nil,
        birthDate: Date,
        sex: PetSex,
        species: PetSpecies = .dog,
        showsAccidentTimeline: Bool? = nil,
        breed: String,
        weightKg: Double? = nil,
        trainingStartDate: Date = .now,
        isActive: Bool = true,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.householdID = householdID
        self.name = name
        self.profileImagePath = profileImagePath
        self.birthDate = birthDate
        self.sex = sex
        self.species = species
        self.showsAccidentTimeline = showsAccidentTimeline ?? (species == .dog)
        self.breed = breed
        self.weightKg = weightKg
        self.trainingStartDate = trainingStartDate
        self.isActive = isActive
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var ageWeeks: Int {
        let seconds = max(0, Date().timeIntervalSince(birthDate))
        return Int(seconds / (7 * 24 * 3600))
    }

    public var ageMonthsApprox: Int {
        max(1, ageWeeks / 4)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case householdID
        case household_id
        case name
        case profileImagePath
        case profile_image_path
        case birthDate
        case birth_date
        case sex
        case species
        case showsAccidentTimeline
        case shows_accident_timeline
        case breed
        case weightKg
        case weight_kg
        case trainingStartDate
        case training_start_date
        case isActive
        case is_active
        case createdAt
        case created_at
        case updatedAt
        case updated_at
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        if let decodedHouseholdID = try container.decodeIfPresent(UUID.self, forKey: .householdID) {
            householdID = decodedHouseholdID
        } else {
            householdID = try container.decode(UUID.self, forKey: .household_id)
        }
        name = try container.decode(String.self, forKey: .name)
        let decodedProfileImagePath = try container.decodeIfPresent(String.self, forKey: .profileImagePath)
        let decodedLegacyProfileImagePath = try container.decodeIfPresent(String.self, forKey: .profile_image_path)
        profileImagePath = decodedProfileImagePath ?? decodedLegacyProfileImagePath
        if let decodedBirthDate = try container.decodeIfPresent(Date.self, forKey: .birthDate) {
            birthDate = decodedBirthDate
        } else {
            birthDate = try container.decode(Date.self, forKey: .birth_date)
        }
        sex = try container.decodeIfPresent(PetSex.self, forKey: .sex) ?? .unknown
        species = try container.decodeIfPresent(PetSpecies.self, forKey: .species) ?? .dog
        let decodedShowsAccidentTimeline = try container.decodeIfPresent(Bool.self, forKey: .showsAccidentTimeline)
        let decodedLegacyShowsAccidentTimeline = try container.decodeIfPresent(Bool.self, forKey: .shows_accident_timeline)
        showsAccidentTimeline = decodedShowsAccidentTimeline ?? decodedLegacyShowsAccidentTimeline ?? (species == .dog)
        breed = try container.decodeIfPresent(String.self, forKey: .breed) ?? ""
        let decodedWeight = try container.decodeIfPresent(Double.self, forKey: .weightKg)
        let decodedLegacyWeight = try container.decodeIfPresent(Double.self, forKey: .weight_kg)
        weightKg = decodedWeight ?? decodedLegacyWeight
        let decodedTrainingStart = try container.decodeIfPresent(Date.self, forKey: .trainingStartDate)
        let decodedLegacyTrainingStart = try container.decodeIfPresent(Date.self, forKey: .training_start_date)
        trainingStartDate = decodedTrainingStart ?? decodedLegacyTrainingStart ?? .now
        let decodedIsActive = try container.decodeIfPresent(Bool.self, forKey: .isActive)
        let decodedLegacyIsActive = try container.decodeIfPresent(Bool.self, forKey: .is_active)
        isActive = decodedIsActive ?? decodedLegacyIsActive ?? true
        let decodedCreatedAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        let decodedLegacyCreatedAt = try container.decodeIfPresent(Date.self, forKey: .created_at)
        createdAt = decodedCreatedAt ?? decodedLegacyCreatedAt ?? .now
        let decodedUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        let decodedLegacyUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updated_at)
        updatedAt = decodedUpdatedAt ?? decodedLegacyUpdatedAt ?? createdAt
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(householdID, forKey: .householdID)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(profileImagePath, forKey: .profileImagePath)
        try container.encode(birthDate, forKey: .birthDate)
        try container.encode(sex, forKey: .sex)
        try container.encode(species, forKey: .species)
        try container.encode(showsAccidentTimeline, forKey: .showsAccidentTimeline)
        try container.encode(breed, forKey: .breed)
        try container.encodeIfPresent(weightKg, forKey: .weightKg)
        try container.encode(trainingStartDate, forKey: .trainingStartDate)
        try container.encode(isActive, forKey: .isActive)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

public enum CareEventType: String, Codable, CaseIterable, Sendable {
    case pee
    case poo
    case accident
    case litterClean

    public var displayName: String {
        switch self {
        case .pee:
            return "Pee"
        case .poo:
            return "Poo"
        case .accident:
            return "Accident"
        case .litterClean:
            return "Litter Clean"
        }
    }

    public var metricKey: CareMetricKey? {
        switch self {
        case .pee:
            return .pee
        case .poo:
            return .poo
        case .litterClean:
            return .litterClean
        case .accident:
            return nil
        }
    }

    public var systemImage: String {
        switch self {
        case .pee:
            return "drop.fill"
        case .poo:
            return "leaf.fill"
        case .accident:
            return "exclamationmark.triangle.fill"
        case .litterClean:
            return "sparkles"
        }
    }
}

public enum CareEventSource: String, Codable, CaseIterable, Sendable {
    case app
    case widget
}

public enum SyncState: String, Codable, CaseIterable, Sendable {
    case pending
    case syncing
    case synced
    case failed
}

public struct CareEventInput: Codable, Hashable, Sendable {
    public var petID: UUID
    public var householdID: UUID
    public var eventType: CareEventType
    public var occurredAt: Date
    public var source: CareEventSource
    public var note: String

    public init(
        petID: UUID,
        householdID: UUID,
        eventType: CareEventType,
        occurredAt: Date = .now,
        source: CareEventSource,
        note: String = ""
    ) {
        self.petID = petID
        self.householdID = householdID
        self.eventType = eventType
        self.occurredAt = occurredAt
        self.source = source
        self.note = note
    }
}

public struct CareEventRecord: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var petID: UUID
    public var householdID: UUID
    public var createdByUserID: UUID
    public var eventType: CareEventType
    public var occurredAt: Date
    public var source: CareEventSource
    public var note: String
    public var isDeleted: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var syncState: SyncState
    public var syncAttempts: Int
    public var lastSyncError: String?

    public init(
        id: UUID = UUID(),
        petID: UUID,
        householdID: UUID,
        createdByUserID: UUID,
        eventType: CareEventType,
        occurredAt: Date,
        source: CareEventSource,
        note: String = "",
        isDeleted: Bool = false,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        syncState: SyncState = .pending,
        syncAttempts: Int = 0,
        lastSyncError: String? = nil
    ) {
        self.id = id
        self.petID = petID
        self.householdID = householdID
        self.createdByUserID = createdByUserID
        self.eventType = eventType
        self.occurredAt = occurredAt
        self.source = source
        self.note = note
        self.isDeleted = isDeleted
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.syncState = syncState
        self.syncAttempts = syncAttempts
        self.lastSyncError = lastSyncError
    }
}

public enum CareCoverageCategory: String, Codable, CaseIterable, Sendable {
    case longWalk
    case parkVisit
    case withFriend
    case doggyDayCare
    case other

    public var displayName: String {
        switch self {
        case .longWalk:
            return "Long Walk"
        case .parkVisit:
            return "Park Visit"
        case .withFriend:
            return "With a Friend"
        case .doggyDayCare:
            return "Doggy Day Care"
        case .other:
            return "Other"
        }
    }

    public var shortDisplayName: String {
        switch self {
        case .longWalk:
            return "Walk"
        case .parkVisit:
            return "Park"
        case .withFriend:
            return "Friend"
        case .doggyDayCare:
            return "Day Care"
        case .other:
            return "Other"
        }
    }

    public var systemImage: String {
        switch self {
        case .longWalk:
            return "figure.walk"
        case .parkVisit:
            return "tree.fill"
        case .withFriend:
            return "person.2.fill"
        case .doggyDayCare:
            return "building.2.fill"
        case .other:
            return "ellipsis.circle.fill"
        }
    }
}

public struct CareCoverageInput: Codable, Hashable, Sendable {
    public var petID: UUID
    public var householdID: UUID
    public var category: CareCoverageCategory
    public var startedAt: Date
    public var endedAt: Date?
    public var note: String

    public init(
        petID: UUID,
        householdID: UUID,
        category: CareCoverageCategory,
        startedAt: Date,
        endedAt: Date? = nil,
        note: String = ""
    ) {
        self.petID = petID
        self.householdID = householdID
        self.category = category
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.note = note
    }
}

public struct CareCoveragePeriod: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var petID: UUID
    public var householdID: UUID
    public var createdByUserID: UUID
    public var category: CareCoverageCategory
    public var startedAt: Date
    public var endedAt: Date?
    public var note: String
    public var isDeleted: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var syncState: SyncState
    public var syncAttempts: Int
    public var lastSyncError: String?

    public init(
        id: UUID = UUID(),
        petID: UUID,
        householdID: UUID,
        createdByUserID: UUID,
        category: CareCoverageCategory,
        startedAt: Date,
        endedAt: Date? = nil,
        note: String = "",
        isDeleted: Bool = false,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        syncState: SyncState = .pending,
        syncAttempts: Int = 0,
        lastSyncError: String? = nil
    ) {
        self.id = id
        self.petID = petID
        self.householdID = householdID
        self.createdByUserID = createdByUserID
        self.category = category
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.note = note
        self.isDeleted = isDeleted
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.syncState = syncState
        self.syncAttempts = syncAttempts
        self.lastSyncError = lastSyncError
    }
}

public enum ReminderMode: String, Codable, CaseIterable, Sendable {
    case smart
    case manual
}

public enum CareMetricKey: String, Codable, CaseIterable, Sendable {
    case pee
    case poo
    case litterClean

    public var displayName: String {
        switch self {
        case .pee:
            return "Pee"
        case .poo:
            return "Poo"
        case .litterClean:
            return "Litter Clean"
        }
    }
}

public struct CareStatusThresholds: Codable, Hashable, Sendable {
    public var warningMinutes: Int
    public var criticalMinutes: Int

    public init(warningMinutes: Int, criticalMinutes: Int) {
        self.warningMinutes = warningMinutes
        self.criticalMinutes = criticalMinutes
    }

    public func normalized(minimumGapMinutes: Int = 5) -> CareStatusThresholds {
        let normalizedWarning = max(1, warningMinutes)
        let normalizedCritical = max(normalizedWarning + max(1, minimumGapMinutes), criticalMinutes)
        return CareStatusThresholds(warningMinutes: normalizedWarning, criticalMinutes: normalizedCritical)
    }
}

public struct ReminderConfig: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var petID: UUID
    public var mode: ReminderMode
    public var manualIntervalMinutes: Int?
    public var quietHoursStartMinutes: Int
    public var quietHoursEndMinutes: Int
    public var enabled: Bool
    public var updatedAt: Date

    var legacyStatusConfigs: [CareStatusConfig] = []

    public init(
        id: UUID = UUID(),
        petID: UUID,
        mode: ReminderMode = .smart,
        manualIntervalMinutes: Int? = nil,
        quietHoursStartMinutes: Int = AppConstants.defaultQuietHoursStartMinutes,
        quietHoursEndMinutes: Int = AppConstants.defaultQuietHoursEndMinutes,
        enabled: Bool = true,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.petID = petID
        self.mode = mode
        self.manualIntervalMinutes = manualIntervalMinutes
        self.quietHoursStartMinutes = quietHoursStartMinutes
        self.quietHoursEndMinutes = quietHoursEndMinutes
        self.enabled = enabled
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case petID
        case pet_id
        case mode
        case manualIntervalMinutes
        case manual_interval_minutes
        case quietHoursStartMinutes
        case quiet_hours_start
        case quietHoursEndMinutes
        case quiet_hours_end
        case enabled
        case updatedAt
        case updated_at
        case peeWarningMinutes
        case peeCriticalMinutes
        case pooWarningMinutes
        case pooCriticalMinutes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        if let decodedPetID = try container.decodeIfPresent(UUID.self, forKey: .petID) {
            petID = decodedPetID
        } else {
            petID = try container.decode(UUID.self, forKey: .pet_id)
        }
        mode = try container.decodeIfPresent(ReminderMode.self, forKey: .mode) ?? .smart
        let decodedManualInterval = try container.decodeIfPresent(Int.self, forKey: .manualIntervalMinutes)
        let decodedLegacyManualInterval = try container.decodeIfPresent(Int.self, forKey: .manual_interval_minutes)
        manualIntervalMinutes = decodedManualInterval ?? decodedLegacyManualInterval
        let decodedQuietStart = try container.decodeIfPresent(Int.self, forKey: .quietHoursStartMinutes)
        let decodedLegacyQuietStart = try container.decodeIfPresent(String.self, forKey: .quiet_hours_start)
        quietHoursStartMinutes = decodedQuietStart
            ?? Self.minutes(from: decodedLegacyQuietStart)
            ?? AppConstants.defaultQuietHoursStartMinutes
        let decodedQuietEnd = try container.decodeIfPresent(Int.self, forKey: .quietHoursEndMinutes)
        let decodedLegacyQuietEnd = try container.decodeIfPresent(String.self, forKey: .quiet_hours_end)
        quietHoursEndMinutes = decodedQuietEnd
            ?? Self.minutes(from: decodedLegacyQuietEnd)
            ?? AppConstants.defaultQuietHoursEndMinutes
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        let decodedUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        let decodedLegacyUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updated_at)
        updatedAt = decodedUpdatedAt ?? decodedLegacyUpdatedAt ?? .now

        let legacyValues: [(CareMetricKey, Int?, Int?)] = [
            (.pee,
             try container.decodeIfPresent(Int.self, forKey: .peeWarningMinutes),
             try container.decodeIfPresent(Int.self, forKey: .peeCriticalMinutes)),
            (.poo,
             try container.decodeIfPresent(Int.self, forKey: .pooWarningMinutes),
             try container.decodeIfPresent(Int.self, forKey: .pooCriticalMinutes))
        ]

        legacyStatusConfigs = legacyValues.compactMap { metricKey, warning, critical in
            guard warning != nil || critical != nil else { return nil }
            let fallback = CareStatusConfig.defaultThresholds(for: metricKey)
            return CareStatusConfig(
                petID: petID,
                metricKey: metricKey,
                warningMinutes: warning ?? fallback.warningMinutes,
                criticalMinutes: critical ?? fallback.criticalMinutes,
                notificationsEnabled: true,
                updatedAt: updatedAt
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(petID, forKey: .petID)
        try container.encode(mode, forKey: .mode)
        try container.encodeIfPresent(manualIntervalMinutes, forKey: .manualIntervalMinutes)
        try container.encode(quietHoursStartMinutes, forKey: .quietHoursStartMinutes)
        try container.encode(quietHoursEndMinutes, forKey: .quietHoursEndMinutes)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(updatedAt, forKey: .updatedAt)
    }

    private static func minutes(from timeString: String?) -> Int? {
        guard let timeString else { return nil }
        let components = timeString.split(separator: ":")
        guard components.count >= 2,
              let hour = Int(components[0]),
              let minute = Int(components[1])
        else {
            return nil
        }
        return hour * 60 + minute
    }
}

public struct CareStatusConfig: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var petID: UUID
    public var metricKey: CareMetricKey
    public var warningMinutes: Int
    public var criticalMinutes: Int
    public var notificationsEnabled: Bool
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        petID: UUID,
        metricKey: CareMetricKey,
        warningMinutes: Int? = nil,
        criticalMinutes: Int? = nil,
        notificationsEnabled: Bool? = nil,
        updatedAt: Date = .now
    ) {
        let thresholds = Self.defaultThresholds(for: metricKey)
        self.id = id
        self.petID = petID
        self.metricKey = metricKey
        self.warningMinutes = warningMinutes ?? thresholds.warningMinutes
        self.criticalMinutes = criticalMinutes ?? thresholds.criticalMinutes
        self.notificationsEnabled = notificationsEnabled ?? Self.defaultNotificationsEnabled(for: metricKey)
        self.updatedAt = updatedAt
    }

    public static func defaultThresholds(for metricKey: CareMetricKey) -> CareStatusThresholds {
        switch metricKey {
        case .pee:
            return CareStatusThresholds(warningMinutes: 60, criticalMinutes: 90)
        case .poo:
            return CareStatusThresholds(warningMinutes: 180, criticalMinutes: 240)
        case .litterClean:
            return CareStatusThresholds(warningMinutes: 12 * 60, criticalMinutes: 24 * 60)
        }
    }

    public static func defaultNotificationsEnabled(for metricKey: CareMetricKey) -> Bool {
        switch metricKey {
        case .pee, .poo:
            return true
        case .litterClean:
            return false
        }
    }

    public var thresholds: CareStatusThresholds {
        CareStatusThresholds(warningMinutes: warningMinutes, criticalMinutes: criticalMinutes).normalized()
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case petID
        case pet_id
        case metricKey
        case metric_key
        case warningMinutes
        case warning_minutes
        case criticalMinutes
        case critical_minutes
        case notificationsEnabled
        case notifications_enabled
        case updatedAt
        case updated_at
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        if let decodedPetID = try container.decodeIfPresent(UUID.self, forKey: .petID) {
            petID = decodedPetID
        } else {
            petID = try container.decode(UUID.self, forKey: .pet_id)
        }
        if let decodedMetricKey = try container.decodeIfPresent(CareMetricKey.self, forKey: .metricKey) {
            metricKey = decodedMetricKey
        } else {
            metricKey = try container.decode(CareMetricKey.self, forKey: .metric_key)
        }
        let defaults = Self.defaultThresholds(for: metricKey)
        let decodedWarningMinutes = try container.decodeIfPresent(Int.self, forKey: .warningMinutes)
        let decodedLegacyWarningMinutes = try container.decodeIfPresent(Int.self, forKey: .warning_minutes)
        warningMinutes = decodedWarningMinutes ?? decodedLegacyWarningMinutes ?? defaults.warningMinutes
        let decodedCriticalMinutes = try container.decodeIfPresent(Int.self, forKey: .criticalMinutes)
        let decodedLegacyCriticalMinutes = try container.decodeIfPresent(Int.self, forKey: .critical_minutes)
        criticalMinutes = decodedCriticalMinutes ?? decodedLegacyCriticalMinutes ?? defaults.criticalMinutes
        let decodedNotificationsEnabled = try container.decodeIfPresent(Bool.self, forKey: .notificationsEnabled)
        let decodedLegacyNotificationsEnabled = try container.decodeIfPresent(Bool.self, forKey: .notifications_enabled)
        notificationsEnabled = decodedNotificationsEnabled
            ?? decodedLegacyNotificationsEnabled
            ?? Self.defaultNotificationsEnabled(for: metricKey)
        let decodedUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        let decodedLegacyUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updated_at)
        updatedAt = decodedUpdatedAt ?? decodedLegacyUpdatedAt ?? .now
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(petID, forKey: .petID)
        try container.encode(metricKey, forKey: .metricKey)
        try container.encode(warningMinutes, forKey: .warningMinutes)
        try container.encode(criticalMinutes, forKey: .criticalMinutes)
        try container.encode(notificationsEnabled, forKey: .notificationsEnabled)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

public enum PetInsightStyle: String, Codable, Hashable, Sendable {
    case dogPotty
    case catLitter
    case none
}

public struct PetCareCapabilities: Hashable, Sendable {
    public let quickLogTypes: [CareEventType]
    public let statusMetrics: [CareMetricKey]
    public let timelineEventTypes: [CareEventType]
    public let supportsReminderScheduling: Bool
    public let showsAccidentStreak: Bool
    public let supportsCoverageTracking: Bool
    public let insightStyle: PetInsightStyle

    public init(
        quickLogTypes: [CareEventType],
        statusMetrics: [CareMetricKey],
        timelineEventTypes: [CareEventType],
        supportsReminderScheduling: Bool,
        showsAccidentStreak: Bool,
        supportsCoverageTracking: Bool,
        insightStyle: PetInsightStyle
    ) {
        self.quickLogTypes = quickLogTypes
        self.statusMetrics = statusMetrics
        self.timelineEventTypes = timelineEventTypes
        self.supportsReminderScheduling = supportsReminderScheduling
        self.showsAccidentStreak = showsAccidentStreak
        self.supportsCoverageTracking = supportsCoverageTracking
        self.insightStyle = insightStyle
    }
}

public enum PetCareRegistry {
    public static func capabilities(for species: PetSpecies) -> PetCareCapabilities {
        switch species {
        case .dog:
            return PetCareCapabilities(
                quickLogTypes: [.pee, .poo, .accident],
                statusMetrics: [.pee, .poo],
                timelineEventTypes: [.pee, .poo, .accident],
                supportsReminderScheduling: true,
                showsAccidentStreak: true,
                supportsCoverageTracking: true,
                insightStyle: .dogPotty
            )
        case .cat:
            return PetCareCapabilities(
                quickLogTypes: [.litterClean],
                statusMetrics: [.litterClean],
                timelineEventTypes: [.litterClean],
                supportsReminderScheduling: false,
                showsAccidentStreak: false,
                supportsCoverageTracking: false,
                insightStyle: .catLitter
            )
        case .other:
            return PetCareCapabilities(
                quickLogTypes: [],
                statusMetrics: [],
                timelineEventTypes: [],
                supportsReminderScheduling: false,
                showsAccidentStreak: false,
                supportsCoverageTracking: false,
                insightStyle: .none
            )
        }
    }
}

public extension PetProfile {
    var careCapabilities: PetCareCapabilities {
        PetCareRegistry.capabilities(for: species)
    }
}

public struct DailyCounts: Codable, Hashable, Sendable {
    public var pee: Int
    public var poo: Int
    public var accident: Int
    public var litterClean: Int

    public init(pee: Int = 0, poo: Int = 0, accident: Int = 0, litterClean: Int = 0) {
        self.pee = pee
        self.poo = poo
        self.accident = accident
        self.litterClean = litterClean
    }

    public var total: Int {
        pee + poo + accident + litterClean
    }
}

public struct PetSummary: Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var ageMonths: Int
    public var lastPeeAt: Date?
    public var lastPooAt: Date?
    public var lastLitterCleanAt: Date?

    public init(id: UUID, name: String, ageMonths: Int, lastPeeAt: Date?, lastPooAt: Date?, lastLitterCleanAt: Date? = nil) {
        self.id = id
        self.name = name
        self.ageMonths = ageMonths
        self.lastPeeAt = lastPeeAt
        self.lastPooAt = lastPooAt
        self.lastLitterCleanAt = lastLitterCleanAt
    }
}

public struct DashboardSnapshot: Codable, Hashable, Sendable {
    public var petID: UUID
    public var minutesSinceLastPee: Int?
    public var minutesSinceLastPoo: Int?
    public var minutesSinceLastAccident: Int?
    public var minutesSinceLastLitterClean: Int?
    public var observedMinutesSinceLastPee: Int?
    public var observedMinutesSinceLastPoo: Int?
    public var lastPeeAt: Date?
    public var lastPooAt: Date?
    public var lastAccidentAt: Date?
    public var lastLitterCleanAt: Date?
    public var activeCoveragePeriod: CareCoveragePeriod?
    public var todayCounts: DailyCounts
    public var nextReminderAt: Date?
    public var nextPeeCriticalAt: Date?
    public var nextPooCriticalAt: Date?

    public init(
        petID: UUID,
        minutesSinceLastPee: Int?,
        minutesSinceLastPoo: Int?,
        minutesSinceLastAccident: Int?,
        minutesSinceLastLitterClean: Int?,
        observedMinutesSinceLastPee: Int?,
        observedMinutesSinceLastPoo: Int?,
        lastPeeAt: Date?,
        lastPooAt: Date?,
        lastAccidentAt: Date?,
        lastLitterCleanAt: Date?,
        activeCoveragePeriod: CareCoveragePeriod?,
        todayCounts: DailyCounts,
        nextReminderAt: Date?,
        nextPeeCriticalAt: Date?,
        nextPooCriticalAt: Date?
    ) {
        self.petID = petID
        self.minutesSinceLastPee = minutesSinceLastPee
        self.minutesSinceLastPoo = minutesSinceLastPoo
        self.minutesSinceLastAccident = minutesSinceLastAccident
        self.minutesSinceLastLitterClean = minutesSinceLastLitterClean
        self.observedMinutesSinceLastPee = observedMinutesSinceLastPee
        self.observedMinutesSinceLastPoo = observedMinutesSinceLastPoo
        self.lastPeeAt = lastPeeAt
        self.lastPooAt = lastPooAt
        self.lastAccidentAt = lastAccidentAt
        self.lastLitterCleanAt = lastLitterCleanAt
        self.activeCoveragePeriod = activeCoveragePeriod
        self.todayCounts = todayCounts
        self.nextReminderAt = nextReminderAt
        self.nextPeeCriticalAt = nextPeeCriticalAt
        self.nextPooCriticalAt = nextPooCriticalAt
    }
}

public struct InsightRangeQuery: Hashable, Sendable {
    public var petID: UUID
    public var startDate: Date
    public var endDate: Date
    public var timezoneIdentifier: String

    public init(petID: UUID, startDate: Date, endDate: Date, timezoneIdentifier: String = TimeZone.current.identifier) {
        self.petID = petID
        self.startDate = startDate
        self.endDate = endDate
        self.timezoneIdentifier = timezoneIdentifier
    }
}

public struct InsightPoint: Codable, Hashable, Sendable, Identifiable {
    public var id: Date { date }
    public var date: Date
    public var count: Int

    public init(date: Date, count: Int) {
        self.date = date
        self.count = count
    }
}

public enum AccidentDaypart: String, Codable, CaseIterable, Hashable, Sendable {
    case morning
    case afternoon
    case evening
    case night

    public var displayName: String {
        switch self {
        case .morning:
            return "Morning"
        case .afternoon:
            return "Afternoon"
        case .evening:
            return "Evening"
        case .night:
            return "Night"
        }
    }

    public var descriptor: String {
        switch self {
        case .morning:
            return "6am-12pm"
        case .afternoon:
            return "12pm-6pm"
        case .evening:
            return "6pm-12am"
        case .night:
            return "12am-6am"
        }
    }
}

public struct AccidentDaypartInsight: Codable, Hashable, Sendable {
    public var daypart: AccidentDaypart
    public var accidentCount: Int
    public var shareOfAccidents: Double

    public init(daypart: AccidentDaypart, accidentCount: Int, shareOfAccidents: Double) {
        self.daypart = daypart
        self.accidentCount = accidentCount
        self.shareOfAccidents = shareOfAccidents
    }
}

public enum WeeklyTrendDirection: String, Codable, Hashable, Sendable {
    case improving
    case worsening
    case stable
}

public struct WeeklyAccidentStat: Codable, Hashable, Sendable, Identifiable {
    public var id: Date { weekStart }
    public var weekStart: Date
    public var weekEnd: Date
    public var accidentCount: Int
    public var accidentsPerDay: Double
    public var deltaFromPreviousWeek: Int?
    public var trendDirection: WeeklyTrendDirection

    public init(
        weekStart: Date,
        weekEnd: Date,
        accidentCount: Int,
        accidentsPerDay: Double,
        deltaFromPreviousWeek: Int?,
        trendDirection: WeeklyTrendDirection
    ) {
        self.weekStart = weekStart
        self.weekEnd = weekEnd
        self.accidentCount = accidentCount
        self.accidentsPerDay = accidentsPerDay
        self.deltaFromPreviousWeek = deltaFromPreviousWeek
        self.trendDirection = trendDirection
    }
}

public struct CoverageCategorySummary: Codable, Hashable, Sendable, Identifiable {
    public var id: CareCoverageCategory { category }
    public var category: CareCoverageCategory
    public var count: Int
    public var totalMinutes: Int

    public init(category: CareCoverageCategory, count: Int, totalMinutes: Int) {
        self.category = category
        self.count = count
        self.totalMinutes = totalMinutes
    }
}

public struct CoverageTrendPoint: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(date.timeIntervalSince1970)-\(category.rawValue)" }
    public var date: Date
    public var category: CareCoverageCategory
    public var minutes: Int

    public init(date: Date, category: CareCoverageCategory, minutes: Int) {
        self.date = date
        self.category = category
        self.minutes = minutes
    }
}

public struct InsightSnapshot: Codable, Hashable, Sendable {
    public var totals: DailyCounts
    public var averagePeeIntervalMinutes: Int?
    public var averagePooIntervalMinutes: Int?
    public var averageLitterCleanIntervalMinutes: Int?
    public var medianPeeIntervalMinutes: Int?
    public var medianPooIntervalMinutes: Int?
    public var medianLitterCleanIntervalMinutes: Int?
    public var averagePeesPerDay: Double?
    public var averagePoosPerDay: Double?
    public var averageLitterCleansPerDay: Double?
    public var longestGapMinutes: Int?
    public var accidentLikelyDaypart: AccidentDaypartInsight?
    public var weeklyAccidentStats: [WeeklyAccidentStat]
    public var trendPoints: [InsightPoint]
    public var dailyPeeTrend: [InsightPoint]
    public var dailyPooTrend: [InsightPoint]
    public var dailyLitterCleanTrend: [InsightPoint]
    public var accidentTrend: [InsightPoint]
    public var coverageMinutes: Int
    public var equivalentTrackedDays: Double
    public var coverageCategoryBreakdown: [CoverageCategorySummary]
    public var coverageTrend: [CoverageTrendPoint]
    public var bestAccidentTier: AccidentStreakTier?
    public var mostTimeSpentAccidentTier: AccidentTierDurationSummary?
    public var accidentTierHistory: [AccidentTierDurationSummary]
    public var accidentTierTrend: [AccidentTierTrendPoint]
    public var accidentTierAverageScore: Double?
    public var previousAccidentTierAverageScore: Double?
    public var accidentTierScoreDelta: Double?

    public init(
        totals: DailyCounts,
        averagePeeIntervalMinutes: Int?,
        averagePooIntervalMinutes: Int?,
        averageLitterCleanIntervalMinutes: Int?,
        medianPeeIntervalMinutes: Int?,
        medianPooIntervalMinutes: Int?,
        medianLitterCleanIntervalMinutes: Int?,
        averagePeesPerDay: Double?,
        averagePoosPerDay: Double?,
        averageLitterCleansPerDay: Double?,
        longestGapMinutes: Int?,
        accidentLikelyDaypart: AccidentDaypartInsight?,
        weeklyAccidentStats: [WeeklyAccidentStat],
        trendPoints: [InsightPoint],
        dailyPeeTrend: [InsightPoint],
        dailyPooTrend: [InsightPoint],
        dailyLitterCleanTrend: [InsightPoint],
        accidentTrend: [InsightPoint],
        coverageMinutes: Int = 0,
        equivalentTrackedDays: Double = 0,
        coverageCategoryBreakdown: [CoverageCategorySummary] = [],
        coverageTrend: [CoverageTrendPoint] = [],
        bestAccidentTier: AccidentStreakTier? = nil,
        mostTimeSpentAccidentTier: AccidentTierDurationSummary? = nil,
        accidentTierHistory: [AccidentTierDurationSummary] = [],
        accidentTierTrend: [AccidentTierTrendPoint] = [],
        accidentTierAverageScore: Double? = nil,
        previousAccidentTierAverageScore: Double? = nil,
        accidentTierScoreDelta: Double? = nil
    ) {
        self.totals = totals
        self.averagePeeIntervalMinutes = averagePeeIntervalMinutes
        self.averagePooIntervalMinutes = averagePooIntervalMinutes
        self.averageLitterCleanIntervalMinutes = averageLitterCleanIntervalMinutes
        self.medianPeeIntervalMinutes = medianPeeIntervalMinutes
        self.medianPooIntervalMinutes = medianPooIntervalMinutes
        self.medianLitterCleanIntervalMinutes = medianLitterCleanIntervalMinutes
        self.averagePeesPerDay = averagePeesPerDay
        self.averagePoosPerDay = averagePoosPerDay
        self.averageLitterCleansPerDay = averageLitterCleansPerDay
        self.longestGapMinutes = longestGapMinutes
        self.accidentLikelyDaypart = accidentLikelyDaypart
        self.weeklyAccidentStats = weeklyAccidentStats
        self.trendPoints = trendPoints
        self.dailyPeeTrend = dailyPeeTrend
        self.dailyPooTrend = dailyPooTrend
        self.dailyLitterCleanTrend = dailyLitterCleanTrend
        self.accidentTrend = accidentTrend
        self.coverageMinutes = coverageMinutes
        self.equivalentTrackedDays = equivalentTrackedDays
        self.coverageCategoryBreakdown = coverageCategoryBreakdown
        self.coverageTrend = coverageTrend
        self.bestAccidentTier = bestAccidentTier
        self.mostTimeSpentAccidentTier = mostTimeSpentAccidentTier
        self.accidentTierHistory = accidentTierHistory
        self.accidentTierTrend = accidentTierTrend
        self.accidentTierAverageScore = accidentTierAverageScore
        self.previousAccidentTierAverageScore = previousAccidentTierAverageScore
        self.accidentTierScoreDelta = accidentTierScoreDelta
    }
}

public struct Invitation: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var householdID: UUID
    public var email: String
    public var role: HouseholdRole
    public var tokenHash: String
    public var expiresAt: Date
    public var acceptedAt: Date?
    public var createdByUserID: UUID
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        householdID: UUID,
        email: String,
        role: HouseholdRole,
        tokenHash: String,
        expiresAt: Date,
        acceptedAt: Date? = nil,
        createdByUserID: UUID,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.householdID = householdID
        self.email = email
        self.role = role
        self.tokenHash = tokenHash
        self.expiresAt = expiresAt
        self.acceptedAt = acceptedAt
        self.createdByUserID = createdByUserID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case householdID
        case household_id
        case email
        case role
        case tokenHash
        case token_hash
        case expiresAt
        case expires_at
        case acceptedAt
        case accepted_at
        case createdByUserID
        case created_by
        case createdAt
        case created_at
        case updatedAt
        case updated_at
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        if let decodedHouseholdID = try container.decodeIfPresent(UUID.self, forKey: .householdID) {
            householdID = decodedHouseholdID
        } else {
            householdID = try container.decode(UUID.self, forKey: .household_id)
        }
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        role = try container.decodeIfPresent(HouseholdRole.self, forKey: .role) ?? .logger
        let decodedTokenHash = try container.decodeIfPresent(String.self, forKey: .tokenHash)
        let decodedLegacyTokenHash = try container.decodeIfPresent(String.self, forKey: .token_hash)
        tokenHash = decodedTokenHash ?? decodedLegacyTokenHash ?? ""
        let decodedExpiresAt = try container.decodeIfPresent(Date.self, forKey: .expiresAt)
        let decodedLegacyExpiresAt = try container.decodeIfPresent(Date.self, forKey: .expires_at)
        expiresAt = decodedExpiresAt ?? decodedLegacyExpiresAt ?? .now
        let decodedAcceptedAt = try container.decodeIfPresent(Date.self, forKey: .acceptedAt)
        let decodedLegacyAcceptedAt = try container.decodeIfPresent(Date.self, forKey: .accepted_at)
        acceptedAt = decodedAcceptedAt ?? decodedLegacyAcceptedAt
        if let decodedCreatedByUserID = try container.decodeIfPresent(UUID.self, forKey: .createdByUserID) {
            createdByUserID = decodedCreatedByUserID
        } else {
            createdByUserID = try container.decode(UUID.self, forKey: .created_by)
        }
        let decodedCreatedAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        let decodedLegacyCreatedAt = try container.decodeIfPresent(Date.self, forKey: .created_at)
        createdAt = decodedCreatedAt ?? decodedLegacyCreatedAt ?? .now
        let decodedUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        let decodedLegacyUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updated_at)
        updatedAt = decodedUpdatedAt ?? decodedLegacyUpdatedAt ?? createdAt
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(householdID, forKey: .householdID)
        try container.encode(email, forKey: .email)
        try container.encode(role, forKey: .role)
        try container.encode(tokenHash, forKey: .tokenHash)
        try container.encode(expiresAt, forKey: .expiresAt)
        try container.encodeIfPresent(acceptedAt, forKey: .acceptedAt)
        try container.encode(createdByUserID, forKey: .createdByUserID)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

public struct SyncAnchorState: Codable, Hashable, Sendable {
    public var careEventsUpdatedAt: Date?
    public var careCoverageUpdatedAt: Date?

    public init(
        careEventsUpdatedAt: Date? = nil,
        careCoverageUpdatedAt: Date? = nil
    ) {
        self.careEventsUpdatedAt = careEventsUpdatedAt
        self.careCoverageUpdatedAt = careCoverageUpdatedAt
    }
}

public struct DevicePreferences: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var userID: UUID
    public var deviceID: String
    public var notificationsEnabled: Bool
    public var timezoneIdentifier: String
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        userID: UUID,
        deviceID: String,
        notificationsEnabled: Bool,
        timezoneIdentifier: String,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.userID = userID
        self.deviceID = deviceID
        self.notificationsEnabled = notificationsEnabled
        self.timezoneIdentifier = timezoneIdentifier
        self.updatedAt = updatedAt
    }
}

public struct LocalStoreState: Codable, Sendable {
    public var user: UserProfile?
    public var knownUsers: [UserProfile]
    public var households: [Household]
    public var householdMembers: [HouseholdMember]
    public var pets: [PetProfile]
    public var careEvents: [CareEventRecord]
    public var careCoveragePeriods: [CareCoveragePeriod]
    public var reminderConfigs: [ReminderConfig]
    public var careStatusConfigs: [CareStatusConfig]
    public var invitations: [Invitation]
    public var selectedPetID: UUID?
    public var lastSyncAt: Date?
    public var syncAnchors: SyncAnchorState

    public init(
        user: UserProfile? = nil,
        knownUsers: [UserProfile] = [],
        households: [Household] = [],
        householdMembers: [HouseholdMember] = [],
        pets: [PetProfile] = [],
        careEvents: [CareEventRecord] = [],
        careCoveragePeriods: [CareCoveragePeriod] = [],
        reminderConfigs: [ReminderConfig] = [],
        careStatusConfigs: [CareStatusConfig] = [],
        invitations: [Invitation] = [],
        selectedPetID: UUID? = nil,
        lastSyncAt: Date? = nil,
        syncAnchors: SyncAnchorState = SyncAnchorState()
    ) {
        self.user = user
        self.knownUsers = knownUsers
        self.households = households
        self.householdMembers = householdMembers
        self.pets = pets
        self.careEvents = careEvents
        self.careCoveragePeriods = careCoveragePeriods
        self.reminderConfigs = reminderConfigs
        self.careStatusConfigs = careStatusConfigs
        self.invitations = invitations
        self.selectedPetID = selectedPetID
        self.lastSyncAt = lastSyncAt
        self.syncAnchors = syncAnchors
    }

    private enum CodingKeys: String, CodingKey {
        case user
        case knownUsers
        case households
        case householdMembers
        case pets
        case careEvents
        case pottyEvents
        case careCoveragePeriods
        case reminderConfigs
        case careStatusConfigs
        case invitations
        case selectedPetID
        case lastSyncAt
        case syncAnchors
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        user = try container.decodeIfPresent(UserProfile.self, forKey: .user)
        knownUsers = try container.decodeIfPresent([UserProfile].self, forKey: .knownUsers) ?? []
        households = try container.decodeIfPresent([Household].self, forKey: .households) ?? []
        householdMembers = try container.decodeIfPresent([HouseholdMember].self, forKey: .householdMembers) ?? []
        pets = try container.decodeIfPresent([PetProfile].self, forKey: .pets) ?? []
        let decodedCareEvents = try container.decodeIfPresent([CareEventRecord].self, forKey: .careEvents)
        let decodedLegacyPottyEvents = try container.decodeIfPresent([CareEventRecord].self, forKey: .pottyEvents)
        careEvents = decodedCareEvents ?? decodedLegacyPottyEvents ?? []
        careCoveragePeriods = try container.decodeIfPresent([CareCoveragePeriod].self, forKey: .careCoveragePeriods) ?? []
        reminderConfigs = try container.decodeIfPresent([ReminderConfig].self, forKey: .reminderConfigs) ?? []
        careStatusConfigs = try container.decodeIfPresent([CareStatusConfig].self, forKey: .careStatusConfigs)
            ?? Self.backfillCareStatusConfigs(from: reminderConfigs, pets: pets)
        invitations = try container.decodeIfPresent([Invitation].self, forKey: .invitations) ?? []
        selectedPetID = try container.decodeIfPresent(UUID.self, forKey: .selectedPetID)
        lastSyncAt = try container.decodeIfPresent(Date.self, forKey: .lastSyncAt)
        syncAnchors = try container.decodeIfPresent(SyncAnchorState.self, forKey: .syncAnchors) ?? SyncAnchorState()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(user, forKey: .user)
        try container.encode(knownUsers, forKey: .knownUsers)
        try container.encode(households, forKey: .households)
        try container.encode(householdMembers, forKey: .householdMembers)
        try container.encode(pets, forKey: .pets)
        try container.encode(careEvents, forKey: .careEvents)
        try container.encode(careCoveragePeriods, forKey: .careCoveragePeriods)
        try container.encode(reminderConfigs, forKey: .reminderConfigs)
        try container.encode(careStatusConfigs, forKey: .careStatusConfigs)
        try container.encode(invitations, forKey: .invitations)
        try container.encodeIfPresent(selectedPetID, forKey: .selectedPetID)
        try container.encodeIfPresent(lastSyncAt, forKey: .lastSyncAt)
        try container.encode(syncAnchors, forKey: .syncAnchors)
    }

    private static func backfillCareStatusConfigs(from reminderConfigs: [ReminderConfig], pets: [PetProfile]) -> [CareStatusConfig] {
        let legacy = reminderConfigs.flatMap(\.legacyStatusConfigs)
        if !legacy.isEmpty {
            return deduplicated(legacy)
        }

        let defaults = pets.flatMap { pet in
            pet.careCapabilities.statusMetrics.map { metricKey in
                CareStatusConfig(petID: pet.id, metricKey: metricKey)
            }
        }
        return deduplicated(defaults)
    }

    private static func deduplicated(_ configs: [CareStatusConfig]) -> [CareStatusConfig] {
        var byKey: [String: CareStatusConfig] = [:]
        for config in configs {
            byKey["\(config.petID.uuidString)|\(config.metricKey.rawValue)"] = config
        }
        return Array(byKey.values)
    }
}

@available(*, deprecated, renamed: "CareEventType")
public typealias PottyEventType = CareEventType

@available(*, deprecated, renamed: "CareEventSource")
public typealias PottyEventSource = CareEventSource

@available(*, deprecated, renamed: "CareEventInput")
public typealias PottyEventInput = CareEventInput

@available(*, deprecated, renamed: "CareEventRecord")
public typealias PottyEventRecord = CareEventRecord

@available(*, deprecated, renamed: "CareStatusThresholds")
public typealias PottyStatusThresholds = CareStatusThresholds
