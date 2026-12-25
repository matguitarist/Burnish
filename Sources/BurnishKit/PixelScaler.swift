import Foundation

/// Keep Pixels: every pixel becomes a square of factor × factor equal pixels.
public enum PixelScaler {
    public static func enlarge(_ bitmap: Bitmap, by factor: Int) -> Bitmap {
        guard factor > 1 else { return bitmap }
        let width = bitmap.width * factor, height = bitmap.height * factor
        var out = [UInt8](repeating: 0, count: width * height * 4)
        out.withUnsafeMutableBytes { raw in
            let out = raw.bindMemory(to: UInt32.self)
            bitmap.rgba.withUnsafeBytes { raw in
                for y in 0..<bitmap.height {
                    let row = out.baseAddress! + y * factor * width
                    var x = 0
                    for sx in 0..<bitmap.width {
                        let pixel = raw.loadUnaligned(fromByteOffset: (y * bitmap.width + sx) * 4, as: UInt32.self)
                        for _ in 0..<factor { row[x] = pixel; x += 1 }
                    }
                    for copy in 1..<factor { memcpy(row + copy * width, row, width * 4) }
                }
            }
        }
        return Bitmap(width: width, height: height, rgba: out)
    }
}
