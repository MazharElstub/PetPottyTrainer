import Foundation

public enum AccidentStreakTier: String, Codable, CaseIterable, Sendable {
    case starter
    case bronze
    case silver
    case gold
    case platinum
    case diamond

    public var levelNumber: Int {
        switch self {
        case .starter:
            return 1
        case .bronze:
            return 2
        case .silver:
            return 3
        case .gold:
            return 4
        case .platinum:
            return 5
        case .diamond:
            return 6
        }
    }

    public var displayName: String {
        switch self {
        case .starter:
            return "Lv\(levelNumber): Starter"
        case .bronze:
            return "Lv\(levelNumber): Bronze"
        case .silver:
            return "Lv\(levelNumber): Silver"
        case .gold:
            return "Lv\(levelNumber): Gold"
        case .platinum:
            return "Lv\(levelNumber): Platinum"
        case .diamond:
            return "Lv\(levelNumber): Diamond"
        }
    }

    public var shortDisplayName: String {
        switch self {
        case .starter:
            return "Starter"
        case .bronze:
            return "Bronze"
        case .silver:
            return "Silver"
        case .gold:
            return "Gold"
        case .platinum:
            return "Platinum"
        case .diamond:
            return "Diamond"
        }
    }

    public init?(levelNumber: Int) {
        guard let tier = AccidentStreakTier.allCases.first(where: { $0.levelNumber == levelNumber }) else {
            return nil
        }
        self = tier
    }
}

public struct AccidentTierDurationSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: AccidentStreakTier { tier }
    public var tier: AccidentStreakTier
    public var minutes: Int
    public var reachedCount: Int

    public init(tier: AccidentStreakTier, minutes: Int, reachedCount: Int) {
        self.tier = tier
        self.minutes = minutes
        self.reachedCount = reachedCount
    }
}

public struct AccidentTierTrendPoint: Codable, Hashable, Sendable, Identifiable {
    public var id: Date { date }
    public var date: Date
    public var averageScore: Double

    public init(date: Date, averageScore: Double) {
        self.date = date
        self.averageScore = averageScore
    }
}

public struct AccidentTierAnalytics: Hashable, Sendable {
    public var bestTier: AccidentStreakTier?
    public var mostTimeSpentTier: AccidentTierDurationSummary?
    public var tierHistory: [AccidentTierDurationSummary]
    public var trend: [AccidentTierTrendPoint]
    public var currentAverageScore: Double?
    public var previousAverageScore: Double?
    public var scoreDelta: Double?

    public init(
        bestTier: AccidentStreakTier?,
        mostTimeSpentTier: AccidentTierDurationSummary?,
        tierHistory: [AccidentTierDurationSummary],
        trend: [AccidentTierTrendPoint],
        currentAverageScore: Double?,
        previousAverageScore: Double?,
        scoreDelta: Double?
    ) {
        self.bestTier = bestTier
        self.mostTimeSpentTier = mostTimeSpentTier
        self.tierHistory = tierHistory
        self.trend = trend
        self.currentAverageScore = currentAverageScore
        self.previousAverageScore = previousAverageScore
        self.scoreDelta = scoreDelta
    }

    public static var empty: AccidentTierAnalytics {
        AccidentTierAnalytics(
            bestTier: nil,
            mostTimeSpentTier: nil,
            tierHistory: [],
            trend: [],
            currentAverageScore: nil,
            previousAverageScore: nil,
            scoreDelta: nil
        )
    }
}

public struct AccidentStreakSnapshot: Hashable, Sendable {
    public var streakMinutes: Int?
    public var streakDisplayText: String
    public var currentTier: AccidentStreakTier
    public var currentMilestoneDays: Int?
    public var nextMilestoneDays: Int?
    public var progressToNextMilestone: Double
    public var hasData: Bool

    public init(
        streakMinutes: Int?,
        streakDisplayText: String,
        currentTier: AccidentStreakTier,
        currentMilestoneDays: Int?,
        nextMilestoneDays: Int?,
        progressToNextMilestone: Double,
        hasData: Bool
    ) {
        self.streakMinutes = streakMinutes
        self.streakDisplayText = streakDisplayText
        self.currentTier = currentTier
        self.currentMilestoneDays = currentMilestoneDays
        self.nextMilestoneDays = nextMilestoneDays
        self.progressToNextMilestone = progressToNextMilestone
        self.hasData = hasData
    }

    public static var empty: AccidentStreakSnapshot {
        AccidentStreakSnapshot(
            streakMinutes: nil,
            streakDisplayText: "--",
            currentTier: .starter,
            currentMilestoneDays: nil,
            nextMilestoneDays: AccidentStreakEngine.milestoneDays.first,
            progressToNextMilestone: 0,
            hasData: false
        )
    }
}

public enum AccidentStreakEngine {
    public static let milestoneDays: [Int] = [1, 3, 7, 14, 30]

    private struct StreakRun {
        let start: Date
        let end: Date?
    }

    private static let tierThresholds: [(tier: AccidentStreakTier, startMinutes: Int, endMinutes: Int?)] = [
        (.starter, 0, 1 * 24 * 60),
        (.bronze, 1 * 24 * 60, 3 * 24 * 60),
        (.silver, 3 * 24 * 60, 7 * 24 * 60),
        (.gold, 7 * 24 * 60, 14 * 24 * 60),
        (.platinum, 14 * 24 * 60, 30 * 24 * 60),
        (.diamond, 30 * 24 * 60, nil)
    ]

    public static func snapshot(
        events: [CareEventRecord],
        petID: UUID,
        now: Date = .now
    ) -> AccidentStreakSnapshot {
        let petEvents = events.filter { !$0.isDeleted && $0.petID == petID }
        guard !petEvents.isEmpty else {
            return .empty
        }

        let latestAccidentAt = petEvents
            .filter { $0.eventType == .accident }
            .map(\.occurredAt)
            .max()

        let baselineAt = latestAccidentAt ?? petEvents.map(\.occurredAt).min()
        guard let baselineAt else {
            return .empty
        }

        let streakMinutes = max(0, Int(now.timeIntervalSince(baselineAt) / 60))
        let currentMilestoneDays = milestoneDays.last(where: { streakMinutes >= ($0 * 24 * 60) })
        let nextMilestoneDays = milestoneDays.first(where: { streakMinutes < ($0 * 24 * 60) })
        let progress = progressToNextMilestone(
            streakMinutes: streakMinutes,
            currentMilestoneDays: currentMilestoneDays,
            nextMilestoneDays: nextMilestoneDays
        )

        return AccidentStreakSnapshot(
            streakMinutes: streakMinutes,
            streakDisplayText: WidgetSupport.elapsedText(fromMinutes: streakMinutes),
            currentTier: tier(for: streakMinutes),
            currentMilestoneDays: currentMilestoneDays,
            nextMilestoneDays: nextMilestoneDays,
            progressToNextMilestone: progress,
            hasData: true
        )
    }

    public static func analytics(
        events: [CareEventRecord],
        petID: UUID,
        range: DateInterval,
        calendar: Calendar = .pet
    ) -> AccidentTierAnalytics {
        guard range.end > range.start else {
            return .empty
        }

        let runs = streakRuns(events: events, petID: petID)
        guard !runs.isEmpty else {
            return .empty
        }

        let history = summaries(for: range, runs: runs)
        let currentAverageScore = averageTierScore(for: range, runs: runs)
        let previousRange = DateInterval(start: range.start.addingTimeInterval(-range.duration), end: range.start)
        let previousAverageScore = averageTierScore(for: previousRange, runs: runs)
        let scoreDelta: Double? = {
            guard let currentAverageScore, let previousAverageScore else { return nil }
            return currentAverageScore - previousAverageScore
        }()

        var trend: [AccidentTierTrendPoint] = []
        var bucketStart = range.start.startOfDay(using: calendar)
        let lastDay = range.end.addingTimeInterval(-1).startOfDay(using: calendar)
        while bucketStart <= lastDay {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: bucketStart) ?? bucketStart.addingTimeInterval(24 * 3600)
            let bucket = DateInterval(start: max(range.start, bucketStart), end: min(range.end, nextDay))
            if let score = averageTierScore(for: bucket, runs: runs) {
                trend.append(AccidentTierTrendPoint(date: bucketStart, averageScore: score))
            }
            bucketStart = nextDay
        }

        return AccidentTierAnalytics(
            bestTier: history.map(\.tier).max(by: { $0.levelNumber < $1.levelNumber }),
            mostTimeSpentTier: history.max(by: {
                if $0.minutes == $1.minutes {
                    return $0.tier.levelNumber < $1.tier.levelNumber
                }
                return $0.minutes < $1.minutes
            }),
            tierHistory: history,
            trend: trend,
            currentAverageScore: currentAverageScore,
            previousAverageScore: previousAverageScore,
            scoreDelta: scoreDelta
        )
    }

    private static func tier(for streakMinutes: Int) -> AccidentStreakTier {
        switch streakMinutes {
        case (30 * 24 * 60)...:
            return .diamond
        case (14 * 24 * 60)...:
            return .platinum
        case (7 * 24 * 60)...:
            return .gold
        case (3 * 24 * 60)...:
            return .silver
        case (24 * 60)...:
            return .bronze
        default:
            return .starter
        }
    }

    private static func progressToNextMilestone(
        streakMinutes: Int,
        currentMilestoneDays: Int?,
        nextMilestoneDays: Int?
    ) -> Double {
        guard let nextMilestoneDays else {
            return 1
        }

        let startMinutes = (currentMilestoneDays ?? 0) * 24 * 60
        let targetMinutes = nextMilestoneDays * 24 * 60
        let span = max(1, targetMinutes - startMinutes)
        let progressed = min(max(streakMinutes - startMinutes, 0), span)

        return Double(progressed) / Double(span)
    }

    private static func streakRuns(events: [CareEventRecord], petID: UUID) -> [StreakRun] {
        let petEvents = events
            .filter { !$0.isDeleted && $0.petID == petID }
            .sorted { $0.occurredAt < $1.occurredAt }
        guard let earliestEventAt = petEvents.first?.occurredAt else {
            return []
        }

        let accidents = petEvents
            .filter { $0.eventType == .accident }
            .map(\.occurredAt)
            .sorted()

        guard !accidents.isEmpty else {
            return [StreakRun(start: earliestEventAt, end: nil)]
        }

        var runs: [StreakRun] = []
        if earliestEventAt < accidents[0] {
            runs.append(StreakRun(start: earliestEventAt, end: accidents[0]))
        }

        for (index, accidentAt) in accidents.enumerated() {
            let nextAccident = accidents.indices.contains(index + 1) ? accidents[index + 1] : nil
            runs.append(StreakRun(start: accidentAt, end: nextAccident))
        }

        return runs
    }

    private static func summaries(
        for interval: DateInterval,
        runs: [StreakRun]
    ) -> [AccidentTierDurationSummary] {
        var minutesByTier = Dictionary(uniqueKeysWithValues: AccidentStreakTier.allCases.map { ($0, 0) })
        var countsByTier = Dictionary(uniqueKeysWithValues: AccidentStreakTier.allCases.map { ($0, 0) })

        for run in runs {
            let runEnd = run.end ?? interval.end
            guard run.start < interval.end, runEnd > interval.start else {
                continue
            }

            for threshold in tierThresholds {
                let tierStart = run.start.addingTimeInterval(TimeInterval(threshold.startMinutes * 60))
                let tierEnd = min(
                    run.end ?? .distantFuture,
                    threshold.endMinutes.map { run.start.addingTimeInterval(TimeInterval($0 * 60)) } ?? .distantFuture
                )
                guard tierEnd > tierStart else { continue }

                let overlapStart = max(interval.start, tierStart)
                let overlapEnd = min(interval.end, tierEnd)
                if overlapEnd > overlapStart {
                    minutesByTier[threshold.tier, default: 0] += Int(overlapEnd.timeIntervalSince(overlapStart) / 60)
                }

                if tierStart >= interval.start, tierStart < interval.end, tierStart < tierEnd {
                    countsByTier[threshold.tier, default: 0] += 1
                }
            }
        }

        return AccidentStreakTier.allCases.compactMap { tier in
            let minutes = minutesByTier[tier, default: 0]
            let reachedCount = countsByTier[tier, default: 0]
            guard minutes > 0 || reachedCount > 0 else { return nil }
            return AccidentTierDurationSummary(tier: tier, minutes: minutes, reachedCount: reachedCount)
        }
    }

    private static func averageTierScore(
        for interval: DateInterval,
        runs: [StreakRun]
    ) -> Double? {
        let history = summaries(for: interval, runs: runs)
        let totalMinutes = history.reduce(0) { $0 + $1.minutes }
        guard totalMinutes > 0 else { return nil }

        let weightedScore = history.reduce(0.0) { partial, summary in
            partial + (Double(summary.minutes) * Double(summary.tier.levelNumber))
        }
        return weightedScore / Double(totalMinutes)
    }
}
