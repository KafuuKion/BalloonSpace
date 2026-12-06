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
        var afterStep: (() -> Void)?
        init(_ p: ProductionWorld, _ id: BalloonID, _ label: String) { self.p = p; self.id = id; self.label = label }
        func step(_ commands: [WorldCommand] = [], _ obstacles: ObstacleSnapshot? = nil) {
            let all = pending + commands; pending = []
            frames += 1
            do { try p.step(all, obstacles); consecutive = 0; afterStep?(); return }
            catch {
                refused += 1
                let rings = (p.world.body(of: id).map(WaterPuffReproTests.outlineCrossings) ?? [])
                    .compactMap { Int($0.split(separator: " ").last!) }
                if rings.contains(where: { $0 > SoftBalloon.numericalSelfContactLocalRing }) { remoteRefusals += 1 }
                else if rings.isEmpty { noCrossingRefusals += 1 } else { localOnlyRefusals += 1 }
                let kind = "\(error)".prefix(80) + " @" + (p.world.lastRefusal?.phase ?? "-")
                kinds[String(kind), default: 0] += 1
                if lines.count < 6 { lines.append("frame \(frames): \(error) phase \(p.world.lastRefusal?.phase ?? "-") rings \(rings.sorted()) sealed \(WaterfixRemoteCrossingDiagTests.sealedCrossings(p, id))") }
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

    /// Every crossing of the knot-sealed wet outline as the strict validator sees it (transverse, or through a vertex
    /// with its neighbours on both sides), with the material ring distance of the nearest endpoints.
    static func sealedCrossings(_ p: ProductionWorld, _ id: BalloonID) -> [String] {
        guard let b = p.world.body(of: id),
              let wet = (try? b.legacyRegionReferences())?.compactMap(\.selectedWetCavity).first,
              let sealed = try? FixedDepthCavity.knotSealedOuter(outer: wet.outer, knots: wet.knots, lips: wet.lips,
                                                                 nozzleVertices: wet.nozzleVertices) else { return ["-"] }
        let q = b.positions.map { HydroPoint($0.x, $0.y) }
        let index = Dictionary(uniqueKeysWithValues: wet.outer.enumerated().map { ($0.element, $0.offset) })
        let n = wet.outer.count
        func ring(_ e: (Int, Int), _ f: (Int, Int)) -> Int {
            var best = Int.max
            for u in [e.0, e.1] { for v in [f.0, f.1] { let d = abs(index[u]! - index[v]!); best = min(best, d, n - d) } }
            return best
        }
        let edges = sealed.indices.map { (sealed[$0], sealed[($0 + 1) % sealed.count]) }
        var nb: [Int: (Int, Int)] = [:]
        for k in sealed.indices { nb[sealed[k]] = (sealed[(k + sealed.count - 1) % sealed.count], sealed[(k + 1) % sealed.count]) }
        func atVertex(_ v: Int, _ e: (Int, Int)) -> Bool {
            let a = q[e.0], c = q[e.1], x = q[v]
            guard HydroPoint.cross(c - a, x - a) == 0, x.x >= min(a.x, c.x), x.x <= max(a.x, c.x),
                  x.y >= min(a.y, c.y), x.y <= max(a.y, c.y), let adj = nb[v] else { return false }
            let u = HydroPoint.cross(c - a, q[adj.0] - a), w = HydroPoint.cross(c - a, q[adj.1] - a)
            return (u < 0 && w > 0) || (u > 0 && w < 0)
        }
        var out: [String] = []
        for i in edges.indices { for j in (i + 1)..<edges.count {
            let e = edges[i], f = edges[j]
            if e.0 == f.0 || e.0 == f.1 || e.1 == f.0 || e.1 == f.1 { continue }
            let chord = (index[e.1]! - index[e.0]! + n) % n != 1 || (index[f.1]! - index[f.0]! + n) % n != 1
            if FixedDepthCavity.intersects(q[e.0], q[e.1], q[f.0], q[f.1]) {
                out.append("\(e.0)-\(e.1)x\(f.0)-\(f.1) r\(ring(e, f))\(chord ? " chord" : "")")
            } else if atVertex(e.0, f) || atVertex(e.1, f) || atVertex(f.0, e) || atVertex(f.1, e) {
                out.append("\(e.0)-\(e.1)x\(f.0)-\(f.1) r\(ring(e, f)) AT VERTEX\(chord ? " chord" : "")")
            }
        } }
        if let w = try? wet.evaluate(points: b.positions, env: p.world.currentEnvironment) { out.append("evaluates (level \(w.reference.level))") }
        else { do { _ = try wet.evaluate(points: b.positions, env: p.world.currentEnvironment) } catch { out.append("evaluation: \(error)") } }
        return out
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
    func remoteCrossingsWithWater(family: String) throws { try measure(family, media: [true, false]) }

    @Test func notesWaterOnly() throws { try measure("notes", media: [true]) }

    /// Candidate rule for remote crossings: every crossing of one material loop is cut out as a fold (short side).
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func remoteAsFoldsWithWater(family: String) throws {
        let saved = SelectedWetCavity.crossingResolution
        SelectedWetCavity.crossingResolution = .withinLoop
        defer { SelectedWetCavity.crossingResolution = saved }
        let start = LoopFoldStatistics.snapshot
        try measure(family, media: [true])
        let end = LoopFoldStatistics.snapshot
        print("[remotecross] \(family) any-ring folds: \(end.evaluations - start.evaluations) evaluations, \(end.folds - start.folds) folds")
    }

    private func measure(_ family: String, media: [Bool]) throws {
        for water in media {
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

    /// Candidate rule extent: on every frame end with water where only an any-ring cut makes the outline simple,
    /// how much of the sealed outline's area and how many material vertices the cut removes.
    static func remoteExtent(_ p: ProductionWorld, _ id: BalloonID) -> (fraction: Double, vertices: Int, ring: Int)? {
        guard let b = p.world.body(of: id),
              let wet = (try? b.legacyRegionReferences())?.compactMap(\.selectedWetCavity).first,
              wet.stock.volume.value > 0,
              let sealed = try? FixedDepthCavity.knotSealedOuter(outer: wet.outer, knots: wet.knots, lips: wet.lips,
                                                                 nozzleVertices: wet.nozzleVertices) else { return nil }
        let q = b.positions.map { HydroPoint($0.x, $0.y) }
        if (try? FixedDepthCavity(positions: q, outer: sealed, holes: wet.holes, depth: .fixed(1))) != nil { return nil }
        if let local = try? FixedDepthCavity.resolvingLoopFolds(positions: q, loops: [sealed] + wet.holes,
                rings: [wet.outer] + wet.holes, resolution: .localRing(SoftBalloon.numericalSelfContactLocalRing)),
           (try? FixedDepthCavity(positions: local.positions, outer: local.outer, holes: local.holes, depth: .fixed(1))) != nil {
            return nil
        }
        var ring = SoftBalloon.numericalSelfContactLocalRing
        var resolved: LoopFoldResolution?
        while ring < wet.outer.count {
            ring *= 2
            if let r = try? FixedDepthCavity.resolvingLoopFolds(positions: q, loops: [sealed] + wet.holes,
                    rings: [wet.outer] + wet.holes, resolution: .localRing(ring)),
               (try? FixedDepthCavity(positions: r.positions, outer: r.outer, holes: r.holes, depth: .fixed(1))) != nil {
                resolved = r; break
            }
        }
        guard let r = resolved else { return (1, -1, -1) }
        let whole = abs(PolygonMath.signedArea(sealed.map { b.positions[$0] }))
        let kept = abs(PolygonMath.signedArea(r.outer.map { Vector2(x: r.positions[$0].x, y: r.positions[$0].y) }))
        let removed = sealed.count - r.outer.filter { $0 < r.materialCount }.count
        return (1 - kept / max(whole, 1e-18), removed, ring)
    }

    @Test(arguments: ["notes", "rabbit-cookie", "heart", "bunny"])
    func remoteExtentUnderPress(family: String) throws {
        let saved = SelectedWetCavity.crossingResolution
        SelectedWetCavity.crossingResolution = .withinLoop
        defer { SelectedWetCavity.crossingResolution = saved }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let r = Recorder(p, id, "\(family) water press 0.8 (any ring)")
        fill(r, water: true)
        var frames = 0, worstFraction = 0.0, worstVertices = 0, worstRing = 0
        var fractions: [Double] = []
        r.afterStep = {
            if let e = Self.remoteExtent(p, id) {
                frames += 1; fractions.append(e.fraction)
                if e.fraction > worstFraction { worstFraction = e.fraction; worstVertices = e.vertices; worstRing = e.ring }
            }
        }
        try press(r, ratio: 0.8)
        fractions.sort()
        let median = fractions.isEmpty ? 0 : fractions[fractions.count / 2]
        print("[remoteextent] \(r.summary)")
        print("[remoteextent] \(family): \(frames) frame ends need a remote cut; cut-out area median \(median), worst \(worstFraction) (\(worstVertices) vertices, ring <= \(worstRing))")
    }

    @Test func notesEmptiedRouteAnyRing() throws {
        let saved = SelectedWetCavity.crossingResolution
        SelectedWetCavity.crossingResolution = .withinLoop
        defer { SelectedWetCavity.crossingResolution = saved }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("notes")
        let r = Recorder(p, id, "notes emptied route (any ring)")
        var worst = 0.0, remoteFrames = 0
        r.afterStep = { if let e = Self.remoteExtent(p, id) { remoteFrames += 1; worst = max(worst, e.fraction) } }
        fill(r, water: true)
        r.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
        for _ in 0..<239 { r.step() }
        for _ in 0..<2 {
            _ = try? p.world.validateSharedWaterInput(balloonID: id)
            r.step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<119 { r.step() }
        }
        print("[remoteextent] \(r.summary); water \(try p.gas(id).totalLiquidVolume); remote-cut frame ends \(remoteFrames), worst cut-out area \(worst)")
    }

    /// The App's World: a pure-water body (emptied, then two water puffs) fully deflated, against the same body with
    /// air. Refusals, what is left, and the peak vertex speed during the deflate.
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func pureWaterDeflate(family: String) throws {
        for water in [true, false] {
            let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
            let r = Recorder(p, id, "\(family) \(water ? "pure water" : "air") deflate")
            fill(r, water: true)
            r.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<239 { r.step() }
            for _ in 0..<2 {
                if water { _ = try? p.world.validateSharedWaterInput(balloonID: id) }
                r.step([.setNextGas(species: water ? .liquidWater : .air), .inflate(id: id, mode: .once, cursor: nil)])
                for _ in 0..<59 { r.step() }
            }
            for _ in 0..<120 { r.step() }
            let before = try p.gas(id)
            let (w0, n0) = (before.totalLiquidVolume, before.totalMoles)
            var peak = 0.0
            r.afterStep = { if let b = p.world.body(of: id) { peak = max(peak, b.velocities.map(\.length).max() ?? 0) } }
            r.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<239 { r.step() }
            let g = try p.gas(id)
            print("[purewater] \(r.summary); before water \(w0) gas \(n0), after water \(g.totalLiquidVolume) gas \(g.totalMoles), deflate peak speed \(peak) m/s")
        }
    }
}
