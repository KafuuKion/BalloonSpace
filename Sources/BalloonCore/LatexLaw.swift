import Foundation

/// 球皮张力律：Mooney-Rivlin双轴薄膜张力乘有限拉伸硬化因子。
///
/// T(λ) = 2·t0·(C1 + C2·λ²)·(1 - λ^-6)·H(λ)，H(λ) = 1 / (1 - ((λ² - 1)/(λ_max² - 1))^m)。
/// T单位N/m，随λ单调递增，λ→λ_max时趋于无限大。见算法设计5.3。
public struct LatexLaw: Equatable, Codable, Sendable {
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
    /// 可选自定义单调张力曲线（R23）。为nil时使用Mooney-Rivlin参数。
    public var customCurve: MaterialCurveConfiguration? = nil

    public init(c1: Double, c2: Double, t0: Double, lambdaMax: Double, hardenExponent: Double,
                customCurve: MaterialCurveConfiguration? = nil) {
        self.c1 = c1
        self.c2 = c2
        self.t0 = t0
        self.lambdaMax = lambdaMax
        self.hardenExponent = hardenExponent
        self.customCurve = customCurve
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
        if let curve = customCurve {
            return Self.customCurveTension(curve, lambda: lambda)
        }
        if lambda <= 1.0 { return 0.0 }
        return 2.0 * t0 * (c1 + c2 * lambda * lambda) * (1.0 - pow(lambda, -6.0)) * hardeningClamped(lambda)
    }

    /// 球形气球平衡压差Δp = 2T/(λ·r0)，r0为未拉伸半径。
    public func sphereOverpressure(lambda: Double, r0: Double) -> Double {
        2.0 * tension(lambda) / (lambda * r0)
    }

    /// 张力律小拉伸斜率dT/dλ在λ=1处的值：12·t0·C1（自定义曲线取首段斜率）。
    public var initialTensionSlope: Double {
        if let curve = customCurve, curve.points.count >= 2 {
            let p0 = curve.points[0], p1 = curve.points[1]
            return (p1.tensionNPerM - p0.tensionNPerM) / (p1.stretch - p0.stretch)
        }
        return 12.0 * t0 * c1
    }

    /// 张力律切线斜率的中心差分近似（与试验脚本一致，步长0.01）；自定义曲线取分段斜率。
    public func tensionSlope(at lambda: Double) -> Double {
        if let curve = customCurve {
            return Self.customCurveSlope(curve, at: lambda)
        }
        let base = max(lambda, 1.0)
        let a = base + 0.01
        let b = max(base - 0.01, 1.0)
        if a <= 1.0 { return initialTensionSlope }
        return (tension(a) - tension(b)) / (a - b)
    }

    private static func customCurveSegmentIndex(_ points: [MaterialCurvePoint], lambda: Double) -> Int {
        var lo = 1, hi = points.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if points[mid].stretch < lambda { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    private static func customCurveTension(_ curve: MaterialCurveConfiguration, lambda: Double) -> Double {
        if lambda <= 1.0 { return 0.0 }
        let pts = curve.points
        guard pts.count >= 2 else { return 0.0 }
        if lambda > curve.maxStretch {
            let prev = pts[pts.count - 2], last = pts[pts.count - 1]
            let finalSlope = (last.tensionNPerM - prev.tensionNPerM) / (last.stretch - prev.stretch)
            return last.tensionNPerM + finalSlope * (lambda - curve.maxStretch)
        }
        let i = customCurveSegmentIndex(pts, lambda: lambda)
        let a = pts[i - 1], b = pts[i]
        if lambda == b.stretch { return b.tensionNPerM }
        let fraction = (lambda - a.stretch) / (b.stretch - a.stretch)
        return a.tensionNPerM + fraction * (b.tensionNPerM - a.tensionNPerM)
    }

    private static func customCurveSlope(_ curve: MaterialCurveConfiguration, at lambda: Double) -> Double {
        let pts = curve.points
        guard pts.count >= 2 else { return 0.0 }
        if lambda <= 1.0 {
            return (pts[1].tensionNPerM - pts[0].tensionNPerM) / (pts[1].stretch - pts[0].stretch)
        }
        if lambda > curve.maxStretch {
            let prev = pts[pts.count - 2], last = pts[pts.count - 1]
            return (last.tensionNPerM - prev.tensionNPerM) / (last.stretch - prev.stretch)
        }
        let i = customCurveSegmentIndex(pts, lambda: lambda)
        let a = pts[i - 1], b = pts[i]
        return (b.tensionNPerM - a.tensionNPerM) / (b.stretch - a.stretch)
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

// Stable, exact constitutive values for new material identities. Old archives
// retain the literal calibrated identity and decode unchanged.
extension LatexLaw {
    private struct CustomCurveIdentityEnvelope: Codable {
        let c1: Double
        let c2: Double
        let t0: Double
        let lambdaMax: Double
        let hardenExponent: Double
        let customCurve: MaterialCurveConfiguration
    }

    private static let curveIdentityPrefix = "latex-curve-v1:"

    var admittedMaterialParameters: Bool {
        if let curve = customCurve {
            return lambdaMax.isFinite && lambdaMax > 1 && (lambdaMax * lambdaMax).isFinite &&
                c1.isFinite && c2.isFinite && c1 >= 0 && c2 >= 0 &&
                t0.isFinite && t0 > 0 && hardenExponent.isFinite &&
                curve.points.count >= 2 &&
                initialTensionSlope.isFinite && initialTensionSlope >= 0
        }
        return [c1,c2,t0,lambdaMax,hardenExponent].allSatisfy { $0.isFinite } &&
        c1 >= 0 && c2 >= 0 && c1+c2 > 0 && (c1+c2).isFinite &&
        t0 > 0 && lambdaMax > 1 && hardenExponent > 0 &&
        (lambdaMax*lambdaMax).isFinite && initialTensionSlope.isFinite
    }
    var materialIdentity: String {
        if let curve = customCurve {
            let envelope = CustomCurveIdentityEnvelope(
                c1: c1, c2: c2, t0: t0, lambdaMax: lambdaMax,
                hardenExponent: hardenExponent, customCurve: curve)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let data = try? encoder.encode(envelope) {
                return Self.curveIdentityPrefix + data.base64EncodedString()
            }
        }
        if self == .calibrated { return "calibrated" }
        return "latex-bits-v1:" + [c1,c2,t0,lambdaMax,hardenExponent].map { String($0.bitPattern,radix:16) }.joined(separator:":")
    }
    static func materialIdentity(_ identity: String) -> LatexLaw? {
        if identity == "calibrated" { return .calibrated }
        if identity.hasPrefix(curveIdentityPrefix) {
            let b64 = String(identity.dropFirst(curveIdentityPrefix.count))
            guard let data = Data(base64Encoded: b64),
                  let env = try? JSONDecoder().decode(CustomCurveIdentityEnvelope.self, from: data) else {
                return nil
            }
            let law = LatexLaw(c1: env.c1, c2: env.c2, t0: env.t0, lambdaMax: env.lambdaMax,
                               hardenExponent: env.hardenExponent, customCurve: env.customCurve)
            return law.admittedMaterialParameters && law.materialIdentity == identity ? law : nil
        }
        let parts=identity.split(separator:":")
        guard parts.count==6,parts[0]=="latex-bits-v1" else {return nil}
        let bits=parts.dropFirst().compactMap {UInt64($0,radix:16)}
        guard bits.count==5 else {return nil}
        let v=bits.map{Double(bitPattern:$0)}
        let law=LatexLaw(c1:v[0],c2:v[1],t0:v[2],lambdaMax:v[3],hardenExponent:v[4])
        return law.admittedMaterialParameters && law.materialIdentity==identity ? law:nil
    }
}

// Validate raw reference inputs before LatexProperties' legacy denominator
// fallbacks can hide invalid persisted or programmatic settings.
extension LatexProperties {
    var admittedMaterialReferenceInputs:Bool {
        let positive=[flatBodyWidth,flatBodyLength,flatTotalLength,flatNeckWidth,
                      standardBodyWidth,maxBodyWidth,latexDensity,latexMass]
        let baseValid = positive.allSatisfy{$0.isFinite && $0>0}
            && flatTotalLength>=flatBodyLength
            && standardBodyWidth>flatBodyWidth && maxBodyWidth>standardBodyWidth
            && lambdaStd.isFinite && lambdaMax.isFinite
            && unstretchedAreaTwoLayers.isFinite && unstretchedAreaTwoLayers>0
        if let curve = customCurve {
            return baseValid && curve.maxStretch > 1 && law.admittedMaterialParameters
        }
        return baseValid && law.admittedMaterialParameters
    }
}

/// Global softness applied to the solver options of every body.
/// Every unrelated SolverOptions field is preserved bit-for-bit.
enum SoftnessSolverOptions {
    static func applying(softness s:Double,to original:SolverOptions) -> SolverOptions {
        var o=original
        o.localNeckRigidMode=s<=0
        if s<=0 {
            o.shapeMatchingBeta=1.0;o.tensionScale=1.0
        } else if s>=100 {
            o.shapeMatchingBeta=SoftnessMapping.shapeMatchingBeta(100)
            o.tensionScale=0.0
        } else {
            o.shapeMatchingBeta=SoftnessMapping.shapeMatchingBeta(s)
            o.tensionScale=SoftnessMapping.tensionScale(s)
        }
        return o
    }
}
