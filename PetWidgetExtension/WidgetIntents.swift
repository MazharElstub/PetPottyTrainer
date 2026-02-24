import AppIntents
import Foundation
import WidgetKit

struct PetEntity: AppEntity, Identifiable, Hashable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Pet")
    static let defaultQuery = PetEntityQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct PetEntityQuery: EntityQuery {
    func entities(for identifiers: [PetEntity.ID]) async throws -> [PetEntity] {
        let pets = try await PetLocalStore.shared.pets(activeOnly: true)
        return pets
            .map { PetEntity(id: $0.id.uuidString, name: $0.name) }
            .filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [PetEntity] {
        let pets = try await PetLocalStore.shared.pets(activeOnly: true)
        return pets.map { PetEntity(id: $0.id.uuidString, name: $0.name) }
    }

    func defaultResult() async -> PetEntity? {
        do {
            return try await suggestedEntities().first
        } catch {
            return nil
        }
    }
}

struct PetWidgetSelectionIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Pet"
    static let description = IntentDescription("Configure which pet this widget logs events for.")

    @Parameter(title: "Pet")
    var pet: PetEntity?

    init() {}

    init(pet: PetEntity?) {
        self.pet = pet
    }
}

enum PottyIntentType: String, CaseIterable, AppEnum {
    case pee
    case poo

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Potty Type")
    static let caseDisplayRepresentations: [PottyIntentType: DisplayRepresentation] = [
        .pee: DisplayRepresentation(title: "Pee"),
        .poo: DisplayRepresentation(title: "Poo")
    ]

    var asDomainType: PottyEventType {
        switch self {
        case .pee:
            return .pee
        case .poo:
            return .poo
        }
    }
}

struct LogPottyIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Potty"
    static let description = IntentDescription("Log a potty event from the widget.")
    static let openAppWhenRun = false

    @Parameter(title: "Type")
    var type: PottyIntentType

    @Parameter(title: "Pet ID")
    var petID: String?

    init() {}

    init(type: PottyIntentType, petID: String?) {
        self.type = type
        self.petID = petID
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = PetLocalStore.shared
        let snapshot = try await store.snapshot()

        guard let user = snapshot.user else {
            return .result(dialog: "Open the app to sign in before logging from the widget.")
        }

        let pet: PetProfile?
        if let petID, let uuid = UUID(uuidString: petID) {
            pet = snapshot.pets.first(where: { $0.id == uuid && $0.isActive })
        } else if let selectedPetID = snapshot.selectedPetID {
            pet = snapshot.pets.first(where: { $0.id == selectedPetID && $0.isActive })
        } else {
            pet = snapshot.pets.first(where: \.isActive)
        }

        guard let pet else {
            return .result(dialog: "No pet profile found. Add a pet in the app first.")
        }

        let input = PottyEventInput(
            petID: pet.id,
            householdID: pet.householdID,
            eventType: type.asDomainType,
            occurredAt: .now,
            source: .widget,
            note: ""
        )

        _ = try await store.logEvent(input: input, userID: user.id)

        WidgetCenter.shared.reloadAllTimelines()

        return .result(dialog: "Logged \(type.rawValue) for \(pet.name).")
    }
}
