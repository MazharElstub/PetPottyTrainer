import Foundation

enum InsightMetricKind: String, Identifiable, CaseIterable {
    case medianPeeGap
    case medianPooGap
    case dailyFrequency
    case accidentRiskWindow
    case meanPeeGap
    case meanPooGap
    case longestGap

    var id: String { rawValue }

    var title: String {
        switch self {
        case .medianPeeGap:
            return "Median time between pees"
        case .medianPooGap:
            return "Median time between poos"
        case .dailyFrequency:
            return "Daily frequency"
        case .accidentRiskWindow:
            return "Accident risk window"
        case .meanPeeGap:
            return "Mean pee gap"
        case .meanPooGap:
            return "Mean poo gap"
        case .longestGap:
            return "Longest gap"
        }
    }

    var interpretation: String {
        switch self {
        case .medianPeeGap:
            return "Shows the typical daytime gap between pee events."
        case .medianPooGap:
            return "Shows the typical daytime gap between poo events."
        case .dailyFrequency:
            return "Shows the usual number of pees and poos per tracked day."
        case .accidentRiskWindow:
            return "Shows which part of the day accidents cluster in most often."
        case .meanPeeGap:
            return "Shows the average pee interval, including long and unusual gaps."
        case .meanPooGap:
            return "Shows the average poo interval, including unusually long gaps."
        case .longestGap:
            return "Shows the single longest gap between logged events."
        }
    }

    var context: String {
        switch self {
        case .medianPeeGap, .medianPooGap, .meanPeeGap, .meanPooGap, .longestGap:
            return "Higher values mean longer gaps. Lower values mean the event is happening more often."
        case .dailyFrequency:
            return "Higher values mean more bathroom events during tracked time. Lower values mean fewer events during tracked time."
        case .accidentRiskWindow:
            return "Higher bars mean more accidents happened in that part of the day."
        }
    }
}

enum InsightDrillDownBucket: Equatable, Hashable {
    case daily
    case weekly
}

enum InsightDrillDownChartStyle: Equatable, Hashable {
    case singleLine
    case dualLine
    case groupedBars
}

enum InsightDrillDownSeriesKind: String, Identifiable, CaseIterable {
    case primary
    case secondary
    case morning
    case afternoon
    case evening
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .primary:
            return "Primary"
        case .secondary:
            return "Secondary"
        case .morning:
            return "Morning"
        case .afternoon:
            return "Afternoon"
        case .evening:
            return "Evening"
        case .night:
            return "Night"
        }
    }
}

enum InsightDrillDownTrendDirection: Equatable, Hashable {
    case up
    case down
    case flat
    case unavailable
}

struct InsightDrillDownPoint: Identifiable, Hashable {
    let date: Date
    let value: Double

    var id: Date { date }
}

struct InsightDrillDownSeries: Identifiable, Hashable {
    let kind: InsightDrillDownSeriesKind
    let title: String
    let points: [InsightDrillDownPoint]

    var id: InsightDrillDownSeriesKind { kind }
}

struct InsightMetricDrillDown: Identifiable, Hashable {
    let metric: InsightMetricKind
    let title: String
    let headlineValue: String
    let interpretation: String
    let context: String
    let chartStyle: InsightDrillDownChartStyle
    let bucket: InsightDrillDownBucket
    let series: [InsightDrillDownSeries]
    let currentValueText: String
    let previousValueText: String?
    let trendDirection: InsightDrillDownTrendDirection

    var id: InsightMetricKind { metric }
}

enum InsightsMetricDrillDownBuilder {
    static func build(
        metric: InsightMetricKind,
        events: [PottyEventRecord],
        coveragePeriods: [CareCoveragePeriod],
        snapshot: InsightSnapshot,
        selectedRangeDays: Int,
        now: Date = .now,
        calendar: Calendar = .pet
    ) -> InsightMetricDrillDown {
        let bucket: InsightDrillDownBucket = selectedRangeDays == 7 ? .daily : .weekly
        let periods = periods(for: bucket, now: now, calendar: calendar)

        switch metric {
        case .medianPeeGap:
            let series = lineSeries(for: periods, events: events, calendar: calendar) { bucketEvents in
                median(intervals(for: bucketEvents, type: .pee, coveragePeriods: coveragePeriods)).map(Double.init)
            }
            return linePayload(
                metric: metric,
                currentValue: durationText(snapshot.medianPeeIntervalMinutes),
                previousValue: previousValueText(from: series.points),
                series: series,
                bucket: bucket
            )
        case .medianPooGap:
            let series = lineSeries(for: periods, events: events, calendar: calendar) { bucketEvents in
                median(intervals(for: bucketEvents, type: .poo, coveragePeriods: coveragePeriods)).map(Double.init)
            }
            return linePayload(
                metric: metric,
                currentValue: durationText(snapshot.medianPooIntervalMinutes),
                previousValue: previousValueText(from: series.points),
                series: series,
                bucket: bucket
            )
        case .meanPeeGap:
            let series = lineSeries(for: periods, events: events, calendar: calendar) { bucketEvents in
                average(intervals(for: bucketEvents, type: .pee, coveragePeriods: coveragePeriods)).map(Double.init)
            }
            return linePayload(
                metric: metric,
                currentValue: durationText(snapshot.averagePeeIntervalMinutes),
                previousValue: previousValueText(from: series.points),
                series: series,
                bucket: bucket
            )
        case .meanPooGap:
            let series = lineSeries(for: periods, events: events, calendar: calendar) { bucketEvents in
                average(intervals(for: bucketEvents, type: .poo, coveragePeriods: coveragePeriods)).map(Double.init)
            }
            return linePayload(
                metric: metric,
                currentValue: durationText(snapshot.averagePooIntervalMinutes),
                previousValue: previousValueText(from: series.points),
                series: series,
                bucket: bucket
            )
        case .longestGap:
            let series = lineSeries(for: periods, events: events, calendar: calendar) { bucketEvents in
                longestGap(in: bucketEvents, coveragePeriods: coveragePeriods).map(Double.init)
            }
            return linePayload(
                metric: metric,
                currentValue: durationText(snapshot.longestGapMinutes),
                previousValue: previousValueText(from: series.points),
                series: series,
                bucket: bucket
            )
        case .dailyFrequency:
            let peeSeries = frequencySeries(for: periods, events: events, type: .pee, bucket: bucket, calendar: calendar)
            let pooSeries = frequencySeries(for: periods, events: events, type: .poo, bucket: bucket, calendar: calendar)
            let currentText = "\(frequencyText(snapshot.averagePeesPerDay)) pee • \(frequencyText(snapshot.averagePoosPerDay)) poo"
            let previousText = previousFrequencyText(peePoints: peeSeries.points, pooPoints: pooSeries.points)
            return InsightMetricDrillDown(
                metric: metric,
                title: metric.title,
                headlineValue: currentText,
                interpretation: metric.interpretation,
                context: metric.context,
                chartStyle: .dualLine,
                bucket: bucket,
                series: [
                    InsightDrillDownSeries(kind: .primary, title: "Pees / day", points: peeSeries.points),
                    InsightDrillDownSeries(kind: .secondary, title: "Poos / day", points: pooSeries.points)
                ],
                currentValueText: currentText,
                previousValueText: previousText,
                trendDirection: dualTrendDirection(primary: peeSeries.points, secondary: pooSeries.points)
            )
        case .accidentRiskWindow:
            let grouped = daypartSeries(for: periods, events: events, calendar: calendar)
            let previousText = previousAccidentWindowText(from: grouped)
            return InsightMetricDrillDown(
                metric: metric,
                title: metric.title,
                headlineValue: accidentWindowHeadline(from: snapshot),
                interpretation: metric.interpretation,
                context: metric.context,
                chartStyle: .groupedBars,
                bucket: bucket,
                series: grouped,
                currentValueText: accidentWindowHeadline(from: snapshot),
                previousValueText: previousText,
                trendDirection: accidentTrendDirection(from: grouped)
            )
        }
    }

    private static func linePayload(
        metric: InsightMetricKind,
        currentValue: String,
        previousValue: String?,
        series: InsightDrillDownSeries,
        bucket: InsightDrillDownBucket
    ) -> InsightMetricDrillDown {
        InsightMetricDrillDown(
            metric: metric,
            title: metric.title,
            headlineValue: currentValue,
            interpretation: metric.interpretation,
            context: metric.context,
            chartStyle: .singleLine,
            bucket: bucket,
            series: [series],
            currentValueText: currentValue,
            previousValueText: previousValue,
            trendDirection: lineTrendDirection(from: series.points)
        )
    }

    private static func periods(for bucket: InsightDrillDownBucket, now: Date, calendar: Calendar) -> [DateInterval] {
        let endDay = now.startOfDay(using: calendar)
        let currentEndExclusive = calendar.date(byAdding: .day, value: 1, to: endDay) ?? now
        switch bucket {
        case .daily:
            return (0..<42).reversed().compactMap { offset in
                guard let end = calendar.date(byAdding: .day, value: -offset, to: currentEndExclusive),
                      let start = calendar.date(byAdding: .day, value: -1, to: end) else {
                    return nil
                }
                return DateInterval(start: start, end: end)
            }
        case .weekly:
            return (0..<8).reversed().compactMap { offset in
                guard let end = calendar.date(byAdding: .day, value: -(offset * 7), to: currentEndExclusive),
                      let start = calendar.date(byAdding: .day, value: -7, to: end) else {
                    return nil
                }
                return DateInterval(start: start, end: end)
            }
        }
    }

    private static func lineSeries(
        for periods: [DateInterval],
        events: [PottyEventRecord],
        calendar: Calendar,
        value: ([PottyEventRecord]) -> Double?
    ) -> InsightDrillDownSeries {
        let points = periods.compactMap { period -> InsightDrillDownPoint? in
            let bucketEvents = eventsInPeriod(events, period: period)
            guard let metricValue = value(bucketEvents) else { return nil }
            return InsightDrillDownPoint(date: chartDate(for: period, calendar: calendar), value: metricValue)
        }

        return InsightDrillDownSeries(kind: .primary, title: "Trend", points: points)
    }

    private static func frequencySeries(
        for periods: [DateInterval],
        events: [PottyEventRecord],
        type: PottyEventType,
        bucket: InsightDrillDownBucket,
        calendar: Calendar
    ) -> InsightDrillDownSeries {
        let points = periods.map { period in
            let bucketEvents = eventsInPeriod(events, period: period)
            return InsightDrillDownPoint(
                date: chartDate(for: period, calendar: calendar),
                value: dailyFrequency(bucketEvents, type: type, bucket: bucket)
            )
        }
        let kind: InsightDrillDownSeriesKind = type == .pee ? .primary : .secondary
        let title = type == .pee ? "Pees / day" : "Poos / day"
        return InsightDrillDownSeries(kind: kind, title: title, points: points)
    }

    private static func daypartSeries(
        for periods: [DateInterval],
        events: [PottyEventRecord],
        calendar: Calendar
    ) -> [InsightDrillDownSeries] {
        let dayparts = AccidentDaypart.allCases
        return dayparts.map { daypart in
            let kind: InsightDrillDownSeriesKind
            switch daypart {
            case .morning: kind = .morning
            case .afternoon: kind = .afternoon
            case .evening: kind = .evening
            case .night: kind = .night
            }

            let points = periods.map { period -> InsightDrillDownPoint in
                let bucketEvents = eventsInPeriod(events, period: period).filter { $0.eventType == .accident }
                let count = bucketEvents.filter { accident in
                    accidentDaypart(for: accident.occurredAt, calendar: calendar) == daypart
                }.count
                return InsightDrillDownPoint(date: chartDate(for: period, calendar: calendar), value: Double(count))
            }

            return InsightDrillDownSeries(kind: kind, title: daypart.displayName, points: points)
        }
    }

    private static func eventsInPeriod(_ events: [PottyEventRecord], period: DateInterval) -> [PottyEventRecord] {
        events
            .filter { !$0.isDeleted && period.contains($0.occurredAt) }
            .sorted { $0.occurredAt < $1.occurredAt }
    }

    private static func chartDate(for period: DateInterval, calendar: Calendar) -> Date {
        calendar.date(byAdding: .second, value: -1, to: period.end) ?? period.start
    }

    private static func intervals(
        for events: [PottyEventRecord],
        type: PottyEventType,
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
        }
        .filter { $0 > 0 }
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

    private static func longestGap(in events: [PottyEventRecord], coveragePeriods: [CareCoveragePeriod]) -> Int? {
        guard events.count > 1 else { return nil }
        return zip(events.dropFirst(), events).map {
            CareCoverageEngine.observedMinutes(between: $0.1.occurredAt, and: $0.0.occurredAt, excluding: coveragePeriods)
        }.max()
    }

    private static func dailyFrequency(_ events: [PottyEventRecord], type: PottyEventType, bucket: InsightDrillDownBucket) -> Double {
        let count = events.filter { $0.eventType == type }.count
        switch bucket {
        case .daily:
            return Double(count)
        case .weekly:
            return Double(count) / 7.0
        }
    }

    private static func accidentDaypart(for date: Date, calendar: Calendar) -> AccidentDaypart {
        let hour = calendar.component(.hour, from: date)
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

    private static func durationText(_ value: Int?) -> String {
        guard let value else { return "--" }
        return WidgetSupport.elapsedText(fromMinutes: value)
    }

    private static func frequencyText(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.1f", value)
    }

    private static func lineTrendDirection(from points: [InsightDrillDownPoint]) -> InsightDrillDownTrendDirection {
        guard points.count >= 2,
              let previous = points.dropLast().last?.value,
              let current = points.last?.value else {
            return .unavailable
        }
        if current > previous { return .up }
        if current < previous { return .down }
        return .flat
    }

    private static func dualTrendDirection(primary: [InsightDrillDownPoint], secondary: [InsightDrillDownPoint]) -> InsightDrillDownTrendDirection {
        guard let primaryCurrent = primary.last?.value,
              let primaryPrevious = primary.dropLast().last?.value,
              let secondaryCurrent = secondary.last?.value,
              let secondaryPrevious = secondary.dropLast().last?.value else {
            return .unavailable
        }
        let current = primaryCurrent + secondaryCurrent
        let previous = primaryPrevious + secondaryPrevious
        if current > previous { return .up }
        if current < previous { return .down }
        return .flat
    }

    private static func previousValueText(from points: [InsightDrillDownPoint]) -> String? {
        guard points.count >= 2 else { return nil }
        return durationText(Int(points[points.count - 2].value.rounded()))
    }

    private static func previousFrequencyText(peePoints: [InsightDrillDownPoint], pooPoints: [InsightDrillDownPoint]) -> String? {
        guard peePoints.count >= 2, pooPoints.count >= 2 else { return nil }
        let pee = String(format: "%.1f", peePoints[peePoints.count - 2].value)
        let poo = String(format: "%.1f", pooPoints[pooPoints.count - 2].value)
        return "\(pee) pee • \(poo) poo"
    }

    private static func accidentWindowHeadline(from snapshot: InsightSnapshot) -> String {
        snapshot.accidentLikelyDaypart?.daypart.displayName ?? "No accident pattern"
    }

    private static func previousAccidentWindowText(from series: [InsightDrillDownSeries]) -> String? {
        let previousIndex = (series.first?.points.count ?? 0) - 2
        guard previousIndex >= 0 else { return nil }
        let values: [(InsightDrillDownSeries, Double)] = series.map { ($0, $0.points[previousIndex].value) }
        guard let max = values.max(by: { $0.1 < $1.1 }), max.1 > 0 else { return "No accidents" }
        return "\(max.0.title) (\(Int(max.1)))"
    }

    private static func accidentTrendDirection(from series: [InsightDrillDownSeries]) -> InsightDrillDownTrendDirection {
        guard let firstSeries = series.first, firstSeries.points.count >= 2 else {
            return .unavailable
        }
        let lastIndex = firstSeries.points.count - 1
        let previousIndex = firstSeries.points.count - 2
        let currentTotal = series.reduce(0.0) { $0 + $1.points[lastIndex].value }
        let previousTotal = series.reduce(0.0) { $0 + $1.points[previousIndex].value }
        if currentTotal > previousTotal { return .up }
        if currentTotal < previousTotal { return .down }
        return .flat
    }
}
