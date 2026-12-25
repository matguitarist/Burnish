import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BurnishKit

private func loaded(_ bitmap: Bitmap) throws -> LoadedPicture {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(bitmap.cgImage(space: CGColorSpace(name: CGColorSpace.sRGB)!)), nil)
    try #require(CGImageDestinationFinalize(destination))
    return try PictureReader.read(data as Data)
}

/// A small game screen: tiles from a palette of 12 colors.
private func gameScreen() -> Bitmap {
    var screen = Bitmap(width: 160, height: 144)
    for y in 0..<144 {
        for x in 0..<160 {
            let tile = (x / 8 * 7 + y / 8 * 13) % 4, dot = (x % 8 * 3 + y % 8 * 5 + tile) % 3
            screen[x, y] = (UInt8(tile * 60 + dot * 20), UInt8(200 - tile * 40), UInt8(dot * 90), 255)
        }
    }
    return screen
}

@Test func gameScreensArePixelArt() async throws {
    #expect(await KindDetector.kind(of: try loaded(gameScreen())) == .pixelArt)
    // Already enlarged, by a number that isn't a power of two.
    #expect(await KindDetector.kind(of: try loaded(PixelScaler.enlarge(gameScreen(), by: 3))) == .pixelArt)
}

@Test func smoothedLogosAreArtwork() async throws {
    #expect(await KindDetector.kind(of: try loaded(disc(side: 300))) == .artwork)
}

@Test func plainPicturesAreNotPixelArt() async throws {
    #expect(await KindDetector.kind(of: try loaded(Bitmap(width: 200, height: 200, color: (90, 90, 90, 255)))) != .pixelArt)
}

/// BURNISH_KINDS=<folder with photo, artwork and pixel folders inside> swift test --filter labeledPictures
@Test(.enabled(if: ProcessInfo.processInfo.environment["BURNISH_KINDS"] != nil))
func labeledPictures() async throws {
    let root = URL(filePath: try #require(ProcessInfo.processInfo.environment["BURNISH_KINDS"]))
    for (folder, kind) in [("photo", PictureKind.photo), ("artwork", .artwork), ("pixel", .pixelArt)] {
        let files = try FileManager.default.contentsOfDirectory(at: root.appending(path: folder), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        var wrong: [String] = []
        for file in files {
            let found = await KindDetector.kind(of: try PictureReader.read(file))
            if found != kind { wrong.append("\(file.lastPathComponent): \(found.rawValue)") }
        }
        print("KINDS \(folder): \(files.count - wrong.count) of \(files.count) right", wrong)
        #expect(Double(wrong.count) <= 0.1 * Double(files.count))
    }
}
