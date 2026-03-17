import Foundation

public enum CareCoverageEngine {
    public static func activePeriod(
        in periods: [CareCoveragePeriod],
        now: Date = .now
    ) -> CareCoveragePeriod? {
        periods
            .filter { !$0.isDeleted && $0.startedAt <= now && ($0.endedAt == nil || ($0.endedAt ?? now) > now) }
            .sorted { $0.startedAt > $1.startedAt }
            .first
    }

    public static func coverageMinutes(
        between start: Date,
        and end: Date,
        periods: [CareCoveragePeriod]
    ) -> Int {
        guard end > start else { return 0 }
        let interval = DateInterval(start: start, end: end)
        let merged = mergedIntervals(overlapping: interval, periods: periods)
        let seconds = merged.reduce(0.0) { $0 + $1.duration }
        return max(0, Int(seconds / 60))
    }

    public static func observedMinutes(
        between start: Date,
        and end: Date,
        excluding periods: [CareCoveragePeriod]
    ) -> Int {
        guard end > start else { return 0 }
        let totalMinutes = Int(end.timeIntervalSince(start) / 60)
        return max(0, totalMinutes - coverageMinutes(between: start, and: end, periods: periods))
    }

    public static func intervalOverlapsCoverage(
        start: Date,
        end: Date,
        periods: [CareCoveragePeriod]
    ) -> Bool {
        coverageMinutes(between: start, and: end, periods: periods) > 0
    }

    public static func equivalentTrackedDays(
        periods: [CareCoveragePeriod],
        start: Date,
        end: Date
    ) -> Double {
        guard end > start else { return 0 }
        let totalMinutes = Int(end.timeIntervalSince(start) / 60)
        guard totalMinutes > 0 else { return 0 }
        let trackedMinutes = max(0, totalMinutes - coverageMinutes(between: start, and: end, periods: periods))
        return Double(trackedMinutes) / 1440.0
    }

    public static func categoryBreakdown(
        periods: [CareCoveragePeriod],
        start: Date,
        end: Date
    ) -> [CoverageCategorySummary] {
        let categories = Dictionary(grouping: relevantPeriods(periods, overlapping: DateInterval(start: start, end: end)), by: \.category)
        return CareCoverageCategory.allCases.compactMap { category in
            let grouped = categories[category] ?? []
            let totalMinutes = grouped.reduce(0) { partial, period in
                partial + clippedMinutes(for: period, within: DateInterval(start: start, end: end))
            }
            guard !grouped.isEmpty || totalMinutes > 0 else { return nil }
            return CoverageCategorySummary(category: category, count: grouped.count, totalMinutes: totalMinutes)
        }
    }

    public static func coverageTrend(
        periods: [CareCoveragePeriod],
        start: Date,
        end: Date,
        calendar: Calendar = .pet
    ) -> [CoverageTrendPoint] {
        guard end >= start else { return [] }

        var points: [CoverageTrendPoint] = []
        var dayStart = start.startOfDay(using: calendar)
        let finalDay = end.startOfDay(using: calendar)
        let visiblePeriods = relevantPeriods(periods, overlapping: DateInterval(start: start, end: end))

        while dayStart <= finalDay {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
            let dayInterval = DateInterval(start: dayStart, end: nextDay)
            for category in CareCoverageCategory.allCases {
                let minutes = visiblePeriods
                    .filter { $0.category == category }
                    .reduce(0) { $0 + clippedMinutes(for: $1, within: dayInterval) }
                if minutes > 0 {
                    points.append(CoverageTrendPoint(date: dayStart, category: category, minutes: minutes))
                }
            }
            dayStart = nextDay
        }

        return points
    }

    public static func clip(
        period: CareCoveragePeriod,
        to interval: DateInterval,
        now: Date = .now
    ) -> DateInterval? {
        guard !period.isDeleted else { return nil }
        let effectiveEnd = max(period.startedAt, period.endedAt ?? now)
        let clippedStart = max(period.startedAt, interval.start)
        let clippedEnd = min(effectiveEnd, interval.end)
        guard clippedEnd > clippedStart else { return nil }
        return DateInterval(start: clippedStart, end: clippedEnd)
    }

    private static func clippedMinutes(for period: CareCoveragePeriod, within interval: DateInterval) -> Int {
        Int((clip(period: period, to: interval)?.duration ?? 0) / 60)
    }

    private static func relevantPeriods(
        _ periods: [CareCoveragePeriod],
        overlapping interval: DateInterval
    ) -> [CareCoveragePeriod] {
        periods.filter { period in
            guard !period.isDeleted else { return false }
            let periodEnd = period.endedAt ?? .distantFuture
            return period.startedAt < interval.end && periodEnd > interval.start
        }
    }

    private static func mergedIntervals(
        overlapping interval: DateInterval,
        periods: [CareCoveragePeriod]
    ) -> [DateInterval] {
        let clipped = relevantPeriods(periods, overlapping: interval)
            .compactMap { clip(period: $0, to: interval, now: interval.end) }
            .sorted { $0.start < $1.start }

        var merged: [DateInterval] = []
        for current in clipped {
            guard let last = merged.last else {
                merged.append(current)
                continue
            }

            if current.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, current.end))
            } else {
                merged.append(current)
            }
        }
        return merged
    }
}
