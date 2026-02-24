import Charts
import SwiftUI

struct InsightsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("Range", selection: $appState.insightRangeDays) {
                    Text("7D").tag(7)
                    Text("14D").tag(14)
                    Text("30D").tag(30)
                }
                .pickerStyle(.segmented)
                .onChange(of: appState.insightRangeDays) { _, _ in
                    Task { await appState.appDidBecomeActive() }
                }

                metrics

                VStack(alignment: .leading, spacing: 10) {
                    Text("Daily Event Trend")
                        .font(.headline)
                    Chart(appState.insights.trendPoints) { point in
                        LineMark(
                            x: .value("Day", point.date),
                            y: .value("Count", point.count)
                        )
                        .interpolationMethod(.catmullRom)

                        AreaMark(
                            x: .value("Day", point.date),
                            y: .value("Count", point.count)
                        )
                        .foregroundStyle(.blue.opacity(0.2))
                    }
                    .frame(height: 220)
                }
                .cardStyle()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Accident Trend")
                        .font(.headline)
                    Chart(appState.insights.accidentTrend) { point in
                        BarMark(
                            x: .value("Day", point.date),
                            y: .value("Accidents", point.count)
                        )
                        .foregroundStyle(.red)
                    }
                    .frame(height: 180)
                }
                .cardStyle()
            }
            .padding(16)
        }
        .navigationTitle("Insights")
    }

    private var metrics: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MetricCard(
                    title: "Avg Pee Interval",
                    value: appState.insights.averagePeeIntervalMinutes.map { "\($0)m" } ?? "--",
                    subtitle: "Rolling average",
                    color: .blue
                )
                MetricCard(
                    title: "Avg Poo Interval",
                    value: appState.insights.averagePooIntervalMinutes.map { "\($0)m" } ?? "--",
                    subtitle: "Rolling average",
                    color: .brown
                )
            }
            MetricCard(
                title: "Longest Gap",
                value: appState.insights.longestGapMinutes.map { "\($0)m" } ?? "--",
                subtitle: "Within selected period",
                color: .orange
            )
        }
    }
}

private extension View {
    func cardStyle() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(uiColor: .secondarySystemBackground)))
    }
}
