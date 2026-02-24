import SwiftUI

struct TimelineView: View {
    @EnvironmentObject private var appState: AppState

    @State private var filter: EventFilter = .all
    @State private var editingEvent: PottyEventRecord?

    enum EventFilter: String, CaseIterable {
        case all = "All"
        case pee = "Pee"
        case poo = "Poo"
        case accident = "Accident"

        func includes(_ event: PottyEventRecord) -> Bool {
            switch self {
            case .all:
                return true
            case .pee:
                return event.eventType == .pee
            case .poo:
                return event.eventType == .poo
            case .accident:
                return event.eventType == .accident
            }
        }
    }

    var body: some View {
        List {
            Picker("Filter", selection: $filter) {
                ForEach(EventFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)

            ForEach(filteredEvents, id: \.id) { event in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        EventTypeBadge(type: event.eventType.displayName)
                        if event.syncState == .pending || event.syncState == .failed {
                            Text(event.syncState.rawValue.capitalized)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(event.occurredAt, style: .time)
                            .font(.headline)
                    }

                    Text(event.occurredAt, style: .date)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if !event.note.isEmpty {
                        Text(event.note)
                            .font(.subheadline)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    editingEvent = event
                }
                .swipeActions {
                    Button(role: .destructive) {
                        Task {
                            await appState.deleteEvent(event)
                        }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle("Timeline")
        .sheet(item: $editingEvent) { event in
            EditEventSheet(event: event) { type, occurredAt, note in
                Task {
                    await appState.updateEvent(event, newType: type, occurredAt: occurredAt, note: note)
                }
            }
        }
    }

    private var filteredEvents: [PottyEventRecord] {
        appState.events.filter(filter.includes)
    }
}

private struct EditEventSheet: View {
    let event: PottyEventRecord
    let onSave: (PottyEventType, Date, String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var type: PottyEventType
    @State private var occurredAt: Date
    @State private var note: String

    init(event: PottyEventRecord, onSave: @escaping (PottyEventType, Date, String) -> Void) {
        self.event = event
        self.onSave = onSave
        _type = State(initialValue: event.eventType)
        _occurredAt = State(initialValue: event.occurredAt)
        _note = State(initialValue: event.note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $type) {
                    ForEach(PottyEventType.allCases, id: \.self) { type in
                        Text(type.displayName).tag(type)
                    }
                }

                DatePicker("Occurred", selection: $occurredAt)
                TextField("Note", text: $note, axis: .vertical)
            }
            .navigationTitle("Edit Event")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(type, occurredAt, note)
                        dismiss()
                    }
                }
            }
        }
    }
}
