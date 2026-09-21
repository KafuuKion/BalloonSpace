
public enum StartupDriverMode: String, Sendable {
    case full
    case skipArea
    case triangleFullStrength
    case areaBeforeTriangle
}

public struct StartupPoint: Codable, Sendable {
    public let x: Double
    public let y: Double

    init(_ value: Vec2) {
        x = value.x
        y = value.y
    }
}

public struct StartupStageSample: Codable, Sendable {
    public let stage: String
    public let substep: Int
    public let iteration: Int
    public let actualArea: Double
    public let areaGoal: Double
    public let constitutivePressure2D: Double
    public let solverAreaPressure: Double
    public let minimumDeterminantF: Double
    public let minimumTriangleIndex: Int
    public let minimumTriangleC1: Double
    public let minimumTriangleC2: Double
    public let boundaryProperCrossings: Int
    public let maximumBoundaryDisplacement: Double
    public let maximumInteriorDisplacement: Double
    public let maximumEdgeStrain: Double
    public let maximumDistanceLambdaMagnitude: Double
    public let maximumTriangleLambdaMagnitude: Double
    public let maximumSpeed: Double
    public let topologyValid: Bool
}

public struct StartupDiagnosticTrace: Codable, Sendable {
    public let initialPositions: [StartupPoint]
    public let samples: [StartupStageSample]
    public let firstBadStage: String?
    public let firstBadPositions: [StartupPoint]?
    public let finalPositions: [StartupPoint]
}

extension Kernel {
    public mutating func diagnosticStep(
        dt: Double,
        substeps: Int,
        iterations: Int,
        gravity: Vec2,
        driverMode: StartupDriverMode = .full,
        stopOnFirstInvalid: Bool = true
    ) -> StartupDiagnosticTrace {
        let stepInitial = state.positions
        let h = dt / Double(substeps)
        var samples: [StartupStageSample] = []
        var firstBadStage: String?
        var firstBadPositions: [StartupPoint]?

        func currentSample(
            stage: String,
            substep: Int,
            iteration: Int,
            distanceLambdas: [Double],
            triangleLambdas: [Vec2],
            areaLambda: Double
        ) -> StartupStageSample {
            var minimumDeterminantF = Double.infinity
            var minimumTriangleIndex = -1
            var minimumTriangleC1 = Double.nan
            var minimumTriangleC2 = Double.nan
            for (index, constraint) in reference.triangleConstraints.enumerated() {
                let evaluation = constraint.evaluate(positions: state.positions)
                if evaluation.determinantF < minimumDeterminantF {
                    minimumDeterminantF = evaluation.determinantF
                    minimumTriangleIndex = index
                    minimumTriangleC1 = evaluation.c1
                    minimumTriangleC2 = evaluation.c2
                }
            }
            let boundaryIndices = Set(reference.rings.flatMap(\.indices))
            var maximumBoundaryDisplacement = 0.0
            var maximumInteriorDisplacement = 0.0
            for index in state.positions.indices {
                let displacement = (state.positions[index] - stepInitial[index]).length
                if boundaryIndices.contains(index) {
                    maximumBoundaryDisplacement = max(maximumBoundaryDisplacement, displacement)
                } else {
                    maximumInteriorDisplacement = max(maximumInteriorDisplacement, displacement)
                }
            }
            var maximumEdgeStrain = 0.0
            for constraint in reference.distanceConstraints {
                let length = (state.positions[constraint.i] - state.positions[constraint.j]).length
                maximumEdgeStrain = max(maximumEdgeStrain, abs(length / constraint.restLength - 1.0))
            }
            let actualArea = orientedNetArea(positions: state.positions)
            return StartupStageSample(
                stage: stage,
                substep: substep,
                iteration: iteration,
                actualArea: actualArea,
                areaGoal: areaGoal,
                constitutivePressure2D: -(actualArea - areaGoal) / parameters.areaCompliance,
                solverAreaPressure: areaLambda / (h * h),
                minimumDeterminantF: minimumDeterminantF,
                minimumTriangleIndex: minimumTriangleIndex,
                minimumTriangleC1: minimumTriangleC1,
                minimumTriangleC2: minimumTriangleC2,
                boundaryProperCrossings: startupBoundaryProperCrossingCount(positions: state.positions),
                maximumBoundaryDisplacement: maximumBoundaryDisplacement,
                maximumInteriorDisplacement: maximumInteriorDisplacement,
                maximumEdgeStrain: maximumEdgeStrain,
                maximumDistanceLambdaMagnitude: distanceLambdas.map(abs).max() ?? 0.0,
                maximumTriangleLambdaMagnitude: triangleLambdas.map(\.length).max() ?? 0.0,
                maximumSpeed: state.velocities.map(\.length).max() ?? 0.0,
                topologyValid: topologyIsValid(positions: state.positions, checkOrientation: true)
            )
        }

        func appendSample(
            stage: String,
            substep: Int,
            iteration: Int,
            distanceLambdas: [Double],
            triangleLambdas: [Vec2],
            areaLambda: Double
        ) -> Bool {
            let sample = currentSample(
                stage: stage,
                substep: substep,
                iteration: iteration,
                distanceLambdas: distanceLambdas,
                triangleLambdas: triangleLambdas,
                areaLambda: areaLambda
            )
            samples.append(sample)
            if !sample.topologyValid {
                if firstBadStage == nil {
                    firstBadStage = stage
                    firstBadPositions = state.positions.map(StartupPoint.init)
                }
                return !stopOnFirstInvalid
            }
            return true
        }

        if !appendSample(stage: "initial", substep: -1, iteration: -1, distanceLambdas: [], triangleLambdas: [], areaLambda: 0.0) {
            return StartupDiagnosticTrace(initialPositions: stepInitial.map(StartupPoint.init), samples: samples, firstBadStage: firstBadStage, firstBadPositions: firstBadPositions, finalPositions: state.positions.map(StartupPoint.init))
        }

        diagnosticLoop: for substep in 0..<substeps {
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
            var triangleLambdas = Array(repeating: Vec2.zero, count: reference.triangleConstraints.count)
            var areaLambda = 0.0
            if !appendSample(stage: "predict", substep: substep, iteration: -1, distanceLambdas: distanceLambdas, triangleLambdas: triangleLambdas, areaLambda: areaLambda) { break }

            for iteration in 0..<iterations {
                solveDistances(h: h, lambdas: &distanceLambdas)
                if !appendSample(stage: "distance", substep: substep, iteration: iteration, distanceLambdas: distanceLambdas, triangleLambdas: triangleLambdas, areaLambda: areaLambda) { break diagnosticLoop }

                if driverMode == .areaBeforeTriangle {
                    solveArea(h: h, lambda: &areaLambda)
                    if !appendSample(stage: "area-before-triangle", substep: substep, iteration: iteration, distanceLambdas: distanceLambdas, triangleLambdas: triangleLambdas, areaLambda: areaLambda) { break diagnosticLoop }
                    solveTriangleShapes(h: h, lambdas: &triangleLambdas)
                    if !appendSample(stage: "triangle-after-area", substep: substep, iteration: iteration, distanceLambdas: distanceLambdas, triangleLambdas: triangleLambdas, areaLambda: areaLambda) { break diagnosticLoop }
                } else {
                    if driverMode == .triangleFullStrength {
                        startupSolveTriangleShapesFullStrength(h: h, lambdas: &triangleLambdas)
                    } else {
                        solveTriangleShapes(h: h, lambdas: &triangleLambdas)
                    }
                    if !appendSample(stage: driverMode == .triangleFullStrength ? "triangle-full-strength" : "triangle", substep: substep, iteration: iteration, distanceLambdas: distanceLambdas, triangleLambdas: triangleLambdas, areaLambda: areaLambda) { break diagnosticLoop }

                    if driverMode != .skipArea { solveArea(h: h, lambda: &areaLambda) }
                    if !appendSample(stage: driverMode == .skipArea ? "area-skipped" : "area", substep: substep, iteration: iteration, distanceLambdas: distanceLambdas, triangleLambdas: triangleLambdas, areaLambda: areaLambda) { break diagnosticLoop }
                }
            }
            for index in state.positions.indices {
                if state.inverseMasses[index] > 0.0 {
                    state.velocities[index] = (state.positions[index] - substepStart[index]) / h
                } else {
                    state.positions[index] = substepStart[index]
                    state.velocities[index] = .zero
                }
            }
            if !appendSample(stage: "velocity", substep: substep, iteration: iterations, distanceLambdas: distanceLambdas, triangleLambdas: triangleLambdas, areaLambda: areaLambda) { break }
            if samples.last?.topologyValid == false { break }
        }

        return StartupDiagnosticTrace(
            initialPositions: stepInitial.map(StartupPoint.init),
            samples: samples,
            firstBadStage: firstBadStage,
            firstBadPositions: firstBadPositions,
            finalPositions: state.positions.map(StartupPoint.init)
        )
    }

    private mutating func startupSolveTriangleShapesFullStrength(h: Double, lambdas: inout [Vec2]) {
        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let alphaTilde = constraint.compliance / (h * h)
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

    private func startupBoundaryProperCrossingCount(positions: [Vec2]) -> Int {
        struct Edge {
            let a: Int
            let b: Int
            let ring: Int
            let local: Int
            let count: Int
        }
        var edges: [Edge] = []
        for (ringIndex, ring) in reference.rings.enumerated() {
            for local in ring.indices.indices {
                edges.append(Edge(
                    a: ring.indices[local],
                    b: ring.indices[(local + 1) % ring.indices.count],
                    ring: ringIndex,
                    local: local,
                    count: ring.indices.count
                ))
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
