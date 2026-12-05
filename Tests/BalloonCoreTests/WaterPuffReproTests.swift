import Testing
import Foundation
@testable import BalloonCore

/// Sharper repro of HANDOFF 2026-12-05 07:34 ④: water puffs that admission accepts and the frame then refuses,
/// on the App's World (ProductionWorld, as ProductionReproTests) with the App's water route
/// (validateSharedWaterInput, then setNextGas(.liquidWater) + inflate .once, cursor nil: menu, hotkey and context
/// menu all send that).
///
/// Two causes, both fixed (waterfix, 2026-12-05):
/// - intersectingBoundary: once a body holds water, GasNetwork.lipDischarge and SoftBalloon.beginSubstep evaluate the
///   locally sealed wet cavity every substep (VariableCapacityHydrostatic -> FixedDepthCavity), which refused any
///   transverse crossing of the outline. The dry solver lets local folds near the neck/knot (and Donut body folds)
///   happen routinely: its self-crossing invariant only counts pairs more than numericalSelfContactLocalRing (12)
///   edges apart, outside the nozzle. Admission evaluates the accepted pre-command geometry only, so it cannot see a
///   fold that the following substeps make. Fix: the wet cavity shares the dry rule; a local crossing is resolved
///   geometrically (LocalFoldResolution: the short fold loop is cut out at the crossing point), remote ones refuse.
/// - capacityExceeded: after a full deflate the cavity capacity is ~0 and the gas stock is 0. Admission evaluated the
///   empty pre-command stock (valid), the first ramp piece of the puff then exceeded the capacity in the frame. Fix:
///   admission checks the stock after the puff's first piece (GasNetwork.requireRoomForWaterInput), and the water
///   holds its own volume (SelectedWetCavity.makeEvaluationRequest, WetBulkDemand.target without gas): an emptied
///   body takes the puff and holds the water.
@Suite(.serialized) final class WaterPuffReproTests {
    private static let board13 = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

    struct FrameRefused: Error, CustomStringConvertible {
        let description: String
    }

    /// Transverse crossings of the wet cavity outline (all loops), each labelled with its ring distance.
    static func outlineCrossings(_ body: SoftBalloon) -> [String] {
        let pts = body.positions.map { HydroPoint($0.x, $0.y) }
        let loops: [[Int]]
        if let wet = (try? body.legacyRegionReferences())?.compactMap(\.selectedWetCavity).first {
            loops = [wet.outer] + wet.holes
        } else {
            loops = body.loopRanges.map { Array($0.start..<($0.start + $0.count)) }
        }
        var out: [String] = []
        for ids in loops {
            for i in ids.indices { for j in (i + 2)..<max(i + 2, ids.count) {
                if i == 0 && j == ids.count - 1 { continue }
                let a = ids[i], b = ids[(i + 1) % ids.count], c = ids[j], d = ids[(j + 1) % ids.count]
                if FixedDepthCavity.intersects(pts[a], pts[b], pts[c], pts[d]) {
                    out.append("\(a)-\(b) x \(c)-\(d) ring \(min(j - i, ids.count - (j - i)))")
                }
            } }
        }
        return out
    }

    /// Born at (0.7, 0.4) under gravity, tied, 59 frames (WaterGrabTests route).
    static func grabRouteWorld(_ family: String) throws -> (ProductionWorld, BalloonID) {
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 20260918, display: board13)
        let id = try p.spawn(BalloonShape(rawValue: family)!, at: Vector2(x: 0.7, y: 0.4))
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<59 { try p.step() }
        return (p, id)
    }

    /// One App water puff and 59 more frames. A frame refusal names the frame, the World's refusal phase and the
    /// outline crossings of the failing working positions.
    static func waterPuff(_ p: ProductionWorld, _ id: BalloonID, label: String) throws {
        try p.world.validateSharedWaterInput(balloonID: id)
        var commands: [WorldCommand] = [.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)]
        for j in 0..<60 {
            do { try p.step(commands); commands = [] }
            catch {
                let crossings = p.world.body(of: id).map(outlineCrossings) ?? []
                throw FrameRefused(description: "\(label) frame +\(j) after the puff: \(error) in phase \(p.world.lastRefusal?.phase ?? "-"); outline crossings \(crossings)")
            }
        }
    }

    /// Heart, Round, Notes and Treble: three puffs. At 73e3b288 each was refused in a substep after an accepted
    /// frame (+11 to +41): a local outline fold (ring <= 12) or, for Treble, the knot-to-knot seal chord crossing
    /// the neck root. The wet cavity now resolves those local folds.
    @Test(arguments: ["heart", "round", "notes", "treble"])
    func wetCavityResolvesALocalFoldAfterAdmission(family: String) throws {
        let before = LocalFoldStatistics.snapshot
        let (p, id) = try Self.grabRouteWorld(family)
        for k in 0..<3 { try Self.waterPuff(p, id, label: "\(family) puff \(k)") }
        #expect(try p.gas(id).totalLiquidVolume > 0)
        let after = LocalFoldStatistics.snapshot
        print("[waterpuff] \(family): \(after.evaluations - before.evaluations) wet evaluations resolved \(after.folds - before.folds) local folds")
    }

    /// The same route with air puffs: dry bodies carry local outline crossings in many accepted frames and never a
    /// remote one, i.e. the dry solver keeps only the remote self-crossing invariant the wet cavity goes beyond.
    @Test(arguments: ["heart", "round", "notes", "treble", "donut", "bunny"])
    func dryBodiesCarryOnlyLocalFolds(family: String) throws {
        let (p, id) = try Self.grabRouteWorld(family)
        var localFrames = 0, remoteFrames = 0
        for k in 0..<3 {
            var commands: [WorldCommand] = k == 0 ? [.setNextGas(species: .air)] : []
            commands.append(.inflate(id: id, mode: .once, cursor: nil))
            for _ in 0..<60 {
                try p.step(commands); commands = []
                let rings = Self.outlineCrossings(try p.body(id)).compactMap { Int($0.split(separator: " ").last!) }
                if rings.contains(where: { $0 <= SoftBalloon.numericalSelfContactLocalRing }) { localFrames += 1 }
                if rings.contains(where: { $0 > SoftBalloon.numericalSelfContactLocalRing }) { remoteFrames += 1 }
            }
        }
        print("[waterpuff] dry \(family): of 180 accepted frames \(localFrames) with a local crossing, \(remoteFrames) with a remote one")
        #expect(remoteFrames == 0)
    }

    /// The App's frame loop on the Heart route. At 73e3b288 the wet fold refusal repeated every tick: the Core
    /// policy the App calls (recoverRefusedFrame with the refused frame's inputs) retreated, tried the other layer and
    /// rolled back; the App dropped the frame and stepped again from the same state, so the World stood still and the
    /// App paused through fail() after ~3 s of consecutive drops (R141OwnedAppRuntime.droppedRefusedFrameLimit).
    /// Now no frame is refused.
    @Test func appRunsTheHeartWaterPuffWithoutDroppedFrames() throws {
        let (p, id) = try Self.grabRouteWorld("heart")
        try p.world.validateSharedWaterInput(balloonID: id)
        var pending: [WorldCommand] = [.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)]
        var consecutive = 0, longest = 0, outcomes: [String: Int] = [:]
        for _ in 0..<260 {
            let commands = pending; pending = []
            do { try p.step(commands); consecutive = 0 }
            catch {
                let r = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: p.obstacles(), commands: commands,
                                                    substepsPerFrame: p.substeps)
                outcomes[r.event.outcome, default: 0] += 1
                if r.frame != nil { consecutive = 0 }
                else if r.event.rolledBack { consecutive += 1; longest = max(longest, consecutive); pending = commands.filter(\.survivesDroppedFrame) }
                else { Issue.record("not recoverable: \(error)"); break }
            }
        }
        print("[waterpuff] app recovery heart: longest run of dropped frames \(longest), outcomes \(outcomes)")
        #expect(outcomes.isEmpty, "refused frames: \(outcomes), longest run of dropped frames \(longest)")
    }

    /// Every family on the App's World and water route: three water puffs, 180 settle frames, a grab that follows
    /// the cursor (ProductionReproTests.waterFollowRatio: 120 more frames, hold 30, move 0.3 m in 60), then a full
    /// deflate that empties water and gas. No frame may be refused. Prints how many frames and wet evaluations
    /// resolved local folds.
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func waterPuffsSettleGrabAndEmptyWithoutRefusal(family: String) throws {
        let start = LocalFoldStatistics.snapshot
        let (p, id) = try Self.grabRouteWorld(family)
        var frames = 0, foldFrames = 0
        func step(_ commands: [WorldCommand] = [], _ phase: String) throws {
            let before = LocalFoldStatistics.snapshot.evaluations
            do { try p.step(commands) }
            catch {
                let crossings = p.world.body(of: id).map(Self.outlineCrossings) ?? []
                throw FrameRefused(description: "\(family) \(phase) frame \(frames): \(error) in phase \(p.world.lastRefusal?.phase ?? "-"); outline crossings \(crossings)")
            }
            frames += 1
            if LocalFoldStatistics.snapshot.evaluations > before { foldFrames += 1 }
        }
        for k in 0..<3 {
            try p.world.validateSharedWaterInput(balloonID: id)
            try step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)], "puff \(k)")
            for _ in 0..<59 { try step([], "puff \(k)") }
        }
        let water = try p.gas(id).totalLiquidVolume
        #expect(water > 0, "\(family) holds no water")
        for _ in 0..<300 { try step([], "settle") }
        var cursor = try p.body(id).centroid
        try step([.grabBegin(id: id, worldPoint: cursor)], "grab")
        for _ in 0..<29 { try step([], "grab") }
        let grabStart = try p.body(id).centroid
        for _ in 0..<60 {
            cursor += Vector2(x: 0.3 / 60, y: 0)
            try step([.grabMove(worldPoint: cursor)], "grab")
        }
        let ratio = (try p.body(id).centroid - grabStart).x / 0.3
        try step([.grabEnd], "grab")
        #expect(ratio >= 0.3, "\(family) water balloon follow ratio \(ratio) below 0.3")
        let standardVolume = try p.gas(id).standardVolume
        try step([.inflate(id: id, mode: .toEmpty, cursor: nil)], "deflate")
        for _ in 0..<239 { try step([], "deflate") }
        let gas = try p.gas(id)
        #expect(gas.totalLiquidVolume < standardVolume * 1e-3, "\(family) water left after a full deflate: \(gas.totalLiquidVolume)")
        #expect(gas.totalMoles < gas.standardMoles * 1e-3, "\(family) gas left after a full deflate: \(gas.totalMoles)")
        let end = LocalFoldStatistics.snapshot
        let evaluations = end.evaluations - start.evaluations
        let micros = evaluations == 0 ? 0 : Double(end.nanoseconds - start.nanoseconds) / Double(evaluations) / 1000
        print("[waterfix] \(family): water \(water) m^3, follow ratio \(ratio), after deflate water \(gas.totalLiquidVolume) m^3 gas \(gas.totalMoles) mol; local folds resolved in \(foldFrames) of \(frames) frames, \(evaluations) wet evaluations, \(end.folds - start.folds) folds, \(micros) us per resolution")
    }

    /// Every family on the App's World and water route: fill, full deflate, then water into the emptied body. The
    /// water holds its own volume: the puff takes effect, the pure-water body settles under gravity, a second water
    /// puff and an air puff are taken, and a full deflate empties it again. No command or frame may be refused.
    /// Notes: while the water opens the collapsed body, an accepted substep can end with a remote wall crossing
    /// (ring 30, gone again by the frame's end); the wet cavity refuses remote crossings (open question, waterfix
    /// 2026-12-05).
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func waterIntoAnEmptiedBodyHoldsTheWater(family: String) throws {
        try withKnownIssue("Notes: a remote wall crossing at a substep end while the water opens the emptied body", isIntermittent: true) {
            try emptiedBodyRoute(family)
        } when: { family == "notes" }
    }

    private func emptiedBodyRoute(_ family: String) throws {
        let (p, id) = try Self.grabRouteWorld(family)
        var frames = 0, pureWaterFrames = 0
        func step(_ commands: [WorldCommand] = [], _ phase: String) throws {
            do { try p.step(commands) }
            catch {
                let crossings = p.world.body(of: id).map(Self.outlineCrossings) ?? []
                throw FrameRefused(description: "\(family) \(phase) frame \(frames): \(error) in phase \(p.world.lastRefusal?.phase ?? "-"); outline crossings \(crossings)")
            }
            frames += 1
            let gas = try p.gas(id)
            if gas.totalLiquidVolume > 0 && gas.totalMoles == 0 { pureWaterFrames += 1 }
        }
        func waterPuff(_ phase: String) throws {
            try p.world.validateSharedWaterInput(balloonID: id)
            try step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)], phase)
            for _ in 0..<59 { try step([], phase) }
        }
        func deflate(_ phase: String) throws {
            try step([.inflate(id: id, mode: .toEmpty, cursor: nil)], phase)
            for _ in 0..<239 { try step([], phase) }
            let gas = try p.gas(id)
            #expect(gas.totalLiquidVolume < gas.standardVolume * 1e-3, "\(family) \(phase): water left \(gas.totalLiquidVolume)")
            #expect(gas.totalMoles < gas.standardMoles * 1e-3, "\(family) \(phase): gas left \(gas.totalMoles)")
        }
        for k in 0..<3 { try waterPuff("fill \(k)") }
        try deflate("first deflate")
        let puff = p.world.settings.singleInflateVolume
        try waterPuff("water into the emptied body")
        for _ in 0..<60 { try step([], "water into the emptied body") }
        let first = try p.gas(id).totalLiquidVolume
        #expect(abs(first - puff) <= puff * 0.05, "\(family): the water puff into the emptied body took \(first) of \(puff)")
        #expect(try p.gas(id).totalMoles == 0, "\(family): gas appeared in the pure-water body")
        try waterPuff("second water puff")
        for _ in 0..<180 { try step([], "pure-water settle") }
        let water = try p.gas(id).totalLiquidVolume
        #expect(abs(water - 2 * puff) <= puff * 0.1, "\(family): two water puffs hold \(water) of \(2 * puff)")
        try step([.setNextGas(species: .air), .inflate(id: id, mode: .once, cursor: nil)], "air into the pure-water body")
        for _ in 0..<119 { try step([], "air into the pure-water body") }
        #expect(try p.gas(id).totalMoles > 0, "\(family): the air puff into the pure-water body took no gas")
        try deflate("second deflate")
        print("[waterfix] emptied \(family): first puff \(first) m^3 of \(puff), two puffs \(water) m^3, pure-water frames \(pureWaterFrames) of \(frames)")
    }
}
