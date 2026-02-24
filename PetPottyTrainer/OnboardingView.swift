import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var appState: AppState

    @State private var householdName = "Home"
    @State private var petName = ""
    @State private var birthDate = Calendar.current.date(byAdding: .month, value: -3, to: Date()) ?? Date()
    @State private var sex: PetSex = .unknown
    @State private var breed = ""
    @State private var weightKg = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Household") {
                    TextField("Household name", text: $householdName)
                        .textInputAutocapitalization(.words)
                }

                Section("First Puppy") {
                    TextField("Pet name", text: $petName)
                        .textInputAutocapitalization(.words)
                    DatePicker("Birth date", selection: $birthDate, displayedComponents: .date)
                    Picker("Sex", selection: $sex) {
                        ForEach(PetSex.allCases, id: \.self) { sex in
                            Text(sex.rawValue.capitalized).tag(sex)
                        }
                    }
                    TextField("Breed", text: $breed)
                        .textInputAutocapitalization(.words)
                    TextField("Weight (kg, optional)", text: $weightKg)
                        .keyboardType(.decimalPad)
                }

                Section {
                    Button("Create Household") {
                        Task {
                            await appState.completeOnboarding(
                                householdName: householdName.trimmed,
                                petName: petName.trimmed,
                                birthDate: birthDate,
                                sex: sex,
                                breed: breed.trimmed,
                                weightKg: Double(weightKg)
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .disabled(!canSubmit)
                }

                Section {
                    Text("You can add more pets and invite caregivers from Settings.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Set Up Your Puppy")
        }
    }

    private var canSubmit: Bool {
        !householdName.trimmed.isEmpty && !petName.trimmed.isEmpty
    }
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
