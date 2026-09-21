import Foundation

// 轨U4的预条件子调参micro-bench（不提交）：抓S3与S4第一个子步第一次外层的冻结二次问题，
// 对不同带宽与低秩条数量PCG迭代数与墙钟。

let bDt = 1.0 / 60.0
let bDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

func bAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    return names.sorted().compactMap { name in
        guard name.hasSuffix(".balloonmesh"), let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? BalloonMeshAsset.load(data)
    }
}

func bMakeWorld(shape: BalloonShape, assets: [BalloonMeshAsset]) -> (PhysicsWorld, BalloonID, ObstacleSnapshot)? {
    var s = PhysicsSettings()
    s.gravity = 0
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    PhysicsWorld.positionSolver = .legacy
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [bDisplay], windows: [])
    let snap = world.step(realElapsed: bDt, obstacles: obstacles,
                          commands: assets.map { .registerMesh($0) } + [.addBalloon(shape: shape, color: .ice, count: 1)])
    guard let id = snap.balloons.last?.id, let body = world.body(of: id) else { return nil }
    world.translate(id: id, by: Vector2(x: 1.15, y: 0.75) - body.centroid)
    world.setVelocity(of: id, .zero)
    return (world, id, obstacles)
}

var captured: UnifiedOuterProbeSample?

func bench(_ label: String, _ s: UnifiedOuterProbeSample) {
    let n = s.x.count
    let h2 = s.dt * s.dt
    var g = [Double](repeating: 0, count: 2 * n)
    for i in 0..<n {
        g[2 * i] = (s.x[i].x - s.predicted[i].x) * s.masses[i] / h2
        g[2 * i + 1] = (s.x[i].y - s.predicted[i].y) * s.masses[i] / h2
    }
    for row in s.rows where row.kind == .energy {
        for (m, i) in row.indices.enumerated() {
            g[2 * i] += row.jacobian[m].x * row.value
            g[2 * i + 1] += row.jacobian[m].y * row.value
        }
    }
    let op = UnifiedQuadraticOperator(rows: s.rows, masses: s.masses, dt: s.dt)
    var rhs = g.map { -$0 }
    print("=== \(label)：dim=\(op.dim) 二次行=\(op.rowCount) 约束行=\(s.rows.filter { $0.kind != .energy }.count)")
    for kd in [5, 9, 17, 33, 65] {
        for lr in [0, 2, 8, 16, 32, 64] {
            let t0 = ProcessInfo.processInfo.systemUptime
            let pre = UnifiedBandedPreconditioner(op, lowRankLimit: lr, bandCap: 400, forcedBandwidth: kd)
            let t1 = ProcessInfo.processInfo.systemUptime
            var x = [Double](repeating: 0, count: op.dim)
            let r = UnifiedPCG.solve(op, rhs: rhs, preconditioner: pre, into: &x,
                                     tolerance: 1e-8, maxIterations: 2000)
            let t2 = ProcessInfo.processInfo.systemUptime
            print(String(format: "  kd=%3d(实%3d) 低秩%2d 集总%4d | 迭代%4d 相对残差%.2e | 分解%.0fus 求解%.0fus 合计%.0fus",
                         kd, pre.halfBandwidth, pre.lowRankCount, pre.lumpedRows, r.iterations, r.relative,
                         (t1 - t0) * 1e6, (t2 - t1) * 1e6, (t2 - t0) * 1e6))
        }
    }
    _ = rhs
    rhs = []
}

let assets = bAssets()
let driver = UnifiedWorldDriver()
PhysicsWorld.unifiedDriver = driver

UnifiedSolverProbe.sink = { s in if captured == nil { captured = s } }

if let (world, id, obstacles) = bMakeWorld(shape: .treble, assets: assets) {
    var commands: [WorldCommand] = [.tieNozzle(id: id)]
    for _ in 0..<120 { _ = world.step(realElapsed: bDt, obstacles: obstacles, commands: commands); commands = [] }
    PhysicsWorld.positionSolver = .unified
    captured = nil
    _ = world.step(realElapsed: bDt, obstacles: obstacles, commands: [])
    PhysicsWorld.positionSolver = .legacy
    if let c = captured { bench("S3 treble标准态 首个外层", c) }
}

if let (world, id, obstacles) = bMakeWorld(shape: .treble, assets: assets) {
    var commands: [WorldCommand] = [.tieNozzle(id: id)]
    for _ in 0..<240 { _ = world.step(realElapsed: bDt, obstacles: obstacles, commands: commands); commands = [] }
    commands = [.inflate(id: id, mode: .toEmpty, cursor: nil)]
    for _ in 0..<480 { _ = world.step(realElapsed: bDt, obstacles: obstacles, commands: commands); commands = [] }
    PhysicsWorld.positionSolver = .unified
    captured = nil
    _ = world.step(realElapsed: bDt, obstacles: obstacles, commands: [])
    PhysicsWorld.positionSolver = .legacy
    if let c = captured { bench("S4 treble放空 首个外层", c) }
}

if let (world, id, obstacles) = bMakeWorld(shape: .round, assets: assets) {
    for _ in 0..<120 { _ = world.step(realElapsed: bDt, obstacles: obstacles, commands: []) }
    PhysicsWorld.positionSolver = .unified
    captured = nil
    _ = world.step(realElapsed: bDt, obstacles: obstacles, commands: [])
    PhysicsWorld.positionSolver = .legacy
    if let c = captured { bench("S6/S1 round标准态 首个外层", c) }
}
