import Foundation
import UserNotifications

final class NotificationScheduler {
    private let center = UNUserNotificationCenter.current()

    func requestAuthorizationIfNeeded() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func scheduleReminder(
        pet: PetProfile,
        snapshot: DashboardSnapshot,
        config: ReminderConfig
    ) async {
        let identifier = "pet.reminder.\(pet.id.uuidString)"
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        guard config.enabled, let targetDate = snapshot.nextReminderAt, targetDate > Date() else {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "Potty break for \(pet.name)"
        content.body = "It has been a while since the last potty event."
        content.sound = .default

        let dateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: targetDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        try? await center.add(request)
    }
}

private extension UNUserNotificationCenter {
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
