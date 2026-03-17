import Foundation
import Supabase

final class HouseholdRealtimeService {
    private var client: SupabaseClient?
    private var channel: RealtimeChannelV2?
    private var listenTasks: [Task<Void, Never>] = []
    private var subscriptionSignature: SubscriptionSignature?

    func start(
        config: SupabaseConfig,
        accessToken: String,
        householdIDs: [UUID],
        petIDs: [UUID],
        onRemoteChange: @escaping @Sendable (String) -> Void
    ) async {
        let normalizedHouseholdIDs = Array(Set(householdIDs)).sorted { $0.uuidString < $1.uuidString }
        let normalizedPetIDs = Array(Set(petIDs)).sorted { $0.uuidString < $1.uuidString }
        let signature = SubscriptionSignature(
            accessToken: accessToken,
            householdIDs: normalizedHouseholdIDs,
            petIDs: normalizedPetIDs
        )

        guard signature != subscriptionSignature || channel == nil else {
            return
        }

        await stop()

        guard !normalizedHouseholdIDs.isEmpty else {
            subscriptionSignature = signature
            return
        }

        let client = SupabaseClient(
            supabaseURL: config.url,
            supabaseKey: config.anonKey,
            options: SupabaseClientOptions(
                auth: .init(accessToken: { accessToken })
            )
        )
        let channel = client.channel("household-sync-\(UUID().uuidString)")

        let householdFilter = "household_id=in.(\(normalizedHouseholdIDs.map(\.uuidString).joined(separator: ",")))"
        let petFilter = normalizedPetIDs.isEmpty
            ? nil
            : "pet_id=in.(\(normalizedPetIDs.map(\.uuidString).joined(separator: ",")))"

        let streams: [(String, AsyncStream<AnyAction>)] = [
            ("households", channel.postgresChange(AnyAction.self, table: "households", filter: "id=in.(\(normalizedHouseholdIDs.map(\.uuidString).joined(separator: ",")))")),
            ("household_members", channel.postgresChange(AnyAction.self, table: "household_members", filter: householdFilter)),
            ("pets", channel.postgresChange(AnyAction.self, table: "pets", filter: householdFilter)),
            ("care_events", channel.postgresChange(AnyAction.self, table: "care_events", filter: householdFilter)),
            ("care_coverage_periods", channel.postgresChange(AnyAction.self, table: "care_coverage_periods", filter: householdFilter)),
            ("invitations", channel.postgresChange(AnyAction.self, table: "invitations", filter: householdFilter)),
        ]

        if let petFilter {
            listenTasks.append(Task {
                for await _ in channel.postgresChange(AnyAction.self, table: "reminder_configs", filter: petFilter) {
                    onRemoteChange("reminder_configs")
                }
            })
            listenTasks.append(Task {
                for await _ in channel.postgresChange(AnyAction.self, table: "care_status_configs", filter: petFilter) {
                    onRemoteChange("care_status_configs")
                }
            })
        }

        for (tableName, stream) in streams {
            listenTasks.append(Task {
                for await _ in stream {
                    onRemoteChange(tableName)
                }
            })
        }

        await channel.subscribe()

        self.client = client
        self.channel = channel
        self.subscriptionSignature = signature
    }

    func stop() async {
        listenTasks.forEach { $0.cancel() }
        listenTasks.removeAll()

        if let channel {
            await channel.unsubscribe()
        }
        if let client, let channel {
            await client.removeChannel(channel)
        }

        self.channel = nil
        self.client = nil
        self.subscriptionSignature = nil
    }
}

private struct SubscriptionSignature: Equatable {
    let accessToken: String
    let householdIDs: [UUID]
    let petIDs: [UUID]
}
