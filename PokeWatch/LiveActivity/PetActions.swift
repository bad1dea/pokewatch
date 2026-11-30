import AppIntents
import Foundation

/// What you can do with the Pokémon, from the Live Activity's buttons, the app, or Shortcuts
enum PetAction: String, AppEnum, Codable, Sendable {
    case feed, pet, play, sleep
    /// A wild battle: start one, then its four commands
    case battle, fight, ball, bag, run

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Action"
    static let caseDisplayRepresentations: [PetAction: DisplayRepresentation] = [
        .feed: "Feed", .pet: "Pet", .play: "Play", .sleep: "Sleep or wake",
        .battle: "Find a wild Pokémon", .fight: "Fight", .ball: "Throw a Poké Ball", .bag: "Use a Potion", .run: "Run",
    ]

    var title: String {
        switch self {
        case .feed: "Feed"
        case .pet: "Pet"
        case .play: "Play"
        case .sleep: "Sleep"
        case .battle: "Battle"
        case .fight: "FIGHT"
        case .ball: "BALL"
        case .bag: "BAG"
        case .run: "RUN"
        }
    }

    var symbol: String {
        switch self {
        case .feed: "fork.knife"
        case .pet: "heart.fill"
        case .play: "circle.circle.fill"
        case .sleep: "moon.zzz.fill"
        case .battle: "bolt.horizontal.fill"
        case .fight: "burst.fill"
        case .ball: "circle.circle"
        case .bag: "cross.vial.fill"
        case .run: "figure.run"
        }
    }
}

/// The app sets this at launch. A Live Activity button runs its intent in the app's process (launched in the
/// background if needed), so the handler is there; in the widget extension it stays nil.
enum PetActionCenter {
    nonisolated(unsafe) static var handler: (@Sendable (PetAction) async -> Void)?
}

struct PetActionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Care for your Pokémon"
    static let description = IntentDescription("Feed, pet, play with or put your PokéWatch Pokémon to sleep.")

    @Parameter(title: "Action") var action: PetAction

    init() {}
    init(_ action: PetAction) { self.action = action }

    func perform() async throws -> some IntentResult {
        await PetActionCenter.handler?(action)
        return .result()
    }
}
