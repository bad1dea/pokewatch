import SwiftUI
import WidgetKit

/// Game Boy Advance battle colours (Emerald-ish)
private enum GBA {
    static let box = Color(red: 0.97, green: 0.97, blue: 0.85)
    static let boxEdge = Color(red: 0.31, green: 0.41, blue: 0.35)
    static let ink = Color(red: 0.16, green: 0.16, blue: 0.16)
    static let text = Color(red: 0.16, green: 0.22, blue: 0.33)
    static let textEdge = Color(red: 0.85, green: 0.69, blue: 0.31)
    static let platform = Color(red: 0.36, green: 0.55, blue: 0.33)
    static func hp(_ fraction: Double) -> Color {
        fraction > 0.5 ? Color(red: 0.44, green: 0.97, blue: 0.66)
            : fraction > 0.2 ? Color(red: 0.97, green: 0.88, blue: 0.22) : Color(red: 0.97, green: 0.35, blue: 0.22)
    }
}

/// A wild battle: your Pokémon and its HP box facing the wild one and its box, the text box, then the commands.
/// Everything moves on its own except what the turns change (HP bars slide, hits spark, the ball drops).
struct BattleScene: View {
    let state: PetActivityAttributes.ContentState
    let battle: BattleState
    /// Sprite height; the rest follows
    var sprite: CGFloat

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .bottom, spacing: 4) {
                Fighter(size: sprite, hit: battle.phase == .busy && !battle.foeTookHit ? battle.hits : nil) {
                    if battle.phase == .lost {
                        Color.clear.frame(width: sprite, height: sprite)
                    } else {
                        LivePet(state: state, size: sprite)
                    }
                }
                HPBox(name: state.name, level: battle.myLevel, hp: battle.myHP, max: battle.myMax, numbers: true)
                Spacer(minLength: 2)
                HPBox(name: battle.foeName, level: battle.foeLevel, hp: battle.foeHP, max: battle.foeMax, numbers: false)
                Fighter(size: sprite, hit: battle.phase == .busy && battle.foeTookHit ? battle.hits : nil) {
                    if battle.ball || battle.phase == .caught {
                        PokeBall(size: sprite * 0.42, caught: battle.phase == .caught)
                            .frame(height: sprite, alignment: .bottom)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    } else if battle.phase == .won {
                        Color.clear.frame(width: sprite, height: sprite)  // fainted
                    } else {
                        FoeSprite(battle: battle, size: sprite)
                    }
                }
            }

            Text(battle.text)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 6).fill(GBA.text))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(GBA.textEdge, lineWidth: 2))
                .contentTransition(.opacity)

            Commands(battle: battle)
                .padding(.horizontal, 8)  // clear of the island's rounded corners
        }
    }
}

/// A sprite on its grass platform, with a spark when it takes a hit
private struct Fighter<Content: View>: View {
    var size: CGFloat
    /// The hit counter while this side is taking a hit (nil otherwise)
    var hit: Int?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: -size * 0.12) {
            content
                .frame(minWidth: size, minHeight: size, alignment: .bottom)
                .overlay(alignment: .center) {
                    if let hit {
                        Image(systemName: "burst.fill")
                            .font(.system(size: size * 0.45, weight: .black))
                            .foregroundStyle(.yellow)
                            .shadow(color: .orange, radius: 1)
                            .id(hit)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
            Ellipse().fill(GBA.platform).frame(width: size * 1.25, height: size * 0.2)
        }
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
        .frame(width: 96)
        .background(RoundedRectangle(cornerRadius: 6).fill(GBA.box))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(GBA.boxEdge, lineWidth: 1.5))
    }
}

/// FIGHT / BAG / BALL / RUN, or AGAIN / DONE once it's over
private struct Commands: View {
    let battle: BattleState

    var body: some View {
        let items: [(PetAction, String)] = battle.over
            ? [(.battle, "AGAIN"), (.run, "DONE")]
            : [(.fight, "FIGHT"), (.bag, "BAG"), (.ball, "BALL"), (.run, "RUN")]
        HStack(spacing: 5) {
            ForEach(items, id: \.0) { action, label in
                Button(intent: PetActionIntent(action)) {
                    Text(label)
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(GBA.ink)
                        .frame(maxWidth: .infinity, minHeight: 26)
                }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: 5).fill(GBA.box))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(GBA.boxEdge, lineWidth: 1))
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
