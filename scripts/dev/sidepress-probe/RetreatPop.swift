// "rpop" mode of sidepress-probe: what a balloon does when it comes back from a retreat, on the App's World.
//
// One balloon alone on a 2.4 x 1.6 m display, seed 1, windows fed through WindowFrameInterpolator at 60 Hz and
// a refused frame handled as R141OwnedAppRuntime.advance does (as the "wsweep" mode). Each case moves windows
// onto the balloon, holds them, then moves them away, so every retreat it causes is released:
//   cover     a window 10 cm wider and taller than the balloon approaches at D per frame and stops centred on it,
//             holds, then slides on in the same direction at BS_RP_LEAVE per frame until clear
//   flick     a thin full-height window crosses at D per frame
//   snap      a thin full-height window jumps D (lands inside the balloon), holds, then backs out at BS_RP_LEAVE
//   push      a 0.3 m full-height window pushes the balloon at D per frame towards the far display wall until the
//             gap is BS_RP_FRAC of the balloon's width, holds, then backs out at D per frame
//   squeeze2  two 0.3 m full-height windows close from both sides at D per frame to a gap of FRAC x width, hold,
//             then open at D per frame
//   lid       a wide window lowers from above at D per frame until its lower edge is FRAC x height above the
//             floor (the balloon's floor with gravity, the display floor without), holds, then rises
// push, squeeze2 and lid leave at D per frame, or at BS_RP_LEAVE when it is set.
//   coverstop, pushstop, squeeze2stop, lidstop: as cover, push, squeeze2, lid, but after the hold the windows jump in one
//             sample to where they still overlap BS_RP_STOP (a list) of the settled balloon's extent, and stay there
//             (push and lid press to BS_RP_FRAC first). The release row's "cut" is how far the body must still travel
//             out of the window region it is inside, by the shortest exit with display room, as a share of the settled
//             balloon's extent along that exit (largest over regions).
// Env: BS_RP_FAMILIES, BS_RP_MOTION, BS_RP_D_<motion> (travel lists), BS_RP_FRAC, BS_RP_DIR, BS_RP_GRAVITY,
// BS_RP_HOLD (frames, 150), BS_RP_AFTER (frames after the windows are clear, 120), BS_RP_LEAVE (0.02),
// BS_RP_SQUEEZEOFF=1 (window squeeze slider 100: the crush and cover paths remain), BS_RP_TRACE=1,
// BS_OUTLINES=<dir> (drawn outlines for scripts/dev/visible-spike; frame index = sample index), BS_RP_NOPROJ=1 (those
// outlines without the display projection of contact vertices out of windows), BS_RP_STAGES (see below).
// Prints "C," case rows and "R," release rows (one per return to the normal layer; its response is the release frame and
// the BS_RP_WINDOW frames after it, 30, ended before a window jump of more than 5 cm, "hitAt"). "wcut" is the World's own retreatReturnCut at the end of the release frame (the
// state the return gate judged).
import Foundation
import BalloonCore
import simd

func runRetreatPop(policies: [BalloonShape: OrdinaryBirthMaterialPolicy], catalog: [BalloonMeshAsset],
                   base: PhysicsSettings, substeps: Int) {
    let env = ProcessInfo.processInfo.environment
    func list(_ key: String, _ fallback: String) -> [String] { (env[key] ?? fallback).split(separator: ",").map(String.init) }
    let families = list("BS_RP_FAMILIES", "round,heart,donut,bunny,notes,rabbit-cookie,treble").compactMap { BalloonShape(rawValue: $0) }
    let motions = list("BS_RP_MOTION", "cover,flick,snap,push,squeeze2,lid")
    let fracs = list("BS_RP_FRAC", "0.5,0.25").compactMap(Double.init)
    let dirs = list("BS_RP_DIR", "1,-1").compactMap(Double.init)
    let gravities = list("BS_RP_GRAVITY", "0,1")
    let hold = Int(env["BS_RP_HOLD"] ?? "150") ?? 150
    let after = Int(env["BS_RP_AFTER"] ?? "120") ?? 120
    let leave = Double(env["BS_RP_LEAVE"] ?? "0.02") ?? 0.02
    let leaveSet = env["BS_RP_LEAVE"] != nil   // push, squeeze2 and lid leave at D unless BS_RP_LEAVE is set
    let stops = list("BS_RP_STOP", "0.6,0.4,0.25").compactMap(Double.init)
    let squeezeOff = env["BS_RP_SQUEEZEOFF"] == "1"
    let outlineDir = env["BS_OUTLINES"]
    let trace = env["BS_RP_TRACE"] == "1"
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    let dt = 1.0 / 60, corner = 10 / 455.4, dropLimit = Int((3 / dt).rounded())
    let window = Int(env["BS_RP_WINDOW"] ?? "30") ?? 30   // frames after a release that count as its response
    typealias P = SIMD2<Double>
    func travels(_ motion: String) -> [Double] {
        let fallback = ["cover": "0.05,0.4", "flick": "0.2,0.9", "snap": "0.1,0.2"][motion] ?? "0.005,0.02"
        return list("BS_RP_D_" + motion, fallback).compactMap(Double.init)
    }
    func loops(_ pts: [Vector2], _ sizes: [Int]) -> [[P]] {
        var k = 0
        return sizes.map { n in defer { k += n }; return (0..<n).map { P(pts[k + $0].x, pts[k + $0].y) } }
    }
    func signedArea(_ l: [P]) -> Double {
        var a = 0.0
        for i in l.indices { let p = l[i], q = l[(i + 1) % l.count]; a += p.x * q.y - q.x * p.y }
        return 0.5 * a
    }
    func selfCrossings(_ ls: [[P]]) -> Int {
        var edges: [(P, P)] = [], next: [Int] = []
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
    func f1(_ x: Double) -> String { String(format: "%.1f", x) }
    func f3(_ x: Double) -> String { String(format: "%.3f", x) }

    print("C,family,motion,dir,g,D,frac,squeezeOff,throws,recovered,drops,failed,firstErr,retreats,releases,layerEnd,"
        + "jerkMaxOut_mm,areaMinOut,frames")
    print("R,family,motion,dir,g,D,frac,squeezeOff,frame,phase,reason,coverage,allOverlap,blockerOverlap,retreated_s,"
        + "inside,depth_mm,cut,wcut,area,jerkPre_mm,jerkMax_mm,jerkAt,moveMax_mm,areaMin,areaMinAt,selfXMax,insideAt20,depthAt20_mm,reentered,hitAt")
    for shape in families {
        guard let asset = catalog.first(where: { $0.shape == shape.rawValue }) else { print("no asset \(shape.rawValue)"); continue }
        let outlineMesh = outlineDir == nil || asset.usesNC7OrdinaryExactBoundary ? nil : BalloonRenderMesh.build(asset: asset, level: 2)
        for g in gravities { for motion in motions {
            let stopMotion = motion.hasSuffix("stop")
            let baseMotion = stopMotion ? String(motion.dropLast(4)) : motion
            let symmetric = baseMotion == "squeeze2" || baseMotion == "lid"
            let usesFrac = baseMotion == "push" || baseMotion == "squeeze2" || baseMotion == "lid"
            for dir in (symmetric ? [1.0] : dirs) { for D in travels(baseMotion) { for frac in (stopMotion ? stops : usesFrac ? fracs : [0]) {
            let press = stopMotion ? (fracs.last ?? 0.25) : frac
            let label = "\(shape.rawValue)-\(motion)-\(dir > 0 ? "r" : "l")-g\(g)-d\(D)-f\(frac)\(squeezeOff ? "-so" : "")"
            let key = [shape.rawValue, motion, dir > 0 ? "r" : "l", g, String(D), String(frac), squeezeOff ? "1" : "0"].joined(separator: ",")
            var s = base
            if g == "0" { s.gravity = 0 }
            if squeezeOff { s.maxSqueezeSlider = 100 }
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
                    position: Vector2(x: 1.2, y: g == "0" ? 0.8 : 0.45), layer: .normal,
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
            let W = box.width, H = box.height
            // Window samples: each sample lists the window rectangles (ids 20, 21, ...) and a phase.
            var samples: [(rects: [BoardRect], phase: String)] = []
            func steps(_ a: Double, _ b: Double, _ v: Double) -> [Double] {
                let n = max(1, Int((abs(b - a) / v).rounded(.up)))
                return (1...n).map { a + (b - a) * Double($0) / Double(n) }
            }
            let fullY = box.minY - 0.05, fullH = H + 0.1
            switch baseMotion {
            case "cover":
                let ww = W + 0.1
                let xc = box.center.x - ww / 2
                let need = dir > 0 ? (xc + ww - box.minX + 0.02) : (box.maxX + 0.02 - xc)
                let n = max(1, Int((need / D).rounded(.up)))
                let x0 = xc - dir * Double(n) * D
                func r(_ x: Double) -> BoardRect { BoardRect(x: x, y: fullY, width: ww, height: fullH) }
                for _ in 0..<10 { samples.append(([r(x0)], "before")) }
                for k in 1...n { samples.append(([r(x0 + dir * D * Double(k))], "moving")) }
                for _ in 0..<hold { samples.append(([r(xc)], "hold")) }
                if stopMotion {
                    let xs = dir > 0 ? box.maxX - frac * W : box.minX + frac * W - ww
                    samples.append(([r(xs)], "leave"))
                    for _ in 0..<after { samples.append(([r(xs)], "after")) }
                } else {
                    let xEnd = dir > 0 ? box.maxX + 0.6 : box.minX - 0.6 - ww
                    for x in steps(xc, xEnd, leave) { samples.append(([r(x)], "leave")) }
                    for _ in 0..<after { samples.append(([r(xEnd)], "after")) }
                }
            case "flick", "snap":
                let ww = 0.06
                func r(_ x: Double) -> BoardRect { BoardRect(x: x, y: fullY, width: ww, height: fullH) }
                let x0 = dir > 0 ? box.minX - 0.02 - ww : box.maxX + 0.02
                for _ in 0..<10 { samples.append(([r(x0)], "before")) }
                if motion == "snap" {
                    let x1 = x0 + dir * D
                    samples.append(([r(x1)], "moving"))
                    for _ in 0..<hold { samples.append(([r(x1)], "hold")) }
                    for x in steps(x1, x0 - dir * 0.3, leave) { samples.append(([r(x)], "leave")) }
                    for _ in 0..<after { samples.append(([r(x0 - dir * 0.3)], "after")) }
                } else {
                    var x = x0
                    while dir > 0 ? x < box.maxX + 0.05 : x + ww > box.minX - 0.05 {
                        x += dir * D; samples.append(([r(x)], "moving"))
                        if samples.count > 400 { break }
                    }
                    for _ in 0..<(hold + after) { samples.append(([r(x)], "after")) }
                }
            case "push":
                let ww = 0.3
                func r(_ x: Double) -> BoardRect { BoardRect(x: x, y: fullY, width: ww, height: fullH) }
                let x0 = dir > 0 ? box.minX - 0.02 - ww : box.maxX + 0.02
                let x1 = dir > 0 ? display.frame.maxX - press * W - ww : display.frame.minX + press * W
                for _ in 0..<10 { samples.append(([r(x0)], "before")) }
                for x in steps(x0, x1, D) { samples.append(([r(x)], "moving")) }
                for _ in 0..<hold { samples.append(([r(x1)], "hold")) }
                if stopMotion {
                    // The balloon against the far wall at its settled width; the window still overlaps frac of it.
                    let xs = dir > 0 ? display.frame.maxX - W + frac * W - ww : display.frame.minX + W - frac * W
                    samples.append(([r(xs)], "leave"))
                    for _ in 0..<after { samples.append(([r(xs)], "after")) }
                } else {
                    for x in steps(x1, x0, leaveSet ? leave : D) { samples.append(([r(x)], "leave")) }
                    for _ in 0..<after { samples.append(([r(x0)], "after")) }
                }
            case "squeeze2":
                let ww = 0.3
                func r(_ gap: Double) -> [BoardRect] {
                    [BoardRect(x: box.center.x - gap / 2 - ww, y: fullY, width: ww, height: fullH),
                     BoardRect(x: box.center.x + gap / 2, y: fullY, width: ww, height: fullH)]
                }
                let g0 = W + 0.04, g1 = press * W
                for _ in 0..<10 { samples.append((r(g0), "before")) }
                for gap in steps(g0, g1, 2 * D) { samples.append((r(gap), "moving")) }
                for _ in 0..<hold { samples.append((r(g1), "hold")) }
                if stopMotion {
                    let gs = (1 - frac) * W
                    samples.append((r(gs), "leave"))
                    for _ in 0..<after { samples.append((r(gs), "after")) }
                } else {
                    for gap in steps(g1, g0, 2 * (leaveSet ? leave : D)) { samples.append((r(gap), "leave")) }
                    for _ in 0..<after { samples.append((r(g0), "after")) }
                }
            case "lid":
                let ww = W + 0.4, wh = 0.5
                func r(_ y: Double) -> BoardRect { BoardRect(x: box.center.x - ww / 2, y: y, width: ww, height: wh) }
                let y0 = box.maxY + 0.02
                let floorY = g == "0" ? display.frame.minY : box.minY
                let y1 = floorY + press * H
                for _ in 0..<10 { samples.append(([r(y0)], "before")) }
                for y in steps(y0, y1, D) { samples.append(([r(y)], "moving")) }
                for _ in 0..<hold { samples.append(([r(y1)], "hold")) }
                if stopMotion {
                    let ys = floorY + (1 - frac) * H
                    samples.append(([r(ys)], "leave"))
                    for _ in 0..<after { samples.append(([r(ys)], "after")) }
                } else {
                    for y in steps(y1, y0, leaveSet ? leave : D) { samples.append(([r(y)], "leave")) }
                    for _ in 0..<after { samples.append(([r(y0)], "after")) }
                }
            default: print("unknown motion \(motion)"); continue
            }

            // BS_RP_STAGES=<f0>-<f1>[:<case label>][:v1/v2...]: per solver stage in those frames, the vertex mean, the largest
            // vertex move since the previous stage (mm) and the vertices inside the current windows; with a case label only
            // that case (e.g. treble-cover-r-g0-d0.4-f0.0); with vertices, each one's move (dx, dy mm) in that stage.
            var stageFrame = -1
            var stageRects: [BoardRect] = []
            var stagePrev: [Vector2] = []
            let stageParts = env["BS_RP_STAGES"]?.split(separator: ":").map(String.init) ?? []
            let stageCase = stageParts.dropFirst().first { $0.contains("-") && !$0.contains("/") && Int($0) == nil }
            let stageWatch = stageParts.dropFirst().last.map { $0.split(separator: "/").compactMap { Int($0) } } ?? []
            if let spec = stageParts.first, stageCase == nil || stageCase == label {
                let fr = spec.split(separator: "-").compactMap { Int($0) }
                let s0 = fr.first ?? 0, s1 = fr.last ?? Int.max
                SoftBalloon.diagnosticAnyStageHook = { name, body in
                    guard stageFrame >= s0, stageFrame <= s1 else { return }
                    let x = body.positions
                    var mean = Vector2.zero
                    for p in x { mean = mean + p }
                    mean = mean * (1 / Double(max(x.count, 1)))
                    var best = 0.0
                    if stagePrev.count == x.count { for i in x.indices { best = max(best, x[i].distance(to: stagePrev[i])) } }
                    let watched = stagePrev.count == x.count ? stageWatch.filter { x.indices.contains($0) }.map {
                        String(format: " v%d %+.2f,%+.2f", $0, (x[$0].x - stagePrev[$0].x) * 1000, (x[$0].y - stagePrev[$0].y) * 1000) }.joined() : ""
                    stagePrev = x
                    let inside = x.filter { p in stageRects.contains { p.x > $0.minX && p.x < $0.maxX && p.y > $0.minY && p.y < $0.maxY } }.count
                    print(String(format: "stage f%d %@ mean (%.4f, %.4f) maxmove %.1f mm inside %d", stageFrame, name, mean.x, mean.y, best * 1000, inside) + watched)
                }
            }
            defer { SoftBalloon.diagnosticAnyStageHook = nil }
            var interp = WindowFrameInterpolator()
            var throwsN = 0, recovered = 0, drops = 0, consecutive = 0, failed = false, firstErr = ""
            var retreats = 0, releases = 0
            var cs: [P?] = []        // centroid per sample index (nil = no accepted frame)
            var areas: [Double] = [], insides: [Int] = [], depths: [Double] = [], cuts: [Double] = [], selfX: [Int] = [], layers: [String] = []
            var pending: [(k: Int, row: [String])] = []   // releases waiting for their response window
            var prevLayer = "normal", prevDiag: RetreatDiagnostic?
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
                let shown = b.layer == .normal ? windows : []
                i32(shown.count); for w in shown { f64(w.frame.x); f64(w.frame.y); f64(w.frame.width); f64(w.frame.height); f64(w.cornerRadius) }
                i32(b.contactNormals.count); for c in b.contactNormals { i32(c.vertex); i32(c.windowID ?? -1) }
                i32(b.loopSizes.count); b.loopSizes.forEach(i32); for p in b.vertices { f32(p.x); f32(p.y) }
                if let mesh = outlineMesh, b.selectedHoleRenderPayload == nil, b.vertices.count == asset.vertexCount {
                    // BS_RP_NOPROJ=1: without the display projection of contact vertices out of windows (diagnosis only).
                    var rv = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: env["BS_RP_NOPROJ"] == "1" ? [] : windows,
                                                      indices: [], buildInPlaneNormals: false).vertices
                    mesh.smoothBoundary(&rv, passes: 2, weight: 0.35, skipping: Set(asset.nozzle.vertices))
                    let first = rv.count
                    mesh.appendInserted(to: &rv)
                    var afterIns: [Int: [Int]] = [:]
                    for (k, ip) in mesh.inserted.enumerated() { afterIns[ip.p1, default: []].append(first + k) }
                    i32(mesh.loops.count)
                    var pts: [SIMD2<Float>] = []
                    for loop in mesh.loops {
                        let start = pts.count
                        for k in 0..<loop.count { let v = loop.start + k; pts.append(rv[v].position); for q in afterIns[v] ?? [] { pts.append(rv[q].position) } }
                        i32(pts.count - start)
                    }
                    for p in pts { f32(p.x); f32(p.y) }
                } else { i32(0) }
                h.write(d)
            }
            func jerk(_ k: Int) -> Double? {
                guard k >= 2, let a = cs[k], let b = cs[k - 1], let c = cs[k - 2] else { return nil }
                return simd_length(a - 2 * b + c) * 1000
            }
            // A window that jumps more than 5 cm in one sample hits the balloon anew (the stop motions' jump, a fast pass):
            // a release's response ends before that sample ("hitAt", frames after the release; -1 none).
            func jumped(_ j: Int) -> Bool {
                guard j > 0, samples[j].rects.count == samples[j - 1].rects.count else { return j > 0 }
                return zip(samples[j].rects, samples[j - 1].rects).contains { $0.center.distance(to: $1.center) > 0.05 }
            }
            func finish(_ p: (k: Int, row: [String]), upTo lastIn: Int) {
                let k = p.k
                let hit = ((k + 1)...max(k + 1, min(lastIn, k + window))).first { $0 <= lastIn && jumped($0) }
                let last = hit.map { $0 - 1 } ?? lastIn
                var jMax = 0.0, jAt = -1, mMax = 0.0, aMin = 9.0, aAt = -1, sxMax = 0, reentered = 0
                for j in k...min(last, k + window) {
                    if let v = jerk(j), v > jMax { jMax = v; jAt = j - k }
                    if j >= 1, let a = cs[j], let b = cs[j - 1] { mMax = max(mMax, simd_length(a - b) * 1000) }
                    if areas[j] < aMin { aMin = areas[j]; aAt = j - k }
                    sxMax = max(sxMax, selfX[j])
                    if j > k && layers[j] != "normal" { reentered = 1 }
                }
                var jPre = 0.0
                for j in max(2, k - 30)..<k { if let v = jerk(j) { jPre = max(jPre, v) } }
                let k20 = min(last, k + 20)
                print("R," + key + "," + (p.row + [f1(jPre), f1(jMax), "\(jAt)", f1(mMax), f3(aMin), "\(aAt)", "\(sxMax)",
                                                    "\(insides[k20])", f1(depths[k20]), "\(reentered)", "\(hit.map { $0 - k } ?? -1)"]).joined(separator: ","))
            }
            for (k, sample) in samples.enumerated() {
                t += dt
                let previous = k > 0 ? samples[k - 1].rects : nil
                let raws = sample.rects.enumerated().map { (j, rect) -> WindowObstacle in
                    let prev = previous.flatMap { j < $0.count ? $0[j] : nil }
                    let velocity = prev.map { (rect.center - $0.center) * (1 / dt) } ?? .zero
                    return WindowObstacle(id: 20 + j, frame: rect, previousFrame: prev, velocity: velocity, layer: .normal, cornerRadius: corner)
                }
                let obs = interp.step(raw: snapshot(raws), dt: dt)
                stageFrame = k; stageRects = sample.rects
                var accepted = false
                do {
                    f = try w.stepOwned(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: substeps)
                    accepted = true
                } catch {
                    throwsN += 1
                    if firstErr.isEmpty { firstErr = "f\(k):" + String(String(describing: error).prefix(60)).replacingOccurrences(of: ",", with: ";").replacingOccurrences(of: "\n", with: " ") }
                    let r = w.recoverRefusedFrame(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: substeps)
                    if let fr = r.frame { f = fr; recovered += 1; accepted = true }
                    else if r.event.rolledBack && consecutive < dropLimit { drops += 1; consecutive += 1 }
                    else { failed = true }
                }
                if failed { break }
                if accepted { consecutive = 0 }
                guard let bi = f.metadata.balloons.firstIndex(where: { $0.id == id }) else { break }
                let b = f.metadata.balloons[bi]
                let diag = f.metadata.retreatDiagnostics.first { $0.id == id }
                if accepted && sample.phase != "before" { dumpOutline(b, obs.windows, k, sample.phase) }
                let ls = loops(f.physicalBoundary(bi), b.loopSizes)
                let all = ls.flatMap { $0 }
                cs.append(accepted ? P(Double(b.areaCentroid.x), Double(b.areaCentroid.y)) : nil)
                areas.append(ls.map(signedArea).reduce(0, +) / area0)
                selfX.append(sample.phase == "before" ? 0 : selfCrossings(ls))
                var inside = 0, depth = 0.0
                for p in all {
                    var d = 0.0
                    for r in sample.rects where p.x > r.minX && p.x < r.maxX && p.y > r.minY && p.y < r.maxY {
                        d = max(d, min(p.x - r.minX, r.maxX - p.x, p.y - r.minY, r.maxY - p.y))
                    }
                    if d > 0 { inside += 1; depth = max(depth, d) }
                }
                insides.append(inside); depths.append(depth * 1000)
                // Exit travel: per connected region of the sample's windows, the shortest move of the inside vertices past one
                // region side that has display room, over the settled extent along it; the largest over regions.
                var cut = 0.0
                var regions: [[BoardRect]] = []
                for r in sample.rects {
                    let joined = regions.indices.filter { i in regions[i].contains { $0.intersects(r) } }
                    var merged = [r]
                    for i in joined.reversed() { merged += regions[i]; regions.remove(at: i) }
                    regions.append(merged)
                }
                for members in regions {
                    let R = BoardRect(x: members.map(\.minX).min()!, y: members.map(\.minY).min()!,
                                      width: members.map(\.maxX).max()! - members.map(\.minX).min()!,
                                      height: members.map(\.maxY).max()! - members.map(\.minY).min()!)
                    let pts = all.filter { p in members.contains { p.x > $0.minX && p.x < $0.maxX && p.y > $0.minY && p.y < $0.maxY } }
                    guard !pts.isEmpty else { continue }
                    let D0 = display.frame
                    let sides: [(Double, Double)] = [   // (travel, room)
                        (pts.map { $0.x - R.minX }.max()! / W, R.minX - D0.minX),
                        (pts.map { R.maxX - $0.x }.max()! / W, D0.maxX - R.maxX),
                        (pts.map { $0.y - R.minY }.max()! / H, R.minY - D0.minY),
                        (pts.map { R.maxY - $0.y }.max()! / H, D0.maxY - R.maxY)]
                    let open = sides.filter { $0.1 > 0 }.map(\.0)
                    cut = max(cut, open.min() ?? 9)
                }
                cuts.append(cut)
                let layer = b.layer.rawValue
                layers.append(layer)
                if layer != "normal" && prevLayer == "normal" { retreats += 1 }
                if layer == "normal" && prevLayer != "normal" {
                    releases += 1
                    let d = prevDiag
                    pending.append((k, [String(k), sample.phase, d?.reason ?? "?", f3(d?.coverage ?? -1), f3(d?.allWindowOverlap ?? -1),
                                        f3(d?.blockerOverlap ?? -1), f3(d?.retreatedSeconds ?? -1), "\(inside)", f1(depth * 1000), f3(cuts[k]), f3(w.diagnosticRetreatReturnCut(id) ?? -1),
                                        f3(areas[k])]))
                }
                if trace {
                    print(String(format: "trace %@ f%d %@ %@ layer %@ %@ cov %.3f all %.3f blk %.3f entry %.3f c (%.4f, %.4f) jerk %.1f inside %d depth %.1f cut %.2f area %.3f selfX %d",
                                 label, k, sample.phase, accepted ? "ok" : "refused", layer, diag?.reason ?? "-", diag?.coverage ?? -1,
                                 diag?.allWindowOverlap ?? -1, diag?.blockerOverlap ?? -1, diag?.normalLayerEntryRemaining ?? -1,
                                 Double(b.areaCentroid.x), Double(b.areaCentroid.y), jerk(k) ?? -1, inside, depth * 1000, cuts[k], areas[k], selfX[k]))
                }
                prevLayer = layer; prevDiag = diag
                pending.removeAll { p in
                    if k >= p.k + window { finish(p, upTo: k); return true }
                    return false
                }
            }
            let last = cs.count - 1
            for p in pending where last >= p.k { finish(p, upTo: last) }
            // Largest jerk and lowest area outside every release response window (the case's own motion).
            var jOut = 0.0, aOut = 9.0
            let inRelease: (Int) -> Bool = { j in
                guard layers.indices.contains(j) else { return false }
                let responseWindow = max(0, j - window)...j
                return responseWindow.contains { i in
                    guard i > 0, layers[i] == "normal", layers[i - 1] != "normal" else { return false }
                    let afterRelease = (i + 1)...max(i + 1, j)
                    return !afterRelease.contains { $0 <= j && jumped($0) }
                }
            }
            for j in 0...max(0, last) where j < areas.count && !inRelease(j) {
                if samples[j].phase == "before" { continue }
                if let v = jerk(j) { jOut = max(jOut, v) }
                aOut = min(aOut, areas[j])
            }
            print("C," + key + ",\(throwsN),\(recovered),\(drops),\(failed ? 1 : 0),\(firstErr),\(retreats),\(releases),\(layers.last ?? "?"),"
                + "\(f1(jOut)),\(f3(aOut)),\(samples.count)")
            fflush(stdout)
        } } } } }
    }
}
