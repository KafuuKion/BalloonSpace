import Testing
import Foundation
@testable import BalloonCore

/// Diagnostic (thread T, never committed): where a resting body's stored velocity comes from.
/// App World (ProductionWorld via WaterPuffReproTests.grabRouteWorld). Sleep is disabled during the run
/// (sleepMaxSpeed 0) so the body stays awake and every substep is audited.
/// Variants: fresh (tied body, settled), dry3 (three air puffs), pure (three water puffs, full deflate, two
/// water puffs), dryre (the same with air: slack dry body), mixed (three water puffs into the fresh body).
/// Per substep, per stage: mass-weighted RMS of the position change and of the history change; the stored
/// velocity at the substep start against the real displacement rate (substep and frame scale); the
/// membrane correction D and its change from the previous substep.
@Suite(.serialized) final class MembraneVelDiagTests {
    static let env = ProcessInfo.processInfo.environment
    static let outDir = env["MV_OUT"]
    static func knob(_ k: String) -> Double? { env[k].flatMap { Double($0) } }
    let savedTransport = PhysicsWorld.membraneTransport, savedSleep = PhysicsWorld.sleepMaxSpeed
    init() {
        if let t = Self.knob("MV_TRANSPORT") { PhysicsWorld.membraneTransport = t }
        if let m = Self.knob("MV_MODE") { PhysicsWorld.membraneTransportMode = Int(m) }
        if let m = Self.knob("MV_SSF") { PhysicsWorld.substepStaticFriction = Int(m) }
        if let m = Self.knob("MV_TONP") { SoftBalloon.transportOnlyNewPenetration = m != 0 }
        if let m = Self.knob("MV_VXT") { PhysicsWorld.velocityExcludesTransport = Int(m) }
        if let m = Self.knob("MV_CRUSH") { PhysicsWorld.crushRetreatNeedsWindowHold = Int(m) }
    }
    deinit {
        PhysicsWorld.membraneTransport = savedTransport; PhysicsWorld.sleepMaxSpeed = savedSleep
        PhysicsWorld.membraneTransportMode = 0; PhysicsWorld.substepStaticFriction = 0
        SoftBalloon.transportOnlyNewPenetration = true
        PhysicsWorld.velocityExcludesTransport = 0; PhysicsWorld.crushRetreatNeedsWindowHold = 0
    }
    static func selected(_ f: String, _ v: String) -> Bool {
        if let fs = env["MV_FAMILIES"], !fs.split(separator: ",").contains(Substring(f)) { return false }
        if let vs = env["MV_VARIANTS"], !vs.split(separator: ",").contains(Substring(v)) { return false }
        return true
    }

    final class Audit {
        let dt = 1.0 / 240
        var order: [String] = []
        var dx2: [String: Double] = [:], dh2: [String: Double] = [:]   // sum over substeps of mass-mean |d|^2
        var dxSum: [String: [Vector2]] = [:]                             // per-vertex sum of stage displacement (mean field)
        var lastX: [Vector2] = [], lastP: [Vector2] = []
        var x0: [Vector2] = [], xPred: [Vector2] = [], d: [Vector2] = [], lastD: [Vector2] = []
        var vStoredSq = 0.0, vRealSq = 0.0, vRawSq = 0.0, ghostSq = 0.0, hMemSq = 0.0, hOtherSq = 0.0, filtSq = 0.0
        var dSq = 0.0, dChangeSq = 0.0, nChange = 0, hMemErrSq = 0.0
        var dLaterDot = 0.0, laterSq = 0.0, survSq = 0.0
        var keStored = 0.0, keReal = 0.0
        var vRaw: [Vector2] = []
        var n = 0, started = false
        var mtot = 0.0
        var stageBeforeMembrane: [Vector2] = []
        var hMem: [Vector2] = []
        var hAttachSq = 0.0, hAttach: [Vector2] = []
        var solverSq = 0.0, ghostMax = 0.0, ghostMaxAt = -1
        var ghostSum: [Vector2] = []
        func msq(_ a: [Vector2], _ m: [Double]) -> Double {
            var s = 0.0, w = 0.0
            for i in a.indices { s += m[i] * a[i].lengthSquared; w += m[i] }
            return w > 0 ? s / w : 0
        }
        func diff(_ a: [Vector2], _ b: [Vector2]) -> [Vector2] { zip(a, b).map { $0 - $1 } }
        func hook(_ name: String, _ b: SoftBalloon) {
            let x = b.positions, p = b.previousPositions, m = b.masses
            if name == "0外力" {
                // stored velocity entering this substep vs the real rate of the substep that produced it
                if started && x0.count == x.count && vRaw.count == x.count {
                    let v = b.velocities
                    solverSq += msq(b.solverVelocities, m)
                    let real = diff(x, x0).map { $0 * (1 / dt) }
                    vStoredSq += msq(v, m); vRealSq += msq(real, m); vRawSq += msq(vRaw, m)
                    filtSq += msq(diff(v, vRaw), m)
                    var ks = 0.0, kr = 0.0
                    for i in x.indices { ks += 0.5 * m[i] * v[i].lengthSquared; kr += 0.5 * m[i] * real[i].lengthSquared }
                    keStored += ks; keReal += kr
                    n += 1
                }
                lastX = x; lastP = p
                return
            }
            guard lastX.count == x.count else { return }
            if name == "0.5预测" {
                x0 = p          // history was reset to the substep start
                xPred = x
                started = true
            }
            if !order.contains(name) { order.append(name) }
            let dx = diff(x, lastX)
            let dh = name == "0.5预测" ? diff(p, x0) : diff(p, lastP)
            dx2[name, default: 0] += msq(dx, m); dh2[name, default: 0] += msq(dh, m)
            if dxSum[name] == nil { dxSum[name] = Array(repeating: .zero, count: x.count) }
            for i in x.indices { dxSum[name]![i] += dx[i] }
            if name == "6.5附着" { hAttach = dh; hAttachSq += msq(dh, m) }
            if name.hasPrefix("1预测") {
                d = dx; hMem = dh
                hMemSq += msq(dh, m)
                if lastD.count == d.count { dChangeSq += msq(diff(d, lastD), m); nChange += 1 }
                dSq += msq(d, m)
                lastD = d
            }
            if name == "7.5夹持后" {
                let real = diff(x, x0)
                let later = diff(diff(x, xPred), d)       // everything after the membrane pass
                var dot = 0.0
                for i in x.indices { dot += m[i] * d[i].dot(later[i]) }
                dLaterDot += dot / m.reduce(0, +); laterSq += msq(later, m)
                survSq += msq(zip(d, later).map { $0 + $1 }, m)
                vRaw = diff(x, p).map { $0 * (1 / dt) }
                let h = diff(p, x0)
                ghostSq += msq(h.map { $0 * (1 / dt) }, m)
                let other = hAttach.count == h.count ? diff(diff(h, hMem), hAttach) : diff(h, hMem)
                hOtherSq += msq(other.map { $0 * (1 / dt) }, m)
                if ghostSum.count != h.count { ghostSum = Array(repeating: .zero, count: h.count) }
                for i in h.indices { ghostSum[i] += h[i] * (1 / dt); if h[i].length / dt > ghostMax { ghostMax = h[i].length / dt; ghostMaxAt = i } }
                hAttach = []
                _ = real
            }
            lastX = x; lastP = p
        }
    }

    /// Sleep enabled: first asleep frame, centroid speed and stored/real velocity over the last 60 frames.
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"], ["fresh", "dry3", "pure", "dryre", "mixed"])
    func settleSleep(family: String, variant: String) throws {
        guard let dir = Self.outDir, Self.env["MV_SLEEP"] == "1", Self.selected(family, variant) else { return }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        var refused = 0
        func step(_ commands: [WorldCommand] = []) {
            do { _ = try p.step(commands) }
            catch { refused += 1; _ = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: p.obstacles(), commands: commands, substepsPerFrame: p.substeps) }
        }
        func puff(_ water: Bool) throws {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            step([.setNextGas(species: water ? .liquidWater : .air), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<59 { step() }
        }
        switch variant {
        case "dry3": for _ in 0..<3 { try puff(false) }
        case "mixed": for _ in 0..<3 { try puff(true) }
        case "pure", "dryre":
            for _ in 0..<3 { try puff(variant == "pure") }
            step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<239 { step() }
            for _ in 0..<2 { try puff(variant == "pure") }
        default: break
        }
        let frames = Int(Self.knob("MV_SLEEPFRAMES") ?? 600)
        var firstAsleep: Int? = nil
        var cx: [Double] = [], poses: [[Vector2]] = [], vels: [[Vector2]] = []
        for k in 0..<frames {
            step()
            let b = try p.body(id)
            if firstAsleep == nil && p.world.sleepingBalloonIDs.contains(id) { firstAsleep = k }
            cx.append(b.positions.reduce(0.0) { $0 + $1.x } / Double(b.vertexCount))
            if k >= frames - 61 { poses.append(b.positions); vels.append(b.velocities) }
        }
        let m = try p.body(id).masses
        var realSq = 0.0, storedSq = 0.0
        for k in 1..<poses.count {
            var r = 0.0, s = 0.0, w = 0.0
            for i in m.indices { r += m[i] * ((poses[k][i] - poses[k - 1][i]) * 60).lengthSquared; s += m[i] * vels[k][i].lengthSquared; w += m[i] }
            realSq += r / w; storedSq += s / w
        }
        let nn = Double(poses.count - 1)
        let slide = (cx[frames - 1] - cx[frames - 61]) * 1.0e3
        let out = String(format: "[mvsleep] %@-%@ asleep at %@ refused %d | last 60 frames: centroid x %+.3f mm, stored RMS %.3f mm/s, real RMS %.3f mm/s\n",
                         family, variant, firstAsleep.map(String.init) ?? "never", refused, slide, (storedSq / nn).squareRoot() * 1e3, (realSq / nn).squareRoot() * 1e3)
        print(out)
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try out.write(to: URL(fileURLWithPath: dir).appendingPathComponent("sleep-\(family)-\(variant).txt"), atomically: true, encoding: .utf8)
    }

    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"], ["fresh", "dry3", "pure", "dryre", "mixed"])
    func stageVelocityAudit(family: String, variant: String) throws {
        guard let dir = Self.outDir, Self.env["MV_SLEEP"] != "1", Self.selected(family, variant) else { return }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        var refused = 0
        func step(_ commands: [WorldCommand] = []) {
            do { _ = try p.step(commands) }
            catch {
                refused += 1
                _ = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: p.obstacles(), commands: commands, substepsPerFrame: p.substeps)
            }
        }
        func puff(_ water: Bool) throws {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            step([.setNextGas(species: water ? .liquidWater : .air), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<59 { step() }
        }
        switch variant {
        case "dry3": for _ in 0..<3 { try puff(false) }
        case "mixed": for _ in 0..<3 { try puff(true) }
        case "pure", "dryre":
            for _ in 0..<3 { try puff(variant == "pure") }
            step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<239 { step() }
            for _ in 0..<2 { try puff(variant == "pure") }
        default: break
        }
        // settle awake (sleep disabled from here so every substep is audited)
        PhysicsWorld.sleepMaxSpeed = 0
        // wake if asleep: a no-op command does not wake; sleeping bodies before this point stay asleep
        for _ in 0..<Int(Self.knob("MV_SETTLE") ?? 300) { step() }
        let asleepAtAudit = p.world.sleepingBalloonIDs.contains(id)
        let audit = Audit()
        SoftBalloon.diagnosticAnyStageHook = { name, b in if b === (try? p.body(id)) { audit.hook(name, b) } }
        defer { SoftBalloon.diagnosticAnyStageHook = nil }
        let frames = Int(Self.knob("MV_FRAMES") ?? 30)
        var poses: [[Vector2]] = []
        var frameVel: [[Vector2]] = []
        poses.append(try p.body(id).positions); frameVel.append(try p.body(id).velocities)
        for _ in 0..<frames { step(); poses.append(try p.body(id).positions); frameVel.append(try p.body(id).velocities) }
        SoftBalloon.diagnosticAnyStageHook = nil
        let m = try p.body(id).masses
        // frame-scale real rate and drift over the window
        var frameRealSq = 0.0, frameStoredSq = 0.0, keFrameReal = 0.0, keFrameStored = 0.0, vmaxStored = 0.0, vmaxReal = 0.0
        for k in 1..<poses.count {
            let r = zip(poses[k], poses[k - 1]).map { ($0 - $1) * 60 }
            frameRealSq += audit.msq(r, m); frameStoredSq += audit.msq(frameVel[k], m)
            for i in r.indices { keFrameReal += 0.5 * m[i] * r[i].lengthSquared; keFrameStored += 0.5 * m[i] * frameVel[k][i].lengthSquared
                vmaxStored = max(vmaxStored, frameVel[k][i].length); vmaxReal = max(vmaxReal, r[i].length) }
        }
        let nf = Double(frames)
        let drift = zip(poses.last!, poses.first!).map { ($0 - $1) * (60 / nf) }
        let n = Double(max(audit.n, 1))
        func mm(_ sq: Double, _ count: Double) -> Double { (sq / count).squareRoot() * 1e3 }
        let um = 1e6
        var out = String(format: "[mvaudit] %@-%@ asleepAtAudit %d refused %d substeps %d frames %d\n", family, variant, asleepAtAudit ? 1 : 0, refused, audit.n, frames)
        out += String(format: "  frame: stored RMS %.3f mm/s vmax %.3f | real RMS %.3f mm/s vmax %.3f | ratio %.1f | KE stored %.4f uJ real %.4f uJ | drift RMS %.4f mm/s\n",
                      mm(frameStoredSq, nf), vmaxStored * 1e3, mm(frameRealSq, nf), vmaxReal * 1e3, (frameStoredSq / max(frameRealSq, 1e-30)).squareRoot(),
                      keFrameStored / nf * 1e6, keFrameReal / nf * 1e6, audit.msq(drift, m).squareRoot() * 1e3)
        out += String(format: "  substep: stored RMS %.3f mm/s (solver %.3f), real RMS %.3f, raw (x-p)/dt %.3f, filters (stored-raw) %.3f, ghost -H/dt %.3f (membrane %.3f, attach stage %.3f, other %.3f; max %.1f mm/s at v%d) | KE stored %.4f uJ real %.4f uJ\n",
                      mm(audit.vStoredSq, n), mm(audit.solverSq, n), mm(audit.vRealSq, n), mm(audit.vRawSq, n), mm(audit.filtSq, n), mm(audit.ghostSq, n), mm(audit.hMemSq, n) / audit.dt, mm(audit.hAttachSq, n) / audit.dt, mm(audit.hOtherSq, n),
                      audit.ghostMax * 1e3, audit.ghostMaxAt, audit.keStored / n * 1e6, audit.keReal / n * 1e6)
        let gMean = audit.ghostSum.map { $0 * (1 / n) }
        var top: [(Int, Double)] = gMean.indices.map { ($0, gMean[$0].length) }; top.sort { $0.1 > $1.1 }
        out += "  largest mean ghost (mm/s): " + top.prefix(6).map { String(format: "v%d %.1f", $0.0, $0.1 * 1e3) }.joined(separator: ", ") + "\n"
        // where the largest ghosts sit: height above the floor, the outline's turn there, ghost along the outward normal
        do {
            let x = poses.last!, floorY = x.map(\.y).min()!, bb0 = try p.body(id)
            var desc: [String] = []
            for (i, _) in top.prefix(6) {
                let a = x[bb0.prevVertex[i]], c = x[bb0.nextVertex[i]], t = (c - a).normalized(or: .zero)
                let nOut = Vector2(x: t.y, y: -t.x)
                let turn = atan2((x[i] - a).cross(c - x[i]), (x[i] - a).dot(c - x[i])) * 180 / .pi
                let g = gMean[i]
                desc.append(String(format: "v%d y %.1f mm turn %+.0f deg ghost n %+.0f t %+.0f mm/s", i, (x[i].y - floorY) * 1e3, turn, g.dot(nOut) * 1e3, g.dot(t) * 1e3))
            }
            out += "  top ghost vertices: " + desc.joined(separator: "; ") + "\n"
        }
        // share of the ghost (mass-weighted mean square of the mean field) on the mouth vertices, and the floor patch
        let bb = try p.body(id)
        if let nz = bb.nozzle {
            let mouth = Set([nz.knotA, nz.knotB, nz.lipA, nz.lipB])
            var all = 0.0, mo = 0.0, w = 0.0, pw = 0.0, patchX = 0.0, realPatchX = 0.0
            let floorY = poses.last!.map(\.y).min()!
            for i in gMean.indices {
                all += m[i] * gMean[i].lengthSquared; w += m[i]
                if mouth.contains(i) { mo += m[i] * gMean[i].lengthSquared }
                if poses.last![i].y < floorY + 1e-3 { pw += m[i]; patchX += m[i] * gMean[i].x; realPatchX += m[i] * drift[i].x }
            }
            out += String(format: "  mouth knot v%d/v%d lip v%d/v%d: %.0f%% of the ghost mean square; floor patch (%.1f g): ghost x %+.3f mm/s, real x %+.3f mm/s\n",
                          nz.knotA, nz.knotB, nz.lipA, nz.lipB, all > 0 ? 100 * mo / all : 0, pw * 1e3, pw > 0 ? -patchX / pw * 1e3 : 0, pw > 0 ? realPatchX / pw * 1e3 : 0)
        }
        out += String(format: "  membrane D RMS %.3f um/substep, change D_k-D_k-1 RMS %.3f um, H_mem RMS %.3f um; later passes RMS %.3f um, D.later %+.3f um^2, D+later RMS %.3f um\n",
                      (audit.dSq / n).squareRoot() * um, (audit.dChangeSq / Double(max(audit.nChange, 1))).squareRoot() * um, (audit.hMemSq / n).squareRoot() * um,
                      (audit.laterSq / n).squareRoot() * um, audit.dLaterDot / n * um * um, (audit.survSq / n).squareRoot() * um)
        for s in audit.order {
            let mean = (audit.dxSum[s] ?? []).map { $0 * (1 / n) }
            out += String(format: "    %-16@ dx RMS %8.3f um (mean field %8.3f um)  dh RMS %8.3f um\n", s as NSString,
                          (audit.dx2[s, default: 0] / n).squareRoot() * um, audit.msq(mean, m).squareRoot() * um, (audit.dh2[s, default: 0] / n).squareRoot() * um)
        }
        print(out)
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try out.write(to: URL(fileURLWithPath: dir).appendingPathComponent("audit-\(family)-\(variant).txt"), atomically: true, encoding: .utf8)
    }
}
