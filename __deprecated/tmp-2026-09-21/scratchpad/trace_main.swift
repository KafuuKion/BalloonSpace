import Foundation

// 轨U4：S3单子步的外层轨迹（不提交）。看Phi、梯度范数、步长与slope怎么走。

let tDt = 1.0 / 60.0
let tDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

func tAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    return names.sorted().compactMap { name in
        guard name.hasSuffix(".balloonmesh"), let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? BalloonMeshAsset.load(data)
    }
}

func tMakeWorld(shape: BalloonShape, assets: [BalloonMeshAsset]) -> (PhysicsWorld, BalloonID, ObstacleSnapshot)? {
    var s = PhysicsSettings()
    s.gravity = 0
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    PhysicsWorld.positionSolver = .legacy
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [tDisplay], windows: [])
    let snap = world.step(realElapsed: tDt, obstacles: obstacles,
                          commands: assets.map { .registerMesh($0) } + [.addBalloon(shape: shape, color: .ice, count: 1)])
    guard let id = snap.balloons.last?.id, let body = world.body(of: id) else { return nil }
    world.translate(id: id, by: Vector2(x: 1.15, y: 0.75) - body.centroid)
    world.setVelocity(of: id, .zero)
    return (world, id, obstacles)
}

var tSubstep = 0
var tLimit = 1

func install() {
    UnifiedSolverProbe.sink = { s in
        if s.outer == 0 { tSubstep += 1 }
        guard tSubstep <= tLimit else { return }
        if s.outer % 20 != 0 && s.outer > 4 { return }
        let n = s.x.count
        let h2 = s.dt * s.dt
        var g = [Double](repeating: 0, count: 2 * n)
        for i in 0..<n {
            g[2 * i] = (s.x[i].x - s.predicted[i].x) * s.masses[i] / h2
            g[2 * i + 1] = (s.x[i].y - s.predicted[i].y) * s.masses[i] / h2
        }
        var inertia = 0.0
        for i in 0..<n {
            let o = s.x[i] - s.predicted[i]
            inertia += 0.5 * s.masses[i] * (o.x * o.x + o.y * o.y) / h2
        }
        var gasU = 0.0, uniWorst = 0.0, uniActive = 0
        for row in s.rows {
            if row.kind == .energy {
                for (m, i) in row.indices.enumerated() {
                    g[2 * i] += row.jacobian[m].x * row.value
                    g[2 * i + 1] += row.jacobian[m].y * row.value
                }
            } else if row.kind == .unilateral {
                if row.value < 0 { uniActive += 1; uniWorst = Swift.max(uniWorst, -row.value) }
            }
        }
        _ = gasU
        var gmax = 0.0
        for a in 0..<2 * n { gmax = Swift.max(gmax, abs(g[a])) }
        var dmax = 0.0
        for v in s.d { dmax = Swift.max(dmax, Swift.max(abs(v.x), abs(v.y))) }
        print(String(format: "子步%d 外层%2d | 惯性项%.4e J | |gradPhi|inf=%.4e N | |d|inf=%.4e m | slope=%.4e | 步长%.4e 接受%@ | 违约行%d 最大穿入%.2e",
                     tSubstep, s.outer, inertia, gmax, dmax, s.slope, s.step, s.accepted ? "是" : "否",
                     uniActive, uniWorst))
    }
}

let assets = tAssets()
let tDriver = UnifiedWorldDriver()
tDriver.maxOuter = Int(ProcessInfo.processInfo.environment["U4_OUTER"] ?? "16") ?? 16
PhysicsWorld.unifiedDriver = tDriver
install()

if let (world, id, obstacles) = tMakeWorld(shape: .treble, assets: assets) {
    var commands: [WorldCommand] = [.tieNozzle(id: id)]
    for _ in 0..<120 { _ = world.step(realElapsed: tDt, obstacles: obstacles, commands: commands); commands = [] }
    print("--- S3 treble标准态 ---")
    PhysicsWorld.positionSolver = .unified
    tSubstep = 0
    _ = world.step(realElapsed: tDt, obstacles: obstacles, commands: [])
    PhysicsWorld.positionSolver = .legacy
    print(String(format: "报告：残差%.4e N 外层%d PCG%d 线性相对残差%.2e 活动行%d 梯度兜底%d 拒因%@",
                 PhysicsWorld.lastUnifiedReport.maxForceResidual,
                 PhysicsWorld.lastUnifiedReport.outerIterations,
                 PhysicsWorld.lastUnifiedReport.innerSweeps,
                 PhysicsWorld.lastUnifiedReport.linearRelativeResidual,
                 PhysicsWorld.lastUnifiedReport.activeRowsMax,
                 PhysicsWorld.lastUnifiedReport.gradientFallbacks,
                 PhysicsWorld.lastUnifiedReport.rejection?.rawValue ?? "无"))
}


if let (world, id, obstacles) = tMakeWorld(shape: .treble, assets: assets) {
    var commands: [WorldCommand] = [.tieNozzle(id: id)]
    for _ in 0..<240 { _ = world.step(realElapsed: tDt, obstacles: obstacles, commands: commands); commands = [] }
    commands = [.inflate(id: id, mode: .toEmpty, cursor: nil)]
    for _ in 0..<480 { _ = world.step(realElapsed: tDt, obstacles: obstacles, commands: commands); commands = [] }
    print("--- S4 treble放空 ---")
    PhysicsWorld.positionSolver = .unified
    tSubstep = 0
    _ = world.step(realElapsed: tDt, obstacles: obstacles, commands: [])
    PhysicsWorld.positionSolver = .legacy
    print(String(format: "报告：残差%.4e N 外层%d PCG%d 线性相对残差%.2e 活动行%d 梯度兜底%d 拒因%@",
                 PhysicsWorld.lastUnifiedReport.maxForceResidual,
                 PhysicsWorld.lastUnifiedReport.outerIterations,
                 PhysicsWorld.lastUnifiedReport.innerSweeps,
                 PhysicsWorld.lastUnifiedReport.linearRelativeResidual,
                 PhysicsWorld.lastUnifiedReport.activeRowsMax,
                 PhysicsWorld.lastUnifiedReport.gradientFallbacks,
                 PhysicsWorld.lastUnifiedReport.rejection?.rawValue ?? "无"))
}
