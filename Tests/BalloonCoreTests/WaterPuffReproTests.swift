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
///   fold that the following substeps make. Fix: a crossing within one material loop is resolved geometrically
///   (LoopFoldResolution: the shorter side is cut out at the crossing point). That covers the dry rule's local folds
///   and the remote crossings of a body pressed flat under water (SelectedWetCavity.crossingResolution, default
///   .withinLoop); a crossing between loops refuses.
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
    static func grabRouteWorld(_ family: String, retreatEnabled: Bool = true) throws -> (ProductionWorld, BalloonID) {
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.retreatBehindEnabled = retreatEnabled
        settings.retreatFrontEnabled = retreatEnabled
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
        let before = LoopFoldStatistics.snapshot
        let (p, id) = try Self.grabRouteWorld(family)
        for k in 0..<3 { try Self.waterPuff(p, id, label: "\(family) puff \(k)") }
        #expect(try p.gas(id).totalLiquidVolume > 0)
        let after = LoopFoldStatistics.snapshot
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
    /// resolved loop folds.
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func waterPuffsSettleGrabAndEmptyWithoutRefusal(family: String) throws {
        let start = LoopFoldStatistics.snapshot
        // `closingWallPinch = 2` is now default ON and would retreat a floor-resting water puddle before
        // full-width top compression reaches 80% area; disable retreat here to isolate wet loop-fold resolution.
        let (p, id) = try Self.grabRouteWorld(family, retreatEnabled: false)
        var frames = 0, foldFrames = 0
        func step(_ commands: [WorldCommand] = [], _ phase: String) throws {
            let before = LoopFoldStatistics.snapshot.evaluations
            do { try p.step(commands) }
            catch {
                let crossings = p.world.body(of: id).map(Self.outlineCrossings) ?? []
                throw FrameRefused(description: "\(family) \(phase) frame \(frames): \(error) in phase \(p.world.lastRefusal?.phase ?? "-"); outline crossings \(crossings)")
            }
            frames += 1
            if LoopFoldStatistics.snapshot.evaluations > before { foldFrames += 1 }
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
        let end = LoopFoldStatistics.snapshot
        let evaluations = end.evaluations - start.evaluations
        let micros = evaluations == 0 ? 0 : Double(end.nanoseconds - start.nanoseconds) / Double(evaluations) / 1000
        print("[waterfix] \(family): water \(water) m^3, follow ratio \(ratio), after deflate water \(gas.totalLiquidVolume) m^3 gas \(gas.totalMoles) mol; loop folds resolved in \(foldFrames) of \(frames) frames, \(evaluations) wet evaluations, \(end.folds - start.folds) folds, \(micros) us per resolution")
    }

    /// Every family on the App's World and water route: fill, full deflate, then water into the emptied body. The
    /// water holds its own volume: the puff takes effect, the pure-water body settles under gravity, a second water
    /// puff and an air puff are taken, and a full deflate empties it again. No command or frame may be refused.
    /// Notes: while the water opens the collapsed body, an accepted substep can end with a remote wall crossing
    /// (ring 29-30, gone again by the frame's end); the wet cavity resolves it (WetCrossingResolution.withinLoop).
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func waterIntoAnEmptiedBodyHoldsTheWater(family: String) throws {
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
    /// Every family on the App's World: fill with water, full deflate, two water puffs into the emptied body (it now
    /// holds only water), 120 frames, then a full deflate of the pure-water body. No frame may be refused; it ends at 0
    /// water and 0 gas. The drain of a chamber holding only water follows the empty-end profile of a gas ramp
    /// (GasNetwork.liquidDrainProfile): before it, the uniform drain moved the walls faster and faster and the peak
    /// vertex speed (0.72-0.92 m/s, air 0.29-0.69 m/s) fell in the drain's last frame.
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func pureWaterFullDeflateEmptiesWithoutRefusal(family: String) throws {
        let (p, id) = try Self.grabRouteWorld(family)
        var frames = 0
        func step(_ commands: [WorldCommand] = [], _ phase: String) throws {
            do { try p.step(commands) }
            catch {
                let crossings = p.world.body(of: id).map(Self.outlineCrossings) ?? []
                throw FrameRefused(description: "\(family) \(phase) frame \(frames): \(error) in phase \(p.world.lastRefusal?.phase ?? "-"); outline crossings \(crossings)")
            }
            frames += 1
        }
        func waterPuff(_ phase: String) throws {
            try p.world.validateSharedWaterInput(balloonID: id)
            try step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)], phase)
            for _ in 0..<59 { try step([], phase) }
        }
        for k in 0..<3 { try waterPuff("fill \(k)") }
        try step([.inflate(id: id, mode: .toEmpty, cursor: nil)], "first deflate")
        for _ in 0..<239 { try step([], "first deflate") }
        for k in 0..<2 { try waterPuff("water puff \(k)") }
        for _ in 0..<120 { try step([], "settle") }
        let water = try p.gas(id).totalLiquidVolume, moles = try p.gas(id).totalMoles
        #expect(water > 0 && moles == 0, "\(family): not a pure-water body before the deflate")
        var peak = 0.0
        try step([.inflate(id: id, mode: .toEmpty, cursor: nil)], "pure-water deflate")
        for _ in 0..<239 {
            try step([], "pure-water deflate")
            peak = max(peak, try p.body(id).velocities.map(\.length).max() ?? 0)
        }
        let gas = try p.gas(id)
        #expect(gas.totalLiquidVolume == 0, "\(family): water left after the pure-water deflate: \(gas.totalLiquidVolume)")
        #expect(gas.totalMoles == 0, "\(family): gas left after the pure-water deflate: \(gas.totalMoles)")
        print("[waterfix] pure-water deflate \(family): water \(water) m^3 emptied, peak vertex speed \(peak) m/s")
    }

    /// Every family on the App's World: a body holding water comes to rest on the floor with
    /// `PhysicsWorld.substepStaticFriction` (switched on here if it is off; the patch variant as set). Two routes:
    /// three water puffs into the fresh body (water and gas), and fill, full deflate, two water puffs (only water).
    /// After 600 frames the centroid may not drift more than 0.5 mm over the next 120 frames (Donut with water and
    /// gas first rolls back and forth with a decaying amplitude, 61, 16, 4, 1.6 mm, and sleeps about 510 frames
    /// after the puffs). Without the option the floor contact's friction holds the contact patch only against the
    /// predicted velocity; the area, edge and shape passes then slide it along the floor under the water's
    /// pressure, and the body slides without end at constant speed (only water 2-12 mm/s over the seven families,
    /// Round 12 mm/s; water and gas 2-9 mm/s).
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func waterBalloonsComeToRestOnTheFloor(family: String) throws {
        let saved = PhysicsWorld.substepStaticFriction
        if saved == 0 { PhysicsWorld.substepStaticFriction = 1 }
        defer { PhysicsWorld.substepStaticFriction = saved }
        for onlyWater in [false, true] {
            let (p, id) = try Self.grabRouteWorld(family)
            func waterPuff() throws {
                try p.world.validateSharedWaterInput(balloonID: id)
                try p.step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)])
                for _ in 0..<59 { try p.step() }
            }
            for _ in 0..<3 { try waterPuff() }
            if onlyWater {
                try p.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
                for _ in 0..<239 { try p.step() }
                for _ in 0..<2 { try waterPuff() }
                #expect(try p.gas(id).totalMoles == 0, "\(family): not a pure-water body")
            }
            #expect(try p.gas(id).totalLiquidVolume > 0)
            for _ in 0..<600 { try p.step() }
            let start = try p.body(id).centroid
            for _ in 0..<120 { try p.step() }
            let drift = (try p.body(id).centroid - start).length
            #expect(drift < 0.0005, "\(family) \(onlyWater ? "only water" : "water and gas"): centroid drifted \(drift * 1000) mm in 120 frames")
            print("[wetsettle] \(family) \(onlyWater ? "only water" : "water and gas"): centroid drift \(drift * 1000) mm in 120 frames after 600")
        }
    }

    /// Every family on the App's World with the App's visible liquid surfaces: a body holding water that has come to
    /// rest falls asleep, stays on the normal layer, and keeps a level surface while asleep. Same two routes as
    /// `waterBalloonsComeToRestOnTheFloor` (switched on here if off: `substepStaticFriction` 1,
    /// `crushRetreatNeedsWindowHold` 1, `liquidSurfaceSleepsSettled`; `liquidSurfacesEnabled` on as in the App).
    /// Before: the only-water body (two puffs, about a quarter of its standard area, area deficit about 0.75 against
    /// the crush threshold 0.45) crossed the crush dwell with no window near it, retreated to another layer, was
    /// released at once and started over, a layer change about every 4 s and never asleep; and while the liquid
    /// surfaces are on no body with liquid could sleep at all. Measured (thread R, patch hold off): only water asleep
    /// 211-246 frames after the puffs, water and gas 354-617 (Donut last: it first rolls with a decaying
    /// amplitude); the frozen surface 0.02 um (only water) to 10.4 um off level.
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func waterBalloonsFallAsleepOnTheFloor(family: String) throws {
        let saved = (PhysicsWorld.substepStaticFriction, PhysicsWorld.crushRetreatNeedsWindowHold,
                     PhysicsWorld.liquidSurfacesEnabled, PhysicsWorld.liquidSurfaceSleepsSettled)
        if saved.0 == 0 { PhysicsWorld.substepStaticFriction = 1 }
        if saved.1 == 0 { PhysicsWorld.crushRetreatNeedsWindowHold = 1 }
        PhysicsWorld.liquidSurfacesEnabled = true
        PhysicsWorld.liquidSurfaceSleepsSettled = true
        defer {
            PhysicsWorld.substepStaticFriction = saved.0; PhysicsWorld.crushRetreatNeedsWindowHold = saved.1
            PhysicsWorld.liquidSurfacesEnabled = saved.2; PhysicsWorld.liquidSurfaceSleepsSettled = saved.3
        }
        /// Largest surface edge offset from level over the chambers (tilt x half width, plus the wave), m.
        func surfaceOffset(_ s: BalloonSnapshot) -> Double {
            (s.liquidSurfaces ?? []).map { l in
                abs(sin(atan2(Double(l.normal.x), Double(l.normal.y)))) * 0.5 * Double(l.waveLength) + abs(Double(l.waveAmplitude))
            }.max() ?? 0
        }
        for onlyWater in [false, true] {
            let label = "\(family) \(onlyWater ? "only water" : "water and gas")"
            let (p, id) = try Self.grabRouteWorld(family)
            func waterPuff() throws {
                try p.world.validateSharedWaterInput(balloonID: id)
                try p.step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)])
                for _ in 0..<59 { try p.step() }
            }
            for _ in 0..<3 { try waterPuff() }
            if onlyWater {
                try p.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
                for _ in 0..<239 { try p.step() }
                for _ in 0..<2 { try waterPuff() }
                #expect(try p.gas(id).totalMoles == 0, "\(label): not a pure-water body")
            }
            #expect(try p.gas(id).totalLiquidVolume > 0)
            var asleepAt: Int? = nil, asleep: BalloonSnapshot? = nil, layers = Set<String>()
            for k in 0..<1200 {
                let s = try #require(try p.step().balloons.first { $0.id == id })
                layers.insert("\(s.layer)")
                if s.isAsleep { asleepAt = k; asleep = s; break }
            }
            #expect(layers == ["normal"], "\(label): left the normal layer with no window near it: \(layers.sorted())")
            let first = try #require(asleep, "\(label): not asleep 1200 frames after the puffs")
            #expect(surfaceOffset(first) <= PhysicsWorld.sleepMaxSpeed / 60,
                    "\(label): fell asleep with its surface \(surfaceOffset(first) * 1000) mm off level")
            for _ in 0..<60 {
                let s = try #require(try p.step().balloons.first { $0.id == id })
                #expect(s.isAsleep && s.vertices == first.vertices && s.liquidSurfaces == first.liquidSurfaces,
                        "\(label): moved or woke while asleep")
                if !(s.isAsleep && s.vertices == first.vertices) { break }
            }
            print("[watersleep] \(label): asleep \(asleepAt ?? -1) frames after the puffs, surface \(surfaceOffset(first) * 1e6) um off level")
        }
    }

    /// A window lowered onto a body holding water (three App water puffs, 120 frames) presses it against the floor toward
    /// 80 % of its outline area, holds, lifts, and 120 frames follow (window edge as ProductionReproTests.pressFromTop:
    /// at most 200 points per second). The pressed wall crosses itself far apart along one loop for a substep (Notes:
    /// ring 13-29; with only the dry invariant's local folds resolved, 511 of 840 frames were refused and the App's
    /// recovery stalled; rabbit-cookie: one at ring 23). The wet cavity resolves crossings within one loop
    /// (WetCrossingResolution.withinLoop). No frame may be refused. The window reaches 82 % (Notes) and 80 %
    /// (rabbit-cookie) of the outline area.
    @Test(arguments: ["notes", "rabbit-cookie"])
    func windowPressesAWaterBalloonWithoutRefusal(family: String) throws {
        let start = LoopFoldStatistics.snapshot
        // `closingWallPinch = 2` is now default ON and would retreat a floor-resting water puddle before
        // full-width top compression reaches 80% area; disable retreat here to isolate wet loop-fold resolution.
        let (p, id) = try Self.grabRouteWorld(family, retreatEnabled: false)
        var frames = 0, foldFrames = 0
        func step(_ commands: [WorldCommand] = [], _ obstacles: ObstacleSnapshot? = nil, _ phase: String) throws {
            let before = LoopFoldStatistics.snapshot.evaluations
            do { try p.step(commands, obstacles) }
            catch {
                let crossings = p.world.body(of: id).map(Self.outlineCrossings) ?? []
                throw FrameRefused(description: "\(family) \(phase) frame \(frames): \(error) in phase \(p.world.lastRefusal?.phase ?? "-"); outline crossings \(crossings)")
            }
            frames += 1
            if LoopFoldStatistics.snapshot.evaluations > before { foldFrames += 1 }
        }
        for k in 0..<3 {
            try p.world.validateSharedWaterInput(balloonID: id)
            try step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)], nil, "puff \(k)")
            for _ in 0..<59 { try step([], nil, "puff \(k)") }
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
        var smallest = 1.0
        for k in 0..<420 {
            let rect = BoardRect(x: f.minX, y: edge, width: f.width, height: max(f.maxY - edge, 0.001))
            let v = previous.map { Vector2(x: 0, y: (rect.minY - $0.minY) * 60) } ?? .zero
            let window = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v, layer: .normal,
                                        cornerRadius: 0.0012)
            previous = rect
            try step([], p.obstacles([window], timestamp: Double(k) / 60), k < 300 ? "press" : "lift")
            let ratio = try outerArea() / area0
            smallest = min(smallest, ratio)
            if k < 300 { edge -= max(-maxStep, min(maxStep, 0.05 * (ratio - 0.8))); edge = max(edge, f.minY + 0.010) }
            else { edge = min(edge + maxStep, f.maxY) }
        }
        for _ in 0..<120 { try step([], nil, "after the press") }
        #expect(smallest <= 0.85, "\(family): the window pressed the water balloon only to \(smallest) of its area")
        #expect(try p.gas(id).totalLiquidVolume > 0)
        let end = LoopFoldStatistics.snapshot
        print("[waterfix] press \(family): smallest area ratio \(smallest); loop folds resolved in \(foldFrames) of \(frames) frames, \(end.evaluations - start.evaluations) wet evaluations, \(end.folds - start.folds) folds")
    }
}
