import ClockKit
import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Apple's face-sharing API installs exported native faces. Keep imported files intact,
/// including complication descriptors, artwork and previews supplied by the Watch app.
struct NativeFaces: View {
    @Environment(PhoneModel.self) private var model
    @State private var saved: [URL] = []
    @State private var importing = false
    @State private var installing = false
    @State private var message: String?
    @State private var artwork: Artwork?

    private static let faceType = UTType(filenameExtension: "watchface") ?? .data

    private var directory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("NativeFaces", isDirectory: true)
    }

    private var bundled: [URL] {
        Bundle.main.urls(forResourcesWithExtension: "watchface", subdirectory: nil) ?? []
    }

    var body: some View {
        TitledGroup(title: "Apple Watch faces") {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    photoArtwork
                        .frame(width: 92, height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.15)))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(model.character.name) · Photos")
                            .font(.headline)
                        Text("Create a Photos face with Apple’s live clock. Choose Create Watch Face in the share menu, or save the image and create it in Photos.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Create Photos face", systemImage: "applewatch") {
                            shareArtwork()
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Divider()
                Text("Modular & shared faces")
                    .font(.headline)
                Text("On Ultra, choose Modular Ultra; on other models, choose Modular. Add PokéWatch and PokéWatch Steps in the complication editor. Import any shared .watchface file to install it here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                ForEach(bundled + saved, id: \.self) { url in
                    HStack {
                        Label(url.deletingPathExtension().lastPathComponent, systemImage: "applewatch")
                            .lineLimit(2)
                        Spacer()
                        Button("Add Watch Face") { install(url) }
                            .buttonStyle(.borderedProminent)
                            .disabled(installing)
                        if saved.contains(url) {
                            Button(role: .destructive) {
                                remove(url)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove saved face")
                            .disabled(installing)
                        }
                    }
                }

                Button("Import .watchface", systemImage: "square.and.arrow.down") {
                    importing = true
                }
                .buttonStyle(.bordered)
                .disabled(installing)
            }
        }
        .onAppear(perform: refresh)
        .fileImporter(isPresented: $importing, allowedContentTypes: [Self.faceType]) { result in
            do { try importFace(result.get()) }
            catch { message = error.localizedDescription }
        }
        .sheet(item: $artwork) { item in
            ArtworkShareSheet(image: item.image)
                .presentationDetents([.medium, .large])
        }
        .alert("Apple Watch faces", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private var photoArtwork: some View {
        PokemonFaceArtwork(character: model.character, art: model.art, accent: model.settings.accent.color)
    }

    private func shareArtwork() {
        let renderer = ImageRenderer(content: photoArtwork.frame(width: 211, height: 257))
        renderer.scale = 3
        guard let image = renderer.uiImage else {
            message = "Couldn't render the Pokémon artwork."
            return
        }
        artwork = Artwork(image: image)
    }

    private func refresh() {
        saved = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "watchface" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func importFace(_ source: URL) throws {
        guard source.pathExtension.lowercased() == "watchface" else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: source)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stem = source.deletingPathExtension().lastPathComponent
        var destination = directory.appendingPathComponent(source.lastPathComponent)
        var number = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            if try Data(contentsOf: destination) == data {
                install(destination)
                return
            }
            destination = directory.appendingPathComponent("\(stem) (\(number)).watchface")
            number += 1
        }
        try data.write(to: destination, options: .atomic)
        refresh()
        install(destination)
    }

    private func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
            refresh()
        } catch { message = error.localizedDescription }
    }

    private func install(_ url: URL) {
        guard !installing else { return }
        installing = true
        CLKWatchFaceLibrary().addWatchFace(at: url) { error in
            installing = false
            if let error {
                let nsError = error as NSError
                if nsError.domain == CLKWatchFaceLibrary.ErrorDomain,
                   nsError.code == CLKWatchFaceLibrary.ErrorCode.faceNotAvailable.rawValue {
                    message = "This face is unavailable on your Apple Watch. Try importing a compatible face, such as Modular or Photos."
                } else {
                    message = error.localizedDescription
                }
            } else {
                message = "Face added to your Apple Watch collection."
            }
        }
    }

    private struct Artwork: Identifiable {
        let id = UUID()
        let image: UIImage
    }
}

/// Leave room for Apple's digital clock and complications at the top and bottom.
private struct PokemonFaceArtwork: View {
    let character: CharacterDefinition
    let art: ArtChoice
    let accent: Color

    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.width * 0.65
            ZStack {
                Color.black
                RadialGradient(colors: [accent.opacity(0.26), .black], center: .center,
                               startRadius: 0, endRadius: geometry.size.width * 0.6)
                if let image = StillCache.image(id: character.id, style: art.style, shiny: art.shiny)
                    ?? SpriteRasterizer.shared.image(for: character) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .frame(width: side, height: side)
                }
            }
        }
    }
}

private struct ArtworkShareSheet: UIViewControllerRepresentable {
    let image: UIImage

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
