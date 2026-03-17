import AuthenticationServices
import SwiftUI

struct AuthView: View {
    @EnvironmentObject private var appState: AppState

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var displayName = ""
    @State private var nonce: String?

    private enum Mode: String, CaseIterable {
        case signIn = "Sign In"
        case signUp = "Sign Up"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    header

                    Picker("Auth Mode", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: 14) {
                        if mode == .signUp {
                            TextField("Display name", text: $displayName)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .textFieldStyle(.roundedBorder)
                        }

                        TextField("Email", text: $email)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)

                        SecureField("Password", text: $password)
                            .textFieldStyle(.roundedBorder)
                    }

                    Button {
                        Task {
                            switch mode {
                            case .signIn:
                                await appState.signIn(email: email.trimmed, password: password)
                            case .signUp:
                                await appState.signUp(email: email.trimmed, password: password, displayName: displayName.trimmed)
                            }
                        }
                    } label: {
                        Text(mode == .signIn ? "Continue" : "Create Account")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSubmit)

                    HStack {
                        Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 1)
                        Text("OR")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 1)
                    }

                    SignInWithAppleButton(.signIn) { request in
                        let rawNonce = AppleSignInHelpers.randomNonce()
                        nonce = rawNonce
                        request.requestedScopes = [.fullName, .email]
                        request.nonce = AppleSignInHelpers.sha256(rawNonce)
                    } onCompletion: { result in
                        handleAppleSignIn(result)
                    }
                    .frame(height: 46)
                    .signInWithAppleButtonStyle(.black)

                    Text("Create your account first, then choose whether to start a new household or join one that was shared with you.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
            }
            .navigationTitle("Pet Manager")
            .overlay {
                if appState.isBusy {
                    ZStack {
                        Color.black.opacity(0.12).ignoresSafeArea()
                        ProgressView("Please wait")
                            .padding()
                            .background(.ultraThinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    private var canSubmit: Bool {
        let hasEmail = email.trimmed.contains("@")
        let hasPassword = password.count >= 8
        if mode == .signUp {
            return hasEmail && hasPassword && !displayName.trimmed.isEmpty
        }
        return hasEmail && hasPassword
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "pawprint.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.orange)
            Text("Build better potty habits")
                .font(.title2.weight(.semibold))
            Text("Track pee and poo events in seconds, whether you're setting up your own pet or joining a shared household.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
    }

    private func handleAppleSignIn(_ result: Result<ASAuthorization, any Error>) {
        switch result {
        case let .success(authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let token = String(data: tokenData, encoding: .utf8)
            else {
                appState.errorMessage = "Apple sign-in did not return an identity token."
                return
            }

            let fullName = [credential.fullName?.givenName, credential.fullName?.familyName]
                .compactMap { $0 }
                .joined(separator: " ")
                .trimmed

            Task {
                await appState.signInWithApple(
                    idToken: token,
                    nonce: nonce,
                    fallbackDisplayName: fullName.isEmpty ? nil : fullName
                )
            }

        case let .failure(error):
            appState.errorMessage = error.localizedDescription
        }
    }
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
