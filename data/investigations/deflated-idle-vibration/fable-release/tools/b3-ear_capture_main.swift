// b3 只读副本：在 ear_capture_main.swift 基础上只加一行 `--c2fixoff`（关掉 ContactSolver.selfGoalGapBound，
// 回到 A1 改动前的行为），其余一字未改。对抗验证用，不入产品路径。
import Foundation

// 「默认态 bunny 的耳朵把放气态的 round／rabbit-cookie 吸进去缠住、不恢复」的离屏复现
// （需求方 2026-09-18 缺陷 7，与决策143 同类的接触侧向错误）。
//
// 编译进合并文件后作为 main 运行（见开发指引11节）：
//   python3 scripts/dev/amalgamate.py --harness scripts/dev/ear_capture_main.swift -o <out>/ear.swift
//   swiftc -O <out>/ear.swift -o <out>/ear && <out>/ear --sweep
//
// 几何（`Resources/meshes/bunny.balloonmesh` 标准关键帧实测，96 顶点、单条外环）：
// 两只耳朵是 throat t0（顶点 24..43）与 t1（51..71），耳尖在顶点 34 与 61，
// 两耳之间的凹槽底是顶点 44..50（y≈-0.197）。槽口净宽 52 mm、深 151 mm，
// 而放气态 round 的包围盒 60×98 mm、放气态 bunny 62×127 mm——**都比槽口略宽**，正好能卡进去。
//
// 扫完 96 个用例后看清楚，被吸住的是**两族**，机理不同（结论见
// `data/investigations/ear-capture/README.md`）：
// 一族是正对耳尖撞（`tip`），耳朵卷成闭环把球围住，穿透全在候选带宽以内、每帧几百毫米修正
// 却因为各顶点的最近墙法向指向四面八方而合力为零；另一族是扎进耳间槽（`slot`），
// 顶点深过候选带宽（3 mm 胶囊加 15 mm 余量加速度余量，而槽中心离两侧壁各约 26 mm），
// 连候选都不再生成。所以这支探针同时打「超带宽顶点数」与「方向一致度」两个量。

// MARK: - 场景常量

/// 显示器口径与其他探针一致（13.6 英寸、1:8 等效）。
let earDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

/// bunny 标准几何里的关键顶点（上面那段实测得到，写死）。
let bunnyEarTipRight = 34
let bunnyEarTipLeft = 61
let bunnyNotchBottom = 47
/// 右耳（t0）与左耳（t1）的顶点集合，用来回答「陷进去的顶点到底在不在耳朵上」。
let bunnyRightEar: Set<Int> = Set(24...43)
let bunnyLeftEar: Set<Int> = Set(51...71)

/// 读仓库里的全部资产。
func earLoadAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    var out: [BalloonMeshAsset] = []
    for name in names.sorted() where name.hasSuffix(".balloonmesh") {
        if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
           let asset = try? BalloonMeshAsset.load(data) { out.append(asset) }
    }
    return out
}

// MARK: - 判据

/// 轮廓（沿 `nextVertex` 从 0 走一圈；七个形状都是单条外环，写成通用的免得以后多环时读错）。
func earContour(_ b: SoftBalloon) -> [Int] {
    var out: [Int] = []
    var v = 0
    for _ in 0..<b.vertexCount {
        out.append(v)
        v = b.nextVertex[v]
        if v == 0 { break }
    }
    return out
}

/// 点是否落在 `b` 的轮廓多边形内部（射线法）。
func earPointInside(_ p: Vector2, _ b: SoftBalloon, _ ring: [Int]) -> Bool {
    var inside = false
    var j = ring.count - 1
    for i in 0..<ring.count {
        let a = b.positions[ring[i]], c = b.positions[ring[j]]
        if (a.y > p.y) != (c.y > p.y) {
            let t = (p.y - a.y) / (c.y - a.y)
            if a.x + t * (c.x - a.x) > p.x { inside = !inside }
        }
        j = i
    }
    return inside
}

/// 点到 `b` 轮廓的最短距离（不分内外）。
func earDistanceToContour(_ p: Vector2, _ b: SoftBalloon, _ ring: [Int]) -> Double {
    var best = Double.infinity
    for i in 0..<ring.count {
        let a = b.positions[ring[i]], c = b.positions[ring[(i + 1) % ring.count]]
        let q = PolygonMath.closestPoint(on: a, c, to: p)
        best = Swift.min(best, q.distance(to: p))
    }
    return best
}

/// 判据一：`a` 的顶点落进 `b` 内部的个数，以及其中**陷得最深**的那个到 `b` 边界的距离（m）。
/// 「最大穿透」用的就是这个距离：它正是接触候选带宽要覆盖的量。
func earVerticesInside(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int])
    -> (count: Int, maxDepth: Double, deepestVertex: Int) {
    var count = 0
    var maxDepth = 0.0
    var deepest = -1
    for v in ringA where earPointInside(a.positions[v], b, ringB) {
        count += 1
        let d = earDistanceToContour(a.positions[v], b, ringB)
        if d > maxDepth { maxDepth = d; deepest = v }
    }
    return (count, maxDepth, deepest)
}

/// 判据二：两条轮廓之间**真正相交**的边对数。0 表示两只球的皮没有互穿。
func earCrossPairs(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int]) -> Int {
    var n = 0
    for i in 0..<ringA.count {
        let p1 = a.positions[ringA[i]], p2 = a.positions[ringA[(i + 1) % ringA.count]]
        for j in 0..<ringB.count {
            let q1 = b.positions[ringB[j]], q2 = b.positions[ringB[(j + 1) % ringB.count]]
            if PolygonMath.segmentsIntersect(p1, p2, q1, q2) { n += 1 }
        }
    }
    return n
}

/// 判据三：陷进去的顶点里有多少个的最近边落在**耳朵**上（区分「卡在耳朵里」与「压在身上」）。
func earEarShare(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int]) -> Int {
    var n = 0
    for v in ringA where earPointInside(a.positions[v], b, ringB) {
        var best = Double.infinity
        var bestVertex = -1
        for i in 0..<ringB.count {
            let e0 = ringB[i], e1 = ringB[(i + 1) % ringB.count]
            let q = PolygonMath.closestPoint(on: b.positions[e0], b.positions[e1], to: a.positions[v])
            let d = q.distance(to: a.positions[v])
            if d < best { best = d; bestVertex = e0 }
        }
        if bunnyRightEar.contains(bestVertex) || bunnyLeftEar.contains(bestVertex) { n += 1 }
    }
    return n
}

/// 假设一的直接判据：陷进去的顶点里，有几个**比候选带宽还深**。
/// 带宽＝`capsuleRadius` 3 mm ＋ `margin` 15 mm ＋ 两只球各自的速度余量（`min(maxSpeed·frameDt, 50 mm)`）。
/// 超过带宽的顶点在 `buildCandidates` 里根本不会产生候选，接触修正对它恒为 0。
func earBeyondBand(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int],
                   margin: Double, frameDt: Double) -> Int {
    let speedMargin = Swift.min(a.maxSpeed() * frameDt, 0.05) + Swift.min(b.maxSpeed() * frameDt, 0.05)
    let band = 0.003 + margin + speedMargin
    var n = 0
    for v in ringA where earPointInside(a.positions[v], b, ringB) {
        if earDistanceToContour(a.positions[v], b, ringB) > band { n += 1 }
    }
    return n
}

/// 假设二的直接判据：这一对在 `PhysicsWorld.beginFrame` 里算不算「深度重叠对」。
/// 判据是质心距 < 0.85 ×（两只球的**等面积圆半径**之和），等面积圆半径只用非喉道腔的面积算。
func earDeepPair(_ a: SoftBalloon, _ b: SoftBalloon) -> (isDeep: Bool, distance: Double, threshold: Double) {
    func radius(_ x: SoftBalloon) -> Double {
        var area = 0.0
        for r in x.regions where !r.isThroat { area += Swift.max(r.area, 0) }
        return (area / Double.pi).squareRoot()
    }
    let d = a.centroid.distance(to: b.centroid)
    let t = PhysicsWorld.deepOverlapRatio * (radius(a) + radius(b))
    return (d < t, d, t)
}

/// 根因判据：陷进去的顶点各自「最近边外法向」的**方向一致度** |Σ n_i·d_i| / Σ d_i。
/// 1 表示所有顶点都往同一侧推（正常的浅接触），0 表示互相完全抵消——耳朵把球围成一圈时就是后者：
/// 每帧几百毫米的接触修正加起来等于零，所以推不出来。`ContactSolver` 认定缠绕用的也是这个量。
func earAgreement(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int]) -> Double {
    var sumVec = Vector2.zero
    var sumDepth = 0.0
    for v in ringA where earPointInside(a.positions[v], b, ringB) {
        var best = Double.infinity
        var bestNormal = Vector2.zero
        for i in 0..<ringB.count {
            let e0 = ringB[i], e1 = ringB[(i + 1) % ringB.count]
            let pa = b.positions[e0], pb = b.positions[e1]
            let q = PolygonMath.closestPoint(on: pa, pb, to: a.positions[v])
            let d = q.distance(to: a.positions[v])
            if d < best {
                best = d
                let ab = pb - pa
                let len = Swift.max(ab.length, 1e-12)
                bestNormal = Vector2(x: ab.y / len, y: -ab.x / len)
            }
        }
        if best.isFinite {
            sumDepth += best
            sumVec += bestNormal * best
        }
    }
    return sumDepth > 1e-12 ? sumVec.length / sumDepth : 1.0
}

/// 两条轮廓之间的最短距离（分离后用它看「离开了多远」）。
func earMinGap(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int]) -> Double {
    var best = Double.infinity
    for v in ringA { best = Swift.min(best, earDistanceToContour(a.positions[v], b, ringB)) }
    return best
}

// MARK: - 场景

struct EarCase {
    var shape: BalloonShape = .round
    /// 撞击点：`tip` 正对耳尖、`slot` 正对两耳之间的凹槽、`graze` 侧擦耳朵外壁。
    var aim: String = "slot"
    /// 入射速度，m/s。
    var speed: Double = 0.6
    /// 放气次数；<=0 表示完全放空（`toEmpty`）。
    var deflations: Int = 0
    /// `throw` 放气球飞过去、`drag` 放气球静止而 bunny 被拖过去。
    var mode: String = "throw"
    /// bunny 也放气（对照用）。
    var bunnyDeflated: Bool = false
    /// 目标球用默认态而不是放气态（对照用）。
    var targetInflated: Bool = false
}

struct EarResult {
    var firstCaptureFrame = -1
    var maxInside = 0
    var maxDepth = 0.0
    var maxCross = 0
    var insideEnd = 0
    var crossEnd = 0
    var gapEnd = 0.0
    var earShareEnd = 0
    var corrAtCapture = 0.0
    var candAtCapture = 0
    var corrEnd = 0.0
    var candEnd = 0
    var centroidDistEnd = 0.0
    var layers = "普通/普通"
    var separated = false
    /// 假设一：整段里最多有几个顶点陷得比候选带宽还深；末态还剩几个。
    var maxBeyondBand = 0
    var beyondBandEnd = 0
    /// 假设二：整段里有没有任何一帧被判成深度重叠对；末态的质心距与门限（mm）。
    var everDeepPair = false
    var deepDistEnd = 0.0
    var deepThresholdEnd = 0.0
    /// 根因判据：末态的方向一致度（缠住时接近 0）。
    var agreementEnd = 1.0
    var minAgreement = 1.0
}

/// 跑一个场景：bunny 默认态静止在中间，目标球按 `aim` 的方位飞过来（或反过来拖 bunny）。
/// 逐帧记录判据，`verbose` 时逐帧打印。
func earRunCase(_ c: EarCase, frames: Int, verbose: Bool, gravity: Double, dumpFinal: Bool = false) -> EarResult {
    var settings = PhysicsSettings()
    settings.gravity = gravity
    settings.skinLeakEnabled = false
    settings.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260918))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [earDisplay], windows: [])
    var spawn: [WorldCommand] = earLoadAssets().map { .registerMesh($0) }
    spawn.append(.addBalloon(shape: .bunny, color: .ice, count: 1))
    spawn.append(.addBalloon(shape: c.shape, color: .ice, count: 1))
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: spawn)
    while snap.balloons.count < 2 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let bunnyID = snap.balloons[0].id, otherID = snap.balloons[1].id
    let bun = world.body(of: bunnyID)!, oth = world.body(of: otherID)!
    // 先把两只球分开摆好，各自安定；bunny 放在屏幕中央偏下，目标球先停在远处
    world.translate(id: bunnyID, by: Vector2(x: 1.15, y: 0.62) - bun.centroid)
    world.translate(id: otherID, by: Vector2(x: 1.95, y: 1.25) - oth.centroid)
    world.setVelocity(of: bunnyID, .zero)
    world.setVelocity(of: otherID, .zero)
    var cmds: [WorldCommand] = [.tieNozzle(id: bunnyID), .tieNozzle(id: otherID)]
    if !c.targetInflated {
        if c.deflations > 0 {
            for _ in 0..<c.deflations { cmds.append(.inflate(id: otherID, mode: .deflateOnce, cursor: nil)) }
        } else {
            cmds.append(.inflate(id: otherID, mode: .toEmpty, cursor: nil))
        }
    }
    if c.bunnyDeflated { cmds.append(.inflate(id: bunnyID, mode: .toEmpty, cursor: nil)) }
    // 放气与形态过渡要跑够（决策163 的过渡时长 0.5 s，放空整条曲线约 3 s）
    for _ in 0..<420 {
        snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
        cmds = []
        world.setVelocity(of: bunnyID, .zero)
        world.setVelocity(of: otherID, .zero)
        world.translate(id: bunnyID, by: Vector2(x: 1.15, y: 0.62) - bun.centroid)
        world.translate(id: otherID, by: Vector2(x: 1.95, y: 1.25) - oth.centroid)
    }
    // 瞄准：三种撞击点都由 bunny 的**当前**顶点算，形态变了也能自动跟上
    let tipR = bun.positions[bunnyEarTipRight]
    let tipL = bun.positions[bunnyEarTipLeft]
    let notch = bun.positions[bunnyNotchBottom]
    let midTips = (tipR + tipL) * 0.5
    // `target` 是**入口点**（起飞点从这里往回退一个球身），`dir` 是入射方向。
    // 槽的入口在两个耳尖的连线上而不是槽底，否则起飞点直接落在两耳之间、第 0 帧就已经嵌住。
    var target = midTips
    var dir = Vector2(x: 0, y: -1)
    switch c.aim {
    case "tip":
        target = tipR
        dir = (bun.centroid - tipR).normalized(or: Vector2(x: 0, y: -1))
    case "graze":
        // 侧擦：沿耳朵**横向**掠过右耳外壁，撞击点取耳朵中段
        let mid = bun.positions[(bunnyEarTipRight + 24) / 2]
        target = mid
        let axis = (tipR - bun.positions[24]).normalized(or: Vector2(x: 0, y: 1))
        dir = Vector2(x: -axis.y, y: axis.x)
        if dir.x > 0 { dir = dir * -1.0 }  // 统一从右侧往左擦
    case "body":
        // 对照：不碰耳朵，从右侧横向撞 bunny 的身体
        target = Vector2(x: bun.boundingBox.maxX, y: bun.centroid.y)
        dir = Vector2(x: -1, y: 0)
    default:  // slot：从两耳尖连线正对着凹槽往下扎
        target = midTips
        dir = (notch - midTips).normalized(or: Vector2(x: 0, y: -1))
    }
    // 起始位置：目标球的包围盒对角一半 + 20 mm 的间隙，保证第 0 帧没接触
    let box = oth.boundingBox
    let reach = (box.width * box.width + box.height * box.height).squareRoot() * 0.5 + 0.02
    let start = target - dir * reach
    if c.mode == "drag" {
        // 放气球静止、bunny 被拖过去：把 bunny 的耳朵对着静止的放气球推
        world.translate(id: otherID, by: start - oth.centroid)
        world.setVelocity(of: otherID, .zero)
        world.setVelocity(of: bunnyID, dir * c.speed)
    } else {
        world.translate(id: otherID, by: start - oth.centroid)
        world.setVelocity(of: otherID, dir * c.speed)
    }
    if verbose {
        print(String(format: "形状 bunny/%@ 顶点%d/%d tip(%.3f,%.3f) dir(%.3f,%.3f) reach%.3f bunC(%.3f,%.3f) othC(%.3f,%.3f)",
                     c.shape.rawValue, bun.vertexCount, oth.vertexCount, target.x, target.y, dir.x, dir.y,
                     reach, bun.centroid.x, bun.centroid.y, oth.centroid.x, oth.centroid.y))
    }
    let ringB = earContour(bun), ringO = earContour(oth)
    var r = EarResult()
    ContactSolver.diagnosticCounters = true
    let marginNow = ContactSolver.diagnosticMargin ?? 0.015
    if verbose {
        print("帧\t进入bunny\t最深mm\tbunny进入\t交叉对\t耳朵占比\t超带宽\t候选\t修正mm\t深重叠\t质心距mm\t门限mm\t层级")
    }
    for f in 0..<frames {
        ContactSolver.diagnosticPairCandidates = 0
        ContactSolver.diagnosticPairCorrection = 0
        ContactSolver.diagnosticPairMaxPenetration = 0
        snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        let inA = earVerticesInside(oth, bun, ringO, ringB)
        let inB = earVerticesInside(bun, oth, ringB, ringO)
        let cross = earCrossPairs(oth, bun, ringO, ringB)
        let inside = inA.count + inB.count
        let beyond = earBeyondBand(oth, bun, ringO, ringB, margin: marginNow, frameDt: 1.0 / 60.0)
            + earBeyondBand(bun, oth, ringB, ringO, margin: marginNow, frameDt: 1.0 / 60.0)
        let deep = earDeepPair(bun, oth)
        r.maxInside = Swift.max(r.maxInside, inside)
        r.maxDepth = Swift.max(r.maxDepth, Swift.max(inA.maxDepth, inB.maxDepth))
        r.maxCross = Swift.max(r.maxCross, cross)
        r.maxBeyondBand = Swift.max(r.maxBeyondBand, beyond)
        if deep.isDeep { r.everDeepPair = true }
        if inside >= 8 { r.minAgreement = Swift.min(r.minAgreement, earAgreement(oth, bun, ringO, ringB)) }
        if r.firstCaptureFrame < 0 && inside > 0 {
            r.firstCaptureFrame = f
            r.corrAtCapture = ContactSolver.diagnosticPairCorrection
            r.candAtCapture = ContactSolver.diagnosticPairCandidates
        }
        if verbose && (f % 20 == 0 || f == frames - 1) {
            print(String(format: "%d\t%d\t%.1f\t%d\t%d\t%d\t%d\t%d\t%.3f\t%@\t%.0f\t%.0f\t%@/%@",
                         f, inA.count, Swift.max(inA.maxDepth, inB.maxDepth) * 1000, inB.count, cross,
                         earEarShare(oth, bun, ringO, ringB), beyond,
                         ContactSolver.diagnosticPairCandidates,
                         ContactSolver.diagnosticPairCorrection * 1000,
                         deep.isDeep ? "是" : "否",
                         deep.distance * 1000, deep.threshold * 1000,
                         snap.balloons.first(where: { $0.id == bunnyID })?.layer.rawValue ?? "-",
                         snap.balloons.first(where: { $0.id == otherID })?.layer.rawValue ?? "-"))
        }
        if f == frames - 1 {
            r.insideEnd = inside
            r.beyondBandEnd = beyond
            r.deepDistEnd = deep.distance
            r.deepThresholdEnd = deep.threshold
            r.agreementEnd = earAgreement(oth, bun, ringO, ringB)
            r.crossEnd = cross
            r.earShareEnd = earEarShare(oth, bun, ringO, ringB)
            r.gapEnd = earMinGap(oth, bun, ringO, ringB)
            r.corrEnd = ContactSolver.diagnosticPairCorrection
            r.candEnd = ContactSolver.diagnosticPairCandidates
            r.centroidDistEnd = bun.centroid.distance(to: oth.centroid)
            r.layers = (snap.balloons.first(where: { $0.id == bunnyID })?.layer.rawValue ?? "-") + "/"
                + (snap.balloons.first(where: { $0.id == otherID })?.layer.rawValue ?? "-")
            r.separated = inside == 0 && cross == 0
        }
    }
    ContactSolver.diagnosticCounters = false
    if dumpFinal {
        // 末态两条轮廓的原始坐标（mm），拿去离线判拓扑：谁裹住了谁、卡在耳朵的哪一段。
        print("#dump bunny")
        for v in ringB {
            print(String(format: "%d\t%.2f\t%.2f\t%@", v, bun.positions[v].x * 1000, bun.positions[v].y * 1000,
                         bunnyRightEar.contains(v) ? "耳R" : (bunnyLeftEar.contains(v) ? "耳L" : "身")))
        }
        print("#dump other")
        for v in ringO {
            print(String(format: "%d\t%.2f\t%.2f\t%@", v, oth.positions[v].x * 1000, oth.positions[v].y * 1000,
                         earPointInside(oth.positions[v], bun, ringB) ? "内" : "外"))
        }
    }
    return r
}

// MARK: - 入口

func earHeaderLine() -> String {
    "形状\t撞法\t模式\t速度\t放气\t首次进入帧\t最大进入\t最深mm\t最大超带宽\t最大交叉\t末进入\t末交叉\t耳朵占比\t末超带宽\t末候选\t末修正mm\t末间距mm\t深重叠过\t末质心距/门限mm\t最低一致度\t末一致度\t600帧后分离"
}

func earResultLine(_ c: EarCase, _ r: EarResult) -> String {
    String(format: "%@\t%@\t%@\t%.2f\t%@\t%d\t%d\t%.1f\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%.1f\t%.1f\t%@\t%.0f/%.0f\t%.3f\t%.3f\t%@",
           c.shape.rawValue, c.aim, c.mode, c.speed,
           c.targetInflated ? "默认态" : (c.deflations > 0 ? "\(c.deflations)次" : "放空"),
           r.firstCaptureFrame, r.maxInside, r.maxDepth * 1000, r.maxBeyondBand, r.maxCross,
           r.insideEnd, r.crossEnd, r.earShareEnd, r.beyondBandEnd, r.candEnd, r.corrEnd * 1000,
           r.gapEnd * 1000, r.everDeepPair ? "是" : "否",
           r.deepDistEnd * 1000, r.deepThresholdEnd * 1000, r.minAgreement, r.agreementEnd,
           r.separated ? "是" : "否")
}

func runEarHarness() {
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
    let argv = CommandLine.arguments
    func value(_ name: String) -> String? {
        guard let k = argv.firstIndex(of: name), k + 1 < argv.count else { return nil }
        return argv[k + 1]
    }
    var frames = 600
    if let v = value("--frames"), let d = Int(v) { frames = d }
    var gravity = 0.0
    if let v = value("--gravity"), let d = Double(v) { gravity = d }
    // 假设一的 A/B：把候选带宽整体放宽（诊断口径，产品路径永远是 nil）。
    if let v = value("--margin"), let d = Double(v) { ContactSolver.diagnosticMargin = d }
    if let v = value("--maxcorr"), let d = Double(v) { ContactSolver.diagnosticMaxCorrection = d }
    // 候选修法的开关（默认全关＝改前行为）
    if let v = value("--fix") { ContactSolver.earFixMode = v }
    // 2026-09-18 夜新加的第三、四条门槛（陷入占比、围人那只球的松弛度），0 表示不设门槛（改前行为）
    if let v = value("--wrapfrac"), let d = Double(v) { ContactSolver.earWrapMinEnclosedFraction = d }
    if let v = value("--hostslack"), let d = Double(v) { ContactSolver.earWrapMinHostSlack = d }
    if let v = value("--wrapmin"), let d = Int(v) { ContactSolver.earWrapMinVertices = d }
    if let v = value("--wrapagree"), let d = Double(v) { ContactSolver.earWrapMaxAgreement = d }
    if argv.contains("--fix-list") {
        print("修法开关：--fix off|a|b|c|ac（甲跨球一致侧、乙连续碰撞回推、丙缠绕对整体推出、ac 甲丙同开）")
        print("缠绕门槛：--wrapmin 顶点数 --wrapagree 方向一致度上限")
    }

    if argv.contains("--sweep") {
        // 门限扫描：形状 × 撞法 × 速度，找「吸入」的最低门限与必要条件
        print("门限扫描（bunny 默认态静止，目标球放空；600 帧后分离＝末态无顶点落入且无交叉）")
        print(earHeaderLine())
        for shape in [BalloonShape.round, .rabbitCookie] {
            for aim in ["slot", "tip", "graze"] {
                for mode in ["throw", "drag"] {
                    for speed in [0.2, 0.4, 0.6, 0.8, 0.9, 1.0, 1.2, 1.5] {
                        var c = EarCase()
                        c.shape = shape; c.aim = aim; c.speed = speed; c.mode = mode
                        let r = earRunCase(c, frames: frames, verbose: false, gravity: gravity)
                        print(earResultLine(c, r))
                    }
                }
            }
        }
        return
    }
    if argv.contains("--control") {
        // 对照组：默认态 round 撞耳朵、放气 round 撞 bunny 身体、放气球静止 bunny 被拖过去
        print("对照组")
        print(earHeaderLine())
        for speed in [0.6, 1.2] {
            var a = EarCase(); a.aim = "slot"; a.speed = speed; a.targetInflated = true
            print(earResultLine(a, earRunCase(a, frames: frames, verbose: false, gravity: gravity)))
            var b = EarCase(); b.aim = "body"; b.speed = speed
            print(earResultLine(b, earRunCase(b, frames: frames, verbose: false, gravity: gravity)))
            var d = EarCase(); d.aim = "slot"; d.speed = speed; d.mode = "drag"
            print(earResultLine(d, earRunCase(d, frames: frames, verbose: false, gravity: gravity)))
            var e = EarCase(); e.aim = "slot"; e.speed = speed; e.shape = .rabbitCookie; e.mode = "drag"
            print(earResultLine(e, earRunCase(e, frames: frames, verbose: false, gravity: gravity)))
        }
        return
    }
    // 单例：逐帧
    var c = EarCase()
    if let v = value("--shape"), let s = BalloonShape(rawValue: v) { c.shape = s }
    if let v = value("--aim") { c.aim = v }
    if let v = value("--speed"), let d = Double(v) { c.speed = d }
    if let v = value("--deflate"), let d = Int(v) { c.deflations = d }
    if let v = value("--mode") { c.mode = v }
    if argv.contains("--target-inflated") { c.targetInflated = true }
    if argv.contains("--bunny-deflated") { c.bunnyDeflated = true }
    print("形状\(c.shape.rawValue) 撞法\(c.aim) 模式\(c.mode) 速度\(c.speed) m/s 帧数\(frames)")
    let r = earRunCase(c, frames: frames, verbose: true, gravity: gravity, dumpFinal: argv.contains("--dump"))
    print(earHeaderLine())
    print(earResultLine(c, r))
}

runEarHarness()
