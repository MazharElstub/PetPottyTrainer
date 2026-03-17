import SwiftUI
import UIKit

struct MainTabView: View {
    @State private var selectedTab: AppTab = .dashboard

    private let selectionFeedback = UISelectionFeedbackGenerator()

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                DashboardView()
                    .modifier(TabSwipeModifier(onSwipe: handleSwipe))
            }
            .tag(AppTab.dashboard)
            .tabItem {
                Label("Dashboard", systemImage: "speedometer")
            }

            NavigationStack {
                TimelineView()
                    .modifier(TabSwipeModifier(onSwipe: handleSwipe))
            }
            .tag(AppTab.timeline)
            .tabItem {
                Label("Timeline", systemImage: "clock.arrow.circlepath")
            }

            NavigationStack {
                InsightsView()
                    .modifier(TabSwipeModifier(onSwipe: handleSwipe))
            }
            .tag(AppTab.insights)
            .tabItem {
                Label("Insights", systemImage: "chart.xyaxis.line")
            }

            NavigationStack {
                SettingsView()
                    .modifier(TabSwipeModifier(onSwipe: handleSwipe))
            }
            .tag(AppTab.settings)
            .tabItem {
                Label("Settings", systemImage: "gearshape")
            }
        }
        .onAppear {
            selectionFeedback.prepare()
        }
        .onChange(of: selectedTab) { _, _ in
            selectionFeedback.selectionChanged()
            selectionFeedback.prepare()
        }
    }

    private func handleSwipe(_ direction: TabSwipeDirection) {
        guard let nextTab = selectedTab.adjacent(in: direction) else { return }
        selectedTab = nextTab
    }
}

private enum AppTab: Int, CaseIterable {
    case dashboard
    case timeline
    case insights
    case settings

    func adjacent(in direction: TabSwipeDirection) -> AppTab? {
        switch direction {
        case .previous:
            return AppTab(rawValue: rawValue - 1)
        case .next:
            return AppTab(rawValue: rawValue + 1)
        }
    }
}

private enum TabSwipeDirection {
    case previous
    case next
}

private struct TabSwipeModifier: ViewModifier {
    let onSwipe: (TabSwipeDirection) -> Void

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    let horizontal = value.translation.width
                    let vertical = value.translation.height

                    guard abs(horizontal) > abs(vertical),
                          abs(horizontal) > 70
                    else {
                        return
                    }

                    onSwipe(horizontal > 0 ? .previous : .next)
                }
        )
    }
}
