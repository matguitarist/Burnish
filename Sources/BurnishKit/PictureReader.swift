import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture read from a file.
public struct LoadedPicture: Sendable {
    /// As stored in the file: a photo taken sideways lies on its side here.
    public let bitmap: Bitmap
    public let origin: PictureOrigin

    public var image: CGImage? { bitmap.cgImage(space: origin.space) }
}

/// What a copy of a picture must keep.
public struct PictureOrigin: Sendable {
    public let space: CGColorSpace
    public let type: UTType
    /// EXIF orientation, 1 to 8.
    public let orientation: Int
    let details: PictureDetails
}

/// Date, camera, place… as ImageIO gives them.
struct PictureDetails: @unchecked Sendable {
    // A dictionary of property-list values that nothing changes after it is read, so any thread may read it.
    let properties: [CFString: Any]
}

/// What the app shows of a file before reading all of it.
public struct PictureSize: Sendable, Equatable {
    /// Upright, as the person sees it.
    public let width: Int
    public let height: Int
}

public enum PictureReader {
    public static func size(of data: Data) -> PictureSize? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap(size)
    }

    /// The whole picture, upright and decoded, ready to show.
    public static func display(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let size = size(source) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: max(size.width, size.height),
        ] as CFDictionary)
    }

    public static func size(at url: URL) -> PictureSize? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(size)
    }

    private static func size(_ source: CGImageSource) -> PictureSize? {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        let turned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return PictureSize(width: turned ? height : width, height: turned ? width : height)
    }

    public static func read(_ url: URL) throws -> LoadedPicture {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { throw ImproveError.unreadable }
        return try read(data)
    }

    public static func read(_ data: Data) throws -> LoadedPicture {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let id = CGImageSourceGetType(source),
              let type = UTType(id as String), type.conforms(to: .image) else { throw ImproveError.unreadable }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let image = CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw ImproveError.unreadable }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        let space = Bitmap.workingSpace(of: image)
        return LoadedPicture(bitmap: try Bitmap(image, space: space),
                             origin: PictureOrigin(space: space, type: type,
                                                   orientation: properties[kCGImagePropertyOrientation] as? Int ?? 1,
                                                   details: PictureDetails(properties: properties)))
    }

    /// The picture turned the way the person sees it.
    public static func upright(_ image: CGImage, orientation: Int) -> CGImage {
        guard (2...8).contains(orientation) else { return image }
        let w = CGFloat(image.width), h = CGFloat(image.height), turned = orientation >= 5
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: turned ? image.height : image.width, height: turned ? image.width : image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        let transform: CGAffineTransform = switch orientation {
        case 2: .init(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
        case 3: .init(a: -1, b: 0, c: 0, d: -1, tx: w, ty: h)
        case 4: .init(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
        case 5: .init(a: 0, b: -1, c: -1, d: 0, tx: h, ty: w)
        case 6: .init(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)
        case 7: .init(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        default: .init(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0)
        }
        context.interpolationQuality = .none
        context.concatenate(transform)
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage() ?? image
    }
}
