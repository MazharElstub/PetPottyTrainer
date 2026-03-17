import Foundation
import Supabase

actor SupabaseSyncEngine {
    private enum StorageConstants {
        static let petImagesBucket = "pet-images"
    }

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
            if let date = DateFormatter.supabaseDate.date(from: value) {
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
            try await performSyncPendingEvents(authSession: authSession, store: store)
        } catch {
            // Keep local operations available even when network sync fails.
        }
    }

    func syncPendingEventsStrict(authSession: AuthSession, store: PetLocalStore) async throws {
        guard config != nil else {
            try await store.setLastSyncDate(.now)
            return
        }

        try await performSyncPendingEvents(authSession: authSession, store: store)
    }

    func createInvite(
        householdID: UUID,
        email: String,
        role: HouseholdRole,
        authSession: AuthSession
    ) async throws -> InviteCreationResult {
        guard let config else {
            return InviteCreationResult(
                invitation: nil,
                shareURL: nil,
                message: "Invite flow is enabled when Supabase configuration is provided."
            )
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
        return InviteCreationResult(
            invitation: result.invitation,
            shareURL: result.share_url.flatMap(URL.init(string:)),
            message: result.message ?? "Invite created."
        )
    }

    func acceptInvite(token: String, authSession: AuthSession) async throws -> AcceptInviteResult {
        guard let config else {
            return AcceptInviteResult(message: "Invite acceptance is enabled when Supabase configuration is provided.", householdID: nil)
        }

        let endpoint = config.url.appending(path: "/functions/v1/edge_accept_invite")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = try encoder.encode(AcceptInviteRequest(token: token))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
        return try decoder.decode(AcceptInviteResult.self, from: data)
    }

    func revokeInvite(invitationID: UUID, authSession: AuthSession) async throws {
        guard let config else { return }
        var components = URLComponents(url: config.url.appending(path: "/rest/v1/invitations"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(invitationID.uuidString)")
        ]
        var request = URLRequest(url: components?.url ?? config.url)
        request.httpMethod = "DELETE"
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
    }

    func accountDeletionImpact(authSession: AuthSession) async throws -> AccountDeletionImpact {
        try await requestAccountDeletion(dryRun: true, authSession: authSession)
    }

    func deleteAccount(authSession: AuthSession) async throws -> AccountDeletionImpact {
        try await requestAccountDeletion(dryRun: false, authSession: authSession)
    }

    func updateProfileDisplayNameRemote(_ displayName: String, authSession: AuthSession) async throws {
        guard let config else { return }

        let endpoint = config.url.appending(path: "/rest/v1/profiles")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(authSession.userID.uuidString)")
        ]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try encoder.encode(UpdateProfileRequest(display_name: displayName))

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
    }

    func uploadPetProfileImage(_ data: Data, petID: UUID, authSession: AuthSession) async throws -> String {
        guard config != nil else {
            throw SyncError.server("Pet photos require Supabase configuration.")
        }

        let path = "pets/\(petID.uuidString)/\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
        try await makeSupabaseClient(authSession: authSession)
            .storage
            .from(StorageConstants.petImagesBucket)
            .upload(
                path,
                data: data,
                options: FileOptions(contentType: "image/jpeg", upsert: false)
            )
        return path
    }

    func downloadPetProfileImage(path: String, authSession: AuthSession) async throws -> Data {
        guard config != nil else {
            throw SyncError.server("Pet photos require Supabase configuration.")
        }

        return try await makeSupabaseClient(authSession: authSession)
            .storage
            .from(StorageConstants.petImagesBucket)
            .download(path: path)
    }

    func deletePetProfileImage(path: String, authSession: AuthSession) async throws {
        guard config != nil else { return }

        _ = try await makeSupabaseClient(authSession: authSession)
            .storage
            .from(StorageConstants.petImagesBucket)
            .remove(paths: [path])
    }

    func createHouseholdWithPetRemote(
        householdName: String,
        petName: String,
        birthDate: Date,
        sex: PetSex,
        species: PetSpecies,
        breed: String,
        weightKg: Double?,
        authSession: AuthSession
    ) async throws -> RemoteHouseholdPetIDs? {
        guard let config else { return nil }

        let endpoint = config.url.appending(path: "/rest/v1/rpc/rpc_create_household_with_pet")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let payload = CreateHouseholdWithPetRequest(
            household_name: householdName,
            pet_name: petName,
            birth_date: DateFormatter.supabaseDate.string(from: birthDate),
            sex: sex.rawValue,
            species: species.rawValue,
            breed: breed,
            weight_kg: weightKg
        )
        request.httpBody = try encoder.encode(CreateHouseholdWithPetRPCRequest(input: payload))

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let result = try decoder.decode(CreateHouseholdWithPetResponse.self, from: data)
        guard let householdID = UUID(uuidString: result.household_id),
              let petID = UUID(uuidString: result.pet_id)
        else {
            throw SyncError.server("Invalid onboarding response from server.")
        }

        return RemoteHouseholdPetIDs(householdID: householdID, petID: petID)
    }

    func createPetRemote(
        householdID: UUID,
        name: String,
        birthDate: Date,
        sex: PetSex,
        species: PetSpecies,
        breed: String,
        weightKg: Double?,
        authSession: AuthSession
    ) async throws -> UUID? {
        guard let config else { return nil }

        let endpoint = config.url.appending(path: "/rest/v1/pets")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")

        let payload = [CreatePetRequest(
            household_id: householdID,
            name: name,
            profile_image_path: nil,
            birth_date: DateFormatter.supabaseDate.string(from: birthDate),
            sex: sex.rawValue,
            species: species.rawValue,
            breed: breed,
            weight_kg: weightKg,
            training_start_date: DateFormatter.supabaseDate.string(from: .now),
            is_active: true
        )]
        request.httpBody = try encoder.encode(payload)

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let rows = try decoder.decode([CreatePetResponse].self, from: data)
        guard let first = rows.first, let petID = UUID(uuidString: first.id) else {
            throw SyncError.server("Unable to parse created pet from server.")
        }
        return petID
    }

    func upsertPetRemote(_ pet: PetProfile, authSession: AuthSession) async throws {
        guard let config else { return }

        let endpoint = config.url.appending(path: "/rest/v1/pets")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "on_conflict", value: "id")]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")

        request.httpBody = try encoder.encode([RemotePetRow(from: pet)])

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
    }

    func updatePetRemote(_ pet: PetProfile, authSession: AuthSession) async throws {
        guard let config else { return }

        let endpoint = config.url.appending(path: "/rest/v1/pets")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(pet.id.uuidString)")
        ]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try encoder.encode(RemotePetUpdateRequest(from: pet))

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
    }

    func deletePetRemote(_ petID: UUID, authSession: AuthSession) async throws {
        guard let config else { return }

        let endpoint = config.url.appending(path: "/rest/v1/pets")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(petID.uuidString)")
        ]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "DELETE"
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let deletedRows = try decoder.decode([CreatePetResponse].self, from: data)
        guard deletedRows.contains(where: { UUID(uuidString: $0.id) == petID }) else {
            throw SyncError.server("The pet could not be deleted on the server. This is usually caused by a missing Supabase delete policy for pets.")
        }
    }

    func upsertReminderConfigRemote(_ configValue: ReminderConfig, authSession: AuthSession) async throws {
        guard let config else { return }

        let endpoint = config.url.appending(path: "/rest/v1/reminder_configs")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "on_conflict", value: "pet_id")]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")

        let payload = [UpsertReminderRequest(from: configValue)]
        request.httpBody = try encoder.encode(payload)

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
    }

    func upsertCareStatusConfigRemote(_ configValue: CareStatusConfig, authSession: AuthSession) async throws {
        guard let config else { return }

        let endpoint = config.url.appending(path: "/rest/v1/care_status_configs")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "on_conflict", value: "pet_id,metric_key")]

        var request = URLRequest(url: components?.url ?? endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")

        request.httpBody = try encoder.encode([UpsertCareStatusRequest(from: configValue)])

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
    }

    private func upsertEvent(_ event: CareEventRecord, authSession: AuthSession) async throws {
        guard let config else { return }

        let endpoint = config.url.appending(path: "/rest/v1/care_events")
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

    private func fetchRemoteEvents(
        householdIDs: [UUID],
        updatedAfter: Date?,
        authSession: AuthSession
    ) async throws -> [CareEventRecord] {
        guard let config else { return [] }

        let idList = householdIDs.map { $0.uuidString }.joined(separator: ",")

        var components = URLComponents(url: config.url.appending(path: "/rest/v1/care_events"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "household_id", value: "in.(\(idList))"),
            URLQueryItem(name: "order", value: "updated_at.desc"),
            URLQueryItem(name: "limit", value: "1000")
        ]
        if let updatedAfter {
            components?.queryItems?.append(URLQueryItem(name: "updated_at", value: "gt.\(ISO8601DateFormatter.withFractional.string(from: updatedAfter))"))
        }

        var request = URLRequest(url: components?.url ?? config.url)
        request.httpMethod = "GET"
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let rows = try decoder.decode([RemoteEventRow].self, from: data)
        return rows.compactMap(\.asDomain)
    }

    private func upsertCoveragePeriod(_ period: CareCoveragePeriod, authSession: AuthSession) async throws {
        guard let config else { return }

        let endpoint = config.url.appending(path: "/rest/v1/care_coverage_periods")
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

        request.httpBody = try encoder.encode([RemoteCoverageRow(from: period)])

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
    }

    private func fetchRemoteCoveragePeriods(
        householdIDs: [UUID],
        updatedAfter: Date?,
        authSession: AuthSession
    ) async throws -> [CareCoveragePeriod] {
        guard let config else { return [] }

        let idList = householdIDs.map { $0.uuidString }.joined(separator: ",")

        var components = URLComponents(url: config.url.appending(path: "/rest/v1/care_coverage_periods"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "household_id", value: "in.(\(idList))"),
            URLQueryItem(name: "order", value: "updated_at.desc"),
        ]
        if let updatedAfter {
            components?.queryItems?.append(URLQueryItem(name: "updated_at", value: "gt.\(ISO8601DateFormatter.withFractional.string(from: updatedAfter))"))
        }

        guard let url = components?.url else {
            throw SyncError.server("Invalid coverage fetch URL.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)

        let rows = try decoder.decode([RemoteCoverageRow].self, from: data)
        return rows.compactMap(\.asDomain)
    }

    private func requestAccountDeletion(dryRun: Bool, authSession: AuthSession) async throws -> AccountDeletionImpact {
        guard let config else {
            return AccountDeletionImpact(
                message: dryRun
                    ? "Supabase is not configured. This is a local-only preview."
                    : "Supabase is not configured. Local account data will be cleared.",
                householdsToDelete: [],
                householdsToLeave: [],
                affectedMemberCount: 0,
                totalPetsDeleted: 0,
                totalEventsDeleted: 0
            )
        }

        let endpoint = config.url.appending(path: "/functions/v1/edge_delete_account")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = try encoder.encode(AccountDeletionRequest(dry_run: dryRun))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
        return try decoder.decode(AccountDeletionImpact.self, from: data)
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw SyncError.invalidResponse
        }

        guard (200..<300).contains(http.statusCode) else {
            let message = syncErrorMessage(from: data, fallbackStatusCode: http.statusCode)
            if http.statusCode == 401 {
                throw SyncError.unauthorized(message)
            }
            throw SyncError.server(message)
        }
    }

    private func syncErrorMessage(from data: Data, fallbackStatusCode: Int) -> String {
        if let payload = try? JSONDecoder().decode(SyncErrorResponse.self, from: data) {
            var parts: [String] = []
            if let code = payload.code, !code.isEmpty {
                parts.append("[\(code)]")
            }
            for candidate in [payload.message, payload.msg, payload.error, payload.details, payload.hint, payload.error_description] {
                if let candidate, !candidate.isEmpty {
                    parts.append(candidate)
                }
            }
            let composed = parts.joined(separator: " | ")
            if !composed.isEmpty {
                return composed
            }
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            var parts: [String] = []
            if let code = json["code"] {
                let codeString = String(describing: code).trimmingCharacters(in: .whitespacesAndNewlines)
                if !codeString.isEmpty {
                    parts.append("[\(codeString)]")
                }
            }
            for key in ["message", "msg", "error", "details", "hint", "error_description"] {
                if let value = json[key] {
                    let valueString = String(describing: value).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !valueString.isEmpty {
                        parts.append(valueString)
                    }
                }
            }
            let composed = parts.joined(separator: " | ")
            if !composed.isEmpty {
                return composed
            }
        }

        if let raw = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            return raw
        }

        return "Sync request failed with status \(fallbackStatusCode)"
    }

    private func pushPendingLocalChanges(authSession: AuthSession, store: PetLocalStore) async throws {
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

        let pendingCoverage = try await store.pendingCoveragePeriods()
        for period in pendingCoverage {
            try await store.markCoverageSyncState(periodID: period.id, syncState: .syncing)

            do {
                try await upsertCoveragePeriod(period, authSession: authSession)
                try await store.markCoverageSyncState(periodID: period.id, syncState: .synced, syncAttempts: period.syncAttempts + 1)
            } catch {
                let attempts = period.syncAttempts + 1
                try? await store.markCoverageSyncState(
                    periodID: period.id,
                    syncState: .failed,
                    syncAttempts: attempts,
                    lastSyncError: error.localizedDescription
                )
            }
        }
    }

    private func fetchRemoteHouseholdSnapshot(authSession: AuthSession, store: PetLocalStore) async throws -> RemoteHouseholdSnapshot {
        let members = try await fetchRemoteMemberships(authSession: authSession)
        let activeMembers = members.filter { $0.status == .active }
        let householdIDs = Array(Set(activeMembers.map(\.householdID)))

        guard !householdIDs.isEmpty else {
            let currentUser = try await store.snapshot().user.map { [$0] } ?? []
            return RemoteHouseholdSnapshot(
                users: currentUser,
                households: [],
                householdMembers: [],
                pets: [],
                reminderConfigs: [],
                careStatusConfigs: [],
                invitations: []
            )
        }

        let households = try await fetchRemoteHouseholds(householdIDs: householdIDs, authSession: authSession)
        let pets = try await fetchRemotePets(householdIDs: householdIDs, authSession: authSession)
        let petIDs = pets.map(\.id)
        let reminderConfigs = try await fetchRemoteReminderConfigs(petIDs: petIDs, authSession: authSession)
        let careStatusConfigs = try await fetchRemoteCareStatusConfigs(petIDs: petIDs, authSession: authSession)
        let invitations = try await fetchRemoteInvitations(householdIDs: householdIDs, authSession: authSession)
        let userIDs = Array(Set(activeMembers.map(\.userID)))
        var users = try await fetchRemoteProfiles(userIDs: userIDs, authSession: authSession)
        if !users.contains(where: { $0.id == authSession.userID }) {
            users.append(
                UserProfile(
                    id: authSession.userID,
                    email: authSession.email,
                    displayName: authSession.displayName,
                    createdAt: .now
                )
            )
        }

        return RemoteHouseholdSnapshot(
            users: users,
            households: households,
            householdMembers: activeMembers,
            pets: pets,
            reminderConfigs: reminderConfigs,
            careStatusConfigs: careStatusConfigs,
            invitations: invitations
        )
    }

    private func performSyncPendingEvents(authSession: AuthSession, store: PetLocalStore) async throws {
        try await pushPendingLocalChanges(authSession: authSession, store: store)

        let householdSnapshot = try await fetchRemoteHouseholdSnapshot(authSession: authSession, store: store)
        try await store.replaceRemoteHouseholdData(
            users: householdSnapshot.users,
            households: householdSnapshot.households,
            householdMembers: householdSnapshot.householdMembers,
            pets: householdSnapshot.pets,
            reminderConfigs: householdSnapshot.reminderConfigs,
            careStatusConfigs: householdSnapshot.careStatusConfigs,
            invitations: householdSnapshot.invitations
        )

        let anchors = try await store.syncAnchors()
        if !householdSnapshot.households.isEmpty {
            let remoteEvents = try await fetchRemoteEvents(
                householdIDs: householdSnapshot.households.map(\.id),
                updatedAfter: anchors.careEventsUpdatedAt,
                authSession: authSession
            )
            try await store.mergeRemoteEvents(remoteEvents)

            let remoteCoverage = try await fetchRemoteCoveragePeriods(
                householdIDs: householdSnapshot.households.map(\.id),
                updatedAfter: anchors.careCoverageUpdatedAt,
                authSession: authSession
            )
            try await store.mergeRemoteCoveragePeriods(remoteCoverage)
        }

        try await store.setLastSyncDate(.now)
    }

    private func fetchRemoteMemberships(authSession: AuthSession) async throws -> [HouseholdMember] {
        guard let config else { return [] }
        var components = URLComponents(url: config.url.appending(path: "/rest/v1/household_members"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "status", value: "eq.active"),
            URLQueryItem(name: "order", value: "created_at.asc")
        ]
        return try await fetch([HouseholdMember].self, from: components?.url ?? config.url, authSession: authSession)
    }

    private func fetchRemoteHouseholds(householdIDs: [UUID], authSession: AuthSession) async throws -> [Household] {
        guard !householdIDs.isEmpty else { return [] }
        let endpoint = try filteredURL(path: "/rest/v1/households", ids: householdIDs, idColumn: "id", order: "updated_at.desc")
        return try await fetch([Household].self, from: endpoint, authSession: authSession)
    }

    private func fetchRemotePets(householdIDs: [UUID], authSession: AuthSession) async throws -> [PetProfile] {
        guard let config, !householdIDs.isEmpty else { return [] }
        var components = URLComponents(url: config.url.appending(path: "/rest/v1/pets"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "household_id", value: "in.(\(householdIDs.map(\.uuidString).joined(separator: ",")))"),
            URLQueryItem(name: "order", value: "updated_at.desc")
        ]
        return try await fetch([PetProfile].self, from: components?.url ?? config.url, authSession: authSession)
    }

    private func fetchRemoteReminderConfigs(petIDs: [UUID], authSession: AuthSession) async throws -> [ReminderConfig] {
        guard !petIDs.isEmpty else { return [] }
        let endpoint = try filteredURL(path: "/rest/v1/reminder_configs", ids: petIDs, idColumn: "pet_id", order: "updated_at.desc")
        return try await fetch([ReminderConfig].self, from: endpoint, authSession: authSession)
    }

    private func fetchRemoteCareStatusConfigs(petIDs: [UUID], authSession: AuthSession) async throws -> [CareStatusConfig] {
        guard let config, !petIDs.isEmpty else { return [] }
        var components = URLComponents(url: config.url.appending(path: "/rest/v1/care_status_configs"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "pet_id", value: "in.(\(petIDs.map(\.uuidString).joined(separator: ",")))"),
            URLQueryItem(name: "order", value: "updated_at.desc")
        ]
        return try await fetch([CareStatusConfig].self, from: components?.url ?? config.url, authSession: authSession)
    }

    private func fetchRemoteInvitations(householdIDs: [UUID], authSession: AuthSession) async throws -> [Invitation] {
        guard let config, !householdIDs.isEmpty else { return [] }
        var components = URLComponents(url: config.url.appending(path: "/rest/v1/invitations"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "household_id", value: "in.(\(householdIDs.map(\.uuidString).joined(separator: ",")))"),
            URLQueryItem(name: "order", value: "updated_at.desc")
        ]
        return try await fetch([Invitation].self, from: components?.url ?? config.url, authSession: authSession)
    }

    private func fetchRemoteProfiles(userIDs: [UUID], authSession: AuthSession) async throws -> [UserProfile] {
        guard let config, !userIDs.isEmpty else { return [] }
        var components = URLComponents(url: config.url.appending(path: "/rest/v1/profiles"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "id,email,display_name,created_at"),
            URLQueryItem(name: "id", value: "in.(\(userIDs.map(\.uuidString).joined(separator: ",")))"),
            URLQueryItem(name: "order", value: "display_name.asc")
        ]
        return try await fetch([UserProfile].self, from: components?.url ?? config.url, authSession: authSession)
    }

    private func filteredURL(path: String, ids: [UUID], idColumn: String, order: String) throws -> URL {
        guard let config else {
            throw SyncError.server("Supabase is not configured.")
        }
        var components = URLComponents(url: config.url.appending(path: path), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: idColumn, value: "in.(\(ids.map(\.uuidString).joined(separator: ",")))"),
            URLQueryItem(name: "order", value: order)
        ]
        guard let url = components?.url else {
            throw SyncError.server("Invalid filtered fetch URL.")
        }
        return url
    }

    private func fetch<T: Decodable>(_ type: T.Type, from url: URL, authSession: AuthSession) async throws -> T {
        guard let config else {
            throw SyncError.server("Supabase is not configured.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(authSession.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
        return try decoder.decode(type, from: data)
    }

    private func makeSupabaseClient(authSession: AuthSession) -> SupabaseClient {
        let config = self.config!
        return SupabaseClient(
            supabaseURL: config.url,
            supabaseKey: config.anonKey,
            options: SupabaseClientOptions(
                auth: .init(accessToken: { authSession.accessToken })
            )
        )
    }
}

enum SyncError: LocalizedError {
    case invalidResponse
    case unauthorized(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Unexpected sync response."
        case let .unauthorized(message):
            return message
        case let .server(message):
            return message
        }
    }

    var isUnauthorized: Bool {
        if case .unauthorized = self {
            return true
        }
        return false
    }
}

private struct SyncErrorResponse: Decodable {
    let message: String?
    let msg: String?
    let error: String?
    let details: String?
    let hint: String?
    let code: String?
    let error_description: String?
}

private struct CreateInviteRequest: Encodable {
    let household_id: UUID
    let email: String
    let role: String
}

private struct CreateInviteResponse: Decodable {
    let message: String?
    let invitation: Invitation?
    let share_url: String?
}

struct InviteCreationResult: Sendable {
    let invitation: Invitation?
    let shareURL: URL?
    let message: String
}

private struct AcceptInviteRequest: Encodable {
    let token: String
}

struct AcceptInviteResult: Decodable, Sendable {
    let message: String
    let householdID: UUID?

    enum CodingKeys: String, CodingKey {
        case message
        case householdID = "household_id"
    }
}

private struct AccountDeletionRequest: Encodable {
    let dry_run: Bool
}

private struct UpdateProfileRequest: Encodable {
    let display_name: String
}

struct AccountDeletionImpact: Decodable, Hashable, Sendable {
    let message: String
    let householdsToDelete: [AccountDeletionHousehold]
    let householdsToLeave: [AccountDeletionHousehold]
    let affectedMemberCount: Int
    let totalPetsDeleted: Int
    let totalEventsDeleted: Int

    enum CodingKeys: String, CodingKey {
        case message
        case householdsToDelete = "households_to_delete"
        case householdsToLeave = "households_to_leave"
        case affectedMemberCount = "affected_member_count"
        case totalPetsDeleted = "total_pets_deleted"
        case totalEventsDeleted = "total_events_deleted"
    }
}

struct AccountDeletionHousehold: Decodable, Hashable, Sendable, Identifiable {
    let id: UUID
    let name: String
    let otherMemberCount: Int

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case otherMemberCount = "other_member_count"
    }
}

struct RemoteHouseholdPetIDs: Sendable {
    let householdID: UUID
    let petID: UUID
}

private struct CreateHouseholdWithPetRequest: Encodable {
    let household_name: String
    let pet_name: String
    let birth_date: String
    let sex: String
    let species: String
    let breed: String
    let weight_kg: Double?
}

private struct CreateHouseholdWithPetRPCRequest: Encodable {
    let input: CreateHouseholdWithPetRequest
}

private struct CreateHouseholdWithPetResponse: Decodable {
    let household_id: String
    let pet_id: String
}

private struct CreatePetRequest: Encodable {
    let household_id: UUID
    let name: String
    let profile_image_path: String?
    let birth_date: String
    let sex: String
    let species: String
    let breed: String
    let weight_kg: Double?
    let training_start_date: String
    let is_active: Bool
}

private struct CreatePetResponse: Decodable {
    let id: String
}

private struct RemotePetRow: Codable {
    let id: UUID
    let household_id: UUID
    let name: String
    let profile_image_path: String?
    let birth_date: String
    let sex: String
    let species: String
    let breed: String
    let weight_kg: Double?
    let training_start_date: String
    let is_active: Bool
    let created_at: Date
    let updated_at: Date

    init(from pet: PetProfile) {
        id = pet.id
        household_id = pet.householdID
        name = pet.name
        profile_image_path = pet.profileImagePath
        birth_date = DateFormatter.supabaseDate.string(from: pet.birthDate)
        sex = pet.sex.rawValue
        species = pet.species.rawValue
        breed = pet.breed
        weight_kg = pet.weightKg
        training_start_date = DateFormatter.supabaseDate.string(from: pet.trainingStartDate)
        is_active = pet.isActive
        created_at = pet.createdAt
        updated_at = pet.updatedAt
    }
}

private struct RemotePetUpdateRequest: Encodable {
    let household_id: UUID
    let name: String
    let profile_image_path: String?
    let birth_date: String
    let sex: String
    let species: String
    let breed: String
    let weight_kg: Double?
    let training_start_date: String
    let is_active: Bool
    let updated_at: Date

    init(from pet: PetProfile) {
        household_id = pet.householdID
        name = pet.name
        profile_image_path = pet.profileImagePath
        birth_date = DateFormatter.supabaseDate.string(from: pet.birthDate)
        sex = pet.sex.rawValue
        species = pet.species.rawValue
        breed = pet.breed
        weight_kg = pet.weightKg
        training_start_date = DateFormatter.supabaseDate.string(from: pet.trainingStartDate)
        is_active = pet.isActive
        updated_at = pet.updatedAt
    }
}

private struct UpsertReminderRequest: Encodable {
    let pet_id: UUID
    let mode: ReminderMode
    let manual_interval_minutes: Int?
    let quiet_hours_start: Int
    let quiet_hours_end: Int
    let enabled: Bool
    let updated_at: Date

    init(from config: ReminderConfig) {
        pet_id = config.petID
        mode = config.mode
        manual_interval_minutes = config.manualIntervalMinutes
        quiet_hours_start = config.quietHoursStartMinutes
        quiet_hours_end = config.quietHoursEndMinutes
        enabled = config.enabled
        updated_at = config.updatedAt
    }
}

private struct UpsertCareStatusRequest: Encodable {
    let pet_id: UUID
    let metric_key: String
    let warning_minutes: Int
    let critical_minutes: Int
    let notifications_enabled: Bool
    let updated_at: Date

    init(from config: CareStatusConfig) {
        pet_id = config.petID
        metric_key = config.metricKey.rawValue
        warning_minutes = config.warningMinutes
        critical_minutes = config.criticalMinutes
        notifications_enabled = config.notificationsEnabled
        updated_at = config.updatedAt
    }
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

    init(from event: CareEventRecord) {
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

    var asDomain: CareEventRecord? {
        guard let eventType = CareEventType(rawValue: event_type),
              let eventSource = CareEventSource(rawValue: source)
        else {
            return nil
        }

        return CareEventRecord(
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

private struct RemoteCoverageRow: Codable {
    let id: UUID
    let pet_id: UUID
    let household_id: UUID
    let created_by_user_id: UUID
    let category: String
    let started_at: Date
    let ended_at: Date?
    let note: String?
    let is_deleted: Bool
    let created_at: Date
    let updated_at: Date

    init(from period: CareCoveragePeriod) {
        id = period.id
        pet_id = period.petID
        household_id = period.householdID
        created_by_user_id = period.createdByUserID
        category = period.category.rawValue
        started_at = period.startedAt
        ended_at = period.endedAt
        note = period.note
        is_deleted = period.isDeleted
        created_at = period.createdAt
        updated_at = period.updatedAt
    }

    var asDomain: CareCoveragePeriod? {
        let decodedCategory = CareCoverageCategory(rawValue: category) ?? .other
        return CareCoveragePeriod(
            id: id,
            petID: pet_id,
            householdID: household_id,
            createdByUserID: created_by_user_id,
            category: decodedCategory,
            startedAt: started_at,
            endedAt: ended_at,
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

private struct RemoteHouseholdSnapshot {
    let users: [UserProfile]
    let households: [Household]
    let householdMembers: [HouseholdMember]
    let pets: [PetProfile]
    let reminderConfigs: [ReminderConfig]
    let careStatusConfigs: [CareStatusConfig]
    let invitations: [Invitation]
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

private extension DateFormatter {
    static let supabaseDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
