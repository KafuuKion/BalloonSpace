// b3 只读副本：在 press_main.swift 基础上只加一行 `--c2fixoff`（关掉 ContactSolver.selfGoalGapBound，
// 回到 A1 改动前的行为），其余一字未改。对抗验证用，不入产品路径。
import Foundation

// 局部刚度测量工具（决策77、Q44）：在round标准形态侧面按压，量「力度 → 受力点内陷」曲线。
// 编译进合并文件后作为`main`运行（见开发指引11节）。参数：一组力度（牛顿），缺省为一组量级扫描。

var quasiStatic = false
var noFade = false
var noDamp = false
var handMass = -1.0
var verbose = false
var bigBoard = false
var damp = -1.0
var inflateState = "standard"
var withGrab = false
var bodyDamp = -1.0

func pressRunMakeWorld() -> (PhysicsWorld, BalloonID, DisplayRegion) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: bigBoard ? 20 : 2.4, height: bigBoard ? 20 : 1.6))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    if quasiStatic { s.surfaceForceRampSeconds = 1.5 }
    if noFade { s.surfaceForceMaxSpeed = 3 }
    if damp >= 0 { s.surfaceForceDamping = damp }
    if bodyDamp >= 0 { s.surfaceForceBodyDamping = bodyDamp }
    if noDamp { s.surfaceForceDamping = 0 }
    if handMass >= 0 { s.surfaceForceHandMass = handMass }
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    let body = world.body(of: id)!
    world.translate(id: id, by: Vector2(x: bigBoard ? 10 : 1.2, y: bigBoard ? 10 : 0.8) - body.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    // 充气状态：改变内压，用于「内压越高、同样力度形变越小」的核对
    if inflateState != "standard" {
        var commands: [WorldCommand] = [.tieNozzle(id: id)]
        switch inflateState {
        case "max": commands.append(.inflate(id: id, mode: .toMax, cursor: nil))
        case "half", "quarter":
            let puffs = inflateState == "half" ? 10 : 15
            for _ in 0..<puffs { commands.append(.inflate(id: id, mode: .deflateOnce, cursor: nil)) }
        default: break
        }
        for _ in 0..<420 {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            commands = []
        }
    }
    return (world, id, display)
}

/// 施加给定力度，返回（内陷m、质心漂移m、腔面积比、末帧最大顶点速度、最大边λ）。
/// 内陷取最后1 s的平均（按压是欠阻尼的，单帧读数会随振荡摆动）。
func pressMeasure(newtons: Double, frames: Int = 420, mode: SurfaceForceMode = .press)
    -> (depth: Double, drift: Double, areaRatio: Double, maxSpeed: Double, maxLambda: Double) {
    let (world, id, display) = pressRunMakeWorld()
    var s = world.settings
    // 按压标定量的是**法向按压**那条力法则（5 N对19.89 mm），与手势风格无关，因此这里钉死（决策152）。
    // 光标拉扯风格下「光标钉在原地、按N牛顿」不是良定义的动作：方向由受力面指向光标决定，
    // 光标落在球面上时方向朝外，量出来是外鼓（实测5 N为-7.86 mm）。
    s.surfaceGestureStyle = .normalPress
    s.surfaceForceNewtons = newtons
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.applySettings(s)])
    let dir = Vector2(x: 1, y: 0)
    let body = world.body(of: id)!
    let c0 = body.centroid
    var best = -Double.infinity
    for i in 0..<body.vertexCount { best = max(best, (body.positions[i] - c0).dot(dir)) }
    let point = c0 + dir * (best + 0.02)
    var probe = 0, probeD = Double.infinity
    for i in 0..<body.vertexCount {
        let d = body.positions[i].distance(to: point)
        if d < probeD { probeD = d; probe = i }
    }
    let r0 = body.positions[probe].distance(to: body.centroid)
    let cm0 = body.centroid
    var commands: [WorldCommand] = withGrab
        ? [.grabBegin(id: id, worldPoint: point), .surfaceForceBegin(id: id, worldPoint: point, mode: mode, boosted: false)]
        : [.surfaceForceBegin(id: id, worldPoint: point, mode: mode, boosted: false)]
    var depthSum = 0.0
    var samples = 0
    var worstLambda = 0.0
    for f in 0..<frames {
        SoftBalloon.debugImplicit = verbose && f == 150
        if SoftBalloon.debugImplicit { print("  -- 帧\(f) --") }
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        SoftBalloon.debugImplicit = false
        commands = []
        let bb = world.body(of: id)!
        worstLambda = max(worstLambda, bb.edgeLambdas().max() ?? 0)
        if f >= frames - 60 {
            depthSum += r0 - bb.positions[probe].distance(to: bb.centroid)
            samples += 1
        }
        if verbose && (f % 30 == 29) {
            print(String(format: "    t=%.2f s 内陷%.1f mm 质心位移%.1f mm 最大速度%.2f",
                         Double(f + 1) / 60.0, (r0 - bb.positions[probe].distance(to: bb.centroid)) * 1000,
                         bb.centroid.distance(to: cm0) * 1000, bb.maxSpeed()))
        }
    }
    let b = world.body(of: id)!
    let region = b.regions[0]
    let target = max(region.targetArea ?? region.standardArea, region.deflatedArea)
    _ = target
    // 角速度（绕质量中心）：判断「这股力是否让气球自转」
    var com = Vector2.zero, mTotal = 0.0
    for i in 0..<b.vertexCount { com += b.positions[i] * b.masses[i]; mTotal += b.masses[i] }
    com *= 1.0 / mTotal
    let vc = b.centerVelocity
    var angular = 0.0, inertia = 0.0
    for i in 0..<b.vertexCount {
        let r = b.positions[i] - com
        let rel = b.velocities[i] - vc
        angular += b.masses[i] * (r.x * rel.y - r.y * rel.x)
        inertia += b.masses[i] * r.lengthSquared
    }
    let omega = inertia > 1e-12 ? angular / inertia : 0
    return (depthSum / Double(max(samples, 1)), b.centroid.distance(to: cm0),
            region.area / region.standardArea, omega, worstLambda)
}

/// 无外力静置：看弯曲约束本身是否稳定。
func idleCheck(seconds: Double = 5.0) -> (maxSpeed: Double, areaRatio: Double, maxLambda: Double, drift: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    let c0 = world.body(of: id)!.centroid
    var worstSpeed = 0.0, worstLambda = 0.0
    for _ in 0..<Int(seconds * 60) {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        let b = world.body(of: id)!
        worstSpeed = max(worstSpeed, b.maxSpeed())
        worstLambda = max(worstLambda, b.edgeLambdas().max() ?? 0)
    }
    let b = world.body(of: id)!
    let region = b.regions[0]
    if CommandLine.arguments.contains("--edges") {
        let lam = b.edgeLambdas()
        var order = Array(0..<b.vertexCount)
        order.sort { lam[$0] > lam[$1] }
        var line = "  最大λ边："
        for i in order.prefix(6) {
            let ri = b.edgeOwner[i]
            line += String(format: " [边%d %@ λ=%.2f w=%.2f]", i, ri >= 0 ? b.regions[ri].name : "-", lam[i], Double(b.bendingThroatDistance[i]))
        }
        print(line)
    }
    return (worstSpeed, region.area / max(region.targetArea ?? region.standardArea, 1e-9), worstLambda, b.centroid.distance(to: c0))
}

/// 诊断：静置的标准气球上，逐顶点弯曲残差C = h - h_goal（用于定位与目标形状不一致的地方）。
func loadMeshAsset(_ shape: String) -> BalloonMeshAsset? {
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? BalloonMeshAsset.load(data)
}

func bendingDiagnostics(shapeName: String = "round", useAsset: Bool = false) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    PhysicsWorld.membraneBendingScale = 0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let shape = BalloonShape(rawValue: shapeName) ?? .round
    if useAsset, let asset = loadMeshAsset(shapeName) {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.registerMesh(asset)])
    }
    let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: shape, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let b = world.body(of: id)!
    var opts = SolverOptions()
    opts.membraneBendingScale = 1.0
    b.prepareBending(options: opts)
    print("i\tregion\tl1_mm\tl2_mm\th_mm\thGoal_mm\tC_mm\tF_N")
    var rows: [(Int, Double, String)] = []
    for i in 0..<b.vertexCount {
        let p = b.prevVertex[i], q = b.nextVertex[i]
        let l1 = b.positions[i].distance(to: b.positions[p])
        let l2 = b.positions[q].distance(to: b.positions[i])
        let chord = b.positions[q] - b.positions[p]
        let lc = chord.length
        if l1 < 1e-9 || l2 < 1e-9 || lc < 1e-9 { continue }
        let t = chord * (1.0 / lc)
        let nrm = Vector2(x: t.y, y: -t.x)
        let mid = (b.positions[p] + b.positions[q]) * 0.5
        let h = (b.positions[i] - mid).dot(nrm)
        var hGoal = 0.0
        let gChord = b.bendingGoal[q] - b.bendingGoal[p]
        let gl = gChord.length
        if gl > 1e-9 {
            let gt = gChord * (1.0 / gl)
            let gn = Vector2(x: gt.y, y: -gt.x)
            let gm = (b.bendingGoal[p] + b.bendingGoal[q]) * 0.5
            hGoal = (b.bendingGoal[i] - gm).dot(gn) * (lc / gl)
        }
        let c = h - hGoal
        let ri = b.regionOfVertex[i]
        let line = String(format: "%d\t%@\t%.2f\t%.2f\t%.3f\t%.3f\t%.3f\t%.2f", i,
                          ri >= 0 ? b.regions[ri].name : "-", l1 * 1000, l2 * 1000, h * 1000, hGoal * 1000, c * 1000,
                          b.bendingLineForce[i])
        rows.append((i, abs(c), line))
    }
    rows.sort { $0.1 > $1.1 }
    for r in rows.prefix(14) { print(r.2) }
    print("---- 中位残差 ----")
    print(String(format: "%.4f mm", rows[rows.count / 2].1 * 1000))
}

/// 跟踪：开着弯曲约束跑，定期打印最快的几个顶点与它们的残差。
func bendingTrace(scale: Double, frames: Int = 120, shapeName: String = "round", useAsset: Bool = false) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    PhysicsWorld.membraneBendingScale = scale
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let shape = BalloonShape(rawValue: shapeName) ?? .round
    if useAsset, let asset = loadMeshAsset(shapeName) {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.registerMesh(asset)])
    }
    let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: shape, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for f in 0..<frames {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        if f % 15 != 0 && f != frames - 1 { continue }
        let b = world.body(of: id)!
        var order = Array(0..<b.vertexCount)
        order.sort { b.velocities[$0].length > b.velocities[$1].length }
        var line = "帧\(f) 最快："
        for i in order.prefix(4) {
            let ri = b.regionOfVertex[i]
            line += String(format: " [%d %@ v=%.3f w=%.2f F=%.1f]", i, ri >= 0 ? b.regions[ri].name : "-",
                           b.velocities[i].length, Double(b.bendingThroatDistance[i]),
                           b.bendingLineForce.count == b.vertexCount ? b.bendingLineForce[i] : -1)
        }
        print(line)
    }
}

/// 按压后的径向轮廓与弯曲残差：看形变到底是局部凹坑还是整体变扁。
func pressProfile(newtons: Double, frames: Int = 180) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    s.surfaceForceNewtons = newtons
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let b0 = world.body(of: id)!
    let c0 = b0.centroid
    var r0 = [Double](repeating: 0, count: b0.vertexCount)
    for i in 0..<b0.vertexCount { r0[i] = b0.positions[i].distance(to: c0) }
    var best = -Double.infinity
    for i in 0..<b0.vertexCount { best = max(best, (b0.positions[i] - c0).x) }
    let point = c0 + Vector2(x: best + 0.02, y: 0)
    var commands: [WorldCommand] = [.surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)]
    for f in 0..<frames {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        commands = []
    }
    let b = world.body(of: id)!
    let c = b.centroid
    var opts = SolverOptions()
    opts.membraneBendingScale = PhysicsWorld.membraneBendingScale
    b.prepareBending(options: opts)
    var probe = 0, pd = Double.infinity
    for i in 0..<b0.vertexCount where b0.positions[i].distance(to: point) < pd {
        pd = b0.positions[i].distance(to: point); probe = i
    }
    let patch = world.surfaceForcePatchForDiagnostics()
    print("受力面顶点：\(patch.map { $0.0 })")
    print(String(format: "力度 %.3f N；探针顶点%d，内陷%.2f mm，质心漂移%.2f mm", newtons, probe,
                 (r0[probe] - b.positions[probe].distance(to: c)) * 1000, c.distance(to: c0) * 1000))
    print("顶点\t角度°\tΔr_mm\tC_mm\tF_N\tedge_mm\tl0λ_mm")
    for i in 0..<b.vertexCount {
        let r = b.positions[i].distance(to: c)
        let ang = atan2((b.positions[i] - c).y, (b.positions[i] - c).x) * 180 / Double.pi
        let p = b.prevVertex[i], q = b.nextVertex[i]
        let chord = b.positions[q] - b.positions[p]
        let lc = chord.length
        var cres = Double.nan
        if lc > 1e-9 {
            let tt = chord * (1.0 / lc)
            let nrm = Vector2(x: tt.y, y: -tt.x)
            let mid = (b.positions[p] + b.positions[q]) * 0.5
            let hh = (b.positions[i] - mid).dot(nrm)
            var hg = 0.0
            let gc = b.bendingGoal[q] - b.bendingGoal[p]
            let gl = gc.length
            if gl > 1e-9 {
                let gt = gc * (1.0 / gl)
                let gn = Vector2(x: gt.y, y: -gt.x)
                let gm = (b.bendingGoal[p] + b.bendingGoal[q]) * 0.5
                hg = (b.bendingGoal[i] - gm).dot(gn) * b.bendingScale[i]
            }
            cres = hh - hg
        }
        print(String(format: "%d\t%.1f\t%.2f\t%.3f\t%.1f\t%.2f\t%.2f", i, ang, (r - r0[i]) * 1000, cres * 1000,
                     b.bendingLineForce[i], b.positions[i].distance(to: b.positions[b.nextVertex[i]]) * 1000,
                     b.restEdgeLengths[i] * 4.354 * 1000))
    }
}

/// 位移控制的刚度测量：把受力面顶点按住在指定内陷深度，量维持这个深度所需的反作用力。
/// 这是「压出x cm需要多大力」的直接测量，与交互的动力学（斜坡、限速、深度上限）无关。
func stiffnessCurve(depths: [Double]) {
    print("内陷_mm\t反力_N\t等效刚度_N每m\t面积比\t最大边λ")
    for depth in depths {
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let body = world.body(of: id)!
        let c0 = body.centroid
        // 受力面：+x一侧、约三指宽的弧
        var center = 0
        var best = -Double.infinity
        for i in 0..<body.vertexCount where (body.positions[i] - c0).x > best {
            best = (body.positions[i] - c0).x; center = i
        }
        var patch = [center]
        var v = center, u = center
        var arc = 0.0
        while arc < 0.03 {
            let n = body.nextVertex[v]
            arc += body.positions[v].distance(to: body.positions[n])
            if arc > 0.03 { break }
            patch.append(n); v = n
        }
        arc = 0.0
        while arc < 0.03 {
            let n = body.prevVertex[u]
            arc += body.positions[u].distance(to: body.positions[n])
            if arc > 0.03 { break }
            patch.append(n); u = n
        }
        let normal = Vector2(x: -1, y: 0)  // 向内
        // 目标位置：把受力面沿-x按住在内陷depth处（相对各自初始位置），2 s内线性推进，再保持3 s
        let start = patch.map { body.positions[$0] }
        let dt = 1.0 / 60.0
        var reactionSum = 0.0
        var samples = 0
        let pushFrames = 120, holdFrames = 240
        for f in 0..<(pushFrames + holdFrames) {
            let t = min(Double(f + 1) / Double(pushFrames), 1.0)
            _ = world.step(realElapsed: dt, obstacles: obstacles, commands: [])
            let b = world.body(of: id)!
            // 把受力面按住：记录需要的位移，换算成反力 F = Σ m·Δx/dt²（dt为帧，等价于按住所需的平均外力）
            var impulse = 0.0
            for (k, i) in patch.enumerated() {
                let target = start[k] + normal * (depth * t)
                let d = (target - b.positions[i]).dot(normal)
                b.displace(vertex: i, by: normal * d)
                b.setVertex(i, velocity: b.velocities[i] - normal * (d / dt))
                impulse += -d * b.masses[i] / (dt * dt)
            }
            if f >= pushFrames + holdFrames - 120 {
                reactionSum += impulse
                samples += 1
            }
        }
        let b = world.body(of: id)!
        let region = b.regions[0]
        let force = reactionSum / Double(max(samples, 1))
        print(String(format: "%.1f\t%.2f\t%.0f\t%.4f\t%.2f", depth * 1000, force, force / depth,
                     region.area / max(region.targetArea ?? region.standardArea, 1e-9), b.edgeLambdas().max() ?? 0))
    }
}

/// 挤压回弹：把A拖到角落挤住B，保持一段时间后松手，量两只气球的分离速度与形变恢复。
func bounceScenario() {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    let b = snap.balloons.last!.id
    // B贴着左下角
    world.translate(id: b, by: Vector2(x: 0.22, y: 0.22) - world.body(of: b)!.centroid)
    world.setVelocity(of: b, .zero)
    for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .rose, count: 1)])
    let a = snap.balloons.last!.id
    world.translate(id: a, by: Vector2(x: 0.62, y: 0.42) - world.body(of: a)!.centroid)
    world.setVelocity(of: a, .zero)
    for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    func widthOf(_ id: BalloonID, along n: Vector2) -> Double { world.body(of: id)!.projectedWidth(along: n) }
    let dir = Vector2(x: -1, y: -1).normalized(or: Vector2(x: -1, y: 0))
    let wA0 = widthOf(a, along: dir), wB0 = widthOf(b, along: dir)
    let grabPoint = world.body(of: a)!.centroid
    var commands: [WorldCommand] = [.dragBegin(id: a, worldPoint: grabPoint)]
    // 1 s内把A拖向角落，压住B，再保持1.5 s
    let target = Vector2(x: 0.32, y: 0.30)
    for f in 0..<150 {
        let tt = min(Double(f + 1) / 60.0, 1.0)
        let p = grabPoint + (target - grabPoint) * tt
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands + [.dragMove(worldPoint: p)])
        commands = []
    }
    let wA1 = widthOf(a, along: dir), wB1 = widthOf(b, along: dir)
    let cA1 = world.body(of: a)!.centroid, cB1 = world.body(of: b)!.centroid
    print(String(format: "挤压时：A沿挤压方向宽度 %.1f → %.1f mm（%.1f%%），B %.1f → %.1f mm（%.1f%%），两心距 %.1f mm",
                 wA0 * 1000, wA1 * 1000, (wA1 / wA0 - 1) * 100, wB0 * 1000, wB1 * 1000, (wB1 / wB0 - 1) * 100,
                 cA1.distance(to: cB1) * 1000))
    // 松手
    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.dragEnd])
    var peakA = 0.0, peakB = 0.0, peakSep = 0.0
    for f in 0..<120 {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        let va = world.body(of: a)!.centerVelocity, vb = world.body(of: b)!.centerVelocity
        peakA = max(peakA, va.length); peakB = max(peakB, vb.length)
        peakSep = max(peakSep, (va - vb).length)
        if f % 20 == 0 {
            print(String(format: "  松手后%.2f s：A质心速度 %.3f m/s，B %.3f m/s，两心距 %.1f mm，A宽度 %.1f mm",
                         Double(f + 1) / 60.0, va.length, vb.length,
                         world.body(of: a)!.centroid.distance(to: world.body(of: b)!.centroid) * 1000,
                         widthOf(a, along: dir) * 1000))
        }
    }
    let wA2 = widthOf(a, along: dir), wB2 = widthOf(b, along: dir)
    print(String(format: "松手2 s：A宽度恢复到 %.1f mm（原 %.1f）、B %.1f mm（原 %.1f）；峰值质心速度 A %.3f、B %.3f、相对 %.3f m/s",
                 wA2 * 1000, wA0 * 1000, wB2 * 1000, wB0 * 1000, peakA, peakB, peakSep))
}

/// 复现AssetRuntimeTests的充放气循环，打印每阶段的最大单帧形变位移与末态形态参数。
func inflateCycle(shapeName: String) {
    guard let asset = loadMeshAsset(shapeName), let shapeID = BalloonShape(rawValue: asset.shape) else {
        print("缺少资产\(shapeName)"); return
    }
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    settings.overInflationRecoverySlider = 0
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))], windows: [])
    let dt = 1.0 / 60.0
    var snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: 1)])
    for _ in 0..<120 { snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
    guard let id = snapshot.balloons.first?.id else { print("未出生"); return }
    var previous = snapshot.balloons[0]
    func centroid(_ v: [SIMD2<Float>]) -> SIMD2<Float> {
        var c = SIMD2<Float>(0, 0); for p in v { c += p }; return c / Float(max(v.count, 1))
    }
    for (label, mode, frames) in [("充到极限", InflateMode.toMax, 300), ("充到标准", .toStandard, 240),
                                  ("放空", .toEmpty, 300), ("重新打结后充到标准", .toStandard, 300)] {
        var commands: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: mode, cursor: nil)]
        var worstStep = 0.0, worstFrame = -1, worstLambda = 0.0
        for f in 0..<frames {
            snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: commands)
            commands = []
            guard let b = snapshot.balloons.first(where: { $0.id == id }) else { break }
            worstLambda = max(worstLambda, Double(b.lambdaPerVertex.max() ?? 0))
            if previous.vertices.count == b.vertices.count {
                let ca = centroid(previous.vertices), cb = centroid(b.vertices)
                for (a, c) in zip(previous.vertices, b.vertices) {
                    let d = (a - ca) - (c - cb)
                    let m = Double((d.x * d.x + d.y * d.y).squareRoot())
                    if m > worstStep { worstStep = m; worstFrame = f }
                }
            }
            previous = b
        }
        let body = world.body(of: id)!
        let s0 = snapshot.balloons.first(where: { $0.id == id })?.regionShape.first ?? 0
        print(String(format: "  %@ %@: 最大单帧位移%.1f mm(第%d帧) λ最大%.2f 腔0面积比%.3f s_key=%.3f",
                     shapeName, label, worstStep * 1000, worstFrame, worstLambda,
                     body.regions[0].area / body.regions[0].standardArea, Double(s0)))
    }
}

/// 三个关键形态的运行时偏离：把气球充到极限/标准/放空并稳定，与资产关键形态逐顶点比较（先对齐质心与旋转）。
func keyframeDeviation(shapeName: String) {
    guard let asset = loadMeshAsset(shapeName), let shapeID = BalloonShape(rawValue: asset.shape) else {
        print("缺少资产\(shapeName)"); return
    }
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    settings.overInflationRecoverySlider = 0
    settings.gravity = 0
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))], windows: [])
    let dt = 1.0 / 60.0
    var snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: 1)])
    for _ in 0..<180 { snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
    guard let id = snapshot.balloons.first?.id else { print("未出生"); return }
    let kf = asset.keyframes
    func compare(_ label: String, _ goal: [Vector2]) {
        let b = world.body(of: id)!
        let n = b.vertexCount
        guard goal.count == n else { print("  \(label)：顶点数不符"); return }
        var cp = Vector2.zero, cg = Vector2.zero
        for i in 0..<n { cp += b.positions[i]; cg += goal[i] }
        cp *= 1.0 / Double(n); cg *= 1.0 / Double(n)
        var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
        for i in 0..<n {
            let p = b.positions[i] - cp, q = goal[i] - cg
            a11 += p.x * q.x; a12 += p.x * q.y; a21 += p.y * q.x; a22 += p.y * q.y
        }
        let ang = atan2(a21 - a12, a11 + a22)
        let cs = cos(ang), sn = sin(ang)
        var rms = 0.0, worst = 0.0
        var extentP = 0.0, extentG = 0.0
        for i in 0..<n {
            let q = goal[i] - cg
            let g = Vector2(x: cs * q.x - sn * q.y, y: sn * q.x + cs * q.y)
            let d = (b.positions[i] - cp - g).length
            rms += d * d
            worst = max(worst, d)
            extentP = max(extentP, (b.positions[i] - cp).length)
            extentG = max(extentG, q.length)
        }
        rms = (rms / Double(n)).squareRoot()
        print(String(format: "  %@ %@：RMS偏离%.2f mm 最大%.2f mm 外接半径%.1f→%.1f mm（%+.1f%%）",
                     shapeName, label, rms * 1000, worst * 1000, extentG * 1000, extentP * 1000,
                     (extentP / max(extentG, 1e-9) - 1) * 100))
    }
    compare("标准", kf.standard)
    var commands: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: .toMax, cursor: nil)]
    for _ in 0..<420 { snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: commands); commands = [] }
    compare("极限", kf.max)
    commands = [.inflate(id: id, mode: .toEmpty, cursor: nil)]
    for _ in 0..<420 { snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: commands); commands = [] }
    compare("未充气", kf.deflated)
}

/// 复现WorldTests的持续挤压退避场景，逐帧打印挤压量与位置。
func squeezeScenario() {
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.gravity = 0
    s.maxSqueezeSlider = 20
    s.retreatBehindEnabled = true
    s.retreatBehindProbability = 100
    s.retreatFrontEnabled = false
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 5))
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    let left = WindowObstacle(id: 41, frame: BoardRect(x: 0.9, y: 0.5, width: 0.15, height: 0.6))
    let right = WindowObstacle(id: 42, frame: BoardRect(x: 1.25, y: 0.5, width: 0.15, height: 0.6))
    let obs = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [left, right])
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 1.15, y: 0.8) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for f in 0..<40 {
        snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: [])
        let b = world.body(of: id)!
        let st = world.retreatState(of: id)
        let n = Vector2(x: 1, y: 0)
        let r0 = b.regions[0]
        print(String(format: "帧%02d 质心(%.3f,%.3f) 挤压量%.3f 宽x=%.3f 目标宽=%.3f 高y=%.3f 面积/标准=%.3f 目标面积/标准=%.3f λ=%.2f",
                     f, b.centroid.x, b.centroid.y, st?.lastSqueeze ?? -1,
                     b.projectedWidth(along: n), b.goalWidth(along: n), b.projectedWidth(along: Vector2(x: 0, y: 1)),
                     r0.area / r0.standardArea, (r0.targetArea ?? 0) / r0.standardArea, r0.lambdaMean))
        if snap.balloons[0].layer != .normal { print("已退避"); break }
    }
}

/// 复现WorldTests.testSnapshotFields：贴左边界的气球是否报告接触法向。
func wallContactScenario() {
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 5))
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    let obs = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 0.16, y: 0.8) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, Vector2(x: -0.5, y: 0))
    for f in 0..<12 {
        snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: [])
        let b = world.body(of: id)!
        print(String(format: "帧%02d 质心x=%.4f 最左顶点x=%.4f 接触法向数=%d",
                     f, b.centroid.x, b.positions.map { $0.x }.min()!, snap.balloons[0].contactNormals.count))
    }
}

/// 按住不动时的滑移诊断：逐帧打印抓取锚点误差、质心、受力面中心与内陷。
func slipDiagnostics(newtons: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    s.surfaceForceNewtons = newtons
    if damp >= 0 { s.surfaceForceDamping = damp }
    if noDamp { s.surfaceForceDamping = 0 }
    if bodyDamp >= 0 { s.surfaceForceBodyDamping = bodyDamp }
    if handMass >= 0 { s.surfaceForceHandMass = handMass }
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 10, y: 10) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let body = world.body(of: id)!
    let c0 = body.centroid
    var best = -Double.infinity
    for i in 0..<body.vertexCount { best = max(best, (body.positions[i] - c0).x) }
    let point = c0 + Vector2(x: best - 0.005, y: 0)
    var probe = 0, pd = Double.infinity
    for i in 0..<body.vertexCount where body.positions[i].distance(to: point) < pd {
        pd = body.positions[i].distance(to: point); probe = i
    }
    let r0 = body.positions[probe].distance(to: body.centroid)
    var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point),
                                    .surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)]
    print("帧\t锚点误差x_mm\t锚点误差y_mm\t质心Δx_mm\t质心Δy_mm\t内陷_mm\t受力面中心Δx_mm")
    let patch0 = world.surfaceForcePatchForDiagnostics()
    var patchCenter0 = Vector2.zero
    for _ in 0..<121 {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        commands = []
    }
    let patch = world.surfaceForcePatchForDiagnostics()
    _ = patch0
    if let mid = patch.dropFirst(patch.count / 2).first {
        patchCenter0 = world.body(of: id)!.positions[mid.0]
    }
    for f in 0..<240 {
        PhysicsWorld.debugAngularBudget = (f == 100)
        if PhysicsWorld.debugAngularBudget { print("  -- 角动量收支（帧\(f + 121)）--") }
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        PhysicsWorld.debugAngularBudget = false
        if f % 30 != 0 { continue }
        let b = world.body(of: id)!
        let g = world.grabDiagnostics()
        let err = g.map { $0.anchor - $0.target } ?? .zero
        let pc = patch.dropFirst(patch.count / 2).first.map { b.positions[$0.0] } ?? .zero
        print(String(format: "%d\t%.3f\t%.3f\t%.2f\t%.2f\t%.2f\t%.2f", f + 121, err.x * 1000, err.y * 1000,
                     (b.centroid.x - c0.x) * 1000, (b.centroid.y - c0.y) * 1000,
                     (r0 - b.positions[probe].distance(to: b.centroid)) * 1000,
                     (pc.x - patchCenter0.x) * 1000))
    }
}

/// 按压中拖动的跟随质量（决策91）：抓住并按压，光标以恒定速度走一段，量气球跟了多远。
/// 刚体阻尼压的是「相对抓取目标」的速度，因此提高它不该影响跟随；这个诊断就是守住这条。
func dragFollowDiagnostics(newtons: Double, travel: Double, seconds: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    s.surfaceForceNewtons = newtons
    if depthFraction >= 0 { s.surfaceForceMaxDepthFraction = depthFraction }
    if bodyDamp >= 0 { s.surfaceForceBodyDamping = bodyDamp }
    if handMass >= 0 { s.surfaceForceHandMass = handMass }
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 10, y: 10) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let body = world.body(of: id)!
    let c0 = body.centroid
    var best = -Double.infinity
    for i in 0..<body.vertexCount { best = max(best, (body.positions[i] - c0).x) }
    var point = c0 + Vector2(x: best - 0.005, y: 0)
    var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point),
                                    .surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)]
    // 先按住不动，等斜坡与内陷稳定
    for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands); commands = [] }
    let cStart = world.body(of: id)!.centroid
    let frames = max(Int(seconds * 60), 1)
    let stepY = travel / Double(frames)
    print("帧\t光标走过_mm\t质心跟随_mm\t跟随率\t锚点误差_mm")
    for f in 0..<frames {
        point = point + Vector2(x: 0, y: stepY)
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                       commands: [.grabMove(worldPoint: point), .surfaceForceMove(worldPoint: point)])
        if (f + 1) % max(frames / 6, 1) != 0 { continue }
        let b = world.body(of: id)!
        let moved = (b.centroid - cStart).y
        let want = stepY * Double(f + 1)
        let g = world.grabDiagnostics()
        let err = g.map { ($0.anchor - $0.target).length } ?? 0
        print(String(format: "%d\t%.1f\t%.1f\t%.3f\t%.2f", f + 1, want * 1000, moved * 1000,
                     want != 0 ? moved / want : 0, err * 1000))
    }
}

/// 密排下的高λ定位（首发验收）：N只气球加M个窗口，报告最大λ所在的区域与顶点，看是气嘴、喉道还是主腔。
func densePackDiagnostics(count: Int, windowCount: Int, useAssets: Bool) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    var windows: [WindowObstacle] = []
    if windowCount > 0 {
        let columns = Int(Double(windowCount).squareRoot().rounded(.up))
        let rows = Int((Double(windowCount) / Double(columns)).rounded(.up))
        let w = display.frame.width / Double(columns) * 0.7
        let h = display.frame.height / Double(rows) * 0.7
        for k in 0..<windowCount {
            let c = k % columns, r = k / columns
            let x = display.frame.minX + (Double(c) + 0.15) * display.frame.width / Double(columns)
            let y = display.frame.minY + (Double(r) + 0.15) * display.frame.height / Double(rows)
            windows.append(WindowObstacle(id: 1000 + k, frame: BoardRect(x: x, y: y, width: w, height: h),
                                          previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012))
        }
    }
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: windows)
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.maxBalloonCount = 200
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260914))
    var spawn: [WorldCommand] = []
    if useAssets {
        let assets = loadAllAssets()
        spawn.append(contentsOf: assets.map { .registerMesh($0) })
        var shapes = assets.compactMap { BalloonShape(rawValue: $0.shape) }
        if let k = CommandLine.arguments.firstIndex(of: "--shape"), k + 1 < CommandLine.arguments.count,
           let only = BalloonShape(rawValue: CommandLine.arguments[k + 1]) {
            shapes = [only]
        }
        for k in 0..<count { spawn.append(.addBalloon(shape: shapes[k % Swift.max(shapes.count, 1)], color: .ice, count: 1)) }
    } else {
        spawn.append(.addBalloon(shape: .round, color: .ice, count: count))
    }
    _ = world.step(realElapsed: 0, obstacles: obstacles, commands: spawn)
    while world.balloonCount < count { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    // 追踪出问题的那一只：看它的形态、层级、面积与气嘴几何
    print("帧\t最大λ\t所在气球\t所在区域\t区域类型\t层级\t动能\t该球面积比\t该球气嘴唇宽mm\t该球包围盒mm")
    // 后半程撤走窗口：看被拉长的气嘴能否自己恢复（卡死还是瞬态）
    let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    for f in 0..<900 {
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: f < 600 ? obstacles : empty, commands: [])
        guard f % 100 == 0 || f == 599 || f == 899 else { continue }
        var best = 0.0
        var where_ = ("-", "-", "-")
        var ke = 0.0
        for b in snap.balloons {
            guard let body = world.debugBody(of: b.id) else { continue }
            for i in 0..<body.vertexCount { ke += 0.5 * body.masses[i] * body.velocities[i].lengthSquared }
            let lambdas = body.edgeLambdas()
            for (e, l) in lambdas.enumerated() where l > best {
                best = l
                // 边e连接顶点e与nextVertex[e]
                let ri = body.regionOfVertex[e]
                let region = ri >= 0 ? body.regions[ri] : nil
                where_ = ("\(b.id)", region?.name ?? "无", region.map { $0.isThroat ? "喉道" : "腔" } ?? "-")
            }
        }
        // 最大λ那条边的静息长度与当前长度，以及动能最大的那只
        if f == 0 || f == 899 {
            for b in snap.balloons {
                guard let body = world.debugBody(of: b.id) else { continue }
                let lambdas = body.edgeLambdas()
                guard let (e, l) = lambdas.enumerated().max(by: { $0.element < $1.element }) else { continue }
                var bke = 0.0
                for i in 0..<body.vertexCount { bke += 0.5 * body.masses[i] * body.velocities[i].lengthSquared }
                if l > 7 || bke > 0.05 {
                    let ri = body.regionOfVertex[e]
                    print(String(format: "   球%d 边%d λ=%.2f 静息=%.4f mm 当前=%.4f mm 区域=%@ 动能=%.3e 层=%@",
                                 b.id, e, l, body.restEdgeLengths[e] * 1000, body.edgeLength(e) * 1000,
                                 ri >= 0 ? body.regions[ri].name : "无", bke, b.layer.rawValue))
                }
            }
        }
        let worstID = Int(where_.0) ?? -1
        let worst = snap.balloons.first { $0.id == worstID }
        var areaRatio = 0.0, lip = 0.0, box = 0.0
        if let body = world.debugBody(of: worstID) {
            var a = 0.0, std = 0.0
            for r in body.regions { a += r.area; std += r.standardArea }
            areaRatio = std > 0 ? a / std : 0
            let bb = body.boundingBox
            box = Swift.max(bb.width, bb.height) * 1000
        }
        if let nz = worst?.nozzle { lip = Double(nz.lipWidth) * 1000 }
        print(String(format: "%d\t%.3f\t%@\t%@\t%@\t%@\t%.3e\t%.3f\t%.1f\t%.0f", f, best, where_.0, where_.1, where_.2,
                     worst?.layer.rawValue ?? "-", ke, areaRatio, lip, box))
    }
}

/// 读仓库里的全部资产。
func loadAllAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    var out: [BalloonMeshAsset] = []
    for name in names.sorted() where name.hasSuffix(".balloonmesh") {
        if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
           let asset = try? BalloonMeshAsset.load(data) { out.append(asset) }
    }
    return out
}

/// 窗口占满屏幕时的退避复现（需求方2026-09-16）：给定覆盖比例的窗口压在显示器上，
/// 报告每只气球的层级、挤压量、速度与形态，看退避是否触发、有没有瞬移与异常形态。
func windowCoverageDiagnostics(count: Int, coverage: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.maxBalloonCount = 200
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260916))
    // 先在没有窗口时出生并稳定
    let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var spawn: [WorldCommand] = []
    let assets = loadAllAssets()
    spawn.append(contentsOf: assets.map { .registerMesh($0) })
    for _ in 0..<count { spawn.append(.addBalloon(shape: .round, color: .ice, count: 1)) }
    _ = world.step(realElapsed: 0, obstacles: empty, commands: spawn)
    while world.balloonCount < count { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
    // 再压上窗口
    let side = coverage.squareRoot()
    let w = display.frame.width * side, h = display.frame.height * side
    let win = WindowObstacle(id: 900, frame: BoardRect(x: display.frame.minX + (display.frame.width - w) / 2,
                                                       y: display.frame.minY + (display.frame.height - h) / 2,
                                                       width: w, height: h),
                             previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [win])
    print(String(format: "窗口覆盖%.0f%%（%.3f×%.3f m），气球%d只", coverage * 100, w, h, count))
    print("帧\t普通层\t后方\t前方\t最大挤压量\t最大顶点速度\t最小面积比\t最大边λ\t最大单帧位移mm\t退避成因")
    var previousCentroids: [BalloonID: Vector2] = [:]
    // 后120帧撤走窗口：看退避的气球能不能回到普通层
    let empty2 = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    for f in 0..<540 {
        let keep = CommandLine.arguments.contains("--keepwindow")
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: (keep || f < 420) ? obstacles : empty2, commands: [])
        var jump = 0.0
        for b in snap.balloons {
            let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
            if let prev = previousCentroids[b.id] { jump = Swift.max(jump, prev.distance(to: c)) }
            previousCentroids[b.id] = c
        }
        guard f % 60 == 0 || f == 419 || f == 539 else { continue }
        var normal = 0, behind = 0, front = 0
        var maxSqueeze = 0.0, maxSpeed = 0.0, minArea = Double.infinity, maxLambda = 0.0
        for b in snap.balloons {
            switch b.layer {
            case .normal: normal += 1
            case .behind: behind += 1
            case .front: front += 1
            }
            guard let body = world.debugBody(of: b.id) else { continue }
            maxSpeed = Swift.max(maxSpeed, body.maxSpeed())
            maxLambda = Swift.max(maxLambda, body.edgeLambdas().max() ?? 0)
            var a = 0.0, std = 0.0
            for r in body.regions { a += r.area; std += r.standardArea }
            if std > 0 { minArea = Swift.min(minArea, a / std) }
            maxSqueeze = Swift.max(maxSqueeze, world.retreatState(of: b.id)?.lastSqueeze ?? 0)
        }
        var reasons: [String: Int] = [:]
        for b in snap.balloons {
            let r = world.debugRetreatReason(of: b.id)
            if r != "无" { reasons[r, default: 0] += 1 }
        }
        let reasonText = reasons.isEmpty ? "无" : reasons.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value)" }.joined(separator: " ")
        print(String(format: "%d\t%d\t%d\t%d\t%.3f\t%.2f\t%.3f\t%.2f\t%.1f\t%@", f, normal, behind, front,
                     maxSqueeze, maxSpeed, minArea.isFinite ? minArea : 0, maxLambda, jump * 1000, reasonText))
        jump = 0
    }
}

/// 按压中拖动的健康度（需求方2026-09-16：command+左键拖动时气球塌缩+发散，少量充气时接近100%复现）。
/// 报告面积比、最大边λ、最大顶点速度随时间的走向。
func pressDragDiagnostics(newtons: Double, deflations: Int, travel: Double, seconds: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    s.surfaceForceNewtons = newtons
    if depthFraction >= 0 { s.surfaceForceMaxDepthFraction = depthFraction }
    if bodyDamp >= 0 { s.surfaceForceBodyDamping = bodyDamp }
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    // 形状可选（需求方2026-09-16：notes与bunny受外力后腔体交错）
    let shapeName = CommandLine.arguments.firstIndex(of: "--shape")
        .flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil } ?? "round"
    var spawn: [WorldCommand] = []
    if shapeName != "round" {
        let assets = loadAllAssets()
        spawn.append(contentsOf: assets.map { .registerMesh($0) })
    }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: shapeName) ?? .round, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 10, y: 10) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    // 放气到「少量充气」
    for _ in 0..<deflations {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                       commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        for _ in 0..<45 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    }
    for _ in 0..<120 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let fill0 = snap.balloons[0].fillRatio
    let body = world.body(of: id)!
    let c0 = body.centroid
    var best = -Double.infinity
    for i in 0..<body.vertexCount { best = Swift.max(best, (body.positions[i] - c0).x) }
    var point = c0 + Vector2(x: best - 0.005, y: 0)
    var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point),
                                    .surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)]
    for _ in 0..<45 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands); commands = [] }
    print(String(format: "力度%.1f N，放气%d次（气量%.0f%%），光标%.0f mm用%.1f s",
                 newtons, deflations, Double(fill0) * 100, travel * 1000, seconds))
    print("帧\t面积比\t最大边λ\t最大顶点速度\t质心跟随mm\t包围盒mm")
    let frames = Swift.max(Int(seconds * 60), 1)
    let stepY = travel / Double(frames)
    let start = world.body(of: id)!.centroid
    for f in 0..<frames {
        point = point + Vector2(x: 0, y: stepY)
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                       commands: [.grabMove(worldPoint: point), .surfaceForceMove(worldPoint: point)])
        guard CommandLine.arguments.contains("--everyframe") || (f + 1) % Swift.max(frames / 8, 1) == 0 else { continue }
        let b = world.body(of: id)!
        var a = 0.0, std = 0.0
        for r in b.regions { a += r.area; std += r.standardArea }
        let bb = b.boundingBox
        var crossings = 0
        var bodyCrossings = 0
        // 环距分布：桶宽4（0到3、4到7、8到11 …），最后一桶是「32以上」
        var ringHistogram = [Int](repeating: 0, count: 9)
        for i in 0..<b.vertexCount {
            let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
            var j = i + 3
            while j < b.vertexCount {
                if b.nextVertex[j] != i && Swift.min(abs(i - j), b.vertexCount - abs(i - j)) > 2 {
                    let b1 = b.positions[j], b2 = b.positions[b.nextVertex[j]]
                    let ri = b.regionOfVertex[i], rj = b.regionOfVertex[j]
                    let bothThroat = ri >= 0 && rj >= 0 && b.regions[ri].isThroat && b.regions[rj].isThroat
                    if !bothThroat && segmentsCross(a1, a2, b1, b2) {
                        // 环距≤3的、以及涉及气嘴区的交叉，自碰撞本来就排除在外（打结的气嘴贴着本体是常态），
                        // 混在总数里会掩盖真实改善，单独计（需求方关心的是腔体之间交错）。
                        let ring = Swift.min(abs(i - j), b.vertexCount - abs(i - j))
                        let involvesNozzle = (ri >= 0 && b.regions[ri].name == "nozzle") || (rj >= 0 && b.regions[rj].name == "nozzle")
                        if ring > 3 && !involvesNozzle {
                            bodyCrossings += 1
                            ringHistogram[Swift.min(ring / 4, ringHistogram.count - 1)] += 1
                        }
                        crossings += 1
                        if crossings <= 2 {
                            // 交叉的这两条边，接触求解到底有没有为它们生成候选？（需求方2026-09-16的notes交错）
                            let cands = world.debugCandidates
                            let nj = b.nextVertex[j], ni = b.nextVertex[i]
                            let hasIJ = cands.contains { c in
                                c.vertexBalloon == c.edgeBalloon && (c.vertex == i || c.vertex == ni) && c.edges.contains(j)
                            }
                            let hasJI = cands.contains { c in
                                c.vertexBalloon == c.edgeBalloon && (c.vertex == j || c.vertex == nj) && c.edges.contains(i)
                            }
                            // 解缠判据对这一对触没触发？
                            let ut = ContactSolver.untangleTarget(balloon: b, vertex: i, edge0: j, edge1: nj) != nil
                                || ContactSolver.untangleTarget(balloon: b, vertex: ni, edge0: j, edge1: nj) != nil
                                || ContactSolver.untangleTarget(balloon: b, vertex: j, edge0: i, edge1: ni) != nil
                                || ContactSolver.untangleTarget(balloon: b, vertex: nj, edge0: i, edge1: ni) != nil
                            FileHandle.standardError.write(Data(String(format: "    解缠%@ 边%d(%@)×边%d(%@) 环距%d 距离%.1fmm 候选[i→j:%@ j→i:%@] 自碰撞候选总数%d\n",
                                ut ? "触发" : "未触发",
                                i, ri >= 0 ? b.regions[ri].name : "无", j, rj >= 0 ? b.regions[rj].name : "无",
                                Swift.min(abs(i - j), b.vertexCount - abs(i - j)),
                                a1.distance(to: b1) * 1000,
                                hasIJ ? "有" : "无", hasJI ? "有" : "无",
                                cands.filter { $0.vertexBalloon == $0.edgeBalloon }.count).utf8))
                        }
                    }
                }
                j += 1
            }
        }
        let lams = b.edgeLambdas()
        var mi = 0
        for k in lams.indices where lams[k] > lams[mi] { mi = k }
        let mr = b.regionOfVertex[mi]
        print(String(format: "%d\t%.3f\tλ%.2f\t%.2f\t%.1f\t%.0f\t自交%d\t腔间%d", f + 1, std > 0 ? a / std : 0,
                     lams[mi], b.maxSpeed(), (b.centroid - start).y * 1000,
                     Swift.max(bb.width, bb.height) * 1000, crossings, bodyCrossings)
              + "\t环距" + ringHistogram.enumerated().filter { $0.element > 0 }
                  .map { "\($0.offset * 4)+:\($0.element)" }.joined(separator: ","))
    }
}

/// 把气球拖向屏幕硬边缘（需求方2026-09-16）：看它是被压塌还是渐进受阻。
func dragEdgeDiagnostics(overshoot: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 1.15, y: 0.75) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    var point = world.body(of: id)!.centroid
    var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point)]
    if CommandLine.arguments.contains("--press") {
        commands.append(.surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: true))
    }
    // 往左边界外拖，越过边界overshoot米；`--corner`时拖向左下角（两面墙夹住）
    let corner = CommandLine.arguments.contains("--corner")
    let targetX = display.frame.minX - overshoot
    let targetY = corner ? display.frame.minY - overshoot : point.y
    var frames = CommandLine.arguments.contains("--fast") ? 45 : 180
    if let k = CommandLine.arguments.firstIndex(of: "--frames"), k + 1 < CommandLine.arguments.count,
       let v = Int(CommandLine.arguments[k + 1]) { frames = v }
    let step = (targetX - point.x) / Double(frames)
    let stepY = (targetY - point.y) / Double(frames)
    print(String(format: "拖向左边界外%.0f mm，共%d帧", overshoot * 1000, frames))
    print("帧\t光标x_mm\t质心x_mm\t锚点误差mm\t面积比\t最小宽度比\t最大边λ\t阻力系数")
    for f in 0..<(frames + 120) {
        if f < frames { point = Vector2(x: point.x + step, y: point.y + stepY) }
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                       commands: f == 0 ? commands
                           : (CommandLine.arguments.contains("--press")
                              ? [.grabMove(worldPoint: point), .surfaceForceMove(worldPoint: point)]
                              : [.grabMove(worldPoint: point)]))
        commands = []
        guard f % 30 == 0 || f == frames + 119 else { continue }
        let b = world.body(of: id)!
        var a = 0.0, t = 0.0
        for r in b.regions where !r.isThroat { a += r.area; t += r.targetArea ?? r.standardArea }
        let wx = b.widthRatio(along: Vector2(x: 1, y: 0)), wy = b.widthRatio(along: Vector2(x: 0, y: 1))
        let g = world.grabDiagnostics()
        let err = g.map { ($0.anchor - $0.target).length } ?? 0
        print(String(format: "%d\t%.0f\t%.0f\t%.1f\t%.3f\t%.3f\t%.2f\t%.3f", f, point.x * 1000,
                     b.centroid.x * 1000, err * 1000, t > 0 ? a / t : 0, Swift.min(wx, wy),
                     b.edgeLambdas().max() ?? 0, b.deformationBrake(limit: 0.45)))
    }
}

/// 单只气球出生后的健康度（需求方2026-09-16：notes刷出后左右两边立刻重叠交错）。
func spawnHealthDiagnostics(shapeName: String) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let assets = loadAllAssets()
    guard let shape = BalloonShape(rawValue: shapeName) else { print("未知形状"); return }
    var commands: [WorldCommand] = assets.map { .registerMesh($0) }
    commands.append(.addBalloon(shape: shape, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons[0].id
    print("形状\(shapeName)")
    print("帧\t面积比\t最大边λ\t最大速度\t自交边对数\t包围盒mm\t最小腔面积比")
    for f in 0..<360 {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        guard f % 30 == 0 || f == 359 else { continue }
        guard let b = world.debugBody(of: id) else { continue }
        var area = 0.0, std = 0.0, minRatio = Double.infinity
        for r in b.regions where !r.isThroat {
            area += r.area; std += r.standardArea
            if r.standardArea > 0 { minRatio = Swift.min(minRatio, r.area / r.standardArea) }
        }
        // 自交：同一环上非相邻的两条边相交
        var crossings = 0
        var bodyCrossings = 0
        // 环距分布：桶宽4（0到3、4到7、8到11 …），最后一桶是「32以上」
        var ringHistogram = [Int](repeating: 0, count: 9)
        for i in 0..<b.vertexCount {
            let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
            var j = i + 2
            while j < b.vertexCount {
                if b.nextVertex[j] != i {
                    let b1 = b.positions[j], b2 = b.positions[b.nextVertex[j]]
                    if segmentsCross(a1, a2, b1, b2) {
                        crossings += 1
                        if crossings <= 3 {
                            let ri = b.regionOfVertex[i], rj = b.regionOfVertex[j]
                            FileHandle.standardError.write(Data(String(format: "    帧%d 边%d(区域%@)×边%d(区域%@) 间隔%d\n",
                                f, i, ri >= 0 ? b.regions[ri].name : "无", j, rj >= 0 ? b.regions[rj].name : "无",
                                Swift.min(abs(i - j), b.vertexCount - abs(i - j))).utf8))
                        }
                    }
                }
                j += 1
            }
        }
        let bb = b.boundingBox
        print(String(format: "%d\t%.3f\t%.2f\t%.2f\t%d\t%.0f\t%.3f", f, std > 0 ? area / std : 0,
                     b.edgeLambdas().max() ?? 0, b.maxSpeed(), crossings,
                     Swift.max(bb.width, bb.height) * 1000, minRatio.isFinite ? minRatio : 0))
    }
}

/// 两条线段是否相交（自交检测用）。
func segmentsCross(_ p1: Vector2, _ p2: Vector2, _ p3: Vector2, _ p4: Vector2) -> Bool {
    func orient(_ a: Vector2, _ b: Vector2, _ c: Vector2) -> Double {
        (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
    }
    let d1 = orient(p3, p4, p1), d2 = orient(p3, p4, p2)
    let d3 = orient(p1, p2, p3), d4 = orient(p1, p2, p4)
    return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
}

/// 公共参数解析。必须在任何模式分发之前调用：原先它排在各模式的`return`之后，
/// 于是`--slip`等模式全部跑在默认设置上，参数扫描互相无差别（本机曾据此得出错误结论）。
/// 取 `--名字 值` 或 `--名字=值`。默认力度扫描会把裸数字当力度列表，所以核对标定时要用等号形式。
func optionValue(_ name: String) -> Double? {
    let argv = CommandLine.arguments
    if let k = argv.firstIndex(of: name), k + 1 < argv.count, let v = Double(argv[k + 1]) { return v }
    for a in argv where a.hasPrefix(name + "=") { return Double(a.dropFirst(name.count + 1)) }
    return nil
}

/// 诊断用：`surfaceForceMaxDepthFraction`（渐进阻力的深度口径），-1表示不改。
var depthFraction: Double = -1

/// 诊断用：`--normalpress`切回旧的法向按压风格（决策152）。默认跟产品一致，是光标拉扯。
var diagnosticGestureStyle: SurfaceGestureStyle = .cursorPull

func parseCommonOptions() {
    let argv = Array(CommandLine.arguments)
    func num(_ key: String) -> Double? {
        guard let k = argv.firstIndex(of: key), k + 1 < argv.count else { return nil }
        return Double(argv[k + 1])
    }
    if argv.contains("--normalpress") { diagnosticGestureStyle = .normalPress }
    // 耳朵吸入那条轨的候选修法 A/B（需求方 2026-09-18 缺陷 7）：守门数字要在同一个二进制里对照。
    if let k = argv.firstIndex(of: "--earfix"), k + 1 < argv.count { ContactSolver.earFixMode = argv[k + 1] }
    if let v = num("--wrapmin") { ContactSolver.earWrapMinVertices = Int(v) }
    if let v = num("--wrapagree") { ContactSolver.earWrapMaxAgreement = v }
    if argv.contains("--oldspawn") { PhysicsWorld.spawnLeastOverlapFallback = false }
    if argv.contains("--oldtransport") { SoftBalloon.transportOnlyNewPenetration = false }
    if argv.contains("--noramp") { PhysicsWorld.newWindowRampSeconds = 0 }
    if let v = num("--knotwidth") { MeshInstantiation.knotWidthRatio = v }
    if let v = num("--tipratio") { MeshInstantiation.knotTipRatio = v }
    if let v = num("--scale") { PhysicsWorld.membraneBendingScale = v }
    if let v = num("--iters") { PhysicsWorld.membraneIterations = Int(v) }
    if let v = num("--relax") { PhysicsWorld.membraneRelax = v }
    if let v = num("--transport") { PhysicsWorld.membraneTransport = v }
    if let v = num("--cap") { PhysicsWorld.maxBendingCorrection = v }
    if let v = num("--bodydamp") { bodyDamp = v }
    if let v = num("--damp") { damp = v }
    if let v = num("--hand") { handMass = v }
    if let k = argv.firstIndex(of: "--state"), k + 1 < argv.count { inflateState = argv[k + 1] }
    if let k = argv.firstIndex(of: "--strides"), k + 1 < argv.count {
        SoftBalloon.bendingStrideOverride = argv[k + 1].split(separator: ",").compactMap { Int($0) }
    }
    if argv.contains("--quasi") { quasiStatic = true }
    if argv.contains("--verbose") { verbose = true }
    if argv.contains("--big") { bigBoard = true }
    if argv.contains("--grab") { withGrab = true }
    if argv.contains("--nofade") { noFade = true }
    if argv.contains("--nodamp") { noDamp = true }
    if argv.contains("--implicit") { PhysicsWorld.membraneSolver = .implicit }
    if argv.contains("--implicit-area") { PhysicsWorld.membraneSolver = .implicitArea }
    if let k = argv.firstIndex(of: "--maxstride"), k + 1 < argv.count, let v = Int(argv[k + 1]) {
        PhysicsWorld.implicitMaxStride = v
    }
    if argv.contains("--nodrag") { PhysicsWorld.diagnosticsDisableDrag = true }
    if argv.contains("--nodragclamp") { PhysicsWorld.dragAngularClamp = false }
    if argv.contains("--nothroatcap") { PhysicsWorld.throatFollowsChamberInflation = false }
    if argv.contains("--nountangle") { PhysicsWorld.selfCollisionUntangle = false }
    if argv.contains("--noselfcapsule") { PhysicsWorld.selfCapsuleRadius = 0 }
    if argv.contains("--nounfold") { PhysicsWorld.unfoldRate = 0 }
    if let v = optionValue("--unfoldrate") { PhysicsWorld.unfoldRate = v }
    if let v = optionValue("--pinchdamp") { PhysicsWorld.pinchedRigidDamping = v }
    if let v = optionValue("--contactdamp") { PhysicsWorld.contactNormalDamping = v }
    if let v = optionValue("--vibtau") { PhysicsWorld.vibrationDampingTau = v }
    if let v = optionValue("--circdamp") { PhysicsWorld.contourCirculationDamping = v }
    if let v = optionValue("--grablocal") { PointAttachment.grabLocalFraction = v }
    if argv.contains("--nograbspring") { PhysicsWorld.grabSpringEnabled = false }
    if let v = optionValue("--grabfreq") { PhysicsWorld.grabAngularFrequency = v }
    if let v = optionValue("--grabforce") { PhysicsWorld.grabMaxForce = v }
    if let v = optionValue("--grabbody") { PhysicsWorld.grabBodyShare = v }
    if let v = optionValue("--unfoldfloor") { PhysicsWorld.unfoldFloor = v }
    if let v = optionValue("--untangleminring") {
        PhysicsWorld.untangleMinRing = Int(v)
    }
    if argv.contains("--noregionrisk") { SoftBalloon.perRegionRiskEnabled = false }
    if let v = optionValue("--untanglerelax") {
        PhysicsWorld.untangleRelaxation = v
    }
    if let v = optionValue("--nearring") { PhysicsWorld.selfRadiusNearRing = v }
    if let v = optionValue("--farring") { PhysicsWorld.selfRadiusFarRing = v }
    if let v = optionValue("--depthfrac") { depthFraction = v }
    if let v = optionValue("--selfcapsule") {
        PhysicsWorld.selfCapsuleRadius = v / 1000.0
    }
    if let v = optionValue("--grabsoft") {
        PhysicsWorld.grabFollowUnderSurfaceForce = v
    }
    if let v = optionValue("--vibdamp") {
        PhysicsWorld.vibrationDamping = v
    }
    if let v = optionValue("--throatgrowth") {
        PhysicsWorld.throatTargetGrowthLimit = v
    }
    if let v = optionValue("--deadband") {
        PhysicsWorld.throatPressureDeadband = v
    }
    if let v = optionValue("--throatsmooth") {
        PhysicsWorld.throatTargetSmoothing = v
    }
    if let v = optionValue("--capsule") {
        PhysicsWorld.diagnosticsCapsuleRadius = v / 1000.0
    }
}

/// 放气追踪（需求方2026-09-16：donut放气到一半后继续放气无效）：逐腔气量随放气次数的变化。
func deflateTraceDiagnostics(shapeName: String, deflations: Int) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var spawn: [WorldCommand] = []
    if shapeName != "round" {
        let assets = loadAllAssets()
        spawn.append(contentsOf: assets.map { .registerMesh($0) })
    }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: shapeName) ?? .round, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 10, y: 10) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    guard let gas = world.gasNetwork(of: id) else { print("无气体网络"); return }
    let body = world.body(of: id)!
    print("形状\(shapeName)：腔\(gas.chamberIndices.count)个，喉道连接\(gas.links.count)条，气嘴所连腔c\(gas.nozzleChamber)")
    print("  腔下标 \(gas.chamberIndices)，喉道区 \(body.regions.indices.filter { body.regions[$0].isThroat })")
    for link in gas.links { print("  连接 c\(link.chamberA)-c\(link.chamberB) 经喉道\(link.throat.map { "r\($0)" } ?? "无") 导通\(String(format: "%.3g", link.baseConductance))") }
    func line(_ tag: String) {
        let per = gas.chamberIndices.map { ci -> String in
            let n = gas.mixtures[ci].totalMoles
            let std = gas.standardMolesPerChamber[ci]
            return "c\(ci)=\(String(format: "%.2f", std > 0 ? n / std * 100 : 0))%"
        }
        print("\(tag) 总气量\(String(format: "%.0f", gas.standardMoles > 0 ? gas.totalMoles / gas.standardMoles * 100 : 0))%  \(per.joined(separator: " "))")
    }
    line("初始   ")
    if CommandLine.arguments.contains("--flowdebug") { GasNetwork.debugFlow = true }
    for k in 1...deflations {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                       commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        for _ in 0..<45 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        line("放气\(k)次")
    }
    // 静置观察是否靠腔间流动缓慢均衡
    for k in 1...10 {
        for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        line("静置\(k)s ")
    }
    print("  腔平衡压差 " + gas.chamberIndices.map { "c\($0)=\(String(format: "%.0f", gas.chamberPressures[$0]))Pa" }.joined(separator: " "))
}

/// 拽耳朵（需求方2026-09-16：拖一只耳朵时整体被压扁，而非气体转移把另一只耳朵撑大）。
/// 记录腔面积、目标面积A_eq、周长，以及两只耳尖相对质心的高度。
func earDragDiagnostics(shapeName: String, travel: Double, seconds: Double) {
    // --edge：用真实屏幕尺寸并一直拖向下边界，让外力持续累积（需求方2026-09-16的耳朵异常收缩截图）
    let edge = CommandLine.arguments.contains("--edge")
    let display = edge ? DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
                       : DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var spawn: [WorldCommand] = []
    if shapeName != "round" {
        let assets = loadAllAssets()
        spawn.append(contentsOf: assets.map { .registerMesh($0) })
    }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: shapeName) ?? .round, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    world.translate(id: id, by: (edge ? Vector2(x: 1.15, y: 0.9) : Vector2(x: 10, y: 10)) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let b = world.body(of: id)!
    let ci = 0
    // 耳尖：质心左右两侧各取最高点
    func earTips() -> (Int, Int) {
        let c = b.centroid
        var l = -1, r = -1
        var ly = -Double.infinity, ry = -Double.infinity
        for i in 0..<b.vertexCount {
            let p = b.positions[i]
            if p.x < c.x { if p.y > ly { ly = p.y; l = i } } else { if p.y > ry { ry = p.y; r = i } }
        }
        return (l, r)
    }
    let (left, right) = earTips()
    let squeeze = CommandLine.arguments.contains("--squeezeear")
    let c0 = b.centroid
    print("形状\(shapeName)：左耳尖顶点\(left) 高\(String(format: "%.1f", (b.positions[left].y - c0.y) * 1000))mm，右耳尖顶点\(right) 高\(String(format: "%.1f", (b.positions[right].y - c0.y) * 1000))mm")
    let region = b.regions[ci]
    let area0 = region.area, peri0 = region.perimeter
    let aEq0 = region.targetArea ?? region.standardArea
    // 用过质心的竖直线把腔多边形切成左右两半，量各自面积（判断气有没有转到另一只耳朵）
    func halfArea(_ keepLeft: Bool, splitX: Double) -> Double {
        let poly = region.vertexIDs.map { b.positions[$0] }
        var out: [Vector2] = []
        func inside(_ p: Vector2) -> Bool { keepLeft ? p.x <= splitX : p.x >= splitX }
        for i in 0..<poly.count {
            let a = poly[i], c = poly[(i + 1) % poly.count]
            let ia = inside(a), ic = inside(c)
            if ia { out.append(a) }
            if ia != ic {
                let t = (splitX - a.x) / (c.x - a.x)
                out.append(Vector2(x: splitX, y: a.y + (c.y - a.y) * t))
            }
        }
        var s2 = 0.0
        for i in 0..<out.count { let a = out[i], c = out[(i + 1) % out.count]; s2 += a.x * c.y - c.x * a.y }
        return abs(s2) * 0.5
    }
    let splitX0 = c0.x
    let lArea0 = halfArea(true, splitX: splitX0), rArea0 = halfArea(false, splitX: splitX0)
    // 旋转无关量：耳尖到质心的距离
    let lr0 = b.positions[left].distance(to: c0), rr0 = b.positions[right].distance(to: c0)
    let baseVec = b.positions[right] - b.positions[left]
    let baseAngle = atan2(baseVec.y, baseVec.x)
    let startCentroid = b.centroid
    print("t_s\t左耳距比\t右耳距比\t腔面积比\t质心位移mm\t光标位移mm\t转角_deg\t喉道目标λ/实际λ")
    // 抓住左耳尖往下拖
    var point = b.positions[left]
    // 应用层的command+左键是「抓取 + 球皮外力」一起发（InputRouter），这里照抄，否则测不出汇聚问题
    var commands: [WorldCommand] = squeeze
        ? [.grabBegin(id: id, worldPoint: point),
           .surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)]
        : [.grabBegin(id: id, worldPoint: point)]
    let frames = Int(seconds * 60)
    let cursorStart = point
    var minAreaRatio = [Double](repeating: .infinity, count: b.regions.count)
    for f in 0..<frames {
        for i in b.regions.indices where b.regions[i].deflatedArea > 1e-12 {
            minAreaRatio[i] = Swift.min(minAreaRatio[i], b.regions[i].area / b.regions[i].deflatedArea)
        }
        // 光标按固定路径走，不要相对当前耳朵位置递推（那会一路追着耳朵下去，测不出真实位移）
        let target = cursorStart - Vector2(x: 0, y: travel * Double(f + 1) / Double(frames))
        if squeeze { commands.append(.grabMove(worldPoint: target)) }
        commands.append(squeeze ? .surfaceForceMove(worldPoint: target) : .grabMove(worldPoint: target))
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        commands = []
        if f % 15 == 14 || f == frames - 1 {
            let c = b.centroid
            let aEq = region.targetArea ?? region.standardArea
            // 转角：两耳尖连线相对初始的夹角
            let v0 = b.positions[right] - b.positions[left]
            let ang = atan2(v0.y, v0.x) - baseAngle
            var th = ""
            for ti in b.regions.indices where b.regions[ti].isThroat {
                let r = b.regions[ti]
                let aT = Swift.max(r.targetArea ?? r.deflatedArea, r.deflatedArea)
                th += String(format: "\t%@:%.2f/%.2f", r.name,
                             (aT / Swift.max(r.deflatedArea, 1e-12)).squareRoot(),
                             (r.area / Swift.max(r.deflatedArea, 1e-12)).squareRoot())
            }
            _ = aEq
            print(String(format: "%.2f\t%.4f\t%.4f\t%.4f\t%.1f\t%.1f\t%.1f",
                         Double(f + 1) / 60.0,
                         b.positions[left].distance(to: c) / lr0, b.positions[right].distance(to: c) / rr0,
                         region.area / area0,
                         c.distance(to: startCentroid) * 1000,
                         travel * Double(f + 1) / Double(frames) * 1000,
                         ang * 180.0 / Double.pi) + th)
        }
    }
    // 松手后：转动会不会自己停下来（需求方2026-09-16「持续自行滚动」）
    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                   commands: [squeeze ? .surfaceForceEnd : .grabEnd])
    print("最小面积比 " + b.regions.indices.filter { minAreaRatio[$0].isFinite }.map { i in
        "\(b.regions[i].name):\(String(format: "%.3f", minAreaRatio[i]))"
    }.joined(separator: " "))
    let releaseCentroid = b.centroid
    print("--- 松手后 ---")
    if CommandLine.arguments.contains("--angular") {
        // 先静置1 s让拖拽的瞬态过去，再记录2 s的角动量预算
        for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        PhysicsWorld.debugAngularBudget = true
        for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        PhysicsWorld.debugAngularBudget = false
        return
    }
    var prev = Double.nan
    for k in 1...8 {
        for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let c = b.centroid
        let v0 = b.positions[right] - b.positions[left]
        let ang = (atan2(v0.y, v0.x) - baseAngle) * 180.0 / Double.pi
        let rate = prev.isNaN ? 0 : ang - prev
        prev = ang
        var vsum = Vector2.zero, msum = 0.0
        for i in 0..<b.vertexCount { vsum += b.velocities[i] * b.masses[i]; msum += b.masses[i] }
        let vc = msum > 0 ? vsum * (1.0 / msum) : .zero
        print(String(format: "%ds\t转角%.1f deg\t本秒转速%.1f deg/s\t面积比%.4f\t质心位移%.1f mm\t质心速度%.2f mm/s",
                     k, ang, rate, region.area / area0,
                     c.distance(to: releaseCentroid) * 1000, vc.length * 1000))
    }
}

/// 充气抖动（需求方2026-09-16：notes从未充气逐次充气都不稳定，左右两部分碰到之后立刻开始跳）。
/// 从未充气起逐次充气，每次充完静置，报告最大顶点速度、动能与自交数。
func inflateJitterDiagnostics(shapeName: String, puffs: Int) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var spawn: [WorldCommand] = []
    if shapeName != "round" {
        let assets = loadAllAssets()
        spawn.append(contentsOf: assets.map { .registerMesh($0) })
    }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: shapeName) ?? .round, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 10, y: 10) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    // 完全放气到未充气
    var cmds: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: .toEmpty, cursor: nil)]
    for _ in 0..<420 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds); cmds = [] }
    let b = world.body(of: id)!
    func crossings() -> Int {
        var n = 0
        for i in 0..<b.vertexCount {
            let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
            var j = i + 3
            while j < b.vertexCount {
                if b.nextVertex[j] != i && Swift.min(abs(i - j), b.vertexCount - abs(i - j)) > 2 {
                    let b1 = b.positions[j], b2 = b.positions[b.nextVertex[j]]
                    let ri = b.regionOfVertex[i], rj = b.regionOfVertex[j]
                    let bothThroat = ri >= 0 && rj >= 0 && b.regions[ri].isThroat && b.regions[rj].isThroat
                    if !bothThroat && segmentsCross(a1, a2, b1, b2) { n += 1 }
                }
                j += 1
            }
        }
        return n
    }
    print("形状\(shapeName)")
    if CommandLine.arguments.contains("--throattrace") {
        // 喉道区逐帧追踪：施加压差、目标λ、实际λ（判断分支跳变）
        let puffTarget = CommandLine.arguments.firstIndex(of: "--puffs").flatMap { $0 + 1 < CommandLine.arguments.count ? Int(CommandLine.arguments[$0 + 1]) : nil } ?? 5
        for _ in 0..<puffTarget {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<45 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        }
        let throats = b.regions.indices.filter { b.regions[$0].isThroat }
        print("喉道区 " + throats.map { "r\($0)(\(b.regions[$0].name)) 锚λ=\(String(format: "%.2f", b.regions[$0].branchLambda ?? 0))" }.joined(separator: "  "))
        print("帧\t最大速度\t" + throats.map { "r\($0)压差/目标λ/实际λ" }.joined(separator: "\t"))
        for f in 0..<90 {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            var line = String(format: "%d\t%.3f", f, b.maxSpeed())
            for ti in throats {
                let r = b.regions[ti]
                let aT = Swift.max(r.targetArea ?? r.deflatedArea, r.deflatedArea)
                let lamT = (aT / Swift.max(r.deflatedArea, 1e-12)).squareRoot()
                let lamNow = (r.area / Swift.max(r.deflatedArea, 1e-12)).squareRoot()
                line += String(format: "\t%.0f/%.2f/%.2f", r.imposedPressure, lamT, lamNow)
            }
            print(line)
        }
        return
    }
    print("充气次数\t气量\t静置后最大速度\t峰值\t动能\t自交\t最快顶点\t接触候选")
    for k in 0...puffs {
        if k > 0 {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                           commands: [.inflate(id: id, mode: .once, cursor: nil)])
        }
        var peak = 0.0
        var cand = 0
        for _ in 0..<180 {
            snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            peak = Swift.max(peak, b.maxSpeed())
            cand = Swift.max(cand, world.debugCandidateCount)
        }
        var fi = 0
        for i in 0..<b.vertexCount where b.velocities[i].length > b.velocities[fi].length { fi = i }
        let fr = b.regionOfVertex[fi]
        let lam = b.edgeLambdas()
        print(String(format: "%d\t%.0f%%\t%.3f\t%.3f\t%.3e\t%d\t顶点%d(%@) λ=%.2f\t候选%d", k,
                     snap.balloons[0].fillRatio * 100, b.maxSpeed(), peak, b.kineticEnergy(), crossings(),
                     fi, fr >= 0 ? b.regions[fr].name : "无", lam[fi], cand))
    }
}

/// 抛掷（需求方2026-09-16：惯性运动出现路径修正、突然减速或随机改向）。
/// 拖着气球横向快速移动后松手，记录松手后质心速度的大小与方向。
func throwDiagnostics(shapeName: String, puffs: Int) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    // --withwindows：屏幕上放几个窗口（需求方2026-09-16：有窗口时抛掷路径异常，无窗口时正常）
    var windows: [WindowObstacle] = []
    if CommandLine.arguments.contains("--withwindows") {
        for (k, r) in [BoardRect(x: 1.0, y: 2.0, width: 3.0, height: 2.0),
                       BoardRect(x: 7.0, y: 6.0, width: 4.0, height: 3.0),
                       BoardRect(x: 2.0, y: 13.0, width: 5.0, height: 2.5)].enumerated() {
            windows.append(WindowObstacle(id: 100 + k, frame: r, previousFrame: nil, velocity: .zero,
                                          layer: .normal, cornerRadius: 0.0012))
        }
    }
    // --pathwindow：把一个窗口正好放在抛掷路径上。球从(4,10)向+x飞，上面那三个窗口全在路径之外，
    // 包围盒不重叠，`windowCoverage`返回nil，退避与drift一条也不触发，因此之前测出来与无窗口逐位相同。
    if CommandLine.arguments.contains("--pathwindow") {
        windows.append(WindowObstacle(id: 200, frame: BoardRect(x: 5.6, y: 9.4, width: 2.2, height: 2.0),
                                      previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012))
    }
    // --coverwindow：一条盖住整条抛掷路径的窗口。球在静置阶段就被盖住而退避（层级离开normal），
    // 用户随后抓起它抛出——`grabBegin`把层级提到.front但**保留退避状态**，于是松手后
    // `endFrame`每帧都走退避分支：`driftOutOfCover`平移位置、`limitRetreatSpeed`夹速度。
    // 退避层不与普通层窗口碰撞，所以不会弹开，能干净地量出「路径修正」。
    if CommandLine.arguments.contains("--coverwindow") {
        windows.append(WindowObstacle(id: 201, frame: BoardRect(x: 3.2, y: 9.2, width: 4.4, height: 1.8),
                                      previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012))
    }
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: windows)
    var spawn: [WorldCommand] = []
    if shapeName != "round" {
        let assets = loadAllAssets()
        spawn.append(contentsOf: assets.map { .registerMesh($0) })
    }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: shapeName) ?? .round, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    world.translate(id: id, by: Vector2(x: 4, y: 10) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    var cmds: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: .toEmpty, cursor: nil)]
    for _ in 0..<420 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds); cmds = [] }
    for _ in 0..<puffs {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.inflate(id: id, mode: .once, cursor: nil)])
        for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    }
    let b = world.body(of: id)!
    // 抓住质心附近的点，横向甩0.5 s
    var point = b.centroid
    var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point)]
    for _ in 0..<30 {
        point = point + Vector2(x: 0.05, y: 0)
        commands.append(.grabMove(worldPoint: point))
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        commands = []
    }
    snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.grabEnd])
    print("形状\(shapeName) 充气\(puffs)次（气量\(Int(snap.balloons[0].fillRatio * 100))%）")
    print("t_s\t质心速度_m每s\t方向_deg\t本段速度变化%\t本段方向变化_deg\t质心x_m\t质心y_m\t层级")
    var prevSpeed = Double.nan, prevAngle = Double.nan
    var maxTurn = 0.0, maxDrop = 0.0
    for k in 1...16 {
        for _ in 0..<15 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        var vsum = Vector2.zero, msum = 0.0
        for i in 0..<b.vertexCount { vsum += b.velocities[i] * b.masses[i]; msum += b.masses[i] }
        let vc = msum > 0 ? vsum * (1.0 / msum) : .zero
        let speed = vc.length
        let ang = atan2(vc.y, vc.x) * 180.0 / Double.pi
        let dS = prevSpeed.isNaN || prevSpeed <= 0 ? 0 : (speed - prevSpeed) / prevSpeed * 100
        var dA = prevAngle.isNaN ? 0 : ang - prevAngle
        while dA > 180 { dA -= 360 }
        while dA < -180 { dA += 360 }
        prevSpeed = speed; prevAngle = ang
        if k > 1 { maxTurn = Swift.max(maxTurn, abs(dA)); maxDrop = Swift.max(maxDrop, -dS) }
        let c = b.centroid
        print(String(format: "%.2f\t%.4f\t%.1f\t%+.1f\t%+.1f\t%.3f\t%.3f\t%@",
                     Double(k) * 0.25, speed, ang, dS, dA, c.x, c.y, "\(snap.balloons[0].layer)"))
    }
    print(String(format: "汇总：最大单段方向变化%.1f deg，最大单段掉速%.1f%%", maxTurn, maxDrop))
}

/// 有窗口时的抛掷路径（需求方2026-09-16「有窗口时抛掷路径异常」，队列第2项）。
///
/// 复现条件要对：退避靠「拥挤」触发（`windowLayerCrowding() > 1`），需要窗口把屏幕盖到
/// 只剩不足「最大一只气球标准面积的两倍」；遮盖那条还要求同时压到`squeezeThreshold`，
/// 自由飞行的球压不到，所以在大画布上放几个小窗口是测不出来的。
/// 这里用真实屏幕尺寸加一个近乎铺满的窗口：球先因拥挤退避，再被抓起抛出，
/// 松手后`endFrame`每帧走退避分支（`driftOutOfCover`平移位置、`limitRetreatSpeed`夹速度）。
func throwCrowdDiagnostics(shapeName: String) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    var s = PhysicsSettings()
    s.surfaceGestureStyle = diagnosticGestureStyle
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 5))
    // 盖住屏幕96%：3.489 m²的画布留不到0.146 m²（round标准面积0.073的两倍），拥挤判据成立
    let window = WindowObstacle(id: 300, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.45),
                                previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display],
                                     windows: CommandLine.arguments.contains("--nowindow") ? [] : [window])
    var spawn: [WorldCommand] = []
    if shapeName != "round" { spawn.append(contentsOf: loadAllAssets().map { .registerMesh($0) }) }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: shapeName) ?? .round, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    var cmds: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: .toStandard, cursor: nil)]
    for _ in 0..<240 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds); cmds = [] }
    world.translate(id: id, by: Vector2(x: 0.45, y: 0.75) - world.body(of: id)!.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    print("形状\(shapeName) 气量\(Int(snap.balloons[0].fillRatio * 100))% 抛掷前层级\(snap.balloons[0].layer) 退避成因\(world.debugRetreatReason(of: id))")
    let b = world.body(of: id)!
    // 抓住质心，以1.2 m/s向+x甩0.5 s后松手
    var point = b.centroid
    var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point)]
    for _ in 0..<30 {
        point = point + Vector2(x: 0.02, y: 0)
        commands.append(.grabMove(worldPoint: point))
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        commands = []
    }
    snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.grabEnd])
    print("t_s\t质心速度_m每s\t方向_deg\t本段速度变化%\t本段方向变化_deg\t质心x_m\t质心y_m\t层级")
    var prevSpeed = Double.nan, prevAngle = Double.nan
    var maxTurn = 0.0, maxDrop = 0.0, releaseSpeed = 0.0
    for k in 1...12 {
        for _ in 0..<15 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        var vsum = Vector2.zero, msum = 0.0
        for i in 0..<b.vertexCount { vsum += b.velocities[i] * b.masses[i]; msum += b.masses[i] }
        let vc = msum > 0 ? vsum * (1.0 / msum) : .zero
        let speed = vc.length
        if k == 1 { releaseSpeed = speed }
        let ang = atan2(vc.y, vc.x) * 180.0 / Double.pi
        let dS = prevSpeed.isNaN || prevSpeed <= 0 ? 0 : (speed - prevSpeed) / prevSpeed * 100
        var dA = prevAngle.isNaN ? 0 : ang - prevAngle
        while dA > 180 { dA -= 360 }
        while dA < -180 { dA += 360 }
        prevSpeed = speed; prevAngle = ang
        if k > 1 { maxTurn = Swift.max(maxTurn, abs(dA)); maxDrop = Swift.max(maxDrop, -dS) }
        let c = b.centroid
        print(String(format: "%.2f\t%.4f\t%.1f\t%+.1f\t%+.1f\t%.3f\t%.3f\t%@",
                     Double(k) * 0.25, speed, ang, dS, dA, c.x, c.y, "\(snap.balloons[0].layer)"))
    }
    print(String(format: "汇总：松手0.25 s速度%.4f m/s，最大单段方向变化%.1f deg，最大单段掉速%.1f%%",
                 releaseSpeed, maxTurn, maxDrop))
}

/// 窗口缓慢挤压（需求方2026-09-16：窗口推着气球跑而不让它变形，空间不足时整体抖动）。
/// 气球贴着左边界，窗口从右侧缓慢推进；报告沿挤压轴的宽度、质心、残余速度与层级。
func windowSqueezeDiagnostics(speed: Double, seconds: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    settings.gravity = 0
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 11))
    let shapeName = CommandLine.arguments.firstIndex(of: "--shape")
        .flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil } ?? "round"
    var spawn: [WorldCommand] = []
    if shapeName != "round" {
        let assets = loadAllAssets()
        spawn.append(contentsOf: assets.map { .registerMesh($0) })
    }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: shapeName) ?? .round, color: .ice, count: 1))
    let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
    let id = snap.balloons.last!.id
    let b = world.body(of: id)!
    // 贴到左边界
    world.translate(id: id, by: Vector2(x: 0.28, y: 0.75) - b.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
    let width0 = b.boundingBox.width
    print("形状\(shapeName)  窗口推进\(String(format: "%.0f", speed * 1000)) mm/s，初始宽度\(String(format: "%.0f", width0 * 1000)) mm")
    print("t_s\t宽度比\t质心x_mm\t间隙_mm\t最大顶点速度\t质心速度\t最快顶点\t接触\t退避成因")
    let frames = Int(seconds * 60)
    // 从气球右沿再往右10 cm处起推，免得空跑几十秒
    var windowX = b.boundingBox.maxX + 0.10
    for f in 0..<frames {
        windowX -= speed / 60.0
        let win = WindowObstacle(id: 5, frame: BoardRect(x: windowX, y: display.frame.minY,
                                                         width: display.frame.maxX - windowX + 0.5,
                                                         height: display.frame.height),
                                 previousFrame: nil, velocity: Vector2(x: -speed, y: 0), layer: .normal, cornerRadius: 0.0012)
        let obstacles = ObstacleSnapshot(timestamp: Double(f) / 60.0, displays: [display], windows: [win])
        snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        if CommandLine.arguments.contains("--hotspot"), f >= frames - 40 {
            var fi = 0
            for i in 0..<b.vertexCount where b.velocities[i].length > b.velocities[fi].length { fi = i }
            let r = b.regionOfVertex[fi]
            let v = b.velocities[fi]
            print(String(format: "帧%d 顶点%d(%@) v=(%.2f, %.2f) |v|=%.2f  λ=%.2f",
                         f, fi, r >= 0 ? b.regions[r].name : "无", v.x, v.y, v.length,
                         b.edgeLambdas()[fi]))
            continue
        }
        guard (f + 1) % 15 == 0 else { continue }
        let box = b.boundingBox
        let gap = windowX - display.frame.minX
        var vsum = Vector2.zero, msum = 0.0
        for i in 0..<b.vertexCount { vsum += b.velocities[i] * b.masses[i]; msum += b.masses[i] }
        let vc = msum > 0 ? vsum * (1.0 / msum) : .zero
        var fi = 0
        for i in 0..<b.vertexCount where b.velocities[i].length > b.velocities[fi].length { fi = i }
        let info = world.debugContactInfo(of: id)
        print(String(format: "%.2f\t%.3f\t%.0f\t%.0f\t%.3f\t%.3f\t顶点%d\t接触%d%@\t%@",
                     Double(f + 1) / 60.0, box.width / width0, b.centroid.x * 1000,
                     gap * 1000, b.maxSpeed(), vc.length, fi,
                     info.count, info.pinched ? "(夹住)" : "",
                     world.debugRetreatReason(of: id)))
    }
}

/// 两球接触（需求方2026-09-16：两只气球一旦接触就互相小幅弹开）。
/// 甲球以给定速度匀速靠近静止的乙球，报告间距、相对速度与接触数。
func centerVel(_ body: SoftBalloon) -> Vector2 {
    var v = Vector2.zero, m = 0.0
    for i in 0..<body.vertexCount { v += body.velocities[i] * body.masses[i]; m += body.masses[i] }
    return m > 0 ? v * (1.0 / m) : .zero
}

func twoBallDiagnostics(approach: Double, seconds: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 3))
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    settings.gravity = 0
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 5))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
    while snap.balloons.count < 2 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let a = snap.balloons[0].id, b = snap.balloons[1].id
    let bodyA = world.body(of: a)!, bodyB = world.body(of: b)!
    world.translate(id: a, by: Vector2(x: 1.2, y: 1.5) - bodyA.centroid)
    world.translate(id: b, by: Vector2(x: 1.2 + bodyA.boundingBox.width + 0.05, y: 1.5) - bodyB.centroid)
    world.setVelocity(of: a, .zero)
    world.setVelocity(of: b, .zero)
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    // 甲球匀速靠近
    world.setVelocity(of: a, Vector2(x: approach, y: 0))
    print(String(format: "两球接近速度%.0f mm/s", approach * 1000))
    print("t_s\t间距mm\t甲速度\t乙速度\t相对接近速度\t甲最大顶点速度\t乙最大顶点速度")
    let frames = Int(seconds * 60)
    for f in 0..<frames {
        // 每帧把甲球的整体速度补回设定值，免得空气阻力先把它停住（我们要看的是接触本身）
        let cur = centerVel(bodyA)
        let delta = Vector2(x: approach, y: 0) - cur
        for i in 0..<bodyA.vertexCount { bodyA.setVertex(i, velocity: bodyA.velocities[i] + delta) }
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        guard (f + 1) % 10 == 0 else { continue }
        // 两球轮廓之间的最短距离
        var gap = Double.infinity
        for i in 0..<bodyA.vertexCount {
            let p = bodyA.positions[i]
            for j in 0..<bodyB.vertexCount {
                gap = Swift.min(gap, p.distance(to: bodyB.positions[j]))
            }
        }
        let va = centerVel(bodyA), vb = centerVel(bodyB)
        print(String(format: "%.2f\t%.1f\t%+.3f\t%+.3f\t%+.3f\t%.3f\t%.3f",
                     Double(f + 1) / 60.0, gap * 1000, va.x, vb.x, (va - vb).x,
                     bodyA.maxSpeed(), bodyB.maxSpeed()))
    }
}

/// 堆叠持续接触（需求方2026-09-16澄清：不是单次回弹，而是**反复持续**抖动）。
/// 若干只球在重力下堆到底边，静置后逐秒报告残余运动。
func pileJitterDiagnostics(count: Int, seconds: Double, softness: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    if softness >= 0 { settings.softness = softness }
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.addBalloon(shape: .round, color: .ice, count: count)])
    while snap.balloons.count < count { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let ids = snap.balloons.map { $0.id }
    // 排成一排放到底边上方，让它们自己落下去挤在一起
    for (k, id) in ids.enumerated() {
        guard let body = world.body(of: id) else { continue }
        let x = 0.5 + Double(k % 4) * 0.28
        let y = 0.35 + Double(k / 4) * 0.30
        world.translate(id: id, by: Vector2(x: x, y: y) - body.centroid)
        world.setVelocity(of: id, .zero)
    }
    print(String(format: "%d只球，柔软程度%.0f，重力%.2f m/s²", count, softness >= 0 ? softness : 50,
                 settings.gravity))
    print("t_s\t最大顶点速度\t总动能\t质心最大速度\t接触对数")
    let frames = Int(seconds * 60)
    for f in 0..<frames {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        guard (f + 1) % 60 == 0 else { continue }
        var maxV = 0.0, ke = 0.0, maxCenter = 0.0, pairs = 0
        for id in ids {
            guard let body = world.body(of: id) else { continue }
            maxV = Swift.max(maxV, body.maxSpeed())
            ke += body.kineticEnergy()
            maxCenter = Swift.max(maxCenter, centerVel(body).length)
            pairs += world.debugContactInfo(of: id).count
        }
        print(String(format: "%.0f\t%.4f\t%.3e\t%.4f\t%d", Double(f + 1) / 60.0, maxV, ke, maxCenter, pairs))
    }
}

/// 「永远在一起」（需求方2026-09-16：deflated bunny 与 standard donut 绑定后，bunny把donut吸过去、二者一起抖）。
func sharedKnotDiagnostics() {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 6, height: 5))
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    settings.gravity = 0
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 4))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var spawn: [WorldCommand] = loadAllAssets().map { .registerMesh($0) }
    spawn.append(.addBalloon(shape: .bunny, color: .ice, count: 1))
    spawn.append(.addBalloon(shape: .donut, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.count < 2 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let bun = snap.balloons[0].id, don = snap.balloons[1].id
    let bBun = world.body(of: bun)!, bDon = world.body(of: don)!
    world.translate(id: bun, by: Vector2(x: 1.6, y: 2.5) - bBun.centroid)
    world.translate(id: don, by: Vector2(x: 4.2, y: 2.5) - bDon.centroid)
    world.setVelocity(of: bun, .zero)
    world.setVelocity(of: don, .zero)
    // bunny放空、donut保持标准
    var cmds: [WorldCommand] = [.tieNozzle(id: bun), .tieNozzle(id: don), .inflate(id: bun, mode: .toEmpty, cursor: nil)]
    for _ in 0..<420 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds); cmds = [] }
    func knotMass(_ b: SoftBalloon) -> Double {
        guard let nz = b.nozzle else { return 0 }
        return b.masses[nz.knotA] + b.masses[nz.knotB]
    }
    func totalMass(_ b: SoftBalloon) -> Double {
        var m = 0.0
        for i in 0..<b.vertexCount { m += b.masses[i] }
        return m
    }
    print(String(format: "绑定前：bunny气量%.0f%% 结点质量%.3e 总质量%.3e；donut气量%.0f%% 结点质量%.3e 总质量%.3e",
                 snap.balloons[0].fillRatio * 100, knotMass(bBun), totalMass(bBun),
                 snap.balloons[1].fillRatio * 100, knotMass(bDon), totalMass(bDon)))
    let startBun = bBun.centroid, startDon = bDon.centroid
    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.bindForever(ids: [bun, don])])
    print("t_s\tbunny移动mm\tdonut移动mm\tbunny最大速度\tdonut最大速度\t结点间距mm")
    for f in 0..<600 {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        guard (f + 1) % 60 == 0 else { continue }
        let nzB = bBun.nozzle!, nzD = bDon.nozzle!
        let kb = (bBun.positions[nzB.knotA] + bBun.positions[nzB.knotB]) * 0.5
        let kd = (bDon.positions[nzD.knotA] + bDon.positions[nzD.knotB]) * 0.5
        print(String(format: "%.0f\t%.0f\t%.0f\t%.3f\t%.3f\t%.1f", Double(f + 1) / 60.0,
                     bBun.centroid.distance(to: startBun) * 1000,
                     bDon.centroid.distance(to: startDon) * 1000,
                     bBun.maxSpeed(), bDon.maxSpeed(), kb.distance(to: kd) * 1000))
    }
}

/// notes专项（需求方多轮反馈：一旦受外力就两腔交错并自行滚动；气嘴还会向右收缩）。
/// 用**弹簧抓取**（与产品一致）在屏幕内来回拖，逐秒报告腔间自交、转角与气嘴区形态。
func notesDiagnostics(shapeName: String, seconds: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    settings.gravity = 0
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var spawn: [WorldCommand] = loadAllAssets().map { .registerMesh($0) }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: shapeName) ?? .notes, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    let b = world.body(of: id)!
    world.translate(id: id, by: Vector2(x: 1.15, y: 0.75) - b.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    func bodyCrossings() -> Int {
        var n = 0
        for i in 0..<b.vertexCount {
            let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
            var j = i + 3
            while j < b.vertexCount {
                let ring = Swift.min(abs(i - j), b.vertexCount - abs(i - j))
                if ring > 3 {
                    let ri = b.regionOfVertex[i], rj = b.regionOfVertex[j]
                    let nozzle = (ri >= 0 && b.regions[ri].name == "nozzle") || (rj >= 0 && b.regions[rj].name == "nozzle")
                    if !nozzle && segmentsCross(a1, a2, b.positions[j], b.positions[b.nextVertex[j]]) { n += 1 }
                }
                j += 1
            }
        }
        return n
    }
    let nz = b.nozzle!
    let base0 = b.positions[nz.knotA].distance(to: b.positions[nz.lipA])
    var baseAngle = 0.0
    do {
        let v = b.positions[nz.lipA] - b.positions[nz.knotA]
        baseAngle = atan2(v.y, v.x)
    }
    // 抓住质心附近，沿一个来回的路径拖
    var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: b.centroid)]
    print("形状\(shapeName)（弹簧抓取，来回拖拽）")
    print("t_s\t腔间自交\t转角_deg\t气嘴长度比\t气嘴朝向变化_deg\t最大顶点速度")
    let frames = Int(seconds * 60)
    let start = b.centroid
    for f in 0..<frames {
        let phase = Double(f) / 60.0
        let target = start + Vector2(x: 0.35 * sin(phase * 1.6), y: 0.22 * sin(phase * 2.3))
        commands.append(.grabMove(worldPoint: target))
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        commands = []
        guard (f + 1) % 60 == 0 else { continue }
        let v = b.positions[nz.lipA] - b.positions[nz.knotA]
        var da = atan2(v.y, v.x) - baseAngle
        while da > .pi { da -= 2 * .pi }
        while da < -.pi { da += 2 * .pi }
        print(String(format: "%.0f\t%d\t%.1f\t%.3f\t%+.1f\t%.3f", Double(f + 1) / 60.0,
                     bodyCrossings(), 0.0,
                     b.positions[nz.knotA].distance(to: b.positions[nz.lipA]) / Swift.max(base0, 1e-9),
                     da * 180.0 / Double.pi, b.maxSpeed()))
    }
}

func runPressHarness() {
    parseCommonOptions()
    if CommandLine.arguments.contains(where: { $0 == "--windowsqueeze" || $0.hasPrefix("--windowsqueeze=") }) {
        let v = optionValue("--windowsqueeze") ?? 30
        windowSqueezeDiagnostics(speed: v / 1000.0, seconds: 8)
        return
    }
    if CommandLine.arguments.contains(where: { $0 == "--twoball" || $0.hasPrefix("--twoball=") }) {
        let v = optionValue("--twoball") ?? 80
        twoBallDiagnostics(approach: v / 1000.0, seconds: 6)
        return
    }
    if CommandLine.arguments.contains(where: { $0 == "--pilejitter" || $0.hasPrefix("--pilejitter=") }) {
        let n = Int(optionValue("--pilejitter") ?? 6)
        let soft = optionValue("--softness") ?? -1
        pileJitterDiagnostics(count: n, seconds: 12, softness: soft)
        return
    }
    if CommandLine.arguments.contains("--notespinch") {
        let argv = CommandLine.arguments
        let name = argv.firstIndex(of: "--notespinch").flatMap { $0 + 1 < argv.count && !argv[$0 + 1].hasPrefix("--") ? argv[$0 + 1] : nil } ?? "notes"
        let secs = argv.firstIndex(of: "--seconds").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 8
        let force = argv.firstIndex(of: "--force").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 20
        notesPinchDiagnostics(shapeName: name, seconds: secs, newtons: force)
        return
    }
    if CommandLine.arguments.contains("--notes") {
        let argv = CommandLine.arguments
        let name = argv.firstIndex(of: "--notes").flatMap { $0 + 1 < argv.count && !argv[$0 + 1].hasPrefix("--") ? argv[$0 + 1] : nil } ?? "notes"
        notesDiagnostics(shapeName: name, seconds: 10)
        return
    }
    if CommandLine.arguments.contains("--sharedknot") {
        sharedKnotDiagnostics()
        return
    }
    if CommandLine.arguments.contains("--throwcrowd") {
        let argv = CommandLine.arguments
        let name = argv.firstIndex(of: "--throwcrowd").flatMap { $0 + 1 < argv.count && !argv[$0 + 1].hasPrefix("--") ? argv[$0 + 1] : nil } ?? "round"
        throwCrowdDiagnostics(shapeName: name)
        return
    }
    if CommandLine.arguments.contains("--throwtest") {
        let argv = CommandLine.arguments
        let name = argv.firstIndex(of: "--throwtest").flatMap { $0 + 1 < argv.count && !argv[$0 + 1].hasPrefix("--") ? argv[$0 + 1] : nil } ?? "round"
        let n = argv.firstIndex(of: "--puffs").flatMap { $0 + 1 < argv.count ? Int(argv[$0 + 1]) : nil } ?? 2
        throwDiagnostics(shapeName: name, puffs: n)
        return
    }
    if CommandLine.arguments.contains("--inflatejitter") {
        let argv = CommandLine.arguments
        let name = argv.firstIndex(of: "--inflatejitter").flatMap { $0 + 1 < argv.count && !argv[$0 + 1].hasPrefix("--") ? argv[$0 + 1] : nil } ?? "notes"
        let n = argv.firstIndex(of: "--puffs").flatMap { $0 + 1 < argv.count ? Int(argv[$0 + 1]) : nil } ?? 8
        inflateJitterDiagnostics(shapeName: name, puffs: n)
        return
    }
    if CommandLine.arguments.contains("--eardrag") {
        let argv = CommandLine.arguments
        let name = argv.firstIndex(of: "--eardrag").flatMap { $0 + 1 < argv.count && !argv[$0 + 1].hasPrefix("--") ? argv[$0 + 1] : nil } ?? "bunny"
        let t = argv.firstIndex(of: "--travel").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 0.12
        earDragDiagnostics(shapeName: name, travel: t, seconds: 1.5)
        return
    }
    if CommandLine.arguments.contains("--deflatetrace") {
        let argv = CommandLine.arguments
        let name = argv.firstIndex(of: "--deflatetrace").flatMap { $0 + 1 < argv.count && !argv[$0 + 1].hasPrefix("--") ? argv[$0 + 1] : nil } ?? "donut"
        let n = argv.firstIndex(of: "--deflate").flatMap { $0 + 1 < argv.count ? Int(argv[$0 + 1]) : nil } ?? 25
        deflateTraceDiagnostics(shapeName: name, deflations: n)
        return
    }
    if CommandLine.arguments.contains("--dragedge") {
        let argv = CommandLine.arguments
        let o = argv.firstIndex(of: "--dragedge").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 0.3
        if argv.contains("--nobrake") { PhysicsWorld.dragBrakeEnabled = false }
        dragEdgeDiagnostics(overshoot: o)
        return
    }
    if CommandLine.arguments.contains("--pressdrag") {
        let argv = CommandLine.arguments
        let f = argv.firstIndex(of: "--pressdrag").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 5
        let d = argv.firstIndex(of: "--deflate").flatMap { $0 + 1 < argv.count ? Int(argv[$0 + 1]) : nil } ?? 0
        pressDragDiagnostics(newtons: f, deflations: d, travel: 0.4, seconds: 1.5)
        return
    }
    if CommandLine.arguments.contains("--spawnhealth") {
        let argv = CommandLine.arguments
        let name = argv.firstIndex(of: "--spawnhealth").flatMap { $0 + 1 < argv.count ? argv[$0 + 1] : nil } ?? "notes"
        spawnHealthDiagnostics(shapeName: name)
        return
    }
    if CommandLine.arguments.contains("--coverspawn") {
        let argv = CommandLine.arguments
        let cov = argv.firstIndex(of: "--coverspawn").flatMap { $0 + 1 < argv.count && !argv[$0 + 1].hasPrefix("--") ? Double(argv[$0 + 1]) : nil } ?? 0.90
        let n = argv.firstIndex(of: "--count").flatMap { $0 + 1 < argv.count ? Int(argv[$0 + 1]) : nil } ?? 20
        let race = argv.firstIndex(of: "--race").flatMap { $0 + 1 < argv.count ? Int(argv[$0 + 1]) : nil } ?? 0
        coverSpawnDiagnostics(count: n, coverage: cov, raceFrames: race)
        return
    }
    if CommandLine.arguments.contains("--coverage") {
        let argv = CommandLine.arguments
        let cov = argv.firstIndex(of: "--coverage").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 1.0
        let n = argv.firstIndex(of: "--count").flatMap { $0 + 1 < argv.count ? Int(argv[$0 + 1]) : nil } ?? 6
        windowCoverageDiagnostics(count: n, coverage: cov)
        return
    }
    if CommandLine.arguments.contains("--densepack") {
        _ = 0
        let argv = CommandLine.arguments
        let n = argv.firstIndex(of: "--densepack").flatMap { $0 + 1 < argv.count ? Int(argv[$0 + 1]) : nil } ?? 20
        let w = argv.firstIndex(of: "--windows").flatMap { $0 + 1 < argv.count ? Int(argv[$0 + 1]) : nil } ?? 0
        densePackDiagnostics(count: n, windowCount: w, useAssets: argv.contains("--assets"))
        return
    }
    if CommandLine.arguments.contains("--dragfollow") {
        let argv = CommandLine.arguments
        let f = argv.firstIndex(of: "--dragfollow").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 7.5
        dragFollowDiagnostics(newtons: f, travel: 0.3, seconds: 1.0)
        return
    }
    if CommandLine.arguments.contains("--slip") {
        let argv = CommandLine.arguments
        let f = argv.firstIndex(of: "--slip").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 7.5
        slipDiagnostics(newtons: f)
        return
    }
    if CommandLine.arguments.contains("--wall") {
        let argv = CommandLine.arguments
        if let k = argv.firstIndex(of: "--scale"), k + 1 < argv.count, let v = Double(argv[k + 1]) { PhysicsWorld.membraneBendingScale = v }
        wallContactScenario()
        return
    }
    if CommandLine.arguments.contains("--squeeze") {
        let argv = CommandLine.arguments
        if let k = argv.firstIndex(of: "--scale"), k + 1 < argv.count, let v = Double(argv[k + 1]) { PhysicsWorld.membraneBendingScale = v }
        squeezeScenario()
        return
    }
    if CommandLine.arguments.contains("--keyframes") {
        let argv = CommandLine.arguments
        if let k = argv.firstIndex(of: "--scale"), k + 1 < argv.count, let v = Double(argv[k + 1]) { PhysicsWorld.membraneBendingScale = v }
        for s in ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie"] { keyframeDeviation(shapeName: s) }
        return
    }
    if CommandLine.arguments.contains("--cycle") {
        let argv = CommandLine.arguments
        if let k = argv.firstIndex(of: "--scale"), k + 1 < argv.count, let v = Double(argv[k + 1]) { PhysicsWorld.membraneBendingScale = v }
        if let k = argv.firstIndex(of: "--iters"), k + 1 < argv.count, let v = Int(argv[k + 1]) { PhysicsWorld.membraneIterations = v }
        if let k = argv.firstIndex(of: "--transport"), k + 1 < argv.count, let v = Double(argv[k + 1]) { PhysicsWorld.membraneTransport = v }
        let name = argv.firstIndex(of: "--cycle").flatMap { $0 + 1 < argv.count && !argv[$0 + 1].hasPrefix("--") ? argv[$0 + 1] : nil } ?? "bunny"
        inflateCycle(shapeName: name)
        return
    }
    if CommandLine.arguments.contains("--bounce") {
        let argv = CommandLine.arguments
        if let k = argv.firstIndex(of: "--scale"), k + 1 < argv.count, let v = Double(argv[k + 1]) { PhysicsWorld.membraneBendingScale = v }
        bounceScenario()
        return
    }
    if CommandLine.arguments.contains("--stiffness") {
        let argv = CommandLine.arguments
        if let k = argv.firstIndex(of: "--transport"), k + 1 < argv.count, let v = Double(argv[k + 1]) { PhysicsWorld.membraneTransport = v }
        if let k = argv.firstIndex(of: "--iters"), k + 1 < argv.count, let v = Int(argv[k + 1]) { PhysicsWorld.membraneIterations = v }
        if let k = argv.firstIndex(of: "--scale"), k + 1 < argv.count, let v = Double(argv[k + 1]) { PhysicsWorld.membraneBendingScale = v }
        stiffnessCurve(depths: [0.002, 0.005, 0.01, 0.02, 0.03])
        return
    }
    if CommandLine.arguments.contains("--profile") {
        let argv = CommandLine.arguments
        let f = argv.firstIndex(of: "--profile").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 0.08
        pressProfile(newtons: f)
        return
    }
    if CommandLine.arguments.contains("--trace") {
        let argv = CommandLine.arguments
        let sc = argv.firstIndex(of: "--scale").flatMap { $0 + 1 < argv.count ? Double(argv[$0 + 1]) : nil } ?? 1.0
        let name = argv.firstIndex(of: "--shape").flatMap { $0 + 1 < argv.count ? argv[$0 + 1] : nil } ?? "round"
        bendingTrace(scale: sc, shapeName: name, useAsset: argv.contains("--asset"))
        return
    }
    if CommandLine.arguments.contains("--diag") {
        let argv = CommandLine.arguments
        let name = argv.firstIndex(of: "--shape").flatMap { $0 + 1 < argv.count ? argv[$0 + 1] : nil } ?? "round"
        bendingDiagnostics(shapeName: name, useAsset: argv.contains("--asset"))
        return
    }
    let argv = Array(CommandLine.arguments)
    if let k = argv.firstIndex(of: "--scale"), k + 1 < argv.count, let v = Double(argv[k + 1]) {
        PhysicsWorld.membraneBendingScale = v
    }
    if let k = argv.firstIndex(of: "--iters"), k + 1 < argv.count, let v = Int(argv[k + 1]) {
        PhysicsWorld.membraneIterations = v
    }
    if let k = argv.firstIndex(of: "--relax"), k + 1 < argv.count, let v = Double(argv[k + 1]) {
        PhysicsWorld.membraneRelax = v
    }
    if argv.contains("--quasi") { quasiStatic = true }
    if argv.contains("--verbose") { verbose = true }
    if argv.contains("--big") { bigBoard = true }
    if argv.contains("--grab") { withGrab = true }
    if let k = argv.firstIndex(of: "--bodydamp"), k + 1 < argv.count, let v = Double(argv[k + 1]) { bodyDamp = v }
    if argv.contains("--implicit") { PhysicsWorld.membraneSolver = .implicit }
    if argv.contains("--implicit-area") { PhysicsWorld.membraneSolver = .implicitArea }
    if let k = argv.firstIndex(of: "--maxstride"), k + 1 < argv.count, let v = Int(argv[k + 1]) {
        PhysicsWorld.implicitMaxStride = v
    }
    if let k = argv.firstIndex(of: "--state"), k + 1 < argv.count { inflateState = argv[k + 1] }
    if let k = argv.firstIndex(of: "--damp"), k + 1 < argv.count, let v = Double(argv[k + 1]) { damp = v }
    if argv.contains("--nofade") { noFade = true }
    if argv.contains("--nodamp") { noDamp = true }
    if let k = argv.firstIndex(of: "--hand"), k + 1 < argv.count, let v = Double(argv[k + 1]) { handMass = v }
    if let k = argv.firstIndex(of: "--transport"), k + 1 < argv.count, let v = Double(argv[k + 1]) {
        PhysicsWorld.membraneTransport = v
    }
    if let k = argv.firstIndex(of: "--cap"), k + 1 < argv.count, let v = Double(argv[k + 1]) {
        PhysicsWorld.maxBendingCorrection = v
    }
    if let k = argv.firstIndex(of: "--strides"), k + 1 < argv.count {
        SoftBalloon.bendingStrideOverride = argv[k + 1].split(separator: ",").compactMap { Int($0) }
    }
    if argv.contains("--idle") {
        print("scale\tmax_speed\tarea_ratio\tmax_lambda\tdrift_mm")
        for sc in [0.0, 0.01, 0.05, 0.1, 0.3, 1.0] {
            PhysicsWorld.membraneBendingScale = sc
            let r = idleCheck()
            print(String(format: "%.3f\t%.4f\t%.4f\t%.3f\t%.3f", sc, r.maxSpeed, r.areaRatio, r.maxLambda, r.drift * 1000))
        }
        return
    }
    let skip = Set(["--scale", "--iters", "--relax", "--strides", "--transport", "--cap", "--hand", "--damp", "--state", "--bodydamp", "--maxstride"])
    var args: [String] = []
    var i = 1
    while i < argv.count {
        if skip.contains(argv[i]) { i += 2; continue }
        if !argv[i].hasPrefix("--") { args.append(argv[i]) }
        i += 1
    }
    let forces: [Double] = args.isEmpty ? [0.02, 0.08, 0.2, 1.0, 5.0, 20.0, 50.0] : args.compactMap { Double($0) }
    let pull = CommandLine.arguments.contains("--pull")
    print("force_N\tindent_mm\tcm漂移_mm\t面积/标准\t角速度_rad每s\tmax_lambda")
    for f in forces {
        let r = pressMeasure(newtons: f, mode: pull ? .pull : .press)
        print(String(format: "%.4f\t%.2f\t%.2f\t%.4f\t%.2f\t%.3f",
                     f, r.depth * 1000, r.drift * 1000, r.areaRatio, r.maxSpeed, r.maxLambda))
    }
}

if CommandLine.arguments.contains("--c2fixoff") { ContactSolver.selfGoalGapBound = false }
// a4 第二轮 A/B（只读现有 static，不新增旗子）：
// --ccdring N   ContactSolver.selfCCDMinRing（V1=8 保持决策204 参数，V2=4 让 CCD／带符号判定／兜底夹持
//               覆盖到屏障覆盖的全部环距）
// --goalfrac X  ContactSolver.selfGoalGapFraction（接触间距在目标间距 g 里占的份额，默认 1.0）
// --gapfloor X  ContactSolver.selfContactGapFloor（rSpacing 的下限兼近端起步值，默认 0 即球间胶囊半径
//               3 mm；给 0.00054117715158862284 就是两层乳胶厚度那一档，即 a5 之前的默认口径 X）
if let i = CommandLine.arguments.firstIndex(of: "--ccdring"), i + 1 < CommandLine.arguments.count,
   let v = Int(CommandLine.arguments[i + 1]) { ContactSolver.selfCCDMinRing = v }
if let i = CommandLine.arguments.firstIndex(of: "--goalfrac"), i + 1 < CommandLine.arguments.count,
   let v = Double(CommandLine.arguments[i + 1]) { ContactSolver.selfGoalGapFraction = v }
if let i = CommandLine.arguments.firstIndex(of: "--gapfloor"), i + 1 < CommandLine.arguments.count,
   let v = Double(CommandLine.arguments[i + 1]) { ContactSolver.selfContactGapFloor = v }
runPressHarness()

// MARK: - 出生在被窗口盖满的屏幕上（决策164）

/// 复现需求方2026-09-17报的「启动时几乎占满的显示器上，随机位置刷出的气球高速闪烁」。
/// 窗口先在场（`race`为0）或前若干帧窗口表为空（模拟`WindowTracker`第一份快照还没到）。
/// 用法：`press --coverspawn [覆盖率] [--count N] [--race F]`
func coverSpawnDiagnostics(count: Int, coverage: Double, raceFrames: Int) {
    PhysicsWorld.diagnosticRetreatCountsEnabled = true
    PhysicsWorld.diagnosticRetreatCounts.removeAll()
    PhysicsWorld.diagnosticWorstDeficit = 0
    guard let asset = loadMeshAsset("round"), let shapeID = BalloonShape(rawValue: asset.shape) else {
        print("缺少round资产"); return
    }
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.maxBalloonCount = count + 4
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 9))
    // 13.6英寸1:8等效区域，与密排试验同口径
    let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)
    let side = coverage.squareRoot()
    let w = board.width * side, h = board.height * side
    let window = WindowObstacle(id: 1, frame: BoardRect(x: (board.width - w) / 2, y: (board.height - h) / 2,
                                                        width: w, height: h),
                                velocity: .zero, layer: .normal, cornerRadius: 0.01)
    let displays = [DisplayRegion(id: 1, frame: board)]
    func obstacles(_ frame: Int) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: Double(frame) / 60.0, displays: displays,
                         windows: frame < raceFrames ? [] : [window])
    }
    let dt = 1.0 / 60.0
    var commands: [WorldCommand] = [.registerMesh(asset),
                                    .addBalloon(shape: shapeID, color: .ice, count: count)]
    var snapshot = world.step(realElapsed: dt, obstacles: obstacles(0), commands: commands)
    commands = []
    // 出生穿透：每只球的包围盒与窗口的重叠深度
    func penetration(_ b: BalloonSnapshot) -> Double {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for v in b.vertices {
            minX = min(minX, Double(v.x)); maxX = max(maxX, Double(v.x))
            minY = min(minY, Double(v.y)); maxY = max(maxY, Double(v.y))
        }
        let ox = min(maxX, window.frame.maxX) - max(minX, window.frame.minX)
        let oy = min(maxY, window.frame.maxY) - max(minY, window.frame.minY)
        return ox > 0 && oy > 0 ? min(ox, oy) * 1000 : 0
    }
    var previous: [BalloonID: SIMD2<Float>] = [:]
    var worstPenetration = 0.0, worstStep = 0.0, worstSpeed = 0.0, worstAreaLoss = 0.0
    var stuckInNormal = 0
    for f in 1...600 {
        snapshot = world.step(realElapsed: dt, obstacles: obstacles(f), commands: commands)
        for b in snapshot.balloons {
            if f <= max(raceFrames, 1) + count { worstPenetration = max(worstPenetration, penetration(b)) }
            if let p = previous[b.id] {
                let dx = Double(b.centroid.x - p.x), dy = Double(b.centroid.y - p.y)
                worstStep = max(worstStep, (dx * dx + dy * dy).squareRoot() * 1000)
            }
            previous[b.id] = b.centroid
            var vmax = 0.0
            if let body = world.body(of: b.id) {
                for v in body.velocities { vmax = max(vmax, v.length) }
            }
            worstSpeed = max(worstSpeed, vmax)
        }
    }
    for b in snapshot.balloons {
        if b.layer == .normal { stuckInNormal += 1 }
        if let body = world.body(of: b.id) {
            var area = 0.0, std = 0.0
            for r in body.regions where !r.isThroat { area += r.area; std += r.standardArea }
            if std > 1e-9 { worstAreaLoss = max(worstAreaLoss, 1 - area / std) }
        }
    }
    let counts = PhysicsWorld.diagnosticRetreatCounts.sorted { $0.key < $1.key }
        .map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    print("  判据计数：\(counts)  过程中见过的最大亏空\(Int(PhysicsWorld.diagnosticWorstDeficit * 100))%")
    print(String(format: "覆盖%.2f 只数%d 竞态%d帧：出生穿透最深%.1f mm，单帧质心位移最大%.1f mm，顶点速度峰值%.2f m/s，末态仍在普通层%d只，末态最大面积亏空%.0f%%",
                 coverage, count, raceFrames, worstPenetration, worstStep, worstSpeed, stuckInNormal, worstAreaLoss * 100))
}

// MARK: - notes：外力把两个腔体推到一起（决策170）

/// 需求方2026-09-17：「只要有外力把左右两个腔体推／拉到一起，就还是会交错叠加，然后开始自动旋转。」
/// 决策145 用的是弹簧抓取拖动，那个场景已经干净；这里复现的是**集中外力把两腔挤到一起**。
/// 做法：在最左侧的球皮上按压，方向朝向质心，把左腔推向右腔，逐秒报告腔间自交与角速度。
/// 用法：`press --notespinch [形状] [--seconds N] [--force N]`
func notesPinchDiagnostics(shapeName: String, seconds: Double, newtons: Double) {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    var settings = PhysicsSettings()
    settings.surfaceGestureStyle = diagnosticGestureStyle
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    // 默认保留重力（产品默认）：Q48 的能量审计已经表明，很多接触类现象**需要一个持续压住的外力**
    // 才会出现，零重力场景答的是另一个问题。`--nogravity`可关。
    if CommandLine.arguments.contains("--nogravity") { settings.gravity = 0 }
    settings.surfaceForceNewtons = newtons
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    var spawn: [WorldCommand] = loadAllAssets().map { .registerMesh($0) }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: shapeName) ?? .notes, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    guard let body = world.body(of: id) else { print("没建出气球"); return }
    world.translate(id: id, by: Vector2(x: 1.15, y: 0.75) - body.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }

    /// 腔间自交：两条**不属于同一个腔**的边相交
    func chamberCrossings() -> Int {
        guard let b = world.body(of: id) else { return 0 }
        var regionOf = [Int](repeating: -1, count: b.vertexCount)
        for (ri, r) in b.regions.enumerated() where !r.isThroat {
            for v in r.vertexIDs where v < regionOf.count { regionOf[v] = ri }
        }
        // 边界边：用每个区域自己的顶点环走不出全局环，改用「同一环上相邻」——
        // `nextVertex`是`SoftBalloon`内部的，诊断这边按区域顶点表近似：
        // 腔的顶点表本身就是沿轮廓连续的一段，取它的相邻对即可
        var edges: [(Int, Int)] = []
        for r in b.regions where !r.isThroat {
            let ids = r.vertexIDs
            guard ids.count >= 2 else { continue }
            for k in 0..<(ids.count - 1) { edges.append((ids[k], ids[k + 1])) }
        }
        var n = 0
        for i in 0..<edges.count {
            for j in (i + 1)..<edges.count {
                let (a0, a1) = edges[i], (b0, b1) = edges[j]
                if a0 == b0 || a0 == b1 || a1 == b0 || a1 == b1 { continue }
                let ra = regionOf[a0], rb = regionOf[b0]
                if ra < 0 || rb < 0 || ra == rb { continue }
                if PolygonMath.segmentsIntersect(b.positions[a0], b.positions[a1], b.positions[b0], b.positions[b1]) { n += 1 }
            }
        }
        return n
    }

    func angularSpeed() -> Double {
        guard let b = world.body(of: id) else { return 0 }
        var m = 0.0, com = Vector2.zero
        for i in 0..<b.vertexCount { m += b.masses[i]; com += b.positions[i] * b.masses[i] }
        guard m > 1e-12 else { return 0 }
        com *= 1.0 / m
        let vc = b.centerVelocity
        var l = 0.0, inertia = 0.0
        for i in 0..<b.vertexCount {
            let r = b.positions[i] - com
            let rel = b.velocities[i] - vc
            l += b.masses[i] * (r.x * rel.y - r.y * rel.x)
            inertia += b.masses[i] * r.lengthSquared
        }
        return inertia > 1e-12 ? l / inertia : 0
    }

    /// 角动量与转动惯量分开报：ω = L / I，ω变大既可能是L被注入，也可能只是形状变紧、I变小。
    func angularMomentumAndInertia() -> (l: Double, i: Double) {
        guard let b = world.body(of: id) else { return (0, 0) }
        var m = 0.0, com = Vector2.zero
        for k in 0..<b.vertexCount { m += b.masses[k]; com += b.positions[k] * b.masses[k] }
        guard m > 1e-12 else { return (0, 0) }
        com *= 1.0 / m
        let vc = b.centerVelocity
        var l = 0.0, inertia = 0.0
        for k in 0..<b.vertexCount {
            let r = b.positions[k] - com
            let rel = b.velocities[k] - vc
            l += b.masses[k] * (r.x * rel.y - r.y * rel.x)
            inertia += b.masses[k] * r.lengthSquared
        }
        return (l, inertia)
    }

    // 最左侧顶点上按压，方向朝质心，把左腔推向右腔
    guard let b0 = world.body(of: id) else { return }
    var com = Vector2.zero
    var mTot = 0.0
    for i in 0..<b0.vertexCount { mTot += b0.masses[i]; com += b0.positions[i] * b0.masses[i] }
    com *= 1.0 / max(mTot, 1e-12)
    var leftmost = 0
    for i in 0..<b0.vertexCount where b0.positions[i].x < b0.positions[leftmost].x { leftmost = i }
    let anchor = b0.positions[leftmost]

    // `--whip`：改用产品同款的**弹簧抓取**大幅甩动（需求方2026-09-17：
    // 「导致交错的外力可能比较大，但仍然是鼠标左键拖拽就能造成的程度」）。
    // 决策145 当年只在屏幕内「来回拖」，幅度与速度都不够，所以没复现出来。
    let whip = CommandLine.arguments.contains("--whip")
    let corner = CommandLine.arguments.contains("--corner")
    let amplitude = CommandLine.arguments.firstIndex(of: "--amp")
        .flatMap { $0 + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[$0 + 1]) : nil } ?? 0.45
    let period = CommandLine.arguments.firstIndex(of: "--period")
        .flatMap { $0 + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[$0 + 1]) : nil } ?? 0.7
    if whip {
        print(String(format: "弹簧抓取甩动：幅度%.0f mm，周期%.2f s（峰值光标速度约%.2f m/s）",
                     amplitude * 1000, period, 2 * Double.pi * amplitude / period))
    } else {
        print("力度\(Int(newtons)) N，从最左侧朝质心按压")
    }
    print("t_s\t腔间自交\t角速度rad/s\t角动量L\t\t转动惯量I\t最小腔面积比")
    var commands: [WorldCommand] = (whip || corner)
        ? [.grabBegin(id: id, worldPoint: anchor)]
        : [.surfaceForceBegin(id: id, worldPoint: anchor, mode: .press, boosted: false)]
    let frames = Int(seconds * 60)
    for f in 0..<frames {
        let target: Vector2
        if corner {
            // 抓住一侧，把整只球拖进屏幕角落并顶住：墙把另一侧顶回来，两腔被对夹
            let t = Swift.min(Double(f) / 90.0, 1.0)
            target = anchor + (Vector2(x: 0.02, y: 0.02) - anchor) * t
        } else if whip {
            // 沿「锚点到质心」这条轴来回甩：抓着左腔快速左右拉，右腔甩过来撞上去
            let axis = (com - anchor)
            let len = axis.length
            let dir = len > 1e-9 ? axis * (1.0 / len) : Vector2(x: 1, y: 0)
            let phase = Double(f) / 60.0 / period * 2 * Double.pi
            target = anchor + dir * (amplitude * sin(phase))
        } else {
            // 光标沿「锚点到质心」方向持续推进，模拟用户把两腔挤到一起
            let t = min(Double(f) / Double(frames) * 1.4, 1.0)
            target = anchor + (com - anchor) * (t * 0.55)
        }
        if f > 0 { commands = (whip || corner) ? [.grabMove(worldPoint: target)] : [.surfaceForceMove(worldPoint: target)] }
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        if (f + 1) % 60 == 0, let b = world.body(of: id) {
            var worst = 1.0
            for r in b.regions where !r.isThroat { worst = min(worst, r.area / max(r.standardArea, 1e-9)) }
            let (l, inertia) = angularMomentumAndInertia()
            print(String(format: "%.0f\t%d\t\t%.3f\t\t%.3e\t%.3e\t%.3f",
                         Double(f + 1) / 60.0, chamberCrossings(), angularSpeed(), l, inertia, worst))
        }
    }
    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                   commands: (whip || corner) ? [.grabEnd] : [.surfaceForceEnd])
    // 松手后看它会不会自己转起来
    for k in 0..<Int(5 * 60) {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        if (k + 1) % 60 == 0 {
            let (l, inertia) = angularMomentumAndInertia()
            print(String(format: "松手+%.0f\t%d\t\t%.3f\t\t%.3e\t%.3e",
                         Double(k + 1) / 60.0, chamberCrossings(), angularSpeed(), l, inertia))
        }
    }
}
