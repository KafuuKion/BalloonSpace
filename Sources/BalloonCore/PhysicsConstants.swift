import Foundation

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

    /// 逐气体的摩尔质量覆盖（决策159，需求方2026-09-17需求6「气体类型配置」），kg/mol。
    /// 键为`rawValue`。由`PhysicsWorld.updateSettings`从设置同步过来；非法值忽略。
    /// 做成静态而不是逐次传参，是因为`GasMixture.meanMolarMass`是值类型上的计算属性、
    /// 被压差、喷流、质量份额等多处直接读，逐处传表会把这条改动摊到整个气体子系统上。
    public static var molarMassOverride: [String: Double] = [:]

    /// 摩尔质量，kg/mol。液态水按H2O摩尔质量记，但作为内容物时按体积记账。
    public var molarMass: Double {
        if let v = GasSpecies.molarMassOverride[rawValue], v.isFinite, v > 0 { return v }
        return builtInMolarMass
    }

    /// 内置标称值（不受覆盖影响，界面上要能显示「出厂值」）。
    public var builtInMolarMass: Double {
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
