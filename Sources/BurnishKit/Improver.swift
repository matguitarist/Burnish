import Foundation

/// Improves a picture's pixels with a method, at a size.
public struct Improver: Sendable {
    /// The Clean model; not needed for Keep Pixels. Restore uses it for clear backgrounds.
    private let network: (any TileNetwork)?
    private let restorer: (any PictureRestorer)?

    public init(network: (any TileNetwork)?, restorer: (any PictureRestorer)? = nil) {
        self.network = network
        self.restorer = restorer
    }

    /// Off the main thread. `progress` goes from 0 to 1; a cancelled task stops within one square, or a few seconds
    /// with Restore.
    @concurrent
    public func improve(_ source: Bitmap, method: ImproveMethod, size: SizeChoice,
                        progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Bitmap {
        guard size.fits(width: source.width, height: source.height) else { throw ImproveError.tooLarge }
        if method == .keepPixels { return PixelScaler.enlarge(source, by: size.rawValue) }
        if method == .restore { return try await restore(source, size: size, progress: progress) }
        guard let network else { throw ImproveError.modelUnavailable }
        let runner = TileRunner(network: network, size: size)
        let isTransparent = source.isTransparent
        // Alpha is enlarged on its own, except at the same size, where it doesn't change.
        let passes = isTransparent && size != .same ? 2 : 1
        let total = TileRunner.count(width: source.width, height: source.height) * passes
        var done = 0
        let tileDone = { done += 1; progress(Double(done) / Double(total)) }
        var result = try runner.run(isTransparent ? Transparency.spreadColor(source) : source, tileDone: tileDone)
        guard isTransparent else { return result }
        if size == .same {
            Transparency.setAlpha(of: &result, from: source)
        } else {
            let alpha = try runner.run(Transparency.alphaAsGray(source), skipsFlat: true, tileDone: tileDone)
            Transparency.setAlpha(of: &result, fromGray: alpha, source: source, factor: size.rawValue)
        }
        return result
    }

    private func restore(_ source: Bitmap, size: SizeChoice, progress: @escaping @Sendable (Double) -> Void) async throws -> Bitmap {
        guard let restorer else { throw ImproveError.restoreUnavailable }
        let isTransparent = source.isTransparent, opaque = isTransparent ? Transparency.spreadColor(source) : source
        var result = try await restorer.restore(opaque, factor: size.rawValue, progress: progress)
        ColorBalance.settle(&result, like: opaque)
        guard isTransparent else { return result }
        if size == .same {
            Transparency.setAlpha(of: &result, from: source)
        } else {
            // Only the color is redrawn: the outline is Clean's.
            guard let network else { throw ImproveError.modelUnavailable }
            let alpha = try TileRunner(network: network, size: size).run(Transparency.alphaAsGray(source), skipsFlat: true, tileDone: {})
            Transparency.setAlpha(of: &result, fromGray: alpha, source: source, factor: size.rawValue)
        }
        return result
    }
}
