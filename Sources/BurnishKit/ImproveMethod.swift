import Foundation

/// How a picture is improved.
public enum ImproveMethod: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Burnish picks from the picture's kind.
    case auto
    /// Enlarges by a whole number; every pixel stays a sharp square.
    case keepPixels
    /// Removes noise and compression, sharpens edges (Real-ESRGAN).
    case clean
    /// Redraws lost detail with a model downloaded apart (Kandinsky ImageSR 2.0). Up to a minute for a picture.
    case restore

    public var id: String { rawValue }

    /// What a library can get: Restore is too slow for thousands of pictures.
    public static let forLibrary: [ImproveMethod] = [.auto, .keepPixels, .clean]
}

/// How large the result is, beside the original.
public enum SizeChoice: Int, CaseIterable, Codable, Sendable, Identifiable {
    case same = 1, double = 2, quadruple = 4

    public var id: Int { rawValue }
    /// Results over 100 megapixels are refused.
    public static let largestResult = 100_000_000
    /// The longest side a result can have: larger ones can't be drawn on screen.
    public static let longestSide = 16_384

    public func result(width: Int, height: Int) -> (width: Int, height: Int) { (width * rawValue, height * rawValue) }

    public func fits(width: Int, height: Int) -> Bool {
        let size = result(width: width, height: height)
        return size.width * size.height <= Self.largestResult && max(size.width, size.height) <= Self.longestSide
    }

    /// The largest size that fits, or nil when even Same Size doesn't.
    public static func largest(width: Int, height: Int) -> SizeChoice? {
        allCases.last { $0.fits(width: width, height: height) }
    }
}
