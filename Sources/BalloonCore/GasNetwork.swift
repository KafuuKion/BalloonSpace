import Foundation

/// Isolated, explicitly selected, nonpersistable empty-arrival experiments.
/// The default preserves the current selected-reference dynamics and ledger.
public enum SelectedDryEmptyExperimentPolicy: String, Sendable {
    case current, completionOnly, completionInstantaneous, completionQuintic, completionCombined
    var completesEmpty: Bool { self != .current }
    var instantaneousEmpty: Bool { self == .completionInstantaneous || self == .completionCombined }
    var quinticEmpty: Bool { self == .completionQuintic || self == .completionCombined }
    var identity: String { "selected-empty-arrival-ablation-v1/" + rawValue + (quinticEmpty ? "/quintic-compensated-command-time-v1" : "") }
}


/// Diagnostic command-local opt-in; default callers retain their exact schedule.
/// Not a production policy or physical-admission certificate.
public enum SelectedDryPresetInflationExperimentPolicy: String, Sendable {
    case current, quinticCompensatedFromEmpty
    public var identity: String { "selected-preset-inflation-experiment-v1/" + rawValue }
}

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
    public var meanMolarMass: Double { meanMolarMass(using: GasSpecies.slotMolarMass) }

    func meanMolarMass(using mm: [Double]) -> Double {
        let n = totalMoles
        if n <= 0 { return PhysicsConstants.molarMassAir }
        var m = 0.0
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
        add(species: species, moles: n, using: nil)
    }

    mutating func add(species: GasSpecies, moles n: Double, using catalog: WorldGasCatalog?) {
        if species.isLiquid { return }
        if let i = catalog == nil ? GasMixture.index(of: species) : catalog?.index(of: species) {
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
        replace(with: species, currentGasVolume: currentGasVolume, env: env, using: nil)
    }

    mutating func replace(with species: GasSpecies, currentGasVolume: Double, env: GasEnvironment, using catalog: WorldGasCatalog?) {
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
        add(species: species, moles: total, using: catalog)
    }
}

/// 一段气量线性斜坡：`delta`在`duration`秒内均匀加到腔里（`duration`为0时一步到位）。
struct GasRamp: Equatable, Codable {
    var deltaMoles: Double
    var species: GasSpecies?
    var deltaLiquid: Double
    var duration: Double
    var elapsed: Double
    /// 这一段是「气嘴向外放」（带推力）还是「凭空移除」。
    ///
    /// 原来借`species = .liquidWater`当标记。加入真正的液体斜坡之后，那个借用无法和
    /// 「一段真的在减水的斜坡」区分开，所以改成独立字段。
    var vented: Bool = false
    /// 完全放气的液体段：按剩余时长把**当前**水量匀速排到0，而不是照命令时刻的存量固定扣。
    ///
    /// 排空期间`transferLiquid`还在按重力把水从高腔搬到低腔。固定扣减会让接收方多出来的那部分
    /// 没人负责，最后剩一腔残水（donut实测残留0.40 L量级）。
    var drainsLiquidToEmpty: Bool = false
    enum Origin: String, Codable { case explicitUserCommand, restoredArchive, explicitWetCapacityPreset }
    var origin: Origin = .explicitUserCommand
    // Selected dry explicit zero command only; never inferred from small stock.
    var selectedDryEmptyGoal: UUID? = nil
    var selectedDryQuinticArrival = false
    // An explicit dry return owns its scheduled removal until it completes.
    // Optional so older in-flight checkpoint ramps still decode.
    var isStandardReturn: Bool? = nil
    // Tagged command time only. Never an inventory threshold or pressure waiver.
    var selectedDryElapsedCompensation = 0.0
    // Old mixed checkpoints omit this marker. A prepared ramp keeps its
    // accumulator even if a later user cadence differs from its first step.
    var sharedWetInputClockPrepared: Bool? = nil
    /// Empty-end time profile (BS_KNOBS emptyease); nil keeps the ramp's own profile.
    /// Optional so older checkpoints decode and ramps without it encode unchanged.
    var emptyEnd: EmptyEndProfile? = nil
    /// Profile of a drain-to-empty ramp in a chamber whose water alone sets the shape
    /// (GasNetwork.liquidDrainProfile); nil keeps the drain uniform over the remaining time.
    var liquidEmptyEnd: EmptyEndProfile? = nil

    /// Fraction of `deltaMoles` not yet applied at normalized time u (0...1).
    func remainingFraction(_ u: Double) -> Double {
        if let p = emptyEnd { return p.remaining(u, delta: deltaMoles) }
        return selectedDryQuinticArrival ? Self.quinticRemaining(u) : 1 - u
    }

    /// 推进dt，返回本步应施加的份额比例。
    mutating func advance(_ dt: Double, compensatedLinearTime: Bool = false) -> Double {
        if duration <= 0 {
            elapsed = 0
            duration = 0
            return 1.0
        }
        let before = elapsed
        if selectedDryQuinticArrival || compensatedLinearTime {
            // Accumulate command time with compensated binary64 summation.
            // The scheduled event occurs when its rounded accumulated time
            // reaches duration; actual remaining species are removed by the
            // existing completion ledger, never by a small-inventory test.
            let increment = dt - selectedDryElapsedCompensation
            let sum = elapsed + increment
            selectedDryElapsedCompensation = (sum - elapsed) - increment
            elapsed = min(sum, duration)
            if elapsed >= duration { selectedDryElapsedCompensation = 0 }
            if let p = emptyEnd {
                return p.remaining(before / duration, delta: deltaMoles) - p.remaining(elapsed / duration, delta: deltaMoles)
            }
            return selectedDryQuinticArrival
                ? Self.quinticRemaining(before / duration) - Self.quinticRemaining(elapsed / duration)
                : (elapsed-before)/duration
        }
        elapsed = min(elapsed + dt, duration)
        if let p = emptyEnd {
            return p.remaining(before / duration, delta: deltaMoles) - p.remaining(elapsed / duration, delta: deltaMoles)
        }
        return (elapsed - before) / duration
    }

    var wasPlainLegacyUserWaterRamp: Bool {
        origin == .explicitUserCommand && !vented && !drainsLiquidToEmpty &&
            selectedDryEmptyGoal == nil && !selectedDryQuinticArrival
    }

    /// Reproduce the previous binary64 clock at a supported cadence.
    func verifiedLegacySharedWetInputClock(atTerminal: Bool) -> Double? {
        guard sharedWetInputClockPrepared == nil, selectedDryElapsedCompensation == 0,
              deltaLiquid > 0, elapsed > 0, elapsed < duration else { return nil }
        var proof: Double?
        for dt in [1.0 / 240, 1.0 / 120, 1.0 / 60] {
            let steps = (elapsed / dt).rounded()
            guard (1...240).contains(steps) else { continue }
            var legacy = self
            legacy.elapsed = 0
            var compensated = legacy
            for _ in 0..<Int(steps) {
                _ = legacy.advance(dt)
                _ = compensated.advance(dt, compensatedLinearTime: true)
            }
            guard legacy.elapsed == elapsed else { continue }
            if atTerminal && !compensated.isFinished { return nil }
            guard compensated.isFinished == atTerminal else { continue }
            let residual = (elapsed - compensated.elapsed) + compensated.selectedDryElapsedCompensation
            if let proof, proof != residual { return nil }
            proof = residual
        }
        return proof
    }

    /// Change the timer only for the still-funded water command.
    mutating func recoverLegacySharedWetInputClock(stock: LiquidInventory) throws {
        guard let proof = verifiedLegacySharedWetInputClock(atTerminal: false),
              try stock.hasSingleWaterReservation(within: deltaLiquid) else { return }
        selectedDryElapsedCompensation = proof
        sharedWetInputClockPrepared = true
    }

    static func quinticRemaining(_ u: Double) -> Double {
        guard u.isFinite, u >= 0, u <= 1 else { return .nan }
        if u == 0 { return 1 }
        if u == 1 { return 0 }
        // Evaluate from the nearer endpoint. Endpoints are command times, not stock thresholds.
        if u <= 0.5 { return 1 - u*u*u*(10 + u*(-15 + 6*u)) }
        let v = 1-u
        return v*v*v*(10 + v*(-15 + 6*v))
    }

    var isFinished: Bool { duration <= 0 || elapsed >= duration }

    /// Share of the current liquid a profiled drain-to-empty step removes, from time
    /// fraction `u0` to the ramp's current time; nil without a liquid profile.
    func liquidDrainTake(from u0: Double) -> Double? {
        guard let p = liquidEmptyEnd, duration > 0 else { return nil }
        let u1 = min(elapsed / duration, 1)
        let before = p.remaining(u0, delta: -p.start), after = p.remaining(u1, delta: -p.start)
        guard before > 0 else { return 1 }
        return min(max(1 - after / before, 0), 1)
    }

    /// 已生效的份额（duration为0的一次性斜坡在施加前记作0）。
    var progress: Double {
        if duration <= 0 { return 0 }
        let u = min(elapsed / duration, 1.0)
        if let p = emptyEnd { return 1 - p.remaining(u, delta: deltaMoles) }
        return selectedDryQuinticArrival ? 1-Self.quinticRemaining(u) : u
    }
}

/// Time profile of a gas ramp near the empty end (Q20/Q21, "no visible snaps").
///
/// A 2D outline's enclosed area grows with the 2/3 power of the gas it holds
/// (V ∝ (A - A_deflated)^1.5, `targetVolume`), and out of the crumpled empty shape
/// the outline moves further per unit of area than near the standard shape; measured
/// over all families, the outline's displacement from the empty shape grows close to
/// the square root of the stock. A ramp linear in moles therefore moves the outline
/// faster and faster as it approaches zero and stops it abruptly at the empty shape
/// (deflating), or throws it out of the empty shape in its first frame (inflating).
///
/// The ramp is instead scheduled along the visible coordinate c(x), x = stock / standard
/// stock of the chamber: c = √x up to the standard amount, continued linearly with the
/// same slope above it (c = (1 + x) / 2), so ramps that stay at or above standard keep
/// their linear schedule. c moves from its start to its end value with a smoothstep in
/// time, weighted by how far the ramp reaches into the crumpled range
/// (w = 1 - c_low / min(c_high, 1): 1 for a ramp from or to empty, about 0 for a small
/// puff near standard). The gas transferred is exactly `deltaMoles`; only its timing
/// within the same duration changes.
struct EmptyEndProfile: Equatable, Codable {
    /// Chamber stock when the ramp was made (actual plus the other queued ramps), mol.
    var start: Double
    /// Chamber standard stock, mol.
    var knee: Double
    /// Smoothstep weight (0 linear in c, 1 full smoothstep).
    var weight: Double

    static func c(_ x: Double) -> Double { x <= 1 ? x.squareRoot() : 0.5 * (1 + x) }
    static func cInverse(_ c: Double) -> Double { c <= 1 ? c * c : 2 * c - 1 }

    init?(start: Double, delta: Double, knee: Double, mode: Int) {
        guard mode > 0, start.isFinite, start >= 0, delta.isFinite, delta != 0, knee.isFinite, knee > 0 else { return nil }
        let end = max(start + delta, 0)
        let lo = min(start, end), hi = max(start, end)
        // At or above standard the schedule stays linear (the old ramp, unchanged).
        guard lo < knee, hi > lo else { return nil }
        if mode == 1 && lo > 0 { return nil }
        let cLo = Self.c(lo / knee), cHi = Self.c(hi / knee)
        let w = 1 - cLo / min(cHi, 1)
        guard w.isFinite else { return nil }
        self.start = start; self.knee = knee; self.weight = min(max(w, 0), 1)
    }

    func remaining(_ u: Double, delta: Double) -> Double {
        guard u.isFinite else { return .nan }
        if u <= 0 { return 1 }
        if u >= 1 { return 0 }
        let end = max(start + delta, 0)
        let ca = Self.c(start / knee), cb = Self.c(end / knee)
        let e = u + weight * (u * u * (3 - 2 * u) - u)
        let n = knee * Self.cInverse(ca + (cb - ca) * e)
        let done = (n - start) / delta
        guard done.isFinite else { return 1 - u }
        return min(max(1 - done, 0), 1)
    }
}

/// 喷流状态（供世界对他球施加喷流阻力，5.2）。
public struct JetState: Equatable, Codable, Sendable {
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
    public struct Link: Equatable, Codable, Sendable {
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
    private let constructionRegionInputs: [OwnedSolverRegionInput]
    private var ownedGasFailure: Error?
    private enum OwnedGasFailure: Error {
        case unsupported(String), invalidInventory, invalidIndex
    }
    private var isOwned: Bool { balloon.runtimeBackend == .ownedProduction }
    private var allowsOwnedEmpty: Bool { isOwned && balloon.ownedDryCyclePolicy.allowsEmpty }
    private func latchOwnedGasFailure(_ error: Error) {
        if ownedGasFailure == nil { ownedGasFailure=error }
        if selectedDryMutationFailure == nil { selectedDryMutationFailure=error }
    }
    private func requireOwnedDryScope() throws {
        guard isOwned else { return }
        if let failure=ownedGasFailure { throw failure }
        _ = try balloon.solverRegionInputs() // actual parent scope/reentry gate
        guard hasSelectedDryGasReference, chamberIndices.count == 1, links.isEmpty else {
            throw OwnedGasFailure.unsupported("owned gas topology")
        }
        try validateOwnedInventory(mixtures)
    }
    private func validateOwnedInventory(_ values: [GasMixture]) throws {
        guard values.count == constructionRegionInputs.count,
              values.allSatisfy({$0.liquidVolume == 0 && $0.moles.allSatisfy({$0.isFinite && $0 >= 0})}),
              chamberIndices.allSatisfy({values[$0].totalMoles.isFinite && (values[$0].totalMoles > 0 || (allowsOwnedEmpty && values[$0].totalMoles == 0))}),
              constructionRegionInputs.indices.allSatisfy({
                  !constructionRegionInputs[$0].isThroat || values[$0].totalMoles == 0
              }) else { throw OwnedGasFailure.invalidInventory }
    }
    private func requireReferenceOperation(_ operation: String) throws {
        guard !isOwned else { throw OwnedGasFailure.unsupported(operation) }
    }
    private func regionStandardVolume(at index: Int) -> Double {
        do { return try balloon.legacyRegionReferences()[index].standardVolume }
        catch { latchOwnedGasFailure(error); return .nan }
    }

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
    // Preset semantics are independent of the selected geometry backend.
    private let legacyPresetVolumes: (standard:[Double],maximum:[Double])?
    var preservesOrdinaryPresetCalibration: Bool { legacyPresetVolumes != nil }
    /// 导通率是否随喉道宽度w³变化（参考试验B用常数导通率，对照时关闭）。
    private var storedThroatWidthDependence=true
    public var throatWidthDependence: Bool {
        get { storedThroatWidthDependence }
        set {
            if isOwned {
                do { try requireOwnedDryScope(); try balloon.beginOwnedGasCommandMutation() }
                catch { latchOwnedGasFailure(error); return }
            }
            storedThroatWidthDependence=newValue
        }
    }
    /// 自动充气开关（命令`autoInflate`）。
    private var storedAutoInflateEnabled=false
    public var autoInflateEnabled: Bool {
        get { storedAutoInflateEnabled }
        set {
            if isOwned {
                do { try requireOwnedDryScope(); try balloon.beginOwnedGasCommandMutation() }
                catch { latchOwnedGasFailure(error); return }
            }
            storedAutoInflateEnabled=newValue
            if newValue { supersedeSelectedDryEmptyGoal() }
        }
    }
    /// 喷口流量系数Cd_orifice。
    private var storedOrificeDischargeCoefficient=0.6
    public var orificeDischargeCoefficient: Double {
        get { storedOrificeDischargeCoefficient }
        set {
            if isOwned {
                do {
                    try requireOwnedDryScope()
                    guard newValue.isFinite, newValue >= 0 else {
                        throw OwnedGasFailure.invalidInventory
                    }
                    try balloon.beginOwnedGasCommandMutation()
                } catch { latchOwnedGasFailure(error); return }
            }
            storedOrificeDischargeCoefficient=newValue
        }
    }
    /// Empty-end gas ramp profile (BS_KNOBS emptyease, `EmptyEndProfile`): 0 off (each ramp
    /// linear in moles, or the quintic of a preset from empty), 1 only ramps that start
    /// from or end at zero stock, 2 every timed dry gas ramp reaching below the standard amount.
    /// Default 2 (AE 2026-12-04: deflate-to-empty max per-frame outline move 24-35 mm -> 9-12 mm,
    /// frame-to-frame change 14-18 mm -> 2-4 mm over all seven families; gas totals unchanged).
    public static var emptyEndProfileMode = 2
    /// Visible-size speed bound of gas-adding dry ramps near the empty end (BS_KNOBS evspeed),
    /// m/s of sqrt(cavity area); 0 is off (0.4 default since Dec 2026). Below standard the cavity area grows as
    /// A_deflated + (A_standard - A_deflated) * (n / n_standard)^(2/3), so a fixed gas amount
    /// moves the outline farthest from empty: the first 0.1 s puff from empty takes sqrt(A)
    /// 71 -> 121 mm (the second 121 -> 142 mm) and every outline vertex moves with it
    /// (per-frame vertex move ~ 1.0 x the per-frame change of sqrt(A); 10.7-14.6 mm over the
    /// seven families, the authored-path goal itself, local fill or not). A ramp whose
    /// empty-end profile would move sqrt(A) faster than this at its peak is lengthened until it
    /// does not; gas amount and profile shape unchanged, ramps that stay slow keep their time.
    public static var emptyEndVisibleSpeed = 0.4
    /// Which gas-adding ramps the bound applies to: 1 single puffs (and cursor/nozzle puffs),
    /// 2 also the standard/MAX presets (default since Dec 2026). Gas removal is never lengthened (its speed is the
    /// nozzle flux's, user 2026-12-04).
    public static var emptyEndVisibleSpeedScope = 2
    enum EmptyEndBound { case none, puff, preset }

    /// Deflated and standard cavity area of chamber `ci` (the visible-size law), nil if unknown
    /// or if the shape is frozen (softness 0: the gas changes only mass and pressure).
    private func visibleAreaLaw(chamber ci: Int) -> (deflated: Double, standard: Double)? {
        if isOwned {
            guard constructionRegionInputs.indices.contains(ci) else { return nil }
            let r = constructionRegionInputs[ci]
            return (r.deflatedArea, r.standardArea)
        }
        guard let regions = try? balloon.legacyRegionReferences(), regions.indices.contains(ci),
              regions[ci].frozenArea == nil else { return nil }
        let region = regions[ci]
        if let b = region.selectedDryBinding { return (b.evaluator.deflatedArea.midpoint, b.evaluator.normalArea.midpoint) }
        return (region.deflatedArea, region.deflatedArea * region.lambdaStd * region.lambdaStd)
    }

    /// Empty-end profile of a drain to empty in a chamber that holds only water. The water
    /// then sets the shape alone, on the same visible-size law as gas (the pure-water cavity
    /// holds V ∝ (A - A_deflated)^1.5), so a drain uniform in volume moves the outline faster
    /// and faster toward empty and stops it in the last frame, as a linear gas ramp did. It is
    /// scheduled like a dry gas ramp to empty (`EmptyEndProfile`, x = water / standard volume
    /// of the chamber); the water removed and the duration are unchanged. A chamber with gas
    /// keeps the uniform drain, as its gas keeps its own schedule (`profileNewDryRamps`).
    private func liquidDrainProfile(chamber ci: Int, water: Double) -> EmptyEndProfile? {
        let mode = Self.emptyEndProfileMode
        guard mode > 0, water > 0, mixtures.indices.contains(ci), mixtures[ci].totalMoles == 0,
              !ramps[ci].contains(where: { $0.deltaMoles > 0 }) else { return nil }
        return EmptyEndProfile(start: water, delta: -water, knee: regionStandardVolume(at: ci), mode: mode)
    }

    /// Attach the empty-end profile to the dry gas ramps appended to chamber `ci` from
    /// index `first` on. The start stock is the chamber's actual stock plus what its
    /// older queued ramps still bring. `bound` names the kind of ramp for `emptyEndVisibleSpeed`.
    private func profileNewDryRamps(chamber ci: Int, from first: Int, bound: EmptyEndBound = .none) {
        let mode = Self.emptyEndProfileMode
        // Gas alone sets the shape only in a dry chamber; liquid keeps its own schedule.
        guard mode > 0, ramps.indices.contains(ci), first < ramps[ci].count,
              standardMolesPerChamber.indices.contains(ci), mixtures.indices.contains(ci),
              mixtures[ci].liquidVolume == 0, pendingLiquid(chamber: ci) == 0 else { return }
        let knee = standardMolesPerChamber[ci]
        var older = 0.0
        for k in 0..<first { older += ramps[ci][k].deltaMoles * (ramps[ci][k].duration <= 0 ? 1 : ramps[ci][k].remainingFraction(min(ramps[ci][k].elapsed / ramps[ci][k].duration, 1))) }
        var start = mixtures[ci].totalMoles + older
        let speed = Self.emptyEndVisibleSpeed
        let bounded = speed > 0 && (bound == .puff || (bound == .preset && Self.emptyEndVisibleSpeedScope >= 2))
        let law = bounded ? visibleAreaLaw(chamber: ci) : nil
        for k in first..<ramps[ci].count {
            let r = ramps[ci][k]
            guard r.emptyEnd == nil, r.deltaLiquid == 0, !r.drainsLiquidToEmpty, r.duration > 0 else { continue }
            let s = max(start, 0)
            ramps[ci][k].emptyEnd = EmptyEndProfile(start: s, delta: r.deltaMoles, knee: knee, mode: mode)
            start += r.deltaMoles
            if let law, let p = ramps[ci][k].emptyEnd, r.deltaMoles > 0, r.elapsed == 0, knee > 0,
               law.deflated > 0, law.standard > law.deflated {
                // Peak rate of sqrt(A) over the normalized ramp time (m per unit time fraction),
                // counted below standard only (above it the area follows the MAX path, slowly).
                func size(_ n: Double) -> Double {
                    (law.deflated + (law.standard - law.deflated) * Foundation.pow(min(max(n, 0), knee) / knee, 2.0 / 3.0)).squareRoot()
                }
                let samples = 96
                var last = size(s), peak = 0.0
                for i in 1...samples {
                    let u = Double(i) / Double(samples)
                    let now = size(s + r.deltaMoles * (1 - p.remaining(u, delta: r.deltaMoles)))
                    peak = max(peak, (now - last) * Double(samples)); last = now
                }
                let needed = peak / speed
                if needed.isFinite && needed > r.duration { ramps[ci][k].duration = needed }
            }
        }
    }

    /// 上一子步各腔的平衡压差（读数缓存）。
    public private(set) var chamberPressures: [Double]
    /// 最近一次喷流状态。
    public private(set) var jet: JetState = .inactive
    private var ramps: [[GasRamp]]

    enum SelectedDryFailure: Error { case unsupportedLiquid, invalidInventory, persistenceUnsupported }
    private var selectedDryMutationFailure: Error?
    private var currentSelectedDryEmptyGoal: UUID?
    private var selectedDryEmptyScheduledRemoval: [Int:Double] = [:]
    struct SelectedDryEmptyCompletion: Codable {
        let goal: UUID
        let chamber: Int
        let speciesBeforeRemainderRemoval: [Double]
        let speciesAfterRemainderRemoval: [Double]
        let returnedRemainderRemoval: Double
        let returnedScheduledRemoval: Double
    }
    private(set) var selectedDryLastEmptyCompletions: [SelectedDryEmptyCompletion] = []
    private var selectedDryEmptySettlingAuthorized = false
    private func supersedeSelectedDryEmptyGoal() {
        selectedDryEmptySettlingAuthorized = false
        if hasSelectedDryGasReference { currentSelectedDryEmptyGoal = nil }
    }

    var hasSelectedDryGasReference: Bool {
        if isOwned { return balloon.hasSelectedDryGasReference }
        do { return try balloon.legacyRegionReferences().contains { $0.hasSelectedDryGasReference } }
        catch { latchOwnedGasFailure(error); return false }
    }
    func checkSelectedDryAdmission() throws {
        if let failure=ownedGasFailure { throw failure }
        if !isOwned, let wet=try balloon.legacyRegionReferences().compactMap({$0.selectedWetCavity}).first {
            if let failure=selectedDryMutationFailure {throw failure}
            try checkSharedWetReference(wet)
            return
        }

        if isOwned { try requireOwnedDryScope() }
        guard hasSelectedDryGasReference else { return }
        if let failure = selectedDryMutationFailure { throw failure }
        guard !autoInflateSpecies.isLiquid,
              mixtures.allSatisfy({ $0.liquidVolume == 0 && $0.totalMoles.isFinite && $0.moles.allSatisfy { $0.isFinite && $0 >= 0 } }),
              totalMoles.isFinite, pendingMoles.isFinite,
              (try balloon.solverRegionInputs()).allSatisfy({ $0.liquidVolume == 0 }),
              ramps.allSatisfy({ $0.allSatisfy { $0.deltaLiquid == 0 && !$0.drainsLiquidToEmpty && !($0.species?.isLiquid ?? false)
                  && $0.deltaMoles.isFinite && $0.duration.isFinite && $0.duration >= 0
                  && $0.elapsed.isFinite && $0.elapsed >= 0 && ($0.duration == 0 || $0.elapsed <= $0.duration) } }) else {
            throw SelectedDryFailure.unsupportedLiquid
        }
    }
    private func refuseSelectedDryLiquid(_ invalid: Bool) -> Bool {
        guard hasSelectedDryGasReference && invalid else { return false }
        selectedDryMutationFailure = SelectedDryFailure.unsupportedLiquid
        return true
    }
    private func prepareSelectedDryGeometry() throws {
        if isOwned {
            try balloon.refreshOwnedRegionGeometry(indices:Array(constructionRegionInputs.indices),
                kind:.selectedDryTrial(provisional:true))
        } else {
            for region in try balloon.legacyRegionReferences() where region.hasSelectedDryGasReference {
                try region.prepareSelectedDryGeometry(points:balloon.solverPositions,provisional:true)
            }
        }
    }

    public var standardMoles: Double { standardMolesPerChamber.reduce(0.0, +) }
    public var maxMoles: Double { maxMolesPerChamber.reduce(0.0, +) }
    public var totalMoles: Double { mixtures.reduce(0.0) { $0 + $1.totalMoles } }
    public var totalLiquidVolume: Double { mixtures.reduce(0.0) { $0 + $1.liquidVolume } }
    /// 各腔标准形态体积之和，m³。液体按体积记账（Q8），「空了没有」的判据要用它而不是标准气量。
    public var standardVolume: Double { chamberIndices.reduce(0.0) { $0 + regionStandardVolume(at:$1) } }

    /// 主内容物（按总摩尔数）。
    public var dominantSpecies: GasSpecies {
        var sum = GasMixture()
        for m in mixtures { sum.merge(m) }
        guard let speciesCatalog, sum.totalMoles > 0 else { return sum.dominantSpecies }
        let best = sum.moles.indices.max { sum.moles[$0] < sum.moles[$1] }
        return best.map { speciesCatalog.slots[$0] } ?? .air
    }

    /// 这只气球里当前真正存在的内容物，按槽位顺序（IF-5）。
    /// 设置页据此禁止删除还被用着的自定义气体——主内容物不够用，混气时少数派也要算在内。
    public var speciesInUse: [GasSpecies] {
        var sum = GasMixture()
        for m in mixtures { sum.merge(m) }
        let slots = activeGasSlots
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
    public convenience init(balloon: SoftBalloon, law: LatexLaw = .calibrated, links: [Link]? = nil, conductanceScale: Double = 1.0,
                initialSpecies: GasSpecies = .air, initialFill: Double = 1.0) throws {
        guard balloon.runtimeBackend == .reference else {
            throw OwnedGasFailure.unsupported("owned gas requires checked selected-reference construction")
        }
        try self.init(balloon: balloon, law: law, links: links, conductanceScale: conductanceScale,
                  initialSpecies: initialSpecies, initialFill: initialFill, calibration: .required, stocks: nil)
    }

    // A shape-checked numerical inventory payload, not an identity authenticator.
    // The installation owner supplies these from the selected canonical reference
    // under an explicitly reviewed interval-to-Double precision policy.
    struct ConstructionStocks {
        let standard: [Double]
        let maximum: [Double]
        var legacyVolumes: (standard:[Double],maximum:[Double])? = nil
        func validate(for balloon: SoftBalloon) throws {
            let regions = try balloon.solverRegionInputs()
            guard standard.count == regions.count, maximum.count == regions.count else {
                throw ConstructionFailure.invalidStocks
            }
            if let v=legacyVolumes {
                guard v.standard.count == regions.count, v.maximum.count == regions.count else {throw ConstructionFailure.invalidStocks}
                for i in regions.indices {
                    guard v.standard[i].isFinite, v.maximum[i].isFinite,
                          regions[i].isThroat ? (v.standard[i] == 0 && v.maximum[i] == 0)
                            : (v.standard[i] > 0 && v.maximum[i] >= v.standard[i]) else {throw ConstructionFailure.invalidStocks}
                }
            }
            for i in regions.indices {
                guard standard[i].isFinite, maximum[i].isFinite,
                      regions[i].isThroat ? (standard[i] == 0 && maximum[i] == 0)
                        : (standard[i] > 0 && maximum[i] >= standard[i]) else {
                    throw ConstructionFailure.invalidStocks
                }
            }
        }
    }
    enum ConstructionFailure: Error { case invalidStocks, invalidInitialInventory }
    enum ReferenceConstructionStage { case geometryCalibrated, referenceInstalled, inventoryInitialized, preparedBeforeSeal }

    // Dormant, unpublished dry birth only. Failure does not roll back calibration
    // or installation: the caller must discard the entire unpublished body.
    // Observers receive no fabricated network before inventory initialization.
    static func makeAfterReferenceInstallation(
        balloon: SoftBalloon, law: LatexLaw = .calibrated, links: [Link]? = nil,
        conductanceScale: Double = 1.0, initialSpecies: GasSpecies = .air,
        initialFill: Double = 1.0,
        preserveOrdinaryPresetCalibration: Bool = false,
        prepareAfterInventory: (SoftBalloon, GasNetwork) throws -> Void,
        observer: ((ReferenceConstructionStage, SoftBalloon, GasNetwork?) throws -> Void)? = nil,
        installReference: (SoftBalloon) throws -> ConstructionStocks
    ) throws -> GasNetwork {
        if balloon.runtimeBackend == .ownedProduction {
            guard initialFill.isFinite, (initialFill > 0 || (balloon.ownedDryCyclePolicy.allowsEmpty && initialFill == 0)), !initialSpecies.isLiquid,
                  links?.isEmpty ?? true else {
                throw OwnedGasFailure.unsupported("owned zero/liquid/shared-link construction")
            }
        }
        guard !initialSpecies.isLiquid, initialFill.isFinite, initialFill >= 0 else {
            throw ConstructionFailure.invalidInitialInventory
        }
        try calibrateConstructionGeometry(balloon: balloon, law: law)
        try observer?(.geometryCalibrated, balloon, nil)
        // Capture the ordinary calibrated values before installing selected bindings;
        // Region's legacy equilibrium law must never be evaluated after that switch.
        let ordinaryStocks: ConstructionStocks?
        if preserveOrdinaryPresetCalibration {
            let regions=try balloon.legacyRegionReferences()
            var standard=[Double](repeating:0,count:regions.count), maximum=standard
            var standardVolume=standard, maximumVolume=standard
            for i in regions.indices where !regions[i].isThroat {
                let r=regions[i], maxLambda=r.maxLambdaFraction*law.lambdaMax
                standard[i]=r.molesForEquilibrium(atLambda:r.lambdaStd,env:.standardAir,law:law)
                maximum[i]=r.molesForEquilibrium(atLambda:maxLambda,env:.standardAir,law:law)
                standardVolume[i]=r.unpressedVolume(area:r.deflatedArea*r.lambdaStd*r.lambdaStd)
                maximumVolume[i]=r.unpressedVolume(area:r.deflatedArea*maxLambda*maxLambda)
            }
            ordinaryStocks=ConstructionStocks(standard:standard,maximum:maximum,
                legacyVolumes:(standardVolume,maximumVolume))
        } else {ordinaryStocks=nil}
        let referenceStocks = try installReference(balloon)
        let stocks = ordinaryStocks ?? referenceStocks
        try stocks.validate(for: balloon)
        guard stocks.standard.allSatisfy({ ($0 * initialFill).isFinite }) else {
            throw ConstructionFailure.invalidInitialInventory
        }
        try observer?(.referenceInstalled, balloon, nil)
        let gas = try GasNetwork(balloon: balloon, law: law, links: links,
                             conductanceScale: conductanceScale, initialSpecies: initialSpecies,
                             initialFill: initialFill, calibration: .completed, stocks: stocks)
        try observer?(.inventoryInitialized, balloon, gas)
        // Material installation may have refreshed masses before gas existed.
        // Rebuild owner targets/stiffness/masses with real inventory and controls.
        try prepareAfterInventory(balloon, gas)
        try observer?(.preparedBeforeSeal, balloon, gas)
        return gas
    }

    private enum ConstructionCalibration { case required, completed }

    private init(balloon: SoftBalloon, law: LatexLaw, links: [Link]?, conductanceScale: Double,
                 initialSpecies: GasSpecies, initialFill: Double, calibration: ConstructionCalibration, stocks: ConstructionStocks?) throws {
        self.balloon = balloon
        self.law = law
        self.legacyPresetVolumes = stocks?.legacyVolumes
        if case .required = calibration {
            try Self.calibrateConstructionGeometry(balloon: balloon, law: law)
        }
        let regions = try balloon.solverRegionInputs()
        constructionRegionInputs=regions
        chamberIndices = regions.indices.filter { !regions[$0].isThroat }
        let rt = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
        // 标准与极限气量按各腔自身几何自洽定义：n_std使A_eq = A_std（λ = λ_std），n_max对应λ = 0.985λ_max（与默认值推导同口径）。
        // 圆形腔退化为球形公式；非圆腔与管状扇区（ℓ/A更大）由此得到与自身形态一致的气量，否则标准形态一开始就不平衡。
        let stdEnv = GasEnvironment.standardAir
        var nStd = [Double](repeating: 0, count: regions.count)
        var nMax = [Double](repeating: 0, count: regions.count)
        if let stocks {
            nStd = stocks.standard
            nMax = stocks.maximum
        } else {
            let legacy=try balloon.legacyRegionReferences()
            for ci in chamberIndices {
                nStd[ci] = legacy[ci].molesForEquilibrium(atLambda: legacy[ci].lambdaStd, env: stdEnv, law: law)
                nMax[ci] = legacy[ci].molesForEquilibrium(atLambda: legacy[ci].maxLambdaFraction * law.lambdaMax, env: stdEnv, law: law)
            }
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
        if isOwned {
            guard hasSelectedDryGasReference, chamberIndices.count == 1, self.links.isEmpty else {
                throw OwnedGasFailure.unsupported("owned construction topology")
            }
            try validateOwnedInventory(mixtures)
        }
        try syncRegionsChecked()
    }

    // Preserves the existing standard-pressure and nozzle-rest calibration exactly.
    // It runs before local material preparation, once per construction path.
    private static func calibrateConstructionGeometry(balloon: SoftBalloon, law: LatexLaw) throws {
        try balloon.calibrateOwnedConstructionGeometry(law:law)
    }

    // MARK: - 记账同步

    private var fixedSlotMolarMass: [Double]?
    private var speciesCatalog: WorldGasCatalog?
    private var activeGasSlots: [GasSpecies] { speciesCatalog?.slots ?? GasSpecies.gasSlots }

    /// Bound by the World that owns this inventory. Existing in-flight fills
    /// keep names, and a live species cannot disappear during a settings edit.
    func bindGasCatalog(_ catalog: WorldGasCatalog?, overrides: [String: Double],
                        initialSpecies: GasSpecies? = nil) throws {
        let before = activeGasSlots
        let after = catalog?.slots ?? GasSpecies.gasSlots
        let nextIDs = Set(after.map(\.rawValue))
        guard !ramps.contains(where: { $0.contains {
            $0.species.map { !nextIDs.contains($0.rawValue) } ?? false
        } }), !autoInflateEnabled || nextIDs.contains(autoInflateSpecies.rawValue) else {
            throw OwnedGasFailure.invalidInventory
        }
        if before != after {
            let mapping = try OwnedGasCheckpointSlots(savedIDs: before.map(\.rawValue),
                activeIDs: after.map(\.rawValue), registeredIDs: nextIDs)
            let stocks = try mixtures.map { mixture -> GasMixture in
                var next = mixture
                next.moles = try mapping.remap(mixture.moles)
                return next
            }
            let completions = try selectedDryLastEmptyCompletions.map {
                SelectedDryEmptyCompletion(goal: $0.goal, chamber: $0.chamber,
                    speciesBeforeRemainderRemoval: try mapping.remap($0.speciesBeforeRemainderRemoval),
                    speciesAfterRemainderRemoval: try mapping.remap($0.speciesAfterRemainderRemoval),
                    returnedRemainderRemoval: $0.returnedRemainderRemoval,
                    returnedScheduledRemoval: $0.returnedScheduledRemoval)
            }
            mixtures = stocks
            selectedDryLastEmptyCompletions = completions
        }
        speciesCatalog = catalog
        if let initialSpecies, let slot = catalog?.index(of: initialSpecies) {
            for i in chamberIndices {
                let amount = mixtures[i].totalMoles
                mixtures[i].moles = Array(repeating: 0, count: after.count)
                mixtures[i].moles[slot] = amount
            }
        }
        if !nextIDs.contains(autoInflateSpecies.rawValue) { storedAutoInflateSpecies = .air }
        try setFixedSlotMolarMassOverrides(overrides)
    }

    func setFixedSlotMolarMassOverrides(_ overrides: [String: Double]) throws {
        fixedSlotMolarMass = speciesCatalog?.masses(overrides: overrides)
            ?? (overrides.isEmpty ? nil : GasSpecies.gasSlots.map { overrides[$0.rawValue] ?? $0.builtInMolarMass })
        try syncRegionsChecked()
    }

    private func meanMolarMass(of mixture: GasMixture) -> Double {
        mixture.meanMolarMass(using: fixedSlotMolarMass ?? GasSpecies.slotMolarMass)
    }

    /// 把物种向量同步到区域（总摩尔数、混合摩尔质量、液体体积）。
    public func syncRegions() {
        do { try syncRegionsChecked() } catch { latchOwnedGasFailure(error) }
    }
    private func syncRegionsChecked() throws {
        if isOwned {
            try requireOwnedDryScope()
            try validateOwnedInventory(mixtures)
            try balloon.applyOwnedGasState(mixtures.enumerated().map {
                OwnedRegionGasState(index:$0.offset,mixture:$0.element)
            })
        } else {
            // GasNetwork remains the stock owner. Existing gas ramps, leaks and
            // recovery can change moles between readouts; refresh the matching
            // immutable wet ledger before exposing those same values to Region.
            // This does not authorize liquid transfers or replace the water stock.
            let wetRegions = try balloon.legacyRegionReferences()
            for (ci,region) in wetRegions.enumerated() {
                if let wet = region.selectedWetCavity {
                    guard mixtures[ci].liquidVolume == wet.stock.volume.value else {
                        throw OwnedGasFailure.unsupported("shared wet liquid transfer not implemented")
                    }
                    if mixtures[ci].totalMoles != region.moles || mixtures[ci].moles != wet.stock.gasSpeciesMoles.reduce(into:Array(repeating:0.0,count:activeGasSlots.count), { result, gas in
                        if let index=activeGasSlots.firstIndex(where:{$0.rawValue==gas.speciesID}) {result[index]=gas.moles.value}
                    }) {
                        region.selectedWetCavity = try makeSharedWetReference(mixture:mixtures[ci],region:region,ledger:wet.stock)
                            .withEvaluationContext(wet.evaluationContext)
                    }
                }
            }
            for (ri,region) in try balloon.legacyRegionReferences().enumerated() {
                if region.isThroat { region.moles=0; continue }
                region.moles=mixtures[ri].totalMoles
                region.meanMolarMass=meanMolarMass(of: mixtures[ri])
                region.liquidVolume=mixtures[ri].liquidVolume
            }
        }
    }

    /// 立即向某腔加入（或扣减，负值）气体，不经过斜坡（进气源、测试用）。
    public func addMoles(_ n: Double, species: GasSpecies, chamber ci: Int) {
        if isOwned {
            do {
                try requireOwnedDryScope()
                guard chamberIndices.contains(ci), !(species.isLiquid || !n.isFinite) else { throw OwnedGasFailure.invalidInventory }
                var staged=mixtures
            if n >= 0 { staged[ci].add(species:species,moles:n, using: speciesCatalog) }
            else { staged[ci].addProportionally(n) }
                try validateOwnedInventory(staged)
                try balloon.beginOwnedGasCommandMutation()
                supersedeSelectedDryEmptyGoal()
                mixtures=staged
                try syncRegionsChecked()
            } catch { latchOwnedGasFailure(error) }
            return
        }
        if refuseSelectedDryLiquid(species.isLiquid || !n.isFinite) { return }
        supersedeSelectedDryEmptyGoal()
        if n >= 0 { mixtures[ci].add(species: species, moles: n, using: speciesCatalog) } else { mixtures[ci].addProportionally(n) }
        syncRegions()
    }

    /// 直接设置某腔内容物（初始化、测试用）。
    public func setMixture(_ m: GasMixture, chamber ci: Int) {
        if isOwned {
            do {
                try requireOwnedDryScope()
                guard chamberIndices.contains(ci), !(m.liquidVolume != 0 || !m.moles.allSatisfy { $0.isFinite && $0 >= 0 }) else { throw OwnedGasFailure.invalidInventory }
                var staged=mixtures
            staged[ci]=m
                try validateOwnedInventory(staged)
                try balloon.beginOwnedGasCommandMutation()
                supersedeSelectedDryEmptyGoal()
                mixtures=staged
                try syncRegionsChecked()
            } catch { latchOwnedGasFailure(error) }
            return
        }
        if refuseSelectedDryLiquid(m.liquidVolume != 0 || !m.moles.allSatisfy { $0.isFinite && $0 >= 0 }) { return }
        supersedeSelectedDryEmptyGoal()
        mixtures[ci] = m
        syncRegions()
    }

    /// Q73运行中改尺寸：逐腔按新旧标准容量的比例迁移气体、液体和未走完的充放气斜坡。
    /// 物种份额、相对标准气量、斜坡进度和自动充气状态因此保持；气压按新几何重新读取。
    func adoptSizeScaledContents(from old: GasNetwork, env: GasEnvironment, tensionScale: Double) {
        if isOwned || old.isOwned {
            latchOwnedGasFailure(OwnedGasFailure.unsupported("resize")); return
        }
        precondition(!hasSelectedDryGasReference && !old.hasSelectedDryGasReference, "Selected resize requires checked API")
        try! adoptSizeScaledContentsChecked(from:old,env:env,tensionScale:tensionScale)
    }
    // Unintegrated exact inventory factor. Does not grant constructor admission.
    private func adoptSizeScaledInventoryChecked(from old: GasNetwork) throws {
        guard !old.isOwned else { throw OwnedGasFailure.unsupported("owned resize source") }
        try requireReferenceOperation("adoptSizeScaledInventoryChecked")
        guard hasSelectedDryGasReference == old.hasSelectedDryGasReference else { throw SelectedDryFailure.invalidInventory }
        try old.checkSelectedDryAdmission()
        try prepareSelectedDryGeometry()
        precondition(mixtures.count == old.mixtures.count)
        for ci in chamberIndices {
            let oldStandard = old.standardMolesPerChamber[ci]
            let moleFactor = oldStandard > 0 ? standardMolesPerChamber[ci] / oldStandard : 1
            let oldVolume = old.targetVolume(chamber: ci, target: .standard)
            let volumeFactor = oldVolume > 0 ? targetVolume(chamber: ci, target: .standard) / oldVolume : 1
            var mixture = old.mixtures[ci]
            mixture.moles = mixture.moles.map { $0 * moleFactor }
            mixture.liquidVolume *= volumeFactor
            if let oldWet = try old.balloon.legacyRegionReferences()[ci].selectedWetCavity {
                let ledger=try oldWet.stock.rescaled(volumeFactor:volumeFactor,gasFactor:moleFactor)
                // Use the same rounded exact ledger value, not an independently
                // rounded multiply of the already rounded public stock.
                mixture.liquidVolume=ledger.volume.value
                let region=try balloon.legacyRegionReferences()[ci]
                region.selectedWetCavity=try makeSharedWetReference(mixture:mixture,region:region,ledger:ledger)
                    .withEvaluationContext(oldWet.evaluationContext)
            }
            mixtures[ci] = mixture
            selectedDryEmptyScheduledRemoval[ci] = (old.selectedDryEmptyScheduledRemoval[ci] ?? 0) * moleFactor
            ramps[ci] = old.ramps[ci].map { ramp in
                var copy = ramp
                copy.deltaMoles *= moleFactor
                copy.deltaLiquid *= volumeFactor
                if var p = copy.emptyEnd { p.start *= moleFactor; p.knee *= moleFactor; copy.emptyEnd = p }
                return copy
            }
        }
        currentSelectedDryEmptyGoal = old.currentSelectedDryEmptyGoal
        autoInflateEnabled = old.autoInflateEnabled
        autoInflateSpecies = old.autoInflateSpecies
        throatWidthDependence = old.throatWidthDependence
        orificeDischargeCoefficient = old.orificeDischargeCoefficient
        try syncRegionsChecked()
    }

    func adoptSizeScaledContentsChecked(from old: GasNetwork, env: GasEnvironment, tensionScale: Double) throws {
        guard !old.isOwned else { throw OwnedGasFailure.unsupported("owned resize source") }
        try requireReferenceOperation("adoptSizeScaledContentsChecked")
        try adoptSizeScaledInventoryChecked(from:old)
        for ci in chamberIndices {
            chamberPressures[ci] = try balloon.evaluateOwnedRegionPressure(index:ci,env:env,tensionScale:tensionScale)
        }
    }
    // MARK: - 命令

    /// 单次充气：`volume`为环境压强口径体积，按物种加入目标腔（平滑时长可为0）。
    ///
    /// 选的是液体时走同一个入口、同一套位置规则和同一段平滑，只是加的是体积而不是摩尔数。
    /// 这里是唯一的加料入口，调用方不需要（也不应该）自己判断液体再走旁路：原来`PhysicsWorld`
    /// 先用`.air`调一次本函数再另外加水，于是选水会同时灌进一口空气。
    public func addPuff(volume: Double, species: GasSpecies, placement: GasPlacement, cursorChamber: Int?,
                        env: GasEnvironment, smoothing: Double, allowOverInflation: Bool) {
        if isOwned {
            do {
                try requireOwnedDryScope()
                guard volume.isFinite, volume >= 0, smoothing.isFinite, smoothing >= 0,
                      cursorChamber.map({chamberIndices.contains($0)}) ?? true else {
                    throw OwnedGasFailure.invalidInventory
                }
                guard !species.isLiquid else { throw OwnedGasFailure.unsupported("owned liquid puff") }
                try balloon.beginOwnedGasCommandMutation()
            } catch { latchOwnedGasFailure(error); return }
        }
        let hasWet = (try? balloon.legacyRegionReferences().contains{$0.selectedWetCavity != nil}) ?? false
        if hasWet && species.isLiquid {
            guard volume.isFinite,volume>=0,smoothing.isFinite,smoothing>=0 else {selectedDryMutationFailure=OwnedGasFailure.invalidInventory;return}
        } else if refuseSelectedDryLiquid(species.isLiquid || !volume.isFinite || volume < 0 || !smoothing.isFinite || smoothing < 0) {return}
        supersedeSelectedDryEmptyGoal()
        if env.pressure <= 0 { return }
        if species.isLiquid {
            var v = volume
            if !allowOverInflation {
                // 剩余容量按标准形态的几何容量计价：液体占的是真实体积，不是气体的环境等效体积
                v = min(v, max(1.0 - standardOccupancy(), 0) * standardGoals().volume)
                if v <= 0 { return }
            }
            distribute(deltaLiquid: v, placement: placement, cursorChamber: cursorChamber, duration: smoothing)
            return
        }
        var n = env.pressure * volume / env.rt
        if !allowOverInflation {
            // 有液体在场时「还能装多少」必须按同一份容量算：液体已经占掉的那部分容量，
            // 剩下的以目标气量计价才是还能补的摩尔数。没有液体时与改动前逐字相同。
            if totalLiquidVolume > 0 || pendingLiquidVolume != 0 {
                n = min(n, max(1.0 - standardOccupancy(), 0) * standardGoals().moles)
            } else {
                let room = standardMoles - (totalMoles + pendingMoles)
                n = min(n, max(room, 0))
            }
            if n <= 0 { return }
        }
        distribute(deltaMoles: n, species: species, placement: placement, cursorChamber: cursorChamber, duration: smoothing)
    }

    /// 某腔在目标形态下的几何容量：目标面积A = A_defl·λ²处的`volume(area:)`。
    ///
    /// 与`Region.molesForEquilibrium`取的是同一个目标面积，但这里要的是体积本身。
    /// **不能**用`n_goal·RT/p_env`代替：`molesForEquilibrium`算的是(p_env + p_膜)·V/RT，
    /// 再除以单独的p_env会把膜压对应的那部分气量也当成液体体积（标准态约多4%、极限态多一倍以上）。
    /// 也**不能**用`Region.standardVolume`代替：管状腔（donut的环扇区，`volumeModel == .tube`）的
    /// `standardVolume`按团块系数A^1.5算，与`volume(standardArea)`不是同一个数。
    func targetVolume(chamber ci: Int, target: GasTarget) -> Double {
        if let v=legacyPresetVolumes {
            switch target {case .empty:return 0;case .standard:return v.standard[ci];case .maximum:return v.maximum[ci]}
        }
        if isOwned {
            guard constructionRegionInputs.indices.contains(ci) else {
                latchOwnedGasFailure(OwnedGasFailure.invalidIndex); return .nan
            }
            switch target {
            case .empty:return 0
            case .standard:return constructionRegionInputs[ci].standardTargetVolume
            case .maximum:return constructionRegionInputs[ci].maximumTargetVolume
            }
        }
        // Reference-only getter cannot expose a Region to an owned caller.
        let region: Region
        do { region=try balloon.legacyRegionReferences()[ci] }
        catch { latchOwnedGasFailure(error); return .nan }
        if let b=region.selectedDryBinding {
            let r=b.evaluator
            switch target {
            case .empty: return 0
            case .standard: return r.normalVolume
            case .maximum:
                return r.normalVolume*pow((r.maximumArea.midpoint-r.deflatedArea.midpoint)/(r.normalArea.midpoint-r.deflatedArea.midpoint),1.5)
            }
        }
        let lambda: Double
        switch target {
        case .standard: lambda = region.lambdaStd
        case .maximum: lambda = region.maxLambdaFraction * law.lambdaMax
        case .empty: return 0
        }
        return region.unpressedVolume(area: region.deflatedArea * lambda * lambda)
    }

    private func targetMoles(chamber ci: Int, target: GasTarget) -> Double {
        switch target {
        case .standard: return standardMolesPerChamber[ci]
        case .maximum: return maxMolesPerChamber[ci]
        case .empty: return 0
        }
    }

    /// 目标容量的占用率：气体按目标摩尔数占比n/n_goal，液体按目标几何容量占比V_liq/V_goal，两者相加。
    ///
    /// 这是气与液共用**一份**容量的表达。无液体时退回纯气量比例（与原来的摩尔数目标等价），
    /// 无气体时退回实际液体容量比例。待生效的斜坡按现有命令语义一并计入，不会对同一份容量重复预留。
    private func occupancy(chamber ci: Int, target: GasTarget) -> Double {
        let nGoal = targetMoles(chamber: ci, target: target)
        let vGoal = targetVolume(chamber: ci, target: target)
        var used = 0.0
        if nGoal > 0 { used += (mixtures[ci].totalMoles + pendingMoles(chamber: ci)) / nGoal }
        if vGoal > 0 { used += (mixtures[ci].liquidVolume + pendingLiquid(chamber: ci)) / vGoal }
        return used
    }

    private static let presetCapacityResolution = 1e-12

    /// The liquid source matters only when this preset actually adds water.
    func presetAddsWater(to target: GasTarget, env: GasEnvironment) -> Bool {
        guard target != .empty, env.pressure > 0 else { return false }
        return chamberIndices.contains { ci in
            1 - occupancy(chamber: ci, target: target) >= Self.presetCapacityResolution
                && targetVolume(chamber: ci, target: target) > 0
        }
    }

    /// 整只球相对标准形态的占用率，与上面同一口径。禁止过充与自动充气的停止点都用它。
    private func standardOccupancy(includePending: Bool = true) -> Double {
        var nGoal = 0.0, vGoal = 0.0
        for ci in chamberIndices {
            nGoal += standardMolesPerChamber[ci]
            vGoal += targetVolume(chamber: ci, target: .standard)
        }
        var used = 0.0
        if nGoal > 0 { used += (totalMoles + (includePending ? pendingMoles : 0)) / nGoal }
        if vGoal > 0 { used += (totalLiquidVolume + (includePending ? pendingLiquidVolume : 0)) / vGoal }
        return used
    }

    /// Actual stock supports a hand load; a future scheduled fill does not.
    var committedHandFillFraction: Double {
        if totalLiquidVolume > 0 { return standardOccupancy(includePending: false) }
        return standardMoles > 0 ? totalMoles / standardMoles : 1
    }

    var needsStandardTopUp: Bool { standardOccupancy(includePending: false) < 1 && standardOccupancy() < 1 }

    /// 标准形态下全部腔的目标气量与目标几何容量。两者是同一份容量的两种计价，不能同时取用。
    private func standardGoals() -> (moles: Double, volume: Double) {
        var n = 0.0, v = 0.0
        for ci in chamberIndices {
            n += standardMolesPerChamber[ci]
            v += targetVolume(chamber: ci, target: .standard)
        }
        return (n, v)
    }

    /// 单次放气（负斜坡）。返回是否从气嘴向外放（带推力）。
    ///
    /// 出气口恒在气嘴，但气「从哪个腔来」不能只认气嘴腔：气嘴腔放空后，剩余的量若仍记在它头上，
    /// 会被addProportionally静默夹掉，用户持续放气毫无反应（决策111）。此处按当前气量把超出的部分
    /// 摊到其余腔：物理上等价于本体的气经喉道补到气嘴，只是不必等喉道那点导通率慢慢搬。
    public func removePuff(volume: Double, placement: DeflatePlacement, cursorChamber: Int?, env: GasEnvironment, smoothing: Double) {
        if isOwned {
            do {
                try requireOwnedDryScope()
                guard volume.isFinite, volume >= 0, smoothing.isFinite, smoothing >= 0,
                      cursorChamber.map({chamberIndices.contains($0)}) ?? true else {
                    throw OwnedGasFailure.invalidInventory
                }
                try balloon.beginOwnedGasCommandMutation()
            } catch { latchOwnedGasFailure(error); return }
        }
        if refuseSelectedDryLiquid(!volume.isFinite || volume < 0 || !smoothing.isFinite || smoothing < 0) { return }
        supersedeSelectedDryEmptyGoal()
        if env.pressure <= 0 || volume <= 0 { return }
        // 请求量是环境压强口径的体积。要扣的库存分两种：气体按n·RT/p折算成体积，液体本身就是体积。
        // 被选中的库存范围随位置而定，和加料一侧的位置含义保持一致。
        // 「气嘴向外放」复用唇口浸没判断决定放出来的是水还是气，与喷流同一口径：
        // 唇口浸在水里就出水，露在液面上就出气。其余三种是凭空移除，没有出口可言，
        // 按被选库存里气体等效体积与液体体积的比例同时扣，免得只扣一种、另一种永远留着。
        var liquidVolumeToRemove = 0.0
        var gasVolumeToRemove = volume
        // 选介质要看**真正会被扣到**的库存，不只是主腔：`drawDown`与`drawDownLiquid`在主腔不够时
        // 会按既有语义向其余腔分摊。只看主腔的话，「气嘴腔没水、其余腔有水、全球无气」这种
        // 重力把水搬到下方腔之后的正常状态会被判成扣气，而气又是0，整条命令落空。
        let liquidAvailable = chamberIndices.reduce(0.0) { $0 + availableLiquid(chamber: $1) }
        if placement == .nozzleVent {
            if lipDischarge(env: env).dischargesLiquid {
                liquidVolumeToRemove = volume
                gasVolumeToRemove = 0
            }
        } else if liquidAvailable > 0 {
            var gasAvailableVolume = 0.0
            for ci in chamberIndices {
                gasAvailableVolume += max(mixtures[ci].totalMoles - pendingRemoval(chamber: ci), 0) * env.rt / env.pressure
            }
            let total = gasAvailableVolume + liquidAvailable
            if total > 0 {
                liquidVolumeToRemove = volume * liquidAvailable / total
                gasVolumeToRemove = volume - liquidVolumeToRemove
            }
        }
        // 纯水球的气体部分折算出来是0摩尔，原来到这里就什么都不做了，命令整条落空。
        let n = env.pressure * gasVolumeToRemove / env.rt
        if n > 0 {
            switch placement {
            case .nozzleRemove, .nozzleVent:
                drawDown(moles: n, from: nozzleChamber, duration: smoothing, vented: placement == .nozzleVent)
            case .cursor:
                drawDown(moles: n, from: cursorChamber ?? nozzleChamber, duration: smoothing, vented: false)
            case .uniform:
                distribute(deltaMoles: -n, species: nil, placement: .uniform, cursorChamber: nil, duration: smoothing)
            }
        }
        if liquidVolumeToRemove > 0 {
            switch placement {
            case .nozzleRemove, .nozzleVent:
                drawDownLiquid(volume: liquidVolumeToRemove, from: nozzleChamber, duration: smoothing,
                               vented: placement == .nozzleVent)
            case .cursor:
                drawDownLiquid(volume: liquidVolumeToRemove, from: cursorChamber ?? nozzleChamber,
                               duration: smoothing, vented: false)
            case .uniform:
                // 均匀要覆盖所有现有腔：按各腔可扣水量摊，没有水的腔自然分到0，也不会被扣成负数。
                for ci in chamberIndices {
                    let share = availableLiquid(chamber: ci)
                    if share <= 0 { continue }
                    ramps[ci].append(GasRamp(deltaMoles: 0, species: nil,
                                             deltaLiquid: -liquidVolumeToRemove * share / liquidAvailable,
                                             duration: max(smoothing, 0), elapsed: 0))
                }
            }
        }
    }

    /// 从主腔扣水：与`drawDown`同一套「主腔优先、扣不动的部分摊给其余腔」的理由，
    /// 只是量换成体积、充气比换成按标准容积算的含水比。donut那种多腔球只认气嘴腔会把一个扇区抽干，
    /// 而扣不动的部分会被`max(..., 0)`静默夹掉，用户持续放水同样毫无反应。
    private func drawDownLiquid(volume: Double, from primary: Int, duration: Double, vented: Bool) {
        func fill(_ ci: Int) -> Double {
            let std = regionStandardVolume(at:ci)
            return std > 0 ? availableLiquid(chamber: ci) / std : 0
        }
        let others = chamberIndices.filter { $0 != primary }
        var headroom = availableLiquid(chamber: primary)
        let primaryStandard = regionStandardVolume(at:primary)
        if let lowest = others.map(fill).min(), primaryStandard > 0 {
            headroom = max(availableLiquid(chamber: primary) - lowest * primaryStandard, 0)
        }
        let fromPrimary = min(volume, headroom)
        var shares: [(Int, Double)] = fromPrimary > 0 ? [(primary, fromPrimary)] : []
        let rest = volume - fromPrimary
        if rest > 1e-18 {
            var pool = 0.0
            for ci in chamberIndices { pool += availableLiquid(chamber: ci) }
            pool -= fromPrimary
            if pool > 0 {
                let take = min(rest, pool)
                for ci in chamberIndices {
                    let a = availableLiquid(chamber: ci) - (ci == primary ? fromPrimary : 0)
                    if a > 0 { shares.append((ci, take * a / pool)) }
                }
            }
        }
        for (ci, amount) in shares {
            ramps[ci].append(GasRamp(deltaMoles: 0, species: nil, deltaLiquid: -amount,
                                     duration: max(duration, 0), elapsed: 0, vented: vented))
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
            let first = ramps[ci].count
            ramps[ci].append(GasRamp(deltaMoles: -amount, species: nil, deltaLiquid: 0,
                                     duration: max(duration, 0), elapsed: 0, vented: vented))
            profileNewDryRamps(chamber: ci, from: first)
        }
    }

    /// 某腔尚未生效的扣减量（正数）。
    private func pendingRemoval(chamber ci: Int) -> Double {
        var s = 0.0
        for r in ramps[ci] where r.deltaMoles < 0 {
            if r.emptyEnd != nil, r.duration > 0 { s += -r.deltaMoles * r.remainingFraction(min(r.elapsed / r.duration, 1.0)); continue }
            s += -r.deltaMoles * (r.selectedDryQuinticArrival && r.duration > 0 ? GasRamp.quinticRemaining(min(r.elapsed / r.duration, 1.0)) : (1.0 - r.progress))
        }
        return s
    }

    /// 某腔尚未生效的液体增减（带符号）。排空段按当前存量走，不计入预留。
    func pendingLiquid(chamber ci: Int) -> Double {
        var s = 0.0
        for r in ramps[ci] where r.deltaLiquid != 0 && !r.drainsLiquidToEmpty {
            s += r.deltaLiquid * (1.0 - r.progress)
        }
        return s
    }

    /// 某腔还能被扣的液体：现有水量减去已经排上队、尚未生效的扣减量。
    /// 连续放水时每帧都在下命令，不扣掉这部分就会对同一份水重复预留，出现负库存。
    private func availableLiquid(chamber ci: Int) -> Double {
        var scheduled = 0.0
        for r in ramps[ci] where r.deltaLiquid < 0 && !r.drainsLiquidToEmpty {
            scheduled += -r.deltaLiquid * (1.0 - r.progress)
        }
        return max(mixtures[ci].liquidVolume - scheduled, 0)
    }

    /// 全部腔尚未生效的液体增减。
    public var pendingLiquidVolume: Double {
        chamberIndices.reduce(0.0) { $0 + pendingLiquid(chamber: $1) }
    }

    /// 唇口浸没判断：出来的是水还是气，以及出水时额外的液柱静压。
    ///
    /// 设计5.2「液体沉底」的直接推论：唇口在液面以下时出水，在液面以上时出气；腔里只有水时无条件出水。
    /// 喷流（解开气嘴）与「气嘴向外放气」用的是同一份判断，不各写一套。
    func lipDischarge(env: GasEnvironment, preparedWetField: ((PreparedWetPhysicalField)->Void)? = nil) -> (dischargesLiquid: Bool, head: Double) {
        if isOwned {
            do { try requireOwnedDryScope(); return (false,0) }
            catch { latchOwnedGasFailure(error); return (false,.nan) }
        }
        let regions:[Region]
        do { regions=try balloon.legacyRegionReferences() }
        catch { latchOwnedGasFailure(error); return (false,.nan) }
        guard let nz = balloon.nozzle else { return (false, 0) }
        let ci = nz.chamberIndex
        let mix = mixtures[ci]
        guard mix.liquidVolume > 0 else { return (false, 0) }
        var dischargesLiquid = mix.totalMoles <= 0
        var head = 0.0
        let gMag = env.gravity.length
        if let wet=regions[ci].selectedWetCavity {
            do {
                let points=balloon.solverPositions
                let evaluation=try wet.evaluate(points:points,env:env)
                preparedWetField?(PreparedWetPhysicalField(cavity:wet,points:points,env:env,evaluation:evaluation))
                if gMag>0 {
                    let lipMid=(balloon.solverPositions[nz.lipA]+balloon.solverPositions[nz.lipB])*0.5
                    let hLip = -lipMid.dot(env.gravity*(1/gMag))
                    let h=PhysicsConstants.waterDensity*gMag*(evaluation.reference.level-hLip)
                    if h>0 {dischargesLiquid=true;head=h}
                }
                return (dischargesLiquid,head)
            } catch {selectedDryMutationFailure=error;return (false,.nan)}
        }
        if gMag > 0, let s = balloon.liquidSurface(region: regions[ci], gravity: env.gravity) {
            let lipMid = (balloon.solverPositions[nz.lipA] + balloon.solverPositions[nz.lipB]) * 0.5
            let hLip = -lipMid.dot(env.gravity * (1.0 / gMag))
            let h = PhysicsConstants.waterDensity * gMag * (s.level - hLip)
            if h > 0 {
                dischargesLiquid = true
                head = h
            }
        }
        return (dischargesLiquid, head)
    }

    /// 大幅气量变更（标准充气、完全充气、完全放气）：各腔按目标气量线性过渡（Q20）。
    ///
    /// 目标是同一目标形态的**一份**容量。干气时按摩尔数算，与改动前逐字相同；一旦有液体在场或选的介质是液体，
    /// 气体按目标摩尔数占比n/n_goal计价，液体按目标几何容量占比V_liq/V_goal计价，两者合计为1，
    /// 避免「水还留着、再灌一份标准气量」把两份满容量叠起来。
    public func rampTotal(to target: GasTarget, species: GasSpecies, duration: Double, env: GasEnvironment, increasingOnly: Bool = false) {
        if isOwned {
            do {
                try requireOwnedDryScope()
                guard (target != .empty || allowsOwnedEmpty), !species.isLiquid,
                      duration.isFinite, duration >= 0 else {
                    throw OwnedGasFailure.unsupported("owned empty/liquid/invalid ramp command")
                }
                try balloon.beginOwnedGasCommandMutation()
            } catch { latchOwnedGasFailure(error); return }
        }
        let hasWet = (try? balloon.legacyRegionReferences().contains{$0.selectedWetCavity != nil}) ?? false
        let presetAddsNoWater = species.isLiquid && !hasWet && !presetAddsWater(to: target, env: env)
        if hasWet {
            guard duration.isFinite,duration>=0 else {selectedDryMutationFailure=OwnedGasFailure.invalidInventory;return}
        } else if refuseSelectedDryLiquid((species.isLiquid && !presetAddsNoWater)
                                              || !duration.isFinite || duration < 0) {return}
        if hasSelectedDryGasReference && balloon.selectedEmptyExperimentPolicy.completesEmpty && target == .empty && !autoInflateEnabled {
            do { try checkSelectedDryAdmission() } catch { selectedDryMutationFailure = error; return }
            let goal = UUID()
            selectedDryEmptySettlingAuthorized = false
            currentSelectedDryEmptyGoal = goal
            selectedDryLastEmptyCompletions.removeAll(keepingCapacity:true)
            selectedDryEmptyScheduledRemoval.removeAll(keepingCapacity:true)
            for ci in chamberIndices {
                ramps[ci].removeAll { $0.origin == .explicitUserCommand || $0.origin == .explicitWetCapacityPreset } // superseded requests only
                do {
                    let region=try balloon.legacyRegionReferences()[ci]
                    if let wet=region.selectedWetCavity {
                        // This absolute empty request supersedes older water
                        // inputs, including those restored from a checkpoint.
                        ramps[ci].removeAll { $0.deltaLiquid != 0 || $0.drainsLiquidToEmpty }
                        let drained=try wet.stock.cancellingQueuedWater()
                        region.selectedWetCavity=wet.replacingStock(drained)
                        ramps[ci].append(GasRamp(deltaMoles:0,species:nil,deltaLiquid:0,
                            duration:duration,elapsed:0,drainsLiquidToEmpty:true,
                            liquidEmptyEnd:liquidDrainProfile(chamber:ci,water:drained.volume.value)))
                    }
                } catch { selectedDryMutationFailure=error; return }
                let first = ramps[ci].count
                ramps[ci].append(GasRamp(deltaMoles:-mixtures[ci].totalMoles,species:nil,deltaLiquid:0,
                    duration:duration,elapsed:0,selectedDryEmptyGoal:goal,
                    selectedDryQuinticArrival:balloon.selectedEmptyExperimentPolicy.quinticEmpty))
                profileNewDryRamps(chamber: ci, from: first)
            }
            return
        }
        supersedeSelectedDryEmptyGoal()
        let usesVolume = (target != .empty)
            && ((species.isLiquid && !presetAddsNoWater) || totalLiquidVolume > 0 || pendingLiquidVolume != 0)
            && env.pressure > 0
        if !usesVolume {
            for ci in chamberIndices {
                let goal: Double
                switch target {
                case .standard: goal = standardMolesPerChamber[ci]
                case .maximum: goal = maxMolesPerChamber[ci]
                case .empty: goal = 0
                }
                let current = mixtures[ci].totalMoles + pendingMoles(chamber: ci)
                let delta = goal - current
                if abs(delta) < 1e-12 || (increasingOnly && delta < 0) || (presetAddsNoWater && delta > 0) { continue }
                // Only positive preset gas transfer is retimed. Removal, manual
                // puff/rate/automatic flows and the existing empty policy remain unchanged.
                let smoothPreset = hasSelectedDryGasReference && delta > 0 && target != .empty
                    && mixtures[ci].totalMoles == 0 && ramps[ci].isEmpty && !autoInflateEnabled
                    && balloon.selectedPresetInflationExperimentPolicy == .quinticCompensatedFromEmpty
                let first = ramps[ci].count
                ramps[ci].append(GasRamp(deltaMoles: delta, species: delta > 0 ? species : nil, deltaLiquid: 0,
                                         duration: max(duration, 0), elapsed: 0,
                                         selectedDryQuinticArrival: smoothPreset,
                                         isStandardReturn: target == .standard && delta < 0 ? true : nil))
                profileNewDryRamps(chamber: ci, from: first, bound: .preset)
            }
        } else {
            for ci in chamberIndices {
                let firstNewRamp=ramps[ci].count
                defer {
                    if hasWet {
                        for k in firstNewRamp..<ramps[ci].count {ramps[ci][k].origin = .explicitWetCapacityPreset}
                    }
                }
                let used = occupancy(chamber: ci, target: target)
                let delta = 1.0 - used
                if abs(delta) < Self.presetCapacityResolution || (increasingOnly && delta < 0) { continue }
                if delta > 0 {
                    // 不足的部分用当前选定的介质补足，不把纯水球悄悄换回空气。
                    // 补气按目标气量计价、补水按目标几何容量计价，两者都是「这一份容量的delta」。
                    if species.isLiquid {
                        let dv = delta * targetVolume(chamber: ci, target: target)
                        if dv > 0 {
                            do {
                                let region=try balloon.legacyRegionReferences()[ci]
                                if let wet=region.selectedWetCavity {
                                    region.selectedWetCavity=wet.replacingStock(try wet.stock.enqueueWater(CubicMetres(dv)))
                                }
                            } catch {selectedDryMutationFailure=error;return}
                            ramps[ci].append(GasRamp(deltaMoles: 0, species: nil, deltaLiquid: dv,
                                                     duration: max(duration, 0), elapsed: 0))
                        }
                    } else {
                        let dn = delta * targetMoles(chamber: ci, target: target)
                        if dn > 0 {
                            ramps[ci].append(GasRamp(deltaMoles: dn, species: species, deltaLiquid: 0,
                                                     duration: max(duration, 0), elapsed: 0))
                        }
                    }
                } else if used > 0 {
                    // 超出的部分两种内容物按各自占的份额等比例退，合计回到一份容量
                    let scale = 1.0 / used - 1.0
                    let dn = (mixtures[ci].totalMoles + pendingMoles(chamber: ci)) * scale
                    let dv = (mixtures[ci].liquidVolume + pendingLiquid(chamber: ci)) * scale
                    if dn != 0 {
                        ramps[ci].append(GasRamp(deltaMoles: dn, species: nil, deltaLiquid: 0,
                                                 duration: max(duration, 0), elapsed: 0))
                    }
                    if dv != 0 {
                        ramps[ci].append(GasRamp(deltaMoles: 0, species: nil, deltaLiquid: dv,
                                                 duration: max(duration, 0), elapsed: 0))
                    }
                }
            }
        }
        // 完全放气是绝对目标：结束时必须是空的。液体一侧有两件事气体一侧没有。
        //
        // 一、命令时还在斜坡里、尚未生效的充水属于**这条命令之前**的旧输入，由它接管取消。
        // 否则旧充水会在清空段跑完之后继续把水灌回来（单次平滑2 s、清空过渡0.5 s时整口水全部残留）。
        // 取消的只是命令当时已排队的那批；之后用户再发的新充水命令是新的输入，不受影响。
        //
        // 二、清空段必须盯住**当前**存量而不是命令时刻的存量，且每个腔都要有：
        // 排空期间`transferLiquid`还在按重力搬水，原本没水的腔也可能收到水。
        if target == .empty {
            var needsDrain = totalLiquidVolume > 0
            for ci in chamberIndices {
                let before = ramps[ci].count
                ramps[ci].removeAll { $0.deltaLiquid > 0 && !$0.drainsLiquidToEmpty }
                if ramps[ci].count != before { needsDrain = true }
            }
            if needsDrain {
                for ci in chamberIndices {
                    ramps[ci].append(GasRamp(deltaMoles: 0, species: nil, deltaLiquid: -mixtures[ci].liquidVolume,
                                             duration: max(duration, 0), elapsed: 0, vented: false,
                                             drainsLiquidToEmpty: true,
                                             liquidEmptyEnd: liquidDrainProfile(chamber: ci, water: mixtures[ci].liquidVolume)))
                }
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
        if isOwned {
            do { try replaceGasChecked(with:species,env:env,tensionScale:tensionScale) }
            catch { latchOwnedGasFailure(error) }
            return
        }
        precondition(!hasSelectedDryGasReference, "Selected replacement requires checked API")
        try! replaceGasChecked(with:species,env:env,tensionScale:tensionScale)
    }
    func replaceGasChecked(with species: GasSpecies, env: GasEnvironment, tensionScale: Double) throws {
        do {
        if isOwned {
            try requireOwnedDryScope()
            guard !species.isLiquid else { throw OwnedGasFailure.unsupported("owned liquid replacement") }
            try balloon.beginOwnedGasCommandMutation()
        }
        if refuseSelectedDryLiquid(species.isLiquid) { try checkSelectedDryAdmission() }
        try checkSelectedDryAdmission()
        supersedeSelectedDryEmptyGoal()
        if !isOwned, !species.isLiquid,
           let ci=chamberIndices.first,
           let region=try balloon.legacyRegionReferences().enumerated().first(where:{$0.offset==ci})?.element,
           let wet=region.selectedWetCavity {
            try checkSharedWetReference(wet)
            var mixture=mixtures[ci]
            mixture.replace(with:species,currentGasVolume:0,env:env, using: speciesCatalog)
            // Replace the current contents, not just the next inlet selection.
            // The old water plans are superseded and the exact wet ledger must
            // first admit the entire resident stock leaving; no residual snap.
            let before=try wet.stock.beginEmpty()
            let drained=try before.proposeBookkeepingPiece(pump:.zero,
                requestedOutput:before.volume,unverifiedCavityCapacity:.zero)
            let gases=try mixture.moles.enumerated().filter{$0.element>0}.map {
                try GasSpeciesAmount(speciesID:activeGasSlots[$0.offset].rawValue,moles:GasMoles($0.element))
            }
            let cleared=wet.replacingStock(try drained.candidate.replacingGasSpecies(gases))
            _ = try cleared.evaluate(points:balloon.positions,env:env)
            mixtures[ci]=mixture
            ramps[ci].removeAll()
            region.selectedWetCavity=cleared
            try syncRegionsChecked()
            return
        }
        // Selected dry gas-to-gas replacement preserves each chamber's total
        // stock. Its volume argument is unused: liquid admission above has
        // already been refused. Do not re-solve or clear the geometry target
        // owned by the accepted physical publication for a species-only edit.
        if hasSelectedDryGasReference {
            for ci in chamberIndices {
                mixtures[ci].replace(with: species, currentGasVolume: 0, env: env, using: speciesCatalog)
                ramps[ci].removeAll()
            }
            try syncRegionsChecked()
            return
        }
        try prepareSelectedDryGeometry()
        for ci in chamberIndices {
            let region = try balloon.legacyRegionReferences()[ci]
            let aEq = try region.checkedEquilibriumArea(points:balloon.solverPositions,env:env,law:law,tensionScale:tensionScale)
            let gasVol = max(region.volume(area: aEq) - region.liquidVolume, 0)
            mixtures[ci].replace(with: species, currentGasVolume: gasVol, env: env, using: speciesCatalog)
            ramps[ci].removeAll()
        }
        try syncRegionsChecked()
    
        } catch {
            if isOwned { latchOwnedGasFailure(error) }
            throw error
        }
    }

    /// 尚未施加的斜坡总量（所有腔）。
    var hasCompletedCurrentSelectedEmptyCommand: Bool {
        selectedDryEmptySettlingAuthorized
            && !ramps.contains(where: { $0.contains(where: { !$0.isFinished }) })
    }
    /// Completed command identity is independent of exact-zero stock. Birth,
    /// direct removal and a superseded command never acquire this entitlement.
    var completedSelectedEmptyCommandIdentity: UUID? {
        guard hasCompletedCurrentSelectedEmptyCommand,
              let goal=selectedDryLastEmptyCompletions.first?.goal,
              selectedDryLastEmptyCompletions.allSatisfy({$0.goal==goal}) else {return nil}
        return goal
    }
    var hasPositiveUntransferredGasRequest: Bool {
        ramps.contains { queue in queue.contains { $0.deltaMoles > 0 && !$0.isFinished } }
    }

    public var pendingMoles: Double {
        var s = 0.0
        for ci in chamberIndices { s += pendingMoles(chamber: ci) }
        return s
    }

    func pendingMoles(chamber ci: Int) -> Double {
        ramps[ci].reduce(0.0) { acc, r in
            if r.emptyEnd != nil, r.duration > 0 {
                return acc + r.deltaMoles * r.remainingFraction(min(r.elapsed / r.duration, 1.0))
            }
            if r.selectedDryQuinticArrival, r.duration > 0 {
                return acc + r.deltaMoles * GasRamp.quinticRemaining(min(r.elapsed / r.duration, 1.0))
            }
            return r.duration <= 0 ? acc + r.deltaMoles : acc + r.deltaMoles * (1.0 - r.elapsed / r.duration)
        }
    }

    /// 加水的位置规则与加气完全一致：气嘴腔、光标腔，或按标准容积在所有腔之间摊开。
    /// 原来的加水旁路把`.uniform`也归进气嘴腔（`default`分支），均匀充水实际只灌了一个腔。
    private func distribute(deltaLiquid v: Double, placement: GasPlacement, cursorChamber: Int?, duration: Double) {
        var shares: [(Int, Double)] = []
        switch placement {
        case .nozzle:
            shares = [(nozzleChamber, 1.0)]
        case .cursor:
            shares = [(cursorChamber ?? nozzleChamber, 1.0)]
        case .uniform:
            let vTotal = chamberIndices.reduce(0.0) { $0 + regionStandardVolume(at:$1) }
            shares = chamberIndices.map { ($0, regionStandardVolume(at:$0) / max(vTotal, 1e-12)) }
        }
        do {
            let regions=try balloon.legacyRegionReferences()
            for (ci,f) in shares where v*f>0 {
                if let wet=regions[ci].selectedWetCavity {
                    regions[ci].selectedWetCavity=wet.replacingStock(try wet.stock.enqueueWater(CubicMetres(v*f)))
                }
            }
        } catch {selectedDryMutationFailure=error;return}
        for (ci, f) in shares {
            ramps[ci].append(GasRamp(deltaMoles: 0, species: nil, deltaLiquid: v * f,
                                     duration: max(duration, 0), elapsed: 0))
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
            let vTotal = chamberIndices.reduce(0.0) { $0 + regionStandardVolume(at:$1) }
            shares = chamberIndices.map { ($0, regionStandardVolume(at:$0) / max(vTotal, 1e-12)) }
        }
        for (ci, f) in shares {
            let first = ramps[ci].count
            ramps[ci].append(GasRamp(deltaMoles: n * f, species: species, deltaLiquid: 0,
                                     duration: max(duration, 0), elapsed: 0, vented: vented))
            profileNewDryRamps(chamber: ci, from: first, bound: .puff)
        }
    }

    // MARK: - 每子步更新

    /// 每子步：斜坡 → 自动充气 → 漏气 → 过充恢复 → 喷射 → 腔间隐式流动 → 同步区域与喉道施加压差。
    /// 喷射与带推力的扣减把反向推力加到气嘴顶点的`externalForces`。
    public func update(dt: Double, env: GasEnvironment, settings: PhysicsSettings, tensionScale: Double, nozzleOpen: Bool) {
        if isOwned {
            do { try updateChecked(dt:dt,env:env,settings:settings,tensionScale:tensionScale,nozzleOpen:nozzleOpen) }
            catch { latchOwnedGasFailure(error) }
            return
        }
        precondition(!hasSelectedDryGasReference, "Selected dry network requires updateChecked")
        try! updateChecked(dt:dt,env:env,settings:settings,tensionScale:tensionScale,nozzleOpen:nozzleOpen)
    }
    func updateChecked(dt: Double, env: GasEnvironment, settings: PhysicsSettings, tensionScale: Double, nozzleOpen: Bool,
                       preparedWetField: ((PreparedWetPhysicalField)->Void)? = nil) throws {
        do {
            if isOwned { try updateOwnedChecked(dt:dt,env:env,settings:settings,tensionScale:tensionScale,nozzleOpen:nozzleOpen) }
            else { try updateReferenceChecked(dt:dt,env:env,settings:settings,tensionScale:tensionScale,nozzleOpen:nozzleOpen,
                                             preparedWetField:preparedWetField) }
        } catch {
            if isOwned { latchOwnedGasFailure(error) }
            throw error
        }
    }
    var hasSharedWetPositiveCapacityPreset:Bool {
        ramps.contains { $0.contains { $0.origin == .explicitWetCapacityPreset &&
            ($0.deltaMoles > 0 || $0.deltaLiquid > 0) && $0.elapsed < $0.duration } }
    }
    var hasSharedWetTimedCapacityPreset:Bool {
        ramps.contains { $0.contains { $0.drainsLiquidToEmpty || $0.origin == .explicitWetCapacityPreset } }
    }
    private func updateReferenceChecked(dt: Double, env: GasEnvironment, settings: PhysicsSettings, tensionScale: Double, nozzleOpen: Bool,
                                        preparedWetField: ((PreparedWetPhysicalField)->Void)?) throws {
        try requireReferenceOperation("reference gas update")
        let regions=try balloon.legacyRegionReferences()

        try checkSelectedDryAdmission()
        if hasSelectedDryGasReference {
            guard dt.isFinite, dt > 0, env.pressure.isFinite, env.pressure > 0, env.rt.isFinite, env.rt > 0 else {
                throw SelectedDryFailure.invalidInventory
            }
        }
        try prepareSelectedDryGeometry()
        let rt = env.rt
        var ventedMoles = 0.0  // 本子步从气嘴带推力排出的摩尔数
        var ventedLiquid = 0.0  // 本子步从气嘴带推力排出的液体体积，m³
        // 1. 斜坡
        var returningToStandard = false
        for ci in chamberIndices {
            if ramps[ci].isEmpty { continue }
            for k in 0..<ramps[ci].count {
                let progressBefore = ramps[ci][k].progress
                // Use the compensated command clock for scheduled shared-water
                // input and emptying so their exact ledger completion runs at the
                // command boundary. The linear profile and dry clock stay intact.
                let ramp = ramps[ci][k]
                let wetCommandClock = regions[ci].selectedWetCavity != nil &&
                    (ramp.deltaLiquid > 0 || ramp.drainsLiquidToEmpty ||
                     ramp.selectedDryEmptyGoal != nil || ramp.origin == .explicitWetCapacityPreset)
                if wetCommandClock && ramp.deltaLiquid > 0 {
                    ramps[ci][k].sharedWetInputClockPrepared = true
                }
                let f = ramps[ci][k].advance(dt, compensatedLinearTime: wetCommandClock)
                if ramps[ci][k].selectedDryEmptyGoal != nil || ramps[ci][k].selectedDryQuinticArrival {
                    guard f.isFinite, f >= 0, f <= 1 else { throw SelectedDryFailure.invalidInventory }
                }
                let r = ramps[ci][k]
                returningToStandard = returningToStandard || r.isStandardReturn == true
                let dn = r.deltaMoles * f
                if dn > 0 {
                    mixtures[ci].add(species: r.species ?? .air, moles: dn, using: speciesCatalog)
                } else if dn < 0 {
                    let removed = -mixtures[ci].addProportionally(dn)
                    if let goal=r.selectedDryEmptyGoal, goal == currentSelectedDryEmptyGoal {
                        selectedDryEmptyScheduledRemoval[ci,default:0] += removed
                    }
                    if r.vented { ventedMoles += removed }
                }
                if let goal = r.selectedDryEmptyGoal, goal == currentSelectedDryEmptyGoal, r.isFinished {
                    // Complete the explicitly requested absolute-zero transfer.
                    // This is actual species removal with its ordinary returned
                    // accounting amount, never an epsilon/thermodynamic snap.
                    let before = mixtures[ci].moles
                    let remainder = mixtures[ci].totalMoles
                    guard remainder.isFinite, remainder >= 0 else { throw SelectedDryFailure.invalidInventory }
                    let removed = -mixtures[ci].addProportionally(-remainder)
                    if r.vented { ventedMoles += removed }
                    selectedDryLastEmptyCompletions.append(SelectedDryEmptyCompletion(goal:goal,chamber:ci,
                        speciesBeforeRemainderRemoval:before,speciesAfterRemainderRemoval:mixtures[ci].moles,
                        returnedRemainderRemoval:removed,returnedScheduledRemoval:selectedDryEmptyScheduledRemoval[ci,default:0]))
                }
                if r.deltaLiquid != 0 || r.drainsLiquidToEmpty, let wet=regions[ci].selectedWetCavity {
                    // The water holds its own volume: the ledger's capacity does
                    // not bind; the candidate's evaluation below decides.
                    let capacity=SelectedWetCavity.waterHeldCapacity
                    var stock=wet.stock
                    var output=max(-r.deltaLiquid*f,0)
                    if r.drainsLiquidToEmpty {
                        if r.isFinished {
                            // Exact final exchange, not an epsilon snap. The
                            // algebraic ledger removes its entire remainder.
                            stock=try stock.beginEmpty()
                            output=stock.volume.value
                        } else if let take=r.liquidDrainTake(from:progressBefore) {
                            output=stock.volume.value*take
                        } else {
                            let remaining=1-progressBefore
                            guard remaining > 0 else {throw SelectedDryFailure.invalidInventory}
                            output=stock.volume.value*min(f/remaining,1)
                        }
                    }
                    let proposal:LiquidInventoryProposal
                    if r.deltaLiquid > 0 && r.isFinished && !ramps[ci].contains(where:{$0.deltaLiquid > 0 && !$0.isFinished}) {
                        // Floating ramp fractions need not sum exactly to one.
                        // The final scheduled completion consumes the exact FIFO
                        // remainder, not another rounded delta*f or extra water.
                        proposal=try wet.stock.proposeCompletingQueuedInput(unverifiedCavityCapacity:capacity)
                    } else {
                        proposal=try stock.proposeBookkeepingPiece(pump:CubicMetres(max(r.deltaLiquid*f,0)),requestedOutput:CubicMetres(output),
                            unverifiedCavityCapacity:capacity)
                    }

                    let candidate=wet.replacingStock(proposal.candidate)
                    _ = try candidate.evaluate(points:balloon.positions,env:env)
                    // Only a physically evaluated candidate commits water; never
                    // clamp an over-capacity proposal into an accepted state.
                    regions[ci].selectedWetCavity=candidate
                    mixtures[ci].liquidVolume=proposal.candidate.volume.value
                    if r.vented {ventedLiquid += proposal.actualOutput.value}
                    continue
                }
                if r.deltaLiquid != 0 || r.drainsLiquidToEmpty {
                    let before = mixtures[ci].liquidVolume
                    if r.drainsLiquidToEmpty {
                        // 按剩余时长把当前水量匀速排空：最后一步`take`恰为1，无论中途被搬进来多少水都归零
                        let remainingBefore = max(1.0 - progressBefore, 0)
                        let take = r.liquidDrainTake(from: progressBefore)
                            ?? (remainingBefore > 1e-12 ? min(f / remainingBefore, 1.0) : 1.0)
                        mixtures[ci].liquidVolume = max(before * (1.0 - take), 0)
                    } else {
                        mixtures[ci].liquidVolume = max(before + r.deltaLiquid * f, 0)
                    }
                    if r.vented { ventedLiquid += max(before - mixtures[ci].liquidVolume, 0) }
                }
            }
            ramps[ci].removeAll { $0.isFinished }
        }
        if let goal = currentSelectedDryEmptyGoal,
           !ramps.contains(where: { $0.contains(where: { $0.selectedDryEmptyGoal == goal }) }) {
            selectedDryEmptySettlingAuthorized = !selectedDryLastEmptyCompletions.isEmpty
                && selectedDryLastEmptyCompletions.allSatisfy { $0.goal == goal }
            currentSelectedDryEmptyGoal = nil
        }
        // In a single chamber the inventory is shared, but the point where the
        // pump adds gas still determines which part of the membrane opens first.
        func notePumpFlow(_ amount: Double) {
            guard amount > 0 else { return }
            if settings.autoInflatePlacement == .uniform { balloon.noteUniformGasInjection() }
            else { balloon.noteGasInjection(at: nil) }
        }
        // 2. 自动充气：到标准即停
        if autoInflateEnabled && env.pressure > 0 {
            // 有液体在场或选的介质是液体时，「满没满」按同一份环境等效体积算，加的也是选定的介质。
            // 只看摩尔数会把纯水球一直当成空的，照着标准摩尔数往里打空气。
            let usesVolume = autoInflateSpecies.isLiquid || totalLiquidVolume > 0
            if usesVolume {
                // 停止点与禁止过充同一口径：标准形态的一份容量，液体按目标几何容量计价
                let remaining = max(1.0 - standardOccupancy(), 0)
                if remaining > 0 {
                    let goals = standardGoals()
                    let shares: [(Int, Double)]
                    if settings.autoInflatePlacement == .uniform {
                        let vTotal = chamberIndices.reduce(0.0) { $0 + regionStandardVolume(at:$1) }
                        shares = chamberIndices.map { ($0, regionStandardVolume(at:$0) / max(vTotal, 1e-12)) }
                    } else {
                        shares = [(nozzleChamber, 1.0)]
                    }
                    // 泵的额定流量是环境体积口径（Q2）：补气时折成摩尔数，补水时就是真实体积
                    if autoInflateSpecies.isLiquid {
                        let dv = min(settings.autoInflateRate * dt, remaining * goals.volume)
                        notePumpFlow(dv)
                        for (ci, f) in shares { mixtures[ci].liquidVolume += dv * f }
                    } else {
                        let dn = min(env.pressure * settings.autoInflateRate * dt / rt, remaining * goals.moles)
                        notePumpFlow(dn)
                        for (ci, f) in shares { mixtures[ci].add(species: autoInflateSpecies, moles: dn * f, using: speciesCatalog) }
                    }
                } else {
                    autoInflateEnabled = false
                }
            } else {
            let total = totalMoles
            if total < standardMoles {
                let rate = env.pressure * settings.autoInflateRate / rt
                let dn = min(rate * dt, standardMoles - total)
                notePumpFlow(dn)
                if settings.autoInflatePlacement == .uniform {
                    let vTotal = chamberIndices.reduce(0.0) { $0 + regionStandardVolume(at:$1) }
                    for ci in chamberIndices {
                        mixtures[ci].add(species: autoInflateSpecies, moles: dn * regionStandardVolume(at:ci) / max(vTotal, 1e-12), using: speciesCatalog)
                    }
                } else {
                    mixtures[nozzleChamber].add(species: autoInflateSpecies, moles: dn, using: speciesCatalog)
                }
            } else {
                autoInflateEnabled = false
            }
            }
        }
        // 3. 漏气（按体积比例；气嘴漏气带推力）
        if settings.skinLeakEnabled && env.pressure > 0 {
            let rate = env.pressure * settings.skinLeakRate / rt
            let vols = chamberIndices.map { regions[$0].volume() }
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
        if settings.overInflationRecoverySlider > 0 && !returningToStandard {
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
        try syncRegionsChecked()
        // 5. 腔平衡压差
        for ci in chamberIndices {
            let region = regions[ci]
            chamberPressures[ci] = try region.checkedEquilibriumPressure(points:balloon.solverPositions,env: env, law: law, tensionScale: tensionScale)
        }
        // 6. 喷射（气嘴打开且所连腔有正压差）
        jet = .inactive
        if let nz = balloon.nozzle {
            let ci = nz.chamberIndex
            let dp = chamberPressures[ci]
            let mix = mixtures[ci]
            let pAbs = env.pressure + dp
            let lipMid = (balloon.solverPositions[nz.lipA] + balloon.solverPositions[nz.lipB]) * 0.5
            let knotMid = (balloon.solverPositions[nz.knotA] + balloon.solverPositions[nz.knotB]) * 0.5
            let axis = (lipMid - knotMid).normalized(or: Vector2(x: 0, y: -1))
            let lipWidth = balloon.solverPositions[nz.lipA].distance(to: balloon.solverPositions[nz.lipB])
            let nozzleDepth = regions[nz.regionIndex].depth()
            let orificeArea = Double.pi * lipWidth * nozzleDepth / 4.0
            let orificeDiameter = (4.0 * orificeArea / Double.pi).squareRoot()
            // 排出的是水还是气（设计5.2「液体沉底」的直接推论）：
            // 唇口在液面以下时出来的是水，在液面以上时出来的是气；腔里只有水时无条件出水。
            // 出水时驱动压差再加一段液柱静压ρ_liq·g·(h_液面 - h_唇口)：托里拆利口径的出口在唇口，不在液面。
            let discharge = lipDischarge(env: env, preparedWetField:preparedWetField)
            let dischargesLiquid = discharge.dischargesLiquid
            let dpDrive = dp + discharge.head
            if nozzleOpen && dpDrive > 0 && pAbs > 0 && (mix.totalMoles > 0 || mix.liquidVolume > 0) {
                let rhoIn: Double
                if !dischargesLiquid {
                    rhoIn = pAbs * meanMolarMass(of: mix) / rt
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
                    thrust = dn / dt * meanMolarMass(of: mix) * vJet
                } else {
                    var dv = min(q * dt, mix.liquidVolume)
                    if let wet=regions[ci].selectedWetCavity {
                        // Request the jet's own volume: the exact ledger clamps an
                        // output that reaches the whole stock to that stock. Clamped
                        // to the rounded volume first, the request left the stock's
                        // sub-ULP tail (round pure-water deflate: 6.6e-24 m^3), a
                        // layer the hydrostatic solve refuses as unresolved.
                        let proposal=try wet.stock.proposeBookkeepingPiece(pump:.zero,requestedOutput:CubicMetres(q * dt),
                            unverifiedCavityCapacity:SelectedWetCavity.waterHeldCapacity)
                        let candidate=wet.replacingStock(proposal.candidate)
                        _ = try candidate.evaluate(points:balloon.positions,env:env)
                        regions[ci].selectedWetCavity=candidate
                        mixtures[ci].liquidVolume=proposal.candidate.volume.value
                        dv=proposal.actualOutput.value
                    } else {mixtures[ci].liquidVolume -= dv}
                    thrust = dv / dt * PhysicsConstants.waterDensity * vJet
                }
                jet = JetState(isActive: true, speed: vJet, flowRate: q, orificeDiameter: orificeDiameter, origin: lipMid, axis: axis)
                applyThrust(-thrust, axis: axis, nozzle: nz)
            }
            if ventedMoles > 0 && dp > 0 {
                // 带推力的扣减：F = ṅ·M·v_jet
                let rhoIn = pAbs * meanMolarMass(of: mix) / rt
                let vJet = rhoIn > 0 ? (2.0 * dp / rhoIn).squareRoot() : 0
                applyThrust(-(ventedMoles / dt) * meanMolarMass(of: mix) * vJet, axis: axis, nozzle: nz)
            }
            if ventedLiquid > 0 && dpDrive > 0 && dt > 0 {
                // 向外放水：与喷流同一托里拆利口径，密度取水，推力来自实际排出的水质量ṁ = ρ·V̇。
                // 不把水的体积折成摩尔数再乘气体摩尔质量，那样得到的既不是真实质量也不是真实速度。
                let vJet = (2.0 * dpDrive / PhysicsConstants.waterDensity).squareRoot()
                applyThrust(-(ventedLiquid / dt) * PhysicsConstants.waterDensity * vJet, axis: axis, nozzle: nz)
            }
            try syncRegionsChecked()
        }
        // 6.5 腔间液体流动（重力驱动，见`transferLiquid`）
        if transferLiquid(dt: dt, env: env) { try syncRegionsChecked() }
        // 7. 腔间隐式流动
        var gasChangedAfterReadout = false
        if !links.isEmpty {
            try solveFlowChecked(dt: dt, env: env, tensionScale: tensionScale)
            gasChangedAfterReadout = true
        }
        if jet.isActive || ventedMoles > 0 || ventedLiquid > 0 { gasChangedAfterReadout = true }
        try syncRegionsChecked()
        // 8. 喉道施加压差 = 相邻腔平衡压差平均（气量在第5步读数后未变时复用读数，省一次A_eq二分）
        if gasChangedAfterReadout {
            for ci in chamberIndices {
                chamberPressures[ci] = try regions[ci].checkedEquilibriumPressure(points:balloon.solverPositions,env: env, law: law, tensionScale: tensionScale)
            }
        }
        for (ti, throat) in regions.enumerated() where throat.isThroat {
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
                    let touching = chamberIndices.filter { regions[$0].vertexIDs.contains { tset.contains($0) } }
                    if !touching.isEmpty {
                        throat.imposedPressure = max(touching.reduce(0.0) { $0 + chamberPressures[$1] } / Double(touching.count), 0)
                    }
                }
            } else {
                throat.imposedPressure = max(sum / Double(count), 0)
            }
        }
    }

    private func updateOwnedChecked(dt: Double, env: GasEnvironment, settings: PhysicsSettings, tensionScale: Double, nozzleOpen: Bool) throws {
        try requireOwnedDryScope()
        guard !autoInflateSpecies.isLiquid, (self.currentSelectedDryEmptyGoal == nil || allowsOwnedEmpty),
              orificeDischargeCoefficient.isFinite, orificeDischargeCoefficient >= 0,
              ramps.allSatisfy({$0.allSatisfy({$0.deltaLiquid == 0 && !$0.drainsLiquidToEmpty
                  && ($0.selectedDryEmptyGoal == nil || allowsOwnedEmpty) && !($0.species?.isLiquid ?? false)})}) else {
            throw OwnedGasFailure.unsupported("owned liquid or empty ramp")
        }
        var mixtures=self.mixtures
        var ramps=self.ramps
        var chamberPressures=self.chamberPressures
        var jet=self.jet
        var autoInflateEnabled=self.autoInflateEnabled
        var currentSelectedDryEmptyGoal=self.currentSelectedDryEmptyGoal
        var selectedDryEmptyScheduledRemoval=self.selectedDryEmptyScheduledRemoval
        var selectedDryLastEmptyCompletions=self.selectedDryLastEmptyCompletions
        var selectedDryEmptySettlingAuthorized=self.selectedDryEmptySettlingAuthorized
        var inputs=try balloon.solverRegionInputs()
        func syncStagedRegions() throws {
            try validateOwnedInventory(mixtures)
            try balloon.applyOwnedGasState(mixtures.enumerated().map {
                OwnedRegionGasState(index:$0.offset,mixture:$0.element)
            })
            inputs=try balloon.solverRegionInputs()
        }
        func applyStagedThrust(_ magnitude:Double,axis:Vector2,nozzle:NozzleDescriptor) throws {
            try validateOwnedInventory(mixtures)
            try balloon.accumulateOwnedNozzleThrust(magnitude,axis:axis)
        }

        try checkSelectedDryAdmission()
        if hasSelectedDryGasReference {
            guard dt.isFinite, dt > 0, env.pressure.isFinite, env.pressure > 0, env.rt.isFinite, env.rt > 0 else {
                throw SelectedDryFailure.invalidInventory
            }
        }
        try prepareSelectedDryGeometry()
        let rt = env.rt
        var ventedMoles = 0.0  // 本子步从气嘴带推力排出的摩尔数
        var ventedLiquid = 0.0  // 本子步从气嘴带推力排出的液体体积，m³
        // 1. 斜坡
        var returningToStandard = false
        for ci in chamberIndices {
            if ramps[ci].isEmpty { continue }
            for k in 0..<ramps[ci].count {
                let progressBefore = ramps[ci][k].progress
                let f = ramps[ci][k].advance(dt)
                if ramps[ci][k].selectedDryEmptyGoal != nil || ramps[ci][k].selectedDryQuinticArrival {
                    guard f.isFinite, f >= 0, f <= 1 else { throw SelectedDryFailure.invalidInventory }
                }
                let r = ramps[ci][k]
                returningToStandard = returningToStandard || r.isStandardReturn == true
                let dn = r.deltaMoles * f
                if dn > 0 {
                    mixtures[ci].add(species: r.species ?? .air, moles: dn, using: speciesCatalog)
                } else if dn < 0 {
                    let removed = -mixtures[ci].addProportionally(dn)
                    if let goal=r.selectedDryEmptyGoal, goal == currentSelectedDryEmptyGoal {
                        selectedDryEmptyScheduledRemoval[ci,default:0] += removed
                    }
                    if r.vented { ventedMoles += removed }
                }
                if let goal = r.selectedDryEmptyGoal, goal == currentSelectedDryEmptyGoal, r.isFinished {
                    // Complete the explicitly requested absolute-zero transfer.
                    // This is actual species removal with its ordinary returned
                    // accounting amount, never an epsilon/thermodynamic snap.
                    let before = mixtures[ci].moles
                    let remainder = mixtures[ci].totalMoles
                    guard remainder.isFinite, remainder >= 0 else { throw SelectedDryFailure.invalidInventory }
                    let removed = -mixtures[ci].addProportionally(-remainder)
                    if r.vented { ventedMoles += removed }
                    selectedDryLastEmptyCompletions.append(SelectedDryEmptyCompletion(goal:goal,chamber:ci,
                        speciesBeforeRemainderRemoval:before,speciesAfterRemainderRemoval:mixtures[ci].moles,
                        returnedRemainderRemoval:removed,returnedScheduledRemoval:selectedDryEmptyScheduledRemoval[ci,default:0]))
                }
                if r.deltaLiquid != 0 || r.drainsLiquidToEmpty {
                    let before = mixtures[ci].liquidVolume
                    if r.drainsLiquidToEmpty {
                        // 按剩余时长把当前水量匀速排空：最后一步`take`恰为1，无论中途被搬进来多少水都归零
                        let remainingBefore = max(1.0 - progressBefore, 0)
                        let take = r.liquidDrainTake(from: progressBefore)
                            ?? (remainingBefore > 1e-12 ? min(f / remainingBefore, 1.0) : 1.0)
                        mixtures[ci].liquidVolume = max(before * (1.0 - take), 0)
                    } else {
                        mixtures[ci].liquidVolume = max(before + r.deltaLiquid * f, 0)
                    }
                    if r.vented { ventedLiquid += max(before - mixtures[ci].liquidVolume, 0) }
                }
            }
            ramps[ci].removeAll { $0.isFinished }
        }
        if let goal = currentSelectedDryEmptyGoal,
           !ramps.contains(where: { $0.contains(where: { $0.selectedDryEmptyGoal == goal }) }) {
            selectedDryEmptySettlingAuthorized = !selectedDryLastEmptyCompletions.isEmpty
                && selectedDryLastEmptyCompletions.allSatisfy { $0.goal == goal }
            currentSelectedDryEmptyGoal = nil
        }
        // 2. 自动充气：到标准即停
        if autoInflateEnabled && env.pressure > 0 {
            // 有液体在场或选的介质是液体时，「满没满」按同一份环境等效体积算，加的也是选定的介质。
            // 只看摩尔数会把纯水球一直当成空的，照着标准摩尔数往里打空气。
            let usesVolume = autoInflateSpecies.isLiquid || mixtures.contains { $0.liquidVolume > 0 }
            if usesVolume {
                // 停止点与禁止过充同一口径：标准形态的一份容量，液体按目标几何容量计价
                let remaining = max(1.0 - standardOccupancy(), 0)
                if remaining > 0 {
                    let goals = standardGoals()
                    let shares: [(Int, Double)]
                    if settings.autoInflatePlacement == .uniform {
                        let vTotal = chamberIndices.reduce(0.0) { $0 + inputs[$1].standardVolume }
                        shares = chamberIndices.map { ($0, inputs[$0].standardVolume / max(vTotal, 1e-12)) }
                    } else {
                        shares = [(nozzleChamber, 1.0)]
                    }
                    // 泵的额定流量是环境体积口径（Q2）：补气时折成摩尔数，补水时就是真实体积
                    if autoInflateSpecies.isLiquid {
                        let dv = min(settings.autoInflateRate * dt, remaining * goals.volume)
                        for (ci, f) in shares { mixtures[ci].liquidVolume += dv * f }
                    } else {
                        let dn = min(env.pressure * settings.autoInflateRate * dt / rt, remaining * goals.moles)
                        for (ci, f) in shares { mixtures[ci].add(species: autoInflateSpecies, moles: dn * f, using: speciesCatalog) }
                    }
                } else {
                    autoInflateEnabled = false
                }
            } else {
            let total = mixtures.reduce(0.0) { $0 + $1.totalMoles }
            if total < standardMoles {
                let rate = env.pressure * settings.autoInflateRate / rt
                let dn = min(rate * dt, standardMoles - total)
                if settings.autoInflatePlacement == .uniform {
                    let vTotal = chamberIndices.reduce(0.0) { $0 + inputs[$1].standardVolume }
                    for ci in chamberIndices {
                        mixtures[ci].add(species: autoInflateSpecies, moles: dn * inputs[ci].standardVolume / max(vTotal, 1e-12), using: speciesCatalog)
                    }
                } else {
                    mixtures[nozzleChamber].add(species: autoInflateSpecies, moles: dn, using: speciesCatalog)
                }
            } else {
                autoInflateEnabled = false
            }
            }
        }
        // 3. 漏气（按体积比例；气嘴漏气带推力）
        if settings.skinLeakEnabled && env.pressure > 0 {
            let rate = env.pressure * settings.skinLeakRate / rt
            let vols = chamberIndices.map { inputs[$0].volume }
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
        if settings.overInflationRecoverySlider > 0 && !returningToStandard {
            let total = mixtures.reduce(0.0) { $0 + $1.totalMoles }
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
        try syncStagedRegions()
        // 5. 腔平衡压差
        for ci in chamberIndices {
            let region = inputs[ci]
            chamberPressures[ci] = try balloon.evaluateOwnedRegionPressure(index:ci,env:env,tensionScale:tensionScale)
        }
        // 6. 喷射（气嘴打开且所连腔有正压差）
        jet = .inactive
        if let nz = balloon.nozzle {
            let ci = nz.chamberIndex
            let dp = chamberPressures[ci]
            let mix = mixtures[ci]
            let pAbs = env.pressure + dp
            let lipMid = (balloon.solverPositions[nz.lipA] + balloon.solverPositions[nz.lipB]) * 0.5
            let knotMid = (balloon.solverPositions[nz.knotA] + balloon.solverPositions[nz.knotB]) * 0.5
            let axis = (lipMid - knotMid).normalized(or: Vector2(x: 0, y: -1))
            let lipWidth = balloon.solverPositions[nz.lipA].distance(to: balloon.solverPositions[nz.lipB])
            let nozzleDepth = inputs[nz.regionIndex].depth
            let orificeArea = Double.pi * lipWidth * nozzleDepth / 4.0
            let orificeDiameter = (4.0 * orificeArea / Double.pi).squareRoot()
            // 排出的是水还是气（设计5.2「液体沉底」的直接推论）：
            // 唇口在液面以下时出来的是水，在液面以上时出来的是气；腔里只有水时无条件出水。
            // 出水时驱动压差再加一段液柱静压ρ_liq·g·(h_液面 - h_唇口)：托里拆利口径的出口在唇口，不在液面。
            let discharge = (dischargesLiquid:false,head:0.0) // admitted selected dry state
            let dischargesLiquid = discharge.dischargesLiquid
            let dpDrive = dp + discharge.head
            if nozzleOpen && dpDrive > 0 && pAbs > 0 && (mix.totalMoles > 0 || mix.liquidVolume > 0) {
                let rhoIn: Double
                if !dischargesLiquid {
                    rhoIn = pAbs * meanMolarMass(of: mix) / rt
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
                    thrust = dn / dt * meanMolarMass(of: mix) * vJet
                } else {
                    let dv = min(q * dt, mix.liquidVolume)
                    mixtures[ci].liquidVolume -= dv
                    thrust = dv / dt * PhysicsConstants.waterDensity * vJet
                }
                jet = JetState(isActive: true, speed: vJet, flowRate: q, orificeDiameter: orificeDiameter, origin: lipMid, axis: axis)
                try applyStagedThrust(-thrust, axis: axis, nozzle: nz)
            }
            if ventedMoles > 0 && dp > 0 {
                // 带推力的扣减：F = ṅ·M·v_jet
                let rhoIn = pAbs * meanMolarMass(of: mix) / rt
                let vJet = rhoIn > 0 ? (2.0 * dp / rhoIn).squareRoot() : 0
                try applyStagedThrust(-(ventedMoles / dt) * meanMolarMass(of: mix) * vJet, axis: axis, nozzle: nz)
            }
            if ventedLiquid > 0 && dpDrive > 0 && dt > 0 {
                // 向外放水：与喷流同一托里拆利口径，密度取水，推力来自实际排出的水质量ṁ = ρ·V̇。
                // 不把水的体积折成摩尔数再乘气体摩尔质量，那样得到的既不是真实质量也不是真实速度。
                let vJet = (2.0 * dpDrive / PhysicsConstants.waterDensity).squareRoot()
                try applyStagedThrust(-(ventedLiquid / dt) * PhysicsConstants.waterDensity * vJet, axis: axis, nozzle: nz)
            }
            try syncStagedRegions()
        }
        // 6.5 腔间液体流动（重力驱动，见`transferLiquid`）
        guard !mixtures.contains(where:{$0.liquidVolume > 0}) else { throw OwnedGasFailure.unsupported("owned liquid transfer") }
        // 7. 腔间隐式流动
        var gasChangedAfterReadout = false
        if !links.isEmpty {
            throw OwnedGasFailure.unsupported("owned shared gas links")
        }
        if jet.isActive || ventedMoles > 0 || ventedLiquid > 0 { gasChangedAfterReadout = true }
        try syncStagedRegions()
        // 8. 喉道施加压差 = 相邻腔平衡压差平均（气量在第5步读数后未变时复用读数，省一次A_eq二分）
        if gasChangedAfterReadout {
            for ci in chamberIndices {
                chamberPressures[ci] = try balloon.evaluateOwnedRegionPressure(index:ci,env:env,tensionScale:tensionScale)
            }
        }
        for (ti, throat) in inputs.enumerated() where throat.isThroat {
            var sum = 0.0
            var count = 0
            for link in links where link.throat == ti {
                sum += chamberPressures[link.chamberA] + chamberPressures[link.chamberB]
                count += 2
            }
            if count == 0 {
                // 气嘴区等末端喉道：承受所连腔的压差
                if let nz = balloon.nozzle, nz.regionIndex == ti {
                    try balloon.applyOwnedRegionTarget(index:ti,mutation:.imposedPressure(max(chamberPressures[nz.chamberIndex], 0)))
                } else {
                    let tset = Set(throat.vertexIDs)
                    let touching = chamberIndices.filter { inputs[$0].vertexIDs.contains { tset.contains($0) } }
                    if !touching.isEmpty {
                        try balloon.applyOwnedRegionTarget(index:ti,mutation:.imposedPressure(max(touching.reduce(0.0) { $0 + chamberPressures[$1] } / Double(touching.count), 0)))
                    }
                }
            } else {
                try balloon.applyOwnedRegionTarget(index:ti,mutation:.imposedPressure(max(sum / Double(count), 0)))
            }
        }
    
        try validateOwnedInventory(mixtures)
        self.mixtures=mixtures; self.ramps=ramps; self.chamberPressures=chamberPressures
        self.jet=jet
        self.currentSelectedDryEmptyGoal=currentSelectedDryEmptyGoal
        self.selectedDryEmptyScheduledRemoval=selectedDryEmptyScheduledRemoval
        self.selectedDryLastEmptyCompletions=selectedDryLastEmptyCompletions
        self.selectedDryEmptySettlingAuthorized=selectedDryEmptySettlingAuthorized
        // This flag only transitions to false in update. Its mutation is part of
        // the admitted staged commit, not a second nonthrow command setter.
        storedAutoInflateEnabled=autoInflateEnabled
    }

    /// 自动充气的物种：用世界设定的「下一次充气气体」，由调用方设置。
    private var storedAutoInflateSpecies: GasSpecies = .air
    public var autoInflateSpecies: GasSpecies {
        get { storedAutoInflateSpecies }
        set {
            if isOwned {
                do {
                    try requireOwnedDryScope()
                    guard !newValue.isLiquid else { throw OwnedGasFailure.unsupported("owned liquid inlet") }
                    try balloon.beginOwnedGasCommandMutation()
                } catch { latchOwnedGasFailure(error); return }
            }
            storedAutoInflateSpecies=newValue
        }
    }

    /// 喷射反向推力按质量比例分摊到整只气球（等效于作用在气嘴、方向沿气嘴轴的体力）。
    /// 设计5.2写「施于气嘴顶点」，但4个气嘴顶点总质量约1 g，0.3 N的推力会让它们每子步获得米每秒级速度增量并被甩进主体；
    /// 推力方向经过气球中心附近，力矩本就很小，按质量分摊后加速度均匀且稳定。
    private func applyThrust(_ magnitude: Double, axis: Vector2, nozzle nz: NozzleDescriptor) {
        let total = balloon.totalMass
        if total <= 0 { return }
        for i in 0..<balloon.vertexCount {
            balloon.externalForces[i] += axis * (magnitude * balloon.solverMasses[i] / total)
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
        if isOwned {
            do { try requireOwnedDryScope(); return false }
            catch { latchOwnedGasFailure(error); return false }
        }
        let regions:[Region]
        do { regions=try balloon.legacyRegionReferences() }
        catch { latchOwnedGasFailure(error); return false }
        if !GasNetwork.liquidFlowBetweenChambers || links.isEmpty { return false }
        let g = env.gravity.length
        if g <= 0 { return false }
        if !mixtures.contains(where: { $0.liquidVolume > 0 }) { return false }
        let down = env.gravity * (1.0 / g)
        var level = [Int: Double]()
        for ci in chamberIndices {
            let r = regions[ci]
            if let s = balloon.liquidSurface(region: r, down: down) {
                level[ci] = s.level
            } else {
                // 无液体的腔：液面记作腔内最低点，水可以流进来
                level[ci] = r.vertexIDs.map { -balloon.solverPositions[$0].dot(down) }.min() ?? 0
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
                let t = regions[ti]
                let w = 2.0 * max(t.area, 0) / max(t.perimeter, 1e-9)
                gap = Double.pi * w * t.depth() / 4.0
                sill = t.vertexIDs.map { -balloon.solverPositions[$0].dot(down) }.min() ?? -Double.infinity
            } else {
                // 直接相邻（无喉道）：按两腔较小的平均深度当通道深度，宽度取较小腔的水力宽度
                let ra = regions[link.chamberA], rb = regions[link.chamberB]
                let small = ra.area <= rb.area ? ra : rb
                let w = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
                gap = Double.pi * w * min(ra.meanDepth(), rb.meanDepth()) / 4.0
            }
            if gap <= 0 { continue }
            let head = hiLevel - max(loLevel, sill)
            if head <= 0 { continue }
            var dv = orificeDischargeCoefficient * gap * (2.0 * g * head).squareRoot() * dt
            dv = min(dv, 0.25 * mixtures[hi].liquidVolume)
            let rLo = regions[lo]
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
        if isOwned {
            latchOwnedGasFailure(OwnedGasFailure.unsupported("shared gas flow")); return
        }
        precondition(!hasSelectedDryGasReference, "Selected dry flow requires checked API")
        try! solveFlowChecked(dt:dt,env:env,tensionScale:tensionScale)
    }
    private func solveFlowChecked(dt: Double, env: GasEnvironment, tensionScale: Double) throws {
        try requireReferenceOperation("shared gas flow")
        let regions=try balloon.legacyRegionReferences()
        let k = chamberIndices.count
        if k < 2 { return }
        var index = [Int: Int]()
        for (i, ci) in chamberIndices.enumerated() { index[ci] = i }
        var dp = [Double](repeating: 0, count: k)
        var sens = [Double](repeating: 0, count: k)
        for (i, ci) in chamberIndices.enumerated() {
            let region = regions[ci]
            let n = region.moles
            dp[i] = try region.checkedEquilibriumPressure(points:balloon.solverPositions,moles: n, env: env, law: law, tensionScale: tensionScale)
            let eps = max(1e-3 * n, 1e-7)
            sens[i] = (try region.checkedEquilibriumPressure(points:balloon.solverPositions,moles: n + eps, env: env, law: law, tensionScale: tensionScale) - dp[i]) / eps
            sens[i] = max(sens[i], 0)
        }
        // 导通率（含w³）
        var cond = [Double](repeating: 0, count: links.count)
        for (li, link) in links.enumerated() {
            var c = link.baseConductance
            if throatWidthDependence, let ti = link.throat {
                let throat = regions[ti]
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
                  + " n=" + chamberIndices.map { String(format: "%.3g", regions[$0].moles) }.joined(separator: ","))
        }
        // 保护：任一腔不能扣掉超过95%的气量，整体等比例缩小
        // 空腔本来就出不了气（逐连接的take会夹住），不能因为它出现在「要失去气体」的名单里就把整网流动清零：
        // 否则气嘴腔被放空后，邻腔的气再也流不进来，放气就此卡死（决策111）。
        var scale = 1.0
        for (i, ci) in chamberIndices.enumerated() where delta[i] < 0 {
            let n = regions[ci].moles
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
    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_fixedSlotMolarMass=fixedSlotMolarMass;let tx_speciesCatalog=speciesCatalog
        let tx_ownedGasFailure=ownedGasFailure;let tx_mixtures=mixtures;let tx_links=links;let tx_storedThroatWidthDependence=storedThroatWidthDependence;let tx_storedAutoInflateEnabled=storedAutoInflateEnabled;let tx_storedOrificeDischargeCoefficient=storedOrificeDischargeCoefficient
        let tx_chamberPressures=chamberPressures;let tx_jet=jet;let tx_ramps=ramps;let tx_selectedDryMutationFailure=selectedDryMutationFailure;let tx_currentSelectedDryEmptyGoal=currentSelectedDryEmptyGoal;let tx_selectedDryEmptyScheduledRemoval=selectedDryEmptyScheduledRemoval
        let tx_selectedDryLastEmptyCompletions=selectedDryLastEmptyCompletions;let tx_selectedDryEmptySettlingAuthorized=selectedDryEmptySettlingAuthorized;let tx_storedAutoInflateSpecies=storedAutoInflateSpecies
        func transactionalRestore() {
            fixedSlotMolarMass=tx_fixedSlotMolarMass;speciesCatalog=tx_speciesCatalog
            ownedGasFailure=tx_ownedGasFailure;mixtures=tx_mixtures;links=tx_links;storedThroatWidthDependence=tx_storedThroatWidthDependence;storedAutoInflateEnabled=tx_storedAutoInflateEnabled;storedOrificeDischargeCoefficient=tx_storedOrificeDischargeCoefficient
            chamberPressures=tx_chamberPressures;jet=tx_jet;ramps=tx_ramps;selectedDryMutationFailure=tx_selectedDryMutationFailure;currentSelectedDryEmptyGoal=tx_currentSelectedDryEmptyGoal;selectedDryEmptyScheduledRemoval=tx_selectedDryEmptyScheduledRemoval
            selectedDryLastEmptyCompletions=tx_selectedDryLastEmptyCompletions;selectedDryEmptySettlingAuthorized=tx_selectedDryEmptySettlingAuthorized;storedAutoInflateSpecies=tx_storedAutoInflateSpecies
        }
        return transactionalRestore
    }
    // END transactional capture
}

// MARK: - Diagnostic bounded inventory persistence (no World/App activation)
extension GasNetwork {
    /// Call only on the simulation owner. Count checks precede archive allocation.
    public func captureOrdinaryFluidArchive() throws -> Ordinary1xFluidArchive {
        try requireReferenceOperation("captureOrdinaryFluidArchive")
        guard !hasSelectedDryGasReference else { throw SelectedDryFailure.persistenceUnsupported }
        try Ordinary1xFluidArchive.validateRuntimeRegistry()
        guard (1...Ordinary1xFluidArchive.maximumRegions).contains(mixtures.count),
              ramps.count == mixtures.count else { throw Ordinary1xFluidArchive.Failure.countLimit }
        var count = 0
        for regionRamps in ramps {
            guard regionRamps.count <= Ordinary1xFluidArchive.maximumRampsPerBody - count else {
                throw Ordinary1xFluidArchive.Failure.countLimit
            }
            count += regionRamps.count
        }
        let pending = ramps.map { regionRamps in
            regionRamps.map { ramp in
                // The ordinary archive has no profile field: an empty-end ramp is stored as
                // its exact remaining gas spread linearly over its remaining time.
                if ramp.emptyEnd != nil, ramp.duration > 0, ramp.elapsed > 0, ramp.elapsed < ramp.duration {
                    return Ordinary1xFluidArchive.Ramp(deltaMoles: ramp.deltaMoles * ramp.remainingFraction(ramp.elapsed / ramp.duration),
                        speciesID: ramp.species?.rawValue, deltaLiquid: ramp.deltaLiquid,
                        duration: ramp.duration - ramp.elapsed, elapsed: 0,
                        vented: ramp.vented, drainsLiquidToEmpty: ramp.drainsLiquidToEmpty)
                }
                return Ordinary1xFluidArchive.Ramp(deltaMoles: ramp.deltaMoles, speciesID: ramp.species?.rawValue,
                    deltaLiquid: ramp.deltaLiquid, duration: ramp.duration, elapsed: ramp.elapsed,
                    vented: ramp.vented, drainsLiquidToEmpty: ramp.drainsLiquidToEmpty)
            }
        }
        let archive = Ordinary1xFluidArchive(chamberIndices: chamberIndices, mixtures: mixtures,
            autoInflateSpeciesID: autoInflateSpecies.rawValue, autoInflateEnabled: autoInflateEnabled,
            pendingByRegion: pending)
        try archive.validate(regionCount: mixtures.count, actualChambers: chamberIndices)
        return archive
    }

    /// Validate and resolve the complete payload before assigning any live field.
    public func restoreOrdinaryFluidArchive(_ archive: Ordinary1xFluidArchive) throws {
        try requireReferenceOperation("restoreOrdinaryFluidArchive")
        guard !hasSelectedDryGasReference else { throw SelectedDryFailure.persistenceUnsupported }
        try archive.validate(regionCount: mixtures.count, actualChambers: chamberIndices)
        try Ordinary1xFluidArchive.validateRuntimeRegistry()
        guard let inlet = GasSpecies(rawValue: archive.autoInflateSpeciesID) else {
            throw Ordinary1xFluidArchive.Failure.unsupportedRegistry
        }
        let pending: [[GasRamp]] = try archive.pendingByRegion.map { regionRamps in
            try regionRamps.map { ramp in
                let species: GasSpecies?
                if let id = ramp.speciesID {
                    guard let resolved = GasSpecies(rawValue: id), !resolved.isLiquid else {
                        throw Ordinary1xFluidArchive.Failure.unsupportedRegistry
                    }
                    species = resolved
                } else { species = nil }
                return GasRamp(deltaMoles: ramp.deltaMoles, species: species, deltaLiquid: ramp.deltaLiquid,
                    duration: ramp.duration, elapsed: ramp.elapsed, vented: ramp.vented,
                    drainsLiquidToEmpty: ramp.drainsLiquidToEmpty, origin: .restoredArchive)
            }
        }
        let contents = archive.mixtures
        mixtures = contents
        ramps = pending
        autoInflateSpecies = inlet
        autoInflateEnabled = archive.autoInflateEnabled
        try syncRegionsChecked()
    }
}

extension GasNetwork {
    /// World aggregate preflight before capture allocates any ramp values.
    func ordinaryFluidPendingRampCount() throws -> Int {
        guard (1...Ordinary1xFluidArchive.maximumRegions).contains(mixtures.count),
              ramps.count == mixtures.count else { throw Ordinary1xFluidArchive.Failure.countLimit }
        var count = 0
        for queue in ramps {
            guard queue.count <= Ordinary1xFluidArchive.maximumRampsPerBody - count else {
                throw Ordinary1xFluidArchive.Failure.countLimit
            }
            count += queue.count
        }
        return count
    }
}

// Collapsed recovery may not replace diagnostic fluid inventory with dominant gas.
extension GasNetwork {
    var ordinaryFluidRecoveryRequiresPreservation: Bool {
        mixtures.contains { $0.liquidVolume != 0 } || ramps.contains { queue in
            queue.contains { $0.deltaLiquid != 0 || $0.drainsLiquidToEmpty }
        }
    }
}

extension GasNetwork {
    func captureSelectedColdInventory(sizeMultiplier:Double,neckDefault:Double,neckOverride:Double?,
        emptyPolicy:SelectedDryEmptyExperimentPolicy,onsetPolicy:SelectedDryPresetInflationExperimentPolicy) throws -> SelectedDryColdInventoryArchive {
        try requireReferenceOperation("captureSelectedColdInventory")
        try checkSelectedDryAdmission()
        try selectedColdRequire(hasSelectedDryGasReference && selectedDryMutationFailure == nil
            && !ordinaryFluidRecoveryRequiresPreservation,"cold gas capture admission")
        let (descriptor,identity)=try balloon.selectedColdCaptureIdentity()
        let value=SelectedDryColdInventoryArchive(schemaVersion:1,restartPolicy:SelectedDryColdInventoryArchive.policy,
            descriptor:descriptor,selectedIdentity:identity,emptyPolicy:emptyPolicy.rawValue,onsetPolicy:onsetPolicy.rawValue,
            sizeMultiplier:try .init(sizeMultiplier),neckDefault:try .init(neckDefault),
            neckOverride:try neckOverride.map { try .init($0) },tied:balloon.isTied,
            regionNames:(try balloon.legacyRegionReferences()).map(\.name),chamberIndices:chamberIndices,
            speciesIDs:GasSpecies.gasSlots.map(\.rawValue),
            inventories:try mixtures.map { try $0.moles.map { try .init($0) } },
            autoInflateSpeciesID:autoInflateSpecies.rawValue,autoInflateEnabled:autoInflateEnabled)
        try value.validate();return value
    }
    func installSelectedColdInventory(_ archive:SelectedDryColdInventoryArchive) throws {
        try requireReferenceOperation("installSelectedColdInventory")
        try balloon.demandSelectedColdConstruction(archive)
        try selectedColdRequire(hasSelectedDryGasReference && selectedDryMutationFailure == nil
            && chamberIndices==archive.chamberIndices && (try balloon.legacyRegionReferences()).map(\.name)==archive.regionNames
            && GasSpecies.gasSlots.map(\.rawValue)==archive.speciesIDs,"cold runtime topology")
        guard let inlet=GasSpecies(rawValue:archive.autoInflateSpeciesID) else {
            throw SelectedDryColdFailure.refused("cold inlet")
        }
        let stocks=archive.inventories.map { values -> GasMixture in
            var mixture=GasMixture();mixture.moles=values.map(\.value);mixture.liquidVolume=0;return mixture
        }
        autoInflateSpecies=inlet;autoInflateEnabled=archive.autoInflateEnabled
        mixtures=stocks;ramps=Array(repeating:[],count:stocks.count)
        currentSelectedDryEmptyGoal=nil;selectedDryEmptyScheduledRemoval=[:]
        selectedDryLastEmptyCompletions=[];selectedDryEmptySettlingAuthorized=false
        try syncRegionsChecked()
    }
}


extension GasNetwork {
    /// Archive order is independent of the receiving world's gas slot order.
    struct OwnedGasCheckpointSlots {
        private static let implicitIDs = GasSpecies.builtInDefinitions.filter { !$0.isLiquid }.map(\.id)
        private let positions: [Int?]
        private let count: Int

        init(savedIDs: [String]?, activeIDs: [String], registeredIDs: Set<String>) throws {
            let source = savedIDs ?? Self.implicitIDs
            guard Set(source).count == source.count, Set(activeIDs).count == activeIDs.count,
                  source.allSatisfy({ !$0.isEmpty }) else { throw OwnedGasFailure.invalidInventory }
            let destination = Dictionary(uniqueKeysWithValues: activeIDs.enumerated().map { ($0.element, $0.offset) })
            positions = source.map { registeredIDs.contains($0) ? destination[$0] : nil }
            count = activeIDs.count
        }

        func remap(_ moles: [Double]) throws -> [Double] {
            guard moles.count == positions.count else { throw OwnedGasFailure.invalidInventory }
            var result = [Double](repeating: 0, count: count)
            for (source, amount) in moles.enumerated() {
                guard amount.isFinite, amount >= 0 else { throw OwnedGasFailure.invalidInventory }
                if let target = positions[source] {
                    result[target] = amount
                } else if amount != 0 {
                    // A gas in use needs its definition; do not silently turn it into air.
                    throw OwnedGasFailure.invalidInventory
                }
            }
            return result
        }
    }

    private struct OwnedSavedGas: Codable {
        let mixtures: [GasMixture], ramps: [[GasRamp]]
        var pressures: [Double]
        // Original owned saves have only the four built-in gas slots in built-in order.
        var speciesIDs: [String]? = nil
        let autoSpecies: GasSpecies, autoEnabled: Bool, jet: JetState
        let emptyGoal: UUID?, scheduledRemoval: [Int:Double]
        let completions: [SelectedDryEmptyCompletion], emptySettling: Bool
        let throatDependence: Bool?, dischargeCoefficient: Double?
        var links: [Link]?, standardMoles: [Double]?, maxMoles: [Double]?
        var sharedWetReference: SharedWetReferenceArchive? = nil
    }
    /// Total saved moles relative to the saved standard stock (1 when unknown).
    static func checkpointFillRatio(_ data: Data) throws -> Double {
        let saved = try JSONDecoder().decode(OwnedSavedGas.self, from: data)
        let total = saved.mixtures.map(\.totalMoles).reduce(0, +)
        let standard = saved.standardMoles?.reduce(0, +) ?? 0
        guard total.isFinite, standard.isFinite, standard > 0 else { return 1 }
        return total / standard
    }
    /// A Donut saved on the retired dedicated Donut recipe restores onto the general
    /// Donut: its saved species inventory, water and gas state are installed with this
    /// body's own capacity, links and material binding.
    func adoptMigratedCheckpointGas(_ data: Data, env: GasEnvironment, tensionScale: Double) throws {
        var saved = try JSONDecoder().decode(OwnedSavedGas.self, from: data)
        guard saved.mixtures.count == mixtures.count, saved.pressures.count == chamberPressures.count else {
            throw OwnedGasFailure.invalidInventory
        }
        saved.standardMoles = standardMolesPerChamber; saved.maxMoles = maxMolesPerChamber
        saved.links = links; saved.pressures = chamberPressures
        if let archive = saved.sharedWetReference {
            guard let ci = chamberIndices.first,
                  let binding = try balloon.legacyRegionReferences()[ci].selectedDryBinding else { throw OwnedGasFailure.invalidInventory }
            saved.sharedWetReference = SharedWetReferenceArchive(version: archive.version, material: binding.descriptor, ledger: archive.ledger)
        }
        try prepareSelectedDryGeometry()
        try restoreOwnedCheckpointGas(JSONEncoder().encode(saved))
        for ci in chamberIndices {
            chamberPressures[ci] = try balloon.evaluateOwnedRegionPressure(index: ci, env: env, tensionScale: tensionScale)
        }
    }
    func captureOwnedCheckpointGas() throws -> Data {
        try requireOwnedDryScope()
        var saved=OwnedSavedGas(mixtures:mixtures,ramps:ramps,
            pressures:chamberPressures,autoSpecies:autoInflateSpecies,autoEnabled:storedAutoInflateEnabled,
            jet:jet,emptyGoal:currentSelectedDryEmptyGoal,scheduledRemoval:selectedDryEmptyScheduledRemoval,
            completions:selectedDryLastEmptyCompletions,emptySettling:selectedDryEmptySettlingAuthorized,
            throatDependence:storedThroatWidthDependence,dischargeCoefficient:storedOrificeDischargeCoefficient,
            links:links,standardMoles:standardMolesPerChamber,maxMoles:maxMolesPerChamber)
        saved.speciesIDs = activeGasSlots.map(\.rawValue)
        if !isOwned, let region=try balloon.legacyRegionReferences().first(where:{$0.selectedWetCavity != nil}),
           let wet=region.selectedWetCavity,let binding=region.selectedDryBinding {
            try checkSharedWetReference(wet)
            saved.sharedWetReference=SharedWetReferenceArchive(version:"shared-sealed-reference-v2",material:binding.descriptor,ledger:wet.stock)
        }
        return try JSONEncoder().encode(saved)
    }
    func restoreOwnedCheckpointGas(_ data: Data) throws {
        try requireOwnedDryScope()
        let saved=try JSONDecoder().decode(OwnedSavedGas.self,from:data)
        // Bind archived quantities by species ID before comparing or installing a liquid ledger.
        guard saved.mixtures.count == mixtures.count else { throw OwnedGasFailure.invalidInventory }
        let activeIDs = activeGasSlots.map(\.rawValue)
        let slots = try OwnedGasCheckpointSlots(savedIDs: saved.speciesIDs, activeIDs: activeIDs,
            registeredIDs: speciesCatalog == nil ? Set(GasSpecies.registry.lazy.filter { !$0.isLiquid }.map(\.id)) : Set(activeIDs))
        let restoredMixtures = try saved.mixtures.map { input -> GasMixture in
            var result = input
            result.moles = try slots.remap(input.moles)
            return result
        }
        let restoredCompletions = try saved.completions.map {
            SelectedDryEmptyCompletion(goal: $0.goal, chamber: $0.chamber,
                speciesBeforeRemainderRemoval: try slots.remap($0.speciesBeforeRemainderRemoval),
                speciesAfterRemainderRemoval: try slots.remap($0.speciesAfterRemainderRemoval),
                returnedRemainderRemoval: $0.returnedRemainderRemoval,
                returnedScheduledRemoval: $0.returnedScheduledRemoval)
        }
        let restoredWet: SelectedWetCavity?
        if let archive=saved.sharedWetReference {
            guard !isOwned,["shared-sealed-reference-v1","shared-sealed-reference-v2"].contains(archive.version),
                  archive.version != "shared-sealed-reference-v2" || archive.ledger != nil,
                  chamberIndices.count==1,let ci=chamberIndices.first,
                  restoredMixtures.count==mixtures.count,!saved.autoEnabled,
                  saved.ramps.allSatisfy({$0.allSatisfy(Self.isSupportedSharedWetRamp)}) else {throw OwnedGasFailure.invalidInventory}
            let regions=try balloon.legacyRegionReferences()
            guard let binding=regions[ci].selectedDryBinding,binding.descriptor==archive.material else {
                throw OwnedGasFailure.invalidInventory
            }
            if let ledger=archive.ledger {
                let savedGases=try restoredMixtures[ci].moles.enumerated().filter{$0.element>0}.map {
                    try GasSpeciesAmount(speciesID:activeGasSlots[$0.offset].rawValue,moles:GasMoles($0.element))
                }
                guard ledger.volume.value==restoredMixtures[ci].liquidVolume,ledger.gasSpeciesMoles==savedGases else {throw OwnedGasFailure.invalidInventory}
            }
            restoredWet=try makeSharedWetReference(mixture:restoredMixtures[ci],region:regions[ci],ledger:archive.ledger)

        } else {restoredWet=nil}
        if isOwned {try validateOwnedInventory(restoredMixtures)}
        else {
            try requireReferenceOperation("restoreMixedCheckpointGas")
            guard restoredMixtures.count==mixtures.count,
                  restoredMixtures.enumerated().allSatisfy({ item in
                    let mixture=item.element
                    let waterAllowed:Bool
                    waterAllowed = restoredWet != nil && chamberIndices.contains(item.offset)
                    return (mixture.liquidVolume==0 || (waterAllowed && mixture.liquidVolume.isFinite && mixture.liquidVolume>0))
                        && mixture.moles.count==activeGasSlots.count && mixture.moles.allSatisfy({$0.isFinite && $0>=0})
                  }) else {
                throw OwnedGasFailure.invalidInventory
            }
        }
        guard saved.standardMoles.map({$0==standardMolesPerChamber}) ?? true,
              saved.maxMoles.map({$0==maxMolesPerChamber}) ?? true else {
            throw OwnedGasFailure.invalidInventory
        }
        guard saved.ramps.count==mixtures.count,saved.pressures.count==mixtures.count,
              saved.pressures.allSatisfy(\.isFinite),activeGasSlots.contains(saved.autoSpecies) else {
            throw OwnedGasFailure.invalidInventory
        }
        func validRestoredLiquidRamp(_ ramp:GasRamp)->Bool {
            if restoredWet != nil {return Self.isSupportedSharedWetRamp(ramp)}
            return ramp.deltaLiquid==0 && !ramp.drainsLiquidToEmpty
        }
        for queue in saved.ramps { for ramp in queue {
            guard ramp.deltaMoles.isFinite,ramp.duration.isFinite,ramp.duration>=0,
                  ramp.elapsed.isFinite,ramp.elapsed>=0,
                  validRestoredLiquidRamp(ramp),
                  ramp.species.map({ activeGasSlots.contains($0) }) ?? true else {
                throw OwnedGasFailure.invalidInventory
            }
        }}
        if let savedLinks=saved.links {
            guard savedLinks.count==links.count,zip(savedLinks,links).allSatisfy({
                $0.chamberA==$1.chamberA && $0.chamberB==$1.chamberB && $0.throat==$1.throat
                    && $0.baseConductance.isFinite && $0.baseConductance>=0
            }) else {throw OwnedGasFailure.invalidInventory}
        }
        if let value=saved.dischargeCoefficient {
            guard value.isFinite,value>=0 else {throw OwnedGasFailure.invalidInventory}
        }
        var restoredRamps = saved.ramps
        if let wet = restoredWet, let ci = chamberIndices.first {
            if restoredRamps[ci].count == 1 {
                try restoredRamps[ci][0].recoverLegacySharedWetInputClock(stock: wet.stock)
            } else if let index = restoredRamps[ci].indices.last,
                      restoredRamps[ci][index].wasPlainLegacyUserWaterRamp,
                      restoredRamps[ci].dropLast().allSatisfy({
                          $0.wasPlainLegacyUserWaterRamp &&
                              $0.verifiedLegacySharedWetInputClock(atTerminal: true) != nil
                      }) {
                // The previous command's plain clock can retain its terminal
                // residue after the FIFO has advanced. Leave these records on
                // their own finish path and recover only the last timer.
                try restoredRamps[ci][index].recoverLegacySharedWetInputClock(stock: wet.stock)
            }
        }
        // Commit optional parameters only after their complete input validation.
        if let savedLinks=saved.links {links=savedLinks}
        if let value=saved.throatDependence {storedThroatWidthDependence=value}
        if let value=saved.dischargeCoefficient {storedOrificeDischargeCoefficient=value}
        if let wet=restoredWet,let ci=chamberIndices.first {
            let regions=try balloon.legacyRegionReferences()
            regions[ci].selectedWetCavity=wet
        }
        mixtures=restoredMixtures;ramps=restoredRamps;chamberPressures=saved.pressures
        autoInflateSpecies=saved.autoSpecies;storedAutoInflateEnabled=saved.autoEnabled;jet=saved.jet
        currentSelectedDryEmptyGoal=saved.emptyGoal;selectedDryEmptyScheduledRemoval=saved.scheduledRemoval
        selectedDryLastEmptyCompletions=restoredCompletions;selectedDryEmptySettlingAuthorized=saved.emptySettling
        try syncRegionsChecked()
    }
}

extension GasNetwork {
    private static func isSupportedSharedWetRamp(_ ramp:GasRamp)->Bool {
        ramp.deltaMoles.isFinite && ramp.deltaLiquid.isFinite &&
        (ramp.deltaLiquid == 0 || (ramp.deltaMoles == 0 && ramp.species == nil)) &&
        (!ramp.drainsLiquidToEmpty || (ramp.deltaMoles == 0 && ramp.deltaLiquid == 0 && ramp.species == nil)) &&
        !(ramp.species?.isLiquid ?? false) && ramp.duration.isFinite && ramp.duration >= 0 &&
        ramp.elapsed.isFinite && ramp.elapsed >= 0 && (ramp.duration == 0 || ramp.elapsed <= ramp.duration)
    }
    private func checkSharedWetReference(_ wet:SelectedWetCavity) throws {
        let regions=try balloon.legacyRegionReferences()
        guard !isOwned, !autoInflateEnabled, !autoInflateSpecies.isLiquid,
              chamberIndices.count==1,links.isEmpty,
              let ci=chamberIndices.first, regions[ci].selectedWetCavity === wet,
              wet.validates(region:regions[ci]), mixtures[ci].liquidVolume==wet.stock.volume.value,
              mixtures[ci].totalMoles==regions[ci].moles,
              mixtures.enumerated().allSatisfy({$0.offset==ci || $0.element.isEmpty}),
              ramps.allSatisfy({$0.allSatisfy(Self.isSupportedSharedWetRamp)}) else {
            throw OwnedGasFailure.unsupported("shared wet reference inventory/topology mismatch")
        }
    }
    /// Explicit isolated future construction. Not called by dry/default World.
    /// Existing gas mixture remains the sole gas owner; one immutable water ledger
    /// is mirrored in its sole chamber for existing mass/serialization consumers.
    private func prepareSharedWetReference(water:Double,outer:[Int],holes:[[Int]],knots:[Int],
        lips:[Int],nozzleVertices:Set<Int>,env:GasEnvironment) throws -> (Int,Region,SelectedWetCavity) {
        guard !isOwned, chamberIndices.count==1,links.isEmpty,
              let ci=chamberIndices.first, !autoInflateEnabled,ramps.allSatisfy({$0.isEmpty}) else {
            throw OwnedGasFailure.unsupported("shared wet reference construction")
        }
        let regions=try balloon.legacyRegionReferences()
        let region=regions[ci]
        guard region.selectedWetCavity==nil,let binding=region.selectedDryBinding,
              mixtures.allSatisfy({$0.liquidVolume==0}) else {throw OwnedGasFailure.invalidInventory}
        // Initial mixed air/water increment uses the actual existing gas stock.
        // No species conversion and no independent App-side water archive.
        let gases=try mixtures[ci].moles.enumerated().filter{$0.element>0}.map { entry -> GasSpeciesAmount in
            return try GasSpeciesAmount(speciesID:activeGasSlots[entry.offset].rawValue,moles:GasMoles(entry.element))
        }
        let stock=try LiquidInventory(water:CubicMetres(water),gases:gases)
        let wet=SelectedWetCavity(stock:stock,reference:binding.evaluator,bodyIndices:region.vertexIDs,
            outer:outer,holes:holes,knots:knots,lips:lips,nozzleVertices:nozzleVertices,
            calibratedAreaCycles:region.boundaryDomain?.cycles,pressureDepthField:region.pressureDepthField)
        _ = try wet.evaluate(points:balloon.positions,env:env)
        return (ci,region,wet)
    }
    /// Read-only admission for a cavity that already owns the water stock.
    /// `firstPiece` is the water the input adds in its first scheduled substep
    /// (0: check the current stock only).
    func validateSharedWaterInput(_ wet:SelectedWetCavity,env:GasEnvironment,firstPiece:Double=0) throws {
        try checkSharedWetReference(wet)
        _ = try wet.evaluate(points:balloon.positions,env:env)
        try requireRoomForWaterInput(wet,firstPiece:firstPiece,env:env)
    }
    /// Before the first input, use the same geometry preparation as installation.
    func validateSharedWaterInput(outer:[Int],holes:[[Int]],knots:[Int],lips:[Int],
        nozzleVertices:Set<Int>,env:GasEnvironment,firstPiece:Double=0) throws {
        let (_,_,wet)=try prepareSharedWetReference(water:0,outer:outer,holes:holes,knots:knots,
            lips:lips,nozzleVertices:nozzleVertices,env:env)
        try requireRoomForWaterInput(wet,firstPiece:firstPiece,env:env)
    }
    /// Admission checks the stock after the input, not only before it: the
    /// input's first scheduled piece must pass the frame's own ledger and
    /// cavity check (updateReferenceChecked, scheduled shared-water input) at
    /// the accepted geometry. Only that first piece: later pieces meet a cavity
    /// the input itself has opened, so the whole puff against current room is
    /// too strict. The water holds its own volume, so an emptied body (no gas,
    /// ~0 capacity) takes it as well.
    func requireRoomForWaterInput(_ wet:SelectedWetCavity,firstPiece:Double,env:GasEnvironment) throws {
        guard firstPiece > 0 else {return}
        let queued=try wet.stock.enqueueWater(CubicMetres(firstPiece))
        let proposal=try queued.proposeBookkeepingPiece(pump:CubicMetres(firstPiece),requestedOutput:CubicMetres(0),
            unverifiedCavityCapacity:SelectedWetCavity.waterHeldCapacity)
        _ = try wet.replacingStock(proposal.candidate).evaluate(points:balloon.positions,env:env)
    }
    /// Water a `.once` puff adds in its first scheduled substep at the App's
    /// cadence (60 Hz, 4 substeps), after addPuff's own no-over-inflation clamp.
    func firstWaterPuffPiece(settings:PhysicsSettings) -> Double {
        var v=settings.singleInflateVolume
        if !settings.allowOverInflation { v=min(v,max(1.0-standardOccupancy(),0)*standardGoals().volume) }
        guard v.isFinite, v > 0 else {return 0}
        let smoothing=settings.singlePuffSmoothingDuration
        return smoothing > 0 ? v*min(1,(1.0/240)/smoothing) : v
    }
    func installSharedWetReference(water:Double,outer:[Int],holes:[[Int]],knots:[Int],
        lips:[Int],nozzleVertices:Set<Int>,env:GasEnvironment) throws {
        let (ci,region,wet)=try prepareSharedWetReference(water:water,outer:outer,holes:holes,
            knots:knots,lips:lips,nozzleVertices:nozzleVertices,env:env)
        try balloon.beginExplicitRebuild(reason:"explicit_shared_wet_reference_install")
        region.selectedWetCavity=wet
        mixtures[ci].liquidVolume=water
        try syncRegionsChecked()
        try checkSharedWetReference(wet)
        try balloon.sealColdProvenance(reason:"explicit_shared_wet_reference_install")
    }
}

extension GasNetwork {
    private func makeSharedWetReference(mixture:GasMixture,region:Region,ledger:LiquidInventory? = nil) throws -> SelectedWetCavity {
        guard let binding=region.selectedDryBinding,let nozzle=balloon.nozzle,
              mixture.moles.count==activeGasSlots.count,
              mixture.moles.allSatisfy({$0.isFinite && $0>=0}),
              mixture.liquidVolume.isFinite,mixture.liquidVolume>=0 else {throw OwnedGasFailure.invalidInventory}
        let regions=try balloon.legacyRegionReferences()
        guard regions.indices.contains(nozzle.regionIndex),!balloon.loopRanges.isEmpty else {
            throw OwnedGasFailure.invalidInventory
        }
        let loops=balloon.loopRanges.map{Array($0.start..<($0.start+$0.count))}
        let gases=try mixture.moles.enumerated().filter{$0.element>0}.map {
            try GasSpeciesAmount(speciesID:activeGasSlots[$0.offset].rawValue,moles:GasMoles($0.element))
        }
        if let ledger {guard ledger.volume.value==mixture.liquidVolume else {throw OwnedGasFailure.invalidInventory}}
        let stock=try ledger?.replacingGasSpecies(gases) ?? LiquidInventory(water:CubicMetres(mixture.liquidVolume),gases:gases)
        return SelectedWetCavity(stock:stock,reference:binding.evaluator,bodyIndices:region.vertexIDs,
            outer:loops[0],holes:Array(loops.dropFirst()),knots:[nozzle.knotA,nozzle.knotB],
            lips:[nozzle.lipA,nozzle.lipB],nozzleVertices:Set(regions[nozzle.regionIndex].vertexIDs),
            calibratedAreaCycles:region.boundaryDomain?.cycles,pressureDepthField:region.pressureDepthField)
    }
}

extension GasNetwork {
    /// Same physical body, not a size change: retain every species exactly.
    /// The existing first-water preparation still owns topology/ramp admission.
    func adoptExactContentsForFirstSharedWater(from previous:GasNetwork)throws {
        guard !isOwned,!previous.isOwned,hasSelectedDryGasReference,
              !previous.hasSelectedDryGasReference,mixtures.count == previous.mixtures.count,
              chamberIndices == previous.chamberIndices,links.isEmpty,previous.links.isEmpty,
              previous.mixtures.allSatisfy({$0.liquidVolume == 0}),
              previous.ramps.allSatisfy({$0.isEmpty}),!previous.autoInflateEnabled else {
            throw OwnedGasFailure.unsupported("first water exact inventory binding")
        }
        try previous.checkSelectedDryAdmission()
        mixtures=previous.mixtures;ramps=previous.ramps;chamberPressures=previous.chamberPressures
        storedAutoInflateEnabled=previous.storedAutoInflateEnabled;autoInflateSpecies=previous.autoInflateSpecies
        jet=previous.jet;storedThroatWidthDependence=previous.storedThroatWidthDependence
        storedOrificeDischargeCoefficient=previous.storedOrificeDischargeCoefficient
        currentSelectedDryEmptyGoal=previous.currentSelectedDryEmptyGoal
        selectedDryEmptyScheduledRemoval=previous.selectedDryEmptyScheduledRemoval
        selectedDryLastEmptyCompletions=previous.selectedDryLastEmptyCompletions
        selectedDryEmptySettlingAuthorized=previous.selectedDryEmptySettlingAuthorized
        try prepareSelectedDryGeometry();try syncRegionsChecked()
    }
}
