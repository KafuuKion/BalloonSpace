// "wsweep" mode of sidepress-probe: a window crossing a balloon between two samples, on the App's World.
//
// One balloon alone on a 2.4 x 1.6 m display (ProductionWorld's board24), seed 1. Windows are fed through
// WindowFrameInterpolator at 60 Hz sampling, and a refused frame is handled as R141OwnedAppRuntime.advance
// does: recoverRefusedFrame (forced retreat and re-step), otherwise drop the frame (the interpolator has
// already advanced) and, after 3 s of consecutive drops, fail.
//
// Per case: the window stands still 10 frames beside the balloon (2 cm gap), moves, then stands still
// BS_WS_HOLD frames (120). Motions:
//   flick  moves D per frame until its trailing face is 5 cm past the balloon's settled far side
//   snap   one jump of D, then still (lands inside the balloon when D is shorter than the balloon)
//   cover  a window 10 cm wider than the balloon approaches at D per frame from clear of it and stops
//          centred on the balloon's settled position
//   edge   a large window (BS_WS_EDGEW wide, 1.2 m) moves D per frame from clear of the balloon toward the display
//          edge in `dir` and lands flush with it (the last step is shortened), then stands still: the user's
//          2026-12-06 case of a big window snapped against the screen edge over the balloon (BS_WS_X places the
//          balloon, default the display centre; D >= the whole path is one snap)
// Window heights: full (balloon height + 10 cm) or partial (from 5 cm below to 60 % of its height).
// Directions: 1 (left to right) or -1. Gravity 0 (balloon at mid-height) or 1 (resting on the floor).
// Env: BS_WS_FAMILIES, BS_WS_MOTION, BS_WS_TRAVEL, BS_WS_HEIGHT, BS_WS_DIR, BS_WS_GRAVITY, BS_WS_HOLD,
// BS_WS_RETREAT=off (both retreat switches off), BS_WS_WIDTH (thin window width, 0.06), BS_WS_EDGEW, BS_WS_X,
// BS_OUTLINES=<dir> (drawn outlines per case, .bsol for scripts/dev/visible-spike).
// BS_WS_STAGE=<label>:<k0>-<k1>: for that case and raw frames k0...k1, one "wsstage" line per solver stage of every
// substep (first attempt "try", recovery re-steps "rec"): the area centroid (mm), its move since the previous stage,
// the largest vertex move since the previous stage and the area / settled area (which pass moves the outline).
// Prints one CSV row per case (header first).
import Foundation
import BalloonCore
import simd

func runWindowSweep(policies: [BalloonShape: OrdinaryBirthMaterialPolicy], catalog: [BalloonMeshAsset],
                    base: PhysicsSettings, substeps: Int) {
    let env = ProcessInfo.processInfo.environment
    func list(_ key: String, _ fallback: String) -> [String] { (env[key] ?? fallback).split(separator: ",").map(String.init) }
    let families = list("BS_WS_FAMILIES", "round,heart,donut,bunny,notes,rabbit-cookie,treble").compactMap { BalloonShape(rawValue: $0) }
    let motions = list("BS_WS_MOTION", "flick,snap,cover")
    let travels = list("BS_WS_TRAVEL", "0.05,0.1,0.2,0.4,0.9").compactMap(Double.init)
    let heights = list("BS_WS_HEIGHT", "full,partial")
    let dirs = list("BS_WS_DIR", "1,-1").compactMap(Double.init)
    let gravities = list("BS_WS_GRAVITY", "0,1")
    let hold = Int(env["BS_WS_HOLD"] ?? "120") ?? 120
    let thin = Double(env["BS_WS_WIDTH"] ?? "0.06") ?? 0.06
    let edgeWidth = Double(env["BS_WS_EDGEW"] ?? "1.2") ?? 1.2
    let birthX = Double(env["BS_WS_X"] ?? "1.2") ?? 1.2
    let retreatOff = env["BS_WS_RETREAT"] == "off"
    let outlineDir = env["BS_OUTLINES"]
    let trace = env["BS_WS_TRACE"] == "1"   // one line per frame per case
    if trace { PhysicsWorld.diagnosticRetreatCountsEnabled = true }
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    let dt = 1.0 / 60, corner = 10 / 455.4, dropLimit = Int((3 / dt).rounded())
    typealias P = SIMD2<Double>

    func loops(_ pts: [Vector2], _ sizes: [Int]) -> [[P]] {
        var k = 0
        return sizes.map { n in defer { k += n }; return (0..<n).map { P(pts[k + $0].x, pts[k + $0].y) } }
    }
    func signedArea(_ l: [P]) -> Double {
        var a = 0.0
        for i in l.indices { let p = l[i], q = l[(i + 1) % l.count]; a += p.x * q.y - q.x * p.y }
        return 0.5 * a
    }
    /// Crossing pairs among all outline edges (all loops), adjacent edges excluded.
    func selfCrossings(_ ls: [[P]]) -> Int {
        var edges: [(P, P)] = []
        var next: [Int] = []
        for l in ls {
            let start = edges.count
            for i in l.indices { edges.append((l[i], l[(i + 1) % l.count])); next.append(i + 1 < l.count ? start + i + 1 : start) }
        }
        func orient(_ a: P, _ b: P, _ c: P) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        var n = 0
        for i in edges.indices {
            let (a, b) = edges[i]
            let minX = min(a.x, b.x), maxX = max(a.x, b.x), minY = min(a.y, b.y), maxY = max(a.y, b.y)
            for j in (i + 1)..<edges.count where next[i] != j && next[j] != i {
                let (c, d) = edges[j]
                if max(c.x, d.x) < minX || min(c.x, d.x) > maxX || max(c.y, d.y) < minY || min(c.y, d.y) > maxY { continue }
                let o1 = orient(a, b, c), o2 = orient(a, b, d), o3 = orient(c, d, a), o4 = orient(c, d, b)
                if o1 * o2 < 0 && o3 * o4 < 0 { n += 1 }
            }
        }
        return n
    }

    print("family,motion,dir,height,g,D,throws,recovered,forced,drops,maxConsecDrops,failed,firstErr,layerEnd,"
        + "pushMax_mm,popMax_mm,dxEnd_mm,behindEnd,insideEnd,insideMaxHold,clearFrame,returnFrame,selfXMax,selfXEnd,areaMin,areaEnd,movingFrames,carryRetries")
    for shape in families {
        guard let asset = catalog.first(where: { $0.shape == shape.rawValue }) else { print("no asset \(shape.rawValue)"); continue }
        let outlineMesh = outlineDir == nil || asset.usesNC7OrdinaryExactBoundary ? nil : BalloonRenderMesh.build(asset: asset, level: 2)
        for g in gravities { for motion in motions { for dir in dirs { for height in heights { for D in travels {
            let label = "\(shape.rawValue)-\(motion)-\(dir > 0 ? "r" : "l")-\(height)-g\(g)-d\(D)"
            var s = base
            if g == "0" { s.gravity = 0 }
            if retreatOff { s.retreatBehindEnabled = false; s.retreatFrontEnabled = false }
            let w = PhysicsWorld.makeSharedWetReferenceFuture(settings: s, rng: RandomSource(seed: 1),
                birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
                selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
            w.transactionalFrames = true
            w.numericalContactMetersPerPixel = 1 / (1512.0 / display.frame.width * 2)
            var t = 0.0
            func snapshot(_ ws: [WindowObstacle]) -> ObstacleSnapshot { ObstacleSnapshot(timestamp: t, displays: [display], windows: ws) }
            var f: OwnedWorldFrame
            var id: BalloonID = -1
            do {
                f = try w.stepOwned(realElapsed: 0, obstacles: snapshot([]), commands: catalog.map { .registerMesh($0) }, substepsPerFrame: substeps)
                w.setMaterialTailRowCandidateEnabled(true)
                let birth = WorldCommand.positionedBirth(shape: shape, color: .ice, decor: .none, placement: .init(
                    position: Vector2(x: birthX, y: g == "0" ? 0.8 : 0.45), layer: .normal,
                    neckSoftnessDefault: s.neckSoftnessDefault(for: shape.rawValue), sizeScale: s.sizeScale(for: shape.rawValue)))
                t += dt
                f = try w.stepOwned(realElapsed: dt, obstacles: snapshot([]), commands: [birth], substepsPerFrame: substeps)
                var guardCount = 0
                while f.metadata.balloons.isEmpty && guardCount < 30 {
                    t += dt; f = try w.stepOwned(realElapsed: dt, obstacles: snapshot([]), commands: [], substepsPerFrame: substeps); guardCount += 1
                }
                guard let b = f.metadata.balloons.first else { print("\(label): not born"); continue }
                id = b.id
                for _ in 0..<(g == "0" ? 20 : 150) {
                    t += dt; f = try w.stepOwned(realElapsed: dt, obstacles: snapshot([]), commands: [], substepsPerFrame: substeps)
                }
            } catch { print("\(label): setup failed \(error)"); continue }
            guard let i0 = f.metadata.balloons.firstIndex(where: { $0.id == id }) else { continue }
            let settled = loops(f.physicalBoundary(i0), f.metadata.balloons[i0].loopSizes)
            let all0 = settled.flatMap { $0 }
            let box = BoardRect(x: all0.map(\.x).min()!, y: all0.map(\.y).min()!,
                                width: all0.map(\.x).max()! - all0.map(\.x).min()!, height: all0.map(\.y).max()! - all0.map(\.y).min()!)
            let area0 = settled.map(signedArea).reduce(0, +)
            let c0 = f.metadata.balloons[i0].areaCentroid
            // Window path (minX of each sampled frame).
            let ww = motion == "cover" ? box.width + 0.1 : motion == "edge" ? edgeWidth : thin
            let wy = box.minY - 0.05
            let wh = height == "full" ? box.height + 0.1 : 0.05 + 0.6 * box.height
            var xs: [Double] = []
            if motion == "edge" {
                // From clear of the balloon on the side away from the edge to flush with the display edge.
                let x0 = dir > 0 ? box.minX - 0.02 - ww : box.maxX + 0.02
                let x1 = dir > 0 ? display.frame.maxX - ww : display.frame.minX
                xs = [x0]
                while abs(x1 - xs.last!) > 1e-9 && xs.count <= 400 {
                    let x = xs.last! + dir * D
                    xs.append(dir > 0 ? min(x, x1) : max(x, x1))
                }
            } else if motion == "cover" {
                let xc = box.center.x - ww / 2
                let need = dir > 0 ? (xc + ww - box.minX + 0.02) : (box.maxX + 0.02 - xc)
                let n = max(1, Int((need / D).rounded(.up)))
                let x0 = xc - dir * Double(n) * D
                xs = (0...n).map { x0 + dir * D * Double($0) }
            } else {
                let x0 = dir > 0 ? box.minX - 0.02 - ww : box.maxX + 0.02
                xs = [x0]
                if motion == "snap" { xs.append(x0 + dir * D) } else {
                    while true {
                        let x = xs.last! + dir * D
                        xs.append(x)
                        if dir > 0 ? x >= box.maxX + 0.05 : x + ww <= box.minX - 0.05 { break }
                        if xs.count > 400 { break }
                    }
                }
            }
            func rect(_ x: Double) -> BoardRect { BoardRect(x: x, y: wy, width: ww, height: wh) }
            // Raw samples: 10 still at the start (the first one new), the moves, `hold` still at the end.
            var raws: [(frame: BoardRect, previous: BoardRect?, phase: String)] = []
            for k in 0..<10 { raws.append((rect(xs[0]), k == 0 ? nil : rect(xs[0]), "before")) }
            for k in 1..<xs.count { raws.append((rect(xs[k]), rect(xs[k - 1]), "moving")) }
            for _ in 0..<hold { raws.append((rect(xs.last!), rect(xs.last!), "hold")) }

            var interp = WindowFrameInterpolator()
            var throwsN = 0, recovered = 0, drops = 0, consecutive = 0, maxConsecutive = 0, failed = false
            var forced: [String] = [], firstErr = ""
            var pushMax = 0.0, popMax = 0.0, insideMaxHold = 0, clearFrame = -1, returnFrame = -1
            var selfXMax = 0, selfXEnd = 0, areaMin = 1.0, areaEnd = 1.0, behindEnd = 0, insideEnd = 0
            var lastC = c0, holdIndex = 0, wasRetreated = false
            var lastWindows: [WindowObstacle] = []
            let outlineHandle: FileHandle? = outlineDir.flatMap { dir in
                let url = URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent("\(label).bsol")
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: url.path, contents: nil)
                return try? FileHandle(forWritingTo: url)
            }
            defer { try? outlineHandle?.close() }
            func dumpOutline(_ b: BalloonSnapshot, _ windows: [WindowObstacle], _ n: Int, _ phase: String) {
                guard let h = outlineHandle else { return }
                var d = Data()
                func i32(_ v: Int) { var x = Int32(v).littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
                func f64(_ v: Double) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
                func f32(_ v: Float) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
                if (try? h.offset()) == 0 {
                    d.append(contentsOf: Array("BSOL1\0\0\0".utf8)); i32(outlineMesh == nil ? 1 : 0)
                    i32(asset.nozzle.vertices.count); asset.nozzle.vertices.forEach(i32)
                }
                d.append(contentsOf: Array("FRM1".utf8)); i32(n); f64(t)
                let ph = Array(phase.utf8); i32(ph.count); d.append(contentsOf: ph); f32(Float(b.fillRatio))
                // Windows are listed only while they share the balloon's layer (the scan's contact context).
                let shown = b.layer == .normal ? windows : []
                i32(shown.count); for w in shown { f64(w.frame.x); f64(w.frame.y); f64(w.frame.width); f64(w.frame.height); f64(w.cornerRadius) }
                i32(b.contactNormals.count); for c in b.contactNormals { i32(c.vertex); i32(c.windowID ?? -1) }
                i32(b.loopSizes.count); b.loopSizes.forEach(i32); for p in b.vertices { f32(p.x); f32(p.y) }
                if let mesh = outlineMesh, b.selectedHoleRenderPayload == nil, b.vertices.count == asset.vertexCount {
                    var rv = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: windows, indices: [], buildInPlaneNormals: false).vertices
                    mesh.smoothBoundary(&rv, passes: 2, weight: 0.35, skipping: Set(asset.nozzle.vertices))
                    let first = rv.count
                    mesh.appendInserted(to: &rv)
                    var after: [Int: [Int]] = [:]
                    for (k, ip) in mesh.inserted.enumerated() { after[ip.p1, default: []].append(first + k) }
                    i32(mesh.loops.count)
                    var pts: [SIMD2<Float>] = []
                    for loop in mesh.loops {
                        let start = pts.count
                        for k in 0..<loop.count { let v = loop.start + k; pts.append(rv[v].position); for q in after[v] ?? [] { pts.append(rv[q].position) } }
                        i32(pts.count - start)
                    }
                    for p in pts { f32(p.x); f32(p.y) }
                } else { i32(0) }
                h.write(d)
            }
            // BS_WS_STAGE (see the header): per-stage outline moves inside the chosen frames.
            var stageK = -1, stageTag = "try", stageSub = -1
            var stagePrev: [Vector2] = [], stagePrevC = Vector2.zero
            let stageSpec = env["BS_WS_STAGE"]?.split(separator: ":").map(String.init)
            let stageRange: ClosedRange<Int>? = stageSpec.flatMap { s in
                guard s.count == 2, s[0] == label else { return nil }
                let r = s[1].split(separator: "-").compactMap { Int($0) }
                return (r.first ?? 0)...(r.last ?? Int.max)
            }
            if let range = stageRange {
                SoftBalloon.diagnosticAnyStageHook = { name, body in
                    guard range.contains(stageK) else { return }
                    let x = body.positions, nx = body.nextVertex
                    var a2 = 0.0, ac = Vector2.zero
                    for i in x.indices where nx[i] >= 0 && nx[i] < x.count {
                        let c = x[i].cross(x[nx[i]]); a2 += c; ac += (x[i] + x[nx[i]]) * c
                    }
                    let cen = abs(a2) > 1e-18 ? ac * (1 / (3 * a2)) : Vector2.zero
                    if name == "0外力" { stageSub += 1; stagePrev = x; stagePrevC = cen }
                    guard stagePrev.count == x.count else { stagePrev = x; stagePrevC = cen; return }
                    var best = 0.0, bi = -1
                    for i in x.indices { let d = x[i].distance(to: stagePrev[i]); if d > best { best = d; bi = i } }
                    let dc = cen - stagePrevC
                    print(String(format: "wsstage %@ f%d %@ s%d %@ c (%.2f, %.2f) dc (%+.2f, %+.2f) max %.2f @v%d area %.3f",
                                 label, stageK, stageTag, stageSub, name, cen.x * 1000, cen.y * 1000, dc.x * 1000, dc.y * 1000,
                                 best * 1000, bi, 0.5 * a2 / area0))
                    stagePrev = x; stagePrevC = cen
                }
            }
            defer { if stageRange != nil { SoftBalloon.diagnosticAnyStageHook = nil } }
            var n = 0
            for (k, raw) in raws.enumerated() {
                t += dt; n += 1
                stageK = k; stageTag = "try"; stageSub = -1
                let velocity = raw.previous.map { (raw.frame.center - $0.center) * (1 / dt) } ?? .zero
                let rawWindow = WindowObstacle(id: 20, frame: raw.frame, previousFrame: raw.previous, velocity: velocity,
                                               layer: .normal, cornerRadius: corner)
                let obs = interp.step(raw: snapshot([rawWindow]), dt: dt)
                lastWindows = obs.windows
                var accepted = false, recoveredNow = false
                do {
                    f = try w.stepOwned(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: substeps)
                    accepted = true
                } catch {
                    throwsN += 1
                    if firstErr.isEmpty { firstErr = "f\(k):" + String(String(describing: error).prefix(70)).replacingOccurrences(of: ",", with: ";").replacingOccurrences(of: "\n", with: " ") }
                    stageTag = "rec"; stageSub = -1
                    let r = w.recoverRefusedFrame(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: substeps)
                    if let fr = r.frame {
                        f = fr; recovered += 1; accepted = true; recoveredNow = true
                        forced.append(r.event.forced.map { "\($0.layer.rawValue):\($0.how)" }.joined(separator: "+"))
                    } else if r.event.rolledBack && consecutive < dropLimit {
                        drops += 1; consecutive += 1; maxConsecutive = max(maxConsecutive, consecutive)
                    } else {
                        failed = true
                        if !r.event.outcome.isEmpty { firstErr += " [" + r.event.outcome + "]" }
                    }
                }
                if failed { break }
                if accepted { consecutive = 0 }
                guard let bi = f.metadata.balloons.firstIndex(where: { $0.id == id }) else { break }
                let b = f.metadata.balloons[bi]
                if accepted { dumpOutline(b, obs.windows, n, raw.phase) }
                let ls = loops(f.physicalBoundary(bi), b.loopSizes)
                let all = ls.flatMap { $0 }
                let c = b.areaCentroid
                let move = Double(simd_distance(c, lastC)) * 1000
                lastC = c
                if raw.phase == "moving" { pushMax = max(pushMax, move) }
                let ratio = ls.map(signedArea).reduce(0, +) / area0
                if raw.phase != "before" { areaMin = min(areaMin, ratio) }
                let sx = raw.phase == "before" ? 0 : selfCrossings(ls)
                selfXMax = max(selfXMax, sx)
                let win = raw.frame
                let inY = all.filter { $0.y >= win.minY && $0.y <= win.maxY }
                let inside = b.layer == .normal ? all.filter { $0.x > win.minX && $0.x < win.maxX && $0.y > win.minY && $0.y < win.maxY }.count : 0
                if b.layer != .normal { wasRetreated = true }
                if trace {
                    let sweepFrames = w.windowSweepCarryRetries
                    // Retreat reason and entry tick (snapshot diagnostics), and the pre-substep conditions counted this frame.
                    let rd = f.metadata.retreatDiagnostics.first { $0.id == id }
                    let counts = PhysicsWorld.diagnosticRetreatCounts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";")
                    PhysicsWorld.diagnosticRetreatCounts = [:]
                    print(String(format: "trace %@ f%d %@ %@ layer %@ centroid (%.4f, %.4f) move %.1f mm inside %d selfX %d area %.3f win x %.3f..%.3f retries %d box x %.3f..%.3f y %.3f..%.3f reason %@ tick %d sq %.2f [%@]",
                                 label, k, raw.phase, recoveredNow ? "recovered" : accepted ? "ok" : "refused", b.layer.rawValue, Double(c.x), Double(c.y), move,
                                 inside, sx, ratio, raw.frame.minX, raw.frame.maxX, sweepFrames,
                                 all.map(\.x).min() ?? 0, all.map(\.x).max() ?? 0, all.map(\.y).min() ?? 0, all.map(\.y).max() ?? 0,
                                 rd?.reason ?? "-", rd?.enteredTick ?? -1, rd?.worstSqueeze ?? -1, counts))
                }
                if raw.phase == "hold" {
                    holdIndex += 1
                    popMax = max(popMax, move)
                    insideMaxHold = max(insideMaxHold, inside)
                    if clearFrame < 0 && inside == 0 { clearFrame = holdIndex }
                    if wasRetreated && returnFrame < 0 && b.layer == .normal { returnFrame = holdIndex }
                }
                if k == raws.count - 1 {
                    selfXEnd = sx; areaEnd = ratio; insideEnd = inside
                    behindEnd = motion == "cover" || motion == "edge" ? 0 : inY.filter { dir > 0 ? $0.x < win.minX : $0.x > win.maxX }.count
                }
            }
            _ = lastWindows
            guard let be = f.metadata.balloons.first(where: { $0.id == id }) else { print("\(label): balloon gone"); continue }
            let dxEnd = Double(be.areaCentroid.x - c0.x) * dir * 1000
            func ff(_ x: Double) -> String { String(format: "%.1f", x) }
            func f3(_ x: Double) -> String { String(format: "%.3f", x) }
            print([shape.rawValue, motion, dir > 0 ? "r" : "l", height, g, String(D), "\(throwsN)", "\(recovered)",
                   forced.joined(separator: "/"), "\(drops)", "\(maxConsecutive)", failed ? "1" : "0", firstErr,
                   be.layer.rawValue, ff(pushMax), ff(popMax), ff(dxEnd), "\(behindEnd)", "\(insideEnd)", "\(insideMaxHold)",
                   "\(clearFrame)", "\(returnFrame)", "\(selfXMax)", "\(selfXEnd)", f3(areaMin), f3(areaEnd), "\(xs.count - 1)", "\(w.windowSweepCarryRetries)"].joined(separator: ","))
            fflush(stdout)
        } } } } }
    }
}
