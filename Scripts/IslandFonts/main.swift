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

/// Cuts the empty margin the sheets leave around a sprite (the same box for every frame, so it doesn't jump),
/// so the font's cel is the Pokémon and fills the height it's drawn at
func cropToContent(_ frames: [CGImage]) -> [CGImage] {
    guard let first = frames.first else { return frames }
    let w = first.width, h = first.height
    var minX = w, minY = h, maxX = -1, maxY = -1
    for f in frames {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return frames }
        ctx.draw(f, in: CGRect(x: 0, y: 0, width: w, height: h))
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 16 {
            // Row 0 of the buffer is the top of the image
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
    }
    guard maxX >= minX, maxY >= minY else { return frames }
    let box = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    return frames.compactMap { $0.cropping(to: box) }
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
            frames = cropToContent(frames)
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
