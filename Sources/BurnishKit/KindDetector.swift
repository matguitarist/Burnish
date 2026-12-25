import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Tells photos, artwork and pixel art apart: pixel art by its pixels, the others with the Mac's own classifier.
public enum KindDetector {
    public static func kind(of picture: LoadedPicture) async -> PictureKind {
        // A camera signed it.
        let camera = picture.origin.details.properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        if camera?[kCGImagePropertyTIFFModel] != nil { return .photo }
        let bitmap = picture.bitmap, signs = Signs(bitmap)
        if signs.isPixelArt(width: bitmap.width, height: bitmap.height) { return .pixelArt }
        // Clear backgrounds and large even areas are drawn; boxes, logos and posters have lettering.
        if signs.hasClearPixels || signs.flat > 0.3 { return .artwork }
        guard let image = picture.image, let found = try? await ClassifyImageRequest().perform(on: image) else { return .artwork }
        let drawn: Set = ["illustrations", "painting", "sign", "document", "graffiti", "screenshot"]
        return found.contains { drawn.contains($0.identifier) && $0.confidence >= 0.1 } ? .artwork : .photo
    }

    /// What is measured. Clear pixels don't count.
    struct Signs {
        /// Different colors; counting stops past 4096.
        var colors = 0
        var visible = 0
        /// Neighbors of exactly the same color, among all neighbors.
        var flat = 0.0
        /// Edges where a pixel lies halfway between both sides (smoothing), among all strong edges.
        var smoothed = 0.0
        var edges = 0
        /// The side of the squares the picture is made of; 1 when there are none.
        var grid = 1
        var hasClearPixels = false
        /// Black, white and the grays between.
        var isGray = false

        /// Game consoles draw with a palette of up to 256 colors; other pictures have thousands. A logo saved with a
        /// palette is given away by its clear background and smoothed edges.
        func isPixelArt(width: Int, height: Int) -> Bool {
            guard visible > 0, edges > 0 else { return false }
            // A gray photo has at most 256 shades too; consoles that draw in gray have 4 to 16.
            if isGray, colors > 32 { return false }
            if grid > 1 { return colors <= 4096 }
            return colors <= 256 && max(width, height) <= 1024 && (!hasClearPixels || smoothed < 0.3)
        }

        init(_ bitmap: Bitmap) {
            let width = bitmap.width, height = bitmap.height
            var seen = Set<UInt32>()
            var pairs = 0, equal = 0, soft = 0, hard = 0
            bitmap.rgba.withUnsafeBufferPointer { p in
                func color(_ i: Int) -> UInt32 { UInt32(p[i]) << 16 | UInt32(p[i + 1]) << 8 | UInt32(p[i + 2]) }
                func distance(_ a: Int, _ b: Int) -> Int {
                    max(abs(Int(p[a]) - Int(p[b])), abs(Int(p[a + 1]) - Int(p[b + 1])), abs(Int(p[a + 2]) - Int(p[b + 2])))
                }
                for (step, lines, length) in [(4, height, width), (width * 4, width, height)] {
                    let lineStep = step == 4 ? width * 4 : 4
                    for line in 0..<lines {
                        for n in 0..<max(length - 1, 0) {
                            let i = line * lineStep + n * step, next = i + step
                            guard p[i + 3] > 0 else { continue }
                            if step == 4 {
                                visible += 1
                                if seen.count <= 4096 { seen.insert(color(i)) }
                            }
                            guard p[next + 3] > 0 else { continue }
                            pairs += 1
                            let d = distance(i, next)
                            if d == 0 { equal += 1 }
                            guard n + 2 < length, p[next + step + 3] > 0, distance(i, next + step) > 48 else { continue }
                            let after = distance(next, next + step)
                            if d > 12, after > 12, d + after <= distance(i, next + step) + 12 { soft += 1 } else { hard += 1 }
                        }
                    }
                }
            }
            colors = seen.count
            isGray = seen.allSatisfy { $0 >> 16 == $0 & 0xFF && $0 >> 8 & 0xFF == $0 & 0xFF }
            // A few clear dots, as in some screenshots, don't make a clear background.
            let clear = stride(from: 3, to: bitmap.rgba.count, by: 4).reduce(0) { $0 + (bitmap.rgba[$1] < 255 ? 1 : 0) }
            hasClearPixels = clear * 20 > width * height
            flat = Double(equal) / Double(max(pairs, 1))
            edges = soft + hard
            smoothed = Double(soft) / Double(max(edges, 1))
            grid = Self.grid(of: bitmap)
        }

        /// The largest square every color change lines up with, up to 16.
        static func grid(of bitmap: Bitmap) -> Int {
            let width = bitmap.width, height = bitmap.height
            guard width >= 32, height >= 32 else { return 1 }
            var columns = [Int](repeating: 0, count: width)
            bitmap.rgba.withUnsafeBytes { raw in
                for y in stride(from: 0, to: height, by: max(height / 200, 1)) {
                    for x in 1..<width {
                        let i = (y * width + x) * 4
                        if raw.loadUnaligned(fromByteOffset: i, as: UInt32.self) != raw.loadUnaligned(fromByteOffset: i - 4, as: UInt32.self) { columns[x] += 1 }
                    }
                }
            }
            let total = columns.reduce(0, +)
            guard total > 0 else { return 1 }
            for size in stride(from: 16, through: 2, by: -1) {
                let aligned = stride(from: size, to: width, by: size).reduce(0) { $0 + columns[$1] }
                if Double(aligned) > 0.98 * Double(total) { return size }
            }
            return 1
        }
    }
}
