import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The format of a saved copy.
public enum SaveFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    /// The original's, or PNG when it can't be written (WebP, GIF) or has no transparency to offer.
    case original
    case png, jpeg, heic

    public var id: String { rawValue }

    public func type(like original: UTType, isTransparent: Bool) -> UTType {
        let type: UTType = switch self {
        case .original: [.png, .jpeg, .heic, .tiff, .bmp].contains(original) ? original : .png
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        }
        return isTransparent && (type == .jpeg || type == .bmp) ? .png : type
    }
}

public enum PictureWriter {
    /// A result, lying as in the original's file, as a new file's bytes, with the original's date, camera, orientation and color profile.
    /// `quality`, 0 to 1, is for JPEG and HEIC.
    public static func encode(_ image: CGImage, like original: PictureOrigin, as type: UTType, quality: Double) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
        else { throw ImproveError.cannotWrite }
        var properties = original.details.properties
        // What described the original's pixels, and Apple's notes about its HDR and depth layers, which a copy doesn't have.
        for key in [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyDepth, kCGImagePropertyHasAlpha,
                    kCGImagePropertyColorModel, kCGImagePropertyProfileName, kCGImagePropertyIsFloat, kCGImagePropertyIsIndexed,
                    kCGImagePropertyNamedColorSpace, kCGImagePropertyMakerAppleDictionary] { properties[key] = nil }
        if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = image.width
            exif[kCGImagePropertyExifPixelYDimension] = image.height
            properties[kCGImagePropertyExifDictionary] = exif
        }
        if var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            for key in [kCGImagePropertyTIFFCompression, kCGImagePropertyTIFFTileWidth, kCGImagePropertyTIFFTileLength] { tiff[key] = nil }
            properties[kCGImagePropertyTIFFDictionary] = tiff
        }
        properties[kCGImagePropertyOrientation] = original.orientation
        properties[kCGImageDestinationLossyCompressionQuality] = quality
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImproveError.cannotWrite }
        return data as Data
    }

    /// Writes a copy as "name (improved).png", then "name (improved 2).png"…: an existing file is never replaced.
    /// The copy gets the dates of `original`.
    public static func saveCopy(_ data: Data, name: String, suffix: String, type: UTType, in folder: URL, original: URL?) throws -> URL {
        let files = FileManager.default
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
        defer { try? files.removeItem(at: staging) }
        let staged = staging.appending(path: "picture")
        try data.write(to: staged)
        copyDates(from: original, to: staged)
        let fileExtension = fileExtension(for: type, original: original)
        for number in 1... {
            let target = folder.appending(path: copyName(name, suffix: suffix, number: number) + "." + fileExtension)
            do {
                try files.moveItem(at: staged, to: target)
                return target
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw ImproveError.cannotWrite
    }

    /// Writes where the person chose, replacing what a save panel already asked about.
    public static func save(_ data: Data, to target: URL, original: URL?) throws {
        try data.write(to: target, options: .atomic)
        copyDates(from: original, to: target)
    }

    static func copyName(_ name: String, suffix: String, number: Int) -> String {
        // Improving a copy again numbers it rather than piling up suffixes.
        let ending = " (\(suffix))"
        let base = name.hasSuffix(ending) ? String(name.dropLast(ending.count)) : name
        let first = base == name ? 1 : 2, number = number + first - 1
        return number == 1 ? base + ending : "\(base) (\(suffix) \(number))"
    }

    /// The original's own extension (.jpg, not .jpeg) when the format is the same.
    public static func fileExtension(for type: UTType, original: URL?) -> String {
        if let own = original?.pathExtension, !own.isEmpty, UTType(filenameExtension: own) == type { return own }
        return type == .jpeg ? "jpg" : type.preferredFilenameExtension ?? "png"
    }

    private static func copyDates(from original: URL?, to target: URL) {
        guard let original, let dates = try? FileManager.default.attributesOfItem(atPath: original.path) else { return }
        try? FileManager.default.setAttributes(dates.filter { $0.key == .creationDate || $0.key == .modificationDate },
                                               ofItemAtPath: target.path)
    }
}
