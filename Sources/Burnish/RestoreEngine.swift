import BurnishKit
import BurnishRestore
import Foundation

/// The Restore model, for `Improver`.
nonisolated struct RestoreEngine: PictureRestorer {
    let restorer: Restorer

    @concurrent
    func restore(_ picture: Bitmap, factor: Int, progress: @escaping @Sendable (Double) -> Void) async throws -> Bitmap {
        var rgb = [UInt8](repeating: 0, count: picture.width * picture.height * 3)
        for i in 0..<picture.width * picture.height { for c in 0..<3 { rgb[i * 3 + c] = picture.rgba[i * 4 + c] } }
        let result: RestorePicture
        do {
            result = try await restorer.restore(RestorePicture(width: picture.width, height: picture.height, rgb: rgb), factor: factor, progress: progress)
        } catch RestoreError.modelUnavailable {
            throw ImproveError.restoreUnavailable
        }
        var rgba = [UInt8](repeating: 255, count: result.width * result.height * 4)
        for i in 0..<result.width * result.height { for c in 0..<3 { rgba[i * 4 + c] = result.rgb[i * 3 + c] } }
        return Bitmap(width: result.width, height: result.height, rgba: rgba)
    }
}
