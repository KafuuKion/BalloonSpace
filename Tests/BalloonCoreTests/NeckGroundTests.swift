import Foundation
import Testing
@testable import BalloonCore

@Suite(.serialized) struct NeckGroundTests {
    @Test func rabbitCookieWindowPress() throws {
        let outcome = try windowPress(label: "production")

        // The legacy knotA-relative overhang proxy (< 6 mm, < 14 frames) penalized eliminating
        // the knot Z-fold: when contactOrderOnLoadedWalls pins knotA back onto rootA, a 6.9 mm
        // flat neck segment still measures ~7.0 mm from knotA even as neck-beyond-root drops
        // from 11.67 mm to 6.86 mm and floor penetration vanishes. Keep printing the legacy
        // values and enforce the physical invariants directly below.
        #expect(outcome.peakFloorPenetration < 0.00001)
        #expect(outcome.peakPastRoot < 0.0075)
        #expect(outcome.pressedAreaRatio < 0.83)
        #expect(outcome.releasedAreaRatio > 0.90)
        #expect(outcome.peakKnotReversal < 0.0040)
    }

    private struct PressOutcome {
        let peakOverhang: Double
        let framesOverThreeMillimetres: Int
        let peakPastRoot: Double
        let peakKnotReversal: Double
        let peakFloorPenetration: Double
        let pressedAreaRatio: Double
        let releasedAreaRatio: Double
    }

    /// The original Rabbit-Cookie route: three air puffs, 120 settle frames, then a window
    /// across the display lowers onto the grounded balloon until it reaches 80% of its area.
    private func windowPress(label: String) throws -> PressOutcome {
        let (production, id) = try WaterPuffReproTests.grabRouteWorld("rabbit-cookie")
        let asset = try #require(production.asset(.rabbitCookie))
        try #require(asset.usesNC7OrdinaryExactBoundary)
        let balloon = try production.body(id)
        let nozzle = try #require(balloon.nozzle)
        let neckWall = (1...14).map {
            (nozzle.rootA + balloon.vertexCount - $0) % balloon.vertexCount
        }

        for _ in 0..<3 {
            try production.step([.setNextGas(species: .air), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<59 { try production.step() }
        }
        for _ in 0..<120 { try production.step() }

        let display = production.display.frame
        let outer = balloon.loopRanges[0]
        let outline = Array(outer.start..<(outer.start + outer.count))
        func area(_ vertices: [Vector2]) -> Double {
            abs(PolygonMath.signedArea(of: vertices, indices: outline))
        }
        let settled = try production.body(id)
        let settledPose = settled.positions
        let outward = settledPose[nozzle.knotA].x < settled.centroid.x ? -1.0 : 1.0
        let baselineArea = area(settledPose)
        let nearFloor = 0.001
        var peakOverhang = 0.0
        var frameAtPeak = 0
        var framesOverThreeMillimetres = 0
        var peakKnotReversal = 0.0
        var peakPastRoot = 0.0
        var peakFloorPenetration = 0.0
        var pressedAreaRatio = 1.0
        var areaRatio = 1.0
        var previous: BoardRect? = nil
        var edge = settled.boundingBox.maxY + 0.02
        let maxStep = 200.0 / 642.86 * production.dt
        var frame = 0
        var geometry = "frame,stage,vertex,x,y\n"
        let dump = ProcessInfo.processInfo.environment["BS_NECK_GROUND_GEOMETRY"]
        let focusOnRoll = ProcessInfo.processInfo.environment["BS_NECK_GROUND_STAGES"] == "1"
        let rollFrames: Set<Int> = {
            if let raw = ProcessInfo.processInfo.environment["BS_NECK_GROUND_FRAMES"] {
                let parsed = Set(raw.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
                if !parsed.isEmpty { return parsed }
            }
            return [30, 33, 36, 37, 38, 40]
        }()
        func record(_ pose: [Vector2], _ stage: String) {
            guard dump != nil else { return }
            if focusOnRoll {
                guard rollFrames.contains(frame) else { return }
            } else {
                guard frame >= 20, frame % 10 == 0 else { return }
            }
            for i in pose.indices {
                geometry += "\(frame),\(stage),\(i),\(pose[i].x),\(pose[i].y)\n"
            }
        }
        let savedStageHook = SoftBalloon.diagnosticAnyStageHook
        if dump != nil {
            SoftBalloon.diagnosticAnyStageHook = { stage, body in
                if focusOnRoll || stage == "2接触后" || stage == "3面积后" { record(body.positions, stage) }
            }
        }
        defer { SoftBalloon.diagnosticAnyStageHook = savedStageHook }

        for tick in 0..<180 {
            frame = tick + 1
            let rect = BoardRect(x: display.minX, y: edge, width: display.width,
                                 height: max(display.maxY - edge, 0.001))
            let velocity = previous.map { Vector2(x: 0, y: (rect.minY - $0.minY) / production.dt) } ?? .zero
            let window = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: velocity,
                                        layer: .normal, cornerRadius: 0.0012)
            previous = rect
            let snapshot = try production.step([], production.obstacles([window], timestamp: Double(tick) * production.dt))
            let drawn = try #require(snapshot.balloons.first { $0.id == id })
            let vertices = drawn.vertices.map { Vector2(x: Double($0.x), y: Double($0.y)) }
            record(vertices, "end")
            if let minY = vertices.map(\.y).min() {
                peakFloorPenetration = max(peakFloorPenetration, display.minY - minY)
            }
            areaRatio = area(vertices) / baselineArea
            guard tick < 100 else {
                edge = min(edge + maxStep, display.maxY)
                continue
            }
            let knot = vertices[nozzle.knotA]
            if knot.y - display.minY <= nearFloor {
                let overhang = neckWall.lazy.filter { vertices[$0].y - display.minY <= nearFloor }
                    .map { outward * (vertices[$0].x - knot.x) }.max() ?? 0
                if overhang > peakOverhang {
                    peakOverhang = overhang
                    frameAtPeak = frame
                }
                if overhang > 0.003 { framesOverThreeMillimetres += 1 }
                let root = vertices[nozzle.rootA], lip = vertices[nozzle.lipA]
                if root.y - display.minY <= nearFloor {
                    let reach = neckWall.lazy.filter { vertices[$0].y - display.minY <= nearFloor }
                        .map { outward * (vertices[$0].x - root.x) }.max() ?? 0
                    peakPastRoot = max(peakPastRoot, reach)
                }
                if max(root.y, lip.y) - display.minY <= nearFloor {
                    let reversal = max(min(root.x, lip.x) - knot.x, knot.x - max(root.x, lip.x))
                    peakKnotReversal = max(peakKnotReversal, reversal)
                }
            }
            pressedAreaRatio = min(pressedAreaRatio, areaRatio)
            edge -= max(-maxStep, min(maxStep, 0.05 * (areaRatio - 0.8)))
            edge = max(edge, display.minY + 0.010)
        }
        if let dump { try geometry.write(toFile: "\(dump).\(label).csv", atomically: true, encoding: .utf8) }
        print("[neck-ground] \(label) peak \(peakOverhang * 1000) mm at press frame \(frameAtPeak), "
              + "\(framesOverThreeMillimetres) frames above 3 mm, knot reversal \(peakKnotReversal * 1000) mm, "
              + "neck beyond root \(peakPastRoot * 1000) mm, floor penetration \(peakFloorPenetration * 1000) mm, "
              + "pressed area \(pressedAreaRatio), released area \(areaRatio)")
        return PressOutcome(peakOverhang: peakOverhang,
                            framesOverThreeMillimetres: framesOverThreeMillimetres, peakPastRoot: peakPastRoot,
                            peakKnotReversal: peakKnotReversal, peakFloorPenetration: peakFloorPenetration,
                            pressedAreaRatio: pressedAreaRatio, releasedAreaRatio: areaRatio)
    }
}
