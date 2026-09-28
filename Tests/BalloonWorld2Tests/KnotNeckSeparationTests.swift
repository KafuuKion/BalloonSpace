import XCTest
import BalloonCore
@testable import BalloonWorld2

final class KnotNeckSeparationTests: XCTestCase {
    func testDefaultSharedNozzleKeepsKnotTrianglesOutOfThePartnerNeck() throws {
        XCTAssertEqual(WorldConfiguration().sharedNozzleContainment, .knotProtectedCap)
        let asset = try Self.roundAsset()
        let throat = try XCTUnwrap(asset.throats.first { $0.isNozzle && $0.name == asset.nozzle.regionName })
        let first = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let positions = first.state.positions
        let root = Self.midpoint(positions[throat.vertexIDs[0]], positions[throat.vertexIDs[throat.vertexIDs.count - 1]])
        let knot = Self.midpoint(positions[asset.nozzle.knot[0]], positions[asset.nozzle.knot[1]])
        let node = Self.sharedNozzle(throat: throat, lips: asset.nozzle.lips)
        var config = WorldConfiguration()
        config.boundaryDrag = .decision270
        config.sharedNozzleContainment = .knotProtectedCap

        let rootToKnot = Self.kernel(first, positions: positions.map { Self.reflect($0, through: Self.midpoint(root, knot)) })
        do {
            _ = try World(bodies: [first, rootToKnot], configuration: config, sharedNozzles: [node])
            XCTFail("a knot that reaches the partner neck must be rejected")
        } catch let error as WorldInputError {
            guard case .boundariesIntersect = error else {
                return XCTFail("expected intersecting boundaries, got \(error)")
            }
        }

        let aligned = Self.kernel(first, positions: positions.map { Self.reflect($0, through: knot) })
        let valid = try World(bodies: [first, aligned], configuration: config, sharedNozzles: [node])
        let pair = [first.state.positions, aligned.state.positions]
        XCTAssertNil(valid.bodyPairBlock(0, 1, positions: pair).block)
        let sourceMask = try XCTUnwrap(valid.nozzleExclusions[1])
        let targetMask = try XCTUnwrap(valid.nozzleExclusions[0])
        var intrusion: (shift: Vec2, positions: [[Vec2]])?
        for step in 1...60 {
            let shift = Vec2(x: 0, y: Double(step) * 0.0005)
            let moved = aligned.state.positions.map { $0 + shift }
            if World.knotOverlapsBodyOrNeck(knot: sourceMask, knotPositions: moved,
                                            target: targetMask, targetPositions: first.state.positions) {
                intrusion = (shift, [first.state.positions, moved])
                break
            }
        }
        let found = try XCTUnwrap(intrusion, "translation must make a knot enter the partner neck")
        let layout = valid.makeLayout(bodyIndices: [0, 1])
        let packed = valid.islandPositions(layout: layout, bodyPositions: pair)
        var displacement = Array(repeating: Vec2.zero, count: packed.count)
        for index in layout.particleOffsets[1]..<(layout.particleOffsets[1] + layout.particleCounts[1]) {
            displacement[index] = found.shift
        }
        let fraction = valid.knotBodyNeckContactFraction(layout: layout, positions: packed, displacements: displacement)
        XCTAssertTrue(valid.bodyPairIntersects(0, 1, positions: found.positions))
        let detected = try XCTUnwrap(fraction)
        XCTAssertLessThan(detected, 1)
    }

    private static func roundAsset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    private static func sharedNozzle(throat: PlannedThroat, lips: [Int]) -> WorldSharedNozzle {
        let members = (0...1).map { body in
            WorldSharedNozzleMember(body: body, nozzleVertices: throat.vertexIDs, lips: (lips[0], lips[1]))
        }
        return WorldSharedNozzle(members: members)
    }

    private static func kernel(_ kernel: Kernel, positions: [Vec2]) -> Kernel {
        var copy = kernel
        copy.state.positions = positions
        copy.state.previousPositions = positions
        return copy
    }

    private static func midpoint(_ a: Vec2, _ b: Vec2) -> Vec2 {
        Vec2(x: 0.5 * (a.x + b.x), y: 0.5 * (a.y + b.y))
    }

    private static func reflect(_ point: Vec2, through center: Vec2) -> Vec2 {
        Vec2(x: 2 * center.x - point.x, y: 2 * center.y - point.y)
    }
}
