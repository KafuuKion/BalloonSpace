import Testing
import Foundation
@testable import BalloonCore

/// wetsettle gate dumps (copied from thread K waterfix k9), NOT for commit: BSOL outline dumps (scripts/dev/visible-spike format, physical
/// boundary) of the gate route (WaterPuffReproTests.waterPuffsSettleGrabAndEmptyWithoutRefusal) with water and
/// with air puffs, plus the frames whose wet evaluations resolved local folds. Runs only with WATERFIX_OUTLINES=<dir>.
@Suite(.serialized) final class WaterSleepGateDumps {
    static let outDir = ProcessInfo.processInfo.environment["WETSETTLE_OUTLINES"]
    init() { if let v = ProcessInfo.processInfo.environment["WETSETTLE_SSF"], let m = Int(v) { PhysicsWorld.substepStaticFriction = m }
        if let v = ProcessInfo.processInfo.environment["WETSETTLE_SSFP"], let m = Int(v) { PhysicsWorld.substepStaticFrictionPatch = m != 0 }
        if let v = ProcessInfo.processInfo.environment["WS_CRUSH"], let m = Int(v) { PhysicsWorld.crushRetreatNeedsWindowHold = m }
        if let v = ProcessInfo.processInfo.environment["WS_LSS"], let m = Int(v) { PhysicsWorld.liquidSurfaceSleepsSettled = m != 0 }
        if let v = ProcessInfo.processInfo.environment["WS_LIQ"], let m = Int(v) { PhysicsWorld.liquidSurfacesEnabled = m != 0 } }
    deinit { PhysicsWorld.substepStaticFriction = 0; PhysicsWorld.substepStaticFrictionPatch = false
        PhysicsWorld.crushRetreatNeedsWindowHold = 0; PhysicsWorld.liquidSurfaceSleepsSettled = false; PhysicsWorld.liquidSurfacesEnabled = false }

    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"], [true, false])
    func dumpGateRoute(family: String, water: Bool) throws {
        guard let dir = Self.outDir else { return }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let name = "\(family)-\(water ? "water" : "air")"
        let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).bsol")
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        var d = Data()
        func i32(_ v: Int) { var x = Int32(v).littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f64(_ v: Double) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f32(_ v: Float) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        let nozzle = p.asset(BalloonShape(rawValue: family)!)?.nozzle.vertices ?? []
        d.append(contentsOf: Array("BSOL1\0\0\0".utf8)); i32(1); i32(nozzle.count); nozzle.forEach(i32)
        h.write(d)
        var frames = 0, foldFrames: [Int] = []
        var foldTime = 0.0, plainTime = 0.0, plainFrames = 0
        func step(_ commands: [WorldCommand] = [], _ phase: String) throws {
            let before = LoopFoldStatistics.snapshot.evaluations
            let t0 = DispatchTime.now().uptimeNanoseconds
            let snap = try p.step(commands)
            let dt = Double(DispatchTime.now().uptimeNanoseconds - t0) * 1e-6
            frames += 1
            if LoopFoldStatistics.snapshot.evaluations > before { foldFrames.append(frames); foldTime += dt }
            else if phase == "settle" || phase == "puff" { plainTime += dt; plainFrames += 1 }
            guard let b = snap.balloons.first(where: { $0.id == id }) else { return }
            d = Data()
            d.append(contentsOf: Array("FRM1".utf8)); i32(frames); f64(Double(frames) / 60)
            let ph = Array(phase.utf8); i32(ph.count); d.append(contentsOf: ph); f32(Float(b.fillRatio))
            i32(0)
            i32(b.contactNormals.count); for c in b.contactNormals { i32(c.vertex); i32(c.windowID ?? -1) }
            i32(b.loopSizes.count); b.loopSizes.forEach(i32); for v in b.vertices { f32(v.x); f32(v.y) }
            i32(0)
            h.write(d)
        }
        let species: GasSpecies = water ? .liquidWater : .air
        for k in 0..<3 {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            try step([.setNextGas(species: species), .inflate(id: id, mode: .once, cursor: nil)], "puff")
            for _ in 0..<59 { try step([], "puff") }
            _ = k
        }
        for _ in 0..<300 { try step([], "settle") }
        var cursor = try p.body(id).centroid
        try step([.grabBegin(id: id, worldPoint: cursor)], "grab")
        for _ in 0..<29 { try step([], "grab") }
        for _ in 0..<60 { cursor += Vector2(x: 0.3 / 60, y: 0); try step([.grabMove(worldPoint: cursor)], "grab") }
        try step([.grabEnd], "grab")
        try step([.inflate(id: id, mode: .toEmpty, cursor: nil)], "deflate")
        for _ in 0..<239 { try step([], "deflate") }
        try (foldFrames.map(String.init).joined(separator: "\n") + "\n").write(
            to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).folds.txt"), atomically: true, encoding: .utf8)
        print("[waterfix-diag] \(name): \(frames) frames, folds resolved in \(foldFrames.count); mean step ms: fold frames \(foldFrames.isEmpty ? 0 : foldTime / Double(foldFrames.count)), other puff/settle frames \(plainFrames == 0 ? 0 : plainTime / Double(plainFrames))")
    }
    /// The window press route (WaterPuffReproTests.windowPressesAWaterBalloonWithoutRefusal): BSOL frames, fold frames,
    /// frames whose frame-end outline crosses itself remotely (ring > 12), and refused frames (App recovery).
    @Test(arguments: ["notes", "rabbit-cookie"], [true, false])
    func dumpPressRoute(family: String, water: Bool) throws {
        guard let dir = Self.outDir else { return }
        var zeroFrames = 0
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let name = "\(family)-\(water ? "water" : "air")"
        let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).bsol")
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        var d = Data()
        func i32(_ v: Int) { var x = Int32(v).littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f64(_ v: Double) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f32(_ v: Float) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        let nozzle = p.asset(BalloonShape(rawValue: family)!)?.nozzle.vertices ?? []
        d.append(contentsOf: Array("BSOL1\0\0\0".utf8)); i32(1); i32(nozzle.count); nozzle.forEach(i32)
        h.write(d)
        var frames = 0, foldFrames: [Int] = [], remoteFrames: [String] = [], refused: [String] = []
        var pending: [WorldCommand] = []
        func write(_ snap: WorldSnapshot, _ phase: String) {
            guard let b = snap.balloons.first(where: { $0.id == id }) else { return }
            d = Data()
            d.append(contentsOf: Array("FRM1".utf8)); i32(frames); f64(Double(frames) / 60)
            let ph = Array(phase.utf8); i32(ph.count); d.append(contentsOf: ph); f32(Float(b.fillRatio))
            i32(0)
            i32(b.contactNormals.count); for c in b.contactNormals { i32(c.vertex); i32(c.windowID ?? -1) }
            i32(b.loopSizes.count); b.loopSizes.forEach(i32); for v in b.vertices { f32(v.x); f32(v.y) }
            i32(0)
            h.write(d)
        }
        func step(_ commands: [WorldCommand] = [], _ obstacles: ObstacleSnapshot? = nil, _ phase: String) {
            let all = pending + commands; pending = []
            let before = LoopFoldStatistics.snapshot.evaluations
            frames += 1
            do { write(try p.step(all, obstacles), phase) }
            catch {
                refused.append("\(frames) \(phase): \(error)")
                let r = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: obstacles ?? p.obstacles(), commands: all,
                                                    substepsPerFrame: p.substeps)
                if let snap = r.frame { write(snap.metadata, phase) } else if r.event.rolledBack { pending = all.filter(\.survivesDroppedFrame) }
            }
            if LoopFoldStatistics.snapshot.evaluations > before { foldFrames.append(frames) }
            if let b = p.world.body(of: id), b.velocities.allSatisfy({ $0.x == 0 && $0.y == 0 }) { zeroFrames += 1 }
            if let b = p.world.body(of: id) {
                let remote = WaterPuffReproTests.outlineCrossings(b).filter { Int($0.split(separator: " ").last!)! > SoftBalloon.numericalSelfContactLocalRing }
                if !remote.isEmpty { remoteFrames.append("\(frames) \(phase) \(remote.count) \(remote.prefix(2))") }
            }
        }
        let species: GasSpecies = water ? .liquidWater : .air
        for k in 0..<3 {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            step([.setNextGas(species: species), .inflate(id: id, mode: .once, cursor: nil)], nil, "puff")
            for _ in 0..<59 { step([], nil, "puff") }
            _ = k
        }
        for _ in 0..<120 { step([], nil, "settle") }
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
            step([], p.obstacles([window], timestamp: Double(k) / 60), k < 300 ? "press" : "lift")
            let ratio = try outerArea() / area0
            smallest = min(smallest, ratio)
            if k < 300 { edge -= max(-maxStep, min(maxStep, 0.05 * (ratio - 0.8))); edge = max(edge, f.minY + 0.010) }
            else { edge = min(edge + maxStep, f.maxY) }
        }
        for _ in 0..<120 { step([], nil, "after") }
        let base = URL(fileURLWithPath: dir)
        try (foldFrames.map(String.init).joined(separator: "\n") + "\n").write(to: base.appendingPathComponent("\(name).folds.txt"), atomically: true, encoding: .utf8)
        try (remoteFrames.joined(separator: "\n") + "\n").write(to: base.appendingPathComponent("\(name).remote.txt"), atomically: true, encoding: .utf8)
        try (refused.joined(separator: "\n") + "\n").write(to: base.appendingPathComponent("\(name).refused.txt"), atomically: true, encoding: .utf8)
        print("[waterfix-press] \(name): \(frames) frames, smallest ratio \(smallest), fold frames \(foldFrames.count), frame-end remote crossings \(remoteFrames.count), refused \(refused.count), all-zero-velocity frames \(zeroFrames)")
    }
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"], [true, false])
    func pureWaterDeflateTrace(family: String, water: Bool) throws {
        guard Self.outDir != nil else { return }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let name = "pw-\(family)-\(water ? "water" : "air")"
        var h: FileHandle?
        var d = Data()
        func i32(_ v: Int) { var x = Int32(v).littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f64(_ v: Double) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f32(_ v: Float) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        let nozzle = p.asset(BalloonShape(rawValue: family)!)?.nozzle.vertices ?? []
        if let dir = Self.outDir {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).bsol")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            h = try FileHandle(forWritingTo: url)
            d.append(contentsOf: Array("BSOL1\0\0\0".utf8)); i32(1); i32(nozzle.count); nozzle.forEach(i32)
            h?.write(d)
        }
        defer { try? h?.close() }
        var frames = 0, refused: [String] = [], dropped = 0, recovered = 0
        var pending: [WorldCommand] = []
        func write(_ snap: WorldSnapshot, _ phase: String) {
            guard let h, let b = snap.balloons.first(where: { $0.id == id }) else { return }
            d = Data()
            d.append(contentsOf: Array("FRM1".utf8)); i32(frames); f64(Double(frames) / 60)
            let ph = Array(phase.utf8); i32(ph.count); d.append(contentsOf: ph); f32(Float(b.fillRatio))
            i32(0)
            i32(b.contactNormals.count); for c in b.contactNormals { i32(c.vertex); i32(c.windowID ?? -1) }
            i32(b.loopSizes.count); b.loopSizes.forEach(i32); for v in b.vertices { f32(v.x); f32(v.y) }
            i32(0)
            h.write(d)
        }
        func step(_ commands: [WorldCommand] = [], _ phase: String) {
            let all = pending + commands; pending = []
            frames += 1
            do { write(try p.step(all), phase) }
            catch {
                refused.append("\(frames) \(phase): \(error) @\(p.world.lastRefusal?.phase ?? "-")")
                let r = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: p.obstacles(), commands: all,
                                                    substepsPerFrame: p.substeps)
                if let snap = r.frame { recovered += 1; write(snap.metadata, phase) }
                else if r.event.rolledBack { dropped += 1; pending = all.filter(\.survivesDroppedFrame) }
            }
        }
        for _ in 0..<3 {
            try p.world.validateSharedWaterInput(balloonID: id)
            step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)], "fill")
            for _ in 0..<59 { step([], "fill") }
        }
        step([.inflate(id: id, mode: .toEmpty, cursor: nil)], "first deflate")
        for _ in 0..<239 { step([], "first deflate") }
        for _ in 0..<2 {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            step([.setNextGas(species: water ? .liquidWater : .air), .inflate(id: id, mode: .once, cursor: nil)], "refill")
            for _ in 0..<59 { step([], "refill") }
        }
        for _ in 0..<120 { step([], "settle") }
        let b0 = try p.body(id)
        let loop0 = Array(b0.loopRanges[0].start..<(b0.loopRanges[0].start + b0.loopRanges[0].count))
        func outerArea(_ b: SoftBalloon) -> Double { abs(PolygonMath.signedArea(of: b.positions, indices: loop0)) }
        let nozzleSet = Set(nozzle)
        func nozzleDistance(_ v: Int) -> Int {
            guard let k = loop0.firstIndex(of: v) else { return -1 }
            var best = Int.max
            for z in nozzle { if let j = loop0.firstIndex(of: z) { let dd = abs(j - k); best = min(best, dd, loop0.count - dd) } }
            return best
        }
        let gNow = try p.gas(id); let g0 = (totalLiquidVolume: gNow.totalLiquidVolume, totalMoles: gNow.totalMoles)
        let area0 = outerArea(b0), mass0 = b0.masses.reduce(0, +)
        var rows: [String] = ["frame,water_m3,gas_mol,area_ratio,peak_speed,peak_vertex,peak_nozzle_ring,peak_body_speed,rms_speed,kinetic_J,centroid_vy"]
        var peak = 0.0, peakBody = 0.0, peakFrame = 0, peakBodyFrame = 0, peakWhere = "", maxKE = 0.0, maxKEFrame = 0
        var t90 = -1, t10 = -1, emptyFrame = -1
        for k in 0..<240 {
            step(k == 0 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : [], "deflate")
            guard let b = p.world.body(of: id) else { continue }
            let g = try p.gas(id)
            let speeds = b.velocities.map(\.length)
            var vmax = 0.0, vi = 0, vbody = 0.0
            for (i, s) in speeds.enumerated() {
                if s > vmax { vmax = s; vi = i }
                if !nozzleSet.contains(i) && nozzleDistance(i) > 6 { vbody = max(vbody, s) }
            }
            let rms = (speeds.map { $0 * $0 }.reduce(0, +) / Double(max(speeds.count, 1))).squareRoot()
            var ke = 0.0, mom = Vector2.zero, m = 0.0
            for (i, v) in b.velocities.enumerated() { ke += 0.5 * b.masses[i] * (v.x * v.x + v.y * v.y); mom = mom + v * b.masses[i]; m += b.masses[i] }
            let ratio = outerArea(b) / area0
            if t90 < 0 && ratio < 0.9 { t90 = k }
            if t10 < 0 && ratio < 0.1 { t10 = k }
            if emptyFrame < 0 && g.totalLiquidVolume <= g0.totalLiquidVolume * 0.01 && g.totalMoles <= g0.totalMoles * 0.01 { emptyFrame = k }
            if vmax > peak { peak = vmax; peakFrame = k; peakWhere = "v\(vi) ring \(nozzleDistance(vi)) from nozzle" }
            if vbody > peakBody { peakBody = vbody; peakBodyFrame = k }
            if ke > maxKE { maxKE = ke; maxKEFrame = k }
            rows.append("\(k),\(g.totalLiquidVolume),\(g.totalMoles),\(ratio),\(vmax),\(vi),\(nozzleDistance(vi)),\(vbody),\(rms),\(ke),\(m > 0 ? mom.y / m : 0)")
        }
        let g = try p.gas(id)
        if let dir = Self.outDir {
            let base = URL(fileURLWithPath: dir)
            try (rows.joined(separator: "\n") + "\n").write(to: base.appendingPathComponent("\(name).deflate.csv"), atomically: true, encoding: .utf8)
            try (refused.joined(separator: "\n") + "\n").write(to: base.appendingPathComponent("\(name).refused.txt"), atomically: true, encoding: .utf8)
        }
        print("[purewater2] \(name): refused \(refused.count) (recovered \(recovered), dropped \(dropped)) first \(refused.first ?? "-"); before deflate water \(g0.totalLiquidVolume) gas \(g0.totalMoles) mass \(mass0) kg; after water \(g.totalLiquidVolume) gas \(g.totalMoles); area 90% at f\(t90) 10% at f\(t10), empty (1%) at f\(emptyFrame); peak speed \(peak) at f\(peakFrame) \(peakWhere); peak body speed (> 6 from nozzle) \(peakBody) at f\(peakBodyFrame); max kinetic \(maxKE) J at f\(maxKEFrame)")
    }
}
