import Foundation

public enum AppConstants {
    public static let appGroupID = "group.com.petpottytrainer.shared"
    public static let storeFilename = "petpotty_local_store.json"
    public static let defaultQuietHoursStartMinutes = 22 * 60
    public static let defaultQuietHoursEndMinutes = 7 * 60

    public static let syncBatchSize = 100

    public static let eventRetryMaxSeconds: TimeInterval = 300
    public static let eventRetryBaseSeconds: TimeInterval = 2

    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    public static func widgetDefaultPetKey(userID: UUID?) -> String {
        "widget.defaultPet.\(userID?.uuidString ?? "anonymous")"
    }
}
