import Foundation

public enum WidgetSupport {
    public static func minutesText(since date: Date?, now: Date = .now) -> String {
        guard let date else { return "--" }
        return "\(max(0, Int(now.timeIntervalSince(date) / 60))) min"
    }

    public static func relativeTimeText(from date: Date?, now: Date = .now) -> String {
        guard let date else { return "No logs yet" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
