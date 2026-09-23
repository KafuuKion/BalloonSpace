import Foundation

// D1: one real round normal balloon, zero gravity; a long straight wall starts ~20 mm to its left, pushes along +x at a
// constant speed for 1.0 s, then stops; 1.0 s more is observed. One JSON line per frame is appended as the run goes.

struct WallPushFrame: Codable {
    let frame: Int
    let timeSeconds: Double
    let wallOffsetX: Double
    let stopReason: String
    let substepStopReasons: [String]
    let splits: Int
    let splitDepths: [Int]
    let seedRounds: [Int]
    let seedConstraints: [Int]
    let outerIterations: [Int]
    let maxRelativeLinearResidual: Double
    let externalRows: Int
    let maxExternalRowsDuringSolve: Int
    let selfRows: Int
    let minimumExternalGapMeters: Double?
    let minimumSubstepExternalGapMeters: Double?
    let centroidVelocity: [Double]
    let contactSideVertices: Int
    let contactSideVelocityX: Double?
    let leftmostBoundaryVelocityX: Double
    let spinAngularVelocity: Double
    let rigidRemovedDeformationMeters: Double
    let maxRigidRemovedDisplacementMeters: Double
    let maxDisplacementOnWallSide: Bool
    let strictSelfCrossings: Int
    let wallCrossings: Int
    let invertedTriangles: Int
    let minimumTriangleAreaRatio: Double
    let kineticEnergyJ: Double
    let storedEnergyJ: Double
    let externalWorkJ: Double
    let dragDissipationJ: Double
    let materialDissipationJ: Double
    let cumulativeExternalWorkJ: Double
    let cumulativeDragDissipationJ: Double
    let cumulativeMaterialDissipationJ: Double
    let energyResidualJ: Double
    let cpuSeconds: Double
}

struct WallPushHeader: Codable {
    let kind: String
    let sourceCommit: String
    let asset: String
    let wallSpeedMetersPerSecond: Double
    let pushSeconds: Double
    let observeSeconds: Double
    let initialGapMeters: Double
    let wallFaceX: Double
    let wallSpanY: [Double]
    let totalInertialMassKg: Double
    let latexMassKg: Double
    let airDragCoefficient: Double
    let materialRelaxationTime: Double
    let dt: Double
    let substeps: Int
    let maxSplitDepth: Int
    let seedRoundBudget: Int
    let kinematicQuadratureSpacing: Double
    let particleCount: Int
    let boundaryVertexCount: Int
    let shearModulusMu2D: Double
    let normalWidthMeters: Double
    let initialStoredEnergyJ: Double
}

struct WallPushFailure: Codable {
    struct Constraint: Codable {
        let point: Int
        let edge0: Int
        let edge1: Int
        let pointOwner: Int
        let edgeOwner: Int
        let edgeParameter: Double
        let normal: [Double]
        let eventFraction: Double
    }
    let frame: Int
    let stopReason: String
    let timeSeconds: Double
    let h: Double
    let splitDepth: Int
    let obstacleOffsetsStart: [[Double]]
    let obstacleOffsetsEnd: [[Double]]
    let seedRounds: Int
    let seedConstraints: [Constraint]
    let failingEvent: Constraint?
    let positions: [[[Double]]]
    let velocities: [[[Double]]]
    let inverseMasses: [[Double]]
    let inertialTarget: [[[Double]]]
    let initialIterate: [[[Double]]]
}

enum WallPushError: Error { case usage(String) }

@main
enum WallPushMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let tau = 0.04
    static let gap = 0.020
    static let pushSeconds = 1.0
    static let observeSeconds = 1.0

    static func argument(_ name: String, _ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func pair(_ value: Vec2) -> [Double] { [value.x, value.y] }

    static func encodeLine<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = try encoder.encode(value)
        data.append(0x0A)
        return data
    }

    static func constraint(_ c: WorldSeedConstraint) -> WallPushFailure.Constraint {
        WallPushFailure.Constraint(point: c.point, edge0: c.edge0, edge1: c.edge1, pointOwner: c.pointOwner, edgeOwner: c.edgeOwner,
                                   edgeParameter: c.edgeParameter, normal: pair(c.normal), eventFraction: c.eventFraction)
    }

    /// Largest per-vertex distance from the mass-weighted best rigid fit of the reference (same fit as rigidRemovedRMS).
    static func rigidRemovedMaximum(current: [Vec2], reference: [Vec2], masses: [Double]) -> (maximum: Double, vertex: Int) {
        let totalMass = masses.reduce(0, +)
        let currentCenter = zip(current, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / totalMass
        let referenceCenter = zip(reference, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / totalMass
        var dot = 0.0
        var cross = 0.0
        for i in current.indices {
            let q = reference[i] - referenceCenter
            let p = current[i] - currentCenter
            dot += masses[i] * Vec2.dot(q, p)
            cross += masses[i] * Vec2.cross(q, p)
        }
        let angle = atan2(cross, dot)
        var maximum = 0.0
        var vertex = 0
        for i in current.indices {
            let q = reference[i] - referenceCenter
            let fitted = currentCenter + Vec2(x: cos(angle) * q.x - sin(angle) * q.y, y: sin(angle) * q.x + cos(angle) * q.y)
            let distance = (current[i] - fitted).length
            if distance > maximum { maximum = distance; vertex = i }
        }
        return (maximum, vertex)
    }

    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arguments = CommandLine.arguments
        guard let assets = argument("--assets", arguments), let massPath = argument("--mass-input", arguments),
              let output = argument("--output", arguments), let speedText = argument("--speed", arguments),
              let speed = Double(speedText) else {
            throw WallPushError.usage("--assets --mass-input --output --speed [--failure-output --commit]")
        }
        let commit = argument("--commit", arguments) ?? "unrecorded"
        let failureOutput = argument("--failure-output", arguments)

        let massInput = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: massPath))) as! [String: Any]
        let totalMass = (massInput["standard_inertial_mass_total_kg"] as! NSNumber).doubleValue
        let normalArea = (massInput["normal_net_area_m2"] as! NSNumber).doubleValue
        let airDrag = 0.5 * (massInput["default_air_density_kg_m3"] as! NSNumber).doubleValue * 0.47 * normalArea
        let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("round.balloonmesh"))
        precondition(abs(ProbeGeometry.netArea(asset.materialNormal, loops: asset.rings) - normalArea) < 1e-10)
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let latexMass = asset.materialMasses.reduce(0.0, +)
        var state = asset.makeMaterialState(frame: .normal)
        for vertex in state.inverseMasses.indices { state.inverseMasses[vertex] *= latexMass / totalMass }
        state.velocities = Array(repeating: .zero, count: state.positions.count)
        let body = try Kernel(state: state, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau))
        let outer = asset.rings[0].indices
        let xs = outer.map { asset.materialNormal[$0].x }
        let ys = outer.map { asset.materialNormal[$0].y }
        let normalWidth = xs.max()! - xs.min()!
        let face = xs.min()! - gap
        let centerY = 0.5 * (ys.max()! + ys.min()!)
        let span = [centerY - 0.5, centerY + 0.5]
        let wall = KinematicPolyline(
            vertices: [Vec2(x: face - 0.05, y: span[0]), Vec2(x: face, y: span[0]), Vec2(x: face, y: span[1]), Vec2(x: face - 0.05, y: span[1])],
            keyframes: [KinematicKeyframe(time: 0.0, offset: .zero), KinematicKeyframe(time: pushSeconds, offset: Vec2(x: speed * pushSeconds, y: 0.0))]
        )
        let configuration = WorldConfiguration(obstacles: [wall])
        var world = try World(bodies: [body], configuration: configuration)
        let masses = asset.materialMasses.map { $0 * totalMass / latexMass }
        let vertexCount = asset.raw.vertexCount
        let boundary = world.bodies[0].boundaryVertices

        func kinetic() -> Double {
            zip(world.bodies[0].kernel.state.velocities, world.bodies[0].kernel.state.inverseMasses).reduce(0.0) { $0 + 0.5 * $1.0.lengthSquared / $1.1 }
        }
        let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        let kinetic0 = kinetic()
        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        try handle.write(contentsOf: encodeLine(WallPushHeader(
            kind: "header", sourceCommit: commit, asset: "Resources/meshes/round.balloonmesh", wallSpeedMetersPerSecond: speed,
            pushSeconds: pushSeconds, observeSeconds: observeSeconds, initialGapMeters: gap, wallFaceX: face, wallSpanY: span,
            totalInertialMassKg: totalMass, latexMassKg: latexMass, airDragCoefficient: airDrag, materialRelaxationTime: tau,
            dt: dt, substeps: substeps, maxSplitDepth: configuration.maxSplitDepth, seedRoundBudget: configuration.seedRoundBudget,
            kinematicQuadratureSpacing: configuration.kinematicQuadratureSpacing, particleCount: state.positions.count,
            boundaryVertexCount: boundary.count, shearModulusMu2D: world.bodies[0].shearModulusMu2D, normalWidthMeters: normalWidth,
            initialStoredEnergyJ: stored0
        )))

        var cumulativeWork = 0.0
        var cumulativeDrag = 0.0
        var cumulativeMaterial = 0.0
        let frames = Int(((pushSeconds + observeSeconds) / dt).rounded())
        for frame in 1...frames {
            let cpuStarted = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: .zero)
            let cpu = Double(clock() - cpuStarted) / Double(CLOCKS_PER_SEC)
            let positions = world.bodies[0].kernel.state.positions
            let velocities = world.bodies[0].kernel.state.velocities
            let work = result.segments.reduce(0.0) { $0 + $1.externalWork }
            let drag = result.segments.reduce(0.0) { $0 + $1.dragDissipation }
            let material = result.segments.reduce(0.0) { $0 + $1.materialDissipation }
            cumulativeWork += work
            cumulativeDrag += drag
            cumulativeMaterial += material
            let wallFace = face + world.obstacleOffsets[0].x
            let contactSide = boundary.filter { positions[$0].x - wallFace < SelfContactBarrier.activationDistance }
            let leftmost = boundary.min { positions[$0].x < positions[$1].x }!
            let centroid = zip(positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / totalMass
            let centroidVelocity = zip(velocities, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / totalMass
            var angular = 0.0
            var inertia = 0.0
            for i in positions.indices {
                let r = positions[i] - centroid
                angular += masses[i] * Vec2.cross(r, velocities[i] - centroidVelocity)
                inertia += masses[i] * r.lengthSquared
            }
            let local = rigidRemovedMaximum(current: Array(positions.prefix(vertexCount)), reference: asset.normal, masses: asset.masses)
            let wallVertices = wall.vertices(offset: world.obstacleOffsets[0])
            var wallCrossings = 0
            for i in outer.indices {
                let a = positions[outer[i]], b = positions[outer[(i + 1) % outer.count]]
                for j in 0..<4 where Geometry.segmentsIntersect(a, b, wallVertices[j], wallVertices[(j + 1) % 4]) { wallCrossings += 1 }
            }
            let triangles = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let stored = world.storedEnergy(positions: [positions])
            let kineticEnergy = kinetic()
            let record = WallPushFrame(
                frame: frame, timeSeconds: world.time, wallOffsetX: world.obstacleOffsets[0].x,
                stopReason: result.stopReason.rawValue, substepStopReasons: result.segments.map(\.stopReason.rawValue),
                splits: result.splits, splitDepths: result.segments.map(\.splitDepth),
                seedRounds: result.segments.map(\.seedRounds), seedConstraints: result.segments.map(\.seedConstraints),
                outerIterations: result.segments.map(\.outer.count),
                maxRelativeLinearResidual: result.segments.flatMap(\.outer).map(\.relativeLinearResidual).max() ?? 0.0,
                externalRows: result.segments.last?.externalRows ?? 0,
                maxExternalRowsDuringSolve: result.segments.flatMap(\.outer).map(\.externalRows).max() ?? 0,
                selfRows: result.segments.last?.selfRows ?? 0,
                minimumExternalGapMeters: result.segments.last?.minimumExternalGap,
                minimumSubstepExternalGapMeters: result.segments.compactMap(\.minimumExternalGap).min(),
                centroidVelocity: pair(centroidVelocity),
                contactSideVertices: contactSide.count,
                contactSideVelocityX: contactSide.isEmpty ? nil : contactSide.map { velocities[$0].x }.reduce(0.0, +) / Double(contactSide.count),
                leftmostBoundaryVelocityX: velocities[leftmost].x,
                spinAngularVelocity: angular / inertia,
                rigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: Array(positions.prefix(vertexCount)), reference: asset.normal, masses: asset.masses),
                maxRigidRemovedDisplacementMeters: local.maximum,
                maxDisplacementOnWallSide: positions[local.vertex].x < centroid.x,
                strictSelfCrossings: ProbeGeometry.trueCrossings(positions, loops: asset.rings).count,
                wallCrossings: wallCrossings,
                invertedTriangles: triangles.invertedCount,
                minimumTriangleAreaRatio: triangles.minimumSignedAreaRatio,
                kineticEnergyJ: kineticEnergy, storedEnergyJ: stored,
                externalWorkJ: work, dragDissipationJ: drag, materialDissipationJ: material,
                cumulativeExternalWorkJ: cumulativeWork, cumulativeDragDissipationJ: cumulativeDrag,
                cumulativeMaterialDissipationJ: cumulativeMaterial,
                energyResidualJ: (kineticEnergy - kinetic0) + (stored - stored0) + cumulativeDrag + cumulativeMaterial - cumulativeWork,
                cpuSeconds: cpu
            )
            try handle.write(contentsOf: encodeLine(record))
            let gapText = record.minimumExternalGapMeters.map { String(format: "%.3e", $0) } ?? "nil"
            print("frame=\(frame) stop=\(record.stopReason) rows=\(record.externalRows) gap=\(gapText) vx=\(String(format: "%.4f", centroidVelocity.x)) contactVx=\(record.contactSideVelocityX.map { String(format: "%.4f", $0) } ?? "-") def=\(String(format: "%.3e", record.rigidRemovedDeformationMeters))/\(String(format: "%.3e", local.maximum)) seed=\(record.seedRounds)/\(record.seedConstraints) splits=\(record.splits) cpu=\(String(format: "%.3f", cpu))")
            if let failure = result.failure {
                if let failureOutput {
                    let frozen = WallPushFailure(
                        frame: frame, stopReason: result.stopReason.rawValue, timeSeconds: failure.time, h: failure.h,
                        splitDepth: failure.splitDepth, obstacleOffsetsStart: failure.obstacleOffsetsStart.map(pair),
                        obstacleOffsetsEnd: failure.obstacleOffsetsEnd.map(pair), seedRounds: failure.seedRounds,
                        seedConstraints: failure.seedConstraints.map(constraint), failingEvent: failure.failingEvent.map(constraint),
                        positions: failure.positions.map { $0.map(pair) }, velocities: failure.velocities.map { $0.map(pair) },
                        inverseMasses: failure.inverseMasses, inertialTarget: failure.inertialTarget.map { $0.map(pair) },
                        initialIterate: failure.initialIterate.map { $0.map(pair) }
                    )
                    try encodeLine(frozen).write(to: URL(fileURLWithPath: failureOutput))
                }
                print("WALL-PUSH speed=\(speed) status=failed frame=\(frame) reason=\(result.stopReason.rawValue) depth=\(failure.splitDepth) h=\(failure.h)")
                return
            }
        }
        print("WALL-PUSH speed=\(speed) status=completed frames=\(frames)")
    }
}
