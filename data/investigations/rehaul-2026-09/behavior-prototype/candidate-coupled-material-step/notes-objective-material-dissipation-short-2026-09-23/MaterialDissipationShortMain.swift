import Foundation

private struct Snapshot: Encodable {
    let positionsMeters: [[Double]]
    let previousPositionsMeters: [[Double]]
    let velocitiesMetersPerSecond: [[Double]]
    let inverseMassesPerKilogram: [Double]
}
private struct Energy: Encodable {
    let kineticJ: Double
    let membraneEdgeJ: Double
    let neckEdgeJ: Double
    let knotJ: Double
    let triangleJ: Double
    let sharedAreaJ: Double
    let contactJ: Double
    let grabJ: Double
    var mechanicalWithoutGrabJ: Double { kineticJ + membraneEdgeJ + neckEdgeJ + knotJ + triangleJ + sharedAreaJ + contactJ }
    var mechanicalIncludingGrabJ: Double { mechanicalWithoutGrabJ + grabJ }
    enum CodingKeys: String, CodingKey {
        case kineticJ, membraneEdgeJ, neckEdgeJ, knotJ, triangleJ, sharedAreaJ, contactJ, grabJ
        case mechanicalWithoutGrabJ, mechanicalIncludingGrabJ
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(kineticJ, forKey: .kineticJ)
        try values.encode(membraneEdgeJ, forKey: .membraneEdgeJ)
        try values.encode(neckEdgeJ, forKey: .neckEdgeJ)
        try values.encode(knotJ, forKey: .knotJ)
        try values.encode(triangleJ, forKey: .triangleJ)
        try values.encode(sharedAreaJ, forKey: .sharedAreaJ)
        try values.encode(contactJ, forKey: .contactJ)
        try values.encode(grabJ, forKey: .grabJ)
        try values.encode(mechanicalWithoutGrabJ, forKey: .mechanicalWithoutGrabJ)
        try values.encode(mechanicalIncludingGrabJ, forKey: .mechanicalIncludingGrabJ)
    }
}
private struct Substep: Encodable {
    let frame: Int
    let substep: Int
    let before: Energy
    let after: Energy
    let mechanicalChangeJ: Double
    let airDragWorkJ: Double
    let materialDissipationPotentialJ: Double
    let materialDissipationWorkJ: Double
    let trianglePolarRotationAnglesDegrees: [Double]
    let maximumParticleDisplacementMeters: Double
    let maximumParticleDisplacementVertex: Int
    let maximumParticleSpeedMetersPerSecond: Double
    let maximumParticleSpeedVertex: Int
    let massWeightedSpeedRMSMetersPerSecond: Double
    let fixedPointMaximumDisplacementMeters: Double
    let velocityReconstructionMaximumErrorMetersPerSecond: Double
    let strictCrossings: Int
    let invertedTriangles: Int
    let stopReason: String
    let failure: String?
}
private struct Frame: Encodable {
    let frame: Int
    let areaSquareMeters: Double
    let holeAreaSquareMeters: Double
    let contactEnergyJ: Double
    let triangleEnergyJ: Double
    let kineticEnergyJ: Double
    let mechanicalEnergyJ: Double
    let grabVertexPositionMeters: [Double]
    let grabVertexDisplacementFromF264Meters: Double
    let maximumFrameDisplacementMeters: Double
    let maximumFrameDisplacementVertex: Int
    let boundaryRigidRemovedDeformationFromNormalMeters: Double
    let boundaryRigidRemovedDeformationFromF264Meters: Double
    let boundarySpeedRMSMetersPerSecond: Double
    let boundarySpeedMaxMetersPerSecond: Double
    let massWeightedSpeedRMSMetersPerSecond: Double
    let strictCrossings: Int
    let invertedTriangles: Int
    let positionsMeters: [[Double]]?
}
private struct FirstFailure: Encodable {
    let frame: Int
    let substep: Int
    let stopReason: String
    let failure: String?
    let strictCrossings: Int
    let invertedTriangles: Int
    let entryState: Snapshot
    let returnedState: Snapshot
}
private struct Report: Encodable {
    let date: String
    let kernelSourceCommit: String
    let sourceSnapshotCommit: String
    let sourceSnapshotPath: String
    let materialRelaxationTimeSeconds: Double
    let variant: String
    let totalMassKg: Double
    let freeMassKg: Double
    let airDragCoefficient: Double
    let allocatedAirDragCoefficientSum: Double
    let dampingRatePerSecond: Double
    let normalAreaSquareMeters: Double
    let fixedSupportVertices: [Int]
    let f264PositionJumpMeters: Double
    let f264VelocityJumpMetersPerSecond: Double
    let f264WithGrab: Energy
    let f264AfterGrabRemoval: Energy
    let executionStatus: String
    let firstFailure: FirstFailure?
    let substeps: [Substep]
    let frames: [Frame]
}

@main
private enum ReleaseInertiaDragMain {
    static let h = 1.0 / 240.0
    static let kernelCommit = "56a5d4c37f6f77fa58ae9efdde4a81e452d9bcc2"
    static let tau = 0.04
    static let framePositions: Set<Int> = [264, 265, 266, 267, 284]

    static func vectors(_ value: Any) -> [Vec2] {
        (value as! [[NSNumber]]).map { Vec2(x: $0[0].doubleValue, y: $0[1].doubleValue) }
    }
    static func pairs(_ values: [Vec2]) -> [[Double]] { values.map { [$0.x, $0.y] } }
    static func storedState(_ value: Any) -> (positions: [Vec2], previous: [Vec2], velocities: [Vec2]) {
        let item = value as! [String: Any]
        return (vectors(item["positionsMeters"]!), vectors(item["previousPositionsMeters"]!), vectors(item["velocitiesMetersPerSecond"]!))
    }
    static func snapshot(_ state: ParticleState) -> Snapshot {
        Snapshot(positionsMeters: pairs(state.positions), previousPositionsMeters: pairs(state.previousPositions),
                 velocitiesMetersPerSecond: pairs(state.velocities), inverseMassesPerKilogram: state.inverseMasses)
    }
    static func energy(_ kernel: Kernel, grab: GrabConstraint?) -> Energy {
        let positions = kernel.state.positions
        var kinetic = 0.0
        for index in positions.indices where kernel.state.inverseMasses[index] > 0.0 {
            kinetic += 0.5 / kernel.state.inverseMasses[index] * kernel.state.velocities[index].lengthSquared
        }
        var membrane = 0.0, neck = 0.0, knot = 0.0
        for constraint in kernel.reference.distanceConstraints {
            let length = (positions[constraint.i] - positions[constraint.j]).length
            if length <= kernel.parameters.geometryTolerance { continue }
            let residual = length - constraint.restLength
            if constraint.region != .knot && residual <= 0.0 { continue }
            let value = 0.5 * residual * residual / constraint.compliance
            switch constraint.region {
            case .membrane: membrane += value
            case .neck: neck += value
            case .knot: knot += value
            }
        }
        let triangle = kernel.reference.triangleConstraints.reduce(0.0) { $0 + $1.compressionResistantEvaluation(positions: positions)!.energy }
        let actualArea = Geometry.netArea(positions: positions, rings: kernel.reference.rings)
        let sharedArea = 0.5 * pow(actualArea - kernel.areaGoal, 2) / kernel.parameters.areaCompliance
        var dofByParticle = Array(repeating: -1, count: positions.count)
        var dofCount = 0
        for index in positions.indices where kernel.state.inverseMasses[index] > 0.0 {
            dofByParticle[index] = dofCount
            dofCount += 2
        }
        let contact = BoundaryIntegratedContact.evaluate(
            positions: positions, restPositions: kernel.reference.restPositions, rings: kernel.reference.rings,
            shearModulusMu2D: kernel.reference.triangleConstraints[0].shearModulusMu2D,
            dofByParticle: dofByParticle, dofCount: dofCount
        ).energy
        let grabEnergy = grab.map { 0.5 * (positions[$0.vertex] - $0.target).lengthSquared / $0.compliance } ?? 0.0
        return Energy(kineticJ: kinetic, membraneEdgeJ: membrane, neckEdgeJ: neck, knotJ: knot,
                      triangleJ: triangle, sharedAreaJ: sharedArea, contactJ: contact, grabJ: grabEnergy)
    }
    static func materialDissipation(before: [Vec2], after: [Vec2], reference: ReferenceShape) -> (Double, Double, [Double]) {
        let rawReference = reference.inflationReferenceGeometry!.positions(at: 0.5)
        var potential = 0.0
        var work = 0.0
        var polarAngles: [Double] = []
        polarAngles.reserveCapacity(reference.triangleConstraints.count)
        for triangle in reference.triangleConstraints {
            let metric = triangle.metric(referencePositions: rawReference)
            func columns(_ positions: [Vec2]) -> (Vec2, Vec2) {
                let e1 = positions[triangle.i1] - positions[triangle.i0]
                let e2 = positions[triangle.i2] - positions[triangle.i0]
                return (e1 * metric.inv00 + e2 * metric.inv10, e1 * metric.inv01 + e2 * metric.inv11)
            }
            let (start0, start1) = columns(before)
            let (end0, end1) = columns(after)
            let change0 = end0 - start0
            let change1 = end1 - start1
            let residual0 = Vec2.dot(start0, change0)
            let residual1 = Vec2.dot(start1, change1)
            let residual2 = (Vec2.dot(start0, change1) + Vec2.dot(start1, change0)) / sqrt(2.0)
            let squared = residual0 * residual0 + residual1 * residual1 + residual2 * residual2
            let weighted = triangle.shearModulusMu2D * tau * metric.referenceArea * squared / h
            potential += 0.5 * weighted
            work -= weighted

            let determinant = Vec2.cross(start0, start1)
            precondition(determinant > 0.0)
            let inverse00 = start1.y / determinant
            let inverse01 = -start1.x / determinant
            let inverse10 = -start0.y / determinant
            let inverse11 = start0.x / determinant
            let relative00 = end0.x * inverse00 + end1.x * inverse10
            let relative01 = end0.x * inverse01 + end1.x * inverse11
            let relative10 = end0.y * inverse00 + end1.y * inverse10
            let relative11 = end0.y * inverse01 + end1.y * inverse11
            polarAngles.append(atan2(relative10 - relative01, relative00 + relative11) * 180.0 / .pi)
        }
        precondition(work <= 0.0 && potential >= 0.0)
        return (potential, work, polarAngles)
    }
    static func frame(_ number: Int, kernel: Kernel, asset: ProbeAsset, initial: [Vec2], previous: [Vec2], grabVertex: Int, freeMass: Double) -> Frame {
        let positions = kernel.state.positions
        let boundary = Array(positions.prefix(asset.raw.vertexCount))
        let boundaryVelocities = Array(kernel.state.velocities.prefix(asset.raw.vertexCount))
        let e = energy(kernel, grab: nil)
        let displacements = zip(positions, previous).map { ($0 - $1).length }
        let maxMove = displacements.max() ?? 0.0
        return Frame(frame: number, areaSquareMeters: ProbeGeometry.netArea(positions, loops: asset.rings),
                     holeAreaSquareMeters: ProbeGeometry.holeArea(positions, loops: asset.rings),
                     contactEnergyJ: e.contactJ, triangleEnergyJ: e.triangleJ,
                     kineticEnergyJ: e.kineticJ, mechanicalEnergyJ: e.mechanicalWithoutGrabJ,
                     grabVertexPositionMeters: [positions[grabVertex].x, positions[grabVertex].y],
                     grabVertexDisplacementFromF264Meters: (positions[grabVertex] - initial[grabVertex]).length,
                     maximumFrameDisplacementMeters: maxMove, maximumFrameDisplacementVertex: displacements.firstIndex(of: maxMove) ?? 0,
                     boundaryRigidRemovedDeformationFromNormalMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: asset.normal, masses: asset.masses),
                     boundaryRigidRemovedDeformationFromF264Meters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: Array(initial.prefix(asset.raw.vertexCount)), masses: asset.masses),
                     boundarySpeedRMSMetersPerSecond: sqrt(boundaryVelocities.reduce(0.0) { $0 + $1.lengthSquared } / Double(boundaryVelocities.count)),
                     boundarySpeedMaxMetersPerSecond: boundaryVelocities.map(\.length).max() ?? 0.0,
                     massWeightedSpeedRMSMetersPerSecond: sqrt(2.0 * e.kineticJ / freeMass),
                     strictCrossings: ProbeGeometry.trueCrossings(positions, loops: asset.rings).count,
                     invertedTriangles: ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles).invertedCount,
                     positionsMeters: framePositions.contains(number) ? pairs(positions) : nil)
    }
    static func run(asset: ProbeAsset, entry: [String: Any], massInput: [String: Any], variant: String) throws -> Report {
        let normalArea = (massInput["normal_net_area_m2"] as! NSNumber).doubleValue
        let measuredArea = ProbeGeometry.netArea(asset.materialNormal, loops: asset.rings)
        precondition(abs(normalArea - measuredArea) < 1e-10)
        let latexMass = (massInput["latex_mass_kg"] as! NSNumber).doubleValue
        let actualMass = (massInput["standard_inertial_mass_total_kg"] as! NSNumber).doubleValue
        let rho = (massInput["default_air_density_kg_m3"] as! NSNumber).doubleValue
        let cd = 0.47
        let c = 0.5 * rho * cd * normalArea
        let totalMass = actualMass
        let drag = c
        let damping = 0.0
        let saved = storedState(entry["f264ResultState"]!)
        let releaseEntry = storedState(entry["f265EntryState"]!)
        let positionJump = zip(saved.positions, releaseEntry.positions).map { ($0 - $1).length }.max() ?? 0.0
        let velocityJump = zip(saved.velocities, releaseEntry.velocities).map { ($0 - $1).length }.max() ?? 0.0
        precondition(positionJump == 0.0 && velocityJump == 0.0)
        let supports = (entry["fixedSupportVertices"] as! [NSNumber]).map(\.intValue)
        let grabVertex = (entry["grabVertex"] as! NSNumber).intValue
        let grabTarget = vectors([entry["f264GrabTargetMeters"]!])[0]
        let grab = GrabConstraint(vertex: grabVertex, target: grabTarget)
        var reference = try asset.makeSharedInflationReference()
        reference.distanceConstraints = reference.distanceConstraints.filter { $0.region == .knot }
        var state = asset.makeMaterialState(frame: .normal)
        state.positions = saved.positions
        state.previousPositions = saved.previous
        state.velocities = saved.velocities
        for index in state.inverseMasses.indices { state.inverseMasses[index] *= latexMass / totalMass }
        for vertex in supports { state.inverseMasses[vertex] = 0.0 }
        let freeMass = state.inverseMasses.reduce(0.0) { $0 + ($1 > 0.0 ? 1.0 / $1 : 0.0) }
        let parameters = KernelParameters(dampingRate: damping, airDragCoefficient: drag, materialRelaxationTime: tau)
        var kernel = try Kernel(state: state, reference: reference, parameters: parameters)
        kernel.setFill(0.5)
        let withGrab = energy(kernel, grab: grab)
        kernel.setGrab(nil)
        let afterRemoval = energy(kernel, grab: nil)
        precondition(reference.distanceConstraints.count == 1 && reference.distanceConstraints[0].region == .knot)
        precondition(reference.triangleConstraints.allSatisfy { $0.shearModulusMu2D == reference.triangleConstraints[0].shearModulusMu2D })
        var rows: [Substep] = []
        var frames: [Frame] = [frame(264, kernel: kernel, asset: asset, initial: saved.positions, previous: saved.positions, grabVertex: grabVertex, freeMass: freeMass)]
        var firstFailure: FirstFailure?
        for frameNumber in 265...284 {
            let frameStart = kernel.state.positions
            for substep in 0..<2 {
                let beforeState = kernel.state
                let beforeEnergy = energy(kernel, grab: nil)
                let result = try kernel.stepGlobalMaterialExperiment(
                    dt: h, substeps: 1, gravity: .zero, ground: nil,
                    areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier,
                    shapeEnergy: .compressionResistant
                )
                let afterEnergy = energy(kernel, grab: nil)
                let moves = zip(kernel.state.positions, beforeState.positions).map { ($0 - $1).length }
                let maxMove = moves.max() ?? 0.0
                let speeds = kernel.state.velocities.map(\.length)
                let maxSpeed = speeds.max() ?? 0.0
                let airWork = -zip(kernel.airDragCoefficients, speeds).reduce(0.0) { $0 + $1.0 * pow($1.1, 3) * h }
                let (materialPotential, materialWork, polarAngles) = materialDissipation(before: beforeState.positions, after: kernel.state.positions, reference: reference)
                let fixedMaximum = supports.map { (kernel.state.positions[$0] - beforeState.positions[$0]).length }.max() ?? 0.0
                let velocityError = kernel.state.positions.indices.filter { kernel.state.inverseMasses[$0] > 0.0 }.map {
                    ((kernel.state.positions[$0] - beforeState.positions[$0]) / h - kernel.state.velocities[$0]).length
                }.max() ?? 0.0
                let crossings = ProbeGeometry.trueCrossings(kernel.state.positions, loops: asset.rings).count
                let inverted = ProbeGeometry.triangleMeasurement(current: kernel.state.positions, reference: asset.materialNormal, triangles: asset.materialTriangles).invertedCount
                rows.append(Substep(frame: frameNumber, substep: substep, before: beforeEnergy, after: afterEnergy,
                    mechanicalChangeJ: afterEnergy.mechanicalWithoutGrabJ - beforeEnergy.mechanicalWithoutGrabJ,
                    airDragWorkJ: airWork, materialDissipationPotentialJ: materialPotential,
                    materialDissipationWorkJ: materialWork, trianglePolarRotationAnglesDegrees: polarAngles,
                    maximumParticleDisplacementMeters: maxMove,
                    maximumParticleDisplacementVertex: moves.firstIndex(of: maxMove) ?? 0,
                    maximumParticleSpeedMetersPerSecond: maxSpeed, maximumParticleSpeedVertex: speeds.firstIndex(of: maxSpeed) ?? 0,
                    massWeightedSpeedRMSMetersPerSecond: sqrt(2.0 * afterEnergy.kineticJ / freeMass),
                    fixedPointMaximumDisplacementMeters: fixedMaximum,
                    velocityReconstructionMaximumErrorMetersPerSecond: velocityError,
                    strictCrossings: crossings, invertedTriangles: inverted,
                    stopReason: result.stopReason.rawValue, failure: result.failure?.rawValue))
                let allowed = result.failure == nil && (result.stopReason == .completed || result.stopReason == .converged) && crossings == 0 && inverted == 0
                if !allowed {
                    firstFailure = FirstFailure(frame: frameNumber, substep: substep,
                        stopReason: result.stopReason.rawValue, failure: result.failure?.rawValue,
                        strictCrossings: crossings, invertedTriangles: inverted,
                        entryState: snapshot(beforeState), returnedState: snapshot(kernel.state))
                    break
                }
            }
            frames.append(frame(frameNumber, kernel: kernel, asset: asset, initial: saved.positions, previous: frameStart, grabVertex: grabVertex, freeMass: freeMass))
            if firstFailure != nil { break }
        }
        return Report(date: "2026-09-23", kernelSourceCommit: kernelCommit,
            sourceSnapshotCommit: entry["sourceFullDCommit"] as! String, sourceSnapshotPath: entry["sourceFullDPath"] as! String,
            materialRelaxationTimeSeconds: tau, variant: "tau-0.04", totalMassKg: totalMass, freeMassKg: freeMass, airDragCoefficient: drag,
            allocatedAirDragCoefficientSum: kernel.airDragCoefficients.reduce(0.0, +),
            dampingRatePerSecond: damping, normalAreaSquareMeters: normalArea,
            fixedSupportVertices: supports, f264PositionJumpMeters: positionJump, f264VelocityJumpMetersPerSecond: velocityJump,
            f264WithGrab: withGrab, f264AfterGrabRemoval: afterRemoval,
            executionStatus: firstFailure == nil && rows.count == 40 ? "ran-to-40-substeps" : "failed",
            firstFailure: firstFailure, substeps: rows, frames: frames)
    }
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5 else {
            throw NSError(domain: "MaterialDissipationShort", code: 1, userInfo: [NSLocalizedDescriptionKey: "usage: tool assets-dir entry-json mass-json output-json"])
        }
        let asset = try AssetAdapter.load(URL(fileURLWithPath: args[1]).appendingPathComponent("notes.balloonmesh"))
        let entry = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String: Any]
        let mass = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[3]))) as! [String: Any]
        let report = try run(asset: asset, entry: entry, massInput: mass, variant: "tau-0.04")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: URL(fileURLWithPath: args[4]), options: .atomic)
        print("variant=\(report.variant) status=\(report.executionStatus) rows=\(report.substeps.count) startJ=\(report.f264AfterGrabRemoval.mechanicalWithoutGrabJ) endJ=\(report.substeps.last!.after.mechanicalWithoutGrabJ) firstFailure=\(report.firstFailure?.stopReason ?? "none")")
    }
}
