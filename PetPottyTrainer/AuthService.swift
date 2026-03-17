import Foundation

struct AuthSession: Codable, Sendable {
    let userID: UUID
    let email: String
    let displayName: String
    let accessToken: String
    let refreshToken: String?
    let expiresAt: Date?
}

protocol AuthServicing {
    func restoreSession() async throws -> AuthSession?
    func refreshSession(afterUnauthorized currentSession: AuthSession?) async throws -> AuthSession?
    func signUp(email: String, password: String, displayName: String) async throws -> AuthSession
    func signIn(email: String, password: String) async throws -> AuthSession
    func signInWithApple(idToken: String, nonce: String?, displayName: String?) async throws -> AuthSession
    func updateStoredSessionDisplayName(_ displayName: String, currentSession: AuthSession?) async throws -> AuthSession?
    func signOut(currentAccessToken: String?) async
}

final class SupabaseAuthService: AuthServicing {
    private enum Constants {
        static let keychainService = "PetPottyTrainer.Auth"
        static let keychainAccount = "supabase.session"
    }

    private let config = SupabaseConfig.fromMainBundle()
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder
    private let session = URLSession(configuration: .default)

    init() {
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
    }

    func restoreSession() async throws -> AuthSession? {
        guard let data = try KeychainStore.read(service: Constants.keychainService, account: Constants.keychainAccount) else {
            return nil
        }

        let stored = try decoder.decode(AuthSession.self, from: data)

        // If Supabase is now configured, discard local fallback sessions.
        if config != nil, stored.accessToken == "local-dev-token" {
            KeychainStore.delete(service: Constants.keychainService, account: Constants.keychainAccount)
            return nil
        }

        // Discard sessions issued for a different Supabase project.
        if let config,
           let issuerHost = jwtIssuerHost(fromAccessToken: stored.accessToken),
           issuerHost.caseInsensitiveCompare(config.url.host ?? "") != .orderedSame
        {
            KeychainStore.delete(service: Constants.keychainService, account: Constants.keychainAccount)
            return nil
        }

        guard let expiresAt = stored.expiresAt else {
            return stored
        }

        if expiresAt.timeIntervalSinceNow > 120 {
            return stored
        }

        guard let refreshed = try await refreshSession(stored) else {
            KeychainStore.delete(service: Constants.keychainService, account: Constants.keychainAccount)
            return nil
        }
        try persist(session: refreshed)
        return refreshed
    }

    func refreshSession(afterUnauthorized currentSession: AuthSession?) async throws -> AuthSession? {
        let baseSession: AuthSession?
        if let currentSession {
            baseSession = currentSession
        } else {
            baseSession = try await restoreSession()
        }
        guard let baseSession else {
            return nil
        }

        guard let refreshed = try await refreshSession(baseSession) else {
            KeychainStore.delete(service: Constants.keychainService, account: Constants.keychainAccount)
            return nil
        }

        try persist(session: refreshed)
        return refreshed
    }

    func signUp(email: String, password: String, displayName: String) async throws -> AuthSession {
        guard let config else {
            let fallback = AuthSession(
                userID: UUID(),
                email: email,
                displayName: displayName,
                accessToken: "local-dev-token",
                refreshToken: nil,
                expiresAt: nil
            )
            try persist(session: fallback)
            return fallback
        }

        let requestBody = SignUpRequest(email: email, password: password, data: SignUpMetadata(display_name: displayName))
        let endpoint = config.url.appending(path: "/auth/v1/signup")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = try encoder.encode(requestBody)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        if let tokenResponse = try? decoder.decode(TokenResponse.self, from: data),
           let mapped = mapTokenResponse(tokenResponse, preferredDisplayName: displayName) {
            try persist(session: mapped)
            return mapped
        }

        // If email confirmation is enabled, signup may not include a session.
        return try await signIn(email: email, password: password)
    }

    func signIn(email: String, password: String) async throws -> AuthSession {
        guard let config else {
            let fallback = AuthSession(
                userID: UUID(),
                email: email,
                displayName: email.components(separatedBy: "@").first ?? "Pet Owner",
                accessToken: "local-dev-token",
                refreshToken: nil,
                expiresAt: nil
            )
            try persist(session: fallback)
            return fallback
        }

        let endpoint = config.url.appending(path: "/auth/v1/token")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "grant_type", value: "password")]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "POST"
        request.httpBody = try encoder.encode(PasswordSignInRequest(email: email, password: password))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let tokenResponse = try decoder.decode(TokenResponse.self, from: data)
        guard let mapped = mapTokenResponse(tokenResponse, preferredDisplayName: nil) else {
            throw AuthServiceError.invalidResponse
        }

        try persist(session: mapped)
        return mapped
    }

    func signInWithApple(idToken: String, nonce: String?, displayName: String?) async throws -> AuthSession {
        guard let config else {
            let fallback = AuthSession(
                userID: UUID(),
                email: "apple-user@local.dev",
                displayName: displayName ?? "Pet Owner",
                accessToken: "local-dev-token",
                refreshToken: nil,
                expiresAt: nil
            )
            try persist(session: fallback)
            return fallback
        }

        let endpoint = config.url.appending(path: "/auth/v1/token")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "grant_type", value: "id_token")]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "POST"

        let body = AppleSignInRequest(provider: "apple", id_token: idToken, nonce: nonce)
        request.httpBody = try encoder.encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let tokenResponse = try decoder.decode(TokenResponse.self, from: data)
        guard let mapped = mapTokenResponse(tokenResponse, preferredDisplayName: displayName) else {
            throw AuthServiceError.invalidResponse
        }

        try persist(session: mapped)
        return mapped
    }

    func updateStoredSessionDisplayName(_ displayName: String, currentSession: AuthSession?) async throws -> AuthSession? {
        let trimmedDisplayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDisplayName.isEmpty else {
            return currentSession
        }

        if let currentSession {
            let updatedSession = currentSession.withDisplayName(trimmedDisplayName)
            try persist(session: updatedSession)
            return updatedSession
        }

        guard let restoredSession = try await restoreSession() else {
            return nil
        }

        let updatedSession = restoredSession.withDisplayName(trimmedDisplayName)
        try persist(session: updatedSession)
        return updatedSession
    }

    func signOut(currentAccessToken: String?) async {
        defer {
            KeychainStore.delete(service: Constants.keychainService, account: Constants.keychainAccount)
        }

        guard let config, let token = currentAccessToken else {
            return
        }

        var request = URLRequest(url: config.url.appending(path: "/auth/v1/logout"))
        request.httpMethod = "POST"
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        _ = try? await session.data(for: request)
    }

    private func refreshSession(_ sessionValue: AuthSession) async throws -> AuthSession? {
        guard let config, let refreshToken = sessionValue.refreshToken else {
            return nil
        }

        let endpoint = config.url.appending(path: "/auth/v1/token")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token")]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "POST"
        request.httpBody = try encoder.encode(RefreshTokenRequest(refresh_token: refreshToken))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")

        let (data, response) = try await self.session.data(for: request)
        try validate(response: response, data: data)

        let tokenResponse = try decoder.decode(TokenResponse.self, from: data)
        return mapTokenResponse(tokenResponse, preferredDisplayName: sessionValue.displayName)
    }

    private func persist(session: AuthSession) throws {
        let data = try encoder.encode(session)
        try KeychainStore.save(data: data, service: Constants.keychainService, account: Constants.keychainAccount)
    }

    private func mapTokenResponse(_ response: TokenResponse, preferredDisplayName: String?) -> AuthSession? {
        guard let userID = UUID(uuidString: response.user.id) else {
            return nil
        }

        let metadataName = response.user.user_metadata?.display_name
        let displayName = [preferredDisplayName, metadataName, response.user.email?.components(separatedBy: "@").first]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? "Pet Owner"

        let expiresAt = response.expires_in.map { Date().addingTimeInterval(TimeInterval($0)) }

        return AuthSession(
            userID: userID,
            email: response.user.email ?? "unknown@example.com",
            displayName: displayName,
            accessToken: response.access_token,
            refreshToken: response.refresh_token,
            expiresAt: expiresAt
        )
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AuthServiceError.invalidResponse
        }

        guard (200..<300).contains(http.statusCode) else {
            if let serverError = try? JSONDecoder().decode(SupabaseErrorPayload.self, from: data) {
                throw AuthServiceError.server(serverError.error_description ?? serverError.msg ?? serverError.error ?? "Request failed")
            }
            throw AuthServiceError.server("Request failed with status \(http.statusCode)")
        }
    }

    private func jwtIssuerHost(fromAccessToken token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }

        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = payload.count % 4
        if remainder > 0 {
            payload += String(repeating: "=", count: 4 - remainder)
        }

        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONDecoder().decode(JWTClaims.self, from: data),
              let issuer = claims.iss,
              let url = URL(string: issuer),
              let host = url.host
        else {
            return nil
        }

        return host
    }
}

enum AuthServiceError: LocalizedError {
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Unexpected authentication response."
        case let .server(message):
            return message
        }
    }
}

private struct SignUpRequest: Encodable {
    let email: String
    let password: String
    let data: SignUpMetadata
}

private struct SignUpMetadata: Encodable {
    let display_name: String
}

private struct PasswordSignInRequest: Encodable {
    let email: String
    let password: String
}

private struct AppleSignInRequest: Encodable {
    let provider: String
    let id_token: String
    let nonce: String?
}

private struct RefreshTokenRequest: Encodable {
    let refresh_token: String
}

private struct TokenResponse: Decodable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Int?
    let user: SupabaseUser
}

private struct SupabaseUser: Decodable {
    let id: String
    let email: String?
    let user_metadata: UserMetadata?
}

private struct UserMetadata: Decodable {
    let display_name: String?
}

private struct SupabaseErrorPayload: Decodable {
    let error: String?
    let msg: String?
    let error_description: String?
}

private struct JWTClaims: Decodable {
    let iss: String?
}

private extension AuthSession {
    func withDisplayName(_ displayName: String) -> AuthSession {
        AuthSession(
            userID: userID,
            email: email,
            displayName: displayName,
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: expiresAt
        )
    }
}
