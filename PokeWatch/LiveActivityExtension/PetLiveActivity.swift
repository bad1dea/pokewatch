import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PokeWatchLiveActivityBundle: WidgetBundle {
    var body: some Widget { PetLiveActivity() }
}

struct PetLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PetActivityAttributes.self) { context in
            LockScreenPet(state: context.state, dex: context.attributes.dexLabel)
                .activityBackgroundTint(.black)  // solid: the sprite cels are opaque black
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LivePet(state: s, size: 44).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.dexLabel)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(s.name).font(.headline)
                        StatusLine(state: s).font(.caption).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        WalkStrip(state: s, height: 30)
                        CareRow(state: s)
                    }
                }
            } compactLeading: {
                LivePet(state: s, size: 22)
            } compactTrailing: {
                CareRing(state: s, size: 22)
            } minimal: {
                LivePet(state: s, size: 20)
            }
            .keylineTint(.yellow)
        }
    }
}

/// The sprite at whole-pixel sharpness, turned the way it walks
struct PetSprite: View {
    let state: PetActivityAttributes.ContentState
    var size: CGFloat

    var body: some View {
        let data = state.frames.isEmpty ? nil : state.frames[min(state.frame, state.frames.count - 1)]
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.none)
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(x: state.facingLeft ? -1 : 1, y: 1)
            } else {
                Image(systemName: "pawprint.fill")
            }
        }
        .frame(width: size, height: size)
        .opacity(state.sleeping ? 0.75 : 1)
    }
}

/// A strip the Pokémon walks along; each update moves it, animated by the system
struct WalkStrip: View {
    let state: PetActivityAttributes.ContentState
    var height: CGFloat

    var body: some View {
        if !state.sleeping, let font = SpriteFont.font(frames: state.frames, kind: .walk) {
            ZStack(alignment: .bottom) {
                TimerSprite(font: font, anchor: state.anchor, height: height)
                ReactionBadge(symbol: state.reaction, height: height)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
        } else {
            steppedStrip
        }
    }

    private var steppedStrip: some View {
        GeometryReader { geo in
            let travel = max(0, geo.size.width - height)
            ZStack(alignment: .bottomLeading) {
                Capsule().fill(Color.white.opacity(0.08)).frame(height: 3)
                PetSprite(state: state, size: height)
                    .overlay(alignment: .top) {
                        if !state.reaction.isEmpty {
                            Image(systemName: state.reaction)
                                .font(.system(size: height * 0.32, weight: .bold))
                                .foregroundStyle(.pink)
                                .offset(y: -height * 0.38)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .offset(x: travel * state.position)
                    .animation(.easeInOut(duration: 2), value: state.position)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
        }
        .frame(height: height)
    }
}

struct LockScreenPet: View {
    let state: PetActivityAttributes.ContentState
    let dex: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(state.name).font(.headline)
                Spacer()
                CareRing(state: state, size: 24)
                Text(dex).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            WalkStrip(state: state, height: 48)
            StatusLine(state: state).font(.caption).foregroundStyle(.secondary)
            CareRow(state: state)
        }
        .padding(14)
        .foregroundStyle(.white)
    }
}

/// Care meters and the buttons that run `PetActionIntent` (in the app, without opening it)
struct CareRow: View {
    let state: PetActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 10) {
            Meter(symbol: "fork.knife", value: state.full, color: .orange)
            Meter(symbol: "heart.fill", value: state.happy, color: .pink)
            Meter(symbol: "bolt.fill", value: state.energy, color: .yellow)
            Spacer(minLength: 4)
            ForEach([PetAction.feed, .pet, .play, .sleep], id: \.self) { action in
                Button(intent: PetActionIntent(action)) {
                    Image(systemName: action == .sleep && state.sleeping ? "sun.max.fill" : action.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .background(Circle().fill(Color.white.opacity(0.14)))
            }
        }
    }
}

struct Meter: View {
    let symbol: String
    let value: Int
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 9)).foregroundStyle(color)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule().fill(color).frame(width: g.size.width * CGFloat(max(0, min(100, value))) / 100)
                }
            }
            .frame(width: 26, height: 4)
        }
    }
}

/// A system timer drawn in the sprite font (see `SpriteFont`): the system redraws it every second and the digit on
/// top is the next cel, so the Pokémon keeps moving with the app closed. Started ten hours back so the timer always
/// has six digits ("1h:mm:ss") and the seconds digit is the one drawn last. No clipping, masks or truncation: the
/// system hides a live timer that is clipped or does not fit.
struct TimerSprite: View {
    let font: SpriteFont.Built
    let anchor: Date
    var height: CGFloat

    var body: some View {
        Text(anchor.addingTimeInterval(-10 * 3600), style: .timer)
            .font(.custom(font.postScriptName, fixedSize: height))
            .lineLimit(1)
            .frame(width: height * font.aspect, height: height, alignment: .leading)
            .accessibilityHidden(true)
    }
}

/// The Pokémon itself: stepping and turning round while awake, still (and dimmed) while asleep
struct LivePet: View {
    let state: PetActivityAttributes.ContentState
    var size: CGFloat

    var body: some View {
        if !state.sleeping, state.reaction.isEmpty, let font = SpriteFont.font(frames: state.frames, kind: .bob) {
            TimerSprite(font: font, anchor: state.anchor, height: size)
                .frame(width: size, height: size)
        } else {
            PetSprite(state: state, size: size)
                .overlay(alignment: .topTrailing) {
                    if state.sleeping {
                        Image(systemName: "zzz")
                            .font(.system(size: size * 0.35, weight: .bold))
                            .foregroundStyle(.indigo)
                            .offset(x: size * 0.2, y: -size * 0.15)
                    }
                }
        }
    }
}

/// A ring the system drains by itself: the nap running out while asleep, fullness while awake
struct CareRing: View {
    let state: PetActivityAttributes.ContentState
    var size: CGFloat

    var body: some View {
        Group {
            if !state.reaction.isEmpty {
                Image(systemName: state.reaction).foregroundStyle(.pink)
            } else if state.sleeping, let from = state.napFrom, let until = state.napUntil, until > from {
                ProgressView(timerInterval: from...until, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    Image(systemName: "moon.zzz.fill").font(.system(size: size * 0.42)).foregroundStyle(.indigo)
                }
                .progressViewStyle(.circular)
                .tint(.indigo)
            } else if let from = state.fedAt, let until = state.hungryAt, until > Date(), until > from {
                ProgressView(timerInterval: from...until, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    Image(systemName: "fork.knife").font(.system(size: size * 0.4)).foregroundStyle(.orange)
                }
                .progressViewStyle(.circular)
                .tint(.orange)
            } else {
                Image(systemName: "fork.knife.circle.fill").foregroundStyle(.orange)
            }
        }
        .frame(width: size, height: size)
    }
}

/// The line under the name, with a live countdown when there is one to show
struct StatusLine: View {
    let state: PetActivityAttributes.ContentState

    var body: some View {
        if state.sleeping, let until = state.napUntil, until > Date() {
            Text("Napping · wakes in \(Text(timerInterval: Date()...until, countsDown: true))")
        } else if !state.line.isEmpty {
            Text(state.line)
        }
    }
}

struct ReactionBadge: View {
    let symbol: String
    var height: CGFloat

    var body: some View {
        if !symbol.isEmpty {
            Image(systemName: symbol)
                .font(.system(size: height * 0.45, weight: .bold))
                .foregroundStyle(.pink)
                .offset(y: -height * 0.55)
                .transition(.scale.combined(with: .opacity))
        }
    }
}
