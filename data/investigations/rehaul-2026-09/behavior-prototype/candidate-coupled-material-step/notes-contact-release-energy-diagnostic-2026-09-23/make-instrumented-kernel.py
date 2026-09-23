#!/usr/bin/env python3
"""Insert temporary substep energy logging into an exact copy of Kernel.swift."""

import argparse
from pathlib import Path


def replace_once(source, old, new):
    if source.count(old) != 1:
        raise ValueError(f"Expected one instrumentation anchor, found {source.count(old)}: {old[:90]}")
    return source.replace(old, new, 1)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    source = args.source.read_text()
    source = replace_once(
        source,
        "    private static let globalMaterialCorrectionTolerance = 1e-7 // m\n",
        "    private static let globalMaterialCorrectionTolerance = 1e-7 // m\n    nonisolated(unsafe) private static var releaseDiagnosticFrame = 0\n",
    )
    source = replace_once(
        source,
        "        let started = Date().timeIntervalSinceReferenceDate\n        let outerIterationBudget = 8\n",
        "        let started = Date().timeIntervalSinceReferenceDate\n        Self.releaseDiagnosticFrame += 1\n        let diagnosticFrame = Self.releaseDiagnosticFrame\n        let outerIterationBudget = 8\n",
    )
    source = replace_once(
        source,
        "            stopReason = .completed\n            updateActiveInflationReference()\n            let substepStart = state.positions\n            let damping = exp(-parameters.dampingRate * h)\n",
        "            stopReason = .completed\n            updateActiveInflationReference()\n            let substepStart = state.positions\n            releaseDiagnosticRecord(frame: diagnosticFrame, substep: substepIndex, boundary: \"begin\", h: h, substepStart: nil, selfContactKappas: selfContactKappas)\n            let damping = exp(-parameters.dampingRate * h)\n",
    )
    source = replace_once(
        source,
        "            state.previousPositions = substepStart\n            completedSubsteps += 1\n\n            if !state.positions.allSatisfy",
        "            state.previousPositions = substepStart\n            completedSubsteps += 1\n            releaseDiagnosticRecord(frame: diagnosticFrame, substep: substepIndex, boundary: \"end\", h: h, substepStart: substepStart, selfContactKappas: selfContactKappas)\n\n            if !state.positions.allSatisfy",
    )
    source += r'''

// Temporary diagnostic only. This extension is generated outside the tracked Kernel file.
extension Kernel {
    private func releaseDiagnosticRecord(frame: Int, substep: Int, boundary: String, h: Double, substepStart: [Vec2]?, selfContactKappas: [Double]?) {
        guard (263...284).contains(frame) else { return }
        guard let path = getenv("BALLOON_RELEASE_ENERGY_JSONL") else { return }
        let positions = state.positions
        var kinetic = 0.0
        var freeMass = 0.0
        for particle in positions.indices where state.inverseMasses[particle] > 0.0 {
            let mass = 1.0 / state.inverseMasses[particle]
            kinetic += 0.5 * mass * state.velocities[particle].lengthSquared
            freeMass += mass
        }
        var edge = 0.0
        for constraint in reference.distanceConstraints {
            let length = (positions[constraint.i] - positions[constraint.j]).length
            if length <= parameters.geometryTolerance { continue }
            let residual = length - constraint.restLength
            if constraint.region != .knot && residual <= 0.0 { continue }
            edge += 0.5 * residual * residual / constraint.compliance
        }
        var material = 0.0
        for index in reference.triangleConstraints.indices {
            let evaluation = reference.triangleConstraints[index].compressionResistantEvaluation(positions: positions, metric: activeShapeMetrics[index])!
            material += evaluation.energy
        }
        var gradients = Array(repeating: Vec2.zero, count: positions.count)
        let actualArea = orientedNetAreaAndGradients(positions: positions, gradients: &gradients)
        let areaResidual = actualArea - areaGoal
        let sharedArea = 0.5 * areaResidual * areaResidual / parameters.areaCompliance
        var contact = 0.0
        if let selfContactKappas {
            for pair in selfContactPairs {
                let distance = SelfContactBarrier.pointEdgeDistance(vertex: positions[pair.vertex], edge0: positions[pair.edge0], edge1: positions[pair.edge1])!
                if distance.distance < SelfContactBarrier.activationDistance {
                    contact += SelfContactBarrier.evaluate(distance: distance.distance, stiffnessKappa: selfContactKappas[pair.vertex]).energy
                }
            }
        }
        var grabEnergy = 0.0
        if let grab, state.inverseMasses[grab.vertex] > 0.0 {
            grabEnergy = 0.5 * (positions[grab.vertex] - grab.target).lengthSquared / grab.compliance
        }
        let potential = edge + material + sharedArea + contact + grabEnergy
        let ungrabbedMechanical = kinetic + edge + material + sharedArea + contact
        let totalMechanical = ungrabbedMechanical + grabEnergy
        let (dofByParticle, dofCount) = makeFreeDOFMap()
        let exactPotential = globalEnergy(positions: positions, inertialTarget: positions, h: h, dofByParticle: dofByParticle, dofCount: dofCount, areaCoupling: .sharedCavity, selfContactKappas: selfContactKappas, shapeEnergy: .compressionResistant)
        var maximumVelocityReconstructionError = 0.0
        var maximumFixedPointDisplacement = 0.0
        if let substepStart {
            for particle in positions.indices {
                if state.inverseMasses[particle] > 0.0 {
                    let derived = (positions[particle] - substepStart[particle]) / h
                    maximumVelocityReconstructionError = max(maximumVelocityReconstructionError, (derived - state.velocities[particle]).length)
                } else {
                    maximumFixedPointDisplacement = max(maximumFixedPointDisplacement, (positions[particle] - substepStart[particle]).length)
                }
            }
        }
        let row: [String: Any] = [
            "frame": frame, "substep": substep, "boundary": boundary, "hSeconds": h,
            "freeMassKg": freeMass, "dampingRatePerSecond": parameters.dampingRate,
            "kineticJ": kinetic, "edgeJ": edge, "materialJ": material,
            "sharedAreaJ": sharedArea, "contactJ": contact, "grabJ": grabEnergy,
            "potentialJ": potential, "exactPotentialJ": exactPotential,
            "componentResidualJ": potential - exactPotential,
            "ungrabbedMechanicalJ": ungrabbedMechanical,
            "totalMechanicalEnergyJ": totalMechanical,
            "maximumVelocityReconstructionErrorMetersPerSecond": maximumVelocityReconstructionError,
            "maximumFixedPointDisplacementMeters": maximumFixedPointDisplacement,
            "positionsMeters": positions.map { [$0.x, $0.y] },
            "velocitiesMetersPerSecond": state.velocities.map { [$0.x, $0.y] },
        ]
        let data = try! JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
        let url = URL(fileURLWithPath: String(cString: path))
        if !FileManager.default.fileExists(atPath: url.path) { _ = FileManager.default.createFile(atPath: url.path, contents: nil) }
        let handle = try! FileHandle(forWritingTo: url)
        try! handle.seekToEnd()
        try! handle.write(contentsOf: data)
        try! handle.write(contentsOf: Data([0x0a]))
        try! handle.close()
    }
}
'''
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(source)


if __name__ == "__main__":
    main()
