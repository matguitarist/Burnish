import Testing
@testable import BurnishRestore

struct CutTests {
    @Test func partsCoverThePictureAndFitInTheLimit() {
        #expect(Cut(length: 512, largest: 1152, overlap: 128).starts == [0])
        let two = Cut(length: 2048, largest: 1152, overlap: 128)
        #expect(two.side == 1088 && two.starts == [0, 960])
        for length in stride(from: 512, through: 4096, by: 16) {
            for (largest, overlap) in [(1152, 128), (512, 64)] {
                let cut = Cut(length: length, largest: largest, overlap: overlap)
                #expect(cut.side <= largest && cut.side % 16 == 0 && cut.starts.allSatisfy { $0 % 16 == 0 })
                #expect(cut.starts.first == 0 && cut.starts.last! + cut.side == length)
                for (one, next) in zip(cut.starts, cut.starts.dropFirst()) {
                    #expect((overlap / 2...one + cut.side).contains(one + cut.side - next), "\(length) in \(largest)")
                }
            }
        }
    }

    @Test func partsOfOneColorStayThatColor() {
        let across = Cut(length: 1504, largest: 512, overlap: 64), down = Cut(length: 560, largest: 512, overlap: 64)
        var sum = PartSum(width: 1504 / 8, height: 560 / 8, channels: 3)
        for (row, top) in down.starts.enumerated() {
            for (column, left) in across.starts.enumerated() {
                sum.add([Float](repeating: 0.4, count: across.side / 8 * down.side / 8 * 3), x: left / 8, y: top / 8,
                        across: across.share(of: column, shrink: 8), down: down.share(of: row, shrink: 8))
            }
        }
        #expect(sum.result().allSatisfy { abs($0 - 0.4) < 1e-5 })
    }

    @Test func aSmallPictureGoesOnPastItsEdges() {
        let picture = Restorer.padded(RestorePicture(width: 2, height: 1, rgb: [1, 2, 3, 4, 5, 6]), width: 3, height: 3)
        #expect(picture.width == 3 && picture.height == 3)
        #expect(Array(picture.rgb[0..<9]) == [1, 2, 3, 4, 5, 6, 4, 5, 6] && Array(picture.rgb[18..<27]) == Array(picture.rgb[0..<9]))
    }
}
