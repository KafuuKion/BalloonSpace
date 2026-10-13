import Foundation
import Accelerate
import Darwin

public struct Vec2: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(x: 0.0, y: 0.0)
    public var lengthSquared: Double { x * x + y * y }
    public var length: Double { sqrt(lengthSquared) }
    public var isFinite: Bool { x.isFinite && y.isFinite }
    public var perpendicularCCW: Vec2 { Vec2(x: -y, y: x) }

    public static func +(lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
    public static func -(lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(x: lhs.x - rhs.x, y: lhs.y - rhs.y) }
    public static prefix func -(value: Vec2) -> Vec2 { Vec2(x: -value.x, y: -value.y) }
    public static func *(lhs: Vec2, rhs: Double) -> Vec2 { Vec2(x: lhs.x * rhs, y: lhs.y * rhs) }
    public static func *(lhs: Double, rhs: Vec2) -> Vec2 { rhs * lhs }
    public static func /(lhs: Vec2, rhs: Double) -> Vec2 { Vec2(x: lhs.x / rhs, y: lhs.y / rhs) }
    public static func +=(lhs: inout Vec2, rhs: Vec2) { lhs = lhs + rhs }
    public static func -=(lhs: inout Vec2, rhs: Vec2) { lhs = lhs - rhs }

    public static func dot(_ a: Vec2, _ b: Vec2) -> Double { a.x * b.x + a.y * b.y }
    public static func cross(_ a: Vec2, _ b: Vec2) -> Double { a.x * b.y - a.y * b.x }
    public static func signedAngle(from a: Vec2, to b: Vec2) -> Double {
        atan2(cross(a, b), dot(a, b))
    }
}

public struct ParticleState: Sendable {
    public var positions: [Vec2]
    public var previousPositions: [Vec2]
    public var velocities: [Vec2]
    public var inverseMasses: [Double]

    public init(positions: [Vec2], velocities: [Vec2], inverseMasses: [Double]) {
        self.positions = positions
        self.previousPositions = positions
        self.velocities = velocities
        self.inverseMasses = inverseMasses
    }
}

public enum RingRole: String, Sendable {
    case outer
    case hole
}

public struct Ring: Sendable {
    public var indices: [Int]
    public var role: RingRole

    public init(indices: [Int], role: RingRole) {
        self.indices = indices
        self.role = role
    }
}

public enum MaterialRegion: String, Sendable {
    case membrane
    case neck
    case knot
}

public struct DistanceConstraint: Sendable {
    public var i: Int
    public var j: Int
    public var restLength: Double
    public var extensionalRigidityEA: Double
    public var region: MaterialRegion

    public init(i: Int, j: Int, restLength: Double, extensionalRigidityEA: Double, region: MaterialRegion = .membrane) {
        self.i = i
        self.j = j
        self.restLength = restLength
        self.extensionalRigidityEA = extensionalRigidityEA
        self.region = region
    }

    // EA/(2*l0)*(l-l0)^2 gives compliance l0/EA. Membrane and neck use only the tensile branch; knot stays bilateral.
    public var compliance: Double { restLength / extensionalRigidityEA }
}

public struct AngleConstraint: Sendable {
    public var previous: Int
    public var center: Int
    public var next: Int
    public var referenceAngle: Double
    public var dualLength: Double
    public var bendingRigidity: Double
    public var region: MaterialRegion

    public init(previous: Int, center: Int, next: Int, referenceAngle: Double, dualLength: Double, bendingRigidity: Double, region: MaterialRegion = .membrane) {
        self.previous = previous
        self.center = center
        self.next = next
        self.referenceAngle = referenceAngle
        self.dualLength = dualLength
        self.bendingRigidity = bendingRigidity
        self.region = region
    }

    // B/(2*lDual)*(theta-theta0)^2 gives compliance lDual/B.
    public var compliance: Double { dualLength / bendingRigidity }
}

public struct TriangleShapeGradients: Sendable {
    public var i0: Vec2
    public var i1: Vec2
    public var i2: Vec2

    public init(i0: Vec2, i1: Vec2, i2: Vec2) {
        self.i0 = i0
        self.i1 = i1
        self.i2 = i2
    }

    public subscript(_ localIndex: Int) -> Vec2 {
        switch localIndex {
        case 0: return i0
        case 1: return i1
        case 2: return i2
        default: preconditionFailure("triangle local index must be 0...2")
        }
    }
}

public struct TriangleShapeEvaluation: Sendable {
    public var c1: Double
    public var c2: Double
    public var determinantF: Double
    public var gradientsC1: TriangleShapeGradients
    public var gradientsC2: TriangleShapeGradients
}

public struct TriangleCompressionEvaluation: Sendable {
    public var shear1: Double
    public var shear2: Double
    public var determinantF: Double
    public var energy: Double
    public var energyGradient: TriangleShapeGradients
    public var gradientsShear1: TriangleShapeGradients
    public var gradientsShear2: TriangleShapeGradients
    public var gradientsDeterminant: TriangleShapeGradients
    public var shearHessianWeight: Double
    public var determinantHessianWeight: Double
}

struct TriangleFrozenStrainRateEvaluation {
    let residuals: [Double]
    let gradients: [TriangleShapeGradients]
}

/// The three rows of TriangleFrozenStrainRateEvaluation as fixed fields (no heap arrays in the material assembly).
struct TriangleFrozenStrainRateComponents {
    let r0: Double
    let r1: Double
    let r2: Double
    let g0: TriangleShapeGradients
    let g1: TriangleShapeGradients
    let g2: TriangleShapeGradients

    func component(_ k: Int) -> (residual: Double, gradients: TriangleShapeGradients) {
        switch k {
        case 0: return (r0, g0)
        case 1: return (r1, g1)
        default: return (r2, g2)
        }
    }
}

/// Read-only Jacobian arrays prepared for one Kernel in one island solve. Never retains residuals or weights.
struct PreparedFrozenDampingJacobians {
    struct Triangle {
        let j0: [GlobalEnergyJacobianEntry]
        let j1: [GlobalEnergyJacobianEntry]
        let j2: [GlobalEnergyJacobianEntry]

        func component(_ index: Int) -> [GlobalEnergyJacobianEntry] {
            switch index {
            case 0: return j0
            case 1: return j1
            default: return j2
            }
        }
    }

    let triangles: [Triangle]
    fileprivate let referenceIdentity: AnyObject
    fileprivate let start: [Vec2]
    fileprivate let dofMap: [Int]
    fileprivate let metrics: [TriangleShapeMetric]
}

struct TriangleShapeMetric: Sendable {
    let inv00: Double
    let inv01: Double
    let inv10: Double
    let inv11: Double
    let referenceArea: Double
}

public struct TriangleShapeConstraint: Sendable {
    public static let minimumReferenceDoubleArea = 1e-12 // m^2
    public static let minimumDeterminantF = 1e-10 // dimensionless

    public let i0: Int
    public let i1: Int
    public let i2: Int
    public let inv00: Double
    public let inv01: Double
    public let inv10: Double
    public let inv11: Double
    public let referenceArea: Double
    public let shearModulusMu2D: Double

    public init(i0: Int, i1: Int, i2: Int, referencePositions: [Vec2], shearModulusMu2D: Double) throws {
        guard Set([i0, i1, i2]).count == 3, [i0, i1, i2].allSatisfy({ referencePositions.indices.contains($0) }), shearModulusMu2D.isFinite, shearModulusMu2D > 0.0 else {
            throw KernelInputError.invalidConstraint
        }
        let r1 = referencePositions[i1] - referencePositions[i0]
        let r2 = referencePositions[i2] - referencePositions[i0]
        let determinant = Vec2.cross(r1, r2)
        guard determinant.isFinite, abs(determinant) > Self.minimumReferenceDoubleArea else {
            throw KernelInputError.invalidConstraint
        }
        self.i0 = i0
        self.i1 = i1
        self.i2 = i2
        self.inv00 = r2.y / determinant
        self.inv01 = -r2.x / determinant
        self.inv10 = -r1.y / determinant
        self.inv11 = r1.x / determinant
        self.referenceArea = 0.5 * abs(determinant)
        self.shearModulusMu2D = shearModulusMu2D
    }

    public var compliance: Double { 1.0 / (shearModulusMu2D * referenceArea) }

    public func evaluate(positions: [Vec2]) -> TriangleShapeEvaluation {
        evaluate(positions: positions, metric: TriangleShapeMetric(inv00: inv00, inv01: inv01, inv10: inv10, inv11: inv11, referenceArea: referenceArea))
    }

    public func evaluate(positions: [Vec2], referencePositions: [Vec2]) -> TriangleShapeEvaluation {
        evaluate(positions: positions, metric: metric(referencePositions: referencePositions))
    }

    func metric(referencePositions: [Vec2]) -> TriangleShapeMetric {
        let r1 = referencePositions[i1] - referencePositions[i0]
        let r2 = referencePositions[i2] - referencePositions[i0]
        let determinant = Vec2.cross(r1, r2)
        return TriangleShapeMetric(
            inv00: r2.y / determinant,
            inv01: -r2.x / determinant,
            inv10: -r1.y / determinant,
            inv11: r1.x / determinant,
            referenceArea: 0.5 * abs(determinant)
        )
    }

    func evaluate(positions: [Vec2], metric: TriangleShapeMetric) -> TriangleShapeEvaluation {
        let a = positions[i1] - positions[i0]
        let b = positions[i2] - positions[i0]
        let f1 = a * metric.inv00 + b * metric.inv10
        let f2 = a * metric.inv01 + b * metric.inv11
        let gradient1I1 = f1 * metric.inv00 - f2 * metric.inv01
        let gradient1I2 = f1 * metric.inv10 - f2 * metric.inv11
        let gradient2I1 = f2 * metric.inv00 + f1 * metric.inv01
        let gradient2I2 = f2 * metric.inv10 + f1 * metric.inv11
        return TriangleShapeEvaluation(
            c1: 0.5 * (f1.lengthSquared - f2.lengthSquared),
            c2: Vec2.dot(f1, f2),
            determinantF: Vec2.cross(f1, f2),
            gradientsC1: TriangleShapeGradients(i0: -(gradient1I1 + gradient1I2), i1: gradient1I1, i2: gradient1I2),
            gradientsC2: TriangleShapeGradients(i0: -(gradient2I1 + gradient2I2), i1: gradient2I1, i2: gradient2I2)
        )
    }

    func frozenStrainRate(start: [Vec2], positions: [Vec2], metric: TriangleShapeMetric) -> TriangleFrozenStrainRateEvaluation {
        let c = frozenStrainRateComponents(start: start, positions: positions, metric: metric)
        return TriangleFrozenStrainRateEvaluation(residuals: [c.r0, c.r1, c.r2], gradients: [c.g0, c.g1, c.g2])
    }

    /// The three frozen strain-rate rows (residual and particle gradients) without heap arrays; `frozenStrainRate` wraps them.
    func frozenStrainRateComponents(start: [Vec2], positions: [Vec2], metric: TriangleShapeMetric) -> TriangleFrozenStrainRateComponents {
        func columns(_ points: [Vec2]) -> (Vec2, Vec2) {
            let edge1 = points[i1] - points[i0]
            let edge2 = points[i2] - points[i0]
            return (edge1 * metric.inv00 + edge2 * metric.inv10, edge1 * metric.inv01 + edge2 * metric.inv11)
        }
        let (f01, f02) = columns(start)
        let (f1, f2) = columns(positions)
        let df1 = f1 - f01
        let df2 = f2 - f02
        func gradients(_ derivativeF1: Vec2, _ derivativeF2: Vec2) -> TriangleShapeGradients {
            let i1Gradient = derivativeF1 * metric.inv00 + derivativeF2 * metric.inv01
            let i2Gradient = derivativeF1 * metric.inv10 + derivativeF2 * metric.inv11
            return TriangleShapeGradients(i0: -(i1Gradient + i2Gradient), i1: i1Gradient, i2: i2Gradient)
        }
        let shearScale = 1.0 / sqrt(2.0)
        return TriangleFrozenStrainRateComponents(
            r0: Vec2.dot(f01, df1), r1: Vec2.dot(f02, df2), r2: (Vec2.dot(f01, df2) + Vec2.dot(f02, df1)) * shearScale,
            g0: gradients(f01, .zero), g1: gradients(.zero, f02), g2: gradients(f02 * shearScale, f01 * shearScale)
        )
    }

    /// Q82 opt-in: exact change of the rotationally invariant Green strain. The three Gauss-Newton rows retain a
    /// positive-semidefinite approximate Hessian, while their residuals and gradients are exact at the current pose.
    func objectiveStrainRateComponents(start: [Vec2], positions: [Vec2], metric: TriangleShapeMetric) -> TriangleFrozenStrainRateComponents {
        func columns(_ points: [Vec2]) -> (Vec2, Vec2) {
            let edge1 = points[i1] - points[i0]
            let edge2 = points[i2] - points[i0]
            return (edge1 * metric.inv00 + edge2 * metric.inv10, edge1 * metric.inv01 + edge2 * metric.inv11)
        }
        let (f01, f02) = columns(start)
        let (f1, f2) = columns(positions)
        func gradients(_ derivativeF1: Vec2, _ derivativeF2: Vec2) -> TriangleShapeGradients {
            let i1Gradient = derivativeF1 * metric.inv00 + derivativeF2 * metric.inv01
            let i2Gradient = derivativeF1 * metric.inv10 + derivativeF2 * metric.inv11
            return TriangleShapeGradients(i0: -(i1Gradient + i2Gradient), i1: i1Gradient, i2: i2Gradient)
        }
        let shearScale = 1.0 / sqrt(2.0)
        return TriangleFrozenStrainRateComponents(
            r0: 0.5 * (f1.lengthSquared - f01.lengthSquared),
            r1: 0.5 * (f2.lengthSquared - f02.lengthSquared),
            r2: (Vec2.dot(f1, f2) - Vec2.dot(f01, f02)) * shearScale,
            g0: gradients(f1, .zero), g1: gradients(.zero, f2),
            g2: gradients(f2 * shearScale, f1 * shearScale)
        )
    }

    public func energy(positions: [Vec2]) -> Double {
        let evaluation = evaluate(positions: positions)
        return 0.5 * shearModulusMu2D * referenceArea * (evaluation.c1 * evaluation.c1 + evaluation.c2 * evaluation.c2)
    }

    /// Energy operation order exactly matches compressionResistantEvaluation; derivatives are unused on retries.
    func compressionResistantScalarEnergy(positions: [Vec2], metric: TriangleShapeMetric) -> Double? {
        let edge1 = positions[i1] - positions[i0]
        let edge2 = positions[i2] - positions[i0]
        let f1 = edge1 * metric.inv00 + edge2 * metric.inv10
        let f2 = edge1 * metric.inv01 + edge2 * metric.inv11
        let determinantF = Vec2.cross(f1, f2)
        guard determinantF > 0.0 && determinantF.isFinite else { return nil }
        let shear1 = f1.x - f2.y
        let shear2 = f2.x + f1.y
        let materialCoefficient = shearModulusMu2D * metric.referenceArea
        let compressionDensity = determinantF - 1.0 - log(determinantF)
        return materialCoefficient * (0.5 * (shear1 * shear1 + shear2 * shear2) + compressionDensity)
    }

    public func compressionResistantEvaluation(positions: [Vec2]) -> TriangleCompressionEvaluation? {
        compressionResistantEvaluation(
            positions: positions,
            metric: TriangleShapeMetric(inv00: inv00, inv01: inv01, inv10: inv10, inv11: inv11, referenceArea: referenceArea)
        )
    }

    func compressionResistantEvaluation(positions: [Vec2], metric: TriangleShapeMetric) -> TriangleCompressionEvaluation? {
        let edge1 = positions[i1] - positions[i0]
        let edge2 = positions[i2] - positions[i0]
        let f1 = edge1 * metric.inv00 + edge2 * metric.inv10
        let f2 = edge1 * metric.inv01 + edge2 * metric.inv11
        let determinantF = Vec2.cross(f1, f2)
        guard determinantF > 0.0 && determinantF.isFinite else { return nil }

        func particleGradients(_ derivativeF1: Vec2, _ derivativeF2: Vec2) -> TriangleShapeGradients {
            let i1Gradient = derivativeF1 * metric.inv00 + derivativeF2 * metric.inv01
            let i2Gradient = derivativeF1 * metric.inv10 + derivativeF2 * metric.inv11
            return TriangleShapeGradients(i0: -(i1Gradient + i2Gradient), i1: i1Gradient, i2: i2Gradient)
        }

        let shear1 = f1.x - f2.y
        let shear2 = f2.x + f1.y
        let gradientsShear1 = particleGradients(Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: -1.0))
        let gradientsShear2 = particleGradients(Vec2(x: 0.0, y: 1.0), Vec2(x: 1.0, y: 0.0))
        let gradientsDeterminant = particleGradients(
            Vec2(x: f2.y, y: -f2.x),
            Vec2(x: -f1.y, y: f1.x)
        )
        let materialCoefficient = shearModulusMu2D * metric.referenceArea
        let compressionDensity = determinantF - 1.0 - log(determinantF)
        let compressionDerivative = 1.0 - 1.0 / determinantF
        let energyGradient = TriangleShapeGradients(
            i0: materialCoefficient * (gradientsShear1.i0 * shear1 + gradientsShear2.i0 * shear2 + gradientsDeterminant.i0 * compressionDerivative),
            i1: materialCoefficient * (gradientsShear1.i1 * shear1 + gradientsShear2.i1 * shear2 + gradientsDeterminant.i1 * compressionDerivative),
            i2: materialCoefficient * (gradientsShear1.i2 * shear1 + gradientsShear2.i2 * shear2 + gradientsDeterminant.i2 * compressionDerivative)
        )
        return TriangleCompressionEvaluation(
            shear1: shear1,
            shear2: shear2,
            determinantF: determinantF,
            energy: materialCoefficient * (0.5 * (shear1 * shear1 + shear2 * shear2) + compressionDensity),
            energyGradient: energyGradient,
            gradientsShear1: gradientsShear1,
            gradientsShear2: gradientsShear2,
            gradientsDeterminant: gradientsDeterminant,
            shearHessianWeight: materialCoefficient,
            determinantHessianWeight: materialCoefficient / (determinantF * determinantF)
        )
    }
}

public struct InflationReferenceGeometry: Sendable {
    public let deflatedPositions: [Vec2]
    public let normalPositions: [Vec2]
    public let maxPositions: [Vec2]

    public init(deflatedPositions: [Vec2], normalPositions: [Vec2], maxPositions: [Vec2]) {
        self.deflatedPositions = deflatedPositions
        self.normalPositions = normalPositions
        self.maxPositions = maxPositions
    }

    public func positions(at fill: Double) -> [Vec2] {
        let f = min(max(fill, 0.0), 1.0)
        let first: [Vec2]
        let second: [Vec2]
        let t: Double
        if f <= 0.5 {
            first = deflatedPositions
            second = normalPositions
            t = f / 0.5
        } else {
            first = normalPositions
            second = maxPositions
            t = (f - 0.5) / 0.5
        }
        return zip(first, second).map { $0 + ($1 - $0) * t }
    }

    func materialPositions(from raw: [Vec2], at fill: Double, rings: [Ring], mode: GlobalMaterialInflationReferenceMode) -> [Vec2] {
        guard mode == .normalAreaAboveNormal && fill > 0.5 else { return raw }
        let normalArea = Geometry.netArea(positions: normalPositions, rings: rings)
        let rawArea = Geometry.netArea(positions: raw, rings: rings)
        precondition(normalArea > 0.0 && rawArea > 0.0, "area-normalized material reference requires positive net area")
        let center = raw.reduce(Vec2.zero, +) / Double(raw.count)
        let scale = sqrt(normalArea / rawArea)
        return raw.map { center + ($0 - center) * scale }
    }
}

public struct TriangleAreaEvaluation: Sendable {
    public var signedArea: Double
    public var gradients: TriangleShapeGradients
}

public struct TriangleAreaConstraint: Sendable {
    public static let minimumTargetArea = 1e-12 // m^2

    public let i0: Int
    public let i1: Int
    public let i2: Int
    public let deflatedArea: Double
    public let normalArea: Double
    public let maxArea: Double

    public init(i0: Int, i1: Int, i2: Int, deflatedArea: Double, normalArea: Double, maxArea: Double) throws {
        guard Set([i0, i1, i2]).count == 3,
              [deflatedArea, normalArea, maxArea].allSatisfy({ $0.isFinite && $0 > Self.minimumTargetArea }) else {
            throw KernelInputError.invalidConstraint
        }
        self.i0 = i0
        self.i1 = i1
        self.i2 = i2
        self.deflatedArea = deflatedArea
        self.normalArea = normalArea
        self.maxArea = maxArea
    }

    public func goal(at fill: Double) -> Double {
        FillCurve(deflatedArea: deflatedArea, normalArea: normalArea, maxArea: maxArea).area(at: fill)
    }

    public func evaluate(positions: [Vec2]) -> TriangleAreaEvaluation {
        let x0 = positions[i0]
        let x1 = positions[i1]
        let x2 = positions[i2]
        let a = x1 - x0
        let b = x2 - x0
        let gradientI1 = -(b.perpendicularCCW) * 0.5
        let gradientI2 = a.perpendicularCCW * 0.5
        return TriangleAreaEvaluation(
            signedArea: 0.5 * Vec2.cross(a, b),
            gradients: TriangleShapeGradients(i0: -(gradientI1 + gradientI2), i1: gradientI1, i2: gradientI2)
        )
    }
}

public struct FillCurve: Sendable {
    public var deflatedArea: Double
    public var normalArea: Double
    public var maxArea: Double

    public init(deflatedArea: Double, normalArea: Double, maxArea: Double) {
        self.deflatedArea = deflatedArea
        self.normalArea = normalArea
        self.maxArea = maxArea
    }

    public func area(at fill: Double) -> Double {
        let f = min(max(fill, 0.0), 1.0)
        if f <= 0.5 {
            return deflatedArea + (normalArea - deflatedArea) * (f / 0.5)
        }
        return normalArea + (maxArea - normalArea) * ((f - 0.5) / 0.5)
    }
}

public struct IndexPair: Sendable {
    public var first: Int
    public var second: Int

    public init(_ first: Int, _ second: Int) {
        self.first = first
        self.second = second
    }
}

public struct NeckSection: Sendable {
    public var left: Int
    public var right: Int

    public init(left: Int, right: Int) {
        self.left = left
        self.right = right
    }
}

public struct NeckMetrics: Sendable {
    public var axialLength: Double
    public var rootWidth: Double
    public var tipWidth: Double
}

public struct NeckSpec: Sendable {
    public var root: NeckSection
    public var tip: NeckSection
    public var knotPairs: [IndexPair]

    public init(root: NeckSection, tip: NeckSection, knotPairs: [IndexPair]) {
        self.root = root
        self.tip = tip
        self.knotPairs = knotPairs
    }

    public func measure(in positions: [Vec2]) -> NeckMetrics {
        let rootLeft = positions[root.left]
        let rootRight = positions[root.right]
        let tipLeft = positions[tip.left]
        let tipRight = positions[tip.right]
        let rootCenter = (rootLeft + rootRight) * 0.5
        let tipCenter = (tipLeft + tipRight) * 0.5
        return NeckMetrics(
            axialLength: (tipCenter - rootCenter).length,
            rootWidth: (rootRight - rootLeft).length,
            tipWidth: (tipRight - tipLeft).length
        )
    }
}

public struct ReferenceShape: Sendable {
    public var restPositions: [Vec2]
    public var rings: [Ring]
    public var distanceConstraints: [DistanceConstraint]
    public var angleConstraints: [AngleConstraint]
    public var fillCurve: FillCurve
    public var neck: NeckSpec?
    public var triangleConstraints: [TriangleShapeConstraint]
    public var triangleAreaConstraints: [TriangleAreaConstraint]
    public var inflationReferenceGeometry: InflationReferenceGeometry?

    public init(
        restPositions: [Vec2],
        rings: [Ring],
        distanceConstraints: [DistanceConstraint],
        angleConstraints: [AngleConstraint],
        fillCurve: FillCurve,
        neck: NeckSpec?,
        triangleConstraints: [TriangleShapeConstraint] = [],
        triangleAreaConstraints: [TriangleAreaConstraint] = [],
        inflationReferenceGeometry: InflationReferenceGeometry? = nil
    ) {
        self.restPositions = restPositions
        self.rings = rings
        self.distanceConstraints = distanceConstraints
        self.angleConstraints = angleConstraints
        self.fillCurve = fillCurve
        self.neck = neck
        self.triangleConstraints = triangleConstraints
        self.triangleAreaConstraints = triangleAreaConstraints
        self.inflationReferenceGeometry = inflationReferenceGeometry
    }
}

public enum PrototypeDefaults {
    public static let timeStep = 1.0 / 120.0
    public static let substeps = 2
    public static let iterations = 8
    public static let membraneEA = 20.0              // N
    public static let neckEA = 6.0                   // N
    public static let knotEA = 100.0                 // N
    public static let membraneB = 2e-4               // N*m^2
    public static let neckB = 5e-5                   // N*m^2
    public static let areaCompliance = 5e-5          // m^3/N
    public static let grabCompliance = 2e-5          // m/N
    public static let dampingRate = 1.5              // 1/s
}

public struct KernelParameters: Sendable {
    public var areaCompliance: Double
    public var dampingRate: Double
    public var geometryTolerance: Double
    public var airDragCoefficient: Double
    public var materialRelaxationTime: Double
    /// Boundary form drag BFD (docs/handoff/v2-boundary-drag-design-2026-09-24.md 2.2): share phi_f of the whole-body drag
    /// C = `airDragCoefficient` carried by the outer-ring end-point dissipation potential; the decision 270 per-particle
    /// coefficients are scaled by phi_iso = 1 - phi_f. 0 (the Kernel default) keeps decision 270 bitwise unchanged; the
    /// World sets it from `WorldConfiguration.boundaryDrag` (default 1).
    public var formDragShare: Double
    /// BFD leeward weight lambda: phi_lambda(s) = max(s, 0)^3 + lambda max(-s, 0)^3 (design 2.2, default 1).
    public var leewardFraction: Double
    /// BFD tangential skin-friction ratio kappa_t (design 2.2, default 0.02).
    public var tangentialRatio: Double
    /// Addendum A.1.2: low-Reynolds linear BFD term a_e/(2h) [v_n s_n^2 + v_t s_t^2], v_n and v_t in m/s (Kernel default 0,
    /// World default 0.003 each when phi_f > 0).
    public var viscousNormalSpeed: Double
    public var viscousTangentialSpeed: Double
    /// Addendum A.1.1: rigid-rotation drag D_w = phi_f k_w I0/(2h) q^2 with k_w in 1/s (Kernel default 0, World default 0.6
    /// when phi_f > 0). It is assembled only while the BFD is on (beta > 0).
    public var rotationalDampingRate: Double

    public init(
        areaCompliance: Double = PrototypeDefaults.areaCompliance,
        dampingRate: Double = PrototypeDefaults.dampingRate,
        geometryTolerance: Double = 1e-9,
        airDragCoefficient: Double = 0.0,
        materialRelaxationTime: Double = 0.0,
        formDragShare: Double = 0.0,
        leewardFraction: Double = 1.0,
        tangentialRatio: Double = 0.02,
        viscousNormalSpeed: Double = 0.0,
        viscousTangentialSpeed: Double = 0.0,
        rotationalDampingRate: Double = 0.0
    ) {
        self.areaCompliance = areaCompliance
        self.dampingRate = dampingRate
        self.geometryTolerance = geometryTolerance
        self.airDragCoefficient = airDragCoefficient
        self.materialRelaxationTime = materialRelaxationTime
        self.formDragShare = formDragShare
        self.leewardFraction = leewardFraction
        self.tangentialRatio = tangentialRatio
        self.viscousNormalSpeed = viscousNormalSpeed
        self.viscousTangentialSpeed = viscousTangentialSpeed
        self.rotationalDampingRate = rotationalDampingRate
    }

    /// The BFD fields are finite and in range: phi_f in [0, 1], the other coefficients non-negative.
    var boundaryDragIsValid: Bool {
        let values = [formDragShare, leewardFraction, tangentialRatio, viscousNormalSpeed, viscousTangentialSpeed, rotationalDampingRate]
        return values.allSatisfy { $0.isFinite && $0 >= 0.0 } && formDragShare <= 1.0
    }
}

struct QuadraticAirDragEvaluation {
    let energy: Double
    let gradient: Vec2
    let hxx: Double
    let hxy: Double
    let hyy: Double
}

enum QuadraticAirDrag {
    static func evaluate(displacement: Vec2, coefficient: Double, h: Double) -> QuadraticAirDragEvaluation {
        let distance = displacement.length
        if coefficient == 0.0 || distance == 0.0 {
            return QuadraticAirDragEvaluation(energy: 0.0, gradient: .zero, hxx: 0.0, hxy: 0.0, hyy: 0.0)
        }
        let scale = coefficient / (h * h)
        return QuadraticAirDragEvaluation(
            energy: scale * distance * distance * distance / 3.0,
            gradient: displacement * (scale * distance),
            hxx: scale * (distance + displacement.x * displacement.x / distance),
            hxy: scale * displacement.x * displacement.y / distance,
            hyy: scale * (distance + displacement.y * displacement.y / distance)
        )
    }
}

/// BFD end-point term of one outer edge (design 2.2, 2.4 and addendum A.1.2): with s_n = n.r, s_t = t.r (t = perp(n)),
/// w = 1 windward (s_n > 0) and lambda leeward,
/// D = a/(3h^2) [w |s_n|^3 + kappa |s_t|^3] + a/(2h) [v_n s_n^2 + v_t s_t^2],
/// gradient a/h^2 (w |s_n| s_n n + kappa |s_t| s_t t) + a/h (v_n s_n n + v_t s_t t) and Hessian
/// a/h^2 (2 w |s_n| n n^T + 2 kappa |s_t| t t^T) + a/h (v_n n n^T + v_t t t^T). All zero at r = 0 except the linear
/// Hessian.
enum BoundaryFormDrag {
    static func evaluate(
        relative r: Vec2, normal n: Vec2, weight a: Double, lambda: Double, kappa: Double,
        viscousNormal vn: Double, viscousTangential vt: Double, h: Double
    ) -> QuadraticAirDragEvaluation {
        let sn = Vec2.dot(n, r)
        let t = Vec2(x: -n.y, y: n.x)
        let st = Vec2.dot(t, r)
        let w = sn > 0.0 ? 1.0 : lambda
        let cubic = a / (h * h)
        let linear = a / h
        let an = abs(sn), at = abs(st)
        let energy = cubic * (w * an * an * an + kappa * at * at * at) / 3.0 + linear * (vn * sn * sn + vt * st * st) / 2.0
        let gn = cubic * w * an * sn + linear * vn * sn
        let gt = cubic * kappa * at * st + linear * vt * st
        let hn = 2.0 * cubic * w * an + linear * vn
        let ht = 2.0 * cubic * kappa * at + linear * vt
        return QuadraticAirDragEvaluation(
            energy: energy,
            gradient: n * gn + t * gt,
            hxx: hn * n.x * n.x + ht * t.x * t.x,
            hxy: hn * n.x * n.y + ht * t.x * t.y,
            hyy: hn * n.y * n.y + ht * t.y * t.y
        )
    }
}

/// Addendum A.1.1 rigid-rotation drag on the frozen segment-start frame: over the free particles c0 = sum m x0 / M,
/// r0_i = x0_i - c0, I0 = sum m |r0|^2, g_i = m_i perp(r0_i) / I0 (perp(v) = (-v_y, v_x)), the linearized rotation
/// increment q(x) = sum g_i . (x_i - x0_i) and D_w = coefficient q^2 / 2 with coefficient = rate I0 / h (rate = phi_f k_w).
/// Gradient coefficient q g_i, constant rank-one Hessian coefficient g g^T. Translations give q = 0 exactly up to rounding
/// (sum g_i = 0); grad D_w . (x - x0) = 2 D_w.
struct RigidRotationDrag {
    let jacobian: [Vec2]
    let q: Double
    let coefficient: Double
    let inertia: Double

    var energy: Double { 0.5 * coefficient * q * q }
    var slope: Double { coefficient * q }

    static func evaluate(positions: [Vec2], substepStart: [Vec2], inverseMasses: [Double], rate: Double, h: Double) -> RigidRotationDrag? {
        guard rate > 0.0 else { return nil }
        var mass = 0.0
        var centroid = Vec2.zero
        for p in positions.indices where inverseMasses[p] > 0.0 {
            let m = 1.0 / inverseMasses[p]
            mass += m
            centroid += substepStart[p] * m
        }
        guard mass > 0.0 else { return nil }
        centroid = centroid / mass
        var inertia = 0.0
        for p in positions.indices where inverseMasses[p] > 0.0 {
            inertia += (substepStart[p] - centroid).lengthSquared / inverseMasses[p]
        }
        guard inertia > 0.0 else { return nil }
        var jacobian = Array(repeating: Vec2.zero, count: positions.count)
        var q = 0.0
        for p in positions.indices where inverseMasses[p] > 0.0 {
            let r = substepStart[p] - centroid
            jacobian[p] = Vec2(x: -r.y, y: r.x) * (1.0 / (inverseMasses[p] * inertia))
            q += Vec2.dot(jacobian[p], positions[p] - substepStart[p])
        }
        return RigidRotationDrag(jacobian: jacobian, q: q, coefficient: rate * inertia / h, inertia: inertia)
    }

    /// Addendum A.1.1: the Hessian is dropped (gradient on the K0 side) while its mass-metric size k_w h relative to the
    /// inertia is at most this; above it one dense low-rank row carries it.
    static let rowThreshold = 0.02
}

public struct GrabConstraint: Sendable {
    public var vertex: Int
    public var target: Vec2
    public var compliance: Double

    public init(vertex: Int, target: Vec2, compliance: Double = PrototypeDefaults.grabCompliance) {
        self.vertex = vertex
        self.target = target
        self.compliance = compliance
    }
}

public struct Ground: Sendable {
    public var y: Double

    public init(y: Double) {
        self.y = y
    }
}

public enum KernelFailure: String, Error, Sendable {
    case nonFiniteState
    case invalidTopology
    case groundPenetration
}

public enum KernelInputError: Error, CustomStringConvertible {
    case inconsistentParticleArrays
    case invalidParticleValue
    case invalidReference
    case invalidConstraint
    case invalidRing
    case invalidNeck
    case invalidParameters

    public var description: String {
        switch self {
        case .inconsistentParticleArrays: return "particle arrays must have the same nonzero count"
        case .invalidParticleValue: return "particle values must be finite and inverse masses nonnegative"
        case .invalidReference: return "reference positions and fill areas are invalid"
        case .invalidConstraint: return "constraint indices or material values are invalid"
        case .invalidRing: return "ring indices or reference geometry are invalid"
        case .invalidNeck: return "neck indices are invalid"
        case .invalidParameters: return "kernel parameters must be finite and positive where required"
        }
    }
}

public struct KernelDiagnostics: Sendable {
    public var actualNetArea: Double
    public var areaGoal: Double
    public var areaResidual: Double
    public var constitutivePressure2D: Double
    public var solverAreaPressure: Double
    public var neck: NeckMetrics?
    public var maxEdgeStrain: Double
    public var maxGroundPenetration: Double
    public var isFinite: Bool
    public var ringOrientationValid: Bool
    public var topologyValid: Bool
    public var distanceConstraintMultipliers: [Double]
    public var triangleConstraintMultipliers: [Vec2]
    public var triangleAreaConstraintMultipliers: [Double]
    public var feasibilityLimitedUpdateCount: Int
    public var minimumFeasibilityStepScale: Double
    public var substepsCompleted: Int
    public var iterationsPerSubstep: Int
}

public struct StepResult: Sendable {
    public var positions: [Vec2]
    public var velocities: [Vec2]
    public var failure: KernelFailure?
    public var diagnostics: KernelDiagnostics
    public var elapsedSeconds: Double
}

public enum GlobalMaterialExperimentError: Error, Equatable, Sendable {
    case angleConstraintsUnsupported
    case groundUnsupported
    case zeroComplianceGrabUnsupported
    case selfContactRequiresShapeModulus
    case selfContactRequiresMaterialArea
    case areaNormalizedReferenceRequiresSharedCavity
    case areaNormalizedReferenceRequiresGeometry
}

public enum GlobalMaterialAreaCoupling: String, Sendable {
    case localCells
    case sharedCavity
}

public enum GlobalMaterialInflationReferenceMode: String, Sendable {
    case sharedGeometry
    case normalAreaAboveNormal
}

public enum GlobalMaterialSelfContact: String, Sendable {
    case disabled
    case barrier
    case areaWeightedBarrier
    case boundaryIntegratedBarrier
}

public enum GlobalMaterialShapeEnergy: String, Sendable {
    case scaleInvariantShear
    case compressionResistant
}

public enum GlobalMaterialStopReason: String, Sendable {
    case completed
    case converged
    case stalled
    case factorizationFailed
    case nonFiniteState
    case invalidTopology
}

public struct GlobalMaterialOuterDiagnostic: Sendable {
    public var substepIndex: Int
    public var outerIteration: Int
    public var energyBefore: Double
    public var energyAfter: Double
    public var acceptedStepScale: Double
    public var linearResidualNorm: Double
    public var relativeLinearResidual: Double
    public var cpuSeconds: Double
}

public struct GlobalMaterialStepResult: Sendable {
    public var positions: [Vec2]
    public var velocities: [Vec2]
    public var failure: KernelFailure?
    public var stopReason: GlobalMaterialStopReason
    public var diagnostics: KernelDiagnostics
    public var outerDiagnostics: [GlobalMaterialOuterDiagnostic]
    public var solverAreaPressureAvailable: Bool
    public var elapsedSeconds: Double
}

public enum Geometry {
    public static func signedArea(positions: [Vec2], indices: [Int]) -> Double {
        guard indices.count >= 3 else { return 0.0 }
        var twiceArea = 0.0
        for offset in indices.indices {
            let a = positions[indices[offset]]
            let b = positions[indices[(offset + 1) % indices.count]]
            twiceArea += Vec2.cross(a, b)
        }
        return 0.5 * twiceArea
    }

    public static func netArea(positions: [Vec2], rings: [Ring]) -> Double {
        rings.reduce(0.0) { partial, ring in
            let magnitude = abs(signedArea(positions: positions, indices: ring.indices))
            return partial + (ring.role == .outer ? magnitude : -magnitude)
        }
    }

    public static func segmentsIntersect(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2) -> Bool {
        BoundaryCCD.segmentsIntersectAtRest(a, b, c, d)
    }
}

/// Conservative static bounds for the existing tolerant BoundaryCCD narrow phase. No tolerance or predicate is changed.
/// The certificate is deliberately restricted to ordinary finite scales and well-resolved edges; nil means old loops.
/// Let u = Double.ulpOfOne and L bound every edge length and every endpoint separation. In the guarded range, normal
/// arithmetic gives an absolute error below 32*u*L^2 for the four orientation expressions, including subtraction of
/// coordinates. This is below the OLD pair orientation tolerance 512*u*pairL^2, using that pair's own length bound.
/// Thus oppositeSigns beyond the old tolerance has the true geometric signs: disjoint raw boxes cannot properly cross.
/// For pointLiesOnSegment, use the computed edge E and relative vector R. Its rounded dot/cross differ from E dot R and
/// E cross R by at most 8*u*L^2. Accepted projections lie in [-CT*length, rounded(|E|^2)+CT*length]. Resolve R into its
/// parallel and perpendicular components: the endpoint extension and transverse displacement together are bounded by
/// 3*(CT + OT/minEdge), including norm, product and coordinate subtraction error. minEdge >= L*2^-20 keeps the denominator
/// well resolved; L in [2^-100,2^100] keeps squared lengths/tolerances away from underflow/overflow. The outward-rounded
/// factor 8 below strictly dominates that bound. NaN, extreme translation, unresolved edges or overflow never filter.
/// In particular OT/minEdge is essential: a short edge can accept a point far outside a CT-expanded ordinary box.
enum P3StaticBoundaryBounds {
    struct Box {
        var lower: Vec2
        var upper: Vec2

        func mayOverlap(_ other: Box, margin: Double) -> Bool {
            (upper.x + margin).nextUp >= other.lower.x && (other.upper.x + margin).nextUp >= lower.x
                && (upper.y + margin).nextUp >= other.lower.y && (other.upper.y + margin).nextUp >= lower.y
        }
    }

    struct Certificate {
        var boxes: [Box]
        var edgeBoxes: [[Box]]
        var margin: Double
    }

    static func certificate(rings: [[Ring]], positions: [[Vec2]]) -> Certificate? {
        guard rings.count == positions.count && !rings.isEmpty else { return nil }
        let minimumScale = 0x1p-100, maximumScale = 0x1p100
        var combinedLower = Vec2(x: .infinity, y: .infinity)
        var combinedUpper = Vec2(x: -.infinity, y: -.infinity)
        var minLength = Double.infinity
        var maxLength = 0.0
        var boxes: [Box] = []
        var edgeBoxes: [[Box]] = []
        for group in rings.indices {
            var lower = Vec2(x: .infinity, y: .infinity)
            var upper = Vec2(x: -.infinity, y: -.infinity)
            var edges: [Box] = []
            for ring in rings[group] {
                guard !ring.indices.isEmpty else { return nil }
                for i in ring.indices.indices {
                    let a = positions[group][ring.indices[i]]
                    let b = positions[group][ring.indices[(i + 1) % ring.indices.count]]
                    guard a.isFinite && b.isFinite && abs(a.x) <= maximumScale && abs(a.y) <= maximumScale && abs(b.x) <= maximumScale && abs(b.y) <= maximumScale else { return nil }
                    let length = (b - a).length
                    minLength = min(minLength, length)
                    maxLength = max(maxLength, length)
                    let box = Box(lower: Vec2(x: min(a.x, b.x), y: min(a.y, b.y)), upper: Vec2(x: max(a.x, b.x), y: max(a.y, b.y)))
                    edges.append(box)
                    lower = Vec2(x: min(lower.x, box.lower.x), y: min(lower.y, box.lower.y))
                    upper = Vec2(x: max(upper.x, box.upper.x), y: max(upper.y, box.upper.y))
                }
            }
            guard !edges.isEmpty else { return nil }
            boxes.append(Box(lower: lower, upper: upper))
            edgeBoxes.append(edges)
            combinedLower = Vec2(x: min(combinedLower.x, lower.x), y: min(combinedLower.y, lower.y))
            combinedUpper = Vec2(x: max(combinedUpper.x, upper.x), y: max(combinedUpper.y, upper.y))
        }
        // Same expressions as pairLengthScale; monotonic subtraction/squares/sqrt of the enclosing diagonal bound all
        // pair endpoint separations. Direct edge lengths also remain in the maximum to match its exact expression.
        let scale = max(maxLength, (combinedUpper - combinedLower).length)
        guard scale.isFinite && scale >= minimumScale && scale <= maximumScale && minLength >= scale * 0x1p-20 else { return nil }
        let coordinateTolerance = BoundaryCCD.scaledCoordinateTolerance(scale)
        let orientationTolerance = 512.0 * Double.ulpOfOne * scale * scale
        let transverse = (orientationTolerance / minLength).nextUp
        let margin = (8.0 * (coordinateTolerance.nextUp + transverse).nextUp).nextUp
        guard margin.isFinite && margin > 0 else { return nil }
        return Certificate(boxes: boxes, edgeBoxes: edgeBoxes, margin: margin)
    }

    static func ringsMayIntersect(_ first: [Ring], _ firstPositions: [Vec2], _ second: [Ring], _ secondPositions: [Vec2]) -> Bool {
        guard let certificate = certificate(rings: [first, second], positions: [firstPositions, secondPositions]) else { return true }
        return certificate.boxes[0].mayOverlap(certificate.boxes[1], margin: certificate.margin)
    }
}


/// A boundary edge identified by its ring and its start offset inside `Ring.indices`.
public struct BoundaryEdgeID: Equatable, Sendable {
    public var ring: Int
    public var edge: Int

    public init(ring: Int, edge: Int) {
        self.ring = ring
        self.edge = edge
    }
}

/// The earliest geometric contact in one normalized linear-motion interval.
public struct BoundaryContact: Equatable, Sendable {
    public var fraction: Double
    public var first: BoundaryEdgeID
    public var second: BoundaryEdgeID

    public init(fraction: Double, first: BoundaryEdgeID, second: BoundaryEdgeID) {
        self.fraction = fraction
        self.first = first
        self.second = second
    }
}

public enum BoundaryCCD {
    static func segmentsIntersectAtRest(_ first0: Vec2, _ first1: Vec2, _ second0: Vec2, _ second1: Vec2) -> Bool {
        let zero = Vec2.zero
        let lengthScale = pairLengthScale(first0, first1, zero, zero, second0, second1, zero, zero)
        return segmentsContact(
            first0,
            first1,
            second0,
            second1,
            coordinateTolerance: scaledCoordinateTolerance(lengthScale),
            orientationTolerance: scaledOrientationTolerance(lengthScale)
        )
    }

    /// Finds the earliest contact among all ring-edge pairs without a shared topological vertex.
    /// Positions already touching or intersecting are in-domain and return fraction zero.
    /// The caller keeps material edges nondegenerate; this query only detects contact and applies no response.
    public static func earliestContact(positions: [Vec2], displacements: [Vec2], rings: [Ring]) -> BoundaryContact? {
        precondition(positions.count == displacements.count)
        precondition(positions.allSatisfy(\.isFinite) && displacements.allSatisfy(\.isFinite))
        var edges: [(id: BoundaryEdgeID, i0: Int, i1: Int)] = []
        for ringIndex in rings.indices {
            let indices = rings[ringIndex].indices
            guard indices.count >= 2 else { continue }
            precondition(indices.allSatisfy(positions.indices.contains))
            for edge in indices.indices {
                edges.append((BoundaryEdgeID(ring: ringIndex, edge: edge), indices[edge], indices[(edge + 1) % indices.count]))
            }
        }

        var earliest: BoundaryContact?
        for firstIndex in edges.indices {
            let first = edges[firstIndex]
            for secondIndex in edges.indices where secondIndex > firstIndex {
                let second = edges[secondIndex]
                if first.i0 == second.i0 || first.i0 == second.i1 || first.i1 == second.i0 || first.i1 == second.i1 { continue }
                let lengthScale = pairLengthScale(
                    positions[first.i0], positions[first.i1], displacements[first.i0], displacements[first.i1],
                    positions[second.i0], positions[second.i1], displacements[second.i0], displacements[second.i1]
                )
                let coordinateTolerance = scaledCoordinateTolerance(lengthScale)
                if !sweptBoundsOverlap(
                    positions[first.i0], positions[first.i1], displacements[first.i0], displacements[first.i1],
                    positions[second.i0], positions[second.i1], displacements[second.i0], displacements[second.i1],
                    tolerance: coordinateTolerance
                ) { continue }
                guard let fraction = firstContactFraction(
                    firstStart0: positions[first.i0], firstStart1: positions[first.i1],
                    firstDisplacement0: displacements[first.i0], firstDisplacement1: displacements[first.i1],
                    secondStart0: positions[second.i0], secondStart1: positions[second.i1],
                    secondDisplacement0: displacements[second.i0], secondDisplacement1: displacements[second.i1]
                ) else { continue }
                if earliest == nil || fraction < earliest!.fraction {
                    earliest = BoundaryContact(fraction: fraction, first: first.id, second: second.id)
                }
            }
        }
        return earliest
    }

    /// Earliest contact fraction over an explicit edge list in a shared index space. Pairs of two edges with a negative
    /// owner (static external geometry) are skipped, same-owner pairs are tested only when `includeSameOwner` is true,
    /// pairs of two different owners are skipped when `ownerPairAllowed` returns false for them (nil: every pair is
    /// tested), and pairs sharing a topological vertex are skipped exactly as in `earliestContact`.
    static func earliestContactFraction(
        positions: [Vec2],
        displacements: [Vec2],
        edges: [(i0: Int, i1: Int)],
        owners: [Int],
        includeSameOwner: Bool,
        ownerPairAllowed: ((Int, Int) -> Bool)? = nil,
        edgePairAllowed: ((Int, Int) -> Bool)? = nil
    ) -> Double? {
        precondition(positions.count == displacements.count && edges.count == owners.count)
        var earliest: Double?
        for (firstIndex, secondIndex) in broadPhasePairs(positions: positions, displacements: displacements, edges: edges) {
            let first = edges[firstIndex]
            do {
                if owners[firstIndex] < 0 && owners[secondIndex] < 0 { continue }
                if owners[firstIndex] == owners[secondIndex] && !includeSameOwner { continue }
                if let allowed = ownerPairAllowed, owners[firstIndex] != owners[secondIndex], !allowed(owners[firstIndex], owners[secondIndex]) { continue }
                if let allowed = edgePairAllowed, !allowed(firstIndex, secondIndex) { continue }
                let second = edges[secondIndex]
                if first.i0 == second.i0 || first.i0 == second.i1 || first.i1 == second.i0 || first.i1 == second.i1 { continue }
                let lengthScale = pairLengthScale(
                    positions[first.i0], positions[first.i1], displacements[first.i0], displacements[first.i1],
                    positions[second.i0], positions[second.i1], displacements[second.i0], displacements[second.i1]
                )
                let coordinateTolerance = scaledCoordinateTolerance(lengthScale)
                if !sweptBoundsOverlap(
                    positions[first.i0], positions[first.i1], displacements[first.i0], displacements[first.i1],
                    positions[second.i0], positions[second.i1], displacements[second.i0], displacements[second.i1],
                    tolerance: coordinateTolerance
                ) { continue }
                guard let fraction = firstContactFraction(
                    firstStart0: positions[first.i0], firstStart1: positions[first.i1],
                    firstDisplacement0: displacements[first.i0], firstDisplacement1: displacements[first.i1],
                    secondStart0: positions[second.i0], secondStart1: positions[second.i1],
                    secondDisplacement0: displacements[second.i0], secondDisplacement1: displacements[second.i1]
                ) else { continue }
                if earliest == nil || fraction < earliest! { earliest = fraction }
            }
        }
        return earliest
    }

    /// Earliest point-segment event of `earliestContactFraction` with the same pair filter and tolerances, identifying
    /// the moving point and the segment it reaches. A pair already touching at the start returns fraction 0 with
    /// point -1 (no approach side exists). Ties keep the first pair and candidate in edge-list order.
    static func earliestContactEvent(
        positions: [Vec2],
        displacements: [Vec2],
        edges: [(i0: Int, i1: Int)],
        owners: [Int],
        includeSameOwner: Bool,
        ownerPairAllowed: ((Int, Int) -> Bool)? = nil,
        edgePairAllowed: ((Int, Int) -> Bool)? = nil
    ) -> (fraction: Double, point: Int, edge0: Int, edge1: Int)? {
        precondition(positions.count == displacements.count && edges.count == owners.count)
        var earliest: (fraction: Double, point: Int, edge0: Int, edge1: Int)?
        for (firstIndex, secondIndex) in broadPhasePairs(positions: positions, displacements: displacements, edges: edges) {
            let first = edges[firstIndex]
            do {
                if owners[firstIndex] < 0 && owners[secondIndex] < 0 { continue }
                if owners[firstIndex] == owners[secondIndex] && !includeSameOwner { continue }
                if let allowed = ownerPairAllowed, owners[firstIndex] != owners[secondIndex], !allowed(owners[firstIndex], owners[secondIndex]) { continue }
                if let allowed = edgePairAllowed, !allowed(firstIndex, secondIndex) { continue }
                let second = edges[secondIndex]
                if first.i0 == second.i0 || first.i0 == second.i1 || first.i1 == second.i0 || first.i1 == second.i1 { continue }
                let lengthScale = pairLengthScale(
                    positions[first.i0], positions[first.i1], displacements[first.i0], displacements[first.i1],
                    positions[second.i0], positions[second.i1], displacements[second.i0], displacements[second.i1]
                )
                let coordinateTolerance = scaledCoordinateTolerance(lengthScale)
                let orientationTolerance = scaledOrientationTolerance(lengthScale)
                if !sweptBoundsOverlap(
                    positions[first.i0], positions[first.i1], displacements[first.i0], displacements[first.i1],
                    positions[second.i0], positions[second.i1], displacements[second.i0], displacements[second.i1],
                    tolerance: coordinateTolerance
                ) { continue }
                if segmentsContact(
                    positions[first.i0], positions[first.i1], positions[second.i0], positions[second.i1],
                    coordinateTolerance: coordinateTolerance, orientationTolerance: orientationTolerance
                ) {
                    if earliest == nil || 0.0 < earliest!.fraction { earliest = (0.0, -1, first.i0, first.i1) }
                    continue
                }
                let candidates: [(point: Int, segment: (i0: Int, i1: Int))] = [
                    (first.i0, second), (first.i1, second), (second.i0, first), (second.i1, first),
                ]
                for candidate in candidates {
                    guard let fraction = movingPointSegmentContact(
                        point: positions[candidate.point], pointDisplacement: displacements[candidate.point],
                        segment0: positions[candidate.segment.i0], segment1: positions[candidate.segment.i1],
                        segmentDisplacement0: displacements[candidate.segment.i0],
                        segmentDisplacement1: displacements[candidate.segment.i1],
                        coordinateTolerance: coordinateTolerance,
                        orientationTolerance: orientationTolerance
                    ) else { continue }
                    if earliest == nil || fraction < earliest!.fraction {
                        earliest = (fraction, candidate.point, candidate.segment.i0, candidate.segment.i1)
                    }
                }
            }
        }
        return earliest
    }

    static func firstContactFraction(
        firstStart0: Vec2,
        firstStart1: Vec2,
        firstDisplacement0: Vec2,
        firstDisplacement1: Vec2,
        secondStart0: Vec2,
        secondStart1: Vec2,
        secondDisplacement0: Vec2,
        secondDisplacement1: Vec2
    ) -> Double? {
        let lengthScale = pairLengthScale(
            firstStart0, firstStart1, firstDisplacement0, firstDisplacement1,
            secondStart0, secondStart1, secondDisplacement0, secondDisplacement1
        )
        let coordinateTolerance = scaledCoordinateTolerance(lengthScale)
        let orientationTolerance = scaledOrientationTolerance(lengthScale)
        if segmentsContact(
            firstStart0, firstStart1, secondStart0, secondStart1,
            coordinateTolerance: coordinateTolerance,
            orientationTolerance: orientationTolerance
        ) { return 0.0 }

        let candidates = [
            movingPointSegmentContact(
                point: firstStart0, pointDisplacement: firstDisplacement0,
                segment0: secondStart0, segment1: secondStart1,
                segmentDisplacement0: secondDisplacement0, segmentDisplacement1: secondDisplacement1,
                coordinateTolerance: coordinateTolerance,
                orientationTolerance: orientationTolerance
            ),
            movingPointSegmentContact(
                point: firstStart1, pointDisplacement: firstDisplacement1,
                segment0: secondStart0, segment1: secondStart1,
                segmentDisplacement0: secondDisplacement0, segmentDisplacement1: secondDisplacement1,
                coordinateTolerance: coordinateTolerance,
                orientationTolerance: orientationTolerance
            ),
            movingPointSegmentContact(
                point: secondStart0, pointDisplacement: secondDisplacement0,
                segment0: firstStart0, segment1: firstStart1,
                segmentDisplacement0: firstDisplacement0, segmentDisplacement1: firstDisplacement1,
                coordinateTolerance: coordinateTolerance,
                orientationTolerance: orientationTolerance
            ),
            movingPointSegmentContact(
                point: secondStart1, pointDisplacement: secondDisplacement1,
                segment0: firstStart0, segment1: firstStart1,
                segmentDisplacement0: firstDisplacement0, segmentDisplacement1: firstDisplacement1,
                coordinateTolerance: coordinateTolerance,
                orientationTolerance: orientationTolerance
            ),
        ].compactMap { $0 }
        return candidates.min()
    }

    private static func movingPointSegmentContact(
        point: Vec2,
        pointDisplacement: Vec2,
        segment0: Vec2,
        segment1: Vec2,
        segmentDisplacement0: Vec2,
        segmentDisplacement1: Vec2,
        coordinateTolerance: Double,
        orientationTolerance: Double
    ) -> Double? {
        let edge = segment1 - segment0
        let edgeDisplacement = segmentDisplacement1 - segmentDisplacement0
        let relative = point - segment0
        let relativeDisplacement = pointDisplacement - segmentDisplacement0
        let c0 = Vec2.cross(edge, relative)
        let c1 = Vec2.cross(edgeDisplacement, relative) + Vec2.cross(edge, relativeDisplacement)
        let c2 = Vec2.cross(edgeDisplacement, relativeDisplacement)

        if abs(c0) <= orientationTolerance && abs(c1) <= orientationTolerance && abs(c2) <= orientationTolerance {
            let endpointContacts = [
                movingPointCoincidence(
                    first: point, firstDisplacement: pointDisplacement,
                    second: segment0, secondDisplacement: segmentDisplacement0,
                    coordinateTolerance: coordinateTolerance
                ),
                movingPointCoincidence(
                    first: point, firstDisplacement: pointDisplacement,
                    second: segment1, secondDisplacement: segmentDisplacement1,
                    coordinateTolerance: coordinateTolerance
                ),
            ].compactMap { $0 }
            return endpointContacts.min()
        }

        let roots = polynomialRoots(c0: c0, c1: c1, c2: c2, coefficientTolerance: orientationTolerance)
        var earliest: Double?
        for value in roots {
            let timeTolerance = 256.0 * Double.ulpOfOne
            if value < -timeTolerance || value > 1.0 + timeTolerance { continue }
            let fraction = min(max(value, 0.0), 1.0)
            let p = point + pointDisplacement * fraction
            let a = segment0 + segmentDisplacement0 * fraction
            let b = segment1 + segmentDisplacement1 * fraction
            if pointLiesOnSegment(p, a, b, coordinateTolerance: coordinateTolerance, orientationTolerance: orientationTolerance) {
                earliest = min(earliest ?? fraction, fraction)
            }
        }
        return earliest
    }

    private static func polynomialRoots(c0: Double, c1: Double, c2: Double, coefficientTolerance: Double) -> [Double] {
        if abs(c2) <= coefficientTolerance {
            if abs(c1) <= coefficientTolerance { return [] }
            return [-c0 / c1]
        }
        var discriminant = c1 * c1 - 4.0 * c2 * c0
        let discriminantScale = max(abs(c1 * c1), abs(4.0 * c2 * c0), Double.leastNormalMagnitude)
        let discriminantTolerance = 256.0 * Double.ulpOfOne * discriminantScale
        if discriminant < 0.0 && discriminant >= -discriminantTolerance { discriminant = 0.0 }
        if discriminant < 0.0 { return [] }
        let squareRoot = sqrt(discriminant)
        let q = -0.5 * (c1 + (c1 >= 0.0 ? squareRoot : -squareRoot))
        if q == 0.0 { return [-c1 / (2.0 * c2)] }
        let first = q / c2
        let second = c0 / q
        if abs(first - second) <= 256.0 * Double.ulpOfOne * max(abs(first), abs(second), 1.0) { return [first] }
        return [first, second]
    }

    private static func movingPointCoincidence(
        first: Vec2,
        firstDisplacement: Vec2,
        second: Vec2,
        secondDisplacement: Vec2,
        coordinateTolerance: Double
    ) -> Double? {
        let relative = first - second
        let relativeDisplacement = firstDisplacement - secondDisplacement
        if relative.length <= coordinateTolerance { return 0.0 }
        let dominantIsX = abs(relativeDisplacement.x) >= abs(relativeDisplacement.y)
        let denominator = dominantIsX ? relativeDisplacement.x : relativeDisplacement.y
        if abs(denominator) <= coordinateTolerance { return nil }
        let numerator = dominantIsX ? relative.x : relative.y
        let value = -numerator / denominator
        let timeTolerance = 256.0 * Double.ulpOfOne
        if value < -timeTolerance || value > 1.0 + timeTolerance { return nil }
        let fraction = min(max(value, 0.0), 1.0)
        let separation = relative + relativeDisplacement * fraction
        return separation.length <= coordinateTolerance ? fraction : nil
    }

    private static func segmentsContact(
        _ a: Vec2,
        _ b: Vec2,
        _ c: Vec2,
        _ d: Vec2,
        coordinateTolerance: Double,
        orientationTolerance: Double
    ) -> Bool {
        let o1 = Vec2.cross(b - a, c - a)
        let o2 = Vec2.cross(b - a, d - a)
        let o3 = Vec2.cross(d - c, a - c)
        let o4 = Vec2.cross(d - c, b - c)
        if oppositeSigns(o1, o2, tolerance: orientationTolerance) && oppositeSigns(o3, o4, tolerance: orientationTolerance) { return true }
        return pointLiesOnSegment(c, a, b, coordinateTolerance: coordinateTolerance, orientationTolerance: orientationTolerance)
            || pointLiesOnSegment(d, a, b, coordinateTolerance: coordinateTolerance, orientationTolerance: orientationTolerance)
            || pointLiesOnSegment(a, c, d, coordinateTolerance: coordinateTolerance, orientationTolerance: orientationTolerance)
            || pointLiesOnSegment(b, c, d, coordinateTolerance: coordinateTolerance, orientationTolerance: orientationTolerance)
    }

    private static func oppositeSigns(_ first: Double, _ second: Double, tolerance: Double) -> Bool {
        (first > tolerance && second < -tolerance) || (first < -tolerance && second > tolerance)
    }

    private static func pointLiesOnSegment(
        _ value: Vec2,
        _ a: Vec2,
        _ b: Vec2,
        coordinateTolerance: Double,
        orientationTolerance: Double
    ) -> Bool {
        let edge = b - a
        let length = edge.length
        if length <= coordinateTolerance { return (value - a).length <= coordinateTolerance }
        if abs(Vec2.cross(edge, value - a)) > orientationTolerance { return false }
        let projection = Vec2.dot(value - a, edge)
        let projectionTolerance = coordinateTolerance * length
        return projection >= -projectionTolerance && projection <= edge.lengthSquared + projectionTolerance
    }

    /// Margin of `broadPhasePairs` in units of `scaledCoordinateTolerance` of the global length scale (1 suffices, see there).
    static let broadPhaseMarginFactor = 2.0

    /// Sort-and-sweep broad phase of the edge-pair CCD: every pair (first < second) whose swept boxes, computed with the
    /// expressions of `sweptBoundsOverlap`, overlap within `margin`, in ascending (first, second) order, i.e. the order of
    /// the all-pairs loop it replaces; the exact per-pair code (filters, `sweptBoundsOverlap`, roots) then runs unchanged on
    /// these pairs, so the result is bitwise that of the all-pairs loop provided no pair passing `sweptBoundsOverlap` is
    /// left out. Margin argument: the per-pair tolerance is 256 eps times `pairLengthScale`, the largest of the floor
    /// sqrt(leastNormal), both edges' start and end lengths, the start and end distances of the two i0 nodes and the four
    /// displacement lengths. The global scale below takes the same floor, the same edge and displacement lengths (same
    /// expressions, same values) and the diagonal of the box of all swept boxes; every node distance of a pair is at most
    /// that diagonal, because each coordinate difference is at most the box extent in exact arithmetic and IEEE rounding of
    /// the subtraction, squares, sum and sqrt is monotone. Hence 256 eps times the global scale bounds every pair
    /// tolerance (the power-of-two factor is exact), and so does the margin for any factor >= 1; rounding of maxX + margin is
    /// monotone in the margin, so a pair within the tolerance is within the margin. Input with a non-finite coordinate of
    /// any edge node, displacement or end position returns every pair: min and max do not propagate NaN (they return one
    /// argument depending on the order), so the boxes alone cannot show it, and a NaN sort key would break the sweep.
    static func broadPhasePairs(positions: [Vec2], displacements: [Vec2], edges: [(i0: Int, i1: Int)]) -> [(Int, Int)] {
        let m = edges.count
        if m < 2 { return [] }
        var minX = Array(repeating: 0.0, count: m)
        var maxX = Array(repeating: 0.0, count: m)
        var minY = Array(repeating: 0.0, count: m)
        var maxY = Array(repeating: 0.0, count: m)
        var scale = sqrt(Double.leastNormalMagnitude)
        var lower = Vec2(x: Double.infinity, y: Double.infinity)
        var upper = Vec2(x: -Double.infinity, y: -Double.infinity)
        var finite = true
        for e in 0..<m {
            let a0 = positions[edges[e].i0], a1 = positions[edges[e].i1]
            let da0 = displacements[edges[e].i0], da1 = displacements[edges[e].i1]
            let a0End = a0 + da0, a1End = a1 + da1
            finite = finite && a0.isFinite && a1.isFinite && da0.isFinite && da1.isFinite && a0End.isFinite && a1End.isFinite
            minX[e] = min(min(a0.x, a1.x), min(a0End.x, a1End.x))
            maxX[e] = max(max(a0.x, a1.x), max(a0End.x, a1End.x))
            minY[e] = min(min(a0.y, a1.y), min(a0End.y, a1End.y))
            maxY[e] = max(max(a0.y, a1.y), max(a0End.y, a1End.y))
            scale = max(scale, (a1 - a0).length)
            scale = max(scale, (a1End - a0End).length)
            scale = max(scale, da0.length)
            scale = max(scale, da1.length)
            lower = Vec2(x: min(lower.x, minX[e]), y: min(lower.y, minY[e]))
            upper = Vec2(x: max(upper.x, maxX[e]), y: max(upper.y, maxY[e]))
        }
        guard finite && scale.isFinite else {
            // Non-finite input: fall back to every pair so the exact code sees exactly what it saw before.
            var all: [(Int, Int)] = []
            for i in 0..<m { for j in (i + 1)..<m { all.append((i, j)) } }
            return all
        }
        scale = max(scale, (upper - lower).length)
        let margin = broadPhaseMarginFactor * scaledCoordinateTolerance(scale)
        let order = (0..<m).sorted { minX[$0] < minX[$1] || (minX[$0] == minX[$1] && $0 < $1) }
        var pairs: [(Int, Int)] = []
        for k in 0..<m {
            let i = order[k]
            let reach = maxX[i] + margin
            var l = k + 1
            while l < m {
                let j = order[l]
                if minX[j] > reach { break }
                if maxY[i] + margin >= minY[j] && maxY[j] + margin >= minY[i] { pairs.append((min(i, j), max(i, j))) }
                l += 1
            }
        }
        pairs.sort { $0.0 < $1.0 || ($0.0 == $1.0 && $0.1 < $1.1) }
        return pairs
    }

    static func sweptBoundsOverlap(
        _ a0: Vec2, _ a1: Vec2, _ da0: Vec2, _ da1: Vec2,
        _ b0: Vec2, _ b1: Vec2, _ db0: Vec2, _ db1: Vec2,
        tolerance: Double
    ) -> Bool {
        let a0End = a0 + da0, a1End = a1 + da1
        let b0End = b0 + db0, b1End = b1 + db1
        let firstMinX = min(min(a0.x, a1.x), min(a0End.x, a1End.x))
        let firstMaxX = max(max(a0.x, a1.x), max(a0End.x, a1End.x))
        let firstMinY = min(min(a0.y, a1.y), min(a0End.y, a1End.y))
        let firstMaxY = max(max(a0.y, a1.y), max(a0End.y, a1End.y))
        let secondMinX = min(min(b0.x, b1.x), min(b0End.x, b1End.x))
        let secondMaxX = max(max(b0.x, b1.x), max(b0End.x, b1End.x))
        let secondMinY = min(min(b0.y, b1.y), min(b0End.y, b1End.y))
        let secondMaxY = max(max(b0.y, b1.y), max(b0End.y, b1End.y))
        return firstMaxX + tolerance >= secondMinX && secondMaxX + tolerance >= firstMinX
            && firstMaxY + tolerance >= secondMinY && secondMaxY + tolerance >= firstMinY
    }

    static func pairLengthScale(
        _ a0: Vec2, _ a1: Vec2, _ da0: Vec2, _ da1: Vec2,
        _ b0: Vec2, _ b1: Vec2, _ db0: Vec2, _ db1: Vec2
    ) -> Double {
        var scale = sqrt(Double.leastNormalMagnitude)
        scale = max(scale, (a1 - a0).length)
        scale = max(scale, ((a1 + da1) - (a0 + da0)).length)
        scale = max(scale, (b1 - b0).length)
        scale = max(scale, ((b1 + db1) - (b0 + db0)).length)
        scale = max(scale, (a0 - b0).length)
        scale = max(scale, ((a0 + da0) - (b0 + db0)).length)
        scale = max(scale, da0.length)
        scale = max(scale, da1.length)
        scale = max(scale, db0.length)
        scale = max(scale, db1.length)
        return scale
    }

    static func scaledCoordinateTolerance(_ lengthScale: Double) -> Double {
        256.0 * Double.ulpOfOne * lengthScale
    }

    private static func scaledOrientationTolerance(_ lengthScale: Double) -> Double {
        512.0 * Double.ulpOfOne * lengthScale * lengthScale
    }
}

public struct PointEdgeDistanceEvaluation: Sendable {
    public var distance: Double
    public var edgeParameter: Double
    public var normal: Vec2
    public var vertexGradient: Vec2
    public var edge0Gradient: Vec2
    public var edge1Gradient: Vec2
}

public struct SelfContactBarrierEvaluation: Sendable {
    public var energy: Double
    public var firstDerivative: Double
    public var secondDerivative: Double
}

public enum SelfContactBarrier {
    public static let activationDistance = 1e-5 // m

    public static func areaWeightedStiffness(shearModulusMu2D: Double, normalAreaShare: Double) -> Double {
        precondition(shearModulusMu2D > 0.0 && shearModulusMu2D.isFinite)
        precondition(normalAreaShare > 0.0 && normalAreaShare.isFinite)
        return shearModulusMu2D * normalAreaShare / (activationDistance * activationDistance)
    }

    /// Internal scalar reference-preserving screen. Active edges still use the original full evaluation.
    static func pointEdgeDistanceScalar(vertex: Vec2, edge0: Vec2, edge1: Vec2) -> (distance: Double, edgeParameter: Double)? {
        let edge = edge1 - edge0
        let lengthSquared = edge.lengthSquared
        guard lengthSquared > 0.0 else { return nil }
        let relative = vertex - edge0
        let unclampedParameter = Vec2.dot(relative, edge) / lengthSquared
        let parameter = min(max(unclampedParameter, 0.0), 1.0)
        let distance: Double
        if unclampedParameter <= 0.0 {
            let delta = vertex - edge0
            distance = delta.length
            guard distance > 0.0 else { return nil }
        } else if unclampedParameter >= 1.0 {
            let delta = vertex - edge1
            distance = delta.length
            guard distance > 0.0 else { return nil }
        } else {
            let length = sqrt(lengthSquared)
            let signedTwiceArea = Vec2.cross(edge, relative)
            distance = abs(signedTwiceArea) / length
            guard distance > 0.0 else { return nil }
        }
        return (distance, parameter)
    }

    public static func pointEdgeDistance(vertex: Vec2, edge0: Vec2, edge1: Vec2) -> PointEdgeDistanceEvaluation? {
        let edge = edge1 - edge0
        let lengthSquared = edge.lengthSquared
        guard lengthSquared > 0.0 else { return nil }
        let relative = vertex - edge0
        let unclampedParameter = Vec2.dot(relative, edge) / lengthSquared
        let parameter = min(max(unclampedParameter, 0.0), 1.0)
        let distance: Double
        let normal: Vec2
        if unclampedParameter <= 0.0 {
            let delta = vertex - edge0
            distance = delta.length
            guard distance > 0.0 else { return nil }
            normal = delta / distance
        } else if unclampedParameter >= 1.0 {
            let delta = vertex - edge1
            distance = delta.length
            guard distance > 0.0 else { return nil }
            normal = delta / distance
        } else {
            let length = sqrt(lengthSquared)
            let signedTwiceArea = Vec2.cross(edge, relative)
            distance = abs(signedTwiceArea) / length
            guard distance > 0.0 else { return nil }
            let orientation = signedTwiceArea > 0.0 ? 1.0 : -1.0
            normal = Vec2(x: -edge.y, y: edge.x) * (orientation / length)
        }
        return PointEdgeDistanceEvaluation(
            distance: distance,
            edgeParameter: parameter,
            normal: normal,
            vertexGradient: normal,
            edge0Gradient: -normal * (1.0 - parameter),
            edge1Gradient: -normal * parameter
        )
    }

    public static func evaluate(distance: Double, stiffnessKappa: Double) -> SelfContactBarrierEvaluation {
        precondition(distance > 0.0 && distance.isFinite)
        precondition(stiffnessKappa > 0.0 && stiffnessKappa.isFinite)
        let dHat = activationDistance
        if distance >= dHat {
            return SelfContactBarrierEvaluation(energy: 0.0, firstDerivative: 0.0, secondDerivative: 0.0)
        }
        let offset = distance - dHat
        let logarithm = log(distance / dHat)
        let b = -(offset * offset) * logarithm
        let first = -2.0 * offset * logarithm - (offset * offset) / distance
        let second = -2.0 * logarithm - 4.0 * offset / distance + (offset * offset) / (distance * distance)
        return SelfContactBarrierEvaluation(
            energy: stiffnessKappa * b,
            firstDerivative: stiffnessKappa * first,
            secondDerivative: stiffnessKappa * second
        )
    }
}

struct ContactGeometricCurvatureRow {
    let secondDerivative: Double
    let jacobian: [Vec2] // vertex, edge0, edge1
}

enum ContactGeometricCurvature {
    static func positiveRow(
        edge0: Vec2,
        edge1: Vec2,
        distance: PointEdgeDistanceEvaluation,
        firstDerivative: Double,
        free: [Bool]
    ) -> ContactGeometricCurvatureRow? {
        guard distance.edgeParameter > 0.0, distance.edgeParameter < 1.0, firstDerivative < 0.0 else { return nil }
        precondition(free.count == 3)
        let edge = edge1 - edge0
        let length = edge.length
        let tangent = edge / length
        let normal = distance.normal
        let parameter = distance.edgeParameter
        let a = [tangent, -tangent * (1.0 - parameter), -tangent * parameter]
        let b = [Vec2.zero, -normal, normal]
        let aNorm = sqrt(zip(a, free).reduce(0.0) { $0 + ($1.1 ? $1.0.lengthSquared : 0.0) })
        let bNorm = sqrt(zip(b, free).reduce(0.0) { $0 + ($1.1 ? $1.0.lengthSquared : 0.0) })
        guard aNorm > 0.0, bNorm > 0.0 else { return nil }
        let u = (-firstDerivative / length) * aNorm * bNorm
        let v = (-firstDerivative * distance.distance / (length * length)) * bNorm * bNorm
        let lambdaPlus = 0.5 * (v + hypot(v, 2.0 * u))
        let eigenvectorNorm = hypot(u, lambdaPlus)
        let aWeight = u / eigenvectorNorm
        let bWeight = lambdaPlus / eigenvectorNorm
        let jacobian = a.indices.map { index in
            free[index] ? a[index] * (aWeight / aNorm) + b[index] * (bWeight / bNorm) : .zero
        }
        return ContactGeometricCurvatureRow(secondDerivative: lambdaPlus, jacobian: jacobian)
    }
}

enum FeasibleAreaStep {
    static let safetyFraction = 0.9

    static func scale(
        positions: [Vec2],
        displacements: [Vec2],
        orientationSign: Double,
        minimumOrientedArea: Double
    ) -> Double {
        precondition(positions.count == 3 && displacements.count == 3)
        return scale(p0: positions[0], p1: positions[1], p2: positions[2],
                     d0: displacements[0], d1: displacements[1], d2: displacements[2],
                     orientationSign: orientationSign, minimumOrientedArea: minimumOrientedArea)
    }

    /// The same ordered area polynomial without allocating three-point arrays.
    static func scale(p0: Vec2, p1: Vec2, p2: Vec2, d0: Vec2, d1: Vec2, d2: Vec2,
                      orientationSign: Double, minimumOrientedArea: Double) -> Double {
        let edge1 = p1 - p0
        let edge2 = p2 - p0
        let deltaEdge1 = d1 - d0
        let deltaEdge2 = d2 - d0
        let a = orientationSign * 0.5 * Vec2.cross(edge1, edge2) - minimumOrientedArea
        let b = orientationSign * 0.5 * (Vec2.cross(deltaEdge1, edge2) + Vec2.cross(edge1, deltaEdge2))
        let c = orientationSign * 0.5 * Vec2.cross(deltaEdge1, deltaEdge2)
        if a <= 0.0 { return 0.0 }
        guard let first = firstPositiveRoot(a: a, b: b, c: c), first <= 1.0 else { return 1.0 }
        return max(0.0, min(1.0, safetyFraction * first))
    }

    private static func firstPositiveRoot(a: Double, b: Double, c: Double) -> Double? {
        let coefficientScale = max(abs(a), abs(b), abs(c), Double.leastNormalMagnitude)
        if abs(c) <= 32.0 * Double.ulpOfOne * coefficientScale {
            if b >= 0.0 { return nil }
            let root = -a / b
            return root > 0.0 ? root : nil
        }
        var discriminant = b * b - 4.0 * c * a
        let discriminantScale = max(abs(b * b), abs(4.0 * c * a), Double.leastNormalMagnitude)
        if discriminant < 0.0 && discriminant >= -64.0 * Double.ulpOfOne * discriminantScale {
            discriminant = 0.0
        }
        if discriminant < 0.0 { return nil }
        let squareRoot = sqrt(discriminant)
        let q = -0.5 * (b + (b >= 0.0 ? squareRoot : -squareRoot))
        if q != 0.0 {
            let first = q / c
            let second = a / q
            if first > 0.0 {
                return second > 0.0 && second < first ? second : first
            }
            return second > 0.0 ? second : nil
        }
        let root = -b / (2.0 * c)
        return root > 0.0 ? root : nil
    }
}

struct MaterialTriangle: Sendable {
    let indices: [Int]
    let orientationSign: Double
    var minimumOrientedArea: Double
}

private struct MaterialTriangleKey: Hashable {
    let a: Int
    let b: Int
    let c: Int

    init(_ values: [Int]) {
        let sorted = values.sorted()
        a = sorted[0]
        b = sorted[1]
        c = sorted[2]
    }
}

private struct SelfContactEdgeKey: Hashable {
    let first: Int
    let second: Int

    init(_ a: Int, _ b: Int) {
        first = min(a, b)
        second = max(a, b)
    }
}

private struct SelfContactPair: Sendable {
    let vertex: Int
    let edge0: Int
    let edge1: Int
}

struct GlobalEnergyJacobianEntry {
    let dof: Int
    let value: Double
}

struct GlobalEnergyRow {
    let patternIndex: Int
    let residual: Double
    let inverseCompliance: Double
    let jacobian: [GlobalEnergyJacobianEntry]
}

struct GlobalLowRankRow {
    let firstDerivative: Double
    let secondDerivative: Double
    let jacobian: [GlobalEnergyJacobianEntry]
    /// A linear equality Jx=d enters the KKT Schur block with zero inverse stiffness and RHS Jx-d.
    /// It has no stored potential or Hessian row; the same K0 factorization serves both ordinary and equality rows.
    let equalityResidual: Double?

    init(firstDerivative: Double, secondDerivative: Double, jacobian: [GlobalEnergyJacobianEntry],
         equalityResidual: Double? = nil) {
        self.firstDerivative = firstDerivative
        self.secondDerivative = secondDerivative
        self.jacobian = jacobian
        self.equalityResidual = equalityResidual
    }
}

struct GlobalEnergySystem {
    var energy: Double
    /// Full force gradient and Newton right-hand side. Direction-only prediction models must update it too.
    var gradient: [Double]
    /// Force decomposition used during assembly; not the Newton right-hand side.
    var baseGradient: [Double]
    var rows: [GlobalEnergyRow]
    var baseDiagonal: [Double]
    var dragOffDiagonal: [Double]
    var lowRankRows: [GlobalLowRankRow]
    /// Low-rank rows of `lowRankRows` that the rigid-rotation drag D_w actually appended (0 or 1 per body; diagnostic
    /// row counts only, review M3).
    var rigidRotationRows: Int = 0
}

struct BoundaryIntegratedSpectralRow {
    let secondDerivative: Double
    let firstDerivative: Double
    let dofs: [Int]
    let values: [Double]
}

struct BoundaryIntegratedContribution {
    var energy: Double
    var gradient: [Double]
    var baseGradient: [Double]
    var rows: [BoundaryIntegratedSpectralRow]
}

enum BoundaryIntegratedContact {
    struct Edge: Sendable {
        let a: Int
        let b: Int
    }

    private struct Differential {
        let particles: [Int]
        let distance: Double
        let gradient: [Double]
        let hessian: [[Double]]
    }

    private struct ActiveEdge {
        let differential: Differential
    }

    private struct Correction {
        let vertex: Int
        let first: Int
        let second: Int
        let differential: Differential
    }

    static func referenceWeights(restPositions: [Vec2], rings: [Ring], particleCount: Int) -> [Double] {
        var weights = Array(repeating: 0.0, count: particleCount)
        for ring in rings {
            for local in ring.indices.indices {
                let vertex = ring.indices[local]
                let previous = ring.indices[(local + ring.indices.count - 1) % ring.indices.count]
                let next = ring.indices[(local + 1) % ring.indices.count]
                weights[vertex] = 0.5 * ((restPositions[vertex] - restPositions[previous]).length + (restPositions[next] - restPositions[vertex]).length)
            }
        }
        return weights
    }

    private static func pointPoint(_ q: Int, _ v: Int, positions: [Vec2], energyOnly: Bool = false) -> Differential? {
        let delta = positions[q] - positions[v]
        let d = delta.length
        guard d > 0.0 else { return nil }
        if energyOnly { return Differential(particles: [q, v], distance: d, gradient: [], hessian: []) }
        let normal = delta / d
        let j = [normal.x, normal.y, -normal.x, -normal.y]
        var h = Array(repeating: Array(repeating: 0.0, count: 4), count: 4)
        let nx = [normal.x, normal.y]
        for i in 0..<4 {
            for k in 0..<4 {
                let sign = (i < 2 ? 1.0 : -1.0) * (k < 2 ? 1.0 : -1.0)
                h[i][k] = sign * ((i % 2 == k % 2 ? 1.0 : 0.0) - nx[i % 2] * nx[k % 2]) / d
            }
        }
        return Differential(particles: [q, v], distance: d, gradient: j, hessian: h)
    }

    private static func pointEdge(_ q: Int, _ edge: Edge, value: PointEdgeDistanceEvaluation, positions: [Vec2], energyOnly: Bool = false) -> Differential? {
        if value.edgeParameter == 0.0 { return pointPoint(q, edge.a, positions: positions, energyOnly: energyOnly) }
        if value.edgeParameter == 1.0 { return pointPoint(q, edge.b, positions: positions, energyOnly: energyOnly) }
        if energyOnly { return Differential(particles: [q, edge.a, edge.b], distance: value.distance, gradient: [], hessian: []) }
        let delta = positions[edge.b] - positions[edge.a]
        let length = delta.length
        let tangent = delta / length
        let normal = value.normal
        let t = value.edgeParameter
        let j = [value.vertexGradient.x, value.vertexGradient.y, value.edge0Gradient.x, value.edge0Gradient.y, value.edge1Gradient.x, value.edge1Gradient.y]
        let a = [tangent, -tangent * (1.0 - t), -tangent * t]
        let b = [Vec2.zero, -normal, normal]
        let av = a.flatMap { [$0.x, $0.y] }
        let bv = b.flatMap { [$0.x, $0.y] }
        var h = Array(repeating: Array(repeating: 0.0, count: 6), count: 6)
        for i in 0..<6 {
            for k in 0..<6 {
                h[i][k] = -(av[i] * bv[k] + bv[i] * av[k]) / length - value.distance * bv[i] * bv[k] / (length * length)
            }
        }
        return Differential(particles: [q, edge.a, edge.b], distance: value.distance, gradient: j, hessian: h)
    }

    private static func eigenpairs(_ source: [[Double]]) -> (values: [Double], vectors: [[Double]]) {
        let n = source.count
        var a = source
        var vectors = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        for i in 0..<n { vectors[i][i] = 1.0 }
        let scale = source.flatMap { $0 }.reduce(0.0) { max($0, abs($1)) }
        let tolerance = 32.0 * Double.ulpOfOne * Double(n) * scale
        for _ in 0..<(50 * n * n) {
            var p = 0
            var q = 0
            var largest = 0.0
            for i in 0..<n {
                for k in (i + 1)..<n where abs(a[i][k]) > largest {
                    largest = abs(a[i][k])
                    p = i
                    q = k
                }
            }
            if largest <= tolerance { break }
            let tau = (a[q][q] - a[p][p]) / (2.0 * a[p][q])
            let t = (tau >= 0.0 ? 1.0 : -1.0) / (abs(tau) + sqrt(1.0 + tau * tau))
            let c = 1.0 / sqrt(1.0 + t * t)
            let s = t * c
            let apq = a[p][q]
            a[p][p] -= t * apq
            a[q][q] += t * apq
            a[p][q] = 0.0
            a[q][p] = 0.0
            for k in 0..<n where k != p && k != q {
                let kp = a[k][p]
                let kq = a[k][q]
                a[k][p] = c * kp - s * kq
                a[p][k] = a[k][p]
                a[k][q] = s * kp + c * kq
                a[q][k] = a[k][q]
            }
            for k in 0..<n {
                let vp = vectors[k][p]
                let vq = vectors[k][q]
                vectors[k][p] = c * vp - s * vq
                vectors[k][q] = s * vp + c * vq
            }
        }
        return ((0..<n).map { a[$0][$0] }, vectors)
    }

    /// Directed ring edges of one target boundary graph in a shared particle index space, with the incoming and
    /// outgoing target edge of every target vertex. Shared-vertex PP corrections are formed only from this pair,
    /// so the graphs of different bodies or external geometry never pair with each other.
    struct TargetGraph: Sendable {
        let edges: [Edge]
        let incoming: [Int]
        let outgoing: [Int]
        let vertices: [Int]

        init(rings: [Ring], particleCount: Int) {
            var edges: [Edge] = []
            var incoming = Array(repeating: -1, count: particleCount)
            var outgoing = Array(repeating: -1, count: particleCount)
            var vertices: [Int] = []
            for ring in rings {
                for local in ring.indices.indices {
                    let a = ring.indices[local]
                    let b = ring.indices[(local + 1) % ring.indices.count]
                    let edgeID = edges.count
                    edges.append(Edge(a: a, b: b))
                    outgoing[a] = edgeID
                    incoming[b] = edgeID
                    vertices.append(a)
                }
            }
            self.edges = edges
            self.incoming = incoming
            self.outgoing = outgoing
            self.vertices = vertices
        }
    }

    /// Single-body boundary-integrated self contact (decision 266): sources are the body's own boundary vertices
    /// with kappa_q = mu*w_q/(2h) against the body's own target graph, excluding edges incident to the source.
    static func evaluate(
        positions: [Vec2], restPositions: [Vec2], rings: [Ring],
        shearModulusMu2D: Double, dofByParticle: [Int], dofCount: Int,
        sourceVertices: [Int]? = nil, energyOnly: Bool = false, distanceScreening: Bool = false
    ) -> BoundaryIntegratedContribution {
        let weights = referenceWeights(restPositions: restPositions, rings: rings, particleCount: positions.count)
        let target = TargetGraph(rings: rings, particleCount: positions.count)
        let h = SelfContactBarrier.activationDistance
        let sources = sourceVertices ?? target.vertices
        let kappas = sources.map { q in shearModulusMu2D * weights[q] / (2.0 * h) }
        return evaluate(
            positions: positions, sources: sources, kappas: kappas, target: target,
            dofByParticle: dofByParticle, dofCount: dofCount, energyOnly: energyOnly, distanceScreening: distanceScreening
        )
    }

    /// Sum over sources q of kappa_q*Psi_target(x_q): the PE sum over target edges not incident to q minus the PP
    /// correction at target vertices whose incoming and outgoing target edges are both active. Each connected local
    /// group has its exact Hessian eigendecomposed; positive modes become low-rank rows and the gradient component in
    /// the remaining modes goes to baseGradient. Groups are visited in ascending root order so sums are deterministic.
    static func evaluate(
        positions: [Vec2], sources: [Int], kappas: [Double], target: TargetGraph,
        dofByParticle: [Int], dofCount: Int, energyOnly: Bool = false, distanceScreening: Bool = false
    ) -> BoundaryIntegratedContribution {
        precondition(sources.count == kappas.count)
        var result = BoundaryIntegratedContribution(
            energy: 0.0, gradient: Array(repeating: 0.0, count: energyOnly ? 0 : dofCount),
            baseGradient: Array(repeating: 0.0, count: energyOnly ? 0 : dofCount), rows: []
        )
        let h = SelfContactBarrier.activationDistance
        for (sourceIndex, q) in sources.enumerated() {
            let kappa = kappas[sourceIndex]
            var active: [ActiveEdge] = []
            var activeByEdge: [Int: Int] = [:]
            for edgeID in target.edges.indices {
                let edge = target.edges[edgeID]
                if edge.a == q || edge.b == q { continue }
                if distanceScreening {
                    guard let scalar = SelfContactBarrier.pointEdgeDistanceScalar(vertex: positions[q], edge0: positions[edge.a], edge1: positions[edge.b]) else {
                        result.energy = .infinity
                        return result
                    }
                    if scalar.distance >= h { continue }
                }
                guard let distance = SelfContactBarrier.pointEdgeDistance(vertex: positions[q], edge0: positions[edge.a], edge1: positions[edge.b]) else {
                    result.energy = .infinity
                    return result
                }
                if distance.distance >= h { continue }
                guard let differential = pointEdge(q, edge, value: distance, positions: positions, energyOnly: energyOnly) else {
                    result.energy = .infinity
                    return result
                }
                activeByEdge[edgeID] = active.count
                active.append(ActiveEdge(differential: differential))
            }
            if active.isEmpty { continue }
            var parent = Array(active.indices)
            func root(_ index: Int) -> Int {
                var current = index
                while parent[current] != current { current = parent[current] }
                return current
            }
            var corrections: [Correction] = []
            for v in target.vertices {
                guard let first = activeByEdge[target.incoming[v]], let second = activeByEdge[target.outgoing[v]] else { continue }
                let distance = (positions[q] - positions[v]).length
                guard distance > 0.0 else {
                    result.energy = .infinity
                    return result
                }
                if distance >= h { continue }
                guard let differential = pointPoint(q, v, positions: positions, energyOnly: energyOnly) else {
                    result.energy = .infinity
                    return result
                }
                corrections.append(Correction(vertex: v, first: first, second: second, differential: differential))
                parent[root(second)] = root(first)
            }
            var groups: [Int: [Int]] = [:]
            for index in active.indices { groups[root(index), default: []].append(index) }
            for key in groups.keys.sorted() {
                let group = groups[key]!
                let groupSet = Set(group)
                let groupCorrections = corrections.filter { groupSet.contains($0.first) }
                var cancelledEdges: Set<Int> = []
                var remainingCorrections: [Correction] = []
                for correction in groupCorrections {
                    let endpoint = [correction.first, correction.second].first { index in
                        !cancelledEdges.contains(index)
                            && active[index].differential.particles.count == 2
                            && active[index].differential.particles[1] == correction.vertex
                    }
                    if let endpoint { cancelledEdges.insert(endpoint) }
                    else { remainingCorrections.append(correction) }
                }
                let positive = group.filter { !cancelledEdges.contains($0) }.map { active[$0].differential }
                let signed = positive.map { ($0, 1.0) } + remainingCorrections.map { ($0.differential, -1.0) }
                let freeDofs = energyOnly ? [] : Array(Set(signed.flatMap { differential, _ in
                    differential.particles.flatMap { particle -> [Int] in
                        let base = dofByParticle[particle]
                        return base >= 0 ? [base, base + 1] : []
                    }
                })).sorted()
                let localByGlobal = Dictionary(uniqueKeysWithValues: freeDofs.enumerated().map { ($0.element, $0.offset) })
                var g = Array(repeating: 0.0, count: freeDofs.count)
                var matrix = Array(repeating: Array(repeating: 0.0, count: freeDofs.count), count: freeDofs.count)
                for (differential, sign) in signed {
                    let barrier = SelfContactBarrier.evaluate(distance: differential.distance, stiffnessKappa: kappa)
                    result.energy += sign * barrier.energy
                    if energyOnly { continue }
                    let localDofs = differential.particles.flatMap { particle -> [Int] in
                        let base = dofByParticle[particle]
                        return base >= 0 ? [base, base + 1] : [-1, -1]
                    }
                    for i in localDofs.indices {
                        guard let localI = localByGlobal[localDofs[i]] else { continue }
                        g[localI] += sign * barrier.firstDerivative * differential.gradient[i]
                        for j in localDofs.indices {
                            guard let localJ = localByGlobal[localDofs[j]] else { continue }
                            matrix[localI][localJ] += sign * (
                                barrier.secondDerivative * differential.gradient[i] * differential.gradient[j]
                                    + barrier.firstDerivative * differential.hessian[i][j]
                            )
                        }
                    }
                }
                for (local, dof) in freeDofs.enumerated() { result.gradient[dof] += g[local] }
                if freeDofs.isEmpty { continue }
                let spectrum = eigenpairs(matrix)
                let magnitude = spectrum.values.reduce(0.0) { max($0, abs($1)) }
                let eigenTolerance = 32.0 * Double.ulpOfOne * Double(freeDofs.count) * magnitude
                for column in spectrum.values.indices {
                    let vector = spectrum.vectors.map { $0[column] }
                    let coefficient = zip(vector, g).reduce(0.0) { $0 + $1.0 * $1.1 }
                    if spectrum.values[column] > eigenTolerance {
                        result.rows.append(BoundaryIntegratedSpectralRow(
                            secondDerivative: spectrum.values[column], firstDerivative: coefficient,
                            dofs: freeDofs, values: vector
                        ))
                    } else {
                        for (local, dof) in freeDofs.enumerated() {
                            result.baseGradient[dof] += coefficient * vector[local]
                        }
                    }
                }
            }
        }
        return result
    }
}

struct SparseSymmetricKey: Hashable {
    let column: Int
    let row: Int

    init(_ first: Int, _ second: Int) {
        column = min(first, second)
        row = max(first, second)
    }
}

struct SparseSolveResult {
    var solution: [Double]
    var residualNorm: Double
    var relativeResidual: Double
}

/// Sparse Cholesky backend of the global solve, chosen by BALLOON_SPARSE_BACKEND=accelerate|portable (default accelerate)
/// for the decision 273 A/B; `portable` is `PortableSparseCholesky`.
enum SparseBackend: String, Sendable {
    case accelerate
    case portable

    static let selected: SparseBackend = {
        guard let value = ProcessInfo.processInfo.environment["BALLOON_SPARSE_BACKEND"] else { return .accelerate }
        guard let backend = SparseBackend(rawValue: value) else {
            fatalError("BALLOON_SPARSE_BACKEND must be accelerate or portable, got \(value)")
        }
        return backend
    }()
}

/// The actual input passed to symbolic SparseFactor, kept separately from returned opaque metadata.
/// Compare semantic fields instead of bitfield storage/padding bytes.
struct SparseMatrixInputSignature: Equatable {
    var rowCount: Int32
    var columnCount: Int32
    var blockSize: UInt8
    var transpose: Bool
    var kind: SparseKind_t
    var triangle: SparseTriangle_t
    var reserved: UInt32
    var allocatedBySparse: Bool
    var factorizationType: SparseFactorization_t

    init(structure: SparseMatrixStructure, factorizationType: SparseFactorization_t) {
        rowCount = structure.rowCount
        columnCount = structure.columnCount
        blockSize = structure.blockSize
        transpose = structure.attributes.transpose
        kind = structure.attributes.kind
        triangle = structure.attributes.triangle
        reserved = UInt32(structure.attributes._reserved)
        allocatedBySparse = structure.attributes._allocatedBySparse
        self.factorizationType = factorizationType
    }

    func isExpectedLowerSymmetric(dimension: Int32) -> Bool {
        rowCount == dimension && columnCount == dimension && blockSize == 1 && !transpose
            && kind == SparseSymmetric && triangle == SparseLowerTriangle && reserved == 0
            && !allocatedBySparse && factorizationType == SparseFactorizationCholesky
    }

    func matches(dimension: Int, attributes: SparseAttributes_t, blockSize: UInt8) -> Bool {
        Int(rowCount) == dimension && Int(columnCount) == dimension && self.blockSize == blockSize
            && transpose == attributes.transpose && kind == attributes.kind && triangle == attributes.triangle
            && reserved == UInt32(attributes._reserved) && allocatedBySparse == attributes._allocatedBySparse
    }
}

struct GlobalSparsePattern {
    var columnStarts: [Int]
    var rowIndices: [Int32]
    let diagonalSlots: [Int]
    let dragCouplingSlots: [Int]
    let rowPairSlots: [[Int]]
    let symbolicFactorization: SparseOpaqueSymbolicFactorization?
    var portableFactorization: PortableSparseCholesky?
    var sparseInputSignature: SparseMatrixInputSignature? = nil
}

enum SparseNumericSolveSource: String, Sendable { case direct, worldMain, worldFriction }

struct SparseNumericSessionEvent: Sendable {
    enum Operation: String, Sendable { case coldFactor, portableFactor, factor, refactor, structureMismatch, close }
    var backend: SparseBackend = .accelerate
    let source: SparseNumericSolveSource
    let operation: Operation
    let reuseEnabled: Bool
    let retry: Bool
    let status: Int
    let numericInitialized: Bool
    let dimension: Int
    let columnCount: Int
}

/// One island owns this session. Inputs and one explicit symbolic reference outlive every numeric factor.
/// No numeric retain, transpose, subfactor, persistent World cache or blocking session lock is permitted.
final class SparseNumericFactorSession {
    private let dimension: Int
    private let inputSignature: SparseMatrixInputSignature
    private let startsSignature: [Int]
    private let rowsSignature: [Int32]
    private let columnStarts: UnsafeMutablePointer<Int>
    private let rowIndices: UnsafeMutablePointer<Int32>
    private let valuesStorage: UnsafeMutablePointer<Double>
    private let symbolic: SparseOpaqueSymbolicFactorization
    private let exclusive = NSLock()
    private let reuseNumeric: Bool
    private var factor = SparseOpaqueFactorization_Double()
    private var ownsFactor = false
    private(set) var isClosed = false
    private(set) var factorCalls = 0
    private(set) var refactorCalls = 0
    private(set) var numericCleanups = 0

    init?(pattern: GlobalSparsePattern, dimension: Int, reuseNumeric: Bool = true) {
        guard dimension > 0, let dimension32 = Int32(exactly: dimension), pattern.columnStarts.count == dimension + 1,
              pattern.columnStarts.first == 0, pattern.columnStarts.last == pattern.rowIndices.count,
              !pattern.rowIndices.isEmpty, let inputSignature = pattern.sparseInputSignature,
              inputSignature.isExpectedLowerSymmetric(dimension: dimension32),
              let symbolic = pattern.symbolicFactorization,
              symbolic.status == SparseStatusOK, symbolic.factorization != nil,
              symbolic.rowCount == dimension32, symbolic.columnCount == dimension32, symbolic.type == SparseFactorizationCholesky,
              symbolic.blockSize == inputSignature.blockSize,
              symbolic.attributes.transpose == inputSignature.transpose else { return nil }
        for column in 0..<dimension {
            guard pattern.columnStarts[column] >= 0,
                  pattern.columnStarts[column] <= pattern.columnStarts[column + 1],
                  pattern.columnStarts[column + 1] <= pattern.rowIndices.count else { return nil }
            var previous: Int32 = -1
            for index in pattern.columnStarts[column]..<pattern.columnStarts[column + 1] {
                let row = pattern.rowIndices[index]
                guard row >= Int32(column), row < Int32(dimension), row > previous else { return nil }
                previous = row
            }
        }
        self.dimension = dimension
        self.inputSignature = inputSignature
        self.startsSignature = pattern.columnStarts
        self.rowsSignature = pattern.rowIndices
        self.reuseNumeric = reuseNumeric
        let ownedColumns = UnsafeMutablePointer<Int>.allocate(capacity: pattern.columnStarts.count)
        let ownedRows = UnsafeMutablePointer<Int32>.allocate(capacity: pattern.rowIndices.count)
        let ownedValues = UnsafeMutablePointer<Double>.allocate(capacity: pattern.rowIndices.count)
        self.columnStarts = ownedColumns
        self.rowIndices = ownedRows
        self.valuesStorage = ownedValues
        pattern.columnStarts.withUnsafeBufferPointer { ownedColumns.initialize(from: $0.baseAddress!, count: $0.count) }
        pattern.rowIndices.withUnsafeBufferPointer { ownedRows.initialize(from: $0.baseAddress!, count: $0.count) }
        ownedValues.initialize(repeating: 0, count: pattern.rowIndices.count)
        self.symbolic = SparseRetain(symbolic)
    }

    func solve(pattern: GlobalSparsePattern, dimension: Int, attributes: SparseAttributes_t, blockSize: UInt8,
               values: [Double], rightHandSides: inout [Double], solvedValues: inout [Double], columnCount: Int,
               source: SparseNumericSolveSource, retry: Bool,
               observer: ((SparseNumericSessionEvent) -> Void)? = nil) -> Bool {
        precondition(exclusive.try(), "numeric session must not be used concurrently or reentrantly")
        precondition(!isClosed, "numeric session is closed")
        var event: SparseNumericSessionEvent?
        defer { exclusive.unlock(); if let event { observer?(event) } }
        let product = dimension.multipliedReportingOverflow(by: columnCount)
        guard dimension == self.dimension, pattern.sparseInputSignature == inputSignature,
              inputSignature.matches(dimension: dimension, attributes: attributes, blockSize: blockSize),
              pattern.columnStarts == startsSignature, pattern.rowIndices == rowsSignature,
              let suppliedSymbolic = pattern.symbolicFactorization,
              suppliedSymbolic.status == SparseStatusOK, suppliedSymbolic.factorization == symbolic.factorization,
              suppliedSymbolic.rowCount == symbolic.rowCount, suppliedSymbolic.columnCount == symbolic.columnCount,
              suppliedSymbolic.blockSize == symbolic.blockSize,
              suppliedSymbolic.attributes.transpose == symbolic.attributes.transpose,
              suppliedSymbolic.attributes.kind == symbolic.attributes.kind,
              suppliedSymbolic.attributes.triangle == symbolic.attributes.triangle, suppliedSymbolic.type == symbolic.type,
              values.count == rowsSignature.count, columnCount > 0, !product.overflow,
              rightHandSides.count == product.partialValue, solvedValues.count == product.partialValue,
              Int32(exactly: columnCount) != nil else {
            event = .init(source: source, operation: .structureMismatch, reuseEnabled: reuseNumeric, retry: retry,
                          status: -1, numericInitialized: false, dimension: dimension, columnCount: columnCount)
            return false
        }
        // Assignment copies Double representations without changing the material/fold arithmetic order.
        for index in values.indices { valuesStorage[index] = values[index] }
        let structure = SparseMatrixStructure(rowCount: Int32(dimension), columnCount: Int32(dimension),
            columnStarts: columnStarts, rowIndices: rowIndices, attributes: attributes, blockSize: blockSize)
        let matrix = SparseMatrix_Double(structure: structure, data: valuesStorage)
        let operation: SparseNumericSessionEvent.Operation
        if reuseNumeric && ownsFactor && factor.numericFactorization != nil
            && factor.symbolicFactorization.status == SparseStatusOK && factor.symbolicFactorization.factorization != nil {
            SparseRefactor(matrix, &factor)
            refactorCalls += 1
            operation = .refactor
        } else {
            cleanupNumeric()
            factor = SparseFactor(symbolic, matrix)
            ownsFactor = true
            factorCalls += 1
            operation = .factor
        }
        let initialized = factor.numericFactorization != nil
        let succeeded = factor.status == SparseStatusOK && initialized
            && factor.symbolicFactorization.status == SparseStatusOK && factor.symbolicFactorization.factorization != nil
        event = .init(source: source, operation: operation, reuseEnabled: reuseNumeric, retry: retry,
                      status: Int(factor.status.rawValue), numericInitialized: initialized,
                      dimension: dimension, columnCount: columnCount)
        if succeeded {
            rightHandSides.withUnsafeMutableBufferPointer { rhsBuffer in
                solvedValues.withUnsafeMutableBufferPointer { solutionBuffer in
                    let denseAttributes = SparseAttributes_t(transpose: false, triangle: SparseLowerTriangle,
                        kind: SparseOrdinary, _reserved: 0, _allocatedBySparse: false)
                    let rhsMatrix = DenseMatrix_Double(rowCount: Int32(dimension), columnCount: Int32(columnCount),
                        columnStride: Int32(dimension), attributes: denseAttributes, data: rhsBuffer.baseAddress!)
                    let solutionMatrix = DenseMatrix_Double(rowCount: Int32(dimension), columnCount: Int32(columnCount),
                        columnStride: Int32(dimension), attributes: denseAttributes, data: solutionBuffer.baseAddress!)
                    SparseSolve(factor, rhsMatrix, solutionMatrix)
                }
            }
        }
        if !reuseNumeric || !initialized || factor.symbolicFactorization.status != SparseStatusOK
            || factor.symbolicFactorization.factorization == nil { cleanupNumeric() }
        return succeeded
    }

    private func cleanupNumeric() {
        guard ownsFactor else { return }
        ownsFactor = false
        SparseCleanup(factor)
        factor = SparseOpaqueFactorization_Double()
        numericCleanups += 1
    }

    func close(observer: ((SparseNumericSessionEvent) -> Void)? = nil) {
        precondition(exclusive.try(), "numeric session close must not race or reenter a solve")
        if isClosed { exclusive.unlock(); return }
        isClosed = true
        cleanupNumeric()
        valuesStorage.deinitialize(count: rowsSignature.count); valuesStorage.deallocate()
        rowIndices.deinitialize(count: rowsSignature.count); rowIndices.deallocate()
        columnStarts.deinitialize(count: startsSignature.count); columnStarts.deallocate()
        SparseCleanup(symbolic)
        exclusive.unlock()
        observer?(.init(source: .direct, operation: .close, reuseEnabled: reuseNumeric, retry: false,
                        status: 0, numericInitialized: false, dimension: dimension, columnCount: 0))
    }

    deinit { close() }
}

/// Pure row topology derived from one Kernel's immutable reference. Value copies may share this cache;
/// the exact dynamic key covers every remaining input to makeGlobalRowDOFs. A lock serializes cache access
/// when different island workers read copies of the same Kernel. It never stores numerical state or factors.
private final class KernelRowDOFCache: @unchecked Sendable {
    struct Key: Equatable {
        let dofByParticle: [Int]
        let areaCoupling: GlobalMaterialAreaCoupling
        let shapeEnergy: GlobalMaterialShapeEnergy
        let materialRelaxationActive: Bool
        let grabVertex: Int?
    }

    private let lock = NSLock()
    private var entries: [(key: Key, rows: [[Int]])] = []

    func rows(for key: Key, build: () -> [[Int]]) -> [[Int]] {
        lock.lock()
        defer { lock.unlock() }
        if let index = entries.firstIndex(where: { $0.key == key }) {
            // No recency mutation on a hit: steady-state reads do not copy the entries array.
            return entries[index].rows
        }
        let rows = build()
        if entries.count == 8 { entries.removeFirst() }
        entries.append((key, rows))
        return rows
    }
}

public struct Kernel: Sendable {
    static let globalMaterialCorrectionTolerance = 1e-7 // m

    public var state: ParticleState
    public let reference: ReferenceShape
    public private(set) var parameters: KernelParameters
    public private(set) var fill: Double = 0.5
    public private(set) var grab: GrabConstraint?
    public private(set) var failure: KernelFailure?

    private let globalRowDOFCache = KernelRowDOFCache()
    /// Strongly retained by layout keys so reference identity cannot be reused after Kernel deallocation.
    var immutableReferenceIdentity: AnyObject { globalRowDOFCache }
    private let ringOrientationSigns: [Double]
    private let normalTriangleAreaSum: Double
    let materialTriangles: [MaterialTriangle]
    private let normalMaterialAreaShares: [Double]
    private(set) var airDragCoefficients: [Double]
    /// Frozen local air displacement over this piece. Nil preserves the still-air path bit for bit.
    var localAirDisplacement: [Vec2]? = nil
    /// BFD (design 2.2): beta = phi_f C / (P_ref (4/(3 pi)) ((1 + lambda)/2 + kappa_t)) with P_ref the reference outer
    /// perimeter (0 without the BFD), the outer ring in vertex order and its orientation sign (+1 counter-clockwise).
    private(set) var formDragBeta: Double = 0.0
    let formDragReferencePerimeter: Double
    let formDragOuterRing: [Int]
    let formDragOuterSign: Double
    /// Internal same-executable differential reference. No public product setting.
    var usePreparedBoundaryReference = true
    private let preparedBoundaryWeights: [Double]
    private let preparedBoundaryTarget: BoundaryIntegratedContact.TargetGraph
    var useScalarTrialMaterial = true
    /// Internal same-executable differential reference; only Kernel self contact enables this screen.
    var useScalarSelfContactScreen = true
    private let selfContactPairs: [SelfContactPair]
    private let incidentMaterialTriangles: [[Int]]
    private let distanceAffectedTriangles: [[Int]]
    private let angleAffectedTriangles: [[Int]]
    private let shapeAffectedTriangles: [[Int]]
    private let areaAffectedTriangles: [[Int]]
    private var activeShapeMetrics: [TriangleShapeMetric]
    private var activeAreaGoals: [Double]
    /// P3-D2b opt-in material input for a single body's local fill. The World will supply a compatible, area-matched
    /// raw reference at a piece boundary. Nil retains the existing scalar-fill path bitwise.
    private var localInflationReferencePositions: [Vec2]?
    #if BALLOON_PRODUCT_LOCAL_FILL
    /// Per-element rest metrics allow regional growth without an impossible globally embedded intermediate reference.
    private var localInflationTriangleMetrics: [TriangleShapeMetric]?
    private var localInflationTriangleAreas: [Double]?
    /// Q82 comparison only. Ordinary and default local-fill paths keep the established frozen strain-rate rows.
    var objectiveLocalMaterialDamping = false
    #endif
    /// P3-F input at the piece end. Defaults preserve the s=50 assembly bitwise.
    private var softnessMaterialScale = 1.0
    private var softnessAreaComplianceScale = 1.0
    private var softnessFrozenMix = 0.0
    private var softnessSnapshot: [Vec2]?
    private var softnessGasAreaGoal: Double?
    private var lastAreaLambdas: [Double] = []
    private var lastDistanceLambdas: [Double] = []
    private var lastTriangleLambdas: [Vec2] = []
    private var lastSubstepDuration: Double = PrototypeDefaults.timeStep / Double(PrototypeDefaults.substeps)
    private var completedSubsteps: Int = 0
    private var lastIterations: Int = 0
    private var feasibilityLimitedUpdateCount: Int = 0
    private var minimumFeasibilityStepScale: Double = 1.0

    /// Elastic material energy per active reference area for F4's deterministic rebuild tie-breaker. The distance
    /// springs and triangle shape terms use the same active reference metrics and softness multiplier as assembly;
    /// pressure, contact, drag and grab terms are not material strain.
    func materialStrainEnergyDensity(shapeEnergy: GlobalMaterialShapeEnergy) -> Double {
        let positions = state.positions
        var energy = 0.0
        for constraint in reference.distanceConstraints {
            let delta = positions[constraint.i] - positions[constraint.j]
            let residual = delta.length - constraint.restLength
            if constraint.region == .knot || residual > 0.0 {
                energy += 0.5 * softnessMaterialScale / constraint.compliance * residual * residual
            }
        }
        var area = 0.0
        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let metric = activeShapeMetrics[index]
            area += metric.referenceArea
            switch shapeEnergy {
            case .scaleInvariantShear:
                let evaluation = constraint.evaluate(positions: positions, metric: metric)
                energy += 0.5 * constraint.shearModulusMu2D * softnessMaterialScale * metric.referenceArea
                    * (evaluation.c1 * evaluation.c1 + evaluation.c2 * evaluation.c2)
            case .compressionResistant:
                guard let evaluation = constraint.compressionResistantEvaluation(positions: positions, metric: metric) else {
                    return .infinity
                }
                energy += softnessMaterialScale * evaluation.energy
            }
        }
        if area <= 0.0 { area = abs(Geometry.netArea(positions: reference.restPositions, rings: reference.rings)) }
        return area > 0.0 && energy.isFinite ? energy / area : .infinity
    }

    /// The conservative terms whose reference changes with per-triangle local fill. Fixed-pose differences of this
    /// value equal those of the full energy under shared-cavity coupling; the cavity goal and distance springs are
    /// unchanged by a regional redistribution with fixed total area and moles.
    func localFillReferenceDependentEnergy(positions: [Vec2],
                                           areaCoupling: GlobalMaterialAreaCoupling,
                                           shapeEnergy: GlobalMaterialShapeEnergy) -> Double {
        var energy = 0.0
        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let metric = activeShapeMetrics[index]
            switch shapeEnergy {
            case .scaleInvariantShear:
                let evaluation = constraint.evaluate(positions: positions, metric: metric)
                energy += 0.5 * constraint.shearModulusMu2D * softnessMaterialScale * metric.referenceArea
                    * (evaluation.c1 * evaluation.c1 + evaluation.c2 * evaluation.c2)
            case .compressionResistant:
                guard let evaluation = constraint.compressionResistantEvaluation(positions: positions, metric: metric) else {
                    return .infinity
                }
                energy += softnessMaterialScale * evaluation.energy
            }
        }
        if areaCoupling == .localCells && normalTriangleAreaSum > 0 {
            for index in reference.triangleAreaConstraints.indices {
                let constraint = reference.triangleAreaConstraints[index]
                let actual = constraint.evaluate(positions: positions).signedArea
                let weight = constraint.normalArea / normalTriangleAreaSum
                let compliance = parameters.areaCompliance * softnessAreaComplianceScale * weight
                let residual = actual - activeAreaGoals[index]
                energy += 0.5 * residual * residual / compliance
            }
        }
        return energy
    }

    public init(state: ParticleState, reference: ReferenceShape, parameters: KernelParameters = KernelParameters()) throws {
        try Self.validateInput(state: state, reference: reference, parameters: parameters)
        self.state = state
        self.reference = reference
        self.parameters = parameters
        self.ringOrientationSigns = reference.rings.map { ring in
            Geometry.signedArea(positions: reference.restPositions, indices: ring.indices) >= 0.0 ? 1.0 : -1.0
        }
        self.normalTriangleAreaSum = reference.triangleAreaConstraints.reduce(0.0) { $0 + $1.normalArea }
        self.preparedBoundaryWeights = BoundaryIntegratedContact.referenceWeights(restPositions: reference.restPositions, rings: reference.rings, particleCount: state.positions.count)
        self.preparedBoundaryTarget = BoundaryIntegratedContact.TargetGraph(rings: reference.rings, particleCount: state.positions.count)
        self.selfContactPairs = Self.makeSelfContactPairs(rings: reference.rings)
        let materialTopology = Self.makeMaterialTopology(reference: reference, particleCount: state.positions.count)
        self.materialTriangles = materialTopology.triangles
        var normalMaterialAreaShares = Array(repeating: 0.0, count: state.positions.count)
        for triangle in materialTopology.triangles {
            let areaShare = abs(Geometry.signedArea(positions: reference.restPositions, indices: triangle.indices)) / 3.0
            for vertex in triangle.indices { normalMaterialAreaShares[vertex] += areaShare }
        }
        self.normalMaterialAreaShares = normalMaterialAreaShares
        if let outerRing = reference.rings.first(where: { $0.role == .outer }) {
            let indices = outerRing.indices
            var perimeter = 0.0
            for k in indices.indices { perimeter += (reference.restPositions[indices[(k + 1) % indices.count]] - reference.restPositions[indices[k]]).length }
            self.formDragOuterRing = indices
            self.formDragOuterSign = Geometry.signedArea(positions: reference.restPositions, indices: indices) >= 0.0 ? 1.0 : -1.0
            self.formDragReferencePerimeter = perimeter
        } else {
            self.formDragOuterRing = []
            self.formDragOuterSign = 1.0
            self.formDragReferencePerimeter = 0.0
        }
        let drag = Self.dragCoefficients(parameters: parameters, areaShares: normalMaterialAreaShares, referencePerimeter: formDragReferencePerimeter)
        self.airDragCoefficients = drag.perParticle
        self.formDragBeta = drag.beta
        self.incidentMaterialTriangles = materialTopology.incident
        self.distanceAffectedTriangles = reference.distanceConstraints.map { Self.unionIncident([$0.i, $0.j], incident: materialTopology.incident) }
        self.angleAffectedTriangles = reference.angleConstraints.map { Self.unionIncident([$0.previous, $0.center, $0.next], incident: materialTopology.incident) }
        self.shapeAffectedTriangles = reference.triangleConstraints.map { Self.unionIncident([$0.i0, $0.i1, $0.i2], incident: materialTopology.incident) }
        self.areaAffectedTriangles = reference.triangleAreaConstraints.map { Self.unionIncident([$0.i0, $0.i1, $0.i2], incident: materialTopology.incident) }
        let initialInflationPositions = reference.inflationReferenceGeometry?.positions(at: 0.5)
        self.activeShapeMetrics = reference.triangleConstraints.map { constraint in
            initialInflationPositions.map { constraint.metric(referencePositions: $0) }
                ?? TriangleShapeMetric(inv00: constraint.inv00, inv01: constraint.inv01, inv10: constraint.inv10, inv11: constraint.inv11, referenceArea: constraint.referenceArea)
        }
        self.activeAreaGoals = reference.triangleAreaConstraints.map { constraint in
            initialInflationPositions.map { constraint.evaluate(positions: $0).signedArea }
                ?? constraint.normalArea
        }
        if !topologyIsValid(positions: state.positions, checkOrientation: true) {
            throw KernelInputError.invalidRing
        }
    }

    /// Decision 270 per-particle coefficients phi_iso C a_i / A_normal (phi_iso = 1 - phi_f; the product with 1 is exact, so
    /// phi_f = 0 is bitwise the decision 270 value) and the BFD beta (design 2.2). `airDragCoefficient` stays the whole-body
    /// C; the decision 270 part is never switched off through it (design 2.5, BR9). A body without an outer ring (reference
    /// perimeter 0, allowed by the Kernel input validation) has no BFD: its effective share is 0, so the whole C stays in
    /// the decision 270 coefficients and the design 2.2 total C |V|^2 is kept (review M1) instead of silently vanishing.
    private static func dragCoefficients(parameters: KernelParameters, areaShares: [Double], referencePerimeter: Double) -> (perParticle: [Double], beta: Double) {
        let totalMaterialArea = areaShares.reduce(0.0, +)
        let share = referencePerimeter > 0.0 ? parameters.formDragShare : 0.0
        let isotropicShare = 1.0 - share
        let perParticle = totalMaterialArea > 0.0
            ? areaShares.map { isotropicShare * parameters.airDragCoefficient * $0 / totalMaterialArea }
            : Array(repeating: 0.0, count: areaShares.count)
        let beta = share > 0.0 && parameters.airDragCoefficient > 0.0
            ? share * parameters.airDragCoefficient
                / (referencePerimeter * (4.0 / (3.0 * Double.pi)) * (0.5 * (1.0 + parameters.leewardFraction) + parameters.tangentialRatio))
            : 0.0
        return (perParticle, beta)
    }

    /// Sets the boundary-drag fields of the parameters (the World's parameter pass-down, design 11 batch 3) and recomputes
    /// the decision 270 coefficients and beta; everything else is unchanged. Invalid values (`boundaryDragIsValid`) throw
    /// `KernelInputError.invalidParameters` like the Kernel input validation and leave the Kernel unchanged (review M2).
    public mutating func setBoundaryDrag(
        formDragShare: Double, leewardFraction: Double, tangentialRatio: Double,
        viscousNormalSpeed: Double, viscousTangentialSpeed: Double, rotationalDampingRate: Double
    ) throws {
        var updated = parameters
        updated.formDragShare = formDragShare
        updated.leewardFraction = leewardFraction
        updated.tangentialRatio = tangentialRatio
        updated.viscousNormalSpeed = viscousNormalSpeed
        updated.viscousTangentialSpeed = viscousTangentialSpeed
        updated.rotationalDampingRate = rotationalDampingRate
        guard updated.boundaryDragIsValid else { throw KernelInputError.invalidParameters }
        parameters = updated
        let drag = Self.dragCoefficients(parameters: updated, areaShares: normalMaterialAreaShares, referencePerimeter: formDragReferencePerimeter)
        airDragCoefficients = drag.perParticle
        formDragBeta = drag.beta
    }

    /// The K0 drag coupling slot (the xy entry of every particle block) is needed: a decision 270 coefficient or the BFD
    /// is on. Design 2.5: the slot follows the coefficients, not `airDragCoefficient` alone.
    var needsDragCoupling: Bool { formDragBeta > 0.0 || airDragCoefficients.contains { $0 > 0.0 } }

    /// Rate phi_f k_w of the rigid-rotation drag, 0 while the BFD is off (addendum A.1.1).
    var rigidRotationDragRate: Double { formDragBeta > 0.0 ? parameters.formDragShare * parameters.rotationalDampingRate : 0.0 }

    /// Test-only override of the D_w row rule (addendum A.1.1, BM22(e)): nil builds the row exactly when phi_f k_w h > 0.02.
    var rigidRotationRowOverride: Bool?

    /// D_w enters as one dense low-rank row at this h (addendum A.1.1).
    func rigidRotationDragUsesRow(h: Double) -> Bool {
        rigidRotationDragRate > 0.0 && (rigidRotationRowOverride ?? (rigidRotationDragRate * h > RigidRotationDrag.rowThreshold))
    }

    public var areaGoal: Double {
        var base = 0.0
        #if BALLOON_PRODUCT_LOCAL_FILL
        let usingLocal = localInflationTriangleAreas != nil
        if let localAreas = localInflationTriangleAreas {
            base = localAreas.reduce(0.0, +)
        }
        #else
        let usingLocal = false
        #endif
        if !usingLocal {
            if let geometry = reference.inflationReferenceGeometry {
                let positions = localInflationReferencePositions ?? geometry.positions(at: fill)
                base = reference.triangleAreaConstraints.reduce(0.0) { $0 + $1.evaluate(positions: positions).signedArea }
            } else {
                base = reference.fillCurve.area(at: fill)
            }
        }
        let goal = softnessGasAreaGoal ?? base
        guard softnessFrozenMix > 0.0, let snapshot = softnessSnapshot else { return goal }
        let snapArea = Geometry.netArea(positions: snapshot, rings: reference.rings)
        return (1.0 - softnessFrozenMix) * goal + softnessFrozenMix * snapArea
    }

    mutating func configureSoftness(materialScale: Double, frozenMix: Double, snapshot: [Vec2]?, gasAreaGoal: Double?) {
        precondition(materialScale > 0.0 && materialScale.isFinite && (0.0...1.0).contains(frozenMix))
        precondition(snapshot == nil || snapshot!.count == state.positions.count)
        softnessMaterialScale = materialScale
        softnessAreaComplianceScale = 1.0 - frozenMix + frozenMix / 100.0 // P3-F declared rigid ratio
        softnessFrozenMix = frozenMix
        softnessSnapshot = snapshot
        softnessGasAreaGoal = gasAreaGoal
    }

    public mutating func setFill(_ amount: Double) {
        precondition(amount.isFinite, "fill must be finite")
        let nextFill = min(max(amount, 0.0), 1.0)
        if nextFill != fill {
            localInflationReferencePositions = nil
            #if BALLOON_PRODUCT_LOCAL_FILL
            localInflationTriangleMetrics = nil
            localInflationTriangleAreas = nil
            #endif
        }
        fill = nextFill
    }

    /// Accepts only an embedded reference with the same triangle orientation as the registered three-state asset.
    /// Validation precedes mutation so a rejected local-fill piece cannot alter the committed material input.
    mutating func setLocalInflationReferencePositions(_ positions: [Vec2]?,
                                                     mode: GlobalMaterialInflationReferenceMode = .sharedGeometry) throws {
        if let positions {
            guard let geometry = reference.inflationReferenceGeometry,
                  mode == .sharedGeometry,
                  positions.count == state.positions.count, positions.allSatisfy(\.isFinite) else {
                throw KernelInputError.invalidReference
            }
            for constraint in reference.triangleConstraints {
                let indices = [constraint.i0, constraint.i1, constraint.i2]
                let ordinary = Geometry.signedArea(positions: geometry.normalPositions, indices: indices)
                let local = Geometry.signedArea(positions: positions, indices: indices)
                guard local.isFinite, local != 0, (local > 0) == (ordinary > 0) else {
                    throw KernelInputError.invalidReference
                }
            }
            for constraint in reference.triangleAreaConstraints {
                let indices = [constraint.i0, constraint.i1, constraint.i2]
                let ordinary = Geometry.signedArea(positions: geometry.normalPositions, indices: indices)
                let local = Geometry.signedArea(positions: positions, indices: indices)
                guard local.isFinite, local != 0, (local > 0) == (ordinary > 0) else {
                    throw KernelInputError.invalidReference
                }
            }
        }
        localInflationReferencePositions = positions
        #if BALLOON_PRODUCT_LOCAL_FILL
        localInflationTriangleMetrics = nil
        localInflationTriangleAreas = nil
        #endif
        updateActiveInflationReference(mode: mode)
    }

    #if BALLOON_PRODUCT_LOCAL_FILL
    /// Each triangle reads one uniform point on its authored three-state path. A shared physical mesh reconciles the
    /// neighboring rest metrics during the solve; no inverted stitched reference is passed to the material model.
    mutating func setLocalInflationTriangleFills(_ fills: [Double], mode: GlobalMaterialInflationReferenceMode = .sharedGeometry) throws {
        guard let geometry = reference.inflationReferenceGeometry, mode == .sharedGeometry,
              fills.count == reference.triangleConstraints.count,
              fills.count == reference.triangleAreaConstraints.count,
              fills.allSatisfy({ $0.isFinite && (0.0...1.0).contains($0) }) else {
            throw KernelInputError.invalidReference
        }
        func point(_ index: Int, _ fill: Double) -> Vec2 {
            if fill <= 0.5 {
                return geometry.deflatedPositions[index]
                    + (geometry.normalPositions[index] - geometry.deflatedPositions[index]) * (fill / 0.5)
            }
            return geometry.normalPositions[index]
                + (geometry.maxPositions[index] - geometry.normalPositions[index]) * ((fill - 0.5) / 0.5)
        }
        var metrics: [TriangleShapeMetric] = []
        var areas: [Double] = []
        metrics.reserveCapacity(fills.count)
        areas.reserveCapacity(fills.count)
        for index in fills.indices {
            let shape = reference.triangleConstraints[index]
            let area = reference.triangleAreaConstraints[index]
            guard shape.i0 == area.i0, shape.i1 == area.i1, shape.i2 == area.i2 else {
                throw KernelInputError.invalidReference
            }
            let p0 = point(shape.i0, fills[index])
            let p1 = point(shape.i1, fills[index])
            let p2 = point(shape.i2, fills[index])
            let r1 = p1 - p0, r2 = p2 - p0
            let determinant = Vec2.cross(r1, r2)
            let ordinary = Geometry.signedArea(positions: geometry.normalPositions,
                                               indices: [shape.i0, shape.i1, shape.i2])
            guard determinant.isFinite, determinant != 0, (determinant > 0) == (ordinary > 0) else {
                throw KernelInputError.invalidReference
            }
            metrics.append(TriangleShapeMetric(inv00: r2.y / determinant, inv01: -r2.x / determinant,
                                               inv10: -r1.y / determinant, inv11: r1.x / determinant,
                                               referenceArea: 0.5 * abs(determinant)))
            areas.append(0.5 * determinant)
        }
        localInflationReferencePositions = nil
        localInflationTriangleMetrics = metrics
        localInflationTriangleAreas = areas
        updateActiveInflationReference(mode: mode)
    }
    #endif

    public mutating func setGrab(_ value: GrabConstraint?) {
        if let value {
            precondition(state.positions.indices.contains(value.vertex), "grab vertex is out of range")
            precondition(value.target.isFinite && value.compliance >= 0.0 && value.compliance.isFinite, "grab is invalid")
        }
        grab = value
    }

    public func currentDiagnostics(ground: Ground? = nil) -> KernelDiagnostics {
        diagnostics(ground: ground, substepsCompleted: completedSubsteps, iterations: lastIterations)
    }

    public mutating func step(
        dt: Double = PrototypeDefaults.timeStep,
        substeps: Int = PrototypeDefaults.substeps,
        iterations: Int = PrototypeDefaults.iterations,
        gravity: Vec2,
        ground: Ground?
    ) -> StepResult {
        precondition(dt > 0.0 && dt.isFinite, "dt must be finite and positive")
        precondition(substeps > 0 && iterations > 0, "substeps and iterations must be positive")
        precondition(gravity.isFinite, "gravity must be finite")

        let started = Date().timeIntervalSinceReferenceDate
        completedSubsteps = 0
        lastIterations = iterations
        feasibilityLimitedUpdateCount = 0
        minimumFeasibilityStepScale = 1.0

        if let failure {
            return makeResult(failure: failure, ground: ground, started: started)
        }
        if !state.positions.allSatisfy(\.isFinite) || !state.velocities.allSatisfy(\.isFinite) {
            failure = .nonFiniteState
            return makeResult(failure: failure, ground: ground, started: started)
        }
        updateActiveInflationReference()
        if !topologyIsValid(positions: state.positions, checkOrientation: true) {
            failure = .invalidTopology
            return makeResult(failure: failure, ground: ground, started: started)
        }

        let h = dt / Double(substeps)
        lastSubstepDuration = h
        for _ in 0..<substeps {
            updateActiveInflationReference()
            let substepStart = state.positions
            let damping = exp(-parameters.dampingRate * h)
            var predictedDisplacements = Array(repeating: Vec2.zero, count: state.positions.count)
            for index in state.positions.indices {
                if state.inverseMasses[index] > 0.0 {
                    state.velocities[index] = (state.velocities[index] + gravity * h) * damping
                    predictedDisplacements[index] = state.velocities[index] * h
                } else {
                    state.velocities[index] = .zero
                }
            }
            let predictionScale = feasiblePredictionScale(displacements: predictedDisplacements)
            recordFeasibilityScale(predictionScale)
            for index in state.positions.indices {
                state.positions[index] += predictedDisplacements[index] * predictionScale
            }
            state.previousPositions = substepStart

            var distanceLambdas = Array(repeating: 0.0, count: reference.distanceConstraints.count)
            var angleLambdas = Array(repeating: 0.0, count: reference.angleConstraints.count)
            var triangleLambdas = Array(repeating: Vec2.zero, count: reference.triangleConstraints.count)
            var areaLambdas = Array(repeating: 0.0, count: reference.triangleAreaConstraints.count)
            var grabLambda = Vec2.zero
            var groundLambdas = Array(repeating: 0.0, count: state.positions.count)

            for _ in 0..<iterations {
                solveDistances(h: h, lambdas: &distanceLambdas)
                solveAngles(h: h, lambdas: &angleLambdas)
                solveTriangleShapes(h: h, lambdas: &triangleLambdas)
                solveTriangleAreas(h: h, lambdas: &areaLambdas)
                solveGrab(h: h, lambda: &grabLambda)
                if let ground { solveGround(ground, h: h, lambdas: &groundLambdas) }
            }
            lastDistanceLambdas = distanceLambdas
            lastTriangleLambdas = triangleLambdas
            lastAreaLambdas = areaLambdas

            for index in state.positions.indices {
                if state.inverseMasses[index] > 0.0 {
                    state.velocities[index] = (state.positions[index] - substepStart[index]) / h
                } else {
                    state.positions[index] = substepStart[index]
                    state.velocities[index] = .zero
                }
            }
            completedSubsteps += 1

            if !state.positions.allSatisfy(\.isFinite) || !state.velocities.allSatisfy(\.isFinite) {
                failure = .nonFiniteState
                break
            }
            if !topologyIsValid(positions: state.positions, checkOrientation: true) {
                failure = .invalidTopology
                break
            }
            if let ground, maxGroundPenetration(ground) > parameters.geometryTolerance {
                failure = .groundPenetration
                break
            }
        }

        return makeResult(failure: failure, ground: ground, started: started)
    }

    public mutating func stepGlobalMaterialExperiment(
        dt: Double = PrototypeDefaults.timeStep,
        substeps: Int = PrototypeDefaults.substeps,
        gravity: Vec2,
        ground: Ground? = nil,
        areaCoupling: GlobalMaterialAreaCoupling = .localCells,
        selfContact: GlobalMaterialSelfContact = .disabled,
        shapeEnergy: GlobalMaterialShapeEnergy = .scaleInvariantShear,
        inflationReferenceMode: GlobalMaterialInflationReferenceMode = .sharedGeometry,
        outerIterationCap: Int = 8
    ) throws -> GlobalMaterialStepResult {
        precondition(dt > 0.0 && dt.isFinite, "dt must be finite and positive")
        precondition(substeps > 0, "substeps must be positive")
        precondition(gravity.isFinite, "gravity must be finite")
        precondition(outerIterationCap > 0, "outerIterationCap must be positive")
        guard reference.angleConstraints.isEmpty else { throw GlobalMaterialExperimentError.angleConstraintsUnsupported }
        guard ground == nil else { throw GlobalMaterialExperimentError.groundUnsupported }
        guard grab?.compliance != 0.0 else { throw GlobalMaterialExperimentError.zeroComplianceGrabUnsupported }
        guard inflationReferenceMode == .sharedGeometry || areaCoupling == .sharedCavity else {
            throw GlobalMaterialExperimentError.areaNormalizedReferenceRequiresSharedCavity
        }
        guard inflationReferenceMode == .sharedGeometry || reference.inflationReferenceGeometry != nil else {
            throw GlobalMaterialExperimentError.areaNormalizedReferenceRequiresGeometry
        }
        let selfContactKappas: [Double]?
        switch selfContact {
        case .disabled:
            selfContactKappas = nil
        case .barrier:
            guard let shearModulus = reference.triangleConstraints.first?.shearModulusMu2D else {
                throw GlobalMaterialExperimentError.selfContactRequiresShapeModulus
            }
            selfContactKappas = Array(repeating: shearModulus, count: state.positions.count)
        case .areaWeightedBarrier:
            guard let shearModulus = reference.triangleConstraints.first?.shearModulusMu2D else {
                throw GlobalMaterialExperimentError.selfContactRequiresShapeModulus
            }
            guard selfContactPairs.allSatisfy({ normalMaterialAreaShares[$0.vertex] > 0.0 }) else {
                throw GlobalMaterialExperimentError.selfContactRequiresMaterialArea
            }
            selfContactKappas = normalMaterialAreaShares.map { areaShare in
                areaShare > 0.0
                    ? SelfContactBarrier.areaWeightedStiffness(shearModulusMu2D: shearModulus, normalAreaShare: areaShare)
                    : 0.0
            }
        case .boundaryIntegratedBarrier:
            guard reference.triangleConstraints.first?.shearModulusMu2D != nil else {
                throw GlobalMaterialExperimentError.selfContactRequiresShapeModulus
            }
            selfContactKappas = nil
        }

        let started = Date().timeIntervalSinceReferenceDate
        // Newton outer iterations per substep (design docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 4.2): the
        // default 8 keeps KernelTests and the old data runners bitwise; W1 passes the World's cap C. This single-body step
        // has no split, so a substep that uses up the cap still commits as `completed` (reference path only).
        let outerIterationBudget = outerIterationCap
        completedSubsteps = 0
        lastIterations = outerIterationBudget
        feasibilityLimitedUpdateCount = 0
        minimumFeasibilityStepScale = 1.0
        lastDistanceLambdas = []
        lastTriangleLambdas = []
        lastAreaLambdas = []
        var outerDiagnostics: [GlobalMaterialOuterDiagnostic] = []
        var stopReason: GlobalMaterialStopReason = .completed

        if let failure {
            return makeGlobalMaterialResult(failure: failure, stopReason: .invalidTopology, outerDiagnostics: outerDiagnostics, started: started)
        }
        updateActiveInflationReference(mode: inflationReferenceMode)
        if !state.positions.allSatisfy(\.isFinite) || !state.velocities.allSatisfy(\.isFinite) {
            failure = .nonFiniteState
            return makeGlobalMaterialResult(failure: failure, stopReason: .nonFiniteState, outerDiagnostics: outerDiagnostics, started: started)
        }
        if !topologyIsValid(positions: state.positions, checkOrientation: true) {
            failure = .invalidTopology
            return makeGlobalMaterialResult(failure: failure, stopReason: .invalidTopology, outerDiagnostics: outerDiagnostics, started: started)
        }

        let h = dt / Double(substeps)
        lastSubstepDuration = h
        let (dofByParticle, dofCount) = makeFreeDOFMap()
        guard var sparsePattern = makeGlobalSparsePattern(
            dofByParticle: dofByParticle,
            dofCount: dofCount,
            areaCoupling: areaCoupling,
            shapeEnergy: shapeEnergy
        ) else {
            return makeGlobalMaterialResult(failure: failure, stopReason: .factorizationFailed, outerDiagnostics: outerDiagnostics, started: started)
        }
        defer {
            if let symbolicFactorization = sparsePattern.symbolicFactorization {
                SparseCleanup(symbolicFactorization)
            }
        }
        for substepIndex in 0..<substeps {
            stopReason = .completed
            updateActiveInflationReference(mode: inflationReferenceMode)
            let substepStart = state.positions
            let inertialTarget = globalInertialTarget(h: h, gravity: gravity)

            var abortRemainingSubsteps = false
            for outerIteration in 0..<outerIterationBudget {
                let cpuStarted = clock()
                let system = makeGlobalEnergySystem(
                    positions: state.positions,
                    inertialTarget: inertialTarget,
                    substepStart: substepStart,
                    h: h,
                    dofByParticle: dofByParticle,
                    dofCount: dofCount,
                    areaCoupling: areaCoupling,
                    selfContact: selfContact,
                    selfContactKappas: selfContactKappas,
                    shapeEnergy: shapeEnergy
                )
                let gradientNormSquared = system.gradient.reduce(0.0) { $0 + $1 * $1 }
                if gradientNormSquared == 0.0 {
                    outerDiagnostics.append(GlobalMaterialOuterDiagnostic(
                        substepIndex: substepIndex,
                        outerIteration: outerIteration,
                        energyBefore: system.energy,
                        energyAfter: system.energy,
                        acceptedStepScale: 0.0,
                        linearResidualNorm: 0.0,
                        relativeLinearResidual: 0.0,
                        cpuSeconds: Self.cpuSeconds(since: cpuStarted)
                    ))
                    stopReason = .converged
                    break
                }

                let linear = Self.solveSparsePositiveDefinite(system: system, pattern: &sparsePattern)
                guard let linear else {
                    outerDiagnostics.append(GlobalMaterialOuterDiagnostic(
                        substepIndex: substepIndex,
                        outerIteration: outerIteration,
                        energyBefore: system.energy,
                        energyAfter: system.energy,
                        acceptedStepScale: 0.0,
                        linearResidualNorm: .infinity,
                        relativeLinearResidual: .infinity,
                        cpuSeconds: Self.cpuSeconds(since: cpuStarted)
                    ))
                    stopReason = .factorizationFailed
                    abortRemainingSubsteps = true
                    break
                }

                let displacements = displacements(from: linear.solution, dofByParticle: dofByParticle)
                let maximumCorrection = displacements.reduce(0.0) { max($0, $1.length) }
                let materialScale = feasiblePredictionScale(displacements: displacements)
                var feasibilityScale = materialScale
                if selfContact != .disabled && materialScale > 0.0 {
                    let materialLimitedDisplacements = displacements.map { $0 * materialScale }
                    if let contact = BoundaryCCD.earliestContact(
                        positions: state.positions,
                        displacements: materialLimitedDisplacements,
                        rings: reference.rings
                    ) {
                        feasibilityScale *= 0.9 * contact.fraction
                    }
                }
                recordFeasibilityScale(feasibilityScale)
                if maximumCorrection <= Self.globalMaterialCorrectionTolerance && feasibilityScale == 1.0 {
                    let trial = zip(state.positions, displacements).map { $0 + $1 }
                    let trialEnergy = globalEnergy(
                        positions: trial,
                        inertialTarget: inertialTarget,
                        substepStart: substepStart,
                        h: h,
                        dofByParticle: dofByParticle,
                        dofCount: dofCount,
                        areaCoupling: areaCoupling,
                        selfContact: selfContact,
                        selfContactKappas: selfContactKappas,
                        shapeEnergy: shapeEnergy
                    )
                    outerDiagnostics.append(GlobalMaterialOuterDiagnostic(
                        substepIndex: substepIndex,
                        outerIteration: outerIteration,
                        energyBefore: system.energy,
                        energyAfter: trialEnergy,
                        acceptedStepScale: 1.0,
                        linearResidualNorm: linear.residualNorm,
                        relativeLinearResidual: linear.relativeResidual,
                        cpuSeconds: Self.cpuSeconds(since: cpuStarted)
                    ))
                    state.positions = trial
                    stopReason = .converged
                    break
                }

                var acceptedScale = feasibilityScale
                var acceptedPositions: [Vec2]?
                var acceptedEnergy = system.energy
                while acceptedScale >= Double.ulpOfOne {
                    let trial = zip(state.positions, displacements).map { $0 + $1 * acceptedScale }
                    let trialEnergy = globalEnergy(
                        positions: trial,
                        inertialTarget: inertialTarget,
                        substepStart: substepStart,
                        h: h,
                        dofByParticle: dofByParticle,
                        dofCount: dofCount,
                        areaCoupling: areaCoupling,
                        selfContact: selfContact,
                        selfContactKappas: selfContactKappas,
                        shapeEnergy: shapeEnergy
                    )
                    if trialEnergy.isFinite && trialEnergy < system.energy {
                        acceptedPositions = trial
                        acceptedEnergy = trialEnergy
                        break
                    }
                    acceptedScale *= 0.5
                }

                outerDiagnostics.append(GlobalMaterialOuterDiagnostic(
                    substepIndex: substepIndex,
                    outerIteration: outerIteration,
                    energyBefore: system.energy,
                    energyAfter: acceptedEnergy,
                    acceptedStepScale: acceptedPositions == nil ? 0.0 : acceptedScale,
                    linearResidualNorm: linear.residualNorm,
                    relativeLinearResidual: linear.relativeResidual,
                    cpuSeconds: Self.cpuSeconds(since: cpuStarted)
                ))
                guard let acceptedPositions else {
                    stopReason = .stalled
                    abortRemainingSubsteps = true
                    break
                }
                state.positions = acceptedPositions
            }

            for particle in state.positions.indices {
                if state.inverseMasses[particle] > 0.0 {
                    state.velocities[particle] = (state.positions[particle] - substepStart[particle]) / h
                } else {
                    state.positions[particle] = substepStart[particle]
                    state.velocities[particle] = .zero
                }
            }
            state.previousPositions = substepStart
            completedSubsteps += 1

            if !state.positions.allSatisfy(\.isFinite) || !state.velocities.allSatisfy(\.isFinite) {
                failure = .nonFiniteState
                stopReason = .nonFiniteState
                break
            }
            if !topologyIsValid(positions: state.positions, checkOrientation: true) {
                failure = .invalidTopology
                stopReason = .invalidTopology
                break
            }
            if abortRemainingSubsteps { break }
        }

        return makeGlobalMaterialResult(
            failure: failure,
            stopReason: stopReason,
            outerDiagnostics: outerDiagnostics,
            started: started
        )
    }

    private func makeFreeDOFMap() -> ([Int], Int) {
        var dofByParticle = Array(repeating: -1, count: state.positions.count)
        var next = 0
        for particle in state.positions.indices where state.inverseMasses[particle] > 0.0 {
            dofByParticle[particle] = next
            next += 2
        }
        return (dofByParticle, next)
    }

    /// Unconstrained implicit-Euler prediction y from the current committed state; fixed particles keep their position.
    func globalInertialTarget(h: Double, gravity: Vec2) -> [Vec2] {
        let substepStart = state.positions
        let damping = exp(-parameters.dampingRate * h)
        var inertialTarget = substepStart
        for particle in state.positions.indices where state.inverseMasses[particle] > 0.0 {
            let dampedVelocity = state.velocities[particle] * damping
            inertialTarget[particle] = substepStart[particle] + dampedVelocity * h + gravity * (h * h)
        }
        return inertialTarget
    }

    private func displacements(from vector: [Double], dofByParticle: [Int]) -> [Vec2] {
        state.positions.indices.map { particle in
            let base = dofByParticle[particle]
            return base >= 0 ? Vec2(x: vector[base], y: vector[base + 1]) : .zero
        }
    }

    /// Uses the exact existing append order: triangle i0, i1, i2, each x then y, including zero values.
    private static func triangleJacobianEntries(_ i0: Int, _ i1: Int, _ i2: Int,
                                               _ g: TriangleShapeGradients, dofByParticle: [Int]) -> [GlobalEnergyJacobianEntry] {
        var result: [GlobalEnergyJacobianEntry] = []
        result.reserveCapacity(6)
        let b0 = dofByParticle[i0]
        if b0 >= 0 {
            result.append(GlobalEnergyJacobianEntry(dof: b0, value: g.i0.x))
            result.append(GlobalEnergyJacobianEntry(dof: b0 + 1, value: g.i0.y))
        }
        let b1 = dofByParticle[i1]
        if b1 >= 0 {
            result.append(GlobalEnergyJacobianEntry(dof: b1, value: g.i1.x))
            result.append(GlobalEnergyJacobianEntry(dof: b1 + 1, value: g.i1.y))
        }
        let b2 = dofByParticle[i2]
        if b2 >= 0 {
            result.append(GlobalEnergyJacobianEntry(dof: b2, value: g.i2.x))
            result.append(GlobalEnergyJacobianEntry(dof: b2 + 1, value: g.i2.y))
        }
        return result
    }

    /// Prepare once after piece inputs and the island DOF map are fixed. A new solve (including a split or merge)
    /// prepares a new value; the arrays are only shared read-only with this solve's full assemblies.
    func prepareFrozenDampingJacobians(substepStart: [Vec2], dofByParticle: [Int]) -> PreparedFrozenDampingJacobians? {
        guard parameters.materialRelaxationTime > 0.0 else { return nil }
        #if BALLOON_PRODUCT_LOCAL_FILL
        guard !(objectiveLocalMaterialDamping && localInflationTriangleMetrics != nil) else { return nil }
        #endif
        let triangles = reference.triangleConstraints.enumerated().map { index, constraint in
            let gradients = constraint.frozenStrainRateComponents(start: substepStart, positions: substepStart,
                                                                 metric: activeShapeMetrics[index])
            return PreparedFrozenDampingJacobians.Triangle(
                j0: Self.triangleJacobianEntries(constraint.i0, constraint.i1, constraint.i2, gradients.g0, dofByParticle: dofByParticle),
                j1: Self.triangleJacobianEntries(constraint.i0, constraint.i1, constraint.i2, gradients.g1, dofByParticle: dofByParticle),
                j2: Self.triangleJacobianEntries(constraint.i0, constraint.i1, constraint.i2, gradients.g2, dofByParticle: dofByParticle))
        }
        return PreparedFrozenDampingJacobians(triangles: triangles, referenceIdentity: immutableReferenceIdentity,
                                              start: substepStart, dofMap: dofByParticle, metrics: activeShapeMetrics)
    }

    func makeGlobalEnergySystem(
        positions: [Vec2],
        inertialTarget: [Vec2],
        substepStart: [Vec2],
        h: Double,
        dofByParticle: [Int],
        dofCount: Int,
        areaCoupling: GlobalMaterialAreaCoupling,
        selfContact: GlobalMaterialSelfContact,
        selfContactKappas: [Double]?,
        shapeEnergy: GlobalMaterialShapeEnergy,
        includeDrag: Bool = true, energyOnly: Bool = false,
        preparedFrozenDamping: PreparedFrozenDampingJacobians? = nil
    ) -> GlobalEnergySystem {
        if let preparedFrozenDamping {
            assert(preparedFrozenDamping.referenceIdentity === immutableReferenceIdentity)
            assert(preparedFrozenDamping.start == substepStart && preparedFrozenDamping.dofMap == dofByParticle)
            assert(preparedFrozenDamping.triangles.count == reference.triangleConstraints.count)
            assert(preparedFrozenDamping.metrics.count == activeShapeMetrics.count)
            assert(zip(preparedFrozenDamping.metrics, activeShapeMetrics).allSatisfy { first, second in
                first.inv00.bitPattern == second.inv00.bitPattern && first.inv01.bitPattern == second.inv01.bitPattern
                    && first.inv10.bitPattern == second.inv10.bitPattern && first.inv11.bitPattern == second.inv11.bitPattern
                    && first.referenceArea.bitPattern == second.referenceArea.bitPattern
            })
        }
        var energy = 0.0
        var gradient = Array(repeating: 0.0, count: dofCount)
        var baseGradient = Array(repeating: 0.0, count: dofCount)
        var rows: [GlobalEnergyRow] = []
        var baseDiagonal = Array(repeating: 0.0, count: dofCount)
        var dragOffDiagonal = Array(repeating: 0.0, count: dofCount / 2)
        var lowRankRows: [GlobalLowRankRow] = []
        var nextPatternIndex = 0
        if !energyOnly { rows.reserveCapacity(
            reference.distanceConstraints.count
                + ((shapeEnergy == .scaleInvariantShear ? 2 : 3) + (parameters.materialRelaxationTime > 0.0 ? 3 : 0)) * reference.triangleConstraints.count
                + reference.triangleAreaConstraints.count + 2
        ) }

        /// Same legacy construction for dynamic material rows; prepared frozen rows skip this allocation.
        func triangleEntries(_ i0: Int, _ i1: Int, _ i2: Int, _ g: TriangleShapeGradients) -> [GlobalEnergyJacobianEntry] {
            if energyOnly { return [] }
            return Self.triangleJacobianEntries(i0, i1, i2, g, dofByParticle: dofByParticle)
        }

        for particle in positions.indices {
            let base = dofByParticle[particle]
            if base < 0 { continue }
            let mass = 1.0 / state.inverseMasses[particle]
            let coefficient = mass / (h * h)
            let displacement = positions[particle] - inertialTarget[particle]
            energy += 0.5 * coefficient * displacement.lengthSquared
            if !energyOnly {
                gradient[base] += coefficient * displacement.x
                gradient[base + 1] += coefficient * displacement.y
                baseGradient[base] += coefficient * displacement.x
                baseGradient[base + 1] += coefficient * displacement.y
                baseDiagonal[base] = coefficient
                baseDiagonal[base + 1] = coefficient
            }
            if !includeDrag { continue }
            let drag = QuadraticAirDrag.evaluate(
                displacement: positions[particle] - substepStart[particle] - (localAirDisplacement?[particle] ?? .zero),
                coefficient: airDragCoefficients[particle], h: h
            )
            energy += drag.energy
            if !energyOnly {
                gradient[base] += drag.gradient.x
                gradient[base + 1] += drag.gradient.y
                baseGradient[base] += drag.gradient.x
                baseGradient[base + 1] += drag.gradient.y
                baseDiagonal[base] += drag.hxx
                baseDiagonal[base + 1] += drag.hyy
                // Accumulated (design 2.5): with the loop order below the value is the same as the former assignment.
                dragOffDiagonal[base / 2] += drag.hxy
            }
        }
        var rigidRotationRows = 0
        if includeDrag {
            rigidRotationRows = addBoundaryDrag(
                positions: positions, substepStart: substepStart, h: h, dofByParticle: dofByParticle,
                energy: &energy, gradient: &gradient, baseGradient: &baseGradient, baseDiagonal: &baseDiagonal,
                dragOffDiagonal: &dragOffDiagonal, lowRankRows: &lowRankRows, energyOnly: energyOnly
            )
        }

        func entries(indices: [Int], gradients: [Vec2]) -> [GlobalEnergyJacobianEntry] {
            if energyOnly { return [] }
            var result: [GlobalEnergyJacobianEntry] = []
            result.reserveCapacity(indices.count * 2)
            for local in indices.indices {
                let base = dofByParticle[indices[local]]
                if base < 0 { continue }
                result.append(GlobalEnergyJacobianEntry(dof: base, value: gradients[local].x))
                result.append(GlobalEnergyJacobianEntry(dof: base + 1, value: gradients[local].y))
            }
            return result
        }

        func addRow(patternIndex: Int, residual: Double, inverseCompliance: Double, jacobian: [GlobalEnergyJacobianEntry]) {
            energy += 0.5 * inverseCompliance * residual * residual
            if energyOnly { return }
            let scale = inverseCompliance * residual
            for entry in jacobian {
                gradient[entry.dof] += scale * entry.value
                baseGradient[entry.dof] += scale * entry.value
            }
            rows.append(GlobalEnergyRow(patternIndex: patternIndex, residual: residual, inverseCompliance: inverseCompliance, jacobian: jacobian))
        }

        for constraint in reference.distanceConstraints {
            let patternIndex = nextPatternIndex
            nextPatternIndex += 1
            let delta = positions[constraint.i] - positions[constraint.j]
            let length = delta.length
            if length <= parameters.geometryTolerance { continue }
            let residual = length - constraint.restLength
            if constraint.region != .knot && residual <= 0.0 { continue }
            let direction = delta / length
            addRow(
                patternIndex: patternIndex,
                residual: residual,
                inverseCompliance: softnessMaterialScale == 1.0 ? 1.0 / constraint.compliance : softnessMaterialScale / constraint.compliance,
                jacobian: entries(indices: [constraint.i, constraint.j], gradients: [direction, -direction])
            )
        }

        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let metric = activeShapeMetrics[index]
            let t0 = constraint.i0, t1 = constraint.i1, t2 = constraint.i2
            switch shapeEnergy {
            case .scaleInvariantShear:
                let evaluation = constraint.evaluate(positions: positions, metric: metric)
                let inverseCompliance = constraint.shearModulusMu2D * softnessMaterialScale * metric.referenceArea
                addRow(patternIndex: nextPatternIndex, residual: evaluation.c1, inverseCompliance: inverseCompliance, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsC1))
                nextPatternIndex += 1
                addRow(patternIndex: nextPatternIndex, residual: evaluation.c2, inverseCompliance: inverseCompliance, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsC2))
                nextPatternIndex += 1
            case .compressionResistant:
                if energyOnly && useScalarTrialMaterial {
                    guard let scalarEnergy = constraint.compressionResistantScalarEnergy(positions: positions, metric: metric) else {
                        energy = .infinity
                        nextPatternIndex += 3
                        continue
                    }
                    energy += softnessMaterialScale == 1.0 ? scalarEnergy : softnessMaterialScale * scalarEnergy
                    nextPatternIndex += 3
                } else {
                guard let evaluation = constraint.compressionResistantEvaluation(positions: positions, metric: metric) else {
                    energy = .infinity
                    nextPatternIndex += 3
                    continue
                }
                energy += softnessMaterialScale == 1.0 ? evaluation.energy : softnessMaterialScale * evaluation.energy
                if energyOnly { nextPatternIndex += 3 } else {
                    let gradients = evaluation.energyGradient
                    func addVertexGradient(_ vertex: Int, _ g: Vec2) {
                        let base = dofByParticle[vertex]
                        if base < 0 { return }
                        gradient[base] += g.x
                        baseGradient[base] += g.x
                        gradient[base + 1] += g.y
                        baseGradient[base + 1] += g.y
                    }
                    addVertexGradient(t0, gradients.i0 * softnessMaterialScale)
                    addVertexGradient(t1, gradients.i1 * softnessMaterialScale)
                    addVertexGradient(t2, gradients.i2 * softnessMaterialScale)
                    rows.append(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.shearHessianWeight * softnessMaterialScale, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsShear1)))
                    nextPatternIndex += 1
                    rows.append(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.shearHessianWeight * softnessMaterialScale, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsShear2)))
                    nextPatternIndex += 1
                    rows.append(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.determinantHessianWeight * softnessMaterialScale, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsDeterminant)))
                    nextPatternIndex += 1
                }
                }
            }
            if parameters.materialRelaxationTime > 0.0 {
                #if BALLOON_PRODUCT_LOCAL_FILL
                let usesObjectiveDamping = objectiveLocalMaterialDamping && localInflationTriangleMetrics != nil
                let strainRate = usesObjectiveDamping
                    ? constraint.objectiveStrainRateComponents(start: substepStart, positions: positions, metric: metric)
                    : constraint.frozenStrainRateComponents(start: substepStart, positions: positions, metric: metric)
                #else
                let usesObjectiveDamping = false
                let strainRate = constraint.frozenStrainRateComponents(start: substepStart, positions: positions, metric: metric)
                #endif
                let weight = constraint.shearModulusMu2D * softnessMaterialScale * parameters.materialRelaxationTime * metric.referenceArea / h
                for component in 0..<3 {
                    let (residual, rowGradients) = strainRate.component(component)
                    addRow(
                        patternIndex: nextPatternIndex,
                        residual: residual,
                        inverseCompliance: weight,
                        jacobian: !energyOnly && !usesObjectiveDamping
                            ? (preparedFrozenDamping?.triangles[index].component(component) ?? triangleEntries(t0, t1, t2, rowGradients))
                            : triangleEntries(t0, t1, t2, rowGradients)
                    )
                    nextPatternIndex += 1
                }
            }
        }

        if areaCoupling == .localCells && normalTriangleAreaSum > 0.0 {
            for index in reference.triangleAreaConstraints.indices {
                let constraint = reference.triangleAreaConstraints[index]
                let evaluation = constraint.evaluate(positions: positions)
                let weight = constraint.normalArea / normalTriangleAreaSum
                let compliance = parameters.areaCompliance * softnessAreaComplianceScale * weight
                addRow(
                    patternIndex: nextPatternIndex,
                    residual: evaluation.signedArea - activeAreaGoals[index],
                    inverseCompliance: 1.0 / compliance,
                    jacobian: entries(
                        indices: [constraint.i0, constraint.i1, constraint.i2],
                        gradients: [evaluation.gradients.i0, evaluation.gradients.i1, evaluation.gradients.i2]
                    )
                )
                nextPatternIndex += 1
            }
        }

        if areaCoupling == .sharedCavity {
            var particleGradients = Array(repeating: Vec2.zero, count: positions.count)
            let actualArea = orientedNetAreaAndGradients(positions: positions, gradients: &particleGradients)
            let residual = actualArea - areaGoal
            let inverseCompliance = 1.0 / (parameters.areaCompliance * softnessAreaComplianceScale)
            energy += 0.5 * inverseCompliance * residual * residual
            if !energyOnly {
                var dofGradient = Array(repeating: 0.0, count: dofCount)
                for particle in positions.indices {
                    let base = dofByParticle[particle]
                    if base < 0 { continue }
                    dofGradient[base] = particleGradients[particle].x
                    dofGradient[base + 1] = particleGradients[particle].y
                    gradient[base] += inverseCompliance * residual * particleGradients[particle].x
                    gradient[base + 1] += inverseCompliance * residual * particleGradients[particle].y
                }
                lowRankRows.append(GlobalLowRankRow(
                    firstDerivative: inverseCompliance * residual,
                    secondDerivative: inverseCompliance,
                    jacobian: dofGradient.enumerated().compactMap { entry in
                        entry.element == 0.0 ? nil : GlobalEnergyJacobianEntry(dof: entry.offset, value: entry.element)
                    }
                ))
            }
        }

        if let grab {
            let base = dofByParticle[grab.vertex]
            if base >= 0 {
                let inverseCompliance = 1.0 / grab.compliance
                addRow(patternIndex: nextPatternIndex, residual: positions[grab.vertex].x - grab.target.x, inverseCompliance: inverseCompliance, jacobian: [GlobalEnergyJacobianEntry(dof: base, value: 1.0)])
                nextPatternIndex += 1
                addRow(patternIndex: nextPatternIndex, residual: positions[grab.vertex].y - grab.target.y, inverseCompliance: inverseCompliance, jacobian: [GlobalEnergyJacobianEntry(dof: base + 1, value: 1.0)])
                nextPatternIndex += 1
            }
        }

        if let selfContactKappas {
            for pair in selfContactPairs {
                guard let distance = SelfContactBarrier.pointEdgeDistance(
                    vertex: positions[pair.vertex],
                    edge0: positions[pair.edge0],
                    edge1: positions[pair.edge1]
                ) else {
                    energy = .infinity
                    continue
                }
                if distance.distance >= SelfContactBarrier.activationDistance { continue }
                let barrier = SelfContactBarrier.evaluate(distance: distance.distance, stiffnessKappa: selfContactKappas[pair.vertex] * softnessMaterialScale)
                energy += barrier.energy
                if energyOnly { continue }
                let indices = [pair.vertex, pair.edge0, pair.edge1]
                let gradients = [distance.vertexGradient, distance.edge0Gradient, distance.edge1Gradient]
                let jacobian = entries(indices: indices, gradients: gradients)
                for entry in jacobian { gradient[entry.dof] += barrier.firstDerivative * entry.value }
                if !jacobian.isEmpty {
                    lowRankRows.append(GlobalLowRankRow(
                        firstDerivative: barrier.firstDerivative,
                        secondDerivative: barrier.secondDerivative,
                        jacobian: jacobian
                    ))
                }
                if let curvature = ContactGeometricCurvature.positiveRow(
                    edge0: positions[pair.edge0],
                    edge1: positions[pair.edge1],
                    distance: distance,
                    firstDerivative: barrier.firstDerivative,
                    free: indices.map { dofByParticle[$0] >= 0 }
                ) {
                    lowRankRows.append(GlobalLowRankRow(
                        firstDerivative: 0.0,
                        secondDerivative: curvature.secondDerivative,
                        jacobian: entries(indices: indices, gradients: curvature.jacobian)
                    ))
                }
            }
        }

        if selfContact == .boundaryIntegratedBarrier {
            let contact: BoundaryIntegratedContribution
            if usePreparedBoundaryReference && positions.count == preparedBoundaryWeights.count {
                let mu = reference.triangleConstraints[0].shearModulusMu2D * softnessMaterialScale
                let h = SelfContactBarrier.activationDistance
                let sources = preparedBoundaryTarget.vertices
                let kappas = sources.map { q in mu * preparedBoundaryWeights[q] / (2.0 * h) }
                contact = BoundaryIntegratedContact.evaluate(positions: positions, sources: sources, kappas: kappas, target: preparedBoundaryTarget, dofByParticle: dofByParticle, dofCount: dofCount, energyOnly: energyOnly, distanceScreening: useScalarSelfContactScreen)
            } else {
                contact = BoundaryIntegratedContact.evaluate(
                positions: positions,
                restPositions: reference.restPositions,
                rings: reference.rings,
                shearModulusMu2D: reference.triangleConstraints[0].shearModulusMu2D * softnessMaterialScale,
                dofByParticle: dofByParticle,
                dofCount: dofCount, energyOnly: energyOnly, distanceScreening: useScalarSelfContactScreen
            )
            }
            energy += contact.energy
            if !energyOnly {
                for dof in 0..<dofCount {
                    gradient[dof] += contact.gradient[dof]
                    baseGradient[dof] += contact.baseGradient[dof]
                }
                for row in contact.rows {
                    lowRankRows.append(GlobalLowRankRow(
                        firstDerivative: row.firstDerivative,
                        secondDerivative: row.secondDerivative,
                        jacobian: zip(row.dofs, row.values).map { GlobalEnergyJacobianEntry(dof: $0.0, value: $0.1) }
                    ))
                }
            }
        }

        return GlobalEnergySystem(
            energy: energy,
            gradient: gradient,
            baseGradient: baseGradient,
            rows: rows,
            baseDiagonal: baseDiagonal,
            dragOffDiagonal: dragOffDiagonal,
            lowRankRows: lowRankRows,
            rigidRotationRows: rigidRotationRows
        )
    }

    /// Outer edges e = (i, j) with the frozen segment-start length L_e, outward normal n_e (design 2.1; edges shorter than
    /// 1e-12 m skipped) and end-point weight a_e = beta L_e / 2; holes are not in the ring.
    func forEachFormDragEndPoint(substepStart: [Vec2], _ body: (_ vertex: Int, _ normal: Vec2, _ weight: Double) -> Void) {
        let ring = formDragOuterRing
        let count = ring.count
        for k in 0..<count {
            let i = ring[k], j = ring[(k + 1) % count]
            let chord = substepStart[j] - substepStart[i]
            let length = chord.length
            if length < 1e-12 { continue }
            let normal = Vec2(x: chord.y, y: -chord.x) * (formDragOuterSign / length)
            let weight = formDragBeta * 0.5 * length
            body(i, normal, weight)
            body(j, normal, weight)
        }
    }

    /// BFD (design 2.5 with addendum A.1.2) and the rigid-rotation drag D_w (addendum A.1.1) after the decision 270 loop:
    /// every end-point 2x2 block is accumulated into baseDiagonal and dragOffDiagonal with += (a boundary vertex has two
    /// outer edges), gradients into gradient and baseGradient, fixed particles skipped; no pattern change. D_w keeps its
    /// gradient on the K0 side without a row while k_w h <= 0.02 and adds one dense low-rank row above it.
    /// Returns the number of low-rank rows it appended (the D_w row, 0 or 1).
    private func addBoundaryDrag(
        positions: [Vec2], substepStart: [Vec2], h: Double, dofByParticle: [Int],
        energy: inout Double, gradient: inout [Double], baseGradient: inout [Double], baseDiagonal: inout [Double],
        dragOffDiagonal: inout [Double], lowRankRows: inout [GlobalLowRankRow], energyOnly: Bool = false
    ) -> Int {
        guard formDragBeta > 0.0 else { return 0 }
        let p = parameters
        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in
            let base = dofByParticle[vertex]
            if base < 0 { return }
            let term = BoundaryFormDrag.evaluate(
                relative: positions[vertex] - substepStart[vertex] - (localAirDisplacement?[vertex] ?? .zero), normal: normal, weight: weight,
                lambda: p.leewardFraction, kappa: p.tangentialRatio,
                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h
            )
            energy += term.energy
            if energyOnly { return }
            gradient[base] += term.gradient.x
            gradient[base + 1] += term.gradient.y
            baseGradient[base] += term.gradient.x
            baseGradient[base + 1] += term.gradient.y
            baseDiagonal[base] += term.hxx
            baseDiagonal[base + 1] += term.hyy
            dragOffDiagonal[base / 2] += term.hxy
        }
        guard let rotation = RigidRotationDrag.evaluate(
            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h
        ) else { return 0 }
        energy += rotation.energy
        if energyOnly { return 0 }
        let slope = rotation.slope
        let withRow = rigidRotationDragUsesRow(h: h)
        var jacobian: [GlobalEnergyJacobianEntry] = []
        for particle in positions.indices {
            let base = dofByParticle[particle]
            if base < 0 { continue }
            let g = rotation.jacobian[particle]
            gradient[base] += slope * g.x
            gradient[base + 1] += slope * g.y
            if withRow {
                jacobian.append(GlobalEnergyJacobianEntry(dof: base, value: g.x))
                jacobian.append(GlobalEnergyJacobianEntry(dof: base + 1, value: g.y))
            } else {
                baseGradient[base] += slope * g.x
                baseGradient[base + 1] += slope * g.y
            }
        }
        if withRow && !jacobian.isEmpty {
            lowRankRows.append(GlobalLowRankRow(firstDerivative: slope, secondDerivative: rotation.coefficient, jacobian: jacobian))
            return 1
        }
        return 0
    }

    /// Ledger evaluation of the BFD (cubic and linear parts) plus D_w at `positions` with the geometry frozen at
    /// `substepStart`, per particle (fixed particles, inverse mass 0, get no term). Static air: the drag row books
    /// grad D . (x1 - x0) = 3 D_cubic + 2 D_linear + 2 D_w (design 5.7, addendum A.1).
    func formDragEvaluation(positions: [Vec2], substepStart: [Vec2], h: Double) -> (energy: Double, gradient: [Vec2], windGradient: [Vec2]) {
        var gradient = Array(repeating: Vec2.zero, count: positions.count)
        var windGradient = gradient
        var energy = 0.0
        guard formDragBeta > 0.0 else { return (0.0, gradient, windGradient) }
        let p = parameters
        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in
            if state.inverseMasses[vertex] <= 0.0 { return }
            let term = BoundaryFormDrag.evaluate(
                relative: positions[vertex] - substepStart[vertex] - (localAirDisplacement?[vertex] ?? .zero), normal: normal, weight: weight,
                lambda: p.leewardFraction, kappa: p.tangentialRatio,
                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h
            )
            energy += term.energy
            gradient[vertex] += term.gradient
            windGradient[vertex] += term.gradient
        }
        if let rotation = RigidRotationDrag.evaluate(
            positions: positions, substepStart: substepStart, inverseMasses: state.inverseMasses, rate: rigidRotationDragRate, h: h
        ) {
            energy += rotation.energy
            for particle in positions.indices { gradient[particle] += rotation.jacobian[particle] * rotation.slope }
        }
        return (energy, gradient, windGradient)
    }

    func globalEnergy(
        positions: [Vec2],
        inertialTarget: [Vec2],
        substepStart: [Vec2],
        h: Double,
        dofByParticle: [Int],
        dofCount: Int,
        areaCoupling: GlobalMaterialAreaCoupling,
        selfContact: GlobalMaterialSelfContact,
        selfContactKappas: [Double]?,
        shapeEnergy: GlobalMaterialShapeEnergy
    ) -> Double {
        makeGlobalEnergySystem(
            positions: positions,
            inertialTarget: inertialTarget,
            substepStart: substepStart,
            h: h,
            dofByParticle: dofByParticle,
            dofCount: dofCount,
            areaCoupling: areaCoupling,
            selfContact: selfContact,
            selfContactKappas: selfContactKappas,
            shapeEnergy: shapeEnergy
        ).energy
    }

    private func makeGlobalSparsePattern(
        dofByParticle: [Int],
        dofCount: Int,
        areaCoupling: GlobalMaterialAreaCoupling,
        shapeEnergy: GlobalMaterialShapeEnergy
    ) -> GlobalSparsePattern? {
        if dofCount == 0 {
            return Self.makeGlobalSparsePattern(rowDOFs: [], dofCount: 0, includeDragCoupling: false)
        }
        return Self.makeGlobalSparsePattern(
            rowDOFs: makeGlobalRowDOFs(dofByParticle: dofByParticle, areaCoupling: areaCoupling, shapeEnergy: shapeEnergy),
            dofCount: dofCount,
            includeDragCoupling: needsDragCoupling
        )
    }

    /// DOF lists of the K0 rows in the same order as `makeGlobalEnergySystem` assigns `patternIndex`.
    func makeGlobalRowDOFs(
        dofByParticle: [Int],
        areaCoupling: GlobalMaterialAreaCoupling,
        shapeEnergy: GlobalMaterialShapeEnergy
    ) -> [[Int]] {
        let key = KernelRowDOFCache.Key(dofByParticle: dofByParticle,
            areaCoupling: areaCoupling, shapeEnergy: shapeEnergy,
            materialRelaxationActive: parameters.materialRelaxationTime > 0.0, grabVertex: grab?.vertex)
        return globalRowDOFCache.rows(for: key) {
            makeGlobalRowDOFsUncached(dofByParticle: dofByParticle,
                                    areaCoupling: areaCoupling, shapeEnergy: shapeEnergy)
        }
    }

    /// Uncached reference path for exact differential tests; preserves the original row order.
    func makeGlobalRowDOFsUncached(
        dofByParticle: [Int],
        areaCoupling: GlobalMaterialAreaCoupling,
        shapeEnergy: GlobalMaterialShapeEnergy
    ) -> [[Int]] {
        func dofs(for indices: [Int]) -> [Int] {
            var result: [Int] = []
            result.reserveCapacity(indices.count * 2)
            for particle in indices {
                let base = dofByParticle[particle]
                if base >= 0 {
                    result.append(base)
                    result.append(base + 1)
                }
            }
            return result
        }

        var rowDOFs: [[Int]] = []
        rowDOFs.reserveCapacity(
            reference.distanceConstraints.count
                + ((shapeEnergy == .scaleInvariantShear ? 2 : 3) + (parameters.materialRelaxationTime > 0.0 ? 3 : 0)) * reference.triangleConstraints.count
                + reference.triangleAreaConstraints.count
                + (grab == nil ? 0 : 2)
        )
        for constraint in reference.distanceConstraints {
            rowDOFs.append(dofs(for: [constraint.i, constraint.j]))
        }
        for constraint in reference.triangleConstraints {
            let shapeDOFs = dofs(for: [constraint.i0, constraint.i1, constraint.i2])
            rowDOFs.append(shapeDOFs)
            rowDOFs.append(shapeDOFs)
            if shapeEnergy == .compressionResistant { rowDOFs.append(shapeDOFs) }
            if parameters.materialRelaxationTime > 0.0 {
                rowDOFs.append(shapeDOFs)
                rowDOFs.append(shapeDOFs)
                rowDOFs.append(shapeDOFs)
            }
        }
        if areaCoupling == .localCells && normalTriangleAreaSum > 0.0 {
            for constraint in reference.triangleAreaConstraints {
                rowDOFs.append(dofs(for: [constraint.i0, constraint.i1, constraint.i2]))
            }
        }
        if let grab {
            let base = dofByParticle[grab.vertex]
            if base >= 0 {
                rowDOFs.append([base])
                rowDOFs.append([base + 1])
            }
        }
        return rowDOFs
    }

    /// Builds the lower-triangle K0 pattern and its symbolic Cholesky factorization from row DOF lists.
    static func makeGlobalSparsePattern(
        rowDOFs: [[Int]], dofCount: Int, includeDragCoupling: Bool, backend: SparseBackend = .selected
    ) -> GlobalSparsePattern? {
        if dofCount == 0 {
            return GlobalSparsePattern(
                columnStarts: [0],
                rowIndices: [],
                diagonalSlots: [],
                dragCouplingSlots: [],
                rowPairSlots: [],
                symbolicFactorization: nil,
                portableFactorization: nil
            )
        }
        // Keys (column = min, row = max) bucketed per column, then sorted and deduplicated per column: the same ordered
        // key list as sorting the Set by (column, row). Consecutive identical rowDOFs lists add their keys once.
        var pairColumns: [Int] = []
        var pairRows: [Int] = []
        func addKey(_ first: Int, _ second: Int) {
            pairColumns.append(min(first, second))
            pairRows.append(max(first, second))
        }
        for dof in 0..<dofCount { addKey(dof, dof) }
        if includeDragCoupling {
            for base in stride(from: 0, to: dofCount, by: 2) { addKey(base, base + 1) }
        }
        var previousRow: [Int]? = nil
        for dofs in rowDOFs {
            if let previousRow, previousRow == dofs { continue }
            previousRow = dofs
            for first in dofs.indices {
                for second in 0...first { addKey(dofs[first], dofs[second]) }
            }
        }
        var bucketStarts = Array(repeating: 0, count: dofCount + 1)
        for column in pairColumns { bucketStarts[column + 1] += 1 }
        for column in 0..<dofCount { bucketStarts[column + 1] += bucketStarts[column] }
        var bucketFill = bucketStarts
        var bucketRows = Array(repeating: 0, count: pairRows.count)
        for index in pairColumns.indices {
            bucketRows[bucketFill[pairColumns[index]]] = pairRows[index]
            bucketFill[pairColumns[index]] += 1
        }
        var columnStarts = Array(repeating: 0, count: dofCount + 1)
        var rowIndices: [Int32] = []
        rowIndices.reserveCapacity(pairRows.count)
        for column in 0..<dofCount {
            columnStarts[column] = rowIndices.count
            let rows = bucketRows[bucketStarts[column]..<bucketStarts[column + 1]].sorted()
            var last = -1
            for row in rows where row != last {
                rowIndices.append(Int32(row))
                last = row
            }
        }
        columnStarts[dofCount] = rowIndices.count
        func slot(_ first: Int, _ second: Int) -> Int {
            let column = min(first, second)
            let row = Int32(max(first, second))
            var low = columnStarts[column]
            var high = columnStarts[column + 1]
            while low < high {
                let middle = (low + high) / 2
                if rowIndices[middle] < row { low = middle + 1 } else { high = middle }
            }
            precondition(low < columnStarts[column + 1] && rowIndices[low] == row, "pattern key missing")
            return low
        }
        let diagonalSlots = (0..<dofCount).map { slot($0, $0) }
        let dragCouplingSlots = includeDragCoupling
            ? stride(from: 0, to: dofCount, by: 2).map { slot($0, $0 + 1) }
            : []
        var rowPairSlots: [[Int]] = []
        rowPairSlots.reserveCapacity(rowDOFs.count)
        for (index, dofs) in rowDOFs.enumerated() {
            if index > 0 && rowDOFs[index - 1] == dofs {
                rowPairSlots.append(rowPairSlots[index - 1])
                continue
            }
            var slots: [Int] = []
            slots.reserveCapacity(dofs.count * (dofs.count + 1) / 2)
            for first in dofs.indices {
                for second in 0...first { slots.append(slot(dofs[first], dofs[second])) }
            }
            rowPairSlots.append(slots)
        }

        if backend == .portable {
            guard let portable = try? PortableSparseCholesky(dimension: dofCount, columnStarts: columnStarts, rowIndices: rowIndices) else {
                return nil
            }
            return GlobalSparsePattern(
                columnStarts: columnStarts,
                rowIndices: rowIndices,
                diagonalSlots: diagonalSlots,
                dragCouplingSlots: dragCouplingSlots,
                rowPairSlots: rowPairSlots,
                symbolicFactorization: nil,
                portableFactorization: portable
            )
        }
        var symbolicFactorization: SparseOpaqueSymbolicFactorization?
        var sparseInputSignature: SparseMatrixInputSignature?
        columnStarts.withUnsafeMutableBufferPointer { columnBuffer in
            rowIndices.withUnsafeMutableBufferPointer { rowBuffer in
                let attributes = SparseAttributes_t(
                    transpose: false,
                    triangle: SparseLowerTriangle,
                    kind: SparseSymmetric,
                    _reserved: 0,
                    _allocatedBySparse: false
                )
                let structure = SparseMatrixStructure(
                    rowCount: Int32(dofCount),
                    columnCount: Int32(dofCount),
                    columnStarts: columnBuffer.baseAddress!,
                    rowIndices: rowBuffer.baseAddress!,
                    attributes: attributes,
                    blockSize: 1
                )
                let factorizationType = SparseFactorizationCholesky
                sparseInputSignature = SparseMatrixInputSignature(structure: structure, factorizationType: factorizationType)
                symbolicFactorization = SparseFactor(factorizationType, structure)
            }
        }
        guard let symbolicFactorization else { return nil }
        if symbolicFactorization.status != SparseStatusOK {
            SparseCleanup(symbolicFactorization)
            return nil
        }
        return GlobalSparsePattern(
            columnStarts: columnStarts,
            rowIndices: rowIndices,
            diagonalSlots: diagonalSlots,
            dragCouplingSlots: dragCouplingSlots,
            rowPairSlots: rowPairSlots,
            symbolicFactorization: symbolicFactorization,
            portableFactorization: nil,
            sparseInputSignature: sparseInputSignature
        )
    }

    /// Internal arithmetic A/B: only K0 diagonal, drag and ordinary material rows are accumulated here.
    /// The cold reference retains Array subscript semantics; checked buffer writes keep the same ordered arithmetic.
    static func initialSparseBaseValues(system: GlobalEnergySystem, pattern: GlobalSparsePattern,
                                        buffered: Bool = false) -> [Double] {
        let count = system.baseGradient.count
        var values = Array(repeating: 0.0, count: pattern.rowIndices.count)
        if buffered {
            values.withUnsafeMutableBufferPointer { buffer in
                for dof in 0..<count {
                    let slot = pattern.diagonalSlots[dof]
                    precondition(buffer.indices.contains(slot), "Index out of range")
                    buffer[slot] += system.baseDiagonal[dof]
                }
                for index in pattern.dragCouplingSlots.indices {
                    let slot = pattern.dragCouplingSlots[index]
                    precondition(buffer.indices.contains(slot), "Index out of range")
                    buffer[slot] += system.dragOffDiagonal[index]
                }
                // Design 2.5: a drag xy entry needs the coupling slot; without it the block would be silently dropped.
                precondition(!pattern.dragCouplingSlots.isEmpty || system.dragOffDiagonal.allSatisfy { $0 == 0.0 },
                             "drag coupling entries without the K0 drag coupling slots")
                for row in system.rows {
                    let slots = pattern.rowPairSlots[row.patternIndex]
                    var pairIndex = 0
                    for first in row.jacobian.indices {
                        let a = row.jacobian[first]
                        for second in 0...first {
                            let b = row.jacobian[second]
                            let slot = slots[pairIndex]
                            precondition(buffer.indices.contains(slot), "Index out of range")
                            buffer[slot] += row.inverseCompliance * a.value * b.value
                            pairIndex += 1
                        }
                    }
                }
            }
        } else {
            for dof in 0..<count {
                values[pattern.diagonalSlots[dof]] += system.baseDiagonal[dof]
            }
            for index in pattern.dragCouplingSlots.indices {
                values[pattern.dragCouplingSlots[index]] += system.dragOffDiagonal[index]
            }
            // Design 2.5: a drag xy entry needs the coupling slot; without it the block would be silently dropped.
            precondition(!pattern.dragCouplingSlots.isEmpty || system.dragOffDiagonal.allSatisfy { $0 == 0.0 },
                         "drag coupling entries without the K0 drag coupling slots")
            for row in system.rows {
                let slots = pattern.rowPairSlots[row.patternIndex]
                var pairIndex = 0
                for first in row.jacobian.indices {
                    let a = row.jacobian[first]
                    for second in 0...first {
                        let b = row.jacobian[second]
                        values[slots[pairIndex]] += row.inverseCompliance * a.value * b.value
                        pairIndex += 1
                    }
                }
            }
        }
        return values
    }

    /// `residualCheck: false` skips the residual of the assembled system (a diagnostic only); residualNorm and
    /// relativeResidual are then NaN and the solution is unchanged.
    static func solveSparsePositiveDefinite(
        system: GlobalEnergySystem,
        pattern: inout GlobalSparsePattern,
        residualCheck: Bool = true,
        bufferedBaseValues: Bool = false,
        baseValuesObserver: ((Bool, Bool) -> Void)? = nil,
        numericSession: SparseNumericFactorSession? = nil,
        numericObserver: ((SparseNumericSessionEvent) -> Void)? = nil,
        numericSource: SparseNumericSolveSource = .direct
    ) -> SparseSolveResult? {
        solveSparsePositiveDefinite(system: system, pattern: &pattern, residualCheck: residualCheck, foldLocalCurvature: true,
            bufferedBaseValues: bufferedBaseValues, baseValuesObserver: baseValuesObserver,
            numericSession: numericSession, numericObserver: numericObserver, numericSource: numericSource)
    }

    private static func solveSparsePositiveDefinite(
        system: GlobalEnergySystem,
        pattern: inout GlobalSparsePattern,
        residualCheck: Bool,
        foldLocalCurvature: Bool,
        bufferedBaseValues: Bool,
        baseValuesObserver: ((Bool, Bool) -> Void)?,
        numericSession: SparseNumericFactorSession?,
        numericObserver: ((SparseNumericSessionEvent) -> Void)?,
        numericSource: SparseNumericSolveSource
    ) -> SparseSolveResult? {
        let count = system.baseGradient.count
        if count == 0 { return SparseSolveResult(solution: [], residualNorm: 0.0, relativeResidual: 0.0) }
        guard system.lowRankRows.allSatisfy({ row in
            row.firstDerivative.isFinite && (row.equalityResidual != nil
                || (row.secondDerivative > 0.0 && row.secondDerivative.isFinite))
        }) else { return nil }
        var values = initialSparseBaseValues(system: system, pattern: pattern, buffered: bufferedBaseValues)
        baseValuesObserver?(bufferedBaseValues, foldLocalCurvature)
        // Local contact curvature often uses slots already present in the material pattern.
        // Fold an entire ordinary row only when every lower-triangle entry exists. This changes
        // the representation of H, not its values or gradient, and leaves global/remote rows in Schur.
        func existingSlot(_ first: Int, _ second: Int) -> Int? {
            let column = min(first, second), row = Int32(max(first, second))
            var low = pattern.columnStarts[column], high = pattern.columnStarts[column + 1]
            while low < high {
                let middle = (low + high) / 2
                if pattern.rowIndices[middle] < row { low = middle + 1 } else { high = middle }
            }
            return low < pattern.columnStarts[column + 1] && pattern.rowIndices[low] == row ? low : nil
        }
        let unfoldedDiagonal = pattern.diagonalSlots.map { values[$0] }
        var remainingIndices: [Int] = []
        remainingIndices.reserveCapacity(system.lowRankRows.count)
        for (index, row) in system.lowRankRows.enumerated() {
            guard foldLocalCurvature, row.equalityResidual == nil else {
                remainingIndices.append(index)
                continue
            }
            var slots: [Int] = []
            var completeSupport = true
            for first in row.jacobian.indices {
                for second in 0...first {
                    if first != second && row.jacobian[first].dof == row.jacobian[second].dof {
                        completeSupport = false
                        break
                    }
                    if let slot = existingSlot(row.jacobian[first].dof, row.jacobian[second].dof) {
                        slots.append(slot)
                    } else { completeSupport = false; break }
                }
                if !completeSupport { break }
            }
            guard completeSupport else { remainingIndices.append(index); continue }
            // Even a successful factorization can be wrong if a huge rotated outer product
            // loses the relative accuracy of the original K0 pivots. Preserve such rows in the original Schur
            // representation in both diagnostic and normal solves; this is an arithmetic
            // eligibility check, not a contact stiffness clamp.
            guard row.jacobian.allSatisfy({ entry in
                let increment = row.secondDerivative * entry.value * entry.value
                if increment == 0.0 { return true }
                let diagonal = values[pattern.diagonalSlots[entry.dof]] + increment
                return diagonal.isFinite && diagonal.ulp <= sqrt(Double.ulpOfOne) * abs(unfoldedDiagonal[entry.dof])
            }) else { remainingIndices.append(index); continue }
            var pair = 0
            for first in row.jacobian.indices {
                for second in 0...first {
                    values[slots[pair]] += row.secondDerivative * row.jacobian[first].value * row.jacobian[second].value
                    pair += 1
                }
            }
        }
        let foldedRows = remainingIndices.count < system.lowRankRows.count
        if pattern.portableFactorization != nil {
            let portableSucceeded = pattern.portableFactorization!.factorize(values: values)
            numericObserver?(.init(backend: .portable, source: numericSource, operation: .portableFactor,
                reuseEnabled: false, retry: !foldLocalCurvature, status: portableSucceeded ? 0 : -1,
                numericInitialized: false, dimension: count, columnCount: 1 + remainingIndices.count))
            guard portableSucceeded else {
                // A very stiff rotated outer product can lose the small base pivots on assembly.
                // Retry once using the original algebraically equivalent Schur representation.
                return foldedRows ? solveSparsePositiveDefinite(system: system, pattern: &pattern,
                    residualCheck: residualCheck, foldLocalCurvature: false,
                    bufferedBaseValues: bufferedBaseValues, baseValuesObserver: baseValuesObserver,
                    numericSession: numericSession, numericObserver: numericObserver, numericSource: numericSource) : nil
            }
            let solvedColumns = [pattern.portableFactorization!.solve(system.gradient)]
                + pattern.portableFactorization!.solve(sparseRightHandSides: remainingIndices.map { index in
                    let row = system.lowRankRows[index]
                    return (indices: row.jacobian.map(\.dof), values: row.jacobian.map(\.value))
                })
            if !solvedColumns.allSatisfy({ $0.allSatisfy(\.isFinite) }) { return nil }
            return completeSchurSolve(system: system, solvedColumns: solvedColumns,
                remainingIndices: remainingIndices, residualCheck: residualCheck)
        }
        // All Schur columns share K0. Passing them as one column-major matrix avoids a sparse solve call per row.
        let columnCount = 1 + remainingIndices.count
        var rightHandSides = Array(repeating: 0.0, count: count * columnCount)
        rightHandSides.replaceSubrange(0..<count, with: system.gradient)
        for (column, index) in remainingIndices.enumerated() {
            let offset = (column + 1) * count
            for entry in system.lowRankRows[index].jacobian { rightHandSides[offset + entry.dof] += entry.value }
        }
        var solvedValues = Array(repeating: 0.0, count: rightHandSides.count)
        var factorizationSucceeded = false
        guard let symbolicFactorization = pattern.symbolicFactorization else { return nil }
        if let numericSession {
            let attributes = SparseAttributes_t(transpose: false, triangle: SparseLowerTriangle,
                kind: SparseSymmetric, _reserved: 0, _allocatedBySparse: false)
            factorizationSucceeded = numericSession.solve(pattern: pattern, dimension: count,
                attributes: attributes, blockSize: 1, values: values, rightHandSides: &rightHandSides,
                solvedValues: &solvedValues, columnCount: columnCount, source: numericSource,
                retry: !foldLocalCurvature, observer: numericObserver)
        } else {
            pattern.columnStarts.withUnsafeMutableBufferPointer { columnBuffer in
                pattern.rowIndices.withUnsafeMutableBufferPointer { rowBuffer in
                    values.withUnsafeMutableBufferPointer { valueBuffer in
                        let attributes = SparseAttributes_t(
                            transpose: false,
                            triangle: SparseLowerTriangle,
                            kind: SparseSymmetric,
                            _reserved: 0,
                            _allocatedBySparse: false
                        )
                        let structure = SparseMatrixStructure(
                            rowCount: Int32(count),
                            columnCount: Int32(count),
                            columnStarts: columnBuffer.baseAddress!,
                            rowIndices: rowBuffer.baseAddress!,
                            attributes: attributes,
                            blockSize: 1
                        )
                        let matrix = SparseMatrix_Double(structure: structure, data: valueBuffer.baseAddress!)
                        let factor = SparseFactor(symbolicFactorization, matrix)
                        factorizationSucceeded = factor.status == SparseStatusOK
                        if factorizationSucceeded {
                            rightHandSides.withUnsafeMutableBufferPointer { rhsBuffer in
                                solvedValues.withUnsafeMutableBufferPointer { solutionBuffer in
                                    let denseAttributes = SparseAttributes_t(
                                        transpose: false, triangle: SparseLowerTriangle, kind: SparseOrdinary,
                                        _reserved: 0, _allocatedBySparse: false
                                    )
                                    let rhsMatrix = DenseMatrix_Double(
                                        rowCount: Int32(count), columnCount: Int32(columnCount), columnStride: Int32(count),
                                        attributes: denseAttributes, data: rhsBuffer.baseAddress!
                                    )
                                    let solutionMatrix = DenseMatrix_Double(
                                        rowCount: Int32(count), columnCount: Int32(columnCount), columnStride: Int32(count),
                                        attributes: denseAttributes, data: solutionBuffer.baseAddress!
                                    )
                                    SparseSolve(factor, rhsMatrix, solutionMatrix)
                                }
                            }
                        }
                        numericObserver?(.init(source: numericSource, operation: .coldFactor, reuseEnabled: false,
                            retry: !foldLocalCurvature, status: Int(factor.status.rawValue),
                            numericInitialized: factor.numericFactorization != nil, dimension: count, columnCount: columnCount))
                        SparseCleanup(factor)
                    }
                }
            }
        }
        let solvedColumns = (0..<columnCount).map { column in
            Array(solvedValues[(column * count)..<((column + 1) * count)])
        }
        if !factorizationSucceeded {
            return foldedRows ? solveSparsePositiveDefinite(system: system, pattern: &pattern,
                residualCheck: residualCheck, foldLocalCurvature: false,
                    bufferedBaseValues: bufferedBaseValues, baseValuesObserver: baseValuesObserver,
                    numericSession: numericSession, numericObserver: numericObserver, numericSource: numericSource) : nil
        }
        if !solvedColumns.allSatisfy({ $0.allSatisfy(\.isFinite) }) { return nil }
        return completeSchurSolve(system: system, solvedColumns: solvedColumns,
                remainingIndices: remainingIndices, residualCheck: residualCheck)
    }

    /// Schur completion from the sparse base (including folded local curvature) applied to the full
    /// gradient and each remaining low-rank row. The residual below always uses the original full H.
    /// Near force balance, using the separated base force here subtracts large solutions to recover a tiny direction.
    /// The full-gradient form solves the same Hessian without that force-decomposition cancellation.
    private static func completeSchurSolve(system: GlobalEnergySystem, solvedColumns: [[Double]],
        remainingIndices: [Int], residualCheck: Bool) -> SparseSolveResult? {
        let count = system.baseGradient.count
        let z = solvedColumns[0]
        let inverseJacobians = Array(solvedColumns.dropFirst())
        var solution = z.map { -$0 }
        var multipliers = Array(repeating: 0.0, count: system.lowRankRows.count)
        if !remainingIndices.isEmpty {
            let lowRankCount = remainingIndices.count
            func rowDot(_ row: GlobalLowRankRow, _ vector: [Double]) -> Double {
                row.jacobian.reduce(0.0) { $0 + $1.value * vector[$1.dof] }
            }
            var smallMatrix = Array(
                repeating: Array(repeating: 0.0, count: lowRankCount),
                count: lowRankCount
            )
            var smallRightHandSide = Array(repeating: 0.0, count: lowRankCount)
            for row in 0..<lowRankCount {
                let lowRankRow = system.lowRankRows[remainingIndices[row]]
                for column in 0..<lowRankCount {
                    smallMatrix[row][column] = rowDot(lowRankRow, inverseJacobians[column])
                }
                if let residual = lowRankRow.equalityResidual {
                    smallRightHandSide[row] = residual - rowDot(lowRankRow, z)
                } else {
                    smallMatrix[row][row] += 1.0 / lowRankRow.secondDerivative
                    smallRightHandSide[row] = -rowDot(lowRankRow, z)
                }
            }
            let diagonal = smallMatrix.indices.map { smallMatrix[$0][$0] }
            guard diagonal.allSatisfy({ $0 > 0.0 && $0.isFinite }) else { return nil }
            let scales = diagonal.map { 1.0 / sqrt($0) }
            let scaledMatrix = smallMatrix.indices.map { row in
                smallMatrix[row].indices.map { column in
                    smallMatrix[row][column] * scales[row] * scales[column]
                }
            }
            let scaledRightHandSide = zip(smallRightHandSide, scales).map(*)
            guard let scaledSolution = solveDensePositiveDefinite(
                matrix: scaledMatrix,
                rightHandSide: scaledRightHandSide
            ) else { return nil }
            let lambda = zip(scales, scaledSolution).map(*)
            for row in 0..<lowRankCount {
                multipliers[remainingIndices[row]] = lambda[row]
                for dof in 0..<count {
                    solution[dof] -= inverseJacobians[row][dof] * lambda[row]
                }
            }
        }

        if !residualCheck { return SparseSolveResult(solution: solution, residualNorm: .nan, relativeResidual: .nan) }
        var product = zip(system.baseDiagonal, solution).map(*)
        for index in system.dragOffDiagonal.indices {
            let base = 2 * index
            let coupling = system.dragOffDiagonal[index]
            product[base] += coupling * solution[base + 1]
            product[base + 1] += coupling * solution[base]
        }
        for row in system.rows {
            let projection = row.jacobian.reduce(0.0) { $0 + $1.value * solution[$1.dof] }
            let scale = row.inverseCompliance * projection
            for entry in row.jacobian { product[entry.dof] += scale * entry.value }
        }
        for (index, row) in system.lowRankRows.enumerated() {
            if row.equalityResidual != nil {
                for entry in row.jacobian { product[entry.dof] += multipliers[index] * entry.value }
                continue
            }
            let projection = row.jacobian.reduce(0.0) { $0 + $1.value * solution[$1.dof] }
            let scale = row.secondDerivative * projection
            for entry in row.jacobian { product[entry.dof] += scale * entry.value }
        }
        let rightHandSide = system.gradient.map { -$0 }
        var residualSquared = 0.0
        var rhsSquared = 0.0
        for dof in 0..<count {
            let residual = product[dof] - rightHandSide[dof]
            residualSquared += residual * residual
            rhsSquared += rightHandSide[dof] * rightHandSide[dof]
        }
        for row in system.lowRankRows where row.equalityResidual != nil {
            let residual = row.jacobian.reduce(row.equalityResidual!) { $0 + $1.value * solution[$1.dof] }
            residualSquared += residual * residual
        }
        let residualNorm = sqrt(residualSquared)
        let relative = rhsSquared > 0.0 ? residualNorm / sqrt(rhsSquared) : residualNorm
        return SparseSolveResult(solution: solution, residualNorm: residualNorm, relativeResidual: relative)
    }

    private static func solveDensePositiveDefinite(
        matrix: [[Double]],
        rightHandSide: [Double]
    ) -> [Double]? {
        let count = rightHandSide.count
        guard count > 0, matrix.count == count, matrix.allSatisfy({ $0.count == count }) else { return nil }
        guard var dimension = __CLPK_integer(exactly: count) else { return nil }
        // Factor the same scaled Schur matrix, using the same lower triangle as the scalar Cholesky.
        // Hundreds of contact/friction rows make its cubic Swift loop dominate a pressed balloon's step.
        var factor = Array(repeating: 0.0, count: count * count)
        for column in 0..<count {
            for row in column..<count { factor[column * count + row] = matrix[row][column] }
        }
        var triangle: Int8 = 76 // LAPACK 'L': column-major lower triangle.
        var leadingDimension = dimension
        var info: __CLPK_integer = 0
        factor.withUnsafeMutableBufferPointer { buffer in
            _ = dpotrf_(&triangle, &dimension, buffer.baseAddress!, &leadingDimension, &info)
        }
        guard info == 0, (0..<count).allSatisfy({
            let diagonal = factor[$0 * count + $0]
            return diagonal > 0.0 && diagonal.isFinite
        }) else { return nil }
        var solution = rightHandSide
        var rightHandSideCount: __CLPK_integer = 1
        var solutionLeadingDimension = dimension
        factor.withUnsafeMutableBufferPointer { factorBuffer in
            solution.withUnsafeMutableBufferPointer { solutionBuffer in
                _ = dpotrs_(&triangle, &dimension, &rightHandSideCount, factorBuffer.baseAddress!,
                            &leadingDimension, solutionBuffer.baseAddress!, &solutionLeadingDimension, &info)
            }
        }
        guard info == 0 else { return nil }
        return solution.allSatisfy(\.isFinite) ? solution : nil
    }

    static func cpuSeconds(since started: clock_t) -> Double {
        Double(clock() - started) / Double(CLOCKS_PER_SEC)
    }

    private func makeGlobalMaterialResult(
        failure: KernelFailure?,
        stopReason: GlobalMaterialStopReason,
        outerDiagnostics: [GlobalMaterialOuterDiagnostic],
        started: TimeInterval
    ) -> GlobalMaterialStepResult {
        GlobalMaterialStepResult(
            positions: state.positions,
            velocities: state.velocities,
            failure: failure,
            stopReason: stopReason,
            diagnostics: diagnostics(ground: nil, substepsCompleted: completedSubsteps, iterations: lastIterations),
            outerDiagnostics: outerDiagnostics,
            solverAreaPressureAvailable: false,
            elapsedSeconds: Date().timeIntervalSinceReferenceDate - started
        )
    }

    private static func validateInput(state: ParticleState, reference: ReferenceShape, parameters: KernelParameters) throws {
        let count = state.positions.count
        guard count > 0, state.velocities.count == count, state.inverseMasses.count == count, reference.restPositions.count == count else {
            throw KernelInputError.inconsistentParticleArrays
        }
        guard state.positions.allSatisfy(\.isFinite), state.velocities.allSatisfy(\.isFinite), reference.restPositions.allSatisfy(\.isFinite), state.inverseMasses.allSatisfy({ $0.isFinite && $0 >= 0.0 }) else {
            throw KernelInputError.invalidParticleValue
        }
        let fillAreas = [reference.fillCurve.deflatedArea, reference.fillCurve.normalArea, reference.fillCurve.maxArea]
        guard fillAreas.allSatisfy({ $0.isFinite && $0 >= 0.0 }), fillAreas[0] <= fillAreas[1], fillAreas[1] <= fillAreas[2] else {
            throw KernelInputError.invalidReference
        }
        guard parameters.areaCompliance > 0.0, parameters.areaCompliance.isFinite, parameters.dampingRate >= 0.0, parameters.dampingRate.isFinite, parameters.geometryTolerance > 0.0, parameters.geometryTolerance.isFinite, parameters.airDragCoefficient >= 0.0, parameters.airDragCoefficient.isFinite, parameters.materialRelaxationTime >= 0.0, parameters.materialRelaxationTime.isFinite, parameters.boundaryDragIsValid else {
            throw KernelInputError.invalidParameters
        }
        if !reference.rings.isEmpty && reference.rings.filter({ $0.role == .outer }).count != 1 {
            throw KernelInputError.invalidRing
        }
        for ring in reference.rings {
            guard ring.indices.count >= 3, Set(ring.indices).count == ring.indices.count, ring.indices.allSatisfy({ (0..<count).contains($0) }), abs(Geometry.signedArea(positions: reference.restPositions, indices: ring.indices)) > parameters.geometryTolerance else {
                throw KernelInputError.invalidRing
            }
        }
        for constraint in reference.distanceConstraints {
            guard (0..<count).contains(constraint.i), (0..<count).contains(constraint.j), constraint.i != constraint.j, constraint.restLength > 0.0, constraint.restLength.isFinite, constraint.extensionalRigidityEA > 0.0, constraint.extensionalRigidityEA.isFinite else {
                throw KernelInputError.invalidConstraint
            }
        }
        for constraint in reference.angleConstraints {
            guard (0..<count).contains(constraint.previous), (0..<count).contains(constraint.center), (0..<count).contains(constraint.next), Set([constraint.previous, constraint.center, constraint.next]).count == 3, constraint.referenceAngle.isFinite, constraint.dualLength > 0.0, constraint.dualLength.isFinite, constraint.bendingRigidity > 0.0, constraint.bendingRigidity.isFinite else {
                throw KernelInputError.invalidConstraint
            }
        }
        for constraint in reference.triangleConstraints {
            guard (0..<count).contains(constraint.i0), (0..<count).contains(constraint.i1), (0..<count).contains(constraint.i2), constraint.referenceArea > 0.0, constraint.referenceArea.isFinite, constraint.shearModulusMu2D > 0.0, constraint.shearModulusMu2D.isFinite else {
                throw KernelInputError.invalidConstraint
            }
        }
        for constraint in reference.triangleAreaConstraints {
            guard (0..<count).contains(constraint.i0), (0..<count).contains(constraint.i1), (0..<count).contains(constraint.i2) else {
                throw KernelInputError.invalidConstraint
            }
        }
        if !reference.triangleAreaConstraints.isEmpty {
            let sums = reference.triangleAreaConstraints.reduce(into: [0.0, 0.0, 0.0]) { partial, constraint in
                partial[0] += constraint.deflatedArea
                partial[1] += constraint.normalArea
                partial[2] += constraint.maxArea
            }
            for index in 0..<3 {
                let tolerance = max(1e-12, abs(fillAreas[index]) * 1e-10)
                guard abs(sums[index] - fillAreas[index]) <= tolerance else { throw KernelInputError.invalidReference }
            }
        }
        if let geometry = reference.inflationReferenceGeometry {
            let states = [geometry.deflatedPositions, geometry.normalPositions, geometry.maxPositions]
            guard states.allSatisfy({ $0.count == count && $0.allSatisfy(\.isFinite) }) else {
                throw KernelInputError.invalidReference
            }
            var triangles: [[Int]] = []
            var seen: Set<MaterialTriangleKey> = []
            for constraint in reference.triangleConstraints {
                let indices = [constraint.i0, constraint.i1, constraint.i2]
                if seen.insert(MaterialTriangleKey(indices)).inserted { triangles.append(indices) }
            }
            for constraint in reference.triangleAreaConstraints {
                let indices = [constraint.i0, constraint.i1, constraint.i2]
                if seen.insert(MaterialTriangleKey(indices)).inserted { triangles.append(indices) }
            }
            for indices in triangles {
                let normalDeterminant = 2.0 * Geometry.signedArea(positions: geometry.normalPositions, indices: indices)
                guard normalDeterminant != 0.0 else { throw KernelInputError.invalidReference }
                let orientationSign = normalDeterminant > 0.0 ? 1.0 : -1.0
                guard Self.referenceSegmentStaysPositive(
                    from: geometry.deflatedPositions,
                    to: geometry.normalPositions,
                    indices: indices,
                    orientationSign: orientationSign
                ), Self.referenceSegmentStaysPositive(
                    from: geometry.normalPositions,
                    to: geometry.maxPositions,
                    indices: indices,
                    orientationSign: orientationSign
                ) else {
                    throw KernelInputError.invalidReference
                }
            }
        }
        if let neck = reference.neck {
            let neckIndices = [neck.root.left, neck.root.right, neck.tip.left, neck.tip.right] + neck.knotPairs.flatMap { [$0.first, $0.second] }
            guard neckIndices.allSatisfy({ (0..<count).contains($0) }) else { throw KernelInputError.invalidNeck }
        }
    }

    private static func referenceSegmentStaysPositive(
        from: [Vec2],
        to: [Vec2],
        indices: [Int],
        orientationSign: Double
    ) -> Bool {
        let edge1 = from[indices[1]] - from[indices[0]]
        let edge2 = from[indices[2]] - from[indices[0]]
        let delta0 = to[indices[0]] - from[indices[0]]
        let delta1 = to[indices[1]] - from[indices[1]]
        let delta2 = to[indices[2]] - from[indices[2]]
        let deltaEdge1 = delta1 - delta0
        let deltaEdge2 = delta2 - delta0
        let a = orientationSign * Vec2.cross(edge1, edge2)
        let b = orientationSign * (Vec2.cross(deltaEdge1, edge2) + Vec2.cross(edge1, deltaEdge2))
        let c = orientationSign * Vec2.cross(deltaEdge1, deltaEdge2)
        var minimum = min(a, a + b + c)
        if c > 0.0 {
            let vertex = -b / (2.0 * c)
            if vertex > 0.0 && vertex < 1.0 {
                minimum = min(minimum, a + b * vertex + c * vertex * vertex)
            }
        }
        return minimum > 0.0
    }

    mutating func updateActiveInflationReference(mode: GlobalMaterialInflationReferenceMode = .sharedGeometry) {
        #if BALLOON_PRODUCT_LOCAL_FILL
        let usingLocal = localInflationTriangleMetrics != nil && localInflationTriangleAreas != nil
        if let metrics = localInflationTriangleMetrics, let areas = localInflationTriangleAreas {
            activeShapeMetrics = metrics
            activeAreaGoals = areas
        }
        #else
        let usingLocal = false
        #endif
        if !usingLocal {
            if let geometry = reference.inflationReferenceGeometry {
                let raw = localInflationReferencePositions ?? geometry.positions(at: fill)
                let material = geometry.materialPositions(from: raw, at: fill, rings: reference.rings, mode: mode)
                activeShapeMetrics = reference.triangleConstraints.map { $0.metric(referencePositions: material) }
                activeAreaGoals = reference.triangleAreaConstraints.map { $0.evaluate(positions: raw).signedArea }
            } else {
                activeShapeMetrics = reference.triangleConstraints.map {
                    TriangleShapeMetric(inv00: $0.inv00, inv01: $0.inv01, inv10: $0.inv10, inv11: $0.inv11, referenceArea: $0.referenceArea)
                }
                activeAreaGoals = reference.triangleAreaConstraints.map { $0.goal(at: fill) }
            }
        }
        if let gasGoal = softnessGasAreaGoal {
            let baseArea = activeAreaGoals.reduce(0.0, +)
            if baseArea > 0.0 {
                activeAreaGoals = activeAreaGoals.map { $0 * gasGoal / baseArea }
            }
        }
        guard softnessFrozenMix > 0.0, let snapshot = softnessSnapshot else { return }
        let rho = softnessFrozenMix
        activeShapeMetrics = zip(activeShapeMetrics, reference.triangleConstraints).map { metric, constraint in
            let frozen = constraint.metric(referencePositions: snapshot)
            return TriangleShapeMetric(
                inv00: (1.0 - rho) * metric.inv00 + rho * frozen.inv00,
                inv01: (1.0 - rho) * metric.inv01 + rho * frozen.inv01,
                inv10: (1.0 - rho) * metric.inv10 + rho * frozen.inv10,
                inv11: (1.0 - rho) * metric.inv11 + rho * frozen.inv11,
                referenceArea: (1.0 - rho) * metric.referenceArea + rho * frozen.referenceArea
            )
        }
        activeAreaGoals = zip(activeAreaGoals, reference.triangleAreaConstraints).map { goal, constraint in
            (1.0 - rho) * goal + rho * constraint.evaluate(positions: snapshot).signedArea
        }
    }

    private static func makeSelfContactPairs(rings: [Ring]) -> [SelfContactPair] {
        var vertices: [Int] = []
        var seenVertices: Set<Int> = []
        var edges: [(Int, Int)] = []
        var seenEdges: Set<SelfContactEdgeKey> = []
        for ring in rings where ring.indices.count >= 2 {
            for vertex in ring.indices where seenVertices.insert(vertex).inserted { vertices.append(vertex) }
            for edge in ring.indices.indices {
                let edge0 = ring.indices[edge]
                let edge1 = ring.indices[(edge + 1) % ring.indices.count]
                if seenEdges.insert(SelfContactEdgeKey(edge0, edge1)).inserted { edges.append((edge0, edge1)) }
            }
        }
        var pairs: [SelfContactPair] = []
        pairs.reserveCapacity(vertices.count * edges.count)
        for vertex in vertices {
            for (edge0, edge1) in edges where vertex != edge0 && vertex != edge1 {
                pairs.append(SelfContactPair(vertex: vertex, edge0: edge0, edge1: edge1))
            }
        }
        return pairs
    }

    private static func makeMaterialTopology(reference: ReferenceShape, particleCount: Int) -> (triangles: [MaterialTriangle], incident: [[Int]]) {
        var triangles: [MaterialTriangle] = []
        var indicesByKey: [MaterialTriangleKey: Int] = [:]

        func add(indices: [Int], minimumArea: Double) {
            let key = MaterialTriangleKey(indices)
            if let existing = indicesByKey[key] {
                triangles[existing].minimumOrientedArea = max(triangles[existing].minimumOrientedArea, minimumArea)
                return
            }
            let signedReferenceArea = Geometry.signedArea(positions: reference.restPositions, indices: indices)
            let triangle = MaterialTriangle(
                indices: indices,
                orientationSign: signedReferenceArea >= 0.0 ? 1.0 : -1.0,
                minimumOrientedArea: minimumArea
            )
            indicesByKey[key] = triangles.count
            triangles.append(triangle)
        }

        for constraint in reference.triangleConstraints {
            add(
                indices: [constraint.i0, constraint.i1, constraint.i2],
                minimumArea: constraint.referenceArea * TriangleShapeConstraint.minimumDeterminantF
            )
        }
        for constraint in reference.triangleAreaConstraints {
            add(
                indices: [constraint.i0, constraint.i1, constraint.i2],
                minimumArea: TriangleAreaConstraint.minimumTargetArea
            )
        }

        var incident = Array(repeating: [Int](), count: particleCount)
        for triangleIndex in triangles.indices {
            for vertex in triangles[triangleIndex].indices {
                incident[vertex].append(triangleIndex)
            }
        }
        return (triangles, incident)
    }

    private static func unionIncident(_ vertices: [Int], incident: [[Int]]) -> [Int] {
        var values: [Int] = []
        var seen: Set<Int> = []
        for vertex in vertices {
            for triangle in incident[vertex] where seen.insert(triangle).inserted {
                values.append(triangle)
            }
        }
        return values
    }

    private mutating func recordFeasibilityScale(_ scale: Double) {
        if scale < 1.0 {
            feasibilityLimitedUpdateCount += 1
            minimumFeasibilityStepScale = min(minimumFeasibilityStepScale, scale)
        }
    }

    private func feasiblePredictionScale(displacements: [Vec2]) -> Double {
        feasiblePredictionScale(positions: state.positions, displacements: displacements)
    }

    func feasiblePredictionScale(positions: [Vec2], displacements: [Vec2]) -> Double {
        limitingFeasiblePrediction(positions: positions, displacements: displacements).scale
    }

    /// Same minimum as `feasiblePredictionScale`, plus the first material triangle that attains it.
    func limitingFeasiblePrediction(positions: [Vec2], displacements: [Vec2]) -> (scale: Double, triangle: Int) {
        var scale = 1.0
        var triangleIndex = -1
        for (index, triangle) in materialTriangles.enumerated() {
            let i0 = triangle.indices[0], i1 = triangle.indices[1], i2 = triangle.indices[2]
            let local = FeasibleAreaStep.scale(
                p0: positions[i0], p1: positions[i1], p2: positions[i2],
                d0: displacements[i0], d1: displacements[i1], d2: displacements[i2],
                orientationSign: triangle.orientationSign,
                minimumOrientedArea: triangle.minimumOrientedArea
            )
            if local < scale {
                scale = local
                triangleIndex = index
            }
        }
        return (scale, triangleIndex)
    }

    private func feasibleConstraintScale(movedIndices: [Int], displacements: [Vec2], affectedTriangles: [Int]) -> Double {
        var scale = 1.0
        for triangleIndex in affectedTriangles {
            let triangle = materialTriangles[triangleIndex]
            let points = triangle.indices.map { state.positions[$0] }
            let deltas = triangle.indices.map { vertex -> Vec2 in
                for local in movedIndices.indices where movedIndices[local] == vertex {
                    return displacements[local]
                }
                return .zero
            }
            scale = min(scale, FeasibleAreaStep.scale(
                positions: points,
                displacements: deltas,
                orientationSign: triangle.orientationSign,
                minimumOrientedArea: triangle.minimumOrientedArea
            ))
        }
        return scale
    }

    private mutating func solveDistances(h: Double, lambdas: inout [Double]) {
        for index in reference.distanceConstraints.indices {
            let constraint = reference.distanceConstraints[index]
            let delta = state.positions[constraint.i] - state.positions[constraint.j]
            let length = delta.length
            if length <= parameters.geometryTolerance { continue }
            let gradient = delta / length
            let weightI = state.inverseMasses[constraint.i]
            let weightJ = state.inverseMasses[constraint.j]
            let alphaTilde = constraint.compliance / (h * h)
            let denominator = weightI + weightJ + alphaTilde
            if denominator <= 0.0 { continue }
            let c = length - constraint.restLength
            let oldLambda = lambdas[index]
            let rawDeltaLambda = (-c - alphaTilde * oldLambda) / denominator
            let newLambda: Double
            switch constraint.region {
            case .membrane, .neck:
                newLambda = min(0.0, oldLambda + rawDeltaLambda)
            case .knot:
                newLambda = oldLambda + rawDeltaLambda
            }
            let appliedDeltaLambda = newLambda - oldLambda
            let movedIndices = [constraint.i, constraint.j]
            let displacements = [
                gradient * (weightI * appliedDeltaLambda),
                -gradient * (weightJ * appliedDeltaLambda),
            ]
            let scale = feasibleConstraintScale(movedIndices: movedIndices, displacements: displacements, affectedTriangles: distanceAffectedTriangles[index])
            recordFeasibilityScale(scale)
            lambdas[index] = oldLambda + appliedDeltaLambda * scale
            state.positions[constraint.i] += displacements[0] * scale
            state.positions[constraint.j] += displacements[1] * scale
        }
    }

    private mutating func solveAngles(h: Double, lambdas: inout [Double]) {
        let normalizedFill = min(max(fill / 0.5, 0.0), 1.0)
        let stiffnessScale = normalizedFill * normalizedFill * (3.0 - 2.0 * normalizedFill)
        if stiffnessScale == 0.0 { return }
        for index in reference.angleConstraints.indices {
            let constraint = reference.angleConstraints[index]
            let a = state.positions[constraint.previous] - state.positions[constraint.center]
            let b = state.positions[constraint.next] - state.positions[constraint.center]
            let a2 = a.lengthSquared
            let b2 = b.lengthSquared
            if a2 <= parameters.geometryTolerance * parameters.geometryTolerance || b2 <= parameters.geometryTolerance * parameters.geometryTolerance { continue }

            let gradientPrevious = -(a.perpendicularCCW / a2)
            let gradientNext = b.perpendicularCCW / b2
            let gradientCenter = -(gradientPrevious + gradientNext)
            let gradients = [gradientPrevious, gradientCenter, gradientNext]
            let indices = [constraint.previous, constraint.center, constraint.next]
            var weightedNorm = 0.0
            for local in 0..<3 {
                weightedNorm += state.inverseMasses[indices[local]] * gradients[local].lengthSquared
            }
            let alphaTilde = constraint.compliance / stiffnessScale / (h * h)
            let denominator = weightedNorm + alphaTilde
            if denominator <= 0.0 { continue }
            let current = Vec2.signedAngle(from: a, to: b)
            let c = Self.shortestAngleDifference(current - constraint.referenceAngle)
            let deltaLambda = (-c - alphaTilde * lambdas[index]) / denominator
            let displacements = (0..<3).map { gradients[$0] * (state.inverseMasses[indices[$0]] * deltaLambda) }
            let scale = feasibleConstraintScale(movedIndices: indices, displacements: displacements, affectedTriangles: angleAffectedTriangles[index])
            recordFeasibilityScale(scale)
            lambdas[index] += deltaLambda * scale
            for local in 0..<3 { state.positions[indices[local]] += displacements[local] * scale }
        }
    }

    private mutating func solveTriangleShapes(h: Double, lambdas: inout [Vec2]) {
        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let metric = activeShapeMetrics[index]
            let compliance = 1.0 / (constraint.shearModulusMu2D * metric.referenceArea)
            let alphaTilde = compliance / (h * h)
            var evaluation = constraint.evaluate(positions: state.positions, metric: metric)
            solveTriangleRow(
                constraint: constraint,
                c: evaluation.c1,
                gradients: evaluation.gradientsC1,
                alphaTilde: alphaTilde,
                affectedTriangles: shapeAffectedTriangles[index],
                lambda: &lambdas[index].x
            )
            evaluation = constraint.evaluate(positions: state.positions, metric: metric)
            solveTriangleRow(
                constraint: constraint,
                c: evaluation.c2,
                gradients: evaluation.gradientsC2,
                alphaTilde: alphaTilde,
                affectedTriangles: shapeAffectedTriangles[index],
                lambda: &lambdas[index].y
            )
        }
    }

    private mutating func solveTriangleRow(
        constraint: TriangleShapeConstraint,
        c: Double,
        gradients: TriangleShapeGradients,
        alphaTilde: Double,
        affectedTriangles: [Int],
        lambda: inout Double
    ) {
        let indices = [constraint.i0, constraint.i1, constraint.i2]
        var weightedNorm = 0.0
        for local in 0..<3 {
            weightedNorm += state.inverseMasses[indices[local]] * gradients[local].lengthSquared
        }
        let denominator = weightedNorm + alphaTilde
        if denominator <= 0.0 { return }
        let deltaLambda = (-c - alphaTilde * lambda) / denominator
        let displacements = (0..<3).map { gradients[$0] * (state.inverseMasses[indices[$0]] * deltaLambda) }
        let scale = feasibleConstraintScale(movedIndices: indices, displacements: displacements, affectedTriangles: affectedTriangles)
        recordFeasibilityScale(scale)
        lambda += deltaLambda * scale
        for local in 0..<3 { state.positions[indices[local]] += displacements[local] * scale }
    }

    private mutating func solveTriangleAreas(h: Double, lambdas: inout [Double]) {
        if normalTriangleAreaSum <= 0.0 { return }
        for index in reference.triangleAreaConstraints.indices {
            let constraint = reference.triangleAreaConstraints[index]
            let evaluation = constraint.evaluate(positions: state.positions)
            let indices = [constraint.i0, constraint.i1, constraint.i2]
            var weightedNorm = 0.0
            for local in 0..<3 {
                weightedNorm += state.inverseMasses[indices[local]] * evaluation.gradients[local].lengthSquared
            }
            let weight = constraint.normalArea / normalTriangleAreaSum
            let alphaTilde = parameters.areaCompliance * weight / (h * h)
            let denominator = weightedNorm + alphaTilde
            if denominator <= 0.0 { continue }
            let c = evaluation.signedArea - activeAreaGoals[index]
            let deltaLambda = (-c - alphaTilde * lambdas[index]) / denominator
            let displacements = (0..<3).map { evaluation.gradients[$0] * (state.inverseMasses[indices[$0]] * deltaLambda) }
            let scale = feasibleConstraintScale(movedIndices: indices, displacements: displacements, affectedTriangles: areaAffectedTriangles[index])
            recordFeasibilityScale(scale)
            lambdas[index] += deltaLambda * scale
            for local in 0..<3 { state.positions[indices[local]] += displacements[local] * scale }
        }
    }

    private mutating func solveGrab(h: Double, lambda: inout Vec2) {
        guard let grab else { return }
        let weight = state.inverseMasses[grab.vertex]
        if weight <= 0.0 { return }
        let alphaTilde = grab.compliance / (h * h)
        let denominator = weight + alphaTilde
        let c = state.positions[grab.vertex] - grab.target
        let deltaLambda = Vec2(
            x: (-c.x - alphaTilde * lambda.x) / denominator,
            y: (-c.y - alphaTilde * lambda.y) / denominator
        )
        let displacement = deltaLambda * weight
        let scale = feasibleConstraintScale(
            movedIndices: [grab.vertex],
            displacements: [displacement],
            affectedTriangles: incidentMaterialTriangles[grab.vertex]
        )
        recordFeasibilityScale(scale)
        lambda += deltaLambda * scale
        state.positions[grab.vertex] += displacement * scale
    }

    private mutating func solveGround(_ ground: Ground, h: Double, lambdas: inout [Double]) {
        for index in state.positions.indices {
            let weight = state.inverseMasses[index]
            if weight <= 0.0 { continue }
            let c = state.positions[index].y - ground.y
            if c >= 0.0 && lambdas[index] == 0.0 { continue }
            let deltaLambda = -c / weight
            let newLambda = max(0.0, lambdas[index] + deltaLambda)
            let applied = newLambda - lambdas[index]
            let displacement = Vec2(x: 0.0, y: weight * applied)
            let scale = feasibleConstraintScale(
                movedIndices: [index],
                displacements: [displacement],
                affectedTriangles: incidentMaterialTriangles[index]
            )
            recordFeasibilityScale(scale)
            lambdas[index] += applied * scale
            state.positions[index] += displacement * scale
        }
    }

    private func orientedNetAreaAndGradients(positions: [Vec2], gradients: inout [Vec2]) -> Double {
        var netArea = 0.0
        for ringIndex in reference.rings.indices {
            let ring = reference.rings[ringIndex]
            let roleSign = ring.role == .outer ? 1.0 : -1.0
            let weight = roleSign * ringOrientationSigns[ringIndex]
            netArea += weight * Geometry.signedArea(positions: positions, indices: ring.indices)
            for offset in ring.indices.indices {
                let previous = positions[ring.indices[(offset + ring.indices.count - 1) % ring.indices.count]]
                let next = positions[ring.indices[(offset + 1) % ring.indices.count]]
                let gradient = Vec2(x: 0.5 * (next.y - previous.y), y: 0.5 * (previous.x - next.x)) * weight
                gradients[ring.indices[offset]] += gradient
            }
        }
        return netArea
    }

    private func orientedNetArea(positions: [Vec2]) -> Double {
        var unused = Array(repeating: Vec2.zero, count: positions.count)
        return orientedNetAreaAndGradients(positions: positions, gradients: &unused)
    }

    private func diagnostics(ground: Ground?, substepsCompleted: Int, iterations: Int) -> KernelDiagnostics {
        let actualArea = reference.rings.isEmpty ? 0.0 : orientedNetArea(positions: state.positions)
        let residual = actualArea - areaGoal
        let constitutivePressure = reference.triangleAreaConstraints.isEmpty ? 0.0 : -residual / parameters.areaCompliance
        var solverPressure = 0.0
        if normalTriangleAreaSum > 0.0 && lastAreaLambdas.count == reference.triangleAreaConstraints.count {
            for index in reference.triangleAreaConstraints.indices {
                let weight = reference.triangleAreaConstraints[index].normalArea / normalTriangleAreaSum
                solverPressure += weight * lastAreaLambdas[index] / (lastSubstepDuration * lastSubstepDuration)
            }
        }
        var maxStrain = 0.0
        for constraint in reference.distanceConstraints {
            let length = (state.positions[constraint.i] - state.positions[constraint.j]).length
            maxStrain = max(maxStrain, abs(length / constraint.restLength - 1.0))
        }
        let finite = state.positions.allSatisfy(\.isFinite) && state.velocities.allSatisfy(\.isFinite)
        let orientationValid = ringOrientationsAreValid(positions: state.positions)
        return KernelDiagnostics(
            actualNetArea: actualArea,
            areaGoal: areaGoal,
            areaResidual: residual,
            constitutivePressure2D: constitutivePressure,
            solverAreaPressure: solverPressure,
            neck: reference.neck?.measure(in: state.positions),
            maxEdgeStrain: maxStrain,
            maxGroundPenetration: ground.map(maxGroundPenetration) ?? 0.0,
            isFinite: finite,
            ringOrientationValid: orientationValid,
            topologyValid: finite && topologyIsValid(positions: state.positions, checkOrientation: true),
            distanceConstraintMultipliers: lastDistanceLambdas,
            triangleConstraintMultipliers: lastTriangleLambdas,
            triangleAreaConstraintMultipliers: lastAreaLambdas,
            feasibilityLimitedUpdateCount: feasibilityLimitedUpdateCount,
            minimumFeasibilityStepScale: minimumFeasibilityStepScale,
            substepsCompleted: substepsCompleted,
            iterationsPerSubstep: iterations
        )
    }

    private func makeResult(failure: KernelFailure?, ground: Ground?, started: TimeInterval) -> StepResult {
        StepResult(
            positions: state.positions,
            velocities: state.velocities,
            failure: failure,
            diagnostics: diagnostics(ground: ground, substepsCompleted: completedSubsteps, iterations: lastIterations),
            elapsedSeconds: Date().timeIntervalSinceReferenceDate - started
        )
    }

    private func maxGroundPenetration(_ ground: Ground) -> Double {
        state.positions.reduce(0.0) { max($0, ground.y - $1.y) }
    }

    private func ringOrientationsAreValid(positions: [Vec2]) -> Bool {
        for ringIndex in reference.rings.indices {
            let signed = Geometry.signedArea(positions: positions, indices: reference.rings[ringIndex].indices)
            if signed * ringOrientationSigns[ringIndex] <= parameters.geometryTolerance { return false }
        }
        return true
    }

    func topologyIsValid(positions: [Vec2], checkOrientation: Bool) -> Bool {
        if !positions.allSatisfy(\.isFinite) { return false }
        if !materialConstraintsAreGeometricallyValid(positions: positions) { return false }
        if !triangleShapesAreOrientationValid(positions: positions) { return false }
        if checkOrientation && !ringOrientationsAreValid(positions: positions) { return false }

        for ring in reference.rings {
            let count = ring.indices.count
            for offset in 0..<count {
                let a = positions[ring.indices[offset]]
                let b = positions[ring.indices[(offset + 1) % count]]
                if (b - a).length <= parameters.geometryTolerance { return false }
            }
            if Self.ringSelfIntersects(ring, positions: positions) { return false }
        }

        for first in reference.rings.indices {
            for second in reference.rings.indices where second > first {
                if Self.ringsIntersect(reference.rings[first], reference.rings[second], positions: positions) { return false }
                if reference.rings[first].role == .hole && reference.rings[second].role == .hole {
                    if Self.pointInPolygon(positions[reference.rings[first].indices[0]], ring: reference.rings[second], positions: positions) || Self.pointInPolygon(positions[reference.rings[second].indices[0]], ring: reference.rings[first], positions: positions) { return false }
                }
            }
        }

        guard let outer = reference.rings.first(where: { $0.role == .outer }) else {
            return reference.rings.isEmpty
        }
        for hole in reference.rings where hole.role == .hole {
            if !Self.pointInPolygon(positions[hole.indices[0]], ring: outer, positions: positions) { return false }
        }
        return true
    }

    private func triangleShapesAreOrientationValid(positions: [Vec2]) -> Bool {
        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            if constraint.evaluate(positions: positions, metric: activeShapeMetrics[index]).determinantF <= TriangleShapeConstraint.minimumDeterminantF { return false }
        }
        for constraint in reference.triangleAreaConstraints {
            if constraint.evaluate(positions: positions).signedArea <= TriangleAreaConstraint.minimumTargetArea { return false }
        }
        return true
    }

    private func materialConstraintsAreGeometricallyValid(positions: [Vec2]) -> Bool {
        for constraint in reference.distanceConstraints {
            if (positions[constraint.i] - positions[constraint.j]).length <= parameters.geometryTolerance { return false }
        }
        for constraint in reference.angleConstraints {
            let previousArm = positions[constraint.previous] - positions[constraint.center]
            let nextArm = positions[constraint.next] - positions[constraint.center]
            if previousArm.length <= parameters.geometryTolerance || nextArm.length <= parameters.geometryTolerance { return false }
        }
        return true
    }

    private static func shortestAngleDifference(_ value: Double) -> Double {
        var wrapped = value
        while wrapped > Double.pi { wrapped -= 2.0 * Double.pi }
        while wrapped < -Double.pi { wrapped += 2.0 * Double.pi }
        return wrapped
    }

    private static func ringSelfIntersects(_ ring: Ring, positions: [Vec2]) -> Bool {
        let bounds = P3StaticBoundaryBounds.certificate(rings: [[ring]], positions: [positions])
        let count = ring.indices.count
        for i in 0..<count {
            let iNext = (i + 1) % count
            for j in (i + 1)..<count {
                let jNext = (j + 1) % count
                if i == j || iNext == j || jNext == i { continue }
                if let bounds, !bounds.edgeBoxes[0][i].mayOverlap(bounds.edgeBoxes[0][j], margin: bounds.margin) { continue }
                if Geometry.segmentsIntersect(positions[ring.indices[i]], positions[ring.indices[iNext]], positions[ring.indices[j]], positions[ring.indices[jNext]]) { return true }
            }
        }
        return false
    }

    private static func ringsIntersect(_ first: Ring, _ second: Ring, positions: [Vec2]) -> Bool {
        if !P3StaticBoundaryBounds.ringsMayIntersect([first], positions, [second], positions) { return false }
        for i in first.indices.indices {
            let a = positions[first.indices[i]]
            let b = positions[first.indices[(i + 1) % first.indices.count]]
            for j in second.indices.indices {
                let c = positions[second.indices[j]]
                let d = positions[second.indices[(j + 1) % second.indices.count]]
                if Geometry.segmentsIntersect(a, b, c, d) { return true }
            }
        }
        return false
    }

    private static func pointInPolygon(_ point: Vec2, ring: Ring, positions: [Vec2]) -> Bool {
        var inside = false
        for offset in ring.indices.indices {
            let a = positions[ring.indices[offset]]
            let b = positions[ring.indices[(offset + 1) % ring.indices.count]]
            if (a.y > point.y) != (b.y > point.y) {
                let crossingX = (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
                if point.x < crossingX { inside.toggle() }
            }
        }
        return inside
    }
}

// MARK: Phase 3 E1 medium hooks (design docs/handoff/v2-world-phase3-design-2026-09-23.md E.2; phase3-p3e1-medium-2026-09-26)

extension Kernel {
    /// Normal material area share a_i of every particle (a third of the rest area of each incident material triangle; the
    /// decision 270 construction's per-particle area, the same array the drag coefficients are built from).
    var materialAreaShares: [Double] { normalMaterialAreaShares }

    /// Sets the whole-body drag C (`airDragCoefficient`) and rebuilds the decision 270 per-particle coefficients and the BFD
    /// beta from it with the current boundary-drag fields (the environment density scales C, design E.2). An invalid C
    /// throws `KernelInputError.invalidParameters` and leaves the Kernel unchanged.
    mutating func setAirDragCoefficient(_ coefficient: Double) throws {
        guard coefficient >= 0.0, coefficient.isFinite else { throw KernelInputError.invalidParameters }
        // Names and a tuple assignment of their own (the red-control anchors in setBoundaryDrag stay unique).
        var scaled = parameters
        scaled.airDragCoefficient = coefficient
        parameters = scaled
        let rebuilt = Self.dragCoefficients(parameters: scaled, areaShares: normalMaterialAreaShares, referencePerimeter: formDragReferencePerimeter)
        (airDragCoefficients, formDragBeta) = (rebuilt.perParticle, rebuilt.beta)
    }
}
