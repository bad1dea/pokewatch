import Foundation

/// Native Photos face sharing packages. Modern Photos exports use the Parmesan
/// bundle and HEIC image layouts. The original Photos layout remains useful
/// for compatibility with devices that reject the newer bundle.
enum NativePhotoFace {
    static func legacyArchive(artwork: [Data], preview: Data, snapshot: Data, width: Int, height: Int) throws -> Data {
        guard !artwork.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        // All designs use dark backgrounds, with a light native clock.
        let analysis: [String: Any] = [
            "version": 1,
            "bgBrightness": 0.05, "bgHue": 0.0, "bgSaturation": 0.0,
            "coloredText": false, "complexBackground": false,
            "shadowBrightness": 0.0, "shadowHue": 0.0, "shadowSaturation": 0.0,
            "textBrightness": 1.0, "textHue": 0.0, "textSaturation": 0.0,
        ]
        var imageList: [[String: Any]] = []
        var files: [(String, Data)] = []
        for image in artwork {
            let id = UUID().uuidString
            let imageName = "\(id).jpg"
            imageList.append([
                "imageURL": imageName,
                "irisDuration": 0, "irisStillDisplayTime": 0,
                "irisVideoURL": "", "isIris": false,
                "localIdentifier": "\(id)/L0/001",
                "modificationDate": Date(),
                "cropX": 0, "cropY": 0,
                "cropW": width, "cropH": height,
                "originalCropX": 0, "originalCropY": 0,
                "originalCropW": width, "originalCropH": height,
                "topAnalysis": analysis, "bottomAnalysis": analysis,
                "leftAnalysis": analysis, "rightAnalysis": analysis,
            ])
            files.append(("Resources/\(imageName)", image))
        }
        let images: [String: Any] = ["version": 1, "imageList": imageList]
        let face: [String: Any] = [
            "version": 4,
            "face type": "photos",
            "resource directory": true,
            "customization": ["color": "none", "content": "custom", "position": "top"],
            "complications": [String: Any](),
        ]
        return try package(face: face, images: images, deviceSize: 2, preview: preview, snapshot: snapshot,
                           artwork: files)
    }

    static func modernArchive(artwork: [Data], preview: Data, snapshot: Data, width: Int, height: Int) throws -> Data {
        guard !artwork.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        let crop: [String: Any] = [
            "origin": ["x": 0, "y": 0],
            "size": ["width": width, "height": height],
        ]
        var imageList: [[String: Any]] = []
        var files: [(String, Data)] = []
        for image in artwork {
            let id = UUID().uuidString
            var layouts: [[String: Any]] = []
            for (scale, suffix) in [(3, "ll"), (2, "mt"), (1, "st"), (0, "xst")] {
                let timeLayout = ["alignment": 0, "scale": scale]
                let name = "base_\(suffix)_\(id).heic"
                layouts.append(timeLayout)
                layouts.append([
                    "baseImageName": name,
                    "imageAOTBrightness": 0,
                    "originalCrop": crop,
                    "timeLayout": timeLayout,
                    "userEdited": false,
                ])
                files.append(("Resources/\(name)", image))
            }
            imageList.append([
                "layouts": layouts,
                "localIdentifier": "\(id)/L0/001",
                "preferredTimeLayout": ["alignment": 0, "scale": 1],
                "presentationSize": [0, 0],
            ])
        }
        let images: [String: Any] = ["version": 2, "imageList": imageList]
        let face: [String: Any] = [
            "version": 4,
            "face type": "bundle",
            "analytics id": "parmesan",
            "bundle id": "com.apple.NTKParmesanFaceBundle",
            "resource directory": true,
            "forMigration": false,
            "customization": [
                "numerals": "style 1", "content": "manual", "typeface": "modern",
                "style": "natural", "position": "xsmall",
                "color": ["slots": ["style-color": "plain.plain", "time-color": "time.vibrant"]],
            ],
            "customData": [
                "0": "plain.plain", "1": "plain.plain", "2": "standard.red",
                "3": "standard.red", "4": "tritone.tritone-01", "5": "standard.red", "6": "standard.red",
            ],
        ]
        return try package(face: face, images: images, deviceSize: 6, preview: preview, snapshot: snapshot, artwork: files)
    }

    private static func package(face: [String: Any], images: [String: Any], deviceSize: Int,
                                preview: Data, snapshot: Data, artwork: [(String, Data)]) throws -> Data {
        let metadata: [String: Any] = [
            "version": 2, "device_size": deviceSize,
            "complications_bundle_ids": ["top": "com.apple.nanotimekit.off", "bottom": "com.apple.nanotimekit.off"],
            "complications_item_ids": [String: Any](),
            "complication_sample_templates": [String: Any](),
            "complications_names": ["top": "Off", "bottom": "Off"],
        ]
        let files: [(String, Data)] = [
            ("snapshot.png", snapshot),
            ("metadata.json", try JSONSerialization.data(withJSONObject: metadata, options: [.sortedKeys])),
            ("face.json", try JSONSerialization.data(withJSONObject: face, options: [.sortedKeys])),
            ("Resources/", Data()),
            ("Resources/Images.plist", try PropertyListSerialization.data(fromPropertyList: images, format: .binary, options: 0)),
            ("no_borders_snapshot.png", preview),
        ]
        return FaceZIP.archive(files + artwork)
    }

}

/// Small ZIP writer for these generated, already-compressed image resources.
/// Stored entries avoid recompressing image resources; CRCs and offsets use ZIP32.
private enum FaceZIP {
    private static let crcTable: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 {
            crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1
        }
        return crc
    }

    static func archive(_ files: [(String, Data)]) -> Data {
        var body = Data()
        var central = Data()
        for (path, contents) in files {
            let name = Data(path.utf8)
            let offset = UInt32(body.count)
            let size = UInt32(contents.count)
            let crc = contents.reduce(UInt32.max) { crc, byte in
                (crc >> 8) ^ crcTable[Int((crc ^ UInt32(byte)) & 0xFF)]
            } ^ UInt32.max
            var fields = Data()
            fields.write(UInt16(20))       // version needed
            fields.write(UInt16(0x0800))   // UTF-8 names
            fields.write(UInt16(0))        // stored, no compression
            fields.write(UInt16(0))        // DOS time
            fields.write(UInt16(33))       // 1980-01-01
            fields.write(crc)
            fields.write(size)
            fields.write(size)
            fields.write(UInt16(name.count))
            fields.write(UInt16(0))        // extra field length

            body.write(UInt32(0x04034B50))
            body.append(fields)
            body.append(name)
            body.append(contents)

            central.write(UInt32(0x02014B50))
            central.write(UInt16(20))      // version made by
            central.append(fields)
            central.write(UInt16(0))       // comment length
            central.write(UInt16(0))       // disk
            central.write(UInt16(0))       // internal attributes
            central.write(UInt32(path.hasSuffix("/") ? 0x10 : 0))
            central.write(offset)
            central.append(name)
        }

        let centralOffset = UInt32(body.count)
        body.append(central)
        body.write(UInt32(0x06054B50))
        body.write(UInt16(0))
        body.write(UInt16(0))
        body.write(UInt16(files.count))
        body.write(UInt16(files.count))
        body.write(UInt32(central.count))
        body.write(centralOffset)
        body.write(UInt16(0))
        return body
    }
}

private extension Data {
    mutating func write<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}
