import Foundation

/// 区域类型：腔记账气体并有面积硬约束；喉道区不记气体、不施加面积约束，拉伸目标由相邻腔压差决定。
public enum RegionKind: String, Codable, Sendable {
    case chamber
    case throat
}

/// 气球内部的一个区域（腔或喉道区）。对应算法设计5.1与试验脚本的`Chamber`。
/// 引用语义：一只气球内的区域由`SoftBalloon`持有并逐子步更新。
public final class Region {
    public let name: String
    public let kind: RegionKind
    /// 组成该区域多边形的外环顶点序列（腔：一段连续顶点，闭合弦自动连成；喉道区：两段膜边加两条弦）。
    public let vertexIDs: [Int]
    /// 属于本区域的膜边（以起点顶点编号表示），在`SoftBalloon`初始化时填充。
    public internal(set) var edgeIDs: [Int] = []
    /// 形状匹配簇：腔 = 自身顶点 + 相邻喉道区全部顶点；喉道区 = 自身。
    public var clusterIDs: [Int]
    /// 未充气形态面积，m²。
    public let deflatedArea: Double
    /// 标准形态面积，m²。
    public let standardArea: Double
    /// 标准状态等效体积，m³。
    public let standardVolume: Double
    /// 体积映射系数c'：V = c'(A - A_defl)^(3/2)。
    public let volumeCoefficient: Double
    /// 预拉伸比λ_std（该区域标准形态相对未充气形态）。
    public let lambdaStd: Double

    // ---- 运行时状态 ----
    /// 气体总摩尔数（喉道区恒为0）。物种向量由`GasNetwork`记账并同步到这里。
    public var moles: Double
    /// 内容气体的混合摩尔质量，kg/mol（默认空气；由`GasNetwork`更新）。
    public var meanMolarMass: Double = PhysicsConstants.molarMassAir
    /// 腔内液体体积V_liq，m³（Q8：液态水按等体积记账；喉道区恒为0）。
    public var liquidVolume: Double = 0
    public internal(set) var area: Double
    public internal(set) var perimeter: Double = 0
    /// 未拉伸膜周长ℓ0 = Σ L0_e。
    public internal(set) var perimeter0: Double = 0
    /// 腔平均拉伸比λ = ℓ/ℓ0。
    public internal(set) var lambdaMean: Double = 1
    /// 均匀张力virial压差读数，Pa。
    public internal(set) var virialPressure: Double = 0
    /// 喉道区承受的施加压差（相邻腔平衡压差的平均），Pa。
    public var imposedPressure: Double = 0
    /// 本子步的目标面积（腔：A_eq；喉道区：A_defl·λ_eq²）。
    public internal(set) var targetArea: Double?
    /// 刚体模式（柔软程度0）冻结的面积；非nil时A_eq恒等于它（Q4）。
    public var frozenArea: Double?
    /// 形状匹配刚度倍率（默认1）。气嘴区等小而硬的结口部位可调高，使其不被接触与相邻腔的约束揉皱。
    public var shapeMatchingStiffnessScale: Double = 1.0
    /// 喉道区目标面积单子步最大变化倍率（默认无限大，即目标随施加压差瞬时跳变，与Python参考一致）。
    /// 世界对气嘴区设1.05：越过压力峰值时目标面积一步跳12倍会让气嘴顶点达到约5 m/s，限幅后约0.2 s内完成「脖子鼓起」。
    public var targetGrowthLimitPerSubstep: Double = .infinity

    public var isThroat: Bool { kind == .throat }

    /// 内容气体质量，kg。
    public var gasMass: Double { moles * meanMolarMass }
    /// 内容液体质量，kg。
    public var liquidMass: Double { liquidVolume * PhysicsConstants.waterDensity }

    public init(name: String, kind: RegionKind, vertexIDs: [Int], deflatedArea: Double, standardArea: Double,
                lambdaStd: Double, moles: Double = 0) {
        self.name = name
        self.kind = kind
        self.vertexIDs = vertexIDs
        self.clusterIDs = vertexIDs
        self.deflatedArea = deflatedArea
        self.standardArea = standardArea
        self.standardVolume = PhysicsConstants.areaToVolumeCoefficient * pow(standardArea, 1.5)
        self.volumeCoefficient = self.standardVolume / pow(standardArea - deflatedArea, 1.5)
        self.lambdaStd = lambdaStd
        self.moles = moles
        self.area = standardArea
    }

    /// 由标准面积与预拉伸比构造（A_defl = A_std/λ_std²）。
    public convenience init(name: String, kind: RegionKind, vertexIDs: [Int], standardArea: Double, lambdaStd: Double) {
        self.init(name: name, kind: kind, vertexIDs: vertexIDs, deflatedArea: standardArea / (lambdaStd * lambdaStd),
                  standardArea: standardArea, lambdaStd: lambdaStd)
    }

    // ---- 体积与深度 ----

    /// 等效体积V(A)，m³（含液体）。
    public func volume(area a: Double? = nil) -> Double {
        let a = a ?? area
        return volumeCoefficient * pow(max(a - deflatedArea, 0.0), 1.5)
    }

    /// 气体占据的体积V(A) - V_liq，m³。
    public func gasVolume(area a: Double? = nil) -> Double {
        volume(area: a) - liquidVolume
    }

    /// 液体单独占满时的面积：V(A) = V_liq。无液体时等于A_defl。
    public var liquidOnlyArea: Double {
        if liquidVolume <= 0 { return deflatedArea }
        return deflatedArea + pow(liquidVolume / volumeCoefficient, 2.0 / 3.0)
    }

    /// 极限面积A_max（λ = λ_max时当前形状自相似缩放的面积）。
    public func maxArea(law: LatexLaw, perimeterNow: Double, areaNow: Double) -> Double {
        area(atLambda: law.lambdaMax, perimeterNow: perimeterNow, areaNow: areaNow)
    }

    /// 有效深度D = dV/dA，m。团块腔用等效球；喉道区用绕骨架旋转体口径D = πA/ℓ_膜。
    public func depth(area a: Double? = nil) -> Double {
        let a = a ?? area
        if isThroat && perimeter > 0 {
            let d = Double.pi * max(a, 1e-9) / perimeter
            let floor = 0.1 * Double.pi * standardArea / max(perimeter0 * lambdaStd, 1e-9)
            return max(d, floor)
        }
        let d = 1.5 * volumeCoefficient * max(a - deflatedArea, 0.0).squareRoot()
        let floor = 0.1 * 1.5 * volumeCoefficient * (standardArea - deflatedArea).squareRoot()
        return max(d, floor)
    }

    /// 平均深度D̄ = V/A，m（液面求解与静压用，算法设计5.2）。
    public func meanDepth(area a: Double? = nil) -> Double {
        let a = a ?? area
        let v = volume(area: a)
        if a <= 1e-12 || v <= 1e-15 { return depth(area: a) }
        return v / a
    }

    /// 气体在环境压强下自由占据的面积；p_env→0时为无限大。
    public func freeArea(env: GasEnvironment) -> Double {
        if env.pressure <= 0 { return moles > 0 ? Double.infinity : liquidOnlyArea }
        let vFree = moles * env.rt / env.pressure + liquidVolume
        return deflatedArea + pow(vFree / volumeCoefficient, 2.0 / 3.0)
    }

    /// 当前形状自相似缩放到腔平均拉伸比λ时的面积。
    public func area(atLambda lambda: Double, perimeterNow: Double, areaNow: Double) -> Double {
        if perimeterNow <= 0 || perimeter0 <= 0 { return areaNow }
        let r = lambda * perimeter0 / perimeterNow
        return areaNow * r * r
    }

    /// 一维平衡解：气体压差 = 膜张力压差（均匀张力virial Δp = T(λ)·ℓ/A）。见算法设计5.3。
    /// 刚体模式返回冻结面积；零张力模式（tensionScale ≤ 0）返回min(A_free, A_max)（Q3、Q4）。
    public func equilibriumArea(perimeterNow: Double, areaNow: Double, env: GasEnvironment, law: LatexLaw,
                                tensionScale: Double) -> Double {
        if let frozen = frozenArea { return frozen }
        let aLiquid = liquidOnlyArea
        if perimeter0 <= 0 { return max(deflatedArea, aLiquid) }
        let aMax = area(atLambda: law.lambdaMax, perimeterNow: perimeterNow, areaNow: areaNow)
        if tensionScale <= 0 {
            return max(min(freeArea(env: env), aMax * 0.998), aLiquid)
        }
        if moles <= 0 { return max(deflatedArea, aLiquid) }
        let nRT = moles * env.rt
        let p0 = perimeter0
        let vLiq = liquidVolume
        func f(_ a: Double) -> Double {
            let v = volume(area: a) - vLiq
            if v <= 1e-12 { return Double.infinity }
            let pGas = nRT / v - env.pressure
            let per = perimeterNow * (a / areaNow).squareRoot()
            let lam = per / p0
            let dpMem = lam > 1.0 ? law.tension(lam) * tensionScale * per / a : 0.0
            return pGas - dpMem
        }
        var lo = max(deflatedArea, aLiquid) * (1.0 + 1e-6)
        var hi = min(freeArea(env: env) * 1.05, aMax * 1.02) + 1e-9
        // 注意：极端揉皱时hi可能小于lo；此时下面的二分从上方收敛到lo，与Python参考逐位一致，不要加提前返回
        if f(hi) > 0 { return hi }
        for _ in 0..<40 {
            let mid = 0.5 * (lo + hi)
            if f(mid) > 0 { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }

    /// 喉道区：给定施加压差，用未充气参考几何均匀缩放求膜拉伸比（上升分支第一个根，超过峰值取高分支）。
    public func lambda(atPressure dp: Double, law: LatexLaw, tensionScale: Double) -> Double {
        if perimeter0 <= 0 || dp <= 0 { return 1.0 }
        if tensionScale <= 0 { return law.lambdaMax * 0.98 }
        let k0 = perimeter0 / deflatedArea
        func dpMem(_ lam: Double) -> Double {
            lam > 1.0 ? law.tension(lam) * tensionScale * k0 / lam : 0.0
        }
        var lo = 1.0 + 1e-6
        var hi = law.lambdaMax * 0.98
        if dpMem(hi) < dp { return hi }
        let steps = 64
        var prevL = lo
        var prevV = dpMem(lo) - dp
        var found = false
        for k in 1...steps {
            let lam = lo + (hi - lo) * Double(k) / Double(steps)
            let v = dpMem(lam) - dp
            if prevV < 0 && v >= 0 {
                lo = prevL
                hi = lam
                found = true
                break
            }
            prevL = lam
            prevV = v
        }
        if !found { return hi }
        for _ in 0..<30 {
            let mid = 0.5 * (lo + hi)
            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }

    /// 喉道区目标面积A_defl·λ_eq²。
    public func area(atPressure dp: Double, law: LatexLaw, tensionScale: Double) -> Double {
        let lam = lambda(atPressure: dp, law: law, tensionScale: tensionScale)
        return deflatedArea * lam * lam
    }

    /// 用当前实际面积代入气体定律的压差（只作诊断，约束残差会被放大）。
    public func gasLawPressure(env: GasEnvironment) -> Double {
        let v = max(volume() - liquidVolume, 1e-9)
        return moles * env.rt / v - env.pressure
    }

    /// 平衡压差：n·R·T/(V(A_eq) - V_liq) - p_env，A_eq由当前形状求得；喉道区返回施加压差。唯一对外读数。
    public func equilibriumPressure(env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        if isThroat { return imposedPressure }
        return equilibriumPressure(moles: moles, env: env, law: law, tensionScale: tensionScale)
    }

    /// 假设气量为n时（形状不变）的平衡压差，用于流动的线性化。无气体时为0。
    public func equilibriumPressure(moles n: Double, env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        if n <= 0 { return 0 }
        let saved = moles
        moles = n
        let aEq = equilibriumArea(perimeterNow: max(perimeter, 1e-9), areaNow: max(area, 1e-9), env: env, law: law,
                                  tensionScale: tensionScale)
        moles = saved
        let v = max(volume(area: aEq) - liquidVolume, 1e-12)
        return n * env.rt / v - env.pressure
    }

    /// 形态参数s_key∈[-1,1]：-1未充气、0标准、1极限，按目标面积在A_defl、A_std、A_max间分段线性反查（P1无面积表时的近似）。
    public func shapeParameter(law: LatexLaw) -> Double {
        let aT = targetArea ?? area
        let aMax = deflatedArea * law.lambdaMax * law.lambdaMax
        if aT <= standardArea {
            let span = max(standardArea - deflatedArea, 1e-12)
            return max(-1.0, (aT - deflatedArea) / span - 1.0)
        }
        let span = max(aMax - standardArea, 1e-12)
        return min(1.0, (aT - standardArea) / span)
    }
}
