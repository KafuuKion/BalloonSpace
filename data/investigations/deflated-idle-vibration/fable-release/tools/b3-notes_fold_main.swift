// b3 只读副本：在 notes_fold_main.swift 基础上只加一行 `--c2fixoff`（关掉 ContactSolver.selfGoalGapBound，
// 回到 A1 改动前的行为），其余一字未改。对抗验证用，不入产品路径。
import Foundation

// notes「贴着屏幕边缘、抓住一瓣往另一瓣掰 → 两瓣交错」的离屏复现与 A/B 工具
// （需求方 2026-09-18 的优先缺陷；出生时的交错已由决策196 修掉，这一条是**运行期抓取**那一路）。
//
// 编译进合并文件后作为 main 运行（见开发指引11节）：
//   python3 scripts/dev/amalgamate.py --harness scripts/dev/notes_fold_main.swift -o <out>/fold.swift
//   swiftc -O <out>/fold.swift -o <out>/fold && <out>/fold --sweep
//
// 为什么要单独一个工具：`press_main --whip`／`--corner` 用的是「沿锚点到质心的轴来回甩」，
// 而需求方的手势是「球被墙挡住、抓住远侧那一瓣径直往近侧那一瓣推」——墙提供反作用力，
// 抓取弹簧的位移全部变成折叠而不是平移。`notes_spawn_main` 那一路的入口是出生挤压，与此无关。
//
// 判据与 `notes_spawn_main.swift` / `press_main.swift` 的 `bodyCrossings` 完全同口径
// （环距>3、排除气嘴区的真相交边对数），也就是 `PhysicsWorld.hasTrueSelfIntersection` 的口径。

// MARK: - 判据

func foldSegmentsCross(_ p1: Vector2, _ p2: Vector2, _ p3: Vector2, _ p4: Vector2) -> Bool {
    PolygonMath.segmentsIntersect(p1, p2, p3, p4)
}

/// 真自交的边对清单（环距>3、排除气嘴区）。
func foldCrossingPairs(_ b: SoftBalloon) -> [(Int, Int)] {
    var out: [(Int, Int)] = []
    let n = b.vertexCount
    for i in 0..<n {
        let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
        var j = i + 3
        while j < n {
            let ring = Swift.min(abs(i - j), n - abs(i - j))
            if ring > 3 {
                let ri = b.regionOfVertex[i], rj = b.regionOfVertex[j]
                let nozzle = (ri >= 0 && b.regions[ri].name == "nozzle") || (rj >= 0 && b.regions[rj].name == "nozzle")
                if !nozzle && foldSegmentsCross(a1, a2, b.positions[j], b.positions[b.nextVertex[j]]) {
                    out.append((i, j))
                }
            }
            j += 1
        }
    }
    return out
}

/// 一对交叉边的「穿透深度」：交叉时一条边的两个端点必然分居另一条边所在直线两侧，
/// 越过去较浅的那个端点到直线的距离就是把它推回去所需的最小位移。两个方向取较小者。
func foldCrossDepth(_ b: SoftBalloon, _ i: Int, _ j: Int) -> Double {
    func depth(_ p0: Vector2, _ p1: Vector2, _ q0: Vector2, _ q1: Vector2) -> Double {
        let ab = q1 - q0
        let len = ab.length
        if len < 1e-12 { return 0 }
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let s0 = (p0 - q0).dot(nrm), s1 = (p1 - q0).dot(nrm)
        return Swift.min(Swift.abs(s0), Swift.abs(s1))
    }
    let a0 = b.positions[i], a1 = b.positions[b.nextVertex[i]]
    let c0 = b.positions[j], c1 = b.positions[b.nextVertex[j]]
    return Swift.min(depth(a0, a1, c0, c1), depth(c0, c1, a0, a1))
}

func foldMaxCrossDepth(_ b: SoftBalloon, _ pairs: [(Int, Int)]) -> Double {
    var worst = 0.0
    for (i, j) in pairs { worst = Swift.max(worst, foldCrossDepth(b, i, j)) }
    return worst
}

func foldSpin(_ b: SoftBalloon) -> Double {
    var mTotal = 0.0, com = Vector2.zero
    for i in 0..<b.vertexCount { mTotal += b.masses[i]; com += b.positions[i] * b.masses[i] }
    guard mTotal > 1e-12 else { return 0 }
    com *= 1.0 / mTotal
    var vc = Vector2.zero
    for i in 0..<b.vertexCount { vc += b.velocities[i] * b.masses[i] }
    vc *= 1.0 / mTotal
    var angular = 0.0, inertia = 0.0
    for i in 0..<b.vertexCount {
        let r = b.positions[i] - com
        let rel = b.velocities[i] - vc
        angular += b.masses[i] * (r.x * rel.y - r.y * rel.x)
        inertia += b.masses[i] * r.lengthSquared
    }
    return inertia > 1e-12 ? angular / inertia : 0
}

func foldAreaRatio(_ b: SoftBalloon) -> Double {
    var a = 0.0, std = 0.0
    for r in b.regions where !r.isThroat { a += r.area; std += r.standardArea }
    return std > 1e-12 ? a / std : 0
}

/// notes 的两个音符头顶点区间（与 `notes_spawn_main.swift` 同一套写死编号）。
let foldLeftHead = 77...91
let foldRightHead = 27...41

// MARK: - 场景

let foldDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

func foldLoadAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    var out: [BalloonMeshAsset] = []
    for name in names.sorted() where name.hasSuffix(".balloonmesh") {
        if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
           let asset = try? BalloonMeshAsset.load(data) { out.append(asset) }
    }
    return out
}

struct FoldOptions {
    var shape = "notes"
    /// 气球贴哪一面墙；`none` 是「自由空间」对照（决策145 说正常拖拽下干净）。
    var wall = "left"
    /// 光标速度 m/s（需求方鼠标量级 0.3 到 1.5）。
    var speed = 0.9
    /// 光标位移 m（需求方量级 0.10 到 0.30）。
    var amp = 0.20
    /// 推到位之后保持的帧数：看交错会不会自解。
    var hold = 120
    var every = 1
    var quiet = false
    var gravity = 0.0
    var settle = 180
    /// 抓住哪一瓣：`far` 是离墙远的那一瓣（默认，墙给反作用力），`near` 反之。
    var grabSide = "far"
    var untangle = true
    var selfCollision = true
    var ccd = true
    var fade = true
    /// 候选丙默认**关**（与产品默认一致），`--rigid` 打开。
    var rigidFallback = false
    var dump = false
    var csv = false
}

func foldParse() -> FoldOptions {
    var o = FoldOptions()
    let a = CommandLine.arguments
    func val(_ k: String) -> String? {
        if let i = a.firstIndex(of: k), i + 1 < a.count { return a[i + 1] }
        for s in a where s.hasPrefix(k + "=") { return String(s.dropFirst(k.count + 1)) }
        return nil
    }
    if let v = val("--shape") { o.shape = v }
    if let v = val("--wall") { o.wall = v }
    if let v = val("--speed"), let d = Double(v) { o.speed = d }
    if let v = val("--amp"), let d = Double(v) { o.amp = d }
    if let v = val("--hold"), let n = Int(v) { o.hold = n }
    if let v = val("--every"), let n = Int(v) { o.every = n }
    if let v = val("--gravity"), let d = Double(v) { o.gravity = d }
    if let v = val("--settle"), let n = Int(v) { o.settle = n }
    if let v = val("--grabside") { o.grabSide = v }
    if a.contains("--quiet") { o.quiet = true }
    if a.contains("--nountangle") { o.untangle = false }
    if a.contains("--noself") { o.selfCollision = false }
    if a.contains("--noccd") { o.ccd = false }
    if a.contains("--nofade") { o.fade = false }
    if a.contains("--norigid") { o.rigidFallback = false }
    if a.contains("--rigid") { o.rigidFallback = true }
    if a.contains("--dump") { o.dump = true }
    if a.contains("--csv") { o.csv = true }
    // 抓取力衰减的触发口径与底线（2026-09-18 夜，需求方反馈第 6、17 条的修法 A/B）
    if let v = val("--gate") { ContactSolver.grabFadeGate = v }
    if let v = val("--gapfloor"), let d = Double(v) { ContactSolver.grabFadeGapFloor = d }
    if a.contains("--nodirfade") { ContactSolver.grabFadeDirectional = false }
    if a.contains("--dirfade") { ContactSolver.grabFadeDirectional = true }
    if let v = val("--fadefloor"), let d = Double(v) { ContactSolver.grabPenetrationFadeFloor = d }
    if a.contains("--nogoalwidth") { SoftBalloon.deflatedGoalWidthEnabled = false }
    if a.contains("--noslackfade") { SoftBalloon.riskWidthSlackFade = false }
    return o
}

struct FoldResult {
    var firstCrossFrame = -1
    var firstCrossPairs = 0
    var peakPairs = 0
    var tailPairs = 0.0
    var peakDepth = 0.0
    var tailDepth = 0.0
    var peakForce = 0.0
    var peakSubstepStep = 0.0
    var peakUntangle = 0
    var minBrake = 1.0
    var peakSpin = 0.0
    var followError = 0.0
    var tailArea = 1.0
    /// 首次交错那一帧，交叉的边对里有多少对**在本帧候选表里**（i→j 或 j→i 任一方向）。
    var firstCrossInCandidates = -1
    var firstCrossRing = -1
    var firstCrossGapMM = -1.0
}

/// 一次「贴墙掰折」跑批。
func foldRun(_ o: FoldOptions) -> FoldResult {
    var s = PhysicsSettings()
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = o.gravity
    PhysicsWorld.selfCollisionUntangle = o.untangle
    ContactSolver.diagnosticSelfCollision = o.selfCollision ? nil : false
    ContactSolver.diagnosticCounters = true
    ContactSolver.selfCCDEnabled = o.ccd
    ContactSolver.grabPenetrationFade = o.fade
    SoftBalloon.foldRigidFallbackEnabled = o.rigidFallback

    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [foldDisplay], windows: [])
    var spawn: [WorldCommand] = foldLoadAssets().map { .registerMesh($0) }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: o.shape) ?? .notes, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    guard let body = world.body(of: id) else { return FoldResult() }

    // 1. 摆位：把包围盒贴到指定的墙上（`none` 放屏幕正中做自由空间对照）
    let f = foldDisplay.frame
    let box0 = body.boundingBox
    var center = f.center
    switch o.wall {
    case "left":   center.x = f.minX + box0.width / 2
    case "right":  center.x = f.maxX - box0.width / 2
    case "bottom": center.y = f.minY + box0.height / 2
    case "top":    center.y = f.maxY - box0.height / 2
    default: break
    }
    world.translate(id: id, by: center - body.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<o.settle { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }

    guard let b0 = world.body(of: id) else { return FoldResult() }
    // 2. 两瓣的头心；`near` 是靠墙那一瓣
    func headCenter(_ range: ClosedRange<Int>) -> Vector2 {
        var c = Vector2.zero
        for i in range { c += b0.positions[i] }
        return c * (1.0 / Double(range.count))
    }
    let lc = headCenter(foldLeftHead), rc = headCenter(foldRightHead)
    // 墙的内法向：指向屏幕内部
    let wallDir: Vector2
    switch o.wall {
    case "left":   wallDir = Vector2(x: 1, y: 0)
    case "right":  wallDir = Vector2(x: -1, y: 0)
    case "bottom": wallDir = Vector2(x: 0, y: 1)
    case "top":    wallDir = Vector2(x: 0, y: -1)
    default:       wallDir = Vector2(x: 1, y: 0)
    }
    // 靠墙那一瓣＝沿墙内法向坐标较小的那个头（`none` 时按左瓣算，保持确定性）
    let leftIsNear = lc.dot(wallDir) <= rc.dot(wallDir)
    var nearC = leftIsNear ? lc : rc
    var farRange = leftIsNear ? foldRightHead : foldLeftHead
    if o.grabSide == "near" {
        nearC = leftIsNear ? rc : lc
        farRange = leftIsNear ? foldLeftHead : foldRightHead
    }
    // 3. 抓点：远侧那一瓣上离近侧头心最远的顶点（＝这一瓣的外缘，用户抓得最顺手的地方）
    var grabV = farRange.lowerBound
    for i in farRange where b0.positions[i].distance(to: nearC) > b0.positions[grabV].distance(to: nearC) {
        grabV = i
    }
    let grabPoint = b0.positions[grabV]
    let dir = (nearC - grabPoint).normalized(or: Vector2(x: 1, y: 0))

    // 4. 复刻一份锚（与 `PhysicsWorld.grabBegin` 同一构造），用来在探针侧量抓取合力
    let anchor = SoftAnchor.make(balloon: b0, worldPoint: grabPoint)
    var totalMass = 0.0
    for i in 0..<b0.vertexCount { totalMass += b0.masses[i] }
    let omega = PhysicsWorld.grabAngularFrequency
    let kSpring = omega * omega * totalMass
    let cDamp = 2.0 * PhysicsWorld.grabDampingRatio * omega * totalMass
    let brakeLimit = Swift.max(s.surfaceForceMaxDepthFraction, 0.05)

    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.grabBegin(id: id, worldPoint: grabPoint)])

    let dt = 1.0 / 60.0
    let pushFrames = Swift.max(Int((o.amp / Swift.max(o.speed, 1e-6)) * 60.0.rounded()), 1)
    let totalFrames = pushFrames + o.hold
    var r = FoldResult()
    if !o.quiet && !o.csv {
        print(String(format: "形状%@ 墙%@ 光标%.2f m/s×%.0f mm（推%d帧，保持%d帧） 抓顶点%d 方向(%.2f,%.2f)",
                     o.shape, o.wall, o.speed, o.amp * 1000, pushFrames, o.hold, grabV, dir.x, dir.y))
        print("帧\t交错对\t穿透mm\t抓取力N\t子步位移mm\t解缠命中\t自碰候选\t环距挡掉\t刹车\t跟随误差mm\t面积比\tω")
    }
    var target = grabPoint
    var prevPositions = b0.positions
    for frame in 0..<totalFrames {
        if frame < pushFrames { target = target + dir * (o.speed * dt) }
        ContactSolver.diagnosticSelfCandidates = 0
        ContactSolver.diagnosticUntangleHits = 0
        ContactSolver.diagnosticRingBlocked = 0
        _ = world.step(realElapsed: dt, obstacles: obstacles, commands: [.grabMove(worldPoint: target)])
        guard let b = world.body(of: id) else { break }
        // 抓取合力（复刻 `applyGrabSpring` 的公式；锚是子步开始那一份，与产品路径同源）
        var p = Vector2.zero, v = Vector2.zero
        for i in 0..<b.vertexCount where anchor.weights[i] != 0 {
            p += b.positions[i] * anchor.weights[i]
            v += b.velocities[i] * anchor.weights[i]
        }
        let brake = PhysicsWorld.dragBrakeEnabled ? b.deformationBrake(limit: brakeLimit) : 1.0
        var force = ((target - p) * kSpring - v * cDamp) * brake
        if force.length > PhysicsWorld.grabMaxForce { force = force * (PhysicsWorld.grabMaxForce / force.length) }
        let pairs = foldCrossingPairs(b)
        let depth = foldMaxCrossDepth(b, pairs)
        var maxStep = 0.0
        for i in 0..<b.vertexCount { maxStep = Swift.max(maxStep, b.positions[i].distance(to: prevPositions[i])) }
        prevPositions = b.positions
        let substeps = Swift.max(1, Swift.min(Int((dt / PhysicsWorld.substepDuration).rounded(.up)), PhysicsWorld.maxSubsteps))
        let perSubstep = maxStep / Double(substeps)
        let spin = foldSpin(b)
        if !pairs.isEmpty && r.firstCrossFrame < 0 {
            r.firstCrossFrame = frame
            r.firstCrossPairs = pairs.count
            // 这一对边，接触求解到底有没有为它生成候选？（真因(a)/(c) 的判据）
            let cands = world.debugCandidates
            var inCands = 0
            var ringMin = Int.max
            var gap = Double.infinity
            for (i, j) in pairs {
                let ni = b.nextVertex[i], nj = b.nextVertex[j]
                let hasIJ = cands.contains { c in
                    c.vertexBalloon == c.edgeBalloon && (c.vertex == i || c.vertex == ni) && c.edges.contains(j)
                }
                let hasJI = cands.contains { c in
                    c.vertexBalloon == c.edgeBalloon && (c.vertex == j || c.vertex == nj) && c.edges.contains(i)
                }
                if hasIJ || hasJI { inCands += 1 }
                ringMin = Swift.min(ringMin, b.ringDistance(i, j))
                for (q, e0, e1) in [(b.positions[i], b.positions[j], b.positions[nj]),
                                    (b.positions[ni], b.positions[j], b.positions[nj]),
                                    (b.positions[j], b.positions[i], b.positions[ni]),
                                    (b.positions[nj], b.positions[i], b.positions[ni])] {
                    gap = Swift.min(gap, PolygonMath.closestPoint(on: e0, e1, to: q).distance(to: q))
                }
            }
            r.firstCrossInCandidates = inCands
            r.firstCrossRing = ringMin == Int.max ? -1 : ringMin
            r.firstCrossGapMM = gap.isFinite ? gap * 1000 : -1
        }
        r.peakPairs = Swift.max(r.peakPairs, pairs.count)
        r.peakDepth = Swift.max(r.peakDepth, depth)
        r.peakForce = Swift.max(r.peakForce, force.length)
        r.peakSubstepStep = Swift.max(r.peakSubstepStep, perSubstep)
        r.peakUntangle = Swift.max(r.peakUntangle, ContactSolver.diagnosticUntangleHits)
        r.minBrake = Swift.min(r.minBrake, brake)
        r.peakSpin = Swift.max(r.peakSpin, Swift.abs(spin))
        r.followError = Swift.max(r.followError, (target - p).length)
        if frame >= totalFrames - 60 {
            r.tailPairs += Double(pairs.count) / 60.0
            r.tailDepth = Swift.max(r.tailDepth, depth)
            r.tailArea = foldAreaRatio(b)
        }
        if !o.quiet && !o.csv && (frame + 1) % Swift.max(o.every, 1) == 0 {
            print(String(format: "%d\t%d\t%.1f\t%.3f\t%.2f\t%d\t%d\t%d\t%.3f\t%.1f\t%.3f\t%.3f",
                         frame, pairs.count, depth * 1000, force.length, perSubstep * 1000,
                         ContactSolver.diagnosticUntangleHits, ContactSolver.diagnosticSelfCandidates,
                         ContactSolver.diagnosticRingBlocked, brake, (target - p).length * 1000,
                         foldAreaRatio(b), spin))
        }
        if o.dump && frame == r.firstCrossFrame {
            for (i, j) in pairs {
                FileHandle.standardError.write(Data(String(format: "    交叉 边%d×边%d 环距%d 深度%.2fmm\n",
                    i, j, b.ringDistance(i, j), foldCrossDepth(b, i, j) * 1000).utf8))
            }
        }
    }
    _ = world.step(realElapsed: dt, obstacles: obstacles, commands: [.grabEnd])
    // 收尾：把诊断覆盖恢复成产品默认，免得同一进程内的后续跑批被污染
    ContactSolver.diagnosticSelfCollision = nil
    ContactSolver.diagnosticCounters = false
    PhysicsWorld.selfCollisionUntangle = true
    ContactSolver.selfCCDEnabled = true
    ContactSolver.grabPenetrationFade = true
    SoftBalloon.foldRigidFallbackEnabled = false
    return r
}

// MARK: - 逐阶段（真因(d)：谁把自碰撞的修正顶回去了）

/// 子步内各阶段的交错数：`SoftBalloon.diagnosticStageHook` 把
/// 「1预测+膜 → 2接触后 → 3面积后 → 4边后 → 5形状后 → 6兜底后 → 7附着+再兜底后」全串起来。
/// 自碰撞求解发生在 1 与 2 之间，腔面积／逐边／形状匹配在 2 之后，所以
/// 「2 干净、3 或 5 变脏」就是「内部约束把接触修正顶回去」的直证。
func foldStages(_ o: FoldOptions) {
    var s = PhysicsSettings()
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = o.gravity
    ContactSolver.selfCCDEnabled = o.ccd
    ContactSolver.grabPenetrationFade = o.fade
    ContactSolver.diagnosticCounters = true
    SoftBalloon.foldRigidFallbackEnabled = o.rigidFallback

    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [foldDisplay], windows: [])
    var spawn: [WorldCommand] = foldLoadAssets().map { .registerMesh($0) }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: o.shape) ?? .notes, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    guard let body = world.body(of: id) else { return }
    let f = foldDisplay.frame
    let box0 = body.boundingBox
    var center = f.center
    switch o.wall {
    case "left":   center.x = f.minX + box0.width / 2
    case "right":  center.x = f.maxX - box0.width / 2
    case "bottom": center.y = f.minY + box0.height / 2
    case "top":    center.y = f.maxY - box0.height / 2
    default: break
    }
    world.translate(id: id, by: center - body.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<o.settle { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    guard let b0 = world.body(of: id) else { return }
    func headCenter(_ range: ClosedRange<Int>) -> Vector2 {
        var c = Vector2.zero
        for i in range { c += b0.positions[i] }
        return c * (1.0 / Double(range.count))
    }
    let lc = headCenter(foldLeftHead), rc = headCenter(foldRightHead)
    let wallDir: Vector2
    switch o.wall {
    case "right":  wallDir = Vector2(x: -1, y: 0)
    case "bottom": wallDir = Vector2(x: 0, y: 1)
    case "top":    wallDir = Vector2(x: 0, y: -1)
    default:       wallDir = Vector2(x: 1, y: 0)
    }
    let leftIsNear = lc.dot(wallDir) <= rc.dot(wallDir)
    let nearC = leftIsNear ? lc : rc
    let farRange = leftIsNear ? foldRightHead : foldLeftHead
    var grabV = farRange.lowerBound
    for i in farRange where b0.positions[i].distance(to: nearC) > b0.positions[grabV].distance(to: nearC) { grabV = i }
    let grabPoint = b0.positions[grabV]
    let dir = (nearC - grabPoint).normalized(or: Vector2(x: 1, y: 0))
    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.grabBegin(id: id, worldPoint: grabPoint)])

    // 记录：每次 hook 调用一行（阶段名、交错对数、最小远环间距）
    var log: [(String, Int, Double)] = []
    var why: [String] = []
    SoftBalloon.diagnosticStageHook = { stage, b in
        // 「1预测+膜」这一阶段的位置正是自碰撞求解看到的输入，`previousPositions`正是子步起点。
        // 交错刚在这一阶段冒出来时，逐对复算 CCD 的两条判据，说清它为什么没拦住。
        if stage == "1预测+膜" {
            let pairs = foldCrossingPairs(b)
            for (i, j) in pairs {

                let ni = b.nextVertex[i], nj = b.nextVertex[j]
                let ring = b.ringDistance(i, j)
                let cands = world.debugCandidates.filter { $0.vertexBalloon == $0.edgeBalloon }
                func inCand(_ v: Int, _ e: Int) -> Bool { cands.contains { $0.vertex == v && $0.edges.contains(e) } }
                var line = String(format: "  边%d×边%d 环距%d 候选[%d→%d:%@ %d→%d:%@ %d→%d:%@ %d→%d:%@]",
                                  i, j, ring,
                                  i, j, inCand(i, j) ? "有" : "无", ni, j, inCand(ni, j) ? "有" : "无",
                                  j, i, inCand(j, i) ? "有" : "无", nj, i, inCand(nj, i) ? "有" : "无")
                for (v, e) in [(i, j), (ni, j), (j, i), (nj, i)] {
                    let en = b.nextVertex[e]
                    let sw = ContactSolver.sweptSelfContact(balloon: b, vertex: v, edge0: e, edge1: en, skin: 0.015)
                    let fr = ContactSolver.freshCrossTarget(balloon: b, vertex: v, edge0: e, edge1: en, skin: 0.015)
                    line += String(format: " | %d→边%d 换侧%@ 新交%@", v, e,
                                   sw == nil ? "无" : String(format: "%.1fmm", sw!.separation * 1000),
                                   fr == nil ? "无" : String(format: "%.1fmm", fr!.separation * 1000))
                }
                why.append("  子步\(log.count / 8)" + line)
            }
        }
        let pairs = foldCrossingPairs(b)
        var gap = Double.infinity
        for i in 0..<b.vertexCount {
            for j in 0..<b.vertexCount where b.ringDistance(i, j) >= 12 {
                let d = PolygonMath.closestPoint(on: b.positions[j], b.positions[b.nextVertex[j]], to: b.positions[i])
                    .distance(to: b.positions[i])
                gap = Swift.min(gap, d)
            }
        }
        log.append((stage + (stage == "2接触后" ? "(CCD\(ContactSolver.diagnosticCCDHits))" : ""), pairs.count, gap))
    }
    let dt = 1.0 / 60.0
    let pushFrames = Swift.max(Int((o.amp / Swift.max(o.speed, 1e-6)) * 60.0.rounded()), 1)
    var target = grabPoint
    var firstDirty = -1
    for frame in 0..<(pushFrames + 10) {
        if frame < pushFrames { target = target + dir * (o.speed * dt) }
        log.removeAll(keepingCapacity: true)
        why.removeAll(keepingCapacity: true)
        _ = world.step(realElapsed: dt, obstacles: obstacles, commands: [.grabMove(worldPoint: target)])
        // 每帧一行紧凑串：每个子步 8 个阶段（1预 2接 3面 4边 5形 6兜 7附 7.5夹）的交错对数
        let compact = log.map { $0.1 > 9 ? "+" : String($0.1) }.joined()
        var groups: [String] = []
        var idx = 0
        while idx < compact.count {
            let lo = compact.index(compact.startIndex, offsetBy: idx)
            let hi = compact.index(lo, offsetBy: Swift.min(8, compact.count - idx))
            groups.append(String(compact[lo..<hi]))
            idx += 8
        }
        print("帧\(frame)\t" + groups.joined(separator: " ") + String(format: "\t最小间距%.2fmm", (log.last?.2 ?? 0) * 1000))
        if firstDirty < 0, (log.last?.1 ?? 0) > 0 {
            firstDirty = frame
            for line in why { print(line) }
        }
        if firstDirty >= 0 && frame >= firstDirty + 2 { break }
    }
    SoftBalloon.diagnosticStageHook = nil
    if firstDirty < 0 { print("推完也没有交错") }
    ContactSolver.selfCCDEnabled = true
    ContactSolver.grabPenetrationFade = true
    SoftBalloon.foldRigidFallbackEnabled = false
}

// MARK: - 扫描

func foldSweep(_ base: FoldOptions) {
    let speeds = [0.3, 0.5, 0.75, 1.0, 1.25, 1.5]
    let amps = [0.10, 0.15, 0.20, 0.25, 0.30]
    print("| 墙 | 光标 m/s | 幅度 mm | 首交错帧 | 首帧对数 | 峰对数 | 尾60帧均值 | 峰穿透mm | 尾穿透mm | 峰抓取力N | 峰子步位移mm | 峰解缠 | 最小刹车 |")
    print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for wall in ["left", "none"] {
        for sp in speeds {
            for am in amps {
                var o = base
                o.wall = wall
                o.speed = sp
                o.amp = am
                o.quiet = true
                let r = foldRun(o)
                print(String(format: "| %@ | %.2f | %.0f | %@ | %d | %d | %.2f | %.1f | %.1f | %.3f | %.2f | %d | %.3f |",
                             wall, sp, am * 1000,
                             r.firstCrossFrame < 0 ? "从不" : "\(r.firstCrossFrame)",
                             r.firstCrossPairs, r.peakPairs, r.tailPairs,
                             r.peakDepth * 1000, r.tailDepth * 1000, r.peakForce,
                             r.peakSubstepStep * 1000, r.peakUntangle, r.minBrake))
            }
        }
    }
}

/// 逐形状对照：交错是不是 notes 独有。
func foldShapes(_ base: FoldOptions) {
    print("| 形状 | 墙 | 首交错帧 | 峰对数 | 尾60帧均值 | 峰穿透mm | 尾穿透mm |")
    print("|---|---|---|---|---|---|---|")
    for shape in ["round", "heart", "notes", "treble", "donut", "bunny", "rabbit-cookie"] {
        for wall in ["left", "none"] {
            var o = base
            o.shape = shape
            o.wall = wall
            o.quiet = true
            let r = foldRun(o)
            print(String(format: "| %@ | %@ | %@ | %d | %.2f | %.1f | %.1f |", shape, wall,
                         r.firstCrossFrame < 0 ? "从不" : "\(r.firstCrossFrame)",
                         r.peakPairs, r.tailPairs, r.peakDepth * 1000, r.tailDepth * 1000))
        }
    }
}

/// 候选方案对照：同一组门限点上跑「基线／甲 CCD／乙 衰减／丙 刚体兜底／全开」。
func foldVariants(_ base: FoldOptions, points: [(Double, Double)]) {
    let variants: [(String, (inout FoldOptions) -> Void)] = [
        ("基线（全关）", { o in o.ccd = false; o.fade = false; o.rigidFallback = false }),
        ("甲 CCD", { o in o.ccd = true; o.fade = false; o.rigidFallback = false }),
        ("乙 穿透预测衰减", { o in o.ccd = false; o.fade = true; o.rigidFallback = false }),
        ("丙 刚体兜底", { o in o.ccd = false; o.fade = false; o.rigidFallback = true }),
        ("甲+乙（产品默认）", { o in o.ccd = true; o.fade = true; o.rigidFallback = false }),
        ("甲+乙+丙", { o in o.ccd = true; o.fade = true; o.rigidFallback = true }),
    ]
    print("| 方案 | 墙 | 光标 m/s | 幅度 mm | 首交错帧 | 峰对数 | 尾60帧均值 | 峰穿透mm | 尾穿透mm | 跟随误差mm | 尾面积比 |")
    print("|---|---|---|---|---|---|---|---|---|---|---|")
    for (name, apply) in variants {
        for wall in ["left", "none"] {
            for (sp, am) in points {
                var o = base
                o.wall = wall
                o.speed = sp
                o.amp = am
                o.quiet = true
                apply(&o)
                let r = foldRun(o)
                print(String(format: "| %@ | %@ | %.2f | %.0f | %@ | %d | %.2f | %.1f | %.1f | %.1f | %.3f |",
                             name, wall, sp, am * 1000,
                             r.firstCrossFrame < 0 ? "从不" : "\(r.firstCrossFrame)",
                             r.peakPairs, r.tailPairs, r.peakDepth * 1000, r.tailDepth * 1000,
                             r.followError * 1000, r.tailArea))
            }
        }
    }
}

/// 自由拖拽跟随比（与 `GrabAnchorTests.testDragFollowsTheCursorForEveryShape` 同口径）。
func foldFollowRatio() {
    print("| 形状 | 质心位移 m | 跟随比（光标走0.12 m） |")
    print("|---|---|---|")
    let assets = foldLoadAssets()
    for shapeName in ["round", "heart", "treble", "notes", "donut", "bunny", "rabbit-cookie"] {
        guard let shape = BalloonShape(rawValue: shapeName) else { continue }
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var cmds: [WorldCommand] = assets.map { .registerMesh($0) }
        cmds.append(.addBalloon(shape: shape,
                                color: BalloonColor(key: "t", red: 1, green: 0.8, blue: 0.2, alpha: 0.8,
                                                    material: "crystal", pattern: "none"), count: 1))
        var snap = world.step(realElapsed: dt, obstacles: obstacles, commands: cmds)
        for _ in 0..<180 { snap = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let b0 = snap.balloons.first else { continue }
        let id = b0.id
        var grabPoint = Vector2(x: Double(b0.vertices[0].x), y: Double(b0.vertices[0].y))
        for v in b0.vertices where Double(v.x) > grabPoint.x { grabPoint = Vector2(x: Double(v.x), y: Double(v.y)) }
        let start = Vector2(x: Double(b0.centroid.x), y: Double(b0.centroid.y))
        let span = 0.12
        snap = world.step(realElapsed: dt, obstacles: obstacles, commands: [.grabBegin(id: id, worldPoint: grabPoint)])
        for k in 1...120 {
            let t = Double(k) / 120.0
            snap = world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.grabMove(worldPoint: grabPoint + Vector2(x: span * t, y: 0))])
        }
        guard let b = snap.balloons.first(where: { $0.id == id }) else { continue }
        let moved = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y)) - start
        print(String(format: "| %@ | %.4f | %.3f |", shapeName, moved.length, moved.length / span))
    }
}

// MARK: - 入口

func runFoldHarness() {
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
    let o = foldParse()
    let a = CommandLine.arguments
    if a.contains("--stages") { foldStages(o); return }
    if a.contains("--sweep") { foldSweep(o); return }
    if a.contains("--shapes") { foldShapes(o); return }
    if a.contains("--follow") { foldFollowRatio(); return }
    if a.contains("--variants") {
        // 门限附近与门限之上各取几点
        foldVariants(o, points: [(0.5, 0.20), (0.75, 0.20), (1.0, 0.20), (1.5, 0.20), (1.5, 0.30)])
        return
    }
    let r = foldRun(o)
    print(String(format: "首交错帧%@（%d对） 峰%d对 尾60帧均值%.2f 峰穿透%.1fmm 尾穿透%.1fmm 峰抓取力%.3fN 峰子步位移%.2fmm 峰解缠%d 最小刹车%.3f 跟随误差%.1fmm 峰|ω|%.4f",
                 r.firstCrossFrame < 0 ? "从不" : "\(r.firstCrossFrame)", r.firstCrossPairs,
                 r.peakPairs, r.tailPairs, r.peakDepth * 1000, r.tailDepth * 1000, r.peakForce,
                 r.peakSubstepStep * 1000, r.peakUntangle, r.minBrake, r.followError * 1000, r.peakSpin))
    if r.firstCrossFrame >= 0 {
        print(String(format: "首交错帧诊断：交叉边对中在候选表里的 %d／%d，最小环距%d，最近间距%.2fmm",
                     r.firstCrossInCandidates, r.firstCrossPairs, r.firstCrossRing, r.firstCrossGapMM))
    }
}

runFoldHarness()
