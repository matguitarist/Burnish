import Accelerate
import Foundation

/// Reduces a plane by a whole number with a Lanczos filter, centered: pixel n of the result is the middle of
/// the factor × factor square it stands for.
struct Lanczos: Sendable {
    let factor: Int
    /// Pixels read before the first square, and after the last.
    let margin: Int
    private let kernel: [Float]

    init(factor: Int, lobes: Int = 3) {
        precondition(factor > 1)
        self.factor = factor
        let taps = 2 * lobes * factor
        margin = lobes * factor - factor / 2
        func sinc(_ x: Double) -> Double { x == 0 ? 1 : sin(.pi * x) / (.pi * x) }
        let weights = (0..<taps).map { k in
            let x = (Double(k) + 0.5 - Double(lobes * factor)) / Double(factor)
            return sinc(x) * sinc(x / Double(lobes))
        }
        let sum = weights.reduce(0, +)
        kernel = weights.map { Float($0 / sum) }
    }

    /// Reduces the width × height square that starts at (x, y) of a plane `stride` wide. The plane has `margin`
    /// pixels around that square; width and height are multiples of the factor.
    func reduce(_ plane: UnsafePointer<Float>, stride: Int, x: Int, y: Int, width: Int, height: Int) -> [Float] {
        let outWidth = width / factor, outHeight = height / factor, rows = height + 2 * margin
        let taps = vDSP_Length(kernel.count)
        // Rows first, then turned on the side so columns are rows too.
        var narrow = [Float](repeating: 0, count: outWidth * rows)
        var turned = [Float](repeating: 0, count: outWidth * rows)
        var reduced = [Float](repeating: 0, count: outWidth * outHeight)
        var out = reduced
        narrow.withUnsafeMutableBufferPointer { narrow in
            for row in 0..<rows {
                vDSP_desamp(plane + (y - margin + row) * stride + x - margin, vDSP_Stride(factor), kernel,
                            narrow.baseAddress! + row * outWidth, vDSP_Length(outWidth), taps)
            }
        }
        vDSP_mtrans(narrow, 1, &turned, 1, vDSP_Length(outWidth), vDSP_Length(rows))
        turned.withUnsafeBufferPointer { turned in
            reduced.withUnsafeMutableBufferPointer { reduced in
                for column in 0..<outWidth {
                    vDSP_desamp(turned.baseAddress! + column * rows, vDSP_Stride(factor), kernel,
                                reduced.baseAddress! + column * outHeight, vDSP_Length(outHeight), taps)
                }
            }
        }
        vDSP_mtrans(reduced, 1, &out, 1, vDSP_Length(outHeight), vDSP_Length(outWidth))
        return out
    }
}
