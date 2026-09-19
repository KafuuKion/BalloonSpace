// b3 只读副本：在 deflated_main.swift 基础上只加一行 `--c2fixoff`（关掉 ContactSolver.selfGoalGapBound，
// 回到 A1 改动前的行为），其余一字未改。对抗验证用，不入产品路径。
import Foundation

// 放气态的接触与抓取（需求方 2026-09-18 反馈第 6、8、9 条）离屏探针。
//
// 编译进合并文件后作为 main 运行（见开发指引 §11）：
//   python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_main.swift -o <out>/df.swift
//   swiftc -O <out>/df.swift -o <out>/df && <out>/df --kink
//
// 三支量具：
//   --kink            放气态／标准态静置时多边形自身的顶点级锯齿（第 9 条的核心侧）
//   --grab            光标匀速拖动时的跟随误差与球心位移（第 6 条「拖不动」）
//   --pair            两只球的接触（第 8 条：放气态吸附与剧烈异常移动）

// MARK: - 公共

let dfDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

let dfShapes: [BalloonShape] = [.bunny, .rabbitCookie, .heart, .round, .donut, .notes, .treble]

func dfLoadAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    var out: [BalloonMeshAsset] = []
    for name in names.sorted() where name.hasSuffix(".balloonmesh") {
        if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
           let asset = try? BalloonMeshAsset.load(data) { out.append(asset) }
    }
    return out
}

func dfMakeWorld(gravity: Double = 0) -> (PhysicsWorld, ObstacleSnapshot) {
    var s = PhysicsSettings()
    s.gravity = gravity
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 20260918))
    return (world, ObstacleSnapshot(timestamp: 0, displays: [dfDisplay], windows: []))
}

/// 充气档：`std` 标准态、`empty` 完全放气、`max` 极限。
func dfInflateCommands(_ id: BalloonID, _ state: String) -> [WorldCommand] {
    switch state {
    case "empty": return [.inflate(id: id, mode: .toEmpty, cursor: nil)]
    case "max": return [.inflate(id: id, mode: .toMax, cursor: nil)]
    // 介质换成液体水（需求方 2026-09-18 第 18 条）：标准气量下把内容物整体换成水
    case "water": return [.setGas(id: id, species: .liquidWater)]
    default: return []
    }
}

/// 出生一只球、摆到指定位置、按档位充放气、静置到安定。返回球的 ID。
@discardableResult
func dfSpawn(_ world: PhysicsWorld, _ obstacles: ObstacleSnapshot, shape: BalloonShape,
             at position: Vector2, state: String, settleFrames: Int = 420, hold: Bool = true) -> BalloonID {
    var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.addBalloon(shape: shape, color: .ice, count: 1)])
    while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    let body = world.body(of: id)!
    world.translate(id: id, by: position - body.centroid)
    world.setVelocity(of: id, .zero)
    var cmds: [WorldCommand] = [.tieNozzle(id: id)] + dfInflateCommands(id, state)
    for _ in 0..<settleFrames {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
        cmds = []
        if hold {
            world.setVelocity(of: id, .zero)
            world.translate(id: id, by: position - body.centroid)
        }
    }
    return id
}

// MARK: - 量具一：多边形自身的顶点级锯齿（第 9 条）

/// 一个环上的转角量具。
///
/// - `flipRate`：相邻转角**符号交替**的次数除以环顶点数。凸多边形恒为 0；
///   一圈里每一个顶点都在左右横跳（真正的锯齿）时趋近 1。
/// - `sharpShare`：外角绝对值大于 `sharpDegrees` 的顶点占比（尖角占比）。
/// - `meanAbsTurn` / `maxAbsTurn`：外角绝对值的均值与最大值，度。
/// - `zigAmplitude`：把每个顶点到「前后邻点连线」的有符号偏移取绝对值后的均值，除以平均边长。
///   它量的是锯齿的**幅度**（符号交替但幅度只有边长千分之一就看不出来）。
struct DFKink {
    var flipRate = 0.0
    var sharpShare = 0.0
    var meanAbsTurn = 0.0
    var maxAbsTurn = 0.0
    var zigAmplitude = 0.0
    var meanEdge = 0.0
}

func dfKink(_ b: SoftBalloon, ring: (start: Int, count: Int), sharpDegrees: Double = 60,
            skip: Set<Int> = []) -> DFKink {
    var idx: [Int] = []
    for k in 0..<ring.count {
        let v = ring.start + k
        if skip.contains(v) { continue }
        idx.append(v)
    }
    return dfKinkPoints(b.positions, idx, sharpDegrees: sharpDegrees)
}

func dfKinkPoints(_ positions: [Vector2], _ idx: [Int], sharpDegrees: Double = 60) -> DFKink {
    var out = DFKink()
    let m = idx.count
    guard m >= 6 else { return out }
    var turns = [Double](repeating: 0, count: m)
    var offsets = [Double](repeating: 0, count: m)
    var edgeSum = 0.0
    for k in 0..<m {
        let p = positions[idx[(k + m - 1) % m]]
        let q = positions[idx[k]]
        let r = positions[idx[(k + 1) % m]]
        let a = q - p, c = r - q
        edgeSum += a.length
        let cross = a.x * c.y - a.y * c.x
        let dot = a.x * c.x + a.y * c.y
        turns[k] = atan2(cross, dot) * 180.0 / Double.pi
        // 顶点到前后邻点连线的距离（锯齿幅度）
        let pr = r - p
        let len = pr.length
        offsets[k] = len > 1e-12 ? Swift.abs((q - p).x * pr.y - (q - p).y * pr.x) / len : 0
    }
    var flips = 0
    var sharp = 0
    var sumAbs = 0.0
    for k in 0..<m {
        let t = turns[k], t1 = turns[(k + 1) % m]
        if t * t1 < 0 { flips += 1 }
        if Swift.abs(t) > sharpDegrees { sharp += 1 }
        sumAbs += Swift.abs(t)
        out.maxAbsTurn = Swift.max(out.maxAbsTurn, Swift.abs(t))
    }
    out.flipRate = Double(flips) / Double(m)
    out.sharpShare = Double(sharp) / Double(m)
    out.meanAbsTurn = sumAbs / Double(m)
    out.meanEdge = edgeSum / Double(m)
    let offMean = offsets.reduce(0, +) / Double(m)
    out.zigAmplitude = out.meanEdge > 1e-12 ? offMean / out.meanEdge : 0
    return out
}

/// 真自交的**边对数**（口径同 `SoftBalloon.hasTrueSelfIntersection`：环距 > 3、排除气嘴区）。
func dfSelfCrossings(_ b: SoftBalloon) -> Int {
    let n = b.vertexCount
    guard n > 5 else { return 0 }
    let minRing = SoftBalloon.foldSelfIntersectionMinRing
    var count = 0
    for i in 0..<n {
        let ri = b.regionOfVertex[i]
        if ri >= 0 && b.regions[ri].name == "nozzle" { continue }
        let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
        var j = i + minRing
        while j < n {
            let d = abs(i - j)
            if Swift.min(d, n - d) > minRing {
                let rj = b.regionOfVertex[j]
                if !(rj >= 0 && b.regions[rj].name == "nozzle"),
                   PolygonMath.segmentsIntersect(a1, a2, b.positions[j], b.positions[b.nextVertex[j]]) {
                    count += 1
                }
            }
            j += 1
        }
    }
    return count
}

/// 同一套量具直接量**资产关键形态**（纯几何，不跑物理）：回答「放气态的锯齿是资产自带的还是物理压出来的」。
func dfRunAssetKink() {
    print("形状\t关键形态\t环\t顶点\t符号交替率\t尖角占比60°\t平均外角°\t最大外角°\t锯齿幅度/边长\t平均边长_mm")
    for asset in dfLoadAssets() {
        let frames: [(String, [Vector2])] = [("deflated", asset.keyframes.deflated),
                                             ("standard", asset.keyframes.standard),
                                             ("max", asset.keyframes.max)]
        var skip: Set<Int> = []
        for v in asset.nozzle.vertices { skip.insert(v) }
        for (name, pts) in frames {
            var start = 0
            for (li, loop) in asset.loops.enumerated() {
                let idx = (start..<(start + loop.count)).filter { !skip.contains($0) }
                start += loop.count
                let k = dfKinkPoints(pts, idx)
                print(String(format: "%@\t%@\t%d\t%d\t%.3f\t%.3f\t%.1f\t%.1f\t%.4f\t%.2f",
                             asset.shape, name, li, idx.count,
                             k.flipRate, k.sharpShare, k.meanAbsTurn, k.maxAbsTurn, k.zigAmplitude, k.meanEdge * 1000))
            }
        }
    }
}

func dfRunKink(states: [String]) {
    print("形状\t状态\t环\t顶点\t符号交替率\t尖角占比60°\t平均外角°\t最大外角°\t锯齿幅度/边长\t平均边长_mm\t自交边对\t末顶点速_mm/s")
    for shape in dfShapes {
        for state in states {
            let (world, obstacles) = dfMakeWorld(gravity: 0)
            for a in dfLoadAssets() { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.registerMesh(a)]) }
            let id = dfSpawn(world, obstacles, shape: shape, at: Vector2(x: 1.15, y: 0.75), state: state)
            // 松开约束再静置一段，读真正的静置态
            for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            let b = world.body(of: id)!
            // 气嘴区单独排除：它被扎住、本来就是细长的折叠特征，不是需求方说的「球身锯齿」
            var skip: Set<Int> = []
            if let nz = b.nozzle, nz.regionIndex >= 0, nz.regionIndex < b.regions.count {
                for v in b.regions[nz.regionIndex].vertexIDs { skip.insert(v) }
            }
            let cross = dfSelfCrossings(b)
            let vmax = b.maxSpeed()
            for (li, ring) in b.loopRanges.enumerated() {
                let k = dfKink(b, ring: ring, skip: skip)
                print(String(format: "%@\t%@\t%d\t%d\t%.3f\t%.3f\t%.1f\t%.1f\t%.4f\t%.2f\t%d\t%.2f",
                             shape.rawValue, state, li, ring.count,
                             k.flipRate, k.sharpShare, k.meanAbsTurn, k.maxAbsTurn, k.zigAmplitude, k.meanEdge * 1000,
                             cross, vmax * 1000))
            }
        }
    }
}

// MARK: - 量具二：抓取跟随（第 6 条「拖不动」）

struct DFGrabResult {
    var followRatio = 0.0
    var endError = 0.0
    var maxError = 0.0
    var centroidTravel = 0.0
    var meanBrake = 0.0
    var minBrake = 1.0
    var meanFade = 0.0
    var minFade = 1.0
    var meanForce = 0.0
}

/// 抓住球心附近的一个顶点，光标沿 +x 匀速走 `travel` 米，量跟随。
///
/// `scene`：
/// - `free`   自由空间、无重力（对照）
/// - `floor`  常重力、落在屏幕下沿硬边界上再沿边界横拖（实机里放气球多半就躺在什么东西上）
/// - `pair`   拖动方向上摆一只标准态 heart，拖过去压着它走（实机里放气球黏着别的球）
func dfGrabCase(shape: BalloonShape, state: String, speed: Double, travel: Double,
                scene: String = "free") -> DFGrabResult {
    let gravity = scene == "free" ? 0.0 : PhysicsConstants.standardGravity
    let (world, obstacles) = dfMakeWorld(gravity: gravity)
    for a in dfLoadAssets() { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.registerMesh(a)]) }
    let start = scene == "floor" ? Vector2(x: 0.7, y: 0.14) : Vector2(x: 0.7, y: 0.75)
    let id = dfSpawn(world, obstacles, shape: shape, at: start, state: state)
    if scene == "pair" {
        _ = dfSpawn(world, obstacles, shape: .heart, at: Vector2(x: 0.95, y: 0.75), state: "std", settleFrames: 240)
    }
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let body = world.body(of: id)!
    // 抓点取质心（`grabBegin` 会按均值坐标建锚，落在球内即可）
    var point = body.centroid
    let c0 = body.centroid
    var cmds: [WorldCommand] = [.grabBegin(id: id, worldPoint: point)]
    for _ in 0..<30 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds); cmds = [] }
    let cStart = world.body(of: id)!.centroid
    let frames = Swift.max(Int(travel / speed * 60.0), 1)
    let step = travel / Double(frames)
    var r = DFGrabResult()
    var brakeSum = 0.0, fadeSum = 0.0, forceSum = 0.0
    for _ in 0..<frames {
        point = point + Vector2(x: step, y: 0)
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.grabMove(worldPoint: point)])
        let g = world.grabDiagnostics()
        let e = g.map { ($0.anchor - $0.target).length } ?? 0
        r.maxError = Swift.max(r.maxError, e)
        brakeSum += PhysicsWorld.diagnosticGrabDeformBrake
        fadeSum += PhysicsWorld.diagnosticGrabPenFade
        forceSum += PhysicsWorld.diagnosticGrabForce
        r.minBrake = Swift.min(r.minBrake, PhysicsWorld.diagnosticGrabDeformBrake)
        r.minFade = Swift.min(r.minFade, PhysicsWorld.diagnosticGrabPenFade)
    }
    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.grabEnd])
    let b = world.body(of: id)!
    let g = world.grabDiagnostics()
    r.endError = g.map { ($0.anchor - $0.target).length } ?? (point - b.centroid).length
    r.centroidTravel = (b.centroid - cStart).x
    r.followRatio = travel > 0 ? r.centroidTravel / travel : 0
    r.meanBrake = brakeSum / Double(frames)
    r.meanFade = fadeSum / Double(frames)
    r.meanForce = forceSum / Double(frames)
    _ = c0
    return r
}

func dfRunGrab(speed: Double, travel: Double, states: [String], variants: [String], scenes: [String]) {
    print("场景\t形状\t状态\t变体\t跟随率\t末跟随误差_mm\t最大误差_mm\t质心位移_mm\t形变刹车均\t形变刹车最小\t自穿透衰减均\t自穿透衰减最小\t合力均_N")
    for scene in scenes {
        for shape in dfShapes {
            for state in states {
                for variant in variants {
                    let brake = PhysicsWorld.dragBrakeEnabled
                    let riskMode = SoftBalloon.deflatedGoalWidthEnabled
                    switch variant {
                    case "nobrake": PhysicsWorld.dragBrakeEnabled = false
                    case "neither":
                        PhysicsWorld.dragBrakeEnabled = false
                    case "nogoal": SoftBalloon.deflatedGoalWidthEnabled = false
                    default: break
                    }
                    let restore = dfApplyVariant(variant == "neither" ? "nofade" : variant)
                    let r = dfGrabCase(shape: shape, state: state, speed: speed, travel: travel, scene: scene)
                    restore()
                    PhysicsWorld.dragBrakeEnabled = brake
                    SoftBalloon.deflatedGoalWidthEnabled = riskMode
                    print(String(format: "%@\t%@\t%@\t%@\t%.3f\t%.1f\t%.1f\t%.1f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f",
                                 scene, shape.rawValue, state, variant, r.followRatio, r.endError * 1000, r.maxError * 1000,
                                 r.centroidTravel * 1000, r.meanBrake, r.minBrake, r.meanFade, r.minFade, r.meanForce))
                }
            }
        }
    }
}

// MARK: - 量具二之二：形变濒危度的分项拆解

/// `SoftBalloon.deformationRisk` 的三条分项各自贡献多少（抄它的式子，只为分开读数）：
/// 一是两个主轴的「被压掉的宽度比例 / limit」，二是「腔面积总亏空 / 0.5」，三是逐区「area/deflatedArea < 0.6」。
func dfRiskBreakdown(_ b: SoftBalloon, limit: Double) -> (wx: Double, wy: Double, areaTerm: Double,
                                                          regionTerm: Double, worstRegion: String, regionRatio: Double) {
    // 与 `deformationRisk` 同口径：分母走 `deformationGoalWidth`（关键形态插值）
    let gx = b.deformationGoalWidth(along: Vector2(x: 1, y: 0))
    let gy = b.deformationGoalWidth(along: Vector2(x: 0, y: 1))
    let rx = gx > 1e-9 ? b.projectedWidth(along: Vector2(x: 1, y: 0)) / gx : 1
    let ry = gy > 1e-9 ? b.projectedWidth(along: Vector2(x: 0, y: 1)) / gy : 1
    var area = 0.0, target = 0.0
    for r in b.regions where !r.isThroat {
        area += Swift.max(r.area, 0)
        target += Swift.max(r.targetArea ?? r.standardArea, 0)
    }
    let areaTerm = target > 1e-12 ? (1.0 - area / target) / 0.5 : 0
    var regionTerm = 0.0
    var worstName = "-"
    var worstRatio = 1.0
    let nozzleRegion = b.nozzle?.regionIndex ?? -1
    for (ri, r) in b.regions.enumerated() where ri != nozzleRegion && r.deflatedArea > 1e-12 {
        let ratio = r.area / r.deflatedArea
        if ratio < worstRatio { worstRatio = ratio; worstName = r.name }
        if ratio < 0.6 { regionTerm = Swift.max(regionTerm, (0.6 - ratio) / 0.6) }
    }
    return ((1 - rx) / limit, (1 - ry) / limit, areaTerm, regionTerm, worstName, worstRatio)
}

/// 逐形状逐档的质量与重量，回答「2 N 的抓取弹簧够不够拖得动」。
func dfRunMass(states: [String]) {
    print("形状\t状态\t质量_g\t重量_N\t抓取刚度k_N/m\t2N对应静态位移_mm\t水/空气质量比")
    for shape in dfShapes {
        var airMass = 0.0
        for state in states {
            let (world, obstacles) = dfMakeWorld(gravity: PhysicsConstants.standardGravity)
            for a in dfLoadAssets() { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.registerMesh(a)]) }
            let id = dfSpawn(world, obstacles, shape: shape, at: Vector2(x: 1.15, y: 0.75), state: state)
            for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            let b = world.body(of: id)!
            var m = 0.0
            for i in 0..<b.vertexCount { m += b.masses[i] }
            if state == "std" { airMass = m }
            let omega = PhysicsWorld.grabAngularFrequency
            let k = omega * omega * m
            let disp = k > 1e-12 ? PhysicsWorld.grabMaxForce / k : Double.infinity
            print(String(format: "%@\t%@\t%.2f\t%.3f\t%.2f\t%.1f\t%.1f",
                         shape.rawValue, state, m * 1000, m * PhysicsConstants.standardGravity,
                         k, disp * 1000, airMass > 0 ? m / airMass : 0))
        }
    }
}

func dfRunRisk(states: [String], scenes: [String]) {
    let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
    print("场景\t形状\t状态\t濒危度\t刹车\t宽度项x\t宽度项y\t面积项\t逐区项\t最弱区\t最弱区area/defl")
    for scene in scenes {
        for shape in dfShapes {
            for state in states {
                let gravity = scene == "free" ? 0.0 : PhysicsConstants.standardGravity
                let (world, obstacles) = dfMakeWorld(gravity: gravity)
                for a in dfLoadAssets() { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.registerMesh(a)]) }
                let start = scene == "floor" ? Vector2(x: 0.7, y: 0.14) : Vector2(x: 0.7, y: 0.75)
                let id = dfSpawn(world, obstacles, shape: shape, at: start, state: state)
                for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
                let b = world.body(of: id)!
                let d = dfRiskBreakdown(b, limit: limit)
                print(String(format: "%@\t%@\t%@\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%.3f\t%@\t%.3f",
                             scene, shape.rawValue, state, b.deformationRisk(limit: limit),
                             b.deformationBrake(limit: limit), d.wx, d.wy, d.areaTerm, d.regionTerm,
                             d.worstRegion, d.regionRatio))
            }
        }
    }
}

// MARK: - 量具四：拖拽形变后的膜高频抽动（第 17 条，1.1.0 回归）

struct DFJitter {
    /// 抓取点邻域顶点的逐帧位移均方根，mm/帧。
    var localRMS = 0.0
    /// 同一批顶点的位移**二阶差分**均值，mm：二阶差分把低频的整体漂移滤掉，只剩来回抽动。
    var localHF = 0.0
    /// 全身顶点的逐帧位移均方根，mm/帧。
    var bodyRMS = 0.0
    var bodyHF = 0.0
    /// 抓取合力的逐帧极差与「衰减系数小于 1 的帧占比」「衰减系数的帧间翻转次数占比」。
    var forceRange = 0.0
    var fadeBelowOneShare = 0.0
    var fadeFlipShare = 0.0
    var brakeBelowOneShare = 0.0
    var meanForce = 0.0
    /// 每帧的连续碰撞检测命中数与解缠命中数（判「屏障有没有真的被冲过去」）。
    var ccdPerFrame = 0.0
    var untanglePerFrame = 0.0
    var selfCandidatesPerFrame = 0.0
}

/// 抓住离质心最远的那个顶点，把光标沿「顶点到质心」方向拖进主腔到 `depth` 倍半径处停住，
/// 停住后跑 `holdFrames` 帧，量抓取点邻域与全身的抖动。
func dfJitterCase(shape: BalloonShape, state: String, depth: Double,
                  pullFrames: Int, holdFrames: Int, neighbors: Int, scene: String = "floor") -> DFJitter {
    // 自由空间里「把一个表面点拖进球内」是拖不出形变的：球没有任何约束，整只跟着平移直到锚点追上光标
    // （实测七个形状合力都收敛到 0 到 2 N 之间、抖动读数全是 1e-3 量级）。实机里球是靠在什么东西上的，
    // 所以默认场景取「常重力、落在屏幕下沿硬边界上」，抓**最上面**那个顶点往下压进主腔：
    // 地面挡住整体平移，形变才真的发生。
    let gravity = scene == "free" ? 0.0 : PhysicsConstants.standardGravity
    let (world, obstacles) = dfMakeWorld(gravity: gravity)
    for a in dfLoadAssets() { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.registerMesh(a)]) }
    let start = scene == "free" ? Vector2(x: 1.15, y: 0.75) : Vector2(x: 1.15, y: 0.20)
    let id = dfSpawn(world, obstacles, shape: shape, at: start, state: state)
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    let body = world.body(of: id)!
    let c0 = body.centroid
    var far = 0
    var farD = -1.0
    for i in 0..<body.vertexCount {
        let ri = body.regionOfVertex[i]
        if ri >= 0 && body.regions[ri].name == "nozzle" { continue }
        let r = body.positions[i] - c0
        // 自由场景取离质心最远的顶点；靠地场景取「最上面」的顶点（往下压才有地面顶着）
        let d = scene == "free" ? r.length : r.y
        if d > farD { farD = d; far = i }
    }
    if scene != "free" { farD = body.positions[far].distance(to: c0) }
    let p0 = body.positions[far]
    let u = (p0 - c0).normalized(or: Vector2(x: 1, y: 0))
    let goal = c0 + u * (farD * (1.0 - depth))
    var cmds: [WorldCommand] = [.grabBegin(id: id, worldPoint: p0)]
    for f in 0..<pullFrames {
        let t = Double(f + 1) / Double(pullFrames)
        let p = p0 + (goal - p0) * t
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds + [.grabMove(worldPoint: p)])
        cmds = []
    }
    // 抓取点邻域：环上离被抓顶点最近的 `neighbors` 个顶点
    var watch: [Int] = []
    let n = body.vertexCount
    for k in 0...(neighbors / 2) {
        watch.append((far + k) % n)
        if k > 0 { watch.append((far - k + n) % n) }
    }
    watch = Array(Set(watch)).sorted()
    var prev = watch.map { body.positions[$0] }
    var prevDelta = [Vector2](repeating: .zero, count: watch.count)
    var prevAll = (0..<n).map { body.positions[$0] }
    var prevAllDelta = [Vector2](repeating: .zero, count: n)
    var localSq = 0.0, localHF = 0.0, bodySq = 0.0, bodyHF = 0.0
    var fMin = Double.infinity, fMax = -Double.infinity, fSum = 0.0
    var fadeLow = 0, fadeFlip = 0, brakeLow = 0
    var lastFadeLow = false
    var samples = 0
    ContactSolver.diagnosticCounters = true
    ContactSolver.diagnosticCCDHits = 0
    ContactSolver.diagnosticUntangleHits = 0
    ContactSolver.diagnosticSelfCandidates = 0
    var ccd0 = 0, unt0 = 0, cand0 = 0
    // 前 30 帧当作过渡，不计入
    for f in 0..<holdFrames {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.grabMove(worldPoint: goal)])
        let b = world.body(of: id)!
        var lsq = 0.0, lhf = 0.0
        for (k, v) in watch.enumerated() {
            let d = b.positions[v] - prev[k]
            if f >= 30 { lsq += d.lengthSquared; lhf += (d - prevDelta[k]).length }
            prev[k] = b.positions[v]
            prevDelta[k] = d
        }
        var bsq = 0.0, bhf = 0.0
        for v in 0..<n {
            let d = b.positions[v] - prevAll[v]
            if f >= 30 { bsq += d.lengthSquared; bhf += (d - prevAllDelta[v]).length }
            prevAll[v] = b.positions[v]
            prevAllDelta[v] = d
        }
        if f == 29 {
            ccd0 = ContactSolver.diagnosticCCDHits
            unt0 = ContactSolver.diagnosticUntangleHits
            cand0 = ContactSolver.diagnosticSelfCandidates
        }
        if f >= 30 {
            localSq += lsq / Double(watch.count)
            localHF += lhf / Double(watch.count)
            bodySq += bsq / Double(n)
            bodyHF += bhf / Double(n)
            let force = PhysicsWorld.diagnosticGrabForce
            fMin = Swift.min(fMin, force); fMax = Swift.max(fMax, force); fSum += force
            let low = PhysicsWorld.diagnosticGrabPenFade < 0.999
            if low { fadeLow += 1 }
            if low != lastFadeLow { fadeFlip += 1 }
            lastFadeLow = low
            if PhysicsWorld.diagnosticGrabDeformBrake < 0.999 { brakeLow += 1 }
            samples += 1
        }
    }
    _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.grabEnd])
    var r = DFJitter()
    guard samples > 0 else { return r }
    r.localRMS = (localSq / Double(samples)).squareRoot() * 1000
    r.localHF = localHF / Double(samples) * 1000
    r.bodyRMS = (bodySq / Double(samples)).squareRoot() * 1000
    r.bodyHF = bodyHF / Double(samples) * 1000
    r.forceRange = fMax - fMin
    r.meanForce = fSum / Double(samples)
    r.fadeBelowOneShare = Double(fadeLow) / Double(samples)
    r.fadeFlipShare = Double(fadeFlip) / Double(samples)
    r.brakeBelowOneShare = Double(brakeLow) / Double(samples)
    r.ccdPerFrame = Double(ContactSolver.diagnosticCCDHits - ccd0) / Double(samples)
    r.untanglePerFrame = Double(ContactSolver.diagnosticUntangleHits - unt0) / Double(samples)
    r.selfCandidatesPerFrame = Double(ContactSolver.diagnosticSelfCandidates - cand0) / Double(samples)
    ContactSolver.diagnosticCounters = false
    return r
}

/// 变体开关（`--variants`）：base 当前默认；nofade 关抓取力衰减；noccd 关自碰撞 CCD；
/// noear 关一致侧推开；nountangle 关解缠刚体补偿；none 四项全关（约等于 1.0.0 的核心行为）。
func dfApplyVariant(_ v: String) -> () -> Void {
    let fade = ContactSolver.grabPenetrationFade
    let ccd = ContactSolver.selfCCDEnabled
    let ear = ContactSolver.earFixMode
    let unt = ContactSolver.untangleRigidCompensation
    let gate = ContactSolver.grabFadeGate
    let floorValue = ContactSolver.grabPenetrationFadeFloor
    let gapFloor = ContactSolver.grabFadeGapFloor
    let slew = PhysicsWorld.grabBrakeSlewEnabled
    let wmul = PhysicsWorld.grabMaxForceWeightMultiple
    switch v {
    case "nofade": ContactSolver.grabPenetrationFade = false
    case "always": ContactSolver.grabFadeGate = "always"
    case "skin": ContactSolver.grabFadeGate = "skin"
    case "barrier": ContactSolver.grabFadeGate = "barrier"
    case "noslew": PhysicsWorld.grabBrakeSlewEnabled = false
    case "w1": PhysicsWorld.grabMaxForceWeightMultiple = 1.0
    case "w3": PhysicsWorld.grabMaxForceWeightMultiple = 3.0
    case "gap0": ContactSolver.grabFadeGapFloor = 0
    case "gap05": ContactSolver.grabFadeGapFloor = 0.0005
    case "gap1": ContactSolver.grabFadeGapFloor = 0.001
    case "floor15": ContactSolver.grabPenetrationFadeFloor = 0.15
    case "floor25": ContactSolver.grabPenetrationFadeFloor = 0.25
    case "floor35": ContactSolver.grabPenetrationFadeFloor = 0.35
    case "floor50": ContactSolver.grabPenetrationFadeFloor = 0.50
    case "always+floor25":
        ContactSolver.grabFadeGate = "always"
        ContactSolver.grabPenetrationFadeFloor = 0.25
    case "noccd": ContactSolver.selfCCDEnabled = false
    case "noear": ContactSolver.earFixMode = "off"
    case "nountangle": ContactSolver.untangleRigidCompensation = false
    case "none":
        ContactSolver.grabPenetrationFade = false
        ContactSolver.selfCCDEnabled = false
        ContactSolver.earFixMode = "off"
        ContactSolver.untangleRigidCompensation = false
    default: break
    }
    return {
        ContactSolver.grabPenetrationFade = fade
        ContactSolver.selfCCDEnabled = ccd
        ContactSolver.earFixMode = ear
        ContactSolver.untangleRigidCompensation = unt
        ContactSolver.grabFadeGate = gate
        ContactSolver.grabPenetrationFadeFloor = floorValue
        ContactSolver.grabFadeGapFloor = gapFloor
        PhysicsWorld.grabBrakeSlewEnabled = slew
        PhysicsWorld.grabMaxForceWeightMultiple = wmul
    }
}

func dfRunJitter(depths: [Double], states: [String], variants: [String], holdFrames: Int, scene: String) {
    print("场景\t形状\t状态\t深度\t变体\t抓点邻域RMS_mm/帧\t抓点邻域二阶差_mm\t全身RMS_mm/帧\t全身二阶差_mm\t合力极差_N\t合力均_N\t衰减<1帧占比\t衰减翻转占比\t刹车<1帧占比\tCCD/帧\t解缠/帧\t自碰撞候选/帧")
    for shape in dfShapes {
        for state in states {
            for depth in depths {
                for variant in variants {
                    let restore = dfApplyVariant(variant)
                    let r = dfJitterCase(shape: shape, state: state, depth: depth,
                                         pullFrames: 60, holdFrames: holdFrames, neighbors: 8, scene: scene)
                    restore()
                    print(String(format: "%@\t%@\t%@\t%.2f\t%@\t%.4f\t%.4f\t%.4f\t%.4f\t%.4f\t%.4f\t%.3f\t%.3f\t%.3f\t%.2f\t%.2f\t%.1f",
                                 scene, shape.rawValue, state, depth, variant,
                                 r.localRMS, r.localHF, r.bodyRMS, r.bodyHF, r.forceRange, r.meanForce,
                                 r.fadeBelowOneShare, r.fadeFlipShare, r.brakeBelowOneShare,
                                 r.ccdPerFrame, r.untanglePerFrame, r.selfCandidatesPerFrame))
                }
            }
        }
    }
}

// MARK: - 量具三：两只球的接触（第 8 条）

/// 轮廓环顶点表（多环时取全部环，按环分开）。
func dfRings(_ b: SoftBalloon) -> [[Int]] {
    b.loopRanges.map { r in Array(r.start..<(r.start + r.count)) }
}

func dfPointInside(_ p: Vector2, _ b: SoftBalloon) -> Bool {
    var inside = false
    for ring in dfRings(b) {
        var flag = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let a = b.positions[ring[i]], c = b.positions[ring[j]]
            if (a.y > p.y) != (c.y > p.y) {
                let t = (p.y - a.y) / (c.y - a.y)
                if a.x + t * (c.x - a.x) > p.x { flag = !flag }
            }
            j = i
        }
        // 外环在前：外环内、孔环外才算内部
        if ring == dfRings(b).first! { inside = flag } else if flag { return false }
    }
    return inside
}

func dfDistanceToContour(_ p: Vector2, _ b: SoftBalloon) -> Double {
    var best = Double.infinity
    for ring in dfRings(b) {
        for i in 0..<ring.count {
            let a = b.positions[ring[i]], c = b.positions[ring[(i + 1) % ring.count]]
            best = Swift.min(best, PolygonMath.closestPoint(on: a, c, to: p).distance(to: p))
        }
    }
    return best
}

func dfInsideCount(_ a: SoftBalloon, _ b: SoftBalloon) -> (count: Int, maxDepth: Double) {
    var n = 0
    var deep = 0.0
    for ring in dfRings(a) {
        for v in ring where dfPointInside(a.positions[v], b) {
            n += 1
            deep = Swift.max(deep, dfDistanceToContour(a.positions[v], b))
        }
    }
    return (n, deep)
}

func dfMinGap(_ a: SoftBalloon, _ b: SoftBalloon) -> Double {
    var best = Double.infinity
    for ring in dfRings(a) {
        for v in ring { best = Swift.min(best, dfDistanceToContour(a.positions[v], b)) }
    }
    return best
}

struct DFPairResult {
    var firstTouchFrame = -1
    var maxInsideA = 0
    var maxInsideB = 0
    var insideEndA = 0
    var insideEndB = 0
    var gapEnd = 0.0
    var centroidDistStart = 0.0
    var centroidDistEnd = 0.0
    var travelA = 0.0
    var travelB = 0.0
    var speedEnd = 0.0
    var maxSpeed = 0.0
    var pathA = 0.0
    var pathB = 0.0
    var wrapHits = 0
    var intrusionPairs = 0
    var minAgreement = 1.0
    var wrapMaxFraction = 0.0
    var separated = false
}

/// 两只球：A 从右上以 `speed` 撞向静止的 B，随后跑 `frames` 帧看会不会黏住／乱动。
func dfPairCase(shapeA: BalloonShape, stateA: String, shapeB: BalloonShape, stateB: String,
                speed: Double, frames: Int, gravity: Double, earMode: String, verbose: Bool) -> DFPairResult {
    let savedEar = ContactSolver.earFixMode
    ContactSolver.earFixMode = earMode
    defer { ContactSolver.earFixMode = savedEar }
    let (world, obstacles) = dfMakeWorld(gravity: gravity)
    for a in dfLoadAssets() { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.registerMesh(a)]) }
    let posB = Vector2(x: 1.15, y: 0.62)
    let posA = Vector2(x: 1.15, y: 1.05)
    let idB = dfSpawn(world, obstacles, shape: shapeB, at: posB, state: stateB)
    let idA = dfSpawn(world, obstacles, shape: shapeA, at: posA, state: stateA)
    // 上一步给 A 静置时 B 也在跑，再一起静置一小段
    for _ in 0..<60 {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        world.setVelocity(of: idA, .zero); world.setVelocity(of: idB, .zero)
        world.translate(id: idA, by: posA - world.body(of: idA)!.centroid)
        world.translate(id: idB, by: posB - world.body(of: idB)!.centroid)
    }
    world.setVelocity(of: idA, Vector2(x: 0, y: -speed))
    world.setVelocity(of: idB, .zero)
    ContactSolver.diagnosticCounters = true
    ContactSolver.diagnosticWrapHits = 0
    ContactSolver.diagnosticIntrusionPairs = 0
    ContactSolver.diagnosticMinAgreement = 1.0
    ContactSolver.diagnosticWrapMaxFraction = 0.0
    ContactSolver.diagnosticWrapMinFraction = 1.0
    var r = DFPairResult()
    let a0 = world.body(of: idA)!.centroid, b0 = world.body(of: idB)!.centroid
    r.centroidDistStart = a0.distance(to: b0)
    var prevA = a0, prevB = b0
    if verbose { print("帧\tA陷入\tB陷入\t间隙_mm\t质心距_mm\tA速_mm/s\tB速_mm/s\t缠绕累计") }
    for f in 0..<frames {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        let ba = world.body(of: idA)!, bb = world.body(of: idB)!
        let ca = ba.centroid, cb = bb.centroid
        r.pathA += ca.distance(to: prevA)
        r.pathB += cb.distance(to: prevB)
        let va = ca.distance(to: prevA) * 60, vb = cb.distance(to: prevB) * 60
        r.maxSpeed = Swift.max(r.maxSpeed, Swift.max(va, vb))
        prevA = ca; prevB = cb
        if f % 30 == 0 || f == frames - 1 {
            let ia = dfInsideCount(ba, bb), ib = dfInsideCount(bb, ba)
            r.maxInsideA = Swift.max(r.maxInsideA, ia.count)
            r.maxInsideB = Swift.max(r.maxInsideB, ib.count)
            if r.firstTouchFrame < 0 && (ia.count > 0 || ib.count > 0) { r.firstTouchFrame = f }
            if verbose {
                print(String(format: "%d\t%d\t%d\t%.2f\t%.1f\t%.1f\t%.1f\t%d", f, ia.count, ib.count,
                             dfMinGap(ba, bb) * 1000, ca.distance(to: cb) * 1000, va * 1000, vb * 1000,
                             ContactSolver.diagnosticWrapHits))
            }
        }
    }
    let ba = world.body(of: idA)!, bb = world.body(of: idB)!
    let ia = dfInsideCount(ba, bb), ib = dfInsideCount(bb, ba)
    r.insideEndA = ia.count
    r.insideEndB = ib.count
    r.gapEnd = dfMinGap(ba, bb)
    r.centroidDistEnd = ba.centroid.distance(to: bb.centroid)
    r.travelA = ba.centroid.distance(to: a0)
    r.travelB = bb.centroid.distance(to: b0)
    r.speedEnd = Swift.max(ba.maxSpeed(), bb.maxSpeed())
    r.wrapHits = ContactSolver.diagnosticWrapHits
    r.intrusionPairs = ContactSolver.diagnosticIntrusionPairs
    r.minAgreement = ContactSolver.diagnosticMinAgreement
    r.wrapMaxFraction = ContactSolver.diagnosticWrapMaxFraction
    r.separated = ia.count == 0 && ib.count == 0 && r.gapEnd > 0.002
    ContactSolver.diagnosticCounters = false
    return r
}

func dfRunPair(frames: Int, speed: Double, gravity: Double, modes: [String], scenarios: [String], verbose: Bool) {
    print("A形状\tA态\tB形状\tB态\t修法\t分离\tA末陷入\tB末陷入\t末间隙_mm\t末质心距_mm\tA位移_mm\tB位移_mm\tA路程_mm\tB路程_mm\t末最大顶点速_mm/s\t峰质心速_mm/s\t缠绕命中\t陷入对\t最小一致度\t陷入占比上限")
    for scenario in scenarios {
        for shape in dfShapes {
            for mode in modes {
                let (sa, sb, tb): (String, BalloonShape, String)
                switch scenario {
                case "dd": (sa, sb, tb) = ("empty", .bunny, "empty")      // 两只放气态
                case "ds": (sa, sb, tb) = ("empty", .heart, "std")        // 放气态撞标准态
                case "ss": (sa, sb, tb) = ("std", .heart, "std")          // 对照：两只标准态
                default: (sa, sb, tb) = ("empty", .bunny, "empty")
                }
                let r = dfPairCase(shapeA: shape, stateA: sa, shapeB: sb, stateB: tb,
                                   speed: speed, frames: frames, gravity: gravity, earMode: mode, verbose: verbose)
                print(String(format: "%@\t%@\t%@\t%@\t%@\t%@\t%d\t%d\t%.2f\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f\t%d\t%d\t%.3f\t%.3f",
                             shape.rawValue, sa, sb.rawValue, tb, mode, r.separated ? "是" : "否",
                             r.insideEndA, r.insideEndB, r.gapEnd * 1000, r.centroidDistEnd * 1000,
                             r.travelA * 1000, r.travelB * 1000, r.pathA * 1000, r.pathB * 1000,
                             r.speedEnd * 1000, r.maxSpeed * 1000,
                             r.wrapHits, r.intrusionPairs, r.minAgreement, r.wrapMaxFraction))
            }
        }
    }
}

// MARK: - 入口

let dfArgv = CommandLine.arguments
func dfOption(_ name: String) -> String? {
    guard let i = dfArgv.firstIndex(of: name), i + 1 < dfArgv.count, !dfArgv[i + 1].hasPrefix("--") else { return nil }
    return dfArgv[i + 1]
}
func dfDouble(_ name: String, _ fallback: Double) -> Double { dfOption(name).flatMap(Double.init) ?? fallback }
func dfInt(_ name: String, _ fallback: Int) -> Int { dfOption(name).flatMap(Int.init) ?? fallback }
func dfList(_ name: String, _ fallback: [String]) -> [String] {
    dfOption(name).map { $0.split(separator: ",").map(String.init) } ?? fallback
}

if let v = dfOption("--earmode") { ContactSolver.earFixMode = v }
if dfArgv.contains("--nofade") { ContactSolver.grabPenetrationFade = false }
if let v = dfOption("--fadefloor") { ContactSolver.grabPenetrationFadeFloor = Double(v) ?? 0 }
if let v = dfOption("--gapfloor") { ContactSolver.grabFadeGapFloor = Double(v) ?? 0.001 }
if dfArgv.contains("--dirfade") { ContactSolver.grabFadeDirectional = true }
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

if dfArgv.contains("--mass") {
    dfRunMass(states: dfList("--states", ["std", "empty", "max", "water"]))
} else if dfArgv.contains("--jitter") {
    dfRunJitter(depths: (dfOption("--depths").map { $0.split(separator: ",").compactMap { Double($0) } } ?? [0.7, 0.9]),
                states: dfList("--states", ["std"]),
                variants: dfList("--variants", ["base", "nofade", "noccd", "noear", "none"]),
                holdFrames: dfInt("--hold", 330), scene: dfOption("--scene") ?? "floor")
} else if dfArgv.contains("--risk") {
    dfRunRisk(states: dfList("--states", ["std", "empty", "max"]), scenes: dfList("--scenes", ["free", "floor"]))
} else if dfArgv.contains("--asset") {
    dfRunAssetKink()
} else if dfArgv.contains("--kink") {
    dfRunKink(states: dfList("--states", ["std", "empty"]))
} else if dfArgv.contains("--grab") {
    dfRunGrab(speed: dfDouble("--speed", 0.3), travel: dfDouble("--travel", 0.3),
              states: dfList("--states", ["std", "empty", "max"]),
              variants: dfList("--variants", ["base", "nofade"]),
              scenes: dfList("--scenes", ["free", "floor", "pair"]))
} else if dfArgv.contains("--pair") {
    dfRunPair(frames: dfInt("--frames", 600), speed: dfDouble("--speed", 0.6),
              gravity: dfDouble("--gravity", 0), modes: dfList("--modes", ["a", "off"]),
              scenarios: dfList("--scenarios", ["dd", "ds"]), verbose: dfArgv.contains("--verbose"))
} else {
    print("用法：--kink | --grab [--speed --travel --states --variants] | --pair [--frames --speed --modes --scenarios --verbose]")
}
