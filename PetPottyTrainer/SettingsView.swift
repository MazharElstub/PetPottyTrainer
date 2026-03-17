import SwiftUI
import PhotosUI
import UIKit
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List {
            Section("Configuration") {
                NavigationLink {
                    PetsSettingsView()
                        .environmentObject(appState)
                } label: {
                    SettingsDestinationRow(
                        title: "Pets",
                        subtitle: "\(appState.pets.count) saved"
                    )
                }

                NavigationLink {
                    RemindersAlertsSettingsView()
                        .environmentObject(appState)
                } label: {
                    SettingsDestinationRow(
                        title: "Reminders & Alerts",
                        subtitle: reminderScopeSubtitle
                    )
                }

                NavigationLink {
                    DashboardPetsSettingsView()
                        .environmentObject(appState)
                } label: {
                    SettingsDestinationRow(
                        title: "Dashboard",
                        subtitle: "\(appState.dashboardPetCards.count) of \(appState.pets.count) shown"
                    )
                }

                NavigationLink {
                    WidgetSettingsView()
                        .environmentObject(appState)
                } label: {
                    SettingsDestinationRow(
                        title: "Widget",
                        subtitle: widgetSubtitle
                    )
                }
            }

            Section("Shared Household Pets") {
                NavigationLink {
                    HouseholdSettingsView()
                        .environmentObject(appState)
                } label: {
                    SettingsDestinationRow(
                        title: "Household & Caregivers",
                        subtitle: "Invite and manage shared-pet access"
                    )
                }
            }

            Section("Data & Account") {
                NavigationLink {
                    AccountSettingsView()
                        .environmentObject(appState)
                } label: {
                    SettingsDestinationRow(
                        title: "Account",
                        subtitle: appState.currentUser?.email ?? "Manage sign-in and deletion"
                    )
                }

                NavigationLink {
                    DataSettingsView()
                        .environmentObject(appState)
                } label: {
                    SettingsDestinationRow(
                        title: "Data",
                        subtitle: "Sync, export, and reset local data"
                    )
                }
            }

            Section("App") {
                NavigationLink {
                    AppPreferencesSettingsView()
                        .environmentObject(appState)
                } label: {
                    SettingsDestinationRow(
                        title: "Preferences",
                        subtitle: "Appearance and app-level behavior"
                    )
                }

                NavigationLink {
                    AboutSettingsView()
                } label: {
                    SettingsDestinationRow(
                        title: "About",
                        subtitle: "Version, build, and links"
                    )
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var reminderScopeSubtitle: String {
        switch appState.reminderAlertScope {
        case .selectedPet:
            if let selectedPet = appState.selectedPet {
                return "Alerts for default pet: \(selectedPet.name)"
            }
            return "Alerts for default pet"
        case .allPets:
            return "Alerts for all active pets"
        }
    }

    private var widgetSubtitle: String {
        if let pet = appState.widgetDefaultPet {
            return "Default widget pet: \(pet.name)"
        }
        return "Choose which pet widgets use by default"
    }
}

private struct SettingsDestinationRow: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

private struct PetsSettingsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var showAddPetSheet = false
    @State private var pendingPermanentDeletePet: PetProfile?

    var body: some View {
        List {
            Section {
                Text("Each pet keeps its own care settings and history. Default pet is used when actions do not specify a pet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Pets") {
                if appState.pets.isEmpty {
                    Text("No pets yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.pets, id: \.id) { pet in
                        NavigationLink {
                            PetDetailsView(pet: pet)
                                .environmentObject(appState)
                        } label: {
                            PetSettingsRowCard(
                                pet: pet,
                                isDefaultPet: pet.id == appState.selectedPet?.id,
                                subtitle: subtitle(for: pet)
                            )
                        }
                    }
                }
            }

            if !appState.archivedPets.isEmpty {
                Section("Archived Pets") {
                    Text("Archived pets are hidden from the dashboard, timeline, and insights, but you can restore them at any time.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(appState.archivedPets, id: \.id) { pet in
                        ArchivedPetRowCard(
                            pet: pet,
                            onRestore: {
                                Task {
                                    await appState.restorePet(pet.id)
                                }
                            },
                            onDelete: {
                                pendingPermanentDeletePet = pet
                            }
                        )
                    }
                }
            }

            Section {
                Button {
                    showAddPetSheet = true
                } label: {
                    Label("Add New Pet", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold))
                }
            }
        }
        .navigationTitle("Pets")
        .sheet(isPresented: $showAddPetSheet) {
            AddPetSheet()
                .environmentObject(appState)
        }
        .confirmationDialog(
            pendingPermanentDeletePet.map { "Delete \($0.name) permanently?" } ?? "Delete Pet Permanently?",
            isPresented: Binding(
                get: { pendingPermanentDeletePet != nil },
                set: { newValue in
                    if !newValue {
                        pendingPermanentDeletePet = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Permanently", role: .destructive) {
                guard let pet = pendingPermanentDeletePet else { return }
                Task {
                    await appState.permanentlyDeletePet(pet.id)
                    pendingPermanentDeletePet = nil
                }
            }
            Button("Cancel", role: .cancel) {
                pendingPermanentDeletePet = nil
            }
        } message: {
            if let pet = pendingPermanentDeletePet {
                Text("This removes \(pet.name), its reminders, and its history completely. This cannot be undone.")
            }
        }
    }

    private func subtitle(for pet: PetProfile) -> String {
        switch pet.species {
        case .dog:
            return "Tap to manage potty reminders, thresholds, and milestones"
        case .cat:
            return "Tap to manage litter-clean thresholds and profile details"
        case .other:
            return "Tap to manage this pet's profile"
        }
    }
}

private struct ArchivedPetRowCard: View {
    let pet: PetProfile
    let onRestore: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(pet.name)
                        .font(.headline)
                    Text(pet.species.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                if !pet.breed.isEmpty {
                    Text(pet.breed)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Text("Archived")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 10) {
                Button("Restore", action: onRestore)
                    .buttonStyle(.borderedProminent)
                    .tint(.accentColor)

                Button("Delete", role: .destructive, action: onDelete)
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct PetSettingsRowCard: View {
    let pet: PetProfile
    let isDefaultPet: Bool
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(pet.name)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(pet.species.displayName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.appNeutralPanelBackground)
                        )
                }

                Text(pet.breed.isEmpty ? "Breed not set" : pet.breed)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            if isDefaultPet {
                Text("Default pet")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.blue.opacity(0.12))
                    )
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

private struct RemindersAlertsSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openURL) private var openURL

    @State private var permissionStatus: UNAuthorizationStatus = .notDetermined

    var body: some View {
        List {
            Section("Alert Delivery") {
                Picker("Alert Scope", selection: Binding(
                    get: { appState.reminderAlertScope },
                    set: { scope in
                        Task {
                            await appState.setReminderAlertScope(scope)
                        }
                    }
                )) {
                    ForEach(ReminderAlertScope.allCases, id: \.self) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.segmented)

                Text(appState.reminderAlertScope.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("Notification Permission")
                    Spacer()
                    Text(permissionStatusText)
                        .foregroundStyle(permissionStatus == .denied ? .red : .secondary)
                }

                if permissionStatus == .notDetermined {
                    Button("Enable Notifications") {
                        Task {
                            _ = await appState.requestNotificationAuthorizationIfNeeded()
                            await refreshPermissionStatus()
                        }
                    }
                }

                if permissionStatus == .denied {
                    Button("Open iOS Notification Settings") {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        openURL(url)
                    }
                }

                if permissionStatus == .authorized || permissionStatus == .provisional || permissionStatus == .ephemeral {
                    Button("Send Test Notification") {
                        Task {
                            _ = await appState.sendTestNotification()
                            await refreshPermissionStatus()
                        }
                    }
                }
            }

            Section("Per-Pet Settings") {
                Text("Dog pee reminders and per-pet status alerts are configured here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(appState.pets, id: \.id) { pet in
                    NavigationLink {
                        PetDetailsView(pet: pet)
                            .environmentObject(appState)
                    } label: {
                        PetSettingsRowCard(
                            pet: pet,
                            isDefaultPet: pet.id == appState.selectedPet?.id,
                            subtitle: pet.species == .cat
                                ? "Tap to configure litter-clean thresholds"
                                : "Tap to configure this pet's pee reminder and alerts"
                        )
                    }
                }
            }
        }
        .navigationTitle("Reminders & Alerts")
        .task {
            await refreshPermissionStatus()
        }
    }

    private var permissionStatusText: String {
        switch permissionStatus {
        case .authorized:
            return "Allowed"
        case .provisional:
            return "Provisional"
        case .ephemeral:
            return "Ephemeral"
        case .denied:
            return "Denied"
        case .notDetermined:
            return "Not requested"
        @unknown default:
            return "Unknown"
        }
    }

    private func refreshPermissionStatus() async {
        permissionStatus = await appState.notificationAuthorizationStatus()
    }
}

private struct HouseholdSettingsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var inviteEmail = ""
    @State private var inviteRole: HouseholdRole = .logger
    @State private var selectedHouseholdID: UUID?
    @State private var qrInvitation: Invitation?
    @State private var isShowingJoinSheet = false

    var body: some View {
        Form {
            if householdOptions.count > 1 {
                Section("Household") {
                    Picker("Current household", selection: Binding(
                        get: { selectedHouseholdID ?? selectedHousehold?.id ?? householdOptions.first?.id },
                        set: { selectedHouseholdID = $0 }
                    )) {
                        ForEach(householdOptions) { household in
                            Text(household.name).tag(Optional(household.id))
                        }
                    }
                }
            }

            if let selectedHousehold {
                Section("Summary") {
                    LabeledContent("Household", value: selectedHousehold.name)
                    LabeledContent("Billing owner", value: appState.memberDisplayName(for: selectedHousehold.billingOwnerUserID))
                    if let membership = appState.membership(for: selectedHousehold.id) {
                        LabeledContent("Your access", value: membership.role.displayTitle)
                    }
                }

                Section("Members") {
                    if appState.activeMembers(for: selectedHousehold.id).isEmpty {
                        Text("No active members yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.activeMembers(for: selectedHousehold.id), id: \.id) { member in
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(appState.memberDisplayName(for: member.userID))
                                        .font(.body.weight(.semibold))

                                    if let profile = appState.memberProfile(for: member.userID), !profile.email.isEmpty {
                                        Text(profile.email)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer(minLength: 12)

                                VStack(alignment: .trailing, spacing: 6) {
                                    Text(member.role.displayTitle)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(member.role.canManageHousehold ? .blue : .secondary)

                                    if member.userID == selectedHousehold.billingOwnerUserID {
                                        Text("Billing owner")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if canManageSelectedHousehold {
                    Section("Pending Invites") {
                        if pendingInvites.isEmpty {
                            Text("No pending invites.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(pendingInvites, id: \.id) { invitation in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(invitation.email)
                                                .font(.body.weight(.semibold))
                                            Text(invitation.role.displayTitle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }

                                        Spacer()

                                        Text("Expires \(invitation.expiresAt, style: .date)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }

                                    if let inviteCode = appState.inviteCode(for: invitation) {
                                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                                            Text("Invite code")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                            Text(inviteCode)
                                                .font(.caption.monospaced())
                                                .textSelection(.enabled)
                                                .foregroundStyle(.primary)
                                        }
                                    }

                                    HStack(spacing: 10) {
                                        if let shareURL = appState.inviteShareURL(for: invitation) {
                                            ShareLink(item: shareURL) {
                                                Label("Share link", systemImage: "square.and.arrow.up")
                                            }
                                            .buttonStyle(.bordered)

                                            Button {
                                                UIPasteboard.general.string = shareURL.absoluteString
                                                appState.infoMessage = "Invite link copied."
                                            } label: {
                                                Label("Copy", systemImage: "doc.on.doc")
                                            }
                                            .buttonStyle(.bordered)
                                        }

                                        if let inviteCode = appState.inviteCode(for: invitation) {
                                            Button {
                                                UIPasteboard.general.string = inviteCode
                                                appState.infoMessage = "Invite code copied."
                                            } label: {
                                                Label("Copy code", systemImage: "number")
                                            }
                                            .buttonStyle(.bordered)
                                        }

                                        if appState.inviteShareURL(for: invitation) != nil {
                                            Button {
                                                qrInvitation = invitation
                                            } label: {
                                                Label("QR code", systemImage: "qrcode")
                                            }
                                            .buttonStyle(.bordered)
                                        }

                                        Button(role: .destructive) {
                                            Task {
                                                await appState.revokeInvite(invitation)
                                            }
                                        } label: {
                                            Label("Revoke", systemImage: "trash")
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                    .font(.caption.weight(.semibold))
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    Section("Invite Someone") {
                        TextField("Email", text: $inviteEmail)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Picker("Access", selection: $inviteRole) {
                            Text("Admin").tag(HouseholdRole.admin)
                            Text("Logger").tag(HouseholdRole.logger)
                            Text("Viewer").tag(HouseholdRole.viewer)
                        }

                        Text(inviteRoleDetail)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text("After you send the invite, you can share the join link, invite code, or QR code straight away.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button("Send Invite") {
                            Task {
                                if let result = await appState.sendInvite(email: inviteEmail.trimmed, role: inviteRole) {
                                    inviteEmail = ""
                                    if let invitation = result.invitation {
                                        qrInvitation = invitation
                                    }
                                }
                            }
                        }
                        .disabled(!inviteEmail.contains("@"))
                    }
                } else {
                    Section("Invite Someone") {
                        Text("Only admins can invite or manage household members.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Section("Household Sharing") {
                    Text("Create or join a household to share pet tracking with family members and carers.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button("Check for Shared Households") {
                        Task {
                            await appState.refreshSharedHouseholds()
                        }
                    }

                    Button("Join with Invite") {
                        isShowingJoinSheet = true
                    }
                }
            }
        }
        .navigationTitle("Household & Caregivers")
        .onAppear {
            if selectedHouseholdID == nil {
                selectedHouseholdID = appState.selectedPet?.householdID ?? appState.households.first?.id
            }
        }
        .onChange(of: appState.selectedPet?.householdID) { _, newValue in
            if selectedHouseholdID == nil {
                selectedHouseholdID = newValue
            }
        }
        .sheet(item: $qrInvitation) { invitation in
            if let shareURL = appState.inviteShareURL(for: invitation) {
                HouseholdInviteQRCodeSheet(
                    inviteeEmail: invitation.email,
                    inviteCode: appState.inviteCode(for: invitation),
                    shareURL: shareURL
                )
            } else {
                Text("This invite does not have a share link yet.")
                    .padding()
            }
        }
        .sheet(isPresented: $isShowingJoinSheet) {
            JoinHouseholdSheet()
                .environmentObject(appState)
        }
    }

    private var householdOptions: [Household] {
        appState.households
    }

    private var selectedHousehold: Household? {
        appState.household(for: selectedHouseholdID)
    }

    private var pendingInvites: [Invitation] {
        appState.pendingInvites(for: selectedHouseholdID)
    }

    private var canManageSelectedHousehold: Bool {
        appState.membership(for: selectedHouseholdID)?.role.canManageHousehold ?? false
    }

    private var inviteRoleDetail: String {
        switch inviteRole {
        case .admin:
            return "Admins can manage pets, members, and settings."
        case .logger:
            return "Loggers can record and edit care events."
        case .viewer:
            return "Viewers can see shared pet activity without logging."
        }
    }
}

private struct AccountSettingsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var showDeletePreview = false
    @State private var showEditNameSheet = false

    var body: some View {
        Form {
            Section("Account") {
                if let user = appState.currentUser {
                    Button {
                        showEditNameSheet = true
                    } label: {
                        LabeledContent("Profile Name", value: user.displayName)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(.primary)
                    .disabled(appState.isBusy)

                    LabeledContent("Email", value: user.email)
                }
            }

            Section("Actions") {
                Button("Sign Out", role: .destructive) {
                    Task { await appState.signOut() }
                }
                .disabled(appState.isBusy)
            }

            Section("Delete Account") {
                Text("Delete your account and associated data. This action is irreversible.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Delete Account", role: .destructive) {
                    showDeletePreview = true
                }
            }
        }
        .navigationTitle("Account")
        .sheet(isPresented: $showDeletePreview) {
            DeleteAccountPreviewSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $showEditNameSheet) {
            EditProfileNameSheet()
                .environmentObject(appState)
        }
    }
}

private struct EditProfileNameSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var displayName = ""
    @FocusState private var isEditingDisplayName: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Profile Name", text: $displayName)
                        .textInputAutocapitalization(.words)
                        .disableAutocorrection(true)
                        .submitLabel(.done)
                        .focused($isEditingDisplayName)
                        .onSubmit {
                            saveDisplayName()
                        }
                }
            }
            .navigationTitle("Profile Name")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveDisplayName()
                    }
                    .disabled(!canSaveDisplayName || appState.isBusy)
                }
            }
        }
        .onAppear {
            displayName = appState.currentUser?.displayName ?? ""
            DispatchQueue.main.async {
                isEditingDisplayName = true
            }
        }
    }

    private var canSaveDisplayName: Bool {
        let trimmedDisplayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDisplayName.isEmpty else { return false }
        return trimmedDisplayName != appState.currentUser?.displayName
    }

    private func saveDisplayName() {
        guard canSaveDisplayName, !appState.isBusy else { return }
        isEditingDisplayName = false
        let proposedName = displayName
        Task {
            await appState.updateCurrentUserDisplayName(proposedName)
            if appState.errorMessage == nil {
                dismiss()
            }
        }
    }
}

private struct DeleteAccountPreviewSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var impact: AccountDeletionImpact?
    @State private var isLoading = true
    @State private var showConfirmSheet = false

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Checking account deletion impact...")
                } else if let impact {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(impact.message)
                                .font(.subheadline)

                            if impact.householdsToDelete.isEmpty {
                                Text("No household data will be removed.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Households that will be deleted")
                                        .font(.headline)
                                    ForEach(impact.householdsToDelete) { household in
                                        HStack {
                                            Text(household.name)
                                            Spacer()
                                            if household.otherMemberCount > 0 {
                                                Text("\(household.otherMemberCount) other member\(household.otherMemberCount == 1 ? "" : "s")")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                }
                            }

                            if !impact.householdsToLeave.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Households that will remain")
                                        .font(.headline)
                                    ForEach(impact.householdsToLeave) { household in
                                        Text(household.name)
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Pets deleted: \(impact.totalPetsDeleted)")
                                Text("Events deleted: \(impact.totalEventsDeleted)")
                                Text("Other members impacted: \(impact.affectedMemberCount)")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)

                            Button("Continue to Final Confirmation", role: .destructive) {
                                showConfirmSheet = true
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            .padding(.top, 8)
                        }
                        .padding(20)
                    }
                } else {
                    ContentUnavailableView(
                        "Unable to load deletion preview",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Try again from Account settings.")
                    )
                }
            }
            .navigationTitle("Delete Account")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .task {
            await loadPreview()
        }
        .onChange(of: appState.phase) { _, newValue in
            if newValue == .signedOut {
                dismiss()
            }
        }
        .sheet(isPresented: $showConfirmSheet) {
            DeleteAccountConfirmSheet()
                .environmentObject(appState)
        }
    }

    private func loadPreview() async {
        isLoading = true
        impact = await appState.previewAccountDeletionImpact()
        isLoading = false
    }
}

private struct DeleteAccountConfirmSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var confirmationText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Final Confirmation") {
                    Text("Type DELETE to permanently remove your account.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("Type DELETE", text: $confirmationText)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }

                Section {
                    Button("Delete Account", role: .destructive) {
                        Task {
                            let succeeded = await appState.deleteAccount(confirmationText: confirmationText)
                            if succeeded {
                                dismiss()
                            }
                        }
                    }
                    .disabled(confirmationText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() != "DELETE" || appState.isBusy)
                }
            }
            .navigationTitle("Confirm Deletion")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .onChange(of: appState.phase) { _, newValue in
            if newValue == .signedOut {
                dismiss()
            }
        }
    }
}

private struct DataSettingsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var exportedFile: ExportedFile?

    var body: some View {
        Form {
            Section("Data") {
                Button("Sync Now") {
                    Task { await appState.syncNow() }
                }

                Button("Export CSV") {
                    Task {
                        if let url = await appState.exportCSVFile() {
                            exportedFile = ExportedFile(url: url)
                        }
                    }
                }

                Button("Reset Local Data and Re-Onboard", role: .destructive) {
                    Task {
                        await appState.resetLocalDataAndReOnboard()
                    }
                }
            }
        }
        .navigationTitle("Data")
        .sheet(item: $exportedFile) { exportedFile in
            ShareSheet(activityItems: [exportedFile.url])
        }
    }
}

private struct AppPreferencesSettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: Binding(
                    get: { appState.appAppearancePreference },
                    set: { preference in
                        appState.setAppAppearancePreference(preference)
                    }
                )) {
                    ForEach(AppAppearancePreference.allCases, id: \.self) { preference in
                        Text(preference.title).tag(preference)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .navigationTitle("Preferences")
    }
}

private struct AboutSettingsView: View {
    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
    }

    private var privacyPolicyURL: URL? {
        urlValue(forKey: "PrivacyPolicyURL")
    }

    private var supportURL: URL? {
        urlValue(forKey: "SupportURL")
    }

    private var termsURL: URL? {
        urlValue(forKey: "TermsOfServiceURL")
    }

    var body: some View {
        Form {
            Section("Build") {
                LabeledContent("Version", value: appVersion)
                LabeledContent("Build", value: buildNumber)
            }

            Section("Links") {
                if let privacyPolicyURL {
                    Link("Privacy Policy", destination: privacyPolicyURL)
                }

                if let termsURL {
                    Link("Terms of Service", destination: termsURL)
                }

                if let supportURL {
                    Link("Support", destination: supportURL)
                }

                if privacyPolicyURL == nil, termsURL == nil, supportURL == nil {
                    Text("No links configured yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("About")
    }

    private func urlValue(forKey key: String) -> URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = URL(string: value)
        else {
            return nil
        }
        return url
    }
}

private struct DashboardPetsSettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List {
            Section {
                Text("Choose which pets appear on the dashboard and drag to set card order.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Pets") {
                if appState.dashboardConfiguredPets.isEmpty {
                    Text("No pets available.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.dashboardConfiguredPets, id: \.id) { pet in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pet.name)
                                if pet.id == appState.selectedPet?.id {
                                    Text("Default pet")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Toggle(
                                "Show",
                                isOn: Binding(
                                    get: { appState.isDashboardPetVisible(pet.id) },
                                    set: { isVisible in
                                        appState.setDashboardPetVisible(isVisible, petID: pet.id)
                                    }
                                )
                            )
                            .labelsHidden()
                        }
                    }
                    .onMove { source, destination in
                        appState.moveDashboardPets(from: source, to: destination)
                    }
                }
            }
        }
        .navigationTitle("Dashboard")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
    }
}

private struct WidgetSettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List {
            Section {
                Text("Choose the default pet used by widgets that have not been individually configured. Each Home Screen widget can still be set to a different pet from iOS Edit Widget.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Default Widget Pet") {
                if appState.pets.isEmpty {
                    Text("No pets available.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.pets, id: \.id) { pet in
                        WidgetPetSelectionRow(
                            pet: pet,
                            isSelected: pet.id == appState.widgetDefaultPet?.id,
                            isCurrentAppPet: pet.id == appState.selectedPet?.id
                        ) {
                            appState.setWidgetDefaultPet(pet.id)
                        }
                    }
                }
            }

            Section("Multiple Widgets") {
                Text("You can add more than one widget and assign each one to a different pet. The default choice here is only the fallback for widgets that have not been edited yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Widget")
    }
}

private struct WidgetPetSelectionRow: View {
    let pet: PetProfile
    let isSelected: Bool
    let isCurrentAppPet: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pet.name)
                        .foregroundStyle(.primary)

                    if isCurrentAppPet {
                        Text("Currently selected in the app")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? .blue : Color(uiColor: .tertiaryLabel))
            }
        }
        .buttonStyle(.plain)
    }
}

private struct PendingPetProfilePhotoCrop: Identifiable {
    let id = UUID()
    let data: Data
}

private struct PetDetailsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let pet: PetProfile

    @State private var name: String
    @State private var birthDate: Date
    @State private var sex: PetSex
    @State private var species: PetSpecies
    @State private var showsAccidentTimeline: Bool
    @State private var breed: String
    @State private var weightKg: String
    @State private var selectedProfilePhotoItem: PhotosPickerItem?
    @State private var selectedProfileImageData: Data?
    @State private var pendingProfilePhotoCrop: PendingPetProfilePhotoCrop?
    @State private var removeProfileImage = false
    @State private var isLoadingProfileImage = false
    @State private var showArchiveConfirmation = false
    @State private var showPermanentDeleteConfirmation = false

    init(pet: PetProfile) {
        self.pet = pet
        _name = State(initialValue: pet.name)
        _birthDate = State(initialValue: pet.birthDate)
        _sex = State(initialValue: pet.sex)
        _species = State(initialValue: pet.species)
        _showsAccidentTimeline = State(initialValue: pet.showsAccidentTimeline)
        _breed = State(initialValue: pet.breed)
        if let weight = pet.weightKg {
            _weightKg = State(initialValue: String(weight))
        } else {
            _weightKg = State(initialValue: "")
        }
    }

    var body: some View {
        Form {
            Section("Profile") {
                profilePhotoEditorRow

                TextField("Name", text: $name)
                    .textInputAutocapitalization(.words)
                DatePicker("Birth date", selection: $birthDate, displayedComponents: .date)
                Picker("Species", selection: $species) {
                    ForEach(PetSpecies.allCases, id: \.self) { value in
                        Text(value.displayName).tag(value)
                    }
                }
                Picker("Sex", selection: $sex) {
                    ForEach(PetSex.allCases, id: \.self) { value in
                        Text(value.rawValue.capitalized).tag(value)
                    }
                }
                labeledTextFieldRow(
                    title: "Breed",
                    placeholder: "Optional",
                    text: $breed
                )
                .textInputAutocapitalization(.words)

                labeledTextFieldRow(
                    title: "Weight (kg)",
                    placeholder: "Optional",
                    text: $weightKg,
                    keyboardType: .decimalPad
                )
            }

            if supportsReminderScheduling {
                Section("Pee Reminder") {
                    Toggle("Pee reminder enabled", isOn: Binding(
                        get: { reminderConfig.enabled },
                        set: { newValue in
                            Task {
                                if newValue {
                                    _ = await appState.requestNotificationAuthorizationIfNeeded()
                                }
                                await appState.updateReminderConfig(for: pet.id) { $0.enabled = newValue }
                            }
                        }
                    ))

                    Picker("Mode", selection: Binding(
                        get: { reminderConfig.mode },
                        set: { mode in
                            Task {
                                await appState.updateReminderConfig(for: pet.id) { $0.mode = mode }
                            }
                        }
                    )) {
                        ForEach(ReminderMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue.capitalized).tag(mode)
                        }
                    }

                    if reminderConfig.mode == .manual {
                        Stepper(
                            "Manual pee interval: \(reminderConfig.manualIntervalMinutes ?? 120) mins",
                            value: Binding(
                                get: { reminderConfig.manualIntervalMinutes ?? 120 },
                                set: { value in
                                    Task {
                                        await appState.updateReminderConfig(for: pet.id) { $0.manualIntervalMinutes = value }
                                    }
                                }
                            ),
                            in: 30...360,
                            step: 15
                        )
                    }

                    quietHoursRow(
                        title: "Quiet starts",
                        minuteValue: reminderConfig.quietHoursStartMinutes
                    ) { value in
                        Task {
                            await appState.updateReminderConfig(for: pet.id) { $0.quietHoursStartMinutes = value }
                        }
                    }

                    quietHoursRow(
                        title: "Quiet ends",
                        minuteValue: reminderConfig.quietHoursEndMinutes
                    ) { value in
                        Task {
                            await appState.updateReminderConfig(for: pet.id) { $0.quietHoursEndMinutes = value }
                        }
                    }
                }
            }

            if species == .dog {
                Section("Timeline") {
                    Toggle("Show accident row", isOn: $showsAccidentTimeline)

                    Text("Turn this off if you do not want accident marks shown in the daily dog timeline.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !statusMetrics.isEmpty {
                Section(statusSectionTitle) {
                    Text(statusSectionDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(statusMetrics, id: \.self) { metric in
                        thresholdEditor(
                            title: metric.displayName,
                            metric: metric,
                            warningRange: warningRange(for: metric),
                            criticalRange: criticalRange(for: metric),
                            step: stepSize(for: metric)
                        )
                    }
                }
            }

            if showsAccidentMilestones {
                Section("Accident Milestones") {
                    Text("Clean streak tiers use fixed milestones based on time since the last accident.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(AccidentStreakEngine.milestoneDays, id: \.self) { days in
                        let count = appState.accidentMilestoneHitCount(for: pet.id, milestoneDays: days)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(days) day\(days == 1 ? "" : "s")")
                                Spacer()
                                Text(tierLabel(for: days))
                                    .foregroundStyle(.secondary)
                            }
                            Text("Reached \(count) time\(count == 1 ? "" : "s")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if pet.id != appState.selectedPet?.id {
                Section {
                    Button("Set as Default Pet") {
                        Task {
                            await appState.selectPet(pet)
                        }
                    }
                }
            }

            Section("Archive Pet") {
                Text("Archiving hides this pet across the app without permanently deleting its history. You can restore it later from the Pets list.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Archive Pet", role: .destructive) {
                    showArchiveConfirmation = true
                }
            }

            Section("Delete Pet") {
                Text("This permanently removes this pet and its care history. This cannot be undone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Delete Pet Permanently", role: .destructive) {
                    showPermanentDeleteConfirmation = true
                }
            }
        }
        .navigationTitle(pet.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    Task {
                        await appState.updatePetDetails(
                            petID: pet.id,
                            name: name.trimmed,
                            birthDate: birthDate,
                            sex: sex,
                            species: species,
                            showsAccidentTimeline: showsAccidentTimeline,
                            breed: breed.trimmed,
                            weightKg: Double(weightKg),
                            profileImageChange: profileImageChange
                        )
                    }
                }
                .disabled(name.trimmed.isEmpty || isLoadingProfileImage)
            }
        }
        .onChange(of: species) { oldValue, newValue in
            if newValue == .dog, oldValue != .dog {
                showsAccidentTimeline = true
            } else if newValue != .dog {
                showsAccidentTimeline = false
            }
        }
        .onChange(of: selectedProfilePhotoItem) { _, newValue in
            guard let newValue else { return }
            loadSelectedProfilePhoto(from: newValue)
        }
        .sheet(item: $pendingProfilePhotoCrop) { pendingPhotoCrop in
            PetProfileImageCropperSheet(imageData: pendingPhotoCrop.data) {
                selectedProfilePhotoItem = nil
                pendingProfilePhotoCrop = nil
            } onSave: { croppedData in
                selectedProfileImageData = croppedData
                removeProfileImage = false
                selectedProfilePhotoItem = nil
                pendingProfilePhotoCrop = nil
            }
        }
        .confirmationDialog(
            "Archive \(pet.name)?",
            isPresented: $showArchiveConfirmation,
            titleVisibility: .visible
        ) {
            Button("Archive Pet", role: .destructive) {
                Task {
                    await appState.archivePet(pet.id)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is not permanent. You can restore \(pet.name) later from the Pets list.")
        }
        .confirmationDialog(
            "Delete \(pet.name) permanently?",
            isPresented: $showPermanentDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Permanently", role: .destructive) {
                Task {
                    await appState.permanentlyDeletePet(pet.id)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes \(pet.name), its reminders, and its care history completely. This cannot be undone.")
        }
    }

    private var reminderConfig: ReminderConfig {
        appState.reminderConfig(for: pet.id)
    }

    private var supportsReminderScheduling: Bool {
        species == .dog
    }

    private var statusMetrics: [CareMetricKey] {
        PetCareRegistry.capabilities(for: species).statusMetrics
    }

    private var showsAccidentMilestones: Bool {
        PetCareRegistry.capabilities(for: species).showsAccidentStreak
    }

    private var showsCurrentProfileImage: Bool {
        selectedProfileImageData != nil || (pet.profileImagePath != nil && !removeProfileImage)
    }

    private var profileImageChange: PetProfileImageChange {
        if let selectedProfileImageData {
            return .replace(selectedProfileImageData)
        }
        if removeProfileImage {
            return .remove
        }
        return .unchanged
    }

    @ViewBuilder
    private var profileImagePreview: some View {
        if let selectedProfileImageData {
            PetAvatarView(pet: nil, size: 88, overrideData: selectedProfileImageData)
        } else if removeProfileImage {
            PetAvatarView(pet: nil, size: 88)
        } else {
            PetAvatarView(pet: pet, size: 88)
        }
    }

    private var profilePhotoEditorRow: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer(minLength: 0)
                profileImagePreview
                Spacer(minLength: 0)
            }

            if showsCurrentProfileImage {
                HStack(spacing: 12) {
                    profilePhotoPickerButton
                        .frame(maxWidth: .infinity)

                    Button {
                        selectedProfilePhotoItem = nil
                        selectedProfileImageData = nil
                        removeProfileImage = true
                    } label: {
                        profilePhotoActionPill(
                            title: "Remove Photo",
                            systemImage: "trash",
                            tint: .red
                        )
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .disabled(isLoadingProfileImage)
                }
            } else {
                HStack {
                    Spacer(minLength: 0)
                    profilePhotoPickerButton
                        .frame(maxWidth: 260)
                    Spacer(minLength: 0)
                }
            }

            if isLoadingProfileImage {
                ProgressView()
                    .progressViewStyle(.circular)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .alignmentGuide(.listRowSeparatorTrailing) { dimensions in
            dimensions[.trailing]
        }
    }

    private var profilePhotoPickerButton: some View {
        PhotosPicker(selection: $selectedProfilePhotoItem, matching: .images) {
            profilePhotoActionPill(
                title: showsCurrentProfileImage ? "Change Photo" : "Add Photo",
                systemImage: "photo.on.rectangle",
                tint: .accentColor
            )
        }
        .buttonStyle(.plain)
        .disabled(isLoadingProfileImage)
    }

    private func profilePhotoActionPill(
        title: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))

            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity, minHeight: 52)
        .padding(.horizontal, 16)
        .background(
            Capsule(style: .continuous)
                .fill(Color.appNeutralPanelBackground)
        )
    }

    private var statusSectionTitle: String {
        switch species {
        case .dog:
            return "Pee & Poo Status Thresholds"
        case .cat:
            return "Litter Status Thresholds"
        case .other:
            return "Status Thresholds"
        }
    }

    private var statusSectionDescription: String {
        switch species {
        case .dog:
            return "Set when each timer changes from green to amber to red. Red can send a notification if that alert is enabled."
        case .cat:
            return "Set when litter-clean status changes from green to amber to red. Notifications stay off in this first version."
        case .other:
            return "No status thresholds available."
        }
    }

    private func thresholdEditor(
        title: String,
        metric: CareMetricKey,
        warningRange: ClosedRange<Int>,
        criticalRange: ClosedRange<Int>,
        step: Int
    ) -> some View {
        let thresholds = currentThresholds(for: metric)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Text(
                    "Amber \(WidgetSupport.elapsedText(fromMinutes: thresholds.warningMinutes)) • " +
                    "Red \(WidgetSupport.elapsedText(fromMinutes: thresholds.criticalMinutes))"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
            }

            thresholdAdjustmentRow(
                title: "Amber after",
                valueText: WidgetSupport.elapsedText(fromMinutes: thresholds.warningMinutes),
                value: thresholds.warningMinutes,
                range: warningRange,
                step: step
            ) { newValue in
                updateThreshold(metric: metric, warning: newValue, critical: nil)
            }

            thresholdAdjustmentRow(
                title: "Red after",
                valueText: WidgetSupport.elapsedText(fromMinutes: thresholds.criticalMinutes),
                value: thresholds.criticalMinutes,
                range: criticalRange,
                step: step
            ) { newValue in
                updateThreshold(metric: metric, warning: nil, critical: newValue)
            }

            if metric != .litterClean {
                Toggle("Red alert notification", isOn: Binding(
                    get: { currentStatusConfig(for: metric).notificationsEnabled },
                    set: { isEnabled in
                        Task {
                            if isEnabled {
                                _ = await appState.requestNotificationAuthorizationIfNeeded()
                            }
                            await appState.updateCareStatusConfig(for: pet.id, metric: metric) { config in
                                config.notificationsEnabled = isEnabled
                            }
                        }
                    }
                ))

                Text(currentStatusConfig(for: metric).notificationsEnabled ? "A notification is sent when this status reaches red." : "Red status still shows in the app, but no notification is sent.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("No notification is sent yet for cat litter tracking.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func loadSelectedProfilePhoto(from item: PhotosPickerItem) {
        isLoadingProfileImage = true
        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    await MainActor.run {
                        appState.errorMessage = "Could not load the selected photo."
                        isLoadingProfileImage = false
                    }
                    return
                }

                await MainActor.run {
                    pendingProfilePhotoCrop = PendingPetProfilePhotoCrop(data: data)
                    isLoadingProfileImage = false
                }
            } catch {
                await MainActor.run {
                    appState.errorMessage = "Could not load the selected photo."
                    isLoadingProfileImage = false
                }
            }
        }
    }

    private func labeledTextFieldRow(
        title: String,
        placeholder: String,
        text: Binding<String>,
        keyboardType: UIKeyboardType = .default
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 16)
            TextField(placeholder, text: text)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.secondary)
                .keyboardType(keyboardType)
        }
    }

    private func thresholdAdjustmentRow(
        title: String,
        valueText: String,
        value: Int,
        range: ClosedRange<Int>,
        step: Int,
        onChange: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(valueText)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            ThresholdStepperControl(
                value: value,
                range: range,
                step: step,
                onChange: onChange
            )
        }
    }

    private func currentThresholds(for metric: CareMetricKey) -> CareStatusThresholds {
        appState.careStatusConfig(for: pet.id, metric: metric).thresholds
    }

    private func currentStatusConfig(for metric: CareMetricKey) -> CareStatusConfig {
        appState.careStatusConfig(for: pet.id, metric: metric)
    }

    private func updateThreshold(metric: CareMetricKey, warning: Int?, critical: Int?) {
        Task {
            await appState.updateCareStatusConfig(for: pet.id, metric: metric) { config in
                var thresholds = config.thresholds
                if let warning {
                    thresholds.warningMinutes = warning
                }
                if let critical {
                    thresholds.criticalMinutes = critical
                }
                let normalized = thresholds.normalized()
                config.warningMinutes = normalized.warningMinutes
                config.criticalMinutes = normalized.criticalMinutes
            }
        }
    }

    private func warningRange(for metric: CareMetricKey) -> ClosedRange<Int> {
        switch metric {
        case .pee:
            return 15...360
        case .poo:
            return 30...720
        case .litterClean:
            return 60...1440
        }
    }

    private func criticalRange(for metric: CareMetricKey) -> ClosedRange<Int> {
        switch metric {
        case .pee:
            return 20...720
        case .poo:
            return 40...1440
        case .litterClean:
            return 120...2880
        }
    }

    private func stepSize(for metric: CareMetricKey) -> Int {
        switch metric {
        case .pee:
            return 5
        case .poo:
            return 10
        case .litterClean:
            return 30
        }
    }

    private func tierLabel(for milestoneDays: Int) -> String {
        switch milestoneDays {
        case 30...:
            return AccidentStreakTier.diamond.displayName
        case 14...:
            return AccidentStreakTier.platinum.displayName
        case 7...:
            return AccidentStreakTier.gold.displayName
        case 3...:
            return AccidentStreakTier.silver.displayName
        case 1...:
            return AccidentStreakTier.bronze.displayName
        default:
            return AccidentStreakTier.starter.displayName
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

private struct ThresholdStepperControl: View {
    let value: Int
    let range: ClosedRange<Int>
    let step: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            button(symbol: "minus") {
                onChange(max(range.lowerBound, value - step))
            }
            .disabled(value <= range.lowerBound)

            Divider()
                .frame(height: 26)

            button(symbol: "plus") {
                onChange(min(range.upperBound, value + step))
            }
            .disabled(value >= range.upperBound)
        }
        .frame(width: 112, height: 44)
        .background(Color(uiColor: .secondarySystemFill))
        .clipShape(Capsule())
    }

    private func button(symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
    }
}

private struct AddPetSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var birthDate = Calendar.current.date(byAdding: .month, value: -3, to: Date()) ?? Date()
    @State private var sex: PetSex = .unknown
    @State private var species: PetSpecies = .dog
    @State private var breed = ""
    @State private var weightKg = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("New Pet") {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                    DatePicker("Birth date", selection: $birthDate, displayedComponents: .date)
                    Picker("Species", selection: $species) {
                        ForEach(PetSpecies.allCases, id: \.self) { value in
                            Text(value.displayName).tag(value)
                        }
                    }
                    Picker("Sex", selection: $sex) {
                        ForEach(PetSex.allCases, id: \.self) { value in
                            Text(value.rawValue.capitalized).tag(value)
                        }
                    }
                    TextField("Breed", text: $breed)
                        .textInputAutocapitalization(.words)
                    TextField("Weight kg (optional)", text: $weightKg)
                        .keyboardType(.decimalPad)
                }
            }
            .navigationTitle("Add New Pet")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            await appState.addPet(
                                name: name.trimmed,
                                birthDate: birthDate,
                                sex: sex,
                                species: species,
                                breed: breed.trimmed,
                                weightKg: Double(weightKg)
                            )
                            dismiss()
                        }
                    }
                    .disabled(name.trimmed.isEmpty || appState.selectedPet == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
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

private struct ExportedFile: Identifiable {
    let id = UUID()
    let url: URL
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
