import Foundation

/// Clear backgrounds: the color hidden under them must not bleed into the edges of the result.
enum Transparency {
    /// Alpha as a gray, opaque picture.
    static func alphaAsGray(_ source: Bitmap) -> Bitmap {
        var gray = source
        for i in stride(from: 0, to: gray.rgba.count, by: 4) {
            let a = source.rgba[i + 3]
            gray.rgba[i] = a; gray.rgba[i + 1] = a; gray.rgba[i + 2] = a; gray.rgba[i + 3] = 255
        }
        return gray
    }

    static func setAlpha(of result: inout Bitmap, from source: Bitmap) {
        for i in stride(from: 3, to: result.rgba.count, by: 4) { result.rgba[i] = source.rgba[i] }
    }

    /// Alpha from the enlarged gray picture; where the original's alpha is the same all around, exactly that.
    static func setAlpha(of result: inout Bitmap, fromGray gray: Bitmap, source: Bitmap, factor: Int) {
        let width = source.width, height = source.height
        for sy in 0..<height {
            for sx in 0..<width {
                let value = source.rgba[(sy * width + sx) * 4 + 3]
                var isFlat = true
                for ny in max(sy - 1, 0)...min(sy + 1, height - 1) where isFlat {
                    for nx in max(sx - 1, 0)...min(sx + 1, width - 1) where source.rgba[(ny * width + nx) * 4 + 3] != value {
                        isFlat = false
                        break
                    }
                }
                for y in sy * factor..<(sy + 1) * factor {
                    for x in sx * factor..<(sx + 1) * factor {
                        let i = (y * result.width + x) * 4
                        result.rgba[i + 3] = isFlat ? value : gray.rgba[i]
                    }
                }
            }
        }
    }

    /// Gives clear pixels the color of the nearest visible ones, through smaller and smaller averages. Half-clear
    /// pixels keep their own color.
    static func spreadColor(_ source: Bitmap) -> Bitmap {
        struct Level { var width: Int, height: Int, color: [Float], weight: [Float] }
        let count = source.width * source.height
        var levels = [Level(width: source.width, height: source.height,
                            color: [Float](repeating: 0, count: count * 3), weight: [Float](repeating: 0, count: count))]
        for i in 0..<count {
            let a = Float(source.rgba[i * 4 + 3]) / 255
            levels[0].weight[i] = a
            for c in 0..<3 { levels[0].color[i * 3 + c] = Float(source.rgba[i * 4 + c]) * a }
        }
        while let last = levels.last, last.width > 1 || last.height > 1 {
            let width = (last.width + 1) / 2, height = (last.height + 1) / 2
            var next = Level(width: width, height: height, color: [Float](repeating: 0, count: width * height * 3),
                             weight: [Float](repeating: 0, count: width * height))
            for y in 0..<last.height {
                for x in 0..<last.width {
                    let from = y * last.width + x, to = y / 2 * width + x / 2
                    next.weight[to] += last.weight[from]
                    for c in 0..<3 { next.color[to * 3 + c] += last.color[from * 3 + c] }
                }
            }
            levels.append(next)
        }
        var out = source
        for y in 0..<source.height {
            for x in 0..<source.width where source.rgba[(y * source.width + x) * 4 + 3] == 0 {
                for (n, level) in levels.enumerated().dropFirst() {
                    let i = (y >> n) * level.width + (x >> n)
                    guard level.weight[i] > 0 else { continue }
                    for c in 0..<3 {
                        out.rgba[(y * source.width + x) * 4 + c] = UInt8(min(level.color[i * 3 + c] / level.weight[i] + 0.5, 255))
                    }
                    break
                }
            }
        }
        return out
    }
}
