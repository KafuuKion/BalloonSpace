import Foundation
import BalloonCore

/// 三帧关键形态（设计5.9第5、6步）：极限由P1准静态求解器把标准形态充到各区域λ→λ_max；
/// 未充气由顶点向骨架脚点收缩(1 - 1/λ_std,local)后以零气体、形状匹配关闭、仅弯曲平滑做准静态松弛。
public enum KeyframeGenerator {
    public struct Options: Equatable, Sendable {
        /// 极限形态：气量过渡时长与随后的稳定时长，s。
        public var maxRampSeconds: Double = 0.5
        public var maxSettleSeconds: Double = 1.5
        /// 未充气形态松弛时长，s。
        public var deflatedRelaxSeconds: Double = 0.3
        /// 未充气松弛的弯曲平滑强度（每子步拉普拉斯比例）。
        public var bendingSmoothing: Double = 0.02
        /// 未充气松弛的形状匹配β（每子步向目标靠的比例）。
        public var deflatedShapeMatchingBeta: Double = 0.2
        /// 极限推导中颈根带的弯曲平滑强度与带长（颈根宽的倍数）。
        public var maxNeckSmoothing: Double = 0.1
        public var maxNeckSmoothingBandRatio: Double = 3.0
        public var substepsPerFrame: Int = 4
        public var fps: Double = 60

        public init() {}
    }

    /// 诊断钩子：形态生成每帧回调（阶段名「max」「deflated」、帧号、软体、气体网络）。balloonc的`--trace`用它打印逐帧面积与压力。
    public static var traceHandler: ((String, Int, SoftBalloon, GasNetwork) -> Void)?

    /// 由划分建立`Region`列表（委托`MeshInstantiation.makeRegions`）。
    public static func makeRegions(plan: RegionPlan, positions: [Vector2]? = nil) -> (regions: [Region], nozzle: NozzleDescriptor?) {
        MeshInstantiation.makeRegions(chambers: plan.chambers, throats: plan.throats, nozzle: plan.nozzle, positions: positions ?? plan.positions)
    }

    /// 由划分建立软体与气体网络（标准气量，气嘴打结）。
    public static func makeBalloon(plan: RegionPlan, law: LatexLaw = .calibrated, positions: [Vector2]? = nil) -> (SoftBalloon, GasNetwork) {
        let (regions, nozzle) = makeRegions(plan: plan, positions: positions)
        let loops = plan.loops.map { $0.count }
        let balloon = SoftBalloon(positions: positions ?? plan.positions, regions: regions, law: law, nozzle: nozzle, loops: loops)
        let gas = GasNetwork(balloon: balloon, law: law)
        return (balloon, gas)
    }

    static func quietOptions() -> SolverOptions {
        var o = SolverOptions()
        o.gravityEnabled = false
        o.buoyancyEnabled = false
        o.dragEnabled = true
        o.velocityRetentionPerSecond = 0.4
        return o
    }

    /// 极限形态：从标准形态按过渡时长把各腔气量升到n_max，气嘴打开（未打结部分同样被充起），稳定后取顶点位置。
    public static func generateMax(plan: RegionPlan, law: LatexLaw = .calibrated, options: Options = Options()) -> [Vector2] {
        let (balloon, gas) = makeBalloon(plan: plan, law: law)
        balloon.isTied = false
        let env = GasEnvironment.standardAir
        let opts = quietOptions()
        let dt = 1.0 / (options.fps * Double(options.substepsPerFrame))
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0  // Q37默认60 s回落到标准，几何推导时必须关掉，否则极限形态被抽气
        gas.rampTotal(to: .maximum, species: .air, duration: options.maxRampSeconds)
        let frames = Int((options.maxRampSeconds + options.maxSettleSeconds) * options.fps)
        // 颈根附近的主体顶点做局部弯曲平滑：极限时颈根处的密集短边会内折成尖刺或形成直角台阶（notes、rabbit-cookie极限预览复现）。
        let band = neckBand(plan: plan, ratio: options.maxNeckSmoothingBandRatio)
        for f in 0..<frames {
            for _ in 0..<options.substepsPerFrame {
                // 极限形态是几何推导：气嘴打开但不喷气（nozzleOpen false），只让气嘴区随所连腔压差拉伸
                gas.update(dt: dt, env: env, settings: settings, tensionScale: 1.0, nozzleOpen: false)
                balloon.substep(dt: dt, env: env, options: opts)
                if !band.isEmpty { smoothBending(balloon, amount: options.maxNeckSmoothing, only: band) }
            }
            traceHandler?("max", f, balloon, gas)
        }
        return balloon.positions
    }

    /// 未充气形态：每个区域绕自身质心按1/λ_std均匀收缩（气嘴区绕根部基点按1/1.15），再以零气体、无面积约束、
    /// 形状匹配关闭、只有膜边L0与弯曲平滑（气嘴顶点冻结）的准静态迭代松弛，让相邻区域在共享角点处重新接上、周长收到ℓ0。
    /// 设计5.9第6步的「向骨架脚点收缩」对真实轮廓不稳健：内向弦在颈根与尖角处落点跳变，收缩后的多边形自交、松弛无法解开（本机复现）；
    /// 团块腔按1/λ整体缩小与平铺气球的剪影一致（12英寸球平铺7 cm），细长部位的进一步压扁留给美术覆盖。
    public static func generateDeflated(plan: RegionPlan, law: LatexLaw = .calibrated, options: Options = Options()) -> [Vector2] {
        var start = plan.positions
        let nozzleSet = Set(plan.nozzle.vertices)
        func centroid(_ ids: [Int]) -> Vector2 {
            var c = Vector2.zero
            for i in ids { c += plan.positions[i] }
            return c * (1.0 / Double(max(ids.count, 1)))
        }
        // 各区域的λ_std取运行时推导值（压力一致的腔、按厚度反推的气嘴，见Region.derivesLambdaStdFromThickness）；区域顺序 = 腔后接喉道
        let (balloon, _) = makeBalloon(plan: plan, law: law)
        func lambdaOf(_ index: Int) -> Double { balloon.regions[index].lambdaStd }
        // 先腔后喉道（共享角点取喉道的位置），气嘴最后
        for (ci, ch) in plan.chambers.enumerated() {
            let c = centroid(ch.vertexIDs)
            let lam = lambdaOf(ci)
            for v in ch.vertexIDs where !nozzleSet.contains(v) { start[v] = c + (plan.positions[v] - c) * (1.0 / lam) }
        }
        for (ti, th) in plan.throats.enumerated() where !th.isNozzle {
            let c = centroid(th.vertexIDs)
            let lam = lambdaOf(plan.chambers.count + ti)
            for v in th.vertexIDs where !nozzleSet.contains(v) { start[v] = c + (plan.positions[v] - c) * (1.0 / lam) }
        }
        // 气嘴：角点随所连腔收缩，其余绕根部基点按1/λ_std,气嘴缩放并平移到新基点
        let nozzleIDs = plan.nozzle.vertices
        if nozzleIDs.count >= 2 {
            // 气嘴（含两个角点）与所连腔一起绕腔质心按1/λ_std,腔缩放，松弛期间6个顶点冻结：未充气剪影是整体等比缩小的平铺气球
            // （需求方已通过round、heart、notes、donut的这一口径）。曾试过按1/λ_std,气嘴保留颈的真实尺寸并用颈根带接到主体：
            // 颈根比缩小后的主体漏斗宽数倍，主体被拉成柄、环面起锯齿（bunny复现），round则出现颈根凸起，故放弃；
            // 运行时气嘴膜边L0仍按真实λ_std，未充气时由形状匹配与膜边折中（决策61）。
            let cA = nozzleIDs.first!
            if let ci = plan.chambers.firstIndex(where: { $0.vertexIDs.contains(cA) }) {
                let c = centroid(plan.chambers[ci].vertexIDs)
                let lam = lambdaOf(ci)
                for v in nozzleIDs { start[v] = c + (plan.positions[v] - c) * (1.0 / lam) }
            }
        }
        for r in balloon.regions { r.moles = 0; r.imposedPressure = 0 }
        // 打结状态保持（气嘴顶点整体冻结，结顶点合并被逐子步还原，不再出现唇顶点交叉的X形）；
        // 曾试过isTied = false，bunny头部环面出现锯齿并被拉成柄（原因未查明），round不受影响。
        // 颈根带（决策61）：带内主体顶点按λ(d)几何构造（见上），并与气嘴一起冻结；带内不改L0也不松弛（改L0后松弛让边折成锯齿、
        // 形状匹配又把顶点拉回窄漏斗，bunny与round未充气预览复现）。
        balloon.setPositions(start, resetVelocity: true)
        let env = GasEnvironment.standardAir
        var opts = quietOptions()
        // 形状匹配保留（目标 = 各区域参考形状按1/λ_std缩放的刚体拟合）：只靠膜边L0与弯曲平滑时非凸形状会塌成V形
        // （bunny头部与耳朵、rabbit-cookie未过审，2026-09-15），形状匹配让各区域保持自身剪影、只在共享角点处重新接上。
        opts.shapeMatchingBeta = options.deflatedShapeMatchingBeta
        opts.areaConstraintEnabled = false
        let dt = 1.0 / (options.fps * Double(options.substepsPerFrame))
        let frames = Int(options.deflatedRelaxSeconds * options.fps)
        let frozen = nozzleSet  // 结口是硬的：合成颈不参与弯曲平滑，否则细颈会被曲率流压成薄片
        // 气嘴内部顶点（结、唇）相对两个角点刚性跟随：每子步按当前角点的基点与方向重放（否则结顶点合并后唇交叉成X形）。
        // 不能把角点钉死：角点与主体共享，钉死后耳朵等末端喉道把主体向上拉、环面起锯齿（bunny、rabbit-cookie复现）。
        var rigidNozzle: [(Int, Double, Double)] = []  // (顶点, 沿角点连线的分量, 法向分量)，含两个角点
        var rigidU = Vector2(x: 1, y: 0), rigidN = Vector2(x: 0, y: 1)
        if nozzleIDs.count >= 3 {
            let a = start[nozzleIDs.first!], b = start[nozzleIDs.last!]
            rigidU = (b - a).normalized(or: Vector2(x: 1, y: 0)); rigidN = Vector2(x: -rigidU.y, y: rigidU.x)
            let base = (a + b) * 0.5
            // 角点不重设（与主体共享，重设会把气嘴顶进主体并让主体环面起锯齿），只重放结与唇
            for v in nozzleIDs.dropFirst().dropLast() {
                let d = start[v] - base
                rigidNozzle.append((v, d.dot(rigidU), d.dot(rigidN)))
            }
        }
        for _ in 0..<frames {
            for _ in 0..<options.substepsPerFrame {
                balloon.substep(dt: dt, env: env, options: opts)
                if !rigidNozzle.isEmpty {
                    // 气嘴内部刚性：方向取初始值，基点取当前两角点中点（随主体平移）。
                    // 方向若跟随当前角点连线，主体漏斗的不对称会让缩小后的气嘴歪成细刺（bunny、round未充气复现）。
                    var p = balloon.positions
                    let base = (p[nozzleIDs.first!] + p[nozzleIDs.last!]) * 0.5
                    for (v, su, sn) in rigidNozzle { p[v] = base + rigidU * su + rigidN * sn }
                    balloon.setPositions(p, resetVelocity: false)
                }
                smoothBending(balloon, amount: options.bendingSmoothing, excluding: frozen)
                // 准静态：只保留位置投影，不让修正变成速度（零气体时顶点只有微克级乳胶质量，动力学松弛会振荡）
                balloon.setUniformVelocity(.zero)
            }
        }
        return balloon.positions
    }

    /// 颈根带：外环上离气嘴两个角点环距不超过颈根宽×ratio的主体顶点（不含气嘴顶点与角点）。
    static func neckBand(plan: RegionPlan, ratio: Double) -> Set<Int> {
        let ids = plan.nozzle.vertices
        guard ids.count >= 2, let n0 = plan.loops.first?.count, n0 > 0, ratio > 0 else { return [] }
        let cA = ids[0], cB = ids[ids.count - 1]
        let length = plan.positions[cA].distance(to: plan.positions[cB]) * ratio
        let nozzleSet = Set(ids)
        var band = Set<Int>()
        var d = 0.0, v = cA
        while d < length {
            let p = (v - 1 + n0) % n0
            if nozzleSet.contains(p) { break }
            d += plan.positions[p].distance(to: plan.positions[v])
            band.insert(p); v = p
        }
        d = 0.0; v = cB
        while d < length {
            let nx = (v + 1) % n0
            if nozzleSet.contains(nx) { break }
            d += plan.positions[nx].distance(to: plan.positions[v])
            band.insert(nx); v = nx
        }
        return band
    }

    /// 颈根带内主体顶点到最近气嘴角点的环距（米），带外不含。
    static func neckBandDistances(plan: RegionPlan, length: Double) -> [Int: Double] {
        let ids = plan.nozzle.vertices
        guard ids.count >= 2, let n0 = plan.loops.first?.count, n0 > 0, length > 0 else { return [:] }
        let nozzleSet = Set(ids)
        var out: [Int: Double] = [:]
        var d = 0.0, v = ids[0]
        while d < length {
            let p = (v - 1 + n0) % n0
            if nozzleSet.contains(p) { break }
            d += plan.positions[p].distance(to: plan.positions[v])
            out[p] = d; v = p
        }
        d = 0.0; v = ids[ids.count - 1]
        while d < length {
            let nx = (v + 1) % n0
            if nozzleSet.contains(nx) { break }
            d += plan.positions[nx].distance(to: plan.positions[v])
            out[nx] = min(out[nx] ?? .infinity, d); v = nx
        }
        return out
    }

    /// 只对给定顶点集做弯曲平滑。
    static func smoothBending(_ balloon: SoftBalloon, amount: Double, only set: Set<Int>) {
        var target = balloon.positions
        for i in set where i < balloon.vertexCount {
            let mid = (balloon.positions[balloon.prevVertex[i]] + balloon.positions[balloon.nextVertex[i]]) * 0.5
            target[i] = balloon.positions[i] + (mid - balloon.positions[i]) * amount
        }
        balloon.setPositions(target, resetVelocity: false)
    }

    /// 弯曲平滑：每个顶点向两邻点中点靠一小步（沿各自的环），保持整体质心。
    static func smoothBending(_ balloon: SoftBalloon, amount: Double, excluding frozen: Set<Int> = []) {
        var target = balloon.positions
        for i in 0..<balloon.vertexCount where !frozen.contains(i) {
            let mid = (balloon.positions[balloon.prevVertex[i]] + balloon.positions[balloon.nextVertex[i]]) * 0.5
            target[i] = balloon.positions[i] + (mid - balloon.positions[i]) * amount
        }
        balloon.setPositions(target, resetVelocity: false)
    }

    /// 把一帧刚体对齐到标准形态（去掉准静态求解中产生的整体平移与转动，Procrustes无缩放）：
    /// 三帧必须在同一个本体坐标系里，否则标准到极限的线性插值会先收缩再膨胀，面积表不单调。
    public static func alignToStandard(_ frame: [Vector2], standard: [Vector2]) -> [Vector2] {
        let n = standard.count
        guard frame.count == n, n > 0 else { return frame }
        var cs = Vector2.zero, cf = Vector2.zero
        for i in 0..<n { cs += standard[i]; cf += frame[i] }
        cs *= 1.0 / Double(n)
        cf *= 1.0 / Double(n)
        var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
        for i in 0..<n {
            let p = frame[i] - cf, q = standard[i] - cs
            a11 += p.x * q.x; a12 += p.x * q.y; a21 += p.y * q.x; a22 += p.y * q.y
        }
        // 使R·p最接近q：旋转角 = atan2(a12 - a21, a11 + a22)
        let ang = atan2(a12 - a21, a11 + a22)
        let cs_ = cos(ang), sn = sin(ang)
        return frame.map { p in
            let d = p - cf
            return Vector2(x: cs_ * d.x - sn * d.y + cs.x, y: sn * d.x + cs_ * d.y + cs.y)
        }
    }

    /// 只对齐质心（未充气形态由标准形态几何推导，方向已一致；近圆形状的转动拟合病态，不做旋转）。
    public static func alignCentroid(_ frame: [Vector2], standard: [Vector2]) -> [Vector2] {
        let n = standard.count
        guard frame.count == n, n > 0 else { return frame }
        var cs = Vector2.zero, cf = Vector2.zero
        for i in 0..<n { cs += standard[i]; cf += frame[i] }
        let shift = (cs - cf) * (1.0 / Double(n))
        return frame.map { $0 + shift }
    }

    public static func generate(plan: RegionPlan, law: LatexLaw = .calibrated, options: Options = Options()) -> Keyframes {
        let standard = plan.positions
        let deflated = alignCentroid(generateDeflated(plan: plan, law: law, options: options), standard: standard)
        let maxFrame = alignToStandard(generateMax(plan: plan, law: law, options: options), standard: standard)
        return Keyframes(deflated: deflated, standard: standard, max: maxFrame)
    }
}

/// 面积表（设计5.5）：每个区域按s_key∈[-1,1]的65点采样三帧线性插值形态的多边形面积；不单调则报错。
public enum AreaTableBuilder {
    public static func blend(_ k: Keyframes, s: Double) -> [Vector2] {
        let s = min(max(s, -1.0), 1.0)
        if s <= 0 {
            let t = s + 1.0
            return zip(k.deflated, k.standard).map { $0 + ($1 - $0) * t }
        }
        return zip(k.standard, k.max).map { $0 + ($1 - $0) * s }
    }

    /// - Parameter tolerance: 腔允许的相对回落（相对区域标准面积），默认0.2%；超过则抛错。小于容差的回落被抹平为单调。
    /// - Parameter throatTolerance: 喉道区（含气嘴）允许的相对回落，默认10%：厚气嘴在标准与极限之间几乎不变（λ 1.01到1.09），
    ///   两帧对齐带来的微小错位会让插值面积回落几个百分点，抹平即可；面积表对喉道只用于形状混合的反查，平坦段无害。
    public static func build(plan: RegionPlan, keyframes: Keyframes, tolerance: Double = 2e-3, throatTolerance: Double = 0.1) throws -> [AreaTable] {
        var tables: [AreaTable] = []
        let regions: [(String, [Int], Double)] = plan.chambers.map { ($0.name, $0.vertexIDs, tolerance) } + plan.throats.map { ($0.name, $0.vertexIDs, throatTolerance) }
        let count = AreaTable.sampleCount
        var blends: [[Vector2]] = []
        for k in 0..<count {
            let s = -1.0 + 2.0 * Double(k) / Double(count - 1)
            blends.append(blend(keyframes, s: s))
        }
        for (name, ids, tol) in regions {
            var values: [Double] = []
            for k in 0..<count { values.append(PolygonMath.signedArea(of: blends[k], indices: ids)) }
            let scale = max(abs(PolygonMath.signedArea(of: keyframes.standard, indices: ids)), 1e-9)
            for k in 1..<count where values[k] < values[k - 1] {
                if values[k - 1] - values[k] > tol * scale {
                    throw MeshKitError.areaTableNotMonotonic(region: name, index: k)
                }
                values[k] = values[k - 1]
            }
            tables.append(AreaTable(regionName: name, values: values))
        }
        return tables
    }
}
