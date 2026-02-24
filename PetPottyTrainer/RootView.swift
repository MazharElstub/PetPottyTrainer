import SwiftUI

struct RootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ZStack {
            switch appState.phase {
            case .loading:
                ProgressView("Loading account...")
                    .controlSize(.large)
            case .signedOut:
                AuthView()
            case .onboarding:
                OnboardingView()
            case .ready:
                MainTabView()
            }
        }
        .overlay(alignment: .top) {
            if let error = appState.errorMessage {
                BannerView(message: error, style: .error) {
                    appState.clearError()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            } else if let info = appState.infoMessage {
                BannerView(message: info, style: .info) {
                    appState.infoMessage = nil
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
        }
    }
}

private struct BannerView: View {
    enum Style {
        case error
        case info

        var tint: Color {
            switch self {
            case .error:
                return .red
            case .info:
                return .blue
            }
        }
    }

    let message: String
    let style: Style
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: style == .error ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", action: onDismiss)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(12)
        .background(style.tint)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(radius: 4)
    }
}
