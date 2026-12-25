import Foundation

/// How one side of a picture is cut in parts that overlap, all the same size.
struct Cut: Equatable {
    /// The model and the autoencoder both work on whole steps of 16 px.
    static let grain = 16

    let length: Int
    let side: Int
    let starts: [Int]

    /// As few parts as fit in `largest`, sharing about `overlap` with the next. `length` and `largest` are whole steps.
    init(length: Int, largest: Int, overlap: Int) {
        precondition(length % Self.grain == 0 && largest % Self.grain == 0 && overlap < largest)
        self.length = length
        guard length > largest else {
            side = length
            starts = [0]
            return
        }
        let count = (length - overlap + largest - overlap - 1) / (largest - overlap)
        let side = min(Self.up((length + (count - 1) * overlap + count - 1) / count), largest)
        self.side = side
        starts = (0..<count).map { ($0 * (length - side) / (count - 1) + Self.grain / 2) / Self.grain * Self.grain }
    }

    /// The next whole step.
    static func up(_ value: Int) -> Int { (value + grain - 1) / grain * grain }

    /// How much each point of a part counts: it fades over what it shares with its neighbors. With `shrink`, for a result
    /// that many times smaller.
    func share(of index: Int, shrink: Int = 1) -> [Float] {
        let before = index == 0 ? 0 : (starts[index - 1] + side - starts[index]) / shrink
        let after = index == starts.count - 1 ? 0 : (starts[index] + side - starts[index + 1]) / shrink
        let count = side / shrink
        return (0..<count).map { i in
            func fade(_ i: Int, over length: Int) -> Float { i >= length ? 1 : 0.5 - 0.5 * cos(.pi * (Float(i) + 0.5) / Float(length)) }
            return fade(i, over: before) * fade(count - 1 - i, over: after)
        }
    }
}

/// Overlapping parts added up, each point counted by its part's shares.
struct PartSum {
    let width: Int, height: Int, channels: Int
    private var sum: [Float]
    private var weight: [Float]

    init(width: Int, height: Int, channels: Int) {
        self.width = width
        self.height = height
        self.channels = channels
        sum = [Float](repeating: 0, count: width * height * channels)
        weight = [Float](repeating: 0, count: width * height)
    }

    mutating func add(_ part: [Float], x left: Int, y top: Int, across: [Float], down: [Float]) {
        precondition(part.count == across.count * down.count * channels && left + across.count <= width && top + down.count <= height)
        let (width, channels) = (width, channels)
        sum.withUnsafeMutableBufferPointer { sum in
            weight.withUnsafeMutableBufferPointer { weight in
                part.withUnsafeBufferPointer { part in
                    for y in 0..<down.count {
                        for x in 0..<across.count {
                            let share = down[y] * across[x], to = (top + y) * width + left + x, from = y * across.count + x
                            weight[to] += share
                            for c in 0..<channels { sum[to * channels + c] += part[from * channels + c] * share }
                        }
                    }
                }
            }
        }
    }

    /// The picture, row by row.
    func result() -> [Float] {
        var out = sum
        for i in 0..<width * height {
            let total = max(weight[i], 1e-8)
            for c in 0..<channels { out[i * channels + c] /= total }
        }
        return out
    }
}
