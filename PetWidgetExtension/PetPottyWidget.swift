import AppIntents
import SwiftUI
import WidgetKit

struct PottyWidgetEntry: TimelineEntry {
    let date: Date
    let petID: UUID?
    let petName: String
    let petSpecies: PetSpecies
    let peeElapsedText: String
    let pooElapsedText: String
    let litterElapsedText: String
    let peeElapsedMinutes: Int?
    let pooElapsedMinutes: Int?
    let litterElapsedMinutes: Int?
    let peeWarningMinutes: Int
    let pooWarningMinutes: Int
    let litterWarningMinutes: Int
    let peeCriticalMinutes: Int
    let pooCriticalMinutes: Int
    let litterCriticalMinutes: Int
    let peeStatus: CareStatusLevel
    let pooStatus: CareStatusLevel
    let litterStatus: CareStatusLevel
    let accidentStreakText: String
    let accidentStreakHoursText: String
    let accidentTier: AccidentStreakTier
    let accidentProgress: Double
    let accidentNextMilestoneText: String
    let accidentNextLevelHoursText: String
    let accidentHasData: Bool
    let message: String?
}

private struct WidgetPetContext {
    let petID: UUID
    let petName: String
    let petSpecies: PetSpecies
    let events: [CareEventRecord]
    let statusConfigs: [CareMetricKey: CareStatusConfig]
}

struct PottyWidgetProvider<SelectionIntent: WidgetConfigurationIntent & WidgetPetSelectionProviding>: AppIntentTimelineProvider {
    typealias Intent = SelectionIntent
    typealias Entry = PottyWidgetEntry

    func placeholder(in context: Context) -> PottyWidgetEntry {
        PottyWidgetEntry(
            date: .now,
            petID: UUID(),
            petName: "Yuki",
            petSpecies: .dog,
            peeElapsedText: "48m",
            pooElapsedText: "1h 22m",
            litterElapsedText: "--",
            peeElapsedMinutes: 48,
            pooElapsedMinutes: 82,
            litterElapsedMinutes: nil,
            peeWarningMinutes: 60,
            pooWarningMinutes: 180,
            litterWarningMinutes: 720,
            peeCriticalMinutes: 90,
            pooCriticalMinutes: 240,
            litterCriticalMinutes: 1440,
            peeStatus: .normal,
            pooStatus: .normal,
            litterStatus: .unknown,
            accidentStreakText: "5d",
            accidentStreakHoursText: "120h",
            accidentTier: .silver,
            accidentProgress: 0.5,
            accidentNextMilestoneText: "Next: 7d",
            accidentNextLevelHoursText: "48h",
            accidentHasData: true,
            message: nil
        )
    }

    func snapshot(for configuration: SelectionIntent, in context: Context) async -> PottyWidgetEntry {
        await makeCurrentEntry(configuration: configuration, now: .now)
    }

    func timeline(for configuration: SelectionIntent, in context: Context) async -> Timeline<PottyWidgetEntry> {
        do {
            guard let petContext = try await loadPetContext(configuration: configuration) else {
                let entry = makeUnavailableEntry(message: "Open app to add a pet", species: configuration.widgetSpecies)
                let refresh = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now.addingTimeInterval(900)
                return Timeline(entries: [entry], policy: .after(refresh))
            }

            let startDate = Date()
            var entries: [PottyWidgetEntry] = []
            entries.reserveCapacity(121)

            for offset in 0...120 {
                guard let entryDate = Calendar.current.date(byAdding: .minute, value: offset, to: startDate) else {
                    continue
                }
                entries.append(makeEntry(context: petContext, now: entryDate))
            }

            if entries.isEmpty {
                entries.append(makeEntry(context: petContext, now: startDate))
            }

            return Timeline(entries: entries, policy: .atEnd)
        } catch {
            let entry = makeUnavailableEntry(message: "Unable to load", species: configuration.widgetSpecies)
            let refresh = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now.addingTimeInterval(900)
            return Timeline(entries: [entry], policy: .after(refresh))
        }
    }

    private func makeCurrentEntry(configuration: SelectionIntent, now: Date) async -> PottyWidgetEntry {
        do {
            guard let petContext = try await loadPetContext(configuration: configuration) else {
                return makeUnavailableEntry(message: "Open app to add a pet", species: configuration.widgetSpecies)
            }
            return makeEntry(context: petContext, now: now)
        } catch {
            return makeUnavailableEntry(message: "Unable to load", species: configuration.widgetSpecies)
        }
    }

    private func makeUnavailableEntry(message: String, species: PetSpecies = .dog) -> PottyWidgetEntry {
        let peeThreshold = CareStatusConfig.defaultThresholds(for: .pee).normalized()
        let pooThreshold = CareStatusConfig.defaultThresholds(for: .poo).normalized()
        let litterThreshold = CareStatusConfig.defaultThresholds(for: .litterClean).normalized()

        return PottyWidgetEntry(
            date: .now,
            petID: nil,
            petName: "Pet Manager",
            petSpecies: species,
            peeElapsedText: "--",
            pooElapsedText: "--",
            litterElapsedText: "--",
            peeElapsedMinutes: nil,
            pooElapsedMinutes: nil,
            litterElapsedMinutes: nil,
            peeWarningMinutes: peeThreshold.warningMinutes,
            pooWarningMinutes: pooThreshold.warningMinutes,
            litterWarningMinutes: litterThreshold.warningMinutes,
            peeCriticalMinutes: peeThreshold.criticalMinutes,
            pooCriticalMinutes: pooThreshold.criticalMinutes,
            litterCriticalMinutes: litterThreshold.criticalMinutes,
            peeStatus: .unknown,
            pooStatus: .unknown,
            litterStatus: .unknown,
            accidentStreakText: "--",
            accidentStreakHoursText: "--",
            accidentTier: .starter,
            accidentProgress: 0,
            accidentNextMilestoneText: "Log events to begin",
            accidentNextLevelHoursText: "--",
            accidentHasData: false,
            message: message
        )
    }

    private func loadPetContext(configuration: SelectionIntent) async throws -> WidgetPetContext? {
        let store = PetLocalStore.shared
        let snapshot = try await store.snapshot()
        let matchingPets = snapshot.pets.filter { $0.isActive && $0.species == configuration.widgetSpecies }
        let widgetDefaultPetID = AppConstants.sharedDefaults
            .string(forKey: AppConstants.widgetDefaultPetKey(userID: snapshot.user?.id))
            .flatMap(UUID.init(uuidString:))

        let pet: PetProfile?
        if let configuredID = configuration.petIdentifier, let uuid = UUID(uuidString: configuredID) {
            pet = matchingPets.first(where: { $0.id == uuid })
        } else if let widgetDefaultPetID {
            pet = matchingPets.first(where: { $0.id == widgetDefaultPetID })
        } else if let selectedID = snapshot.selectedPetID {
            pet = matchingPets.first(where: { $0.id == selectedID })
        } else {
            pet = matchingPets.first
        }

        guard let pet else {
            return nil
        }

        let events = try await store.events(for: pet.id)
        let statusConfigs = try await store.careStatusConfigs(for: pet.id)
        let statusByMetric = Dictionary(uniqueKeysWithValues: statusConfigs.map { ($0.metricKey, $0) })

        return WidgetPetContext(
            petID: pet.id,
            petName: pet.name,
            petSpecies: pet.species,
            events: events,
            statusConfigs: statusByMetric
        )
    }

    private func makeEntry(context: WidgetPetContext, now: Date) -> PottyWidgetEntry {
        let peeThresholds = (context.statusConfigs[.pee] ?? CareStatusConfig(petID: context.petID, metricKey: .pee)).thresholds
        let pooThresholds = (context.statusConfigs[.poo] ?? CareStatusConfig(petID: context.petID, metricKey: .poo)).thresholds
        let litterThresholds = (context.statusConfigs[.litterClean] ?? CareStatusConfig(petID: context.petID, metricKey: .litterClean)).thresholds

        let lastPeeAt = context.events.first(where: { $0.eventType == .pee })?.occurredAt
        let lastPooAt = context.events.first(where: { $0.eventType == .poo })?.occurredAt
        let lastLitterAt = context.events.first(where: { $0.eventType == .litterClean })?.occurredAt
        let peeMinutes = WidgetSupport.minutesSince(since: lastPeeAt, now: now)
        let pooMinutes = WidgetSupport.minutesSince(since: lastPooAt, now: now)
        let litterMinutes = WidgetSupport.minutesSince(since: lastLitterAt, now: now)

        let streak = AccidentStreakEngine.snapshot(events: context.events, petID: context.petID, now: now)
        let nextMilestoneText: String
        if !streak.hasData {
            nextMilestoneText = "Log events to begin"
        } else if let next = streak.nextMilestoneDays {
            nextMilestoneText = "Next: \(next)d"
        } else {
            nextMilestoneText = "Top tier reached"
        }

        let streakHoursText = hoursText(fromMinutes: streak.streakMinutes, rounding: .down)
        let nextLevelHoursText: String
        if let next = streak.nextMilestoneDays, let streakMinutes = streak.streakMinutes {
            let remainingMinutes = max(0, next * 24 * 60 - streakMinutes)
            nextLevelHoursText = hoursText(fromMinutes: remainingMinutes, rounding: .up)
        } else if streak.hasData {
            nextLevelHoursText = "Top tier"
        } else {
            nextLevelHoursText = "--"
        }

        return PottyWidgetEntry(
            date: now,
            petID: context.petID,
            petName: context.petName,
            petSpecies: context.petSpecies,
            peeElapsedText: peeMinutes.map { WidgetSupport.elapsedText(fromMinutes: $0) } ?? "--",
            pooElapsedText: pooMinutes.map { WidgetSupport.elapsedText(fromMinutes: $0) } ?? "--",
            litterElapsedText: litterMinutes.map { WidgetSupport.elapsedText(fromMinutes: $0) } ?? "--",
            peeElapsedMinutes: peeMinutes,
            pooElapsedMinutes: pooMinutes,
            litterElapsedMinutes: litterMinutes,
            peeWarningMinutes: peeThresholds.warningMinutes,
            pooWarningMinutes: pooThresholds.warningMinutes,
            litterWarningMinutes: litterThresholds.warningMinutes,
            peeCriticalMinutes: peeThresholds.criticalMinutes,
            pooCriticalMinutes: pooThresholds.criticalMinutes,
            litterCriticalMinutes: litterThresholds.criticalMinutes,
            peeStatus: WidgetSupport.statusLevel(minutesSince: peeMinutes, thresholds: peeThresholds),
            pooStatus: WidgetSupport.statusLevel(minutesSince: pooMinutes, thresholds: pooThresholds),
            litterStatus: WidgetSupport.statusLevel(minutesSince: litterMinutes, thresholds: litterThresholds),
            accidentStreakText: streak.streakDisplayText,
            accidentStreakHoursText: streakHoursText,
            accidentTier: streak.currentTier,
            accidentProgress: max(0, min(1, streak.progressToNextMilestone)),
            accidentNextMilestoneText: nextMilestoneText,
            accidentNextLevelHoursText: nextLevelHoursText,
            accidentHasData: streak.hasData,
            message: nil
        )
    }

    private func hoursText(fromMinutes minutes: Int?, rounding: FloatingPointRoundingRule) -> String {
        guard let minutes else { return "--" }
        return WidgetSupport.hourScaleText(fromMinutes: minutes, rounding: rounding)
    }
}

struct PetPottyWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetFamily) private var family

    let entry: PottyWidgetEntry

    var body: some View {
        let theme = WidgetTheme(colorScheme: colorScheme, now: entry.date, species: entry.petSpecies)

        Group {
            if let message = entry.message {
                WidgetUnavailableView(entry: entry, message: message, theme: theme)
            } else if entry.petSpecies == .cat {
                CatSmallWidgetView(entry: entry, metric: litterMetric, theme: theme)
            } else {
                if family == .systemSmall {
                    DogSmallWidgetView(
                        entry: entry,
                        peeMetric: peeMetric,
                        pooMetric: pooMetric,
                        theme: theme
                    )
                } else {
                    DogMediumWidgetView(
                        entry: entry,
                        peeMetric: peeMetric,
                        pooMetric: pooMetric,
                        theme: theme
                    )
                }
            }
        }
        .padding(family == .systemSmall ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) {
            WidgetGlassBackground(theme: theme)
        }
    }

    private var peeMetric: RingMetric {
        RingMetric(
            type: .pee,
            symbol: CareEventType.pee.systemImage,
            elapsedText: entry.peeElapsedText,
            elapsedMinutes: entry.peeElapsedMinutes,
            warningMinutes: entry.peeWarningMinutes,
            criticalMinutes: entry.peeCriticalMinutes
        )
    }

    private var pooMetric: RingMetric {
        RingMetric(
            type: .poo,
            symbol: CareEventType.poo.systemImage,
            elapsedText: entry.pooElapsedText,
            elapsedMinutes: entry.pooElapsedMinutes,
            warningMinutes: entry.pooWarningMinutes,
            criticalMinutes: entry.pooCriticalMinutes
        )
    }

    private var litterMetric: RingMetric {
        RingMetric(
            type: .litterClean,
            symbol: CareEventType.litterClean.systemImage,
            elapsedText: entry.litterElapsedText,
            elapsedMinutes: entry.litterElapsedMinutes,
            warningMinutes: entry.litterWarningMinutes,
            criticalMinutes: entry.litterCriticalMinutes
        )
    }
}

private struct RingMetric {
    let type: CareEventType
    let symbol: String
    let elapsedText: String
    let elapsedMinutes: Int?
    let warningMinutes: Int
    let criticalMinutes: Int

    var title: String {
        type.displayName
    }

    var intentType: PottyIntentType {
        switch type {
        case .pee:
            return .pee
        case .poo:
            return .poo
        case .accident:
            return .accident
        case .litterClean:
            return .litterClean
        }
    }

    var ringState: RingState {
        RingState(elapsedMinutes: elapsedMinutes, warningMinutes: warningMinutes, criticalMinutes: criticalMinutes)
    }
}

private struct RingState {
    enum Stage {
        case unknown
        case healthy
        case warning
        case overdue
    }

    let stage: Stage
    let remainingFraction: Double
    let consumedFraction: Double

    init(elapsedMinutes: Int?, warningMinutes: Int, criticalMinutes: Int) {
        guard let elapsedMinutes else {
            stage = .unknown
            remainingFraction = 0
            consumedFraction = 0
            return
        }

        let safeWarning = max(1, warningMinutes)
        let safeCritical = max(safeWarning + 1, criticalMinutes)

        if elapsedMinutes < safeWarning {
            stage = .healthy
            let progress = Double(elapsedMinutes) / Double(safeWarning)
            consumedFraction = min(max(progress, 0), 1)
            remainingFraction = max(0.02, 1 - consumedFraction)
        } else if elapsedMinutes < safeCritical {
            stage = .warning
            let progress = Double(elapsedMinutes - safeWarning) / Double(safeCritical - safeWarning)
            consumedFraction = min(max(progress, 0), 1)
            remainingFraction = max(0.02, 1 - consumedFraction)
        } else {
            stage = .overdue
            remainingFraction = 1
            consumedFraction = 1
        }
    }
}

private struct WidgetUnavailableView: View {
    let entry: PottyWidgetEntry
    let message: String
    let theme: WidgetTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeaderView(petName: entry.petName)

            Spacer(minLength: 0)

            Text(message)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(theme.primaryText.opacity(0.95))
                .lineLimit(3)

            Spacer(minLength: 0)
        }
    }
}

private struct DogMediumWidgetView: View {
    let entry: PottyWidgetEntry
    let peeMetric: RingMetric
    let pooMetric: RingMetric
    let theme: WidgetTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                WidgetHeaderView(petName: entry.petName)

                Spacer(minLength: 8)

                if let petID = entry.petID {
                    DogQuickLogPills(petID: petID, theme: theme)
                }
            }

            HStack(spacing: 10) {
                WidgetRingColumn(metric: peeMetric, theme: theme, size: .medium)
                WidgetRingColumn(metric: pooMetric, theme: theme, size: .medium)
                WidgetAccidentColumn(entry: entry, theme: theme, size: .medium)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct DogSmallWidgetView: View {
    let entry: PottyWidgetEntry
    let peeMetric: RingMetric
    let pooMetric: RingMetric
    let theme: WidgetTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeaderView(petName: entry.petName)

            HStack(spacing: 8) {
                WidgetRingColumn(metric: peeMetric, theme: theme, size: .small)
                WidgetRingColumn(metric: pooMetric, theme: theme, size: .small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct CatSmallWidgetView: View {
    let entry: PottyWidgetEntry
    let metric: RingMetric
    let theme: WidgetTheme

    var body: some View {
        VStack(alignment: .center, spacing: 10) {
            WidgetHeaderView(petName: entry.petName)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .center, spacing: 8) {
                VStack(spacing: 8) {
                    Label("Litter Clean", systemImage: metric.symbol)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.secondaryText)
                        .labelStyle(.titleAndIcon)

                    MetricRingView(metric: metric, theme: theme, size: 46, lineWidth: 5)

                    Text(metric.elapsedText)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }

                if let petID = entry.petID {
                    WidgetQuickLogPill(
                        eventType: .litterClean,
                        petID: petID,
                        theme: theme,
                        size: .compact
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }
}

private struct WidgetHeaderView: View {
    let petName: String

    var body: some View {
        (
            Text("Time since ")
            + Text(petName).fontWeight(.bold)
            + Text("'s last...")
        )
        .font(.system(size: 14, weight: .medium, design: .rounded))
        .foregroundStyle(.white.opacity(0.95))
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }
}

private struct DogQuickLogPills: View {
    let petID: UUID
    let theme: WidgetTheme

    var body: some View {
        HStack(spacing: 6) {
            WidgetQuickLogPill(eventType: .pee, petID: petID, theme: theme)
            WidgetQuickLogPill(eventType: .poo, petID: petID, theme: theme)
            WidgetQuickLogPill(eventType: .accident, petID: petID, theme: theme)
        }
    }
}

private struct WidgetQuickLogPill: View {
    enum Size {
        case regular
        case compact

        var fontSize: CGFloat {
            switch self {
            case .regular:
                return 11
            case .compact:
                return 10
            }
        }

        var spacing: CGFloat {
            switch self {
            case .regular:
                return 5
            case .compact:
                return 4
            }
        }

        var horizontalPadding: CGFloat {
            switch self {
            case .regular:
                return 9
            case .compact:
                return 7
            }
        }

        var verticalPadding: CGFloat {
            switch self {
            case .regular:
                return 5
            case .compact:
                return 4
            }
        }
    }

    let eventType: CareEventType
    let petID: UUID
    let theme: WidgetTheme
    var size: Size = .regular

    var body: some View {
        Button(intent: LogPottyIntent(type: eventType.intentType, petID: petID.uuidString)) {
            HStack(spacing: size.spacing) {
                Text("+")
                    .font(.system(size: size.fontSize, weight: .bold, design: .rounded))

                Image(systemName: eventType.systemImage)
                    .font(.system(size: size.fontSize, weight: .semibold))
            }
            .padding(.horizontal, size.horizontalPadding)
            .padding(.vertical, size.verticalPadding)
            .foregroundStyle(Color.white.opacity(0.98))
            .background(
                Capsule()
                    .fill(theme.metricCardFill(for: eventType))
                    .overlay(
                        Capsule()
                            .stroke(theme.metricCardStroke(for: eventType), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Log \(eventType.displayName.lowercased())")
    }
}

private extension CareEventType {
    var intentType: PottyIntentType {
        switch self {
        case .pee:
            return .pee
        case .poo:
            return .poo
        case .accident:
            return .accident
        case .litterClean:
            return .litterClean
        }
    }
}
 
private struct WidgetRingColumn: View {
    enum ColumnSize: Equatable {
        case small
        case medium

        var titleHeight: CGFloat {
            switch self {
            case .small:
                return 16
            case .medium:
                return 18
            }
        }

        var ringSize: CGFloat {
            switch self {
            case .small:
                return 40
            case .medium:
                return 48
            }
        }

        var lineWidth: CGFloat {
            switch self {
            case .small:
                return 4.2
            case .medium:
                return 5
            }
        }

        var titleFont: Font {
            switch self {
            case .small:
                return .system(size: 12, weight: .semibold, design: .rounded)
            case .medium:
                return .system(size: 13, weight: .semibold, design: .rounded)
            }
        }

        var timeFont: Font {
            switch self {
            case .small:
                return .system(size: 15, weight: .bold, design: .rounded)
            case .medium:
                return .system(size: 18, weight: .bold, design: .rounded)
            }
        }

        var timeHeight: CGFloat {
            switch self {
            case .small:
                return 22
            case .medium:
                return 26
            }
        }
    }

    let metric: RingMetric
    let theme: WidgetTheme
    let size: ColumnSize

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 5) {
                Image(systemName: metric.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.metricAccent(for: metric.type))

                Text(metric.title)
                    .font(size.titleFont)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: size.titleHeight, alignment: .center)

            MetricRingView(metric: metric, theme: theme, size: size.ringSize, lineWidth: size.lineWidth)
                .frame(height: size.ringSize)

            Text(metric.elapsedText)
                .font(size.timeFont)
                .monospacedDigit()
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.42)
                .allowsTightening(true)
                .frame(maxWidth: .infinity, minHeight: size.timeHeight, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct WidgetAccidentColumn: View {
    enum ColumnSize: Equatable {
        case small
        case medium

        var titleHeight: CGFloat {
            switch self {
            case .small:
                return 16
            case .medium:
                return 18
            }
        }

        var middleHeight: CGFloat {
            switch self {
            case .small:
                return 40
            case .medium:
                return 48
            }
        }

        var titleFont: Font {
            switch self {
            case .small:
                return .system(size: 12, weight: .semibold, design: .rounded)
            case .medium:
                return .system(size: 13, weight: .semibold, design: .rounded)
            }
        }

        var timeFont: Font {
            switch self {
            case .small:
                return .system(size: 15, weight: .bold, design: .rounded)
            case .medium:
                return .system(size: 18, weight: .bold, design: .rounded)
            }
        }

        var timeHeight: CGFloat {
            switch self {
            case .small:
                return 22
            case .medium:
                return 26
            }
        }
    }

    let entry: PottyWidgetEntry
    let theme: WidgetTheme
    let size: ColumnSize

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 5) {
                Image(systemName: CareEventType.accident.systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.accidentCardSecondaryText)

                Text("Accident")
                    .font(size.titleFont)
                    .foregroundStyle(theme.accidentCardSecondaryText)
            }
            .frame(maxWidth: .infinity, minHeight: size.titleHeight, alignment: .center)

            ZStack {
                Color.clear

                Text("Lv\(entry.accidentTier.levelNumber): \(entry.accidentTier.shortDisplayName)")
                    .font(.system(size: size == .small ? 11 : 12, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.accidentCardPrimaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .padding(.horizontal, size == .small ? 8 : 10)
                    .padding(.vertical, size == .small ? 6 : 7)
                    .background(
                        Capsule()
                            .fill(theme.accidentCardFill(for: entry.accidentTier))
                            .overlay(
                                Capsule()
                                    .stroke(theme.accidentCardStroke(for: entry.accidentTier), lineWidth: 1)
                            )
                    )
            }
            .frame(maxWidth: .infinity, minHeight: size.middleHeight, maxHeight: size.middleHeight, alignment: .center)

            Text(entry.accidentStreakHoursText)
                .font(size.timeFont)
                .monospacedDigit()
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.42)
                .allowsTightening(true)
                .frame(maxWidth: .infinity, minHeight: size.timeHeight, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct MetricRingView: View {
    let metric: RingMetric
    let theme: WidgetTheme
    let size: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(theme.ringTrack, lineWidth: lineWidth)

            switch metric.ringState.stage {
            case .unknown:
                Circle()
                    .stroke(
                        theme.ringUnknown,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                    )

            case .healthy:
                transitionRing(
                    trailingColor: theme.ringAmber,
                    leadingColor: theme.ringGreen,
                    remainingFraction: metric.ringState.remainingFraction,
                    consumedFraction: metric.ringState.consumedFraction
                )

            case .warning:
                transitionRing(
                    trailingColor: theme.ringRed,
                    leadingColor: theme.ringAmber,
                    remainingFraction: metric.ringState.remainingFraction,
                    consumedFraction: metric.ringState.consumedFraction
                )

            case .overdue:
                Circle()
                    .stroke(
                        theme.ringRed,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                    )
            }

            Image(systemName: metric.symbol)
                .font(.system(size: size * 0.28, weight: .semibold))
                .foregroundStyle(theme.metricAccent(for: metric.type))
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func transitionRing(
        trailingColor: Color,
        leadingColor: Color,
        remainingFraction: Double,
        consumedFraction: Double
    ) -> some View {
        Circle()
            .stroke(
                trailingColor,
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )

        Circle()
            .trim(from: 0, to: remainingFraction)
            .stroke(
                leadingColor,
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )
            .rotationEffect(.degrees(-90 + (consumedFraction * 360)))
    }
}

private struct WidgetGlassBackground: View {
    let theme: WidgetTheme

    var body: some View {
        ZStack {
            LinearGradient(colors: theme.gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)

            RadialGradient(
                colors: [theme.topGlow, Color.clear],
                center: .topLeading,
                startRadius: 8,
                endRadius: 170
            )
            .offset(x: -22, y: -16)

            RadialGradient(
                colors: [theme.bottomGlow, Color.clear],
                center: .bottomTrailing,
                startRadius: 12,
                endRadius: 180
            )
            .offset(x: 26, y: 26)

            LinearGradient(
                colors: [theme.topHighlight, Color.clear],
                startPoint: .top,
                endPoint: .center
            )

            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(theme.outerBorder, lineWidth: 0.9)
                .padding(1)
        }
    }
}

private struct WidgetTheme {
    let colorScheme: ColorScheme
    let now: Date
    let species: PetSpecies

    private var phase: Double {
        let minute = Calendar.current.component(.minute, from: now)
        return Double(minute) / 60
    }

    var gradientColors: [Color] {
        if species == .cat {
            if colorScheme == .light {
                return [
                    Color(hue: 0.50 + (0.02 * phase), saturation: 0.76, brightness: 0.98),
                    Color(hue: 0.58 + (0.03 * phase), saturation: 0.72, brightness: 0.92),
                    Color(hue: 0.67 + (0.02 * phase), saturation: 0.62, brightness: 0.88)
                ]
            }

            return [
                Color(hue: 0.52 + (0.02 * phase), saturation: 0.72, brightness: 0.52),
                Color(hue: 0.60 + (0.03 * phase), saturation: 0.68, brightness: 0.42),
                Color(hue: 0.70 + (0.02 * phase), saturation: 0.58, brightness: 0.34)
            ]
        }

        if colorScheme == .light {
            return [
                Color(hue: 0.58 + (0.02 * phase), saturation: 0.84, brightness: 0.99),
                Color(hue: 0.66 + (0.03 * phase), saturation: 0.82, brightness: 0.94),
                Color(hue: 0.76 + (0.02 * phase), saturation: 0.72, brightness: 0.89)
            ]
        }

        return [
            Color(hue: 0.60 + (0.02 * phase), saturation: 0.78, brightness: 0.50),
            Color(hue: 0.68 + (0.03 * phase), saturation: 0.72, brightness: 0.40),
            Color(hue: 0.79 + (0.02 * phase), saturation: 0.62, brightness: 0.32)
        ]
    }

    var topHighlight: Color {
        colorScheme == .light ? Color.white.opacity(0.24) : Color.white.opacity(0.12)
    }

    var topGlow: Color {
        colorScheme == .light ? Color.white.opacity(0.32) : Color.cyan.opacity(0.2)
    }

    var bottomGlow: Color {
        species == .cat
            ? Color.blue.opacity(colorScheme == .light ? 0.18 : 0.22)
            : Color.pink.opacity(colorScheme == .light ? 0.16 : 0.2)
    }

    var outerBorder: Color {
        colorScheme == .light ? Color.white.opacity(0.34) : Color.white.opacity(0.16)
    }

    var primaryText: Color {
        Color.white.opacity(0.98)
    }

    var secondaryText: Color {
        Color.white.opacity(0.78)
    }

    var cardPrimaryText: Color {
        Color.white.opacity(0.98)
    }

    var cardSecondaryText: Color {
        Color.white.opacity(0.82)
    }

    var ringTrack: Color {
        Color.white.opacity(colorScheme == .light ? 0.18 : 0.16)
    }

    var ringUnknown: Color {
        Color.white.opacity(0.28)
    }

    var ringGreen: Color {
        Color(red: 0.21, green: 0.86, blue: 0.42)
    }

    var ringAmber: Color {
        Color(red: 0.98, green: 0.67, blue: 0.24)
    }

    var ringRed: Color {
        Color(red: 0.92, green: 0.24, blue: 0.25)
    }

    func metricAccent(for type: CareEventType) -> Color {
        switch type {
        case .pee:
            return Color(red: 1.0, green: 0.85, blue: 0.22)
        case .poo:
            return Color(red: 1.0, green: 0.56, blue: 0.42)
        case .accident:
            return Color.white
        case .litterClean:
            return Color(red: 0.53, green: 1.0, blue: 0.77)
        }
    }

    func metricCardFill(for type: CareEventType) -> LinearGradient {
        let colors: [Color]
        switch type {
        case .pee:
            colors = [
                Color(red: 1.0, green: 0.83, blue: 0.20).opacity(0.42),
                Color(red: 1.0, green: 0.62, blue: 0.24).opacity(0.26)
            ]
        case .poo:
            colors = [
                Color(red: 1.0, green: 0.43, blue: 0.45).opacity(0.34),
                Color(red: 0.88, green: 0.21, blue: 0.36).opacity(0.24)
            ]
        case .accident:
            colors = [
                Color.white.opacity(0.22),
                Color.white.opacity(0.18)
            ]
        case .litterClean:
            colors = [
                Color(red: 0.28, green: 0.94, blue: 0.71).opacity(0.34),
                Color(red: 0.18, green: 0.68, blue: 0.98).opacity(0.22)
            ]
        }

        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    func metricCardStroke(for type: CareEventType) -> Color {
        metricAccent(for: type).opacity(0.46)
    }

    func accidentCardFill(for tier: AccidentStreakTier) -> LinearGradient {
        let colors: [Color]
        switch tier {
        case .starter:
            colors = [Color.white.opacity(0.24), Color.white.opacity(0.16)]
        case .bronze:
            colors = [Color(red: 0.82, green: 0.57, blue: 0.34), Color(red: 0.66, green: 0.39, blue: 0.22)]
        case .silver:
            colors = [Color(red: 0.93, green: 0.96, blue: 1.0), Color(red: 0.67, green: 0.76, blue: 0.94)]
        case .gold:
            colors = [Color(red: 1.0, green: 0.87, blue: 0.34), Color(red: 0.92, green: 0.62, blue: 0.16)]
        case .platinum:
            colors = [Color(red: 0.76, green: 0.95, blue: 1.0), Color(red: 0.54, green: 0.74, blue: 0.98)]
        case .diamond:
            colors = [Color(red: 0.70, green: 0.95, blue: 1.0), Color(red: 0.45, green: 0.80, blue: 1.0)]
        }

        return LinearGradient(colors: colors.map { $0.opacity(colorScheme == .light ? 0.84 : 0.74) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    func accidentCardStroke(for tier: AccidentStreakTier) -> Color {
        switch tier {
        case .starter:
            return Color.white.opacity(0.3)
        case .bronze:
            return Color(red: 0.96, green: 0.76, blue: 0.54).opacity(0.6)
        case .silver:
            return Color.white.opacity(0.72)
        case .gold:
            return Color(red: 1.0, green: 0.93, blue: 0.64).opacity(0.66)
        case .platinum:
            return Color(red: 0.80, green: 0.98, blue: 1.0).opacity(0.68)
        case .diamond:
            return Color(red: 0.82, green: 0.98, blue: 1.0).opacity(0.72)
        }
    }

    var accidentCardPrimaryText: Color {
        colorScheme == .light ? Color.black.opacity(0.8) : Color.white.opacity(0.98)
    }

    var accidentCardSecondaryText: Color {
        colorScheme == .light ? Color.black.opacity(0.68) : Color.white.opacity(0.88)
    }
}

struct DogPottyWidget: Widget {
    let kind = "DogPottyWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: DogWidgetSelectionIntent.self, provider: PottyWidgetProvider<DogWidgetSelectionIntent>()) { entry in
            PetPottyWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Dog Care Snapshot")
        .description("See time since last pee, poo, and accident at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct CatLitterWidget: Widget {
    let kind = "CatLitterWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: CatWidgetSelectionIntent.self, provider: PottyWidgetProvider<CatWidgetSelectionIntent>()) { entry in
            PetPottyWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Cat Litter Snapshot")
        .description("See time since the last litter clean in a compact widget.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}
