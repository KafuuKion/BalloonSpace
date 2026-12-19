import Testing
@testable import BalloonCore

@Suite struct AreaLocalContactTests {
    @Test func preventsPressureCrossingWithoutTakingAwayTangentialSlip() {
        let start = [Vector2(x: -0.01, y: 0.002), Vector2(x: 0.01, y: 0.002),
                     Vector2(x: 0, y: 0.0005), Vector2(x: 0, y: 0.0015)]
        var end = [start[0], start[1], Vector2(x: 0.001, y: 0.0015), Vector2(x: 0.001, y: 0.0025)]
        let proposal = end
        let corners = Array(start.indices), masses = [0.0, 0.0, 1.0, 1.0]
        let floor = Vector2(x: 0, y: 1)
        #expect(PolygonMath.segmentsIntersect(end[0], end[1], end[2], end[3]))
        #expect(SoftBalloon.resolveNewAreaCrossing(corners, from: start, to: &end,
                inverseMass: masses, floorNormal: floor, floorOffset: 0))
        #expect(!PolygonMath.segmentsIntersect(end[0], end[1], end[2], end[3]))
        #expect(end.map(\.x) == proposal.map(\.x))
        #expect(end.prefix(3) == proposal.prefix(3))
        #expect(!SoftBalloon.resolveNewAreaCrossing(corners, from: start, to: &end,
                inverseMass: masses, floorNormal: floor, floorOffset: 0))
    }

    private func makeNarrowStrip(gap: Double, bottomThickness: Double = 0.0002,
                                 topThickness: Double = 0.004) -> SoftBalloon {
        // CCW C-shape resting on y = 0 whose interior bay has vertical height `gap`.
        // Right-hand normals of the lower bay wall (3->4, left) and upper bay wall (6->7, right)
        // both point into the bay (away from material).
        let yInnerLo = bottomThickness
        let yInnerHi = yInnerLo + gap
        let yOuterHi = yInnerHi + topThickness
        let pts: [Vector2] = [
            Vector2(x: 0.000, y: 0.000),
            Vector2(x: 0.025, y: 0.000),
            Vector2(x: 0.025, y: yInnerLo),
            Vector2(x: 0.015, y: yInnerLo),
            Vector2(x: 0.005, y: yInnerLo),
            Vector2(x: 0.005, y: yInnerHi),
            Vector2(x: 0.015, y: yInnerHi),
            Vector2(x: 0.025, y: yInnerHi),
            Vector2(x: 0.025, y: yOuterHi),
            Vector2(x: 0.000, y: yOuterHi),
            Vector2(x: 0.000, y: yInnerLo + gap * 0.5)
        ]
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(pts.indices),
                            standardArea: PolygonMath.signedArea(pts), lambdaStd: BalloonCalibration.lambdaStd)
        return SoftBalloon(positions: pts, regions: [region], nozzle: nil)
    }

    @Test func keepFreeWallGapRespectsStaticWallPlane() throws {
        // Facing bay gap narrowed from 2.5 mm (substep start) to 0.8 mm (current pose) while
        // the thin lower arm (0.2 mm) rests directly on the floor y = 0. Without a wall-plane
        // guard, keepFreeWallGap pushes the lower arm downward below y = 0.
        // Note: SoftBalloon.init sets selfCCDStartPositions, and teleport preserves it.
        func narrowed(wallPlanes: [(normal: Vector2, offset: Double)]) throws -> SoftBalloon {
            let body = makeNarrowStrip(gap: 0.0025)
            try body.beginExplicitRebuild(reason: "AreaLocalContactTests_wall_guard")
            let target = makeNarrowStrip(gap: 0.0008).positions
            for i in target.indices where target[i] != body.positions[i] {
                body.teleport(vertex: i, to: target[i], velocity: .zero, dt: 1.0 / 240, marksSweepContact: false)
            }
            body.currentNumericalEndpointWallPlanes = wallPlanes
            return body
        }

        let free = try narrowed(wallPlanes: [])
        free.keepFreeWallGap()
        #expect(free.positions.contains { $0.y < -1e-6 })

        let guarded = try narrowed(wallPlanes: [(normal: Vector2(x: 0, y: 1), offset: 0)])
        guarded.keepFreeWallGap()
        for p in guarded.positions {
            #expect(p.y >= -1e-12)
        }
    }

    @Test func keepFreeWallGapRejectsNewSelfCrossing() throws {
        // Thin upper arm (0.2 mm thick) narrowed from 2.5 mm to 0.8 mm: pushing the inner bay
        // apart would make the upper arm's inner edge cross its outer edge unless rejected.
        let startPts = makeNarrowStrip(gap: 0.0025, bottomThickness: 0.004, topThickness: 0.0002).positions
        let narrowedPts = makeNarrowStrip(gap: 0.0008, bottomThickness: 0.004, topThickness: 0.0002).positions
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(startPts.indices),
                            standardArea: PolygonMath.signedArea(startPts), lambdaStd: BalloonCalibration.lambdaStd)
        let body = SoftBalloon(positions: startPts, regions: [region], nozzle: nil)
        try body.beginExplicitRebuild(reason: "AreaLocalContactTests_crossing_guard")
        for i in narrowedPts.indices where narrowedPts[i] != body.positions[i] {
            body.teleport(vertex: i, to: narrowedPts[i], velocity: .zero, dt: 1.0 / 240, marksSweepContact: false)
        }
        body.currentNumericalEndpointWallPlanes = [(normal: Vector2(x: 0, y: 1), offset: 0)]
        body.keepFreeWallGap()
        let pts = body.positions
        let n = pts.count
        var crossings = 0
        for i in 0..<n {
            let i1 = (i + 1) % n
            guard i + 2 < n else { continue }
            for j in (i + 2)..<n {
                let j1 = (j + 1) % n
                if i == 0 && j1 == 0 { continue }
                if PolygonMath.segmentsIntersect(pts[i], pts[i1], pts[j], pts[j1]) {
                    crossings += 1
                }
            }
        }
        #expect(crossings == 0)
    }

    @Test func contactOrderOnLoadedWallsOrdersOnlyWhenWindowLoaded() throws {
        // Build a flat bottom edge with vertices 1, 2, 3 sitting on y = 0, folded out of order along x:
        // v1 = 0.004, v2 = 0.001, v3 = 0.006 (with v2 folded left of v1).
        let pts: [Vector2] = [
            Vector2(x: 0.000, y: 0.000),
            Vector2(x: 0.004, y: 0.000),
            Vector2(x: 0.001, y: 0.000),
            Vector2(x: 0.006, y: 0.000),
            Vector2(x: 0.010, y: 0.000),
            Vector2(x: 0.010, y: 0.010),
            Vector2(x: 0.000, y: 0.010)
        ]
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(pts.indices),
                            standardArea: PolygonMath.signedArea(pts), lambdaStd: BalloonCalibration.lambdaStd)
        let body = SoftBalloon(positions: pts, regions: [region], nozzle: nil)
        try body.beginExplicitRebuild(reason: "AreaLocalContactTests_loaded_wall_order")
        // Free wall (no recent window contact): hasRecentWindowContact() must be false.
        #expect(!body.hasRecentWindowContact())
        // Window-loaded contact: note kind 2 on a vertex marks the body as recently window-loaded.
        body.noteMouthFloorContact(5, Vector2(x: 0, y: -1), kind: 2)
        #expect(body.hasRecentWindowContact())
        // Apply preserveFlatContactOrder with wallOffset = 0 and verify monotonic order along +x.
        let floor = Vector2(x: 0, y: 1)
        let contacts = (0...4).map { (vertex: $0, normal: floor) }
        body.preserveFlatContactOrder(contacts, wallOffset: 0)
        for i in 0..<4 {
            #expect(body.positions[i].x < body.positions[i + 1].x)
            #expect(abs(body.positions[i].y) < 1e-12)
        }
    }
}
