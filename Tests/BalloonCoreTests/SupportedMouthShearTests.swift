import Testing
@testable import BalloonCore

@Suite struct SupportedMouthShearTests {
    private enum Fold: Equatable { case knot, root, none }

    private func body(_ fold: Fold, worsening: Bool = true, differentPlane: Bool = false) throws -> SoftBalloon {
        let rest = [
            Vector2(x: -0.004, y: 0.004), Vector2(x: -0.004, y: 0.001),
            Vector2(x: -0.002, y: 0), Vector2(x: 0.002, y: 0),
            Vector2(x: 0.004, y: 0.001), Vector2(x: 0.004, y: 0.004),
            Vector2(x: 0.04, y: 0.06), Vector2(x: -0.04, y: 0.06)
        ]
        var nozzle = NozzleDescriptor(regionIndex: 0, chamberIndex: 0, knotA: 1, knotB: 4, lipA: 2, lipB: 3)
        nozzle.rootA = 0
        nozzle.rootB = 5
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(rest.indices),
                            standardArea: PolygonMath.signedArea(rest), lambdaStd: BalloonCalibration.lambdaStd)
        let body = SoftBalloon(positions: rest, regions: [region], nozzle: nozzle)
        try body.beginExplicitRebuild(reason: "SupportedMouthShearTests_contact_fixture")
        var pose = rest
        pose[1].y = 0
        pose[4].y = 0
        if fold == .knot {
            pose[0] = Vector2(x: -0.001, y: 0.002)
            pose[2].x = 0.0005
            pose[3].x = 0.0035
        } else if fold == .root {
            pose[0] = Vector2(x: -0.00337, y: 0.00297)
            pose[7] = Vector2(x: -0.00450, y: 0.00025)
        }
        let knotVelocity = Vector2(x: worsening ? -0.4 : 0.4, y: 0)
        for i in pose.indices {
            let velocity = i == nozzle.knotA || i == nozzle.knotB ? knotVelocity : .zero
            body.teleport(vertex: i, to: pose[i], velocity: velocity, dt: 1.0 / 240, marksSweepContact: false)
        }
        for i in 1...4 {
            let normal = differentPlane && i == 3 ? Vector2(x: 1, y: 0) : Vector2(x: 0, y: 1)
            body.noteMouthFloorContact(i, normal, kind: 1)
        }
        return body
    }

    private func momentum(_ body: SoftBalloon, _ indices: [Int]) -> Double {
        indices.reduce(0) { sum, i in
            sum + body.masses[i] * (body.positions[i].x - body.previousPositions[i].x)
        }
    }

    @Test func restrainsWorseningKnotAndRootFoldsWithoutMovingTheirPose() throws {
        let knots = [1, 4], lips = [2, 3]
        for fold in [Fold.knot, .root] {
            let body = try self.body(fold)
            let pose = body.positions, previous = body.previousPositions
            let total = momentum(body, knots + lips)
            body.limitMembraneBend()
            #expect(body.positions == pose)
            #expect(body.previousPositions != previous)
            #expect(abs(momentum(body, knots + lips) - total) < 1e-14)
            let knotMass = body.masses[1] + body.masses[4], lipMass = body.masses[2] + body.masses[3]
            #expect(abs(momentum(body, knots) / knotMass - momentum(body, lips) / lipMass) < 1e-12)
        }
    }

    @Test func preservesUnfoldingHealthyAndMixedSupportMotion() throws {
        let unaffected = [try body(.knot, worsening: false), try body(.none), try body(.knot, differentPlane: true)]
        for body in unaffected {
            let previous = body.previousPositions
            body.limitMembraneBend()
            #expect(body.previousPositions == previous)
        }
    }
}
