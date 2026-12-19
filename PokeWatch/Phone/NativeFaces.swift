import ClockKit
import ImageIO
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
    @State private var theme: NativeFaceTheme = .electric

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
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(NativeFaceTheme.allCases) { choice in
                            Button {
                                theme = choice
                            } label: {
                                VStack(spacing: 8) {
                                    preview(theme: choice)
                                        .frame(width: 105, height: 128)
                                        .clipShape(RoundedRectangle(cornerRadius: 24))
                                        .overlay(RoundedRectangle(cornerRadius: 24)
                                            .stroke(theme == choice ? model.settings.accent.color : .white.opacity(0.15), lineWidth: 2))
                                    Text(choice.title)
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(theme == choice ? .isSelected : [])
                        }
                    }
                }
                Text("\(model.character.name) · \(theme.title)")
                    .font(.headline)
                HStack {
                    Button("Add Watch Face", systemImage: "applewatch") {
                        addPhotoFace()
                    }
                    .buttonStyle(.borderedProminent)
                    Menu {
                        Button("Add compatibility face", systemImage: "applewatch") {
                            addPhotoFace(compatibility: true)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title2)
                    }
                    .accessibilityLabel("Watch face options")
                }
                .disabled(installing)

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
        .alert("Apple Watch faces", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private func photoArtwork(theme: NativeFaceTheme) -> some View {
        PokemonFaceArtwork(character: model.character, art: model.art, accent: model.settings.accent.color, theme: theme)
    }

    private func preview(theme: NativeFaceTheme) -> some View {
        GeometryReader { geometry in
            photoArtwork(theme: theme)
                .overlay(alignment: .topTrailing) {
                    Text("10:09")
                        .font(.system(size: geometry.size.width * 0.30, weight: .semibold, design: .default))
                        .fontWidth(.compressed)
                        .foregroundStyle(.white)
                        .padding(.top, geometry.size.height * 0.10)
                        .padding(.trailing, geometry.size.width * 0.10)
                }
        }
    }

    private func addPhotoFace(compatibility: Bool = false) {
        guard !installing else { return }
        let size = CGSize(width: 211, height: 257)
        let artRenderer = ImageRenderer(content: photoArtwork(theme: theme).frame(width: size.width, height: size.height))
        artRenderer.scale = 3
        artRenderer.isOpaque = true
        let screen = preview(theme: theme)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 52))
        let previewRenderer = ImageRenderer(content: screen)
        previewRenderer.scale = 3
        let snapshotRenderer = ImageRenderer(content: screen
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 64).fill(Color(white: 0.08)))
            .padding(5))
        snapshotRenderer.scale = 3
        guard let image = artRenderer.uiImage,
              let pixels = image.cgImage,
              let jpeg = image.jpegData(compressionQuality: 0.98),
              let preview = previewRenderer.uiImage?.pngData(),
              let snapshot = snapshotRenderer.uiImage?.pngData() else {
            message = "Could not render the Pokémon face."
            return
        }
        do {
            let legacy = try NativePhotoFace.legacyArchive(artwork: jpeg, preview: preview, snapshot: snapshot,
                                                          width: pixels.width, height: pixels.height)
            // Prefer the modern Photos face where supported. Fall back to the
            // original Photos format if ClockKit rejects the modern bundle.
            if !compatibility, let heic = heicData(pixels),
               let modern = try? NativePhotoFace.modernArchive(artwork: heic, preview: preview, snapshot: snapshot,
                                                               width: pixels.width, height: pixels.height) {
                let url = try writeTemporaryFace(modern)
                install(url, temporary: true, fallback: legacy)
            } else {
                install(try writeTemporaryFace(legacy), temporary: true)
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func heicData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(encoder, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        return CGImageDestinationFinalize(encoder) ? data as Data : nil
    }

    private func writeTemporaryFace(_ package: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PokéWatch-\(UUID().uuidString).watchface")
        try package.write(to: url, options: .atomic)
        return url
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

    private func install(_ url: URL, temporary: Bool = false, fallback: Data? = nil) {
        guard !installing else { return }
        installing = true
        CLKWatchFaceLibrary().addWatchFace(at: url) { error in
            installing = false
            if temporary { try? FileManager.default.removeItem(at: url) }
            if let error {
                let nsError = error as NSError
                let unavailable = nsError.domain == CLKWatchFaceLibrary.ErrorDomain &&
                    nsError.code == CLKWatchFaceLibrary.ErrorCode.faceNotAvailable.rawValue
                let invalid = nsError.domain == CLKWatchFaceLibrary.ErrorDomain &&
                    nsError.code == CLKWatchFaceLibrary.ErrorCode.invalidFile.rawValue
                if (unavailable || invalid), let fallback {
                    do { install(try writeTemporaryFace(fallback), temporary: true) }
                    catch { message = error.localizedDescription }
                } else {
                    message = unavailable ? "This face is unavailable on your Apple Watch." : error.localizedDescription
                }
            }
        }
    }
}

private enum NativeFaceTheme: String, CaseIterable, Identifiable {
    case electric, midnight, minimal
    var id: Self { self }
    var title: String { rawValue.capitalized }
}

/// Leave room for Apple's digital clock and complications at the top and bottom.
private struct PokemonFaceArtwork: View {
    let character: CharacterDefinition
    let art: ArtChoice
    let accent: Color
    let theme: NativeFaceTheme

    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.width * (theme == .minimal ? 0.40 : 0.65)
            ZStack {
                Color.black
                if theme == .electric {
                    RadialGradient(colors: [accent.opacity(0.35), .black], center: .center,
                                   startRadius: 0, endRadius: geometry.size.width * 0.65)
                }
                if theme == .midnight {
                    LinearGradient(colors: [.black, Color(red: 0.06, green: 0.07, blue: 0.22)],
                                   startPoint: .top, endPoint: .bottom)
                }
                if let image = StillCache.image(id: character.id, style: art.style, shiny: art.shiny)
                    ?? SpriteRasterizer.shared.image(for: character) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .frame(width: side, height: side)
                        .offset(y: geometry.size.height * 0.11)
                }
            }
        }
    }
}
