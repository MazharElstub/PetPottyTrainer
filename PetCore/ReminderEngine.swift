import Foundation

public enum ReminderEngine {
    public static func baselineMinutesRange(forAgeWeeks ageWeeks: Int) -> ClosedRange<Int> {
        switch ageWeeks {
        case ..<8:
            return 45...75
        case 8...12:
            return 60...90
        case 13...16:
            return 90...150
        case 17...24:
            return 150...210
        default:
            return 180...300
        }
    }

    public static func recommendedIntervalMinutes(ageWeeks: Int, recentIntervalsMinutes: [Int]) -> Int {
        let baseline = baselineMinutesRange(forAgeWeeks: ageWeeks)
        let baselineMidpoint = (baseline.lowerBound + baseline.upperBound) / 2

        guard !recentIntervalsMinutes.isEmpty else {
            return baselineMidpoint
        }

        let sorted = recentIntervalsMinutes.sorted()
        let median = sorted[sorted.count / 2]
        // Blend baseline and observed behavior to keep reminders adaptive but stable.
        let blended = Int(Double(baselineMidpoint) * 0.6 + Double(median) * 0.4)
        return min(baseline.upperBound, max(baseline.lowerBound, blended))
    }

    public static func isInQuietHours(date: Date, startMinutes: Int, endMinutes: Int, calendar: Calendar = .pet) -> Bool {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)

        if startMinutes == endMinutes {
            return false
        }
        if startMinutes < endMinutes {
            return (startMinutes..<endMinutes).contains(minuteOfDay)
        }
        // Quiet hours crossing midnight.
        return minuteOfDay >= startMinutes || minuteOfDay < endMinutes
    }

    public static func nextReminderDate(
        now: Date,
        lastPottyAt: Date?,
        ageWeeks: Int,
        config: ReminderConfig,
        recentIntervalsMinutes: [Int],
        coveragePeriods: [CareCoveragePeriod] = []
    ) -> Date? {
        guard config.enabled else { return nil }
        if activeCoveragePause(periods: coveragePeriods, now: now) {
            return nil
        }

        let intervalMinutes: Int
        switch config.mode {
        case .manual:
            intervalMinutes = max(15, config.manualIntervalMinutes ?? 120)
        case .smart:
            intervalMinutes = recommendedIntervalMinutes(ageWeeks: ageWeeks, recentIntervalsMinutes: recentIntervalsMinutes)
        }

        let observedMinutes = lastPottyAt.map {
            CareCoverageEngine.observedMinutes(between: $0, and: now, excluding: coveragePeriods)
        } ?? 0
        let remainingMinutes = max(0, intervalMinutes - observedMinutes)
        guard remainingMinutes > 0 else {
            return nil
        }

        var target = now.addingTimeInterval(TimeInterval(remainingMinutes * 60))

        if !isInQuietHours(date: target, startMinutes: config.quietHoursStartMinutes, endMinutes: config.quietHoursEndMinutes) {
            return target
        }

        var safety = 0
        while isInQuietHours(date: target, startMinutes: config.quietHoursStartMinutes, endMinutes: config.quietHoursEndMinutes) && safety < 7 {
            guard let adjusted = nextAllowedDateOutsideQuietHours(
                from: target,
                startMinutes: config.quietHoursStartMinutes,
                endMinutes: config.quietHoursEndMinutes
            ) else {
                break
            }
            target = adjusted
            safety += 1
        }
        return target
    }

    public static func nextStatusAlertDate(
        now: Date,
        lastEventAt: Date?,
        thresholdMinutes: Int,
        coveragePeriods: [CareCoveragePeriod] = []
    ) -> Date? {
        guard let lastEventAt else {
            return nil
        }
        if activeCoveragePause(periods: coveragePeriods, now: now) {
            return nil
        }

        let observedMinutes = CareCoverageEngine.observedMinutes(between: lastEventAt, and: now, excluding: coveragePeriods)
        let remainingMinutes = max(0, thresholdMinutes - observedMinutes)
        guard remainingMinutes > 0 else {
            return nil
        }

        return now.addingTimeInterval(TimeInterval(remainingMinutes * 60))
    }

    private static func activeCoveragePause(periods: [CareCoveragePeriod], now: Date) -> Bool {
        CareCoverageEngine.activePeriod(in: periods, now: now) != nil
    }

    private static func nextAllowedDateOutsideQuietHours(
        from date: Date,
        startMinutes: Int,
        endMinutes: Int,
        calendar: Calendar = .pet
    ) -> Date? {
        guard startMinutes != endMinutes else {
            return date
        }

        let startOfDay = date.startOfDay(using: calendar)
        let minuteOfDay = calendar.dateComponents([.hour, .minute], from: date).hour.map { ($0 * 60) + (calendar.dateComponents([.minute], from: date).minute ?? 0) } ?? 0

        if startMinutes < endMinutes {
            return calendar.date(byAdding: .minute, value: endMinutes, to: startOfDay)
        }

        if minuteOfDay >= startMinutes {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
                return nil
            }
            return calendar.date(byAdding: .minute, value: endMinutes, to: nextDay)
        }

        return calendar.date(byAdding: .minute, value: endMinutes, to: startOfDay)
    }
}
