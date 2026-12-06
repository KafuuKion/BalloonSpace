import Testing
import Foundation
@testable import BalloonCore

/// Diagnostic (not committed): rabbit-cookie inward notch at v70-74 under the window press (dumpPressRoute route),
/// air (and water for comparison). Frame-end depth per press frame; stage-by-stage depth around the onset.
@Suite(.serialized) final class WaterfixRabbitNotchDiagTests {
    static func inward(_ q: [Vector2], _ loop: [Int], _ k: Int, _ s: Int) -> Double {
        let n = loop.count
        let a = q[loop[(k - s + n) % n]], b = q[loop[(k + s) % n]], p = q[loop[k]]
        let ab = b - a, len = ab.length
        guard len > 1e-12 else { return 0 }
        return (ab.x * (p - a).y - ab.y * (p - a).x) / len
    }

    @Test(arguments: [false, true])
    func rabbitNotchTrace(water: Bool) throws {
        let env = ProcessInfo.processInfo.environment
        let lo = Int(env["RN_LO"] ?? "") ?? 66, hi = Int(env["RN_HI"] ?? "") ?? 78
        let traceFrom = Int(env["RN_TRACE_FROM"] ?? "") ?? 328, traceTo = Int(env["RN_TRACE_TO"] ?? "") ?? 338
        let lastFrame = Int(env["RN_LAST"] ?? "") ?? 345
        let family = env["RN_FAMILY"] ?? "rabbit-cookie"
        if env["WATERFIX_FOLDCLIP"] == "1" { SoftBalloon.gasAreaFoldClip = true }
        if let s = env["WATERFIX_FOLDKEEP"], let x = Double(s) { SoftBalloon.gasAreaFoldClipKeep = x }
        if let s = env["WATERFIX_FOLDRING"], let n = Int(s) { SoftBalloon.gasAreaFoldClipRing = n }
        if env["WATERFIX_MOUTHRIGID"] == "1" { SoftBalloon.gasAreaMouthRigid = true }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        var frame = 0
        func step(_ c: [WorldCommand] = [], _ o: ObstacleSnapshot? = nil) throws { _ = try p.step(c, o); frame += 1 }
        for _ in 0..<3 {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            try step([.setNextGas(species: water ? .liquidWater : .air), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<59 { try step() }
        }
        for _ in 0..<120 { try step() }
        let b0 = try p.body(id)
        let loop = Array(b0.loopRanges[0].start..<(b0.loopRanges[0].start + b0.loopRanges[0].count))
        let idx = loop.indices.filter { (lo...hi).contains(loop[$0]) }
        func outward(_ q: [Vector2]) -> (Double, Int) {
            var d = -1e9, v = -1
            for kk in idx { let x = -Self.inward(q, loop, kk, 2); if x > d { d = x; v = loop[kk] } }
            return (d, v)
        }
        func depth(_ q: [Vector2]) -> (Double, Int) {
            var d = -1e9, v = -1
            for kk in idx { let x = Self.inward(q, loop, kk, 4); if x > d { d = x; v = loop[kk] } }
            return (d, v)
        }
        func area() throws -> Double { abs(PolygonMath.signedArea(of: try p.body(id).positions, indices: loop)) }
        let f = p.display.frame, a0 = try area()
        var edge = b0.boundingBox.maxY + 0.02
        var previous: BoardRect? = nil
        let maxStep = (200.0 / 642.86) / 60.0
        let label = "\(family)-" + (water ? "water" : "air")
        var out: [String] = []
        do {
            let q = b0.positions, bb = b0.boundingBox, (d, v) = depth(q)
            out.append(String(format: "rest bbox x %.3f..%.3f y %.3f..%.3f depth %.2f mm at v%d; ", bb.minX, bb.maxX, bb.minY, bb.maxY, d * 1000, v)
                       + (lo...hi).map { "v\($0)(\(String(format: "%.3f,%.3f", q[$0].x, q[$0].y)))" }.joined(separator: " "))
        }
        for k in 0..<(lastFrame - 300) {
            let rect = BoardRect(x: f.minX, y: edge, width: f.width, height: max(f.maxY - edge, 0.001))
            let v = previous.map { Vector2(x: 0, y: (rect.minY - $0.minY) * 60) } ?? .zero
            let window = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v, layer: .normal, cornerRadius: 0.0012)
            previous = rect
            let tracing = (traceFrom...traceTo).contains(frame + 1)
            SoftBalloon.k10Range = tracing ? (lo...hi) : nil
            SoftBalloon.k10Log = tracing ? { out.append("    " + $0) } : nil
            if tracing {
                var sub = 0, lastQ: [Vector2] = [], lastP: [Vector2] = [], startQ: [Vector2] = []
                SoftBalloon.diagnosticAnyStageHook = { name, body in
                    guard body.positions.count == b0.positions.count else { return }
                    let q = body.positions
                    if name.hasPrefix("0外力") { sub += 1; startQ = q }
                    if name.hasPrefix("8终"), startQ.count == q.count {
                        let dtS = 1.0 / 240.0
                        let rows = (lo...hi).map { i -> String in
                            let disp = (q[i] - startQ[i]) * (1 / dtS), v = body.velocities[i]
                            return String(format: "v%d d(%.2f,%.2f) v(%.2f,%.2f)", i, disp.x, disp.y, v.x, v.y)
                        }
                        out.append("    vel f\(frame + 1) s\(sub) " + rows.joined(separator: " "))
                    }
                    let (d, dv) = depth(q)
                    let mv = lastQ.count == q.count ? (lo...hi).map { (q[$0] - lastQ[$0]).length }.max() ?? 0 : -1
                    let vel = (lo...hi).map { body.velocities[$0].length }.max() ?? 0
                    lastQ = q
                    let pr = body.previousPositions
                    let hmv = lastP.count == pr.count ? (lo...hi).map { (pr[$0] - lastP[$0]).length }.max() ?? 0 : -1
                    lastP = pr
                    let implied = (lo...hi).map { ((q[$0] - pr[$0]) * 240).length }.max() ?? 0
                    let cx = WaterPuffReproTests.outlineCrossings(body).filter { c in c.split(whereSeparator: { !$0.isNumber }).prefix(4).compactMap { Int($0) }.allSatisfy { (lo - 4...hi + 4).contains($0) } }
                    let (od, ov) = outward(q)
                    out.append(String(format: "  f%d s%d %@ depth %.2f mm v%d out %.2f mm v%d move %.2f mm vmax %.3f", frame + 1, sub, name, d * 1000, dv, od * 1000, ov, mv * 1000, vel) + String(format: " hist %.2f mm implied %.3f", hmv * 1000, implied) + " x\(cx)")
                }
            }
            let snap = try p.step([], p.obstacles([window], timestamp: Double(k) / 60)); frame += 1
            SoftBalloon.diagnosticAnyStageHook = nil
            let ratio = try area() / a0
            edge -= max(-maxStep, min(maxStep, 0.05 * (ratio - 0.8))); edge = max(edge, f.minY + 0.010)
            let b = try p.body(id), q = b.positions, (d, dv) = depth(q)
            let contacts = snap.balloons.first { $0.id == id }?.contactNormals.filter { (lo...hi).contains($0.vertex) }.map { "\($0.vertex):\($0.windowID ?? -1)" } ?? []
            let pv = dv >= 0 ? q[dv] : .zero
            if tracing || frame == traceTo + 1 { out.append("  geom f\(frame) " + (lo - 4...hi + 4).map { $0 % q.count }.map { "v\($0)(\(String(format: "%.1f,%.1f", q[$0].x * 1000, q[$0].y * 1000)))" }.joined(separator: " ")) }
            let (od, ov) = outward(q)
            out.append(String(format: "f%d ratio %.3f edge %.4f depth %.2f mm at v%d out %.2f mm at v%d (%.4f,%.4f) ", frame, ratio, edge, d * 1000, dv, od * 1000, ov, pv.x, pv.y)
                       + "contacts \(contacts) remote \(WaterPuffReproTests.outlineCrossings(b).prefix(2))")
        }
        let dir = "\(NSTemporaryDirectory())balloonspace-claude/waterfix/rn"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try (out.joined(separator: "\n") + "\n").write(toFile: "\(dir)/\(label).txt", atomically: true, encoding: .utf8)
    }
}
