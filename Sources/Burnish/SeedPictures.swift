import AppKit
import BurnishKit
import ImageIO
import UniformTypeIdentifiers

/// Pictures drawn in code for snapshots and the self-test, in a folder next to APP_STORE: a badly compressed
/// landscape, a logo on a clear background, and a game screen.
enum SeedPictures {
    static var folder: URL { (Store.testURL ?? URL(filePath: "/tmp/Burnish-test")).deletingPathExtension().appendingPathExtension("pictures") }

    static func make() throws -> [URL] {
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return [
            try write(landscape(), "Lighthouse", .jpeg, quality: 0.12),
            try write(logo(), "Logo", .png),
            try write(gameScreen(), "Game", .png),
        ]
    }

    /// A small ES-DE library: two systems, four media types, a video and a manual.
    static func makeLibrary() throws -> URL {
        let root = folder.appending(path: "ES-DE Media", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: root)
        func add(_ image: CGImage, _ path: String, _ type: UTType, quality: Double = 0.9) throws {
            try FileManager.default.createDirectory(at: root.appending(path: path).deletingLastPathComponent(), withIntermediateDirectories: true)
            _ = try write(image, "ES-DE Media/" + path, type, quality: quality)
        }
        for (system, games) in [("nes", ["Harbor Lights", "Night Garden", "Stone Path"]), ("megadrive", ["Copper Sky", "Long Road"])] {
            for (index, game) in games.enumerated() {
                try add(landscape(), "\(system)/fanart/\(game)", .jpeg, quality: 0.08 + 0.12 * Double(index))
                try add(gameScreen(), "\(system)/screenshots/\(game)", .png)
                try add(logo(), "\(system)/logos/\(game)", .png)
            }
            try add(landscape(), "\(system)/system-picture", .heic)
        }
        for other in ["nes/videos/Harbor Lights.mp4", "nes/manuals/Harbor Lights.pdf"] {
            try FileManager.default.createDirectory(at: root.appending(path: other).deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("not a picture".utf8).write(to: root.appending(path: other))
        }
        return root
    }

    static func write(_ image: CGImage, _ name: String, _ type: UTType, quality: Double = 0.9) throws -> URL {
        let url = folder.appending(path: name).appendingPathExtension(for: type)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { throw ImproveError.cannotWrite }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImproveError.cannotWrite }
        return url
    }

    private static func draw(_ width: Int, _ height: Int, clear: Bool = false, _ body: (CGContext) -> Void) -> CGImage {
        let info = clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info.rawValue)!
        body(context)
        return context.makeImage()!
    }

    private nonisolated static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    /// 640 × 400, evening light on hills and a lighthouse.
    static func landscape() -> CGImage {
        draw(640, 400) { context in
            let sky = CGGradient(colorsSpace: nil, colors: [color(0xFFD9A0), color(0xF08A5D), color(0x3B4C7A)] as CFArray, locations: [0, 0.45, 1])!
            context.drawLinearGradient(sky, start: CGPoint(x: 0, y: 120), end: CGPoint(x: 0, y: 400), options: [.drawsBeforeStartLocation])
            context.setFillColor(color(0xFFF3D0))
            context.fillEllipse(in: CGRect(x: 420, y: 150, width: 56, height: 56))
            for (index, hill) in [(0x6A5B86, 130.0, 46.0, 150.0), (0x4A4470, 100, 34, 95), (0x2B2C4E, 62, 22, 60)].enumerated() {
                context.setFillColor(color(UInt32(hill.0)))
                context.move(to: CGPoint(x: 0, y: 0))
                for x in stride(from: 0.0, through: 640, by: 2) {
                    let y = hill.1 + sin(x / hill.3 + Double(index) * 2) * hill.2 + sin(x / 11 + Double(index)) * 2.5
                    context.addLine(to: CGPoint(x: x, y: y))
                }
                context.addLine(to: CGPoint(x: 640, y: 0))
                context.fillPath()
            }
            context.setFillColor(color(0xF4EFE6))
            context.addLines(between: [CGPoint(x: 150, y: 70), CGPoint(x: 194, y: 70), CGPoint(x: 185, y: 250), CGPoint(x: 159, y: 250)])
            context.fillPath()
            context.setFillColor(color(0xC8402F))
            for y in [100.0, 156, 212] { context.fill(CGRect(x: 157, y: y, width: 30, height: 22)) } // grid: ok a drawing
            context.fill(CGRect(x: 156, y: 274, width: 32, height: 8))
            context.setFillColor(color(0x2B2C4E))
            context.fill(CGRect(x: 152, y: 250, width: 40, height: 5)) // grid: ok a drawing
            context.setFillColor(color(0xFFE9A8))
            context.fill(CGRect(x: 162, y: 255, width: 20, height: 19)) // grid: ok a drawing
            context.setStrokeColor(color(0x1B1B30))
            context.setLineWidth(1.5)
            for x in [262.0, 300, 322] {
                context.move(to: CGPoint(x: x, y: 330 - x / 8))
                context.addQuadCurve(to: CGPoint(x: x + 12, y: 330 - x / 8), control: CGPoint(x: x + 5, y: 342 - x / 8))
                context.addQuadCurve(to: CGPoint(x: x + 24, y: 330 - x / 8), control: CGPoint(x: x + 19, y: 342 - x / 8))
            }
            context.strokePath()
        }
    }

    /// 360 × 150, letters with an outline on a clear background.
    static func logo() -> CGImage {
        draw(360, 150, clear: true) { context in
            let text = NSAttributedString(string: "Burnish", attributes: [
                .font: NSFont.systemFont(ofSize: 82, weight: .black), .foregroundColor: NSColor(cgColor: color(0xF2A633))!,
                .strokeColor: NSColor(cgColor: color(0x5A2E00))!, .strokeWidth: -5, // grid: ok a drawing
            ])
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            text.draw(at: CGPoint(x: (360 - text.size().width) / 2, y: 24))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// 160 × 120, a hero on blocks under a starry sky.
    static func gameScreen() -> CGImage {
        draw(160, 120) { context in
            func block(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ hex: UInt32) {
                context.setFillColor(color(hex))
                context.fill(CGRect(x: x, y: y, width: width, height: height))
            }
            block(0, 0, 160, 120, 0x20205C)
            for n in 0..<40 { block(n * 37 % 160, 40 + n * 53 % 80, 1, 1, n % 3 == 0 ? 0xFCFCFC : 0x7C7CFC) }
            for x in 0..<20 {
                block(x * 8, 0, 8, 16, 0xA04000)
                for y in 0..<2 { block(x * 8 + y * 4, y * 8, 1, 7, 0x501800); block(x * 8, y * 8 + 7, 8, 1, 0xFC9838) }
                block(x * 8, 16, 8, 3, 0x00A800); block(x * 8 + x % 3, 19, 2, 2, 0x58D854)
            }
            for (x, y) in [(96, 44), (104, 44), (112, 44), (40, 60)] { block(x, y, 8, 8, 0xFCA044); block(x + 1, y + 1, 6, 6, 0xC84C0C); block(x + 3, y + 3, 2, 2, 0xFCFCFC) }
            let hero = ["...HH...", "..HHHH..", ".HSSSSH.", ".HSKSKS.", "..SSSS..", ".GGGGGG.", "SGGYYGGS", "S.GGGG.S", "..PPPP..", "..P..P..", ".KK..KK."]
            let palette: [Character: UInt32] = ["H": 0xFC74B4, "S": 0xFCBC7C, "K": 0x101010, "G": 0x00B8A0, "Y": 0xFCD800, "P": 0x8858FC]
            for (row, line) in hero.enumerated() {
                for (column, letter) in line.enumerated() { if let hex = palette[letter] { block(66 + column, 29 - row, 1, 1, hex) } }
            }
        }
    }
}
