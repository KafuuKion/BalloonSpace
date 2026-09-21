import Foundation

// 轨U4第1项的一次性诊断harness（不提交）：在S3与S4的前若干子步上量冻结二次问题
// Q(d) = 0.5 dᵀHd + gᵀd（Q(0) = 0）在内层Gauss-Seidel解d处的符号、slope符号与拒因，
// 并与同一冻结二次问题的稠密精确解d*对照。

let qDt = 1.0 / 60.0
let qDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
let qCenter = Vector2(x: 1.15, y: 0.75)

func qAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    return names.sorted().compactMap { name in
        guard name.hasSuffix(".balloonmesh"), let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? BalloonMeshAsset.load(data)
    }
}

func qMakeWorld(shape: BalloonShape, assets: [BalloonMeshAsset]) -> (PhysicsWorld, BalloonID, ObstacleSnapshot)? {
    var s = PhysicsSettings()
    s.gravity = 0
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    PhysicsWorld.positionSolver = .legacy
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [qDisplay], windows: [])
    let snap = world.step(realElapsed: qDt, obstacles: obstacles,
                          commands: assets.map { .registerMesh($0) } + [.addBalloon(shape: shape, color: .ice, count: 1)])
    guard let id = snap.balloons.last?.id, let body = world.body(of: id) else { return nil }
    world.translate(id: id, by: qCenter - body.centroid)
    world.setVelocity(of: id, .zero)
    return (world, id, obstacles)
}

// MARK: - 稠密对称正定求解（只在诊断里用，规模2n）

func qDenseCholeskySolve(_ a: inout [Double], _ b: inout [Double], _ n: Int) -> Bool {
    for j in 0..<n {
        var d = a[j * n + j]
        for k in 0..<j { d -= a[j * n + k] * a[j * n + k] }
        if d <= 0 { return false }
        d = d.squareRoot()
        a[j * n + j] = d
        if j + 1 < n {
            for i in (j + 1)..<n {
                var v = a[i * n + j]
                for k in 0..<j { v -= a[i * n + k] * a[j * n + k] }
                a[i * n + j] = v / d
            }
        }
    }
    for i in 0..<n {
        var v = b[i]
        for k in 0..<i { v -= a[i * n + k] * b[k] }
        b[i] = v / a[i * n + i]
    }
    for i in stride(from: n - 1, through: 0, by: -1) {
        var v = b[i]
        if i + 1 < n { for k in (i + 1)..<n { v -= a[k * n + i] * b[k] } }
        b[i] = v / a[i * n + i]
    }
    return true
}

struct QStat {
    var substep = 0
    var outer = 0
    var nEnergyStiff = 0
    var nEnergyConst = 0
    var nUni = 0
    var qGS = 0.0
    var qExact = 0.0
    var gdGS = 0.0
    var gdExact = 0.0
    var slope = 0.0
    var dGS = 0.0
    var dExact = 0.0
    var accepted = false
    var step = 0.0
    var feasible = 0.0
    var activeNeg = 0
    var activeNear = 0
    var maxAlphaOverDiag = 0.0
    var minAlphaOverDiag = 0.0
}

var qSamples: [QStat] = []
var qSubstepCounter = 0
var qLimitSubsteps = 3
var qArmed = false

func qInstall() {
    UnifiedSolverProbe.sink = { s in
        guard qArmed, qSubstepCounter <= qLimitSubsteps else { return }
        if s.outer == 0 { qSubstepCounter += 1 }
        guard qSubstepCounter <= qLimitSubsteps else { return }
        let n = s.x.count
        let h2 = s.dt * s.dt
        // g = grad Phi(x) = (M/h²)(x - y) + Σ_energy u·J
        var g = [Double](repeating: 0, count: 2 * n)
        for i in 0..<n {
            g[2 * i] = (s.x[i].x - s.predicted[i].x) * s.masses[i] / h2
            g[2 * i + 1] = (s.x[i].y - s.predicted[i].y) * s.masses[i] / h2
        }
        var stiff = 0, constRows = 0, uni = 0
        var maxAD = 0.0, minAD = Double.infinity
        for row in s.rows {
            switch row.kind {
            case .energy:
                if row.curvature > 0 {
                    stiff += 1
                    let diag = row.diagonal(masses: s.masses)
                    let alpha = 1.0 / (row.curvature * h2)
                    if diag > 0 {
                        maxAD = Swift.max(maxAD, alpha / diag)
                        minAD = Swift.min(minAD, alpha / diag)
                    }
                } else { constRows += 1 }
                for (m, i) in row.indices.enumerated() {
                    g[2 * i] += row.jacobian[m].x * row.value
                    g[2 * i + 1] += row.jacobian[m].y * row.value
                }
            case .unilateral: uni += 1
            case .bilateral: break
            }
        }
        // H = M/h² + Σ_{energy,k>0} k JᵀJ（稠密，只用于诊断）
        var H = [Double](repeating: 0, count: 4 * n * n)
        let dim = 2 * n
        for i in 0..<n {
            H[(2 * i) * dim + 2 * i] = s.masses[i] / h2
            H[(2 * i + 1) * dim + 2 * i + 1] = s.masses[i] / h2
        }
        for row in s.rows where row.kind == .energy && row.curvature > 0 {
            var idx: [Int] = []
            var val: [Double] = []
            for (m, i) in row.indices.enumerated() {
                idx.append(2 * i); val.append(row.jacobian[m].x)
                idx.append(2 * i + 1); val.append(row.jacobian[m].y)
            }
            for a in 0..<idx.count {
                for b in 0..<idx.count {
                    H[idx[a] * dim + idx[b]] += row.curvature * val[a] * val[b]
                }
            }
        }
        var dv = [Double](repeating: 0, count: dim)
        for i in 0..<n { dv[2 * i] = s.d[i].x; dv[2 * i + 1] = s.d[i].y }
        func quad(_ v: [Double]) -> (q: Double, gd: Double, nrm: Double) {
            var hv = [Double](repeating: 0, count: dim)
            for a in 0..<dim {
                var acc = 0.0
                let base = a * dim
                for b in 0..<dim { acc += H[base + b] * v[b] }
                hv[a] = acc
            }
            var quadTerm = 0.0, gd = 0.0, nrm = 0.0
            for a in 0..<dim { quadTerm += v[a] * hv[a]; gd += g[a] * v[a]; nrm += v[a] * v[a] }
            return (0.5 * quadTerm + gd, gd, nrm.squareRoot())
        }
        let gs = quad(dv)
        var A = H
        var rhs = g.map { -$0 }
        var st = QStat()
        if qDenseCholeskySolve(&A, &rhs, dim) {
            let ex = quad(rhs)
            st.qExact = ex.q; st.gdExact = ex.gd; st.dExact = ex.nrm
        } else {
            st.qExact = Double.nan
        }
        // 行结构统计：按tag分组的行数、顶点下标跨度、单向行的活动数
        var byTag: [UInt8: (n: Int, maxSpan: Int)] = [:]
        for row in s.rows {
            let t = row.tag.rawValue
            var span = 0
            if let lo = row.indices.min(), let hi = row.indices.max() { span = hi - lo }
            var e = byTag[t] ?? (0, 0)
            e.n += 1; e.maxSpan = Swift.max(e.maxSpan, span)
            byTag[t] = e
        }
        var activeNeg = 0, activeNear = 0
        for row in s.rows where row.kind == .unilateral {
            if row.value < 0 { activeNeg += 1 }
            if row.value < 1e-4 { activeNear += 1 }
        }
        if s.outer == 0 && qSubstepCounter == 1 {
            let names: [UInt8: String] = [0: "gas", 1: "material", 2: "materialLimit", 3: "hoop", 4: "shape",
                                          5: "grab", 6: "grabDamping", 7: "wall", 8: "selfContact", 9: "window", 10: "other"]
            var parts: [String] = []
            for (t, e) in byTag.sorted(by: { $0.key < $1.key }) {
                parts.append("\(names[t] ?? String(t)) n=\(e.n) maxSpan=\(e.maxSpan)")
            }
            print("行结构：" + parts.joined(separator: "；"))
        }
        st.activeNeg = activeNeg; st.activeNear = activeNear
        st.substep = qSubstepCounter
        st.outer = s.outer
        st.nEnergyStiff = stiff; st.nEnergyConst = constRows; st.nUni = uni
        st.qGS = gs.q; st.gdGS = gs.gd; st.dGS = gs.nrm
        st.slope = s.slope
        st.accepted = s.accepted; st.step = s.step; st.feasible = s.feasible
        st.maxAlphaOverDiag = maxAD; st.minAlphaOverDiag = minAD.isFinite ? minAD : 0
        qSamples.append(st)
    }
}

func qReport(_ label: String) {
    print("=== \(label) ===")
    print("substep,outer,rowsE_k>0,rowsE_k=0,rowsUni,uniC<0,uniC<1e-4,Q(d_GS),Q(d*),gd_GS,gd*,|d_GS|,|d*|,slope,accepted,step,feasible,alpha/diag min,max")
    for s in qSamples {
        print(String(format: "%d,%d,%d,%d,%d,%d,%d,%.6e,%.6e,%.6e,%.6e,%.6e,%.6e,%.6e,%@,%.3e,%.3e,%.3e,%.3e",
                     s.substep, s.outer, s.nEnergyStiff, s.nEnergyConst, s.nUni, s.activeNeg, s.activeNear,
                     s.qGS, s.qExact, s.gdGS, s.gdExact, s.dGS, s.dExact, s.slope,
                     s.accepted ? "yes" : "no", s.step, s.feasible,
                     s.minAlphaOverDiag, s.maxAlphaOverDiag))
    }
    let total = qSamples.count
    let qPos = qSamples.filter { $0.qGS > 0 }.count
    let gdPos = qSamples.filter { !($0.gdGS < 0) }.count
    let gdExPos = qSamples.filter { !($0.gdExact < 0) }.count
    let pinned = qSamples.filter { $0.slope == -1e-300 }.count
    print("汇总：外层样本\(total)；Q(d_GS) > Q(0)的\(qPos)；grad·d_GS >= 0的\(gdPos)；grad·d* >= 0的\(gdExPos)；slope被钉成-1e-300的\(pinned)")
    qSamples.removeAll()
    qSubstepCounter = 0
}

// MARK: - 场景

let assets = qAssets()
let driver = UnifiedWorldDriver()
PhysicsWorld.unifiedDriver = driver
qInstall()

if let (world, id, obstacles) = qMakeWorld(shape: .treble, assets: assets) {
    if let b = world.body(of: id) {
        print("treble vertexCount = \(b.vertexCount), loops = \(b.loopRanges.map { $0.count }), regions = \(b.regions.count)")
    }
    var commands: [WorldCommand] = [.tieNozzle(id: id)]
    for _ in 0..<120 {
        _ = world.step(realElapsed: qDt, obstacles: obstacles, commands: commands)
        commands = []
    }
    PhysicsWorld.positionSolver = .unified
    qArmed = true
    for _ in 0..<2 { _ = world.step(realElapsed: qDt, obstacles: obstacles, commands: []) }
    qArmed = false
    PhysicsWorld.positionSolver = .legacy
    qReport("S3 treble标准态静置 前\(qLimitSubsteps)个子步")
}

if let (world, id, obstacles) = qMakeWorld(shape: .treble, assets: assets) {
    var commands: [WorldCommand] = [.tieNozzle(id: id)]
    for _ in 0..<240 {
        _ = world.step(realElapsed: qDt, obstacles: obstacles, commands: commands)
        commands = []
    }
    commands = [.inflate(id: id, mode: .toEmpty, cursor: nil)]
    for _ in 0..<480 {
        _ = world.step(realElapsed: qDt, obstacles: obstacles, commands: commands)
        commands = []
    }
    PhysicsWorld.positionSolver = .unified
    qArmed = true
    for _ in 0..<2 { _ = world.step(realElapsed: qDt, obstacles: obstacles, commands: []) }
    qArmed = false
    PhysicsWorld.positionSolver = .legacy
    qReport("S4 treble放空静置 前\(qLimitSubsteps)个子步")
}

if let (world, id, obstacles) = qMakeWorld(shape: .round, assets: assets) {
    if let b = world.body(of: id) {
        print("round vertexCount = \(b.vertexCount), loops = \(b.loopRanges.map { $0.count }), regions = \(b.regions.count)")
    }
    for _ in 0..<120 { _ = world.step(realElapsed: qDt, obstacles: obstacles, commands: []) }
    var st = world.settings
    st.surfaceGestureStyle = .normalPress
    st.surfaceForceNewtons = 20
    st.surfaceForceRampSeconds = 1.5
    _ = world.step(realElapsed: qDt, obstacles: obstacles, commands: [.applySettings(st)])
    var pressCommands: [WorldCommand] = []
    if let b = world.body(of: id) {
        let c0 = b.centroid
        var best = -Double.infinity
        for i in 0..<b.vertexCount { best = Swift.max(best, (b.positions[i] - c0).dot(Vector2(x: 1, y: 0))) }
        pressCommands = [.surfaceForceBegin(id: id, worldPoint: c0 + Vector2(x: 1, y: 0) * (best + 0.02),
                                            mode: .press, boosted: false)]
    }
    for _ in 0..<30 {
        _ = world.step(realElapsed: qDt, obstacles: obstacles, commands: pressCommands)
        pressCommands = []
    }
    PhysicsWorld.positionSolver = .unified
    qArmed = true
    for _ in 0..<1 { _ = world.step(realElapsed: qDt, obstacles: obstacles, commands: []) }
    qArmed = false
    PhysicsWorld.positionSolver = .legacy
    qReport("S1 round按压20 N 前\(qLimitSubsteps)个子步")
}
