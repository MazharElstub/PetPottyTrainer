import Foundation

public enum InsightsEngine {
    public static func snapshot(events: [PottyEventRecord], query: InsightRangeQuery, calendar: Calendar = .pet) -> InsightSnapshot {
        let filtered = events
            .filter { !$0.isDeleted && $0.petID == query.petID }
            .filter { $0.occurredAt >= query.startDate && $0.occurredAt <= query.endDate }
            .sorted { $0.occurredAt < $1.occurredAt }

        var totals = DailyCounts()
        for event in filtered {
            switch event.eventType {
            case .pee:
                totals.pee += 1
            case .poo:
                totals.poo += 1
            case .accident:
                totals.accident += 1
            }
        }

        let peeIntervals = intervalsMinutes(for: filtered, type: .pee)
        let pooIntervals = intervalsMinutes(for: filtered, type: .poo)

        let longestGapMinutes: Int?
        if filtered.count < 2 {
            longestGapMinutes = nil
        } else {
            longestGapMinutes = zip(filtered.dropFirst(), filtered).map {
                Int($0.0.occurredAt.timeIntervalSince($0.1.occurredAt) / 60)
            }.max()
        }

        let allTrend = dailyTrend(events: filtered, query: query, calendar: calendar, include: nil)
        let accidentTrend = dailyTrend(events: filtered, query: query, calendar: calendar, include: .accident)

        return InsightSnapshot(
            totals: totals,
            averagePeeIntervalMinutes: average(peeIntervals),
            averagePooIntervalMinutes: average(pooIntervals),
            longestGapMinutes: longestGapMinutes,
            trendPoints: allTrend,
            accidentTrend: accidentTrend
        )
    }

    public static func recentIntervalsMinutes(events: [PottyEventRecord], petID: UUID, type: PottyEventType, limit: Int = 8) -> [Int] {
        let filtered = events
            .filter { !$0.isDeleted && $0.petID == petID && $0.eventType == type }
            .sorted { $0.occurredAt < $1.occurredAt }

        let intervals = zip(filtered.dropFirst(), filtered).map {
            Int($0.0.occurredAt.timeIntervalSince($0.1.occurredAt) / 60)
        }
        return Array(intervals.suffix(limit)).filter { $0 > 0 }
    }

    private static func intervalsMinutes(for events: [PottyEventRecord], type: PottyEventType) -> [Int] {
        let filtered = events.filter { $0.eventType == type }
        return zip(filtered.dropFirst(), filtered).map {
            Int($0.0.occurredAt.timeIntervalSince($0.1.occurredAt) / 60)
        }.filter { $0 > 0 }
    }

    private static func average(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        return Int(Double(values.reduce(0, +)) / Double(values.count))
    }

    private static func dailyTrend(
        events: [PottyEventRecord],
        query: InsightRangeQuery,
        calendar: Calendar,
        include type: PottyEventType?
    ) -> [InsightPoint] {
        var buckets: [Date: Int] = [:]

        var cursor = query.startDate.startOfDay(using: calendar)
        let end = query.endDate.startOfDay(using: calendar)
        while cursor <= end {
            buckets[cursor] = 0
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        for event in events {
            guard type == nil || event.eventType == type else { continue }
            let day = event.occurredAt.startOfDay(using: calendar)
            buckets[day, default: 0] += 1
        }

        return buckets.keys.sorted().map { InsightPoint(date: $0, count: buckets[$0, default: 0]) }
    }
}
