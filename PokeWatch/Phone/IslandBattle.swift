import Foundation

/// The rules of the Live Activity's wild battles: Game Boy style turns, a small type chart, Poké Balls and Potions.
/// Each command returns the screens to show one after another (your move, then the wild Pokémon's).
enum IslandBattle {
    struct Fighter {
        var id: String
        var name: String
        var types: [String]
        var legendary = false
    }

    static let levelKey = "battleLevel"
    static let caughtKey = "battleCaught"
    static var level: Int { max(5, UserDefaults.standard.integer(forKey: levelKey)) }
    static var caught: [String] { UserDefaults.standard.stringArray(forKey: caughtKey) ?? [] }

    static func fighter(_ id: String) -> Fighter {
        let c = CharacterRegistry.shared.character(id)
        let e = CharacterRegistry.shared.entry(id)
        return Fighter(id: id, name: c.name, types: e?.types ?? [c.type.lowercased()],
                       legendary: (e?.legendary ?? false) || (e?.mythical ?? false))
    }

    /// A random wild Pokémon that has art in the chosen look
    static func wild(style: SpriteStyle, avoiding id: String) -> CharacterDefinition? {
        let registry = CharacterRegistry.shared
        let pool = registry.characters.filter { $0.id != id && registry.isAvailable($0.id, in: style) }
        // Legendaries turn up rarely
        let common = pool.filter { !((registry.entry($0.id)?.legendary ?? false) || (registry.entry($0.id)?.mythical ?? false)) }
        return (Int.random(in: 0..<20) == 0 ? pool : common).randomElement() ?? pool.randomElement()
    }

    static func maxHP(level: Int) -> Int { 18 + level * 2 }

    static func start(me: Fighter, foe: Fighter, foeFont: String?) -> BattleState {
        let my = level
        let theirs = max(2, my + Int.random(in: -3...2))
        return BattleState(foeID: foe.id, foeName: foe.name, foeFont: foeFont, foeLevel: theirs,
                           foeHP: maxHP(level: theirs), foeMax: maxHP(level: theirs),
                           myLevel: my, myHP: maxHP(level: my), myMax: maxHP(level: my),
                           text: "Wild \(foe.name.uppercased()) appeared!")
    }

    /// The screens for one command; the last one is where the battle rests
    static func turn(_ action: PetAction, _ start: BattleState, me: Fighter, foe: Fighter) -> [BattleState] {
        var b = start
        var screens: [BattleState] = []
        func show() { screens.append(b) }
        b.ball = false

        switch action {
        case .fight:
            attack(&b, attacker: me, defender: foe, foeTakes: true)
            show()
            if b.foeHP == 0 {
                b.phase = .won
                b.text = "Wild \(foe.name.uppercased()) fainted! \(me.name.uppercased()) grew stronger!"
                UserDefaults.standard.set(min(100, level + 1), forKey: levelKey)
                show()
                return screens
            }
        case .ball:
            b.ball = true
            b.text = "You threw a POKé BALL!"
            show()
            let health = Double(b.foeHP) / Double(max(1, b.foeMax))
            var chance = 0.25 + 0.6 * (1 - health)
            if foe.legendary { chance /= 2 }
            if Double.random(in: 0..<1) < chance {
                b.phase = .caught
                b.text = "Gotcha! \(foe.name.uppercased()) was caught!"
                var list = caught
                if !list.contains(foe.id) { list.append(foe.id) }
                UserDefaults.standard.set(list, forKey: caughtKey)
                UserDefaults.standard.set(min(100, level + 1), forKey: levelKey)
                show()
                return screens
            }
            b.ball = false
            b.text = ["Oh no! It broke free!", "Aww! It appeared to be caught!", "Argh! Almost had it!"].randomElement()!
            show()
        case .bag:
            guard b.potions > 0 else {
                b.text = "No POTIONS left!"
                show()
                return screens
            }
            b.potions -= 1
            let healed = min(b.myMax - b.myHP, 20)
            b.myHP += healed
            b.text = "Used a POTION! \(me.name.uppercased()) got \(healed) HP back."
            show()
        case .run:
            if Double.random(in: 0..<1) < 0.9 {
                b.phase = .fled
                b.text = "Got away safely!"
                show()
                return screens
            }
            b.text = "Can't escape!"
            show()
        default:
            return [b]
        }

        // The wild Pokémon's turn
        attack(&b, attacker: foe, defender: me, foeTakes: false, wild: true)
        show()
        if b.myHP == 0 {
            b.phase = .lost
            b.text = "\(me.name.uppercased()) fainted! You hurried away…"
            show()
        } else {
            b.phase = .choosing
            b.text = "What will \(me.name.uppercased()) do?"
            show()
        }
        return screens
    }

    private static func attack(_ b: inout BattleState, attacker: Fighter, defender: Fighter, foeTakes: Bool, wild: Bool = false) {
        let level = foeTakes ? b.myLevel : b.foeLevel
        let type = attacker.types.first ?? "normal"
        var damage = 3 + level / 3 + Int.random(in: 0...3)
        let strong = defender.types.contains { superEffective[type]?.contains($0) ?? false }
        if strong { damage *= 2 }
        let crit = Int.random(in: 0..<16) == 0
        if crit { damage = damage * 3 / 2 }
        if foeTakes { b.foeHP = max(0, b.foeHP - damage) } else { b.myHP = max(0, b.myHP - damage) }
        b.hits += 1
        b.foeTookHit = foeTakes
        b.phase = .busy
        var line = "\(wild ? "Wild " : "")\(attacker.name.uppercased()) used \(move(type))!"
        if crit { line += " A critical hit!" }
        if strong { line += " It's super effective!" }
        b.text = line
    }

    static func move(_ type: String) -> String {
        [
            "fire": "EMBER", "water": "WATER GUN", "grass": "VINE WHIP", "electric": "THUNDERSHOCK",
            "ghost": "SHADOW BALL", "psychic": "CONFUSION", "fighting": "KARATE CHOP", "ground": "MUD-SLAP",
            "rock": "ROCK THROW", "ice": "POWDER SNOW", "dragon": "DRAGON RAGE", "dark": "BITE", "fairy": "FAIRY WIND",
            "bug": "BUG BITE", "flying": "GUST", "poison": "POISON STING", "steel": "METAL CLAW",
        ][type] ?? "TACKLE"
    }

    static let superEffective: [String: Set<String>] = [
        "fire": ["grass", "ice", "bug", "steel"], "water": ["fire", "ground", "rock"],
        "grass": ["water", "ground", "rock"], "electric": ["water", "flying"],
        "ground": ["electric", "fire", "rock", "poison", "steel"], "rock": ["fire", "ice", "flying", "bug"],
        "fighting": ["normal", "ice", "rock", "dark", "steel"], "psychic": ["fighting", "poison"],
        "ghost": ["ghost", "psychic"], "dark": ["ghost", "psychic"], "ice": ["grass", "ground", "flying", "dragon"],
        "dragon": ["dragon"], "fairy": ["fighting", "dragon", "dark"], "bug": ["grass", "psychic", "dark"],
        "flying": ["grass", "fighting", "bug"], "poison": ["grass", "fairy"], "steel": ["ice", "rock", "fairy"],
    ]
}
