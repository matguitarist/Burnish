import Testing
@testable import BurnishRestore

struct SquaresTests {
    @Test func squaresCoverThePicture() {
        #expect(Squares.starts(length: 300, side: 512, step: 384) == [0])
        #expect(Squares.starts(length: 512, side: 512, step: 384) == [0])
        #expect(Squares.starts(length: 576, side: 512, step: 384) == [0, 64])
        #expect(Squares.starts(length: 1024, side: 512, step: 384) == [0, 384, 512])
    }

    @Test func piecesShareTheSameSize() {
        let (starts, side) = Squares.pieces(length: 1024, side: 512)
        #expect(starts == [0, 288, 592] && side == 432)
        #expect(Squares.pieces(length: 400, side: 512).side == 400)
    }

    @Test func overlappingSquaresOfOneColorStayThatColor() {
        var sum = SquareSum(width: 40, height: 24, channels: 3)
        let lefts = Squares.starts(length: 40, side: 24, step: 12)
        for left in lefts {
            sum.add([Float](repeating: 0.4, count: 24 * 24 * 3), x: left, y: 0,
                    across: Squares.ramp(24, isFirst: left == lefts.first, isLast: left == lefts.last),
                    down: Squares.ramp(24, isFirst: true, isLast: true))
        }
        #expect(sum.result().allSatisfy { abs($0 - 0.4) < 1e-5 })
    }

    @Test func aSmallPictureGoesOnPastItsEdges() {
        let picture = Restorer.padded(RestorePicture(width: 2, height: 1, rgb: [1, 2, 3, 4, 5, 6]), to: 3)
        #expect(picture.width == 3 && picture.height == 3)
        #expect(Array(picture.rgb[0..<9]) == [1, 2, 3, 4, 5, 6, 4, 5, 6] && Array(picture.rgb[18..<27]) == Array(picture.rgb[0..<9]))
    }
}
