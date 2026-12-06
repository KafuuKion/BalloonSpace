import Testing
import Foundation
@testable import BalloonCore

/// Diagnostic (not committed): a full deflate of a body holding only water on the App's World, against the same body
/// history with air (fill with water, full deflate, two puffs of water or air, 120 frames, full deflate). Per deflate
/// frame: refusals (App recovery), water and gas left, outer area, peak vertex speed and where it is, RMS speed,
/// kinetic energy. BSOL frames of the whole route when WATERFIX_OUTLINES=<dir> (visible-spike scan).
@Suite(.serialized) final class WaterfixPureWaterDiagTests {
    static let outDir = ProcessInfo.processInfo.environment["WATERFIX_OUTLINES"]

    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"], [true, false])
    func pureWaterDeflateTrace(family: String, water: Bool) throws {
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let name = "\(family)-\(water ? "water" : "air")"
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
