import ActivityKit
import Foundation

/// The Pokémon living in the Dynamic Island and on the Lock Screen. ActivityKit caps an update at 4 KB,
/// so the sprite travels inside it as one or two tiny PNG frames (see `PetSpriteEncoder`).
struct PetActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var name: String
        /// One or two small PNG frames of the sprite
        var frames: [Data]
        var frame: Int = 0
        /// Where it stands on the Lock Screen strip, 0 (left) to 1 (right)
        var position: Double = 0.5
        var facingLeft = false
        var sleeping = false
        /// A short line ("Napping", "Out for a walk")
        var line: String = ""
        /// Care, 0…100: fed, happy, rested
        var full: Int = 80
        var happy: Int = 80
        var energy: Int = 80
        /// A symbol over its head after you do something (heart, food, ball), empty for none
        var reaction: String = ""
        /// The Pokémon and the look chosen in the app (for battles started while the app isn't open)
        var petID: String = ""
        var petStyle: String = ""
        /// A wild battle in progress (nil when there isn't one)
        var battle: BattleState?
        /// Which bundled sprite font to step with (`gen3/pikachu/normal`), nil to show the still frame
        var fontKey: String?
        /// Start of the sprite timer: the system ticks it every second and the sprite font turns ticks into steps
        var anchor = Date()
        /// Fed until hungry: a ring the system drains by itself
        var fedAt: Date?
        var hungryAt: Date?
        /// Asleep from…until: the same, for a nap
        var napFrom: Date?
        var napUntil: Date?
    }

    var dexLabel: String
}
