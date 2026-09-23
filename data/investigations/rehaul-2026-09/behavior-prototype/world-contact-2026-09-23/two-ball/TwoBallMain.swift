import Foundation

// D2: two real round normal balloons, zero gravity, side by side ~20 mm apart, head-on at 0.5 m/s each.
// One JSON line per frame is appended to the output as the run progresses.

struct TwoBallFrame: Codable {
    let variant: String
    let frame: Int
    let timeSeconds: Double
    let stopReason: String
    let substepStopReasons: [String]
    let islands: [[[Int]]]
    let islandMerges: [Int]
    let outerIterations: [Int]
    let splits: Int
    let seedRounds: [Int]
    let seedConstraints: [Int]
    let maxRelativeLinearResidual: Double
    let crossRows: Int
    let maxCrossRowsDuringSolve: Int
    let selfRows: Int
    let minimumCrossGapMeters: Double?
    let centroidVelocities: [[Double]]
    let spinAngularMomentum: [Double]
    let spinAngularVelocity: [Double]
    let translationalKineticEnergyJ: Double
    let spinKineticEnergyJ: Double
    let linearMomentum: [Double]
    let angularMomentum: Double
    let kineticEnergyJ: Double
    let rigidRemovedDeformationMeters: [Double]
    let centroidDistanceMeters: Double
    let strictSelfCrossings: [Int]
    let strictCrossBodyCrossings: Int
    let invertedTriangles: [Int]
    let minimumTriangleAreaRatio: [Double]
    let cpuSeconds: Double
}

struct TwoBallFailure: Codable {
    let frame: Int
    let stopReason: String
    let timeSeconds: Double
    let h: Double
    let positions: [[[Double]]]
    let velocities: [[[Double]]]
    let inverseMasses: [[Double]]
    let inertialTarget: [[[Double]]]
    let initialIterate: [[[Double]]]
}

struct TwoBallHeader: Codable {
    let kind: String
    let variant: String
    let sourceCommit: String
    let asset: String
    let totalInertialMassKg: Double
    let latexMassKg: Double
    let airDragCoefficient: Double
    let materialRelaxationTime: Double
    let initialGapMeters: Double
    let speedMetersPerSecond: Double
    let dt: Double
    let substeps: Int
    let particleCount: Int
    let shearModulusMu2D: Double
    let initialLinearMomentum: [Double]
    let initialAngularMomentum: Double
    let initialKineticEnergyJ: Double
}

enum TwoBallError: Error { case usage(String) }

@main
enum TwoBallMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let tau = 0.04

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

    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arguments = CommandLine.arguments
        guard let assets = argument("--assets", arguments), let massPath = argument("--mass-input", arguments),
              let output = argument("--output", arguments), let variant = argument("--variant", arguments),
              variant == "a" || variant == "b" else {
            throw TwoBallError.usage("--assets --mass-input --output --variant a|b [--failure-output --commit --max-frames --after-separation]")
        }
        let commit = argument("--commit", arguments) ?? "unrecorded"
        let failureOutput = argument("--failure-output", arguments)
        let maxFrames = Int(argument("--max-frames", arguments) ?? "600")!
        let afterSeparation = Int(argument("--after-separation", arguments) ?? "60")!
        let gap = 0.020
        let speed = 0.5

        let massInput = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: massPath))) as! [String: Any]
        let totalMass = (massInput["standard_inertial_mass_total_kg"] as! NSNumber).doubleValue
        let normalArea = (massInput["normal_net_area_m2"] as! NSNumber).doubleValue
        let airDrag = variant == "a" ? 0.0 : 0.5 * (massInput["default_air_density_kg_m3"] as! NSNumber).doubleValue * 0.47 * normalArea
        let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("round.balloonmesh"))
        precondition(abs(ProbeGeometry.netArea(asset.materialNormal, loops: asset.rings) - normalArea) < 1e-10)
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let outer = asset.rings[0].indices
        let width = outer.map { asset.materialNormal[$0].x }.max()! - outer.map { asset.materialNormal[$0].x }.min()!
        let latexMass = asset.materialMasses.reduce(0.0, +)
        func makeBody(translation: Vec2, velocity: Vec2) throws -> Kernel {
            var state = asset.makeMaterialState(frame: .normal, translation: translation)
            for vertex in state.inverseMasses.indices { state.inverseMasses[vertex] *= latexMass / totalMass }
            state.velocities = Array(repeating: velocity, count: state.positions.count)
            return try Kernel(state: state, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau))
        }
        let bodyA = try makeBody(translation: .zero, velocity: Vec2(x: speed, y: 0.0))
        let bodyB = try makeBody(translation: Vec2(x: width + gap, y: 0.0), velocity: Vec2(x: -speed, y: 0.0))
        var world = try World(bodies: [bodyA, bodyB])
        let masses = asset.materialMasses.map { $0 * totalMass / latexMass }
        let vertexCount = asset.raw.vertexCount
        let combinedLoops = asset.rings + asset.rings.map { AssetLoop(start: $0.start + asset.materialNormal.count, count: $0.count, kind: $0.kind) }

        func kinetic() -> Double {
            world.bodies.reduce(0.0) { total, body in
                zip(body.kernel.state.velocities, body.kernel.state.inverseMasses).reduce(total) { $0 + 0.5 * $1.0.lengthSquared / $1.1 }
            }
        }
        let initialMomentum = world.momentum()
        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        try handle.write(contentsOf: encodeLine(TwoBallHeader(
            kind: "header", variant: variant, sourceCommit: commit, asset: "Resources/meshes/round.balloonmesh",
            totalInertialMassKg: totalMass, latexMassKg: latexMass, airDragCoefficient: airDrag,
            materialRelaxationTime: tau, initialGapMeters: gap, speedMetersPerSecond: speed, dt: dt, substeps: substeps,
            particleCount: asset.materialNormal.count, shearModulusMu2D: world.bodies[0].shearModulusMu2D,
            initialLinearMomentum: pair(initialMomentum.linear), initialAngularMomentum: initialMomentum.angular,
            initialKineticEnergyJ: kinetic()
        )))

        var contactStarted = false
        var separationFrame: Int?
        for frame in 1...maxFrames {
            let cpuStarted = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: .zero)
            let cpu = Double(clock() - cpuStarted) / Double(CLOCKS_PER_SEC)
            let positions = world.bodies.map(\.kernel.state.positions)
            let velocities = world.bodies.map(\.kernel.state.velocities)
            let momentum = world.momentum()
            let last = result.segments.last
            let centroids = positions.map { p in zip(p, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / totalMass }
            let centroidVelocities = velocities.map { v in zip(v, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / totalMass }
            // Angular momentum and rigid spin rate of each body about its own centroid.
            var spinMomentum: [Double] = []
            var spinRate: [Double] = []
            var spinEnergy = 0.0
            for b in 0..<2 {
                var angular = 0.0
                var inertia = 0.0
                for i in positions[b].indices {
                    let r = positions[b][i] - centroids[b]
                    angular += masses[i] * Vec2.cross(r, velocities[b][i] - centroidVelocities[b])
                    inertia += masses[i] * r.lengthSquared
                }
                spinMomentum.append(angular)
                spinRate.append(angular / inertia)
                spinEnergy += 0.5 * angular * angular / inertia
            }
            let translationalEnergy = 0.5 * totalMass * (centroidVelocities[0].lengthSquared + centroidVelocities[1].lengthSquared)
            let selfCrossings = positions.map { ProbeGeometry.trueCrossings($0, loops: asset.rings).count }
            let combinedCrossings = ProbeGeometry.trueCrossings(positions[0] + positions[1], loops: combinedLoops).count
            let triangles = positions.map { ProbeGeometry.triangleMeasurement(current: $0, reference: asset.materialNormal, triangles: asset.materialTriangles) }
            let record = TwoBallFrame(
                variant: variant, frame: frame, timeSeconds: world.time, stopReason: result.stopReason.rawValue,
                substepStopReasons: result.segments.map(\.stopReason.rawValue),
                islands: result.segments.map(\.islands), islandMerges: result.segments.map(\.islandMerges),
                outerIterations: result.segments.map(\.outer.count),
                splits: result.splits, seedRounds: result.segments.map(\.seedRounds), seedConstraints: result.segments.map(\.seedConstraints),
                maxRelativeLinearResidual: result.segments.flatMap(\.outer).map(\.relativeLinearResidual).max() ?? 0.0,
                crossRows: last?.crossRows ?? 0,
                maxCrossRowsDuringSolve: result.segments.flatMap(\.outer).map(\.crossRows).max() ?? 0,
                selfRows: last?.selfRows ?? 0,
                minimumCrossGapMeters: last?.minimumCrossGap,
                centroidVelocities: centroidVelocities.map(pair),
                spinAngularMomentum: spinMomentum, spinAngularVelocity: spinRate,
                translationalKineticEnergyJ: translationalEnergy, spinKineticEnergyJ: spinEnergy,
                linearMomentum: pair(momentum.linear), angularMomentum: momentum.angular, kineticEnergyJ: kinetic(),
                rigidRemovedDeformationMeters: positions.map {
                    ProbeGeometry.rigidRemovedRMS(current: Array($0.prefix(vertexCount)), reference: asset.normal, masses: asset.masses)
                },
                centroidDistanceMeters: (centroids[1] - centroids[0]).length,
                strictSelfCrossings: selfCrossings,
                strictCrossBodyCrossings: combinedCrossings - selfCrossings.reduce(0, +),
                invertedTriangles: triangles.map(\.invertedCount),
                minimumTriangleAreaRatio: triangles.map(\.minimumSignedAreaRatio),
                cpuSeconds: cpu
            )
            try handle.write(contentsOf: encodeLine(record))
            let gapText = record.minimumCrossGapMeters.map { String(format: "%.3e", $0) } ?? "nil"
            print("frame=\(frame) stop=\(record.stopReason) cross=\(record.crossRows) gap=\(gapText) vA=\(String(format: "%.4f", centroidVelocities[0].x)) vB=\(String(format: "%.4f", centroidVelocities[1].x)) defA=\(String(format: "%.3e", record.rigidRemovedDeformationMeters[0])) cpu=\(String(format: "%.3f", cpu))")
            if let failure = result.failure {
                if let failureOutput {
                    let frozen = TwoBallFailure(
                        frame: frame, stopReason: result.stopReason.rawValue, timeSeconds: failure.time, h: failure.h,
                        positions: failure.positions.map { $0.map(pair) }, velocities: failure.velocities.map { $0.map(pair) },
                        inverseMasses: failure.inverseMasses, inertialTarget: failure.inertialTarget.map { $0.map(pair) },
                        initialIterate: failure.initialIterate.map { $0.map(pair) }
                    )
                    try encodeLine(frozen).write(to: URL(fileURLWithPath: failureOutput))
                }
                print("TWO-BALL variant=\(variant) status=failed frame=\(frame) reason=\(result.stopReason.rawValue)")
                return
            }
            if record.maxCrossRowsDuringSolve > 0 || result.segments.contains(where: { $0.crossRows > 0 }) { contactStarted = true }
            // Separated: no cross row at any substep end or inside any Newton iterate of this frame, and every gap above h.
            if contactStarted && separationFrame == nil
                && result.segments.allSatisfy({ $0.crossRows == 0 && ($0.minimumCrossGap ?? 0.0) > SelfContactBarrier.activationDistance })
                && result.segments.flatMap(\.outer).allSatisfy({ $0.crossRows == 0 }) {
                separationFrame = frame
            }
            if let separationFrame, frame >= separationFrame + afterSeparation { break }
        }
        print("TWO-BALL variant=\(variant) status=completed separationFrame=\(separationFrame.map(String.init) ?? "none")")
    }
}
