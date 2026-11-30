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
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PetSprite(state: s, size: 44).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.dexLabel)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(s.name).font(.headline)
                        if !s.line.isEmpty { Text(s.line).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        WalkStrip(state: s, height: 30)
                        CareRow(state: s)
                    }
                }
            } compactLeading: {
                PetSprite(state: s, size: 22)
            } compactTrailing: {
                Image(systemName: s.sleeping ? "moon.zzz.fill" : "sparkles")
                    .foregroundStyle(s.sleeping ? .indigo : .yellow)
            } minimal: {
                PetSprite(state: s, size: 20)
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
                if state.sleeping { Image(systemName: "moon.zzz.fill").foregroundStyle(.indigo) }
                Text(dex).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            WalkStrip(state: state, height: 48)
            if !state.line.isEmpty {
                Text(state.line).font(.caption).foregroundStyle(.secondary)
            }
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
