import Foundation

// Phase 3 batch P3-0 short dynamics: one round normal (271 face-only construction, 1.x standard-state inertial mass and
// air drag, tau 0.04) at zero gravity, 1/120 s frames with 2 substeps (--substeps k for the refinement check), driven by
// frame-start commands:
//   drag: grabbed at its rightmost outer-ring vertex (default compliance 2e-5 m/N); the target starts at that vertex and is
//         commanded to start + (0.2 m/s * t_frame_end, 0) for 60 frames (0.5 s), then no further command for 30 frames.
//   fill: fill commanded to 0.5 + 0.3 * n/60 at frame n for 60 frames (0.5 -> 0.8 in 0.5 s), then 30 frames without
//         command.
// --hold 1 uses the zero-order hold (every piece of a frame takes the commanded value), --hold 0 the ramp schedule (each
// piece takes the linearly interpolated target, or the integrated fill rate, at its own end). One JSON line per frame
// with every piece's inputs, grab force, cavity residual and input work; the last line is a summary.

struct PieceRecord: Codable {
    let h: Double
    let inputTime: Double
    let stopReason: String
    let fill: Double
    let grabTarget: [Double]?
    let grabForce: [Double]?
    let grabForceNewton: Double?
    let areaResidualSquareMeters: Double
    let gasInputWorkJ: Double
    let handWorkJ: Double
    let dragDissipationJ: Double
    let materialDissipationJ: Double
}

struct FrameRecord: Codable {
    let kind: String
    let frame: Int
    let timeSeconds: Double
    let stopReason: String
    let splits: Int
    let pieces: [PieceRecord]
    let centroid: [Double]
    let centroidVelocity: [Double]
    let kineticEnergyJ: Double
    let storedEnergyJ: Double
    let strictSelfCrossings: Int
    let invertedTriangles: Int
    let minimumTriangleAreaRatio: Double
    /// Delta KE + Delta stored energy + drag + material dissipation - (gas input + hand work) since the start.
    let energyResidualJ: Double
    let cpuSeconds: Double
}

struct Header: Codable {
    let kind: String
    let mode: String
    let holdMode: Bool
    let dt: Double
    let substeps: Int
    let frames: Int
    let commandFrames: Int
    let inertialMassKg: Double
    let airDragCoefficient: Double
    let materialRelaxationTime: Double
    let grabVertex: Int?
    let grabCompliance: Double?
    let dragSpeed: Double?
    let fillEnd: Double?
    let particleCount: Int
    let sourceCommit: String
    let taskID: String
    let startedAt: String
}

struct Summary: Codable {
    let kind: String
    let mode: String
    let holdMode: Bool
    let status: String
    let frames: Int
    let totalSplits: Int
    let maxStrictSelfCrossings: Int
    let maxInvertedTriangles: Int
    let minimumTriangleAreaRatio: Double
    /// Command phase, frames 2..60: per frame the first piece's value minus the second piece's (grab force magnitude, N; or
    /// |cavity residual|, m^2), mean and maximum; the largest piece-to-piece jump of the same reading over the whole run;
    /// and its maximum.
    let meanFrameStartExcess: Double
    let maxFrameStartExcess: Double
    let maxPieceToPieceJump: Double
    let maxReading: Double
    let finalReading: Double
    let finalCentroid: [Double]
    let finalFill: Double
    let totalGasInputWorkJ: Double
    let totalHandWorkJ: Double
    let finalEnergyResidualJ: Double
}

enum RampError: Error { case usage(String) }

@main
enum InputRampMain {
    static let dt = 1.0 / 120.0
    static let commandFrames = 60
    static let frames = 90

    static func argument(_ name: String, _ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func number(_ json: [String: Any], _ key: String) -> Double { (json[key] as! NSNumber).doubleValue }

    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        let arguments = CommandLine.arguments
        guard let assets = argument("--assets", arguments), let massDirectory = argument("--mass-dir", arguments),
              let mode = argument("--mode", arguments), let output = argument("--output", arguments),
              let hold = argument("--hold", arguments).map({ $0 == "1" }), ["drag", "fill"].contains(mode) else {
            throw RampError.usage("--assets DIR --mass-dir DIR --mode drag|fill --hold 0|1 --output FILE [--substeps K --commit C --task T]")
        }
        let substeps = Int(argument("--substeps", arguments) ?? "2")!
        let commit = argument("--commit", arguments) ?? "working-tree"
        let task = argument("--task", arguments) ?? "P3-0-D"

        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "\(massDirectory)/round-standard-mass.json"))) as! [String: Any]
        let inertial = number(json, "inertial_mass_kg")
        let airDrag = 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * number(json, "normal_net_area_m2")
        let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("round.balloonmesh"))
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let latexMass = asset.materialMasses.reduce(0.0, +)
        var particles = asset.makeMaterialState(frame: .normal)
        particles.previousPositions = particles.positions
        for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
        particles.velocities = Array(repeating: .zero, count: particles.positions.count)
        let tau = 0.04
        var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau))
        kernel.setFill(0.5)
        let masses = asset.materialMasses.map { $0 * inertial / latexMass }
        let normal = asset.materialPositions(for: .normal)

        let speed = 0.2
        let fillEnd = 0.8
        let compliance = PrototypeDefaults.grabCompliance
        var grabVertex: Int?
        var grabStart = Vec2.zero
        if mode == "drag" {
            let vertex = asset.rings[0].indices.max { kernel.state.positions[$0].x < kernel.state.positions[$1].x }!
            grabVertex = vertex
            grabStart = kernel.state.positions[vertex]
            kernel.setGrab(GrabConstraint(vertex: vertex, target: grabStart, compliance: compliance))
        }
        var world = try World(bodies: [kernel], configuration: WorldConfiguration(inputHoldMode: hold))

        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func write<T: Encodable>(_ value: T) throws {
            var data = try encoder.encode(value)
            data.append(0x0A)
            handle.write(data)
        }
        try write(Header(
            kind: "header", mode: mode, holdMode: hold, dt: dt, substeps: substeps, frames: frames, commandFrames: commandFrames,
            inertialMassKg: inertial, airDragCoefficient: airDrag, materialRelaxationTime: tau, grabVertex: grabVertex,
            grabCompliance: mode == "drag" ? compliance : nil, dragSpeed: mode == "drag" ? speed : nil,
            fillEnd: mode == "fill" ? fillEnd : nil, particleCount: kernel.state.positions.count, sourceCommit: commit, taskID: task,
            startedAt: ISO8601DateFormatter().string(from: Date())
        ))

        func kinetic() -> Double { zip(world.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
        let stored0 = world.storedEnergy(positions: [world.bodies[0].kernel.state.positions])
        let kinetic0 = kinetic()
        var dissipation = 0.0
        var input = 0.0
        var gasTotal = 0.0
        var handTotal = 0.0
        var readings: [[Double]] = []
        var totalSplits = 0
        var maxCrossings = 0
        var maxInverted = 0
        var minimumRatio = Double.infinity
        var status = "completed"
        var lastFill = 0.5
        for frame in 1...frames {
            if frame <= commandFrames {
                let s = Double(frame) / Double(commandFrames)
                if let vertex = grabVertex {
                    world.setGrab(GrabConstraint(vertex: vertex, target: grabStart + Vec2(x: speed * dt * Double(frame), y: 0.0), compliance: compliance), body: 0)
                } else {
                    world.setFill(0.5 + (fillEnd - 0.5) * s, body: 0)
                }
            }
            let started = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: .zero)
            let cpu = Double(clock() - started) / Double(CLOCKS_PER_SEC)
            totalSplits += result.splits
            var pieces: [PieceRecord] = []
            var frameReadings: [Double] = []
            for segment in result.segments {
                dissipation += segment.dragDissipation + segment.materialDissipation
                input += segment.gasInputWork + segment.handWork
                gasTotal += segment.gasInputWork
                handTotal += segment.handWork
                let force = segment.grabForces.first ?? nil
                frameReadings.append(grabVertex == nil ? abs(segment.areaResiduals[0]) : (force?.length ?? 0.0))
                lastFill = segment.fills[0]
                pieces.append(PieceRecord(
                    h: segment.h, inputTime: segment.inputTime, stopReason: segment.stopReason.rawValue, fill: segment.fills[0],
                    grabTarget: (segment.grabTargets.first ?? nil).map { [$0.x, $0.y] }, grabForce: force.map { [$0.x, $0.y] },
                    grabForceNewton: force?.length, areaResidualSquareMeters: segment.areaResiduals[0],
                    gasInputWorkJ: segment.gasInputWork, handWorkJ: segment.handWork,
                    dragDissipationJ: segment.dragDissipation, materialDissipationJ: segment.materialDissipation
                ))
            }
            readings.append(frameReadings)
            let state = world.bodies[0].kernel.state
            let total = masses.reduce(0.0, +)
            let centroid = zip(state.positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
            let velocity = zip(state.velocities, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
            let stored = world.storedEnergy(positions: [state.positions])
            let crossings = ProbeGeometry.trueCrossings(state.positions, loops: asset.rings).count
            let triangles = ProbeGeometry.triangleMeasurement(current: state.positions, reference: normal, triangles: asset.materialTriangles)
            maxCrossings = max(maxCrossings, crossings)
            maxInverted = max(maxInverted, triangles.invertedCount)
            minimumRatio = min(minimumRatio, triangles.minimumSignedAreaRatio)
            let residual = (kinetic() - kinetic0) + (stored - stored0) + dissipation - input
            try write(FrameRecord(
                kind: "frame", frame: frame, timeSeconds: world.time, stopReason: result.stopReason.rawValue, splits: result.splits,
                pieces: pieces, centroid: [centroid.x, centroid.y], centroidVelocity: [velocity.x, velocity.y],
                kineticEnergyJ: kinetic(), storedEnergyJ: stored, strictSelfCrossings: crossings,
                invertedTriangles: triangles.invertedCount, minimumTriangleAreaRatio: triangles.minimumSignedAreaRatio,
                energyResidualJ: residual, cpuSeconds: cpu
            ))
            print("frame=\(frame) stop=\(result.stopReason.rawValue) pieces=\(frameReadings.map { String(format: "%.4e", $0) }) splits=\(result.splits) cross=\(crossings) inv=\(triangles.invertedCount) cpu=\(String(format: "%.3f", cpu))")
            if !result.stopReason.isSuccess {
                status = "stopped:\(result.stopReason.rawValue)"
                break
            }
        }
        let command = readings.enumerated().filter { $0.offset >= 1 && $0.offset < commandFrames && $0.element.count == 2 }.map { $0.element[0] - $0.element[1] }
        let flat = readings.flatMap { $0 }
        let jumps = zip(flat, flat.dropFirst()).map { abs($1 - $0) }
        let state = world.bodies[0].kernel.state
        let total = masses.reduce(0.0, +)
        let centroid = zip(state.positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
        let finalResidual = (kinetic() - kinetic0) + (world.storedEnergy(positions: [state.positions]) - stored0) + dissipation - input
        let summary = Summary(
            kind: "summary", mode: mode, holdMode: hold, status: status, frames: readings.count, totalSplits: totalSplits,
            maxStrictSelfCrossings: maxCrossings, maxInvertedTriangles: maxInverted, minimumTriangleAreaRatio: minimumRatio,
            meanFrameStartExcess: command.reduce(0.0, +) / Double(max(command.count, 1)), maxFrameStartExcess: command.max() ?? 0.0,
            maxPieceToPieceJump: jumps.max() ?? 0.0, maxReading: flat.max() ?? 0.0, finalReading: flat.last ?? 0.0,
            finalCentroid: [centroid.x, centroid.y], finalFill: lastFill, totalGasInputWorkJ: gasTotal, totalHandWorkJ: handTotal,
            finalEnergyResidualJ: finalResidual
        )
        try write(summary)
        let line = String(data: try encoder.encode(summary), encoding: .utf8)!
        print("RAMP \(line)")
    }
}
