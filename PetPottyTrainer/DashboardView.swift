import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState
    @State private var collapsedPetIDs: Set<UUID> = []
    @State private var coveragePet: PetProfile?

    var body: some View {
        ZStack {
            Color.appPageBackground
                .ignoresSafeArea()

            ScrollView {
                SwiftUI.TimelineView(PeriodicTimelineSchedule(from: .now, by: 60)) { context in
                    VStack(spacing: 22) {
                        if appState.dashboardPetCards.isEmpty {
                            EmptyDashboardStateView()
                        } else {
                            ForEach(appState.dashboardPetCards) { card in
                                DashboardPetCardView(
                                    card: card,
                                    now: context.date,
                                    isExpanded: !collapsedPetIDs.contains(card.pet.id),
                                    onToggleExpanded: {
                                        withAnimation(.easeInOut(duration: 0.24)) {
                                            if collapsedPetIDs.contains(card.pet.id) {
                                                collapsedPetIDs.remove(card.pet.id)
                                            } else {
                                                collapsedPetIDs.insert(card.pet.id)
                                            }
                                        }
                                    },
                                    onStartCoverage: {
                                        coveragePet = card.pet
                                    },
                                    onEndCoverage: {
                                        Task {
                                            await appState.endActiveCoverage(for: card.pet.id)
                                        }
                                    }
                                ) { type in
                                    Task {
                                        await appState.logEvent(type: type, for: card.pet.id)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("Dashboard")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $coveragePet) { pet in
            CoverageEditorSheet(
                pet: pet,
                onSave: { category, startedAt, endedAt, note in
                    Task {
                        await appState.logCoverage(
                            category: category,
                            for: pet.id,
                            startedAt: startedAt,
                            endedAt: endedAt,
                            note: note
                        )
                    }
                }
            )
        }
    }
}

private struct DashboardPetCardView: View {
    let card: DashboardPetCardData
    let now: Date
    let isExpanded: Bool
    let onToggleExpanded: () -> Void
    let onStartCoverage: () -> Void
    let onEndCoverage: () -> Void
    let onLog: (CareEventType) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if isExpanded {
                switch card.pet.species {
                case .dog:
                    coverageCallout
                    dogStatusRow
                    primaryLoggingRow

                case .cat:
                    catStatusRow
                    catLoggingRow

                case .other:
                    Text("Care tracking is not set up for this pet type yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.appCardBackground)
                        )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.appCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.black.opacity(0.05), lineWidth: 1)
        )
    }

    private var activeCoverage: CareCoveragePeriod? {
        CareCoverageEngine.activePeriod(in: card.coveragePeriods, now: now)
    }

    private var header: some View {
        Button(action: onToggleExpanded) {
            HStack(spacing: 8) {
                PetAvatarView(pet: card.pet, size: 24)

                Text(card.pet.name)
                    .font(.headline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Spacer(minLength: 8)

                Image(systemName: isExpanded ? "chevron.up.circle.fill" : "chevron.down.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 2)
    }

    private var peeMetric: TimerQuarterMetric {
        timerMetric(for: .pee, symbol: CareEventType.pee.systemImage)
    }

    private var pooMetric: TimerQuarterMetric {
        timerMetric(for: .poo, symbol: CareEventType.poo.systemImage)
    }

    private var litterMetric: TimerQuarterMetric {
        timerMetric(for: .litterClean, symbol: CareEventType.litterClean.systemImage)
    }

    private var accidentMetric: CompactStatusMetric {
        let palette = DashboardQuarterPalette.accident(for: accidentSnapshot.currentTier)
        return CompactStatusMetric(
            title: "Accident",
            symbol: CareEventType.accident.systemImage,
            elapsedText: accidentSnapshot.streakDisplayText,
            color: Color(red: 0.20, green: 0.25, blue: 0.34),
            titleColor: Color(red: 0.33, green: 0.39, blue: 0.49),
            backgroundColor: palette.gradientStart.opacity(0.28),
            backgroundGradient: LinearGradient(
                colors: [
                    Color.white.opacity(0.98),
                    Color(red: 0.90, green: 0.93, blue: 0.98),
                    palette.gradientStart,
                    palette.gradientEnd.opacity(0.92)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            borderColor: palette.accent.opacity(0.26),
            levelText: "Lv\(accidentSnapshot.currentTier.levelNumber)",
            levelTextColor: Color.white
        )
    }

    private func timerMetric(for type: CareEventType, symbol: String) -> TimerQuarterMetric {
        let lastDate = card.events.first(where: { $0.eventType == type })?.occurredAt
        let thresholds = type.metricKey.map { card.statusConfig(for: $0).thresholds } ?? CareStatusThresholds(warningMinutes: 60, criticalMinutes: 90)
        let observedMinutes: Int?
        if card.pet.careCapabilities.supportsCoverageTracking, type == .pee || type == .poo, let lastDate {
            observedMinutes = CareCoverageEngine.observedMinutes(between: lastDate, and: now, excluding: card.coveragePeriods)
        } else {
            observedMinutes = WidgetSupport.minutesSince(since: lastDate, now: now)
        }
        return TimerQuarterMetric(
            type: type,
            symbol: symbol,
            elapsedText: observedMinutes.map { WidgetSupport.elapsedText(fromMinutes: $0) } ?? "--",
            status: WidgetSupport.statusLevel(minutesSince: observedMinutes, thresholds: thresholds),
            isPaused: activeCoverage != nil && (type == .pee || type == .poo)
        )
    }

    private var accidentSnapshot: AccidentStreakSnapshot {
        AccidentStreakEngine.snapshot(events: card.events, petID: card.pet.id, now: now)
    }

    private var coverageCallout: some View {
        Group {
            if let activeCoverage {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            CoverageCategoryBadge(category: activeCoverage.category)
                            Text("Non-tracking active")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }

                        Text("\(coverageTimeRangeText(for: activeCoverage, now: now)) • \(coverageDurationText(for: activeCoverage, now: now))")
                            .font(.subheadline.weight(.semibold))
                    }

                    Spacer(minLength: 8)

                    Button("End now") {
                        onEndCoverage()
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(activeCoverage.category.tintColor))
                    .foregroundStyle(.white)
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(activeCoverage.category.softBackgroundColor)
                )
            }
        }
    }

    private var primaryLoggingRow: some View {
        HStack(spacing: 10) {
            DashboardActionPill(
                title: "Log Pee",
                systemImage: CareEventType.pee.systemImage,
                tint: .blue,
                foreground: .white
            ) {
                onLog(.pee)
            }

            DashboardActionPill(
                title: "Log Poo",
                systemImage: CareEventType.poo.systemImage,
                tint: .brown,
                foreground: .white
            ) {
                onLog(.poo)
            }

            Menu {
                Button {
                    onLog(.accident)
                } label: {
                    Label("Log Accident", systemImage: CareEventType.accident.systemImage)
                }

                if card.pet.careCapabilities.supportsCoverageTracking {
                    Button {
                        onStartCoverage()
                    } label: {
                        Label("Add Non-tracking Event", systemImage: "calendar.badge.plus")
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "ellipsis.circle.fill")
                        .font(.caption.weight(.bold))
                    Text("More")
                        .font(DashboardTypography.buttonLabel)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .foregroundStyle(.primary)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.appNeutralPanelBackground)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(Color.black.opacity(0.05), lineWidth: 1)
                )
            }
        }
    }

    private var dogStatusRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time since last...")
                .font(DashboardTypography.metaLabel)
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 8) {
                CompactStatusTileView(metric: CompactStatusMetric(from: peeMetric))
                CompactStatusTileView(metric: CompactStatusMetric(from: pooMetric))
                CompactStatusTileView(metric: accidentMetric)
            }
        }
    }

    private var catLoggingRow: some View {
        HStack(spacing: 10) {
            DashboardActionPill(
                title: "Log Clean",
                systemImage: CareEventType.litterClean.systemImage,
                tint: DashboardStatusPalette.normal,
                foreground: .white
            ) {
                onLog(.litterClean)
            }
        }
    }

    private var catStatusRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time since last...")
                .font(DashboardTypography.metaLabel)
                .foregroundStyle(.secondary)

            CompactStatusTileView(metric: CompactStatusMetric(from: litterMetric))
        }
    }
}

private struct TimerQuarterMetric {
    let type: CareEventType
    let symbol: String
    let elapsedText: String
    let status: CareStatusLevel
    let isPaused: Bool

    var title: String {
        type.displayName
    }

    var statusColor: Color {
        switch status {
        case .unknown:
            return DashboardStatusPalette.unknown
        case .normal:
            return DashboardStatusPalette.normal
        case .warning:
            return DashboardStatusPalette.warning
        case .critical:
            return DashboardStatusPalette.critical
        }
    }

    var cardBackgroundColor: Color {
        switch status {
        case .unknown:
            return Color.appNeutralPanelBackground
        case .normal:
            return Color(red: 0.89, green: 0.95, blue: 0.90)
        case .warning:
            return Color(red: 0.99, green: 0.94, blue: 0.76)
        case .critical:
            return Color(red: 0.97, green: 0.87, blue: 0.86)
        }
    }
}

private struct CompactStatusMetric {
    let title: String
    let symbol: String
    let elapsedText: String
    let color: Color
    let titleColor: Color
    let backgroundColor: Color
    let backgroundGradient: LinearGradient?
    let borderColor: Color
    let levelText: String?
    let levelTextColor: Color

    init(
        title: String,
        symbol: String,
        elapsedText: String,
        color: Color,
        titleColor: Color? = nil,
        backgroundColor: Color,
        backgroundGradient: LinearGradient? = nil,
        borderColor: Color? = nil,
        levelText: String? = nil,
        levelTextColor: Color? = nil
    ) {
        self.title = title
        self.symbol = symbol
        self.elapsedText = elapsedText
        self.color = color
        self.titleColor = titleColor ?? color
        self.backgroundColor = backgroundColor
        self.backgroundGradient = backgroundGradient
        self.borderColor = borderColor ?? color.opacity(0.14)
        self.levelText = levelText
        self.levelTextColor = levelTextColor ?? color
    }

    init(from metric: TimerQuarterMetric) {
        self.init(
            title: metric.title,
            symbol: metric.symbol,
            elapsedText: metric.elapsedText,
            color: metric.statusColor,
            backgroundColor: metric.cardBackgroundColor
        )
    }
}

private struct CompactStatusTileView: View {
    let metric: CompactStatusMetric
    private let tileHeight: CGFloat = 98

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: metric.symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(metric.titleColor)

                Text(metric.title)
                    .font(DashboardTypography.sectionTitle)
                    .foregroundStyle(metric.titleColor)
                    .lineLimit(1)

                Spacer(minLength: 6)

                if let levelText = metric.levelText {
                    Text(levelText)
                        .font(DashboardTypography.pillLabel)
                        .foregroundStyle(metric.levelTextColor)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Text(metric.elapsedText)
                .font(DashboardTypography.metricValue)
                .foregroundStyle(metric.color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: tileHeight, maxHeight: tileHeight, alignment: .leading)
        .background(
            tileBackground
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(metric.borderColor, lineWidth: 1)
        )
        .shadow(color: metric.backgroundGradient == nil ? .clear : metric.borderColor.opacity(0.16), radius: 10, y: 4)
    }

    @ViewBuilder
    private var tileBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if let backgroundGradient = metric.backgroundGradient {
            shape
                .fill(backgroundGradient)
                .overlay(
                    shape
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.45),
                                    Color.white.opacity(0.12),
                                    Color.clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
        } else {
            shape.fill(metric.backgroundColor)
        }
    }
}

private struct DashboardActionPill: View {
    let title: String
    let systemImage: String
    let tint: Color
    let foreground: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.bold))
                Text(title)
                    .font(DashboardTypography.buttonLabel)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(foreground)
            .background(
                Capsule(style: .continuous)
                    .fill(tint)
            )
        }
        .buttonStyle(.plain)
    }
}

private enum DashboardStatusPalette {
    static let unknown = Color(uiColor: .secondaryLabel)
    static let normal = Color(red: 0.17, green: 0.54, blue: 0.29)
    static let warning = Color(red: 0.84, green: 0.61, blue: 0.02)
    static let critical = Color(red: 0.78, green: 0.20, blue: 0.18)
}

private enum DashboardTypography {
    static let sectionTitle = Font.caption2.weight(.semibold)
    static let metaLabel = Font.caption2.weight(.semibold)
    static let supportingLabel = Font.caption2
    static let metricValue = Font.system(size: 16, weight: .bold, design: .rounded)
    static let buttonLabel = Font.callout.weight(.semibold)
    static let pillLabel = Font.caption.weight(.semibold)
}

private struct EmptyDashboardStateView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No pets yet")
                .font(.headline)
            Text("Add a pet in Settings to see dashboard cards.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.appCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.black.opacity(0.04), lineWidth: 1)
        )
    }
}

private struct DashboardQuarterPalette {
    let accent: Color
    let gradientStart: Color
    let gradientEnd: Color
    let foreground: Color

    var gradient: LinearGradient {
        LinearGradient(
            colors: [gradientStart, gradientEnd],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func accident(for tier: AccidentStreakTier) -> DashboardQuarterPalette {
        switch tier {
        case .starter:
            return DashboardQuarterPalette(
                accent: Color(uiColor: .secondaryLabel),
                gradientStart: Color(red: 0.49, green: 0.53, blue: 0.59),
                gradientEnd: Color(red: 0.30, green: 0.34, blue: 0.40),
                foreground: .white
            )
        case .bronze:
            return DashboardQuarterPalette(
                accent: Color(red: 0.75, green: 0.45, blue: 0.11),
                gradientStart: Color(red: 0.89, green: 0.61, blue: 0.29),
                gradientEnd: Color(red: 0.62, green: 0.33, blue: 0.10),
                foreground: .white
            )
        case .silver:
            return DashboardQuarterPalette(
                accent: Color(red: 0.48, green: 0.55, blue: 0.67),
                gradientStart: Color(red: 0.74, green: 0.78, blue: 0.85),
                gradientEnd: Color(red: 0.46, green: 0.51, blue: 0.63),
                foreground: .white
            )
        case .gold:
            return DashboardQuarterPalette(
                accent: Color(red: 0.83, green: 0.60, blue: 0.02),
                gradientStart: Color(red: 0.98, green: 0.84, blue: 0.22),
                gradientEnd: Color(red: 0.79, green: 0.52, blue: 0.02),
                foreground: .white
            )
        case .platinum:
            return DashboardQuarterPalette(
                accent: Color(red: 0.28, green: 0.52, blue: 0.73),
                gradientStart: Color(red: 0.54, green: 0.76, blue: 0.95),
                gradientEnd: Color(red: 0.27, green: 0.47, blue: 0.74),
                foreground: .white
            )
        case .diamond:
            return DashboardQuarterPalette(
                accent: Color(red: 0.08, green: 0.62, blue: 0.75),
                gradientStart: Color(red: 0.24, green: 0.88, blue: 0.88),
                gradientEnd: Color(red: 0.06, green: 0.53, blue: 0.72),
                foreground: .white
            )
        }
    }
}
