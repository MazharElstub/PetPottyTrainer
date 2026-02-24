import AppIntents
import SwiftUI
import WidgetKit

struct PottyWidgetEntry: TimelineEntry {
    let date: Date
    let petID: UUID?
    let petName: String
    let minutesSinceLastPee: String
    let lastEventText: String
}

struct PottyWidgetProvider: AppIntentTimelineProvider {
    typealias Intent = PetWidgetSelectionIntent
    typealias Entry = PottyWidgetEntry

    func placeholder(in context: Context) -> PottyWidgetEntry {
        PottyWidgetEntry(
            date: .now,
            petID: nil,
            petName: "Puppy",
            minutesSinceLastPee: "32",
            lastEventText: "Last pee 32m ago"
        )
    }

    func snapshot(for configuration: PetWidgetSelectionIntent, in context: Context) async -> PottyWidgetEntry {
        await makeEntry(configuration: configuration)
    }

    func timeline(for configuration: PetWidgetSelectionIntent, in context: Context) async -> Timeline<PottyWidgetEntry> {
        let entry = await makeEntry(configuration: configuration)
        let refresh = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now.addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(refresh))
    }

    private func makeEntry(configuration: PetWidgetSelectionIntent) async -> PottyWidgetEntry {
        do {
            let store = PetLocalStore.shared
            let snapshot = try await store.snapshot()

            let pet: PetProfile?
            if let configuredID = configuration.pet?.id, let uuid = UUID(uuidString: configuredID) {
                pet = snapshot.pets.first(where: { $0.id == uuid && $0.isActive })
            } else if let selectedID = snapshot.selectedPetID {
                pet = snapshot.pets.first(where: { $0.id == selectedID && $0.isActive })
            } else {
                pet = snapshot.pets.first(where: \.isActive)
            }

            guard let pet else {
                return PottyWidgetEntry(
                    date: .now,
                    petID: nil,
                    petName: "No Pet",
                    minutesSinceLastPee: "--",
                    lastEventText: "Open app to add a pet"
                )
            }

            let events = try await store.events(for: pet.id)
            let lastPee = events.first(where: { $0.eventType == .pee })?.occurredAt
            let lastEvent = events.first?.occurredAt

            return PottyWidgetEntry(
                date: .now,
                petID: pet.id,
                petName: pet.name,
                minutesSinceLastPee: WidgetSupport.minutesText(since: lastPee, now: .now),
                lastEventText: "Last event \(WidgetSupport.relativeTimeText(from: lastEvent, now: .now))"
            )
        } catch {
            return PottyWidgetEntry(
                date: .now,
                petID: nil,
                petName: "Widget",
                minutesSinceLastPee: "--",
                lastEventText: "Unable to load"
            )
        }
    }
}

struct PetPottyWidgetEntryView: View {
    let entry: PottyWidgetProvider.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(entry.petName)
                .font(.headline)
                .lineLimit(1)

            Text(entry.minutesSinceLastPee)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(.blue)
            Text("since last pee")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(entry.lastEventText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            HStack(spacing: 8) {
                if let petID = entry.petID?.uuidString {
                    Button(intent: LogPottyIntent(type: .pee, petID: petID)) {
                        Label("Pee", systemImage: "drop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)

                    Button(intent: LogPottyIntent(type: .poo, petID: petID)) {
                        Label("Poo", systemImage: "leaf.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Text("Open app to finish setup")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct PetPottyWidget: Widget {
    let kind = "PetPottyWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: PetWidgetSelectionIntent.self, provider: PottyWidgetProvider()) { entry in
            PetPottyWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Potty Quick Log")
        .description("Log pee or poo in one tap and see minutes since last pee.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
