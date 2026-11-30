import Foundation

/// A wild battle in the Live Activity, Game Boy Advance style. The app runs the turns (the buttons' intents run in
/// its process) and sends the result; the sprites come from the bundled sprite fonts, so only names and numbers
/// travel in the update.
struct BattleState: Codable, Hashable {
    enum Phase: String, Codable { case choosing, busy, won, lost, caught, fled }

    var foeID: String
    var foeName: String
    /// Bundled sprite font of the wild Pokémon (`SpriteFont.bundled`)
    var foeFont: String?
    var foeLevel: Int
    var foeHP: Int
    var foeMax: Int
    var myLevel: Int
    var myHP: Int
    var myMax: Int
    var potions = 2
    /// The text box ("Wild GENGAR appeared!")
    var text: String
    var phase: Phase = .choosing
    /// Bumped on every hit so the hit spark replays; which side took it
    var hits = 0
    var foeTookHit = false
    /// A Poké Ball on the wild Pokémon (thrown, wobbling, or nil)
    var ball: Bool = false

    var over: Bool { phase == .won || phase == .lost || phase == .caught || phase == .fled }
}
