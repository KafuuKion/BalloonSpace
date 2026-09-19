import Foundation

struct EnergyEvaluation {
    let value: Double
    let u: Double
    let k: Double
    let gradient: [Double]
}

struct GasPotential {
    let nRT: Double
    let outsidePressure: Double
    let referenceVolume: Double

    func evaluate(volume: Double, volumeGradient: [Double]) -> EnergyEvaluation {
        if nRT == 0 {
            return EnergyEvaluation(
                value: outsidePressure * volume,
                u: outsidePressure,
                k: 0,
                gradient: volumeGradient
            )
        }
        return EnergyEvaluation(
            value: outsidePressure * volume - nRT * log(volume / referenceVolume),
            u: outsidePressure - nRT / volume,
            k: nRT / (volume * volume),
            gradient: volumeGradient
        )
    }
}

struct QuadraticPotential {
    let stiffness: Double
    let restValue: Double

    func evaluate(value: Double, gradient: [Double]) -> EnergyEvaluation {
        let offset = value - restValue
        return EnergyEvaluation(
            value: 0.5 * stiffness * offset * offset,
            u: stiffness * offset,
            k: stiffness,
            gradient: gradient
        )
    }
}

struct Wall {
    let coordinate: Int
    let minimum: Double

    func gap(at position: [Double]) -> Double { position[coordinate] - minimum }
}

struct Problem {
    let masses: [Double]
    let timeStep: Double
    let predicted: [Double]
    let energy: ([Double]) -> [EnergyEvaluation]
    let walls: [Wall]
    let domain: ([Double]) -> Bool

    func objective(at position: [Double]) -> Double {
        let h2 = timeStep * timeStep
        let inertia = position.indices.reduce(0.0) { result, index in
            let offset = position[index] - predicted[index]
            return result + 0.5 * masses[index] * offset * offset / h2
        }
        return inertia + energy(position).reduce(0.0) { $0 + $1.value }
    }

    func trueGradient(at position: [Double]) -> [Double] {
        let h2 = timeStep * timeStep
        var result = position.indices.map { index in
            masses[index] * (position[index] - predicted[index]) / h2
        }
        for evaluation in energy(position) {
            for index in result.indices {
                result[index] += evaluation.u * evaluation.gradient[index]
            }
        }
        return result
    }
}

struct SolveResult {
    let position: [Double]
    let reactionForces: [Double]
    let balanceResidual: Double
    let minimumGap: Double
    let complementarityResidual: Double
    let outerIterations: Int
}

private func dot(_ left: [Double], _ right: [Double]) -> Double {
    zip(left, right).reduce(0.0) { $0 + $1.0 * $1.1 }
}

private func maximumAbsolute(_ values: [Double]) -> Double {
    values.map(abs).max() ?? 0
}

func solve(
    problem: Problem,
    initial: [Double],
    outerLimit: Int,
    innerSweeps: Int = 96,
    tolerance: Double = 1e-10
) -> SolveResult {
    let h2 = problem.timeStep * problem.timeStep
    var position = initial
    var finalReaction = Array(repeating: 0.0, count: problem.walls.count)
    var iterations = 0

    for outer in 0..<outerLimit {
        iterations = outer + 1
        let evaluations = problem.energy(position)
        var displacement = position.indices.map { problem.predicted[$0] - position[$0] }

        for evaluation in evaluations where evaluation.k == 0 {
            for index in displacement.indices {
                displacement[index] -= h2 * evaluation.u * evaluation.gradient[index] / problem.masses[index]
            }
        }

        var energyMultipliers = Array(repeating: 0.0, count: evaluations.count)
        var wallMultipliers = Array(repeating: 0.0, count: problem.walls.count)

        for _ in 0..<innerSweeps {
            for rowIndex in evaluations.indices where evaluations[rowIndex].k > 0 {
                let row = evaluations[rowIndex]
                let compliance = 1.0 / row.k
                let alpha = compliance / h2
                let diagonal = zip(row.gradient, problem.masses).reduce(alpha) {
                    $0 + $1.0 * $1.0 / $1.1
                }
                let residual = row.u / row.k + dot(row.gradient, displacement) + alpha * energyMultipliers[rowIndex]
                let delta = -residual / diagonal
                energyMultipliers[rowIndex] += delta
                for index in displacement.indices {
                    displacement[index] += row.gradient[index] * delta / problem.masses[index]
                }
            }

            for wallIndex in problem.walls.indices {
                let wall = problem.walls[wallIndex]
                let coordinate = wall.coordinate
                let residual = wall.gap(at: position) + displacement[coordinate]
                let diagonal = 1.0 / problem.masses[coordinate]
                let proposed = wallMultipliers[wallIndex] - residual / diagonal
                let next = max(0, proposed)
                let delta = next - wallMultipliers[wallIndex]
                wallMultipliers[wallIndex] = next
                displacement[coordinate] += delta / problem.masses[coordinate]
            }
        }

        let currentObjective = problem.objective(at: position)
        var step = 1.0
        var candidate = zip(position, displacement).map(+)
        while (!problem.domain(candidate) || problem.objective(at: candidate) > currentObjective + 1e-12) && step > 1.0 / 1_048_576.0 {
            step *= 0.5
            candidate = zip(position, displacement).map { $0 + step * $1 }
        }
        precondition(problem.domain(candidate), "prototype started from the documented feasible domain")
        precondition(problem.objective(at: candidate) <= currentObjective + 1e-12,
                     "line search did not find an objective-nonincreasing feasible step")
        position = candidate

        if step == 1 {
            finalReaction = wallMultipliers.map { $0 / h2 }
        } else {
            finalReaction = Array(repeating: 0, count: problem.walls.count)
        }

        let trueGradient = problem.trueGradient(at: position)
        var balance = trueGradient
        for (wallIndex, wall) in problem.walls.enumerated() {
            balance[wall.coordinate] -= finalReaction[wallIndex]
        }
        let gaps = problem.walls.map { $0.gap(at: position) }
        let complementarity = zip(gaps, finalReaction).map { abs($0 * $1) }.max() ?? 0
        if maximumAbsolute(balance) <= tolerance,
           (gaps.min() ?? 0) >= -tolerance,
           finalReaction.allSatisfy({ $0 >= -tolerance }),
           complementarity <= tolerance {
            break
        }
    }

    let trueGradient = problem.trueGradient(at: position)
    var balance = trueGradient
    for (wallIndex, wall) in problem.walls.enumerated() {
        balance[wall.coordinate] -= finalReaction[wallIndex]
    }
    let gaps = problem.walls.map { $0.gap(at: position) }
    return SolveResult(
        position: position,
        reactionForces: finalReaction,
        balanceResidual: maximumAbsolute(balance),
        minimumGap: gaps.min() ?? .infinity,
        complementarityResidual: zip(gaps, finalReaction).map { abs($0 * $1) }.max() ?? 0,
        outerIterations: iterations
    )
}

private func pistonProblem(
    nRT: Double,
    outsidePressure: Double,
    wallMinimum: Double? = nil
) -> Problem {
    let mass = 2.0
    let timeStep = 0.2
    let predicted = 0.25
    let spring = QuadraticPotential(stiffness: 30, restValue: 0.4)
    let gas = GasPotential(nRT: nRT, outsidePressure: outsidePressure, referenceVolume: 1)
    return Problem(
        masses: [mass],
        timeStep: timeStep,
        predicted: [predicted],
        energy: { position in
            [
                spring.evaluate(value: position[0], gradient: [1]),
                gas.evaluate(volume: position[0], volumeGradient: [1])
            ]
        },
        walls: wallMinimum.map { [Wall(coordinate: 0, minimum: $0)] } ?? [],
        domain: { $0[0] > 0 }
    )
}

private struct CaseOutput: Encodable {
    let name: String
    let values: [String: Double]
    let vector: [Double]?
}

private struct Output: Encodable {
    let mode: String
    let cases: [CaseOutput]
}

private func triangleArea(_ position: [Double]) -> Double {
    0.5 * ((position[2] - position[0]) * (position[5] - position[1])
           - (position[3] - position[1]) * (position[4] - position[0]))
}

private func triangleAreaGradient(_ position: [Double]) -> [Double] {
    let x0 = position[0], y0 = position[1]
    let x1 = position[2], y1 = position[3]
    let x2 = position[4], y2 = position[5]
    return [
        0.5 * (y1 - y2), 0.5 * (x2 - x1),
        0.5 * (y2 - y0), 0.5 * (x0 - x2),
        0.5 * (y0 - y1), 0.5 * (x1 - x0)
    ]
}

private func triangleGasEvaluation(_ position: [Double]) -> EnergyEvaluation {
    let area = triangleArea(position)
    let coefficient = 1.3
    let volume = coefficient * pow(area, 1.5)
    let dVdA = 1.5 * volume / area
    let volumeGradient = triangleAreaGradient(position).map { dVdA * $0 }
    return GasPotential(nRT: 0.5, outsidePressure: 0.8, referenceVolume: 1)
        .evaluate(volume: volume, volumeGradient: volumeGradient)
}

private func finiteDifferenceTriangleGradient(at position: [Double]) -> [Double] {
    let epsilon = 1e-6
    return position.indices.map { index in
        var plus = position
        var minus = position
        plus[index] += epsilon
        minus[index] -= epsilon
        return (triangleGasEvaluation(plus).value - triangleGasEvaluation(minus).value) / (2 * epsilon)
    }
}

private func run(mode: String) throws -> Output {
    let outerLimit = mode == "frozen" ? 1 : 64
    var outputs: [CaseOutput] = []

    let freeGrab = Problem(
        masses: [1],
        timeStep: 0.1,
        predicted: [-0.1],
        energy: { [QuadraticPotential(stiffness: 100, restValue: -0.2).evaluate(value: $0[0], gradient: [1])] },
        walls: [],
        domain: { _ in true }
    )
    let free = solve(problem: freeGrab, initial: [0.3], outerLimit: outerLimit)
    outputs.append(CaseOutput(name: "free-spring", values: [
        "position": free.position[0], "balance": free.balanceResidual
    ], vector: nil))

    let pressing = Problem(
        masses: [1],
        timeStep: 0.1,
        predicted: [-0.1],
        energy: freeGrab.energy,
        walls: [Wall(coordinate: 0, minimum: 0)],
        domain: { $0[0] >= -1e-12 }
    )
    let pressed = solve(problem: pressing, initial: [0.3], outerLimit: outerLimit)
    outputs.append(CaseOutput(name: "grab-spring-pressing-wall", values: [
        "position": pressed.position[0], "reaction": pressed.reactionForces[0],
        "balance": pressed.balanceResidual, "gap": pressed.minimumGap,
        "complementarity": pressed.complementarityResidual
    ], vector: nil))

    let releasing = Problem(
        masses: [1],
        timeStep: 0.1,
        predicted: [-0.1],
        energy: { [QuadraticPotential(stiffness: 100, restValue: 0.2).evaluate(value: $0[0], gradient: [1])] },
        walls: [Wall(coordinate: 0, minimum: 0)],
        domain: { $0[0] >= -1e-12 }
    )
    let released = solve(problem: releasing, initial: [0], outerLimit: outerLimit)
    outputs.append(CaseOutput(name: "grab-spring-releasing-wall", values: [
        "position": released.position[0], "reaction": released.reactionForces[0],
        "balance": released.balanceResidual, "gap": released.minimumGap,
        "complementarity": released.complementarityResidual
    ], vector: nil))

    let piston = pistonProblem(nRT: 0.3, outsidePressure: 1.2)
    let pistonResult = solve(problem: piston, initial: [0.8], outerLimit: outerLimit)
    outputs.append(CaseOutput(name: "dry-gas-piston", values: [
        "position": pistonResult.position[0], "balance": pistonResult.balanceResidual,
        "iterations": Double(pistonResult.outerIterations)
    ], vector: nil))

    let wallPiston = pistonProblem(nRT: 0.3, outsidePressure: 1.2, wallMinimum: 0.36)
    let wallPistonResult = solve(problem: wallPiston, initial: [0.8], outerLimit: outerLimit)
    outputs.append(CaseOutput(name: "dry-gas-piston-wall", values: [
        "position": wallPistonResult.position[0], "reaction": wallPistonResult.reactionForces[0],
        "balance": wallPistonResult.balanceResidual, "gap": wallPistonResult.minimumGap,
        "complementarity": wallPistonResult.complementarityResidual
    ], vector: nil))

    let changed = pistonProblem(nRT: 0.55, outsidePressure: 2.1)
    let oldParameterEquilibrium = solve(problem: piston, initial: [0.8], outerLimit: 64)
    let changedResult = solve(problem: changed, initial: oldParameterEquilibrium.position, outerLimit: outerLimit)
    outputs.append(CaseOutput(name: "dry-gas-rebalanced-parameters", values: [
        "position": changedResult.position[0], "balance": changedResult.balanceResidual,
        "iterations": Double(changedResult.outerIterations)
    ], vector: nil))

    let triangle = [0.0, 0.0, 1.0, 0.0, 0.2, 0.8]
    let triangleEvaluation = triangleGasEvaluation(triangle)
    let analyticGradient = triangleEvaluation.gradient.map { triangleEvaluation.u * $0 }
    let finiteDifference = finiteDifferenceTriangleGradient(at: triangle)
    let forces = analyticGradient.map { -$0 }
    let netForceX = forces[0] + forces[2] + forces[4]
    let netForceY = forces[1] + forces[3] + forces[5]
    let torque = triangle[0] * forces[1] - triangle[1] * forces[0]
        + triangle[2] * forces[3] - triangle[3] * forces[2]
        + triangle[4] * forces[5] - triangle[5] * forces[4]
    outputs.append(CaseOutput(name: "triangle-nonlinear-volume", values: [
        "area": triangleArea(triangle), "energy": triangleEvaluation.value,
        "netForceX": netForceX, "netForceY": netForceY, "torque": torque,
        "finiteDifferenceError": zip(analyticGradient, finiteDifference).map { abs($0 - $1) }.max() ?? .infinity
    ], vector: analyticGradient))

    let zeroGas = GasPotential(nRT: 0, outsidePressure: 1.7, referenceVolume: .nan)
        .evaluate(volume: 0.42, volumeGradient: [1])
    outputs.append(CaseOutput(name: "zero-moles-no-log", values: [
        "energy": zeroGas.value, "u": zeroGas.u, "k": zeroGas.k,
        "finite": zeroGas.value.isFinite ? 1 : 0
    ], vector: nil))

    return Output(mode: mode, cases: outputs)
}

let arguments = CommandLine.arguments
guard arguments.count == 3, arguments[1] == "--mode", ["frozen", "nonlinear"].contains(arguments[2]) else {
    FileHandle.standardError.write(Data("usage: prototype --mode frozen|nonlinear\n".utf8))
    exit(64)
}

do {
    let output = try run(mode: arguments[2])
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(output), as: UTF8.self))
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
