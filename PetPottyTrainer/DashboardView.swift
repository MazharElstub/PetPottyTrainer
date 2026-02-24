import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let pet = appState.selectedPet {
                    header(pet)
                }

                summaryCards

                HStack(spacing: 12) {
                    quickLogButton(title: "Log Pee", symbol: "drop.fill", type: .pee, tint: .blue)
                    quickLogButton(title: "Log Poo", symbol: "leaf.fill", type: .poo, tint: .brown)
                    quickLogButton(title: "Accident", symbol: "exclamationmark.triangle.fill", type: .accident, tint: .red)
                }

                if let snapshot = appState.dashboard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Today")
                            .font(.headline)
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Pee: \(snapshot.todayCounts.pee)")
                                Text("Poo: \(snapshot.todayCounts.poo)")
                                Text("Accidents: \(snapshot.todayCounts.accident)")
                            }
                            Spacer()
                            if let nextReminderAt = snapshot.nextReminderAt {
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text("Next reminder")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(nextReminderAt, style: .time)
                                        .font(.headline)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(uiColor: .secondarySystemBackground)))
                }
            }
            .padding(16)
        }
        .navigationTitle("Potty Dashboard")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if appState.isSyncing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button {
                        Task { await appState.syncNow() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                petMenu
            }
        }
    }

    private var summaryCards: some View {
        let peeText = appState.dashboard?.minutesSinceLastPee.map { "\($0)" } ?? "--"
        let pooText = appState.dashboard?.minutesSinceLastPoo.map { "\($0)" } ?? "--"

        return VStack(spacing: 10) {
            MetricCard(title: "Minutes Since Last Pee", value: peeText, subtitle: "Tap widget or button to log quickly", color: .blue)
            MetricCard(title: "Minutes Since Last Poo", value: pooText, subtitle: "Keep intervals predictable", color: .brown)
        }
    }

    private func quickLogButton(title: String, symbol: String, type: PottyEventType, tint: Color) -> some View {
        Button {
            Task { await appState.logEvent(type: type) }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.headline)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .foregroundStyle(.white)
            .background(tint)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    @ViewBuilder
    private var petMenu: some View {
        Menu {
            ForEach(appState.pets, id: \.id) { pet in
                Button {
                    Task { await appState.selectPet(pet) }
                } label: {
                    if pet.id == appState.selectedPet?.id {
                        Label(pet.name, systemImage: "checkmark")
                    } else {
                        Text(pet.name)
                    }
                }
            }
        } label: {
            if let pet = appState.selectedPet {
                Label(pet.name, systemImage: "pawprint.fill")
            } else {
                Label("No Pet", systemImage: "pawprint")
            }
        }
    }

    private func header(_ pet: PetProfile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(pet.name)
                .font(.largeTitle.weight(.bold))
            Text("Approx. \(pet.ageMonthsApprox) months old")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
