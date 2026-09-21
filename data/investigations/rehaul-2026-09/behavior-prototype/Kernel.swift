import Foundation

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
        let a = positions[i1] - positions[i0]
        let b = positions[i2] - positions[i0]
        let f1 = a * inv00 + b * inv10
        let f2 = a * inv01 + b * inv11
        let gradient1I1 = f1 * inv00 - f2 * inv01
        let gradient1I2 = f1 * inv10 - f2 * inv11
        let gradient2I1 = f2 * inv00 + f1 * inv01
        let gradient2I2 = f2 * inv10 + f1 * inv11
        return TriangleShapeEvaluation(
            c1: 0.5 * (f1.lengthSquared - f2.lengthSquared),
            c2: Vec2.dot(f1, f2),
            determinantF: Vec2.cross(f1, f2),
            gradientsC1: TriangleShapeGradients(i0: -(gradient1I1 + gradient1I2), i1: gradient1I1, i2: gradient1I2),
            gradientsC2: TriangleShapeGradients(i0: -(gradient2I1 + gradient2I2), i1: gradient2I1, i2: gradient2I2)
        )
    }

    public func energy(positions: [Vec2]) -> Double {
        let evaluation = evaluate(positions: positions)
        return 0.5 * shearModulusMu2D * referenceArea * (evaluation.c1 * evaluation.c1 + evaluation.c2 * evaluation.c2)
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

    public init(
        restPositions: [Vec2],
        rings: [Ring],
        distanceConstraints: [DistanceConstraint],
        angleConstraints: [AngleConstraint],
        fillCurve: FillCurve,
        neck: NeckSpec?,
        triangleConstraints: [TriangleShapeConstraint] = []
    ) {
        self.restPositions = restPositions
        self.rings = rings
        self.distanceConstraints = distanceConstraints
        self.angleConstraints = angleConstraints
        self.fillCurve = fillCurve
        self.neck = neck
        self.triangleConstraints = triangleConstraints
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

    public init(
        areaCompliance: Double = PrototypeDefaults.areaCompliance,
        dampingRate: Double = PrototypeDefaults.dampingRate,
        geometryTolerance: Double = 1e-9
    ) {
        self.areaCompliance = areaCompliance
        self.dampingRate = dampingRate
        self.geometryTolerance = geometryTolerance
    }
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
}

public struct Kernel: Sendable {
    public var state: ParticleState
    public let reference: ReferenceShape
    public let parameters: KernelParameters
    public private(set) var fill: Double = 0.5
    public private(set) var grab: GrabConstraint?
    public private(set) var failure: KernelFailure?

    private let ringOrientationSigns: [Double]
    private var lastAreaLambda: Double = 0.0
    private var lastDistanceLambdas: [Double] = []
    private var lastTriangleLambdas: [Vec2] = []
    private var lastSubstepDuration: Double = PrototypeDefaults.timeStep / Double(PrototypeDefaults.substeps)
    private var completedSubsteps: Int = 0
    private var lastIterations: Int = 0

    public init(state: ParticleState, reference: ReferenceShape, parameters: KernelParameters = KernelParameters()) throws {
        try Self.validateInput(state: state, reference: reference, parameters: parameters)
        self.state = state
        self.reference = reference
        self.parameters = parameters
        self.ringOrientationSigns = reference.rings.map { ring in
            Geometry.signedArea(positions: reference.restPositions, indices: ring.indices) >= 0.0 ? 1.0 : -1.0
        }
        if !topologyIsValid(positions: state.positions, checkOrientation: true) {
            throw KernelInputError.invalidRing
        }
    }

    public var areaGoal: Double { reference.fillCurve.area(at: fill) }

    public mutating func setFill(_ amount: Double) {
        precondition(amount.isFinite, "fill must be finite")
        fill = min(max(amount, 0.0), 1.0)
    }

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

        if let failure {
            return makeResult(failure: failure, ground: ground, started: started)
        }
        if !state.positions.allSatisfy(\.isFinite) || !state.velocities.allSatisfy(\.isFinite) {
            failure = .nonFiniteState
            return makeResult(failure: failure, ground: ground, started: started)
        }
        if !topologyIsValid(positions: state.positions, checkOrientation: true) {
            failure = .invalidTopology
            return makeResult(failure: failure, ground: ground, started: started)
        }

        let h = dt / Double(substeps)
        lastSubstepDuration = h
        for _ in 0..<substeps {
            let substepStart = state.positions
            let damping = exp(-parameters.dampingRate * h)
            for index in state.positions.indices {
                if state.inverseMasses[index] > 0.0 {
                    state.velocities[index] = (state.velocities[index] + gravity * h) * damping
                    state.positions[index] += state.velocities[index] * h
                } else {
                    state.velocities[index] = .zero
                }
            }
            state.previousPositions = substepStart

            var distanceLambdas = Array(repeating: 0.0, count: reference.distanceConstraints.count)
            var angleLambdas = Array(repeating: 0.0, count: reference.angleConstraints.count)
            var triangleLambdas = Array(repeating: Vec2.zero, count: reference.triangleConstraints.count)
            var areaLambda = 0.0
            var grabLambda = Vec2.zero
            var groundLambdas = Array(repeating: 0.0, count: state.positions.count)

            for _ in 0..<iterations {
                solveDistances(h: h, lambdas: &distanceLambdas)
                solveAngles(h: h, lambdas: &angleLambdas)
                solveTriangleShapes(h: h, lambdas: &triangleLambdas)
                solveArea(h: h, lambda: &areaLambda)
                solveGrab(h: h, lambda: &grabLambda)
                if let ground { solveGround(ground, h: h, lambdas: &groundLambdas) }
            }
            lastDistanceLambdas = distanceLambdas
            lastTriangleLambdas = triangleLambdas
            lastAreaLambda = areaLambda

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
        guard parameters.areaCompliance > 0.0, parameters.areaCompliance.isFinite, parameters.dampingRate >= 0.0, parameters.dampingRate.isFinite, parameters.geometryTolerance > 0.0, parameters.geometryTolerance.isFinite else {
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
        if let neck = reference.neck {
            let neckIndices = [neck.root.left, neck.root.right, neck.tip.left, neck.tip.right] + neck.knotPairs.flatMap { [$0.first, $0.second] }
            guard neckIndices.allSatisfy({ (0..<count).contains($0) }) else { throw KernelInputError.invalidNeck }
        }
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
            lambdas[index] = newLambda
            state.positions[constraint.i] += gradient * (weightI * appliedDeltaLambda)
            state.positions[constraint.j] -= gradient * (weightJ * appliedDeltaLambda)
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
            lambdas[index] += deltaLambda
            for local in 0..<3 {
                state.positions[indices[local]] += gradients[local] * (state.inverseMasses[indices[local]] * deltaLambda)
            }
        }
    }

    private mutating func solveTriangleShapes(h: Double, lambdas: inout [Vec2]) {
        let normalizedFill = min(max(fill / 0.5, 0.0), 1.0)
        let stiffnessScale = normalizedFill * normalizedFill * (3.0 - 2.0 * normalizedFill)
        if stiffnessScale == 0.0 { return }
        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let alphaTilde = constraint.compliance / stiffnessScale / (h * h)
            var evaluation = constraint.evaluate(positions: state.positions)
            solveTriangleRow(
                constraint: constraint,
                c: evaluation.c1,
                gradients: evaluation.gradientsC1,
                alphaTilde: alphaTilde,
                lambda: &lambdas[index].x
            )
            evaluation = constraint.evaluate(positions: state.positions)
            solveTriangleRow(
                constraint: constraint,
                c: evaluation.c2,
                gradients: evaluation.gradientsC2,
                alphaTilde: alphaTilde,
                lambda: &lambdas[index].y
            )
        }
    }

    private mutating func solveTriangleRow(
        constraint: TriangleShapeConstraint,
        c: Double,
        gradients: TriangleShapeGradients,
        alphaTilde: Double,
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
        lambda += deltaLambda
        for local in 0..<3 {
            state.positions[indices[local]] += gradients[local] * (state.inverseMasses[indices[local]] * deltaLambda)
        }
    }

    private mutating func solveArea(h: Double, lambda: inout Double) {
        if reference.rings.isEmpty { return }
        var gradients = Array(repeating: Vec2.zero, count: state.positions.count)
        let area = orientedNetAreaAndGradients(positions: state.positions, gradients: &gradients)
        var weightedNorm = 0.0
        for index in gradients.indices {
            weightedNorm += state.inverseMasses[index] * gradients[index].lengthSquared
        }
        let alphaTilde = parameters.areaCompliance / (h * h)
        let denominator = weightedNorm + alphaTilde
        if denominator <= 0.0 { return }
        let c = area - areaGoal
        let deltaLambda = (-c - alphaTilde * lambda) / denominator
        lambda += deltaLambda
        for index in gradients.indices {
            state.positions[index] += gradients[index] * (state.inverseMasses[index] * deltaLambda)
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
        lambda += deltaLambda
        state.positions[grab.vertex] += deltaLambda * weight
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
            lambdas[index] = newLambda
            state.positions[index].y += weight * applied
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
        let constitutivePressure = reference.rings.isEmpty ? 0.0 : -residual / parameters.areaCompliance
        let solverPressure = reference.rings.isEmpty ? 0.0 : lastAreaLambda / (lastSubstepDuration * lastSubstepDuration)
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

    private func topologyIsValid(positions: [Vec2], checkOrientation: Bool) -> Bool {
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
            if Self.ringSelfIntersects(ring, positions: positions, tolerance: parameters.geometryTolerance) { return false }
        }

        for first in reference.rings.indices {
            for second in reference.rings.indices where second > first {
                if Self.ringsIntersect(reference.rings[first], reference.rings[second], positions: positions, tolerance: parameters.geometryTolerance) { return false }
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
        for constraint in reference.triangleConstraints {
            if constraint.evaluate(positions: positions).determinantF <= TriangleShapeConstraint.minimumDeterminantF { return false }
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

    private static func ringSelfIntersects(_ ring: Ring, positions: [Vec2], tolerance: Double) -> Bool {
        let count = ring.indices.count
        for i in 0..<count {
            let iNext = (i + 1) % count
            for j in (i + 1)..<count {
                let jNext = (j + 1) % count
                if i == j || iNext == j || jNext == i { continue }
                if segmentsIntersect(positions[ring.indices[i]], positions[ring.indices[iNext]], positions[ring.indices[j]], positions[ring.indices[jNext]], tolerance: tolerance) { return true }
            }
        }
        return false
    }

    private static func ringsIntersect(_ first: Ring, _ second: Ring, positions: [Vec2], tolerance: Double) -> Bool {
        for i in first.indices.indices {
            let a = positions[first.indices[i]]
            let b = positions[first.indices[(i + 1) % first.indices.count]]
            for j in second.indices.indices {
                let c = positions[second.indices[j]]
                let d = positions[second.indices[(j + 1) % second.indices.count]]
                if segmentsIntersect(a, b, c, d, tolerance: tolerance) { return true }
            }
        }
        return false
    }

    private static func segmentsIntersect(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2, tolerance: Double) -> Bool {
        let o1 = Vec2.cross(b - a, c - a)
        let o2 = Vec2.cross(b - a, d - a)
        let o3 = Vec2.cross(d - c, a - c)
        let o4 = Vec2.cross(d - c, b - c)
        if ((o1 > tolerance && o2 < -tolerance) || (o1 < -tolerance && o2 > tolerance)) && ((o3 > tolerance && o4 < -tolerance) || (o3 < -tolerance && o4 > tolerance)) {
            return true
        }
        if abs(o1) <= tolerance && point(c, liesOnSegmentFrom: a, to: b, tolerance: tolerance) { return true }
        if abs(o2) <= tolerance && point(d, liesOnSegmentFrom: a, to: b, tolerance: tolerance) { return true }
        if abs(o3) <= tolerance && point(a, liesOnSegmentFrom: c, to: d, tolerance: tolerance) { return true }
        if abs(o4) <= tolerance && point(b, liesOnSegmentFrom: c, to: d, tolerance: tolerance) { return true }
        return false
    }

    private static func point(_ point: Vec2, liesOnSegmentFrom a: Vec2, to b: Vec2, tolerance: Double) -> Bool {
        point.x >= min(a.x, b.x) - tolerance && point.x <= max(a.x, b.x) + tolerance && point.y >= min(a.y, b.y) - tolerance && point.y <= max(a.y, b.y) + tolerance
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
