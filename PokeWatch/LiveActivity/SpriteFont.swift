import Compression
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Animation without the app running. A Live Activity only changes when the app sends an update, but the system
/// redraws a timer (`Text(date, style: .timer)`) every second by itself. So each Pokémon gets a tiny colour bitmap
/// font (an `sbix` font, like emoji) whose digits 0…9 are sprite cels, and the activity shows a timer in that font.
/// The glyphs take no width and the cels are opaque, so only the seconds digit shows: every second it steps.
///
/// The system draws the activity in another process, which finds a font only by its file, and on a phone it can't
/// read the extension's own storage, only its bundle. So the fonts are made at build time (`Scripts/IslandFonts`)
/// and shipped in the extension as `IslandFonts/<style>_<id>_<variant>-<kind>.ttf`. A font that can't be loaded
/// blanks the whole region it sits in, so the extension only ever uses those bundled files.
enum SpriteFont {
    enum Kind: String, CaseIterable {
        /// One cel the size of the sprite: steps on the spot, turning round every five seconds. (A walking strip
        /// font was tried too; opaque strips for every Pokémon came to hundreds of MB.)
        case bob
    }

    struct Built {
        let postScriptName: String
        /// Cel width over height, to size the frame
        let aspect: CGFloat
    }

    static let folder = "IslandFonts"

    /// `gen3/pikachu/normal` → `gen3_pikachu_normal-bob.ttf`
    static func fileName(key: String, kind: Kind) -> String {
        "\(key.replacingOccurrences(of: "/", with: "_"))-\(kind.rawValue).ttf"
    }

    static func postScriptName(key: String, kind: Kind) -> String {
        let safe = key.map { $0.isLetter || $0.isNumber || $0 == "-" ? String($0) : "_" }.joined()
        return String("PWI\(kind.rawValue)_\(safe)".prefix(63))
    }

    nonisolated(unsafe) private static var cache: [String: Built] = [:]
    private static let lock = NSLock()

    /// The bundled font for a sprite key, registered on first use; nil when it isn't shipped
    static func bundled(key: String, kind: Kind, bundle: Bundle = .main) -> Built? {
        let file = fileName(key: key, kind: kind)
        lock.lock(); defer { lock.unlock() }
        if let built = cache[file] { return built }
        guard let url = bundle.resourceURL?.appendingPathComponent(folder).appendingPathComponent(file),
              let provider = CGDataProvider(url: url as CFURL), let cg = CGFont(provider) else { return nil }
        var error: Unmanaged<CFError>?
        if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
            let code = (error?.takeRetainedValue()).map { CFErrorGetCode($0) } ?? 0
            if code != CTFontManagerError.alreadyRegistered.rawValue { return nil }
        }
        let box = cg.fontBBox
        guard let name = cg.postScriptName as String?, box.height > 0 else { return nil }
        let built = Built(postScriptName: name, aspect: box.width / box.height)
        cache[file] = built
        return built
    }

    /// The font file for these frames (one or two cels of the sprite), as the build tool writes it
    static func build(frames images: [CGImage], kind: Kind, name: String) -> Data? {
        guard let first = images.first, first.width > 0, first.height > 0 else { return nil }
        // Native size: the fonts ship with the app for every Pokémon, so they stay small
        let scale = 1
        let w = first.width * scale, h = first.height * scale
        let cels: [CGImage]
        let cellW: Int
        switch kind {
        case .bob:
            cellW = w
            let lift = max(1, scale)
            cels = (0..<10).compactMap { d in
                let img = images[d % images.count]
                let up = images.count == 1 && d % 2 == 1 ? lift : 0
                return draw(width: w, height: h + lift) { ctx in
                    blit(ctx, img, x: 0, y: up, w: w, h: h, flip: d >= 5)
                }
            }
        }
        guard cels.count == 10 else { return nil }
        let pngs = cels.compactMap(png)
        guard pngs.count == 10 else { return nil }
        return SbixWriter.font(name: name, cellWidth: cellW, cellHeight: cels[0].height, digitPNGs: pngs)
    }

    private static func draw(width: Int, height: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        // Opaque, so the cel on top hides the five drawn under it (the island and the activity are black)
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        body(ctx)
        return ctx.makeImage()
    }

    private static func blit(_ ctx: CGContext, _ img: CGImage, x: Int, y: Int, w: Int, h: Int, flip: Bool) {
        ctx.saveGState()
        if flip {
            ctx.translateBy(x: CGFloat(x + w), y: 0)
            ctx.scaleBy(x: -1, y: 1)
            ctx.draw(img, in: CGRect(x: 0, y: y, width: w, height: h))
        } else {
            ctx.draw(img, in: CGRect(x: x, y: y, width: w, height: h))
        }
        ctx.restoreGState()
    }

    private static func png(_ image: CGImage) -> Data? {
        if let small = IndexedPNG.encode(image) { return small }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}

/// Writes a minimal TrueType font: empty outlines plus one `sbix` strike holding a PNG for each digit.
/// Glyphs: 0 .notdef, 1 space (also "…"), 2…11 the digits, 12 the colon (space, "…" and colon take no room).
enum SbixWriter {
    private struct Out {
        var d = Data()
        mutating func u8(_ v: UInt8) { d.append(v) }
        mutating func u16(_ v: Int) { d.append(UInt8((v >> 8) & 0xff)); d.append(UInt8(v & 0xff)) }
        mutating func u32(_ v: UInt32) { for s in [24, 16, 8, 0] { d.append(UInt8((v >> UInt32(s)) & 0xff)) } }
        mutating func i64(_ v: Int64) { u32(UInt32(truncatingIfNeeded: v >> 32)); u32(UInt32(truncatingIfNeeded: v)) }
        mutating func tag(_ s: String) { d.append(contentsOf: Array(s.utf8)) }
        mutating func bytes(_ b: Data) { d.append(b) }
    }

    static let glyphCount = 13

    static func font(name: String, cellWidth: Int, cellHeight: Int, digitPNGs: [Data]) -> Data {
        let unitsPerPixel = max(1, min(16, 16384 / max(cellHeight, 1)))
        let upem = cellHeight * unitsPerPixel
        let advance = cellWidth * unitsPerPixel
        // Every glyph takes no room: the timer's six digits all draw on the same spot, left to right, so the
        // seconds digit (drawn last, on an opaque cel) is the one you see, and the text never needs width
        func advanceOf(_ g: Int) -> Int { 0 }

        var head = Out()
        head.u32(0x0001_0000); head.u32(0x0001_0000); head.u32(0); head.u32(0x5F0F_3CF5)
        head.u16(0x000B); head.u16(upem); head.i64(0); head.i64(0)
        head.u16(0); head.u16(0); head.u16(advance); head.u16(upem)
        head.u16(0); head.u16(8); head.u16(2); head.u16(0); head.u16(0)

        var hhea = Out()
        hhea.u32(0x0001_0000); hhea.u16(upem); hhea.u16(0); hhea.u16(0); hhea.u16(advance)
        hhea.u16(0); hhea.u16(0); hhea.u16(advance); hhea.u16(1); hhea.u16(0); hhea.u16(0)
        for _ in 0..<4 { hhea.u16(0) }
        hhea.u16(0); hhea.u16(glyphCount)

        var maxp = Out()
        maxp.u32(0x0001_0000); maxp.u16(glyphCount)
        for i in 0..<13 { maxp.u16(i == 4 ? 2 : 0) }

        var os2 = Out()
        os2.u16(4); os2.u16(advance); os2.u16(400); os2.u16(5); os2.u16(0)
        for _ in 0..<10 { os2.u16(0) }
        os2.u16(0)
        for _ in 0..<10 { os2.u8(0) }
        for _ in 0..<4 { os2.u32(0) }
        os2.tag("PWAT"); os2.u16(0x40); os2.u16(0x20); os2.u16(0x2026)
        os2.u16(upem); os2.u16(0); os2.u16(0); os2.u16(upem); os2.u16(0)
        os2.u32(1); os2.u32(0)
        os2.u16(upem); os2.u16(upem); os2.u16(0); os2.u16(0x20); os2.u16(1)

        var hmtx = Out()
        for g in 0..<glyphCount { hmtx.u16(advanceOf(g)); hmtx.u16(0) }

        var cmap = Out()
        cmap.u16(0); cmap.u16(1); cmap.u16(3); cmap.u16(1); cmap.u32(12)
        // Space and "…" both map to the empty glyph: a timer truncated at its head keeps only its last digit
        let ends = [0x20, 0x3A, 0x2026, 0xFFFF], starts = [0x20, 0x30, 0x2026, 0xFFFF]
        let deltas = [1 - 0x20, 2 - 0x30, 1 - 0x2026, 1]
        cmap.u16(4); cmap.u16(16 + 8 * ends.count); cmap.u16(0)
        cmap.u16(ends.count * 2); cmap.u16(8); cmap.u16(2); cmap.u16(ends.count * 2 - 8)
        for e in ends { cmap.u16(e) }
        cmap.u16(0)
        for s in starts { cmap.u16(s) }
        for dl in deltas { cmap.u16(dl & 0xffff) }
        for _ in ends { cmap.u16(0) }

        var loca = Out()
        for _ in 0...glyphCount { loca.u16(0) }
        var glyf = Out(); glyf.u32(0)

        var post = Out()
        post.u32(0x0003_0000); post.u32(0); post.u16(0); post.u16(0)
        for _ in 0..<5 { post.u32(0) }

        let strings: [(Int, String)] = [(1, name), (2, "Regular"), (3, name), (4, name), (6, name)]
        var nameT = Out()
        nameT.u16(0); nameT.u16(strings.count); nameT.u16(6 + 12 * strings.count)
        var pool = Data()
        for (id, s) in strings {
            let utf16 = s.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xff)] }
            nameT.u16(3); nameT.u16(1); nameT.u16(0x409); nameT.u16(id); nameT.u16(utf16.count); nameT.u16(pool.count)
            pool.append(contentsOf: utf16)
        }
        nameT.bytes(pool)

        var sbix = Out()
        sbix.u16(1); sbix.u16(1); sbix.u32(1); sbix.u32(12)
        var strike = Out()
        strike.u16(cellHeight); strike.u16(72)
        var glyphData: [Data] = []
        for g in 0..<glyphCount {
            if (2...11).contains(g) {
                var gd = Out(); gd.u16(0); gd.u16(0)
                if let same = digitPNGs[..<(g - 2)].firstIndex(of: digitPNGs[g - 2]) {
                    gd.tag("dupe"); gd.u16(same + 2)  // the same cel as an earlier digit: stored once
                } else {
                    gd.tag("png "); gd.bytes(digitPNGs[g - 2])
                }
                glyphData.append(gd.d)
            } else {
                glyphData.append(Data())
            }
        }
        var offset = 4 + 4 * (glyphCount + 1)
        for gd in glyphData { strike.u32(UInt32(offset)); offset += gd.count }
        strike.u32(UInt32(offset))
        for gd in glyphData { strike.bytes(gd) }
        sbix.bytes(strike.d)

        let tables: [(String, Data)] = [
            ("OS/2", os2.d), ("cmap", cmap.d), ("glyf", glyf.d), ("head", head.d), ("hhea", hhea.d),
            ("hmtx", hmtx.d), ("loca", loca.d), ("maxp", maxp.d), ("name", nameT.d), ("post", post.d), ("sbix", sbix.d),
        ]
        return assemble(tables)
    }

    private static func checksum(_ d: Data) -> UInt32 {
        var sum: UInt32 = 0
        var padded = d
        while padded.count % 4 != 0 { padded.append(0) }
        padded.withUnsafeBytes { raw in
            let b = raw.bindMemory(to: UInt8.self)
            for i in stride(from: 0, to: b.count, by: 4) {
                sum &+= UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16 | UInt32(b[i + 2]) << 8 | UInt32(b[i + 3])
            }
        }
        return sum
    }

    private static func assemble(_ tables: [(String, Data)]) -> Data {
        var out = Out()
        let n = tables.count
        var pow2 = 1, log = 0
        while pow2 * 2 <= n { pow2 *= 2; log += 1 }
        out.u32(0x0001_0000); out.u16(n); out.u16(pow2 * 16); out.u16(log); out.u16(n * 16 - pow2 * 16)
        var offset = 12 + 16 * n
        var body = Data()
        var headOffset = 0
        for (tag, data) in tables {
            if tag == "head" { headOffset = offset }
            out.tag(tag); out.u32(checksum(data)); out.u32(UInt32(offset)); out.u32(UInt32(data.count))
            var padded = data
            while padded.count % 4 != 0 { padded.append(0) }
            body.append(padded)
            offset += padded.count
        }
        var font = out.d + body
        let adjust = 0xB1B0_AFBA &- checksum(font)
        for (i, s) in [24, 16, 8, 0].enumerated() { font[headOffset + 8 + i] = UInt8((adjust >> UInt32(s)) & 0xff) }
        return font
    }
}

/// A paletted PNG for an opaque image of at most 256 colours (sprite cels): about a quarter of the RGBA size.
enum IndexedPNG {
    static func encode(_ image: CGImage) -> Data? {
        let w = image.width, h = image.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var palette: [UInt32: UInt8] = [:]
        var order: [UInt32] = []
        var raw = [UInt8]()
        raw.reserveCapacity((w + 1) * h)
        for y in 0..<h {
            raw.append(0)  // no filter
            for x in 0..<w {
                let i = (y * w + x) * 4
                let c = UInt32(px[i]) << 16 | UInt32(px[i + 1]) << 8 | UInt32(px[i + 2])
                if let idx = palette[c] {
                    raw.append(idx)
                } else {
                    guard order.count < 256 else { return nil }
                    palette[c] = UInt8(order.count)
                    raw.append(UInt8(order.count))
                    order.append(c)
                }
            }
        }
        guard let z = zlib(raw) else { return nil }
        var out = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var ihdr = Data()
        ihdr.append(be32(UInt32(w))); ihdr.append(be32(UInt32(h)))
        ihdr.append(contentsOf: [8, 3, 0, 0, 0])  // 8-bit, paletted
        chunk(&out, "IHDR", ihdr)
        chunk(&out, "PLTE", Data(order.flatMap { [UInt8($0 >> 16 & 0xff), UInt8($0 >> 8 & 0xff), UInt8($0 & 0xff)] }))
        chunk(&out, "IDAT", z)
        chunk(&out, "IEND", Data())
        return out
    }

    private static func be32(_ v: UInt32) -> Data { Data([UInt8(v >> 24), UInt8(v >> 16 & 0xff), UInt8(v >> 8 & 0xff), UInt8(v & 0xff)]) }

    private static func chunk(_ out: inout Data, _ type: String, _ body: Data) {
        out.append(be32(UInt32(body.count)))
        let typed = Data(type.utf8) + body
        out.append(typed)
        out.append(be32(crc32(typed)))
    }

    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    private static func crc32(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in d { c = table[Int((c ^ UInt32(b)) & 0xff)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    /// zlib stream: header, raw deflate (Compression's ZLIB is headerless), Adler-32
    private static func zlib(_ raw: [UInt8]) -> Data? {
        let cap = raw.count + 1024
        var dst = [UInt8](repeating: 0, count: cap)
        let n = compression_encode_buffer(&dst, cap, raw, raw.count, nil, COMPRESSION_ZLIB)
        guard n > 0 else { return nil }
        var a: UInt32 = 1, b: UInt32 = 0
        for x in raw { a = (a + UInt32(x)) % 65521; b = (b + a) % 65521 }
        var out = Data([0x78, 0x9C])
        out.append(contentsOf: dst[0..<n])
        out.append(be32(b << 16 | a))
        return out
    }
}
