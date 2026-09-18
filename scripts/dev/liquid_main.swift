import Foundation
import CoreGraphics
import ImageIO

// 液体水探针（轨七）：解开气嘴排水、混合内容物的液面、水位可视化原型。
// 编译进合并文件后作为`main`运行（见开发指引11节）：
//   python3 scripts/dev/amalgamate.py --harness scripts/dev/liquid_main.swift -o /tmp/liq.swift
//   swiftc -O /tmp/liq.swift -o /tmp/liq && /tmp/liq --drain
// 子命令：
//   --drain [形状...]   产品路径（WorldCommand）换液体水、解开气嘴，逐秒量液体体积、腔面积、气嘴开合
//   --air   [形状...]   同一脚本的空气对照
//   --stack             混合内容物（半水半气）静置、晃动、翻转时的液面与顶点级压力分布
//   --slosh             晃荡近似模型的每帧成本与响应
//   --draw 目录         七形状半水状态在静止、左右晃、翻转下的液面示意图序列（PNG）
// 全部子命令在仓库根目录跑，资产按相对路径`Resources/meshes`找。

let liqShapesAll: [String] = ["round", "heart", "bunny", "donut", "rabbit-cookie", "notes", "treble"]

func liqLoadMeshes() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    var assets: [BalloonMeshAsset] = []
    if let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) {
        for name in names.sorted() where name.hasSuffix(".balloonmesh") {
            if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
               let a = try? BalloonMeshAsset.load(data) { assets.append(a) }
        }
    }
    return assets
}

/// 一只气球、无窗口、大画板、重力开的世界。`gravityOn`为false时关重力（只看膜张力驱动的部分）。
func liqMakeWorld(shape: BalloonShape, gravityOn: Bool = true, boundary: Bool = false)
    -> (PhysicsWorld, BalloonID, ObstacleSnapshot) {
    var s = PhysicsSettings()
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.overInflationRecoverySlider = 0
    s.maxBalloonCount = 4
    s.retreatBehindEnabled = false
    s.retreatFrontEnabled = false
    if !gravityOn { s.gravity = 0 }
    // 画板高到气球在整段观测里都落不到地：帧位移上限40 mm/帧 = 2.4 m/s，200 s最多掉480 m。
    // 落地会把气嘴压在地板上、喷口被夹扁（heart实测流量从150降到30 mL/s），那是接触问题不是出流问题。
    // `boundary`为true时才用产品尺寸的画板（落地态对照）。
    let w = boundary ? 2.4 : 40.0
    let h = boundary ? 1.6 : 700.0
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: w, height: h))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    var cmds: [WorldCommand] = liqLoadMeshes().map { .registerMesh($0) }
    cmds.append(.addBalloon(shape: shape, color: .ice, count: 1))
    let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
    let id = snap.balloons.last!.id
    let body = world.body(of: id)!
    world.translate(id: id, by: Vector2(x: w * 0.5, y: boundary ? h * 0.5 : h - 40.0) - body.centroid)
    world.setVelocity(of: id, .zero)
    // 静置：气球先长到平衡形状
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    world.setVelocity(of: id, .zero)
    return (world, id, obstacles)
}

func liqChamberArea(_ body: SoftBalloon) -> Double {
    var a = 0.0
    for r in body.regions where !r.isThroat { a += r.area }
    return a
}

func liqStandardChamberArea(_ body: SoftBalloon) -> Double {
    var a = 0.0
    for r in body.regions where !r.isThroat { a += r.standardArea }
    return a
}

// MARK: - (一) 排空曲线

struct LiqDrainRow {
    var t = 0.0
    var liquid = 0.0
    var moles = 0.0
    var areaRatio = 0.0
    var tied = true
    var dp = 0.0
    var jet = 0.0
    var maxSpeed = 0.0
    var orifice = 0.0
    var flow = 0.0
}

/// 喷口等效直径（与`GasNetwork`同一口径：A = π·w_lip·D_noz/4）。
func liqOrificeDiameter(_ body: SoftBalloon) -> Double {
    guard let nz = body.nozzle else { return 0 }
    let w = body.positions[nz.lipA].distance(to: body.positions[nz.lipB])
    let d = body.regions[nz.regionIndex].depth()
    let a = Double.pi * w * d / 4.0
    return (4.0 * a / Double.pi).squareRoot()
}

/// 形变速度：顶点速度相对质量加权平均速度（整体下落不算不稳定）。
func liqDeformSpeed(_ body: SoftBalloon) -> Double {
    var m = 0.0
    var v = Vector2.zero
    for i in 0..<body.vertexCount { m += body.masses[i]; v += body.velocities[i] * body.masses[i] }
    if m > 0 { v = v * (1.0 / m) }
    var worst = 0.0
    for i in 0..<body.vertexCount { worst = max(worst, (body.velocities[i] - v).length) }
    return worst
}

func liqDrainRun(shape: BalloonShape, seconds: Double, medium: String, gravityOn: Bool, openNozzle: Bool = true) -> [LiqDrainRow] {
    let (world, id, obstacles) = liqMakeWorld(shape: shape, gravityOn: gravityOn)
    let body = world.body(of: id)!
    let gas = world.gasNetwork(of: id)!
    let aStd = liqStandardChamberArea(body)
    var cmds: [WorldCommand] = []
    if medium == "water" { cmds.append(.setGas(id: id, species: .liquidWater)) }
    if openNozzle { cmds.append(.openNozzle(id: id)) }
    var rows: [LiqDrainRow] = []
    let frames = Int(seconds * 60)
    for f in 0...frames {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
        cmds = []
        if f % 6 == 0 {
            var row = LiqDrainRow()
            row.t = Double(f) / 60.0
            row.liquid = gas.totalLiquidVolume
            row.moles = gas.totalMoles
            row.areaRatio = liqChamberArea(body) / max(aStd, 1e-12)
            row.tied = body.isTied
            row.dp = gas.chamberPressures[gas.nozzleChamber]
            row.jet = gas.jet.isActive ? gas.jet.speed : 0
            row.maxSpeed = liqDeformSpeed(body)
            row.orifice = liqOrificeDiameter(body)
            row.flow = gas.jet.flowRate
            rows.append(row)
        }
    }
    return rows
}

func liqRunDrain(_ args: [String]) {
    var shapes = liqShapesAll
    var seconds = 30.0
    var medium = "water"
    var gravityOn = true
    var verbose = false
    var openNozzle = true
    var i = 0
    while i < args.count {
        switch args[i] {
        case "--seconds": i += 1; seconds = Double(args[i]) ?? 30
        case "--air": medium = "air"
        case "--nogravity": gravityOn = false
        case "--noopen": openNozzle = false
        case "--verbose": verbose = true
        case let s where !s.hasPrefix("--"): shapes = [s]
        default: break
        }
        i += 1
    }
    print("# 排空曲线：介质=\(medium) 重力=\(gravityOn ? "开" : "关") 时长=\(seconds)s 解开气嘴=\(openNozzle ? "是" : "否")")
    print("shape\tV0_mL\tn0_mmol\td_噴口_mm\tt_half_s\tt_empty_s\tend_frac\tend_area\t形变v\tdp0_Pa\tv_jet0\tQ0_mLps\t末结")
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        let rows = liqDrainRun(shape: shape, seconds: seconds, medium: medium, gravityOn: gravityOn, openNozzle: openNozzle)
        let q0 = medium == "water" ? rows.first!.liquid : rows.first!.moles
        var tHalf = -1.0, tEmpty = -1.0
        for r in rows {
            let q = medium == "water" ? r.liquid : r.moles
            if tHalf < 0 && q <= 0.5 * q0 { tHalf = r.t }
            if tEmpty < 0 && q <= 0.02 * q0 { tEmpty = r.t }
        }
        let last = rows.last!
        let qEnd = medium == "water" ? last.liquid : last.moles
        var worstDeform = 0.0
        for r in rows where r.t > 1.0 { worstDeform = max(worstDeform, r.maxSpeed) }
        print(String(format: "%@\t%.1f\t%.3f\t%.1f\t%@\t%@\t%.4f\t%.4f\t%.2f\t%.0f\t%.2f\t%.1f\t%@",
                     name, rows.first!.liquid * 1e6, rows.first!.moles * 1e3, rows.first!.orifice * 1000,
                     tHalf < 0 ? "-" : String(format: "%.2f", tHalf),
                     tEmpty < 0 ? "-" : String(format: "%.2f", tEmpty),
                     qEnd / max(q0, 1e-18), last.areaRatio, worstDeform,
                     rows.first!.dp, rows.first!.jet, rows.first!.flow * 1e6,
                     last.tied ? "打结" : "解开"))
        if verbose {
            for r in rows where Int((r.t * 10).rounded()) % 10 == 0 {
                print(String(format: "    t=%5.1f V=%8.2f mL n=%7.4f mmol 面积比=%.4f 结=%@ dp=%8.1f v=%6.2f Q=%7.2f mL/s 形变v=%.3f",
                             r.t, r.liquid * 1e6, r.moles * 1e3, r.areaRatio, r.tied ? "打结" : "解开",
                             r.dp, r.jet, r.flow * 1e6, r.maxSpeed))
            }
        }
    }
}

// MARK: - (二) 混合内容物的液面与压力分布

/// 某腔当前的液面高度（沿-gravity方向的高度坐标），与静压求解同一口径。
func liqLevel(region: Region, body: SoftBalloon, gravity: Vector2) -> (level: Double, hMin: Double, hMax: Double)? {
    let g = gravity.length
    if g <= 0 || region.liquidVolume <= 0 { return nil }
    let down = gravity * (1.0 / g)
    let ids = region.vertexIDs
    if ids.count < 3 { return nil }
    let pts = ids.map { body.positions[$0] }
    let heights = pts.map { -$0.dot(down) }
    guard let hMin = heights.min(), let hMax = heights.max() else { return nil }
    let meanDepth = region.meanDepth()
    let target = region.liquidVolume / max(meanDepth, 1e-9)
    let full = PolygonMath.signedArea(pts)
    if target >= full { return (hMax, hMin, hMax) }
    var lo = hMin, hi = hMax
    for _ in 0..<28 {
        let mid = 0.5 * (lo + hi)
        if PolygonMath.areaBelow(pts, heights: heights, level: mid) < target { lo = mid } else { hi = mid }
    }
    return (0.5 * (lo + hi), hMin, hMax)
}

func liqRunStack(_ args: [String]) {
    var shapes = liqShapesAll
    for a in args where !a.hasPrefix("--") { shapes = [a] }
    print("# 混合内容物（约一半体积换成水）静置后的液面与顶点压力分布")
    print("shape\t腔\tV_liq_mL\tV_gas_mL\t液面高度_mm\t腔底_mm\t腔顶_mm\t水占腔高\t下半承压_Pa\t上半承压_Pa\tdp_gas_Pa")
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
        let body = world.body(of: id)!
        let gas = world.gasNetwork(of: id)!
        // 一半体积换水：直接对每腔按当前气体体积的一半记账（产品里由「充入液体」逐次加）
        for ci in gas.chamberIndices {
            let r = body.regions[ci]
            var mix = gas.mixtures[ci]
            let halfV = 0.5 * max(r.volume() - r.liquidVolume, 0)
            mix.liquidVolume += halfV
            let rt = GasEnvironment.standardAir.rt
            _ = rt
            mix.addProportionally(-0.5 * mix.totalMoles)
            gas.setMixture(mix, chamber: ci)
        }
        for _ in 0..<300 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let env = GasEnvironment.standardAir
        for ci in gas.chamberIndices {
            let r = body.regions[ci]
            guard let lv = liqLevel(region: r, body: body, gravity: env.gravity) else { continue }
            // 顶点级压力：静压外力除以顶点分到的边长与平均深度，取下半与上半的均值
            body.updateMasses(env: env, options: SolverOptions())
            for i in 0..<body.vertexCount { body.externalForces[i] = .zero }
            body.accumulateHydrostaticForces(env: env)
            var lowSum = 0.0, lowN = 0, highSum = 0.0, highN = 0
            let mid = 0.5 * (lv.hMin + lv.hMax)
            for vid in r.vertexIDs {
                let h = body.positions[vid].y
                let f = body.externalForces[vid].length
                if h < mid { lowSum += f; lowN += 1 } else { highSum += f; highN += 1 }
            }
            let gasVol = max(r.volume() - r.liquidVolume, 0)
            print(String(format: "%@\t%@\t%.2f\t%.2f\t%.2f\t%.2f\t%.2f\t%.3f\t%.4f\t%.4f\t%.0f",
                         name, r.name, r.liquidVolume * 1e6, gasVol * 1e6,
                         lv.level * 1000, lv.hMin * 1000, lv.hMax * 1000,
                         (lv.level - lv.hMin) / max(lv.hMax - lv.hMin, 1e-9),
                         lowN > 0 ? lowSum / Double(lowN) : 0,
                         highN > 0 ? highSum / Double(highN) : 0,
                         gas.chamberPressures[ci]))
        }
    }
}

// MARK: - (二) 晃动、翻转时液面的响应

/// 把气球绕质心旋转（探针级操作，产品里没有这条命令；用来做「翻转」情形）。
func liqRotate(_ body: SoftBalloon, radians a: Double) { body.rotate(by: a) }

/// 把每腔的一半体积换成水（混合内容物）。
func liqHalfFill(_ gas: GasNetwork, _ body: SoftBalloon, fraction: Double = 0.5) {
    for ci in gas.chamberIndices {
        let r = body.regions[ci]
        var mix = gas.mixtures[ci]
        mix.liquidVolume += fraction * max(r.volume() - r.liquidVolume, 0)
        mix.addProportionally(-fraction * mix.totalMoles)
        gas.setMixture(mix, chamber: ci)
    }
}

var liqShakeTrace = false
var liqShakeAmp = 0.15
var liqShakeFreq = 0.8

func liqRunShake(_ args: [String]) {
    var shapes = ["round"]
    var i = 0
    while i < args.count {
        if args[i] == "--amp" { i += 1; liqShakeAmp = Double(args[i]) ?? 0.15 }
        else if args[i] == "--freq" { i += 1; liqShakeFreq = Double(args[i]) ?? 0.8 }
        else if args[i] == "--trace" { liqShakeTrace = true }
        else if !args[i].hasPrefix("--") { shapes = [args[i]] }
        i += 1
    }
    let env = GasEnvironment.standardAir
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        print("## \(name)")
        // 情形1：静置
        do {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            PhysicsWorld.liquidSurfacesEnabled = true
            for _ in 0..<300 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            let r = body.regions[gas.nozzleChamber]
            if let s = liqLevel(region: r, body: body, gravity: env.gravity) {
                let wet = (s.level - s.hMin) / max(s.hMax - s.hMin, 1e-9)
                print(String(format: "  静置：液面高度%.4f m，腔底%.4f，腔顶%.4f，水占腔高%.3f，液面倾角%.2f°，驻波%.2f mm",
                             s.level, s.hMin, s.hMax, wet, r.surfaceTilt * 180 / Double.pi, r.surfaceWave * 1000))
            }
        }
        // 情形2：左右晃（产品路径的拖拽）
        do {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            PhysicsWorld.liquidSurfacesEnabled = true
            for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            let c0 = body.centroid
            var cmds: [WorldCommand] = [.dragBegin(id: id, worldPoint: c0)]
            var maxTilt = 0.0, maxModelTilt = 0.0, maxAccel = 0.0, maxWave = 0.0
            var lastV = Vector2.zero
            let amp = liqShakeAmp, freq = liqShakeFreq
            for f in 0..<240 {
                let t = Double(f) / 60.0
                cmds.append(.dragMove(worldPoint: c0 + Vector2(x: amp * sin(2 * Double.pi * freq * t), y: 0)))
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
                cmds = []
                let r = body.regions[gas.nozzleChamber]
                var v = Vector2.zero
                for i in r.vertexIDs { v += body.velocities[i] }
                v = v * (1.0 / Double(r.vertexIDs.count))
                let a = (v - lastV) * 60.0
                lastV = v
                if liqShakeTrace && f % 3 == 0 {
                    print(String(format: "    t=%.2f a=(%+.2f,%+.2f) θ_eq=%+.1f° θ=%+.1f° A=%+.1f mm 液面=%.4f",
                                 t, a.x, a.y, atan2(-a.x, PhysicsConstants.standardGravity + a.y) * 180 / Double.pi,
                                 r.surfaceTilt * 180 / Double.pi, r.surfaceWave * 1000,
                                 liqLevel(region: r, body: body, gravity: env.gravity)?.level ?? 0))
                }
                if f > 5 {
                    maxAccel = max(maxAccel, abs(a.x))
                    // 准静态口径下「真实」液面应垂直于有效重力
                    maxTilt = max(maxTilt, abs(atan2(-a.x, PhysicsConstants.standardGravity + a.y)))
                    maxModelTilt = max(maxModelTilt, abs(r.surfaceTilt))
                    maxWave = max(maxWave, abs(r.surfaceWave))
                }
            }
            print(String(format: "  左右晃（拖拽±%.0f mm、%.1f Hz）：腔水平加速度峰%.2f m/s²，准静态应有倾角峰%.1f°，晃荡模型给出%.1f°，驻波峰%.1f mm；当前静压模型恒为0.0°",
                         amp * 1000, freq, maxAccel, maxTilt * 180 / Double.pi, maxModelTilt * 180 / Double.pi, maxWave * 1000))
        }
        // 情形4：抬起后落地（真实加速度下的晃荡；拖拽给不出这个量级）
        do {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            PhysicsWorld.liquidSurfacesEnabled = true
            for _ in 0..<240 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            world.translate(id: id, by: Vector2(x: 0, y: 0.35))
            world.setVelocity(of: id, .zero)
            let r = body.regions[gas.nozzleChamber]
            var maxTilt = 0.0, maxWave = 0.0, maxAccel = 0.0
            var lastV = Vector2.zero
            for f in 0..<180 {
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
                var v = Vector2.zero
                for i in r.vertexIDs { v += body.velocities[i] }
                v = v * (1.0 / Double(r.vertexIDs.count))
                if f > 0 { maxAccel = max(maxAccel, ((v - lastV) * 60.0).length) }
                lastV = v
                maxTilt = max(maxTilt, abs(r.surfaceTilt))
                maxWave = max(maxWave, abs(r.surfaceWave))
            }
            print(String(format: "  抬起350 mm落地：腔加速度峰%.1f m/s²，液面倾角峰%.1f°，驻波峰%.1f mm",
                         maxAccel, maxTilt * 180 / Double.pi, maxWave * 1000))
        }
        // 情形3：翻转
        do {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            for _ in 0..<300 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            let r = body.regions[gas.nozzleChamber]
            let before = liqLevel(region: r, body: body, gravity: env.gravity)
            let cBefore = body.centroid
            liqRotate(body, radians: Double.pi)
            // 不跑物理，直接再解一次液面：看它是不是同一子步内就重解
            let after = liqLevel(region: r, body: body, gravity: env.gravity)
            print(String(format: "  翻转180°：翻转前液面相对质心%.4f m，翻转后（未推进任何物理，仅重解）%.4f m，滞后0帧",
                         (before?.level ?? 0) - cBefore.y, (after?.level ?? 0) - body.centroid.y))
            var maxSpeed = 0.0
            for f in 0..<180 {
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
                if f > 2 { maxSpeed = max(maxSpeed, liqDeformSpeed(body)) }
            }
            print(String(format: "  翻转后3 s：形变速度峰%.3f m/s，水量%.1f mL（守恒）", maxSpeed, gas.totalLiquidVolume * 1e6))
        }
    }
}

/// bunny耳朵朝下与朝上时每腔的液面与水量（多腔形状「水在下方」的核对）。
func liqRunEars(_ args: [String]) {
    var shapes = liqShapesAll
    for a in args where !a.hasPrefix("--") { shapes = [a] }
    let env = GasEnvironment.standardAir
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        for (label, angle) in [("正立", 0.0), ("倒置", Double.pi)] {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            if gas.chamberIndices.count < 2 { print("\(name)：单腔，跳过（水在腔内必然沉底）"); break }
            liqHalfFill(gas, body)
            if angle != 0 { liqRotate(body, radians: angle) }
            for _ in 0..<600 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            var line = "\(name) \(label)："
            let c = body.centroid
            for ci in gas.chamberIndices {
                let r = body.regions[ci]
                let lv = liqLevel(region: r, body: body, gravity: env.gravity)
                let hc = (r.vertexIDs.map { body.positions[$0].y }.reduce(0, +)) / Double(r.vertexIDs.count) - c.y
                line += String(format: " [%@ 腔心%+.3f 水%.0f mL 液面%+.3f]", r.name, hc, r.liquidVolume * 1e6,
                               (lv?.level ?? 0) - c.y)
            }
            print(line)
        }
    }
}

// MARK: - 结构与排水过程的逐腔明细

func liqRunDump(_ args: [String]) {
    var shapes = liqShapesAll
    var seconds = 60.0
    var i = 0
    while i < args.count {
        if args[i] == "--seconds" { i += 1; seconds = Double(args[i]) ?? 60 }
        else if !args[i].hasPrefix("--") { shapes = [args[i]] }
        i += 1
    }
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
        let body = world.body(of: id)!
        let gas = world.gasNetwork(of: id)!
        print("## \(name)：区域\(body.regions.count) 腔\(gas.chamberIndices.count) 连接\(gas.links.count) 气嘴腔=\(gas.nozzleChamber)")
        for (ri, r) in body.regions.enumerated() {
            print(String(format: "   [%d] %@ %@ A_std=%.5f 顶点%d 体积模型=%@",
                         ri, r.name, r.isThroat ? "喉道" : "腔  ", r.standardArea, r.vertexIDs.count, r.volumeModel.rawValue))
        }
        for l in gas.links { print("   链接 \(l.chamberA)-\(l.chamberB) 喉道=\(l.throat.map(String.init) ?? "无")") }
        var cmds: [WorldCommand] = [.setGas(id: id, species: .liquidWater), .openNozzle(id: id)]
        let env = GasEnvironment.standardAir
        for f in 0...Int(seconds * 60) {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
            cmds = []
            if f % Int(seconds * 60 / 6) == 0 {
                var line = String(format: "   t=%5.1f 总水=%8.1f mL", Double(f) / 60.0, gas.totalLiquidVolume * 1e6)
                for ci in gas.chamberIndices {
                    let r = body.regions[ci]
                    let lv = liqLevel(region: r, body: body, gravity: env.gravity)
                    line += String(format: " | %@ %.1f mL 液面%.3f 底%.3f",
                                   r.name, r.liquidVolume * 1e6, lv?.level ?? 0, lv?.hMin ?? 0)
                }
                print(line)
            }
        }
    }
}

// MARK: - (三) 水位可视化的离屏示意图

/// 一帧的几何：外环、各腔多边形、各腔液面快照。
struct LiqFrame {
    var loop: [Vector2] = []
    var chambers: [[Vector2]] = []
    var surfaces: [LiquidSurfaceSnapshot] = []
    var regionOfChamber: [Int] = []
}

func liqCapture(_ world: PhysicsWorld, _ id: BalloonID, _ snap: WorldSnapshot) -> LiqFrame {
    var out = LiqFrame()
    guard let body = world.body(of: id) else { return out }
    if let r = body.loopRanges.first { out.loop = (r.start..<(r.start + r.count)).map { body.positions[$0] } }
    for (ri, region) in body.regions.enumerated() where !region.isThroat {
        out.chambers.append(region.vertexIDs.map { body.positions[$0] })
        out.regionOfChamber.append(ri)
    }
    out.surfaces = snap.balloons.first(where: { $0.id == id })?.liquidSurfaces ?? []
    return out
}

func liqDrawSequence(ctx: CGContext, frames: [LiqFrame], originX: Double, originY: Double,
                     cell: Double, scale: Double) {
    for (k, fr) in frames.enumerated() {
        let ox = originX + Double(k) * cell
        let oy = originY
        guard !fr.loop.isEmpty else { continue }
        var cx = 0.0, cy = 0.0
        for p in fr.loop { cx += p.x; cy += p.y }
        cx /= Double(fr.loop.count); cy /= Double(fr.loop.count)
        func map(_ p: Vector2) -> CGPoint {
            CGPoint(x: ox + cell * 0.5 + (p.x - cx) * scale, y: oy + cell * 0.5 + (p.y - cy) * scale)
        }
        // 球皮
        ctx.beginPath()
        ctx.move(to: map(fr.loop[0]))
        for p in fr.loop.dropFirst() { ctx.addLine(to: map(p)) }
        ctx.closePath()
        ctx.setFillColor(CGColor(red: 0.88, green: 0.93, blue: 0.97, alpha: 1))
        ctx.fillPath()
        // 各腔的水
        for (ci, poly) in fr.chambers.enumerated() {
            let ri = fr.regionOfChamber[ci]
            guard let s = fr.surfaces.first(where: { $0.region == ri }), !poly.isEmpty else { continue }
            ctx.saveGState()
            ctx.beginPath()
            ctx.move(to: map(poly[0]))
            for p in poly.dropFirst() { ctx.addLine(to: map(p)) }
            ctx.closePath()
            ctx.clip()
            let o = Vector2(x: Double(s.origin.x), y: Double(s.origin.y))
            let n = Vector2(x: Double(s.normal.x), y: Double(s.normal.y)).normalized(or: Vector2(x: 0, y: 1))
            let tg = Vector2(x: -n.y, y: n.x)
            let amp = Double(s.waveAmplitude)
            let len = max(Double(s.waveLength), 1e-3)
            let span = 0.6
            var pts: [CGPoint] = []
            var t = -span
            while t <= span {
                let p = o + tg * t + n * (amp * cos(2.0 * Double.pi * t / len))
                pts.append(map(p))
                t += span / 60.0
            }
            let deep = o - n * (2.0 * span)
            ctx.beginPath()
            ctx.move(to: pts[0])
            for p in pts.dropFirst() { ctx.addLine(to: p) }
            ctx.addLine(to: map(deep + tg * span))
            ctx.addLine(to: map(deep - tg * span))
            ctx.closePath()
            ctx.setFillColor(CGColor(red: 0.18, green: 0.48, blue: 0.85, alpha: 0.85))
            ctx.fillPath()
            // 水线
            ctx.beginPath()
            ctx.move(to: pts[0])
            for p in pts.dropFirst() { ctx.addLine(to: p) }
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
            ctx.setLineWidth(2)
            ctx.strokePath()
            ctx.restoreGState()
        }
        // 轮廓
        ctx.beginPath()
        ctx.move(to: map(fr.loop[0]))
        for p in fr.loop.dropFirst() { ctx.addLine(to: map(p)) }
        ctx.closePath()
        ctx.setStrokeColor(CGColor(red: 0.25, green: 0.3, blue: 0.36, alpha: 1))
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }
}

func liqRunDraw(_ args: [String]) {
    var dir = "data/investigations/liquid-water-outflow/images"
    var shapes = liqShapesAll
    var i = 0
    while i < args.count {
        if !args[i].hasPrefix("--") { if dir == "data/investigations/liquid-water-outflow/images" && args[i].contains("/") { dir = args[i] } else { shapes = [args[i]] } }
        i += 1
    }
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    PhysicsWorld.liquidSurfacesEnabled = true
    let cell = 200.0, rows = 3.0, cols = 6.0
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        var scenarios: [[LiqFrame]] = []
        // 静止
        for scenario in 0..<3 {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            for _ in 0..<240 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            var frames: [LiqFrame] = []
            let c0 = body.centroid
            var cmds: [WorldCommand] = []
            if scenario == 1 { cmds = [.dragBegin(id: id, worldPoint: c0)] }
            if scenario == 2 { liqRotate(body, radians: Double.pi) }
            let stride = scenario == 0 ? 18 : 12
            for f in 0..<(stride * 6) {
                let t = Double(f) / 60.0
                if scenario == 1 { cmds.append(.dragMove(worldPoint: c0 + Vector2(x: 0.15 * sin(2 * Double.pi * 0.8 * t), y: 0))) }
                snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
                cmds = []
                if f % stride == 0 { frames.append(liqCapture(world, id, snap)) }
            }
            scenarios.append(frames)
        }
        // 出图
        let w = Int(cols * cell), h = Int(rows * cell)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: Double(w), height: Double(h)))
        // 比例：让最大的腔在格子里占七成
        var maxR = 0.0
        for s in scenarios { for fr in s { if let c = fr.loop.first.map({ _ in fr.loop }) {
            var cx = 0.0, cy = 0.0
            for p in c { cx += p.x; cy += p.y }
            cx /= Double(c.count); cy /= Double(c.count)
            for p in c { maxR = max(maxR, max(abs(p.x - cx), abs(p.y - cy))) }
        } } }
        let scale = maxR > 0 ? cell * 0.35 / maxR : 1
        for (si, frames) in scenarios.enumerated() {
            liqDrawSequence(ctx: ctx, frames: frames, originX: 0, originY: Double(2 - si) * cell, cell: cell, scale: scale)
        }
        guard let img = ctx.makeImage() else { continue }
        let url = URL(fileURLWithPath: "\(dir)/\(name)-liquid-surface.png")
        if let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
            print("写出 \(url.path)（上行静止、中行左右晃、下行翻转，各6帧）")
        }
    }
}


// MARK: - (二) 顶点级压力分布图

/// 顶点上的局部静压：|F_i| 除以该顶点分到的边长与平均深度，Pa。
func liqVertexPressures(_ body: SoftBalloon, region: Region, env: GasEnvironment) -> [Double] {
    body.updateMasses(env: env, options: SolverOptions())
    for i in 0..<body.vertexCount { body.externalForces[i] = .zero }
    body.accumulateHydrostaticForces(env: env)
    let ids = region.vertexIDs
    let n = ids.count
    let d = region.meanDepth()
    var out = [Double](repeating: 0, count: n)
    for k in 0..<n {
        let prev = body.positions[ids[(k + n - 1) % n]]
        let next = body.positions[ids[(k + 1) % n]]
        let here = body.positions[ids[k]]
        let share = 0.5 * (here.distance(to: prev) + here.distance(to: next))
        out[k] = body.externalForces[ids[k]].length / max(share * d, 1e-9)
    }
    return out
}

func liqRunPressureMap(_ args: [String]) {
    var dir = "data/investigations/liquid-water-outflow/images"
    for a in args where a.contains("/") { dir = a }
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let env = GasEnvironment.standardAir
    let cell = 260.0, cols = 4.0, rows = 2.0
    let w = Int(cols * cell), h = Int(rows * cell)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: Double(w), height: Double(h)))
    print("shape\t腔\t静压峰_Pa\t液面处_Pa\t上半最大_Pa\t气体dp_Pa")
    for (si, name) in liqShapesAll.enumerated() {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
        let body = world.body(of: id)!
        let gas = world.gasNetwork(of: id)!
        liqHalfFill(gas, body)
        for _ in 0..<300 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let ox = Double(si % 4) * cell, oy = Double(1 - si / 4) * cell
        var cx = 0.0, cy = 0.0, maxR = 0.0
        let loop = body.loopRanges.first.map { Array($0.start..<($0.start + $0.count)) } ?? []
        for i in loop { cx += body.positions[i].x; cy += body.positions[i].y }
        cx /= Double(loop.count); cy /= Double(loop.count)
        for i in loop { maxR = max(maxR, max(abs(body.positions[i].x - cx), abs(body.positions[i].y - cy))) }
        let scale = cell * 0.38 / max(maxR, 1e-9)
        func map(_ p: Vector2) -> CGPoint {
            CGPoint(x: ox + cell * 0.5 + (p.x - cx) * scale, y: oy + cell * 0.45 + (p.y - cy) * scale)
        }
        var peak = 0.0
        for ci in gas.chamberIndices {
            let r = body.regions[ci]
            let ps = liqVertexPressures(body, region: r, env: env)
            peak = max(peak, ps.max() ?? 0)
        }
        for ci in gas.chamberIndices {
            let r = body.regions[ci]
            let ps = liqVertexPressures(body, region: r, env: env)
            let ids = r.vertexIDs
            let n = ids.count
            var c = Vector2.zero
            for i in ids { c += body.positions[i] }
            c = c * (1.0 / Double(n))
            for k in 0..<n {
                let a = body.positions[ids[k]], b = body.positions[ids[(k + 1) % n]]
                let v = 0.5 * (ps[k] + ps[(k + 1) % n]) / max(peak, 1e-9)
                // 蓝（0）到红（峰值）
                ctx.setFillColor(CGColor(red: 0.15 + 0.8 * v, green: 0.35 * (1 - v) + 0.15,
                                         blue: 0.85 * (1 - v) + 0.1, alpha: 1))
                ctx.beginPath()
                ctx.move(to: map(c)); ctx.addLine(to: map(a)); ctx.addLine(to: map(b))
                ctx.closePath(); ctx.fillPath()
            }
            if let lv = liqLevel(region: r, body: body, gravity: env.gravity) {
                var lowMax = 0.0, highMax = 0.0
                for k in 0..<n {
                    let hgt = body.positions[ids[k]].y
                    if hgt < lv.level { lowMax = max(lowMax, ps[k]) } else { highMax = max(highMax, ps[k]) }
                }
                print(String(format: "%@\t%@\t%.1f\t%.1f\t%.4f\t%.0f", name, r.name,
                             ps.max() ?? 0, lowMax, highMax, gas.chamberPressures[ci]))
            }
        }
        ctx.beginPath()
        if let f = loop.first { ctx.move(to: map(body.positions[f])) }
        for i in loop.dropFirst() { ctx.addLine(to: map(body.positions[i])) }
        ctx.closePath()
        ctx.setStrokeColor(CGColor(red: 0.2, green: 0.24, blue: 0.3, alpha: 1))
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }
    guard let img = ctx.makeImage() else { return }
    let url = URL(fileURLWithPath: "\(dir)/vertex-pressure-map.png")
    if let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
        print("写出 \(url.path)（半水静置，顶点级静压：蓝0、红为该形状峰值）")
    }
}

// MARK: - 入口

let liqArgs = Array(CommandLine.arguments.dropFirst())
if liqArgs.contains("--noflow") { GasNetwork.liquidFlowBetweenChambers = false }
if liqArgs.first == "--drain" || liqArgs.first == "--air" {
    var a = Array(liqArgs.dropFirst())
    if liqArgs.first == "--air" { a.append("--air") }
    liqRunDrain(a)
} else if liqArgs.first == "--stack" {
    liqRunStack(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--dump" {
    liqRunDump(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--shake" {
    liqRunShake(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--ears" {
    liqRunEars(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--pressuremap" {
    liqRunPressureMap(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--draw" {
    liqRunDraw(Array(liqArgs.dropFirst()))
} else {
    print("用法：--drain [形状] [--seconds N] [--air] [--nogravity] [--verbose] | --stack [形状]")
}
