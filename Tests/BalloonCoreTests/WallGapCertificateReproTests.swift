import Testing
import Foundation
@testable import BalloonCore

/// Diagnostic repro (2026-12-05, wall-gap thread): the two scenarios that throw
/// terminal_motion_certificate_budget_exhausted once `SoftBalloon.freeWallGapFloor` is on
/// (PatternUVStabilityTests round pull, EarCaptureTests deflated rabbit-cookie into the bunny
/// ear), each run with the floor at 2.5 mm and at 0, on the reference backend and on the App's
/// construction (`ProductionWorld`, as R141OwnedAppRuntime.makeRuntimeWorld).
///
/// Off by default: runs only with BALLOON_WALLGAP_REPRO=1. Per-frame traces go to
/// $BALLOON_WALLGAP_OUT (default: the temporary directory). Nothing here asserts on physics;
/// each test records whether and where the world step threw.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["BALLOON_WALLGAP_REPRO"] == "1"))
final class WallGapCertificateReproTests {
    static let outDir: URL = {
        let env = ProcessInfo.processInfo.environment
        let dir = URL(fileURLWithPath: env["BALLOON_WALLGAP_OUT"] ?? NSTemporaryDirectory())
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    static let floors: [Double] = [0.0025, 0]

    let savedFloor = SoftBalloon.freeWallGapFloor
    deinit {
        SoftBalloon.freeWallGapFloor = savedFloor
        SoftBalloon.diagnosticTerminalReplayHook = nil
    }

    // MARK: - Trace

    /// Per frame: the wall-gap pass's corrections (global counters, reset each frame) and, per
    /// body, the terminal transactions' motion-certificate use from the terminal replay hook.
    final class Trace {
        let lock = NSLock()
        var names: [ObjectIdentifier: String] = [:] {
            didSet { if Self.stdoutTrace { for (k, v) in names { print("WGBODY \(v)=\(k.hashValue)") } } }
        }
        /// WALLGAP_TRACE=1: frame markers on stdout, to interleave with any source-side trace.
        static let stdoutTrace = ProcessInfo.processInfo.environment["WALLGAP_TRACE"] != nil
        var terminals: [String: Int] = [:]
        var maxCalls: [String: Int] = [:]
        var notes: [String: [String]] = [:]
        var lines: [String] = []
        /// Every terminal replay event of the current frame (all phases, key fields only).
        var events: [String] = []
        var recent: [String] = []

        func install() {
            SoftBalloon.diagnosticTerminalReplayHook = { [unowned self] id, phase, rec in
                self.lock.lock(); defer { self.lock.unlock() }
                let name = self.names[id] ?? "?"
                var ev = "\(name):\(phase)"
                for key in ["mode", "pass", "reason", "accepted", "motionCalls", "nodes", "blockedPair", "terminalReason", "epochReason", "ccdReason", "badPairCount"] {
                    if let v = rec[key], !(v is NSNull) { ev += " \(key)=\(v)" }
                }
                self.events.append(ev.replacingOccurrences(of: "\n", with: ""))
                switch phase {
                case "end":
                    let calls = rec["motionCalls"] as? Int ?? -1
                    self.terminals[name, default: 0] += 1
                    self.maxCalls[name] = Swift.max(self.maxCalls[name] ?? 0, calls)
                    let term = "\(rec["terminalReason"] ?? "-")", epoch = "\(rec["epochReason"] ?? "-")"
                    if calls >= 6 || term != "committed" {
                        self.notes[name, default: []].append("end calls=\(calls) term=\(term) epoch=\(epoch)")
                    }
                case "epoch_blocker", "pass_motion", "scratch_epoch_fallback":
                    let accepted = rec["accepted"] as? Bool
                    if accepted == true { break }
                    let pair = (rec["blockedPair"] as? [Int]).map { "\($0)" } ?? "-"
                    self.notes[name, default: []].append("\(phase) reason=\(rec["reason"] ?? "-") pair=\(pair) calls=\(rec["motionCalls"] ?? "-") nodes=\(rec["nodes"] ?? "-")")
                default: break
                }
            }
        }

        func resetFrame() {
            lock.lock(); defer { lock.unlock() }
            terminals = [:]; maxCalls = [:]; notes = [:]; events = []
            SoftBalloon.diagnosticCounterLock.lock()
            SoftBalloon.diagnosticFreeWallGapCount = 0
            SoftBalloon.diagnosticFreeWallGapMax = 0
            SoftBalloon.diagnosticFreeWallGapVertices = [:]
            SoftBalloon.diagnosticCounterLock.unlock()
        }

        /// The frame that threw: its line plus every terminal event it emitted.
        func endThrowingFrame(_ frame: Int) {
            endFrame(frame, divergence: " (THROWING FRAME)")
            lock.lock(); defer { lock.unlock() }
            let dump = events.map { "    event " + $0 }.joined(separator: "\n")
            lines.append(dump); recent.append(dump)
            if Self.stdoutTrace { print(dump) }
        }

        func endFrame(_ frame: Int, divergence: String = "") {
            lock.lock(); defer { lock.unlock() }
            let n = SoftBalloon.diagnosticFreeWallGapCount
            let gap = n == 0 ? "gap -" : String(format: "gap n=%d max=%.3fmm v=%@", n, SoftBalloon.diagnosticFreeWallGapMax * 1000,
                "\(SoftBalloon.diagnosticFreeWallGapVertices.keys.sorted())")
            let bodies = names.values.sorted().map { "\($0)[t=\(terminals[$0] ?? 0) calls<=\(maxCalls[$0] ?? 0)]" }.joined(separator: " ")
            var line = "f=\(frame) \(gap) \(bodies)\(divergence)"
            for name in notes.keys.sorted() { for note in notes[name]! { line += "\n    \(name): \(note)" } }
            recent.append(line)
            if recent.count > 40 { recent.removeFirst() }
            if Self.stdoutTrace { print("WGFRAME " + line) }
            if n > 0 || (maxCalls.values.max() ?? 0) >= 6 || !notes.isEmpty { lines.append(line) }
        }

        func write(_ name: String, result: String) {
            let text = "# \(name)\n# result: \(result)\n" + lines.joined(separator: "\n")
                + "\n# --- last 40 frames ---\n" + recent.joined(separator: "\n") + "\n"
            try? text.write(to: WallGapCertificateReproTests.outDir.appendingPathComponent("\(name).log"),
                            atomically: true, encoding: .utf8)
        }
    }

    // MARK: - Reference backend

    private func meshAssets() throws -> [BalloonMeshAsset] {
        let dir = ProductionWorld.resources.appendingPathComponent("meshes")
        return try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
            .filter { $0.hasSuffix(".balloonmesh") }
            .map { try BalloonMeshAsset.load(Data(contentsOf: dir.appendingPathComponent($0))) }
    }

    /// EarCaptureTests.runEarImpact(shape: .rabbitCookie, deflated: true, speed: 1.2, settle: 300, frames:)
    /// step for step; `frames` 900 is the run that throws at world frame 916.
    /// `baseline` (per frame, per body positions of another run) gives the divergence column.
    private func referenceEar(floor: Double, impactFloor: Double? = nil, settle: Int = 300, frames: Int, trace: Trace?,
                              baseline: [[[Vector2]]]? = nil) throws -> (result: String, poses: [[[Vector2]]]) {
        SoftBalloon.freeWallGapFloor = floor
        var settings = PhysicsSettings()
        settings.gravity = 0; settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260918))
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))], windows: [])
        let dt = 1.0 / 60.0
        var commands: [WorldCommand] = try meshAssets().map { .registerMesh($0) }
        commands.append(.addBalloon(shape: .bunny, color: .ice, count: 1))
        commands.append(.addBalloon(shape: .rabbitCookie, color: .ice, count: 1))
        var frame = 0
        var poses: [[[Vector2]]] = []
        func step(_ c: [WorldCommand]) throws -> WorldSnapshot {
            trace?.resetFrame()
            frame += 1
            let s = try world.step(realElapsed: dt, obstacles: obstacles, commands: c)
            let now = world.allIDs.compactMap { world.body(of: $0)?.positions }
            var div = ""
            if let baseline, frame - 1 < baseline.count {
                let d = zip(now, baseline[frame - 1]).map { a, b in zip(a, b).map { $0.distance(to: $1) }.max() ?? 0 }
                div = " div=" + d.map { String(format: "%.3gmm", $0 * 1000) }.joined(separator: "/")
            }
            poses.append(now)
            trace?.endFrame(frame, divergence: div)
            return s
        }
        do {
            var snap = try step(commands)
            while snap.balloons.count < 2 { snap = try step([]) }
            let bunnyID = snap.balloons[0].id, otherID = snap.balloons[1].id
            let bun = try #require(world.body(of: bunnyID)), oth = try #require(world.body(of: otherID))
            trace?.names = [ObjectIdentifier(bun): "bunny", ObjectIdentifier(oth): "rabbit"]
            let bunnyHome = Vector2(x: 1.15, y: 0.62), otherHome = Vector2(x: 1.95, y: 1.25)
            var prep: [WorldCommand] = [.tieNozzle(id: bunnyID), .tieNozzle(id: otherID), .inflate(id: otherID, mode: .toEmpty, cursor: nil)]
            for _ in 0..<settle {
                _ = try step(prep); prep = []
                world.setVelocity(of: bunnyID, .zero); world.setVelocity(of: otherID, .zero)
                try world.translate(id: bunnyID, by: bunnyHome - bun.centroid)
                try world.translate(id: otherID, by: otherHome - oth.centroid)
            }
            let tip = bun.positions[34]
            let dir = (bun.centroid - tip).normalized(or: Vector2(x: 0, y: -1))
            let box = oth.boundingBox
            let reach = (box.width * box.width + box.height * box.height).squareRoot() * 0.5 + 0.02
            try world.translate(id: otherID, by: (tip - dir * reach) - oth.centroid)
            world.setVelocity(of: otherID, dir * 1.2)
            if let impactFloor { SoftBalloon.freeWallGapFloor = impactFloor }
            for _ in 0..<frames { _ = try step([]) }
            return ("no throw in \(frame) frames", poses)
        } catch {
            trace?.endThrowingFrame(frame)
            return ("THROW at test frame \(frame): \(error)", poses)
        }
    }

    /// PatternUVStabilityTests.testUVIsWeldedToTheSkinThroughEveryKindOfDeformation, world part only.
    private func referenceUV(floor: Double, settle: Int = 120, trace: Trace?, baseline: [[[Vector2]]]? = nil)
        throws -> (result: String, poses: [[[Vector2]]]) {
        SoftBalloon.freeWallGapFloor = floor
        let asset = try BalloonMeshAsset.load(Data(contentsOf: ProductionWorld.resources
            .appendingPathComponent("meshes/round.balloonmesh")))
        let shape = try #require(BalloonShape(rawValue: asset.shape))
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false; settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 5))
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3, height: 3))], windows: [])
        let dt = 1.0 / 60.0
        var frame = 0
        var poses: [[[Vector2]]] = []
        func step(_ c: [WorldCommand]) throws -> WorldSnapshot {
            trace?.resetFrame()
            frame += 1
            let s = try world.step(realElapsed: dt, obstacles: obstacles, commands: c)
            let now = world.allIDs.compactMap { world.body(of: $0)?.positions }
            var div = ""
            if let baseline, frame - 1 < baseline.count {
                let d = zip(now, baseline[frame - 1]).map { a, b in zip(a, b).map { $0.distance(to: $1) }.max() ?? 0 }
                div = " div=" + d.map { String(format: "%.3gmm", $0 * 1000) }.joined(separator: "/")
            }
            poses.append(now)
            trace?.endFrame(frame, divergence: div)
            return s
        }
        var phase = "start"
        do {
            var snapshot = try step([.registerMesh(asset), .addBalloon(shape: shape, color: .ice, count: 1)])
            for _ in 0..<settle { snapshot = try step([]) }
            let id = try #require(snapshot.balloons.first?.id)
            if let b = world.body(of: id) { trace?.names = [ObjectIdentifier(b): "round"] }
            func run(_ label: String, frames: Int, _ command: (Int, BalloonSnapshot) -> [WorldCommand]) throws {
                phase = label
                for k in 0..<frames {
                    let before = try #require(snapshot.balloons.first { $0.id == id })
                    snapshot = try step(command(k, before))
                }
            }
            try run("toMax", frames: 240) { k, _ in k == 0 ? [.inflate(id: id, mode: .toMax, cursor: nil)] : [] }
            try run("toEmpty", frames: 240) { k, _ in k == 0 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : [] }
            try run("toStandard", frames: 240) { k, _ in k == 0 ? [.inflate(id: id, mode: .toStandard, cursor: nil)] : [] }
            for (label, mode, amp) in [("press", SurfaceForceMode.press, -0.045), ("pull", SurfaceForceMode.pull, 0.045)] {
                try run(label, frames: 150) { k, b in
                    let anchor = b.vertices.max { $0.x < $1.x } ?? b.centroid
                    let p = Vector2(x: Double(anchor.x), y: Double(anchor.y))
                    if k == 0 { return [.surfaceForceBegin(id: id, worldPoint: p, mode: mode, boosted: false)] }
                    if k == 149 { return [.surfaceForceEnd] }
                    let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
                    let d = p - c, len = d.length
                    let dir = len > 1e-9 ? d * (1.0 / len) : Vector2(x: 1, y: 0)
                    let t = Double(k) / 149.0
                    return [.surfaceForceMove(worldPoint: p + dir * (amp * (t < 0.5 ? t * 2 : (1 - t) * 2)))]
                }
            }
            try run("grab", frames: 150) { k, b in
                let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
                if k == 0 { return [.grabBegin(id: id, worldPoint: c)] }
                if k == 149 { return [.grabEnd] }
                let t = Double(k) / 149.0
                let s = t < 0.5 ? t * 2 : (1 - t) * 2
                return [.grabMove(worldPoint: c + Vector2(x: 0.09 * s, y: 0.05 * s))]
            }
            return ("no throw in \(frame) frames", poses)
        } catch {
            trace?.endThrowingFrame(frame)
            return ("THROW at test frame \(frame) (\(phase)): \(error)", poses)
        }
    }

    @Test func referenceEarWithAndWithoutFloor() throws {
        let off = Trace(); off.install()
        let a = try referenceEar(floor: 0, frames: 900, trace: off)
        off.write("ref-ear-floor0", result: a.result)
        let on = Trace(); on.install()
        let b = try referenceEar(floor: 0.0025, frames: 900, trace: on, baseline: a.poses)
        on.write("ref-ear-floor2.5mm", result: b.result)
        print("WALLGAP ref ear floor=0: \(a.result)")
        print("WALLGAP ref ear floor=2.5mm: \(b.result)")
    }

    /// The floor during the deflate-and-settle part and during the impact, separately: tells a
    /// failure caused by the pass at impact from one reached through the settle-phase trajectory.
    @Test func referenceEarFloorByPhase() throws {
        for (settle, impact) in [(0.0025, 0.0), (0.0, 0.0025)] {
            let r = try referenceEar(floor: settle, impactFloor: impact, frames: 900, trace: nil)
            print("WALLGAP ref ear settle=\(settle * 1000)mm impact=\(impact * 1000)mm: \(r.result)")
        }
    }

    /// Base rate: the same two scenarios with a settle length a few frames off, a perturbation
    /// unrelated to the pass. Floors from BALLOON_WALLGAP_SWEEP_FLOORS (mm, comma separated).
    @Test func referenceSweep() throws {
        let floors = (ProcessInfo.processInfo.environment["BALLOON_WALLGAP_SWEEP_FLOORS"] ?? "0,2.5")
            .split(separator: ",").compactMap { Double($0) }.map { $0 / 1000 }
        for floor in floors {
            let env = ProcessInfo.processInfo.environment
            let lo = Int(env["BALLOON_WALLGAP_SWEEP_LO"] ?? "") ?? 294, hi = Int(env["BALLOON_WALLGAP_SWEEP_HI"] ?? "") ?? 306
            for settle in stride(from: lo, through: hi, by: 2) {
                let r = try referenceEar(floor: floor, settle: settle, frames: 600, trace: nil)
                print("WALLGAP sweep ear floor=\(floor * 1000)mm settle=\(settle): \(r.result)")
            }
            for settle in stride(from: 114, through: 126, by: 2) where env["BALLOON_WALLGAP_SWEEP_EAR_ONLY"] == nil {
                let r = try referenceUV(floor: floor, settle: settle, trace: nil)
                print("WALLGAP sweep uv floor=\(floor * 1000)mm settle=\(settle): \(r.result)")
            }
        }
    }

    @Test func referenceUVWithAndWithoutFloor() throws {
        let off = Trace(); off.install()
        let a = try referenceUV(floor: 0, trace: off)
        off.write("ref-uv-floor0", result: a.result)
        let on = Trace(); on.install()
        let b = try referenceUV(floor: 0.0025, trace: on, baseline: a.poses)
        on.write("ref-uv-floor2.5mm", result: b.result)
        print("WALLGAP ref uv floor=0: \(a.result)")
        print("WALLGAP ref uv floor=2.5mm: \(b.result)")
    }

    // MARK: - App construction

    /// The ear scenario on the App's World. Differences forced by the construction: positioned
    /// births at the homes; NC7 bunny/rabbit-cookie meshes, so the reference ear-tip vertex 34 is
    /// replaced by the NC7 bunny vertex farthest along the reference tip's direction.
    @Test func productionEar() throws {
        for floor in Self.floors {
            SoftBalloon.freeWallGapFloor = floor
            SoftBalloon.diagnosticFreeWallGapSeconds = 0
            let trace = Trace(); trace.install()
            var settings = PhysicsSettings()
            settings.gravity = 0; settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
            let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
            let p = try ProductionWorld(settings, seed: 20260918, display: display)
            let bunnyHome = Vector2(x: 1.15, y: 0.62), otherHome = Vector2(x: 1.95, y: 1.25)
            var frame = 0, result = "", tipVertex = -1
            do {
                let bunnyID = try p.spawn(.bunny, at: bunnyHome)
                let otherID = try p.spawn(.rabbitCookie, at: otherHome)
                trace.names = [ObjectIdentifier(try p.body(bunnyID)): "bunny", ObjectIdentifier(try p.body(otherID)): "rabbit"]
                var prep: [WorldCommand] = [.tieNozzle(id: bunnyID), .tieNozzle(id: otherID), .inflate(id: otherID, mode: .toEmpty, cursor: nil)]
                for _ in 0..<300 {
                    trace.resetFrame(); frame += 1
                    try p.step(prep); prep = []
                    trace.endFrame(frame)
                    p.world.setVelocity(of: bunnyID, .zero); p.world.setVelocity(of: otherID, .zero)
                    try p.world.translate(id: bunnyID, by: bunnyHome - p.body(bunnyID).centroid)
                    try p.world.translate(id: otherID, by: otherHome - p.body(otherID).centroid)
                }
                let bun = try p.body(bunnyID), oth = try p.body(otherID)
                // Direction of the reference ear tip 34 from the mesh centroid (standard keyframe);
                // the NC7 bunny vertex farthest along it, in the NC7 keyframe, is the tip here.
                func meanOf(_ q: [Vector2]) -> Vector2 { q.reduce(.zero, +) * (1 / Double(q.count)) }
                let ref = try BalloonMeshAsset.load(Data(contentsOf: ProductionWorld.resources
                    .appendingPathComponent("meshes/bunny.balloonmesh"))).keyframes.standard
                let refDir = (ref[34] - meanOf(ref)).normalized(or: Vector2(x: 0, y: 1))
                let nc7 = try #require(p.asset(.bunny)).keyframes.standard
                let nc7Mean = meanOf(nc7)
                tipVertex = nc7.indices.max { (nc7[$0] - nc7Mean).dot(refDir) < (nc7[$1] - nc7Mean).dot(refDir) }!
                let c = bun.centroid
                let tip = bun.positions[tipVertex]
                let dir = (c - tip).normalized(or: Vector2(x: 0, y: -1))
                let box = oth.boundingBox
                let reach = (box.width * box.width + box.height * box.height).squareRoot() * 0.5 + 0.02
                try p.world.translate(id: otherID, by: (tip - dir * reach) - oth.centroid)
                p.world.setVelocity(of: otherID, dir * 1.2)
                for _ in 0..<900 {
                    trace.resetFrame(); frame += 1
                    try p.step()
                    trace.endFrame(frame)
                }
                result = "no throw in \(frame) frames (tip vertex \(tipVertex))"
            } catch {
                trace.endThrowingFrame(frame)
                result = "THROW at test frame \(frame) (tip vertex \(tipVertex)): \(error)"
            }
            result += String(format: " passSeconds=%.3f", SoftBalloon.diagnosticFreeWallGapSeconds)
            trace.write("prod-ear-floor\(floor * 1000)mm", result: result + " frames=\(frame)")
            print("WALLGAP prod ear floor=\(floor): \(result)")
        }
    }

    /// The UV scenario on the App's World: the same command sequence on the NC7 round.
    @Test func productionUV() throws {
        for floor in Self.floors {
            SoftBalloon.freeWallGapFloor = floor
            let trace = Trace(); trace.install()
            var settings = PhysicsSettings()
            settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false; settings.gravity = 0
            let p = try ProductionWorld(settings, seed: 5,
                display: DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3, height: 3)))
            var frame = 0, result = "", phase = "birth"
            do {
                let id = try p.spawn(.round, at: Vector2(x: 1.5, y: 1.5))
                trace.names = [ObjectIdentifier(try p.body(id)): "round"]
                func run(_ label: String, frames: Int, _ command: (Int, SoftBalloon) -> [WorldCommand]) throws {
                    phase = label
                    for k in 0..<frames {
                        let cmds = command(k, try p.body(id))
                        trace.resetFrame(); frame += 1
                        try p.step(cmds)
                        trace.endFrame(frame)
                    }
                }
                try run("settle", frames: 120) { _, _ in [] }
                try run("toMax", frames: 240) { k, _ in k == 0 ? [.inflate(id: id, mode: .toMax, cursor: nil)] : [] }
                try run("toEmpty", frames: 240) { k, _ in k == 0 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : [] }
                try run("toStandard", frames: 240) { k, _ in k == 0 ? [.inflate(id: id, mode: .toStandard, cursor: nil)] : [] }
                for (label, mode, amp) in [("press", SurfaceForceMode.press, -0.045), ("pull", SurfaceForceMode.pull, 0.045)] {
                    try run(label, frames: 150) { k, b in
                        let p0 = b.positions.max { $0.x < $1.x } ?? b.centroid
                        if k == 0 { return [.surfaceForceBegin(id: id, worldPoint: p0, mode: mode, boosted: false)] }
                        if k == 149 { return [.surfaceForceEnd] }
                        let d = p0 - b.centroid, len = d.length
                        let dir = len > 1e-9 ? d * (1.0 / len) : Vector2(x: 1, y: 0)
                        let t = Double(k) / 149.0
                        return [.surfaceForceMove(worldPoint: p0 + dir * (amp * (t < 0.5 ? t * 2 : (1 - t) * 2)))]
                    }
                }
                try run("grab", frames: 150) { k, b in
                    let c = b.centroid
                    if k == 0 { return [.grabBegin(id: id, worldPoint: c)] }
                    if k == 149 { return [.grabEnd] }
                    let t = Double(k) / 149.0
                    let s = t < 0.5 ? t * 2 : (1 - t) * 2
                    return [.grabMove(worldPoint: c + Vector2(x: 0.09 * s, y: 0.05 * s))]
                }
                result = "no throw in \(frame) frames"
            } catch {
                trace.endThrowingFrame(frame)
                result = "THROW at test frame \(frame) (\(phase)): \(error)"
            }
            trace.write("prod-uv-floor\(floor * 1000)mm", result: result)
            print("WALLGAP prod uv floor=\(floor): \(result)")
        }
    }
}
