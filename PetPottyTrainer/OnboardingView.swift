import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var appState: AppState

    @State private var mode: Mode = .createHousehold
    @State private var householdName = "Home"
    @State private var petName = ""
    @State private var birthDate = Calendar.current.date(byAdding: .month, value: -3, to: Date()) ?? Date()
    @State private var sex: PetSex = .unknown
    @State private var species: PetSpecies = .dog
    @State private var breed = ""
    @State private var weightKg = ""
    @State private var inviteInput = ""
    @State private var isShowingQRScanner = false

    private enum Mode: String, CaseIterable, Identifiable {
        case createHousehold = "Create Household"
        case joinHousehold = "Join Household"

        var id: String { rawValue }

        var title: String { rawValue }

        var description: String {
            switch self {
            case .createHousehold:
                return "Start a new household and add your first pet."
            case .joinHousehold:
                return "Join an existing household with an invite link, code, or QR invite."
            }
        }

        var actionTitle: String {
            switch self {
            case .createHousehold:
                return "Create Household"
            case .joinHousehold:
                return "Join Household"
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("Profile name", value: profileNameText)
                    LabeledContent("Email", value: emailText)
                }

                Section("How would you like to start?") {
                    Picker("Getting started", selection: $mode) {
                        ForEach(Mode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(mode.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if mode == .createHousehold {
                    Section("Household") {
                        TextField("Household name", text: $householdName)
                            .textInputAutocapitalization(.words)
                    }

                    Section("First Pet") {
                        TextField("Pet name", text: $petName)
                            .textInputAutocapitalization(.words)
                        DatePicker("Birth date", selection: $birthDate, displayedComponents: .date)
                        Picker("Species", selection: $species) {
                            ForEach(PetSpecies.allCases, id: \.self) { species in
                                Text(species.displayName).tag(species)
                            }
                        }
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
                } else {
                    Section("Join Household") {
                        TextField("Paste invite link or code", text: $inviteInput, axis: .vertical)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button {
                            isShowingQRScanner = true
                        } label: {
                            Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                        }

                        Text("Use the same email address the invite was sent to. You can paste the full invite link or just the invite code.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button(mode.actionTitle) {
                        Task {
                            if mode == .createHousehold {
                                await appState.completeOnboarding(
                                    householdName: householdName.trimmed,
                                    petName: petName.trimmed,
                                    birthDate: birthDate,
                                    sex: sex,
                                    species: species,
                                    breed: breed.trimmed,
                                    weightKg: Double(weightKg)
                                )
                            } else {
                                await appState.joinHousehold(inviteInput: inviteInput.trimmed)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .disabled(!canSubmit)
                }

                Section {
                    Text(footerText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(mode == .createHousehold ? "Set Up Your Pet" : "Join a Household")
            .sheet(isPresented: $isShowingQRScanner) {
                InviteQRCodeScannerSheet { scannedValue in
                    inviteInput = scannedValue
                    isShowingQRScanner = false
                }
            }
        }
    }

    private var canSubmit: Bool {
        switch mode {
        case .createHousehold:
            return !householdName.trimmed.isEmpty && !petName.trimmed.isEmpty
        case .joinHousehold:
            return !inviteInput.trimmed.isEmpty
        }
    }

    private var profileNameText: String {
        let value = appState.currentUser?.displayName.trimmed ?? ""
        return value.isEmpty ? "Not set" : value
    }

    private var emailText: String {
        let value = appState.currentUser?.email.trimmed ?? ""
        return value.isEmpty ? "Not available" : value
    }

    private var footerText: String {
        switch mode {
        case .createHousehold:
            return "You can add more pets and invite caregivers from Settings."
        case .joinHousehold:
            return "Once you join, your shared pets and household activity will sync automatically."
        }
    }
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
