import Foundation

public enum CareStatusLevel: String, Codable, CaseIterable, Sendable {
    case unknown
    case normal
    case warning
    case critical
}

public enum WidgetSupport {
    public static func minutesText(since date: Date?, now: Date = .now) -> String {
        guard let date else { return "--" }
        return "\(max(0, Int(now.timeIntervalSince(date) / 60))) min"
    }

    public static func elapsedText(since date: Date?, now: Date = .now) -> String {
        guard let date else { return "--" }
        return elapsedText(fromMinutes: minutesSince(since: date, now: now) ?? 0)
    }

    public static func elapsedText(fromMinutes minutes: Int) -> String {
        let safeMinutes = max(0, minutes)
        if safeMinutes < 60 {
            return "\(safeMinutes)m"
        }

        if safeMinutes < 24 * 60 {
            let hours = safeMinutes / 60
            let remainingMinutes = safeMinutes % 60
            return "\(hours)h \(remainingMinutes)m"
        }

        return dayHourText(fromMinutes: safeMinutes)
    }

    public static func hourScaleText(
        fromMinutes minutes: Int,
        rounding: FloatingPointRoundingRule = .down
    ) -> String {
        let safeMinutes = max(0, minutes)
        let roundedHours = max(0, Int((Double(safeMinutes) / 60).rounded(rounding)))
        let normalizedHours = max(roundedHours, safeMinutes > 0 ? 1 : 0)

        if normalizedHours < 24 {
            return "\(normalizedHours)h"
        }

        let days = normalizedHours / 24
        let hours = normalizedHours % 24
        return "\(days)d \(String(format: "%02d", hours))hr"
    }

    public static func dayHourText(fromMinutes minutes: Int) -> String {
        let safeMinutes = max(0, minutes)
        let totalHours = safeMinutes / 60
        let days = totalHours / 24
        let hours = totalHours % 24
        return "\(days)d \(String(format: "%02d", hours))hr"
    }

    public static func minutesSince(since date: Date?, now: Date = .now) -> Int? {
        guard let date else { return nil }
        return max(0, Int(now.timeIntervalSince(date) / 60))
    }

    public static func statusLevel(
        since date: Date?,
        thresholds: CareStatusThresholds,
        now: Date = .now
    ) -> CareStatusLevel {
        statusLevel(minutesSince: minutesSince(since: date, now: now), thresholds: thresholds)
    }

    public static func statusLevel(minutesSince: Int?, thresholds: CareStatusThresholds) -> CareStatusLevel {
        guard let minutesSince else {
            return .unknown
        }

        let normalized = thresholds.normalized()
        if minutesSince >= normalized.criticalMinutes {
            return .critical
        }
        if minutesSince >= normalized.warningMinutes {
            return .warning
        }
        return .normal
    }

    public static func relativeTimeText(from date: Date?, now: Date = .now) -> String {
        guard let date else { return "No logs yet" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

@available(*, deprecated, renamed: "CareStatusLevel")
public typealias PottyStatusLevel = CareStatusLevel
