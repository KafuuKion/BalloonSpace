import Testing
import Foundation
@testable import BalloonCore

/// Diagnosis of water puffs that admission accepts and the frame then refuses (HANDOFF 2026-12-05 07:34 ④).
/// Same World and water route as ProductionReproTests (setNextGas(.liquidWater) + inflate .once after
/// validateSharedWaterInput). Steps frame by frame and, at the first refused frame, prints the frame
/// offset after the puff, the World's typed refusal (phase, body), the wet stock and the sealed-cavity
/// geometry of the failing working positions.
@Suite(.serialized) final class WaterPuffDiagnosticTests {

    struct Refused: Error, CustomStringConvertible {
        let text: String
        var description: String { text }
    }

    /// One line per crossing pair of the wet cavity outline, plus seal/full outline verdicts and capacity.
    static func cavityReport(_ body: SoftBalloon, env: GasEnvironment?) -> String {
        guard let regions = try? body.legacyRegionReferences() else { return "no regions" }
        let pts = body.positions.map { HydroPoint($0.x, $0.y) }
        var regionOf = [Int: Int]()
        for (ri, r) in regions.enumerated() { for v in r.vertexIDs where regionOf[v] == nil { regionOf[v] = ri } }
        let outer: [Int], holes: [[Int]], knots: [Int], lips: [Int], nozzleSet: Set<Int>
        var lines: [String] = []
        if let wet = regions.compactMap(\.selectedWetCavity).first {
            outer = wet.outer; holes = wet.holes; knots = wet.knots; lips = wet.lips; nozzleSet = wet.nozzleVertices
            if let env {
                let p = pts
                if let cap = try? CalibratedCavityCapacity.evaluate(reference: wet.reference, points: p,
                                                                    calibratedAreaCycles: wet.calibratedAreaCycles) {
                    let displaced = (try? wet.pressureDisplacement(points: body.positions)) ?? .nan
                    lines.append("capacity \(cap.volume) displaced \(displaced) stockWater \(wet.stock.volume.value) stockMoles \(wet.stock.gasSpeciesMoles.reduce(0.0) { $0 + $1.moles.value })")
                } else { lines.append("capacity evaluation threw") }
                do { _ = try wet.evaluate(points: body.positions, env: env); lines.append("wet.evaluate ok") }
                catch { lines.append("wet.evaluate threw \(error)") }
            }
        } else {
            guard let nz = body.nozzle else { return "no nozzle" }
            let loops = body.loopRanges.map { Array($0.start..<($0.start + $0.count)) }
            outer = loops[0]; holes = Array(loops.dropFirst()); knots = [nz.knotA, nz.knotB]; lips = [nz.lipA, nz.lipB]
            nozzleSet = Set(regions[nz.regionIndex].vertexIDs)
            lines.append("(no wet cavity yet: body-derived outline)")
        }
        func tag(_ v: Int) -> String {
            let r = regionOf[v] ?? -1
            let throat = r >= 0 && regions[r].isThroat ? "t" : ""
            return "\(v)[r\(r)\(throat)\(nozzleSet.contains(v) ? "N" : "")]"
        }
        do { _ = try FixedDepthCavity(positions: pts, outer: outer, holes: holes, depth: .fixed(1)); lines.append("full outline: ok") }
        catch { lines.append("full outline: \(error)") }
        do {
            _ = try FixedDepthCavity.locallySealed(positions: pts, outer: outer, holes: holes, knots: knots, lips: lips,
                                                   nozzleVertices: nozzleSet, depth: .fixed(1))
            lines.append("sealed: ok")
        } catch { lines.append("sealed: \(error)") }
        // Transverse crossings on the full material outline (all loops).
        let loops = [outer] + holes
        let edges = loops.flatMap { ids in ids.indices.map { (ids[$0], ids[($0 + 1) % ids.count]) } }
        var crossings: [String] = []
        for (i, e) in edges.enumerated() {
            for f in edges.dropFirst(i + 1) {
                if e.0 == f.0 || e.0 == f.1 || e.1 == f.0 || e.1 == f.1 { continue }
                if FixedDepthCavity.intersects(pts[e.0], pts[e.1], pts[f.0], pts[f.1]) {
                    crossings.append("\(tag(e.0))-\(tag(e.1)) x \(tag(f.0))-\(tag(f.1))")
                }
            }
        }
        lines.append("material crossings \(crossings.count): " + crossings.prefix(12).joined(separator: "; "))
        // The seal chord knot-knot against every retained material edge.
        if knots.count == 2 {
            let a = pts[knots[0]], b = pts[knots[1]]
            var chordHits: [String] = []
            for f in edges where !knots.contains(f.0) && !knots.contains(f.1) {
                if FixedDepthCavity.intersects(a, b, pts[f.0], pts[f.1]) { chordHits.append("\(tag(f.0))-\(tag(f.1))") }
            }
            let dx = b.x - a.x, dy = b.y - a.y
            lines.append("knot chord \(tag(knots[0]))-\(tag(knots[1])) length \((dx * dx + dy * dy).squareRoot()) crosses: " + chordHits.joined(separator: ", "))
        }
        lines.append("nozzle vertices \(nozzleSet.count), outer \(outer.count), holes \(holes.map(\.count))")
        return lines.joined(separator: "\n    ")
    }

    static func stockLine(_ p: ProductionWorld, _ id: BalloonID) -> String {
        guard let gas = p.world.gasNetwork(of: id) else { return "no gas" }
        return "liquid \(gas.totalLiquidVolume) moles \(gas.totalMoles) standardVolume \(gas.standardVolume) standardMoles \(gas.standardMoles)"
    }

    /// Steps `frames` frames, the first with `first`. On a throw: report, roll back, report the pre-frame geometry.
    static func stepWatching(_ p: ProductionWorld, _ id: BalloonID, label: String, first: [WorldCommand], frames: Int) throws {
        var commands = first
        for j in 0..<frames {
            let before = stockLine(p, id)
            do { try p.step(commands); commands = [] }
            catch {
                let r = p.world.lastRefusal
                let env = p.world.currentEnvironment
                var text = "[wpd] \(label): frame +\(j) threw \(error)\n  refusal phase \(r?.phase ?? "-") body \(r.map { String(describing: $0.bodyID) } ?? "-") reason \(r?.reason ?? "-")\n  stock before frame: \(before)"
                if let body = p.world.body(of: id) {
                    text += "\n  at failure (working positions):\n    " + cavityReport(body, env: env)
                }
                let rolled = p.world.rollbackRefusedFrame()
                if rolled, let body = p.world.body(of: id) {
                    text += "\n  after rollback (pre-frame accepted positions):\n    " + cavityReport(body, env: env)
                    text += "\n  admission now: " + ((try? p.world.validateSharedWaterInput(balloonID: id)).map { "accepts" } ?? "refuses")
                }
                print(text)
                throw Refused(text: "\(label) frame +\(j): \(error)")
            }
        }
    }

    static func puffs(_ p: ProductionWorld, _ id: BalloonID, label: String, count: Int) throws {
        for k in 0..<count {
            try p.world.validateSharedWaterInput(balloonID: id)
            if let body = p.world.body(of: id) {
                print("[wpd] \(label) puff \(k) admitted; \(stockLine(p, id))\n    " + cavityReport(body, env: p.world.currentEnvironment))
            }
            try stepWatching(p, id, label: "\(label) puff \(k)", first: [.setNextGas(species: .liquidWater),
                .inflate(id: id, mode: .once, cursor: nil)], frames: 60)
            print("[wpd] \(label) puff \(k) ok; \(stockLine(p, id))")
        }
    }

    private static let board13 = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

    /// WaterGrabTests route (gravity, born at (0.7, 0.4), tied, 59 frames, three puffs).
    @Test(arguments: ["heart", "round", "notes", "treble", "donut", "bunny"])
    func waterPuffGrabRoute(family: String) throws {
        let shape = BalloonShape(rawValue: family)!
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 20260918, display: Self.board13)
        let id = try p.spawn(shape, at: Vector2(x: 0.7, y: 0.4))
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<59 { try p.step() }
        print("[wpd] grab \(family) settled; minY \(try p.body(id).boundingBox.minY) \(Self.stockLine(p, id))")
        try Self.puffs(p, id, label: "grab \(family)", count: 3)
    }

    /// LiquidCommandTests route: centred, tied, 60 frames; Donut with gravity, Round without.
    @Test(arguments: [("donut", true), ("round", false)])
    func waterPuffLiquidRoute(family: String, gravity: Bool) throws {
        let shape = BalloonShape(rawValue: family)!
        var settings = PhysicsSettings()
        settings.gravity = gravity ? PhysicsConstants.standardGravity : 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        let p = try ProductionWorld(settings, seed: 20260919, display: Self.board13)
        let id = try p.spawn(shape, at: Self.board13.frame.center)
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<60 { try p.step() }
        try Self.puffs(p, id, label: "liquid \(family)", count: 3)
        if !gravity {
            try Self.stepWatching(p, id, label: "liquid \(family) toEmpty", first: [.inflate(id: id, mode: .toEmpty, cursor: nil)], frames: 120)
            print("[wpd] liquid \(family) after toEmpty: \(Self.stockLine(p, id))")
            try Self.puffs(p, id, label: "liquid \(family) after-empty", count: 1)
        }
    }

    // MARK: - dry comparison and prototypes (prototype statics exist only in the uncommitted Sources diff)

    static func localCrossingCount(_ body: SoftBalloon) -> (local: Int, remote: Int) {
        let pts = body.positions.map { HydroPoint($0.x, $0.y) }
        var local = 0, remote = 0
        for r in body.loopRanges {
            let ids = Array(r.start..<(r.start + r.count))
            for i in ids.indices { for j in (i + 2)..<max(i + 2, ids.count) {
                if i == 0 && j == ids.count - 1 { continue }
                let a = ids[i], b = ids[(i + 1) % ids.count], c = ids[j], d = ids[(j + 1) % ids.count]
                if FixedDepthCavity.intersects(pts[a], pts[b], pts[c], pts[d]) {
                    if min(j - i, ids.count - (j - i)) <= SoftBalloon.numericalSelfContactLocalRing { local += 1 } else { remote += 1 }
                }
            } }
        }
        return (local, remote)
    }

    /// Same route with air puffs: how many accepted frames of a dry body carry a local/remote outline crossing.
    @Test(arguments: ["heart", "round", "notes", "treble", "donut", "bunny"])
    func dryAirRouteCrossingFrames(family: String) throws {
        let shape = BalloonShape(rawValue: family)!
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 20260918, display: Self.board13)
        let id = try p.spawn(shape, at: Vector2(x: 0.7, y: 0.4))
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<59 { try p.step() }
        var localFrames = 0, remoteFrames = 0
        for k in 0..<3 {
            var commands: [WorldCommand] = k == 0 ? [.setNextGas(species: .air)] : []
            commands.append(.inflate(id: id, mode: .once, cursor: nil))
            for _ in 0..<60 {
                try p.step(commands); commands = []
                let c = Self.localCrossingCount(try p.body(id))
                if c.local > 0 { localFrames += 1 }
                if c.remote > 0 { remoteFrames += 1 }
            }
        }
        print("[wpd] dry air \(family): numericalConstraintResponse \(try p.body(id).numericalConstraintResponseEnabled); of 180 accepted frames \(localFrames) carry a local (ring <= \(SoftBalloon.numericalSelfContactLocalRing)) outline crossing, \(remoteFrames) a remote one")
    }

    /// Water route with every accepted frame checked, HEAD rules (prints frames with crossings before the refusal).
    @Test(arguments: ["heart", "round", "notes", "treble", "donut"])
    func wetRouteCrossingFramesBeforeRefusal(family: String) throws {
        let shape = BalloonShape(rawValue: family)!
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 20260918, display: Self.board13)
        let id = try p.spawn(shape, at: Vector2(x: 0.7, y: 0.4))
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<59 { try p.step() }
        var localFrames = 0, frames = 0
        var outcome = "completed"
        outer: for k in 0..<3 {
            try p.world.validateSharedWaterInput(balloonID: id)
            var commands: [WorldCommand] = [.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)]
            for j in 0..<60 {
                do { try p.step(commands); commands = [] }
                catch { outcome = "puff \(k) frame +\(j): \(error)"; break outer }
                frames += 1
                if Self.localCrossingCount(try p.body(id)).local > 0 { localFrames += 1 }
            }
        }
        print("[wpd] wet \(family): \(frames) accepted frames, \(localFrames) with a local crossing; outcome \(outcome)")
    }

    func followRatio(_ p: ProductionWorld, _ id: BalloonID) throws -> Double {
        for _ in 0..<120 { try p.step() }
        var cursor = try p.body(id).centroid
        var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: cursor)]
        for _ in 0..<30 { try p.step(commands); commands = [] }
        let start = try p.body(id).centroid
        for _ in 0..<60 { cursor += Vector2(x: 0.3 / 60.0, y: 0); try p.step([.grabMove(worldPoint: cursor)]) }
        let ratio = (try p.body(id).centroid - start).x / 0.3
        try p.step([.grabEnd])
        return ratio
    }

    /// Prototype B: local-fold ring rule in the wet cavity. Full WaterGrab route incl. 180 settle frames and grab.
    static func setPrototype(_ mode: String) {
        FixedDepthCavity.prototypeLocalCrossingRing = mode.contains("B1") ? SoftBalloon.numericalSelfContactLocalRing : 0
        SoftBalloon.prototypeHoldWetOnGeometryRefusal = mode.contains("B2")
        FixedDepthCavity.prototypeToleratedLocalCrossings = 0
        SoftBalloon.prototypeHeldWetTotal = 0; SoftBalloon.prototypeHeldWetLongest = 0
    }
    static func resetPrototypes() {
        FixedDepthCavity.prototypeLocalCrossingRing = 0; SoftBalloon.prototypeHoldWetOnGeometryRefusal = false
        PhysicsWorld.prototypeAdmissionChecksPuffRoom = false
    }

    @Test(arguments: ["B1", "B2", "B1B2"], ["heart", "round", "notes", "treble", "donut", "bunny", "rabbit-cookie"])
    func prototypeFrameRuleGrabRoute(mode: String, family: String) throws {
        Self.setPrototype(mode)
        defer { Self.resetPrototypes() }
        let shape = BalloonShape(rawValue: family)!
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 20260918, display: Self.board13)
        let id = try p.spawn(shape, at: Vector2(x: 0.7, y: 0.4))
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<59 { try p.step() }
        try Self.puffs(p, id, label: "proto\(mode) \(family)", count: 3)
        for _ in 0..<180 { try p.step() }
        let ratio = try followRatio(p, id)
        let c = Self.localCrossingCount(try p.body(id))
        print("[wpd] proto\(mode) \(family): liquid \(try p.gas(id).totalLiquidVolume) follow \(ratio) tolerated crossing checks \(FixedDepthCavity.prototypeToleratedLocalCrossings) held substeps \(SoftBalloon.prototypeHeldWetTotal) longest held run \(SoftBalloon.prototypeHeldWetLongest) final local \(c.local) remote \(c.remote)")
        #expect(ratio >= 0.3)
    }

    /// Prototype B on the LiquidCommand Donut route, then the full deflate the reference test expects.
    @Test(arguments: ["B1", "B2", "B1B2"])
    func prototypeFrameRuleDonutFullDeflate(mode: String) throws {
        Self.setPrototype(mode)
        defer { Self.resetPrototypes() }
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        let p = try ProductionWorld(settings, seed: 20260919, display: Self.board13)
        let id = try p.spawn(.donut, at: Self.board13.frame.center)
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<60 { try p.step() }
        try Self.puffs(p, id, label: "proto\(mode) liquid donut", count: 3)
        let standardVolume = try p.gas(id).standardVolume
        try Self.stepWatching(p, id, label: "proto\(mode) liquid donut toEmpty", first: [.inflate(id: id, mode: .toEmpty, cursor: nil)], frames: 240)
        let gas = try p.gas(id)
        print("[wpd] proto\(mode) donut after toEmpty: \(Self.stockLine(p, id)); tolerated crossing checks \(FixedDepthCavity.prototypeToleratedLocalCrossings) held substeps \(SoftBalloon.prototypeHeldWetTotal) longest held run \(SoftBalloon.prototypeHeldWetLongest)")
        #expect(gas.totalLiquidVolume < standardVolume * 1e-3)
        #expect(gas.totalMoles < gas.standardMoles * 1e-3)
    }

    /// Prototype A: admission checks the stock after the puff. Filled Round keeps accepting puffs; the
    /// emptied Round is refused at admission instead of in the frame.
    @Test func prototypeAdmissionPuffRoomRound() throws {
        PhysicsWorld.prototypeAdmissionChecksPuffRoom = true
        defer { PhysicsWorld.prototypeAdmissionChecksPuffRoom = false }
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        let p = try ProductionWorld(settings, seed: 20260919, display: Self.board13)
        let id = try p.spawn(.round, at: Self.board13.frame.center)
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<60 { try p.step() }
        try Self.puffs(p, id, label: "protoA round", count: 3)
        try Self.stepWatching(p, id, label: "protoA round toEmpty", first: [.inflate(id: id, mode: .toEmpty, cursor: nil)], frames: 120)
        var refusal: String?
        do { try p.world.validateSharedWaterInput(balloonID: id) } catch { refusal = "\(error)" }
        print("[wpd] protoA emptied round admission: \(refusal ?? "accepted")")
        #expect(refusal != nil, "admission should refuse a water puff the emptied body cannot hold")
        // An air puff reopens it; water is admitted again afterwards.
        try p.step([.setNextGas(species: .air), .inflate(id: id, mode: .once, cursor: nil)])
        for _ in 0..<59 { try p.step() }
        try Self.puffs(p, id, label: "protoA round after air", count: 1)
        print("[wpd] protoA round after one air puff: water puff admitted and accepted: \(Self.stockLine(p, id))")
    }

    /// HEAD rules: what the App's frame loop does after the refusal. Calls the same Core policy the App calls
    /// (recoverRefusedFrame with the refused frame's inputs) and drops a rolled-back frame, as
    /// R141OwnedAppRuntime.advance does, for up to 200 ticks (the App pauses after ~3 s = 180 consecutive drops).
    @Test(arguments: ["heart", "treble"])
    func appRecoveryAfterWetRefusal(family: String) throws {
        Self.resetPrototypes()
        let shape = BalloonShape(rawValue: family)!
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 20260918, display: Self.board13)
        let id = try p.spawn(shape, at: Vector2(x: 0.7, y: 0.4))
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<59 { try p.step() }
        try p.world.validateSharedWaterInput(balloonID: id)
        var pending: [WorldCommand] = [.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)]
        var accepted = 0, recovered = 0, dropped = 0, consecutive = 0, maxConsecutive = 0, notRecoverable = 0
        var outcomes: [String: Int] = [:], forcedLayers: [String] = []
        for _ in 0..<200 {
            let commands = pending; pending = []
            do { try p.step(commands); accepted += 1; consecutive = 0 }
            catch {
                let r = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: p.obstacles(), commands: commands, substepsPerFrame: p.substeps)
                outcomes[r.event.outcome, default: 0] += 1
                if r.frame != nil { recovered += 1; consecutive = 0; forcedLayers += r.event.forced.map { "\($0.how):\($0.layer.rawValue)" } }
                else if r.event.rolledBack { dropped += 1; consecutive += 1; maxConsecutive = max(maxConsecutive, consecutive)
                    pending = commands.filter(\.survivesDroppedFrame) }
                else { notRecoverable += 1; break }
            }
        }
        let layer = p.world.retreatState(of: id).map { "\($0.isRetreated)" } ?? "-"
        print("[wpd] app-recovery \(family): accepted \(accepted) recovered \(recovered) dropped \(dropped) maxConsecutiveDrops \(maxConsecutive) notRecoverable \(notRecoverable) outcomes \(outcomes) forced \(forcedLayers) retreated \(layer) liquid \(Self.stockLine(p, id))")
    }

    /// HEAD rules, caller stack of the refused wet evaluation (Heart grab route, Donut liquid route).
    @Test(arguments: ["heart", "treble"])
    func traceWetRefusal(family: String) throws {
        Self.resetPrototypes()
        SelectedWetEvaluationRequest.prototypeTraceRefusals = true
        defer { SelectedWetEvaluationRequest.prototypeTraceRefusals = false }
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 20260918, display: Self.board13)
        let id = try p.spawn(BalloonShape(rawValue: family)!, at: Vector2(x: 0.7, y: 0.4))
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<59 { try p.step() }
        do { try Self.puffs(p, id, label: "trace \(family)", count: 3) } catch { print("[wpd] trace \(family) ended: \(error)") }
    }

    /// HEAD rules: emptied Round, one air puff, then one water puff (is prototype A's whole-puff room rule too strict?).
    @Test func headWaterAfterAirReopen() throws {
        Self.resetPrototypes()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        let p = try ProductionWorld(settings, seed: 20260919, display: Self.board13)
        let id = try p.spawn(.round, at: Self.board13.frame.center)
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<60 { try p.step() }
        try Self.puffs(p, id, label: "reopen round", count: 3)
        try Self.stepWatching(p, id, label: "reopen round toEmpty", first: [.inflate(id: id, mode: .toEmpty, cursor: nil)], frames: 120)
        try p.step([.setNextGas(species: .air), .inflate(id: id, mode: .once, cursor: nil)])
        for _ in 0..<59 { try p.step() }
        PhysicsWorld.prototypeAdmissionChecksPuffRoom = true
        var a: String = "accepts"
        do { try p.world.validateSharedWaterInput(balloonID: id) } catch { a = "refuses (\(error))" }
        PhysicsWorld.prototypeAdmissionChecksPuffRoom = false
        print("[wpd] reopen round after one air puff: \(Self.stockLine(p, id)); prototype A admission \(a)")
        do { try Self.puffs(p, id, label: "reopen round water", count: 1); print("[wpd] reopen round: HEAD frame accepted the water puff") }
        catch { print("[wpd] reopen round: HEAD frame refused the water puff: \(error)") }
    }
}
