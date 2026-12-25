import Foundation

/// Redraws lost detail. The app gives the real one, which needs MLX; tests give their own.
public protocol PictureRestorer: Sendable {
    /// The picture's color `factor` times as large; alpha is ignored. A cancelled task stops within a few seconds.
    func restore(_ picture: Bitmap, factor: Int, progress: @escaping @Sendable (Double) -> Void) async throws -> Bitmap
}

/// Keeps a redrawn picture's overall color near the original's.
enum ColorBalance {
    /// How far a channel's average may move, of its whole range.
    static let tolerance = 0.01

    /// Moves each channel back by what its average went past the tolerance. Alpha doesn't count.
    static func settle(_ result: inout Bitmap, like original: Bitmap) {
        let before = averages(original), after = averages(result)
        for c in 0..<3 {
            let shift = after[c] - before[c], most = tolerance * 255
            guard abs(shift) > most else { continue }
            let back = Int((shift > 0 ? most - shift : -most - shift).rounded(.awayFromZero))
            for i in stride(from: c, to: result.rgba.count, by: 4) { result.rgba[i] = UInt8(clamping: Int(result.rgba[i]) + back) }
        }
    }

    /// Red, green and blue, from 0 to 255.
    static func averages(_ picture: Bitmap) -> [Double] {
        var sums = [0, 0, 0]
        picture.rgba.withUnsafeBufferPointer { p in
            for i in stride(from: 0, to: p.count, by: 4) { for c in 0..<3 { sums[c] += Int(p[i + c]) } }
        }
        return sums.map { Double($0) / Double(picture.width * picture.height) }
    }
}
