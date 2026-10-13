#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
import XCTest
@testable import BalloonCore
final class BodyReferenceCertifiedWidthTests: XCTestCase {
    func testExactBoundaryAndAdjacentWidths() {
        let lo=0.037514701481541124, hi=0.03751470148245062, tolerance=0x1p-40
        XCTAssertTrue(BodyGasReference.certifiedRootWidthWithinTolerance(lower:lo,upper:hi,tolerance:tolerance))
        XCTAssertFalse(BodyGasReference.certifiedRootWidthWithinTolerance(lower:lo,upper:hi,tolerance:tolerance.nextDown))
        XCTAssertFalse(BodyGasReference.certifiedRootWidthWithinTolerance(lower:lo,upper:hi.nextUp,tolerance:tolerance))
        XCTAssertFalse(BodyGasReference.certifiedRootWidthWithinTolerance(lower:lo.nextDown,upper:hi,tolerance:tolerance))
        XCTAssertTrue(BodyGasReference.certifiedRootWidthWithinTolerance(lower:-hi,upper:-lo,tolerance:tolerance))
    }
    func testRoundedSubtractionAndDomainEdges() {
        let check=BodyGasReference.certifiedRootWidthWithinTolerance
        XCTAssertFalse(check(-0x1p-54,1,1)) // rounded width is 1, exact width is larger
        XCTAssertTrue(check(0,1,1)); XCTAssertTrue(check(-1,0,1))
        XCTAssertTrue(check(Double.leastNonzeroMagnitude,2*Double.leastNonzeroMagnitude,Double.leastNonzeroMagnitude))
        XCTAssertFalse(check(-Double.greatestFiniteMagnitude,Double.greatestFiniteMagnitude,1))
        XCTAssertFalse(check(1,0,1)); XCTAssertFalse(check(0,1,0))
        XCTAssertFalse(check(.nan,1,1)); XCTAssertFalse(check(0,.infinity,1)); XCTAssertFalse(check(0,1,.infinity))
    }
}
#endif
