import Foundation
import Testing
@testable import BalloonCore

extension NeckGroundTests {
    @Test(arguments: [BalloonShape.bunny, .donut, .rabbitCookie], [0.0, 50.0, 100.0])
    func heldShoulderOpensWithTheNeck(shape: BalloonShape, softness: Double) throws {
        let saved = SoftBalloon.gasAreaShoulderResponseEnabled
        defer { SoftBalloon.gasAreaShoulderResponseEnabled = saved }
        SoftBalloon.gasAreaShoulderResponseEnabled = false
        let baseline = try heldShoulderPress(shape: shape, softness: softness, label: "baseline")
        SoftBalloon.gasAreaShoulderResponseEnabled = true
        let candidate = try heldShoulderPress(shape: shape, softness: softness, label: "candidate")

        #expect(baseline.free == candidate.free)
        #expect(baseline.reversal > 0.001)
        #expect(candidate.reversal < baseline.reversal)
        #expect(candidate.shoulder >= baseline.shoulder * 0.98)
        #expect(candidate.area >= baseline.area * 0.98)
        #expect(candidate.releasedReversal < 0.001)
        for i in baseline.turns.indices {
            #expect(candidate.turns[i] <= baseline.turns[i] + 5,
                    "\(shape.rawValue) \(softness) edge and band \(i): \(baseline.turns[i])° to \(candidate.turns[i])°")
        }
    }

    private struct ShoulderOutcome {
        let free: [SIMD2<Float>]
        let reversal: Double
        let shoulder: Double
        let area: Double
        let releasedReversal: Double
        let turns: [Double]
    }

    /// As in the product-world hsqz probe, hold the orientation while two windows close to
    /// 60% of the free width. Compare the same material sections before, during and after it.
    private func heldShoulderPress(shape: BalloonShape, softness: Double, label: String) throws -> ShoulderOutcome {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.handRotationOptions = HandRotationOptions(allowRotationWhileMoving: false, allowSpinWhileGrabbed: false)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 6, height: 4))
        let production = try ProductionWorld(settings, seed: 917, display: display)
        let initial = try production.step([.positionedBirth(shape: shape, color: .ice, decor: .none,
            placement: .init(position: Vector2(x: 3, y: 2), layer: .normal, neckSoftnessDefault: softness,
                             sizeScale: settings.sizeScale(for: shape.rawValue), initialFill: 1))])
        let id = try #require(initial.balloons.first?.id)
        for _ in 0..<90 { try production.step() }
        let settled = try production.step([.setRetreatDisabled(id: id, disabled: true)])
        let free = try #require(settled.balloons.first?.vertices)
        let body = try production.body(id)
        let nozzle = try #require(body.nozzle)
        let count = body.loopRanges[0].count
        let knot = body.positions[nozzle.knotA]
        let farthest = try #require(body.positions.max { $0.distance(to: knot) < $1.distance(to: knot) })
        let grab = farthest + 0.35 * (body.centroid - farthest)
        try production.step([.grabBegin(id: id, worldPoint: grab)])

        let minX = try #require(free.map { Double($0.x) }.min())
        let maxX = try #require(free.map { Double($0.x) }.max())
        let centre = 0.5 * (minX + maxX)
        let half = 0.3 * (maxX - minX)
        let left = minX - 0.03, right = maxX + 0.03
        let endLeft = centre - half, endRight = centre + half
        let leftSpeed = (endLeft - left) / 1.5, rightSpeed = (endRight - right) / 1.5
        func pair(_ l: Double, _ r: Double, speeds: (Double, Double)) -> [WindowObstacle] {
            [WindowObstacle(id: 1, frame: BoardRect(x: l - 1, y: -1, width: 1, height: 6),
                            previousFrame: BoardRect(x: l - speeds.0 * production.dt - 1, y: -1, width: 1, height: 6),
                            velocity: Vector2(x: speeds.0, y: 0), layer: .normal, cornerRadius: 0.022),
             WindowObstacle(id: 3, frame: BoardRect(x: r, y: -1, width: 1, height: 6),
                            previousFrame: BoardRect(x: r - speeds.1 * production.dt, y: -1, width: 1, height: 6),
                            velocity: Vector2(x: speeds.1, y: 0), layer: .normal, cornerRadius: 0.022)]
        }
        func section(_ vertices: [Vector2], _ offset: Int) -> (Vector2, Vector2) {
            let a = (nozzle.knotA - offset + count) % count, b = (nozzle.knotB + offset) % count
            return (vertices[a], vertices[b])
        }
        func sectionWidths(_ vertices: [Vector2]) -> (Double, Double) {
            let middle = section(vertices, 15), shoulder = section(vertices, 29)
            return (middle.0.distance(to: middle.1), shoulder.0.distance(to: shoulder.1))
        }
        func heldTurns(_ vertices: [Vector2]) -> [Double] {
            let knot = section(vertices, 0), shoulder = section(vertices, 29)
            let origin = 0.5 * (knot.0 + knot.1)
            let axis = 0.5 * (shoulder.0 + shoulder.1) - origin
            let length = axis.length, normal = axis.normalized()
            let tangent = Vector2(x: normal.y, y: -normal.x)
            let outline = vertices.prefix(count).map { p in
                let d = p - origin
                return Vector2(x: d.dot(tangent), y: d.dot(normal))
            }
            func extent(at s: Double) -> (Double, Double)? {
                var left = Double.infinity, right = -Double.infinity
                for i in outline.indices {
                    let a = outline[i], b = outline[(i + 1) % outline.count]
                    guard (a.y <= s && b.y > s) || (b.y <= s && a.y > s) else { continue }
                    let x = a.x + (b.x - a.x) * ((s - a.y) / (b.y - a.y))
                    left = min(left, x)
                    right = max(right, x)
                }
                return left.isFinite ? (left, right) : nil
            }
            let arm = 0.004
            func turn(_ before: Double, _ centre: Double, _ after: Double) -> Double {
                abs(atan2(after - centre, arm) - atan2(centre - before, arm)) * 180 / .pi
            }
            var turns: [Double] = []
            for band in [0.3...0.6, 0.9...1.2] {
                var left = 0.0, right = 0.0
                for s in stride(from: band.lowerBound * length, through: band.upperBound * length, by: 0.002) {
                    guard let before = extent(at: s - arm), let centre = extent(at: s),
                          let after = extent(at: s + arm) else { continue }
                    left = max(left, turn(before.0, centre.0, after.0))
                    right = max(right, turn(before.1, centre.1, after.1))
                }
                turns.append(contentsOf: [left, right])
            }
            return turns
        }
        var timestamp = 0.0
        func step(_ windows: [WindowObstacle]) throws {
            timestamp += production.dt
            try production.step([], production.obstacles(windows, timestamp: timestamp))
        }
        for frame in 1...90 {
            let elapsed = Double(frame) * production.dt
            try step(pair(left + leftSpeed * elapsed, right + rightSpeed * elapsed, speeds: (leftSpeed, rightSpeed)))
        }
        var reversal = 0.0, shoulder = 0.0, area = 0.0
        let outer = Array(0..<count)
        for frame in 0..<120 {
            try step(pair(endLeft, endRight, speeds: (0, 0)))
            if frame >= 90 {
                let vertices = try production.body(id).positions
                let (middle, joint) = sectionWidths(vertices)
                reversal += max(0, middle - joint)
                shoulder += joint
                area += abs(PolygonMath.signedArea(of: vertices, indices: outer))
            }
        }
        let pressed = try production.body(id).positions
        let turns = heldTurns(pressed)
        if let dump = ProcessInfo.processInfo.environment["BS_NECK_GROUND_GEOMETRY"] {
            let rows = pressed.enumerated().map { "\($0.offset),\($0.element.x),\($0.element.y)" }
            let path = "\(dump)-shoulder-\(shape.rawValue)-\(Int(softness)).\(label).csv"
            try (["vertex,x,y"] + rows).joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        for frame in 1...60 {
            let distance = 0.3 * production.dt * Double(frame)
            try step(pair(endLeft - distance, endRight + distance, speeds: (-0.3, 0.3)))
        }
        try production.step([.grabEnd])
        for _ in 0..<90 { try production.step() }
        let (middle, joint) = sectionWidths(try production.body(id).positions)
        print("[neck-shoulder] \(shape.rawValue) \(softness) \(label) reversal \(reversal / 0.03) mm, shoulder \(shoulder / 0.03) mm, edge turns \(turns)")
        return ShoulderOutcome(free: free, reversal: reversal / 30, shoulder: shoulder / 30, area: area / 30,
                               releasedReversal: max(0, middle - joint), turns: turns)
    }
}
