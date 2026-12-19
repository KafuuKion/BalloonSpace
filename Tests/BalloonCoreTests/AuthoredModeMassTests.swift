import Testing
@testable import BalloonCore

@Suite struct AuthoredModeMassTests {
    @Test func reversingTheSpanKeepsEffectiveInverseMass() {
        let forward = SoftBalloon.authoredModeInverseMass(centerMass: 2, previousMass: 4, nextMass: 8,
                                                        u: 0.25, v: 0.5)
        let reverse = SoftBalloon.authoredModeInverseMass(centerMass: 2, previousMass: 8, nextMass: 4,
                                                        u: 0.75, v: -0.5)
        #expect(forward == 0.7421875)
        #expect(reverse == forward)
    }
}
