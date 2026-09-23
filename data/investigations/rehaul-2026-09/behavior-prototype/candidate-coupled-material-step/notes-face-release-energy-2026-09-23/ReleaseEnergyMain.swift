import Foundation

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
    let maximumParticleDisplacementMeters: Double
    let maximumParticleDisplacementVertex: Int
    let maximumParticleSpeedMetersPerSecond: Double
    let maximumParticleSpeedVertex: Int
    let maximumParticleSpeedMassKg: Double
    let massWeightedSpeedRMSMetersPerSecond: Double
    let externalWorkJ: Double
    let fixedSupportWorkJ: Double
    let fixedPointMaximumDisplacementMeters: Double
    let velocityReconstructionMaximumErrorMetersPerSecond: Double
    let stopReason: String
}

private struct FrameMatch: Encodable {
    let frame: Int
    let maximumPositionDifferenceMeters: Double
    let maximumVelocityDifferenceMetersPerSecond: Double
    let maximumFrameDisplacementMeters: Double
    let maximumFrameDisplacementVertex: Int
}

private struct Report: Encodable {
    let sourceCommit: String
    let variant: String
    let snapshotSource: String
    let f264WithGrab: Energy
    let f264AfterGrabRemoval: Energy
    let f264PositionJumpMeters: Double
    let f264VelocityJumpMetersPerSecond: Double
    let freeMassKg: Double
    let fixedSupportVertices: [Int]
    let substeps: [Substep]
    let frameMatches: [FrameMatch]
}

@main
private enum ReleaseEnergyMain {
    static let dt = 1.0 / 120.0
    static let substepDuration = dt / 2.0

    static func vectors(_ value: Any) -> [Vec2] {
        (value as! [[NSNumber]]).map { Vec2(x: $0[0].doubleValue, y: $0[1].doubleValue) }
    }

    static func snapshot(_ value: Any) -> (positions: [Vec2], previous: [Vec2], velocities: [Vec2]) {
        let object = value as! [String: Any]
        return (vectors(object["positionsMeters"]!), vectors(object["previousPositionsMeters"]!), vectors(object["velocitiesMetersPerSecond"]!))
    }

    static func energy(_ kernel: Kernel, grab: GrabConstraint?) -> Energy {
        let positions = kernel.state.positions
        var kinetic = 0.0
        for index in positions.indices where kernel.state.inverseMasses[index] > 0.0 {
            let mass = 1.0 / kernel.state.inverseMasses[index]
            kinetic += 0.5 * mass * kernel.state.velocities[index].lengthSquared
        }
        var membrane = 0.0
        var neck = 0.0
        var knot = 0.0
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
        let triangle = kernel.reference.triangleConstraints.reduce(0.0) { partial, constraint in
            partial + constraint.compressionResistantEvaluation(positions: positions)!.energy
        }
        let actualArea = Geometry.netArea(positions: positions, rings: kernel.reference.rings)
        let residual = actualArea - kernel.areaGoal
        let sharedArea = 0.5 * residual * residual / kernel.parameters.areaCompliance
        var dofByParticle = Array(repeating: -1, count: positions.count)
        var dofCount = 0
        for index in positions.indices where kernel.state.inverseMasses[index] > 0.0 {
            dofByParticle[index] = dofCount
            dofCount += 2
        }
        let contact = BoundaryIntegratedContact.evaluate(
            positions: positions, restPositions: kernel.reference.restPositions,
            rings: kernel.reference.rings,
            shearModulusMu2D: kernel.reference.triangleConstraints[0].shearModulusMu2D,
            dofByParticle: dofByParticle, dofCount: dofCount
        ).energy
        let grabEnergy = grab.map { 0.5 * (positions[$0.vertex] - $0.target).lengthSquared / $0.compliance } ?? 0.0
        return Energy(kineticJ: kinetic, membraneEdgeJ: membrane, neckEdgeJ: neck, knotJ: knot,
                      triangleJ: triangle, sharedAreaJ: sharedArea, contactJ: contact, grabJ: grabEnergy)
    }

    static func run(asset: ProbeAsset, path: URL, variant: String) throws -> Report {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as! [String: Any]
        let frames = object["frames"] as! [[String: Any]]
        let f264 = frames[264]
        let saved = snapshot(f264["resultState"]!)
        let releaseEntry = snapshot(frames[265]["entryState"]!)
        let positionJump = zip(saved.positions, releaseEntry.positions).map { ($0 - $1).length }.max() ?? 0.0
        let velocityJump = zip(saved.velocities, releaseEntry.velocities).map { ($0 - $1).length }.max() ?? 0.0
        let supports = (object["fixedSupportVertices"] as! [NSNumber]).map(\.intValue)
        let grabVertex = (object["grabVertex"] as! NSNumber).intValue
        let grabTarget = vectors([f264["targetMeters"]!])[0]
        let grab = GrabConstraint(vertex: grabVertex, target: grabTarget)
        var reference = try asset.makeSharedInflationReference()
        if variant == "face-only" { reference.distanceConstraints = reference.distanceConstraints.filter { $0.region == .knot } }
        var state = asset.makeMaterialState(frame: .normal)
        state.positions = saved.positions
        state.previousPositions = saved.previous
        state.velocities = saved.velocities
        for vertex in supports { state.inverseMasses[vertex] = 0.0 }
        let freeMass = state.inverseMasses.reduce(0.0) { $0 + ($1 > 0.0 ? 1.0 / $1 : 0.0) }
        var kernel = try Kernel(state: state, reference: reference)
        kernel.setFill(0.5)
        let withGrab = energy(kernel, grab: grab)
        kernel.setGrab(nil)
        let afterRemoval = energy(kernel, grab: nil)
        var rows: [Substep] = []
        var matches: [FrameMatch] = []
        for frame in 265...284 {
            let frameStart = kernel.state.positions
            for substep in 0..<2 {
                let beforeState = kernel.state
                let beforeEnergy = energy(kernel, grab: nil)
                let result = try kernel.stepGlobalMaterialExperiment(
                    dt: substepDuration, substeps: 1, gravity: .zero,
                    areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier,
                    shapeEnergy: .compressionResistant
                )
                let afterEnergy = energy(kernel, grab: nil)
                let fixedMaximum = supports.map { (kernel.state.positions[$0] - beforeState.positions[$0]).length }.max() ?? 0.0
                let velocityError = kernel.state.positions.indices.filter { kernel.state.inverseMasses[$0] > 0.0 }.map {
                    ((kernel.state.positions[$0] - beforeState.positions[$0]) / substepDuration - kernel.state.velocities[$0]).length
                }.max() ?? 0.0
                let maximumDisplacement = zip(kernel.state.positions, beforeState.positions).enumerated().max { ($0.element.0 - $0.element.1).length < ($1.element.0 - $1.element.1).length }!
                let maximumSpeed = kernel.state.velocities.enumerated().max { $0.element.length < $1.element.length }!
                rows.append(Substep(frame: frame, substep: substep, before: beforeEnergy, after: afterEnergy,
                                    mechanicalChangeJ: afterEnergy.mechanicalWithoutGrabJ - beforeEnergy.mechanicalWithoutGrabJ,
                                    maximumParticleDisplacementMeters: (maximumDisplacement.element.0 - maximumDisplacement.element.1).length,
                                    maximumParticleDisplacementVertex: maximumDisplacement.offset,
                                    maximumParticleSpeedMetersPerSecond: maximumSpeed.element.length,
                                    maximumParticleSpeedVertex: maximumSpeed.offset,
                                    maximumParticleSpeedMassKg: 1.0 / kernel.state.inverseMasses[maximumSpeed.offset],
                                    massWeightedSpeedRMSMetersPerSecond: sqrt(2.0 * afterEnergy.kineticJ / freeMass),
                                    externalWorkJ: 0.0, fixedSupportWorkJ: 0.0,
                                    fixedPointMaximumDisplacementMeters: fixedMaximum,
                                    velocityReconstructionMaximumErrorMetersPerSecond: velocityError,
                                    stopReason: result.stopReason.rawValue))
                guard result.failure == nil && (result.stopReason == .completed || result.stopReason == .converged) else {
                    throw NSError(domain: "ReleaseEnergy", code: frame, userInfo: [NSLocalizedDescriptionKey: "step failed at frame \(frame) substep \(substep)"])
                }
            }
            if let savedValue = frames[frame]["resultState"], !(savedValue is NSNull) {
                let savedFrame = frames[frame]
                let savedState = snapshot(savedFrame["resultState"]!)
                let positionDifference = zip(kernel.state.positions, savedState.positions).map { ($0 - $1).length }.max() ?? 0.0
                let velocityDifference = zip(kernel.state.velocities, savedState.velocities).map { ($0 - $1).length }.max() ?? 0.0
                let displacement = zip(kernel.state.positions, frameStart).enumerated().max { ($0.element.0 - $0.element.1).length < ($1.element.0 - $1.element.1).length }!
                matches.append(FrameMatch(frame: frame, maximumPositionDifferenceMeters: positionDifference,
                                          maximumVelocityDifferenceMetersPerSecond: velocityDifference,
                                          maximumFrameDisplacementMeters: (displacement.element.0 - displacement.element.1).length,
                                          maximumFrameDisplacementVertex: displacement.offset))
            }
        }
        return Report(sourceCommit: object["sourceCommit"] as! String, variant: variant, snapshotSource: path.path,
                      f264WithGrab: withGrab, f264AfterGrabRemoval: afterRemoval,
                      f264PositionJumpMeters: positionJump, f264VelocityJumpMetersPerSecond: velocityJump,
                      freeMassKg: freeMass, fixedSupportVertices: supports,
                      substeps: rows, frameMatches: matches)
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5 else { throw NSError(domain: "ReleaseEnergy", code: 1, userInfo: [NSLocalizedDescriptionKey: "usage: tool assets-dir face-json baseline-json output-json"]) }
        let asset = try AssetAdapter.load(URL(fileURLWithPath: args[1]).appendingPathComponent("notes.balloonmesh"))
        let reports = try [
            run(asset: asset, path: URL(fileURLWithPath: args[2]), variant: "face-only"),
            run(asset: asset, path: URL(fileURLWithPath: args[3]), variant: "with-boundary-edges")
        ]
        let output = try JSONEncoder().encode(reports)
        try output.write(to: URL(fileURLWithPath: args[4]))
        for report in reports {
            print("\(report.variant) releaseJ=\(report.f264AfterGrabRemoval.mechanicalWithoutGrabJ) after40J=\(report.substeps.last!.after.mechanicalWithoutGrabJ) maxMatch=\(report.frameMatches.map(\.maximumPositionDifferenceMeters).max()!)")
        }
    }
}
