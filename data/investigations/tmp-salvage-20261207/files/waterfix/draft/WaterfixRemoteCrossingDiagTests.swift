import Testing
import Foundation
@testable import BalloonCore

/// Diagnostic (not committed): how often a body holding water meets a refused frame, which kind, and what the App's
/// recovery makes of it (WaterPuffReproTests.appRunsTheHeartWaterPuffWithoutDroppedFrames policy). Scenarios on the
/// App's World: grab-and-shake and a window pressing the body onto the floor, with water and, for comparison, air.
@Suite(.serialized) final class WaterfixRemoteCrossingDiagTests {
    final class Recorder {
        let p: ProductionWorld, id: BalloonID, label: String
        var frames = 0, refused = 0, recovered = 0, dropped = 0, consecutive = 0, longest = 0, unrecoverable = 0
        var kinds: [String: Int] = [:], remoteRefusals = 0, localOnlyRefusals = 0, noCrossingRefusals = 0
        var pending: [WorldCommand] = []
        var lines: [String] = []
        init(_ p: ProductionWorld, _ id: BalloonID, _ label: String) { self.p = p; self.id = id; self.label = label }
        func step(_ commands: [WorldCommand] = [], _ obstacles: ObstacleSnapshot? = nil) {
            let all = pending + commands; pending = []
            frames += 1
            do { try p.step(all, obstacles); consecutive = 0; return }
            catch {
                refused += 1
                let rings = (p.world.body(of: id).map(WaterPuffReproTests.outlineCrossings) ?? [])
                    .compactMap { Int($0.split(separator: " ").last!) }
                if rings.contains(where: { $0 > SoftBalloon.numericalSelfContactLocalRing }) { remoteRefusals += 1 }
                else if rings.isEmpty { noCrossingRefusals += 1 } else { localOnlyRefusals += 1 }
                let kind = "\(error)".prefix(80) + " @" + (p.world.lastRefusal?.phase ?? "-")
                kinds[String(kind), default: 0] += 1
                if lines.count < 6 { lines.append("frame \(frames): \(error) phase \(p.world.lastRefusal?.phase ?? "-") rings \(rings.sorted())") }
                let r = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: obstacles ?? p.obstacles(), commands: all,
                                                    substepsPerFrame: p.substeps)
                if r.frame != nil { recovered += 1; consecutive = 0 }
                else if r.event.rolledBack {
                    dropped += 1; consecutive += 1; longest = max(longest, consecutive)
                    pending = all.filter(\.survivesDroppedFrame)
                } else { unrecoverable += 1 }
            }
        }
        var summary: String {
            "\(label): frames \(frames) refused \(refused) (remote \(remoteRefusals), local only \(localOnlyRefusals), none \(noCrossingRefusals)) recovered \(recovered) dropped \(dropped) longest run \(longest) unrecoverable \(unrecoverable) kinds \(kinds)"
        }
    }

    private func fill(_ r: Recorder, water: Bool) {
        for k in 0..<3 {
            if water { _ = try? r.p.world.validateSharedWaterInput(balloonID: r.id) }
            r.step([.setNextGas(species: water ? .liquidWater : .air), .inflate(id: r.id, mode: .once, cursor: nil)])
            for _ in 0..<59 { r.step() }
            _ = k
        }
        for _ in 0..<120 { r.step() }
    }

    private func shake(_ r: Recorder) throws {
        let c0 = try r.p.body(r.id).centroid
        r.step([.grabBegin(id: r.id, worldPoint: c0)])
        for k in 1...240 {
            let t = Double(k) / 60
            let cursor = c0 + Vector2(x: 0.25 * sin(2 * .pi * 2 * t), y: 0.12 * sin(2 * .pi * 3 * t))
            r.step([.grabMove(worldPoint: cursor)])
        }
        r.step([.grabEnd])
        for _ in 0..<120 { r.step() }
    }

    private func outerArea(_ b: SoftBalloon) -> Double {
        let l = b.loopRanges[0]
        return abs(PolygonMath.signedArea(of: b.positions, indices: Array(l.start..<(l.start + l.count))))
    }

    private func press(_ r: Recorder, ratio target: Double) throws {
        let f = r.p.display.frame
        let a0 = outerArea(try r.p.body(r.id))
        var edge = try r.p.body(r.id).boundingBox.maxY + 0.02
        var previous: BoardRect? = nil
        let maxStep = (200.0 / 642.86) / 60.0
        for k in 0..<420 {
            let rect = BoardRect(x: f.minX, y: edge, width: f.width, height: max(f.maxY - edge, 0.001))
            let v = previous.map { Vector2(x: 0, y: (rect.minY - $0.minY) * 60) } ?? .zero
            let window = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v, layer: .normal, cornerRadius: 0.0012)
            previous = rect
            r.step([], r.p.obstacles([window], timestamp: Double(k) / 60))
            let ratio = ((try? r.p.body(r.id)).map(outerArea) ?? a0) / a0
            if k < 300 { edge -= max(-maxStep, min(maxStep, 0.05 * (ratio - target))); edge = max(edge, f.minY + 0.010) }
            else { edge = min(edge + maxStep, f.maxY) }
        }
        for _ in 0..<120 { r.step() }
    }

    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func remoteCrossingsWithWater(family: String) throws {
        for water in [true, false] {
            let medium = water ? "water" : "air"
            do {
                let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
                let r = Recorder(p, id, "\(family) \(medium) shake")
                fill(r, water: water); try shake(r)
                print("[remotecross] \(r.summary)"); for l in r.lines { print("[remotecross]   \(l)") }
            }
            do {
                let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
                let r = Recorder(p, id, "\(family) \(medium) press 0.8")
                fill(r, water: water); try press(r, ratio: 0.8)
                print("[remotecross] \(r.summary)"); for l in r.lines { print("[remotecross]   \(l)") }
            }
        }
    }

    /// Notes on the emptied-body route: material crossings (all loops, ring by index) every frame from the end of the
    /// fill to the refusal, with the stock.
    @Test func notesEmptiedCrossingHistory() throws {
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("notes")
        func crossings() -> [String] {
            guard let b = p.world.body(of: id) else { return [] }
            var out: [String] = []
            for l in b.loopRanges {
                let ids = Array(l.start..<(l.start + l.count))
                for i in ids.indices { for j in (i + 2)..<max(i + 2, ids.count) {
                    if i == 0 && j == ids.count - 1 { continue }
                    let a = ids[i], c = ids[j], bb = ids[(i + 1) % ids.count], d = ids[(j + 1) % ids.count]
                    let pa = HydroPoint(b.positions[a].x, b.positions[a].y), pb = HydroPoint(b.positions[bb].x, b.positions[bb].y)
                    let pc = HydroPoint(b.positions[c].x, b.positions[c].y), pd = HydroPoint(b.positions[d].x, b.positions[d].y)
                    let ring = min(j - i, ids.count - (j - i))
                    if ring > SoftBalloon.numericalSelfContactLocalRing && FixedDepthCavity.intersects(pa, pb, pc, pd) {
                        out.append("\(a)-\(bb)x\(c)-\(d)r\(ring)")
                    }
                } }
            }
            return out
        }
        var frame = 0
        func step(_ c: [WorldCommand] = []) throws {
            frame += 1
            do { try p.step(c) } catch {
                print("[notescross] frame \(frame) REFUSED \(error) phase \(p.world.lastRefusal?.phase ?? "-") remote \(crossings())")
                throw error
            }
            let g = try p.gas(id), x = crossings()
            if !x.isEmpty || frame % 20 == 0 {
                print("[notescross] frame \(frame) water \(g.totalLiquidVolume) gas \(g.totalMoles) remote \(x)")
            }
        }
        for _ in 0..<3 {
            try p.world.validateSharedWaterInput(balloonID: id)
            try step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<59 { try step() }
        }
        try step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
        for _ in 0..<239 { try step() }
        print("[notescross] admission at frame \(frame)")
        try p.world.validateSharedWaterInput(balloonID: id)
        try step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)])
        for _ in 0..<59 { try step() }
    }
}
