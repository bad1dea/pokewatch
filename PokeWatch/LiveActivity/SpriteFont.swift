import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Animation without the app running. A Live Activity only changes when the app sends an update, but the system
/// redraws a timer (`Text(date, style: .timer)`) every second by itself. So the extension builds a tiny colour
/// bitmap font (an `sbix` font, like emoji) whose digits 0…9 are sprite cels, registers it from a file (the system
/// draws the activity in another process and only finds fonts that way), and shows a timer in that font. The
/// glyphs take no width and the cels are opaque, so only the seconds digit shows: every second the Pokémon steps.
enum SpriteFont {
    enum Kind: String {
        /// One cel the size of the sprite: steps (or bobs) on the spot, turning round every five seconds
        case bob
        /// A strip `walkCells` sprites wide: the sprite walks to the right end and back over ten seconds
        case walk
    }

    static let formatVersion = 4
    /// Strip width in sprite heights for `.walk`
    static let walkCells = 6
    /// Where the sprite stands on the strip for each second digit, and which way it faces
    static let walkPath: [(x: Double, left: Bool)] = [
        (0, false), (0.2, false), (0.4, false), (0.6, false), (0.8, false),
        (1, true), (0.8, true), (0.6, true), (0.4, true), (0.2, true),
    ]

    struct Built {
        let postScriptName: String
        /// Cel width over height, to size the clip
        let aspect: CGFloat
    }

    nonisolated(unsafe) private static var cache: [String: Built] = [:]
    private static let lock = NSLock()

    /// The registered font for these frames, built and registered on first use (nil if anything fails)
    static func font(frames: [Data], kind: Kind) -> Built? {
        let images = frames.compactMap { data -> CGImage? in
            guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(src, 0, nil)
        }
        guard let first = images.first, first.width > 0, first.height > 0 else { return nil }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for d in frames { for b in d { hash = (hash ^ UInt64(b)) &* 0x100_0000_01b3 } }
        // The format version is part of the name: the file is cached by name, so a new layout needs a new one
        let name = "PWSprite\(formatVersion)\(kind.rawValue)\(String(hash, radix: 16))"

        lock.lock(); defer { lock.unlock() }
        if let built = cache[name] { return built }

        // Whole-pixel upscale so the system's smoothing has nothing to blur when it shrinks the glyph
        let scale = max(1, 96 / first.height)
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
        case .walk:
            cellW = h * walkCells
            cels = (0..<10).compactMap { d in
                let img = images[d % images.count]
                let spot = walkPath[d]
                let x = Int((Double(cellW - w) * spot.x).rounded())
                return draw(width: cellW, height: h) { ctx in
                    // The path it walks along, baked into the cel (anything behind an opaque cel is hidden)
                    ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1))
                    ctx.fill(CGRect(x: 0, y: 0, width: cellW, height: max(2, scale * 2)))
                    blit(ctx, img, x: x, y: 0, w: w, h: h, flip: spot.left)
                }
            }
        }
        guard cels.count == 10 else { return nil }
        let pngs = cels.compactMap(png)
        guard pngs.count == 10 else { return nil }
        let cellH = cels[0].height
        let data = SbixWriter.font(name: name, cellWidth: cellW, cellHeight: cellH, digitPNGs: pngs)

        // Registered from a file, not from memory: the system draws the activity in another process and looks
        // the font up by its file
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("SpriteFonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(name).ttf")
        if !FileManager.default.fileExists(atPath: url.path) {
            guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        }
        var error: Unmanaged<CFError>?
        if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
            let code = (error?.takeRetainedValue()).map { CFErrorGetCode($0) } ?? 0
            if code != CTFontManagerError.alreadyRegistered.rawValue { return nil }
        }
        let built = Built(postScriptName: name, aspect: CGFloat(cellW) / CGFloat(cellH))
        cache[name] = built
        return built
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
                var gd = Out(); gd.u16(0); gd.u16(0); gd.tag("png "); gd.bytes(digitPNGs[g - 2])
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
