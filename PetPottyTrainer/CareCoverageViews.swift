import SwiftUI

extension CareCoverageCategory {
    var tintColor: Color {
        switch self {
        case .longWalk:
            return Color(red: 0.18, green: 0.55, blue: 0.89)
        case .parkVisit:
            return Color(red: 0.18, green: 0.60, blue: 0.31)
        case .withFriend:
            return Color(red: 0.78, green: 0.43, blue: 0.17)
        case .doggyDayCare:
            return Color(red: 0.65, green: 0.27, blue: 0.72)
        case .other:
            return Color(uiColor: .secondaryLabel)
        }
    }

    var softBackgroundColor: Color {
        tintColor.opacity(0.12)
    }
}

struct CoverageCategoryBadge: View {
    let category: CareCoverageCategory

    var body: some View {
        Label(category.displayName, systemImage: category.systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(category.tintColor)
            .background(
                Capsule(style: .continuous)
                    .fill(category.softBackgroundColor)
            )
    }
}

struct CoverageEditorSheet: View {
    let pet: PetProfile
    let existingPeriod: CareCoveragePeriod?
    let onSave: (CareCoverageCategory, Date, Date?, String) -> Void
    let onDelete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var category: CareCoverageCategory
    @State private var startedAt: Date
    @State private var isOngoing: Bool
    @State private var endedAt: Date
    @State private var note: String

    init(
        pet: PetProfile,
        existingPeriod: CareCoveragePeriod? = nil,
        onSave: @escaping (CareCoverageCategory, Date, Date?, String) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.pet = pet
        self.existingPeriod = existingPeriod
        self.onSave = onSave
        self.onDelete = onDelete
        _category = State(initialValue: existingPeriod?.category ?? .longWalk)
        _startedAt = State(initialValue: existingPeriod?.startedAt ?? .now)
        _isOngoing = State(initialValue: existingPeriod?.endedAt == nil)
        _endedAt = State(initialValue: existingPeriod?.endedAt ?? .now)
        _note = State(initialValue: existingPeriod?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Category") {
                    Picker("Away time", selection: $category) {
                        ForEach(CareCoverageCategory.allCases, id: \.self) { category in
                            Label(category.displayName, systemImage: category.systemImage)
                                .tag(category)
                        }
                    }
                    .pickerStyle(.navigationLink)
                }

                Section("Timing") {
                    Button("Start now") {
                        startedAt = .now
                        isOngoing = true
                    }

                    DatePicker("Start", selection: $startedAt)

                    Toggle("Still away", isOn: $isOngoing)

                    if !isOngoing {
                        Button("End now") {
                            endedAt = .now
                        }
                        DatePicker("End", selection: $endedAt, in: startedAt...)
                    }
                }

                Section("Notes") {
                    TextField(category == .other ? "Required for Other" : "Optional details", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }

                if let onDelete {
                    Section {
                        Button(role: .destructive) {
                            onDelete()
                            dismiss()
                        } label: {
                            Label("Delete Away Time", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(existingPeriod == nil ? "Add Away Time" : "Edit Away Time")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existingPeriod == nil ? "Add" : "Save") {
                        onSave(category, startedAt, isOngoing ? nil : endedAt, note)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }

    private var isValid: Bool {
        if category == .other && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        if !isOngoing && endedAt <= startedAt {
            return false
        }
        return true
    }
}

func coverageDurationText(for period: CareCoveragePeriod, now: Date = .now) -> String {
    let end = period.endedAt ?? now
    return WidgetSupport.elapsedText(fromMinutes: max(0, Int(end.timeIntervalSince(period.startedAt) / 60)))
}

func coverageTimeRangeText(for period: CareCoveragePeriod, now: Date = .now) -> String {
    let start = period.startedAt.formatted(date: .omitted, time: .shortened)
    if let endedAt = period.endedAt {
        return "\(start) - \(endedAt.formatted(date: .omitted, time: .shortened))"
    }
    return "\(start) - Now"
}
