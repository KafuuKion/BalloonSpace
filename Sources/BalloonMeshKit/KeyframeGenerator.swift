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
        public var substepsPerFrame: Int = 4
        public var fps: Double = 60

        public init() {}
    }

    /// 由划分建立`Region`列表（标准面积按标准形态多边形计算，A_defl = A_std/λ_std²）。
    public static func makeRegions(plan: RegionPlan, positions: [Vector2]? = nil) -> (regions: [Region], nozzle: NozzleDescriptor?) {
        let pts = positions ?? plan.positions
        var regions: [Region] = []
        for ch in plan.chambers {
            let a = PolygonMath.signedArea(of: pts, indices: ch.vertexIDs)
            regions.append(Region(name: ch.name, kind: .chamber, vertexIDs: ch.vertexIDs, standardArea: a, lambdaStd: ch.lambdaStd))
        }
        var nozzleDescriptor: NozzleDescriptor? = nil
        for th in plan.throats {
            let a = PolygonMath.signedArea(of: pts, indices: th.vertexIDs)
            let region = Region(name: th.name, kind: .throat, vertexIDs: th.vertexIDs, standardArea: a, lambdaStd: th.lambdaStd)
            regions.append(region)
            if th.isNozzle, let chamber = th.neighbors.first, let ci = regions.firstIndex(where: { $0.name == chamber }) {
                nozzleDescriptor = NozzleDescriptor(regionIndex: regions.count - 1, chamberIndex: ci,
                                                    knotA: plan.nozzle.knot[0], knotB: plan.nozzle.knot[1],
                                                    lipA: plan.nozzle.lips[0], lipB: plan.nozzle.lips[1])
            }
        }
        // 簇：腔 + 相邻喉道区（气嘴除外，指引4.1决策38）
        for ch in plan.chambers {
            guard let ci = regions.firstIndex(where: { $0.name == ch.name }) else { continue }
            var cluster = ch.vertexIDs
            for tn in ch.adjacentThroats where tn != "nozzle" {
                if let th = plan.throats.first(where: { $0.name == tn }) {
                    cluster = ShapeBuilders.mergedCluster(cluster, th.vertexIDs)
                }
            }
            regions[ci].clusterIDs = cluster
        }
        return (regions, nozzleDescriptor)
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
        gas.rampTotal(to: .maximum, species: .air, duration: options.maxRampSeconds)
        let frames = Int((options.maxRampSeconds + options.maxSettleSeconds) * options.fps)
        for _ in 0..<frames {
            for _ in 0..<options.substepsPerFrame {
                // 极限形态是几何推导：气嘴打开但不喷气（nozzleOpen false），只让气嘴区随所连腔压差拉伸
                gas.update(dt: dt, env: env, settings: settings, tensionScale: 1.0, nozzleOpen: false)
                balloon.substep(dt: dt, env: env, options: opts)
            }
        }
        return balloon.positions
    }

    /// 未充气形态：顶点向骨架脚点收缩(1 - 1/λ_std,local)（脚点沿边界做±3邻域平均以去掉尖角处的单点异常），
    /// 气嘴区整体随主体角点移动并按1/1.15缩放；然后零气体、无面积约束、形状匹配关闭，只用膜边L0与弯曲平滑松弛。
    /// 团块腔收缩后已是按1/λ缩小的形状（面积≈A_defl、周长≈ℓ0），松弛几乎不动；细长腔由膜边把长度也收到位。
    public static func generateDeflated(plan: RegionPlan, law: LatexLaw = .calibrated, options: Options = Options()) -> [Vector2] {
        var start = plan.positions
        let nozzleSet = Set(plan.nozzle.vertices)
        var lambdaOfVertex = [Double](repeating: plan.chambers.first?.lambdaStd ?? BalloonCalibration.lambdaStd, count: start.count)
        for ch in plan.chambers { for v in ch.vertexIDs { lambdaOfVertex[v] = ch.lambdaStd } }
        for th in plan.throats where !th.isNozzle { for v in th.vertexIDs { lambdaOfVertex[v] = th.lambdaStd } }
        let outer = plan.loops[0]
        let n = outer.count
        // 脚点滤波（沿外环±5逐坐标取中值，排除气嘴顶点）：气嘴根部几个主腔顶点的内向弦落在尖端内、脚点偏离主腔中心，
        // 直接收缩会留下一根λ达数十的刺；中值滤波让它们随主腔一起收缩
        var feet = plan.skeletonFeet
        for i in 0..<n {
            var xs: [Double] = []
            var ys: [Double] = []
            for k in -5...5 {
                let j = (i + k + n) % n
                if nozzleSet.contains(j) { continue }
                xs.append(plan.skeletonFeet[j].x)
                ys.append(plan.skeletonFeet[j].y)
            }
            if !xs.isEmpty {
                xs.sort(); ys.sort()
                feet[i] = Vector2(x: xs[xs.count / 2], y: ys[ys.count / 2])
            }
        }
        for i in 0..<n where !nozzleSet.contains(i) {
            start[i] = feet[i] + (plan.positions[i] - feet[i]) * (1.0 / lambdaOfVertex[i])
        }
        for lp in plan.loops.dropFirst() {
            for k in 0..<lp.count {
                let v = lp.start + k
                var bestFoot = feet[0]
                var best = Double.infinity
                for i in 0..<n where !nozzleSet.contains(i) {
                    let d = feet[i].distance(to: plan.positions[v])
                    if d < best { best = d; bestFoot = feet[i] }
                }
                start[v] = bestFoot + (plan.positions[v] - bestFoot) * (1.0 / lambdaOfVertex[v])
            }
        }
        // 气嘴：角点（区域首尾顶点）随主体收缩，其余按1/1.15绕基点缩放并平移到新基点
        let nozzleIDs = plan.nozzle.vertices
        if nozzleIDs.count >= 2 {
            let cA = nozzleIDs.first!, cB = nozzleIDs.last!
            start[cA] = feet[cA] + (plan.positions[cA] - feet[cA]) * (1.0 / lambdaOfVertex[cA])
            start[cB] = feet[cB] + (plan.positions[cB] - feet[cB]) * (1.0 / lambdaOfVertex[cB])
            let baseStd = (plan.positions[cA] + plan.positions[cB]) * 0.5
            let baseDefl = (start[cA] + start[cB]) * 0.5
            for v in nozzleIDs where v != cA && v != cB {
                start[v] = baseDefl + (plan.positions[v] - baseStd) * (1.0 / 1.15)
            }
        }
        // 松弛：零气体、无面积约束、形状匹配关闭，只有膜边（目标λ=1）与弯曲平滑
        let (balloon, _) = makeBalloon(plan: plan, law: law)
        for r in balloon.regions { r.moles = 0; r.imposedPressure = 0 }
        balloon.setPositions(start, resetVelocity: true)
        let env = GasEnvironment.standardAir
        var opts = quietOptions()
        opts.shapeMatchingBeta = 0
        opts.areaConstraintEnabled = false
        let dt = 1.0 / (options.fps * Double(options.substepsPerFrame))
        let frames = Int(options.deflatedRelaxSeconds * options.fps)
        for _ in 0..<frames {
            for _ in 0..<options.substepsPerFrame {
                balloon.substep(dt: dt, env: env, options: opts)
                smoothBending(balloon, amount: options.bendingSmoothing)
                // 准静态：只保留位置投影，不让修正变成速度（零气体时顶点只有微克级乳胶质量，动力学松弛会振荡）
                balloon.setUniformVelocity(.zero)
            }
        }
        return balloon.positions
    }

    /// 弯曲平滑：每个顶点向两邻点中点靠一小步（沿各自的环），保持整体质心。
    static func smoothBending(_ balloon: SoftBalloon, amount: Double) {
        var target = balloon.positions
        for i in 0..<balloon.vertexCount {
            let mid = (balloon.positions[balloon.prevVertex[i]] + balloon.positions[balloon.nextVertex[i]]) * 0.5
            target[i] = balloon.positions[i] + (mid - balloon.positions[i]) * amount
        }
        balloon.setPositions(target, resetVelocity: false)
    }

    public static func generate(plan: RegionPlan, law: LatexLaw = .calibrated, options: Options = Options()) -> Keyframes {
        Keyframes(deflated: generateDeflated(plan: plan, law: law, options: options),
                  standard: plan.positions,
                  max: generateMax(plan: plan, law: law, options: options))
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

    public static func build(plan: RegionPlan, keyframes: Keyframes, tolerance: Double = 1e-9) throws -> [AreaTable] {
        var tables: [AreaTable] = []
        let regions: [(String, [Int])] = plan.chambers.map { ($0.name, $0.vertexIDs) } + plan.throats.map { ($0.name, $0.vertexIDs) }
        let count = AreaTable.sampleCount
        var blends: [[Vector2]] = []
        for k in 0..<count {
            let s = -1.0 + 2.0 * Double(k) / Double(count - 1)
            blends.append(blend(keyframes, s: s))
        }
        for (name, ids) in regions {
            var values: [Double] = []
            for k in 0..<count { values.append(PolygonMath.signedArea(of: blends[k], indices: ids)) }
            for k in 1..<count where values[k] < values[k - 1] - tolerance {
                throw MeshKitError.areaTableNotMonotonic(region: name, index: k)
            }
            tables.append(AreaTable(regionName: name, values: values))
        }
        return tables
    }
}
