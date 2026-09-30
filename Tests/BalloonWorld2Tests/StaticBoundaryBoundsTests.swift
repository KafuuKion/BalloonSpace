import Foundation
import XCTest
@testable import BalloonWorld2

final class StaticBoundaryBoundsTests: XCTestCase {
    private func oldIntersects(_ first: [Ring], _ a: [Vec2], _ second: [Ring], _ b: [Vec2], allowed: ((Int, Int) -> Bool)? = nil) -> Bool {
        var firstOffset = 0
        for ringA in first {
            for i in ringA.indices.indices {
                var secondOffset = 0
                for ringB in second {
                    for j in ringB.indices.indices {
                        if let allowed, !allowed(firstOffset + i, secondOffset + j) { continue }
                        if Geometry.segmentsIntersect(a[ringA.indices[i]], a[ringA.indices[(i + 1) % ringA.indices.count]], b[ringB.indices[j]], b[ringB.indices[(j + 1) % ringB.indices.count]]) { return true }
                    }
                    secondOffset += ringB.indices.count
                }
            }
            firstOffset += ringA.indices.count
        }
        return false
    }

    private func oldSelfIntersects(_ ring: Ring, _ positions: [Vec2]) -> Bool {
        for i in ring.indices.indices {
            let next = (i + 1) % ring.indices.count
            for j in (i + 1)..<ring.indices.count {
                let jNext = (j + 1) % ring.indices.count
                if next == j || jNext == i { continue }
                if Geometry.segmentsIntersect(positions[ring.indices[i]], positions[ring.indices[next]], positions[ring.indices[j]], positions[ring.indices[jNext]]) { return true }
            }
        }
        return false
    }

    private var seed: UInt64 = 0x4b0d938719b42561
    private func random() -> Double {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        return Double(seed >> 11) / Double(UInt64(1) << 53)
    }

    func testOrdinarySeparatedMeshActuallyFiltersAndTouchingDoesNot() {
        let ring = [Ring(indices: [0, 1, 2, 3], role: .outer)]
        let a = [Vec2(x: 0, y: 0), Vec2(x: 0.1, y: 0), Vec2(x: 0.1, y: 0.1), Vec2(x: 0, y: 0.1)]
        let far = a.map { $0 + Vec2(x: 0.3, y: 0.02) }
        XCTAssertFalse(P3StaticBoundaryBounds.ringsMayIntersect(ring, a, ring, far))
        XCTAssertFalse(World.ringSetsIntersect(ring, a, ring, far))
        let touching = a.map { $0 + Vec2(x: 0.1, y: 0) }
        XCTAssertTrue(P3StaticBoundaryBounds.ringsMayIntersect(ring, a, ring, touching))
        XCTAssertEqual(World.ringSetsIntersect(ring, a, ring, touching), oldIntersects(ring, a, ring, touching))
    }

    func testShortEdgeCounterexampleAndUncertainScalesFallBack() {
        let ring = [Ring(indices: [0, 1], role: .outer)]
        let a = [Vec2(x: 0, y: 0), Vec2(x: 1e-12, y: 0)]
        let b = [Vec2(x: 0, y: 1e-4), Vec2(x: 0, y: 1)]
        XCTAssertTrue(Geometry.segmentsIntersect(a[0], a[1], b[0], b[1]))
        XCTAssertTrue(P3StaticBoundaryBounds.ringsMayIntersect(ring, a, ring, b))
        XCTAssertEqual(World.ringSetsIntersect(ring, a, ring, b), oldIntersects(ring, a, ring, b))
        for value in [Double.nan, .infinity, 0x1p101, 0x1p-110, 0.0] {
            let uncertain = [Vec2(x: value, y: 0), Vec2(x: value, y: value)]
            XCTAssertNil(P3StaticBoundaryBounds.certificate(rings: [ring], positions: [uncertain]))
        }
    }

    func testRandomRingPairsAndPairFiltersMatchOldLoop() {
        for trial in 0..<1200 {
            let count = 3 + trial % 9
            let ring = [Ring(indices: Array(0..<count), role: .outer)]
            let scale = pow(2.0, Double(trial % 81 - 40))
            let shift = Vec2(x: (random() - 0.5) * 4 * scale, y: (random() - 0.5) * 4 * scale)
            let a = (0..<count).map { _ in Vec2(x: random() * scale, y: random() * scale) }
            let b = (0..<count).map { _ in Vec2(x: random() * scale, y: random() * scale) + shift }
            let allowed: (Int, Int) -> Bool = { ($0 + $1 + trial) % 3 != 0 }
            XCTAssertEqual(World.ringSetsIntersect(ring, a, ring, b), oldIntersects(ring, a, ring, b), "unfiltered trial=\(trial)")
            XCTAssertEqual(World.ringSetsIntersect(ring, a, ring, b, edgePairAllowed: allowed), oldIntersects(ring, a, ring, b, allowed: allowed), "filtered trial=\(trial)")
        }
    }

    func testNearToleranceEndpointAndTransverseCasesMatchOldLoop() {
        let ring = [Ring(indices: [0, 1], role: .outer)]
        for scale in [0x1p-40, 1.0, 0x1p40] {
            for lengthRatio in [0x1p-22, 0x1p-20, 0x1p-10, 1.0] {
                let a = [Vec2.zero, Vec2(x: scale * lengthRatio, y: 0)]
                for factor in [0.0, 0.5, 1.0, 2.0, 16.0] {
                    let transverse = factor * 512.0 * Double.ulpOfOne * scale / lengthRatio
                    let b = [Vec2(x: a[1].x, y: transverse), Vec2(x: a[1].x, y: scale)]
                    XCTAssertEqual(World.ringSetsIntersect(ring, a, ring, b), oldIntersects(ring, a, ring, b))
                }
            }
        }
    }

    func testTopologySelfIntersectionMatchesOldLoop() throws {
        let rest = [Vec2(x: 0, y: 0), Vec2(x: 1, y: 0), Vec2(x: 1, y: 1), Vec2(x: 0, y: 1)]
        let ring = Ring(indices: [0, 1, 2, 3], role: .outer)
        let reference = ReferenceShape(restPositions: rest, rings: [ring], distanceConstraints: [], angleConstraints: [], fillCurve: FillCurve(deflatedArea: 1, normalArea: 1, maxArea: 1), neck: nil)
        let kernel = try Kernel(state: ParticleState(positions: rest, velocities: Array(repeating: .zero, count: 4), inverseMasses: Array(repeating: 1, count: 4)), reference: reference)
        for trial in 0..<600 {
            let positions = (0..<4).map { _ in Vec2(x: random() * 2 - 0.5, y: random() * 2 - 0.5) }
            let validEdges = (0..<4).allSatisfy { (positions[($0 + 1) % 4] - positions[$0]).length > kernel.parameters.geometryTolerance }
            let validOrientation = Geometry.signedArea(positions: positions, indices: ring.indices) > kernel.parameters.geometryTolerance
            XCTAssertEqual(kernel.topologyIsValid(positions: positions, checkOrientation: true), validEdges && validOrientation && !oldSelfIntersects(ring, positions), "trial=\(trial)")
        }
    }

    func testHoleRingOffsetsMatchOldLoop() {
        let rings = [Ring(indices: [0, 1, 2, 3], role: .outer), Ring(indices: [4, 5, 6, 7], role: .hole)]
        let a = [Vec2(x: 0, y: 0), Vec2(x: 1, y: 0), Vec2(x: 1, y: 1), Vec2(x: 0, y: 1), Vec2(x: 0.2, y: 0.2), Vec2(x: 0.2, y: 0.8), Vec2(x: 0.8, y: 0.8), Vec2(x: 0.8, y: 0.2)]
        let other = [Ring(indices: [0, 1, 2, 3], role: .outer)]
        for shift in [0.1, 0.5, 1.0, 2.0] {
            let b = Array(a.prefix(4)).map { $0 + Vec2(x: shift, y: 0.3) }
            let allowed: (Int, Int) -> Bool = { $0 >= 4 && $1 % 2 == 0 }
            XCTAssertEqual(World.ringSetsIntersect(rings, a, other, b, edgePairAllowed: allowed), oldIntersects(rings, a, other, b, allowed: allowed))
        }
    }
}
