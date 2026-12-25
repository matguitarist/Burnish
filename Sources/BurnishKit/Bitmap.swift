import Accelerate
import CoreGraphics
import Foundation

/// The pixels of a picture: 8 bits each for red, green, blue and alpha, color not multiplied by alpha,
/// in the picture's own color space.
public struct Bitmap: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public var rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
        precondition(width > 0 && height > 0 && rgba.count == width * height * 4)
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    /// Every pixel the same.
    public init(width: Int, height: Int, color: (UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 255)) {
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<width * height {
            rgba[i * 4] = color.0; rgba[i * 4 + 1] = color.1; rgba[i * 4 + 2] = color.2; rgba[i * 4 + 3] = color.3
        }
        self.init(width: width, height: height, rgba: rgba)
    }

    /// True when at least one pixel lets the background through.
    public var isTransparent: Bool {
        rgba.withUnsafeBufferPointer { p in
            for i in stride(from: 3, to: p.count, by: 4) where p[i] != 255 { return true }
            return false
        }
    }

    public subscript(x: Int, y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
        get {
            let i = (y * width + x) * 4
            return (rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3])
        }
        set {
            let i = (y * width + x) * 4
            (rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3]) = newValue
        }
    }

    // MARK: Core Graphics

    /// The color space a picture is worked on in: its own when it is a plain RGB one, else sRGB.
    public static func workingSpace(of image: CGImage) -> CGColorSpace {
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        guard var space = image.colorSpace else { return sRGB }
        if space.model == .indexed, let base = space.baseColorSpace { space = base }
        guard space.model == .rgb, !CGColorSpaceUsesExtendedRange(space), !CGColorSpaceUsesITUR_2100TF(space) else { return sRGB }
        return space
    }

    /// Reads a picture without multiplying its color by its alpha, so nothing is lost under half-clear edges.
    public init(_ image: CGImage, space: CGColorSpace? = nil) throws {
        let space = space ?? Self.workingSpace(of: image)
        guard var format = vImage_CGImageFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorSpace: space,
                                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)),
              var buffer = try? vImage_Buffer(width: image.width, height: image.height, bitsPerPixel: 32)
        else { throw ImproveError.unreadable }
        defer { buffer.free() }
        guard vImageBuffer_InitWithCGImage(&buffer, &format, nil, image, vImage_Flags(kvImageNoAllocate)) == kvImageNoError
        else { throw ImproveError.unreadable }
        let width = image.width, height = image.height, row = width * 4
        var rgba = [UInt8](repeating: 0, count: row * height)
        rgba.withUnsafeMutableBytes { out in
            for y in 0..<height {
                memcpy(out.baseAddress! + y * row, buffer.data + y * buffer.rowBytes, row)
            }
        }
        self.init(width: width, height: height, rgba: rgba)
    }

    public func cgImage(space: CGColorSpace) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        let alpha: CGImageAlphaInfo = isTransparent ? .last : .noneSkipLast
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

public enum ImproveError: Error, Equatable, Sendable {
    /// Not a picture, or a damaged one.
    case unreadable
    /// The result would be too large.
    case tooLarge
    /// The Clean model is missing or refused by Core ML.
    case modelUnavailable
    /// The Restore model isn't on the disk, or can't be read.
    case restoreUnavailable
    case cannotWrite
}
