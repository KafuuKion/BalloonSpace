import Testing
import Foundation
@testable import BalloonCore

/// Diagnostic (not committed): the Notes water-only inward notch at vertices 189-196 under the window press
/// (WaterPuffReproTests.windowPressesAWaterBalloonWithoutRefusal route), water against air, frame by frame.
@Suite(.serialized) final class WaterfixNotchDiagTests {
    /// Signed inward offset (m) of vertex k of loop 0 from the chord of its neighbours k-s and k+s (outline CCW:
    /// inward = left of the chord direction).
    static func inward(_ q: [Vector2], _ loop: [Int], _ k: Int, _ s: Int) -> Double {
        let n = loop.count
        let a = q[loop[(k - s + n) % n]], b = q[loop[(k + s) % n]], p = q[loop[k]]
        let ab = b - a, len = ab.length
        guard len > 1e-12 else { return 0 }
        return (ab.x * (p - a).y - ab.y * (p - a).x) / len
    }

    @Test(arguments: [true, false], [true, false])
    func notesNotchTrace(water: Bool, wallGap: Bool) throws {
        guard wallGap else { return }
        let savedCCD = ContactSolver.selfCCDEnabled
        if !wallGap { ContactSolver.selfCCDEnabled = false }
        defer { ContactSolver.selfCCDEnabled = savedCCD }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("notes")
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
        func area() throws -> Double { abs(PolygonMath.signedArea(of: try p.body(id).positions, indices: loop)) }
        let f = p.display.frame, a0 = try area()
        var edge = b0.boundingBox.maxY + 0.02
        var previous: BoardRect? = nil
        let maxStep = (200.0 / 642.86) / 60.0
        let label = (water ? "water" : "air") + (wallGap ? "" : "-noccd")
        do {
            let q = b0.positions
            print("[notch] \(label) rest outline v180-205: " + (180...205).map { "v\($0)(\(String(format: "%.3f,%.3f", q[$0].x, q[$0].y)))" }.joined(separator: " "))
        }
        for k in 0..<60 {
            let rect = BoardRect(x: f.minX, y: edge, width: f.width, height: max(f.maxY - edge, 0.001))
            let v = previous.map { Vector2(x: 0, y: (rect.minY - $0.minY) * 60) } ?? .zero
            let window = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v, layer: .normal, cornerRadius: 0.0012)
            previous = rect
            var stageLog: [String] = []
            if [301, 316, 317, 318].contains(frame + 1) {
                var last: [Vector2] = []
                SoftBalloon.diagnosticAnyStageHook = { name, body in
                    let q = body.positions
                    let moves = last.count == q.count ? zip(q, last).map { ($0 - $1).length } : []
                    let moved = moves.max() ?? -1
                    let top = moves.enumerated().sorted { $0.element > $1.element }.prefix(4).map { "v\($0.offset):\(String(format: "%.1f", $0.element * 1000))" }.joined(separator: ",")
                    last = q
                    let zero = body.velocities.filter { $0.x == 0 && $0.y == 0 }.count
                    if name.hasPrefix("6.5") { stageLog.append("crossings " + WaterPuffReproTests.outlineCrossings(body).filter { !$0.hasSuffix("ring 2") && !$0.hasSuffix("ring 3") }.prefix(4).joined(separator: "; ")) }
                    stageLog.append(String(format: "%@ %.3f %d", name, moved * 1000, zero) + (name.hasPrefix("6.7") || name.hasPrefix("1.7") || name.hasPrefix("1预测") ? " top=\(top)" : "") + (name.hasPrefix("6.7") || name.hasPrefix("8") ? " reason=\(body.terminalLastReason) histmm=\(String(format: "%.3f", (zip(body.positions, body.previousPositions).map { ($0 - $1).length }.max() ?? 0) * 1000))" : ""))
                }
            }
            if SoftBalloon.diagnosticAnyStageHook != nil {
                var lastQ: [Vector2] = []
                SoftBalloon.k7DiagEndpointHook = { name, body, q in
                    let base = name.hasPrefix("r0") || lastQ.count != q.count ? body.positions : lastQ
                    let moves = zip(q, base).map { ($0 - $1).length }
                    let top = moves.enumerated().sorted { $0.element > $1.element }.prefix(3).map { "v\($0.offset):\(String(format: "%.1f", $0.element * 1000))" }.joined(separator: ",")
                    lastQ = q
                    stageLog.append("  ep \(name.prefix(150)) top=\(top)")
                }
            }
            let snap = try p.step([], p.obstacles([window], timestamp: Double(k) / 60)); frame += 1
            SoftBalloon.k7DiagEndpointHook = nil
            SoftBalloon.diagnosticAnyStageHook = nil
            if !stageLog.isEmpty {
                try? (stageLog.joined(separator: "\n") + "\n").write(toFile: "\(NSTemporaryDirectory())balloonspace-claude/waterfix/k3/stages-\(label)-f\(frame).txt", atomically: true, encoding: .utf8)
            }
            let ratio = try area() / a0
            edge -= max(-maxStep, min(maxStep, 0.05 * (ratio - 0.8))); edge = max(edge, f.minY + 0.010)
            guard k >= 8 else { continue }
            let b = try p.body(id), q = b.positions
            var deepest = 0.0, dv = -1
            for kk in loop.indices where (183...203).contains(loop[kk]) {
                let d = Self.inward(q, loop, kk, 4)
                if d > deepest { deepest = d; dv = loop[kk] }
            }
            let contacts = snap.balloons.first { $0.id == id }?.contactNormals.filter { (180...205).contains($0.vertex) }.map(\.vertex) ?? []
            var wet = ""
            if let w = (try? b.legacyRegionReferences())?.compactMap(\.selectedWetCavity).first,
               let e = try? w.evaluate(points: q, env: p.world.currentEnvironment) {
                let g = dv >= 0 && dv < e.waterGradient.count ? e.waterGradient[dv] : HydroPoint(0, 0)
                let t = dv >= 0 && dv < e.totalGradient.count ? e.totalGradient[dv] : HydroPoint(0, 0)
                wet = String(format: " level %.4f depth %.4f waterLoad(%.4f,%.4f) totalLoad(%.4f,%.4f) gasP %@", e.reference.level, e.depth, g.x, g.y, t.x, t.y,
                             e.reference.gasPressure.map { String(format: "%.1f", $0) } ?? "-")
            }
            let pv = dv >= 0 ? q[dv] : .zero, vv = dv >= 0 ? b.velocities[dv] : .zero
            let rd = snap.retreatDiagnostics.first { $0.id == id }
            let zeroV = b.velocities.filter { $0.x == 0 && $0.y == 0 }.count
            let state = " retreated \(rd?.isRetreated ?? false) reason \(rd?.reason ?? "-") speedLimit \(rd?.speedLimitRemaining ?? 0) zeroV \(zeroV)/\(b.velocities.count) asleep \(p.world.sleepingBalloonIDs.contains(id))"
            guard (312...334).contains(frame) else { continue }
            print(state)
            print(String(format: "[notch] %@ f%d ratio %.3f edge %.4f notch %.2f mm at v%d (%.4f,%.4f) vel (%.3f,%.3f)", label, frame, ratio, edge, deepest * 1000, dv, pv.x, pv.y, vv.x, vv.y)
                  + " contacts \(contacts)" + wet)
        }
    }
}
