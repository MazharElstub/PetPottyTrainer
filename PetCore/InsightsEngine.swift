import Foundation

public enum InsightsEngine {
    public static func snapshot(
        events: [CareEventRecord],
        coveragePeriods: [CareCoveragePeriod] = [],
        query: InsightRangeQuery,
        calendar: Calendar = .pet
    ) -> InsightSnapshot {
        let rangeStart = query.startDate
        let rangeEnd = endOfDay(for: query.endDate, calendar: calendar)
        let filtered = events
            .filter { !$0.isDeleted && $0.petID == query.petID }
            .filter { $0.occurredAt >= rangeStart && $0.occurredAt <= rangeEnd }
            .sorted { $0.occurredAt < $1.occurredAt }
        let filteredCoverage = coveragePeriods
            .filter { !$0.isDeleted && $0.petID == query.petID }
            .sorted { $0.startedAt < $1.startedAt }
        let accidentTierAnalytics = AccidentStreakEngine.analytics(
            events: events,
            petID: query.petID,
            range: DateInterval(start: rangeStart, end: rangeEnd.addingTimeInterval(1)),
            calendar: calendar
        )

        var totals = DailyCounts()
        for event in filtered {
            switch event.eventType {
            case .pee:
                totals.pee += 1
            case .poo:
                totals.poo += 1
            case .accident:
                totals.accident += 1
            case .litterClean:
                totals.litterClean += 1
            }
        }

        let peeIntervals = intervalsMinutes(for: filtered, type: .pee, coveragePeriods: filteredCoverage)
        let pooIntervals = intervalsMinutes(for: filtered, type: .poo, coveragePeriods: filteredCoverage)
        let litterIntervals = intervalsMinutes(for: filtered, type: .litterClean, coveragePeriods: filteredCoverage)
        let dayCount = max(1, calendar.dateComponents([.day], from: query.startDate.startOfDay(using: calendar), to: query.endDate.startOfDay(using: calendar)).day.map { $0 + 1 } ?? 1)
        let equivalentTrackedDays = max(
            0,
            CareCoverageEngine.equivalentTrackedDays(
                periods: filteredCoverage,
                start: rangeStart,
                end: rangeEnd
            )
        )
        let coverageMinutes = CareCoverageEngine.coverageMinutes(between: rangeStart, and: rangeEnd, periods: filteredCoverage)

        let longestGapMinutes: Int?
        if filtered.count < 2 {
            longestGapMinutes = nil
        } else {
            longestGapMinutes = zip(filtered.dropFirst(), filtered).map {
                CareCoverageEngine.observedMinutes(
                    between: $0.1.occurredAt,
                    and: $0.0.occurredAt,
                    excluding: filteredCoverage
                )
            }.max()
        }

        let allTrend = dailyTrend(events: filtered, query: query, calendar: calendar, include: nil)
        let dailyPeeTrend = dailyTrend(events: filtered, query: query, calendar: calendar, include: .pee)
        let dailyPooTrend = dailyTrend(events: filtered, query: query, calendar: calendar, include: .poo)
        let dailyLitterCleanTrend = dailyTrend(events: filtered, query: query, calendar: calendar, include: .litterClean)
        let accidentTrend = dailyTrend(events: filtered, query: query, calendar: calendar, include: .accident)
        let accidentLikelyDaypart = accidentDaypartInsight(events: filtered, calendar: calendar)
        let weeklyAccidentStats = weeklyAccidentStats(events: filtered, query: query, calendar: calendar)

        return InsightSnapshot(
            totals: totals,
            averagePeeIntervalMinutes: average(peeIntervals),
            averagePooIntervalMinutes: average(pooIntervals),
            averageLitterCleanIntervalMinutes: average(litterIntervals),
            medianPeeIntervalMinutes: median(peeIntervals),
            medianPooIntervalMinutes: median(pooIntervals),
            medianLitterCleanIntervalMinutes: median(litterIntervals),
            averagePeesPerDay: equivalentTrackedDays > 0 ? Double(totals.pee) / equivalentTrackedDays : nil,
            averagePoosPerDay: equivalentTrackedDays > 0 ? Double(totals.poo) / equivalentTrackedDays : nil,
            averageLitterCleansPerDay: Double(totals.litterClean) / Double(dayCount),
            longestGapMinutes: longestGapMinutes,
            accidentLikelyDaypart: accidentLikelyDaypart,
            weeklyAccidentStats: weeklyAccidentStats,
            trendPoints: allTrend,
            dailyPeeTrend: dailyPeeTrend,
            dailyPooTrend: dailyPooTrend,
            dailyLitterCleanTrend: dailyLitterCleanTrend,
            accidentTrend: accidentTrend,
            coverageMinutes: coverageMinutes,
            equivalentTrackedDays: equivalentTrackedDays,
            coverageCategoryBreakdown: CareCoverageEngine.categoryBreakdown(periods: filteredCoverage, start: rangeStart, end: rangeEnd),
            coverageTrend: CareCoverageEngine.coverageTrend(periods: filteredCoverage, start: rangeStart, end: rangeEnd, calendar: calendar),
            bestAccidentTier: accidentTierAnalytics.bestTier,
            mostTimeSpentAccidentTier: accidentTierAnalytics.mostTimeSpentTier,
            accidentTierHistory: accidentTierAnalytics.tierHistory,
            accidentTierTrend: accidentTierAnalytics.trend,
            accidentTierAverageScore: accidentTierAnalytics.currentAverageScore,
            previousAccidentTierAverageScore: accidentTierAnalytics.previousAverageScore,
            accidentTierScoreDelta: accidentTierAnalytics.scoreDelta
        )
    }

    public static func recentIntervalsMinutes(
        events: [CareEventRecord],
        coveragePeriods: [CareCoveragePeriod] = [],
        petID: UUID,
        type: CareEventType,
        limit: Int = 8
    ) -> [Int] {
        let filtered = events
            .filter { !$0.isDeleted && $0.petID == petID && $0.eventType == type }
            .sorted { $0.occurredAt < $1.occurredAt }

        let intervals = zip(filtered, filtered.dropFirst()).compactMap { previous, current -> Int? in
            guard !CareCoverageEngine.intervalOverlapsCoverage(
                start: previous.occurredAt,
                end: current.occurredAt,
                periods: coveragePeriods
            ) else {
                return nil
            }
            return Int(current.occurredAt.timeIntervalSince(previous.occurredAt) / 60)
        }
        return Array(intervals.suffix(limit)).filter { $0 > 0 }
    }

    private static func intervalsMinutes(
        for events: [CareEventRecord],
        type: CareEventType,
        coveragePeriods: [CareCoveragePeriod]
    ) -> [Int] {
        let filtered = events.filter { $0.eventType == type }
        return zip(filtered.dropFirst(), filtered).compactMap {
            guard !CareCoverageEngine.intervalOverlapsCoverage(
                start: $0.1.occurredAt,
                end: $0.0.occurredAt,
                periods: coveragePeriods
            ) else {
                return nil
            }
            return Int($0.0.occurredAt.timeIntervalSince($0.1.occurredAt) / 60)
        }.filter { $0 > 0 }
    }

    private static func average(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        return Int(Double(values.reduce(0, +)) / Double(values.count))
    }

    private static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }

    private static func accidentDaypartInsight(events: [CareEventRecord], calendar: Calendar) -> AccidentDaypartInsight? {
        let accidents = events.filter { $0.eventType == .accident }
        guard !accidents.isEmpty else { return nil }

        var buckets: [AccidentDaypart: Int] = Dictionary(uniqueKeysWithValues: AccidentDaypart.allCases.map { ($0, 0) })
        for accident in accidents {
            let hour = calendar.component(.hour, from: accident.occurredAt)
            buckets[daypart(forHour: hour), default: 0] += 1
        }

        guard let best = AccidentDaypart.allCases.max(by: { buckets[$0, default: 0] < buckets[$1, default: 0] }) else {
            return nil
        }

        let count = buckets[best, default: 0]
        return AccidentDaypartInsight(
            daypart: best,
            accidentCount: count,
            shareOfAccidents: Double(count) / Double(accidents.count)
        )
    }

    private static func weeklyAccidentStats(events: [CareEventRecord], query: InsightRangeQuery, calendar: Calendar) -> [WeeklyAccidentStat] {
        let accidents = events.filter { $0.eventType == .accident }
        let rangeStart = query.startDate.startOfDay(using: calendar)
        let rangeEnd = query.endDate.startOfDay(using: calendar)
        let totalDays = max(1, calendar.dateComponents([.day], from: rangeStart, to: rangeEnd).day.map { $0 + 1 } ?? 1)
        let fullWeekCount = totalDays / 7
        guard fullWeekCount > 0 else { return [] }

        var stats: [WeeklyAccidentStat] = []
        stats.reserveCapacity(fullWeekCount)

        for weekIndex in 0..<fullWeekCount {
            guard let weekStart = calendar.date(byAdding: .day, value: weekIndex * 7, to: rangeStart),
                  let weekEndExclusive = calendar.date(byAdding: .day, value: 7, to: weekStart),
                  let weekEnd = calendar.date(byAdding: .second, value: -1, to: weekEndExclusive)
            else {
                continue
            }

            let weekAccidents = accidents.filter { event in
                event.occurredAt >= weekStart && event.occurredAt < weekEndExclusive
            }.count

            let previousCount = stats.last?.accidentCount
            let delta = previousCount.map { weekAccidents - $0 }
            let direction: WeeklyTrendDirection
            if let delta {
                if delta < 0 {
                    direction = .improving
                } else if delta > 0 {
                    direction = .worsening
                } else {
                    direction = .stable
                }
            } else {
                direction = .stable
            }

            stats.append(
                WeeklyAccidentStat(
                    weekStart: weekStart,
                    weekEnd: weekEnd,
                    accidentCount: weekAccidents,
                    accidentsPerDay: Double(weekAccidents) / 7.0,
                    deltaFromPreviousWeek: delta,
                    trendDirection: direction
                )
            )
        }

        return stats
    }

    private static func daypart(forHour hour: Int) -> AccidentDaypart {
        switch hour {
        case 6..<12:
            return .morning
        case 12..<18:
            return .afternoon
        case 18..<24:
            return .evening
        default:
            return .night
        }
    }

    private static func dailyTrend(
        events: [CareEventRecord],
        query: InsightRangeQuery,
        calendar: Calendar,
        include type: CareEventType?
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

    private static func endOfDay(for date: Date, calendar: Calendar) -> Date {
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: date.startOfDay(using: calendar)),
              let endOfDay = calendar.date(byAdding: .second, value: -1, to: nextDay) else {
            return date
        }
        return endOfDay
    }
}
