import CoreGraphics
import Foundation
import UniformTypeIdentifiers

/// The result of improving a picture. Its pixels wait in a temporary file that the system reads as needed, so a
/// hundred results don't fill the memory.
public final class ImprovedPicture: Sendable {
    /// As the original lies in its file.
    public let image: CGImage
    public let origin: PictureOrigin
    public let method: ImproveMethod
    public let size: SizeChoice
    public let isTransparent: Bool
    private let file: URL

    /// `folder` is where the temporary file goes; it is deleted with this object.
    public init(_ bitmap: Bitmap, origin: PictureOrigin, method: ImproveMethod, size: SizeChoice, folder: URL) throws {
        self.origin = origin
        self.method = method
        self.size = size
        isTransparent = bitmap.isTransparent
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: UUID().uuidString + ".pixels")
        self.file = file
        try bitmap.rgba.withUnsafeBytes { try Data($0).write(to: file) }
        let pixels = try Data(contentsOf: file, options: .alwaysMapped)
        let alpha: CGImageAlphaInfo = isTransparent ? .last : .noneSkipLast
        guard let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: bitmap.width, height: bitmap.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: bitmap.width * 4, space: origin.space, bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw ImproveError.cannotWrite }
        self.image = image
    }

    deinit { try? FileManager.default.removeItem(at: file) }

    /// Turned the way the person sees it.
    public var upright: CGImage { PictureReader.upright(image, orientation: origin.orientation) }

    public func type(for format: SaveFormat) -> UTType { format.type(like: origin.type, isTransparent: isTransparent) }

    public func encode(as type: UTType, quality: Double) throws -> Data {
        try PictureWriter.encode(image, like: origin, as: type, quality: quality)
    }
}
