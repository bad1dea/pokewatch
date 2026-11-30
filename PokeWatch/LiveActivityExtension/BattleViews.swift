import SwiftUI
import WidgetKit

/// Game Boy Advance battle colours (Emerald-ish)
private enum GBA {
    static let box = Color(red: 0.97, green: 0.97, blue: 0.85)
    static let boxEdge = Color(red: 0.31, green: 0.41, blue: 0.35)
    static let ink = Color(red: 0.16, green: 0.16, blue: 0.16)
    static let text = Color(red: 0.16, green: 0.22, blue: 0.33)
    static let textEdge = Color(red: 0.85, green: 0.69, blue: 0.31)
    static let platform = Color(red: 0.42, green: 0.71, blue: 0.33)
    static let platformEdge = Color(red: 0.80, green: 0.66, blue: 0.33)
    static let fight = Color(red: 0.96, green: 0.62, blue: 0.66)
    static let bag = Color(red: 0.89, green: 0.62, blue: 0.22)
    static let ball = Color(red: 0.42, green: 0.74, blue: 0.40)
    static let run = Color(red: 0.36, green: 0.62, blue: 0.86)
    static func hp(_ fraction: Double) -> Color {
        fraction > 0.5 ? Color(red: 0.44, green: 0.97, blue: 0.66)
            : fraction > 0.2 ? Color(red: 0.97, green: 0.88, blue: 0.22) : Color(red: 0.97, green: 0.35, blue: 0.22)
    }
}

/// A wild battle laid out like the Game Boy Advance: the wild Pokémon top right on its grass with its box beside it,
/// yours bottom left with its box beside it, then the text box beside the 2x2 commands.
/// Everything moves on its own except what the turns change (HP bars slide, hits spark, the ball drops).
struct BattleScene: View {
    let state: PetActivityAttributes.ContentState
    let battle: BattleState
    /// Sprite height; the rest follows
    var sprite: CGFloat

    var body: some View {
        VStack(spacing: 4) {
            // The field, on a diagonal: wild one and its box top right, yours and its box bottom left.
            // The rows overlap in height but never in width, so nothing covers anything.
            // It stays black: the sprite fonts draw on black cels (that is what hides the other frames).
            VStack(spacing: -sprite * 0.55) {
                HStack(alignment: .center, spacing: 4) {
                    Spacer(minLength: 0)
                    HPBox(name: battle.foeName, level: battle.foeLevel, hp: battle.foeHP, max: battle.foeMax, numbers: false)
                    Fighter(size: sprite, hit: battle.phase == .busy && battle.foeTookHit ? battle.hits : nil) {
                        if battle.ball || battle.phase == .caught {
                            PokeBall(size: sprite * 0.42, caught: battle.phase == .caught)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        } else if battle.phase == .won {
                            Color.clear.frame(width: sprite, height: sprite)  // fainted
                        } else {
                            FoeSprite(battle: battle, size: sprite)
                        }
                    }
                    .padding(.trailing, 6)
                }
                HStack(alignment: .center, spacing: 4) {
                    Fighter(size: sprite, hit: battle.phase == .busy && !battle.foeTookHit ? battle.hits : nil) {
                        if battle.phase == .lost {
                            Color.clear.frame(width: sprite, height: sprite)
                        } else {
                            LivePet(state: state, size: sprite)
                        }
                    }
                    .padding(.leading, 6)
                    HPBox(name: state.name, level: battle.myLevel, hp: battle.myHP, max: battle.myMax, numbers: true)
                    Spacer(minLength: 0)
                }
            }

            HStack(spacing: 4) {
                Text(battle.text)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(GBA.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.horizontal, 7)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.white))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(GBA.textEdge, lineWidth: 2))
                    .contentTransition(.opacity)
                Commands(battle: battle)
                    .frame(width: 128)
            }
            .frame(height: 40)
            .padding(.horizontal, 6)  // clear of the island's rounded corners
        }
    }
}

/// A sprite standing on its grass platform: the platform underneath, the sprite over it, the spark over both
private struct Fighter<Content: View>: View {
    var size: CGFloat
    /// The hit counter while this side is taking a hit (nil otherwise)
    var hit: Int?
    @ViewBuilder var content: Content

    var body: some View {
        ZStack(alignment: .bottom) {
            Ellipse().fill(GBA.platform)
                .overlay(Ellipse().stroke(GBA.platformEdge, lineWidth: 1.5))
                .frame(width: size * 1.3, height: size * 0.26)
            content
                .frame(minWidth: size, minHeight: size, alignment: .bottom)
                .padding(.bottom, size * 0.13)
            if let hit {
                Image(systemName: "burst.fill")
                    .font(.system(size: size * 0.45, weight: .black))
                    .foregroundStyle(.yellow)
                    .shadow(color: .orange, radius: 1)
                    .frame(height: size, alignment: .center)
                    .padding(.bottom, size * 0.13)
                    .id(hit)
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
            }
        }
        .frame(width: size * 1.3)
    }
}

/// The wild Pokémon, stepping on its bundled font (a question mark if it has none)
struct FoeSprite: View {
    let battle: BattleState
    var size: CGFloat

    var body: some View {
        if let key = battle.foeFont, let font = SpriteFont.bundled(key: key, kind: .bob) {
            TimerSprite(font: font, anchor: Date(timeIntervalSince1970: 0), height: size)
        } else {
            Image(systemName: "questionmark")
                .font(.system(size: size * 0.6, weight: .black))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: size, height: size)
        }
    }
}

/// Name, level and HP bar in the cream Game Boy box (yours also shows the numbers)
private struct HPBox: View {
    let name: String
    let level: Int
    let hp: Int
    let max: Int
    let numbers: Bool

    var body: some View {
        let fraction = Double(hp) / Double(Swift.max(1, max))
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(name.uppercased()).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 2)
                Text("Lv\(level)")
            }
            .font(.system(size: 10, weight: .heavy, design: .rounded))
            .foregroundStyle(GBA.ink)
            HStack(spacing: 3) {
                Text("HP").font(.system(size: 7, weight: .black)).foregroundStyle(.orange)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(GBA.ink.opacity(0.8))
                        Capsule().fill(GBA.hp(fraction))
                            .frame(width: g.size.width * fraction)
                            .animation(.easeOut(duration: 1.2), value: hp)
                    }
                }
                .frame(height: 5)
            }
            if numbers {
                Text("\(hp)/\(max)")
                    .font(.system(size: 9, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(GBA.ink)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .contentTransition(.numericText(value: Double(hp)))
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .frame(width: 92)
        .background(RoundedRectangle(cornerRadius: 6).fill(GBA.box))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(GBA.boxEdge, lineWidth: 1.5))
    }
}

/// FIGHT / BAG over BALL / RUN in their Game Boy colours, or AGAIN over DONE once it's over
private struct Commands: View {
    let battle: BattleState

    var body: some View {
        let rows: [[(PetAction, String, Color)]] = battle.over
            ? [[(.battle, "AGAIN", GBA.fight)], [(.run, "DONE", GBA.run)]]
            : [[(.fight, "FIGHT", GBA.fight), (.bag, "BAG", GBA.bag)], [(.ball, "BALL", GBA.ball), (.run, "RUN", GBA.run)]]
        VStack(spacing: 4) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 4) {
                    ForEach(rows[r], id: \.0) { action, label, colour in
                        Button(intent: PetActionIntent(action)) {
                            Text(label)
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .shadow(color: GBA.ink.opacity(0.6), radius: 0, x: 1, y: 1)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(.plain)
                        .background(RoundedRectangle(cornerRadius: 6).fill(colour))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(GBA.ink.opacity(0.5), lineWidth: 1))
                    }
                }
            }
        }
        .opacity(battle.phase == .busy ? 0.5 : 1)
    }
}

/// A Poké Ball, drawn (red over white with the black band); stars once caught
private struct PokeBall: View {
    var size: CGFloat
    var caught: Bool

    var body: some View {
        ZStack {
            Circle().fill(.white)
            Circle().trim(from: 0.5, to: 1).fill(.red)
            Rectangle().fill(.black).frame(height: size * 0.1)
            Circle().fill(.white).frame(width: size * 0.32).overlay(Circle().stroke(.black, lineWidth: size * 0.07))
            Circle().stroke(.black, lineWidth: size * 0.07)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) {
            if caught {
                Image(systemName: "sparkles").font(.system(size: size * 0.6)).foregroundStyle(.yellow)
                    .offset(x: size * 0.5, y: -size * 0.4)
            }
        }
    }
}
