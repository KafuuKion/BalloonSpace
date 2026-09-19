import Foundation

// b3 对抗验证探针：放气态穿透与恢复。只读现有内核静态开关，不修改 Sources。
//
// 要回答的问题：A1 的修法把环距 4 到 7 的自碰撞接触间距从 3 mm 降到 0.5412 mm 到 g/2，
// 而 CCD、解缠、带符号内外判定全部从环距 8 起步，那一段只剩一条无符号近距屏障。
// 于是「较薄的接触壳」是否在真实载荷下变成了穿透？
//
// 五个场景（每个都跑 --c2fixoff 改前与默认改后两档）：
//   a 重力落地静置 600 帧
//   b 窗口从上方压到高度 50% 保持 240 帧再移开，再安定 240 帧
//   c 沿地板抓取拖动 0.3 m/s 300 mm
//   d 放气静置 300 帧后 toStandard 480 帧（再充气恢复）
//   e 5 N 按压 120 帧后松手，安定 240 帧
//
// 量（口径与 PhysicsWorld.hasTrueSelfIntersection 一致：环距 > foldSelfIntersectionMinRing=3，排除 nozzle 区）：
//   cross_peak / cross_end  真自交边对数的峰值与末态
//   min_gap_mm              全程「顶点到同球非邻边」的最小距离（环距 > 3，排除 nozzle），以及取到它的环距
//   min_gap47_mm            只看环距 4 到 7 那一段的最小距离（修法把这一段的屏障半径从 3 mm 降下来了）
//   cross_ring_min          出现过的交叉边对里的最小环距（改前该值应当 >= 8 一类，出现 4 到 7 即为新穿透面）
//   cross_frames47          存在环距 4 到 7 交叉的帧数
//   vel_end                 末帧去刚体形变速度 RMS
//   area_ratio / lambda_max 末帧腔面积比标准与逐边最大拉伸
//
// 编译：
//   python3 scripts/dev/amalgamate.py --harness data/investigations/deflated-idle-vibration/fable-release/tools/b3-penetration_main.swift -o /private/tmp/balloon-c2-fable/b3/pen.swift
//   swiftc -O /private/tmp/balloon-c2-fable/b3/pen.swift -o /private/tmp/balloon-c2-fable/b3/pen
// 运行（必须在含 Resources/meshes 的目录下）：
//   /private/tmp/balloon-c2-fable/b3/pen --shapes treble,notes --scenes a,b,c,d,e [--c2fixoff]

var b3Seed: UInt64 = 7
var b3FHold = 300
let b3Display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
let b3Dt = 1.0 / 60.0

func b3Assets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    return names.sorted().compactMap { name in
        guard name.hasSuffix(".balloonmesh"), let d = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? BalloonMeshAsset.load(d)
    }
}

func b3IsNozzle(_ b: SoftBalloon, _ i: Int) -> Bool {
    guard b.regionOfVertex[i] >= 0 else { return false }
    return b.regions[b.regionOfVertex[i]].name == "nozzle"
}

struct B3Scan {
    var crossings = 0
    var crossRingMin = Int.max
    var hasCross47 = false
    var minGap = Double.infinity
    var minGapRing = -1
    var minGap47 = Double.infinity
}

/// 一帧的扫描：交叉边对（与 `hasTrueSelfIntersection` 同口径）+ 顶点到非邻边的最小距离。
func b3Scan(_ b: SoftBalloon) -> B3Scan {
    var out = B3Scan()
    let minRing = SoftBalloon.foldSelfIntersectionMinRing
    for loop in b.loopRanges {
        guard loop.count > 2 * minRing + 1 else { continue }
        for a in 0..<loop.count {
            let i = loop.start + a
            if b3IsNozzle(b, i) { continue }
            let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
            for c in (a + 1)..<loop.count {
                let ring = Swift.min(c - a, loop.count - (c - a))
                guard ring > minRing else { continue }
                let j = loop.start + c
                if b3IsNozzle(b, j) { continue }
                let b1 = b.positions[j], b2 = b.positions[b.nextVertex[j]]
                if PolygonMath.segmentsIntersect(a1, a2, b1, b2) {
                    out.crossings += 1
                    if ring < out.crossRingMin { out.crossRingMin = ring }
                    if ring >= 4 && ring <= 7 { out.hasCross47 = true }
                }
                // 顶点 i 到边 (j, next j) 的距离：用同一对的环距
                let d = b.positions[i].distance(to: PolygonMath.closestPoint(on: b1, b2, to: b.positions[i]))
                if d < out.minGap { out.minGap = d; out.minGapRing = ring }
                if ring >= 4 && ring <= 7 && d < out.minGap47 { out.minGap47 = d }
            }
        }
    }
    return out
}

func b3DeformationVelocityRMS(_ b: SoftBalloon) -> Double {
    let m = b.masses.reduce(0, +)
    guard m > 1e-12 else { return 0 }
    let (_, vc, omega) = b.rigidVelocity()
    let com = b.centroid
    var sum = 0.0
    for i in b.positions.indices {
        let r = b.positions[i] - com
        let res = b.velocities[i] - vc - Vector2(x: -omega * r.y, y: omega * r.x)
        sum += b.masses[i] * res.dot(res)
    }
    return (sum / m).squareRoot()
}

func b3AreaRatio(_ b: SoftBalloon) -> Double {
    var area = 0.0, std = 0.0
    for r in b.regions where !r.isThroat {
        area += Swift.max(r.area, 0)
        std += Swift.max(r.standardArea, 0)
    }
    return std > 1e-12 ? area / std : 0
}

struct B3Result {
    var crossPeak = 0
    var crossEnd = 0
    var crossRingMin = Int.max
    var crossFrames47 = 0
    var minGap = Double.infinity
    var minGapRing = -1
    var minGap47 = Double.infinity
    var velEnd = 0.0
    var velPeak = 0.0
    var areaRatio = 0.0
    var lambdaMax = 0.0
}

/// 出生一只球、摆位、放气到空、静置安定。
func b3Spawn(_ world: PhysicsWorld, _ obstacles: ObstacleSnapshot, shape: BalloonShape,
             at p: Vector2, settle: Int = 420) -> BalloonID {
    var snap = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [.addBalloon(shape: shape, color: .ice, count: 1)])
    while snap.balloons.isEmpty { snap = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    let body = world.body(of: id)!
    world.translate(id: id, by: p - body.centroid)
    world.setVelocity(of: id, .zero)
    for f in 0..<settle {
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles,
                       commands: f == 60 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : [])
    }
    return id
}

func b3MakeWorld(gravity: Double) -> (PhysicsWorld, ObstacleSnapshot) {
    var s = PhysicsSettings()
    s.gravity = gravity
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: b3Seed))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [b3Display], windows: [])
    for a in b3Assets() { _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [.registerMesh(a)]) }
    return (world, obstacles)
}

func b3Accumulate(_ r: inout B3Result, _ body: SoftBalloon) {
    let s = b3Scan(body)
    r.crossPeak = Swift.max(r.crossPeak, s.crossings)
    r.crossEnd = s.crossings
    if s.crossRingMin < r.crossRingMin { r.crossRingMin = s.crossRingMin }
    if s.hasCross47 { r.crossFrames47 += 1 }
    if s.minGap < r.minGap { r.minGap = s.minGap; r.minGapRing = s.minGapRing }
    if s.minGap47 < r.minGap47 { r.minGap47 = s.minGap47 }
    r.velPeak = Swift.max(r.velPeak, b3DeformationVelocityRMS(body))
}

/// `--detail`：把末帧全部交叉边对逐对打印出来（环距、两端顶点、所属区域），给复现定位用。
func b3PrintCrossings(_ b: SoftBalloon, tag: String) {
    let minRing = SoftBalloon.foldSelfIntersectionMinRing
    func regionName(_ i: Int) -> String {
        let r = b.regionOfVertex[i]
        return r >= 0 ? b.regions[r].name : "-"
    }
    for loop in b.loopRanges {
        guard loop.count > 2 * minRing + 1 else { continue }
        for a in 0..<loop.count {
            let i = loop.start + a
            if b3IsNozzle(b, i) { continue }
            let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
            for c in (a + 1)..<loop.count {
                let ring = Swift.min(c - a, loop.count - (c - a))
                guard ring > minRing else { continue }
                let j = loop.start + c
                if b3IsNozzle(b, j) { continue }
                if PolygonMath.segmentsIntersect(a1, a2, b.positions[j], b.positions[b.nextVertex[j]]) {
                    print(String(format: "#交叉 %@ 环距%d 边(%d,%d)区%@ × 边(%d,%d)区%@",
                                 tag, ring, i, b.nextVertex[i], regionName(i),
                                 j, b.nextVertex[j], regionName(j)))
                }
            }
        }
    }
}

func b3Finish(_ r: inout B3Result, _ body: SoftBalloon) {
    r.velEnd = b3DeformationVelocityRMS(body)
    r.areaRatio = b3AreaRatio(body)
    r.lambdaMax = body.edgeLambdas().max() ?? 0
}

// MARK: - 场景

/// a 重力落地静置 600 帧
func b3SceneFall(_ shape: BalloonShape) -> B3Result {
    let (world, obstacles) = b3MakeWorld(gravity: PhysicsConstants.standardGravity)
    let id = b3Spawn(world, obstacles, shape: shape, at: Vector2(x: 0.7, y: 0.75))
    var r = B3Result()
    for _ in 0..<600 {
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    if let body = world.body(of: id) { b3Finish(&r, body) }
    return r
}

/// b 窗口从上方压到球高的 50%，保持 240 帧，再移开，再安定 240 帧
func b3SceneWindow(_ shape: BalloonShape) -> B3Result {
    let (world, obstacles0) = b3MakeWorld(gravity: PhysicsConstants.standardGravity)
    let id = b3Spawn(world, obstacles0, shape: shape, at: Vector2(x: 0.7, y: 0.75))
    // 先落到地板上安定
    var obstacles = obstacles0
    for _ in 0..<240 { _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: []) }
    guard let body0 = world.body(of: id) else { return B3Result() }
    let box = body0.boundingBox
    let targetTop = box.minY + (box.maxY - box.minY) * 0.5
    var r = B3Result()
    // 窗口是一块很宽的板，从球顶上方降下来
    let wide = BoardRect(x: box.minX - 0.3, y: 0, width: (box.maxX - box.minX) + 0.6, height: 0.6)
    func windowAt(_ top: Double, _ prevTop: Double?, _ vy: Double) -> WindowObstacle {
        WindowObstacle(id: 1, frame: BoardRect(x: wide.x, y: top, width: wide.width, height: wide.height),
                       previousFrame: prevTop.map { BoardRect(x: wide.x, y: $0, width: wide.width, height: wide.height) },
                       velocity: Vector2(x: 0, y: vy), layer: .normal, cornerRadius: 0.01)
    }
    let startTop = box.maxY + 0.05
    let downFrames = 120
    var prev = startTop
    for f in 0..<downFrames {
        let t = Double(f + 1) / Double(downFrames)
        let top = startTop + (targetTop - startTop) * t
        let vy = (top - prev) / b3Dt
        obstacles = ObstacleSnapshot(timestamp: Double(f) * b3Dt, displays: [b3Display], windows: [windowAt(top, prev, vy)])
        prev = top
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    for f in 0..<240 {
        obstacles = ObstacleSnapshot(timestamp: Double(downFrames + f) * b3Dt, displays: [b3Display],
                                     windows: [windowAt(targetTop, targetTop, 0)])
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    obstacles = ObstacleSnapshot(timestamp: 0, displays: [b3Display], windows: [])
    for _ in 0..<240 {
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    if let body = world.body(of: id) { b3Finish(&r, body) }
    return r
}

/// c 沿地板抓取拖动 0.3 m/s 300 mm
func b3SceneDrag(_ shape: BalloonShape) -> B3Result {
    let (world, obstacles) = b3MakeWorld(gravity: PhysicsConstants.standardGravity)
    let id = b3Spawn(world, obstacles, shape: shape, at: Vector2(x: 0.7, y: 0.14))
    for _ in 0..<120 { _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: []) }
    guard let body0 = world.body(of: id) else { return B3Result() }
    var point = body0.centroid
    var cmds: [WorldCommand] = [.grabBegin(id: id, worldPoint: point)]
    for _ in 0..<30 { _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: cmds); cmds = [] }
    var r = B3Result()
    let travel = 0.3, speed = 0.3
    let frames = Swift.max(Int(travel / speed * 60.0), 1)
    let step = travel / Double(frames)
    for _ in 0..<frames {
        point = point + Vector2(x: step, y: 0)
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [.grabMove(worldPoint: point)])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [.grabEnd])
    for _ in 0..<180 {
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    if let body = world.body(of: id) { b3Finish(&r, body) }
    return r
}

/// d 放气静置 300 帧后 toStandard 480 帧（再充气恢复）
func b3SceneReinflate(_ shape: BalloonShape) -> B3Result {
    let (world, obstacles) = b3MakeWorld(gravity: 0)
    let id = b3Spawn(world, obstacles, shape: shape, at: Vector2(x: 1.15, y: 0.75))
    var r = B3Result()
    for _ in 0..<300 {
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    for f in 0..<480 {
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles,
                       commands: f == 0 ? [.inflate(id: id, mode: .toStandard, cursor: nil)] : [])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    if let body = world.body(of: id) { b3Finish(&r, body) }
    return r
}

/// f 与 d 同一条轨迹，但充气 480 帧之后再静置 600 帧；统计量只取这 600 帧，
/// 回答「放气后再充气」到底恢复没恢复（d 的末态可能还在充气过渡里）。
func b3SceneReinflateSettle(_ shape: BalloonShape) -> B3Result {
    let (world, obstacles) = b3MakeWorld(gravity: 0)
    let id = b3Spawn(world, obstacles, shape: shape, at: Vector2(x: 1.15, y: 0.75))
    // `--fhold N`：放气后、再充气前的静置帧数（默认300）。同一条判据上换一个起点，
    // 用来区分「真的修好了」和「这一条轨迹碰巧没落进那个坑」。
    for _ in 0..<b3FHold { _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: []) }
    for f in 0..<480 {
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles,
                       commands: f == 0 ? [.inflate(id: id, mode: .toStandard, cursor: nil)] : [])
    }
    var r = B3Result()
    for _ in 0..<600 {
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    if let body = world.body(of: id) {
        b3Finish(&r, body)
        if CommandLine.arguments.contains("--detail") { b3PrintCrossings(body, tag: shape.rawValue + "/f") }
    }
    return r
}

/// e 5 N 按压放气态 120 帧后松手，安定 240 帧
func b3ScenePress(_ shape: BalloonShape) -> B3Result {
    var s = PhysicsSettings()
    s.gravity = 0
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.surfaceForceNewtons = 5.0
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: b3Seed))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [b3Display], windows: [])
    for a in b3Assets() { _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [.registerMesh(a)]) }
    let id = b3Spawn(world, obstacles, shape: shape, at: Vector2(x: 1.15, y: 0.75))
    guard let body0 = world.body(of: id) else { return B3Result() }
    let com = body0.centroid
    let box = body0.boundingBox
    let anchor = Vector2(x: box.minX, y: com.y)
    var r = B3Result()
    var cmds: [WorldCommand] = [.surfaceForceBegin(id: id, worldPoint: anchor, mode: .press, boosted: false)]
    for f in 0..<120 {
        if f > 0 {
            let t = Swift.min(Double(f) / 120.0 * 1.4, 1.0)
            cmds = [.surfaceForceMove(worldPoint: anchor + (com - anchor) * (t * 0.55))]
        }
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: cmds)
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [.surfaceForceEnd])
    for _ in 0..<240 {
        _ = world.step(realElapsed: b3Dt, obstacles: obstacles, commands: [])
        guard let body = world.body(of: id) else { break }
        b3Accumulate(&r, body)
    }
    if let body = world.body(of: id) { b3Finish(&r, body) }
    return r
}

// MARK: - 入口

let b3Argv = CommandLine.arguments
if b3Argv.contains("--c2fixoff") { ContactSolver.selfGoalGapBound = false }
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
if let i = b3Argv.firstIndex(of: "--seed"), i + 1 < b3Argv.count, let s = UInt64(b3Argv[i + 1]) { b3Seed = s }
if let i = b3Argv.firstIndex(of: "--fhold"), i + 1 < b3Argv.count, let s = Int(b3Argv[i + 1]) { b3FHold = s }
func b3Opt(_ n: String) -> String? {
    guard let i = b3Argv.firstIndex(of: n), i + 1 < b3Argv.count, !b3Argv[i + 1].hasPrefix("--") else { return nil }
    return b3Argv[i + 1]
}
let b3Shapes = (b3Opt("--shapes") ?? "treble,notes").split(separator: ",").compactMap { BalloonShape(rawValue: String($0)) }
let b3Scenes = (b3Opt("--scenes") ?? "a,b,c,d,e").split(separator: ",").map(String.init)
// 档位写进 run 列：`floor` 取 `selfContactGapFloor`，`0.541` 是两层乳胶厚度那一档（X），
// `pair` 是「下限用球间胶囊半径」那一档（Y，即 `selfContactGapFloor <= 0`）。
let b3FloorTag = ContactSolver.selfContactGapFloor > 0
    ? String(format: "%.3f", ContactSolver.selfContactGapFloor * 1000)
    : "pair"
let b3Run = b3Argv.contains("--c2fixoff")
    ? "before"
    : "after-ring\(ContactSolver.selfCCDMinRing)-frac\(ContactSolver.selfGoalGapFraction)-floor\(b3FloorTag)"

print("run\tshape\tscene\tcross_peak\tcross_end\tcross_ring_min\tcross_frames47\tmin_gap_mm\tmin_gap_ring\tmin_gap47_mm\tvel_peak\tvel_end\tarea_ratio\tlambda_max\tseconds")
for shape in b3Shapes {
    for scene in b3Scenes {
        let t0 = Date()
        let r: B3Result
        switch scene {
        case "a": r = b3SceneFall(shape)
        case "b": r = b3SceneWindow(shape)
        case "c": r = b3SceneDrag(shape)
        case "d": r = b3SceneReinflate(shape)
        case "e": r = b3ScenePress(shape)
        case "f": r = b3SceneReinflateSettle(shape)
        default: continue
        }
        let dt = Date().timeIntervalSince(t0)
        print(String(format: "%@\t%@\t%@\t%d\t%d\t%@\t%d\t%.4f\t%d\t%@\t%.6e\t%.6e\t%.4f\t%.3f\t%.1f",
                     b3Run, shape.rawValue, scene, r.crossPeak, r.crossEnd,
                     r.crossRingMin == Int.max ? "-" : "\(r.crossRingMin)", r.crossFrames47,
                     r.minGap * 1000, r.minGapRing,
                     r.minGap47.isFinite ? String(format: "%.4f", r.minGap47 * 1000) : "-",
                     r.velPeak, r.velEnd, r.areaRatio, r.lambdaMax, dt))
        fflush(stdout)
    }
}
