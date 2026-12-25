import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BurnishKit

private func encoded(_ bitmap: Bitmap, space: CFString = CGColorSpace.sRGB, type: UTType, properties: [CFString: Any] = [:]) throws -> Data {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
    let image = try #require(bitmap.cgImage(space: CGColorSpace(name: space)!))
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
    return data as Data
}

private func properties(_ data: Data) throws -> [CFString: Any] {
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
}

private func temporaryFolder() throws -> URL {
    let folder = URL.temporaryDirectory.appending(path: "BurnishKitTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

@Test(arguments: [UTType.jpeg, .heic])
func aCopyKeepsDateCameraOrientationAndProfile(type: UTType) throws {
    let source = try encoded(gradient(width: 60, height: 40), space: CGColorSpace.displayP3, type: type, properties: [
        kCGImagePropertyOrientation: 6,
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2019:07:14 10:00:00"] as [CFString: Any],
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Test Camera"] as [CFString: Any],
    ])
    #expect(PictureReader.size(of: source) == PictureSize(width: 40, height: 60))
    let picture = try PictureReader.read(source)
    #expect(picture.bitmap.width == 60 && picture.origin.orientation == 6 && picture.origin.space.name == CGColorSpace.displayP3)
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let result = try ImprovedPicture(PixelScaler.enlarge(picture.bitmap, by: 2), origin: picture.origin, method: .keepPixels, size: .double, folder: folder)
    #expect(result.upright.width == 80 && result.upright.height == 120)
    let copy = try result.encode(as: type, quality: 0.9)
    let found = try properties(copy)
    #expect(found[kCGImagePropertyPixelWidth] as? Int == 120)
    #expect(found[kCGImagePropertyOrientation] as? Int == 6)
    #expect(found[kCGImagePropertyProfileName] as? String == "Display P3")
    #expect((found[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String == "2019:07:14 10:00:00")
    #expect((found[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String == "Test Camera")
}

@Test func aClearPNGComesBackPixelForPixel() throws {
    let source = disc(side: 50)
    let picture = try PictureReader.read(encoded(source, type: .png))
    for y in 0..<50 { for x in 0..<50 { #expect(picture.bitmap[x, y].3 == source[x, y].3) } }
    #expect(picture.bitmap[25, 25] == source[25, 25])
    let again = try PictureReader.read(PictureWriter.encode(try #require(picture.image), like: picture.origin, as: .png, quality: 1))
    #expect(again.bitmap == picture.bitmap)
}

/// HEIC loses a little everywhere, so clear must stay clear and solid must stay solid, within 2 levels.
@Test func aClearHEICStaysClear() throws {
    let source = disc(side: 64)
    var picture = try PictureReader.read(encoded(source, type: .png))
    for _ in 0..<2 {
        picture = try PictureReader.read(PictureWriter.encode(try #require(picture.image), like: picture.origin, as: .heic, quality: 0.9))
    }
    #expect(picture.bitmap[1, 1].3 <= 2 && picture.bitmap[62, 62].3 <= 2)
    #expect(picture.bitmap[32, 32].3 >= 253)
}

@Test func aFileThatIsNoPictureIsRefused() {
    #expect(throws: ImproveError.unreadable) { try PictureReader.read(Data("not a picture".utf8)) }
}

@Test func formatsFollowTheOriginal() {
    #expect(SaveFormat.original.type(like: .jpeg, isTransparent: false) == .jpeg)
    #expect(SaveFormat.original.type(like: .webP, isTransparent: false) == .png)
    #expect(SaveFormat.jpeg.type(like: .png, isTransparent: true) == .png)
    #expect(SaveFormat.heic.type(like: .png, isTransparent: true) == .heic)
}

@Test func aCopyNeverReplacesAFile() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let original = folder.appending(path: "Box.JPG")
    try Data("original".utf8).write(to: original)
    let date = Date(timeIntervalSince1970: 1_500_000_000)
    try FileManager.default.setAttributes([.creationDate: date, .modificationDate: date], ofItemAtPath: original.path)
    let first = try PictureWriter.saveCopy(Data("1".utf8), name: "Box", suffix: "improved", type: .jpeg, in: folder, original: original)
    let second = try PictureWriter.saveCopy(Data("2".utf8), name: "Box", suffix: "improved", type: .jpeg, in: folder, original: original)
    let third = try PictureWriter.saveCopy(Data("3".utf8), name: "Box (improved)", suffix: "improved", type: .png, in: folder, original: first)
    #expect(first.lastPathComponent == "Box (improved).JPG")
    #expect(second.lastPathComponent == "Box (improved 2).JPG")
    #expect(third.lastPathComponent == "Box (improved 2).png")
    #expect(try String(contentsOf: original, encoding: .utf8) == "original" && String(contentsOf: first, encoding: .utf8) == "1")
    let attributes = try FileManager.default.attributesOfItem(atPath: first.path)
    #expect(attributes[.modificationDate] as? Date == date && attributes[.creationDate] as? Date == date)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 4)
}

@Test(arguments: 1...8)
func picturesTurnUpright(orientation: Int) throws {
    // Compare with ImageIO's own idea of upright.
    var bitmap = Bitmap(width: 6, height: 4, color: (0, 0, 0, 255))
    bitmap[0, 0] = (255, 0, 0, 255); bitmap[5, 0] = (0, 255, 0, 255); bitmap[0, 3] = (0, 0, 255, 255)
    let data = try encoded(bitmap, type: .png, properties: [kCGImagePropertyOrientation: orientation])
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let expected = try #require(CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 6] as CFDictionary))
    let picture = try PictureReader.read(data)
    let upright = PictureReader.upright(try #require(picture.image), orientation: picture.origin.orientation)
    #expect(try Bitmap(upright, space: picture.origin.space) == Bitmap(expected, space: picture.origin.space))
}
