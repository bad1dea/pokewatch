import ActivityKit
import CoreGraphics
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Shrinks a sprite frame to fit inside an ActivityKit update (4 KB for the whole state, and the frames go in
/// as base64): halves it, whole pixels only, until the PNG is small enough.
enum PetSpriteEncoder {
    static func png(_ image: CGImage, maxBytes: Int) -> Data? {
        var current = image
        for _ in 0..<4 {
            if let data = encode(current), data.count <= maxBytes { return data }
            guard current.width > 24, let half = scaled(current, by: 0.5) else { break }
            current = half
        }
        return encode(current).flatMap { $0.count <= maxBytes ? $0 : nil }
    }

    private static func encode(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    private static func scaled(_ image: CGImage, by k: CGFloat) -> CGImage? {
        let w = max(1, Int(CGFloat(image.width) * k)), h = max(1, Int(CGFloat(image.height) * k))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// The bundled sprite font closest to the chosen look (same style first, then the usual fallbacks)
    static func fontKey(for character: CharacterDefinition, art: ArtChoice) -> String? {
        guard let dir = Bundle.main.builtInPlugInsURL?
            .appendingPathComponent("PokeWatchLiveActivity.appex/\(SpriteFont.folder)", isDirectory: true) else { return nil }
        func key(_ s: SpriteStyle, _ shiny: Bool) -> String { "\(s.rawValue)/\(character.id)/\(shiny ? "shiny" : "normal")" }
        let found = SpriteFiles.resolve(id: character.id, style: art.style, shiny: art.shiny) { _, s, shiny in
            FileManager.default.fileExists(atPath: dir.appendingPathComponent(SpriteFont.fileName(key: key(s, shiny), kind: .bob)).path)
        }
        return found.map { key($0.0, $0.1) }
    }

    /// One or two frames of the current Pokémon in the chosen style (a step apart, so it looks like walking)
    static func frames(for character: CharacterDefinition, art: ArtChoice) -> [Data] {
        var images: [CGImage] = []
        if let clip = SpriteLibrary.shared.clip(for: character.id, style: art.style, shiny: art.shiny) {
            images.append(clip.frame(0))
            if clip.frameCount > 2 { images.append(clip.frame(clip.frameCount / 2)) }
        } else if let still = StillCache.image(id: character.id, style: art.style, shiny: art.shiny) {
            images.append(still)
        } else if let drawn = SpriteRasterizer.shared.image(for: character) {
            images.append(drawn)
        }
        // The whole update must stay under 4 KB with the frames in base64
        let two = images.compactMap { png($0, maxBytes: 1000) }
        if two.count == 2 { return two }
        return images.first.flatMap { png($0, maxBytes: 1900) }.map { [$0] } ?? []
    }
}

/// Care that wears off over time: fed lasts about eight hours, a pat or a game about six; playing tires it out
/// and rest brings energy back. Only timestamps are stored, the levels are worked out when asked.
struct PetCare {
    private static let d = UserDefaults.standard
    private static func hours(since key: String, default fallback: Double) -> Double {
        let t = d.double(forKey: key)
        return t == 0 ? fallback : max(0, (Date().timeIntervalSince1970 - t) / 3600)
    }
    private static func stamp(_ key: String) { d.set(Date().timeIntervalSince1970, forKey: key) }

    static var full: Int { clamp(100 - hours(since: "careFed", default: 3) * 12) }
    static var happy: Int { clamp(100 - min(hours(since: "carePet", default: 3), hours(since: "carePlayed", default: 3)) * 16) }
    static var energy: Int {
        let base = d.object(forKey: "careEnergy") as? Double ?? 80
        return clamp(base + hours(since: "careEnergyAt", default: 0) * (sleeping ? 30 : 12))
    }
    /// Asleep: put to bed by hand, or at night unless woken
    static var sleeping: Bool {
        if let until = d.object(forKey: "careNapUntil") as? Double, until > Date().timeIntervalSince1970 { return true }
        if let woke = d.object(forKey: "careWokeUntil") as? Double, woke > Date().timeIntervalSince1970 { return false }
        let hour = Calendar.current.component(.hour, from: Date())
        return hour >= 22 || hour < 7
    }

    /// When it was last fed and when it turns hungry (fullness under 25)
    static var hungerWindow: (from: Date, until: Date) {
        let fed = Date().addingTimeInterval(-hours(since: "careFed", default: 3) * 3600)
        return (fed, fed.addingTimeInterval(75.0 / 12 * 3600))
    }
    /// The current nap, put to bed by hand or the night (nil when awake)
    static var napWindow: (from: Date, until: Date)? {
        guard sleeping else { return nil }
        if let until = d.object(forKey: "careNapUntil") as? Double, until > Date().timeIntervalSince1970 {
            let end = Date(timeIntervalSince1970: until)
            return (end.addingTimeInterval(-2 * 3600), end)
        }
        let cal = Calendar.current
        let now = Date()
        let start = cal.date(bySettingHour: 22, minute: 0, second: 0, of: cal.component(.hour, from: now) < 7 ? now.addingTimeInterval(-86400) : now)!
        let end = cal.date(bySettingHour: 7, minute: 0, second: 0, of: start.addingTimeInterval(86400))!
        return (start, end)
    }

    static func feed() { stamp("careFed") }
    static func pet() { stamp("carePet") }
    static func play() {
        stamp("carePlayed")
        setEnergy(Double(energy) - 25)
    }
    static func toggleSleep() {
        setEnergy(Double(energy))
        let now = Date().timeIntervalSince1970
        if sleeping {
            d.removeObject(forKey: "careNapUntil")
            d.set(now + 3 * 3600, forKey: "careWokeUntil")
        } else {
            d.removeObject(forKey: "careWokeUntil")
            d.set(now + 2 * 3600, forKey: "careNapUntil")
        }
    }
    private static func setEnergy(_ value: Double) {
        d.set(Double(clamp(value)), forKey: "careEnergy")
        stamp("careEnergyAt")
    }
    private static func clamp(_ v: Double) -> Int { Int(max(0, min(100, v)).rounded()) }
}

/// Runs the Live Activity: starts it when switched on, walks the Pokémon a step every few seconds while the
/// app is open (each step is an animated update), and leaves it standing when the app goes to the background.
/// The system ends an activity after eight hours; opening the app starts it again.
@MainActor @Observable
final class IslandPet {
    static let shared = IslandPet()
    static let liveKey = "islandLiveActivity"
    static let walkerKey = "islandWalker"

    private(set) var running = false
    /// The symbol over the Pokémon's head right now (also shown by the in-app walker)
    private(set) var reaction = ""
    private var reactionUntil = Date.distantPast
    private var activity: Activity<PetActivityAttributes>?
    private var timer: Timer?
    private var state: PetActivityAttributes.ContentState?
    private var characterID = ""

    var available: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }
    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.liveKey) }

    /// Call on launch, on scene changes and when the Pokémon or its look changes
    func refresh(character: CharacterDefinition, art: ArtChoice, active: Bool) {
        activity = activity ?? Activity<PetActivityAttributes>.activities.first
        guard enabled, available else { stop(); return }
        let key = "\(character.id)/\(art.style.rawValue)/\(art.shiny)"
        if state == nil || key != characterID {
            characterID = key
            state = PetActivityAttributes.ContentState(name: character.name,
                                                      frames: PetSpriteEncoder.frames(for: character, art: art),
                                                      petID: character.id, petStyle: art.style.rawValue,
                                                      fontKey: PetSpriteEncoder.fontKey(for: character, art: art))
        }
        applyTimeOfDay()
        if activity == nil || activity?.activityState == .ended || activity?.activityState == .dismissed {
            start(dex: character.dexLabel)
        } else {
            push()
        }
        running = activity != nil
        timer?.invalidate()
        timer = nil
        if active {
            timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
                Task { @MainActor in IslandPet.shared.step() }
            }
        } else {
            // Read first: `state?.line = <reads state>` overlaps two accesses to `state` and aborts at runtime
            let line = state?.sleeping == true ? "Napping" : "Waiting for you"
            state?.line = line
            push()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        let ending = Activity<PetActivityAttributes>.activities
        activity = nil
        running = false
        Task { for a in ending { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    private func start(dex: String) {
        guard let state else { return }
        do {
            activity = try Activity.request(attributes: PetActivityAttributes(dexLabel: dex),
                                            content: ActivityContent(state: state, staleDate: nil), pushType: nil)
        } catch {
            activity = nil
        }
    }

    private func applyTimeOfDay() {
        let night = PetCare.sleeping
        state?.sleeping = night
        if night { state?.line = "Napping" }
        state?.full = PetCare.full
        state?.happy = PetCare.happy
        state?.energy = PetCare.energy
        let hunger = PetCare.hungerWindow
        state?.fedAt = hunger.from
        state?.hungryAt = hunger.until
        let nap = PetCare.napWindow
        state?.napFrom = nap?.from
        state?.napUntil = nap?.until
        if Date() > reactionUntil { reaction = "" }
        state?.reaction = reaction
    }

    /// A button in the Live Activity, the app or Shortcuts. Works when the app was launched just for this.
    func handle(_ action: PetAction) async {
        if state == nil { state = (activity ?? Activity<PetActivityAttributes>.activities.first)?.content.state }
        activity = activity ?? Activity<PetActivityAttributes>.activities.first
        switch action {
        case .battle, .fight, .ball, .bag, .run:
            await battle(action)
            return
        case .feed:
            PetCare.feed()
            react("fork.knife", line: ["Yum!", "That was tasty", "Munch munch"].randomElement()!)
        case .pet:
            PetCare.pet()
            react("heart.fill", line: ["Happy!", "Loves that", "Purring along"].randomElement()!)
        case .play:
            if PetCare.energy < 15 {
                react("zzz", line: "Too tired to play")
            } else {
                PetCare.play()
                if var s = state {
                    let target = s.position < 0.5 ? 1.0 : 0.0
                    s.facingLeft = target < s.position
                    s.position = target
                    s.frame = s.frames.count > 1 ? 1 - s.frame : 0
                    state = s
                }
                react("circle.circle.fill", line: ["Caught it!", "Again, again!", "Zoom!"].randomElement()!)
            }
        case .sleep:
            PetCare.toggleSleep()
            react(PetCare.sleeping ? "moon.zzz.fill" : "sun.max.fill", line: PetCare.sleeping ? "Good night" : "Good morning!")
        }
        applyTimeOfDay()
        if let line = pendingLine { state?.line = line; pendingLine = nil }
        push()
        // Clear the reaction a little later if the app is still around
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        if Date() > reactionUntil { applyTimeOfDay(); push() }
    }

    private var pendingLine: String?

    /// A wild battle: `.battle` starts one (or another once it's over), the four commands play a turn, and `.run`
    /// on a finished battle closes it. A turn shows its screens a moment apart, so you see each move land.
    private func battle(_ action: PetAction) async {
        guard let s = state else { return }
        let me = IslandBattle.fighter(s.petID.isEmpty ? "pikachu" : s.petID)
        let current = s.battle

        func startNew() async {
            let style = SpriteStyle(rawValue: s.petStyle) ?? .default
            guard let wild = IslandBattle.wild(style: style, avoiding: me.id) else { return }
            let font = PetSpriteEncoder.fontKey(for: wild, art: ArtChoice(style: style, shiny: Int.random(in: 0..<64) == 0))
            state?.battle = IslandBattle.start(me: me, foe: IslandBattle.fighter(wild.id), foeFont: font)
            await send()
        }

        switch action {
        case .battle:
            if current == nil || current?.over == true { await startNew() }
            return
        case .run where current?.over == true:
            state?.battle = nil
            await send()
            return
        default:
            break
        }
        guard let b = current, !b.over, b.phase != .busy else { return }
        let screens = IslandBattle.turn(action, b, me: me, foe: IslandBattle.fighter(b.foeID))
        for (i, screen) in screens.enumerated() {
            if i > 0 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            state?.battle = screen
            await send()
        }
        guard let last = screens.last, last.over else { return }
        if last.phase == .won || last.phase == .caught { PetCare.play() }
        applyTimeOfDay()
        // Leave the result up for a bit, then go back to the pet (unless a new battle started meanwhile)
        try? await Task.sleep(nanoseconds: 6_000_000_000)
        if state?.battle == last {
            state?.battle = nil
            await send()
        }
    }

    /// Like `push`, but waits for the update, so a turn's screens arrive in order
    private func send() async {
        guard let activity, let state else { return }
        await activity.update(ActivityContent(state: state, staleDate: nil))
    }

    private func react(_ symbol: String, line: String) {
        reaction = symbol
        reactionUntil = Date().addingTimeInterval(3.5)
        pendingLine = line
    }

    /// One step: a short walk left or right, a new frame, now and then a pause
    private func step() {
        guard var s = state else { return }
        applyTimeOfDay()
        s.sleeping = state?.sleeping ?? false
        s.full = state?.full ?? s.full
        s.happy = state?.happy ?? s.happy
        s.energy = state?.energy ?? s.energy
        s.reaction = state?.reaction ?? ""
        s.fedAt = state?.fedAt; s.hungryAt = state?.hungryAt
        s.napFrom = state?.napFrom; s.napUntil = state?.napUntil
        s.battle = state?.battle
        if s.battle != nil { state = s; return }  // no wandering mid-battle
        if s.sleeping {
            s.line = "Napping"
        } else if !s.reaction.isEmpty {
            // Showing a reaction: stay put
        } else if s.full < 25 {
            s.line = "Getting hungry"
        } else if s.happy < 25 {
            s.line = "Wants some attention"
        } else if Double.random(in: 0..<1) < 0.25 {
            s.line = ["Looking around", "Having a rest", "Sniffing the air"].randomElement()!
            s.frame = 0
        } else {
            var move = Double.random(in: 0.12...0.3) * (Bool.random() ? 1 : -1)
            if s.position + move > 1 || s.position + move < 0 { move = -move }
            s.position = min(1, max(0, s.position + move))
            s.facingLeft = move < 0
            s.frame = s.frames.count > 1 ? 1 - s.frame : 0
            s.line = "Out for a walk"
        }
        state = s
        push()
    }

    private func push() {
        guard let activity, let state else { return }
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }
}

/// In the app (the Apollo-style pal): the Pokémon walks back and forth just under the Dynamic Island.
/// A pure function of time, drawn by a TimelineView; only shown on iPhones with an island.
struct IslandWalker: View {
    @Environment(PhoneModel.self) private var model
    @AppStorage(IslandPet.walkerKey) private var on = true

    static var islandBottom: CGFloat? {
        let top = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.safeAreaInsets.top ?? 0
        // Island iPhones have a top inset of about 59 pt in portrait; the island ends near 48 pt.
        return top >= 51 ? 48 : nil
    }

    var body: some View {
        if on, let bottom = Self.islandBottom {
            TimelineView(.animation(minimumInterval: 1 / 15)) { tl in
                walker(at: tl.date.timeIntervalSinceReferenceDate, top: bottom)
            }
            .ignoresSafeArea()
        }
    }

    private func walker(at t: TimeInterval, top: CGFloat) -> some View {
        let c = model.character
        let art = model.art
        let period = 9.0
        let phase = t.truncatingRemainder(dividingBy: period) / period   // 0…1 there and back
        let goingRight = phase < 0.5
        let x = (goingRight ? phase * 2 : (1 - phase) * 2) * 2 - 1        // -1…1
        let size: CGFloat = 26
        let clip = SpriteLibrary.shared.clip(for: c.id, style: art.style, shiny: art.shiny)
        let image = clip.map { $0.frame($0.frameIndex(at: t)) } ?? SpriteRasterizer.shared.image(for: c)
        return GeometryReader { geo in
            Group {
                if let image {
                    Image(decorative: image, scale: 1).resizable().interpolation(.none).aspectRatio(contentMode: .fit)
                }
            }
            .frame(width: size, height: size)
            .scaleEffect(x: goingRight ? 1 : -1, y: 1)
            .overlay(alignment: .top) {
                if !IslandPet.shared.reaction.isEmpty {
                    Image(systemName: IslandPet.shared.reaction).font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.pink).offset(y: -12)
                }
            }
            .offset(y: abs(sin(t * 7)) * -2)
            .contentShape(Rectangle())
            .onTapGesture { Task { await IslandPet.shared.handle(.pet) } }
            .position(x: geo.size.width / 2 + CGFloat(x) * 70, y: top + size / 2 + 2)
        }
    }
}

/// Settings for both
struct IslandSettings: View {
    @Environment(PhoneModel.self) private var model
    @AppStorage(IslandPet.liveKey) private var live = false
    @AppStorage(IslandPet.walkerKey) private var walker = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $live) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Live Activity")
                    Text("\(model.character.name) in the Dynamic Island and on the Lock Screen. It walks while the app is open and waits for you when it's closed.")
                        .font(.caption).foregroundStyle(Palette.dim)
                    if live && !IslandPet.shared.available {
                        Text("Live Activities are off for PokéWatch in Settings.").font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            CareCard()
            Toggle(isOn: $walker) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Walk by the island")
                    Text("While the app is open, \(model.character.name) strolls under the Dynamic Island.")
                        .font(.caption).foregroundStyle(Palette.dim)
                }
            }
        }
        .onChange(of: live) { _, _ in IslandPet.shared.refresh(character: model.character, art: model.art, active: true) }
    }
}

/// Care meters and buttons in the app (the same actions as the Live Activity's)
struct CareCard: View {
    @Environment(PhoneModel.self) private var model
    @State private var tick = 0

    var body: some View {
        let _ = tick
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                bar("Fed", PetCare.full, .orange)
                bar("Happy", PetCare.happy, .pink)
                bar("Energy", PetCare.energy, .yellow)
            }
            HStack(spacing: 10) {
                ForEach([PetAction.feed, .pet, .play, .sleep], id: \.self) { action in
                    Button {
                        Task {
                            await IslandPet.shared.handle(action)
                            tick += 1
                        }
                    } label: {
                        Label(action == .sleep ? (PetCare.sleeping ? "Wake" : "Sleep") : action.title,
                              systemImage: action == .sleep && PetCare.sleeping ? "sun.max.fill" : action.symbol)
                            .labelStyle(.iconOnly)
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                }
            }
            if !IslandPet.shared.reaction.isEmpty {
                Text("\(model.character.name) liked that").font(.caption).foregroundStyle(Palette.dim)
            }
        }
    }

    private func bar(_ title: String, _ value: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(Palette.dim)
            ProgressView(value: Double(value), total: 100).tint(color)
        }
    }
}
