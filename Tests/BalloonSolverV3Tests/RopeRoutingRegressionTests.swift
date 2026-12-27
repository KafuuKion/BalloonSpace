import BalloonCore
import Foundation
import simd
import Testing
@testable import BalloonSolverV3

struct RopeRoutingRegressionTests {
    private typealias Point = SIMD2<Double>
    private let dt = 1.0 / 60

    @Test func narrowWindowDivertsAnEntireSpanAndAddsTension() {
        let a = Point(0.2, 0.5)
        let b = Point(0.8, 0.5)
        let rope = V3RopeChain(from: a, to: b)
        let window = WindowObstacle(
            id: 42, frame: BoardRect(x: 0.48, y: 0.35, width: 0.04, height: 0.30), cornerRadius: 0.01
        )
        #expect(rope.positions.allSatisfy { distance($0, to: window) > 0 })
        #expect(distance((rope.positions[4] + rope.positions[5]) / 2, to: window) < 0)

        for frame in 0..<60 {
            let forcePath = rope.step(endpointA: a, endpointB: b, restLength: 0.6, gravityY: 0, dt: dt, windows: [window])
            let drawnPath = [a] + rope.intermediateSnapshotPoints.map { Point($0) } + [b]
            #expect(minimumGap(drawnPath, to: window) >= 0, "Frame \(frame) crossed the window")
            #expect(forcePath.routedLength > 0.66)
            let length = zip(drawnPath, drawnPath.dropFirst()).reduce(0.0) { $0 + simd_length($1.1 - $1.0) }
            #expect(abs(forcePath.routedLength - length) < 1e-6)
            let first = drawnPath.dropFirst().first { simd_distance($0, a) > 1e-7 }!
            let last = drawnPath.dropLast().reversed().first { simd_distance($0, b) > 1e-7 }!
            #expect(simd_distance(forcePath.dirFromA, simd_normalize(first - a)) < 1e-5)
            #expect(simd_distance(forcePath.dirFromB, simd_normalize(last - b)) < 1e-5)
        }
    }

    @Test func roundedCornerLeavesItsCutoutOpenAndDivertsAPenetratingSpan() {
        let window = WindowObstacle(
            id: 7, frame: BoardRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2), cornerRadius: 0.08
        )
        let a = Point(0.20, 0.62)
        let b = Point(0.62, 0.20)
        let length = simd_distance(a, b)
        let clear = V3RopeChain(from: a, to: b)
        let unobstructed = clear.step(endpointA: a, endpointB: b, restLength: length, gravityY: 0, dt: dt, windows: [window])
        #expect(abs(unobstructed.routedLength - length) < 1e-9)
        let initialDrawnPath = [a] + clear.intermediateSnapshotPoints.map { Point($0) } + [b]
        #expect(minimumGap(initialDrawnPath, to: window) > 0.005)

        let innerA = a + Point(repeating: 0.02)
        let innerB = b + Point(repeating: 0.02)
        let wrap = V3RopeChain(from: innerA, to: innerB)
        let routed = wrap.step(endpointA: innerA, endpointB: innerB, restLength: length, gravityY: 0, dt: dt, windows: [window])
        let drawnPath = [innerA] + wrap.intermediateSnapshotPoints.map { Point($0) } + [innerB]
        #expect(minimumGap(drawnPath, to: window) >= 0)
        #expect(routed.routedLength > length)
        #expect(wrap.intermediateSnapshotPoints.contains { window.frame.contains(Vector2(x: Double($0.x), y: Double($0.y))) })
    }

    @Test func snapshotReroutesWhenAnEndpointMovesAfterTheForceStep() {
        let a = Point(0.2, 0.56)
        let b = Point(0.8, 0.56)
        let rope = V3RopeChain(from: a, to: b)
        let window = WindowObstacle(
            id: 11, frame: BoardRect(x: 0.225, y: 0.49, width: 0.01, height: 0.06), cornerRadius: 0.003
        )
        _ = rope.step(endpointA: a, endpointB: b, restLength: 0.6, gravityY: 0, dt: dt, windows: [window])
        let moved = Point(a.x, 0.50)
        let drawn = rope.snapshotRoute(from: moved, to: b)
        #expect(drawn.points.count > V3RopeChain.intermediateCount)
        #expect(minimumGap([moved] + drawn.points.map { Point($0) } + [b], to: window) >= 0)

        // The last visible segment still grips the final material span, even if routing
        // divided the first material span into several displayed segments.
        let materials = drawn.materials ?? []
        #expect(materials.count == drawn.points.count + 2)
        #expect(materials.last == 1)
        #expect(materials.dropLast().last == Double(V3RopeChain.intermediateCount) / Double(V3RopeChain.nodeCount - 1))
    }

    @Test func bypassChecksOtherWindowsBeyondTheOriginalRopeBounds() {
        let a = Point(0.2, 0.5)
        let b = Point(0.8, 0.5)
        let rope = V3RopeChain(from: a, to: b)
        let windows = [
            WindowObstacle(id: 1, frame: BoardRect(x: 0.48, y: 0.35, width: 0.04, height: 0.30), cornerRadius: 0.01),
            WindowObstacle(id: 2, frame: BoardRect(x: 0.44, y: 0.62, width: 0.12, height: 0.08), cornerRadius: 0.01),
            WindowObstacle(id: 3, frame: BoardRect(x: 0.44, y: 0.30, width: 0.12, height: 0.08), cornerRadius: 0.01),
        ]
        for _ in 0..<6 {
            let routed = rope.step(endpointA: a, endpointB: b, restLength: 0.6, gravityY: 0, dt: dt, windows: windows)
            let drawn = [a] + rope.intermediateSnapshotPoints.map { Point($0) } + [b]
            #expect(routed.routedLength > 0.7)
            for window in windows {
                #expect(minimumGap(drawn, to: window) >= 0)
            }
        }
    }

    @Test func smallWindowMotionsPreserveTheSideOfTheWrap() {
        let a = Point(0.2, 0.5)
        let b = Point(0.8, 0.5)
        for width in [0.04, 0.10] {
            let rope = V3RopeChain(from: a, to: b)
            var initialSide: Bool?
            var previousLength = 0.0
            for frame in 0..<360 {
                let x = 0.5 - width / 2 + 0.005 * sin(Double(frame) / 42)
                let window = WindowObstacle(id: 42, frame: BoardRect(x: x, y: 0.35, width: width, height: 0.30), cornerRadius: 0.01)
                let step = rope.step(endpointA: a, endpointB: b, restLength: 0.6, gravityY: 0, dt: dt, windows: [window])
                let path = [a] + rope.intermediateSnapshotPoints.map { Point($0) } + [b]
                let below = path.contains { $0.y <= 0.35 }
                if initialSide == nil { initialSide = below }
                #expect(below == initialSide)
                #expect(minimumGap(path, to: window) >= 0)
                if frame > 60 { #expect(abs(step.routedLength - previousLength) < 0.001) }
                previousLength = step.routedLength
            }
        }
    }

    @Test func displacedWindowReleasesTheWrapAndTheRopeStillRespondsToDrag() {
        let a = Point(0.20, 0.50)
        let b = Point(0.80, 0.50)
        let rope = V3RopeChain(from: a, to: b)
        var window = WindowObstacle(
            id: 42, frame: BoardRect(x: 0.48, y: 0.35, width: 0.04, height: 0.30), cornerRadius: 0.01
        )
        _ = rope.step(endpointA: a, endpointB: b, restLength: 0.6, gravityY: 0, dt: dt, windows: [window])
        let target = Point(0.5, 0.80)
        window.frame.y -= 0.50
        for _ in 0..<15 {
            _ = rope.step(endpointA: a, endpointB: b, restLength: 0.6, gravityY: 0, dt: dt,
                          windows: [window], gripMaterialS: 0.5, gripTarget: target)
        }
        #expect(simd_distance((rope.positions[4] + rope.positions[5]) / 2, target) < 0.12)
        var length = 0.0
        for _ in 0..<180 {
            length = rope.step(endpointA: a, endpointB: b, restLength: 0.6, gravityY: 0, dt: dt, windows: [window]).routedLength
        }
        #expect(abs(length - 0.6) < 0.002)
    }

    private func distance(_ point: Point, to window: WindowObstacle) -> Double {
        window.sdf.evaluate(Vector2(x: point.x, y: point.y)).distance
    }

    private func minimumGap(_ points: [Point], to window: WindowObstacle) -> Double {
        zip(points, points.dropFirst()).reduce(Double.infinity) { minimum, edge in
            let count = max(1, Int(ceil(simd_distance(edge.0, edge.1) / 0.00025)))
            return (0...count).reduce(minimum) { gap, i in
                min(gap, distance(edge.0 + (edge.1 - edge.0) * Double(i) / Double(count), to: window))
            }
        }
    }
}
