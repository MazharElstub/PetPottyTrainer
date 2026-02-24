import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var newPetName = ""
    @State private var newPetBirthDate = Calendar.current.date(byAdding: .month, value: -3, to: Date()) ?? Date()
    @State private var newPetSex: PetSex = .unknown
    @State private var newPetBreed = ""
    @State private var newPetWeightKg = ""

    @State private var inviteEmail = ""
    @State private var inviteRole: HouseholdRole = .caregiver

    @State private var exportedURL: URL?
    @State private var showShareSheet = false

    var body: some View {
        Form {
            accountSection
            reminderSection
            petsSection
            householdSection
            dataSection
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $showShareSheet) {
            if let exportedURL {
                ShareSheet(activityItems: [exportedURL])
            }
        }
    }

    private var accountSection: some View {
        Section("Account") {
            if let user = appState.currentUser {
                LabeledContent("Signed in as", value: user.displayName)
                LabeledContent("Email", value: user.email)
            }

            Button("Sign Out", role: .destructive) {
                Task { await appState.signOut() }
            }
        }
    }

    private var reminderSection: some View {
        Section("Reminders") {
            Toggle("Enabled", isOn: Binding(
                get: { appState.reminderConfig?.enabled ?? true },
                set: { newValue in
                    Task {
                        await appState.updateReminderConfig { $0.enabled = newValue }
                    }
                }
            ))

            Picker("Mode", selection: Binding(
                get: { appState.reminderConfig?.mode ?? .smart },
                set: { mode in
                    Task {
                        await appState.updateReminderConfig { $0.mode = mode }
                    }
                }
            )) {
                ForEach(ReminderMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue.capitalized).tag(mode)
                }
            }

            if appState.reminderConfig?.mode == .manual {
                Stepper(
                    "Manual interval: \(appState.reminderConfig?.manualIntervalMinutes ?? 120) mins",
                    value: Binding(
                        get: { appState.reminderConfig?.manualIntervalMinutes ?? 120 },
                        set: { value in
                            Task {
                                await appState.updateReminderConfig { $0.manualIntervalMinutes = value }
                            }
                        }
                    ),
                    in: 30...360,
                    step: 15
                )
            }

            quietHoursRow(title: "Quiet starts", minuteValue: appState.reminderConfig?.quietHoursStartMinutes ?? 22 * 60) { value in
                Task {
                    await appState.updateReminderConfig { $0.quietHoursStartMinutes = value }
                }
            }

            quietHoursRow(title: "Quiet ends", minuteValue: appState.reminderConfig?.quietHoursEndMinutes ?? 7 * 60) { value in
                Task {
                    await appState.updateReminderConfig { $0.quietHoursEndMinutes = value }
                }
            }
        }
    }

    private var petsSection: some View {
        Section("Pets") {
            ForEach(appState.pets, id: \.id) { pet in
                HStack {
                    VStack(alignment: .leading) {
                        Text(pet.name)
                        Text("\(pet.ageMonthsApprox) months")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if pet.id == appState.selectedPet?.id {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    Task {
                        await appState.selectPet(pet)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Add pet")
                    .font(.headline)
                TextField("Name", text: $newPetName)
                DatePicker("Birth date", selection: $newPetBirthDate, displayedComponents: .date)
                Picker("Sex", selection: $newPetSex) {
                    ForEach(PetSex.allCases, id: \.self) { sex in
                        Text(sex.rawValue.capitalized).tag(sex)
                    }
                }
                TextField("Breed", text: $newPetBreed)
                TextField("Weight kg (optional)", text: $newPetWeightKg)
                    .keyboardType(.decimalPad)
                Button("Add Pet") {
                    Task {
                        await appState.addPet(
                            name: newPetName.trimmed,
                            birthDate: newPetBirthDate,
                            sex: newPetSex,
                            breed: newPetBreed.trimmed,
                            weightKg: Double(newPetWeightKg)
                        )
                        newPetName = ""
                        newPetBreed = ""
                        newPetWeightKg = ""
                    }
                }
                .disabled(newPetName.trimmed.isEmpty)
            }
        }
    }

    private var householdSection: some View {
        Section("Household Sharing") {
            TextField("Caregiver email", text: $inviteEmail)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)

            Picker("Role", selection: $inviteRole) {
                Text("Caregiver").tag(HouseholdRole.caregiver)
                Text("Owner").tag(HouseholdRole.owner)
            }

            Button("Send Invite") {
                Task {
                    await appState.sendInvite(email: inviteEmail.trimmed, role: inviteRole)
                    inviteEmail = ""
                }
            }
            .disabled(!inviteEmail.contains("@"))
        }
    }

    private var dataSection: some View {
        Section("Data") {
            Button("Sync Now") {
                Task { await appState.syncNow() }
            }

            Button("Export CSV") {
                Task {
                    exportedURL = await appState.exportCSVFile()
                    showShareSheet = exportedURL != nil
                }
            }
        }
    }

    private func quietHoursRow(title: String, minuteValue: Int, onSave: @escaping (Int) -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            TimePickerButton(minuteValue: minuteValue, onSave: onSave)
        }
    }
}

private struct TimePickerButton: View {
    @State private var showing = false
    @State private var date = Date()

    let minuteValue: Int
    let onSave: (Int) -> Void

    var body: some View {
        Button(timeText) {
            date = dateForMinutes(minuteValue)
            showing = true
        }
        .sheet(isPresented: $showing) {
            NavigationStack {
                VStack {
                    DatePicker("", selection: $date, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                }
                .navigationTitle("Select Time")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showing = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            onSave(minutesFromDate(date))
                            showing = false
                        }
                    }
                }
            }
            .presentationDetents([.height(320)])
        }
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: dateForMinutes(minuteValue))
    }

    private func dateForMinutes(_ minutes: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .minute, value: minutes, to: start) ?? Date()
    }

    private func minutesFromDate(_ date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
