// Makes the Live Activity's sprite fonts (see PokeWatch/LiveActivity/SpriteFont.swift) from the imported sprite
// sheets: two cels of each animation, one stepping font per Pokémon, style and variant.
//
//   island-fonts <ImportedSprites folder> <output folder>
//
// Files already newer than their sheet are kept, so a rebuild only redoes what changed.
import CoreGraphics
import Foundation
import ImageIO

struct Manifest: Decodable {
    let frameWidth: Int
    let frameHeight: Int
    let columns: Int
    let frameCount: Int
}

let args = CommandLine.arguments
guard args.count == 3 else { print("usage: island-fonts <ImportedSprites> <out>"); exit(2) }
let root = URL(fileURLWithPath: args[1], isDirectory: true)
let out = URL(fileURLWithPath: args[2], isDirectory: true)
let fm = FileManager.default
try fm.createDirectory(at: out, withIntermediateDirectories: true)

func modified(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
}

var made = 0, kept = 0, failed = 0
var bytes = 0
for style in (try? fm.contentsOfDirectory(atPath: root.path).sorted()) ?? [] {
    let styleDir = root.appendingPathComponent(style, isDirectory: true)
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: styleDir.path, isDirectory: &isDir), isDir.boolValue else { continue }
    for id in (try? fm.contentsOfDirectory(atPath: styleDir.path).sorted()) ?? [] {
        for variant in ["normal", "shiny"] {
            let dir = styleDir.appendingPathComponent("\(id)/\(variant)", isDirectory: true)
            let manifestURL = dir.appendingPathComponent("manifest.json")
            let sheetURL = dir.appendingPathComponent("sheet.png")
            guard fm.fileExists(atPath: manifestURL.path), fm.fileExists(atPath: sheetURL.path) else { continue }
            let key = "\(style)/\(id)/\(variant)"
            let targets = SpriteFont.Kind.allCases.map { ($0, out.appendingPathComponent(SpriteFont.fileName(key: key, kind: $0))) }
            let newest = max(modified(manifestURL), modified(sheetURL))
            if targets.allSatisfy({ fm.fileExists(atPath: $0.1.path) && modified($0.1) >= newest }) {
                kept += 1
                bytes += targets.reduce(0) { $0 + ((try? fm.attributesOfItem(atPath: $1.1.path)[.size] as? Int) ?? 0) }
                continue
            }
            guard let m = try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL)),
                  let src = CGImageSourceCreateWithURL(sheetURL as CFURL, nil),
                  let sheet = CGImageSourceCreateImageAtIndex(src, 0, nil), m.frameCount > 0, m.columns > 0
            else { failed += 1; continue }
            func cel(_ i: Int) -> CGImage? {
                sheet.cropping(to: CGRect(x: (i % m.columns) * m.frameWidth, y: (i / m.columns) * m.frameHeight,
                                          width: m.frameWidth, height: m.frameHeight))
            }
            // The same two cels the app sends in the activity (PetSpriteEncoder.frames)
            var frames = [cel(0)].compactMap { $0 }
            if m.frameCount > 2, let mid = cel(m.frameCount / 2) { frames.append(mid) }
            var ok = true
            for (kind, url) in targets {
                guard let data = SpriteFont.build(frames: frames, kind: kind,
                                                  name: SpriteFont.postScriptName(key: key, kind: kind)),
                      (try? data.write(to: url, options: .atomic)) != nil else { ok = false; continue }
                bytes += data.count
            }
            if ok { made += 1 } else { failed += 1 }
        }
    }
}
print("island fonts: \(made) made, \(kept) kept, \(failed) failed, \(bytes / 1024) KB")
