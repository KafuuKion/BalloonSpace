import Testing
@testable import BalloonCore

/// The mouth contact notes (read by the default-off options membraneBendLimit, mouthSolidCap and
/// mouthSolidAreaFloor) belong to the rollback snapshot: a retried frame must not see the failed attempt's
/// contacts. Review finding of thread BB on membraneBendLimit, fixed 2026-12-07.
struct MouthContactNotesRollbackTests {
    @Test func transactionalRestoreBringsBackTheMouthContactNotes() throws {
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("round")
        let body = try #require(p.world.body(of: id))
        body.noteMouthFloorContact(0, Vector2(x: 0, y: 1), kind: 2)
        let normal = body.mouthFloorContactNormal, stamp = body.mouthFloorContactStamp
        let kind = body.mouthFloorContactKind, offset = body.mouthFloorContactOffset
        let substep = body.mouthFloorSubstep
        let restore = body.transactionalCapture()

        // What a failed attempt leaves behind.
        body.mouthFloorSubstep &+= 3
        body.noteMouthFloorContact(0, Vector2(x: 1, y: 0), kind: 1)
        body.noteMouthFloorContact(1, Vector2(x: 0, y: -1), kind: 3)
        #expect(body.mouthFloorContactKind != kind)

        restore()
        #expect(body.mouthFloorSubstep == substep)
        #expect(body.mouthFloorContactNormal == normal)
        #expect(body.mouthFloorContactStamp == stamp)
        #expect(body.mouthFloorContactKind == kind)
        #expect(body.mouthFloorContactOffset == offset)
    }
}
