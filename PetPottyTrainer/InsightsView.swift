import Charts
import SwiftUI

enum AccidentPulseState: Equatable {
    case insufficientData
    case noAccidents
    case improving
    case worsening
    case stable
}

struct AccidentPulseSummary: Equatable {
    let state: AccidentPulseState
    let value: String
    let subtitle: String
    let detail: String
}

enum InsightsPresentation {
    static func accidentPulse(from snapshot: InsightSnapshot) -> AccidentPulseSummary {
        guard let latestWeek = snapshot.weeklyAccidentStats.last else {
            if snapshot.totals.accident == 0 {
                return AccidentPulseSummary(
                    state: .noAccidents,
                    value: "No accidents",
                    subtitle: "Selected range",
                    detail: "Nothing logged in this period."
                )
            }

            return AccidentPulseSummary(
                state: .insufficientData,
                value: "Need 7 days",
                subtitle: "Pulse building",
                detail: "Add a full week of history for a fair accident trend."
            )
        }

        if latestWeek.accidentCount == 0 {
            return AccidentPulseSummary(
                state: .noAccidents,
                value: "No accidents",
                subtitle: "Latest full week",
                detail: "Clean week across all 7 days."
            )
        }

        switch latestWeek.trendDirection {
        case .improving:
            return AccidentPulseSummary(
                state: .improving,
                value: "Improving",
                subtitle: "Latest full week",
                detail: trendDetail(for: latestWeek)
            )
        case .worsening:
            return AccidentPulseSummary(
                state: .worsening,
                value: "Worsening",
                subtitle: "Latest full week",
                detail: trendDetail(for: latestWeek)
            )
        case .stable:
            return AccidentPulseSummary(
                state: .stable,
                value: "Stable",
                subtitle: "Latest full week",
                detail: latestWeek.deltaFromPreviousWeek == nil
                    ? "\(latestWeek.accidentCount) accident\(latestWeek.accidentCount == 1 ? "" : "s") across the first full week."
                    : "No change versus the previous full week."
            )
        }
    }

    private static func trendDetail(for stat: WeeklyAccidentStat) -> String {
        guard let delta = stat.deltaFromPreviousWeek else {
            return "\(stat.accidentCount) accident\(stat.accidentCount == 1 ? "" : "s") across the first full week."
        }

        let magnitude = abs(delta)
        let noun = magnitude == 1 ? "accident" : "accidents"
        switch stat.trendDirection {
        case .improving:
            return "\(magnitude) fewer \(noun) than the previous full week."
        case .worsening:
            return "\(magnitude) more \(noun) than the previous full week."
        case .stable:
            return "No change versus the previous full week."
        }
    }
}

struct InsightsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var selectedMetric: InsightMetricKind?
    @State private var viewedPetID: UUID?
    @State private var expandedDogSection: DogInsightsSection?
    @State private var expandedCatSection: CatInsightsSection?

    var body: some View {
        ZStack {
            Color.appPageBackground
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    topControlsSection
                    if selectedSpecies == .cat {
                        catOverviewSection
                        catCleaningRoutineSection
                    } else {
                        dogOverviewSection
                        dogRoutineSection
                        dogAccidentProgressSection
                        dogAwayTimeSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
        }
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedMetric) { metric in
            InsightMetricDrillDownSheet(
                drillDown: InsightsMetricDrillDownBuilder.build(
                    metric: metric,
                    events: viewedEvents,
                    coveragePeriods: viewedCoveragePeriods,
                    snapshot: viewedInsights,
                    selectedRangeDays: appState.insightRangeDays
                )
            )
            .presentationDetents([.medium, .large])
        }
        .onAppear {
            if viewedPetID == nil {
                viewedPetID = appState.selectedPet?.id
            }
            resetExpandedSections()
        }
        .onChange(of: appState.selectedPet?.id) { _, newValue in
            if viewedPet == nil {
                viewedPetID = newValue
            }
            resetExpandedSections()
        }
    }

    private var selectedSpecies: PetSpecies {
        viewedPet?.species ?? .dog
    }

    private var viewedPet: PetProfile? {
        appState.pet(for: viewedPetID)
    }

    private var viewedEvents: [CareEventRecord] {
        appState.events(for: viewedPet?.id)
    }

    private var viewedCoveragePeriods: [CareCoveragePeriod] {
        appState.coveragePeriods(for: viewedPet?.id)
    }

    private var viewedInsights: InsightSnapshot {
        appState.insights(for: viewedPet?.id, rangeDays: appState.insightRangeDays)
    }

    private var topControlsSection: some View {
        VStack(spacing: 12) {
            HStack {
                Spacer(minLength: 0)

                Menu {
                    ForEach(appState.pets, id: \.id) { pet in
                        Button {
                            viewedPetID = pet.id
                            resetExpandedSections()
                        } label: {
                            Text(pet.name)
                        }
                    }
                } label: {
                    CenteredPetSelectorLabel(pet: viewedPet)
                }
                .disabled(appState.pets.isEmpty)

                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Text("Range")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Menu {
                    Button("7D") {
                        appState.insightRangeDays = 7
                    }
                    Button("14D") {
                        appState.insightRangeDays = 14
                    }
                    Button("30D") {
                        appState.insightRangeDays = 30
                    }
                } label: {
                    CapsuleMenuLabel(title: rangeSelectorTitle, width: 96)
                }
                .onChange(of: appState.insightRangeDays) { _, _ in
                    Task { await appState.appDidBecomeActive() }
                }

                Spacer(minLength: 0)
            }
        }
    }

    private var rangeSelectorTitle: String {
        "\(appState.insightRangeDays)D"
    }

    private var overviewColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12)
        ]
    }

    private var dogOverviewSection: some View {
        LazyVGrid(columns: overviewColumns, spacing: 12) {
            metricButton(for: .medianPeeGap) {
                InsightsOverviewTile(
                    title: "Typical pee gap",
                    value: durationText(viewedInsights.medianPeeIntervalMinutes),
                    accent: .blue
                )
            }
            metricButton(for: .medianPooGap) {
                InsightsOverviewTile(
                    title: "Typical poo gap",
                    value: durationText(viewedInsights.medianPooIntervalMinutes),
                    accent: .brown
                )
            }
            metricButton(for: .dailyFrequency) {
                InsightsCompactFrequencyTile(
                    title: "Daily frequency",
                    primaryValue: "\(compactAverageText(viewedInsights.averagePeesPerDay)) pee",
                    secondaryValue: "\(compactAverageText(viewedInsights.averagePoosPerDay)) poo",
                    accent: .orange
                )
            }
            metricButton(for: .accidentRiskWindow) {
                InsightsOverviewTile(
                    title: "Accident risk window",
                    value: accidentWindowValue,
                    accent: .red
                )
            }
        }
    }

    private var dogRoutineSection: some View {
        InsightsDisclosureCard(
            title: "Routine & Timing",
            isExpanded: dogSectionBinding(.routine)
        ) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 0) {
                    metricButton(for: .meanPeeGap) {
                        SupportingMetricRow(
                            title: "Mean pee gap",
                            value: durationText(viewedInsights.averagePeeIntervalMinutes),
                            detail: "Average across fully tracked pee intervals.",
                            accent: .blue,
                            showsDisclosure: true
                        )
                    }
                    cardDivider
                    metricButton(for: .meanPooGap) {
                        SupportingMetricRow(
                            title: "Mean poo gap",
                            value: durationText(viewedInsights.averagePooIntervalMinutes),
                            detail: "Average across fully tracked poo intervals.",
                            accent: .brown,
                            showsDisclosure: true
                        )
                    }
                    cardDivider
                    metricButton(for: .longestGap) {
                        SupportingMetricRow(
                            title: "Longest gap",
                            value: durationText(viewedInsights.longestGapMinutes),
                            detail: "Longest observed event-to-event gap in the selected period.",
                            accent: .orange,
                            showsDisclosure: true
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        ChartLegendChip(title: "Pees / day", color: .blue)
                        ChartLegendChip(title: "Poos / day", color: .brown)
                    }

                    Chart {
                        ForEach(viewedInsights.dailyPeeTrend) { point in
                            BarMark(
                                x: .value("Day", point.date),
                                y: .value("Count", point.count)
                            )
                            .foregroundStyle(.blue.gradient)
                            .position(by: .value("Type", "Pee"))
                        }

                        ForEach(viewedInsights.dailyPooTrend) { point in
                            BarMark(
                                x: .value("Day", point.date),
                                y: .value("Count", point.count)
                            )
                            .foregroundStyle(.brown.gradient)
                            .position(by: .value("Type", "Poo"))
                        }
                    }
                    .frame(height: 220)

                    Text("Bars show actual logged counts. Away-time coverage is reflected in the tracked-day averages above.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var dogAccidentProgressSection: some View {
        InsightsDisclosureCard(
            title: "Accident Progress",
            isExpanded: dogSectionBinding(.accidentProgress)
        ) {
            VStack(alignment: .leading, spacing: 14) {
                MeaningRow(
                    title: "Accident pulse",
                    value: accidentPulse.value,
                    detail: accidentPulse.detail,
                    accent: accidentPulseColor,
                    showsDisclosure: false
                )

                VStack(spacing: 0) {
                    MeaningRow(
                        title: "Improvement over time",
                        value: accidentTierImprovementValue,
                        detail: accidentTierImprovementDetail,
                        accent: accidentTierImprovementColor,
                        showsDisclosure: false
                    )
                    cardDivider
                    MeaningRow(
                        title: "Best level",
                        value: bestAccidentTierValue,
                        detail: "Highest clean-streak level reached at any point in the selected range.",
                        accent: tierColor(viewedInsights.bestAccidentTier),
                        showsDisclosure: false
                    )
                    cardDivider
                    MeaningRow(
                        title: "Most time spent",
                        value: mostTimeSpentTierValue,
                        detail: "Level that held the most observed time in this range.",
                        accent: tierColor(viewedInsights.mostTimeSpentAccidentTier?.tier),
                        showsDisclosure: false
                    )
                    cardDivider
                    MeaningRow(
                        title: "Tier history",
                        value: tierHistoryValue,
                        detail: "Time spent in each streak level during the selected range.",
                        accent: .secondary,
                        showsDisclosure: false
                    )
                }

                if !viewedInsights.accidentTierTrend.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ChartLegendChip(title: "Average streak level", color: .green)

                        Chart(viewedInsights.accidentTierTrend) { point in
                            AreaMark(
                                x: .value("Day", point.date),
                                y: .value("Level", point.averageScore)
                            )
                            .interpolationMethod(.linear)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.green.opacity(0.18), .green.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                            LineMark(
                                x: .value("Day", point.date),
                                y: .value("Level", point.averageScore)
                            )
                            .interpolationMethod(.linear)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                            .foregroundStyle(.green.gradient)

                            PointMark(
                                x: .value("Day", point.date),
                                y: .value("Level", point.averageScore)
                            )
                            .foregroundStyle(.green)
                        }
                        .frame(height: 200)
                        .chartYScale(domain: 1...6)
                        .chartYAxis {
                            AxisMarks(values: AccidentStreakTier.allCases.map { Double($0.levelNumber) }) { value in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4]))
                                    .foregroundStyle(Color.secondary.opacity(0.25))
                                AxisTick()
                                if let rawValue = value.as(Double.self),
                                   let tier = AccidentStreakTier(levelNumber: Int(rawValue.rounded())) {
                                    AxisValueLabel(tier.shortDisplayName)
                                }
                            }
                        }

                        Text("Higher levels mean longer clean streaks. The line shows the average tier reached across each day.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !viewedInsights.accidentTrend.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Chart(viewedInsights.accidentTrend) { point in
                            BarMark(
                                x: .value("Day", point.date),
                                y: .value("Accidents", point.count)
                            )
                            .foregroundStyle(.red.gradient)
                        }
                        .frame(height: 180)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Weekly accident trend")
                        .font(.subheadline.weight(.semibold))

                    if viewedInsights.weeklyAccidentStats.isEmpty {
                        Text("Add at least 7 days of history to compare full weeks.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(viewedInsights.weeklyAccidentStats.enumerated()), id: \.element.id) { index, stat in
                            WeeklyAccidentTrendRow(
                                stat: stat,
                                isLatest: index == viewedInsights.weeklyAccidentStats.count - 1
                            )
                        }
                    }
                }

                if !viewedInsights.accidentTierHistory.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(viewedInsights.accidentTierHistory) { summary in
                            TierHistoryRow(
                                summary: summary,
                                color: tierColor(summary.tier),
                                durationText: tierDurationCompactText(summary.minutes)
                            )
                        }
                    }
                }
            }
        }
    }

    private var dogAwayTimeSection: some View {
        InsightsDisclosureCard(
            title: "Non-tracking Events",
            isExpanded: dogSectionBinding(.awayTime)
        ) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 0) {
                    MeaningRow(
                        title: "Away time logged",
                        value: durationText(viewedInsights.coverageMinutes),
                        detail: "Total untracked or reduced-observation time in the selected range.",
                        accent: .purple,
                        showsDisclosure: false
                    )
                    cardDivider
                    MeaningRow(
                        title: "Tracked days",
                        value: trackedDaysText(viewedInsights.equivalentTrackedDays),
                        detail: "Bathroom averages use this tracked-time denominator.",
                        accent: .orange,
                        showsDisclosure: false
                    )
                    cardDivider
                    MeaningRow(
                        title: "Away visits",
                        value: "\(viewedInsights.coverageCategoryBreakdown.reduce(0) { $0 + $1.count })",
                        detail: "Count of away-time periods in the selected range.",
                        accent: .blue,
                        showsDisclosure: false
                    )
                }

                if viewedInsights.coverageTrend.isEmpty {
                    Text("No away-time periods logged in this range.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            ForEach(viewedInsights.coverageCategoryBreakdown) { summary in
                                ChartLegendChip(title: summary.category.shortDisplayName, color: summary.category.tintColor)
                            }
                        }

                        Chart(viewedInsights.coverageTrend) { point in
                            BarMark(
                                x: .value("Day", point.date),
                                y: .value("Hours", Double(point.minutes) / 60.0)
                            )
                            .foregroundStyle(point.category.tintColor)
                            .position(by: .value("Category", point.category.displayName))
                        }
                        .frame(height: 180)
                    }
                }

                if !viewedInsights.coverageCategoryBreakdown.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(viewedInsights.coverageCategoryBreakdown) { summary in
                            HStack(spacing: 10) {
                                CoverageCategoryBadge(category: summary.category)
                                Spacer()
                                Text("\(summary.count) visits")
                                    .font(.subheadline.weight(.semibold))
                                Text(durationText(summary.totalMinutes))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private var catOverviewSection: some View {
        LazyVGrid(columns: overviewColumns, spacing: 12) {
            InsightsOverviewTile(
                title: "Latest litter clean",
                value: WidgetSupport.relativeTimeText(from: viewedEvents.first(where: { $0.eventType == .litterClean })?.occurredAt),
                accent: .green
            )
            InsightsOverviewTile(
                title: "Median clean gap",
                value: durationText(viewedInsights.medianLitterCleanIntervalMinutes),
                accent: .green
            )
            InsightsOverviewTile(
                title: "Daily clean frequency",
                value: litterAverageText(viewedInsights.averageLitterCleansPerDay),
                accent: .orange
            )
        }
    }

    private var catCleaningRoutineSection: some View {
        InsightsDisclosureCard(
            title: "Cleaning Routine",
            isExpanded: catSectionBinding(.cleaningRoutine)
        ) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 0) {
                    SupportingMetricRow(
                        title: "Mean clean gap",
                        value: durationText(viewedInsights.averageLitterCleanIntervalMinutes),
                        detail: "Average across all logged litter-clean intervals.",
                        accent: .green,
                        showsDisclosure: false
                    )
                    cardDivider
                    SupportingMetricRow(
                        title: "Longest gap",
                        value: durationText(viewedInsights.longestGapMinutes),
                        detail: "Longest gap between any care logs in the selected period.",
                        accent: .orange,
                        showsDisclosure: false
                    )
                }

                VStack(alignment: .leading, spacing: 12) {
                    ChartLegendChip(title: "Cleans / day", color: .green)

                    Chart(viewedInsights.dailyLitterCleanTrend) { point in
                        BarMark(
                            x: .value("Day", point.date),
                            y: .value("Count", point.count)
                        )
                        .foregroundStyle(.green.gradient)
                    }
                    .frame(height: 220)
                }
            }
        }
    }

    private func dogSectionBinding(_ section: DogInsightsSection) -> Binding<Bool> {
        Binding(
            get: { expandedDogSection == section },
            set: { isExpanded in
                if isExpanded {
                    expandedDogSection = section
                } else {
                    expandedDogSection = nil
                }
            }
        )
    }

    private func catSectionBinding(_ section: CatInsightsSection) -> Binding<Bool> {
        Binding(
            get: { expandedCatSection == section },
            set: { isExpanded in
                if isExpanded {
                    expandedCatSection = section
                } else {
                    expandedCatSection = nil
                }
            }
        )
    }

    private func resetExpandedSections() {
        expandedDogSection = nil
        expandedCatSection = nil
    }

    private var accidentPulse: AccidentPulseSummary {
        InsightsPresentation.accidentPulse(from: viewedInsights)
    }

    private var accidentPulseColor: Color {
        switch accidentPulse.state {
        case .insufficientData:
            return .secondary
        case .noAccidents:
            return .green
        case .improving:
            return .green
        case .worsening:
            return .red
        case .stable:
            return .orange
        }
    }

    private var accidentWindowValue: String {
        guard let likelyDaypart = viewedInsights.accidentLikelyDaypart else {
            return "No accident pattern"
        }
        return likelyDaypart.daypart.displayName
    }

    private var accidentWindowDetail: String {
        guard let likelyDaypart = viewedInsights.accidentLikelyDaypart else {
            return "No accidents logged in this range, so there is no risk window to flag."
        }
        let share = Int((likelyDaypart.shareOfAccidents * 100).rounded())
        return "\(likelyDaypart.daypart.descriptor) • \(share)% of accidents happened here."
    }

    private var accidentTierImprovementValue: String {
        guard let delta = viewedInsights.accidentTierScoreDelta else { return "--" }
        if abs(delta) < 0.05 {
            return "Flat"
        }
        return String(format: "%@%.1f levels", delta > 0 ? "+" : "", delta)
    }

    private var accidentTierImprovementDetail: String {
        guard let currentScore = viewedInsights.accidentTierAverageScore,
              let previousScore = viewedInsights.previousAccidentTierAverageScore else {
            return "Need an earlier comparison window to measure level improvement fairly."
        }
        return String(
            format: "Average streak tier %.1f in this %d-day range versus %.1f in the previous %d days.",
            currentScore,
            appState.insightRangeDays,
            previousScore,
            appState.insightRangeDays
        )
    }

    private var accidentTierImprovementColor: Color {
        guard let delta = viewedInsights.accidentTierScoreDelta else { return .secondary }
        if abs(delta) < 0.05 {
            return .secondary
        }
        return delta > 0 ? .green : .red
    }

    private var bestAccidentTierValue: String {
        viewedInsights.bestAccidentTier?.shortDisplayName ?? "--"
    }

    private var mostTimeSpentTierValue: String {
        guard let summary = viewedInsights.mostTimeSpentAccidentTier else { return "--" }
        return "\(summary.tier.shortDisplayName) (\(tierDurationCompactText(summary.minutes)))"
    }

    private var tierHistoryValue: String {
        guard !viewedInsights.accidentTierHistory.isEmpty else { return "--" }
        return viewedInsights.accidentTierHistory
            .map { "\($0.tier.shortDisplayName) \(tierDurationCompactText($0.minutes))" }
            .joined(separator: ", ")
    }

    private var cardDivider: some View {
        Divider()
            .padding(.leading, 0)
    }

    private func metricButton<Content: View>(for metric: InsightMetricKind, @ViewBuilder content: () -> Content) -> some View {
        Button {
            selectedMetric = metric
        } label: {
            content()
        }
        .buttonStyle(.plain)
    }

    private func durationText(_ minutes: Int?) -> String {
        guard let minutes else { return "--" }
        return WidgetSupport.elapsedText(fromMinutes: minutes)
    }

    private func dailyAverageText(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.1f/tracked day", value)
    }

    private func compactAverageText(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.1f", value)
    }

    private func trackedDaysText(_ value: Double) -> String {
        String(format: "%.1fd", value)
    }

    private func litterAverageText(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.1f/day", value)
    }

    private func tierDurationCompactText(_ minutes: Int) -> String {
        guard minutes > 0 else { return "0d" }
        if minutes >= 24 * 60 {
            let days = Double(minutes) / 1440.0
            if abs(days.rounded() - days) < 0.05 {
                return "\(Int(days.rounded()))d"
            }
            return String(format: "%.1fd", days)
        }
        if minutes >= 60 {
            return "\(minutes / 60)h"
        }
        return "\(minutes)m"
    }

    private func tierColor(_ tier: AccidentStreakTier?) -> Color {
        switch tier {
        case .starter:
            return .orange
        case .bronze:
            return .brown
        case .silver:
            return .gray
        case .gold:
            return .yellow
        case .platinum:
            return .teal
        case .diamond:
            return .blue
        case nil:
            return .secondary
        }
    }
}

private enum DogInsightsSection: Hashable {
    case routine
    case accidentProgress
    case awayTime
}

private enum CatInsightsSection: Hashable {
    case cleaningRoutine
}

private extension View {
    func cardStyle() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.appCardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.black.opacity(0.04), lineWidth: 1)
            )
    }
}

private struct InsightsDisclosureCard<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    let content: () -> Content

    init(
        title: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self._isExpanded = isExpanded
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color.orange.opacity(0.8))
                        .frame(width: 4, height: 18)

                    Text(title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.primary)

                    Spacer(minLength: 12)

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle()
                                .fill(Color.appNeutralPanelBackground)
                        )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                content()
            }
        }
        .cardStyle()
    }
}

private struct InsightsOverviewTile: View {
    let title: String
    let value: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(accent)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.appCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(accent.opacity(0.14), lineWidth: 1)
        )
    }
}

private struct InsightsCompactFrequencyTile: View {
    let title: String
    let primaryValue: String
    let secondaryValue: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(primaryValue)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                Text(secondaryValue)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.appCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(accent.opacity(0.14), lineWidth: 1)
        )
    }
}

private struct MeaningRow: View {
    let title: String
    let value: String
    let detail: String
    let accent: Color
    let showsDisclosure: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 12)
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .multilineTextAlignment(.trailing)

                if showsDisclosure {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }
}

private struct SupportingMetricRow: View {
    let title: String
    let value: String
    let detail: String
    let accent: Color
    let showsDisclosure: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)

                if showsDisclosure {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }
}

private struct InsightMetricDrillDownSheet: View {
    let drillDown: InsightMetricDrillDown

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(drillDown.title)
                            .font(.headline)
                        Text(drillDown.headlineValue)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(primaryColor)
                        Text(drillDown.interpretation)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if hasChartData {
                        VStack(alignment: .leading, spacing: 12) {
                            if drillDown.chartStyle != .singleLine {
                                HStack(spacing: 8) {
                                    ForEach(drillDown.series) { series in
                                        ChartLegendChip(title: series.title, color: color(for: series.kind))
                                    }
                                }
                            }

                            chartContent
                                .frame(height: 260)
                        }
                        .cardStyle()
                    } else {
                        Text("Not enough history yet to show this trend.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .cardStyle()
                    }

                    HStack(spacing: 10) {
                        SummaryPill(title: "Current range", value: drillDown.currentValueText)
                        SummaryPill(title: "Previous point", value: drillDown.previousValueText ?? "--")
                        SummaryPill(title: "Trend", value: trendLabel, accent: trendColor)
                    }

                    Text(drillDown.context)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .cardStyle()
                }
                .padding(16)
            }
            .navigationTitle("Metric Trend")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var hasChartData: Bool {
        drillDown.series.contains { !$0.points.isEmpty }
    }

    @ViewBuilder
    private var chartContent: some View {
        switch drillDown.chartStyle {
        case .singleLine:
            Chart(drillDown.series.first?.points ?? []) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(primaryColor.gradient)
                PointMark(
                    x: .value("Date", point.date),
                    y: .value("Value", point.value)
                )
                .foregroundStyle(primaryColor)
            }
        case .dualLine:
            Chart {
                ForEach(drillDown.series) { series in
                    ForEach(series.points) { point in
                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Value", point.value),
                            series: .value("Series", series.title)
                        )
                        .interpolationMethod(.linear)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(by: .value("Series", series.title))

                        PointMark(
                            x: .value("Date", point.date),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(by: .value("Series", series.title))
                    }
                }
            }
            .chartForegroundStyleScale([
                "Pees / day": Color.blue,
                "Poos / day": Color.brown
            ])
        case .groupedBars:
            Chart {
                ForEach(drillDown.series) { series in
                    ForEach(series.points) { point in
                        BarMark(
                            x: .value("Date", point.date),
                            y: .value(series.title, point.value)
                        )
                        .foregroundStyle(color(for: series.kind).gradient)
                        .position(by: .value("Series", series.title))
                    }
                }
            }
        }
    }

    private var primaryColor: Color {
        switch drillDown.metric {
        case .medianPeeGap, .meanPeeGap:
            return .blue
        case .medianPooGap, .meanPooGap:
            return .brown
        case .dailyFrequency, .longestGap:
            return .orange
        case .accidentRiskWindow:
            return .red
        }
    }

    private func color(for kind: InsightDrillDownSeriesKind) -> Color {
        switch kind {
        case .primary:
            return .blue
        case .secondary:
            return .brown
        case .morning:
            return .orange
        case .afternoon:
            return .yellow
        case .evening:
            return .red
        case .night:
            return .indigo
        }
    }

    private var trendLabel: String {
        switch drillDown.trendDirection {
        case .up:
            return "Up"
        case .down:
            return "Down"
        case .flat:
            return "Flat"
        case .unavailable:
            return "--"
        }
    }

    private var trendColor: Color {
        switch drillDown.trendDirection {
        case .up:
            return .red
        case .down:
            return .green
        case .flat, .unavailable:
            return .secondary
        }
    }
}

private struct SummaryPill: View {
    let title: String
    let value: String
    var accent: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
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

private struct ChartLegendChip: View {
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous)
                .fill(Color.appNeutralPanelBackground)
        )
    }
}

private struct WeeklyAccidentTrendRow: View {
    let stat: WeeklyAccidentStat
    let isLatest: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: trendIcon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(trendColor)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(weekLabel)
                    .font(.subheadline.weight(.semibold))

                Text("\(stat.accidentCount) accident\(stat.accidentCount == 1 ? "" : "s") • \(String(format: "%.1f", stat.accidentsPerDay))/day")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(trendText)
                    .font(.caption)
                    .foregroundStyle(trendColor)
            }

            Spacer()

            if isLatest {
                Text("Latest")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.red.opacity(0.08)))
            }
        }
    }

    private var weekLabel: String {
        let formatter = DateIntervalFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .none
        return formatter.string(from: stat.weekStart, to: stat.weekEnd)
    }

    private var trendIcon: String {
        switch stat.trendDirection {
        case .improving:
            return "arrow.down.right"
        case .worsening:
            return "arrow.up.right"
        case .stable:
            return "minus"
        }
    }

    private var trendColor: Color {
        switch stat.trendDirection {
        case .improving:
            return .green
        case .worsening:
            return .red
        case .stable:
            return .secondary
        }
    }

    private var trendText: String {
        guard let delta = stat.deltaFromPreviousWeek else {
            return "First full week in range"
        }
        if delta == 0 {
            return "No change versus previous week"
        }
        let magnitude = abs(delta)
        let noun = magnitude == 1 ? "accident" : "accidents"
        switch stat.trendDirection {
        case .improving:
            return "\(magnitude) fewer \(noun) than previous week"
        case .worsening:
            return "\(magnitude) more \(noun) than previous week"
        case .stable:
            return "No change versus previous week"
        }
    }
}

private struct TierHistoryRow: View {
    let summary: AccidentTierDurationSummary
    let color: Color
    let durationText: String

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(summary.tier.shortDisplayName)
                    .font(.subheadline.weight(.semibold))
            }

            Spacer()

            Text("\(summary.reachedCount)x reached")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(durationText)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
        }
    }
}
