import Foundation

/// 气嘴描述：气嘴区（按喉道区处理）、所连腔、结顶点对与唇顶点对（Q15）。
public struct NozzleDescriptor: Equatable, Sendable {
    /// 气嘴区在`regions`中的下标。
    public var regionIndex: Int
    /// 气嘴所连腔在`regions`中的下标。
    public var chamberIndex: Int
    public var knotA: Int
    public var knotB: Int
    public var lipA: Int
    public var lipB: Int
    /// 颈根那两个顶点（气嘴区与主体相接处）。结口与唇端的宽度都以它们的间距为基准（决策168）。
    /// -1表示没给，此时两条宽度约束都不生效。
    public var rootA: Int = -1
    public var rootB: Int = -1
    /// 颈根过渡带长度（米，沿外环从气嘴角点向主体两侧量）：带内主体膜边的λ_std从气嘴的λ_std平滑过渡到主体的λ_std（决策61）。0表示不设。
    public var transitionLength: Double = 0
    /// 打结后两个结顶点之间保留的宽度，按**当前唇宽**的比例给（决策154、163）。**0是原行为**：两点投影到同一点。
    /// 真实气球打结后是一小团橡胶、不是一个点；捏成一点之后气嘴只剩一根刺，
    /// 需求方2026-09-16「结口现在只收敛成一个点，需恢复真实气球打结后的小三角形状」。
    ///
    /// **是比例而不是固定米数**（决策163）：气嘴整体在三帧关键形态之间缩放，放空时会缩到标准态的约1/4，
    /// 而固定米数的结口宽度不跟着缩，于是结口被撑得比它周围的气嘴还宽、区域翻转，
    /// 触发决策123的刚体拟合兜底与「不可恢复状态」复位——实测treble放空的单帧位移会从32 mm冲到84 mm，
    /// 越过`AssetRuntimeTests`的60 mm连续性上限。按比例给就自动跟着缩。
    public var knotWidthRatio: Double = 0
    /// 打结后**唇端**保留的宽度，同样相对颈根宽（决策168）。0表示不约束唇端。
    ///
    /// 决策154 只让两个**结**顶点分开，唇端（结之外那一小截）没人管，于是气压把它撑成一个
    /// **平头的方桩**而不是三角形（需求方2026-09-17「没有看到结口处的软性三角形」）。
    /// 真实气球打结后，结之下是一小片被捏扁的橡胶，从结口宽度收到近乎一点。
    /// 把唇端也约束到一个更小的宽度，结口到唇端之间自然就是那个三角。
    public var tipWidthRatio: Double = 0
    /// 参考颈根宽（米）：资产标准帧里那两个颈根顶点的间距（已按 `sizeScale` 缩放）。
    /// `SoftBalloon.knotWidthBasisClamped` 打开时，结口／唇端宽度的基准取「当前值与它的较小者」。
    /// 0 表示没给（程序化几何），此时封顶不生效、逐位退回原行为。
    public var referenceRootWidth: Double = 0

    /// 这一刻的颈根宽（米）：气嘴两端与主体相接的那两个顶点的间距。
    ///
    /// **两个宽度都以它为基准，而不是以唇宽为基准**（决策168）。决策163 当时用的是唇宽，
    /// 那时唇端不受约束所以没问题；现在唇端也要约束，再拿唇宽当基准就成了自指
    /// （唇宽决定结口宽度、结口宽度又决定唇宽），一收就收到零。颈根这两个顶点不受这两条约束，
    /// 是这条链上唯一干净的基准。
    public func rootWidth(_ positions: [Vector2]) -> Double {
        guard rootA >= 0, rootB >= 0, rootA < positions.count, rootB < positions.count else { return 0 }
        let live = positions[rootA].distance(to: positions[rootB])
        // 结口是一小团**固定大小**的橡胶，不该跟着被撑开的颈根一起变宽（需求方1.1.0实机第2条）。
        // 实测 round 从上压 0.90 档颈根 11.0→100.9 mm（+815%），结口宽按这个基准跟着涨到 87.4 mm。
        // 封顶只在「被撑宽」的一侧生效：放气时当前值小于参考值，基准仍是当前值，
        // 决策163「按比例给就自动跟着缩」那条逐位保留。参考值为0（程序化几何）时整条不生效。
        guard SoftBalloon.knotWidthBasisClamped, referenceRootWidth > 1e-12 else { return live }
        return Swift.min(live, referenceRootWidth)
    }

    /// 这一刻的结口保留宽度（米）。
    public func knotWidth(_ positions: [Vector2]) -> Double {
        guard knotWidthRatio > 0 else { return 0 }
        return rootWidth(positions) * knotWidthRatio
    }

    /// 这一刻的唇端保留宽度（米）。
    public func tipWidth(_ positions: [Vector2]) -> Double {
        guard tipWidthRatio > 0 else { return 0 }
        return rootWidth(positions) * tipWidthRatio
    }

    public init(regionIndex: Int, chamberIndex: Int, knotA: Int, knotB: Int, lipA: Int, lipB: Int) {
        self.regionIndex = regionIndex
        self.chamberIndex = chamberIndex
        self.knotA = knotA
        self.knotB = knotB
        self.lipA = lipA
        self.lipB = lipB
    }
}

/// 三帧关键形态与逐区域面积表（设计5.5）：形状匹配目标按区域目标面积在面积表上反查s_key，再对关键形态分段线性插值。
public struct KeyframeSet: Equatable, Sendable {
    public var deflated: [Vector2]
    public var standard: [Vector2]
    public var max: [Vector2]
    /// 与`SoftBalloon.regions`同序的65点面积表（空数组表示该区域退回按√(A_target/A_rest)缩放）。
    public var areaTables: [[Double]]

    public init(deflated: [Vector2], standard: [Vector2], max: [Vector2], areaTables: [[Double]]) {
        self.deflated = deflated
        self.standard = standard
        self.max = max
        self.areaTables = areaTables
    }

    /// 由目标面积反查s_key（分段线性，截到[-1,1]）。
    public static func shapeParameter(table: [Double], area a: Double) -> Double {
        let n = table.count
        if n < 2 { return 0 }
        if a <= table[0] { return -1 }
        if a >= table[n - 1] { return 1 }
        var lo = 0, hi = n - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if table[mid] <= a { lo = mid } else { hi = mid }
        }
        let f = (a - table[lo]) / Swift.max(table[hi] - table[lo], 1e-18)
        let sLo = -1.0 + 2.0 * Double(lo) / Double(n - 1)
        let sHi = -1.0 + 2.0 * Double(hi) / Double(n - 1)
        return sLo + (sHi - sLo) * f
    }

    /// 顶点i在形态参数s处的位置。
    @inline(__always)
    public func position(_ i: Int, s: Double) -> Vector2 {
        if s <= 0 {
            let t = s + 1.0
            return deflated[i] + (standard[i] - deflated[i]) * t
        }
        return standard[i] + (max[i] - standard[i]) * s
    }
}

/// 一只软体气球：顶点环 + 区域（腔与喉道区）+ XPBD子步求解。
///
/// 对应算法设计5.1、5.3、5.4、5.5与试验脚本`xpbd_ring_experiment.py`v5的`Balloon`类。
/// 约束顺序固定：接触 → 腔面积（零柔度，目标A_eq）→ 逐边均匀化到λ_eq与上限 → 分簇形状匹配（质量加权、去动量）→ 附着。
/// 子步拆成`beginSubstep`（预测与积分）、接触投影（由调用方在两段之间完成）、`projectInternalConstraints`、
/// 附着（调用方）、`endSubstep`（速度回算）；`substep`是单气球场景的便捷封装，参考试验用它。
/// 单位SI；只在物理线程上使用。
public final class SoftBalloon {
    public let law: LatexLaw
    public let vertexCount: Int
    /// 当前位置，m。
    public private(set) var positions: [Vector2]
    /// 速度，m/s。
    public private(set) var velocities: [Vector2]
    /// 子步开始时的位置（速度回算用）。
    public private(set) var previousPositions: [Vector2]
    /// 形状匹配参考形状（标准形态）。
    public let restPositions: [Vector2]
    /// 各区域在参考形状下的多边形面积。
    public let restAreas: [Double]
    /// 区域列表（腔与喉道区）。
    public let regions: [Region]
    /// 未拉伸边长L0_e，m。
    public private(set) var restEdgeLengths: [Double]
    /// 每顶点乳胶质量，kg。
    public private(set) var latexMassPerVertex: [Double]
    /// 乳胶总质量，kg（重算L0时按边长重新分配）。
    public let latexMass: Double
    /// 每顶点当前惯性质量（乳胶 + 气体份额 + 液体份额 + 附加质量份额），kg。
    public private(set) var masses: [Double]
    /// 每条膜边所属区域编号（-1为无归属）。
    public let edgeOwner: [Int]
    /// 每个顶点所属区域编号（共享顶点取后声明的区域，与试验脚本一致）。
    public let regionOfVertex: [Int]
    /// 逐顶点外力累加器（N），每子步清零。
    public var externalForces: [Vector2]
    /// 逐顶点附加惯性质量（kg，决策79）：只进惯性，不受重力与浮力，与附加质量同一口径。
    /// 按压与拉扯时代表「手的有效质量」：外力直接打在只有两克的受力面上时，物理量级的力一个子步就能把它推出十几厘米，
    /// 现实中按下去的是手，不是球皮本身。空数组表示没有附加质量（参考试验与资产管线逐位不变）。
    public var extraVertexMass: [Double] = []
    /// 气嘴（程序化圆形与资产形状都有；纯试验几何可为nil）。
    public var nozzle: NozzleDescriptor?
    /// 气嘴是否打结。
    public var isTied: Bool = true
    /// 三帧关键形态（资产形状）；nil时形状匹配目标为参考形状按√(A_target/A_rest)缩放（程序化形状与参考试验）。
    public var keyframeSet: KeyframeSet?
    /// 顶点环拓扑：膜边i从顶点i指向`nextVertex[i]`；带孔形状（donut）有多个环，每个环各自闭合。
    public let nextVertex: [Int]
    public let prevVertex: [Int]
    /// 每个顶点所属的环编号与各环的起止（起点、顶点数）。
    public let loopOfVertex: [Int]
    public let loopRanges: [(start: Int, count: Int)]
    /// 弯曲约束的每子步缓冲（逐顶点目标形状、逐顶点膜线张力、逐区域膜线张力），避免每子步分配。
    var bendingGoal: [Vector2] = []
    var bendingLineForce: [Double] = []
    var bendingLineStretch: [Double] = []
    var bendingRegionForce: [Double] = []
    var bendingRegionStretch: [Double] = []
    var bendingDelta: [Vector2] = []
    var bendingScale: [Double] = []
    var membraneDelta: [Vector2] = []
    private var bendingStrideCache: [Int] = []
    var bendingRegionScale: [Double] = []
    /// 环内未拉伸弧长的前缀和与各环总长（弯曲约束按材料长度取参考跨度用），每子步刷新。
    var restArcPrefix: [Double] = []
    var loopRestLength: [Double] = []
    /// 逐顶点到最近喉道区顶点的环距离（决策79）：弯曲约束在交界附近按跨度淡出。
    /// 关键形态在气嘴与喉道交界处与平衡形态有毫米级差异（颈根带折角本来就交渲染阶段平滑，决策72），
    /// 而弯曲约束在这个刚度下几乎是硬约束，毫米级的常驻残差会与面积约束长期对拉（本机实测静置气球抖到11 m/s）。
    public private(set) var bendingThroatDistance: [Int] = []
    /// 交界淡出的顶点数。
    static let bendingFadeVertices = 4
    /// 膜跨度与弯曲约束的每子步扫掠次数与Jacobi欠松弛系数（决策79；标定期间可由工具改写）。
    static var bendingIterations = 2
    static var bendingRelax = 0.3
    /// 弯曲修正中当作搬运（不进入速度回算）的比例，0到1。
    static var bendingTransport = 0.5
    /// 交界死区（相对目标跨度长度的比例）。
    static var bendingDeadBand = 0.25
    /// 膜约束按充气程度淡出的阈值：目标面积低于标准面积的这个比例时线性淡出到0（决策79）。
    static let slackAreaFraction = 0.6
    static var debugImplicit = false
    /// 逐阶段诊断钩子（默认nil，产品路径每子步只多几次nil判断）。
    /// 为什么要它：颈根边在接触下顶到兜底线`maxEdgeStretch`，而`projectEdges`里明明已经有一条
    /// λ_max 的硬帽（`len > cap`那一支、柔度为0）。要分清「哪一阶段把边拉过去、哪一阶段又没拉回来」，
    /// 只能在子步内部逐阶段读数——`PhysicsWorld`把各阶段拆开逐球调用，从外面看不到中间态。
    public static var diagnosticStageHook: ((String, SoftBalloon) -> Void)?
    var debugMaxEdge = 0.0
    var debugMaxBend = 0.0
    var debugEdgeAt = -1
    var debugBendAt = -1
    /// 覆盖自动跨度序列（仅标定工具用；空表示按环长自动取2的幂）。
    static var bendingStrideOverride: [Int] = []

    /// - Parameter loops: 各环的顶点数，按顶点数组顺序排列；nil表示单环。外环逆时针，孔环顺时针（都使膜的外法向指向气球外部）。
    public init(positions: [Vector2], regions: [Region], law: LatexLaw = .calibrated,
                latexMass: Double = PhysicsConstants.latexMass, nozzle: NozzleDescriptor? = nil, loops: [Int]? = nil) {
        self.law = law
        self.vertexCount = positions.count
        self.positions = positions
        self.velocities = Array(repeating: .zero, count: positions.count)
        self.previousPositions = positions
        self.restPositions = positions
        self.regions = regions
        self.externalForces = Array(repeating: .zero, count: positions.count)
        self.nozzle = nozzle
        let n = positions.count

        let loopCounts = loops ?? [n]
        precondition(loopCounts.reduce(0, +) == n, "loop vertex counts must sum to the vertex count")
        var next = [Int](repeating: 0, count: n)
        var prev = [Int](repeating: 0, count: n)
        var loopOf = [Int](repeating: 0, count: n)
        var ranges: [(start: Int, count: Int)] = []
        var start = 0
        for (li, count) in loopCounts.enumerated() {
            ranges.append((start, count))
            for k in 0..<count {
                let i = start + k
                next[i] = start + (k + 1) % count
                prev[i] = start + (k - 1 + count) % count
                loopOf[i] = li
            }
            start += count
        }
        self.nextVertex = next
        self.prevVertex = prev
        self.loopOfVertex = loopOf
        self.loopRanges = ranges
        self.lastPenetration = [Double](repeating: 0, count: n)
        self.penetrationNow = [Double](repeating: 0, count: n)
        self.windowPenetrationNow = [Double](repeating: 0, count: n)

        var l0 = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let j = next[i]
            l0[i] = positions[i].distance(to: positions[j])
        }
        var regionOfVertex = [Int](repeating: -1, count: n)
        for (ci, region) in regions.enumerated() {
            for vid in region.vertexIDs { regionOfVertex[vid] = ci }
        }
        var edgeOwner = [Int](repeating: -1, count: n)
        for (ci, region) in regions.enumerated() {
            var edges: [Int] = []
            let ids = region.vertexIDs
            for k in 0..<ids.count {
                let i = ids[k]
                let j = ids[(k + 1) % ids.count]
                if next[i] == j {
                    edges.append(i)
                    edgeOwner[i] = ci
                } else if prev[i] == j && loopOf[i] != 0 {
                    // 孔环在区域多边形里按反向遍历（区域多边形保持逆时针），膜边仍按环方向记为j→i
                    edges.append(j)
                    edgeOwner[j] = ci
                }
            }
            region.edgeIDs = edges
        }
        for region in regions {
            for e in region.edgeIDs {
                let j = next[e]
                l0[e] = positions[e].distance(to: positions[j]) / region.lambdaStd
            }
            region.perimeter0 = region.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        }
        self.restEdgeLengths = l0
        self.edgeOwner = edgeOwner
        self.regionOfVertex = regionOfVertex

        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let prevL = l0[prev[i]]
            latexMasses[i] = latexMass * (prevL + l0[i]) / (2.0 * totalL0)
        }
        self.latexMassPerVertex = latexMasses
        self.latexMass = latexMass
        self.masses = latexMasses

        var restAreas: [Double] = []
        for region in regions {
            let a = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
            region.area = a
            restAreas.append(a)
        }
        self.restAreas = restAreas

        // 弯曲约束权重：逐顶点到最近喉道区顶点的环距离（沿环BFS，上限64）。跨度s的约束要求整段跨度都可靠，
        // 权重取clamp((d - s)/fade, 0, 1)：气嘴与喉道的关键形态与平衡形态有毫米级差异，跨过它的约束会把两侧的膜边拉到λ 7以上（本机实测）。
        let maxDist = 64
        var dist = [Int](repeating: maxDist, count: n)
        var frontier: [Int] = []
        for i in 0..<n where regionOfVertex[i] >= 0 && regions[regionOfVertex[i]].isThroat {
            dist[i] = 0
            frontier.append(i)
        }
        var step = 0
        while !frontier.isEmpty && step < maxDist {
            step += 1
            var nextFrontier: [Int] = []
            for v in frontier {
                for u in [next[v], prev[v]] where dist[u] > step {
                    dist[u] = step
                    nextFrontier.append(u)
                }
            }
            frontier = nextFrontier
        }
        self.bendingThroatDistance = dist
    }

    /// 扣掉一组顶点位移里的刚体分量（质量加权的整体平移与绕质心的转动）。
    /// 膜约束只该改变形状：不扣转动时，持续偏心的形变会逐子步注入角动量，按压20 N时气球7转每秒地自旋（本机实测45 rad/s）。
    /// 设计5.5原本就写明形状匹配「角动量不作修正、靠阻尼」，膜变硬之后这笔账必须还（决策88）。
    func removeRigidComponent(_ delta: inout [Vector2]) {
        var mTotal = 0.0
        var com = Vector2.zero
        for i in 0..<vertexCount {
            mTotal += masses[i]
            com += positions[i] * masses[i]
        }
        guard mTotal > 1e-12 else { return }
        com *= 1.0 / mTotal
        var linear = Vector2.zero
        for i in 0..<vertexCount { linear += delta[i] * masses[i] }
        linear *= 1.0 / mTotal
        var torque = 0.0
        var inertia = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let d = delta[i] - linear
            torque += masses[i] * (r.x * d.y - r.y * d.x)
            inertia += masses[i] * r.lengthSquared
        }
        let omega = inertia > 1e-12 ? torque / inertia : 0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            delta[i] -= linear + Vector2(x: -r.y, y: r.x) * omega
        }
    }

    /// 死区：|c| ≤ band时为0，超出部分线性。
    @inline(__always)
    func deadBand(_ c: Double, _ band: Double) -> Double {
        if band <= 0 { return c }
        if c > band { return c - band }
        if c < -band { return c + band }
        return 0
    }

    /// 跨度序列：由粗到细的2的幂，上限为最短环顶点数的四分之一（决策79）。
    /// 单一跨度时长波长模态收敛极慢（凹陷宽度越大越软），多尺度等价于一次多重网格的粗网格修正。
    var bendingStrides: [Int] {
        if !SoftBalloon.bendingStrideOverride.isEmpty { return SoftBalloon.bendingStrideOverride }
        if !bendingStrideCache.isEmpty { return bendingStrideCache }
        let minLoop = loopRanges.map(\.count).min() ?? vertexCount
        var out: [Int] = []
        var s = 1
        while s * 4 <= minLoop {
            out.append(s)
            s *= 2
        }
        if out.isEmpty { out = [1] }
        bendingStrideCache = out.reversed()
        return bendingStrideCache
    }

    /// 跨度s在顶点i处的可靠权重（交界淡出）。
    @inline(__always)
    func bendingSpanWeight(_ i: Int, stride: Int) -> Double {
        let fade = Double(SoftBalloon.bendingFadeVertices)
        let d = Double(bendingThroatDistance[i] - stride)
        return min(max(d / fade, 0.0), 1.0)
    }

    // MARK: - 几何与质量

    public func updateRegionGeometry() {
        for region in regions {
            region.area = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
        }
    }

    /// 改某区域的预拉伸比并同步其膜边L0、周长ℓ0与乳胶质量分布（当前位置视为标准形态；只在构造后、首次子步前调用）。
    public func resetLambdaStd(regionIndex: Int, lambda: Double) {
        let region = regions[regionIndex]
        region.resetLambdaStd(lambda)
        var l0 = restEdgeLengths
        for e in region.edgeIDs { l0[e] = positions[e].distance(to: positions[nextVertex[e]]) / lambda }
        region.perimeter0 = region.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        restEdgeLengths = l0
        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: vertexCount)
        for i in 0..<vertexCount { latexMasses[i] = latexMass * (l0[prevVertex[i]] + l0[i]) / (2.0 * totalL0) }
        latexMassPerVertex = latexMasses
        masses = latexMasses
    }

    /// 颈根过渡带：主体在标准形态下并非处处λ_std，靭根附近的乳胶几乎未拉伸（气嘴λ≈1），用统一λ_std会让未充气形态的主体在颈根处缩成比颈还细的柄、
    /// 极限形态在颈根处内收或折叠（round未充气、notes与rabbit-cookie极限预览复现）。带内主体边的λ_e按环距d从气嘴λ_std平滑步过渡到主体λ_std，
    /// L0 = ℓ_std/λ_e；同步区域ℓ0与乳胶质量分布。只在构造后、首次子步前调用（当前位置视为标准形态）。
    public func applyNozzleTransition(length: Double) {
        guard let nz = nozzle, length > 0 else { return }
        let noz = regions[nz.regionIndex]
        let body = regions[nz.chamberIndex]
        let lamN = noz.lambdaStd, lamB = body.lambdaStd
        guard lamB > lamN else { return }
        let ids = noz.vertexIDs
        guard ids.count >= 2 else { return }
        var l0 = restEdgeLengths
        func blend(_ d: Double) -> Double {
            let t = min(max(d / length, 0.0), 1.0)
            let s = t * t * (3.0 - 2.0 * t)
            return lamN + (lamB - lamN) * s
        }
        // 角点A向prev方向走（边id = 起点），角点B向next方向走
        var d = 0.0
        var v = ids[0]
        while d < length {
            let e = prevVertex[v]
            if edgeOwner[e] != nz.chamberIndex { break }
            let len = positions[e].distance(to: positions[v])
            l0[e] = len / blend(d + 0.5 * len)
            d += len
            v = e
        }
        d = 0.0
        v = ids[ids.count - 1]
        while d < length {
            let e = v
            if edgeOwner[e] != nz.chamberIndex { break }
            let len = positions[e].distance(to: positions[nextVertex[e]])
            l0[e] = len / blend(d + 0.5 * len)
            d += len
            v = nextVertex[e]
        }
        restEdgeLengths = l0
        body.perimeter0 = body.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: vertexCount)
        for i in 0..<vertexCount { latexMasses[i] = latexMass * (l0[prevVertex[i]] + l0[i]) / (2.0 * totalL0) }
        latexMassPerVertex = latexMasses
        masses = latexMasses
    }

    /// 面积与膜周长一起刷新。构造后各区域perimeter为0，首次子步前的平衡压力读数会把膜张力项当作0（A_eq退化为自由面积、压差≈0）；
    /// 参考试验保持这一行为以逐位对照，产品路径（GasNetwork构造时）先调用本方法。
    public func refreshRegionGeometry() {
        for region in regions {
            region.area = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
            region.perimeter = regionPerimeter(region)
        }
    }

    /// 乳胶 + 内含气体 + 液体 + 附加质量，按区域顶点均分。液体质量计入惯性但不受重力（重力由静压力承担）。
    /// 气嘴所连腔的份额同时分给气嘴区顶点：气嘴区不记气体，6个顶点只有乳胶质量（约35 mg，为主体顶点的1/14），
    /// 在接触中会承担绝大部分修正而被甩飞；结口在现实中也是厚实的橡胶团。无气嘴的试验几何不受影响。
    public func updateMasses(env: GasEnvironment, options: SolverOptions) {
        masses = latexMassPerVertex
        if !extraVertexMass.isEmpty {
            for i in 0..<vertexCount { masses[i] += extraVertexMass[i] }
        }
        for (ri, region) in regions.enumerated() {
            let gasMass = region.gasMass + region.liquidMass
            let addedMass = options.addedMassCoefficient * env.density * region.volume()
            if let nz = nozzle, nz.chamberIndex == ri {
                let extra = regions[nz.regionIndex].vertexIDs.filter { !region.vertexIDs.contains($0) }
                let share = (gasMass + addedMass) / Double(region.vertexIDs.count + extra.count)
                for vid in region.vertexIDs { masses[vid] += share }
                for vid in extra { masses[vid] += share }
            } else {
                let share = (gasMass + addedMass) / Double(region.vertexIDs.count)
                for vid in region.vertexIDs { masses[vid] += share }
            }
        }
    }

    public func edgeLength(_ i: Int) -> Double {
        positions[i].distance(to: positions[nextVertex[i]])
    }

    /// 两个顶点沿环的最短步数；不在同一环时返回Int.max。
    public func ringDistance(_ a: Int, _ b: Int) -> Int {
        if loopOfVertex[a] != loopOfVertex[b] { return Int.max }
        let r = loopRanges[loopOfVertex[a]]
        let ia = a - r.start, ib = b - r.start
        let d = positiveModulo(ia - ib, r.count)
        return min(d, r.count - d)
    }

    public func regionPerimeter(_ region: Region) -> Double {
        var p = 0.0
        for e in region.edgeIDs { p += edgeLength(e) }
        return p
    }

    /// 每条边的拉伸比。
    public func edgeLambdas() -> [Double] {
        (0..<vertexCount).map { edgeLength($0) / restEdgeLengths[$0] }
    }

    public func kineticEnergy() -> Double {
        var e = 0.0
        for i in 0..<vertexCount { e += 0.5 * masses[i] * velocities[i].lengthSquared }
        return e
    }

    public func maxSpeed() -> Double {
        velocities.reduce(0.0) { max($0, $1.length) }
    }

    /// 顶点位置的算术中心。
    public var centroid: Vector2 {
        var c = Vector2.zero
        for p in positions { c += p }
        return c * (1.0 / Double(vertexCount))
    }

    /// 总惯性质量，kg。
    public var totalMass: Double { masses.reduce(0.0, +) }

    /// 总动量，kg·m/s。
    public var momentum: Vector2 {
        var p = Vector2.zero
        for i in 0..<vertexCount { p += velocities[i] * masses[i] }
        return p
    }

    /// 质量加权质心速度。
    public var centerVelocity: Vector2 {
        let m = totalMass
        return m > 0 ? momentum * (1.0 / m) : .zero
    }

    /// 轴对齐包围盒。
    public var boundingBox: BoardRect {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in positions {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// 顶点沿方向n的投影宽度。
    public func projectedWidth(along n: Vector2) -> Double {
        var lo = Double.infinity, hi = -Double.infinity
        for p in positions {
            let d = p.dot(n)
            lo = min(lo, d); hi = max(hi, d)
        }
        return hi - lo
    }

    /// 颈根／气嘴区在接触下被撑成喇叭口的修法（2026-09-17）。
    ///
    /// **根因（`--stage` 逐阶段实测，round/top 压到面积比 0.95 的准静态平衡）**：
    /// 接触本身**没有**把颈根边拉长（接触前后 λ颈根 10.596 → 10.596，个别边还被压短了 8.14 → 6.72）。
    /// 真正拉开它的是紧随其后的腔面积零柔度硬约束：窗口把主腔压扁，`projectGasArea` 必须把面积还回来，
    /// 而整只球唯一还能外扩的地方就是颈——一个阶段就把 λ颈根 从 10.6 推到 **33.7**（notes 49.9、treble 18.9）。
    /// `projectEdges` 里本来就有一条 λ_max 的硬帽（`len > cap` 那一支柔度为 0），可它**只扫一遍高斯-赛德尔**：
    /// 在一整串都超限的轮廓上，夹住一条边就把相邻那条拉得更长，实测只从 33.7 收到 **16.3**，
    /// 而且峰值**换了一条边**（边 91 在面积阶段还进不了前五，边阶段之后成了最大的 16.272）。
    /// 于是全流程里唯一收敛的限幅器只剩 `clampEdgeStretch`（8 轮扫掠、带链式传播），
    /// 它的上限却是 1.5×λ_max 的兜底线 8.71——**颈根就停在兜底线上，而不是材料上限上**。
    ///
    /// 修法就是「让 λ ≤ λ_max 这条约束也收敛一次」：复用这里已经写好的链式 8 轮扫掠，
    /// 在兜底那一轮之后，对颈根／气嘴区的边再按 λ_max 硬投影一遍，超出部分按质量分回两端、当作搬运。
    /// `.neck` 只作用于气嘴区顶点沿环外扩 `neckStretchRing` 步围出的那些边，因此
    /// **参考试验 A 到 E（`nozzle` 为 nil）逐位不进这条路**；`.global` 是对全部边做同样的事，留作 A/B。
    public enum NeckStretchClamp: Sendable {
        /// 2026-09-17 之前的行为：只有 1.5×λ_max 的兜底。
        case off
        /// 只夹颈根／气嘴区（默认）。
        case neck
        /// 全部边都夹到 λ_max（A/B 用；会改变 notes 的自由态，它的全球最大边本来就是 6.03 > λ_max）。
        case global
    }
    public static var neckStretchClamp: NeckStretchClamp = .neck
    /// 颈根窗口：从气嘴区顶点沿环再往主体走几步。2 对应探针「站 0 到 4」的口径。
    public static var neckStretchRing = 2
    /// 硬投影的扫掠轮数（决策113 定的 8 轮；标定时可改）。
    public static var clampSweeps = 8
    /// 候选乙：颈根／气嘴区的边约束额外扫几遍（0 为关）。与 `.neck` 独立，可单独 A/B。
    public static var neckEdgeExtraSweeps = 0
    /// 结口／唇端宽度的基准是否对「参考颈根宽」封顶（需求方1.1.0实机第2条，见 `NozzleDescriptor.rootWidth`）。
    public static var knotWidthBasisClamped = true
    /// 颈的横向封顶：逐站给对称顶点对一个宽度上限（需求方1.1.0实机第2、10条）。
    ///
    /// **为什么是横向**：决策186／191 量到窗口挤压时主腔被压掉的面积经「腔面积零柔度硬约束」
    /// 从颈里挤出去，把颈根撑成喇叭口（round 从上压 0.90 档颈根 11.0→100.9 mm、站4颈宽 +766%，
    /// 而沿中线的颈长只 +50%，需求方看到的正是「只加宽、不伸长」）。
    /// 把横向封住之后，那份面积没有别的出口，只能沿轴向走——这就是第10条要的伸长。
    /// 上限由关键形态给（标准帧与极限帧取大者 × `neckWidthAllowance`），所以正常充放气一路都够宽，
    /// 只有被外力撑开时才咬住。`keyframeSet` 或 `nozzle` 为空（参考试验A到E、程序化几何）时整条不执行。
    public static var neckWidthClampEnabled = true
    /// 上限相对关键形态宽度的倍数。**取 1.20**：这两个参数与边界接触是耦合的，
    /// 1.10 配 6 站时 round 气嘴朝下顶在左下角会激起 359° 的极限环（第3条的同一族），
    /// 站数 4 配余量 1.20 在实测的四形状 × 两落位 × 两朝向上全部安静。
    public static var neckWidthAllowance = 1.20
    /// 从唇往主体数几站（0 唇对、1 结对、2 气嘴区两端，≥3 已在主腔的颈上）。
    /// **取 4**：6 站会把主腔上的弦也封住，与腔面积零柔度硬约束对着推，在边界接触下不稳。
    public static var neckWidthStations = 4
    /// 某一站的关键形态宽度超过颈根站的这个倍数，就不当它是颈（donut 的孔环与 treble 的 S 形笔画
    /// 会让对称配对绕到形状另一头去，`KnotReport.waist` 踩过同一个坑）。
    public static var neckWidthSpanGuard = 3.0
    /// 结口之后那一小片（两个结顶点与两个唇顶点）不膨胀：这四点两两之间的六条距离全部封顶。
    /// 需求方原话「结口之后不膨胀，仅仅是软的」——封顶只挡变大，四个点照样可以整体平移、绕结口转、
    /// 被压弯（六条距离都在上限之内时这条约束一点不动），因此「软」的部分完全保留。
    public static var knotBeyondClampEnabled = true
    /// 上限相对关键形态（标准帧与极限帧取大者）的倍数。
    public static var knotBeyondAllowance = 1.02
    /// 颈根到结口那两条「柄」的上限倍数（比四边形宽松：卷边之外的那一小截颈身本来就能鼓一点）。
    public static var knotStemAllowance = 1.25
    /// 腔被压到标准面积以下时，气嘴区的目标面积封顶在标准面积（见 `projectGasArea`）。
    public static var nozzleTargetSqueezeCapEnabled = true
    /// 气嘴区只有**真的翻转**（有向面积 ≤ 0）时才走决策123 的翻转兜底，压扁不算（见 `unfoldInvertedRegions`）。
    public static var unfoldSkipsFlatNozzle = true
    /// 翻转兜底跳过本子步正被障碍物压着的顶点（见 `unfoldInvertedRegions`）。
    public static var unfoldSkipsContactedVertices = true
    /// 上面那条跳过**只认边界墙的接触**：被**窗口**压着的顶点照样兜底（决策222，2026-09-19）。
    ///
    /// **为什么要分开**：上面那条原本把「墙」与「窗口」一视同仁地算成「别动它」，
    /// 于是窗口把球压塌时**正需要兜底的那些顶点恰好一个都不动**，主腔一路塌到标准面积的 1% 到 3%
    /// （`retreat_flicker --gap` round 三档 0.013／0.019／0.018，轨三本来是 0.871／0.974／0.997），
    /// 塌到头之后 `PhysicsWorld.recoverCollapsedBalloon` 接手复位，并以**空的 `blockerIDs`** 退避；
    /// 「挤压」那条返回判据查的就是 `blockerIDs`，空集上重叠比恒为 0，于是下一帧无条件把球放回
    /// 那扇没动过的窗口底下（`SqueezeReleaseThresholdTests` 两处断言红的真因）。
    ///
    /// **为什么可以只留墙**：决策215 第3条要治的极限环全部集中在「气嘴顶在**边界墙**上」这一族——
    /// 改前 112 例里越 1 mm 的 8 例全在那里，最大的 round/bl/side 是 137.96 mm。
    /// 实测（`neck_contact_main --corner`，112 例）：分开之后**墙那 42 例（bl／b／br）逐位不变**
    /// （合计 9.57 mm、最大 5.71 notes/bl/down），搁板窗口那 70 例合计 11.57 → 11.38、最大 4.47 不变，
    /// 全表 21.13 → 20.94 mm，需求方图 04 姿态 bunny/bl/down 3.50 mm／0.93° 一位不动。
    /// 也就是这条分家**不花钱**。原始数据 `data/investigations/squeeze-retreat-regression-2026-09-19/`。
    ///
    /// 摁回 false 即决策215 的原始行为（上面那条对墙与窗口一视同仁）。
    public static var unfoldContactSkipWallsOnly = true
    /// 主腔（非喉道）被压到标准面积的这个比例以下时，翻转兜底不再跳过任何顶点。**0＝关（默认）**。
    ///
    /// 与上面那条冲着同一件事，口径是「压扁到什么程度」而不是「谁在压」。
    /// **默认关是实测定的**（同一份原始数据）：取 0.50 时两头都不成——坍塌是连续的，
    /// 等腔掉到一半再放开兜底已经来不及（round 从 0.50 走到 0.030 只用了 7 帧，仍被压到 0.022 到 0.027）；
    /// 而「压扁」退避的触发线是面积比 0.55（`PhysicsSettings.maxAreaDeficitSlider = 45`）比它更早咬住，
    /// `SqueezeReleaseThresholdTests` 的前置退避成因会由「挤压」变成「压扁」，反而多红一处。
    /// 留这个旗子是给将来重标那条线时再评。
    public static var unfoldContactSkipMainAreaFloor: Double = 0
    /// 气嘴那几条上限是否跟着当前形态参数在三帧之间插值（默认 false＝取标准帧与极限帧的较大者）。
    ///
    /// **默认关**：跟着 s_key 走在道理上更干净，但实测它在**自由态**就咬住——
    /// bunny 静置时颈根宽由 9.98 掉到 7.58 mm、notes 由 14.69 掉到 8.05，
    /// 原因是运行时的气嘴本来就比标准关键形态大一截（喉道按压差定目标，标准腔压下 λ_target 已是 1.016 到 1.029，
    /// 而 bunny／notes 的气嘴边超出标准帧三成以上）。取极限帧当上限天然留出这一截余量，
    /// 自由态逐位不动，只在被外力撑开时才咬。留这个旗子是为了将来重标关键形态后再评。
    public static var knotBeyondFollowsShapeParameter = false
    /// 封顶的扫掠轮数：夹住一处会把面积挤给相邻一处，一轮收敛不了。
    public static var neckWidthSweeps = 3
    /// 每轮只收回超出量的这个比例（1 = 一步到位）。**取 0.5**：一步到位是个硬开关，
    /// 在「刚好压到上限附近」的位形上会与接触逐帧对推，实测 round 气嘴朝下顶在左下角、余量 1.15 那一档
    /// 会激起 359° 的极限环；半步收回把它压掉，三轮扫掠合起来仍然收敛到上限的 87.5% 以内。
    public static var neckWidthRelax = 0.5

    /// 候选丙：接触修正在颈根附近按「该顶点所在边的当前 λ」衰减（false 为关）。
    /// λ 到达 `contactFalloffOnset`×λ_max 开始衰减，到 λ_max 时衰减到 0。
    public static var contactLambdaFalloff = false
    public static var contactFalloffOnset = 0.8

    /// 候选丙的衰减系数：取该顶点两条相邻边里更大的那个 λ，越接近 λ_max 推得越少，
    /// 到 λ_max 完全不推（位移就留给别的顶点，相当于把它转给邻居）。1 表示不衰减。
    @inline(__always)
    static func contactFalloff(_ b: SoftBalloon, vertex i: Int) -> Double {
        let lamMax = b.law.lambdaMax
        guard lamMax > 1 else { return 1 }
        let onset = lamMax * SoftBalloon.contactFalloffOnset
        guard lamMax > onset else { return 1 }
        let a = b.restEdgeLengths[i] > 1e-12 ? b.edgeLength(i) / b.restEdgeLengths[i] : 0
        let pi = b.prevVertex[i]
        let c = b.restEdgeLengths[pi] > 1e-12 ? b.edgeLength(pi) / b.restEdgeLengths[pi] : 0
        let lam = Swift.max(a, c)
        if lam <= onset { return 1 }
        if lam >= lamMax { return 0 }
        return 1 - (lam - onset) / (lamMax - onset)
    }

    /// 颈根／气嘴区的边掩码（拓扑量，只随 `nozzle` 与 `neckStretchRing` 变，缓存到本体上）。
    private var neckMaskCache: [Bool] = []
    private var neckMaskRing = -1
    private var neckMaskNozzle: NozzleDescriptor?
    /// 本子步最近一次 `clampEdgeStretch` 用的兜底线（`SolverOptions.maxEdgeStretch`）。
    /// 翻转区兜底之后补夹时要用它当松的那一档，见 `clampNeckStretch`。
    private var lastEdgeStretchLimit = Double.infinity
    func neckClampMask() -> [Bool] {
        if neckMaskRing == SoftBalloon.neckStretchRing, neckMaskNozzle == nozzle,
           neckMaskCache.count == vertexCount { return neckMaskCache }
        var inNeck = [Bool](repeating: false, count: vertexCount)
        if let nz = nozzle {
            if nz.regionIndex >= 0, nz.regionIndex < regions.count {
                for v in regions[nz.regionIndex].vertexIDs where v >= 0 && v < vertexCount { inNeck[v] = true }
            }
            for v in [nz.lipA, nz.lipB, nz.knotA, nz.knotB, nz.rootA, nz.rootB]
            where v >= 0 && v < vertexCount { inNeck[v] = true }
            for _ in 0..<Swift.max(SoftBalloon.neckStretchRing, 0) {
                var next = inNeck
                for v in 0..<vertexCount where inNeck[v] {
                    next[nextVertex[v]] = true
                    next[prevVertex[v]] = true
                }
                inNeck = next
            }
        }
        var mask = [Bool](repeating: false, count: vertexCount)
        for e in 0..<vertexCount where inNeck[e] && inNeck[nextVertex[e]] { mask[e] = true }
        neckMaskCache = mask
        neckMaskRing = SoftBalloon.neckStretchRing
        neckMaskNozzle = nozzle
        return mask
    }

    /// 逐边长度的兜底上限（需求方2026-09-16）：任何一段球皮都不该被拉到不真实的长度。
    /// 在全部约束之后再走两轮硬性回拉，按质量分摊、当作搬运（同步移动子步起点），因此不注入速度。
    func clampEdgeStretch(_ limit: Double) {
        lastEdgeStretchLimit = limit
        // 颈的横向封顶与气嘴不膨胀跟着这一步走：`clampEdgeStretch` 是子步里
        // `projectInternalConstraints` 末尾与 `PhysicsWorld` 6.5（附着之后）各调用一次的那个位置，
        // 也就是「位置还能动、速度尚未回算」的两个点，不必动 `PhysicsWorld`。
        // **放在逐边兜底之前**：这两条封顶会把顶点沿连线挪动，可能把邻边拉过 1.5×λ_max 的兜底线
        // （实测 heart 从上压 0.95 档放在之后时全球最大边 8.71→10.19），让兜底跑在后面才守得住。
        clampNeckWidth()
        switch SoftBalloon.neckStretchClamp {
        case .off:
            clampEdgeStretchPass(limit, tightLimit: 0, tightMask: nil)
        case .neck:
            // A 到 E 没有气嘴，掩码全假，这一路等于不存在
            clampEdgeStretchPass(limit, tightLimit: law.lambdaMax,
                                 tightMask: nozzle != nil ? neckClampMask() : nil)
        case .global:
            clampEdgeStretchPass(Swift.min(limit, law.lambdaMax), tightLimit: 0, tightMask: nil)
        }
    }

    /// 颈的横向封顶与结口之后的不膨胀（2026-09-18，第三十批第 2、10 条）。
    ///
    /// 两条都是**距离上限**，做法与 `clampEdgeStretchPass` 完全一致：超出部分沿两点连线按质量分回两端，
    /// 位置与 `previousPositions` 同步搬运。冲量沿连线、等大反向，**线动量与角动量都不变、速度一点不动**，
    /// 因此不会重蹈决策170 那条「收唇端注入角动量、notes 自转不停」的覆辙
    /// （那一条注入在形状匹配的逐顶点目标改写上，不是在这种成对的距离投影上）。
    ///
    /// 上限全部由关键形态导出，只封顶不设下限：放气时几何自己缩小，约束一律不动。
    func clampNeckWidth() {
        guard SoftBalloon.neckWidthClampEnabled || SoftBalloon.knotBeyondClampEnabled else { return }
        guard nozzle != nil, keyframeSet != nil else { return }
        let caps = neckWidthCaps()
        guard !caps.isEmpty else { return }
        // 气嘴自己那几条（`followsShapeParameter`）按**当前形态参数**取上限：气嘴整体在三帧之间缩放，
        // 拿固定的极限帧当上限会放到 3 倍（实测 round 从上压 0.95 档结后面积仍是标准帧的 2.96 倍），
        // 拿固定的标准帧又会在极限充气时把卷边夹死。s_key 由气嘴区自己的目标面积反查，
        // 而目标面积已被 `nozzleTargetSqueezeCapEnabled` 封在标准面积以内，外力挤压推不动它。
        let sNozzle = nozzleShapeParameter()
        for _ in 0..<Swift.max(SoftBalloon.neckWidthSweeps, 1) {
            var moved = false
            for c in caps {
                var cap = c.cap
                if c.followsShapeParameter, let kf = keyframeSet {
                    cap = kf.position(c.a, s: sNozzle).distance(to: kf.position(c.b, s: sNozzle)) * c.allowance
                }
                let d = positions[c.b] - positions[c.a]
                let len = d.length
                guard len > cap, len > 1e-12 else { continue }
                let wa = 1.0 / masses[c.a], wb = 1.0 / masses[c.b]
                let w = wa + wb
                guard w > 1e-18 else { continue }
                let n = d * (1.0 / len)
                let excess = (len - cap) * c.relax
                let da = n * (excess * wa / w)
                let db = n * (-excess * wb / w)
                positions[c.a] += da
                previousPositions[c.a] += da
                positions[c.b] += db
                previousPositions[c.b] += db
                moved = true
            }
            if !moved { break }
        }
    }

    struct NeckWidthCap {
        var a: Int
        var b: Int
        /// 固定上限（颈那几站用极限帧与标准帧的较大者）。
        var cap: Double
        /// 气嘴自己那几条：上限改按当前形态参数在三帧之间插值。
        var followsShapeParameter = false
        var allowance = 1.0
        /// 每轮收回超出量的比例。颈那几站取 `neckWidthRelax`（半步，防与接触对推），
        /// 气嘴自己那几条取 1（一步到位）：它们不与边界接触耦合，半步收不住
        /// （实测 heart 从上压 0.90 档唇边仍被拉到关键形态上限的 1.76 倍）。
        var relax = 1.0
    }
    private var neckWidthCapCache: [NeckWidthCap] = []
    private var neckWidthCapKey: String = ""

    /// 气嘴区当前的形态参数（与 `projectShapeMatching` 同一套反查）。
    func nozzleShapeParameter() -> Double {
        guard let nz = nozzle, let kf = keyframeSet,
              nz.regionIndex >= 0, nz.regionIndex < regions.count,
              nz.regionIndex < kf.areaTables.count, kf.areaTables[nz.regionIndex].count >= 2 else { return 0 }
        let r = regions[nz.regionIndex]
        let aGoal = r.targetArea ?? r.deflatedArea
        return KeyframeSet.shapeParameter(table: kf.areaTables[nz.regionIndex],
                                          area: Swift.max(aGoal, r.deflatedArea))
    }

    /// 上限表（拓扑量＋关键形态，只随 `nozzle`、关键形态与四个静态参数变，缓存在本体上）。
    func neckWidthCaps() -> [NeckWidthCap] {
        guard let nz = nozzle, let kf = keyframeSet else { return [] }
        let key = "\(SoftBalloon.knotBeyondFollowsShapeParameter)|\(SoftBalloon.neckWidthStations)|\(SoftBalloon.neckWidthAllowance)|\(SoftBalloon.neckWidthSpanGuard)|\(SoftBalloon.knotBeyondAllowance)|\(SoftBalloon.knotStemAllowance)|\(SoftBalloon.neckWidthRelax)|\(SoftBalloon.neckWidthClampEnabled)|\(SoftBalloon.knotBeyondClampEnabled)|\(nz.lipA),\(nz.lipB)"
        if key == neckWidthCapKey, !neckWidthCapCache.isEmpty { return neckWidthCapCache }
        var out: [NeckWidthCap] = []
        guard kf.standard.count == vertexCount, kf.max.count == vertexCount else { return [] }
        @inline(__always) func frameWidth(_ a: Int, _ b: Int) -> Double {
            Swift.max(kf.standard[a].distance(to: kf.standard[b]), kf.max[a].distance(to: kf.max[b]))
        }
        if SoftBalloon.neckWidthClampEnabled {
            // 站 j：a = prev^j(lipA)，b = next^j(lipB)。走环表而不是取模，donut／treble 的孔环才不会被串进来。
            var a = nz.lipA, b = nz.lipB
            var rootRef = 0.0
            for j in 0...Swift.max(SoftBalloon.neckWidthStations, 0) {
                if j > 0 {
                    a = prevVertex[a]
                    b = nextVertex[b]
                }
                guard a != b, a >= 0, b >= 0, a < vertexCount, b < vertexCount else { break }
                let w0 = frameWidth(a, b)
                guard w0 > 1e-9 else { continue }
                if j == 2 { rootRef = w0 }                       // 站2＝气嘴区两端，颈根的参照
                if j > 2, rootRef > 1e-9, w0 > rootRef * SoftBalloon.neckWidthSpanGuard { break }
                out.append(NeckWidthCap(a: a, b: b, cap: w0 * SoftBalloon.neckWidthAllowance,
                                        relax: SoftBalloon.neckWidthRelax))
            }
        }
        if SoftBalloon.knotBeyondClampEnabled {
            // 结口之后那一小片：**只封三条边**（结→唇两条与唇边），不封对角线。
            // 边长封住之后这一片的周长长不了，尺寸就长不了；它仍然可以从近乎压平的位形张开成
            // 需求方要的那个小三角，也可以整体平移、绕结口转、被压弯——正是「不膨胀，仅仅是软的」。
            // **对角线不能封**：标准帧里这四个点近乎共线（决策154 记过 notes「四个尖端顶点严格共线、
            // 结口有向面积 0.000」），退化位形上六条距离全封是超定的，高斯-赛德尔会把它整块压塌——
            // 实测 bunny 自由态气嘴区面积由标准帧的 0.96 倍塌到 0.56 倍、heart 0.85 档颈根宽 −71.6%。
            for (a, b) in [(nz.knotA, nz.lipA), (nz.lipA, nz.lipB), (nz.lipB, nz.knotB)] {
                guard a >= 0, b >= 0, a < vertexCount, b < vertexCount, a != b else { continue }
                let w0 = frameWidth(a, b)
                guard w0 > 1e-9 else { continue }
                out.append(NeckWidthCap(a: a, b: b, cap: w0 * SoftBalloon.knotBeyondAllowance,
                                        followsShapeParameter: SoftBalloon.knotBeyondFollowsShapeParameter,
                                        allowance: SoftBalloon.knotBeyondAllowance))
            }
            // 颈根到结口那两条「柄」：结口那一段是预先卷起加厚的实橡胶（决策73 的卷边），
            // 不该被拉成十几毫米的细杆。只封顶不封下限，余量比四边形宽松（默认 1.25）。
            // **不封气嘴区的对角线**：15 条两两距离全封会把气嘴变成刚体，实测 round 从上压 0.95 档
            // 全球最大边 λ 冲到 16.74、bunny 出现自交，接触与面积约束全挤到相邻边上。
            for (a, b) in [(nz.rootA, nz.knotA), (nz.rootB, nz.knotB)] {
                guard a >= 0, b >= 0, a < vertexCount, b < vertexCount else { continue }
                let w0 = frameWidth(a, b)
                guard w0 > 1e-9 else { continue }
                out.append(NeckWidthCap(a: a, b: b, cap: w0 * SoftBalloon.knotStemAllowance,
                                        followsShapeParameter: SoftBalloon.knotBeyondFollowsShapeParameter,
                                        allowance: SoftBalloon.knotStemAllowance))
            }
        }
        neckWidthCapCache = out
        neckWidthCapKey = key
        return out
    }

    /// 颈根／气嘴区那一档单独再夹一次。
    ///
    /// `PhysicsWorld`在 6.5 的逐边兜底**之后**还有一步翻转区兜底（决策123，`unfoldInvertedRegions`），
    /// 它按刚体拟合把翻转的区域拉回参考形状，会重新拉长颈根边——实测 round/top 0.95 档
    /// 「兜底后 5.806 → 翻转兜底之后 6.370」，把 `PhysicsWorld.unfoldRate` 设成 0 时全档回到 5.81，
    /// 是逐位可分离的一项。那一步的调用顺序在 `PhysicsWorld` 里，不归这条轨改，所以在它自己末尾补一次。
    func clampNeckStretch() {
        switch SoftBalloon.neckStretchClamp {
        case .off:
            return
        case .neck:
            guard nozzle != nil else { return }
            // 两档一起夹：只夹紧的那一档会把超出部分挤到窗口外的邻边上，实测 round/top 的
            // 全球最大边会从 8.71 反而涨到 9.18。`lastEdgeStretchLimit` 是本子步刚用过的兜底线。
            if lastEdgeStretchLimit.isFinite {
                clampEdgeStretchPass(lastEdgeStretchLimit, tightLimit: law.lambdaMax, tightMask: neckClampMask())
            } else {
                clampEdgeStretchPass(law.lambdaMax, tightLimit: 0, tightMask: neckClampMask(), maskedOnly: true)
            }
        case .global:
            clampEdgeStretchPass(law.lambdaMax, tightLimit: 0, tightMask: nil)
        }
    }

    /// 两档上限在**同一组扫掠**里一起夹（而不是先夹松的再夹紧的）。
    /// 分两轮跑过：紧的那一轮把超出部分挤给窗口外的邻边，而松的那一轮已经跑完了，没人再管它——
    /// 实测 round/top 0.95 档颈根回到 5.806，紧挨着窗口外的边 90 却被顶到 **14.677**，
    /// 只是把喇叭口往外挪了一格。合在一起扫，链式传播才会把两档上限同时满足。
    private func clampEdgeStretchPass(_ limit: Double, tightLimit: Double, tightMask: [Bool]?,
                                      maskedOnly: Bool = false) {
        guard limit.isFinite, limit > 1 else { return }
        let tight = (tightMask != nil && tightLimit > 1) ? tightLimit : 0
        // 链式传播：夹住一条边会把邻边拉长，2轮扫掠在被强拉的轮廓上收敛不了
        // （实测5 N单点按压后notes仍有λ=8.85、treble 11.28，上限本该是6.75）。见决策113。
        for _ in 0..<SoftBalloon.clampSweeps {
            var moved = false
            for i in 0..<vertexCount {
                if maskedOnly, let m = tightMask, !m[i] { continue }
                let j = nextVertex[i]
                let l0 = restEdgeLengths[i]
                guard l0 > 1e-12 else { continue }
                let d = positions[j] - positions[i]
                let len = d.length
                var lim = limit
                if tight > 0, let m = tightMask, m[i] { lim = tight }
                let cap = l0 * lim
                guard len > cap, len > 1e-12 else { continue }
                let wi = 1.0 / masses[i], wj = 1.0 / masses[j]
                let w = wi + wj
                guard w > 1e-18 else { continue }
                let n = d * (1.0 / len)
                let excess = len - cap
                let di = n * (excess * wi / w)
                let dj = n * (-excess * wj / w)
                positions[i] += di
                previousPositions[i] += di
                positions[j] += dj
                previousPositions[j] += dj
                moved = true
            }
            if !moved { break }
        }
    }

    /// 是否已经进入不可恢复的状态（需求方2026-09-16的兜底判定）：
    /// 任一腔面积非正（多边形翻转）、出现非有限坐标或速度、或总面积掉到目标的2%以下。
    public var isUnrecoverable: Bool {
        for p in positions where !p.x.isFinite || !p.y.isFinite { return true }
        for v in velocities where !v.x.isFinite || !v.y.isFinite { return true }
        var area = 0.0, target = 0.0
        for r in regions where !r.isThroat {
            if r.area <= 0 { return true }
            area += r.area
            target += Swift.max(r.targetArea ?? r.standardArea, 0)
        }
        if target > 1e-12 && area / target < 0.02 { return true }
        // 质点跑到离质心过远的位置：靠约束已经拉不回来了（需求方2026-09-16）
        let c = centroid
        var radius = 0.0
        for p in restPositions { radius = Swift.max(radius, p.distance(to: .zero)) }
        if radius > 1e-9 {
            let limit = radius * 8.0
            for p in positions where p.distance(to: c) > limit { return true }
        }
        return false
    }

    /// 把形状复位成「参考形状按目标面积缩放」，保持当前质心，速度清零（需求方2026-09-16的兜底）。
    /// 已经翻转的多边形靠约束是拉不回来的，只能整体重置。
    public func resetShapeToGoal() {
        guard vertexCount > 0 else { return }
        var c = Vector2.zero
        var restCenter = Vector2.zero
        var finite = 0
        for p in positions where p.x.isFinite && p.y.isFinite { c += p; finite += 1 }
        c = finite > 0 ? c * (1.0 / Double(finite)) : Vector2.zero
        for p in restPositions { restCenter += p }
        restCenter *= 1.0 / Double(vertexCount)
        var aGoal = 0.0, aRest = 0.0
        for (ci, r) in regions.enumerated() {
            aGoal += Swift.max(r.targetArea ?? r.standardArea, r.deflatedArea)
            aRest += restAreas[ci]
        }
        let scale = aRest > 1e-12 ? Swift.max((aGoal / aRest).squareRoot(), 1e-3) : 1.0
        for i in 0..<vertexCount {
            let p = c + (restPositions[i] - restCenter) * scale
            positions[i] = p
            previousPositions[i] = p
            velocities[i] = .zero
        }
        updateRegionGeometry()
    }

    /// 沿方向n的「当前宽度 / 目标宽度」。目标宽度与当前凹凸无关（只随气量变），
    /// 因此这是一个不会被自身形变污染的形变口径（需求方2026-09-16）。
    public func widthRatio(along n: Vector2) -> Double {
        let goal = goalWidth(along: n)
        guard goal > 1e-9 else { return 1 }
        return projectedWidth(along: n) / goal
    }

    /// **退避判据的统一口径**（决策134）：沿某个方向被压掉的宽度比例，0为没被压、0.5为压掉一半。
    /// 与`RetreatStateMachine.observe`里算的`q`同一个式子；遮盖与拥挤两条路径也改用它，
    /// 以免三条触发各用一套口径、谁先到谁说了算（需求方2026-09-16「需要统一阈值设置方式和口径」）。
    public func squeezeFraction(along n: Vector2) -> Double {
        let goal = goalWidth(along: n)
        guard goal > 1e-9 else { return 0 }
        return Swift.max(1.0 - projectedWidth(along: n) / goal, 0)
    }

    /// 两个主轴上被压得最狠的那一个方向的挤压量。没有具体受压方向时（遮盖、拥挤）用它。
    public func worstSqueezeFraction() -> Double {
        Swift.max(squeezeFraction(along: Vector2(x: 1, y: 0)), squeezeFraction(along: Vector2(x: 0, y: 1)))
    }

    /// 形变濒危度，0为健康、1为已到异常寸前（需求方2026-09-16）。
    ///
    /// 取两项里更危险的一项：一是x、y两轴上「被压掉的宽度比例」相对`limit`的占比，
    /// 二是各腔面积之和相对目标的亏空（掉到目标的一半就算满格）。
    /// 外力与拖拽都按它做渐进阻力：直接硬限幅会让手感突变，渐进阻力只在濒危时才出现。
    /// 诊断开关：逐区濒危项（决策121）。
    public static var perRegionRiskEnabled = true

    /// 形变濒危度的**宽度项按松弛度淡出**（2026-09-18 夜）。关掉即回到淡出之前的行为，只为 A/B 保留。
    ///
    /// 球皮松弛（气量接近放空）时，2D 剪影上的跨度不再由膜决定，而是由球躺在什么上面决定：
    /// 放气球落在屏幕下沿就会自然摊平，实测 bunny／notes 放气态贴地时 y 轴宽度比只剩 0.79、0.79，
    /// 濒危度的宽度项直接顶满，`deformationBrake` 恒为 0、抓取合力恒为 0（需求方反馈第 6 条）。
    /// 而「摊平」对放气球根本不是危险：它没有气压可失，真正的危险（区域面积过零、多边形翻转）
    /// 由逐区项（`area/deflatedArea < 0.6`）看着，那一项与气量无关。
    /// 淡出用的是`updateBendingGoal`里已经在用的同一条 slack smoothstep（同样的理由、同样的式子）。
    public static var riskWidthSlackFade = true

    /// 球皮松弛度（0＝放空、1＝标准及以上），按非喉道区的标准面积加权。
    /// 与`updateBendingGoal`里逐区的 slack 同一条式子。
    func membraneSlack() -> Double {
        var sum = 0.0, weight = 0.0
        for region in regions where !region.isThroat {
            let span = Swift.max(region.standardArea * SoftBalloon.slackAreaFraction - region.deflatedArea, 1e-12)
            var s = Swift.min(Swift.max((region.targetArea ?? region.standardArea) - region.deflatedArea, 0.0) / span, 1.0)
            s = s * s * (3.0 - 2.0 * s)
            let w = Swift.max(region.standardArea, 0)
            sum += s * w
            weight += w
        }
        return weight > 1e-15 ? sum / weight : 1.0
    }

    public func deformationRisk(limit: Double) -> Double {
        guard limit > 0 else { return 0 }
        var worst = 0.0
        // 分母用关键形态插值出来的目标宽度（见`deflatedGoalWidthEnabled`）：
        // 放气态的目标形状是未充气关键形态，不是标准形态的等比缩小。
        // 宽度项再按松弛度淡出（见`riskWidthSlackFade`）：球皮松弛时剪影跨度不由膜决定。
        let widthWeight = SoftBalloon.riskWidthSlackFade ? membraneSlack() : 1.0
        if widthWeight > 0 {
            for n in [Vector2(x: 1, y: 0), Vector2(x: 0, y: 1)] {
                let goal = deformationGoalWidth(along: n)
                let ratio = goal > 1e-9 ? projectedWidth(along: n) / goal : 1
                worst = Swift.max(worst, (1.0 - ratio) / limit * widthWeight)
            }
        }
        var area = 0.0, target = 0.0
        for r in regions where !r.isThroat {
            area += Swift.max(r.area, 0)
            target += Swift.max(r.targetArea ?? r.standardArea, 0)
        }
        if target > 1e-12 { worst = Swift.max(worst, (1.0 - area / target) / 0.5) }
        // 逐区最薄弱的一处，**含喉道区**（决策121）：整球的投影宽度与总面积都看不出「某一只耳朵被压瘪」，
        // 而按压恰恰是局部的——实测command+左键挤压兔耳时t0与气嘴区面积直接变负（多边形翻转，λ算出nan），
        // 全局判据全程毫无反应。参照取**未充气面积**而不是目标面积：翻转发生在面积过零处，未充气面积是
        // 自然的标尺；用目标面积会把「打结的气嘴静止时就只有参照的21%」也算成濒危，刹车全程满格、耳朵压不动。
        // 气嘴区本来就被扎住闭合，单独排除。
        // 气嘴区被扎住、静止时本来就只剩未充气面积的两成，而且它翻转的成因是打结约束而非外力，
        // 纳入判据只会让刹车全程满格却拦不住（实测纳入后耳朵完全压不动，气嘴照样翻转），单独排除。
        let nozzleRegion = nozzle?.regionIndex ?? -1
        for (ri, r) in regions.enumerated() where SoftBalloon.perRegionRiskEnabled && ri != nozzleRegion && r.deflatedArea > 1e-12 {
            let ratio = r.area / r.deflatedArea
            if ratio < 0.6 { worst = Swift.max(worst, (0.6 - ratio) / 0.6) }
        }
        return Swift.min(Swift.max(worst, 0), 1)
    }

    /// 交错事后兜底（2026-09-18，候选丙）：见`foldRigidFallbackTick`。默认关，只为 A/B 与守门测试保留。
    public static var foldRigidFallbackEnabled = false
    /// 真自交连续存在多少个**子步**才触发兜底复位。240 Hz 下 24 个子步 = 0.1 秒，
    /// 足够让 CCD 与解缠先自己解开（实测能自解的形状都在两三个子步内解开）。
    public static var foldRigidFallbackSubsteps = 24
    /// 真自交判据的最小环距，与`PhysicsWorld.hasTrueSelfIntersection`同一口径。
    public static var foldSelfIntersectionMinRing = 3
    /// 诊断计数：兜底复位触发了几次。
    public static var diagnosticFoldResets = 0
    /// 真自交已经连续存在几个子步。
    private var foldCrossSubsteps = 0
    /// 兜底夹持的标记缓冲（复用，避免每子步分配）。
    private lazy var clampFlags: [Bool] = [Bool](repeating: false, count: vertexCount)

    /// 候选甲的兜底夹持要检查的自碰撞候选对（顶点, 边），由`ContactSolver.project`每子步递过来。
    /// 每个子步开头清空（`beginSubstep`）。参考试验那条独立的`substep`路径不走接触求解，
    /// 这里永远是空的，所以那条路径逐位不变。
    public var selfCCDWatch: [(Int32, Int32)] = []

    /// 候选乙的当前系数（0到1）：本子步自碰撞预测到「继续推就会穿过对侧边」时由
    /// `ContactSolver.project`写入，`deformationBrake`把它乘进抓取／球皮外力的合力里。
    /// 每个子步开头归1（`beginSubstep`），所以读到的永远是「上一子步的预测」，不会跨帧留陈值。
    public var selfPenetrationFade: Double = 1.0
    /// 抓取形变刹车的**限速状态**（见`PhysicsWorld.grabBrakeSlewPerSecond`）：上一子步实际用的刹车值。
    /// `grabBegin` 时复位为 1。
    public var grabBrakeState: Double = 1.0
    /// 与`selfPenetrationFade`配套的**分离方向**（单位向量，由接触面指向被推的顶点）。
    /// `applyGrabSpring` 的方向化衰减只缩合力在它反向上的分量，见`ContactSolver.grabFadeDirectional`。
    public var selfPenetrationFadeDirection: Vector2 = .zero

    /// 濒危度对应的渐进阻力系数，1为不打折、0为完全挡住（需求方2026-09-16）。
    /// 只在`onset`之后才开始介入：阻力要「静默渐进」，正常按压与拖动的手感不能被它削掉
    /// （早先从0就线性介入，按压标定点被削掉15%，5 N内陷由19.89 mm掉到17.83 mm）。
    public func deformationBrake(limit: Double, onset: Double = 0.7) -> Double {
        // 本方法是**纯形变口径**：只读濒危度，不再乘候选乙的`selfPenetrationFade`
        // （2026-09-18 集成时按 notes 轨 README §8 的 hunk 搬走了那一乘法）。
        // 自穿透预测的衰减现在显式写在`PhysicsWorld.applyGrabSpring`里，只作用于抓取合力；
        // `applySurfaceForce`也调本方法，搬走之后球皮外力**不再**吃这份衰减。
        let risk = deformationRisk(limit: limit)
        guard risk > onset, onset < 1 else { return 1.0 }
        return Swift.max(0.0, 1.0 - (risk - onset) / (1.0 - onset))
    }

    /// 形变判据的旋转不变化（决策180）。关掉即回到2026-09-17之前的行为，只为A/B保留。
    ///
    /// 为什么要这条：`goalWidth`投的是`restPositions`，也就是**参考朝向下**的静息形状，
    /// 而分子`projectedWidth`投的是当前位置。气球整体转过一个角度，分子换了、分母没换，
    /// **纯刚体旋转**（形变量按定义为零）就被读成「被压扁」。实测treble转90度濒危度由0.000跳到1.000，
    /// 而`PhysicsWorld.applyGrabSpring`把`deformationBrake`整体乘在抓取合力上，合力被乘成零，
    /// 观感就是需求方报的「横躺就拖不动、转回去又抓住」。同一个`goalWidth`也是退避挤压量的分母。
    public static var rotationInvariantWidthEnabled = true

    /// 当前形状相对静息形状的刚体最佳拟合转角，按质量加权的2D Kabsch：
    /// `θ = atan2(Σ m_i (r_i × p_i), Σ m_i (r_i · p_i))`，r、p分别是静息与当前位置相对**各自质心**的偏移。
    /// 返回(cosθ, sinθ)，退化时返回恒等。只做旋转，不含缩放与形变——缩放已由`goalWidth`里的s承担。
    func restFrameRotation() -> (cos: Double, sin: Double) {
        var mSum = 0.0, cNow = Vector2.zero, cRest = Vector2.zero
        for i in 0..<vertexCount {
            let m = masses[i]
            mSum += m
            cNow += positions[i] * m
            cRest += restPositions[i] * m
        }
        guard mSum > 1e-12 else { return (1, 0) }
        cNow *= 1.0 / mSum
        cRest *= 1.0 / mSum
        var dot = 0.0, crs = 0.0
        for i in 0..<vertexCount {
            let r = restPositions[i] - cRest
            let p = positions[i] - cNow
            dot += masses[i] * (r.x * p.x + r.y * p.y)
            crs += masses[i] * (r.x * p.y - r.y * p.x)
        }
        let len = (dot * dot + crs * crs).squareRoot()
        guard len > 1e-18, len.isFinite else { return (1, 0) }
        return (dot / len, crs / len)
    }

    /// 形变判据专用的目标宽度：目标形状取**关键形态插值**而不是静息形状的等比缩放（2026-09-18 夜）。
    ///
    /// **为什么必须分出这一条**（需求方反馈第 6 条「放气态 bunny 拖不动」的真因，实测支持）：
    /// `goalWidth` 把静息（＝标准关键形态）等比缩放 √(A_goal/A_rest) 当目标。放气态的真实目标形状
    /// 是**未充气关键形态**，它不是标准形态的等比缩小：气球放空会摊平。于是放气态即使完好无损，
    /// 两个主轴上的 `widthRatio` 一个远大于 1、一个远小于 1（bunny 躺在屏幕下沿实测 x 轴宽度项 -1.612、
    /// y 轴 +1.150），`deformationRisk` 读成「被压扁到极限」并返回 1，`deformationBrake` 于是恒为 0，
    /// 而 `PhysicsWorld.applyGrabSpring` 把它整体乘在抓取合力上 —— 合力恒为 0，球拖不动。
    /// 实测七个形状里 bunny、donut、notes 的放气态在贴地场景下刹车就是 0.000，跟随率 0.00。
    ///
    /// 改法：目标形状逐区按 `keyframeSet.position(v, s)` 取（s 由该区的目标面积在面积表里反查，
    /// 与 `updateBendingGoal` 的形状匹配目标同一套算法），再整体缩放到目标面积。
    /// 没有关键形态集（程序化几何、参考试验）时原样退回 `goalWidth`，那些路径逐位不变。
    ///
    /// **只给形变判据用**：退避的 `squeezeFraction` 与 `RetreatStateMachine` 仍走 `goalWidth`，
    /// 免得顺手改掉已验收的退避行为（属另一条轨）。两条口径的差别记在
    /// `data/investigations/deflated-contact-and-grab/README.md`。
    public static var deflatedGoalWidthEnabled = true

    /// 自碰撞接触间距的**目标形状参照**（逐顶点，已按面积对齐系数缩放；没有关键形态集时为 nil）。
    ///
    /// 由 `PhysicsWorld` 每帧在 `buildCandidates` 之前刷新一次（见 `refreshSelfContactGoal`），
    /// `ContactSolver.project` 只读：每个自碰撞候选在这份目标形状上量一次「顶点到同球那条边的距离」，
    /// 用它给屏障的平衡间距封顶。为什么要存下来而不是在求解里现算：
    /// `keyframeGoalPositions()` 要遍历全部区域并逐顶点插值，而一帧里每只球有成百上千个自碰撞候选，
    /// 每个候选现算一次等于把那份 O(顶点数) 的插值乘上候选数。
    public var selfContactGoal: [Vector2]? = nil

    /// 刷新 `selfContactGoal`。缩放口径与 `deformationGoalWidth` 完全相同：
    /// 关键形态插值出来的形状按 √(目标面积/插值形状面积) 缩放，把插值残差抹掉。
    /// 距离对平移与旋转不变，所以这里不做对齐，只做缩放（缩放会等比改变距离，必须做）。
    public func refreshSelfContactGoal() {
        guard let goal = keyframeGoalPositions() else {
            if selfContactGoal != nil { selfContactGoal = nil }
            return
        }
        var aGoal = 0.0, aShape = 0.0
        for region in regions {
            aGoal += Swift.max(region.targetArea ?? region.area, region.deflatedArea)
            aShape += Swift.abs(PolygonMath.signedArea(of: goal, indices: region.vertexIDs))
        }
        let s = aShape > 1e-15 ? (aGoal / aShape).squareRoot() : 1.0
        if s == 1.0 {
            selfContactGoal = goal
        } else {
            selfContactGoal = goal.map { $0 * s }
        }
    }

    /// 关键形态插值出来的目标形状（逐顶点），没有关键形态集时返回 nil。
    func keyframeGoalPositions() -> [Vector2]? {
        guard let kf = keyframeSet, kf.deflated.count == vertexCount,
              kf.standard.count == vertexCount, kf.max.count == vertexCount else { return nil }
        var goal = restPositions
        var used = false
        // 环形扇区共用整环的形态参数，与`updateBendingGoal`同口径（决策47）
        var tubeSum = 0.0, tubeRest = 0.0
        for (ci, region) in regions.enumerated() where region.volumeModel == .tube {
            guard ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 else { continue }
            let aGoal = Swift.max(region.targetArea ?? region.standardArea, region.deflatedArea)
            tubeSum += KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aGoal) * restAreas[ci]
            tubeRest += restAreas[ci]
        }
        for (ci, region) in regions.enumerated() {
            guard ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 else { continue }
            let aT = Swift.max(region.targetArea ?? region.standardArea, region.deflatedArea)
            let sk = region.volumeModel == .tube && tubeRest > 0
                ? tubeSum / tubeRest
                : KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aT)
            for v in region.vertexIDs where v >= 0 && v < vertexCount { goal[v] = kf.position(v, s: sk) }
            used = true
        }
        return used ? goal : nil
    }

    /// 目标形状（关键形态插值）沿方向n的投影宽度。
    func deformationGoalWidth(along n: Vector2) -> Double {
        guard SoftBalloon.deflatedGoalWidthEnabled, let goal = keyframeGoalPositions() else {
            return goalWidth(along: n)
        }
        // 面积对齐：关键形态本身已经接近目标面积，这一步只是把插值残差抹掉
        var aGoal = 0.0, aShape = 0.0
        for region in regions {
            aGoal += Swift.max(region.targetArea ?? region.area, region.deflatedArea)
            aShape += Swift.abs(PolygonMath.signedArea(of: goal, indices: region.vertexIDs))
        }
        let s = aShape > 1e-15 ? (aGoal / aShape).squareRoot() : 1.0
        var d = n
        if SoftBalloon.rotationInvariantWidthEnabled {
            let r = rotationTo(goal)
            d = Vector2(x: r.cos * n.x + r.sin * n.y, y: -r.sin * n.x + r.cos * n.y)
        }
        var lo = Double.infinity, hi = -Double.infinity
        for p in goal {
            let t = p.dot(d) * s
            lo = Swift.min(lo, t); hi = Swift.max(hi, t)
        }
        return (hi - lo).isFinite ? hi - lo : goalWidth(along: n)
    }

    /// 当前形状相对给定参考形状的刚体最佳拟合转角（与`restFrameRotation`同一套 2D Kabsch，参考形状可换）。
    func rotationTo(_ reference: [Vector2]) -> (cos: Double, sin: Double) {
        var mSum = 0.0, cNow = Vector2.zero, cRef = Vector2.zero
        for i in 0..<vertexCount {
            let m = masses[i]
            mSum += m
            cNow += positions[i] * m
            cRef += reference[i] * m
        }
        guard mSum > 1e-12 else { return (1, 0) }
        cNow *= 1.0 / mSum
        cRef *= 1.0 / mSum
        var dot = 0.0, crs = 0.0
        for i in 0..<vertexCount {
            let r = reference[i] - cRef
            let p = positions[i] - cNow
            dot += masses[i] * (r.x * p.x + r.y * p.y)
            crs += masses[i] * (r.x * p.y - r.y * p.x)
        }
        let len = (dot * dot + crs * crs).squareRoot()
        guard len > 1e-18, len.isFinite else { return (1, 0) }
        return (dot / len, crs / len)
    }

    /// 形状匹配目标（参考形状按√(ΣA_target/ΣA_rest)缩放）沿方向n的投影宽度，退避挤压量用。
    ///
    /// 探测方向n先被转回静息坐标系（R⁻¹·n）再投影`restPositions`，于是分子分母量的是**同一块材料方向**，
    /// 语义仍是「这个方向相对同一块材料方向被压掉了多少」，旋转不变性由构造保证（决策180）。
    /// 这条口径故意放在`goalWidth`自己身上，而不是放在某个调用者身上：交互侧（`widthRatio`、
    /// `squeezeFraction`、`deformationRisk`）与退避侧（`RetreatStateMachine.observe`直接调本函数）
    /// 因此必然共用同一条口径，不会再出现一边改了一边没改。
    public func goalWidth(along n: Vector2) -> Double {
        var aGoal = 0.0
        var aRest = 0.0
        for (ci, region) in regions.enumerated() {
            aGoal += max(region.targetArea ?? region.area, region.deflatedArea)
            aRest += restAreas[ci]
        }
        let s = aRest > 0 ? (aGoal / aRest).squareRoot() : 1.0
        var d = n
        if SoftBalloon.rotationInvariantWidthEnabled {
            let r = restFrameRotation()
            // R⁻¹·n：按-θ转，R把静息转到当前，所以要反着转回去
            d = Vector2(x: r.cos * n.x + r.sin * n.y, y: -r.sin * n.x + r.cos * n.y)
        }
        var lo = Double.infinity, hi = -Double.infinity
        for p in restPositions {
            let t = p.dot(d) * s
            lo = min(lo, t); hi = max(hi, t)
        }
        return hi - lo
    }

    /// 张力（含柔软程度缩放）。
    @inline(__always)
    func tension(_ lambda: Double, options: SolverOptions) -> Double {
        law.tension(lambda) * options.tensionScale
    }

    /// 绕质量中心的角动量（由子步内的隐含速度(x - x_prev)/dt算，用于逐阶段核对角动量收支）。
    /// 振动阻尼用的慢分量（决策118），只存形变速度，不含刚体运动。
    private var smoothedDeformation: [Vector2] = []

    /// 翻转区的兜底（决策123）：多边形面积变负就没有任何约束能把它拉回来——面积约束只认面积大小、
    /// 接触只在薄带里起作用、渐进阻力只能减小外力却救不了已经翻过去的区。实测边界挤压兔耳时
    /// bunny的耳根t1面积比到-29.9、气嘴区在所有形状上都翻转（λ算出nan，需求方看到的「负宽度」）。
    /// 这里按该区**自身静息形状的刚体最佳拟合**把它逐步掰回来：只解翻转，形状与面积随后由既有约束接管。
    /// 修正当作搬运（同步移动子步起点），不注入速度。
    func unfoldInvertedRegions(rate: Double, floor: Double) {
        guard rate > 0 else { return }
        var unfolded = false
        // 顺序与 `clampEdgeStretch` 里一致：先横向封顶，再让 λ 那道夹子收尾，
        // 否则封顶把邻边拉过兜底线之后没人再管（实测全球最大边会从 8.71 涨到 10.19）。
        defer { if unfolded { clampNeckWidth(); clampNeckStretch() } }
        for r in regions where r.deflatedArea > 1e-12 {
            let ids = r.vertexIDs
            if ids.count < 3 { continue }
            let area = PolygonMath.signedArea(of: positions, indices: ids)
            // 气嘴区被压在边界上时不走这条兜底（第三十批第3条）。
            //
            // 实测（`neck_contact_main --corner`，round 气嘴朝左顶在左墙上，15 s）：气嘴被压扁之后
            // 面积掉到 `deflatedArea × 0.03` 的门限以下，这条兜底每帧按刚体拟合把它拉回参考形状、
            // 等于把它从墙里顶出来，接触再把它压回去，**7 帧一个周期的极限环**：
            // 气嘴尖相对球心峰峰值 142.6 mm、颈轴角扫过 358.7°、整球转角峰峰值 59.9°、球心速度 RMS 16.3 mm/s。
            // 把 `PhysicsWorld.unfoldRate` 设成 0 整条消失（峰峰值 0.0000、动能 17.9→1.04 µJ），
            // 是逐位可分离的一项。决策123 这条兜底本来就是给「面积变负、约束救不回来」用的，
            // 压扁但没翻转的气嘴不在其列，所以这里对气嘴区把门限收到「真的翻转」。
            var threshold = r.deflatedArea * floor
            if SoftBalloon.unfoldSkipsFlatNozzle, let nz = nozzle, nz.regionIndex >= 0,
               nz.regionIndex < regions.count, regions[nz.regionIndex] === r {
                threshold = 0
            }
            if area > threshold { continue }
            var cNow = Vector2.zero, cRest = Vector2.zero
            for i in ids { cNow += positions[i]; cRest += restPositions[i] }
            let inv = 1.0 / Double(ids.count)
            cNow *= inv
            cRest *= inv
            var sxx = 0.0, sxy = 0.0
            for i in ids {
                let q = restPositions[i] - cRest
                let p = positions[i] - cNow
                sxx += p.x * q.x + p.y * q.y
                sxy += p.y * q.x - p.x * q.y
            }
            let len = (sxx * sxx + sxy * sxy).squareRoot()
            let cs = len > 1e-12 ? sxx / len : 1.0
            let sn = len > 1e-12 ? sxy / len : 0.0
            var skipContacted = SoftBalloon.unfoldSkipsContactedVertices && penetrationNow.count == vertexCount
            // `unfoldContactSkipMainAreaFloor`（默认 0＝关）：腔被压到这条线以下时整条跳过失效。
            if skipContacted, SoftBalloon.unfoldContactSkipMainAreaFloor > 0 {
                var aMain = 0.0, aStd = 0.0
                for m in regions where !m.isThroat {
                    aMain += PolygonMath.signedArea(of: positions, indices: m.vertexIDs)
                    aStd += m.standardArea
                }
                if aStd > 1e-12, aMain / aStd < SoftBalloon.unfoldContactSkipMainAreaFloor { skipContacted = false }
            }
            // 决策222：跳过只认**墙**的接触，被窗口压着的顶点照样兜底。
            let wallsOnly = SoftBalloon.unfoldContactSkipWallsOnly && windowPenetrationNow.count == vertexCount
            for i in ids {
                // 正被障碍物压着的顶点不参加翻转兜底（第三十批第3条）：这条兜底按刚体拟合把区域拉回参考形状，
                // 对贴在墙上的气嘴就是「把它从墙里顶出来」，接触下一步再把它压回去，形成极限环。
                // 只搬没被压着的顶点，兜底仍然能把真的翻转拉正，却不会与接触对着推。
                if skipContacted, penetrationNow[i] > 0, !(wallsOnly && windowPenetrationNow[i] > 0) { continue }
                let q = restPositions[i] - cRest
                let goal = cNow + Vector2(x: cs * q.x - sn * q.y, y: sn * q.x + cs * q.y)
                let d = (goal - positions[i]) * rate
                positions[i] += d
                previousPositions[i] += d
            }
            unfolded = true
        }
    }

    /// 速度场的刚体分量：质心、质心速度、角速度。
    func rigidVelocity() -> (com: Vector2, vc: Vector2, omega: Double) {
        var mSum = 0.0, com = Vector2.zero, p = Vector2.zero
        for i in 0..<vertexCount { mSum += masses[i]; com += positions[i] * masses[i]; p += velocities[i] * masses[i] }
        guard mSum > 1e-12 else { return (.zero, .zero, 0) }
        com *= 1.0 / mSum
        let vc = p * (1.0 / mSum)
        var l = 0.0, inertia = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let v = velocities[i] - vc
            l += masses[i] * (r.x * v.y - r.y * v.x)
            inertia += masses[i] * (r.x * r.x + r.y * r.y)
        }
        return (com, vc, inertia > 1e-12 ? l / inertia : 0)
    }

    /// 轮廓环（由`nextVertex`走出来），首次用到时算一次。
    private var cachedLoops: [[Int]]?
    private var contourLoops: [[Int]] {
        if let c = cachedLoops { return c }
        var seen = [Bool](repeating: false, count: vertexCount)
        var loops: [[Int]] = []
        for start in 0..<vertexCount where !seen[start] {
            var loop: [Int] = []
            var i = start
            while !seen[i] {
                seen[i] = true
                loop.append(i)
                i = nextVertex[i]
                if loop.count > vertexCount { break }
            }
            if loop.count >= 3 { loops.append(loop) }
        }
        cachedLoops = loops
        return loops
    }

    /// 抑制轮廓的「传送带」模态（决策142）。
    ///
    /// 沿闭合环**均匀切向滑动**同时保持所有边长与各腔面积不变——它整个落在边长约束与面积约束的
    /// **零空间**里，唯一能把材料点拴住的是形状匹配，而柔软程度越高它越弱。于是柔软度75时堆叠抖动
    /// 明显加重（0.20到0.40 m/s，需求方2026-09-16），窗口挤压时也会出现「形状不变、网格在流动」的
    /// 局部热点（速度单调涨到3.76 m/s、方向从不翻转、λ全程健康，见决策129）。
    /// 这里按环算质量加权的平均切向速度，再从每个顶点沿其切向扣掉一部分：
    /// 只拿掉整体环流，正常的局部形变（切向速度沿环有正有负、均值接近0）几乎不受影响。
    func dampContourCirculation(_ gamma: Double) {
        let g = Swift.min(Swift.max(gamma, 0.0), 1.0)
        guard g > 0 else { return }
        // 逐顶点的切向滑移（决策142修正）：按环取平均看不见**局部**的快速切向流动
        // （窗口挤压的热点实测环上均值接近0，均值判据完全无感）。这里改量「该顶点相对其两侧邻居
        // 的切向滑移速率」——材料点本该跟着邻居走，滑移就是它在沿轮廓往前蹿。
        // 修正按动量守恒摊回两侧邻居，不凭空改变整体运动。
        for loop in contourLoops {
            let n = loop.count
            var delta = [Vector2](repeating: .zero, count: n)
            for k in 0..<n {
                let i = loop[k], p = loop[(k + n - 1) % n], q = loop[(k + 1) % n]
                let t = (positions[q] - positions[p]).normalized(or: .zero)
                if t.lengthSquared < 0.5 { continue }
                let vn = (velocities[p] + velocities[q]) * 0.5
                let slip = (velocities[i] - vn).dot(t)
                if abs(slip) < 1e-9 { continue }
                let corr = t * (slip * g)
                // 顶点扣掉，邻居各补一半（同一质量口径下动量守恒）
                let mi = masses[i], mp = masses[p], mq = masses[q]
                delta[k] -= corr
                let share = mi * 0.5
                delta[(k + n - 1) % n] += corr * (share / Swift.max(mp, 1e-12))
                delta[(k + 1) % n] += corr * (share / Swift.max(mq, 1e-12))
            }
            for k in 0..<n { velocities[loop[k]] += delta[k] }
        }
    }

    /// 按`factor`衰减速度场的**刚体**分量（平移与转动），形变速度原样保留。
    /// 用在「被两侧接触夹住」的气球上：夹住时两侧接触轮流推整只球，表现为刚体来回跳，
    /// 而决策118的振动阻尼按设计把刚体分量排除在外，压不住它（需求方2026-09-16「只有整体抖动」）。
    /// 只在夹住时生效，自由飞行的抛掷不受影响——否则会把空气阻力的减速也一起抵消（见决策120的教训）。
    func dampRigidVelocity(factor: Double) {
        let f = Swift.min(Swift.max(factor, 0.0), 1.0)
        if f >= 1.0 { return }
        let (com, vc, omega) = rigidVelocity()
        let dvc = vc * (f - 1.0)
        let dOmega = omega * (f - 1.0)
        for i in 0..<vertexCount {
            let r = positions[i] - com
            velocities[i] += dvc + Vector2(x: -dOmega * r.y, y: dOmega * r.x)
        }
    }

    /// 只阻尼形变的高频分量：先扣掉刚体平移与转动，剩下的低通出慢分量、把高频残差按γ扣掉，再把刚体分量原样加回。
    /// **刚体分量必须排除**：直接对总速度做同样的事，滤波的滞后会把空气阻力刚减掉的速度又加回去，
    /// 抛掷后8 s还剩323 mm/s（本机实测，正常应衰减到0.7 mm/s）。
    private func dampVibration(dt: Double, gamma: Double, tau: Double) {
        let (com, vc, omega) = rigidVelocity()
        if smoothedDeformation.count != vertexCount {
            smoothedDeformation = [Vector2](repeating: .zero, count: vertexCount)
            for i in 0..<vertexCount {
                let r = positions[i] - com
                smoothedDeformation[i] = velocities[i] - vc - Vector2(x: -omega * r.y, y: omega * r.x)
            }
            return
        }
        let k = 1.0 - Foundation.exp(-dt / tau)
        let g = Swift.min(Swift.max(gamma, 0.0), 1.0)
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let rigid = vc + Vector2(x: -omega * r.y, y: omega * r.x)
            var def = velocities[i] - rigid
            smoothedDeformation[i] += (def - smoothedDeformation[i]) * k
            def -= (def - smoothedDeformation[i]) * g
            velocities[i] = rigid + def
        }
    }

    public func angularMomentum(dt: Double) -> Double {
        var mSum = 0.0, com = Vector2.zero
        for i in 0..<vertexCount { mSum += masses[i]; com += positions[i] * masses[i] }
        guard mSum > 1e-12, dt > 0 else { return 0 }
        com *= 1.0 / mSum
        var p = Vector2.zero
        for i in 0..<vertexCount { p += (positions[i] - previousPositions[i]) * (masses[i] / dt) }
        let vc = p * (1.0 / mSum)
        var L = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let v = (positions[i] - previousPositions[i]) * (1.0 / dt) - vc
            L += masses[i] * (r.x * v.y - r.y * v.x)
        }
        return L
    }

    // MARK: - 状态设置

    public func setPositions(_ newPositions: [Vector2], resetVelocity: Bool) {
        positions = newPositions
        if resetVelocity { velocities = Array(repeating: .zero, count: vertexCount) }
        updateRegionGeometry()
    }

    /// 直接设置顶点位置与速度（世界与测试用；平移、抓取等）。
    public func setVertex(_ i: Int, position: Vector2? = nil, velocity: Vector2? = nil) {
        if let p = position { positions[i] = p }
        if let v = velocity { velocities[i] = v }
    }

    /// 给全部顶点设同一速度（出生、测试用）。
    public func setUniformVelocity(_ v: Vector2) {
        velocities = Array(repeating: v, count: vertexCount)
    }

    /// 整体绕质心均匀缩放，使总面积等于各区域自由面积之和（生成与气量一致的初始状态）。
    public func rescaleToGas(env: GasEnvironment, options: SolverOptions) {
        updateRegionGeometry()
        let aNow = regions.reduce(0.0) { $0 + $1.area }
        let aTarget = regions.reduce(0.0) { $0 + max($1.freeArea(env: env), $1.deflatedArea) }
        let s = (aTarget / aNow).squareRoot()
        let c = centroid
        for i in 0..<vertexCount { positions[i] = c + (positions[i] - c) * s }
        velocities = Array(repeating: .zero, count: vertexCount)
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// 整体平移。
    public func translate(by delta: Vector2) {
        for i in 0..<vertexCount { positions[i] += delta }
        updateRegionGeometry()
    }

    /// 整体绕质心旋转（速度一并转）。产品里没有对应命令；探针用它做「把气球翻过来」这种情形。
    public func rotate(by radians: Double) {
        if radians == 0 { return }
        let c = centroid
        let ca = cos(radians), sa = sin(radians)
        for i in 0..<vertexCount {
            let r = positions[i] - c
            positions[i] = c + Vector2(x: r.x * ca - r.y * sa, y: r.x * sa + r.y * ca)
            let v = velocities[i]
            velocities[i] = Vector2(x: v.x * ca - v.y * sa, y: v.x * sa + v.y * ca)
        }
        updateRegionGeometry()
    }

    // MARK: - 子步

    /// 一个XPBD子步（单气球便捷封装）。`walls`为半平面接触；窗口等其他接触由调用方在`contactProjection`回调中投影。
    public func substep(dt: Double, env: GasEnvironment, options: SolverOptions, walls: [HalfPlaneWall] = [],
                        contactProjection: ((SoftBalloon, Double) -> Void)? = nil) {
        beginSubstep(dt: dt, env: env, options: options)
        for wall in walls { projectWall(wall, dt: dt) }
        contactProjection?(self, dt)
        projectInternalConstraints(dt: dt, env: env, options: options)
        // 附着约束位：打结（有气嘴且打结时；参考试验几何无气嘴，不受影响）
        projectKnot(dt: dt)
        endSubstep(dt: dt, options: options)
    }

    /// 子步第一段：质量更新、外力（重力、浮力、静压、累加外力）、隐式阻力、位置积分。
    public func beginSubstep(dt: Double, env: GasEnvironment, options: SolverOptions) {
        updateMasses(env: env, options: options)
        // 候选乙的系数每子步归1：`applyGrabSpring`在本方法**之前**执行，所以外力读到的
        // 永远是上一子步自碰撞求解写下的那份预测，归零点放这里既不跨帧留陈值也不会自己吃掉自己。
        selfPenetrationFade = 1.0
        selfPenetrationFadeDirection = .zero
        selfCCDWatch.removeAll(keepingCapacity: true)
        previousPositions = positions
        if options.gravityEnabled { accumulateHydrostaticForces(env: env) }
        for i in 0..<vertexCount {
            let m = masses[i]
            var f = externalForces[i]
            let ri = regionOfVertex[i]
            if options.gravityEnabled {
                var mGrav = latexMassPerVertex[i]
                if ri >= 0 {
                    let region = regions[ri]
                    mGrav += region.gasMass / Double(region.vertexIDs.count)
                }
                f += env.gravity * mGrav
            }
            if options.buoyancyEnabled && ri >= 0 {
                let region = regions[ri]
                f -= env.gravity * (env.density * region.volume() / Double(region.vertexIDs.count))
            }
            velocities[i] += f * (dt / m)
            externalForces[i] = .zero
        }
        if options.dragEnabled { applyDragImplicit(dt: dt, env: env, options: options) }
        for i in 0..<vertexCount { positions[i] += velocities[i] * dt }
        updateRegionGeometry()
        // 膜跨度与弯曲（决策79、80）：放在接触之前，让接触与腔面积仍是最后的硬约束。
        // 放在接触之后时，膜会把接触的修正顶回去：0.20 m宽的窗口缝里气球停在0.259 m宽，窗口直接插进球皮3 cm
        // （设计允许的残余穿透只有约8 mm，靠渲染阶段外投影掩盖）。
        switch options.membraneSolver {
        case .iterative: projectMembraneBending(dt: dt, options: options)
        case .implicit, .implicitArea: projectMembraneImplicit(dt: dt, options: options)
        }
        SoftBalloon.diagnosticStageHook?("1预测+膜", self)
    }

    /// 子步第二段（接触之后）：腔面积 → 逐边均匀化与上限 → 分簇形状匹配 → 逐边拉伸兜底。
    /// 膜跨度与弯曲（决策79）在`beginSubstep`末尾、接触之前投影，保持既有的优先级：面积 > 接触 > 膜。
    public func projectInternalConstraints(dt: Double, env: GasEnvironment, options: SolverOptions) {
        SoftBalloon.diagnosticStageHook?("2接触后", self)
        projectGasArea(dt: dt, env: env, options: options)
        SoftBalloon.diagnosticStageHook?("3面积后", self)
        projectEdges(dt: dt, options: options)
        SoftBalloon.diagnosticStageHook?("4边后", self)
        if options.shapeMatchingBeta > 0 { projectShapeMatching(beta: options.shapeMatchingBeta, env: env, options: options) }
        SoftBalloon.diagnosticStageHook?("5形状后", self)
        // 逐边拉伸兜底放在最后：约束系统在重载荷下解不完，个别边会被拉到不真实的长度（需求方2026-09-16）
        clampEdgeStretch(options.maxEdgeStretch)
        if SoftBalloon.foldRigidFallbackEnabled { foldRigidFallbackTick(env: env, options: options) }
        SoftBalloon.diagnosticStageHook?("6兜底后", self)
    }

    /// 本子步新形成的自交，按位移比例往回夹（候选甲的兜底，2026-09-18）。
    ///
    /// **为什么必须放在子步的最末端**：自碰撞求解跑在子步的接触位，而腔面积、逐边、形状匹配、
    /// 附着、逐边拉伸兜底全都跑在它之后。实测（隔离快照的逐阶段读数，
    /// data/investigations/notes-drag-intersection）「2接触后」已经是 0 对、间距 1.14 mm 的子步，
    /// 被紧随其后的 `projectGasArea` 重新压出 2 对——接触求解再怎么加强也管不到它后面的事。
    /// 这里是子步里最后一个还能动位置、而速度尚未回算的位置（`endSubstep`开头）。
    ///
    /// **判据**：候选对里「现在相交、子步起点不相交」的那些，就是本子步新做出来的穿入。
    /// 已经在子步起点就相交的是旧账（真的缠住了），归解缠与候选丙管，这里不碰——
    /// 不然会把解缠刚推开一点的进展也一起夹回去。
    ///
    /// **做法**：把这两条边的四个顶点的**本子步位移**乘以 `1 - selfCCDClampStep`，重复到没有新交叉。
    /// 子步起点的构型不交叉，所以最坏情况夹回起点，必然收敛。不动 `previousPositions`，
    /// 被夹掉的位移因此不会留在速度里——顶点是真的被挡住，而不是被瞬移。
    ///
    /// **动量**：单边夹会往球里灌线动量与角动量（决策190 为解缠的单边推付过一次代价），
    /// 所以每趟夹完做一次刚体补偿——刚体场不改变任何两点的相对位置，只抵掉整体平动与自转。
    func clampFreshSelfCrossings() {
        guard !selfCCDWatch.isEmpty else { return }
        for _ in 0..<ContactSolver.selfCCDPasses {
            var any = false
            for k in 0..<vertexCount { clampFlags[k] = false }
            for (vi, ei) in selfCCDWatch {
                let v = Int(vi), e = Int(ei)
                let e1 = nextVertex[e]
                for w in [nextVertex[v], prevVertex[v]] {
                    if v == e || v == e1 || w == e || w == e1 { continue }
                    if !PolygonMath.segmentsIntersect(positions[v], positions[w],
                                                      positions[e], positions[e1]) { continue }
                    if PolygonMath.segmentsIntersect(previousPositions[v], previousPositions[w],
                                                     previousPositions[e], previousPositions[e1]) { continue }
                    clampFlags[v] = true; clampFlags[w] = true
                    clampFlags[e] = true; clampFlags[e1] = true
                    any = true
                }
            }
            if !any { return }
            var netP = Vector2.zero
            var netL = 0.0
            for v in 0..<vertexCount where clampFlags[v] {
                let d = (positions[v] - previousPositions[v]) * -ContactSolver.selfCCDClampStep
                if d.lengthSquared < 1e-24 { continue }
                positions[v] += d
                let m = masses[v]
                netP += d * m
                netL += m * (positions[v].x * d.y - positions[v].y * d.x)
            }
            if ContactSolver.untangleRigidCompensation {
                var mass = 0.0
                var com = Vector2.zero
                for v in 0..<vertexCount { let m = masses[v]; mass += m; com += positions[v] * m }
                if mass > 0 {
                    com = com * (1.0 / mass)
                    var inertia = 0.0
                    for v in 0..<vertexCount { inertia += masses[v] * (positions[v] - com).lengthSquared }
                    let netLc = netL - (com.x * netP.y - com.y * netP.x)
                    let dv = netP * (-1.0 / mass)
                    let omega = inertia > 1e-18 ? netLc / inertia : 0.0
                    for v in 0..<vertexCount {
                        let rv = positions[v] - com
                        positions[v] += dv + Vector2(x: omega * rv.y, y: -omega * rv.x)
                    }
                }
            }
            if ContactSolver.diagnosticCounters { ContactSolver.diagnosticCCDClamps += 1 }
        }
        updateRegionGeometry()
    }

    /// 轮廓上有没有**真自交**（两条边真正相交，不是靠近）。
    /// 口径与`PhysicsWorld.hasTrueSelfIntersection`、`scripts/dev/*_main.swift`的`bodyCrossings`一致：
    /// 环距大于`foldSelfIntersectionMinRing`，并排除气嘴区（气嘴被揉在一起是常态）。
    /// 判到第一对就返回。
    public func hasTrueSelfIntersection() -> Bool {
        let n = vertexCount
        guard n > 5 else { return false }
        let minRing = SoftBalloon.foldSelfIntersectionMinRing
        for i in 0..<n {
            let ri = regionOfVertex[i]
            if ri >= 0 && regions[ri].name == "nozzle" { continue }
            let a1 = positions[i], a2 = positions[nextVertex[i]]
            var j = i + minRing
            while j < n {
                let d = abs(i - j)
                if Swift.min(d, n - d) > minRing {
                    let rj = regionOfVertex[j]
                    if !(rj >= 0 && regions[rj].name == "nozzle"),
                       PolygonMath.segmentsIntersect(a1, a2, positions[j], positions[nextVertex[j]]) {
                        return true
                    }
                }
                j += 1
            }
        }
        return false
    }

    /// 交错的第二道防线（候选丙，2026-09-18）：真自交连续存在超过`foldRigidFallbackSubsteps`个子步，
    /// 就走决策123 的刚体拟合兜底一次性复位——与决策196 给「出生压穿」用的是同一口径
    /// （`resetShapeToGoal` + `rescaleToGas` + 速度清零）。
    ///
    /// 为什么必须是非局部的：状态文件第十节真因(c) 已经判过，「线穿过环」的拓扑原理上不是
    /// 局部法向修正能拆的——决策196 实测只换层不复位时，已形成的 2 对交错在无外力的后方层里
    /// 跑满 2 秒一位不动。所以一旦真的形成，唯一的出路就是整体复位。
    ///
    /// 这是**兜底**不是主修法：正路是 1.5 步的连续碰撞检测先把它拦在外面，
    /// 这里只负责「万一还是漏过去了，不要永久卡死」。默认关，由产品路径显式打开。
    func foldRigidFallbackTick(env: GasEnvironment, options: SolverOptions) {
        if hasTrueSelfIntersection() {
            foldCrossSubsteps += 1
        } else {
            foldCrossSubsteps = 0
            return
        }
        guard foldCrossSubsteps >= SoftBalloon.foldRigidFallbackSubsteps else { return }
        foldCrossSubsteps = 0
        resetShapeToGoal()
        rescaleToGas(env: env, options: options)
        setUniformVelocity(.zero)
        // `resetShapeToGoal`把`previousPositions`也对齐到新位置，所以这次复位不会变成速度；
        // `rescaleToGas`之后再对齐一次，缩放那一下同样不进速度回算。
        for i in 0..<vertexCount { previousPositions[i] = positions[i] }
        SoftBalloon.diagnosticFoldResets += 1
    }

    /// 子步末段：速度回算、几何与virial读数、可选每秒阻尼（Q29；参考试验不用）。
    /// 关掉即退回决策172 之前的行为（搬运整份驻留穿透），只给诊断做A/B用。
    public static var transportOnlyNewPenetration = true
    /// 上一子步各顶点的穿透深度，与本子步的对比给出「新增穿透」（决策172）。
    var lastPenetration: [Double] = []
    var penetrationNow: [Double] = []
    /// 本子步里**由窗口**造成的穿透深度（`penetrationNow` 的子集：墙的那份不进这里）。
    /// 只有 `SoftBalloon.unfoldContactSkipWallsOnly` 用得到，见 `unfoldInvertedRegions`。
    var windowPenetrationNow: [Double] = []

    public func endSubstep(dt: Double, options: SolverOptions) {
        SoftBalloon.diagnosticStageHook?("7附着+再兜底后", self)
        if ContactSolver.selfCCDEnabled { clampFreshSelfCrossings() }
        SoftBalloon.diagnosticStageHook?("7.5夹持后", self)
        // 滚动穿透记录：没接触到的顶点自然归零，接触解除后不会留下陈值
        if lastPenetration.count == vertexCount {
            for i in 0..<vertexCount { lastPenetration[i] = penetrationNow[i]; penetrationNow[i] = 0 }
        }
        if windowPenetrationNow.count == vertexCount {
            for i in 0..<vertexCount { windowPenetrationNow[i] = 0 }
        }
        let invDt = 1.0 / dt
        for i in 0..<vertexCount { velocities[i] = (positions[i] - previousPositions[i]) * invDt }
        if options.velocityRetentionPerSecond < 1.0 {
            let k = pow(options.velocityRetentionPerSecond, dt)
            for i in 0..<vertexCount { velocities[i] *= k }
        }
        // 振动阻尼（决策118）：约束之间解不完的残差会激起一个不衰减的交换模态——
        // bunny两只耳朵的喉道在守恒的腔面积里互相抢，反相振荡7帧一个周期、静置3 s也不停
        // （实测充1次后仍有0.52 m/s）。整体阻尼压不掉它（那会连正常运动一起压），
        // 这里只压「比τ快的那一部分」：低通出慢分量，把高频残差按γ扣掉，刚体运动与慢形变原样保留。
        if options.vibrationDamping > 0, options.vibrationDampingTau > 0, dt > 0 {
            dampVibration(dt: dt, gamma: options.vibrationDamping, tau: options.vibrationDampingTau)
        }
        // 顶点速度上限只夹**形变**速度（决策120）：原来夹的是总速度，而上限按气量缩放、低气量时只有1.5 m/s，
        // 于是4 m/s的抛掷在松手那一刻就被夹掉；又因为是逐顶点夹总速度，快慢不同的顶点被夹的比例不同，
        // 速度场被扭曲，观感是「突然减速并向随机方向改向」（需求方2026-09-16）。
        // 刚体平移与转动另按一个固定的绝对上限兜底，防整体飞出去。
        if options.contourCirculationDamping > 0 { dampContourCirculation(options.contourCirculationDamping) }
        if options.maxVertexSpeed.isFinite {
            clampSpeeds(deformationMax: options.maxVertexSpeed, rigidMax: options.maxRigidSpeed)
        }
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// 只夹**形变**速度，刚体平移与转动另按`rigidMax`兜底（决策120的口径）。
    /// 逐顶点夹总速度会按各自的速度大小缩放不同比例，速度场被扭曲，观感是「突然减速并向随机方向改向」。
    /// `endSubstep`与退避限速（决策147）都走这里。
    /// 相对标准面积的亏空比例（0到1）。只算腔，不算喉道（喉道本来就随附肢伸缩）。
    /// 退避的「被压扁」判据用它（决策164）。
    public func standardAreaDeficit() -> Double {
        var area = 0.0, std = 0.0
        for r in regions where !r.isThroat { area += r.area; std += r.standardArea }
        guard std > 1e-12 else { return 0 }
        return Swift.max(0, 1 - area / std)
    }

    func clampSpeeds(deformationMax: Double, rigidMax: Double) {
        let vMax = Swift.max(deformationMax, 1e-3)
        let (com, vc, omega) = rigidVelocity()
        let rigidSpeed = vc.length
        var vcClamped = vc
        let cap = Swift.max(rigidMax, vMax)
        if rigidSpeed > cap { vcClamped = vc * (cap / rigidSpeed) }
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let rigid = vc + Vector2(x: -omega * r.y, y: omega * r.x)
            var def = velocities[i] - rigid
            let speed = def.length
            if speed > vMax { def *= vMax / speed }
            velocities[i] = vcClamped + Vector2(x: -omega * r.y, y: omega * r.x) + def
        }
    }

    /// 逐边迎风二次阻力，隐式更新v_n ← v_n/(1 + c|v_n|dt)。
    func applyDragImplicit(dt: Double, env: GasEnvironment, options: SolverOptions) {
        let cd = options.dragCoefficient
        // 阻力只作用于「向外运动」的顶点（下面的vn <= 0跳过），这是个单边力场：
        // 外形不规则时，同一转动在一部分边上是向外、另一部分是向内，只damp向外的那半就成了棘轮，
        // 会把气球越转越快（bunny松手8 s后从1 deg/s升到4.7 deg/s，关掉阻力则恒定不变；本机实测）。
        // 静止空气里的阻力不可能增大角动量，这里记下投放前的读数，事后把多出来的部分扣回去（决策112）。
        let lBefore = options.dragAngularClamp ? velocityAngularMomentum() : 0
        for i in 0..<vertexCount {
            let j = nextVertex[i]
            let e = positions[j] - positions[i]
            let len = e.length
            if len < 1e-9 { continue }
            let normal = Vector2(x: e.y / len, y: -e.x / len)  // 逆时针外环（孔环顺时针）的外法向
            let owner = edgeOwner[i]
            let depth = owner >= 0 ? regions[owner].depth() : 0.05
            for vid in [i, j] {
                let vn = velocities[vid].dot(normal)
                if vn <= 0 { continue }
                let c = 0.5 * env.density * cd * (0.5 * len) * depth / masses[vid]
                let vnNew = vn / (1.0 + c * vn * dt)
                velocities[vid] += normal * (vnNew - vn)
            }
        }
        if options.dragAngularClamp { clampAngularMomentum(notBeyond: lBefore) }
    }

    /// 速度场相对质心的角动量（与`angularMomentum(dt:)`同口径，但直接读速度）。
    func velocityAngularMomentum() -> Double {
        var mSum = 0.0, com = Vector2.zero, p = Vector2.zero
        for i in 0..<vertexCount { mSum += masses[i]; com += positions[i] * masses[i]; p += velocities[i] * masses[i] }
        guard mSum > 1e-12 else { return 0 }
        com *= 1.0 / mSum
        let vc = p * (1.0 / mSum)
        var l = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let v = velocities[i] - vc
            l += masses[i] * (r.x * v.y - r.y * v.x)
        }
        return l
    }

    /// 把角动量拉回不超过`limit`（同号且更大时拉回limit，反号时拉到0），靠叠加一个刚体转动实现。
    func clampAngularMomentum(notBeyond limit: Double) {
        let now = velocityAngularMomentum()
        let target: Double
        if now * limit < 0 { target = 0 }
        else if abs(now) > abs(limit) { target = limit }
        else { return }
        var mSum = 0.0, com = Vector2.zero
        for i in 0..<vertexCount { mSum += masses[i]; com += positions[i] * masses[i] }
        guard mSum > 1e-12 else { return }
        com *= 1.0 / mSum
        var inertia = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            inertia += masses[i] * (r.x * r.x + r.y * r.y)
        }
        guard inertia > 1e-12 else { return }
        let dOmega = (target - now) / inertia
        for i in 0..<vertexCount {
            let r = positions[i] - com
            velocities[i] += Vector2(x: -dOmega * r.y, y: dOmega * r.x)
        }
    }

    // MARK: - 外力

    /// 某腔的液面：解液面高度h使多边形h以下的面积等于V_liq/D̄（算法设计5.2）。
    /// `down`是重力方向单位向量；高度坐标沿-down。无液体、顶点不足、面积非正时为nil。
    ///
    /// 由`accumulateHydrostaticForces`原地抽出（求解步骤与迭代次数逐字未动，静压结果逐位不变），
    /// 另供气嘴排水（`GasNetwork`判唇口是否在液面以下并取液柱静压）与快照的水位字段共用。
    func liquidSurface(region: Region, down: Vector2)
        -> (level: Double, meanDepth: Double, hMin: Double, hMax: Double)? {
        let ids = region.vertexIDs
        if ids.count < 3 || region.liquidVolume <= 0 { return nil }
        let meanDepth = region.meanDepth()
        let wetAreaTarget = region.liquidVolume / max(meanDepth, 1e-9)
        let pts = ids.map { positions[$0] }
        let heights = pts.map { -$0.dot(down) }
        guard let hMin = heights.min(), let hMax = heights.max() else { return nil }
        let fullArea = PolygonMath.signedArea(pts)
        if wetAreaTarget >= fullArea { return (hMax, meanDepth, hMin, hMax) }
        var lo = hMin, hi = hMax
        for _ in 0..<28 {
            let mid = 0.5 * (lo + hi)
            let a = PolygonMath.areaBelow(pts, heights: heights, level: mid)
            if a < wetAreaTarget { lo = mid } else { hi = mid }
        }
        return (0.5 * (lo + hi), meanDepth, hMin, hMax)
    }

    /// 同上，直接给重力向量（零重力时无液面，返回nil）。
    func liquidSurface(region: Region, gravity: Vector2)
        -> (level: Double, meanDepth: Double, hMin: Double, hMax: Double)? {
        let g = gravity.length
        if g <= 0 { return nil }
        return liquidSurface(region: region, down: gravity * (1.0 / g))
    }

    /// 液体静压（算法设计5.2）：解液面高度使多边形液面以下面积 = V_liq/D̄，液面以下每条多边形边受ρ_liq·g·(h - y)·L·D̄的外法向力。
    /// 闭合弦也承压，使净力恰等于液体重量（高斯定理）；液体质量计入惯性但不另受重力。
    func accumulateHydrostaticForces(env: GasEnvironment) {
        let gMag = env.gravity.length
        if gMag <= 0 { return }
        let down = env.gravity * (1.0 / gMag)
        for region in regions where region.liquidVolume > 0 && !region.isThroat {
            let ids = region.vertexIDs
            let count = ids.count
            if count < 3 { continue }
            guard let s = liquidSurface(region: region, down: down) else { continue }
            let meanDepth = s.meanDepth
            let level = s.level
            let rho = PhysicsConstants.waterDensity
            for k in 0..<count {
                let i = ids[k]
                let j = ids[(k + 1) % count]
                let a = positions[i], b = positions[j]
                let e = b - a
                let len = e.length
                if len < 1e-12 { continue }
                let outward = Vector2(x: e.y / len, y: -e.x / len)
                // 边上静压沿边线性变化。两端都淹没：平均压差ρg(da+db)/2作用于全长，力对半分配；
                // 一端淹没：只对淹没段积分，平均压差ρg·d_wet/2，作用长度为淹没段，力按2:1偏向淹没端。
                let ha = -a.dot(down), hb = -b.dot(down)
                let da = max(level - ha, 0.0), db = max(level - hb, 0.0)
                if da <= 0 && db <= 0 { continue }
                let rhoG = rho * gMag
                var force: Vector2
                var wa: Double
                if da > 0 && db > 0 {
                    force = outward * (rhoG * 0.5 * (da + db) * len * meanDepth)
                    wa = 0.5
                } else if da > 0 {
                    let frac = da / (da + (hb - level))
                    force = outward * (rhoG * 0.5 * da * len * frac * meanDepth)
                    wa = 2.0 / 3.0
                } else {
                    let frac = db / (db + (ha - level))
                    force = outward * (rhoG * 0.5 * db * len * frac * meanDepth)
                    wa = 1.0 / 3.0
                }
                externalForces[i] += force * wa
                externalForces[j] += force * (1.0 - wa)
            }
        }
    }

    /// 液面晃荡的近似推进（水位可视化，IF提案）。**只作渲染修饰，不进静压力**：
    /// `accumulateHydrostaticForces`仍按水平液面算，因此开关这一段不改变任何力学量。
    ///
    /// 模型（每腔4个标量状态）：自由液面在准静态下垂直于有效重力g_eff = g - a_腔，
    /// 对应的平衡倾角θ_eq = atan2(g_eff沿水平的分量, g_eff沿竖直的分量)；
    /// 真实液面不是瞬时跟上而是以自由液面一阶反对称模的固有频率绕θ_eq振荡，故取阻尼振子
    ///     θ̈ = ω²(θ_eq - θ) - 2ζω·θ̇
    /// ω² = (π·g/L)·tanh(π·h/L)（矩形容器一阶模的经典式，L为液面宽度、h为液深）。
    /// 一阶驻波振幅A同样是一个振子，由竖直方向的有效重力变化驱动：
    ///     Ä = ω₂²(A_eq - A) - 2ζ₂ω₂·Ȧ，A_eq = (a_竖直/g)·L/8，ω₂² = (2π·g/L)·tanh(2π·h/L)
    /// 半隐式欧拉推进（先更新速率再更新位移），对dt = 1/60 s在ω ≈ 10 rad/s时稳定。
    ///
    /// 阻尼取值：光滑刚性容器的真实ζ约0.005到0.02，那样晃十几秒不停；这里取0.15，
    /// 对round（L ≈ 0.30 m、h ≈ 0.15 m、ω = 9.7 rad/s、周期0.65 s）约2 s衰减到十分之一，是观感取值不是实测值。
    func advanceLiquidSurfaces(dt: Double, env: GasEnvironment) {
        let gMag = env.gravity.length
        if gMag <= 0 || dt <= 0 { return }
        let down = env.gravity * (1.0 / gMag)
        let right = Vector2(x: -down.y, y: down.x)
        for region in regions where !region.isThroat {
            if region.liquidVolume <= 0 {
                region.surfaceTilt = 0; region.surfaceTiltRate = 0
                region.surfaceWave = 0; region.surfaceWaveRate = 0
                region.hasChamberVelocity = false
                continue
            }
            // 腔加速度：本腔顶点的平均速度对帧的差分
            var v = Vector2.zero
            for i in region.vertexIDs { v += velocities[i] }
            v = v * (1.0 / Double(max(region.vertexIDs.count, 1)))
            var accel = Vector2.zero
            if region.hasChamberVelocity { accel = (v - region.lastChamberVelocity) * (1.0 / dt) }
            region.lastChamberVelocity = v
            region.hasChamberVelocity = true
            guard let s = liquidSurface(region: region, down: down) else { continue }
            // 液面宽度L与液深h
            let width = liquidSurfaceWidth(region: region, down: down, level: s.level)
            let lWidth = max(width, 1e-3)
            let depth = max(s.level - s.hMin, 1e-4)
            let kh = min(Double.pi * depth / lWidth, 20.0)
            let omega = ((Double.pi * gMag / lWidth) * tanh(kh)).squareRoot()
            let omega2 = ((2.0 * Double.pi * gMag / lWidth) * tanh(min(2.0 * kh, 20.0))).squareRoot()
            let zeta = SoftBalloon.liquidSloshDamping
            // 有效重力：g_eff = g - a
            let effDown = env.gravity - accel
            let along = effDown.dot(right)
            let vert = effDown.dot(down)
            let tiltEq = vert > 0 ? atan2(along, vert) : 0
            let tiltClamped = max(min(tiltEq, SoftBalloon.liquidSloshMaxTilt), -SoftBalloon.liquidSloshMaxTilt)
            region.surfaceTiltRate += dt * (omega * omega * (tiltClamped - region.surfaceTilt)
                                            - 2.0 * zeta * omega * region.surfaceTiltRate)
            region.surfaceTilt += dt * region.surfaceTiltRate
            let waveEq = (vert / gMag - 1.0) * lWidth / 8.0
            region.surfaceWaveRate += dt * (omega2 * omega2 * (waveEq - region.surfaceWave)
                                            - 2.0 * zeta * omega2 * region.surfaceWaveRate)
            region.surfaceWave += dt * region.surfaceWaveRate
            let cap = 0.25 * depth
            region.surfaceWave = max(min(region.surfaceWave, cap), -cap)
        }
    }

    /// 液面处腔多边形的水平跨度（晃荡模型的容器宽度L）。
    func liquidSurfaceWidth(region: Region, down: Vector2, level: Double) -> Double {
        let right = Vector2(x: -down.y, y: down.x)
        var lo = Double.infinity, hi = -Double.infinity
        let ids = region.vertexIDs
        let n = ids.count
        for k in 0..<n {
            let a = positions[ids[k]], b = positions[ids[(k + 1) % n]]
            let ha = -a.dot(down), hb = -b.dot(down)
            if (ha - level) * (hb - level) > 0 { continue }
            let t = abs(hb - ha) < 1e-12 ? 0.5 : (level - ha) / (hb - ha)
            let p = a + (b - a) * t
            let x = p.dot(right)
            lo = min(lo, x); hi = max(hi, x)
        }
        if !lo.isFinite || hi <= lo { return 0 }
        return hi - lo
    }

    /// 液面晃荡的阻尼比（观感取值，见`advanceLiquidSurfaces`）。
    public static var liquidSloshDamping: Double = 0.15
    /// 液面倾角的上限，rad（默认40°）：拖拽反向那一瞬的加速度能到g的几倍，不夹的话液面会翻过去。
    public static var liquidSloshMaxTilt: Double = 40.0 * Double.pi / 180.0

    /// 广域模式横向吸引：屏外顶点受F = -k·m·(x - x_edge)，k使跨越半屏约`crossingTime`秒（算法设计5.4）。
    public func accumulateLateralAttraction(minX: Double, maxX: Double, crossingTime: Double = 2.0) {
        let omega = Double.pi / (2.0 * max(crossingTime, 1e-3))
        let k = omega * omega
        for i in 0..<vertexCount {
            let x = positions[i].x
            if x < minX {
                externalForces[i].x += -k * masses[i] * (x - minX)
            } else if x > maxX {
                externalForces[i].x += -k * masses[i] * (x - maxX)
            }
        }
    }

    // MARK: - 接触

    /// 半平面接触，含库仑摩擦。
    public func projectWall(_ wall: HalfPlaneWall, dt: Double) {
        let n = wall.normal
        let t = Vector2(x: -n.y, y: n.x)
        for i in 0..<vertexCount {
            let d = positions[i].dot(n) - wall.offset
            if d >= 0 { continue }
            positions[i] -= n * d
            let relT = (velocities[i] - wall.velocity).dot(t)
            let slide = relT * dt
            let maxSlide = wall.friction * abs(d)
            let corr: Double
            if wall.friction.isInfinite || abs(slide) <= maxSlide {
                corr = -slide
            } else {
                corr = slide > 0 ? -maxSlide : maxSlide
            }
            positions[i] += t * corr
        }
    }

    /// 通用接触投影（世界用于窗口与边界）：法向修正加库仑摩擦，并限制深穿透修正转化的速度：
    /// 只有抵消相对接近速度所需的那部分位移进入速度回算，其余按「搬运」处理（同步移动子步起点），
    /// 使突然出现或跳变的窗口不会把顶点弹到每秒数十米（无恢复系数的非弹性接触）。
    /// `fromWindow` 只影响 `windowPenetrationNow` 这一份分流记录（决策222），接触本身的解法与它无关。
    /// 默认 false，墙那个调用点不传，逐位不变。
    public func resolveContact(vertex i: Int, penetration d: Double, normal n: Vector2, bodyVelocity: Vector2,
                               friction: Double, dt: Double, fromWindow: Bool = false) {
        if d >= 0 { return }
        var d = d
        if SoftBalloon.contactLambdaFalloff { d *= SoftBalloon.contactFalloff(self, vertex: i) }
        if d >= 0 { return }
        positions[i] -= n * d
        let approach = max(0.0, -(velocities[i] - bodyVelocity).dot(n))
        let allowed = approach * dt
        // 只搬运**本子步新增**的那份穿透（决策172）。
        //
        // 原来搬的是`-d - allowed`，也就是「当前穿透里超出接近速度所需的全部」。
        // 这条规则的本意（见上面的文档注释）是「突然出现或跳变的窗口不要把顶点弹到每秒数十米」，
        // 可是**静置接触的驻留穿透每个子步都满足它**：一只球静静躺在地板上，
        // 每个子步都有一份固定的驻留穿透δ被搬走，速度回算于是读到一个 -δ/dt 的**直流假速度**。
        // 能量审计实测：一只球静置地板20秒，最大顶点速度0.1243 m/s**从第13秒到第20秒每一位都不变**，
        // 而顶点相对质心在10秒里只动了0.101 mm——那0.12 m/s有95%是假的。
        // 需求方2026-09-17「持续接触的过程中持续抖动、弹开，不收敛到相对静止」就是它。
        //
        // 改为只搬「这一子步比上一子步**多陷进去**的那一部分」：静置接触下增量为0，什么都不搬；
        // 窗口跳变时增量就是跳变量，原本要防的事照样防住。
        let depth = -d
        let newlyAdded = SoftBalloon.transportOnlyNewPenetration
            ? Swift.max(0, depth - lastPenetration[i]) : depth
        penetrationNow[i] = Swift.max(penetrationNow[i], depth)
        if fromWindow, windowPenetrationNow.count == vertexCount {
            windowPenetrationNow[i] = Swift.max(windowPenetrationNow[i], depth)
        }
        let excess = newlyAdded - allowed
        if excess > 0 { previousPositions[i] += n * excess }
        let t = Vector2(x: -n.y, y: n.x)
        let relT = (velocities[i] - bodyVelocity).dot(t)
        let slide = relT * dt
        let maxSlide = friction * abs(d)
        let corr: Double
        if friction.isInfinite || abs(slide) <= maxSlide {
            corr = -slide
        } else {
            corr = slide > 0 ? -maxSlide : maxSlide
        }
        positions[i] += t * corr
    }

    /// 同步移动子步起点（把一段位移当作搬运而不是速度）。
    @inline(__always)
    public func shiftPrevious(vertex i: Int, by d: Vector2) {
        previousPositions[i] += d
    }

    /// 采样间扫掠修正：把顶点搬到新位置，并把子步起点同步搬动，使速度回算只保留`velocity`（不把瞬移当成速度）。
    public func teleport(vertex i: Int, to p: Vector2, velocity v: Vector2, dt: Double) {
        positions[i] = p
        previousPositions[i] = p - v * dt
    }

    /// 顶点位移（跨气球接触与附着约束的最小写接口）。
    @inline(__always)
    public func displace(vertex i: Int, by d: Vector2) {
        positions[i] += d
    }

    // MARK: - 内部约束

    /// 腔面积零柔度硬约束，目标A_eq；喉道区只更新目标面积。
    func projectGasArea(dt: Double, env: GasEnvironment, options: SolverOptions) {
        // 腔的充气程度（决策118）：喉道按压差定尺寸，而压差在膜的平台段几乎与气量无关——
        // bunny只充到8%时腔压仍有4540 Pa，喉道据此认定自己该是λ=4.52，可腔里的面积只够λ≈2.9。
        // 于是每个喉道都挂着一个永远满足不了的约束，两只耳朵在守恒的腔面积里来回抢，
        // 形成7帧周期的反相振荡（实测bunny充1次后静置3 s仍有0.52 m/s）。这里用腔的充气程度给喉道封顶。
        // 被外力挤压时气嘴不再跟着腔压长（第三十批第2条）：腔被窗口压扁时腔压升高，
        // 气嘴区作为喉道按压差定目标面积，于是「结口之后」也跟着鼓起来（实测 heart 从上压 0.95 档
        // 气嘴目标面积 +287%、s_key 顶到 1.0，也就是被推到极限关键形态）。
        // 现实里打结之后颈里的那点气是封死的，腔压再高也灌不进去。
        // 只在**腔真的被压到标准面积以下**时封顶，正常充气（腔面积 ≥ 标准）一路不受影响，决策73 的
        // 「颈身的额外膨胀主要发生在标准到极限之间」照旧。`nozzle == nil`（参考试验A到E）时不进这条。
        var squeezedBelowStandard = false
        if SoftBalloon.nozzleTargetSqueezeCapEnabled, nozzle != nil, isTied {
            var aNow = 0.0, aStd = 0.0
            for r in regions where !r.isThroat {
                aNow += PolygonMath.signedArea(of: positions, indices: r.vertexIDs)
                aStd += r.standardArea
            }
            squeezedBelowStandard = aStd > 1e-12 && aNow < aStd
        }
        var chamberInflation = 1.0
        if options.throatFollowsChamberInflation {
            var aNow = 0.0, aDefl = 0.0, aStd = 0.0
            for r in regions where !r.isThroat {
                aNow += Swift.max(r.targetArea ?? r.area, r.deflatedArea)
                aDefl += r.deflatedArea
                aStd += r.standardArea
            }
            if aDefl > 1e-12 && aStd > aDefl {
                let lamNow = (aNow / aDefl).squareRoot()
                let lamStd = (aStd / aDefl).squareRoot()
                // 上限不截（决策155）：截到1.0之后过充时这个量恒为1，下面的封顶就恒等于anchor，
                // 喉道**永远超不过标准面积**——耳朵、脚这类被拉伸的附肢在极限充气时一点也长不大
                chamberInflation = lamStd > 1.0 ? Swift.max((lamNow - 1.0) / (lamStd - 1.0), 0.0) : 1.0
            }
        }
        for region in regions {
            let ids = region.vertexIDs
            let count = ids.count
            let a = PolygonMath.signedArea(of: positions, indices: ids)
            region.area = a
            let p = regionPerimeter(region)
            region.perimeter = p
            if region.isThroat {
                // 压差死区（决策114）：喉道的λ(dp)在λ≈1.5到3.5之间近乎平坦，dλ/dp极大——实测腔压1.8%的
                // 纹波被放大成目标λ 56%的摆动（增益约30倍）。读瞬时压差必然与「目标变→喉道动→腔压变」
                // 构成极限环（rabbit-cookie耳朵一收一放，静置3 s后仍有1.1 m/s）。压差相对上次求解时
                // 变化不超过死区就沿用旧目标，纹波直接被挡在环外；真实的压差变化照样穿过死区。
                var solvePressure = region.imposedPressure
                if options.throatPressureDeadband > 0, let ref = region.targetPressureReference,
                   abs(solvePressure - ref) <= options.throatPressureDeadband * Swift.max(abs(ref), 1.0) {
                    solvePressure = ref
                } else {
                    region.targetPressureReference = solvePressure
                }
                var target = region.area(atPressure: solvePressure, law: law, tensionScale: options.tensionScale)
                // 按腔的充气程度给喉道目标封顶（决策118）：腔瘪着时喉道也该瘪着
                // 只管「被拉伸的附肢」（耳、脚、腔间细颈，锚λ在4上下），气嘴的锚λ只有1.15、走的是低分支，
                // 一起封顶会把它压得更小、反而更不稳（heart的抖动就在气嘴，实测封顶后0.193升到0.447）。
                if options.throatFollowsChamberInflation, region.deflatedArea > 1e-12,
                   let anchor = region.branchLambda, anchor > 2.0 {
                    // 只在腔明显瘪着时才封顶（充气程度0.6起逐步放开），免得影响高气量下的正常形态。
                    // 这里的比例**不再截到1**（决策155）：截了之后「放开」是假的——充气程度到0.6以上
                    // cap就恒等于anchor，也就是恒等于标准面积，过充时喉道被死死按在标准尺寸上。
                    let cap = 1.0 + (anchor - 1.0) * (chamberInflation / 0.6)
                    target = Swift.min(target, region.deflatedArea * cap * cap)
                }
                // 一阶低通（决策114）：喉道的λ(dp)在λ≈1.5到3.5之间近乎平坦，读瞬时压差时dλ/dp极大，
                // 腔压1.2%的纹波会被放大成目标面积80%的摆动；与下面的速率限幅一起就成了bang-bang反馈，
                // 形成5到6帧周期的极限环（耳朵一收一放：rabbit-cookie静置3 s后仍有1.1 m/s，本机实测）。
                // 低通只压高频纹波，持续的压差变化（充放气、挤压）照样跟得上。
                if options.throatTargetSmoothing > 0, dt > 0, let previous = region.targetArea, previous > 0 {
                    let k = 1.0 - Foundation.exp(-dt / options.throatTargetSmoothing)
                    target = previous + (target - previous) * k
                }
                if squeezedBelowStandard, let nz = nozzle, nz.regionIndex >= 0, nz.regionIndex < regions.count,
                   regions[nz.regionIndex] === region {
                    target = Swift.min(target, region.standardArea)
                }
                if region.targetGrowthLimitPerSubstep.isFinite, let previous = region.targetArea, previous > 0 {
                    let limit = region.targetGrowthLimitPerSubstep
                    target = min(max(target, previous / limit), previous * limit)
                }
                region.targetArea = target
                if !region.edgeThicknessFactors.isEmpty {
                    // 加厚边：按dp/f反推（不限幅），再以cap/√f限幅。T(λ)·k0/λ在λ≈1.5到3.5之间几乎平坦（峰谷差约5%），
                    // 极限气压下整个气嘴都在高分支，若各边共用同一上限则极限时没有锥度；上限随厚度开方递减保证结口端始终比颈根细。
                    let base = region.lambda(atPressure: solvePressure, law: law, tensionScale: options.tensionScale)
                    region.tipLambdaScale.removeAll(keepingCapacity: true)
                    for (e, f) in region.edgeThicknessFactors where f > 0 && f != 1 {
                        let raw = region.lambda(atPressure: region.imposedPressure / f, law: law, tensionScale: options.tensionScale, applyCap: false)
                        let capE = region.lambdaCap.isFinite ? max(region.lambdaCap / f.squareRoot(), 1.0) : .infinity
                        let lamF = min(raw, capE)
                        region.tipLambdaScale[e] = base > 1.0 ? lamF / base : 1.0
                    }
                }
                continue
            }
            let aTarget = region.equilibriumArea(perimeterNow: p, areaNow: max(a, 1e-9), env: env, law: law,
                                                 tensionScale: options.tensionScale)
            region.targetArea = aTarget
            if !options.areaConstraintEnabled { continue }
            let c = a - aTarget
            if c > 0 && aTarget <= region.deflatedArea * (1.0 + 1e-5) { continue }
            var grads = [Vector2](repeating: .zero, count: count)
            var wsum = 0.0
            for idx in 0..<count {
                let pPrev = positions[ids[positiveModulo(idx - 1, count)]]
                let pNext = positions[ids[(idx + 1) % count]]
                let g = Vector2(x: 0.5 * (pNext.y - pPrev.y), y: -0.5 * (pNext.x - pPrev.x))
                grads[idx] = g
                wsum += g.lengthSquared / masses[ids[idx]]
            }
            if wsum < 1e-18 { continue }
            var dl = -c / wsum
            if options.maxAreaCorrection.isFinite {
                var maxDisp = 0.0
                for idx in 0..<count { maxDisp = max(maxDisp, grads[idx].length * abs(dl) / masses[ids[idx]]) }
                if maxDisp > options.maxAreaCorrection { dl *= options.maxAreaCorrection / maxDisp }
            }
            for idx in 0..<count {
                let vid = ids[idx]
                positions[vid] += grads[idx] * (dl / masses[vid])
            }
        }
    }

    /// 逐边：拉伸均匀化到平衡拉伸比λ_eq + 极限硬上限。
    /// 隐式膜解（决策80）接管边长之后，这里只保留λ_max硬上限：两者对同一条边给出不同目标（均匀化的目标跟着当前周长走，
    /// 隐式解的目标是目标形状按面积缩放后的长度），两个都是硬约束时会互相拉锯并逐子步放大（本机实测几子步内边λ到50）。
    func projectEdges(dt: Double, options: SolverOptions) {
        projectEdgeSweep(dt: dt, options: options, mask: nil)
        // 候选乙：颈根／气嘴区的边约束额外扫几遍（默认0，产品路径不变）。
        // 单遍高斯-赛德尔在一整串超限的轮廓上只会把违约挪给邻边（见`NeckStretchClamp`的注释），
        // 这里让同一条约束在颈根那一段多扫几遍，看它自己能不能收敛。
        if SoftBalloon.neckEdgeExtraSweeps > 0, nozzle != nil {
            let mask = neckClampMask()
            for _ in 0..<SoftBalloon.neckEdgeExtraSweeps {
                projectEdgeSweep(dt: dt, options: options, mask: mask)
            }
        }
    }

    private func projectEdgeSweep(dt: Double, options: SolverOptions, mask: [Bool]?) {
        // 隐式膜解只接管它真正约束的边（喉道区与气嘴不在其内）；其余边仍由均匀化负责，
        // 否则气嘴与颈根既没有均匀化也没有隐式解，成为整只气球唯一的自由处，形变全部跑过去（实测边残差26 mm）。
        let implicitOwnsEdges = options.membraneSolver == .implicit && options.membraneBendingScale > 0
            && bendingLineStretch.count == vertexCount
        let dt2 = dt * dt
        for i in 0..<vertexCount {
            if let m = mask, !m[i] { continue }
            let j = nextVertex[i]
            let d = positions[j] - positions[i]
            let len = d.length
            if len < 1e-12 { continue }
            let l0 = restEdgeLengths[i]
            let owner = edgeOwner[i]
            var lamTarget = 1.0
            var depth = 0.05
            if owner >= 0 {
                let region = regions[owner]
                depth = region.depth()
                if region.perimeter0 > 0 {
                    if region.isThroat {
                        let aT = max(region.targetArea ?? region.deflatedArea, region.deflatedArea)
                        lamTarget = (aT / region.deflatedArea).squareRoot()
                        if let sc = region.tipLambdaScale[i] { lamTarget *= sc }
                    } else if region.volumeModel == .tube {
                        // 管状区（环形扇区）的边目标λ与面积目标同口径，都按未充气参考几何（决策67）：
                        // 用当前多边形估λ时，放空过程中扇区变形会让边目标与面积目标互相打架（donut放空时实测发散）。
                        let aT = max(region.targetArea ?? region.deflatedArea, region.deflatedArea)
                        lamTarget = (aT / region.deflatedArea).squareRoot()
                    } else if let aT = region.targetArea, region.area > 0 {
                        lamTarget = region.perimeter * (aT / region.area).squareRoot() / region.perimeter0
                    } else {
                        lamTarget = region.perimeter / region.perimeter0
                    }
                }
            }
            let wi = 1.0 / masses[i]
            let wj = 1.0 / masses[j]
            let cap = law.lambdaMax * l0 * 0.999
            if implicitOwnsEdges && len <= cap
                && min(bendingLineStretch[i], bendingLineStretch[j]) > 0 { continue }
            let c: Double
            let alpha: Double
            if len > cap {
                c = len - cap
                alpha = 0.0
            } else {
                let lamBase = max(lamTarget, 1.0)
                c = len - l0 * lamBase
                let slope = law.tensionSlope(at: lamBase) * options.tensionScale
                var k = max(2.0 * slope * depth / l0, 1e-3)
                if owner >= 0, let f = regions[owner].edgeThicknessFactors[i] { k *= f }
                alpha = 1.0 / k
            }
            let denom = wi + wj + alpha / dt2
            let dl = -c / denom
            let g = d * (1.0 / len)
            positions[i] -= g * (wi * dl)
            positions[j] += g * (wj * dl)
        }
    }

    /// 膜张力弯曲约束（决策79，Q44）：抵抗局部曲率偏离目标形状的曲率，刚度按膜线张力F = 2T(λ_eq)·D标定。
    ///
    /// 为什么需要：逐边均匀化的目标λ跟着当前周长走（λ_eq = ℓ_now√(A_eq/A_now)/ℓ0），因此「弧长在环上重新分配」
    /// 与「整环周长一起变长」都不花代价，局部凹陷只剩形状匹配那点力（按压2 cm只需0.08 N，相差两个量级）。
    /// 真实球皮抵抗凹陷的主项是张力乘曲率：把顶点从两邻点的弦上移开u，回复力为F(1/ℓ1 + 1/ℓ2)·u，F为膜线张力2T·D。
    /// 这里按同一刚度做成XPBD柔度约束，约束量是顶点相对邻点弦的矢高h，目标取同一个目标形状（关键形态按s_key插值，
    /// 无关键形态时为参考形状）在该处的矢高与弦长之比，乘当前弦长：平移、旋转、缩放不变，平衡态残差为零，
    /// 因此不与腔面积零柔度约束互相拉扯（这正是5.4排除「腔级标量周长约束」与「逐边非线性张力约束」的两个理由所在）。
    /// 投影沿弦法向，权重(1, -1/2, -1/2)，动量守恒。
    func projectMembraneBending(dt: Double, options: SolverOptions) {
        guard options.membraneBendingScale > 0, options.tensionScale > 0, dt > 0 else { return }
        prepareBending(options: options)
        let dt2 = dt * dt
        let cap = options.maxBendingCorrection
        let strides = bendingStrides
        let perScale = 1.0 / Double(strides.count)
        // 由粗到细：宽跨度先把大波长的偏离拉回来，再逐级细化。单尺度时局部算子是高通的，宽凹坑属于它的慢模态
        // （每次扫掠只收敛不到两成，实测按压2 cm仍只需0.09 N），多尺度等价于一次V循环的粗网格修正。
        for _ in 0..<max(options.membraneIterations, 0) {
            for stride in strides {
                var moved = false
                for i in 0..<vertexCount {
                    // 交界容差：关键形态在气嘴与喉道交界附近与平衡形态有毫米级差异（颈根带折角本来就交渲染阶段平滑，决策72）。
                    // 早先的做法是把交界附近的刚度淡出到0，结果颈根成了整只气球唯一的软处，按压主体时全部形变跑到颈根，
                    // 边λ到9.9（本机实测）。改为保留刚度、给一段死区：交界处容忍固定比例的偏差，超出部分照常按物理刚度抵抗。
                    let reliability = bendingSpanWeight(i, stride: stride)
                    let li = loopOfVertex[i]
                    let range = loopRanges[li]
                    if range.count < 4 * stride { continue }
                    let k0 = i - range.start
                    let p = range.start + positiveModulo(k0 - stride, range.count)
                    let q = range.start + (k0 + stride) % range.count
                    let l1 = positions[i].distance(to: positions[p])
                    let l2 = positions[q].distance(to: positions[i])
                    if l1 < 1e-9 || l2 < 1e-9 { continue }
                    let chord = positions[q] - positions[p]
                    let lc = chord.length
                    if lc < 1e-9 { continue }
                    let t = chord * (1.0 / lc)
                    let nrm = Vector2(x: t.y, y: -t.x)
                    let gChord = bendingGoal[q] - bendingGoal[p]
                    let gl = gChord.length
                    if gl < 1e-9 { continue }
                    let sigma = bendingScale[i]
                    let band = (1.0 - reliability) * options.membraneDeadBand * gl * sigma
                    let wi = 1.0 / masses[i], wp = 1.0 / masses[p], wq = 1.0 / masses[q]
                    // 1) 矢高：顶点相对两端弦的法向偏移，目标是目标形状同跨度的矢高乘σ（平移、旋转不变）
                    let gt = gChord * (1.0 / gl)
                    let gn = Vector2(x: gt.y, y: -gt.x)
                    let gm = (bendingGoal[p] + bendingGoal[q]) * 0.5
                    let mid = (positions[p] + positions[q]) * 0.5
                    let c = deadBand((positions[i] - mid).dot(nrm) - (bendingGoal[i] - gm).dot(gn) * sigma, band)
                    let f = bendingLineForce[i] * perScale
                    if c != 0 && f > 0 {
                        let alpha = 1.0 / (f * (1.0 / l1 + 1.0 / l2))
                        let denom = wi + 0.25 * (wp + wq) + alpha / dt2
                        if denom > 1e-18 {
                            var dl = -c / denom
                            if cap.isFinite {
                                let maxDisp = max(wi, 0.5 * max(wp, wq)) * abs(dl)
                                if maxDisp > cap { dl *= cap / maxDisp }
                            }
                            bendingDelta[i] += nrm * (wi * dl)
                            bendingDelta[p] -= nrm * (0.5 * wp * dl)
                            bendingDelta[q] -= nrm * (0.5 * wq * dl)
                            moved = true
                        }
                    }
                    // 2) 弦长：跨度两端的距离，目标是目标形状同跨度的弦长乘σ。
                    // 只有逐边均匀化时材料可以在环上长波长地重分配（按压处边λ +10%、对侧-12%，局部曲率却分毫不差，
                    // 于是弯曲项全部满足而气球照样被压扁）；逐边约束本身是硬的，慢的是这个长波长模态的收敛。
                    let stretch = bendingLineStretch[i] * perScale
                    let restArc = arcLength(restArcPrefix, loopRestLength, from: p, to: q, in: li)
                    // 只抗拉不抗压：膜受压会起皱而不是撑住（放空时球皮本来就该皱起来）。
                    // 双向约束会把放空中的气球硬拽向未充气关键形态，bunny放空时单帧位移到1.3 m、再也充不回去（本机实测）。
                    let cc = max(deadBand(lc - gl * sigma, band), 0.0)
                    if cc != 0 && stretch > 0 && restArc > 1e-9 {
                        let alpha = restArc / stretch
                        let denom = wp + wq + alpha / dt2
                        if denom > 1e-18 {
                            var dl = -cc / denom
                            if cap.isFinite {
                                let maxDisp = max(wp, wq) * abs(dl)
                                if maxDisp > cap { dl *= cap / maxDisp }
                            }
                            bendingDelta[q] += t * (wq * dl)
                            bendingDelta[p] -= t * (wp * dl)
                            moved = true
                        }
                    }
                }
                if !moved { continue }
                removeRigidComponent(&bendingDelta)
                // 同一跨度内Jacobi累加后一次施加，并按每个顶点参与的约束数欠松弛：逐个施加（Gauss-Seidel）时，
                // 修正顶点i要把两个邻点往外推，下一个约束再把邻点拉回来并把i往外推，扫掠顺序本身就在激励
                // 波长为2个顶点的锯齿模态（静置气球在2 s内抖到12 m/s、边λ到17，本机复现）。
                let relax = options.membraneRelax
                let transport = options.membraneTransport
                for i in 0..<vertexCount where bendingDelta[i] != .zero {
                    let d = bendingDelta[i] * relax
                    positions[i] += d
                    // 一部分修正当作搬运（同步移动子步起点，不进入速度回算）：膜变硬之后凹坑模态约60 Hz、
                    // 阻尼极弱，一次扫掠的近似求解会把能量打进这个模态，按压2 N时顶点持续抖到2.8 m/s（本机实测）。
                    // 乳胶本身是有损材料，这里等价于给膜加模态阻尼。
                    if transport > 0 { previousPositions[i] += d * transport }
                    bendingDelta[i] = .zero
                }
            }
        }
    }


    // MARK: - 膜约束的隐式解（决策80）

    /// 对称带状矩阵的Cholesky分解与回代（下三角带状存储：`ab[k][j] = A[j + k][j]`，k为0到`kd`）。
    /// 膜子系统的刚度矩阵是带宽5的对称正定带状矩阵（弯曲约束跨i-1到i+1，每个顶点2个自由度），
    /// 一次分解加一次回代就把所有波长解到位，这正是迭代法做不到的：
    /// Jacobi扫掠对长波长模态收敛极慢，稳态刚度只有k_eff = (m/dt²)·γ/(1-γ)，γ是每子步的满足度（Q44）。
    struct BandedCholesky {
        var kd: Int
        var n: Int
        var ab: [Double]

        init(n: Int, kd: Int) {
            self.n = n
            self.kd = kd
            self.ab = [Double](repeating: 0, count: (kd + 1) * n)
        }

        /// 只写下三角，调用方保证row ≥ col（每个无序对只加一次，否则非对角项会被加两遍、矩阵失去正定性）。
        @inline(__always) mutating func addLower(_ row: Int, _ col: Int, _ value: Double) {
            let k = row - col
            if k > kd || k < 0 { return }
            ab[k * n + col] += value
        }

        /// 就地Cholesky（LAPACK dpbtf2下三角右看变体）。返回false表示不正定（数值退化）。
        mutating func factorize() -> Bool {
            for j in 0..<n {
                var ajj = ab[j]
                if ajj <= 1e-300 { return false }
                ajj = ajj.squareRoot()
                ab[j] = ajj
                let kn = Swift.min(kd, n - j - 1)
                if kn <= 0 { continue }
                let inv = 1.0 / ajj
                for i in 1...kn { ab[i * n + j] *= inv }
                for i in 1...kn {
                    let lij = ab[i * n + j]
                    if lij == 0 { continue }
                    for k in i...kn {
                        ab[(k - i) * n + j + i] -= ab[k * n + j] * lij
                    }
                }
            }
            return true
        }

        func solve(_ b: inout [Double]) {
            for j in 0..<n {
                var v = b[j]
                let lo = Swift.max(0, j - kd)
                for i in lo..<j { v -= ab[(j - i) * n + i] * b[i] }
                b[j] = v / ab[j]
            }
            for j in stride(from: n - 1, through: 0, by: -1) {
                var v = b[j]
                let hi = Swift.min(n - 1, j + kd)
                if hi > j {
                    for i in (j + 1)...hi { v -= ab[(i - j) * n + j] * b[i] }
                }
                b[j] = v / ab[j]
            }
        }
    }

    /// 膜跨度与弯曲约束的隐式解（决策80）：每个环切在膜刚度最低的顶点处（通常是气嘴，那里本来就不参与约束），
    /// 组装(M/dt² + Σk∇C∇Cᵀ)δ = -Σk C∇C并直接求解。约束、目标、死区、喉道排除、放空淡出都与迭代版同一套口径。
    /// 每个约束的梯度之和为零，且刚度矩阵的零空间含整体平移，因此解满足Σm·δ = 0，动量守恒。
    func projectMembraneImplicit(dt: Double, options: SolverOptions) {
        guard options.membraneBendingScale > 0, options.tensionScale > 0, dt > 0 else { return }
        let withArea = options.membraneSolver == .implicitArea && options.areaConstraintEnabled
        prepareBending(options: options)
        let invDt2 = 1.0 / (dt * dt)
        let cap = options.maxBendingCorrection
        if membraneDelta.count != vertexCount { membraneDelta = [Vector2](repeating: .zero, count: vertexCount) }
        for i in 0..<vertexCount { membraneDelta[i] = .zero }

        for (li, range) in loopRanges.enumerated() {
            let m = range.count
            if m < 4 { continue }
            // 切口：取膜线张力最小的顶点（气嘴或喉道处为0），跨切口的约束整体略去
            var cut = 0
            var worst = Double.infinity
            for k in 0..<m {
                let v = range.start + k
                let f = bendingLineForce[v] + bendingLineStretch[v]
                if f < worst { worst = f; cut = k }
            }
            // 链上的顺序：cut之后的顶点为链首
            var chain = [Int](repeating: 0, count: m)
            for k in 0..<m { chain[k] = range.start + (cut + 1 + k) % m }
            var indexInChain = [Int: Int](minimumCapacity: m)
            for (k, v) in chain.enumerated() { indexInChain[v] = k }

            let n = 2 * m
            // 多尺度跨度（决策97）：与迭代版同一套约束定义，只是一次解到底。
            // 跨度s的约束牵连链上k-s到k+s，标量自由度的最大间距是4s+1，带宽随之定。
            let allStrides = bendingStrides
            let limit = options.implicitMaxStride > 0 ? options.implicitMaxStride : Int.max
            let strides = allStrides.filter { $0 <= limit }
            let usedStrides = strides.isEmpty ? [1] : strides
            let perScale = 1.0 / Double(usedStrides.count)
            let maxStride = usedStrides.max() ?? 1
            let kd = Swift.min(4 * maxStride + 1, Swift.max(n - 1, 1))
            var A = BandedCholesky(n: n, kd: kd)
            var rhs = [Double](repeating: 0, count: n)
            for k in 0..<m {
                let v = chain[k]
                let mass = masses[v] * invDt2
                A.addLower(2 * k, 2 * k, mass)
                A.addLower(2 * k + 1, 2 * k + 1, mass)
            }

            /// 把一个约束加进矩阵：`entries`为(链上下标, 梯度向量)。
            @inline(__always)
            func addConstraint(_ stiffness: Double, _ violation: Double, _ entries: [(Int, Vector2)]) {
                if stiffness <= 0 || violation == 0 { return }
                var flat: [(Int, Double)] = []
                flat.reserveCapacity(entries.count * 2)
                for (k, g) in entries {
                    flat.append((2 * k, g.x))
                    flat.append((2 * k + 1, g.y))
                }
                for (a, va) in flat {
                    rhs[a] -= stiffness * violation * va
                    for (b, vb) in flat where b <= a {
                        A.addLower(a, b, stiffness * va * vb)
                    }
                }
            }

            for stride in usedStrides {
                if range.count < 4 * stride { continue }
                for k in 0..<m {
                    // 跨切口的约束整体略去：切口取在膜刚度最低处（通常是气嘴）
                    let kp = k - stride, kq = k + stride
                    if kp < 0 || kq >= m { continue }
                    let i = chain[k], p = chain[kp], q = chain[kq]
                    let reliability = bendingSpanWeight(i, stride: stride)
                    // 跨度内取一致的σ（决策97）：约束的目标按σ缩放，而跨度两端可能属于σ不同的区域，
                    // 只用中心顶点的σ时目标本身不自洽。迭代版每子步只收敛一部分、这份不自洽被摊掉；
                    // 隐式解一次解到底会把它变成常驻内应力（多扇区形状密排时边λ由5.8涨到17.1，单腔圆形没有这个问题）。
                    let sigma = bendingScale[i]
                    let l1 = positions[i].distance(to: positions[p])
                    let l2 = positions[q].distance(to: positions[i])
                    if l1 < 1e-9 || l2 < 1e-9 { continue }
                    let chord = positions[q] - positions[p]
                    let lc = chord.length
                    if lc < 1e-9 { continue }
                    let t = chord * (1.0 / lc)
                    let nrm = Vector2(x: t.y, y: -t.x)
                    let gChord = bendingGoal[q] - bendingGoal[p]
                    let gl = gChord.length
                    if gl < 1e-9 { continue }
                    let band = (1.0 - reliability) * options.membraneDeadBand * gl * sigma
                    // 1) 矢高（弯曲）
                    let gt = gChord * (1.0 / gl)
                    let gn = Vector2(x: gt.y, y: -gt.x)
                    let gm = (bendingGoal[p] + bendingGoal[q]) * 0.5
                    let mid = (positions[p] + positions[q]) * 0.5
                    let c = deadBand((positions[i] - mid).dot(nrm) - (bendingGoal[i] - gm).dot(gn) * sigma, band)
                    let f = bendingLineForce[i] * perScale
                    if f > 0 {
                        addConstraint(f * (1.0 / l1 + 1.0 / l2), c, [(k, nrm), (kp, nrm * -0.5), (kq, nrm * -0.5)])
                    }
                    // 2) 跨度弦长（只抗拉）
                    let stretch = bendingLineStretch[i] * perScale
                    let restArc = arcLength(restArcPrefix, loopRestLength, from: p, to: q, in: li)
                    let cc = Swift.max(deadBand(lc - gl * sigma, band), 0.0)
                    if stretch > 0 && restArc > 1e-9 {
                        addConstraint(stretch / restArc, cc, [(kq, t), (kp, t * -1)])
                    }
                }
            }

            // 腔面积的硬约束行（决策97）：与膜约束放进同一个KKT系统一起解。
            // 单独解时两者互不知情，隐式解把边长与曲率解到「目标形状×σ」、腔面积约束又在同一子步把面积拉回A_eq，
            // 最小二乘的折中表现为凹坑边缘常驻内应力并折叠成锯齿（决策80的阻塞点，实测20 N内陷62.95 mm）。
            // 面积约束的梯度是一行稠密项：解Az = g再按Schur补定乘子，每个腔只多一次回代。
            var areaGradients: [[Double]] = []
            var areaViolations: [Double] = []
            if withArea {
                for region in regions where !region.isThroat {
                    guard let aTarget = region.targetArea else { continue }
                    let ids = region.vertexIDs
                    guard ids.count >= 3 else { continue }
                    // 只接手整条边界都落在本链上的腔；跨环的腔仍由原来的投影负责
                    var chainIdx = [Int]()
                    chainIdx.reserveCapacity(ids.count)
                    var inThisChain = true
                    for v in ids {
                        guard let k = indexInChain[v] else { inThisChain = false; break }
                        chainIdx.append(k)
                    }
                    guard inThisChain else { continue }
                    let areaNow = PolygonMath.signedArea(of: positions, indices: ids)
                    let c = areaNow - aTarget
                    // 与`projectGasArea`同一跳过口径：已放空且还在胀大时不拉
                    if c > 0 && aTarget <= region.deflatedArea * (1.0 + 1e-5) { continue }
                    var g = [Double](repeating: 0, count: n)
                    for idx in 0..<ids.count {
                        let pPrev = positions[ids[positiveModulo(idx - 1, ids.count)]]
                        let pNext = positions[ids[(idx + 1) % ids.count]]
                        let k = chainIdx[idx]
                        g[2 * k] += 0.5 * (pNext.y - pPrev.y)
                        g[2 * k + 1] += -0.5 * (pNext.x - pPrev.x)
                    }
                    areaGradients.append(g)
                    areaViolations.append(c)
                }
            }

            if !A.factorize() { continue }
            A.solve(&rhs)
            if !areaGradients.isEmpty {
                // KKT：Aδ + Gλ = rhs，Gᵀδ = -C  →  δ = y - Σλ_r z_r，S λ = Gᵀy + C，S_rs = g_rᵀz_s
                var zs: [[Double]] = []
                zs.reserveCapacity(areaGradients.count)
                for g in areaGradients {
                    var z = g
                    A.solve(&z)
                    zs.append(z)
                }
                let r = areaGradients.count
                var schur = [Double](repeating: 0, count: r * r)
                var b = [Double](repeating: 0, count: r)
                for i in 0..<r {
                    var gy = 0.0
                    for k in 0..<n { gy += areaGradients[i][k] * rhs[k] }
                    b[i] = gy + areaViolations[i]
                    for j in 0..<r {
                        var v = 0.0
                        for k in 0..<n { v += areaGradients[i][k] * zs[j][k] }
                        schur[i * r + j] = v
                    }
                }
                if let lambda = SoftBalloon.solveDense(&schur, &b, r) {
                    for i in 0..<r where lambda[i] != 0 {
                        let l = lambda[i]
                        for k in 0..<n { rhs[k] -= l * zs[i][k] }
                    }
                }
            }
            for k in 0..<m {
                var d = Vector2(x: rhs[2 * k], y: rhs[2 * k + 1])
                if !d.x.isFinite || !d.y.isFinite { d = .zero }
                membraneDelta[chain[k]] = d
            }
        }

        // 逐顶点限幅：整体等比缩放会让单个失控顶点把整块修正throttle掉（实测按压刚度因此softer 40倍）。
        // 限幅破坏的动量由紧接着的刚体分量清零补回。
        if cap.isFinite {
            for i in 0..<vertexCount {
                let mag = membraneDelta[i].length
                if mag > cap { membraneDelta[i] *= cap / mag }
            }
        }
        removeRigidComponent(&membraneDelta)
        let transport = options.membraneTransport
        // 欠松弛：一步走满牛顿步在瞬态会过冲成折叠（凹坑边缘交错成锯齿、边长到目标的1.6倍并卡住，本机实测）。
        // 定点x* = F/k与松弛系数无关，只影响收敛速度，因此不损失刚度。
        let relax = Swift.max(Swift.min(options.membraneRelax * 2.0, 1.0), 0.05)
        for i in 0..<vertexCount where membraneDelta[i] != .zero {
            let d = membraneDelta[i] * relax
            positions[i] += d
            if transport > 0 { previousPositions[i] += d * transport }
        }
    }

    /// 小规模稠密线性方程组（腔数量级，通常1到6）：带部分主元的高斯消元。原地修改，返回nil表示奇异。
    static func solveDense(_ a: inout [Double], _ b: inout [Double], _ n: Int) -> [Double]? {
        for col in 0..<n {
            var pivot = col
            var best = abs(a[col * n + col])
            for row in (col + 1)..<n where abs(a[row * n + col]) > best {
                best = abs(a[row * n + col]); pivot = row
            }
            if best < 1e-18 { return nil }
            if pivot != col {
                for k in 0..<n { a.swapAt(col * n + k, pivot * n + k) }
                b.swapAt(col, pivot)
            }
            let d = a[col * n + col]
            for row in (col + 1)..<n {
                let f = a[row * n + col] / d
                if f == 0 { continue }
                for k in col..<n { a[row * n + k] -= f * a[col * n + k] }
                b[row] -= f * b[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for row in stride(from: n - 1, through: 0, by: -1) {
            var v = b[row]
            for k in (row + 1)..<n { v -= a[row * n + k] * x[k] }
            let d = a[row * n + row]
            if abs(d) < 1e-18 { return nil }
            x[row] = v / d
            if !x[row].isFinite { return nil }
        }
        return x
    }

    /// 环上从a到b（沿nextVertex方向）的弧长，由前缀和取。
    @inline(__always)
    func arcLength(_ prefix: [Double], _ total: [Double], from a: Int, to b: Int, in loop: Int) -> Double {
        let range = loopRanges[loop]
        var d = prefix[b] - prefix[a]
        if b - range.start < a - range.start { d += total[loop] }
        return d
    }

    /// 弯曲与跨度约束每子步的准备：逐区域的目标形状、缩放比σ、膜线张力F = 2T(λ_eq)·D与拉伸模量2T'(λ_eq)·D。
    func prepareBending(options: SolverOptions) {
        if bendingGoal.count != vertexCount {
            bendingGoal = restPositions
            bendingLineForce = [Double](repeating: 0, count: vertexCount)
            bendingLineStretch = [Double](repeating: 0, count: vertexCount)
            bendingScale = [Double](repeating: 1, count: vertexCount)
            bendingDelta = [Vector2](repeating: .zero, count: vertexCount)
            restArcPrefix = [Double](repeating: 0, count: vertexCount)
            loopRestLength = [Double](repeating: 0, count: loopRanges.count)
        }
        if bendingRegionForce.count != regions.count {
            bendingRegionForce = [Double](repeating: 0, count: regions.count)
            bendingRegionStretch = [Double](repeating: 0, count: regions.count)
            bendingRegionScale = [Double](repeating: 1, count: regions.count)
        }
        // 环形扇区共用整环的形态参数（与形状匹配同口径，决策47）
        var tubeSKeySum = 0.0, tubeRestSum = 0.0
        if let kf = keyframeSet {
            for (ci, region) in regions.enumerated() where region.volumeModel == .tube {
                guard ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 else { continue }
                let aGoal = max(region.targetArea ?? region.standardArea, region.deflatedArea)
                tubeSKeySum += KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aGoal) * restAreas[ci]
                tubeRestSum += restAreas[ci]
            }
        }
        for (ci, region) in regions.enumerated() {
            let aT = max(region.targetArea ?? region.standardArea, region.deflatedArea)
            var lam = 1.0
            if region.isThroat || region.volumeModel == .tube {
                lam = (aT / max(region.deflatedArea, 1e-12)).squareRoot()
            } else if region.perimeter0 > 0 && region.area > 0 {
                lam = region.perimeter * (aT / region.area).squareRoot() / region.perimeter0
            }
            lam = min(max(lam, 1.0), law.lambdaMax)
            let tension = law.tension(lam) * options.tensionScale * region.thicknessScale
            let slope = law.tensionSlope(at: lam) * options.tensionScale * region.thicknessScale
            let depth = region.depth()
            // 接近放空时淡出：球皮此时是皱的，2D剪影上的跨度与曲率不再由它决定（真实气球放空后瘪成一团、不保持轮廓）。
            // 不淡出时放空过程会被硬拽向未充气关键形态，bunny单帧位移到0.5 m并且再也充不回去（本机实测）。
            let span = max(region.standardArea * SoftBalloon.slackAreaFraction - region.deflatedArea, 1e-12)
            var slack = min(max((region.targetArea ?? region.standardArea) - region.deflatedArea, 0.0) / span, 1.0)
            slack = slack * slack * (3.0 - 2.0 * slack)  // smoothstep：线性淡入在跨过阈值时仍会有一下拽动
            bendingRegionForce[ci] = 2.0 * tension * depth * options.membraneBendingScale * slack
            bendingRegionStretch[ci] = 2.0 * slope * depth * options.membraneBendingScale * slack
            if let kf = keyframeSet, ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 {
                let sk = region.volumeModel == .tube && tubeRestSum > 0
                    ? tubeSKeySum / tubeRestSum
                    : KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aT)
                for v in region.vertexIDs { bendingGoal[v] = kf.position(v, s: sk) }
            } else {
                for v in region.vertexIDs { bendingGoal[v] = restPositions[v] }
            }
            // 缩放比σ：把目标形状等比缩放到目标面积。目标形状与σ都与当前多边形的凹凸无关，
            // 这正是Q44要修的关键：逐边均匀化的λ_eq跟着当前周长走，凹陷与整环变长都不花代价。
            let aGoal = abs(PolygonMath.signedArea(of: bendingGoal, indices: region.vertexIDs))
            bendingRegionScale[ci] = aGoal > 1e-12 ? (aT / aGoal).squareRoot() : 1.0
        }
        for (li, range) in loopRanges.enumerated() {
            var accRest = 0.0
            for k in 0..<range.count {
                let v = range.start + k
                restArcPrefix[v] = accRest
                accRest += restEdgeLengths[v]
            }
            loopRestLength[li] = accRest
        }
        for i in 0..<vertexCount {
            let a = edgeOwner[prevVertex[i]]
            let b = edgeOwner[i]
            let fa = a >= 0 && !regions[a].isThroat ? bendingRegionForce[a] : 0.0
            let fb = b >= 0 && !regions[b].isThroat ? bendingRegionForce[b] : 0.0
            // 交界处取较弱的一侧（薄的一侧决定局部抗弯与抗拉）；交界淡出按跨度在投影时另乘
            bendingLineForce[i] = min(fa, fb)
            let sa = a >= 0 && !regions[a].isThroat ? bendingRegionStretch[a] : 0.0
            let sb = b >= 0 && !regions[b].isThroat ? bendingRegionStretch[b] : 0.0
            bendingLineStretch[i] = min(sa, sb)
            let ga = a >= 0 ? bendingRegionScale[a] : 1.0
            let gb = b >= 0 ? bendingRegionScale[b] : 1.0
            bendingScale[i] = 0.5 * (ga + gb)
        }
    }

    /// 分簇形状匹配：目标 = 参考形状按√(A_target/A_rest)缩放的刚体拟合；质量加权、共享顶点取平均、去整体动量。
    func projectShapeMatching(beta: Double, env: GasEnvironment, options: SolverOptions) {
        var goalSum = [Vector2](repeating: .zero, count: vertexCount)
        var goalCount = [Int](repeating: 0, count: vertexCount)
        var goalWeight = [Double](repeating: 0, count: vertexCount)
        // 环形扇区共用整环簇（决策47）：缩放比与s_key必须按全部扇区的面积之和算，否则每个扇区都用自己的比例去缩放整环，
        // 扇区面积悬殊时（treble：主体0.05 m²对四个0.005 m²的薄片）六个互相矛盾的整环目标在第一子步就把环撕开（本机复现）。
        var tubeGoalSum = 0.0, tubeRestSum = 0.0, tubeSKeySum = 0.0, tubeCount = 0
        for (ci, region) in regions.enumerated() where region.volumeModel == .tube {
            let aGoal = region.targetArea ?? region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9),
                                                                    env: env, law: law, tensionScale: options.tensionScale)
            tubeGoalSum += max(aGoal, region.deflatedArea)
            tubeRestSum += restAreas[ci]
            if let kf = keyframeSet, ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 {
                tubeSKeySum += KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: max(aGoal, region.deflatedArea)) * restAreas[ci]
            }
            tubeCount += 1
        }
        for (ci, region) in regions.enumerated() {
            let ids = region.clusterIDs
            // 结口刚度倍率只在气嘴接近未拉伸状态时生效（λ≤1），λ到2时退回1：鼓起的脖子只是膜，
            // 保持4倍刚度会与主体边上限在共享角点上拉锯（0.2 atm下角点抖动到3.8 m/s，本机复现）
            var w = region.shapeMatchingStiffnessScale
            if w > 1 {
                let fade = min(max(2.0 - region.lambdaMean, 0.0), 1.0)
                w = 1.0 + (w - 1.0) * fade
            }
            let aGoal: Double
            if let t = region.targetArea {
                aGoal = t
            } else if region.isThroat {
                aGoal = region.deflatedArea
            } else {
                aGoal = region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9),
                                               env: env, law: law, tensionScale: options.tensionScale)
            }
            // 目标形状：有关键形态时按面积表反查s_key并插值（长度随面积开方，所以在面积表上反查）；否则参考形状按面积比开方缩放
            var scale = 1.0
            var sKey = 0.0
            var useKeyframes = false
            if let kf = keyframeSet, ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 {
                useKeyframes = true
                sKey = region.volumeModel == .tube && tubeRestSum > 0
                    ? tubeSKeySum / tubeRestSum
                    : KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: max(aGoal, region.deflatedArea))
            } else if region.volumeModel == .tube && tubeRestSum > 0 {
                scale = (tubeGoalSum / tubeRestSum).squareRoot()
            } else {
                scale = (max(aGoal, region.deflatedArea) / restAreas[ci]).squareRoot()
            }
            _ = tubeCount
            @inline(__always) func goalRest(_ i: Int) -> Vector2 {
                useKeyframes ? keyframeSet!.position(i, s: sKey) : restPositions[i]
            }
            var mSum = 0.0
            var c = Vector2.zero
            var q0 = Vector2.zero
            for i in ids {
                let m = masses[i]
                mSum += m
                c += positions[i] * m
                q0 += goalRest(i) * m
            }
            c *= 1.0 / mSum
            q0 *= 1.0 / mSum
            var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
            for i in ids {
                let p = positions[i] - c
                let q = (goalRest(i) - q0) * scale
                let m = masses[i]
                a11 += m * p.x * q.x
                a12 += m * p.x * q.y
                a21 += m * p.y * q.x
                a22 += m * p.y * q.y
            }
            let ang = atan2(a21 - a12, a11 + a22)
            let cs = cos(ang)
            let sn = sin(ang)
            for i in ids {
                let q = (goalRest(i) - q0) * scale
                let g = Vector2(x: c.x + cs * q.x - sn * q.y, y: c.y + sn * q.x + cs * q.y)
                goalSum[i] += g
                goalCount[i] += 1
                goalWeight[i] = max(goalWeight[i], w)
            }
        }
        // 打结时两个结顶点的目标取平均：参考形状里它们相距12 mm，各自的目标会把被钉在一起的结顶点往两边拉，
        // 再由打结约束合回来，在共享角点上形成每子步的拉锯（0.2 atm下角点抖到约4 m/s，本机复现）
        if isTied, let nz = nozzle, goalCount[nz.knotA] > 0, goalCount[nz.knotB] > 0 {
            let ga = goalSum[nz.knotA] * (1.0 / Double(goalCount[nz.knotA]))
            let gb = goalSum[nz.knotB] * (1.0 / Double(goalCount[nz.knotB]))
            let g = (ga + gb) * 0.5
            // 保留结口宽度时目标也要分开同样的量（决策154），否则形状匹配每子步把两点往一起拽、
            // 打结约束再分开，又变成原来那种拉锯
            var half = Vector2.zero
            let knotWidth = nz.knotWidth(positions)
            if knotWidth > 0 {
                let d = gb - ga
                let len = d.length
                let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
                half = dir * (knotWidth * 0.5)
            }
            goalSum[nz.knotA] = g - half
            goalSum[nz.knotB] = g + half
            goalCount[nz.knotA] = 1
            goalCount[nz.knotB] = 1
        }
        // 唇端同理（决策168）：`projectNozzleTip`把两个唇顶点收到一起，而形状匹配的目标仍在参考形状
        // 那个宽度上，于是每子步一收一放，唇端在屏幕上仍然是个平头方桩——第一版就是漏了这一段，
        // 出图看不出任何变化，查下来是形状匹配每子步把它撑回去。
        if isTied, let nz = nozzle, nz.tipWidthRatio > 0,
           goalCount[nz.lipA] > 0, goalCount[nz.lipB] > 0 {
            let ga = goalSum[nz.lipA] * (1.0 / Double(goalCount[nz.lipA]))
            let gb = goalSum[nz.lipB] * (1.0 / Double(goalCount[nz.lipB]))
            let g = (ga + gb) * 0.5
            let d = gb - ga
            let len = d.length
            let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
            let half = dir * (nz.tipWidth(positions) * 0.5)
            goalSum[nz.lipA] = g - half
            goalSum[nz.lipB] = g + half
            goalCount[nz.lipA] = 1
            goalCount[nz.lipB] = 1
        }
        var disp = [Vector2](repeating: .zero, count: vertexCount)
        var momentum = Vector2.zero
        var mTotal = 0.0
        for i in 0..<vertexCount where goalCount[i] > 0 {
            let goal = goalSum[i] * (1.0 / Double(goalCount[i]))
            let d = (goal - positions[i]) * min(beta * goalWeight[i], 1.0)
            disp[i] = d
            momentum += d * masses[i]
            mTotal += masses[i]
        }
        if mTotal <= 0 { return }
        if options.removeShapeMatchingSpin {
            // 连转动分量一起扣（决策88）：只扣平移时，持续偏心的形变会逐子步注入角动量，按压时气球自旋。
            // 扣完要对全部顶点施加：刚体分量会让原本没有目标的顶点也带上位移，只给有目标的顶点施加就等于没扣干净。
            removeRigidComponent(&disp)
            for i in 0..<vertexCount { positions[i] += disp[i] }
            return
        }
        let shift = momentum * (1.0 / mTotal)
        for i in 0..<vertexCount where goalCount[i] > 0 {
            positions[i] += disp[i] - shift
        }
    }

    /// 打结约束：结顶点对零距离（质量加权投影到共同点），并把两者的速度并成质量加权平均（共享粒子语义）。
    /// 只合位置不合速度时，膜边每子步把结顶点拉开半毫米再被投影合回，速度读数会留下约0.1 m/s的伪抖动。属固定顺序中的附着约束位。
    public func projectKnot(dt: Double) {
        guard isTied, let nz = nozzle else { return }
        let a = nz.knotA, b = nz.knotB
        let ma = masses[a], mb = masses[b]
        let center = (positions[a] * ma + positions[b] * mb) * (1.0 / (ma + mb))
        // 保留结口宽度（决策154）：宽度为0时`half`为零向量，逐位退化成原来的「投影到同一点」。
        // 分开的方向取两点当前连线；退化时退回气嘴轴的法向，免得方向无定义。
        var half = Vector2.zero
        let knotWidth = nz.knotWidth(positions)
        if knotWidth > 0 {
            let d = positions[b] - positions[a]
            let len = d.length
            let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
            half = dir * (knotWidth * 0.5)
        }
        projectNozzleTip(nz, dt: dt)
        let targetA = center - half, targetB = center + half
        if dt > 0 {
            let va = (positions[a] - previousPositions[a]) * (1.0 / dt)
            let vb = (positions[b] - previousPositions[b]) * (1.0 / dt)
            let vMean = (va * ma + vb * mb) * (1.0 / (ma + mb))
            previousPositions[a] = targetA - vMean * dt
            previousPositions[b] = targetB - vMean * dt
            // 在endSubstep之后调用时velocities已回算完成，同步改写
            velocities[a] = vMean
            velocities[b] = vMean
        }
        positions[a] = targetA
        positions[b] = targetB
    }

    /// 两个结顶点重合时分不出方向，退回「唇连线」，再退回气嘴轴的法向。
    /// 唇端收拢（决策168）：与`projectKnot`同一套做法，把两个唇顶点投影到共同中点两侧各`tipWidth/2`处。
    /// 结口宽、唇端窄，两者之间那一小截就是需求方要的「软性三角形」。
    /// `tipWidthRatio`为0时整条不执行，逐位退化成决策163 的行为。
    private func projectNozzleTip(_ nz: NozzleDescriptor, dt: Double) {
        let tipWidth = nz.tipWidth(positions)
        guard tipWidth > 0 else { return }
        let a = nz.lipA, b = nz.lipB
        guard a < vertexCount, b < vertexCount else { return }
        let ma = masses[a], mb = masses[b]
        guard ma + mb > 1e-12 else { return }
        let center = (positions[a] * ma + positions[b] * mb) * (1.0 / (ma + mb))
        let d = positions[b] - positions[a]
        let len = d.length
        let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
        let half = dir * (tipWidth * 0.5)
        let targetA = center - half, targetB = center + half
        // **纯搬运：位置与`previousPositions`同步移动，速度一点都不动**（决策170）。
        //
        // 第一版照抄了`projectKnot`那套「速度并成质量加权平均」，结果是每子步把这两个顶点的
        // 相对转动抹掉，而它们离质心有力臂，抹掉的那份角动量算在整只球头上——
        // 实测notes被外力挤压后**角动量21倍增长、松手后还继续涨3秒**，最后稳定在-1.68 rad/s
        // 自转不停（需求方2026-09-17「只要有外力把左右两个腔体推／拉到一起……然后开始自动旋转」）。
        // A/B很干净：把这条关掉，角动量在松手后衰减到5.6e-07；开着则停在-9.9e-04。
        //
        // `projectKnot`用平均速度没出问题，是因为它把两点**分开**到参考几何本来的宽度附近，
        // 每子步的修正量很小；而收拢唇端每子步都要把它们拉近好几毫米，修正量大得多。
        if dt > 0 {
            previousPositions[a] += targetA - positions[a]
            previousPositions[b] += targetB - positions[b]
        }
        positions[a] = targetA
        positions[b] = targetB
    }

    private func knotFallbackDirection(_ nz: NozzleDescriptor) -> Vector2 {
        let lip = positions[nz.lipB] - positions[nz.lipA]
        if lip.length > 1e-9 { return lip.normalized(or: Vector2(x: 1, y: 0)) }
        return Vector2(x: 1, y: 0)
    }

    /// 均匀张力virial压差读数与腔平均拉伸比。
    func updateVirialPressure(options: SolverOptions) {
        for region in regions {
            let p = regionPerimeter(region)
            region.perimeter = p
            let lam = region.perimeter0 > 0 ? p / region.perimeter0 : 1.0
            region.lambdaMean = lam
            region.virialPressure = lam > 1.0 ? tension(lam, options: options) * p / max(region.area, 1e-9) : 0.0
        }
    }

    // MARK: - 渲染读数

    /// 逐顶点拉伸比：取所属区域平均λ；喉道区靠近共享角点的3个顶点向相邻腔的λ线性过渡（Q25）；做λ_max截断。
    public func lambdaPerVertex() -> [Double] {
        var out = [Double](repeating: 1.0, count: vertexCount)
        var regionLambda = regions.map { min($0.lambdaMean, law.lambdaMax) }
        // 喉道区用目标λ（施加压差对应）更平滑；无目标时用实际均值
        for (ci, region) in regions.enumerated() where region.isThroat {
            if let aT = region.targetArea, region.deflatedArea > 0 {
                regionLambda[ci] = min((aT / region.deflatedArea).squareRoot(), law.lambdaMax)
            }
        }
        for i in 0..<vertexCount {
            let ri = regionOfVertex[i]
            out[i] = ri >= 0 ? regionLambda[ri] : 1.0
        }
        for (ci, region) in regions.enumerated() where region.isThroat {
            let ids = region.vertexIDs
            // 找出与腔共享的角点及其所属腔
            var corners: [(vertex: Int, chamber: Int)] = []
            for v in ids {
                for (cj, other) in regions.enumerated() where cj != ci && !other.isThroat {
                    if other.vertexIDs.contains(v) { corners.append((v, cj)) }
                }
            }
            for (corner, chamber) in corners {
                let lamC = regionLambda[chamber]
                let lamT = regionLambda[ci]
                out[corner] = lamC
                var forward = corner, backward = corner
                for step in 1...2 {
                    let w = Double(step) / 3.0
                    forward = nextVertex[forward]
                    backward = prevVertex[backward]
                    for v in [forward, backward] {
                        if ids.contains(v) && regionOfVertex[v] == ci {
                            out[v] = lamC * (1.0 - w) + lamT * w
                        }
                    }
                }
            }
        }
        return out
    }
}
