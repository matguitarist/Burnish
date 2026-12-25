import Foundation

/// How a picture is cut in squares that overlap, and put together again.
enum Squares {
    /// Where squares of `side` start along `length`, `step` apart; the last one ends with the picture.
    static func starts(length: Int, side: Int, step: Int) -> [Int] {
        guard length > side else { return [0] }
        var starts = Array(stride(from: 0, to: length - side, by: step))
        if starts[starts.count - 1] + side < length { starts.append(length - side) }
        return starts
    }

    /// Pieces for the autoencoder: as few as fit in `side` with a quarter of overlap, all the same size, on 16 px.
    static func pieces(length: Int, side: Int, overlap: Double = 0.25) -> (starts: [Int], side: Int) {
        guard length > side else { return ([0], length) }
        let count = 1 + Int((Double(length - side) / (Double(side) * (1 - overlap))).rounded(.up))
        let even = Int(((Double(length) + Double(count - 1) * Double(side) * overlap) / Double(count) / 16).rounded(.up)) * 16
        let piece = min(side, even)
        let starts = (0..<count).map { Int((Double($0 * (length - piece)) / Double(count - 1) / 16).rounded(.toNearestOrEven)) * 16 }
        return (starts, piece)
    }

    /// How much a square counts along one side: less near its edges, except at the picture's own.
    static func ramp(_ side: Int, isFirst: Bool, isLast: Bool) -> [Float] {
        (0..<side).map { i in
            if isFirst && i < side / 2 || isLast && i >= side / 2 { return 1 }
            return 0.5 - 0.5 * cos(2 * .pi * Float(i) / Float(side))
        }
    }
}

/// Overlapping squares added up, each point counted by its square's ramps.
struct SquareSum {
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

    mutating func add(_ square: [Float], x left: Int, y top: Int, across: [Float], down: [Float]) {
        precondition(square.count == across.count * down.count * channels && left + across.count <= width && top + down.count <= height)
        let (width, channels) = (width, channels)
        sum.withUnsafeMutableBufferPointer { sum in
            weight.withUnsafeMutableBufferPointer { weight in
                square.withUnsafeBufferPointer { square in
                    for y in 0..<down.count {
                        for x in 0..<across.count {
                            let share = down[y] * across[x], to = (top + y) * width + left + x, from = y * across.count + x
                            weight[to] += share
                            for c in 0..<channels { sum[to * channels + c] += square[from * channels + c] * share }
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
