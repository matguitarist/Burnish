import Foundation
import Testing
@testable import BurnishKit

/// Enlarges by repeating pixels, or by drawing a straight line between them.
struct PlainNetwork: TileNetwork {
    var smooth = false
    func enlarge(_ planes: [Float]) throws -> [Float] {
        let side = TileRunner.tile, large = side * 4
        var out = [Float](repeating: 0, count: 3 * large * large)
        func at(_ o: Int) -> (Int, Int, Float) {
            guard smooth else { return (o / 4, o / 4, 0) }
            let f = (Float(o) + 0.5) / 4 - 0.5, i = Int(f.rounded(.down))
            return (max(i, 0), min(i + 1, side - 1), f - Float(i))
        }
        for c in 0..<3 {
            for y in 0..<large {
                let (y0, y1, fy) = at(y)
                for x in 0..<large {
                    let (x0, x1, fx) = at(x)
                    func v(_ y: Int, _ x: Int) -> Float { planes[(c * side + y) * side + x] }
                    let top = v(y0, x0) * (1 - fx) + v(y0, x1) * fx, bottom = v(y1, x0) * (1 - fx) + v(y1, x1) * fx
                    out[(c * large + y) * large + x] = top * (1 - fy) + bottom * fy
                }
            }
        }
        return out
    }
}

func gradient(width: Int, height: Int) -> Bitmap {
    var bitmap = Bitmap(width: width, height: height)
    for y in 0..<height {
        for x in 0..<width { bitmap[x, y] = (UInt8(x * 255 / width), UInt8(y * 255 / height), UInt8((x + y) * 255 / (width + height)), 255) }
    }
    return bitmap
}

@Test(arguments: SizeChoice.allCases)
func squaresLeaveNoSeam(size: SizeChoice) async throws {
    let improver = Improver(network: PlainNetwork(smooth: true))
    let gray = try await improver.improve(Bitmap(width: 500, height: 300, color: (130, 130, 130, 255)), method: .clean, size: size)
    #expect(gray == Bitmap(width: 500 * size.rawValue, height: 300 * size.rawValue, color: (130, 130, 130, 255)))

    let ramp = try await improver.improve(gradient(width: 500, height: 300), method: .clean, size: size)
    var largestStep = 0
    for y in stride(from: 1, to: ramp.height, by: 7) {
        for x in 1..<ramp.width {
            largestStep = max(largestStep, abs(Int(ramp[x, y].0) - Int(ramp[x - 1, y].0)), abs(Int(ramp[x, y].1) - Int(ramp[x, y - 1].1)))
        }
    }
    #expect(largestStep <= 2)
}

@Test(arguments: [2, 4])
func lanczosKeepsTheCenter(factor: Int) {
    // A bright spot across several pixels: its center of mass must not move.
    let lanczos = Lanczos(factor: factor), side = 40 * factor, total = side + 2 * lanczos.margin
    let center = Double(side) / 2 + 3.3
    var plane = [Float](repeating: 0, count: total * total)
    for y in 0..<total {
        for x in 0..<total {
            let dx = Double(x - lanczos.margin) + 0.5 - center, dy = Double(y - lanczos.margin) + 0.5 - center
            plane[y * total + x] = Float(exp(-(dx * dx + dy * dy) / Double(8 * factor * factor)))
        }
    }
    let small = lanczos.reduce(plane, stride: total, x: lanczos.margin, y: lanczos.margin, width: side, height: side)
    var sum = 0.0, sumX = 0.0, sumY = 0.0
    for y in 0..<40 {
        for x in 0..<40 {
            let v = Double(small[y * 40 + x])
            sum += v; sumX += v * (Double(x) + 0.5); sumY += v * (Double(y) + 0.5)
        }
    }
    #expect(abs(sumX / sum - center / Double(factor)) < 0.1)
    #expect(abs(sumY / sum - center / Double(factor)) < 0.1)
}

@Test func reducedPictureIsTheOriginal() async throws {
    // Repeating pixels, then reducing, gives almost the same picture back where it is smooth.
    let source = gradient(width: 260, height: 240)
    let result = try await Improver(network: PlainNetwork(smooth: true)).improve(source, method: .clean, size: .same)
    for (a, b) in zip(source.rgba, result.rgba) { #expect(abs(Int(a) - Int(b)) <= 2); if abs(Int(a) - Int(b)) > 2 { break } }
}

@Test(arguments: [SizeChoice.double, .quadruple])
func keepPixelsCopiesEachPixel(size: SizeChoice) async throws {
    var sprite = Bitmap(width: 5, height: 3, color: (0, 0, 0, 0))
    for y in 0..<3 { for x in 0..<5 where (x + y) % 2 == 0 { sprite[x, y] = (UInt8(x * 50), UInt8(y * 90), 200, 255) } }
    let result = try await Improver(network: nil).improve(sprite, method: .keepPixels, size: size)
    #expect(result.width == 5 * size.rawValue && result.height == 3 * size.rawValue)
    for y in 0..<result.height { for x in 0..<result.width { #expect(result[x, y] == sprite[x / size.rawValue, y / size.rawValue]) } }
}

/// A red disc with a soft edge on a clear background whose hidden color is green.
func disc(side: Int) -> Bitmap {
    var bitmap = Bitmap(width: side, height: side, color: (0, 255, 0, 0))
    for y in 0..<side {
        for x in 0..<side {
            let d = hypot(Double(x) + 0.5 - Double(side) / 2, Double(y) + 0.5 - Double(side) / 2) - Double(side) / 3
            let a = min(max(0.5 - d, 0), 1)
            if a > 0 { bitmap[x, y] = (220, 30, 30, UInt8(a * 255 + 0.5)) }
        }
    }
    return bitmap
}

@Test(arguments: SizeChoice.allCases)
func transparentEdgesHaveNoFringe(size: SizeChoice) async throws {
    let source = disc(side: 120)
    let result = try await Improver(network: PlainNetwork(smooth: true)).improve(source, method: .clean, size: size)
    let n = size.rawValue
    #expect(result[0, 0].3 == 0 && result[60 * n, 60 * n].3 == 255)
    if size == .same { for y in 0..<120 { for x in 0..<120 { #expect(result[x, y].3 == source[x, y].3) } } }
    // On any background, each pixel lies between the disc's color and the background's.
    var worst = 0.0
    for background in [(255.0, 255.0, 255.0), (0, 0, 0), (255, 0, 255)] {
        for y in 0..<result.height {
            for x in 0..<result.width {
                let (r, g, b, a) = result[x, y], alpha = Double(a) / 255
                for (value, disc, back) in [(r, 220.0, background.0), (g, 30, background.1), (b, 30, background.2)] {
                    worst = max(worst, abs(Double(value) * alpha + back * (1 - alpha) - (disc * alpha + back * (1 - alpha))))
                }
            }
        }
    }
    #expect(worst < 3)
}

@Test func aCancelledRunStops() async throws {
    let task = Task {
        try await Improver(network: PlainNetwork()).improve(gradient(width: 3000, height: 2000), method: .clean, size: .same)
    }
    try await Task.sleep(for: .milliseconds(50))
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func aResultTooLargeIsRefused() async {
    await #expect(throws: ImproveError.tooLarge) {
        try await Improver(network: PlainNetwork()).improve(Bitmap(width: 6000, height: 100), method: .clean, size: .quadruple)
    }
}
