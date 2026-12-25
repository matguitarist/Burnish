import Foundation
import MLX

/// Red, green and blue, 8 bits each, row by row, in sRGB.
public struct RestorePicture: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public var rgb: [UInt8]

    public init(width: Int, height: Int, rgb: [UInt8]) {
        precondition(width > 0 && height > 0 && rgb.count == width * height * 3)
        self.width = width
        self.height = height
        self.rgb = rgb
    }
}

/// Brings back lost detail with Kandinsky ImageSR 2.0, in squares of 1024 px.
///
/// Work runs on a thread of its own, one picture at a time: a square takes seconds.
public actor Restorer {
    /// How much the model may invent: 0 stays close to the original, 8 the furthest.
    public static let creativities = 0...8
    private static let strengths: [Int: [Float]] = [
        1: [0.005, 0.015, 0.025, 0.035, 0.05, 0.07, 0.086, 0.10, 0.118],
        2: [0.07, 0.086, 0.118, 0.134, 0.15, 0.18, 0.21, 0.27, 0.30],
        4: [0.17, 0.1885, 0.207, 0.2255, 0.244, 0.278, 0.312, 0.346, 0.38],
    ]
    private static let side = RestoreTransformer.side * 8
    /// The autoencoder works in smaller pieces: a whole square would take 9 GB instead of 2.4 GB.
    private static let pieceSide = 512

    private let queue = DispatchSerialQueue(label: "Burnish.Restorer", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let folder: URL
    private var model: (coder: LatentCoder, transformer: RestoreTransformer)?

    /// `folder` has the model's `vae` and `transformer` folders. Nothing is read before the first picture.
    public init(folder: URL) { self.folder = folder }

    /// Frees the model's memory; the next picture loads it again.
    public func unload() {
        model = nil
        Memory.clearCache()
    }

    /// The picture `factor` times as large (1, 2 or 4). A cancelled task stops within a few seconds.
    public func restore(_ source: RestorePicture, factor: Int, creativity: Int = 4,
                        progress: @Sendable (Double) -> Void = { _ in }) throws -> RestorePicture {
        guard let strength = Self.strengths[factor]?[creativity], let index = RestoreTransformer.strengths.firstIndex(of: strength)
        else { throw RestoreError.unsupportedSize(factor) }
        let (coder, transformer) = try loaded()
        let small = Self.side / factor, step = small * 3 / 4
        let picture = Self.padded(source, to: small)
        let tops = Squares.starts(length: picture.height, side: small, step: step)
        let lefts = Squares.starts(length: picture.width, side: small, step: step)
        var sum = SquareSum(width: picture.width * factor, height: picture.height * factor, channels: 3)
        let pixels = MLXArray(picture.rgb, [picture.height, picture.width, 3])
        var done = 0
        for top in tops {
            for left in lefts {
                try Task.checkCancellation()
                let cut = pixels[top..<top + small, left..<left + small].asType(.float32) / 255
                let square = clip(factor == 1 ? cut : Self.enlarged(cut, to: Self.side), min: 0, max: 1)
                let latent = try inPieces(square, shrink: 8, grow: 1, channels: 16, coder.encode)
                let better = latent - strength * transformer(latent, strength: index).asType(.float32)
                // Each stage ends before the next: a third of the memory.
                eval(better)
                try Task.checkCancellation()
                let restored = try inPieces(better, shrink: 1, grow: 8, channels: 3, coder.decode)
                sum.add(restored.asArray(Float.self), x: left * factor, y: top * factor,
                        across: Squares.ramp(Self.side, isFirst: left == lefts.first, isLast: left == lefts.last),
                        down: Squares.ramp(Self.side, isFirst: top == tops.first, isLast: top == tops.last))
                done += 1
                progress(Double(done) / Double(tops.count * lefts.count))
            }
        }
        return Self.cropped(sum, width: source.width * factor, height: source.height * factor)
    }

    private func loaded() throws -> (LatentCoder, RestoreTransformer) {
        if let model { return model }
        Memory.cacheLimit = 1_000_000_000
        let coder = try LatentCoder(Weights(folder: folder.appending(path: "vae")))
        let transformer = try RestoreTransformer(Weights(folder: folder.appending(path: "transformer")))
        model = (coder, transformer)
        return (coder, transformer)
    }

    /// Runs one half of the autoencoder over a square in pieces that overlap. `shrink` and `grow` say how the
    /// result's size follows the input's.
    private func inPieces(_ input: MLXArray, shrink: Int, grow: Int, channels: Int, _ stage: (MLXArray) -> MLXArray) throws -> MLXArray {
        // In pixels, whichever side of the autoencoder the input is on.
        let pixels = input.dim(0) * grow, (starts, piece) = Squares.pieces(length: pixels, side: Self.pieceSide)
        let out = pixels / shrink
        var sum = SquareSum(width: out, height: out, channels: channels)
        for top in starts {
            for left in starts {
                try Task.checkCancellation()
                let part = input[top / grow..<(top + piece) / grow, left / grow..<(left + piece) / grow].expandedDimensions(axis: 0)
                let side = piece / shrink
                sum.add(stage(part).asArray(Float.self), x: left / shrink, y: top / shrink,
                        across: Squares.ramp(side, isFirst: left == 0, isLast: left + piece == pixels),
                        down: Squares.ramp(side, isFirst: top == 0, isLast: top + piece == pixels))
            }
        }
        return MLXArray(sum.result(), [out, out, channels])
    }

    // MARK: Pixels

    /// At least `side` px each way: the last row and column go on.
    static func padded(_ source: RestorePicture, to side: Int) -> RestorePicture {
        let width = max(source.width, side), height = max(source.height, side)
        guard width > source.width || height > source.height else { return source }
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            for x in 0..<width {
                let from = (min(y, source.height - 1) * source.width + min(x, source.width - 1)) * 3, to = (y * width + x) * 3
                for c in 0..<3 { rgb[to + c] = source.rgb[from + c] }
            }
        }
        return RestorePicture(width: width, height: height, rgb: rgb)
    }

    private static func cropped(_ sum: SquareSum, width: Int, height: Int) -> RestorePicture {
        let all = sum.result()
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            for i in 0..<width * 3 { rgb[y * width * 3 + i] = UInt8((min(max(all[y * sum.width * 3 + i], 0), 1) * 255).rounded(.toNearestOrEven)) }
        }
        return RestorePicture(width: width, height: height, rgb: rgb)
    }

    /// Bicubic, the way the model saw enlarged pictures when it learned.
    static func enlarged(_ picture: MLXArray, to side: Int) -> MLXArray {
        func along(_ x: MLXArray, axis: Int) -> MLXArray {
            let count = x.dim(axis), a: Float = -0.75
            let place = (MLXArray(0..<side).asType(.float32) + 0.5) * (Float(count) / Float(side)) - 0.5
            let base = floor(place), t = place - base, u = 1 - t
            let shares = [a * (u * u) * t, ((a + 2) * t - (a + 3)) * (t * t) + 1, ((a + 2) * u - (a + 3)) * (u * u) + 1, a * (t * t) * u]
            let first = base.asType(.int32) - 1
            return shares.enumerated().map { n, share in
                take(x, clip(first + n, min: 0, max: count - 1), axis: axis) * share.reshaped(axis == 0 ? [side, 1, 1] : [1, side, 1])
            }.reduce(MLXArray(Float(0)), +)
        }
        return along(along(picture, axis: 0), axis: 1)
    }
}
