import Foundation

/// 腔内容物的物种向量记账（算法设计5.2）：各气体的摩尔数与液体体积。
///
/// IF-5之前`moles`是四格定长数组、下标写死为空气/氦/氢/二氧化碳；现在长度跟着
/// `GasSpecies.gasSlots`（内置四种在前、自定义气体按注册顺序接在后面）走。内置四种的下标没动，
/// 所以只有内置气体时每一次累加的次序与项数都与改动前一致，物理逐位不变。
public struct GasMixture: Equatable, Codable, Sendable {
    /// 气体物种顺序（`moles`下标）。注册新气体时在末尾追加，见`GasSpecies.gasSlots`。
    public static var gases: [GasSpecies] { GasSpecies.gasSlots }

    public var moles: [Double]
    /// 液体体积V_liq，m³。
    public var liquidVolume: Double

    public init() {
        moles = [Double](repeating: 0, count: GasSpecies.gasSlots.count)
        liquidVolume = 0
    }

    public init(species: GasSpecies, moles n: Double) {
        self.init()
        add(species: species, moles: n)
    }

    public static func index(of species: GasSpecies) -> Int? {
        GasSpecies.slotIndex(of: species)
    }

    /// 补齐到当前槽位数。用户新增气体时既有的混合物还是老长度，任何按下标写的操作前都要过一遍；
    /// 补出来的是0，因此对`totalMoles`、`meanMolarMass`与主内容物判定都没有影响。
    private mutating func growToSlots(_ count: Int = GasSpecies.gasSlots.count) {
        if moles.count < count { moles.append(contentsOf: [Double](repeating: 0, count: count - moles.count)) }
    }

    public var totalMoles: Double { moles.reduce(0.0, +) }
    public var isEmpty: Bool { totalMoles <= 0 && liquidVolume <= 0 }

    /// 混合摩尔质量；无气体时取空气值（只影响零气量时的质量份额，为0）。
    public var meanMolarMass: Double {
        let n = totalMoles
        if n <= 0 { return PhysicsConstants.molarMassAir }
        var m = 0.0
        let mm = GasSpecies.slotMolarMass
        let c = min(moles.count, mm.count)
        for i in 0..<c { m += moles[i] * mm[i] }
        return m / n
    }

    /// 摩尔数最大的物种；只有液体时为液态水；空时为空气。
    public var dominantSpecies: GasSpecies {
        let n = totalMoles
        if n <= 0 { return liquidVolume > 0 ? .liquidWater : .air }
        var best = 0
        for i in 1..<moles.count where moles[i] > moles[best] { best = i }
        let slots = GasSpecies.gasSlots
        return best < slots.count ? slots[best] : .air
    }

    public mutating func add(species: GasSpecies, moles n: Double) {
        if species.isLiquid { return }
        if let i = GasMixture.index(of: species) {
            growToSlots(i + 1)
            moles[i] = max(moles[i] + n, 0)
        }
    }

    /// 按当前成分比例加减总摩尔数（负值为扣减，最多扣到0）。返回实际变化量。
    @discardableResult
    public mutating func addProportionally(_ dn: Double) -> Double {
        let n = totalMoles
        if dn >= 0 {
            if n <= 0 { growToSlots(1); moles[0] += dn; return dn }
            let f = 1.0 + dn / n
            for i in 0..<moles.count { moles[i] *= f }
            return dn
        }
        if n <= 0 { return 0 }
        let removed = min(-dn, n)
        let f = 1.0 - removed / n
        for i in 0..<moles.count { moles[i] *= f }
        return -removed
    }

    /// 取出总量为`amount`的等比例份额（用于腔间转移），返回取出的向量。
    public mutating func take(_ amount: Double) -> GasMixture {
        var out = GasMixture()
        let n = totalMoles
        if n <= 0 || amount <= 0 { return out }
        out.growToSlots(moles.count)
        let a = min(amount, n)
        let f = a / n
        for i in 0..<moles.count {
            out.moles[i] = moles[i] * f
            moles[i] -= out.moles[i]
        }
        return out
    }

    public mutating func merge(_ other: GasMixture) {
        growToSlots(other.moles.count)
        for i in 0..<other.moles.count { moles[i] += other.moles[i] }
        liquidVolume += other.liquidVolume
    }

    /// 等体积更换内容物（Q8）：气体间保持n_tot；换成液体时V_liq取当前气体体积；液体换成气体时n = p_env·V_liq/(RT)。
    public mutating func replace(with species: GasSpecies, currentGasVolume: Double, env: GasEnvironment) {
        let n = totalMoles
        if species.isLiquid {
            liquidVolume += max(currentGasVolume, 0)
            moles = [Double](repeating: 0, count: moles.count)
            return
        }
        var total = n
        if liquidVolume > 0 && env.pressure > 0 {
            total += env.pressure * liquidVolume / env.rt
        }
        liquidVolume = 0
        moles = [Double](repeating: 0, count: moles.count)
        add(species: species, moles: total)
    }
}

/// 一段气量线性斜坡：`delta`在`duration`秒内均匀加到腔里（`duration`为0时一步到位）。
struct GasRamp: Equatable {
    var deltaMoles: Double
    var species: GasSpecies?
    var deltaLiquid: Double
    var duration: Double
    var elapsed: Double

    /// 推进dt，返回本步应施加的份额比例。
    mutating func advance(_ dt: Double) -> Double {
        if duration <= 0 {
            elapsed = 0
            duration = 0
            return 1.0
        }
        let before = elapsed
        elapsed = min(elapsed + dt, duration)
        return (elapsed - before) / duration
    }

    var isFinished: Bool { duration <= 0 || elapsed >= duration }

    /// 已生效的份额（duration为0的一次性斜坡在施加前记作0）。
    var progress: Double { duration <= 0 ? 0 : min(elapsed / duration, 1.0) }
}

/// 喷流状态（供世界对他球施加喷流阻力，5.2）。
public struct JetState: Equatable, Sendable {
    public var isActive: Bool
    /// 出口速度v_jet，m/s。
    public var speed: Double
    /// 体积流量Q，m³/s。
    public var flowRate: Double
    /// 出口等效直径d，m。
    public var orificeDiameter: Double
    /// 喷口位置（唇中点）与方向（结中点指向唇中点）。
    public var origin: Vector2
    public var axis: Vector2

    public static let inactive = JetState(isActive: false, speed: 0, flowRate: 0, orificeDiameter: 0, origin: .zero, axis: .zero)
}

/// 单只气球的气体网络：物种记账、腔间K×K线性化隐式流动、漏气、过充恢复、自动充气、喷射推力、气量过渡（P1.4）。
/// 试验B中`ReferenceExperiments.experimentB`的两腔流动是它的参考实现。每子步调用一次`update`。
public final class GasNetwork {
    /// 腔间连接：经喉道区（导通率随喉道宽度w³变化）或直接相邻。
    public struct Link: Equatable, Sendable {
        public var chamberA: Int
        public var chamberB: Int
        public var throat: Int?
        /// 基准导通率C，mol/(Pa·s)：默认口径为500 Pa压差下1 s流过较小腔四分之一标准气量。
        public var baseConductance: Double

        public init(chamberA: Int, chamberB: Int, throat: Int?, baseConductance: Double) {
            self.chamberA = chamberA
            self.chamberB = chamberB
            self.throat = throat
            self.baseConductance = baseConductance
        }
    }

    public let balloon: SoftBalloon
    public let law: LatexLaw

    /// 诊断开关：打印腔间流动线性化的内部量。
    public static var debugFlow = false
    /// 液体出流的喷口面积倍率。默认1.0＝与气体完全同一几何口径（纯物理，不调）。
    ///
    /// 留这个静态量是因为「物理自洽」与「排空只要十几秒」在标准气球上**不可兼得**，需求方要二选一：
    /// 标准round装15.0 L水，膜压差4.35 kPa加液柱静压、喷口等效直径8.8 mm，托里拆利给v = 4.07 m/s、Q = 150 mL/s，
    /// 实测排空110.9 s；同一只球装空气是7.0 s，比值正是√(ρ_水/ρ_空气)量级，是物理事实不是参数。
    /// 要把排空压到12 s需要喷口面积放大8.7倍（等效直径26 mm，比颈本身还宽），或者把压差放大76倍（330 kPa），
    /// 两者都不是物理。默认1.0，谁要观感谁显式改。
    public static var liquidOrificeAreaScale: Double = 1.0
    /// 腔间液体流动开关（默认开）。设计5.2的P1口径是「液体不在腔间流动」，那条简化在两处直接失效：
    /// (一) 多腔形状解开气嘴只有气嘴腔排得空（donut关掉时排200 s还剩84.3%的水，打开后78.4 s排空，本机实测）；
    /// (二) 「水始终落在最下方」只在单腔内成立：朝上的附肢腔里那份水下不来。
    /// 转移按液面高度差走托里拆利口径、经喉道截面，见`transferLiquid`。
    /// 关掉即逐位回到P1原行为；参考试验A到E无液体，开关两态都不进这条路径。
    public static var liquidFlowBetweenChambers = true
    /// 各区域的内容物（喉道区恒为空）。
    public private(set) var mixtures: [GasMixture]
    public private(set) var links: [Link]
    /// 腔区域下标列表。
    public let chamberIndices: [Int]
    /// 各腔标准气量n_std,i，mol（(p_atm + Δp_std)·V_std,i/RT）。
    public let standardMolesPerChamber: [Double]
    /// 各腔极限气量n_max,i，mol。
    public let maxMolesPerChamber: [Double]
    /// 导通率是否随喉道宽度w³变化（参考试验B用常数导通率，对照时关闭）。
    public var throatWidthDependence: Bool = true
    /// 自动充气开关（命令`autoInflate`）。
    public var autoInflateEnabled: Bool = false
    /// 喷口流量系数Cd_orifice。
    public var orificeDischargeCoefficient: Double = 0.6
    /// 上一子步各腔的平衡压差（读数缓存）。
    public private(set) var chamberPressures: [Double]
    /// 最近一次喷流状态。
    public private(set) var jet: JetState = .inactive
    private var ramps: [[GasRamp]]

    public var standardMoles: Double { standardMolesPerChamber.reduce(0.0, +) }
    public var maxMoles: Double { maxMolesPerChamber.reduce(0.0, +) }
    public var totalMoles: Double { mixtures.reduce(0.0) { $0 + $1.totalMoles } }
    public var totalLiquidVolume: Double { mixtures.reduce(0.0) { $0 + $1.liquidVolume } }
    /// 各腔标准形态体积之和，m³。液体按体积记账（Q8），「空了没有」的判据要用它而不是标准气量。
    public var standardVolume: Double { chamberIndices.reduce(0.0) { $0 + balloon.regions[$1].standardVolume } }

    /// 主内容物（按总摩尔数）。
    public var dominantSpecies: GasSpecies {
        var sum = GasMixture()
        for m in mixtures { sum.merge(m) }
        return sum.dominantSpecies
    }

    /// 这只气球里当前真正存在的内容物，按槽位顺序（IF-5）。
    /// 设置页据此禁止删除还被用着的自定义气体——主内容物不够用，混气时少数派也要算在内。
    public var speciesInUse: [GasSpecies] {
        var sum = GasMixture()
        for m in mixtures { sum.merge(m) }
        let slots = GasSpecies.gasSlots
        var out: [GasSpecies] = []
        for i in 0..<min(sum.moles.count, slots.count) where sum.moles[i] > 0 { out.append(slots[i]) }
        if sum.liquidVolume > 0 { out.append(.liquidWater) }
        return out
    }

    /// 气嘴所连腔下标（无气嘴时取第一个腔）。
    public var nozzleChamber: Int {
        balloon.nozzle?.chamberIndex ?? chamberIndices.first ?? 0
    }

    /// - Parameters:
    ///   - links: 腔间连接；nil时自动由喉道区的共享角点推断（每个喉道区连接与它共享顶点的两个腔）。
    ///   - conductanceScale: 「气体流动阻力」全局缩放。
    public init(balloon: SoftBalloon, law: LatexLaw = .calibrated, links: [Link]? = nil, conductanceScale: Double = 1.0,
                initialSpecies: GasSpecies = .air, initialFill: Double = 1.0) {
        self.balloon = balloon
        self.law = law
        balloon.refreshRegionGeometry()
        // 压力一致的标准状态（决策55、Q43）：以标准面积最大的腔为基准压差p_std，其余允许推导的腔按T(λ)·k_t = p_std·A_r/ℓ_r反推λ_std。
        // 否则同一λ_std下ℓ/A大的小腔标准压差高出数倍，网络一开始就从小腔向大腔猛灌（treble小扇区第一帧发散，本机复现）。
        do {
            let chambersAll = balloon.regions.indices.filter { !balloon.regions[$0].isThroat }
            if chambersAll.count > 1, let ref = chambersAll.max(by: { balloon.regions[$0].standardArea < balloon.regions[$1].standardArea }) {
                let refRegion = balloon.regions[ref]
                let pStd = refRegion.membranePressure(atLambda: refRegion.lambdaStd, law: law)
                for ci in chambersAll where ci != ref && balloon.regions[ci].derivesLambdaStdFromThickness {
                    let r = balloon.regions[ci]
                    let lam = r.lambdaAtStandardPressure(pStd, membraneLengthStd: balloon.regionPerimeter(r), law: law)
                    if lam.isFinite && lam >= 1.0 { balloon.resetLambdaStd(regionIndex: ci, lambda: lam) }
                }
            }
        }
        // 管状扇区按厚度对齐标准压差（决策69，需求方2026-09-15口径「小腔减薄」）：环形扇区共用λ_std（决策60，
        // 各自推导λ_std会让极限轮廓在扇区边界出现台阶），改为按厚度对齐：同一λ下压差与厚度成正比，
        // 细小扇区（ℓ/A大）取更薄的皮，标准状态下与主扇区压差一致，充气时气体不再从小扇区涌向大扇区
        // （treble的s1在极限时反而缩小，面积表不单调）。已由覆盖指定厚度的扇区不动。
        do {
            let tubes = balloon.regions.indices.filter { balloon.regions[$0].volumeModel == .tube }
            if tubes.count > 1, let ref = tubes.max(by: { balloon.regions[$0].standardArea < balloon.regions[$1].standardArea }) {
                let refRegion = balloon.regions[ref]
                let pRef = refRegion.membranePressure(atLambda: refRegion.lambdaStd, law: law)
                for ci in tubes where ci != ref && balloon.regions[ci].thicknessScale == 1.0 {
                    let r = balloon.regions[ci]
                    let unit = r.membranePressure(atLambda: r.lambdaStd, law: law)
                    if unit > 0 && pRef > 0 { r.thicknessScale = pRef / unit }
                }
            }
        }
        // 喉道区（耳、脚、腔间细颈，气嘴除外）按厚度对齐标准压差（决策74，与决策69同口径）：
        // 喉道的目标面积由施加压差经`lambda(atPressure:)`反推，用的是自身k0 = ℓ0/A_defl。细长附肢的k0很大，
        // 同一λ_std下所需压差远高于腔的标准压差（bunny耳朵实测λ_eq只有1.07，目标面积只有A_std的6%，
        // 出生时耳朵就只鼓到标准的32%），因此按t = p_基准/dp_自身(λ_std)取更薄的皮，使标准压差下恰为λ_std。
        // 已由资产或覆盖指定厚度的喉道不动。
        do {
            let chambersAll = balloon.regions.indices.filter { !balloon.regions[$0].isThroat }
            if let ref = chambersAll.max(by: { balloon.regions[$0].standardArea < balloon.regions[$1].standardArea }) {
                let refRegion = balloon.regions[ref]
                let pRef = refRegion.membranePressure(atLambda: refRegion.lambdaStd, law: law)
                let nozzleIndex = balloon.nozzle?.regionIndex
                for (ri, r) in balloon.regions.enumerated()
                where r.isThroat && ri != nozzleIndex && r.derivesThicknessFromChamberPressure
                    && r.thicknessScale == 1.0 && r.lambdaStd > 1.0 {
                    let unit = r.membranePressure(atLambda: r.lambdaStd, law: law)
                    if unit > 0 && pRef > 0 { r.thicknessScale = pRef / unit }
                }
            }
        }
        if let nz = balloon.nozzle {
            let noz = balloon.regions[nz.regionIndex]
            let chamber = balloon.regions[nz.chamberIndex]
            if noz.derivesLambdaStdFromThickness {
                // 气嘴按厚度反推λ_std：所连腔标准压差下的平衡拉伸比（膜长取当前几何的膜边长之和）
                let pStd = chamber.membranePressure(atLambda: chamber.lambdaStd, law: law)
                let membrane = balloon.regionPerimeter(noz)
                let lam = noz.lambdaAtStandardPressure(pStd, membraneLengthStd: membrane, law: law)
                if lam.isFinite && lam >= 1.0 { balloon.resetLambdaStd(regionIndex: nz.regionIndex, lambda: lam) }
                if let ratio = noz.lambdaCapRatio, ratio > 1 { noz.lambdaCap = noz.lambdaStd * ratio }
            }
            // 颈根过渡带不在运行时与极限推导中启用：2D环没有弯曲刚度，加长的膜边在极限气压下折成锯齿（round与notes极限预览复现）；
            // 只在未充气形态推导里用（KeyframeGenerator.generateDeflated），见决策61。
        }
        let regions = balloon.regions
        chamberIndices = regions.indices.filter { !regions[$0].isThroat }
        let rt = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
        // 标准与极限气量按各腔自身几何自洽定义：n_std使A_eq = A_std（λ = λ_std），n_max对应λ = 0.985λ_max（与默认值推导同口径）。
        // 圆形腔退化为球形公式；非圆腔与管状扇区（ℓ/A更大）由此得到与自身形态一致的气量，否则标准形态一开始就不平衡。
        let stdEnv = GasEnvironment.standardAir
        var nStd = [Double](repeating: 0, count: regions.count)
        var nMax = [Double](repeating: 0, count: regions.count)
        for ci in chamberIndices {
            nStd[ci] = regions[ci].molesForEquilibrium(atLambda: regions[ci].lambdaStd, env: stdEnv, law: law)
            nMax[ci] = regions[ci].molesForEquilibrium(atLambda: regions[ci].maxLambdaFraction * law.lambdaMax, env: stdEnv, law: law)
        }
        standardMolesPerChamber = nStd
        maxMolesPerChamber = nMax
        var mix = [GasMixture](repeating: GasMixture(), count: regions.count)
        if initialFill > 0 {
            for ci in chamberIndices { mix[ci] = GasMixture(species: initialSpecies, moles: nStd[ci] * initialFill) }
        }
        mixtures = mix
        ramps = [[GasRamp]](repeating: [], count: regions.count)
        chamberPressures = [Double](repeating: 0, count: regions.count)

        if let links {
            self.links = links
        } else {
            var inferred: [Link] = []
            // 直接相邻的腔（环形扇区，共享≥2个顶点且之间没有喉道）：导通率取大值（10倍口径）
            for (k, a) in chamberIndices.enumerated() {
                for b in chamberIndices[(k + 1)...] {
                    let shared = Set(regions[a].vertexIDs).intersection(regions[b].vertexIDs).count
                    if shared >= 2 {
                        let vRef = min(regions[a].standardVolume, regions[b].standardVolume)
                        let nQuarter = 0.25 * PhysicsConstants.standardAtmosphere * vRef / rt
                        inferred.append(Link(chamberA: a, chamberB: b, throat: nil, baseConductance: conductanceScale * 10.0 * nQuarter / 500.0))
                    }
                }
            }
            for (ti, throat) in regions.enumerated() where throat.isThroat {
                let tset = Set(throat.vertexIDs)
                let touching = chamberIndices.filter { ci in regions[ci].vertexIDs.contains { tset.contains($0) } }
                if touching.count >= 2 {
                    let a = touching[0], b = touching[1]
                    let vRef = min(regions[a].standardVolume, regions[b].standardVolume)
                    let nQuarter = 0.25 * PhysicsConstants.standardAtmosphere * vRef / rt
                    inferred.append(Link(chamberA: a, chamberB: b, throat: ti, baseConductance: conductanceScale * nQuarter / 500.0))
                }
            }
            self.links = inferred
        }
        syncRegions()
    }

    // MARK: - 记账同步

    /// 把物种向量同步到区域（总摩尔数、混合摩尔质量、液体体积）。
    public func syncRegions() {
        for (ri, region) in balloon.regions.enumerated() {
            if region.isThroat {
                region.moles = 0
                continue
            }
            region.moles = mixtures[ri].totalMoles
            region.meanMolarMass = mixtures[ri].meanMolarMass
            region.liquidVolume = mixtures[ri].liquidVolume
        }
    }

    /// 立即向某腔加入（或扣减，负值）气体，不经过斜坡（进气源、测试用）。
    public func addMoles(_ n: Double, species: GasSpecies, chamber ci: Int) {
        if n >= 0 { mixtures[ci].add(species: species, moles: n) } else { mixtures[ci].addProportionally(n) }
        syncRegions()
    }

    /// 直接设置某腔内容物（初始化、测试用）。
    public func setMixture(_ m: GasMixture, chamber ci: Int) {
        mixtures[ci] = m
        syncRegions()
    }

    // MARK: - 命令

    /// 单次充气：`volume`为环境压强口径体积，按物种加入目标腔（平滑时长可为0）。
    public func addPuff(volume: Double, species: GasSpecies, placement: GasPlacement, cursorChamber: Int?,
                        env: GasEnvironment, smoothing: Double, allowOverInflation: Bool) {
        if env.pressure <= 0 { return }
        var n = env.pressure * volume / env.rt
        if !allowOverInflation {
            let room = standardMoles - (totalMoles + pendingMoles)
            n = min(n, max(room, 0))
            if n <= 0 { return }
        }
        distribute(deltaMoles: n, species: species, placement: placement, cursorChamber: cursorChamber, duration: smoothing)
    }

    /// 单次放气（负斜坡）。返回是否从气嘴向外放（带推力）。
    ///
    /// 出气口恒在气嘴，但气「从哪个腔来」不能只认气嘴腔：气嘴腔放空后，剩余的量若仍记在它头上，
    /// 会被addProportionally静默夹掉，用户持续放气毫无反应（决策111）。此处按当前气量把超出的部分
    /// 摊到其余腔：物理上等价于本体的气经喉道补到气嘴，只是不必等喉道那点导通率慢慢搬。
    public func removePuff(volume: Double, placement: DeflatePlacement, cursorChamber: Int?, env: GasEnvironment, smoothing: Double) {
        if env.pressure <= 0 { return }
        let n = env.pressure * volume / env.rt
        switch placement {
        case .nozzleRemove, .nozzleVent:
            drawDown(moles: n, from: nozzleChamber, duration: smoothing, vented: placement == .nozzleVent)
        case .cursor:
            drawDown(moles: n, from: cursorChamber ?? nozzleChamber, duration: smoothing, vented: false)
        case .uniform:
            distribute(deltaMoles: -n, species: nil, placement: .uniform, cursorChamber: nil, duration: smoothing)
        }
    }

    /// 从主腔扣气：主腔优先，但不把它的充气比压到其余腔之下；超出的量按各腔现有气量摊开。
    ///
    /// donut一次放气的量相当于单个扇区容量的约七成，只认气嘴腔就会把那一个扇区抽瘪（用户看到的「气嘴内缩」），
    /// 而扣不动的部分被addProportionally静默夹掉，于是持续放气毫无反应。腔间流动救不了场：膜张力定律下
    /// 各腔可以在同一平衡压差上停在不同λ（双气球问题），Δp相等就没有驱动力（本机实测六腔同为4381 Pa）。
    /// 单腔气球（round等）其余腔为空，全部由主腔承担，行为不变。
    private func drawDown(moles n: Double, from primary: Int, duration: Double, vented: Bool) {
        func available(_ ci: Int) -> Double { max(mixtures[ci].totalMoles - pendingRemoval(chamber: ci), 0) }
        func fill(_ ci: Int) -> Double {
            let std = standardMolesPerChamber[ci]
            return std > 0 ? available(ci) / std : 0
        }
        let others = chamberIndices.filter { $0 != primary }
        // 主腔可先扣到与其余腔最低充气比持平为止
        var headroom = available(primary)
        if let lowest = others.map(fill).min(), standardMolesPerChamber[primary] > 0 {
            headroom = max(available(primary) - lowest * standardMolesPerChamber[primary], 0)
        }
        let fromPrimary = min(n, headroom)
        var shares: [(Int, Double)] = fromPrimary > 0 ? [(primary, fromPrimary)] : []
        let rest = n - fromPrimary
        if rest > 1e-18 {
            var pool = 0.0
            for ci in chamberIndices { pool += available(ci) }
            pool -= fromPrimary
            if pool > 0 {
                let take = min(rest, pool)
                for ci in chamberIndices {
                    let a = available(ci) - (ci == primary ? fromPrimary : 0)
                    if a > 0 { shares.append((ci, take * a / pool)) }
                }
            }
        }
        for (ci, amount) in shares {
            var r = GasRamp(deltaMoles: -amount, species: nil, deltaLiquid: 0, duration: max(duration, 0), elapsed: 0)
            if vented { r.species = .liquidWater }  // 借用字段标记「向外放气带推力」；见advanceRamps
            ramps[ci].append(r)
        }
    }

    /// 某腔尚未生效的扣减量（正数）。
    private func pendingRemoval(chamber ci: Int) -> Double {
        var s = 0.0
        for r in ramps[ci] where r.deltaMoles < 0 { s += -r.deltaMoles * (1.0 - r.progress) }
        return s
    }

    /// 大幅气量变更（标准充气、完全充气、完全放气）：各腔按目标气量线性过渡（Q20）。
    public func rampTotal(to target: GasTarget, species: GasSpecies, duration: Double) {
        for ci in chamberIndices {
            let goal: Double
            switch target {
            case .standard: goal = standardMolesPerChamber[ci]
            case .maximum: goal = maxMolesPerChamber[ci]
            case .empty: goal = 0
            }
            let current = mixtures[ci].totalMoles + pendingMoles(chamber: ci)
            let delta = goal - current
            if abs(delta) < 1e-12 { continue }
            ramps[ci].append(GasRamp(deltaMoles: delta, species: delta > 0 ? species : nil, deltaLiquid: 0,
                                     duration: max(duration, 0), elapsed: 0))
        }
        // 完全放气时液体也按同一过渡排空
        if target == .empty {
            for ci in chamberIndices where mixtures[ci].liquidVolume > 0 {
                ramps[ci].append(GasRamp(deltaMoles: 0, species: nil, deltaLiquid: -mixtures[ci].liquidVolume,
                                         duration: max(duration, 0), elapsed: 0))
            }
        }
    }

    public enum GasTarget: Equatable, Sendable {
        case standard
        case maximum
        case empty
    }

    /// 更换气体（Q8等体积）：立即替换物种向量；体积变化由随后的A_eq自然过渡（大幅变化的顶点速度由世界层的过渡斜坡限制）。
    public func replaceGas(with species: GasSpecies, env: GasEnvironment, tensionScale: Double) {
        for ci in chamberIndices {
            let region = balloon.regions[ci]
            let aEq = region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9),
                                             env: env, law: law, tensionScale: tensionScale)
            let gasVol = max(region.volume(area: aEq) - region.liquidVolume, 0)
            mixtures[ci].replace(with: species, currentGasVolume: gasVol, env: env)
            ramps[ci].removeAll()
        }
        syncRegions()
    }

    /// 尚未施加的斜坡总量（所有腔）。
    public var pendingMoles: Double {
        var s = 0.0
        for ci in chamberIndices { s += pendingMoles(chamber: ci) }
        return s
    }

    func pendingMoles(chamber ci: Int) -> Double {
        ramps[ci].reduce(0.0) { acc, r in
            r.duration <= 0 ? acc + r.deltaMoles : acc + r.deltaMoles * (1.0 - r.elapsed / r.duration)
        }
    }

    private func distribute(deltaMoles n: Double, species: GasSpecies?, placement: GasPlacement, cursorChamber: Int?,
                            duration: Double, vented: Bool = false) {
        var shares: [(Int, Double)] = []
        switch placement {
        case .nozzle:
            shares = [(nozzleChamber, 1.0)]
        case .cursor:
            shares = [(cursorChamber ?? nozzleChamber, 1.0)]
        case .uniform:
            let vTotal = chamberIndices.reduce(0.0) { $0 + balloon.regions[$1].standardVolume }
            shares = chamberIndices.map { ($0, balloon.regions[$0].standardVolume / max(vTotal, 1e-12)) }
        }
        for (ci, f) in shares {
            var r = GasRamp(deltaMoles: n * f, species: species, deltaLiquid: 0, duration: max(duration, 0), elapsed: 0)
            if vented { r.species = .liquidWater }  // 借用字段标记「向外放气带推力」；见advanceRamps
            ramps[ci].append(r)
        }
    }

    // MARK: - 每子步更新

    /// 每子步：斜坡 → 自动充气 → 漏气 → 过充恢复 → 喷射 → 腔间隐式流动 → 同步区域与喉道施加压差。
    /// 喷射与带推力的扣减把反向推力加到气嘴顶点的`externalForces`。
    public func update(dt: Double, env: GasEnvironment, settings: PhysicsSettings, tensionScale: Double, nozzleOpen: Bool) {
        let rt = env.rt
        var ventedMoles = 0.0  // 本子步从气嘴带推力排出的摩尔数
        // 1. 斜坡
        for ci in chamberIndices {
            if ramps[ci].isEmpty { continue }
            for k in 0..<ramps[ci].count {
                let f = ramps[ci][k].advance(dt)
                let r = ramps[ci][k]
                let dn = r.deltaMoles * f
                if dn > 0 {
                    mixtures[ci].add(species: r.species ?? .air, moles: dn)
                } else if dn < 0 {
                    let removed = -mixtures[ci].addProportionally(dn)
                    if r.species == .liquidWater { ventedMoles += removed }
                }
                if r.deltaLiquid != 0 {
                    mixtures[ci].liquidVolume = max(mixtures[ci].liquidVolume + r.deltaLiquid * f, 0)
                }
            }
            ramps[ci].removeAll { $0.isFinished }
        }
        // 2. 自动充气：到标准即停
        if autoInflateEnabled && env.pressure > 0 {
            let total = totalMoles
            if total < standardMoles {
                let rate = env.pressure * settings.autoInflateRate / rt
                let dn = min(rate * dt, standardMoles - total)
                let species = settings.ambientMedium.isLiquid ? GasSpecies.air : GasSpecies.air
                _ = species
                if settings.autoInflatePlacement == .uniform {
                    let vTotal = chamberIndices.reduce(0.0) { $0 + balloon.regions[$1].standardVolume }
                    for ci in chamberIndices {
                        mixtures[ci].add(species: autoInflateSpecies, moles: dn * balloon.regions[ci].standardVolume / max(vTotal, 1e-12))
                    }
                } else {
                    mixtures[nozzleChamber].add(species: autoInflateSpecies, moles: dn)
                }
            } else {
                autoInflateEnabled = false
            }
        }
        // 3. 漏气（按体积比例；气嘴漏气带推力）
        if settings.skinLeakEnabled && env.pressure > 0 {
            let rate = env.pressure * settings.skinLeakRate / rt
            let vols = chamberIndices.map { balloon.regions[$0].volume() }
            let vSum = vols.reduce(0.0, +)
            if vSum > 0 {
                for (k, ci) in chamberIndices.enumerated() {
                    mixtures[ci].addProportionally(-rate * dt * vols[k] / vSum)
                }
            }
        }
        if settings.nozzleLeakEnabled && env.pressure > 0 {
            let rate = env.pressure * settings.nozzleLeakRate / rt
            ventedMoles += -mixtures[nozzleChamber].addProportionally(-rate * dt)
        }
        // 4. 过充恢复
        if settings.overInflationRecoverySlider > 0 {
            let total = totalMoles
            if total > standardMoles {
                let r = settings.overInflationRecoverySlider / 100.0 * (maxMoles - standardMoles) / 0.2
                let dn = min(r * dt, total - standardMoles)
                if settings.overInflationRecoveryLocation == .nozzle {
                    ventedMoles += -mixtures[nozzleChamber].addProportionally(-dn)
                } else {
                    for ci in chamberIndices {
                        let n = mixtures[ci].totalMoles
                        if n > 0 { mixtures[ci].addProportionally(-dn * n / total) }
                    }
                }
            }
        }
        syncRegions()
        // 5. 腔平衡压差
        for ci in chamberIndices {
            let region = balloon.regions[ci]
            chamberPressures[ci] = region.equilibriumPressure(env: env, law: law, tensionScale: tensionScale)
        }
        // 6. 喷射（气嘴打开且所连腔有正压差）
        jet = .inactive
        if let nz = balloon.nozzle {
            let ci = nz.chamberIndex
            let dp = chamberPressures[ci]
            let mix = mixtures[ci]
            let pAbs = env.pressure + dp
            let lipMid = (balloon.positions[nz.lipA] + balloon.positions[nz.lipB]) * 0.5
            let knotMid = (balloon.positions[nz.knotA] + balloon.positions[nz.knotB]) * 0.5
            let axis = (lipMid - knotMid).normalized(or: Vector2(x: 0, y: -1))
            let lipWidth = balloon.positions[nz.lipA].distance(to: balloon.positions[nz.lipB])
            let nozzleDepth = balloon.regions[nz.regionIndex].depth()
            let orificeArea = Double.pi * lipWidth * nozzleDepth / 4.0
            let orificeDiameter = (4.0 * orificeArea / Double.pi).squareRoot()
            // 排出的是水还是气（设计5.2「液体沉底」的直接推论）：
            // 唇口在液面以下时出来的是水，在液面以上时出来的是气；腔里只有水时无条件出水。
            // 出水时驱动压差再加一段液柱静压ρ_liq·g·(h_液面 - h_唇口)：托里拆利口径的出口在唇口，不在液面。
            var dpDrive = dp
            var dischargesLiquid = false
            if mix.liquidVolume > 0 {
                if mix.totalMoles <= 0 { dischargesLiquid = true }
                let gMag = env.gravity.length
                if gMag > 0, let s = balloon.liquidSurface(region: balloon.regions[ci], gravity: env.gravity) {
                    let hLip = -lipMid.dot(env.gravity * (1.0 / gMag))
                    let head = PhysicsConstants.waterDensity * gMag * (s.level - hLip)
                    if head > 0 {
                        dischargesLiquid = true
                        dpDrive = dp + head
                    }
                }
            }
            if nozzleOpen && dpDrive > 0 && pAbs > 0 && (mix.totalMoles > 0 || mix.liquidVolume > 0) {
                let rhoIn: Double
                if !dischargesLiquid {
                    rhoIn = pAbs * mix.meanMolarMass / rt
                } else {
                    rhoIn = PhysicsConstants.waterDensity
                }
                let vJet = (2.0 * dpDrive / rhoIn).squareRoot()
                let exitArea = dischargesLiquid ? orificeArea * GasNetwork.liquidOrificeAreaScale : orificeArea
                let q = orificeDischargeCoefficient * exitArea * vJet
                var thrust = rhoIn * q * vJet
                if !dischargesLiquid {
                    let dn = min(q * pAbs / rt * dt, mix.totalMoles)
                    mixtures[ci].addProportionally(-dn)
                    thrust = dn / dt * mix.meanMolarMass * vJet
                } else {
                    let dv = min(q * dt, mix.liquidVolume)
                    mixtures[ci].liquidVolume -= dv
                    thrust = dv / dt * PhysicsConstants.waterDensity * vJet
                }
                jet = JetState(isActive: true, speed: vJet, flowRate: q, orificeDiameter: orificeDiameter, origin: lipMid, axis: axis)
                applyThrust(-thrust, axis: axis, nozzle: nz)
            }
            if ventedMoles > 0 && dp > 0 {
                // 带推力的扣减：F = ṅ·M·v_jet
                let rhoIn = pAbs * mix.meanMolarMass / rt
                let vJet = rhoIn > 0 ? (2.0 * dp / rhoIn).squareRoot() : 0
                applyThrust(-(ventedMoles / dt) * mix.meanMolarMass * vJet, axis: axis, nozzle: nz)
            }
            syncRegions()
        }
        // 6.5 腔间液体流动（重力驱动，见`transferLiquid`）
        if transferLiquid(dt: dt, env: env) { syncRegions() }
        // 7. 腔间隐式流动
        var gasChangedAfterReadout = false
        if !links.isEmpty {
            solveFlow(dt: dt, env: env, tensionScale: tensionScale)
            gasChangedAfterReadout = true
        }
        if jet.isActive || ventedMoles > 0 { gasChangedAfterReadout = true }
        syncRegions()
        // 8. 喉道施加压差 = 相邻腔平衡压差平均（气量在第5步读数后未变时复用读数，省一次A_eq二分）
        if gasChangedAfterReadout {
            for ci in chamberIndices {
                chamberPressures[ci] = balloon.regions[ci].equilibriumPressure(env: env, law: law, tensionScale: tensionScale)
            }
        }
        for (ti, throat) in balloon.regions.enumerated() where throat.isThroat {
            var sum = 0.0
            var count = 0
            for link in links where link.throat == ti {
                sum += chamberPressures[link.chamberA] + chamberPressures[link.chamberB]
                count += 2
            }
            if count == 0 {
                // 气嘴区等末端喉道：承受所连腔的压差
                if let nz = balloon.nozzle, nz.regionIndex == ti {
                    throat.imposedPressure = max(chamberPressures[nz.chamberIndex], 0)
                } else {
                    let tset = Set(throat.vertexIDs)
                    let touching = chamberIndices.filter { balloon.regions[$0].vertexIDs.contains { tset.contains($0) } }
                    if !touching.isEmpty {
                        throat.imposedPressure = max(touching.reduce(0.0) { $0 + chamberPressures[$1] } / Double(touching.count), 0)
                    }
                }
            } else {
                throat.imposedPressure = max(sum / Double(count), 0)
            }
        }
    }

    /// 自动充气的物种：用世界设定的「下一次充气气体」，由调用方设置。
    public var autoInflateSpecies: GasSpecies = .air

    /// 喷射反向推力按质量比例分摊到整只气球（等效于作用在气嘴、方向沿气嘴轴的体力）。
    /// 设计5.2写「施于气嘴顶点」，但4个气嘴顶点总质量约1 g，0.3 N的推力会让它们每子步获得米每秒级速度增量并被甩进主体；
    /// 推力方向经过气球中心附近，力矩本就很小，按质量分摊后加速度均匀且稳定。
    private func applyThrust(_ magnitude: Double, axis: Vector2, nozzle nz: NozzleDescriptor) {
        let total = balloon.totalMass
        if total <= 0 { return }
        for i in 0..<balloon.vertexCount {
            balloon.externalForces[i] += axis * (magnitude * balloon.masses[i] / total)
        }
    }

    /// 腔间液体流动：高腔的水经喉道流向低腔，速度按液面高度差的托里拆利口径v = √(2g·Δh)，
    /// 通道截面取喉道的水力宽度w = 2A_t/P_t与深度D_t折算的椭圆面积π·w·D_t/4（与喷口同一口径），
    /// 流量系数复用`orificeDischargeCoefficient`。喉道最低点高于上游液面时过不去（堰）。
    /// 返回是否真的转移过液体（调用方据此决定要不要`syncRegions`）。
    ///
    /// 每子步的转移量另夹两条：不超过上游液量的25%（排空末段不要一步抽干），
    /// 不超过下游腔按λ_max算的余量（否则液体把腔涨过极限面积，膜约束与面积约束互相拉扯）。
    @discardableResult
    func transferLiquid(dt: Double, env: GasEnvironment) -> Bool {
        if !GasNetwork.liquidFlowBetweenChambers || links.isEmpty { return false }
        let g = env.gravity.length
        if g <= 0 { return false }
        if !mixtures.contains(where: { $0.liquidVolume > 0 }) { return false }
        let down = env.gravity * (1.0 / g)
        var level = [Int: Double]()
        for ci in chamberIndices {
            let r = balloon.regions[ci]
            if let s = balloon.liquidSurface(region: r, down: down) {
                level[ci] = s.level
            } else {
                // 无液体的腔：液面记作腔内最低点，水可以流进来
                level[ci] = r.vertexIDs.map { -balloon.positions[$0].dot(down) }.min() ?? 0
            }
        }
        var moved = false
        for link in links {
            guard let la = level[link.chamberA], let lb = level[link.chamberB] else { continue }
            if la == lb { continue }
            let hi = la > lb ? link.chamberA : link.chamberB
            let lo = la > lb ? link.chamberB : link.chamberA
            let hiLevel = max(la, lb), loLevel = min(la, lb)
            if mixtures[hi].liquidVolume <= 0 { continue }
            var gap: Double
            var sill = -Double.infinity
            if let ti = link.throat {
                let t = balloon.regions[ti]
                let w = 2.0 * max(t.area, 0) / max(t.perimeter, 1e-9)
                gap = Double.pi * w * t.depth() / 4.0
                sill = t.vertexIDs.map { -balloon.positions[$0].dot(down) }.min() ?? -Double.infinity
            } else {
                // 直接相邻（无喉道）：按两腔较小的平均深度当通道深度，宽度取较小腔的水力宽度
                let ra = balloon.regions[link.chamberA], rb = balloon.regions[link.chamberB]
                let small = ra.area <= rb.area ? ra : rb
                let w = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
                gap = Double.pi * w * min(ra.meanDepth(), rb.meanDepth()) / 4.0
            }
            if gap <= 0 { continue }
            let head = hiLevel - max(loLevel, sill)
            if head <= 0 { continue }
            var dv = orificeDischargeCoefficient * gap * (2.0 * g * head).squareRoot() * dt
            dv = min(dv, 0.25 * mixtures[hi].liquidVolume)
            let rLo = balloon.regions[lo]
            let aMax = rLo.deflatedArea * law.lambdaMax * law.lambdaMax
            dv = min(dv, max(rLo.volume(area: aMax) - mixtures[lo].liquidVolume, 0))
            if dv <= 0 { continue }
            mixtures[hi].liquidVolume -= dv
            mixtures[lo].liquidVolume += dv
            moved = true
        }
        return moved
    }

    /// K×K线性化隐式流动（算法设计5.2，开发指引3.2第8条）：(I + dt·L·S)δn = -dt·L·Δp，L为导通率拉普拉斯。
    func solveFlow(dt: Double, env: GasEnvironment, tensionScale: Double) {
        let k = chamberIndices.count
        if k < 2 { return }
        var index = [Int: Int]()
        for (i, ci) in chamberIndices.enumerated() { index[ci] = i }
        var dp = [Double](repeating: 0, count: k)
        var sens = [Double](repeating: 0, count: k)
        for (i, ci) in chamberIndices.enumerated() {
            let region = balloon.regions[ci]
            let n = region.moles
            dp[i] = region.equilibriumPressure(moles: n, env: env, law: law, tensionScale: tensionScale)
            let eps = max(1e-3 * n, 1e-7)
            sens[i] = (region.equilibriumPressure(moles: n + eps, env: env, law: law, tensionScale: tensionScale) - dp[i]) / eps
            sens[i] = max(sens[i], 0)
        }
        // 导通率（含w³）
        var cond = [Double](repeating: 0, count: links.count)
        for (li, link) in links.enumerated() {
            var c = link.baseConductance
            if throatWidthDependence, let ti = link.throat {
                let throat = balloon.regions[ti]
                let ratio = max(throat.area, 1e-12) / max(throat.standardArea, 1e-12)
                c *= min(max(pow(ratio, 1.5), 0.01), 4.0)
            }
            cond[li] = c
        }
        // 组装M与rhs
        var m = [[Double]](repeating: [Double](repeating: 0, count: k), count: k)
        var rhs = [Double](repeating: 0, count: k)
        for i in 0..<k { m[i][i] = 1.0 }
        for (li, link) in links.enumerated() {
            let a = index[link.chamberA]!, b = index[link.chamberB]!
            let c = cond[li] * dt
            m[a][a] += c * sens[a]; m[a][b] -= c * sens[b]
            m[b][b] += c * sens[b]; m[b][a] -= c * sens[a]
            rhs[a] -= c * (dp[a] - dp[b])
            rhs[b] -= c * (dp[b] - dp[a])
        }
        guard var delta = GasNetwork.solveLinear(m, rhs) else { return }
        if GasNetwork.debugFlow {
            print("  flow dp=" + (0..<k).map { String(format: "%.0f", dp[$0]) }.joined(separator: ",")
                  + " sens=" + (0..<k).map { String(format: "%.3g", sens[$0]) }.joined(separator: ",")
                  + " delta=" + (0..<k).map { String(format: "%.3g", delta[$0]) }.joined(separator: ",")
                  + " n=" + chamberIndices.map { String(format: "%.3g", balloon.regions[$0].moles) }.joined(separator: ","))
        }
        // 保护：任一腔不能扣掉超过95%的气量，整体等比例缩小
        // 空腔本来就出不了气（逐连接的take会夹住），不能因为它出现在「要失去气体」的名单里就把整网流动清零：
        // 否则气嘴腔被放空后，邻腔的气再也流不进来，放气就此卡死（决策111）。
        var scale = 1.0
        for (i, ci) in chamberIndices.enumerated() where delta[i] < 0 {
            let n = balloon.regions[ci].moles
            if n <= 0 { continue }
            scale = min(scale, 0.95 * n / -delta[i])
        }
        if scale < 1.0 { for i in 0..<k { delta[i] *= scale } }
        // 按连接转移物种：f_ab = c·[(Δp_a + S_a δn_a) - (Δp_b + S_b δn_b)]
        for (li, link) in links.enumerated() {
            let a = index[link.chamberA]!, b = index[link.chamberB]!
            let c = cond[li] * dt
            var f = c * ((dp[a] + sens[a] * delta[a]) - (dp[b] + sens[b] * delta[b])) * scale
            if f > 0 {
                f = min(f, mixtures[link.chamberA].totalMoles)
                let taken = mixtures[link.chamberA].take(f)
                mixtures[link.chamberB].merge(taken)
            } else if f < 0 {
                let amount = min(-f, mixtures[link.chamberB].totalMoles)
                let taken = mixtures[link.chamberB].take(amount)
                mixtures[link.chamberA].merge(taken)
            }
        }
    }

    /// 部分主元高斯消元。
    static func solveLinear(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        let n = b.count
        var m = a
        var r = b
        for col in 0..<n {
            var pivot = col
            for row in (col + 1)..<n where abs(m[row][col]) > abs(m[pivot][col]) { pivot = row }
            if abs(m[pivot][col]) < 1e-300 { return nil }
            if pivot != col {
                m.swapAt(pivot, col)
                r.swapAt(pivot, col)
            }
            for row in (col + 1)..<n {
                let f = m[row][col] / m[col][col]
                if f == 0 { continue }
                for c in col..<n { m[row][c] -= f * m[col][c] }
                r[row] -= f * r[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            var s = r[i]
            for c in (i + 1)..<n { s -= m[i][c] * x[c] }
            x[i] = s / m[i][i]
        }
        return x
    }
}
