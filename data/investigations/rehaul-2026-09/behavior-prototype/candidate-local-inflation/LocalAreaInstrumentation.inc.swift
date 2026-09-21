
public struct LocalAreaPoint: Codable, Sendable {
    public let x: Double
    public let y: Double

    init(_ value: Vec2) {
        x = value.x
        y = value.y
    }
}

public struct LocalAreaFirstBad: Codable, Sendable {
    public let stage: String
    public let substep: Int
    public let iteration: Int
    public let drivingAreaConstraint: Int?
    public let drivingVertices: [Int]?
    public let minimumDeterminantF: Double
    public let minimumDeterminantTriangle: Int
    public let boundaryProperCrossings: Int
    public let actualNetArea: Double
    public let areaGoal: Double
    public let maximumBoundaryDisplacement: Double
    public let maximumInteriorDisplacement: Double
    public let positions: [LocalAreaPoint]
}

extension Kernel {
    public mutating func diagnoseFirstBadLocalAreaStep(
        dt: Double,
        substeps: Int,
        iterations: Int,
        gravity: Vec2
    ) -> LocalAreaFirstBad? {
        let initial = state.positions
        let boundary = Set(reference.rings.flatMap(\.indices))
        let h = dt / Double(substeps)

        func snapshot(stage: String, substep: Int, iteration: Int, drivingAreaConstraint: Int?) -> LocalAreaFirstBad {
            var minimum = (index: -1, value: Double.infinity)
            for (index, constraint) in reference.triangleConstraints.enumerated() {
                let value = constraint.evaluate(positions: state.positions).determinantF
                if value < minimum.value { minimum = (index, value) }
            }
            var boundaryDisplacement = 0.0
            var interiorDisplacement = 0.0
            for index in state.positions.indices {
                let displacement = (state.positions[index] - initial[index]).length
                if boundary.contains(index) {
                    boundaryDisplacement = max(boundaryDisplacement, displacement)
                } else {
                    interiorDisplacement = max(interiorDisplacement, displacement)
                }
            }
            let vertices = drivingAreaConstraint.map { index in
                let constraint = reference.triangleAreaConstraints[index]
                return [constraint.i0, constraint.i1, constraint.i2]
            }
            return LocalAreaFirstBad(
                stage: stage,
                substep: substep,
                iteration: iteration,
                drivingAreaConstraint: drivingAreaConstraint,
                drivingVertices: vertices,
                minimumDeterminantF: minimum.value,
                minimumDeterminantTriangle: minimum.index,
                boundaryProperCrossings: localAreaBoundaryProperCrossingCount(positions: state.positions),
                actualNetArea: Geometry.netArea(positions: state.positions, rings: reference.rings),
                areaGoal: areaGoal,
                maximumBoundaryDisplacement: boundaryDisplacement,
                maximumInteriorDisplacement: interiorDisplacement,
                positions: state.positions.map(LocalAreaPoint.init)
            )
        }

        if !topologyIsValid(positions: state.positions, checkOrientation: true) {
            return snapshot(stage: "initial", substep: -1, iteration: -1, drivingAreaConstraint: nil)
        }
        diagnosticLoop: for substep in 0..<substeps {
            let substepStart = state.positions
            let damping = exp(-parameters.dampingRate * h)
            for index in state.positions.indices {
                if state.inverseMasses[index] > 0.0 {
                    state.velocities[index] = (state.velocities[index] + gravity * h) * damping
                    state.positions[index] += state.velocities[index] * h
                }
            }
            state.previousPositions = substepStart
            if !topologyIsValid(positions: state.positions, checkOrientation: true) {
                return snapshot(stage: "predict", substep: substep, iteration: -1, drivingAreaConstraint: nil)
            }

            var distanceLambdas = Array(repeating: 0.0, count: reference.distanceConstraints.count)
            var triangleLambdas = Array(repeating: Vec2.zero, count: reference.triangleConstraints.count)
            var areaLambdas = Array(repeating: 0.0, count: reference.triangleAreaConstraints.count)
            for iteration in 0..<iterations {
                solveDistances(h: h, lambdas: &distanceLambdas)
                if !topologyIsValid(positions: state.positions, checkOrientation: true) {
                    return snapshot(stage: "distance", substep: substep, iteration: iteration, drivingAreaConstraint: nil)
                }
                solveTriangleShapes(h: h, lambdas: &triangleLambdas)
                if !topologyIsValid(positions: state.positions, checkOrientation: true) {
                    return snapshot(stage: "triangle-shape", substep: substep, iteration: iteration, drivingAreaConstraint: nil)
                }
                for index in reference.triangleAreaConstraints.indices {
                    localAreaSolveOne(index: index, h: h, lambdas: &areaLambdas)
                    if !topologyIsValid(positions: state.positions, checkOrientation: true) {
                        return snapshot(stage: "triangle-area", substep: substep, iteration: iteration, drivingAreaConstraint: index)
                    }
                }
            }
            for index in state.positions.indices {
                if state.inverseMasses[index] > 0.0 {
                    state.velocities[index] = (state.positions[index] - substepStart[index]) / h
                }
            }
            if !topologyIsValid(positions: state.positions, checkOrientation: true) {
                return snapshot(stage: "velocity", substep: substep, iteration: iterations, drivingAreaConstraint: nil)
            }
            continue diagnosticLoop
        }
        return nil
    }

    private mutating func localAreaSolveOne(index: Int, h: Double, lambdas: inout [Double]) {
        let constraint = reference.triangleAreaConstraints[index]
        let evaluation = constraint.evaluate(positions: state.positions)
        let indices = [constraint.i0, constraint.i1, constraint.i2]
        var weightedNorm = 0.0
        for local in 0..<3 {
            weightedNorm += state.inverseMasses[indices[local]] * evaluation.gradients[local].lengthSquared
        }
        let normalAreaSum = reference.triangleAreaConstraints.reduce(0.0) { $0 + $1.normalArea }
        let weight = constraint.normalArea / normalAreaSum
        let alphaTilde = parameters.areaCompliance * weight / (h * h)
        let denominator = weightedNorm + alphaTilde
        if denominator <= 0.0 { return }
        let c = evaluation.signedArea - constraint.goal(at: fill)
        let deltaLambda = (-c - alphaTilde * lambdas[index]) / denominator
        lambdas[index] += deltaLambda
        for local in 0..<3 {
            state.positions[indices[local]] += evaluation.gradients[local] * (state.inverseMasses[indices[local]] * deltaLambda)
        }
    }

    private func localAreaBoundaryProperCrossingCount(positions: [Vec2]) -> Int {
        struct Edge { let a: Int; let b: Int; let ring: Int; let local: Int; let count: Int }
        var edges: [Edge] = []
        for (ringIndex, ring) in reference.rings.enumerated() {
            for local in ring.indices.indices {
                edges.append(Edge(a: ring.indices[local], b: ring.indices[(local + 1) % ring.indices.count], ring: ringIndex, local: local, count: ring.indices.count))
            }
        }
        func orientation(_ a: Vec2, _ b: Vec2, _ c: Vec2) -> Double {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        var result = 0
        for first in edges.indices {
            for second in (first + 1)..<edges.count {
                let lhs = edges[first]
                let rhs = edges[second]
                if lhs.a == rhs.a || lhs.a == rhs.b || lhs.b == rhs.a || lhs.b == rhs.b { continue }
                if lhs.ring == rhs.ring {
                    let separation = abs(lhs.local - rhs.local)
                    if separation == 1 || separation == lhs.count - 1 { continue }
                }
                let a = positions[lhs.a]
                let b = positions[lhs.b]
                let c = positions[rhs.a]
                let d = positions[rhs.b]
                let abC = orientation(a, b, c)
                let abD = orientation(a, b, d)
                let cdA = orientation(c, d, a)
                let cdB = orientation(c, d, b)
                if ((abC > 1e-10 && abD < -1e-10) || (abC < -1e-10 && abD > 1e-10)) &&
                    ((cdA > 1e-10 && cdB < -1e-10) || (cdA < -1e-10 && cdB > 1e-10)) {
                    result += 1
                }
            }
        }
        return result
    }
}
