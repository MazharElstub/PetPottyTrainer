import AppIntents
import Foundation
import WidgetKit

protocol WidgetPetSelectionProviding {
    var petIdentifier: String? { get }
    var widgetSpecies: PetSpecies { get }
}

struct DogPetEntity: AppEntity, Identifiable, Hashable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Dog")
    static let defaultQuery = DogPetEntityQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct CatPetEntity: AppEntity, Identifiable, Hashable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Cat")
    static let defaultQuery = CatPetEntityQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct DogPetEntityQuery: EntityQuery {
    func entities(for identifiers: [DogPetEntity.ID]) async throws -> [DogPetEntity] {
        try await dogEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [DogPetEntity] {
        try await dogEntities()
    }

    func defaultResult() async -> DogPetEntity? {
        do {
            return try await suggestedEntities().first
        } catch {
            return nil
        }
    }

    private func dogEntities() async throws -> [DogPetEntity] {
        let pets = try await PetLocalStore.shared.pets(activeOnly: true)
        return pets
            .filter { $0.species == .dog }
            .map { DogPetEntity(id: $0.id.uuidString, name: $0.name) }
    }
}

struct CatPetEntityQuery: EntityQuery {
    func entities(for identifiers: [CatPetEntity.ID]) async throws -> [CatPetEntity] {
        try await catEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [CatPetEntity] {
        try await catEntities()
    }

    func defaultResult() async -> CatPetEntity? {
        do {
            return try await suggestedEntities().first
        } catch {
            return nil
        }
    }

    private func catEntities() async throws -> [CatPetEntity] {
        let pets = try await PetLocalStore.shared.pets(activeOnly: true)
        return pets
            .filter { $0.species == .cat }
            .map { CatPetEntity(id: $0.id.uuidString, name: $0.name) }
    }
}

struct DogWidgetSelectionIntent: WidgetConfigurationIntent, WidgetPetSelectionProviding {
    static let title: LocalizedStringResource = "Choose Dog"
    static let description = IntentDescription("Configure which dog this widget shows.")

    @Parameter(title: "Dog")
    var pet: DogPetEntity?

    var petIdentifier: String? { pet?.id }
    var widgetSpecies: PetSpecies { .dog }

    init() {}

    init(pet: DogPetEntity?) {
        self.pet = pet
    }
}

struct CatWidgetSelectionIntent: WidgetConfigurationIntent, WidgetPetSelectionProviding {
    static let title: LocalizedStringResource = "Choose Cat"
    static let description = IntentDescription("Configure which cat this widget shows.")

    @Parameter(title: "Cat")
    var pet: CatPetEntity?

    var petIdentifier: String? { pet?.id }
    var widgetSpecies: PetSpecies { .cat }

    init() {}

    init(pet: CatPetEntity?) {
        self.pet = pet
    }
}

enum PottyIntentType: String, CaseIterable, AppEnum {
    case pee
    case poo
    case accident
    case litterClean

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Potty Type")
    static let caseDisplayRepresentations: [PottyIntentType: DisplayRepresentation] = [
        .pee: DisplayRepresentation(title: "Pee"),
        .poo: DisplayRepresentation(title: "Poo"),
        .accident: DisplayRepresentation(title: "Accident"),
        .litterClean: DisplayRepresentation(title: "Litter Clean")
    ]

    var asDomainType: CareEventType {
        switch self {
        case .pee:
            return .pee
        case .poo:
            return .poo
        case .accident:
            return .accident
        case .litterClean:
            return .litterClean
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
        let widgetDefaultPetID = AppConstants.sharedDefaults
            .string(forKey: AppConstants.widgetDefaultPetKey(userID: snapshot.user?.id))
            .flatMap(UUID.init(uuidString:))

        guard let user = snapshot.user else {
            return .result(dialog: "Open the app to sign in before logging from the widget.")
        }

        let pet: PetProfile?
        if let petID, let uuid = UUID(uuidString: petID) {
            pet = snapshot.pets.first(where: { $0.id == uuid && $0.isActive })
        } else if let widgetDefaultPetID {
            pet = snapshot.pets.first(where: { $0.id == widgetDefaultPetID && $0.isActive })
        } else if let selectedPetID = snapshot.selectedPetID {
            pet = snapshot.pets.first(where: { $0.id == selectedPetID && $0.isActive })
        } else {
            pet = snapshot.pets.first(where: \.isActive)
        }

        guard let pet else {
            return .result(dialog: "No pet profile found. Add a pet in the app first.")
        }

        guard pet.careCapabilities.quickLogTypes.contains(type.asDomainType) else {
            return .result(dialog: "\(pet.name) does not support that event type.")
        }

        let input = CareEventInput(
            petID: pet.id,
            householdID: pet.householdID,
            eventType: type.asDomainType,
            occurredAt: .now,
            source: .widget,
            note: ""
        )

        _ = try await store.logEvent(input: input, userID: user.id)

        WidgetCenter.shared.reloadAllTimelines()

        return .result(dialog: "Logged \(type.asDomainType.displayName.lowercased()) for \(pet.name).")
    }
}
