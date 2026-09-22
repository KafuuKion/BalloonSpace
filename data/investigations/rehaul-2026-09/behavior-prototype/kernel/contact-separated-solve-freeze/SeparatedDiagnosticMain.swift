import Foundation

struct ModerateScaleControl: Codable {
    let directDifferenceInfinity: Double
    let correctScaledResidualInfinity: Double
    let reversedSignScaledResidualInfinity: Double
    let omittedContactScaledResidualInfinity: Double
    let correctSolvePassed: Bool
    let reversedSignDetected: Bool
    let omittedContactDetected: Bool
}

struct ContactSeparatedFreezeReport: Codable {
    let date: String
    let frozenInputSourceCommit: String
    let kernelSourceCommit: String
    let experimentBaseCommit: String
    let originalStopReason: String
    let originalRecords: [FactorFailureDiagnostic]
    let separated: ContactSeparatedSolveDiagnostic?
    let moderateScaleControl: ModerateScaleControl
}

@main
enum SeparatedDiagnosticMain {
    static func main() throws {
        guard CommandLine.arguments.count == 4 else {
            throw DiagnosticError.invalidArguments
        }
        let repository = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let positionsURL = URL(fileURLWithPath: CommandLine.arguments[2])
        let outputURL = URL(fileURLWithPath: CommandLine.arguments[3])
        let coordinates = try JSONDecoder().decode([[Double]].self, from: Data(contentsOf: positionsURL))
        let positions = coordinates.map { Vec2(x: $0[0], y: $0[1]) }
        let asset = try AssetAdapter.load(repository.appendingPathComponent("Resources/meshes/notes.balloonmesh"))
        let reference = try asset.makeSharedInflationReference()
        var state = asset.makeMaterialState(frame: .normal)
        state.positions = positions
        state.previousPositions = positions
        state.velocities = Array(repeating: .zero, count: positions.count)
        for vertex in [84, 83] { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        kernel.setFill(0.5)
        kernel.setGrab(GrabConstraint(vertex: 41, target: Vec2(x: 0.27141200106018726, y: -0.3858517129145032)))
        FactorFailureRecorder.reset()
        ContactSeparatedSolveRecorder.reset()
        let result = try kernel.stepGlobalMaterialExperiment(
            dt: 1.0 / 120.0,
            substeps: 2,
            gravity: .zero,
            areaCoupling: .sharedCavity,
            selfContact: .areaWeightedBarrier,
            shapeEnergy: .compressionResistant
        )
        let report = ContactSeparatedFreezeReport(
            date: "2026-09-22",
            frozenInputSourceCommit: "a06cacd7890e6213b9a9825dcf3a207cf9969cb7",
            kernelSourceCommit: "e72e02ecc895ec1d806745169b6186b0160aa516",
            experimentBaseCommit: "03e04da3ff3c4329305c3f9794c011c4a3af4183",
            originalStopReason: result.stopReason.rawValue,
            originalRecords: FactorFailureRecorder.snapshot(),
            separated: ContactSeparatedSolveRecorder.snapshot(),
            moderateScaleControl: moderateScaleControl()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: outputURL)
        print("CONTACT-SEPARATED original=\(report.originalStopReason) separated=\(report.separated?.smallSystemFactorStatus ?? "missing") controls=\(report.moderateScaleControl.correctSolvePassed && report.moderateScaleControl.reversedSignDetected && report.moderateScaleControl.omittedContactDetected ? "3/3" : "failed")")
    }

    enum DiagnosticError: Error {
        case invalidArguments
        case factorizationFailed
    }

    static func moderateScaleControl() -> ModerateScaleControl {
        let k0 = [
            [4.0, 0.7, 0.0],
            [0.7, 3.0, 0.4],
            [0.0, 0.4, 2.5],
        ]
        let jacobian = [
            [1.0, -0.4, 0.2],
            [0.3, 0.2, 1.0],
        ]
        let weights = [30.0, 5.0]
        let firstDerivatives = [-2.0, 0.4]
        let g0 = [0.7, -0.2, 0.5]
        let total = assembledMatrix(k0: k0, jacobian: jacobian, weights: weights)
        let rightHandSide = negate(add(g0, transposeProduct(jacobian, firstDerivatives)))
        let direct = try! solvePositiveDefinite(total, rightHandSide)
        let correct = try! separatedSolve(k0: k0, jacobian: jacobian, weights: weights, firstDerivatives: firstDerivatives, g0: g0, reverseJZSign: false)
        let reversed = try! separatedSolve(k0: k0, jacobian: jacobian, weights: weights, firstDerivatives: firstDerivatives, g0: g0, reverseJZSign: true)
        let omitted = try! separatedSolve(
            k0: k0,
            jacobian: [jacobian[1]],
            weights: [weights[1]],
            firstDerivatives: [firstDerivatives[1]],
            g0: g0,
            reverseJZSign: false
        )
        let directDifference = infinityNorm(subtract(correct, direct))
        let correctResidual = scaledOriginalResidual(k0: k0, jacobian: jacobian, weights: weights, firstDerivatives: firstDerivatives, g0: g0, direction: correct)
        let reversedResidual = scaledOriginalResidual(k0: k0, jacobian: jacobian, weights: weights, firstDerivatives: firstDerivatives, g0: g0, direction: reversed)
        let omittedResidual = scaledOriginalResidual(k0: k0, jacobian: jacobian, weights: weights, firstDerivatives: firstDerivatives, g0: g0, direction: omitted)
        return ModerateScaleControl(
            directDifferenceInfinity: directDifference,
            correctScaledResidualInfinity: correctResidual,
            reversedSignScaledResidualInfinity: reversedResidual,
            omittedContactScaledResidualInfinity: omittedResidual,
            correctSolvePassed: directDifference < 1e-12 && correctResidual < 1e-12,
            reversedSignDetected: reversedResidual > 1e-4,
            omittedContactDetected: omittedResidual > 1e-4
        )
    }

    static func separatedSolve(
        k0: [[Double]],
        jacobian: [[Double]],
        weights: [Double],
        firstDerivatives: [Double],
        g0: [Double],
        reverseJZSign: Bool
    ) throws -> [Double] {
        let z = try solvePositiveDefinite(k0, g0)
        let u = try jacobian.map { try solvePositiveDefinite(k0, $0) }
        let rowCount = jacobian.count
        var small = Array(repeating: Array(repeating: 0.0, count: rowCount), count: rowCount)
        var rhs = Array(repeating: 0.0, count: rowCount)
        for row in 0..<rowCount {
            for column in 0..<rowCount { small[row][column] = dot(jacobian[row], u[column]) }
            small[row][row] += 1.0 / weights[row]
            let jz = dot(jacobian[row], z)
            rhs[row] = firstDerivatives[row] / weights[row] + (reverseJZSign ? jz : -jz)
        }
        let scale = small.indices.map { 1.0 / sqrt(small[$0][$0]) }
        let scaledSmall = small.indices.map { row in small[row].indices.map { column in small[row][column] * scale[row] * scale[column] } }
        let eta = try solvePositiveDefinite(scaledSmall, zip(rhs, scale).map(*))
        let lambda = zip(scale, eta).map(*)
        var direction = negate(z)
        for row in 0..<rowCount {
            for dof in direction.indices { direction[dof] -= u[row][dof] * lambda[row] }
        }
        return direction
    }

    static func scaledOriginalResidual(
        k0: [[Double]],
        jacobian: [[Double]],
        weights: [Double],
        firstDerivatives: [Double],
        g0: [Double],
        direction: [Double]
    ) -> Double {
        let total = assembledMatrix(k0: k0, jacobian: jacobian, weights: weights)
        let gradient = add(g0, transposeProduct(jacobian, firstDerivatives))
        let product = matrixVector(total, direction)
        let residual = add(product, gradient)
        let scale = infinityNorm(product) + infinityNorm(gradient)
        return infinityNorm(residual) / scale
    }

    static func assembledMatrix(k0: [[Double]], jacobian: [[Double]], weights: [Double]) -> [[Double]] {
        var result = k0
        for row in jacobian.indices {
            for first in result.indices {
                for second in result.indices { result[first][second] += weights[row] * jacobian[row][first] * jacobian[row][second] }
            }
        }
        return result
    }

    static func solvePositiveDefinite(_ matrix: [[Double]], _ rightHandSide: [Double]) throws -> [Double] {
        let count = rightHandSide.count
        var lower = Array(repeating: Array(repeating: 0.0, count: count), count: count)
        for row in 0..<count {
            for column in 0...row {
                var value = matrix[row][column]
                if column > 0 {
                    for inner in 0..<column { value -= lower[row][inner] * lower[column][inner] }
                }
                if row == column {
                    guard value > 0.0 && value.isFinite else { throw DiagnosticError.factorizationFailed }
                    lower[row][column] = sqrt(value)
                } else {
                    lower[row][column] = value / lower[column][column]
                }
            }
        }
        var forward = Array(repeating: 0.0, count: count)
        for row in 0..<count {
            forward[row] = rightHandSide[row]
            if row > 0 {
                for column in 0..<row { forward[row] -= lower[row][column] * forward[column] }
            }
            forward[row] /= lower[row][row]
        }
        var solution = Array(repeating: 0.0, count: count)
        for row in stride(from: count - 1, through: 0, by: -1) {
            solution[row] = forward[row]
            if row + 1 < count {
                for column in (row + 1)..<count { solution[row] -= lower[column][row] * solution[column] }
            }
            solution[row] /= lower[row][row]
        }
        return solution
    }

    static func matrixVector(_ matrix: [[Double]], _ vector: [Double]) -> [Double] {
        matrix.map { dot($0, vector) }
    }

    static func transposeProduct(_ matrix: [[Double]], _ vector: [Double]) -> [Double] {
        matrix[0].indices.map { column in matrix.indices.reduce(0.0) { $0 + matrix[$1][column] * vector[$1] } }
    }

    static func dot(_ lhs: [Double], _ rhs: [Double]) -> Double { zip(lhs, rhs).reduce(0.0) { $0 + $1.0 * $1.1 } }
    static func add(_ lhs: [Double], _ rhs: [Double]) -> [Double] { zip(lhs, rhs).map(+) }
    static func subtract(_ lhs: [Double], _ rhs: [Double]) -> [Double] { zip(lhs, rhs).map(-) }
    static func negate(_ vector: [Double]) -> [Double] { vector.map { -$0 } }
    static func infinityNorm(_ vector: [Double]) -> Double { vector.map(abs).max() ?? 0.0 }
}
