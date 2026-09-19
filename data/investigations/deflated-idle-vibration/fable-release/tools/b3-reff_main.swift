import Foundation

// b3 对抗验证探针：逐形状逐充气档，按 ContactSolver.project 的**原样算术**复算每个自碰撞对的 r_eff，
// 分环距桶统计改前（selfGoalGapBound=false）与改后的取值。只读，不修改 Sources。
//
// 要回答的问题：A1 的修法对「近端」到底做了什么。
// 代码路径（ContactSolver.swift 第774到795行）：
//   rNear = useGoalBound ? selfContactGapFloor : rPair
//   ring <= selfRadiusNearRing(12) 时 k = 0，于是 r = rNear，与 g 无关；
//   再 r = min(r, max(g/2, floor))，而 max(g/2, floor) >= floor = rNear，所以这一步在近端不起作用。
// 因此凡是有关键形态集的形状，**所有**环距 <= 12 的自碰撞对，半径都由 3 mm 变成 0.541177 mm，
// 与该处的目标形状间距 g 无关，也与充气档无关（标准态、极限态同样变）。
// 本探针就是把这条算术逐对跑一遍，给出「改前 r / 改后 r_eff」的分桶表。
//
// 编译：
//   python3 scripts/dev/amalgamate.py --harness data/investigations/deflated-idle-vibration/fable-release/tools/b3-reff_main.swift -o /private/tmp/balloon-c2-fable/b3/reff.swift
//   swiftc -O /private/tmp/balloon-c2-fable/b3/reff.swift -o /private/tmp/balloon-c2-fable/b3/reff
// 运行（必须在含 Resources/meshes 的目录下）：
//   /private/tmp/balloon-c2-fable/b3/reff

let r3Display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
let r3Dt = 1.0 / 60.0
let r3Pair = 0.003
let r3Self = 0.016
let r3NearRing = 12.0
let r3FarRing = 26.0

func r3Assets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    return names.sorted().compactMap { n in
        guard n.hasSuffix(".balloonmesh"), let d = try? Data(contentsOf: root.appendingPathComponent(n)) else { return nil }
        return try? BalloonMeshAsset.load(d)
    }
}

/// 复刻 project() 里的环距壳：k 由环距线性插值，rNear 由是否启用修法决定。
func r3RingRadius(_ ring: Int, near: Double) -> Double {
    guard r3Self > near else { return near }
    let k = Swift.min(Swift.max((Double(ring) - r3NearRing) / Swift.max(r3FarRing - r3NearRing, 1), 0), 1)
    return near + (r3Self - near) * k
}

func r3Bucket(_ ring: Int) -> String {
    if ring == Int.max { return "跨环" }
    if ring <= 7 { return "环距4到7" }
    if ring <= 11 { return "环距8到11" }
    if ring <= 25 { return "环距12到25" }
    return "环距>=26"
}

let r3Order = ["环距4到7", "环距8到11", "环距12到25", "环距>=26", "跨环"]

struct R3Cell {
    var count = 0
    var beforeSum = 0.0
    var afterSum = 0.0
    var afterMin = Double.infinity
    var afterMax = 0.0
    var reducedCount = 0        // r_eff < r_改前
    var belowFloorPlus = 0      // r_eff <= r_floor（完全落到下限）
    var cappedByGoal = 0        // 封顶那一步真的起了作用（r_eff < r_环距_改后）
}

func r3Measure(shape: BalloonShape, state: String, assets: [BalloonMeshAsset]) -> [String: R3Cell]? {
    var s = PhysicsSettings()
    s.gravity = 0
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [r3Display], windows: [])
    var snap = world.step(realElapsed: r3Dt, obstacles: obstacles,
                          commands: assets.map { .registerMesh($0) } + [.addBalloon(shape: shape, color: .ice, count: 1)])
    while snap.balloons.isEmpty { snap = world.step(realElapsed: r3Dt, obstacles: obstacles, commands: []) }
    let id = snap.balloons.last!.id
    guard let body = world.body(of: id) else { return nil }
    world.translate(id: id, by: Vector2(x: 1.15, y: 0.75) - body.centroid)
    world.setVelocity(of: id, .zero)
    var cmds: [WorldCommand] = []
    switch state {
    case "empty": cmds = [.inflate(id: id, mode: .toEmpty, cursor: nil)]
    case "max": cmds = [.inflate(id: id, mode: .toMax, cursor: nil)]
    default: cmds = []
    }
    for f in 0..<720 {
        _ = world.step(realElapsed: r3Dt, obstacles: obstacles, commands: f == 60 ? cmds : [])
    }
    guard let b = world.body(of: id) else { return nil }
    b.refreshSelfContactGoal()
    guard let goal = b.selfContactGoal, goal.count == b.vertexCount else { return nil }
    // a5 起 `selfContactGapFloor` 是两档语义：<= 0 用球间胶囊半径，> 0 用给定值（见那里的注释）。
    let floor = ContactSolver.selfContactGapFloor > 0 ? ContactSolver.selfContactGapFloor : r3Pair
    var out: [String: R3Cell] = [:]
    // 候选口径与 buildCandidates 一致：同一只球、环距 > 3（`dist<=3` 排掉）
    for v in 0..<b.vertexCount {
        for e in 0..<b.vertexCount {
            let ring = b.ringDistance(v, e)
            if ring != Int.max && ring <= 3 { continue }
            let e1 = b.nextVertex[e]
            if e1 == v || e == v { continue }
            let gv = goal[v]
            let g = gv.distance(to: PolygonMath.closestPoint(on: goal[e], goal[e1], to: gv))
            let before = r3RingRadius(ring, near: r3Pair)
            let ringAfter = r3RingRadius(ring, near: floor)
            let after = Swift.min(ringAfter, Swift.max(g * ContactSolver.selfGoalGapFraction, floor))
            var cell = out[r3Bucket(ring)] ?? R3Cell()
            cell.count += 1
            cell.beforeSum += before
            cell.afterSum += after
            cell.afterMin = Swift.min(cell.afterMin, after)
            cell.afterMax = Swift.max(cell.afterMax, after)
            if after < before - 1e-12 { cell.reducedCount += 1 }
            if after <= floor + 1e-12 { cell.belowFloorPlus += 1 }
            if after < ringAfter - 1e-12 { cell.cappedByGoal += 1 }
            out[r3Bucket(ring)] = cell
        }
    }
    return out
}

// A/B（只读现有 static，不新增旗子）：
// --goalfrac X  ContactSolver.selfGoalGapFraction（默认 1.0）
// --gapfloor X  ContactSolver.selfContactGapFloor（默认 0 即球间胶囊半径 3 mm；
//               给 0.00054117715158862284 就是两层乳胶厚度那一档）
if let i = CommandLine.arguments.firstIndex(of: "--goalfrac"), i + 1 < CommandLine.arguments.count,
   let v = Double(CommandLine.arguments[i + 1]) { ContactSolver.selfGoalGapFraction = v }
if let i = CommandLine.arguments.firstIndex(of: "--gapfloor"), i + 1 < CommandLine.arguments.count,
   let v = Double(CommandLine.arguments[i + 1]) { ContactSolver.selfContactGapFloor = v }

let r3Assets0 = r3Assets()
let r3Shapes: [BalloonShape] = ["round", "heart", "treble", "notes", "donut", "bunny", "rabbit-cookie"].compactMap { BalloonShape(rawValue: $0) }
print(String(format: "# r_floor = %.6f mm, 份额 = %.3f, r_pair = %.1f mm, r_self = %.1f mm, 过渡 %.0f 到 %.0f",
             (ContactSolver.selfContactGapFloor > 0 ? ContactSolver.selfContactGapFloor : r3Pair) * 1000,
             ContactSolver.selfGoalGapFraction, r3Pair * 1000, r3Self * 1000, r3NearRing, r3FarRing))
print("shape\tstate\t桶\t对数\t改前r_mm\t改后r_eff均_mm\t改后最小_mm\t改后最大_mm\t被调小对数\t落到下限对数\tg封顶起作用对数")
for shape in r3Shapes {
    for state in ["std", "empty", "max"] {
        guard let t = r3Measure(shape: shape, state: state, assets: r3Assets0) else {
            print("\(shape.rawValue)\t\(state)\t无关键形态集（r 全部原样）")
            continue
        }
        for bucket in r3Order {
            guard let c = t[bucket], c.count > 0 else { continue }
            print(String(format: "%@\t%@\t%@\t%d\t%.4f\t%.4f\t%.4f\t%.4f\t%d\t%d\t%d",
                         shape.rawValue, state, bucket, c.count,
                         c.beforeSum / Double(c.count) * 1000,
                         c.afterSum / Double(c.count) * 1000,
                         c.afterMin * 1000, c.afterMax * 1000,
                         c.reducedCount, c.belowFloorPlus, c.cappedByGoal))
        }
        fflush(stdout)
    }
}
