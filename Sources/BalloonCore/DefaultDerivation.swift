import Foundation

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
