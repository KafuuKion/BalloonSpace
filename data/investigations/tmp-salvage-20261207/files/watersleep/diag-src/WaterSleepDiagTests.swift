import Testing
import Foundation
@testable import BalloonCore

/// Diagnostic (thread P, extended by thread R; never committed): does a body holding only water settle? App World (ProductionWorld) water
/// route: three water puffs, full deflate, two puffs (water, or air as the control), then 600 frames. Mixed: three
/// water puffs into the fresh gas body, then 600 frames. Per frame: kinetic energy (wet vertices = nonzero water
/// gradient, dry = the rest), hydrostatic energy, level, centre of mass and its velocity, orientation, area, sleep.
@Suite(.serialized) final class WaterSleepDiagTests {
    static let outDir = ProcessInfo.processInfo.environment["WETSETTLE_OUT"]
    static func knob(_ k: String) -> Int? { ProcessInfo.processInfo.environment[k].flatMap { Int($0) } }
    init() { if let m = Self.knob("WETSETTLE_SSF") { PhysicsWorld.substepStaticFriction = m }
        if let m = Self.knob("WETSETTLE_SSFP") { PhysicsWorld.substepStaticFrictionPatch = m != 0 }
        if let m = Self.knob("WS_CRUSH") { PhysicsWorld.crushRetreatNeedsWindowHold = m }
        if let m = Self.knob("WS_LSS") { PhysicsWorld.liquidSurfaceSleepsSettled = m != 0 }
        if let m = Self.knob("WS_LIQ") { PhysicsWorld.liquidSurfacesEnabled = m != 0 } }
    deinit { PhysicsWorld.substepStaticFriction = 0; PhysicsWorld.substepStaticFrictionPatch = false
        PhysicsWorld.crushRetreatNeedsWindowHold = 0; PhysicsWorld.liquidSurfaceSleepsSettled = false
        PhysicsWorld.liquidSurfacesEnabled = false }
    static func selected(_ f: String, _ v: String) -> Bool {
        let env = ProcessInfo.processInfo.environment
        if let fs = env["WETSETTLE_FAMILIES"], !fs.split(separator: ",").contains(Substring(f)) { return false }
        if let vs = env["WETSETTLE_VARIANTS"], !vs.split(separator: ",").contains(Substring(v)) { return false }
        return true
    }

    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"], ["pure", "air", "mixed", "dry", "dryre", "drydef"])
    func settleTrace(family: String, variant: String) throws {
        guard let dir = Self.outDir, Self.selected(family, variant) else { return }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        var refused = 0
        var snap: WorldSnapshot? = nil
        func step(_ commands: [WorldCommand] = []) {
            do { snap = try p.step(commands) }
            catch {
                refused += 1
                _ = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: p.obstacles(), commands: commands,
                                                substepsPerFrame: p.substeps)
            }
        }
        func puff(_ water: Bool) throws {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            step([.setNextGas(species: water ? .liquidWater : .air), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<59 { step() }
        }
        if variant == "mixed" || variant == "dry" {
            for _ in 0..<3 { try puff(variant == "mixed") }
        } else if variant == "drydef" {
            // fresh dry body, three air puffs, then WS_DEFL single deflates (no full deflate)
            for _ in 0..<3 { try puff(false) }
            for _ in 0..<(Self.knob("WS_DEFL") ?? 6) {
                step([.inflate(id: id, mode: .deflateOnce, cursor: nil)])
                for _ in 0..<59 { step() }
            }
        } else {
            for _ in 0..<3 { try puff(variant != "dryre") }
            step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<239 { step() }
            // WS_REPUFF puffs after the full deflate (default 2); the last one's first frame starts the trace
            for _ in 0..<((Self.knob("WS_REPUFF") ?? 2) - 1) { try puff(variant == "pure") }
            if variant == "pure" { try p.world.validateSharedWaterInput(balloonID: id) }
            step([.setNextGas(species: variant == "pure" ? .liquidWater : .air), .inflate(id: id, mode: .once, cursor: nil)])
        }
        let env = p.world.currentEnvironment
        let g = env.gravity.length
        var rows = ["frame,water,moles,ke,ke_wet,ke_dry,ke_com,hydroE,peLatex,level,depth,comx,comy,comvx,comvy,angle,area,rms,vmax,asleep,refused,omega,disprms,vmaxi,sleepwhy,moved,drift,molesch,layer,surfoff,surfvel,deficit"]
        var lastSurf: [Int: Double] = [:]
        var why = "-", movedS = 0.0, driftS = 0.0, molesCh = false
        PhysicsWorld.diagnosticSleepHook = { bid, moved, _, drift, mch, inel, _ in if bid == id { why = inel ?? "eligible"; movedS = moved; driftS = drift; molesCh = mch } }
        defer { PhysicsWorld.diagnosticSleepHook = nil }
        var lastPose: [Vector2] = []
        var kes: [Double] = []
        var firstAsleep: Int? = nil
        let frames = Self.knob("WS_FRAMES") ?? 600
        for k in 0..<frames {
            if k > 0 { step() }
            var layer = "-", surfOff = 0.0, surfVel = 0.0
            if let bs = snap?.balloons.first(where: { $0.id == id }) {
                layer = "\(bs.layer)"
                for l in bs.liquidSurfaces ?? [] {
                    let tilt = atan2(Double(l.normal.x), Double(l.normal.y)).magnitude
                    let off = abs(sin(tilt)) * 0.5 * Double(l.waveLength) + abs(Double(l.waveAmplitude))
                    surfOff = max(surfOff, off)
                    if let o = lastSurf[l.region] { surfVel = max(surfVel, abs(off - o) * 60) }
                    lastSurf[l.region] = off
                }
            }
            let b = try p.body(id)
            let gas = try p.gas(id)
            let n = b.positions.count
            var wetMask = [Bool](repeating: false, count: n)
            var hydroE = Double.nan, level = Double.nan, depth = Double.nan
            if let wet = (try? b.legacyRegionReferences())?.compactMap(\.selectedWetCavity).first, wet.stock.volume.value > 0,
               let e = try? wet.evaluate(points: b.positions, env: env) {
                hydroE = e.reference.hydrostaticEnergy; level = e.reference.level; depth = e.depth
                for i in 0..<n where e.waterGradient[i].x != 0 || e.waterGradient[i].y != 0 { wetMask[i] = true }
            }
            var ke = 0.0, keW = 0.0, keD = 0.0, m = 0.0, c = Vector2.zero, mv = Vector2.zero, peL = 0.0
            var vmax = 0.0, s2 = 0.0
            for i in 0..<n {
                let v = b.velocities[i], mi = b.masses[i]
                let e = 0.5 * mi * (v.x * v.x + v.y * v.y)
                ke += e; if wetMask[i] { keW += e } else { keD += e }
                m += mi; c = c + b.positions[i] * mi; mv = mv + v * mi
                peL += b.latexMassPerVertex[i] * g * b.positions[i].y
                vmax = max(vmax, v.length); s2 += v.x * v.x + v.y * v.y
            }
            c = c * (1 / m); let cv = mv * (1 / m)
            let keCom = 0.5 * m * (cv.x * cv.x + cv.y * cv.y)
            var sxx = 0.0, syy = 0.0, sxy = 0.0
            for i in 0..<n { let d = b.positions[i] - c; sxx += b.masses[i] * d.x * d.x; syy += b.masses[i] * d.y * d.y; sxy += b.masses[i] * d.x * d.y }
            let angle = 0.5 * atan2(2 * sxy, sxx - syy)
            let l = b.loopRanges[0]
            let area = abs(PolygonMath.signedArea(of: b.positions, indices: Array(l.start..<(l.start + l.count))))
            let asleep = p.world.sleepingBalloonIDs.contains(id)
            var lz = 0.0, inertia = 0.0, vmi = 0, vmv = 0.0
            for i in 0..<n { let r = b.positions[i] - c, v = b.velocities[i] - cv; lz += b.masses[i] * (r.x * v.y - r.y * v.x); inertia += b.masses[i] * r.lengthSquared
                if b.velocities[i].length > vmv { vmv = b.velocities[i].length; vmi = i } }
            var d2 = 0.0
            if lastPose.count == n { for i in 0..<n { d2 += ((b.positions[i] - lastPose[i]) * 60).lengthSquared } }
            lastPose = b.positions
            kes.append(ke)
            if asleep && firstAsleep == nil { firstAsleep = k }
            rows.append("\(k),\(gas.totalLiquidVolume),\(gas.totalMoles),\(ke),\(keW),\(keD),\(keCom),\(hydroE),\(peL),\(level),\(depth),\(c.x),\(c.y),\(cv.x),\(cv.y),\(angle),\(area),\((s2 / Double(n)).squareRoot()),\(vmax),\(asleep ? 1 : 0),\(refused),\(lz / inertia),\((d2 / Double(n)).squareRoot()),\(vmi),\(why),\(movedS),\(driftS),\(molesCh ? 1 : 0),\(layer),\(surfOff),\(surfVel),\(b.standardAreaDeficit())")
            why = "asleep"
        }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try (rows.joined(separator: "\n") + "\n").write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(family)-\(variant).csv"), atomically: true, encoding: .utf8)
        func mean(_ r: Range<Int>) -> Double { kes[r].reduce(0, +) / Double(r.count) }
        print("[wetsettle] \(family)-\(variant): asleep at \(firstAsleep.map(String.init) ?? "never") KE mean f0-60 \(mean(0..<60)) last60 \(mean((frames - 60)..<frames)) refused \(refused)")
    }

    final class StageAudit {
        var names: [String] = []
        var sums: [String: (ke: Double, lin: Double, rot: Double, def: Double, circ: Double, px: Double, l: Double, n: Int)] = [:]
        var last: (ke: Double, lin: Double, rot: Double, def: Double, circ: Double, px: Double, l: Double)? = nil
        var outer: [Int] = []
        var rows: [String] = []
        var substep = 0
        var x0: [Vector2] = [], lastXp: [Vector2] = []
        var trueSums: [String: (keTrue: Double, hist: Double, histDot: Double)] = [:]
        var env: GasEnvironment? = nil
        var contact = Set<Int>()
        var lastC = 0.0, lastN = 0.0
        var cSums: [String: (c: Double, n: Double)] = [:]
        var fC = 0.0, fN = 0.0, fCy = 0.0, nContact = 0.0, kickC = 0.0
        var lastX0: [Vector2] = []
        var vSum = (cStored: 0.0, cActual: 0.0, fStored: 0.0, fActual: 0.0, cM: 0.0, fM: 0.0, n: 0)
        var stageSlide: [String: Double] = [:]
        var lastCX = 0.0
        func measure(_ b: SoftBalloon, _ useStored: Bool) -> (ke: Double, lin: Double, rot: Double, def: Double, circ: Double, px: Double, l: Double) {
            let x = b.positions, xp = b.previousPositions, m = b.masses, dt = 1.0 / 240
            let u: [Vector2] = useStored ? b.velocities : x.indices.map { (x[$0] - xp[$0]) * (1 / dt) }
            var ms = 0.0, c = Vector2.zero, p = Vector2.zero, ke = 0.0
            for i in x.indices { ms += m[i]; c = c + x[i] * m[i]; p = p + u[i] * m[i]; ke += 0.5 * m[i] * u[i].lengthSquared }
            c = c * (1 / ms); let vc = p * (1 / ms)
            var l = 0.0, inertia = 0.0
            for i in x.indices { let r = x[i] - c, v = u[i] - vc; l += m[i] * (r.x * v.y - r.y * v.x); inertia += m[i] * r.lengthSquared }
            let lin = 0.5 * ms * vc.lengthSquared, rot = inertia > 0 ? 0.5 * l * l / inertia : 0
            var circ = 0.0, mo = 0.0
            let n = outer.count
            for k in 0..<n {
                let i = outer[k], a = outer[(k + n - 1) % n], bb = outer[(k + 1) % n]
                let t = (x[bb] - x[a]).normalized(or: .zero)
                circ += m[i] * (u[i] - vc).dot(t); mo += m[i]
            }
            return (ke, lin, rot, ke - lin - rot, mo > 0 ? circ / mo : 0, p.x, l)
        }
        func hook(_ name: String, _ b: SoftBalloon) {
            if outer.isEmpty { let r = b.loopRanges[0]; outer = Array(r.start..<(r.start + r.count)) }
            let stored = name == "0外力"
            if stored { substep += 1 }
            let v = measure(b, stored)
            if name == "0.5预测" { x0 = b.previousPositions }
            if stored {
                let xs = b.positions, ms = b.masses
                if lastX0.count == xs.count {
                    let cs = Set(xs.indices.filter { xs[$0].y < 1e-3 })
                    for i in xs.indices {
                        let actual = (xs[i].x - lastX0[i].x) * 240
                        if cs.contains(i) { vSum.cStored += ms[i] * b.velocities[i].x; vSum.cActual += ms[i] * actual; vSum.cM += ms[i] }
                        else { vSum.fStored += ms[i] * b.velocities[i].x; vSum.fActual += ms[i] * actual; vSum.fM += ms[i] }
                    }
                    vSum.n += 1
                }
                lastX0 = xs
                contact = Set(b.positions.indices.filter { b.positions[$0].y < 1e-3 })
                nContact += Double(contact.count)
                if let env, let wet = (try? b.legacyRegionReferences())?.compactMap(\.selectedWetCavity).first, wet.stock.volume.value > 0,
                   let e = try? wet.evaluate(points: b.positions, env: env) {
                    for i in b.positions.indices { if contact.contains(i) { fC -= e.waterGradient[i].x; fCy -= e.waterGradient[i].y } else { fN -= e.waterGradient[i].x } }
                }
            }
            do {
                let xs = b.positions, xps = b.previousPositions, ms = b.masses
                var pc = 0.0, pn = 0.0
                for i in xs.indices { let ux = stored ? b.velocities[i].x : (xs[i].x - xps[i].x) * 240; if contact.contains(i) { pc += ms[i] * ux } else { pn += ms[i] * ux } }
                if substep > 0 && !(stored && substep == 1) { var cs = cSums[name] ?? (0, 0); cs.c += pc - lastC; cs.n += pn - lastN; cSums[name] = cs }
                lastC = pc; lastN = pn
            }
            let x = b.positions, xp = b.previousPositions, m = b.masses, dt = 1.0 / 240
            var keTrue = 0.0, h2 = 0.0, hd = 0.0, ms = 0.0
            if x0.count == x.count && !stored { for i in x.indices { keTrue += 0.5 * m[i] * ((x[i] - x0[i]) * (1 / dt)).lengthSquared } }
            if lastXp.count == x.count && !stored {
                for i in x.indices { let d = xp[i] - lastXp[i]; h2 += m[i] * d.lengthSquared; ms += m[i]
                    hd += m[i] * d.dot((x[i] - xp[i]) * (1 / dt)) / dt }
            }
            lastXp = xp
            var t = trueSums[name] ?? (0, 0, 0)
            t.keTrue += keTrue; t.hist += ms > 0 ? (h2 / ms).squareRoot() : 0; t.histDot += hd; trueSums[name] = t
            if !names.contains(name) { names.append(name) }
            if let last {
                var s = sums[name] ?? (0, 0, 0, 0, 0, 0, 0, 0)
                s.ke += v.ke - last.ke; s.lin += v.lin - last.lin; s.rot += v.rot - last.rot; s.def += v.def - last.def
                s.circ += v.circ - last.circ; s.px += v.px - last.px; s.l += v.l - last.l; s.n += 1
                sums[name] = s
            }
            if !contact.isEmpty {
                var cx = 0.0; for i in contact { cx += b.positions[i].x }; cx /= Double(contact.count)
                if substep > 0 && !(stored && substep == 1) { stageSlide[name, default: 0] += cx - lastCX }
                lastCX = cx
            }
            rows.append("\(substep),\(name),\(v.ke),\(v.lin),\(v.rot),\(v.def),\(v.circ),\(v.px),\(v.l),\(keTrue),\(ms > 0 ? (h2 / ms).squareRoot() : 0)")
            last = v
        }
    }

    /// Per-stage energy audit over `frames` frames once the trace has settled (frame 300 after the second puff).
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"], ["pure", "air", "mixed", "dry", "dryre", "drydef"])
    func stageAudit(family: String, variant: String) throws {
        guard let dir = Self.outDir, Self.selected(family, variant) else { return }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        func puff(_ water: Bool) throws {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            try p.step([.setNextGas(species: water ? .liquidWater : .air), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<59 { try p.step() }
        }
        for _ in 0..<3 { try puff(variant != "dry" && variant != "dryre" && variant != "drydef") }
        if variant == "drydef" {
            for _ in 0..<(Self.knob("WS_DEFL") ?? 6) {
                try p.step([.inflate(id: id, mode: .deflateOnce, cursor: nil)])
                for _ in 0..<59 { try p.step() }
            }
        } else if variant != "mixed" && variant != "dry" {
            try p.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<239 { try p.step() }
            for _ in 0..<(Self.knob("WS_REPUFF") ?? 2) { try puff(variant == "pure") }
        }
        for _ in 0..<(Self.knob("WS_AUDIT_AT") ?? 300) { try p.step() }
        let audit = StageAudit()
        audit.env = p.world.currentEnvironment
        SoftBalloon.diagnosticAnyStageHook = { name, b in audit.hook(name, b) }
        defer { SoftBalloon.diagnosticAnyStageHook = nil }
        for _ in 0..<4 { try p.step() }
        SoftBalloon.diagnosticAnyStageHook = nil
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try (["substep,stage,ke,lin,rot,def,circ,px,l,ketrue,hist"] + audit.rows).joined(separator: "\n").write(
            to: URL(fileURLWithPath: dir).appendingPathComponent("stages-\(family)-\(variant).csv"), atomically: true, encoding: .utf8)
        var out = "[stageaudit] \(family)-\(variant) sum over \(audit.substep) substeps (mJ; circ mm/s; L mJ s):"
        for n in audit.names { if let s = audit.sums[n] {
            let t = audit.trueSums[n] ?? (0, 0, 0)
            let cs = audit.cSums[n] ?? (0, 0)
            out += String(format: "\n    contact dPx %+9.5f free dPx %+9.5f", cs.c * 1e3, cs.n * 1e3)
            out += String(format: "\n  %-14@ n%2d dKE %+9.4f lin %+9.4f rot %+9.4f def %+9.4f circ %+8.2f dPx %+9.5f dL %+9.5f | KEtrue %8.4f hist %8.3f um histWork %+9.4f", n as NSString, s.n,
                          s.ke * 1e3, s.lin * 1e3, s.rot * 1e3, s.def * 1e3, s.circ * 1e3, s.px * 1e3, s.l * 1e3,
                          t.keTrue * 1e3 / Double(max(s.n, 1)), t.hist * 1e6 / Double(max(s.n, 1)), t.histDot * 1e3)
        } }
        let vs = audit.vSum
        out += String(format: "\n  contact vx stored %+.3f mm/s actual %+.3f mm/s; free vx stored %+.3f actual %+.3f mm/s (%d substeps)",
                      vs.cStored / max(vs.cM, 1e-12) * 1e3, vs.cActual / max(vs.cM, 1e-12) * 1e3,
                      vs.fStored / max(vs.fM, 1e-12) * 1e3, vs.fActual / max(vs.fM, 1e-12) * 1e3, vs.n)
        for n in audit.names { if let d = audit.stageSlide[n] { out += String(format: "\n    slide %@ %+.3f um/substep", n as NSString, d * 1e6 / Double(max(audit.substep, 1))) } }
        out += String(format: "\n  hydro on contact vertices Fx %+.5f N Fy %+.4f N, on free vertices Fx %+.5f N (per substep mean); contact vertices %.1f", audit.fC / Double(audit.substep), audit.fCy / Double(audit.substep), audit.fN / Double(audit.substep), audit.nContact / Double(audit.substep))
        print(out)
    }
}
