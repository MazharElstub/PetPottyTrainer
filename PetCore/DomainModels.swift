import Foundation

public enum HouseholdRole: String, Codable, CaseIterable, Sendable {
    case owner
    case caregiver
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
}

public struct Household: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var ownerUserID: UUID
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, ownerUserID: UUID, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.ownerUserID = ownerUserID
        self.createdAt = createdAt
    }
}

public struct HouseholdMember: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var householdID: UUID
    public var userID: UUID
    public var role: HouseholdRole
    public var status: MembershipStatus
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        householdID: UUID,
        userID: UUID,
        role: HouseholdRole,
        status: MembershipStatus = .active,
        createdAt: Date = .now
    ) {
        self.id = id
        self.householdID = householdID
        self.userID = userID
        self.role = role
        self.status = status
        self.createdAt = createdAt
    }
}

public enum PetSex: String, Codable, CaseIterable, Sendable {
    case female
    case male
    case unknown
}

public struct PetProfile: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var householdID: UUID
    public var name: String
    public var birthDate: Date
    public var sex: PetSex
    public var breed: String
    public var weightKg: Double?
    public var trainingStartDate: Date
    public var isActive: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        householdID: UUID,
        name: String,
        birthDate: Date,
        sex: PetSex,
        breed: String,
        weightKg: Double? = nil,
        trainingStartDate: Date = .now,
        isActive: Bool = true,
        createdAt: Date = .now
    ) {
        self.id = id
        self.householdID = householdID
        self.name = name
        self.birthDate = birthDate
        self.sex = sex
        self.breed = breed
        self.weightKg = weightKg
        self.trainingStartDate = trainingStartDate
        self.isActive = isActive
        self.createdAt = createdAt
    }

    public var ageWeeks: Int {
        let seconds = max(0, Date().timeIntervalSince(birthDate))
        return Int(seconds / (7 * 24 * 3600))
    }

    public var ageMonthsApprox: Int {
        max(1, ageWeeks / 4)
    }
}

public enum PottyEventType: String, Codable, CaseIterable, Sendable {
    case pee
    case poo
    case accident

    public var displayName: String {
        switch self {
        case .pee:
            return "Pee"
        case .poo:
            return "Poo"
        case .accident:
            return "Accident"
        }
    }
}

public enum PottyEventSource: String, Codable, CaseIterable, Sendable {
    case app
    case widget
}

public enum SyncState: String, Codable, CaseIterable, Sendable {
    case pending
    case syncing
    case synced
    case failed
}

public struct PottyEventInput: Codable, Hashable, Sendable {
    public var petID: UUID
    public var householdID: UUID
    public var eventType: PottyEventType
    public var occurredAt: Date
    public var source: PottyEventSource
    public var note: String

    public init(
        petID: UUID,
        householdID: UUID,
        eventType: PottyEventType,
        occurredAt: Date = .now,
        source: PottyEventSource,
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

public struct PottyEventRecord: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var petID: UUID
    public var householdID: UUID
    public var createdByUserID: UUID
    public var eventType: PottyEventType
    public var occurredAt: Date
    public var source: PottyEventSource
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
        eventType: PottyEventType,
        occurredAt: Date,
        source: PottyEventSource,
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

public enum ReminderMode: String, Codable, CaseIterable, Sendable {
    case smart
    case manual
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
}

public struct DailyCounts: Codable, Hashable, Sendable {
    public var pee: Int
    public var poo: Int
    public var accident: Int

    public init(pee: Int = 0, poo: Int = 0, accident: Int = 0) {
        self.pee = pee
        self.poo = poo
        self.accident = accident
    }

    public var total: Int {
        pee + poo + accident
    }
}

public struct PetSummary: Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var ageMonths: Int
    public var lastPeeAt: Date?
    public var lastPooAt: Date?

    public init(id: UUID, name: String, ageMonths: Int, lastPeeAt: Date?, lastPooAt: Date?) {
        self.id = id
        self.name = name
        self.ageMonths = ageMonths
        self.lastPeeAt = lastPeeAt
        self.lastPooAt = lastPooAt
    }
}

public struct DashboardSnapshot: Codable, Hashable, Sendable {
    public var petID: UUID
    public var minutesSinceLastPee: Int?
    public var minutesSinceLastPoo: Int?
    public var todayCounts: DailyCounts
    public var nextReminderAt: Date?

    public init(
        petID: UUID,
        minutesSinceLastPee: Int?,
        minutesSinceLastPoo: Int?,
        todayCounts: DailyCounts,
        nextReminderAt: Date?
    ) {
        self.petID = petID
        self.minutesSinceLastPee = minutesSinceLastPee
        self.minutesSinceLastPoo = minutesSinceLastPoo
        self.todayCounts = todayCounts
        self.nextReminderAt = nextReminderAt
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

public struct InsightSnapshot: Codable, Hashable, Sendable {
    public var totals: DailyCounts
    public var averagePeeIntervalMinutes: Int?
    public var averagePooIntervalMinutes: Int?
    public var longestGapMinutes: Int?
    public var trendPoints: [InsightPoint]
    public var accidentTrend: [InsightPoint]

    public init(
        totals: DailyCounts,
        averagePeeIntervalMinutes: Int?,
        averagePooIntervalMinutes: Int?,
        longestGapMinutes: Int?,
        trendPoints: [InsightPoint],
        accidentTrend: [InsightPoint]
    ) {
        self.totals = totals
        self.averagePeeIntervalMinutes = averagePeeIntervalMinutes
        self.averagePooIntervalMinutes = averagePooIntervalMinutes
        self.longestGapMinutes = longestGapMinutes
        self.trendPoints = trendPoints
        self.accidentTrend = accidentTrend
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

    public init(
        id: UUID = UUID(),
        householdID: UUID,
        email: String,
        role: HouseholdRole,
        tokenHash: String,
        expiresAt: Date,
        acceptedAt: Date? = nil,
        createdByUserID: UUID
    ) {
        self.id = id
        self.householdID = householdID
        self.email = email
        self.role = role
        self.tokenHash = tokenHash
        self.expiresAt = expiresAt
        self.acceptedAt = acceptedAt
        self.createdByUserID = createdByUserID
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
    public var households: [Household]
    public var householdMembers: [HouseholdMember]
    public var pets: [PetProfile]
    public var pottyEvents: [PottyEventRecord]
    public var reminderConfigs: [ReminderConfig]
    public var invitations: [Invitation]
    public var selectedPetID: UUID?
    public var lastSyncAt: Date?

    public init(
        user: UserProfile? = nil,
        households: [Household] = [],
        householdMembers: [HouseholdMember] = [],
        pets: [PetProfile] = [],
        pottyEvents: [PottyEventRecord] = [],
        reminderConfigs: [ReminderConfig] = [],
        invitations: [Invitation] = [],
        selectedPetID: UUID? = nil,
        lastSyncAt: Date? = nil
    ) {
        self.user = user
        self.households = households
        self.householdMembers = householdMembers
        self.pets = pets
        self.pottyEvents = pottyEvents
        self.reminderConfigs = reminderConfigs
        self.invitations = invitations
        self.selectedPetID = selectedPetID
        self.lastSyncAt = lastSyncAt
    }
}
