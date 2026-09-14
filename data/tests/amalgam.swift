import Foundation

// ===== Sources/BalloonCore/DefaultDerivation.swift =====

/// 以12英寸圆形气球为基准推导应用默认值。与`scripts/physics/derive_defaults.py`逐式对应，
/// 单元测试用`data/physics/derived-defaults.json`核对。所有体积口径见算法设计第3节。
public struct DerivedDefaults: Equatable, Sendable {
    /// 标准状态球体体积，m³。
    public var standardVolume: Double
    /// 未拉伸半径r0 = r_std/λ_std，m。
    public var unstretchedRadius: Double
    /// 标准状态内外压差，Pa。
    public var standardOverpressure: Double
    /// 标准状态气体量，mol。
    public var standardMoles: Double
    /// 极限状态体积，m³。
    public var maxVolume: Double
    /// 极限状态参考压差（λ_max×0.985处），Pa。
    public var maxOverpressureReference: Double
    /// 极限状态气体量，mol。
    public var maxMoles: Double
    /// 单次充气量，m³（环境压强口径）。
    public var singleInflateVolume: Double
    /// 单次放气量，m³。
    public var singleDeflateVolume: Double
    /// 球皮自然漏气速率，m³/s。
    public var skinLeakRate: Double
    /// 气嘴自然漏气速率，m³/s。
    public var nozzleLeakRate: Double
    /// 自动充气速率，m³/s。
    public var autoInflateRate: Double
    /// 过充恢复速率滑块为100时的速率，m³/s。
    public var overInflationRecoveryRateAt100: Double
    /// 压力曲线峰值（λ，Pa）。
    public var pressurePeak: (lambda: Double, pressure: Double)
    /// 压力曲线谷值（λ，Pa）。
    public var pressureDip: (lambda: Double, pressure: Double)

    public static func == (lhs: DerivedDefaults, rhs: DerivedDefaults) -> Bool {
        lhs.standardMoles == rhs.standardMoles && lhs.maxMoles == rhs.maxMoles
    }

    /// 摩尔数换算为环境条件下的体积，m³。
    public static func ambientVolume(moles: Double, pressure: Double = PhysicsConstants.standardAtmosphere) -> Double {
        moles * PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature / pressure
    }

    /// 环境条件下的体积换算为摩尔数。
    public static func moles(ambientVolume: Double, pressure: Double = PhysicsConstants.standardAtmosphere) -> Double {
        pressure * ambientVolume / (PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature)
    }

    /// 需求口径：20次充气到标准、20次放气到未充气、1小时漏光、30秒自动充到标准、过充恢复100为0.2秒。
    public static func derive(law: LatexLaw = .calibrated,
                              lambdaStd: Double = BalloonCalibration.lambdaStd,
                              pressure: Double = PhysicsConstants.standardAtmosphere) -> DerivedDefaults {
        let rt = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
        let rStd = PhysicsConstants.standardDiameter / 2.0
        let vStd = 4.0 / 3.0 * Double.pi * rStd * rStd * rStd
        let r0 = rStd / lambdaStd
        let dpStd = law.sphereOverpressure(lambda: lambdaStd, r0: r0)
        let nStd = (pressure + dpStd) * vStd / rt
        let rMax = r0 * law.lambdaMax
        let vMax = 4.0 / 3.0 * Double.pi * rMax * rMax * rMax
        let dpMaxRef = law.sphereOverpressure(lambda: law.lambdaMax * 0.985, r0: r0)
        let nMax = (pressure + dpMaxRef) * vMax / rt
        let ambientStd = ambientVolume(moles: nStd, pressure: pressure)

        // 峰谷检测：与脚本一致，步长0.005，从1.005扫到λ_max之前
        var peak = (lambda: 0.0, pressure: 0.0)
        var dip = (lambda: 0.0, pressure: 0.0)
        var samples: [(Double, Double)] = []
        let count = Int((law.lambdaMax - 1.0) / 0.005) - 1
        for i in 1..<max(count, 3) {
            let lam = 1.0 + Double(i) * 0.005
            samples.append((lam, law.sphereOverpressure(lambda: lam, r0: r0)))
        }
        var foundPeak = false
        for i in 1..<(samples.count - 1) {
            let a = samples[i - 1].1, b = samples[i].1, c = samples[i + 1].1
            if !foundPeak && b > a && b >= c {
                peak = (samples[i].0, b)
                foundPeak = true
            } else if foundPeak && dip.lambda == 0 && b < a && b <= c {
                dip = (samples[i].0, b)
            }
        }

        return DerivedDefaults(
            standardVolume: vStd,
            unstretchedRadius: r0,
            standardOverpressure: dpStd,
            standardMoles: nStd,
            maxVolume: vMax,
            maxOverpressureReference: dpMaxRef,
            maxMoles: nMax,
            singleInflateVolume: ambientStd / 20.0,
            singleDeflateVolume: ambientStd / 20.0,
            skinLeakRate: ambientStd / 3600.0,
            nozzleLeakRate: ambientStd / 3600.0,
            autoInflateRate: ambientStd / 30.0,
            overInflationRecoveryRateAt100: ambientVolume(moles: nMax - nStd, pressure: pressure) / 0.2,
            pressurePeak: peak,
            pressureDip: dip
        )
    }
}

// ===== Sources/BalloonCore/GasEnvironment.swift =====

/// 环境介质状态：压强、密度、温度、重力。全部SI。
public struct GasEnvironment: Equatable, Sendable {
    /// 环境压强p_env，Pa，允许为0。
    public var pressure: Double
    /// 环境介质密度ρ_env，kg/m³。
    public var density: Double
    /// 温度，K。
    public var temperature: Double
    /// 重力加速度向量，m/s²。默认(0, -g)。负重力设置由调用方翻转。
    public var gravity: Vector2

    public init(pressure: Double, density: Double, temperature: Double = PhysicsConstants.environmentTemperature,
                gravity: Vector2 = Vector2(x: 0, y: -PhysicsConstants.standardGravity)) {
        self.pressure = pressure
        self.density = density
        self.temperature = temperature
        self.gravity = gravity
    }

    /// 20°C、1 atm空气。
    public static let standardAir = GasEnvironment(
        pressure: PhysicsConstants.standardAtmosphere,
        density: PhysicsConstants.airDensityStandard
    )

    /// 由介质种类与压强构造，密度按理想气体律或液体常数。
    public static func make(medium: GasSpecies, pressure: Double, gravity: Double = PhysicsConstants.standardGravity) -> GasEnvironment {
        GasEnvironment(
            pressure: pressure,
            density: medium.environmentDensity(pressure: pressure, temperature: PhysicsConstants.environmentTemperature),
            gravity: Vector2(x: 0, y: -gravity)
        )
    }

    /// R·T，J/mol。
    public var rt: Double { PhysicsConstants.gasConstant * temperature }
}

/// 软体求解的运行参数（每子步不变的部分）。
public struct SolverOptions: Equatable, Sendable {
    /// 形状匹配每子步推进比例β。
    public var shapeMatchingBeta: Double = 0.05
    /// 重力开关（试验与调试用）。
    public var gravityEnabled: Bool = true
    /// 浮力开关。
    public var buoyancyEnabled: Bool = true
    /// 阻力开关。
    public var dragEnabled: Bool = true
    /// 阻力系数。
    public var dragCoefficient: Double = PhysicsConstants.dragCoefficientSphere
    /// 附加质量系数。
    public var addedMassCoefficient: Double = PhysicsConstants.addedMassCoefficientSphere
    /// 张力缩放k(s)（柔软程度滑块）。
    public var tensionScale: Double = 1.0

    public init() {}
}

/// 半平面墙：满足n·x ≥ offset为自由区。用于屏幕边界与试验中的墙。
public struct HalfPlaneWall: Equatable, Sendable {
    public var normal: Vector2
    public var offset: Double
    public var velocity: Vector2
    public var friction: Double

    public init(normal: Vector2, offset: Double, velocity: Vector2 = .zero, friction: Double = 0.6) {
        self.normal = normal
        self.offset = offset
        self.velocity = velocity
        self.friction = friction
    }
}

// ===== Sources/BalloonCore/Geometry.swift =====

public struct Vector2: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vector2(x: 0, y: 0)

    public var length: Double { sqrt(x * x + y * y) }

    public func dot(_ other: Vector2) -> Double {
        x * other.x + y * other.y
    }

    public func normalized(or fallback: Vector2 = Vector2(x: 0, y: 1)) -> Vector2 {
        let magnitude = length
        guard magnitude > 0.000_001 else { return fallback }
        return self / magnitude
    }

    public static func + (lhs: Vector2, rhs: Vector2) -> Vector2 {
        Vector2(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    public static func - (lhs: Vector2, rhs: Vector2) -> Vector2 {
        Vector2(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    public static func * (lhs: Vector2, rhs: Double) -> Vector2 {
        Vector2(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    public static func / (lhs: Vector2, rhs: Double) -> Vector2 {
        Vector2(x: lhs.x / rhs, y: lhs.y / rhs)
    }
}

public struct BoardRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var center: Vector2 { Vector2(x: x + width / 2, y: y + height / 2) }

    public func insetBy(dx: Double, dy: Double) -> BoardRect {
        BoardRect(x: x + dx, y: y + dy, width: width - 2 * dx, height: height - 2 * dy)
    }

    public func expanded(by amount: Double) -> BoardRect {
        insetBy(dx: -amount, dy: -amount)
    }

    public func contains(_ point: Vector2) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }
}

public extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

// ===== Sources/BalloonCore/GeometryExtras.swift =====

public extension Vector2 {
    static func += (lhs: inout Vector2, rhs: Vector2) { lhs = lhs + rhs }
    static func -= (lhs: inout Vector2, rhs: Vector2) { lhs = lhs - rhs }
    static func *= (lhs: inout Vector2, rhs: Double) { lhs = lhs * rhs }
    static func * (lhs: Double, rhs: Vector2) -> Vector2 { rhs * lhs }
    static prefix func - (v: Vector2) -> Vector2 { Vector2(x: -v.x, y: -v.y) }

    var lengthSquared: Double { x * x + y * y }

    /// 逆时针旋转90度。
    var perpendicular: Vector2 { Vector2(x: -y, y: x) }

    func distance(to other: Vector2) -> Double { (self - other).length }

    /// 2D叉积（z分量）。
    func cross(_ other: Vector2) -> Double { x * other.y - y * other.x }
}

/// 整数取模，结果落在[0, n)。
@inlinable
public func positiveModulo(_ a: Int, _ n: Int) -> Int {
    let r = a % n
    return r < 0 ? r + n : r
}

public enum PolygonMath {
    /// 鞋带公式带符号面积，逆时针为正。
    public static func signedArea(_ points: [Vector2]) -> Double {
        var a = 0.0
        let n = points.count
        if n < 3 { return 0 }
        for i in 0..<n {
            let p = points[i]
            let q = points[(i + 1) % n]
            a += p.x * q.y - q.x * p.y
        }
        return 0.5 * a
    }

    /// 由顶点索引选取子多边形的带符号面积。
    public static func signedArea(of positions: [Vector2], indices: [Int]) -> Double {
        var a = 0.0
        let n = indices.count
        if n < 3 { return 0 }
        for k in 0..<n {
            let p = positions[indices[k]]
            let q = positions[indices[(k + 1) % n]]
            a += p.x * q.y - q.x * p.y
        }
        return 0.5 * a
    }

    /// 点到线段最近点。
    public static func closestPoint(on a: Vector2, _ b: Vector2, to p: Vector2) -> Vector2 {
        let ab = b - a
        let l2 = ab.lengthSquared
        if l2 < 1e-24 { return a }
        let t = max(0.0, min(1.0, (p - a).dot(ab) / l2))
        return a + ab * t
    }
}

/// 圆角矩形符号距离（外部为正）。窗口障碍物用它做接触。
public struct RoundedRectSDF: Equatable, Sendable {
    public var rect: BoardRect
    public var cornerRadius: Double

    public init(rect: BoardRect, cornerRadius: Double) {
        self.rect = rect
        self.cornerRadius = max(0.0, min(cornerRadius, min(rect.width, rect.height) / 2.0))
    }

    /// 返回（符号距离，外法向）。矩形内部时法向指向最近的边界方向。
    public func evaluate(_ p: Vector2) -> (distance: Double, normal: Vector2) {
        let cx = rect.x + rect.width / 2.0
        let cy = rect.y + rect.height / 2.0
        let hx = rect.width / 2.0 - cornerRadius
        let hy = rect.height / 2.0 - cornerRadius
        let dx = p.x - cx
        let dy = p.y - cy
        let qx = abs(dx) - hx
        let qy = abs(dy) - hy
        let sx: Double = dx >= 0 ? 1 : -1
        let sy: Double = dy >= 0 ? 1 : -1
        if qx > 0 || qy > 0 {
            // 在圆角矩形核心之外：到核心矩形的距离减去圆角半径
            let ox = max(qx, 0.0)
            let oy = max(qy, 0.0)
            let d = (ox * ox + oy * oy).squareRoot()
            if d > 1e-12 {
                return (d - cornerRadius, Vector2(x: sx * ox / d, y: sy * oy / d))
            }
            // 角点上
            return (-cornerRadius, Vector2(x: sx * 0.7071067811865476, y: sy * 0.7071067811865476))
        }
        // 核心矩形内部：距最近边
        let inner = max(qx, qy)  // 负值
        if qx > qy {
            return (inner - cornerRadius, Vector2(x: sx, y: 0))
        }
        return (inner - cornerRadius, Vector2(x: 0, y: sy))
    }
}

// ===== Sources/BalloonCore/LatexLaw.swift =====

/// 球皮张力律：Mooney-Rivlin双轴薄膜张力乘有限拉伸硬化因子。
///
/// T(λ) = 2·t0·(C1 + C2·λ²)·(1 - λ^-6)·H(λ)，H(λ) = 1 / (1 - ((λ² - 1)/(λ_max² - 1))^m)。
/// T单位N/m，随λ单调递增，λ→λ_max时趋于无限大。见算法设计5.3。
public struct LatexLaw: Equatable, Sendable {
    /// Mooney-Rivlin常数C1，Pa（推测值）。
    public var c1: Double
    /// Mooney-Rivlin常数C2，Pa（推测值）。
    public var c2: Double
    /// 未拉伸厚度，m。
    public var t0: Double
    /// 极限拉伸比（剪影方向）。
    public var lambdaMax: Double
    /// 硬化指数m_h。
    public var hardenExponent: Double

    public init(c1: Double, c2: Double, t0: Double, lambdaMax: Double, hardenExponent: Double) {
        self.c1 = c1
        self.c2 = c2
        self.t0 = t0
        self.lambdaMax = lambdaMax
        self.hardenExponent = hardenExponent
    }

    /// 2026-09-14按需求方实测平铺尺寸标定的默认律（见`scripts/physics/derive_defaults.py`）。
    public static let calibrated: LatexLaw = LatexLaw(
        c1: 0.18e6,
        c2: 0.018e6,
        t0: BalloonCalibration.unstretchedThickness,
        lambdaMax: BalloonCalibration.lambdaMax,
        hardenExponent: 4.0
    )

    /// 有限拉伸硬化因子H(λ)。
    public func hardening(_ lambda: Double) -> Double {
        let x = (lambda * lambda - 1.0) / (lambdaMax * lambdaMax - 1.0)
        if x <= 0 { return 1.0 }
        if x >= 1 { return Double.infinity }
        return 1.0 / (1.0 - pow(x, hardenExponent))
    }

    /// 与试验脚本一致的裁剪版硬化因子（x截断到0.999），用于动力学中避免无限大。
    public func hardeningClamped(_ lambda: Double) -> Double {
        var x = (lambda * lambda - 1.0) / (lambdaMax * lambdaMax - 1.0)
        if x <= 0 { return 1.0 }
        x = min(x, 0.999)
        return 1.0 / (1.0 - pow(x, hardenExponent))
    }

    /// 膜张力T(λ)，N/m。λ ≤ 1时为0（乳胶不承压）。
    public func tension(_ lambda: Double) -> Double {
        if lambda <= 1.0 { return 0.0 }
        return 2.0 * t0 * (c1 + c2 * lambda * lambda) * (1.0 - pow(lambda, -6.0)) * hardeningClamped(lambda)
    }

    /// 球形气球平衡压差Δp = 2T/(λ·r0)，r0为未拉伸半径。
    public func sphereOverpressure(lambda: Double, r0: Double) -> Double {
        2.0 * tension(lambda) / (lambda * r0)
    }

    /// 张力律小拉伸斜率dT/dλ在λ=1处的值：12·t0·C1。
    public var initialTensionSlope: Double { 12.0 * t0 * c1 }

    /// 张力律切线斜率的中心差分近似（与试验脚本一致，步长0.01）。
    public func tensionSlope(at lambda: Double) -> Double {
        let base = max(lambda, 1.0)
        let a = base + 0.01
        let b = max(base - 0.01, 1.0)
        if a <= 1.0 { return initialTensionSlope }
        return (tension(a) - tension(b)) / (a - b)
    }
}

/// 12英寸气球的实测标定（需求方2026-09-14提供平铺尺寸并约定12英寸与16英寸口径）。
public enum BalloonCalibration {
    /// 平铺主体宽度，m。
    public static let flatBodyWidth: Double = 0.070
    /// 平铺主体长度，m。
    public static let flatBodyLength: Double = 0.075
    /// 平铺可充气部分含气嘴全长，m。
    public static let flatTotalLength: Double = 0.135
    /// 平铺气嘴宽度，m（照片估读）。
    public static let flatNeckWidth: Double = 0.024
    /// 标准状态主体剪影宽度，m（12英寸）。
    public static let standardBodyWidth: Double = 12.0 * PhysicsConstants.inch
    /// 极限状态主体剪影宽度，m（16英寸）。
    public static let maxBodyWidth: Double = 16.0 * PhysicsConstants.inch
    /// 乳胶密度，kg/m³（推测）。
    public static let latexDensity: Double = 930.0

    /// 剪影方向标准拉伸比λ_std = 30.48/7.0。
    public static var lambdaStd: Double { standardBodyWidth / flatBodyWidth }
    /// 剪影方向极限拉伸比λ_max = 40.64/7.0。
    public static var lambdaMax: Double { maxBodyWidth / flatBodyWidth }
    /// 未拉伸乳胶双层面积，m²：主体按椭圆、气嘴按矩形。
    public static var unstretchedAreaTwoLayers: Double {
        let body = Double.pi / 4.0 * flatBodyLength * flatBodyWidth
        let neck = (flatTotalLength - flatBodyLength) * flatNeckWidth
        return 2.0 * (body + neck)
    }
    /// 未拉伸厚度t0，m。
    public static var unstretchedThickness: Double {
        PhysicsConstants.latexMass / latexDensity / unstretchedAreaTwoLayers
    }
}

/// 柔软程度滑块到张力缩放k(s)与形状匹配刚度β(s)的映射（算法设计5.3与5.5，Q27已确认）。
public enum SoftnessMapping {
    /// 张力缩放k(s) = 10^((50 - s)/25)；s=0与s=100为离散模式，调用方单独处理。
    public static func tensionScale(_ softness: Double) -> Double {
        pow(10.0, (50.0 - softness) / 25.0)
    }

    /// 形状匹配每子步推进比例β(s) = max(0.01, 0.05·10^((50 - s)/100))。
    public static func shapeMatchingBeta(_ softness: Double) -> Double {
        max(0.01, 0.05 * pow(10.0, (50.0 - softness) / 100.0))
    }

    /// 摩擦滑块f∈[0,100]到摩擦系数：μ = 0.25·(f/100)/(1 - f/100)，f=100为无限大（不滑动）。
    public static func frictionCoefficient(_ slider: Double) -> Double {
        let f = min(max(slider, 0.0), 100.0) / 100.0
        if f >= 1.0 { return Double.infinity }
        return 0.25 * f / (1.0 - f)
    }
}

// ===== Sources/BalloonCore/PhysicsConstants.swift =====

/// 物理常数与项目约定值。全部SI单位。来源见`data/physics/physics-data-sources.md`。
public enum PhysicsConstants {
    /// 摩尔气体常数，J/(mol·K)，CODATA 2022精确值。
    public static let gasConstant: Double = 8.314_462_618
    /// 标准重力加速度，m/s²，精确值。
    public static let standardGravity: Double = 9.806_65
    /// 标准大气压，Pa，精确值。
    public static let standardAtmosphere: Double = 101_325.0
    /// 环境温度，K（20°C，等温模型）。
    public static let environmentTemperature: Double = 293.15
    /// 英寸到米。
    public static let inch: Double = 0.0254
    /// 12英寸标准气球直径，m。
    public static let standardDiameter: Double = 12.0 * inch
    /// 球皮重量，kg（需求给定：12英寸加厚气球2.8 g）。
    public static let latexMass: Double = 2.8e-3
    /// 空气摩尔质量，kg/mol。
    public static let molarMassAir: Double = 28.97e-3
    /// 球体阻力系数（雷诺数1e4到1e5区间）。
    public static let dragCoefficientSphere: Double = 0.47
    /// 球体附加质量系数（势流理论）。
    public static let addedMassCoefficientSphere: Double = 0.5
    /// 液态水密度，kg/m³（20°C）。
    public static let waterDensity: Double = 998.21
    /// 2D面积到3D等效球体积的映射系数c = 4/(3√π)，使圆盘对应同半径球体。
    public static let areaToVolumeCoefficient: Double = 4.0 / (3.0 * Double.pi.squareRoot())

    /// 20°C、1 atm下的空气密度，由理想气体律给出。
    public static var airDensityStandard: Double {
        standardAtmosphere * molarMassAir / (gasConstant * environmentTemperature)
    }
}

/// 气体与液体物种。
public enum GasSpecies: String, CaseIterable, Codable, Sendable {
    case air, helium, hydrogen, carbonDioxide, liquidWater

    /// 摩尔质量，kg/mol。液态水按H2O摩尔质量记，但作为内容物时按体积记账。
    public var molarMass: Double {
        switch self {
        case .air: return 28.97e-3
        case .helium: return 4.0026e-3
        case .hydrogen: return 2.016e-3
        case .carbonDioxide: return 44.01e-3
        case .liquidWater: return 18.015e-3
        }
    }

    public var isLiquid: Bool { self == .liquidWater }

    /// 作为环境介质时的密度，kg/m³。气体按理想气体律随环境压强变化。
    public func environmentDensity(pressure: Double, temperature: Double) -> Double {
        if isLiquid { return PhysicsConstants.waterDensity }
        return pressure * molarMass / (PhysicsConstants.gasConstant * temperature)
    }
}

// ===== Sources/BalloonCore/ReferenceExperiments.swift =====

/// 与`scripts/physics/xpbd_ring_experiment.py`（v5）逐步对应的参考试验A到E。
/// 用途：单元测试对照Python结果；`balloonctl`自检；性能基准。全部确定性，无随机数。
public enum ReferenceExperiments {
    public static let fps: Double = 60
    public static let substeps: Int = 4
    public static var dt: Double { 1.0 / (fps * Double(substeps)) }

    static let law = LatexLaw.calibrated
    static var lambdaStd: Double { BalloonCalibration.lambdaStd }
    static var derived: DerivedDefaults { DerivedDefaults.derive(law: law, lambdaStd: lambdaStd) }

    static func options(beta: Double, gravity: Bool, buoyancy: Bool, drag: Bool) -> SolverOptions {
        var o = SolverOptions()
        o.shapeMatchingBeta = beta
        o.gravityEnabled = gravity
        o.buoyancyEnabled = buoyancy
        o.dragEnabled = drag
        return o
    }

    // MARK: - A 单腔逐次充气

    public struct PuffRecord: Codable, Equatable {
        public var puff: Int
        public var moles: Double
        public var area: Double
        public var areaFree: Double
        public var lambdaEquivalent: Double
        public var lambdaEdgeMean: Double
        public var lambdaEdgeMin: Double
        public var lambdaEdgeMax: Double
        public var pressureVirial: Double
        public var pressureEquilibrium: Double
        public var pressureGasLaw: Double
        public var pressureAnalytic: Double
        public var volumeLiters: Double
    }

    public struct ResultA: Codable, Equatable {
        public var records: [PuffRecord]
        public var maxKineticEnergy: Double
        public var maxAreaOvershoot: Double
    }

    public static func experimentA(puffs: Int = 28, settleFrames: Int = 90) -> ResultA {
        let env = GasEnvironment.standardAir
        let n = 64
        let rStd = 0.1524
        let pts = ShapeBuilders.circle(vertexCount: n, radius: rStd)
        let aStd = PolygonMath.signedArea(pts)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n), standardArea: aStd, lambdaStd: lambdaStd)
        let balloon = SoftBalloon(positions: pts, regions: [region], law: law)
        let opts = options(beta: 0.02, gravity: false, buoyancy: false, drag: true)
        let puffMoles = DerivedDefaults.moles(ambientVolume: derived.singleInflateVolume, pressure: env.pressure)
        region.moles = puffMoles
        balloon.rescaleToGas(env: env, options: opts)
        let r0 = rStd / lambdaStd
        var records: [PuffRecord] = []
        var maxKE = 0.0
        var maxOvershoot = 0.0
        for puff in 1...puffs {
            region.moles = puffMoles * Double(puff)
            var prevArea = region.area
            for _ in 0..<settleFrames {
                for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
                maxKE = max(maxKE, balloon.kineticEnergy())
                if region.area < prevArea - 1e-12 { maxOvershoot = max(maxOvershoot, prevArea - region.area) }
                prevArea = region.area
            }
            let lams = balloon.edgeLambdas()
            let lamEq = (region.area / region.deflatedArea).squareRoot()
            records.append(PuffRecord(
                puff: puff,
                moles: region.moles,
                area: region.area,
                areaFree: region.freeArea(env: env),
                lambdaEquivalent: lamEq,
                lambdaEdgeMean: region.lambdaMean,
                lambdaEdgeMin: lams.min() ?? 0,
                lambdaEdgeMax: lams.max() ?? 0,
                pressureVirial: region.virialPressure,
                pressureEquilibrium: region.equilibriumPressure(env: env, law: law, tensionScale: 1.0),
                pressureGasLaw: region.gasLawPressure(env: env),
                pressureAnalytic: law.sphereOverpressure(lambda: lamEq, r0: r0),
                volumeLiters: region.volume() * 1e3
            ))
        }
        return ResultA(records: records, maxKineticEnergy: maxKE, maxAreaOvershoot: maxOvershoot)
    }

    // MARK: - B 双腔顺序充气（两叶腔 + 喉道区）

    public struct ResultB: Codable, Equatable {
        public var timeLeftReaches60Percent: Double?
        public var timeNeckLambdaExceeds2: Double?
        public var timeRightReaches60Percent: Double?
        public var sequentialInflationObserved: Bool
        public var finalAreaLeftCm2: Double
        public var finalAreaNeckCm2: Double
        public var finalAreaRightCm2: Double
        public var finalPressureLeft: Double
        public var finalPressureNeck: Double
        public var finalPressureRight: Double
        public var peakPressureLeftAfter1s: Double
        public var maxLambdaNeck: Double
        public var sharedThroatVertices: [Int]
        public var conductance: Double
    }

    public static func experimentB(duration: Double = 60) -> ResultB {
        let env = GasEnvironment.standardAir
        let rt = env.rt
        let d = ShapeBuilders.dumbbell(verticesPerLobe: 30, radius: 0.09, neckHalfWidth: 0.025, gap: 0.05)
        let aLeft = PolygonMath.signedArea(of: d.points, indices: d.leftIDs)
        let aNeck = PolygonMath.signedArea(of: d.points, indices: d.neckIDs)
        let aRight = PolygonMath.signedArea(of: d.points, indices: d.rightIDs)
        let left = Region(name: "left", kind: .chamber, vertexIDs: d.leftIDs, standardArea: aLeft, lambdaStd: lambdaStd)
        let neck = Region(name: "neck", kind: .throat, vertexIDs: d.neckIDs, standardArea: aNeck, lambdaStd: lambdaStd)
        let right = Region(name: "right", kind: .chamber, vertexIDs: d.rightIDs, standardArea: aRight, lambdaStd: lambdaStd)
        left.clusterIDs = ShapeBuilders.mergedCluster(d.leftIDs, d.neckIDs)
        right.clusterIDs = ShapeBuilders.mergedCluster(d.rightIDs, d.neckIDs)
        let balloon = SoftBalloon(positions: d.points, regions: [left, neck, right], law: law)
        let opts = options(beta: 0.05, gravity: false, buoyancy: false, drag: true)
        left.moles = 0.005 * env.pressure * left.standardVolume / rt
        right.moles = 0.005 * env.pressure * right.standardVolume / rt
        balloon.rescaleToGas(env: env, options: opts)

        let inflow = DerivedDefaults.moles(ambientVolume: derived.autoInflateRate, pressure: env.pressure) * 0.5
        let nQuarter = 0.25 * env.pressure * left.standardVolume / rt
        let conductance = nQuarter / 500.0

        func flowStep(_ dt: Double) {
            let pa = left.equilibriumPressure(moles: left.moles, env: env, law: law, tensionScale: 1.0)
            let pc = right.equilibriumPressure(moles: right.moles, env: env, law: law, tensionScale: 1.0)
            neck.imposedPressure = 0.5 * (pa + pc)
            let epsA = max(1e-3 * left.moles, 1e-7)
            let epsC = max(1e-3 * right.moles, 1e-7)
            let sa = (left.equilibriumPressure(moles: left.moles + epsA, env: env, law: law, tensionScale: 1.0) - pa) / epsA
            let sc = (right.equilibriumPressure(moles: right.moles + epsC, env: env, law: law, tensionScale: 1.0) - pc) / epsC
            var dn = conductance * dt * (pa - pc) / (1.0 + conductance * dt * max(sa + sc, 0.0))
            dn = max(-0.95 * right.moles, min(0.95 * left.moles, dn))
            left.moles -= dn
            right.moles += dn
        }

        // 预热2 s：只做流动与施加压差，不进气
        for _ in 0..<Int(fps * 2) {
            for _ in 0..<substeps {
                flowStep(dt)
                balloon.substep(dt: dt, env: env, options: opts)
            }
        }
        let frames = Int(duration * fps)
        let nTotalTarget = 1.02 * env.pressure * (left.standardVolume + right.standardVolume) / rt
        var tLeft: Double?
        var tNeck: Double?
        var tRight: Double?
        var peakLeft = 0.0
        var maxLamNeck = 0.0
        var pL = 0.0, pN = 0.0, pR = 0.0
        for f in 0..<frames {
            let t = Double(f) / fps
            for _ in 0..<substeps {
                if left.moles + right.moles < nTotalTarget { left.moles += inflow * dt }
                flowStep(dt)
                balloon.substep(dt: dt, env: env, options: opts)
            }
            pL = left.equilibriumPressure(env: env, law: law, tensionScale: 1.0)
            pN = neck.equilibriumPressure(env: env, law: law, tensionScale: 1.0)
            pR = right.equilibriumPressure(env: env, law: law, tensionScale: 1.0)
            if tLeft == nil && left.area >= 0.6 * aLeft { tLeft = t }
            if tNeck == nil && neck.lambdaMean >= 2.0 { tNeck = t }
            if tRight == nil && right.area >= 0.6 * aRight { tRight = t }
            if t >= 1.0 { peakLeft = max(peakLeft, pL) }
            maxLamNeck = max(maxLamNeck, neck.lambdaMean)
        }
        let shared = Array(Set(d.leftIDs + d.rightIDs).intersection(Set(d.neckIDs))).sorted()
        return ResultB(
            timeLeftReaches60Percent: tLeft,
            timeNeckLambdaExceeds2: tNeck,
            timeRightReaches60Percent: tRight,
            sequentialInflationObserved: tLeft != nil && tRight != nil && tLeft! < tRight!,
            finalAreaLeftCm2: left.area * 1e4,
            finalAreaNeckCm2: neck.area * 1e4,
            finalAreaRightCm2: right.area * 1e4,
            finalPressureLeft: pL,
            finalPressureNeck: pN,
            finalPressureRight: pR,
            peakPressureLeftAfter1s: peakLeft,
            maxLambdaNeck: maxLamNeck,
            sharedThroatVertices: shared,
            conductance: conductance
        )
    }

    // MARK: - C 双墙挤压

    public struct ResultC: Codable, Equatable {
        public var minAreaRatio: Double
        public var maxAreaRatio: Double
        public var maxSqueezeMetric: Double
        public var finalGap: Double
        public var finalTopY: Double
        public var maxKineticEnergy: Double
        public var maxWallPenetrationMm: Double
        public var finalPressureVirial: Double
        public var finalPressureEquilibrium: Double
        public var finalPressureGasLaw: Double
        public var edgeLambdaMaxOverRun: Double
        public var edgeLambdaRangeFinal: [Double]
    }

    public static func experimentC(duration: Double = 6) -> ResultC {
        let env = GasEnvironment.standardAir
        let n = 64
        let rStd = 0.1524
        let pts = ShapeBuilders.circle(vertexCount: n, radius: rStd, center: Vector2(x: 0, y: rStd + 0.002))
        let aStd = PolygonMath.signedArea(pts)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n), standardArea: aStd, lambdaStd: lambdaStd)
        region.moles = env.pressure * region.standardVolume / env.rt
        let balloon = SoftBalloon(positions: pts, regions: [region], law: law)
        let opts = options(beta: 0.05, gravity: true, buoyancy: true, drag: true)
        balloon.rescaleToGas(env: env, options: opts)
        let floor = HalfPlaneWall(normal: Vector2(x: 0, y: 1), offset: 0, friction: 0.6)
        let fixed = HalfPlaneWall(normal: Vector2(x: -1, y: 0), offset: -0.20, friction: 0.6)
        let wallSpeed = 0.085
        let frames = Int(duration * fps)
        var aRef: Double?
        var minRatio = Double.infinity
        var maxRatio = 0.0
        var maxSqueeze = 0.0
        var maxKE = 0.0
        var maxPen = 0.0
        var maxLamE = 0.0
        var gap = 0.0
        var topY = 0.0
        var lamRange: [Double] = [0, 0]
        for f in 0..<frames {
            let t = Double(f) / fps
            let wallX = -0.45 + wallSpeed * t
            let moving = HalfPlaneWall(normal: Vector2(x: 1, y: 0), offset: wallX, velocity: Vector2(x: wallSpeed, y: 0), friction: 0.6)
            for _ in 0..<substeps {
                balloon.substep(dt: dt, env: env, options: opts, walls: [floor, fixed, moving])
            }
            if aRef == nil && t > 1.0 { aRef = region.area }
            let xs = balloon.positions.map { $0.x }
            let ys = balloon.positions.map { $0.y }
            let width = (xs.max() ?? 0) - (xs.min() ?? 0)
            gap = 0.20 - wallX
            let squeeze = 1.0 - width / (2.0 * (region.freeArea(env: env) / Double.pi).squareRoot())
            // 与Python一致：参考面积确定前比值记为1
            let ratio = aRef.map { region.area / $0 } ?? 1.0
            minRatio = min(minRatio, ratio)
            maxRatio = max(maxRatio, ratio)
            maxSqueeze = max(maxSqueeze, max(0.0, squeeze))
            maxKE = max(maxKE, balloon.kineticEnergy())
            topY = ys.max() ?? 0
            let pen = 1000.0 * max(0.0, max(wallX - (xs.min() ?? 0), (xs.max() ?? 0) - 0.20))
            maxPen = max(maxPen, pen)
            let lams = balloon.edgeLambdas()
            lamRange = [lams.min() ?? 0, lams.max() ?? 0]
            maxLamE = max(maxLamE, lamRange[1])
        }
        return ResultC(
            minAreaRatio: minRatio,
            maxAreaRatio: maxRatio,
            maxSqueezeMetric: maxSqueeze,
            finalGap: gap,
            finalTopY: topY,
            maxKineticEnergy: maxKE,
            maxWallPenetrationMm: maxPen,
            finalPressureVirial: region.virialPressure,
            finalPressureEquilibrium: region.equilibriumPressure(env: env, law: law, tensionScale: 1.0),
            finalPressureGasLaw: region.gasLawPressure(env: env),
            edgeLambdaMaxOverRun: maxLamE,
            edgeLambdaRangeFinal: lamRange
        )
    }

    // MARK: - D 环境气压下降 / E 气量一步到位对比过渡

    static func standardRound(env: GasEnvironment, beta: Double = 0.05) -> (SoftBalloon, Region, SolverOptions) {
        let n = 64
        let rStd = 0.1524
        let pts = ShapeBuilders.circle(vertexCount: n, radius: rStd)
        let aStd = PolygonMath.signedArea(pts)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n), standardArea: aStd, lambdaStd: lambdaStd)
        region.moles = env.pressure * region.standardVolume / env.rt
        let balloon = SoftBalloon(positions: pts, regions: [region], law: law)
        let opts = options(beta: beta, gravity: false, buoyancy: false, drag: true)
        balloon.rescaleToGas(env: env, options: opts)
        for _ in 0..<Int(fps) {
            for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
        }
        return (balloon, region, opts)
    }

    public struct ResultD: Codable, Equatable {
        public var targetPressure: Double
        public var rampSeconds: Double
        public var finalLambdaMean: Double
        public var maxEdgeLambda: Double
        public var maxVertexSpeed: Double
        public var finalPressureVirial: Double
        public var stable: Bool
    }

    public static func experimentD() -> [ResultD] {
        let pAtm = PhysicsConstants.standardAtmosphere
        let rhoAtm = PhysicsConstants.airDensityStandard
        var out: [ResultD] = []
        for (target, ramp) in [(50e3, 1.0), (10e3, 1.0), (1e3, 1.0), (0.0, 1.0), (10e3, 0.0)] {
            var env = GasEnvironment.standardAir
            let (balloon, region, opts) = standardRound(env: env)
            let framesRamp = max(1, Int(ramp * fps))
            var maxLamE = 0.0
            var maxV = 0.0
            for f in 0..<(framesRamp + Int(fps)) {
                let frac = ramp > 0 ? min(1.0, Double(f + 1) / Double(framesRamp)) : 1.0
                env.pressure = pAtm + (target - pAtm) * frac
                env.density = rhoAtm * env.pressure / pAtm
                for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
                maxLamE = max(maxLamE, balloon.edgeLambdas().max() ?? 0)
                maxV = max(maxV, balloon.maxSpeed())
            }
            out.append(ResultD(
                targetPressure: target,
                rampSeconds: ramp,
                finalLambdaMean: region.lambdaMean,
                maxEdgeLambda: maxLamE,
                maxVertexSpeed: maxV,
                finalPressureVirial: region.virialPressure,
                stable: maxLamE < law.lambdaMax * 1.01 && maxV < 5.0
            ))
        }
        return out
    }

    public struct ResultE: Codable, Equatable {
        public var caseName: String
        public var rampSeconds: Double
        public var maxVertexSpeed: Double
        public var maxEdgeLambda: Double
        public var maxKineticEnergy: Double
        public var areaOverTargetAfter2s: Double
        public var lambdaMeanAfter2s: Double
    }

    public static func experimentE() -> [ResultE] {
        let env = GasEnvironment.standardAir
        let puff = DerivedDefaults.moles(ambientVolume: derived.singleInflateVolume, pressure: env.pressure)
        let rStd = 0.1524
        let nStd = env.pressure * (4.0 / 3.0 * Double.pi * rStd * rStd * rStd) / env.rt
        let nMax = derived.maxMoles
        let cases: [(String, Double, Double)] = [
            ("standard_to_max", nStd, nMax),
            ("one_puff_to_standard", puff, nStd),
            ("standard_to_empty", nStd, 1e-3 * puff),
        ]
        var out: [ResultE] = []
        for (name, nFrom, nTo) in cases {
            for ramp in [0.0, 0.2, 0.5] {
                let (balloon, region, opts) = standardRound(env: env)
                region.moles = nFrom
                balloon.rescaleToGas(env: env, options: opts)
                for _ in 0..<Int(fps) {
                    for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
                }
                let framesRamp = max(1, Int(ramp * fps))
                var maxV = 0.0
                var maxLamE = 0.0
                var maxKE = 0.0
                for f in 0..<(framesRamp + 2 * Int(fps)) {
                    let frac = ramp > 0 ? min(1.0, Double(f + 1) / Double(framesRamp)) : 1.0
                    region.moles = nFrom + (nTo - nFrom) * frac
                    for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
                    maxV = max(maxV, balloon.maxSpeed())
                    maxLamE = max(maxLamE, balloon.edgeLambdas().max() ?? 0)
                    maxKE = max(maxKE, balloon.kineticEnergy())
                }
                let target = max(region.targetArea ?? region.area, 1e-12)
                out.append(ResultE(
                    caseName: name,
                    rampSeconds: ramp,
                    maxVertexSpeed: maxV,
                    maxEdgeLambda: maxLamE,
                    maxKineticEnergy: maxKE,
                    areaOverTargetAfter2s: region.area / target,
                    lambdaMeanAfter2s: region.lambdaMean
                ))
            }
        }
        return out
    }
}

// ===== Sources/BalloonCore/Region.swift =====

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
    /// 气体摩尔数（喉道区恒为0）。P1只记总量，物种向量在气体网络中记账。
    public var moles: Double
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

    public var isThroat: Bool { kind == .throat }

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

    /// 等效体积V(A)，m³。
    public func volume(area a: Double? = nil) -> Double {
        let a = a ?? area
        return volumeCoefficient * pow(max(a - deflatedArea, 0.0), 1.5)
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

    /// 气体在环境压强下自由占据的面积；p_env→0时为无限大。
    public func freeArea(env: GasEnvironment) -> Double {
        if env.pressure <= 0 { return Double.infinity }
        let vFree = moles * env.rt / env.pressure
        return deflatedArea + pow(vFree / volumeCoefficient, 2.0 / 3.0)
    }

    /// 当前形状自相似缩放到腔平均拉伸比λ时的面积。
    public func area(atLambda lambda: Double, perimeterNow: Double, areaNow: Double) -> Double {
        if perimeterNow <= 0 || perimeter0 <= 0 { return areaNow }
        let r = lambda * perimeter0 / perimeterNow
        return areaNow * r * r
    }

    /// 一维平衡解：气体压差 = 膜张力压差（均匀张力virial Δp = T(λ)·ℓ/A）。见算法设计5.3。
    public func equilibriumArea(perimeterNow: Double, areaNow: Double, env: GasEnvironment, law: LatexLaw,
                                tensionScale: Double) -> Double {
        if moles <= 0 || perimeter0 <= 0 { return deflatedArea }
        let nRT = moles * env.rt
        let p0 = perimeter0
        func f(_ a: Double) -> Double {
            let v = volume(area: a)
            if v <= 1e-12 { return Double.infinity }
            let pGas = nRT / v - env.pressure
            let per = perimeterNow * (a / areaNow).squareRoot()
            let lam = per / p0
            let dpMem = lam > 1.0 ? law.tension(lam) * tensionScale * per / a : 0.0
            return pGas - dpMem
        }
        var lo = deflatedArea * (1.0 + 1e-6)
        let aMax = area(atLambda: law.lambdaMax, perimeterNow: perimeterNow, areaNow: areaNow)
        var hi = min(freeArea(env: env) * 1.05, aMax * 1.02) + 1e-9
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
        let v = max(volume(), 1e-9)
        return moles * env.rt / v - env.pressure
    }

    /// 平衡压差：n·R·T/V(A_eq) - p_env，A_eq由当前形状求得；喉道区返回施加压差。唯一对外读数。
    public func equilibriumPressure(env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        if isThroat { return imposedPressure }
        return equilibriumPressure(moles: moles, env: env, law: law, tensionScale: tensionScale)
    }

    /// 假设气量为n时（形状不变）的平衡压差，用于流动的线性化。
    public func equilibriumPressure(moles n: Double, env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        let saved = moles
        moles = n
        let aEq = equilibriumArea(perimeterNow: max(perimeter, 1e-9), areaNow: max(area, 1e-9), env: env, law: law,
                                  tensionScale: tensionScale)
        moles = saved
        let v = max(volume(area: aEq), 1e-12)
        return n * env.rt / v - env.pressure
    }
}

// ===== Sources/BalloonCore/ShapeBuilders.swift =====

/// 程序化生成的测试与原型形状（P1用；正式形状来自资产管线）。
public enum ShapeBuilders {
    /// 逆时针圆形顶点环。
    public static func circle(vertexCount n: Int, radius r: Double, center: Vector2 = .zero) -> [Vector2] {
        (0..<n).map { k in
            let ang = 2.0 * Double.pi * Double(k) / Double(n)
            return Vector2(x: center.x + r * cos(ang), y: center.y + r * sin(ang))
        }
    }

    /// 哑铃形几何：两圆加直颈，颈部每侧细分。与试验脚本`make_dumbbell`逐步对应。
    public struct Dumbbell {
        public var points: [Vector2]
        public var leftIDs: [Int]
        public var neckIDs: [Int]
        public var rightIDs: [Int]
    }

    public static func dumbbell(verticesPerLobe m: Int, radius r: Double, neckHalfWidth: Double, gap: Double,
                                neckSubdivisions subdiv: Int = 4) -> Dumbbell {
        let theta0 = asin(neckHalfWidth / r)
        let cxR = gap / 2.0 + r
        let cxL = -gap / 2.0 - r
        var pts: [Vector2] = []
        var rightIDs: [Int] = []
        for k in 0...m {
            let ang = (Double.pi - theta0) - Double(k) * (2.0 * Double.pi - 2.0 * theta0) / Double(m)
            rightIDs.append(pts.count)
            pts.append(Vector2(x: cxR + r * cos(ang), y: r * sin(ang)))
        }
        let xR = pts[rightIDs[rightIDs.count - 1]].x
        let xL = -xR
        let yBot = pts[rightIDs[rightIDs.count - 1]].y
        var bottomMid: [Int] = []
        for k in 1..<subdiv {
            bottomMid.append(pts.count)
            pts.append(Vector2(x: xR + (xL - xR) * Double(k) / Double(subdiv), y: yBot))
        }
        var leftIDs: [Int] = []
        for k in 0...m {
            let ang = -theta0 - Double(k) * (2.0 * Double.pi - 2.0 * theta0) / Double(m)
            leftIDs.append(pts.count)
            pts.append(Vector2(x: cxL + r * cos(ang), y: r * sin(ang)))
        }
        let yTop = pts[leftIDs[leftIDs.count - 1]].y
        var topMid: [Int] = []
        for k in 1..<subdiv {
            topMid.append(pts.count)
            pts.append(Vector2(x: xL + (xR - xL) * Double(k) / Double(subdiv), y: yTop))
        }
        let n = pts.count
        if PolygonMath.signedArea(pts) < 0 {
            pts.reverse()
            func remap(_ ids: [Int]) -> [Int] { ids.map { n - 1 - $0 }.reversed() }
            rightIDs = remap(rightIDs)
            leftIDs = remap(leftIDs)
            bottomMid = remap(bottomMid)
            topMid = remap(topMid)
        }
        func ringRun(_ set: [Int]) -> [Int] {
            let s = Set(set)
            guard let start = set.first(where: { !s.contains(positiveModulo($0 - 1, n)) }) else { return set }
            var run = [start]
            while s.contains((run[run.count - 1] + 1) % n) && run.count < s.count {
                run.append((run[run.count - 1] + 1) % n)
            }
            return run
        }
        func sideWithCorners(_ mid: [Int]) -> [Int] {
            let run = ringRun(mid)
            return [positiveModulo(run[0] - 1, n)] + run + [(run[run.count - 1] + 1) % n]
        }
        let neckIDs = sideWithCorners(bottomMid) + sideWithCorners(topMid)
        return Dumbbell(points: pts, leftIDs: leftIDs, neckIDs: neckIDs, rightIDs: rightIDs)
    }

    /// 去重保序合并（形状匹配簇：腔顶点 + 相邻喉道区顶点）。
    public static func mergedCluster(_ a: [Int], _ b: [Int]) -> [Int] {
        var seen = Set<Int>()
        var out: [Int] = []
        for v in a + b where !seen.contains(v) {
            seen.insert(v)
            out.append(v)
        }
        return out
    }
}

// ===== Sources/BalloonCore/SoftBalloon.swift =====

/// 一只软体气球：顶点环 + 区域（腔与喉道区）+ XPBD子步求解。
///
/// 对应算法设计5.1、5.3、5.4、5.5与试验脚本`xpbd_ring_experiment.py`v5的`Balloon`类。
/// 约束顺序固定：接触 → 腔面积（零柔度，目标A_eq）→ 逐边均匀化到λ_eq与上限 → 分簇形状匹配（质量加权、去动量）。
/// 单位SI；只在物理线程上使用。
public final class SoftBalloon {
    public let law: LatexLaw
    public let vertexCount: Int
    /// 当前位置，m。
    public private(set) var positions: [Vector2]
    /// 速度，m/s。
    public private(set) var velocities: [Vector2]
    /// 形状匹配参考形状（标准形态）。
    public let restPositions: [Vector2]
    /// 各区域在参考形状下的多边形面积。
    public let restAreas: [Double]
    /// 区域列表（腔与喉道区）。
    public let regions: [Region]
    /// 未拉伸边长L0_e，m。
    public private(set) var restEdgeLengths: [Double]
    /// 每顶点乳胶质量，kg。
    public let latexMassPerVertex: [Double]
    /// 每顶点当前惯性质量（乳胶 + 气体份额 + 附加质量份额），kg。
    public private(set) var masses: [Double]
    /// 每条膜边所属区域编号（-1为无归属）。
    public let edgeOwner: [Int]
    /// 每个顶点所属区域编号（共享顶点取后声明的区域，与试验脚本一致）。
    public let regionOfVertex: [Int]
    /// 逐顶点外力累加器（N），每子步清零。
    public var externalForces: [Vector2]

    public init(positions: [Vector2], regions: [Region], law: LatexLaw = .calibrated,
                latexMass: Double = PhysicsConstants.latexMass) {
        self.law = law
        self.vertexCount = positions.count
        self.positions = positions
        self.velocities = Array(repeating: .zero, count: positions.count)
        self.restPositions = positions
        self.regions = regions
        self.externalForces = Array(repeating: .zero, count: positions.count)
        let n = positions.count

        var l0 = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let j = (i + 1) % n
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
                if positiveModulo(j - i, n) == 1 {
                    edges.append(i)
                    edgeOwner[i] = ci
                }
            }
            region.edgeIDs = edges
        }
        for region in regions {
            for e in region.edgeIDs {
                let j = (e + 1) % n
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
            let prev = l0[positiveModulo(i - 1, n)]
            latexMasses[i] = latexMass * (prev + l0[i]) / (2.0 * totalL0)
        }
        self.latexMassPerVertex = latexMasses
        self.masses = latexMasses

        var restAreas: [Double] = []
        for region in regions {
            let a = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
            region.area = a
            restAreas.append(a)
        }
        self.restAreas = restAreas
    }

    // MARK: - 几何与质量

    public func updateRegionGeometry() {
        for region in regions {
            region.area = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
        }
    }

    /// 乳胶 + 内含气体 + 附加质量，按区域顶点均分。
    public func updateMasses(env: GasEnvironment, options: SolverOptions) {
        masses = latexMassPerVertex
        for region in regions {
            let gasMass = region.moles * PhysicsConstants.molarMassAir
            let addedMass = options.addedMassCoefficient * env.density * region.volume()
            let share = (gasMass + addedMass) / Double(region.vertexIDs.count)
            for vid in region.vertexIDs { masses[vid] += share }
        }
    }

    public func edgeLength(_ i: Int) -> Double {
        positions[i].distance(to: positions[(i + 1) % vertexCount])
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

    /// 张力（含柔软程度缩放）。
    @inline(__always)
    func tension(_ lambda: Double, options: SolverOptions) -> Double {
        law.tension(lambda) * options.tensionScale
    }

    // MARK: - 状态设置

    public func setPositions(_ newPositions: [Vector2], resetVelocity: Bool) {
        positions = newPositions
        if resetVelocity { velocities = Array(repeating: .zero, count: vertexCount) }
        updateRegionGeometry()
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

    // MARK: - 子步

    /// 一个XPBD子步。`walls`为半平面接触；窗口等其他接触由调用方在`contactProjection`回调中投影。
    public func substep(dt: Double, env: GasEnvironment, options: SolverOptions, walls: [HalfPlaneWall] = [],
                        contactProjection: ((SoftBalloon, Double) -> Void)? = nil) {
        updateMasses(env: env, options: options)
        let previous = positions
        // 1. 预测
        for i in 0..<vertexCount {
            let m = masses[i]
            var f = externalForces[i]
            let ri = regionOfVertex[i]
            if options.gravityEnabled {
                var mGrav = latexMassPerVertex[i]
                if ri >= 0 {
                    let region = regions[ri]
                    mGrav += region.moles * PhysicsConstants.molarMassAir / Double(region.vertexIDs.count)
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

        // 2. 约束投影：接触 → 面积 → 逐边 → 形状匹配
        updateRegionGeometry()
        for wall in walls { projectWall(wall, dt: dt) }
        contactProjection?(self, dt)
        projectGasArea(dt: dt, env: env, options: options)
        projectEdges(dt: dt, options: options)
        if options.shapeMatchingBeta > 0 { projectShapeMatching(beta: options.shapeMatchingBeta, env: env, options: options) }

        // 3. 速度更新
        let invDt = 1.0 / dt
        for i in 0..<vertexCount { velocities[i] = (positions[i] - previous[i]) * invDt }
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// 逐边迎风二次阻力，隐式更新v_n ← v_n/(1 + c|v_n|dt)。
    func applyDragImplicit(dt: Double, env: GasEnvironment, options: SolverOptions) {
        let cd = options.dragCoefficient
        for i in 0..<vertexCount {
            let j = (i + 1) % vertexCount
            let e = positions[j] - positions[i]
            let len = e.length
            if len < 1e-9 { continue }
            let normal = Vector2(x: e.y / len, y: -e.x / len)  // 逆时针多边形外法向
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
    }

    /// 半平面接触，含库仑摩擦。
    func projectWall(_ wall: HalfPlaneWall, dt: Double) {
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

    /// 通用接触投影：给定顶点、穿透深度（负）、外法向与接触体速度，做法向修正加库仑摩擦。
    public func resolveContact(vertex i: Int, penetration d: Double, normal n: Vector2, bodyVelocity: Vector2,
                               friction: Double, dt: Double) {
        if d >= 0 { return }
        positions[i] -= n * d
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

    /// 腔面积零柔度硬约束，目标A_eq；喉道区只更新目标面积。
    func projectGasArea(dt: Double, env: GasEnvironment, options: SolverOptions) {
        for region in regions {
            let ids = region.vertexIDs
            let count = ids.count
            let a = PolygonMath.signedArea(of: positions, indices: ids)
            region.area = a
            let p = regionPerimeter(region)
            region.perimeter = p
            if region.isThroat {
                region.targetArea = region.area(atPressure: region.imposedPressure, law: law, tensionScale: options.tensionScale)
                continue
            }
            let aTarget = region.equilibriumArea(perimeterNow: p, areaNow: max(a, 1e-9), env: env, law: law,
                                                 tensionScale: options.tensionScale)
            region.targetArea = aTarget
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
            let dl = -c / wsum
            for idx in 0..<count {
                let vid = ids[idx]
                positions[vid] += grads[idx] * (dl / masses[vid])
            }
        }
    }

    /// 逐边：拉伸均匀化到平衡拉伸比λ_eq + 极限硬上限。
    func projectEdges(dt: Double, options: SolverOptions) {
        let dt2 = dt * dt
        for i in 0..<vertexCount {
            let j = (i + 1) % vertexCount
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
            let c: Double
            let alpha: Double
            if len > cap {
                c = len - cap
                alpha = 0.0
            } else {
                let lamBase = max(lamTarget, 1.0)
                c = len - l0 * lamBase
                let slope = law.tensionSlope(at: lamBase) * options.tensionScale
                let k = max(2.0 * slope * depth / l0, 1e-3)
                alpha = 1.0 / k
            }
            let denom = wi + wj + alpha / dt2
            let dl = -c / denom
            let g = d * (1.0 / len)
            positions[i] -= g * (wi * dl)
            positions[j] += g * (wj * dl)
        }
    }

    /// 分簇形状匹配：目标 = 参考形状按√(A_target/A_rest)缩放的刚体拟合；质量加权、共享顶点取平均、去整体动量。
    func projectShapeMatching(beta: Double, env: GasEnvironment, options: SolverOptions) {
        var goalSum = [Vector2](repeating: .zero, count: vertexCount)
        var goalCount = [Int](repeating: 0, count: vertexCount)
        for (ci, region) in regions.enumerated() {
            let ids = region.clusterIDs
            let aGoal: Double
            if let t = region.targetArea {
                aGoal = t
            } else if region.isThroat {
                aGoal = region.deflatedArea
            } else {
                aGoal = region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9),
                                               env: env, law: law, tensionScale: options.tensionScale)
            }
            let scale = (max(aGoal, region.deflatedArea) / restAreas[ci]).squareRoot()
            var mSum = 0.0
            var c = Vector2.zero
            var q0 = Vector2.zero
            for i in ids {
                let m = masses[i]
                mSum += m
                c += positions[i] * m
                q0 += restPositions[i] * m
            }
            c *= 1.0 / mSum
            q0 *= 1.0 / mSum
            var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
            for i in ids {
                let p = positions[i] - c
                let q = (restPositions[i] - q0) * scale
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
                let q = (restPositions[i] - q0) * scale
                let g = Vector2(x: c.x + cs * q.x - sn * q.y, y: c.y + sn * q.x + cs * q.y)
                goalSum[i] += g
                goalCount[i] += 1
            }
        }
        var disp = [Vector2](repeating: .zero, count: vertexCount)
        var momentum = Vector2.zero
        var mTotal = 0.0
        for i in 0..<vertexCount where goalCount[i] > 0 {
            let goal = goalSum[i] * (1.0 / Double(goalCount[i]))
            let d = (goal - positions[i]) * beta
            disp[i] = d
            momentum += d * masses[i]
            mTotal += masses[i]
        }
        if mTotal <= 0 { return }
        let shift = momentum * (1.0 / mTotal)
        for i in 0..<vertexCount where goalCount[i] > 0 {
            positions[i] += disp[i] - shift
        }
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
}

// ===== scripts/dev/harness_main.swift =====

// 参考试验驱动程序：编译进合并文件后作为`main`运行，把A到E的结果以JSON写到标准输出。
// 参数：要运行的试验字母，如 `A B C`；不给则全跑。`--time` 额外输出每个试验耗时。

struct HarnessOutput: Encodable {
    var fps: Double
    var substeps: Int
    var dtSubstep: Double
    var swiftVersion: String
    var A: ReferenceExperiments.ResultA?
    var B: ReferenceExperiments.ResultB?
    var C: ReferenceExperiments.ResultC?
    var D: [ReferenceExperiments.ResultD]?
    var E: [ReferenceExperiments.ResultE]?
    var elapsedSeconds: [String: Double]
    var derived: [String: Double]
}

func nowSeconds() -> Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1e9
}

func runHarness() {
    let args = CommandLine.arguments.dropFirst()
    let wanted = Set(args.filter { !$0.hasPrefix("--") }.map { $0.uppercased() })
    let all = wanted.isEmpty
    var out = HarnessOutput(
        fps: ReferenceExperiments.fps,
        substeps: ReferenceExperiments.substeps,
        dtSubstep: ReferenceExperiments.dt,
        swiftVersion: "unknown",
        elapsedSeconds: [:],
        derived: [:]
    )
    let d = DerivedDefaults.derive(law: .calibrated, lambdaStd: BalloonCalibration.lambdaStd)
    out.derived = [
        "standardVolume": d.standardVolume, "unstretchedRadius": d.unstretchedRadius,
        "standardOverpressure": d.standardOverpressure, "standardMoles": d.standardMoles,
        "maxVolume": d.maxVolume, "maxOverpressureReference": d.maxOverpressureReference, "maxMoles": d.maxMoles,
        "singleInflateVolume": d.singleInflateVolume, "singleDeflateVolume": d.singleDeflateVolume,
        "skinLeakRate": d.skinLeakRate, "nozzleLeakRate": d.nozzleLeakRate, "autoInflateRate": d.autoInflateRate,
        "overInflationRecoveryRateAt100": d.overInflationRecoveryRateAt100,
        "pressurePeakLambda": d.pressurePeak.lambda, "pressurePeak": d.pressurePeak.pressure,
        "pressureDipLambda": d.pressureDip.lambda, "pressureDip": d.pressureDip.pressure,
        "lambdaStd": BalloonCalibration.lambdaStd, "lambdaMax": BalloonCalibration.lambdaMax,
        "t0": BalloonCalibration.unstretchedThickness,
    ]
    #if swift(>=6.0)
    out.swiftVersion = "6.x"
    #elseif swift(>=5.10)
    out.swiftVersion = "5.10"
    #else
    out.swiftVersion = "<5.10"
    #endif

    func timed<T>(_ name: String, _ body: () -> T) -> T {
        let t0 = nowSeconds()
        let r = body()
        out.elapsedSeconds[name] = nowSeconds() - t0
        return r
    }
    if all || wanted.contains("A") { out.A = timed("A") { ReferenceExperiments.experimentA() } }
    if all || wanted.contains("B") { out.B = timed("B") { ReferenceExperiments.experimentB() } }
    if all || wanted.contains("C") { out.C = timed("C") { ReferenceExperiments.experimentC() } }
    if all || wanted.contains("D") { out.D = timed("D") { ReferenceExperiments.experimentD() } }
    if all || wanted.contains("E") { out.E = timed("E") { ReferenceExperiments.experimentE() } }

    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    enc.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
    do {
        let data = try enc.encode(out)
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write("\n".data(using: .utf8)!)
    } catch {
        FileHandle.standardError.write("encode failed: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

runHarness()
