import SwiftUI

@main
struct PokeWatchPhoneApp: App {
    @State private var model = PhoneModel()

    init() {
        // Live Activity buttons run here, even when iOS launches the app in the background for them
        PetActionCenter.handler = { action in await IslandPet.shared.handle(action) }
    }

    var body: some Scene {
        WindowGroup {
            PhoneRoot()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Palette.electric)
        }
    }
}

extension PhoneRoot {
    func refreshIsland() {
        IslandPet.shared.refresh(character: model.character, art: model.art, active: scenePhase == .active)
    }
}

enum PhoneTab: String, Hashable { case companion, pokedex, faces, watch }

/// Tab bar on narrow screens (Duo front screen, portrait iPhones), sidebar on wide ones
/// (Duo unfolded, landscape), from iOS 26's adaptive tab view.
struct PhoneRoot: View {
    @Environment(PhoneModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: PhoneTab = .companion

    var body: some View {
        TabView(selection: $tab) {
            Tab("Companion", systemImage: "sparkles", value: PhoneTab.companion) {
                NavigationStack { CompanionScreen() }
            }
            Tab("Pokédex", systemImage: "square.grid.3x3.fill", value: PhoneTab.pokedex) {
                NavigationStack { PokedexScreen() }
            }
            Tab("Faces", systemImage: "applewatch", value: PhoneTab.faces) {
                NavigationStack { FacesScreen() }
            }
            Tab("Watch", systemImage: "gearshape.fill", value: PhoneTab.watch) {
                NavigationStack { WatchScreen() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .overlay(alignment: .top) { IslandWalker() }
        .onAppear {
            if let t = model.launch.phoneTab.flatMap(PhoneTab.init(rawValue:)) { tab = t }
            refreshIsland()
            // Screenshots and tests: start a wild battle in the Live Activity and play one turn
            if UserDefaults.standard.bool(forKey: "islandBattleDemo") {
                UserDefaults.standard.removeObject(forKey: "islandBattleDemo")
                Task {
                    await IslandPet.shared.handle(.battle)
                    await IslandPet.shared.handle(.fight)
                }
            }
        }
        .onChange(of: scenePhase) { _, _ in refreshIsland() }
        .onChange(of: model.settings.characterID) { _, _ in refreshIsland() }
        .onChange(of: model.settings.spriteStyle) { _, _ in refreshIsland() }
        .onChange(of: model.settings.shiny) { _, _ in refreshIsland() }
    }
}
