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

/// Brings back lost detail with Kandinsky ImageSR 2.0, in parts cut to fit the picture.
///
/// Work runs on a thread of its own, one picture at a time: a part takes up to half a minute.
public actor Restorer {
    /// How much the model may invent: 0 stays close to the original, 8 the furthest.
    public static let creativities = 0...8
    private static let strengths: [Int: [Float]] = [
        1: [0.005, 0.015, 0.025, 0.035, 0.05, 0.07, 0.086, 0.10, 0.118],
        2: [0.07, 0.086, 0.118, 0.134, 0.15, 0.18, 0.21, 0.27, 0.30],
        4: [0.17, 0.1885, 0.207, 0.2255, 0.244, 0.278, 0.312, 0.346, 0.38],
    ]
    /// Made for squares of 1024 px, the model also works on others and on rectangles. Parts this large, cut to fit the
    /// picture, leave the least drawn twice and stay under 8 GB.
    static let largestSide = 1152
    /// Smaller pictures go on past their edges up to here.
    static let smallestSide = 512
    /// What two parts share, where one fades into the other.
    private static let overlap = 128
    /// The autoencoder works in smaller pieces: a whole square would take 9 GB instead of 2.4 GB.
    private static let pieceSide = 512, pieceOverlap = 64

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
        // Without this, a problem inside MLX (no memory left) would end the app.
        try withError { try work(source, factor: factor, creativity: creativity, progress: progress) }
    }

    private func work(_ source: RestorePicture, factor: Int, creativity: Int, progress: @Sendable (Double) -> Void) throws -> RestorePicture {
        guard let strength = Self.strengths[factor]?[creativity], let index = RestoreTransformer.strengths.firstIndex(of: strength)
        else { throw RestoreError.unsupportedSize(factor) }
        let (coder, transformer) = try loaded()
        // The result's size, in whole steps.
        func full(_ length: Int) -> Int { max(Cut.up(length * factor), Self.smallestSide) }
        let picture = Self.padded(source, width: full(source.width) / factor, height: full(source.height) / factor)
        let columns = Cut(length: picture.width * factor, largest: Self.largestSide, overlap: Self.overlap)
        let rows = Cut(length: picture.height * factor, largest: Self.largestSide, overlap: Self.overlap)
        var sum = PartSum(width: columns.length, height: rows.length, channels: 3)
        let pixels = MLXArray(picture.rgb, [picture.height, picture.width, 3])
        let count = Double(rows.starts.count * columns.starts.count)
        var done = 0.0
        for (row, top) in rows.starts.enumerated() {
            for (column, left) in columns.starts.enumerated() {
                let before = done
                /// `from` and `to` are this stage's place in the work on one part.
                func report(_ part: Double, from: Double, to: Double) { progress((before + from + (to - from) * part) / count) }
                let cut = pixels[top / factor..<(top + rows.side) / factor, left / factor..<(left + columns.side) / factor].asType(.float32) / 255
                let part = clip(factor == 1 ? cut : Self.enlarged(cut, width: columns.side, height: rows.side), min: 0, max: 1)
                let latent = try inPieces(part, shrink: 8, grow: 1, channels: 16, coder.encode) { report($0, from: 0, to: 0.1) }
                let change = try transformer(latent, strength: index) {
                    try Task.checkCancellation()
                    report($0, from: 0.1, to: 0.8)
                }
                // Each stage ends before the next: a third of the memory.
                let better = latent - strength * change.asType(.float32)
                eval(better)
                let restored = try inPieces(better, shrink: 1, grow: 8, channels: 3, coder.decode) { report($0, from: 0.8, to: 1) }
                sum.add(restored.asArray(Float.self), x: left, y: top, across: columns.share(of: column), down: rows.share(of: row))
                done += 1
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

    /// Runs one half of the autoencoder in pieces that overlap. `shrink` and `grow` say how the result's size follows
    /// the input's.
    private func inPieces(_ input: MLXArray, shrink: Int, grow: Int, channels: Int, _ stage: (MLXArray) -> MLXArray,
                          progress: (Double) -> Void) throws -> MLXArray {
        // In pixels, whichever side of the autoencoder the input is on.
        let rows = Cut(length: input.dim(0) * grow, largest: Self.pieceSide, overlap: Self.pieceOverlap)
        let columns = Cut(length: input.dim(1) * grow, largest: Self.pieceSide, overlap: Self.pieceOverlap)
        var sum = PartSum(width: columns.length / shrink, height: rows.length / shrink, channels: channels)
        var done = 0
        for (row, top) in rows.starts.enumerated() {
            for (column, left) in columns.starts.enumerated() {
                try Task.checkCancellation()
                let piece = input[top / grow..<(top + rows.side) / grow, left / grow..<(left + columns.side) / grow].expandedDimensions(axis: 0)
                sum.add(stage(piece).asArray(Float.self), x: left / shrink, y: top / shrink,
                        across: columns.share(of: column, shrink: shrink), down: rows.share(of: row, shrink: shrink))
                done += 1
                progress(Double(done) / Double(rows.starts.count * columns.starts.count))
            }
        }
        return MLXArray(sum.result(), [sum.height, sum.width, channels])
    }

    // MARK: Pixels

    /// The picture at this size, its last row and column going on.
    static func padded(_ source: RestorePicture, width: Int, height: Int) -> RestorePicture {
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

    private static func cropped(_ sum: PartSum, width: Int, height: Int) -> RestorePicture {
        let all = sum.result()
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            for i in 0..<width * 3 { rgb[y * width * 3 + i] = UInt8((min(max(all[y * sum.width * 3 + i], 0), 1) * 255).rounded(.toNearestOrEven)) }
        }
        return RestorePicture(width: width, height: height, rgb: rgb)
    }

    /// Bicubic, the way the model saw enlarged pictures when it learned.
    static func enlarged(_ picture: MLXArray, width: Int, height: Int) -> MLXArray {
        func along(_ x: MLXArray, axis: Int, to side: Int) -> MLXArray {
            let count = x.dim(axis), a: Float = -0.75
            let place = (MLXArray(0..<side).asType(.float32) + 0.5) * (Float(count) / Float(side)) - 0.5
            let base = floor(place), t = place - base, u = 1 - t
            let shares = [a * (u * u) * t, ((a + 2) * t - (a + 3)) * (t * t) + 1, ((a + 2) * u - (a + 3)) * (u * u) + 1, a * (t * t) * u]
            let first = base.asType(.int32) - 1
            return shares.enumerated().map { n, share in
                take(x, clip(first + n, min: 0, max: count - 1), axis: axis) * share.reshaped(axis == 0 ? [side, 1, 1] : [1, side, 1])
            }.reduce(MLXArray(Float(0)), +)
        }
        return along(along(picture, axis: 0, to: height), axis: 1, to: width)
    }
}
