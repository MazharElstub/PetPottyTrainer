import SwiftUI

@main
struct PetPottyTrainerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .preferredColorScheme(appState.appAppearancePreference.resolvedColorScheme)
                .task {
                    await appState.bootstrap()
                }
                .onOpenURL { url in
                    Task {
                        await appState.handleIncomingURL(url)
                    }
                }
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task {
                await appState.appDidBecomeActive()
            }
        }
    }
}

private extension AppAppearancePreference {
    var resolvedColorScheme: ColorScheme? {
        switch self {
        case .system:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}
