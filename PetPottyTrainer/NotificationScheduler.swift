import Foundation
import UserNotifications

final class NotificationScheduler {
    private let center = UNUserNotificationCenter.current()

    @discardableResult
    func requestAuthorizationIfNeeded() async -> UNAuthorizationStatus {
        let current = await center.notificationSettings()
        switch current.authorizationStatus {
        case .notDetermined:
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            return await center.notificationSettings().authorizationStatus
        default:
            return current.authorizationStatus
        }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus
    }

    func clearPendingNotifications(for petIDs: [UUID]) async {
        guard !petIDs.isEmpty else { return }
        let identifiers = petIDs.flatMap { pendingIdentifiers(for: $0) }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func scheduleReminder(
        pet: PetProfile,
        snapshot: DashboardSnapshot,
        config: ReminderConfig,
        statusConfigsByMetric: [CareMetricKey: CareStatusConfig]
    ) async {
        center.removePendingNotificationRequests(withIdentifiers: pendingIdentifiers(for: pet.id))

        guard config.enabled, pet.careCapabilities.supportsReminderScheduling else {
            return
        }

        if let targetDate = snapshot.nextReminderAt, targetDate > Date() {
            let content = UNMutableNotificationContent()
            content.title = "Pee reminder for \(pet.name)"
            content.body = "It has been a while since the last pee was logged."
            content.sound = .default

            let dateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: targetDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)
            let request = UNNotificationRequest(identifier: reminderIdentifier(for: pet.id), content: content, trigger: trigger)
            try? await center.add(request)
        }

        await scheduleCriticalStatusAlert(
            pet: pet,
            eventType: .pee,
            triggerDate: snapshot.nextPeeCriticalAt,
            notificationsEnabled: statusConfigsByMetric[.pee]?.notificationsEnabled ?? CareStatusConfig.defaultNotificationsEnabled(for: .pee)
        )

        await scheduleCriticalStatusAlert(
            pet: pet,
            eventType: .poo,
            triggerDate: snapshot.nextPooCriticalAt,
            notificationsEnabled: statusConfigsByMetric[.poo]?.notificationsEnabled ?? CareStatusConfig.defaultNotificationsEnabled(for: .poo)
        )
    }

    private func scheduleCriticalStatusAlert(
        pet: PetProfile,
        eventType: CareEventType,
        triggerDate: Date?,
        notificationsEnabled: Bool
    ) async {
        guard notificationsEnabled, let triggerDate, triggerDate > Date() else {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "\(pet.name) potty check"
        content.body = "No recent \(eventType.displayName.lowercased()) has been logged during tracked time."
        content.sound = .default

        let dateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: triggerDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)
        let request = UNNotificationRequest(
            identifier: criticalStatusIdentifier(for: pet.id, eventType: eventType),
            content: content,
            trigger: trigger
        )

        try? await center.add(request)
    }

    @discardableResult
    func scheduleTestNotification() async -> Bool {
        let status = await authorizationStatus()
        guard [.authorized, .provisional, .ephemeral].contains(status) else {
            return false
        }

        let content = UNMutableNotificationContent()
        content.title = "PetPottyTrainer test"
        content.body = "Notifications are working on this device."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        let request = UNNotificationRequest(identifier: "pet.test.notification", content: content, trigger: trigger)
        try? await center.add(request)
        return true
    }

    private func pendingIdentifiers(for petID: UUID) -> [String] {
        [
            reminderIdentifier(for: petID),
            criticalStatusIdentifier(for: petID, eventType: .pee),
            criticalStatusIdentifier(for: petID, eventType: .poo)
        ]
    }

    private func reminderIdentifier(for petID: UUID) -> String {
        "pet.reminder.\(petID.uuidString)"
    }

    private func criticalStatusIdentifier(for petID: UUID, eventType: CareEventType) -> String {
        "pet.status.\(petID.uuidString).\(eventType.rawValue).critical"
    }
}

private extension UNUserNotificationCenter {
    func notificationSettings() async -> UNNotificationSettings {
        await withCheckedContinuation { continuation in
            getNotificationSettings { settings in
                continuation.resume(returning: settings)
            }
        }
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            add(request) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }
}
