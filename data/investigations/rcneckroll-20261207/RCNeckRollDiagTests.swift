import Testing
import Foundation
@testable import BalloonCore

/// TEMPORARY diagnostic (2026-12-07, main thread; backlog item 1): thread K's Rabbit-Cookie air press route
/// (3 air puffs, 120 settle frames, a full-width window lowered from above to 80 % area for 300 frames). From about
/// frame 320 the A-side neck wall rolls 16-19 mm past the knot along the floor. Per solver stage, how far the A-side
/// neck wall reaches past knot A along the body-to-knot axis ("overhang", mm) and which stage changes it.
@Suite(.serialized) struct RCNeckRollDiagTests {
    @Test(arguments: [0.0025])
    func rabbitCookieAirPressNeckRoll(wallGap: Double) throws {
        let savedGap = SoftBalloon.freeWallGapFloor
        SoftBalloon.freeWallGapFloor = wallGap
        defer { SoftBalloon.freeWallGapFloor = savedGap }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("rabbit-cookie")
        let body0 = try p.body(id)
        let nz = try #require(body0.nozzle)
        let watch = Array((nz.rootA - 14)...nz.rootA)
        let names = try body0.legacyRegionReferences().map(\.name)
        print("[rcroll] regions \(names.enumerated().map { "\($0.offset):\($0.element)" }); watch regions " + watch.map { "v\($0):\(body0.regionOfVertex[$0])" }.joined(separator: " ") + "; mouth regions " + [nz.knotA, nz.lipA, nz.lipB, nz.knotB].map { "v\($0):\(body0.regionOfVertex[$0])" }.joined(separator: " "))
        print("[rcroll] mouth rootA \(nz.rootA) knotA \(nz.knotA) lipA \(nz.lipA) lipB \(nz.lipB) knotB \(nz.knotB) rootB \(nz.rootB); watch \(watch.first!)...\(watch.last!); vertices \(body0.positions.count)")
        func overhang(_ x: [Vector2]) -> (Double, Int) {
            let n = Double(x.count)
            let c = x.reduce(Vector2.zero, +) * (1 / n)
            let k = x[nz.knotA]
            var a = k - c; a = a * (1 / a.length)
            var best = -Double.infinity, at = -1
            for v in watch { let o = (x[v] - k).dot(a); if o > best { best = o; at = v } }
            return (best * 1000, at)
        }
        var frame = 0
        var prev: Double?
        var sums: [String: (pos: Double, neg: Double)] = [:]
        var order: [String] = []
        var perFrame: [String: Double] = [:]
        var axis = Vector2(x: 1, y: 0)
        var prevAbs: (Double, Double)?
        var absSums: [String: (knot: Double, wall: Double)] = [:]
        let f0 = 300, f1 = 400
        SoftBalloon.diagnosticAnyStageHook = { name, body in
            guard frame >= f0, frame <= f1 else { return }
            let (o, _) = overhang(body.positions)
            if let q = prev {
                let d = o - q
                if sums[name] == nil { order.append(name); sums[name] = (0, 0) }
                if d > 0 { sums[name]!.pos += d } else { sums[name]!.neg += d }
                perFrame[name, default: 0] += d
            }
            prev = o
            let x = body.positions
            let now = (x[nz.knotA].x * 1000, watch.map { x[$0].x }.min()! * 1000)
            if let q = prevAbs, frame >= 330, frame <= 360 {
                let e = absSums[name] ?? (0, 0)
                absSums[name] = (e.knot + now.0 - q.0, e.wall + now.1 - q.1)
            }
            prevAbs = now
        }
        defer { SoftBalloon.diagnosticAnyStageHook = nil }
        func step(_ commands: [WorldCommand] = [], _ obstacles: ObstacleSnapshot? = nil, _ phase: String) throws {
            frame += 1
            perFrame = [:]
            if let b = p.world.body(of: id) {
                let x = b.positions, c = x.reduce(Vector2.zero, +) * (1 / Double(x.count))
                var a = x[nz.knotA] - c; a = a * (1 / a.length); axis = a
                prevAbs = (x[nz.knotA].x * 1000, watch.map { x[$0].x }.min()! * 1000)
            }
            _ = try p.step(commands, obstacles)
            if frame >= f0 && frame <= f1 {
                let (o, v) = overhang(try p.body(id).positions)
                let top = perFrame.sorted { abs($0.value) > abs($1.value) }.prefix(3)
                    .map { String(format: "%@ %+.2f", $0.key, $0.value) }.joined(separator: ", ")
                if frame % 10 != 0 { return }
                print(String(format: "[rcroll] gap %.4f f%d %@ overhang %.1f mm at v%d; largest stage changes %@", wallGap, frame, phase, o, v, top))
            }
        }
        for _ in 0..<3 {
            try step([.setNextGas(species: .air), .inflate(id: id, mode: .once, cursor: nil)], nil, "puff")
            for _ in 0..<59 { try step([], nil, "puff") }
        }
        for _ in 0..<120 { try step([], nil, "settle") }
        func outerArea() throws -> Double {
            let b = try p.body(id), l = b.loopRanges[0]
            return abs(PolygonMath.signedArea(of: b.positions, indices: Array(l.start..<(l.start + l.count))))
        }
        let f = p.display.frame
        let area0 = try outerArea()
        var edge = try p.body(id).boundingBox.maxY + 0.02
        var previous: BoardRect? = nil
        let maxStep = (200.0 / 642.86) / 60.0
        SoftBalloon.diagnosticFreeWallGapVertices = [:]
        for k in 0..<100 {
            let rect = BoardRect(x: f.minX, y: edge, width: f.width, height: max(f.maxY - edge, 0.001))
            let v = previous.map { Vector2(x: 0, y: (rect.minY - $0.minY) * 60) } ?? .zero
            let window = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v, layer: .normal,
                                        cornerRadius: 0.0012)
            previous = rect
            try step([], p.obstacles([window], timestamp: Double(k) / 60), "press")
            let ratio = try outerArea() / area0
            edge -= max(-maxStep, min(maxStep, 0.05 * (ratio - 0.8))); edge = max(edge, f.minY + 0.010)
        }
        print("[rcroll] frames 330-360, per stage, x motion along the floor (mm): " + order.map {
            String(format: "%@ knotA %+.1f neck-wall min-x %+.1f", $0, absSums[$0]?.knot ?? 0, absSums[$0]?.wall ?? 0) }.joined(separator: " | "))
        if let b = p.world.body(of: id) {
            let x = b.positions
            print("[rcroll] f\(frame) positions mm: " + [nz.rootA - 12, nz.rootA - 11, nz.rootA - 8, nz.rootA - 4, nz.rootA, nz.knotA, nz.lipA, nz.lipB, nz.knotB, nz.rootB].map {
                String(format: "v%d(%.1f,%.1f)", $0, x[$0].x * 1000, x[$0].y * 1000) }.joined(separator: " ") + String(format: " floor y %.1f", p.display.frame.minY * 1000))
        }
        let moved = SoftBalloon.diagnosticFreeWallGapVertices.sorted { $0.value > $1.value }.prefix(16).map { "v\($0.key):\($0.value)" }
        print("[rcroll] gap \(wallGap) wall-gap corrections in the press by vertex: \(moved)")
        print("[rcroll] gap \(wallGap) per-stage overhang change over frames \(f0)-\(f1) (mm): " + order.map {
            String(format: "%@ +%.1f/%.1f", $0, sums[$0]!.pos, sums[$0]!.neg) }.joined(separator: " | "))
    }
}
