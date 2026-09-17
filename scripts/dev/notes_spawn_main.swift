import Foundation

// notes「出生在窗口里 → 两腔交错叠加 + 自行旋转」的离屏复现与A/B工具（需求方2026-09-17给出的正确复现条件）。
// 编译进合并文件后作为`main`运行（见开发指引11节）：
//   python3 scripts/dev/amalgamate.py --harness scripts/dev/notes_spawn_main.swift -o <out>/notes.swift
//   swiftc -O <out>/notes.swift -o <out>/notes && <out>/notes --scene band
//
// 为什么要单独一个工具：先前的复现都是「稳定之后再施加外力」，那条路径上notes的两腔不穿越；
// 入口在**出生那一刻**，气球生成的位置与窗口重叠，窗口接触在最初几帧把两腔挤到一起。
// 出生位置由`PhysicsWorld.spawnPosition`选，工具只能通过窗口布局间接控制它，所以这里靠
// 「窗口铺满到一个空位都找不到」把出生点逼进窗口（走`leastOverlappingSpawn`兜底）。

// MARK: - 判据

/// notes的两个音符头在资产标准几何里的顶点区间（写死，`Resources/meshes/notes.balloonmesh`实测）。
/// 左头圆心≈(0.117,-0.334)、右头圆心≈(0.300,-0.336)，半径≈0.065与0.072 m；
/// 取「到该圆心距离小于半径+10 mm」的连续顶点段，两段在标准态x向不重叠（左0.076到0.156、右0.262到0.357），
/// 所以「一段的顶点落进另一段围成的多边形」这个判据在静态下必然为0，非0就是真的交错。
let leftHeadRange = 77...91
let rightHeadRange = 27...41

/// 闭合成多边形：顶点链 + 从末端回到起点的弦。弦落在音符头与琴杆的交界处（腰），
/// 不穿过对面那个头，所以闭合多边形就是这个音符头的圆盘。
func headPolygon(_ b: SoftBalloon, _ range: ClosedRange<Int>) -> [Vector2] {
    range.map { b.positions[$0] }
}

func pointInPolygon(_ p: Vector2, _ poly: [Vector2]) -> Bool {
    var inside = false
    var j = poly.count - 1
    for i in 0..<poly.count {
        let a = poly[i], c = poly[j]
        if (a.y > p.y) != (c.y > p.y) {
            let t = (p.y - a.y) / (c.y - a.y)
            if a.x + t * (c.x - a.x) > p.x { inside = !inside }
        }
        j = i
    }
    return inside
}

func segmentsCross(_ p1: Vector2, _ p2: Vector2, _ p3: Vector2, _ p4: Vector2) -> Bool {
    PolygonMath.segmentsIntersect(p1, p2, p3, p4)
}

/// notes轮廓的三个部件（顶点编号写死，`Resources/meshes/notes.balloonmesh`标准几何实测）：
/// 左音符＝左头＋左杆（含气嘴那一段），右音符＝右头＋右杆，连接部＝上下两条横梁。
/// 标准态整条轮廓是简单多边形（本工具`clear`场景实测全轮廓自交0），所以任意两段之间的
/// 「边交叉对数」在静态下必然为0，非0就是真的交错，不需要看观感。
let leftNoteVertices: Set<Int> = Set(72...95).union(Set(0...17))
let rightNoteVertices: Set<Int> = Set(23...56)
let beamVertices: Set<Int> = Set(18...22).union(Set(57...71))

/// 两段顶点链之间真正相交的边对数（只算两端都在各自集合里的边）。
func chainCrossings(_ b: SoftBalloon, _ a: Set<Int>, _ c: Set<Int>) -> Int {
    var n = 0
    for i in 0..<b.vertexCount where a.contains(i) && a.contains(b.nextVertex[i]) {
        let p1 = b.positions[i], p2 = b.positions[b.nextVertex[i]]
        for j in 0..<b.vertexCount where c.contains(j) && c.contains(b.nextVertex[j]) {
            if segmentsCross(p1, p2, b.positions[j], b.positions[b.nextVertex[j]]) { n += 1 }
        }
    }
    return n
}

/// 判据一之a：左头顶点链与右头顶点链之间**真正相交的边对数**。0为不交错。
func headEdgeCrossings(_ b: SoftBalloon) -> Int {
    var n = 0
    for i in leftHeadRange.lowerBound..<leftHeadRange.upperBound {
        let a1 = b.positions[i], a2 = b.positions[i + 1]
        for j in rightHeadRange.lowerBound..<rightHeadRange.upperBound {
            if segmentsCross(a1, a2, b.positions[j], b.positions[j + 1]) { n += 1 }
        }
    }
    return n
}

/// 判据一之b：左音符整体与右音符整体之间的边交叉对数（真正对应需求方说的「两个腔互相穿透」：
/// 实测穿进去的常常是左杆／横梁扎进右头，而不是两个头正面相撞）。
func noteEdgeCrossings(_ b: SoftBalloon) -> Int {
    chainCrossings(b, leftNoteVertices, rightNoteVertices)
}

/// 判据一之c：连接部（横梁）与两个音符之间的边交叉对数。
func beamEdgeCrossings(_ b: SoftBalloon) -> Int {
    chainCrossings(b, beamVertices, leftNoteVertices) + chainCrossings(b, beamVertices, rightNoteVertices)
}

/// 判据二：一个头的顶点落进另一个头多边形内部的个数（两个方向相加）。
func headVerticesInside(_ b: SoftBalloon) -> Int {
    let lp = headPolygon(b, leftHeadRange), rp = headPolygon(b, rightHeadRange)
    var n = 0
    for i in leftHeadRange where pointInPolygon(b.positions[i], rp) { n += 1 }
    for i in rightHeadRange where pointInPolygon(b.positions[i], lp) { n += 1 }
    return n
}

/// 每一对真实交叉的边，两条边之间的最近距离（m）：判「自碰撞候选带宽够不够看见它」。
/// 候选带宽（产品默认）≈胶囊16 mm + 余量15 mm + 速度余量最多50 mm。
func crossingGap(_ b: SoftBalloon, _ i: Int, _ j: Int) -> Double {
    let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
    let b1 = b.positions[j], b2 = b.positions[b.nextVertex[j]]
    var d = Double.infinity
    for (p, q1, q2) in [(a1, b1, b2), (a2, b1, b2)] {
        d = Swift.min(d, PolygonMath.closestPoint(on: q1, q2, to: p).distance(to: p))
    }
    for (p, q1, q2) in [(b1, a1, a2), (b2, a1, a2)] {
        d = Swift.min(d, PolygonMath.closestPoint(on: q1, q2, to: p).distance(to: p))
    }
    return d
}

/// 判据三：整条轮廓的自交边对数（与`press_main.swift`的`bodyCrossings`同一口径：环距>3、排除气嘴区）。
func bodyCrossings(_ b: SoftBalloon) -> Int {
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

/// 自交边对清单（环距>3、排除气嘴区）：报「哪两条边交叉」，用来说清交错落在哪两段轮廓上。
func crossingPairs(_ b: SoftBalloon) -> [(Int, Int)] {
    var out: [(Int, Int)] = []
    for i in 0..<b.vertexCount {
        let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
        var j = i + 3
        while j < b.vertexCount {
            let ring = Swift.min(abs(i - j), b.vertexCount - abs(i - j))
            if ring > 3 {
                let ri = b.regionOfVertex[i], rj = b.regionOfVertex[j]
                let nozzle = (ri >= 0 && b.regions[ri].name == "nozzle") || (rj >= 0 && b.regions[rj].name == "nozzle")
                if !nozzle && segmentsCross(a1, a2, b.positions[j], b.positions[b.nextVertex[j]]) { out.append((i, j)) }
            }
            j += 1
        }
    }
    return out
}

/// 顶点所在的形状部件（按资产标准几何的顶点编号写死）：报自交落在哪两段时用。
func notesPart(_ v: Int) -> String {
    switch v {
    case 0...2, 93...95: return "气嘴区"
    case 3...4, 91...92: return "颈根"
    case 5...17: return "左杆右缘"
    case 18...22: return "横梁下缘"
    case 23...26: return "右头上接"
    case 27...41: return "右头"
    case 42...56: return "右杆右缘"
    case 57...71: return "横梁上缘"
    case 72...76: return "左杆左缘"
    case 77...90: return "左头"
    default: return "左头"
    }
}

/// 本帧末各顶点陷进任一窗口的最大深度（m）。只看`.normal`层窗口，与接触实际处理的口径一致。
func maxWindowPenetration(_ b: SoftBalloon, _ windows: [WindowObstacle]) -> Double {
    var worst = 0.0
    for w in windows where w.layer == .normal {
        let sdf = w.sdf
        for i in 0..<b.vertexCount {
            let (d, _) = sdf.evaluate(b.positions[i])
            if d < 0 { worst = Swift.max(worst, -d) }
        }
    }
    return worst
}

/// 刚体自转角速度（rad/s）：由位置差回算的速度场拟合出的ω，与决策170 的对照量同一口径。
func spinRate(_ b: SoftBalloon) -> Double {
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

func chamberAreaRatio(_ b: SoftBalloon) -> Double {
    var a = 0.0, std = 0.0
    for r in b.regions where !r.isThroat { a += r.area; std += r.standardArea }
    return std > 1e-12 ? a / std : 0
}

// MARK: - 场景

func notesLoadAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    var out: [BalloonMeshAsset] = []
    for name in names.sorted() where name.hasSuffix(".balloonmesh") {
        if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
           let asset = try? BalloonMeshAsset.load(data) { out.append(asset) }
    }
    return out
}

/// 一块2.317×1.506 m的显示器（与`press_main.swift`同一块，13英寸折算）。
let notesDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

/// 窗口布局。`full`是确定性最深挤压（整屏一个窗口，出生点必然在窗口正中）；
/// `band`是需求方描述的「中间一整条横向都是窗口」；`clear`是对照（无窗口）。
func notesWindows(_ scene: String) -> [WindowObstacle] {
    let f = notesDisplay.frame
    switch scene {
    case "clear":
        return []
    case "full":
        return [WindowObstacle(id: 1, frame: f, cornerRadius: 0.004)]
    case "band":
        // 横向一整条：全宽、竖向占中间82%，上下各留约0.135 m——notes包围盒约0.366×0.307 m，
        // 上下两条都塞不进，`spawnPosition`两轮都找不到空位，走`leastOverlappingSpawn`兜底。
        let h = f.height * 0.82
        return [WindowObstacle(id: 1, frame: BoardRect(x: f.minX, y: f.minY + (f.height - h) / 2,
                                                       width: f.width, height: h), cornerRadius: 0.004)]
    case "band60":
        // 同上但只占60%，上下各留0.30 m：这一档放得下气球（0.307 m只差一点），用来看判据的敏感度
        let h = f.height * 0.60
        return [WindowObstacle(id: 1, frame: BoardRect(x: f.minX, y: f.minY + (f.height - h) / 2,
                                                       width: f.width, height: h), cornerRadius: 0.004)]
    case _ where scene.hasPrefix("band:"):
        let frac = Double(scene.dropFirst(5)) ?? 0.82
        let h = f.height * frac
        return [WindowObstacle(id: 1, frame: BoardRect(x: f.minX, y: f.minY + (f.height - h) / 2,
                                                       width: f.width, height: h), cornerRadius: 0.004)]
    case "band95":
        // 只留上下各37 mm：出生点必然深陷窗口，接触在第一帧就全额施加
        let h = f.height * 0.95
        return [WindowObstacle(id: 1, frame: BoardRect(x: f.minX, y: f.minY + (f.height - h) / 2,
                                                       width: f.width, height: h), cornerRadius: 0.004)]
    case _ where scene.hasPrefix("topband:"):
        // 窗口贴着上沿：留白全在下方，用来单独扫「下方留白高度」这一个变量
        let frac = Double(scene.dropFirst(8)) ?? 0.8
        let h = f.height * frac
        return [WindowObstacle(id: 1, frame: BoardRect(x: f.minX, y: f.maxY - h, width: f.width, height: h),
                               cornerRadius: 0.004)]
    case "tiles":
        // 四块常见窗口拼出的高覆盖桌面，中间留一条缝：更接近真实桌面
        return [
            WindowObstacle(id: 1, frame: BoardRect(x: 0.00, y: 0.00, width: 1.10, height: 1.506), cornerRadius: 0.004),
            WindowObstacle(id: 2, frame: BoardRect(x: 1.16, y: 0.00, width: 1.157, height: 1.506), cornerRadius: 0.004),
        ]
    default:
        return []
    }
}

struct NotesOptions {
    var scene = "band"
    var frames = 600
    var seed: UInt64 = 7
    var every = 1
    var transportOnlyNew = true
    var selfCollision = true
    var untangle = true
    var spawnRamp = 0.0      // >0：给「出生时已重叠的窗口」也加同样时长的接触斜坡（模拟决策173 的斜坡对新生球生效）
    var gravity: Double? = nil
    var retreat = true
    var quiet = false
    var dumpFrame = -1
    var margin: Double? = nil        // 候选余量（m）：验「候选带宽够不够覆盖一帧内的接触位移」
    var maxCorrection: Double? = nil // 单子步最大修正（m）
    var minRing: Int? = nil          // 解缠最小环距
    var relax: Double? = nil         // 解缠松弛
    var shape = "notes"              // 对照别的形状：交错是不是notes独有
    var removeAt = -1                // 第几帧撤走全部窗口：验「交错是几何锁死还是求解器锁死」
    var spawnBehind = true           // false＝两段式打分与出生斜坡照做，但不生到后层（隔离第三段的A/B）
    var bornRamp = true              // false＝出生斜坡按旧口径（只认新出现的窗口），隔离第二条改动
}

func notesParse() -> NotesOptions {
    var o = NotesOptions()
    let a = CommandLine.arguments
    func val(_ k: String) -> String? {
        if let i = a.firstIndex(of: k), i + 1 < a.count { return a[i + 1] }
        return nil
    }
    if let v = val("--scene") { o.scene = v }
    if let v = val("--frames"), let n = Int(v) { o.frames = n }
    if let v = val("--seed"), let n = UInt64(v) { o.seed = n }
    if let v = val("--every"), let n = Int(v) { o.every = n }
    if let v = val("--spawn-ramp"), let n = Double(v) { o.spawnRamp = n }
    if let v = val("--gravity"), let n = Double(v) { o.gravity = n }
    if let v = val("--dump"), let n = Int(v) { o.dumpFrame = n }
    if let v = val("--shape") { o.shape = v }
    if let v = val("--remove-window-at"), let n = Int(v) { o.removeAt = n }
    if let v = val("--margin"), let n = Double(v) { o.margin = n }
    if let v = val("--max-correction"), let n = Double(v) { o.maxCorrection = n }
    if let v = val("--min-ring"), let n = Int(v) { o.minRing = n }
    if let v = val("--relax"), let n = Double(v) { o.relax = n }
    if a.contains("--no-transport-new") { o.transportOnlyNew = false }
    if a.contains("--no-self-collision") { o.selfCollision = false }
    if a.contains("--no-untangle") { o.untangle = false }
    if a.contains("--no-retreat") { o.retreat = false }
    if a.contains("--no-spawn-behind") { o.spawnBehind = false }
    if a.contains("--no-born-ramp") { o.bornRamp = false }
    if a.contains("--quiet") { o.quiet = true }
    return o
}

/// 气嘴基线（长度与朝向）：无窗口静置180帧之后的读数，与决策154 的对照口径一致。
func notesNozzleBaseline() -> (length: Double, angle: Double) {
    var s = PhysicsSettings()
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [notesDisplay], windows: [])
    var spawn: [WorldCommand] = notesLoadAssets().map { .registerMesh($0) }
    spawn.append(.addBalloon(shape: .notes, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    let b = world.body(of: id)!
    world.translate(id: id, by: Vector2(x: 1.15, y: 0.75) - b.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let nz = b.nozzle!
    let v = b.positions[nz.lipA] - b.positions[nz.knotA]
    return (b.positions[nz.knotA].distance(to: b.positions[nz.lipA]), atan2(v.y, v.x))
}

func runNotesSpawn() {
    let o = notesParse()
    SoftBalloon.transportOnlyNewPenetration = o.transportOnlyNew
    PhysicsWorld.selfCollisionUntangle = o.untangle
    ContactSolver.diagnosticSelfCollision = o.selfCollision ? nil : false
    ContactSolver.diagnosticCounters = true
    ContactSolver.diagnosticMargin = o.margin
    ContactSolver.diagnosticMaxCorrection = o.maxCorrection
    if let n = o.minRing { PhysicsWorld.untangleMinRing = n }
    if let r = o.relax { PhysicsWorld.untangleRelaxation = r }
    // 出生点两段式的第三段（交接段第十一节）：关掉它即退回「生在普通层的最小重叠处」
    PhysicsWorld.spawnBehindWhenNoRoom = o.spawnBehind
    // 出生斜坡：这些场景里窗口都是「早就在」的，把斜坡时长设成0就等于退回只认新窗口的旧口径
    if !o.bornRamp { PhysicsWorld.newWindowRampSeconds = 0 }

    let base = notesNozzleBaseline()

    var s = PhysicsSettings()
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    if let g = o.gravity { s.gravity = g }
    if !o.retreat {
        s.maxSqueezeSlider = 100
        s.maxAreaDeficitSlider = 100
        s.maxBalloonSqueezeSlider = 100
        s.retreatBehindEnabled = false
        s.retreatFrontEnabled = false
        s.retreatCoverageThreshold = 1.1
    }
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: o.seed))
    // **窗口必须是「早就在那儿」的**：需求方的入口是「窗口早就在，气球新出生」，
    // 不填`previousFrame`的话窗口自己就成了「刚出现的」，那是另一条路（本工具第一版犯过这个错）。
    // 注意口径已经变了：交接段第十一节之后，`windowContactRamp`的起点取
    // 「窗口首次出现」与「气球出生」的较晚者，所以**这里填了`previousFrame`，斜坡照样对新生球生效**。
    // 要退回只认新窗口的旧口径，用 `--no-born-ramp`（它把`newWindowRampSeconds`设成0）。
    let windows = notesWindows(o.scene).map { w -> WindowObstacle in
        var w = w
        w.previousFrame = w.frame   // 与当前矩形相同 → 位移为0，不触发采样间扫掠
        return w
    }
    var obstacles = ObstacleSnapshot(timestamp: 0, displays: [notesDisplay], windows: windows)
    // 出生斜坡A/B 的旧代用品：把窗口伪装成「本帧刚出现」，顺带把斜坡时长改成给定值。
    // 交接段第十一节把真正的改法做进了核心（按气球出生时刻计时），这条开关只剩「改斜坡时长」这一个用处。
    if o.spawnRamp > 0 {
        PhysicsWorld.newWindowRampSeconds = o.spawnRamp
        obstacles.windows = windows.map {
            var w = $0
            w.previousFrame = nil
            return w
        }
    }

    var spawn: [WorldCommand] = notesLoadAssets().map { .registerMesh($0) }
    spawn.append(.addBalloon(shape: BalloonShape(rawValue: o.shape) ?? .notes, color: .ice, count: 1))

    print("场景=\(o.scene) 窗口=\(windows.count) 覆盖=\(String(format: "%.1f%%", coverage(windows) * 100)) " +
          "seed=\(o.seed) transportOnlyNew=\(o.transportOnlyNew) selfCollision=\(o.selfCollision) " +
          "untangle=\(o.untangle) spawnRamp=\(o.spawnRamp) retreat=\(o.retreat) " +
          "spawnBehind=\(o.spawnBehind) bornRamp=\(o.bornRamp) " +
          "margin=\(o.margin.map { String($0) } ?? "默认0.015") maxCorr=\(o.maxCorrection.map { String($0) } ?? "默认0.01") " +
          "minRing=\(PhysicsWorld.untangleMinRing) relax=\(PhysicsWorld.untangleRelaxation)")
    print("气嘴基线：长度\(String(format: "%.4f", base.length)) m 朝向\(String(format: "%.1f", base.angle * 180 / .pi))度")
    print("帧\t头×头\t音符×音符\t横梁×音符\t腔顶点内含\t全轮廓自交\t穿透mm\tL\tω_rad/s\t气嘴长度比\t气嘴朝向Δ度\t腔面积比\t最大顶点速度\t层级\t质心x\t质心y")

    var commands = spawn
    var body: SoftBalloon? = nil
    var firstCrossFrame = -1
    var firstCrossCount = 0
    var firstInsideFrame = -1
    var peakCross = 0, peakInside = 0
    var peakPen = 0.0, peakLen = 0.0, peakAngle = 0.0
    var lastRows: [(Int, Int, Int, Double, Double)] = []
    var spinAccum = 0.0
    var centroidTrack: [Vector2] = []
    var previousPositions: [Vector2] = []
    var peakStep = 0.0
    var step0 = 0.0
    var reportedBox = false
    let dt = 1.0 / 60.0
    let subDt = PhysicsWorld.substepDuration

    for f in 0..<o.frames {
        if o.removeAt >= 0 && f == o.removeAt {
            obstacles = ObstacleSnapshot(timestamp: Double(f) * dt, displays: [notesDisplay], windows: [])
            print("—— 第\(f)帧撤走全部窗口 ——")
        }
        let snap = world.step(realElapsed: dt, obstacles: obstacles, commands: commands)
        commands = []
        if body == nil, let id = snap.balloons.last?.id { body = world.body(of: id) }
        guard let b = body else { continue }
        let cross = headEdgeCrossings(b)
        let noteX = noteEdgeCrossings(b)
        let beamX = beamEdgeCrossings(b)
        let inside = headVerticesInside(b)
        let selfX = bodyCrossings(b)
        let pen = maxWindowPenetration(b, obstacles.windows)
        let L = b.angularMomentum(dt: subDt)
        let w = spinRate(b)
        let nz = b.nozzle!
        let len = b.positions[nz.knotA].distance(to: b.positions[nz.lipA]) / Swift.max(base.length, 1e-9)
        let av = b.positions[nz.lipA] - b.positions[nz.knotA]
        var da = atan2(av.y, av.x) - base.angle
        while da > .pi { da -= 2 * .pi }
        while da < -.pi { da += 2 * .pi }
        if cross + noteX + beamX > 0 && firstCrossFrame < 0 { firstCrossFrame = f; firstCrossCount = cross + noteX + beamX }
        if inside > 0 && firstInsideFrame < 0 { firstInsideFrame = f }
        peakCross = Swift.max(peakCross, cross + noteX + beamX)
        peakInside = Swift.max(peakInside, inside)
        peakPen = Swift.max(peakPen, pen)
        peakLen = Swift.max(peakLen, len)
        peakAngle = Swift.max(peakAngle, abs(da))
        lastRows.append((cross + noteX + beamX, inside, selfX, abs(w), pen))
        spinAccum += w * dt
        centroidTrack.append(b.centroid)
        // 帧内最大顶点位移：接触在一帧里把顶点搬了多远，与自碰撞每子步≤10 mm的修正上限对照
        if previousPositions.count == b.vertexCount {
            var worst = 0.0
            for i in 0..<b.vertexCount { worst = Swift.max(worst, previousPositions[i].distance(to: b.positions[i])) }
            if f == 1 { step0 = worst }
            peakStep = Swift.max(peakStep, worst)
        }
        previousPositions = (0..<b.vertexCount).map { b.positions[$0] }
        if !reportedBox {
            reportedBox = true
            let bb = b.boundingBox
            print(String(format: "第0帧包围盒 %.1f×%.1f mm，质心(%.3f, %.3f)；窗口留白高度 %.1f mm",
                         bb.width * 1000, bb.height * 1000, b.centroid.x, b.centroid.y,
                         windows.isEmpty ? notesDisplay.frame.height * 1000
                                         : (notesDisplay.frame.height - windows[0].frame.height) / 2 * 1000))
        }
        if f == o.dumpFrame {
            for i in 0..<b.vertexCount {
                print(String(format: "DUMP\t%d\t%.6f\t%.6f", i, b.positions[i].x, b.positions[i].y))
            }
            for (i, j) in crossingPairs(b) {
                print(String(format: "CROSS\t边%d(%@)×边%d(%@)\t环距%d\t两边最近距离%.1f mm",
                             i, notesPart(i), j, notesPart(j), b.ringDistance(i, j), crossingGap(b, i, j) * 1000))
            }
        }
        let show = !o.quiet && (f < 12 || f % o.every == 0 || f == o.frames - 1)
        guard show else { continue }
        let layer = snap.balloons.last?.layer.rawValue ?? "?"
        print(String(format: "%d\t%d\t%d\t%d\t%d\t%d\t%.1f\t%+.3e\t%+.4f\t%.3f\t%+.1f\t%.3f\t%.3f\t%@\t%.3f\t%.3f",
                     f, cross, noteX, beamX, inside, selfX, pen * 1000, L, w, len, da * 180 / .pi,
                     chamberAreaRatio(b), b.maxSpeed(), layer, b.centroid.x, b.centroid.y))
    }
    // 尾段（最后60帧）平均：判「自转是否衰减、交错是否自解」
    let tail = lastRows.suffix(60)
    let tailCross = Double(tail.map { $0.0 }.reduce(0, +)) / Double(Swift.max(tail.count, 1))
    let tailInside = Double(tail.map { $0.1 }.reduce(0, +)) / Double(Swift.max(tail.count, 1))
    let tailSelf = Double(tail.map { $0.2 }.reduce(0, +)) / Double(Swift.max(tail.count, 1))
    let tailSpin = tail.map { $0.3 }.reduce(0, +) / Double(Swift.max(tail.count, 1))
    let tailPen = tail.map { $0.4 }.reduce(0, +) / Double(Swift.max(tail.count, 1))
    print("——")
    print("首次交错（头×头 + 音符×音符 + 横梁×音符）：帧\(firstCrossFrame)（\(firstCrossCount)对）；首次腔顶点内含：帧\(firstInsideFrame)")
    print(String(format: "峰值：交错%d对 腔顶点内含%d个 穿透%.1f mm 气嘴长度比%.3f 气嘴朝向%.1f度",
                 peakCross, peakInside, peakPen * 1000, peakLen, peakAngle * 180 / .pi))
    if centroidTrack.count >= 61 {
        let a = centroidTrack[centroidTrack.count - 61], z = centroidTrack[centroidTrack.count - 1]
        print(String(format: "尾段1秒质心漂移%.1f mm（x%+.1f y%+.1f）", a.distance(to: z) * 1000,
                     (z.x - a.x) * 1000, (z.y - a.y) * 1000))
    }
    print("自碰撞诊断计数（全程累计）：自碰撞候选\(ContactSolver.diagnosticSelfCandidates) " +
          "解缠命中\(ContactSolver.diagnosticUntangleHits) 被最小环距挡掉\(ContactSolver.diagnosticRingBlocked)")
    print(String(format: "帧内最大顶点位移：第1帧%.1f mm，全程峰值%.1f mm（自碰撞单子步上限10 mm）", step0 * 1000, peakStep * 1000))
    print(String(format: "累计自转%.2f 度（%.3f 圈）", spinAccum * 180 / .pi, spinAccum / (2 * .pi)))
    print(String(format: "尾段60帧均值：交错%.2f 腔顶点内含%.2f 全轮廓自交%.2f |ω|%.4f rad/s 穿透%.2f mm",
                 tailCross, tailInside, tailSelf, tailSpin, tailPen * 1000))
}

func coverage(_ windows: [WindowObstacle]) -> Double {
    let f = notesDisplay.frame
    let total = f.width * f.height
    guard total > 0 else { return 0 }
    // 本工具的布局互不重叠，直接求和即可
    var a = 0.0
    for w in windows { a += w.frame.width * w.frame.height }
    return a / total
}

runNotesSpawn()
