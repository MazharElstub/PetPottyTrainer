import Foundation

actor SupabaseSyncEngine {
    private let config = SupabaseConfig.fromMainBundle()
    private let session = URLSession(configuration: .default)
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init() {
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = ISO8601DateFormatter.withFractional.date(from: value) {
                return date
            }
            if let date = ISO8601DateFormatter.noFractional.date(from: value) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(value)")
        }

        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ISO8601DateFormatter.withFractional.string(from: date))
        }
    }

    func syncPendingEvents(authSession: AuthSession, store: PetLocalStore) async {
        guard config != nil else {
            try? await store.setLastSyncDate(.now)
            return
        }

        do {
            let pending = try await store.pendingEvents()
            for event in pending {
                try await store.markEventSyncState(eventID: event.id, syncState: .syncing)

                do {
                    try await upsertEvent(event, authSession: authSession)
                    try await store.markEventSyncState(eventID: event.id, syncState: .synced, syncAttempts: event.syncAttempts + 1)
                } catch {
                    let attempts = event.syncAttempts + 1
                    try? await store.markEventSyncState(
                        eventID: event.id,
                        syncState: .failed,
                        syncAttempts: attempts,
                        lastSyncError: error.localizedDescription
                    )
                }
            }

            let snapshot = try await store.snapshot()
            let householdIDs = snapshot.households.map(\.id)
            if !householdIDs.isEmpty {
                let remote = try await fetchRemoteEvents(householdIDs: householdIDs, authSession: authSession)
                try await store.mergeRemoteEvents(remote)
            }

            try await store.setLastSyncDate(.now)
        } catch {
            // Keep local operations available even when network sync fails.
        }
    }

    func createInvite(
        householdID: UUID,
        email: String,
        role: HouseholdRole,
        authSession: AuthSession
    ) async throws -> String {
        guard let config else {
            return "Invite flow is enabled when Supabase configuration is provided."
        }

        let endpoint = config.url.appending(path: "/functions/v1/edge_create_invite")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = try encoder.encode(CreateInviteRequest(household_id: householdID, email: email, role: role.rawValue))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let result = try decoder.decode(CreateInviteResponse.self, from: data)
        return result.message ?? "Invite created."
    }

    private func upsertEvent(_ event: PottyEventRecord, authSession: AuthSession) async throws {
        guard let config else { return }

        let endpoint = config.url.appending(path: "/rest/v1/potty_events")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "on_conflict", value: "id")
        ]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")

        let payload = [RemoteEventRow(from: event)]
        request.httpBody = try encoder.encode(payload)

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
    }

    private func fetchRemoteEvents(householdIDs: [UUID], authSession: AuthSession) async throws -> [PottyEventRecord] {
        guard let config else { return [] }

        let idList = householdIDs.map { $0.uuidString }.joined(separator: ",")

        var components = URLComponents(url: config.url.appending(path: "/rest/v1/potty_events"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "household_id", value: "in.(\(idList))"),
            URLQueryItem(name: "order", value: "updated_at.desc"),
            URLQueryItem(name: "limit", value: "500")
        ]

        var request = URLRequest(url: components?.url ?? config.url)
        request.httpMethod = "GET"
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let rows = try decoder.decode([RemoteEventRow].self, from: data)
        return rows.compactMap(\.asDomain)
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw SyncError.invalidResponse
        }

        guard (200..<300).contains(http.statusCode) else {
            if let payload = try? JSONDecoder().decode(SyncErrorResponse.self, from: data) {
                throw SyncError.server(payload.message ?? payload.error ?? "Sync request failed")
            }
            throw SyncError.server("Sync request failed with status \(http.statusCode)")
        }
    }
}

enum SyncError: LocalizedError {
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Unexpected sync response."
        case let .server(message):
            return message
        }
    }
}

private struct SyncErrorResponse: Decodable {
    let message: String?
    let error: String?
}

private struct CreateInviteRequest: Encodable {
    let household_id: UUID
    let email: String
    let role: String
}

private struct CreateInviteResponse: Decodable {
    let message: String?
}

private struct RemoteEventRow: Codable {
    let id: UUID
    let pet_id: UUID
    let household_id: UUID
    let created_by_user_id: UUID
    let event_type: String
    let occurred_at: Date
    let source: String
    let note: String?
    let is_deleted: Bool
    let created_at: Date
    let updated_at: Date

    init(from event: PottyEventRecord) {
        id = event.id
        pet_id = event.petID
        household_id = event.householdID
        created_by_user_id = event.createdByUserID
        event_type = event.eventType.rawValue
        occurred_at = event.occurredAt
        source = event.source.rawValue
        note = event.note
        is_deleted = event.isDeleted
        created_at = event.createdAt
        updated_at = event.updatedAt
    }

    var asDomain: PottyEventRecord? {
        guard let eventType = PottyEventType(rawValue: event_type),
              let eventSource = PottyEventSource(rawValue: source)
        else {
            return nil
        }

        return PottyEventRecord(
            id: id,
            petID: pet_id,
            householdID: household_id,
            createdByUserID: created_by_user_id,
            eventType: eventType,
            occurredAt: occurred_at,
            source: eventSource,
            note: note ?? "",
            isDeleted: is_deleted,
            createdAt: created_at,
            updatedAt: updated_at,
            syncState: .synced,
            syncAttempts: 0,
            lastSyncError: nil
        )
    }
}

private extension ISO8601DateFormatter {
    static let withFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let noFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
