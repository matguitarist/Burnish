import Foundation

/// Runs a network over a whole picture, square by square, and reduces each square to the size asked for, so the
/// picture at four times its size is never held in memory.
struct TileRunner {
    static let tile = 256
    static let scale = 4
    /// Each square overlaps its neighbors by this many pixels, where one fades into the other: the network never
    /// draws the shared part twice in exactly the same way, and a hard cut would show as a line.
    static let blend = 16
    /// Pixels around each square that only the network sees.
    static let context = 12
    static let step = tile - 2 * context - blend

    let network: any TileNetwork
    let size: SizeChoice

    static func count(width: Int, height: Int) -> Int {
        ((width + step - 1) / step) * ((height + step - 1) / step)
    }

    /// The picture's color, enlarged; alpha comes out opaque. `tileDone` is called after each square.
    /// With `skipsFlat`, squares of one single color are filled in without the network.
    func run(_ source: Bitmap, skipsFlat: Bool = false, tileDone: () -> Void) throws -> Bitmap {
        let step = Self.step, half = Self.blend / 2, factor = size.rawValue, reduction = Self.scale / factor
        let lanczos = reduction > 1 ? Lanczos(factor: reduction) : nil
        let side = (step + Self.blend) * factor  // what a square gives, shared parts included
        var out = Bitmap(width: source.width * factor, height: source.height * factor)
        var planes = [Float](repeating: 0, count: 3 * Self.tile * Self.tile)
        for y0 in stride(from: 0, to: source.height, by: step) {
            // One row of squares, blended from left to right, then blended under the row above.
            let top = max(y0 - half, 0), bottom = min(y0 + step + half, source.height)
            var row = Bitmap(width: out.width, height: (bottom - top) * factor)
            for x0 in stride(from: 0, to: source.width, by: step) {
                try Task.checkCancellation()
                let flat = fill(&planes, from: source, x: x0 - half - Self.context, y: y0 - half - Self.context)
                var square: [Float]
                if skipsFlat, flat {
                    square = [Float](repeating: 0, count: 3 * side * side)
                    for c in 0..<3 {
                        let value = planes[c * Self.tile * Self.tile]
                        for i in c * side * side..<(c + 1) * side * side { square[i] = value }
                    }
                } else {
                    square = reduce(try network.enlarge(planes), with: lanczos, side: side)
                }
                let left = max(x0 - half, 0), right = min(x0 + step + half, source.width)
                place(square, side: side, fromX: (left - x0 + half) * factor, fromY: (top - y0 + half) * factor,
                      on: &row, x: left * factor, width: (right - left) * factor, fade: x0 > 0 ? Self.blend * factor : 0)
                tileDone()
            }
            stack(row, on: &out, y: top * factor, fade: y0 > 0 ? Self.blend * factor : 0)
        }
        return out
    }

    /// The middle of the network's output, without the context, at the size asked for.
    private func reduce(_ output: [Float], with lanczos: Lanczos?, side: Int) -> [Float] {
        let large = Self.tile * Self.scale, start = Self.context * Self.scale
        let kept = large - 2 * start
        return output.withUnsafeBufferPointer { output in
            var square: [Float] = []
            square.reserveCapacity(3 * side * side)
            for c in 0..<3 {
                let plane = output.baseAddress! + c * large * large
                if let lanczos {
                    square += lanczos.reduce(plane, stride: large, x: start, y: start, width: kept, height: kept)
                } else {
                    for y in 0..<kept { square += UnsafeBufferPointer(start: plane + (start + y) * large + start, count: kept) }
                }
            }
            return square
        }
    }

    /// Writes a square on a row, fading it in over its first `fade` columns.
    private func place(_ square: [Float], side: Int, fromX: Int, fromY: Int, on row: inout Bitmap, x: Int, width: Int, fade: Int) {
        let rowWidth = row.width, height = row.height
        square.withUnsafeBufferPointer { square in
            row.rgba.withUnsafeMutableBufferPointer { out in
                for c in 0..<3 {
                    for j in 0..<height {
                        let from = square.baseAddress! + (c * side + fromY + j) * side + fromX
                        let to = out.baseAddress! + (j * rowWidth + x) * 4 + c
                        for i in 0..<min(fade, width) {
                            let weight = (Float(i) + 0.5) / Float(fade)
                            to[i * 4] = UInt8(Float(to[i * 4]) * (1 - weight) + min(max(from[i], 0), 1) * 255 * weight + 0.5)
                        }
                        for i in min(fade, width)..<width { to[i * 4] = UInt8(min(max(from[i], 0), 1) * 255 + 0.5) }
                    }
                }
            }
        }
    }

    /// Writes a row of squares on the picture, fading it in over its first `fade` lines.
    private func stack(_ row: Bitmap, on out: inout Bitmap, y: Int, fade: Int) {
        let bytes = row.width * 4
        out.rgba.withUnsafeMutableBufferPointer { out in
            row.rgba.withUnsafeBufferPointer { row in
                for j in 0..<row.count / bytes {
                    let from = row.baseAddress! + j * bytes, to = out.baseAddress! + (y + j) * bytes
                    if j < fade {
                        let weight = (Float(j) + 0.5) / Float(fade)
                        for i in 0..<bytes { to[i] = UInt8(Float(to[i]) * (1 - weight) + Float(from[i]) * weight + 0.5) }
                    } else {
                        to.update(from: from, count: bytes)
                    }
                }
            }
        }
    }

    /// Copies one square, mirrored past the picture's edges. True when it is all one color.
    private func fill(_ planes: inout [Float], from source: Bitmap, x: Int, y: Int) -> Bool {
        let tile = Self.tile
        let columns = (0..<tile).map { Self.mirror(x + $0, source.width) * 4 }
        var flat = true
        planes.withUnsafeMutableBufferPointer { planes in
            source.rgba.withUnsafeBufferPointer { rgba in
                let first = Self.mirror(y, source.height) * source.width * 4 + columns[0]
                for j in 0..<tile {
                    let row = Self.mirror(y + j, source.height) * source.width * 4
                    for i in 0..<tile {
                        let from = row + columns[i], to = j * tile + i
                        for c in 0..<3 {
                            planes[c * tile * tile + to] = Float(rgba[from + c]) / 255
                            if rgba[from + c] != rgba[first + c] { flat = false }
                        }
                    }
                }
            }
        }
        return flat
    }

    static func mirror(_ value: Int, _ count: Int) -> Int {
        guard count > 1 else { return 0 }
        var value = value
        while value < 0 || value >= count { value = value < 0 ? -value : 2 * count - 2 - value }
        return value
    }
}
