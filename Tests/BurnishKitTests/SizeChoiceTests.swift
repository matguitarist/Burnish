import Testing
@testable import BurnishKit

@Test func sizesOverTheLimitAreRefused() {
    #expect(SizeChoice.quadruple.fits(width: 1920, height: 1080))
    #expect(!SizeChoice.quadruple.fits(width: 4032, height: 3024))
    #expect(SizeChoice.largest(width: 4032, height: 3024) == .double)
    #expect(SizeChoice.largest(width: 5000, height: 200) == .double)
    #expect(SizeChoice.largest(width: 20_000, height: 100) == nil)
}
