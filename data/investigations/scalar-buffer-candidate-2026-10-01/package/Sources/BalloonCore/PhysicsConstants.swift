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

// 气体与液体物种`GasSpecies`与它的注册表在`GasRegistry.swift`（IF-5：由枚举改成值类型，
// 种类从「写死在类型里」变成「注册表里的数据」，用户可以新增）。
