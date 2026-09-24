import Foundation

// perf-struct 2026-09-24: copy of perf-opt-2026-09-24/ProfileMain.swift with two changes only: every profile frame line
// carries `trace`, the per-outer records of the instrumented solveIsland (Trace.drain(); empty in the other arms), and
// the diagnostics switch below is always compiled (PERF_DIAGNOSTICS=off keeps segmentState on, as in perf-opt).
//
// Perf-opt batch 2026-09-24: copy of perf-profile-2026-09-24/ProfileMain.swift with two changes only: (a) built with
// -D PERF_OPT, PERF_DIAGNOSTICS=off sets WorldConfiguration.diagnostics to ledger, convergedEnergy and linearResidual off
// (segmentState stays on: the rebound run stops on its cross-body gap), and (b) non-finite doubles are written as the
// strings "nan", "inf", "-inf" (the off diagnostics are NaN; with every diagnostic on no record contains one, so the lines
// of the base and optimized arms are those of the original harness).

// Perf profile 2026-09-24: MultiAssetMain.swift of world-contact-phase2-2026-09-23/multi-asset with (1) the step wrapped in
// the profiler bucket "step" and timed by process CPU (clock), thread CPU and wall clock, (2) a per-frame FNV-1a hash of
// the bit patterns of every body position and velocity (stateHash) in the frame record, used to prove that an
// optimization leaves the output bit-identical, and (3) one profiler line per frame in --profile-output (per-node wall
// nanoseconds and calls of that frame; node table in the last line), (4) per-frame retired instructions and cycles of
// the process (proc_pid_rusage; the run is single-threaded), a work measure that does not depend on the concurrent load
// or on the core type, and (5) the main thread at QoS user-interactive (unless PROFILE_QOS=0) so that the scheduler
// prefers performance cores under the concurrent load. Everything below is otherwise unchanged.
//
// Decision 272 phase 2 I3 dynamic runs (real assets, 271 face-only construction, 1.x standard-state masses):
//   squeeze (I3-D8):  two round normal at zero gravity, 20 mm apart; each is grabbed at its outermost outer-ring vertex,
//                     the grab targets move --approach m (default 0.060) toward each other in 0.5 s, hold --hold s
//                     (default 1.0), both release, 2 s more.
//   stack (I3-D9):    two round normal side by side (10 mm apart) settle on the ground for 0.5 s; then a World is built
//                     from their end state plus a third round whose lowest point is 50 mm above their tops, centred
//                     between them; 3 s more. No friction.
//   drop (I3-D10):    --shape S --state deflated|normal|max (fill 0, 0.5, 1 held), lowest point 20 mm above the ground;
//                     --seconds s (default 2).
//   push (I3-D11):    --shape S normal resting 2h above the ground with a resting round 20 mm to its right; a straight
//                     wall 20 mm to its left stands still for 0.5 s, moves +x at 0.3 m/s for 1.0 s and stops; 3 s.
//   cost (I3-D12):    --count 1|2|3|5 round normal loosely stacked on the ground (5 mm gaps); 2 s.
//   rebound (I3-D13): the first-batch D2 protocol (two round normal head-on at 0.5 m/s each, 20 mm apart, zero gravity,
//                     no air drag) with --tau T and --substeps K; stops 60 frames after separation.
// Masses: every body uses the normal-state 1.x construction of its shape (latex triangle shares scaled to the inertial
// mass, gravity g * weight / inertia), also for deflated and max. Fill and grab are held for each step (zero order).
// One JSON line per frame is appended as the run goes.

struct BodyFrame: Codable {
    let centroid: [Double]
    let centroidVelocity: [Double]
    let spinAngularVelocity: Double
    let boundaryVelocityRMS: Double
    /// Mass-weighted RMS of the particle velocities after removing the rigid translation and spin.
    let residualSpeedRMS: Double
    let rigidRemovedDeformationMeters: Double
    let maxRigidRemovedDisplacementMeters: Double
    let minimumGroundGapMeters: Double?
    let groundForceNewton: Double
    let strictSelfCrossings: Int
    let invertedTriangles: Int
    let minimumTriangleAreaRatio: Double
    let kineticEnergyJ: Double
    let translationalKineticEnergyJ: Double
    let spinKineticEnergyJ: Double
    let gravityPotentialJ: Double
    let grabForceNewton: Double?
    let grabLagMeters: Double?
}

struct MultiFrame: Codable {
    let phase: Int
    let frame: Int
    let timeSeconds: Double
    let stopReason: String
    let substepStopReasons: [String]
    let splits: Int
    /// Stop reason of every failed piece that was halved.
    let splitCauses: [String]
    let splitDepths: [Int]
    /// Legs of the solver polyline that certified each piece whose straight chord was not certified (0: chord).
    let polylineLegs: [Int]
    /// Chord event of every polyline-certified piece: [piece, point owner, local point, edge owner, local edge0, local
    /// edge1, fraction] (owners are body indices, or -1-k for external geometry k with node indices of that geometry; the
    /// ground has edge owner Int.min and edges -1).
    let chordEvents: [[Double]]
    let seedRounds: [Int]
    let seedConstraints: [Int]
    let outerIterations: [Int]
    let maxRelativeLinearResidual: Double
    let groundRows: Int
    let externalRows: Int
    let crossRows: Int
    let selfRows: Int
    let maxGroundRowsDuringSolve: Int
    let maxExternalRowsDuringSolve: Int
    let maxCrossRowsDuringSolve: Int
    let minimumSubstepGroundGapMeters: Double?
    let minimumSubstepExternalGapMeters: Double?
    let minimumSubstepCrossGapMeters: Double?
    /// Per substep: the islands (body indices), the DOF count of each island's joint system and the low-rank rows of
    /// each island at its last Newton iteration (self contact + one area row per body + cross + external + ground).
    let islands: [[[Int]]]
    let islandDOFs: [[Int]]
    let islandLowRankRows: [[Int]]
    let islandMerges: [Int]
    let bodies: [BodyFrame]
    /// Proper crossings between boundary edges of different bodies, and against the wall polygon.
    let crossBodyCrossings: Int
    let wallCrossings: Int
    let boundaryPointsInsideWall: Int
    /// squeeze: current boundary length of body 0 (and 1) whose points lie within 10h and 1 mm of the other body.
    let contactLengthsWithin10hMeters: [Double]?
    let contactLengthsWithin1mmMeters: [Double]?
    let wallOffsetMeters: Double
    let storedEnergyJ: Double
    let externalWorkJ: Double
    let pathExternalWorkJ: Double
    let dragDissipationJ: Double
    let materialDissipationJ: Double
    let cumulativeExternalWorkJ: Double
    let cumulativeDragDissipationJ: Double
    let cumulativeMaterialDissipationJ: Double
    /// Change of kinetic + weight potential + stored energy + drag + material dissipation - endpoint external work since
    /// the phase start; in squeeze it also contains the work of the moving grab targets.
    let energyResidualJ: Double
    let cpuSeconds: Double
    /// CPU of the Newton iterations (assembly, factorization, line search), of the substep diagnostics and of the
    /// work ledger, all inside `cpuSeconds`.
    let newtonCPUSeconds: Double
    let segmentCPUSeconds: Double
    let ledgerCPUSeconds: Double
    let threadCPUSeconds: Double
    let wallSeconds: Double
    let stateHash: String
}

struct ProfileFrame: Codable {
    let kind: String
    let frame: Int
    let cpuSeconds: Double
    let threadCPUSeconds: Double
    let wallSeconds: Double
    let instructions: UInt64
    let cycles: UInt64
    let stopReason: String
    let stateHash: String
    /// FNV-1a of the frame record without its timing fields, keys sorted.
    let recordHash: String
    let outerIterations: [Int]
    let islandDOFs: [[Int]]
    let nanoseconds: [UInt64]
    let calls: [Int]
    let trace: [[Double]]
}

struct ProfileNodes: Codable {
    let kind: String
    let names: [String]
    let parents: [Int]
}

func processCounters() -> (instructions: UInt64, cycles: UInt64) {
    var info = rusage_info_v4()
    let status = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    precondition(status == 0, "proc_pid_rusage failed")
    return (info.ri_instructions, info.ri_cycles)
}

func fnv(_ data: Data) -> String {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in data {
        hash ^= UInt64(byte)
        hash = hash &* 0x100000001b3
    }
    return String(format: "%016llx", hash)
}

func recordHash(_ line: Data) throws -> String {
    var json = try JSONSerialization.jsonObject(with: line) as! [String: Any]
    for key in ["cpuSeconds", "newtonCPUSeconds", "segmentCPUSeconds", "ledgerCPUSeconds", "threadCPUSeconds", "wallSeconds"] {
        json.removeValue(forKey: key)
    }
    return fnv(try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]))
}

func stateHash(_ bodies: [[Vec2]], _ velocities: [[Vec2]]) -> String {
    var hash: UInt64 = 0xcbf29ce484222325
    for list in bodies + velocities {
        for v in list {
            for bits in [v.x.bitPattern, v.y.bitPattern] {
                for shift in stride(from: 0, to: 64, by: 8) {
                    hash ^= (bits >> UInt64(shift)) & 0xff
                    hash = hash &* 0x100000001b3
                }
            }
        }
    }
    return String(format: "%016llx", hash)
}

struct BodyHeader: Codable {
    let name: String
    let state: String
    let fill: Double
    let massInput: String
    let inertialMassKg: Double
    let weightMassKg: Double
    let weightToInertiaRatio: Double
    let airDragCoefficient: Double
    let shearModulusMu2D: Double
    let particleCount: Int
    let boundaryVertexCount: Int
    let initialCentroid: [Double]
    let initialVelocity: [Double]
    let bounds: [Double]
    let grabVertex: Int?
}

struct MultiHeader: Codable {
    let kind: String
    let phase: Int
    let taskID: String
    let startedAt: String
    let sourceCommit: String
    let mode: String
    let parameters: [String: String]
    let gravity: [Double]
    let groundY: Double?
    let wallKeyframes: [[Double]]
    let dt: Double
    let substeps: Int
    let frames: Int
    let materialRelaxationTime: Double
    let maxSplitDepth: Int
    let seedRoundBudget: Int
    let bodies: [BodyHeader]
    let initialStoredEnergyJ: Double
}

struct MultiFailure: Codable {
    let phase: Int
    let frame: Int
    let stopReason: String
    let timeSeconds: Double
    let h: Double
    let splitDepth: Int
    let seedRounds: Int
    let seedConstraintCount: Int
    let failingEvent: [Double]?
    let fills: [Double]
    let positions: [[[Double]]]
    let velocities: [[[Double]]]
    let inertialTarget: [[[Double]]]
    let initialIterate: [[[Double]]]
    /// acceptPathContact after Newton: the chord event and the solver polyline re-examined on the frozen piece.
    let chordAnalysis: ChordAnalysis?
}

/// Frozen acceptPathContact piece between two bodies: the chord event (local indices), the signed gap of the event point
/// to the edge owner's boundary (negative inside its material) at x0, at x and along the chord (both bodies interpolated,
/// 4000 samples) and along the solver polyline x0 -> z -> Newton iterates -> x (4000 samples per leg), the legs that
/// the World path check rejects, the edge-owner vertex nearest to the deepest chord point with its turning angle (at x0,
/// positive = convex corner of the material) and the displacement of the point relative to that vertex over the piece,
/// split along the local tangent and normal at x0.
struct ChordAnalysis: Codable {
    let pointOwner: Int
    let point: Int
    let edgeOwner: Int
    let edge: [Int]
    let eventFraction: Double
    let startGap: Double
    let endGap: Double
    let chordMinimumSignedGap: Double
    let chordMinimumAt: Double
    let polylineLegs: Int
    let polylineRejectedLegs: [Int]
    let polylineMinimumSignedGap: Double
    let cornerVertex: Int
    let cornerTurnDegrees: Double
    let relativeTangentialMeters: Double
    let relativeNormalMeters: Double
    let relativeSpeed: Double
}

enum MultiError: Error { case usage(String) }

struct RunBody {
    let name: String
    let state: AssetFrame
    let fill: Double
    let massInput: String
    var kernel: Kernel
    let masses: [Double]
    /// Material positions of the body's own keyframe (rigid fit and triangle area ratios).
    let reference: [Vec2]
    let boundary: [Int]
    let outer: [Int]
    let loops: [AssetLoop]
    let triangles: [[Int]]
    let inertialMass: Double
    let weightMass: Double
    let ratio: Double
    let airDrag: Double
}

@main
enum ProfileMain {
    static let dt = 1.0 / 120.0
    static let g = 9.80665
    static let h0 = SelfContactBarrier.activationDistance

    static func argument(_ name: String, _ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func pair(_ value: Vec2) -> [Double] { [value.x, value.y] }

    static func encodeLine<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        var data = try encoder.encode(value)
        data.append(0x0A)
        return data
    }

    static func number(_ json: [String: Any], _ key: String) -> Double { (json[key] as! NSNumber).doubleValue }

    static func bounds(_ points: [Vec2]) -> (lower: Vec2, upper: Vec2) {
        (Vec2(x: points.map(\.x).min()!, y: points.map(\.y).min()!), Vec2(x: points.map(\.x).max()!, y: points.map(\.y).max()!))
    }

    /// 271 face-only real asset (shared inflation reference, knot distance rows only) at keyframe `state` with fill 0,
    /// 0.5 or 1, the normal-state latex triangle-area shares scaled to the normal-state inertial mass, and the asset air
    /// drag 0.5 rho Cd A_normal (Cd = 0.47) unless `drag` is false. `place` maps the untranslated keyframe positions to a
    /// translation.
    static func assetBody(
        _ shape: String, state: AssetFrame, assets: String, massDirectory: String, tau: Double, drag: Bool = true,
        velocity: Vec2 = .zero, place: ([Vec2]) -> Vec2
    ) throws -> RunBody {
        let massPath = "\(massDirectory)/\(shape)-standard-mass.json"
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: massPath))) as! [String: Any]
        let inertial = number(json, "inertial_mass_kg")
        let normalArea = number(json, "normal_net_area_m2")
        let airDrag = drag ? 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * normalArea : 0.0
        let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh"))
        precondition(abs(ProbeGeometry.netArea(asset.materialNormal, loops: asset.rings) - normalArea) < 1e-10)
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let latexMass = asset.materialMasses.reduce(0.0, +)
        let translation = place(asset.materialPositions(for: state))
        var particles = asset.makeMaterialState(frame: state, translation: translation)
        particles.previousPositions = particles.positions
        for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
        particles.velocities = Array(repeating: velocity, count: particles.positions.count)
        var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau))
        let fill: Double
        switch state {
        case .deflated: fill = 0.0
        case .normal: fill = 0.5
        case .max: fill = 1.0
        }
        kernel.setFill(fill)
        return RunBody(
            name: shape, state: state, fill: fill, massInput: massPath, kernel: kernel,
            masses: asset.materialMasses.map { $0 * inertial / latexMass },
            reference: asset.materialPositions(for: state).map { $0 + translation },
            boundary: asset.rings.flatMap(\.indices), outer: asset.rings[0].indices, loops: asset.rings,
            triangles: asset.materialTriangles, inertialMass: inertial, weightMass: number(json, "weight_mass_kg"),
            ratio: number(json, "weight_to_inertia_ratio"), airDrag: airDrag
        )
    }

    static func loopEdges(_ loops: [AssetLoop]) -> [(Int, Int)] {
        loops.flatMap { loop in (0..<loop.count).map { (loop.start + $0, loop.start + ($0 + 1) % loop.count) } }
    }

    /// Re-examines a frozen acceptPathContact piece between two bodies (`world` is at the piece start).
    static func chordAnalysis(world: World, failure: WorldFrozenSegment) -> ChordAnalysis? {
        guard failure.reason == .acceptPathContact, let event = failure.failingEvent, event.pointOwner >= 0, event.edgeOwner >= 0,
              event.pointOwner != event.edgeOwner, !failure.solvedPositions.isEmpty else { return nil }
        let layout = world.makeLayout(bodyIndices: Array(world.bodies.indices))
        let a = event.pointOwner, b = event.edgeOwner
        let p = event.point - layout.particleOffsets[a]
        let edge = [event.edge0 - layout.particleOffsets[b], event.edge1 - layout.particleOffsets[b]]
        let rings = world.bodies[b].kernel.reference.rings
        let x0 = failure.positions, x = failure.solvedPositions
        func lerp(_ u: [Vec2], _ v: [Vec2], _ s: Double) -> [Vec2] { zip(u, v).map { $0 + ($1 - $0) * s } }
        func signedGap(_ point: Vec2, _ other: [Vec2]) -> Double {
            let gap = World.minimumGap(points: [point], rings: rings, positions: other)
            return World.pointInMaterial(point, rings: rings, positions: other) ? -gap : gap
        }
        func sweep(_ from: [[Vec2]], _ to: [[Vec2]]) -> (minimum: Double, at: Double) {
            var best = (minimum: Double.infinity, at: 0.0)
            for n in 0...4000 {
                let s = Double(n) / 4000.0
                let gap = signedGap(from[a][p] + (to[a][p] - from[a][p]) * s, lerp(from[b], to[b], s))
                if gap < best.minimum { best = (gap, s) }
            }
            return best
        }
        let chord = sweep(x0, x)
        let frames0 = world.externalFrames(offsets: failure.obstacleOffsetsStart, time: failure.time, intervals: [])
        let frames1 = world.externalFrames(offsets: failure.obstacleOffsetsEnd, time: failure.time + failure.h, intervals: [])
        let points = [x0] + failure.solverPolyline + [x]
        var rejected: [Int] = []
        var polylineMinimum = Double.infinity
        for leg in 1..<points.count {
            if world.pathViolation(x0: points[leg - 1], x: points[leg], from: leg == 1 ? frames0 : frames1, to: frames1) != nil { rejected.append(leg) }
            polylineMinimum = min(polylineMinimum, sweep(points[leg - 1], points[leg]).minimum)
        }
        let deepest = x0[a][p] + (x[a][p] - x0[a][p]) * chord.at
        let other = lerp(x0[b], x[b], chord.at)
        let boundary = rings.flatMap(\.indices)
        let corner = boundary.min { (other[$0] - deepest).lengthSquared < (other[$1] - deepest).lengthSquared }!
        let ring = rings.first { $0.indices.contains(corner) }!
        let at = ring.indices.firstIndex(of: corner)!
        let previous = x0[b][ring.indices[(at + ring.indices.count - 1) % ring.indices.count]]
        let next = x0[b][ring.indices[(at + 1) % ring.indices.count]]
        let incoming = x0[b][corner] - previous, outgoing = next - x0[b][corner]
        var area = 0.0
        for k in ring.indices.indices { area += Vec2.cross(x0[b][ring.indices[k]], x0[b][ring.indices[(k + 1) % ring.indices.count]]) }
        // Material lies left of an outer ring traversed with positive area and outside a hole ring.
        let side = (area > 0.0 ? 1.0 : -1.0) * (ring.role == .outer ? 1.0 : -1.0)
        let turn = atan2(Vec2.cross(incoming, outgoing), Vec2.dot(incoming, outgoing)) * side
        let tangent = (next - previous) / (next - previous).length
        let relative = (x[a][p] - x0[a][p]) - (x[b][corner] - x0[b][corner])
        return ChordAnalysis(
            pointOwner: a, point: p, edgeOwner: b, edge: edge, eventFraction: event.eventFraction,
            startGap: signedGap(x0[a][p], x0[b]), endGap: signedGap(x[a][p], x[b]),
            chordMinimumSignedGap: chord.minimum, chordMinimumAt: chord.at,
            polylineLegs: points.count - 1, polylineRejectedLegs: rejected, polylineMinimumSignedGap: polylineMinimum,
            cornerVertex: corner, cornerTurnDegrees: turn * 180.0 / Double.pi,
            relativeTangentialMeters: Vec2.dot(relative, tangent), relativeNormalMeters: Vec2.cross(tangent, relative) * side,
            relativeSpeed: relative.length / failure.h
        )
    }

    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        if ProcessInfo.processInfo.environment["PROFILE_QOS"] != "0" {
            precondition(pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0) == 0, "QoS")
        }
        let arguments = CommandLine.arguments
        let modes = ["squeeze", "stack", "drop", "push", "cost", "rebound"]
        guard let assets = argument("--assets", arguments), let massDirectory = argument("--mass-dir", arguments),
              let output = argument("--output", arguments), let mode = argument("--mode", arguments), modes.contains(mode) else {
            throw MultiError.usage("--assets --mass-dir --output --mode \(modes.joined(separator: "|")) [--shape --state --count --tau --substeps --failure-output --commit --task]")
        }
        let commit = argument("--commit", arguments) ?? "unrecorded"
        let task = argument("--task", arguments) ?? "unrecorded"
        let failureOutput = argument("--failure-output", arguments)
        let profileOutput = argument("--profile-output", arguments)
        let shape = argument("--shape", arguments) ?? "round"
        let stateName = argument("--state", arguments) ?? "normal"
        guard let state = AssetFrame(rawValue: stateName) else { throw MultiError.usage("--state deflated|normal|max") }
        let count = Int(argument("--count", arguments) ?? "1")!
        let tau = Double(argument("--tau", arguments) ?? "0.04")!
        let substeps = Int(argument("--substeps", arguments) ?? "2")!
        let hold = Double(argument("--hold", arguments) ?? "1.0")!
        let approach = Double(argument("--approach", arguments) ?? "0.060")!
        let seconds = Double(argument("--seconds", arguments) ?? "2")!
        var parameters: [String: String] = ["tau": "\(tau)", "substeps": "\(substeps)"]

        func body(_ name: String, _ frame: AssetFrame = .normal, drag: Bool = true, velocity: Vec2 = .zero, place: ([Vec2]) -> Vec2) throws -> RunBody {
            try assetBody(name, state: frame, assets: assets, massDirectory: massDirectory, tau: tau, drag: drag, velocity: velocity, place: place)
        }

        var configuration = WorldConfiguration()
        if ProcessInfo.processInfo.environment["PERF_DIAGNOSTICS"] == "off" {
            configuration.diagnostics = WorldDiagnostics(ledger: false, convergedEnergy: false, linearResidual: false, segmentState: true)
        }
        var gravity = Vec2(x: 0.0, y: -g)
        var runBodies: [RunBody] = []
        var wallKeyframes: [KinematicKeyframe] = []
        var phases: [Int] = []  // frames of each phase
        var grabVertices: [Int?] = []
        var stopAfterSeparation = false
        switch mode {
        case "squeeze":
            gravity = .zero
            let a = try body("round") { _ in .zero }
            let aBounds = bounds(a.kernel.state.positions)
            let b = try body("round") { p in Vec2(x: aBounds.upper.x + 0.020 - bounds(p).lower.x, y: 0.0) }
            runBodies = [a, b]
            let pa = a.kernel.state.positions, pb = b.kernel.state.positions
            grabVertices = [a.outer.min { pa[$0].x < pa[$1].x }!, b.outer.max { pb[$0].x < pb[$1].x }!]
            phases = [Int(((0.5 + hold + 2.0) / dt).rounded())]
            parameters["hold"] = "\(hold)"
            parameters["approach"] = "\(approach)"
        case "stack":
            let a = try body("round") { _ in .zero }
            let aBounds = bounds(a.kernel.state.positions)
            configuration.ground = Ground(y: aBounds.lower.y - 2.0 * h0)
            let b = try body("round") { p in Vec2(x: aBounds.upper.x + 0.010 - bounds(p).lower.x, y: 0.0) }
            runBodies = [a, b]
            phases = [60, 360]
        case "drop":
            let a = try body(shape, state) { _ in .zero }
            configuration.ground = Ground(y: bounds(a.kernel.state.positions).lower.y - 0.020)
            runBodies = [a]
            phases = [Int((seconds / dt).rounded())]
            parameters["seconds"] = "\(seconds)"
            parameters["shape"] = shape
            parameters["state"] = stateName
        case "push":
            let a = try body(shape) { _ in .zero }
            let aBounds = bounds(a.kernel.state.positions)
            let groundY = aBounds.lower.y - 2.0 * h0
            configuration.ground = Ground(y: groundY)
            let b = try body("round") { p in
                let q = bounds(p)
                return Vec2(x: aBounds.upper.x + 0.020 - q.lower.x, y: aBounds.lower.y - q.lower.y)
            }
            runBodies = [a, b]
            let top = max(aBounds.upper.y, bounds(b.kernel.state.positions).upper.y) + 0.1
            let face = aBounds.lower.x - 0.020
            let wall = [Vec2(x: face - 0.05, y: groundY - 0.05), Vec2(x: face, y: groundY - 0.05), Vec2(x: face, y: top), Vec2(x: face - 0.05, y: top)]
            wallKeyframes = [KinematicKeyframe(time: 0.5, offset: .zero), KinematicKeyframe(time: 1.5, offset: Vec2(x: 0.3, y: 0.0))]
            configuration.obstacles = [KinematicPolyline(vertices: wall, keyframes: wallKeyframes)]
            phases = [360]
            parameters["shape"] = shape
        case "cost":
            guard [1, 2, 3, 5].contains(count) else { throw MultiError.usage("--count 1|2|3|5") }
            let a = try body("round") { _ in .zero }
            let aBounds = bounds(a.kernel.state.positions)
            configuration.ground = Ground(y: aBounds.lower.y - 2.0 * h0)
            let pitch = aBounds.upper.x - aBounds.lower.x + 0.005
            let bottomCount = count == 5 ? 3 : min(count, 2)
            runBodies = [a]
            for k in 1..<bottomCount { runBodies.append(try body("round") { _ in Vec2(x: Double(k) * pitch, y: 0.0) }) }
            let top = runBodies.map { bounds($0.kernel.state.positions).upper.y }.max()!
            for k in 0..<(count - bottomCount) {
                runBodies.append(try body("round") { p in Vec2(x: (Double(k) + 0.5) * pitch, y: top + 0.005 - bounds(p).lower.y) })
            }
            phases = [240]
            parameters["count"] = "\(count)"
        default:
            gravity = .zero
            let a = try body("round", drag: false, velocity: Vec2(x: 0.5, y: 0.0)) { _ in .zero }
            let aBounds = bounds(a.kernel.state.positions)
            let b = try body("round", drag: false, velocity: Vec2(x: -0.5, y: 0.0)) { p in Vec2(x: aBounds.upper.x + 0.020 - bounds(p).lower.x, y: 0.0) }
            runBodies = [a, b]
            phases = [600]
            stopAfterSeparation = true
        }
        if grabVertices.isEmpty { grabVertices = Array(repeating: nil, count: runBodies.count) }
        let grabStart = grabVertices.enumerated().map { b, v in v.map { runBodies[b].kernel.state.positions[$0] } }

        let formatter = ISO8601DateFormatter()
        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        var profileHandle: FileHandle?
        if let profileOutput {
            FileManager.default.createFile(atPath: profileOutput, contents: nil)
            profileHandle = try FileHandle(forWritingTo: URL(fileURLWithPath: profileOutput))
        }
        defer {
            let table = Prof.nodeTable()
            if let line = try? encodeLine(ProfileNodes(kind: "nodes", names: table.map(\.name), parents: table.map(\.parent))) {
                try? profileHandle?.write(contentsOf: line)
            }
            try? profileHandle?.close()
        }
        _ = Prof.snapshot()

        var world = try World(bodies: runBodies.map(\.kernel), configuration: configuration, weightRatios: runBodies.map(\.ratio))
        var frameNumber = 0
        for (phase, frames) in phases.enumerated() {
            if phase == 1 {
                // stack: the settled pair plus a third round 50 mm above their tops, centred between their centroids.
                let settled = world.bodies.map(\.kernel)
                for b in runBodies.indices { runBodies[b].kernel = settled[b] }
                let centroids = runBodies.map { rb in zip(rb.kernel.state.positions, rb.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / rb.inertialMass }
                let top = runBodies.map { bounds($0.kernel.state.positions).upper.y }.max()!
                let middle = 0.5 * (centroids[0].x + centroids[1].x)
                runBodies.append(try body("round") { p in
                    let q = bounds(p)
                    return Vec2(x: middle - 0.5 * (q.lower.x + q.upper.x), y: top + 0.050 - q.lower.y)
                })
                grabVertices.append(nil)
                world = try World(bodies: runBodies.map(\.kernel), configuration: configuration, weightRatios: runBodies.map(\.ratio))
            }
            func gravityPotential(_ b: Int) -> Double {
                -zip(world.bodies[b].kernel.state.positions, runBodies[b].masses).reduce(0.0) { $0 + $1.1 * Vec2.dot(gravity * runBodies[b].ratio, $1.0) }
            }
            func kinetic(_ b: Int) -> Double {
                zip(world.bodies[b].kernel.state.velocities, runBodies[b].masses).reduce(0.0) { $0 + 0.5 * $1.0.lengthSquared * $1.1 }
            }
            let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
            let energy0 = runBodies.indices.reduce(0.0) { $0 + kinetic($1) + gravityPotential($1) }
            try handle.write(contentsOf: encodeLine(MultiHeader(
                kind: "header", phase: phase, taskID: task, startedAt: formatter.string(from: Date()), sourceCommit: commit, mode: mode,
                parameters: parameters, gravity: pair(gravity), groundY: configuration.ground?.y,
                wallKeyframes: wallKeyframes.map { [$0.time, $0.offset.x, $0.offset.y] }, dt: dt, substeps: substeps, frames: frames,
                materialRelaxationTime: tau, maxSplitDepth: configuration.maxSplitDepth, seedRoundBudget: configuration.seedRoundBudget,
                bodies: runBodies.enumerated().map { b, rb in
                    let s = world.bodies[b].kernel.state
                    let box = bounds(s.positions)
                    return BodyHeader(
                        name: rb.name, state: rb.state.rawValue, fill: world.bodies[b].kernel.fill,
                        massInput: URL(fileURLWithPath: rb.massInput).lastPathComponent, inertialMassKg: rb.inertialMass,
                        weightMassKg: rb.weightMass, weightToInertiaRatio: rb.ratio, airDragCoefficient: rb.airDrag,
                        shearModulusMu2D: world.bodies[b].shearModulusMu2D, particleCount: s.positions.count, boundaryVertexCount: rb.boundary.count,
                        initialCentroid: pair(zip(s.positions, rb.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / rb.inertialMass),
                        initialVelocity: pair(s.velocities[0]), bounds: [box.lower.x, box.lower.y, box.upper.x, box.upper.y],
                        grabVertex: grabVertices[b]
                    )
                },
                initialStoredEnergyJ: stored0
            )))

            var cumulativeWork = 0.0
            var cumulativeDrag = 0.0
            var cumulativeMaterial = 0.0
            var contactStarted = false
            var separationFrame: Int?
            for frame in 1...frames {
                frameNumber += 1
                if mode == "squeeze" {
                    let end = world.time + dt
                    let held = end <= 0.5 + hold + 1e-9
                    let s = min(end / 0.5, 1.0)
                    for b in 0..<2 {
                        let direction = b == 0 ? 1.0 : -1.0
                        world.setGrab(held ? GrabConstraint(vertex: grabVertices[b]!, target: grabStart[b]! + Vec2(x: direction * approach * s, y: 0.0)) : nil, body: b)
                    }
                }
                _ = Prof.snapshot()
                let countersStarted = processCounters()
                let threadStarted = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                let wallStarted = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                let cpuStarted = clock()
                let result = prof("step") { world.step(dt: dt, substeps: substeps, gravity: gravity) }
                let cpu = Double(clock() - cpuStarted) / Double(CLOCKS_PER_SEC)
                let wall = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - wallStarted) * 1e-9
                let threadCPU = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - threadStarted) * 1e-9
                let countersEnded = processCounters()
                let frameProfile = Prof.snapshot()
                let work = result.segments.reduce(0.0) { $0 + $1.externalWork }
                let path = result.segments.reduce(0.0) { $0 + $1.pathExternalWork }
                let drag = result.segments.reduce(0.0) { $0 + $1.dragDissipation }
                let material = result.segments.reduce(0.0) { $0 + $1.materialDissipation }
                cumulativeWork += work
                cumulativeDrag += drag
                cumulativeMaterial += material
                let allPositions = world.bodies.map(\.kernel.state.positions)
                let layoutAll = world.makeLayout(bodyIndices: Array(world.bodies.indices))
                let islandAll = world.islandPositions(layout: layoutAll, bodyPositions: allPositions)
                var bodyFrames: [BodyFrame] = []
                for (b, rb) in runBodies.enumerated() {
                    let s = world.bodies[b].kernel.state
                    let centroid = zip(s.positions, rb.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / rb.inertialMass
                    let centroidVelocity = zip(s.velocities, rb.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / rb.inertialMass
                    var angular = 0.0
                    var inertia = 0.0
                    for i in s.positions.indices {
                        let r = s.positions[i] - centroid
                        angular += rb.masses[i] * Vec2.cross(r, s.velocities[i] - centroidVelocity)
                        inertia += rb.masses[i] * r.lengthSquared
                    }
                    let boundaryRMS = (rb.boundary.reduce(0.0) { $0 + s.velocities[$1].lengthSquared } / Double(rb.boundary.count)).squareRoot()
                    let reference = rb.reference
                    let totalMass = rb.inertialMass
                    let currentCenter = centroid
                    let referenceCenter = zip(reference, rb.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / totalMass
                    var dot = 0.0
                    var cross = 0.0
                    for i in s.positions.indices {
                        dot += rb.masses[i] * Vec2.dot(reference[i] - referenceCenter, s.positions[i] - currentCenter)
                        cross += rb.masses[i] * Vec2.cross(reference[i] - referenceCenter, s.positions[i] - currentCenter)
                    }
                    let angle = atan2(cross, dot)
                    var maximum = 0.0
                    for i in s.positions.indices {
                        let q = reference[i] - referenceCenter
                        let fitted = currentCenter + Vec2(x: cos(angle) * q.x - sin(angle) * q.y, y: sin(angle) * q.x + cos(angle) * q.y)
                        maximum = max(maximum, (s.positions[i] - fitted).length)
                    }
                    var groundGap: Double?
                    var groundForce = 0.0
                    if let ground = configuration.ground {
                        groundGap = rb.boundary.map { s.positions[$0].y - ground.y }.min()
                        groundForce = -world.groundContact(layout: layoutAll, positions: islandAll, body: b, ground: ground).gradient.sorted { $0.key < $1.key }.reduce(0.0) { $0 + $1.value }
                    }
                    var grabForce: Double?
                    var grabLag: Double?
                    if let grab = world.bodies[b].kernel.grab {
                        let lag = (s.positions[grab.vertex] - grab.target).length
                        grabLag = lag
                        grabForce = lag / grab.compliance
                    }
                    let triangles = ProbeGeometry.triangleMeasurement(current: s.positions, reference: reference, triangles: rb.triangles)
                    let kineticEnergy = kinetic(b)
                    let translational = 0.5 * totalMass * centroidVelocity.lengthSquared
                    bodyFrames.append(BodyFrame(
                        centroid: pair(centroid), centroidVelocity: pair(centroidVelocity), spinAngularVelocity: angular / inertia,
                        boundaryVelocityRMS: boundaryRMS,
                        residualSpeedRMS: ProbeGeometry.residualSpeedRMS(positions: s.positions, velocities: s.velocities, masses: rb.masses),
                        rigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: s.positions, reference: reference, masses: rb.masses),
                        maxRigidRemovedDisplacementMeters: maximum, minimumGroundGapMeters: groundGap, groundForceNewton: groundForce,
                        strictSelfCrossings: ProbeGeometry.trueCrossings(s.positions, loops: rb.loops).count,
                        invertedTriangles: triangles.invertedCount, minimumTriangleAreaRatio: triangles.minimumSignedAreaRatio,
                        kineticEnergyJ: kineticEnergy, translationalKineticEnergyJ: translational,
                        spinKineticEnergyJ: 0.5 * angular * angular / inertia, gravityPotentialJ: gravityPotential(b),
                        grabForceNewton: grabForce, grabLagMeters: grabLag
                    ))
                }
                var crossCrossings = 0
                let boxes = allPositions.map(bounds)
                for a in runBodies.indices {
                    for b in runBodies.indices where b > a {
                        if boxes[a].upper.x < boxes[b].lower.x || boxes[b].upper.x < boxes[a].lower.x
                            || boxes[a].upper.y < boxes[b].lower.y || boxes[b].upper.y < boxes[a].lower.y { continue }
                        for (i, j) in loopEdges(runBodies[a].loops) {
                            for (k, l) in loopEdges(runBodies[b].loops) where Geometry.segmentsIntersect(allPositions[a][i], allPositions[a][j], allPositions[b][k], allPositions[b][l]) {
                                crossCrossings += 1
                            }
                        }
                    }
                }
                var wallCrossings = 0
                var insideWall = 0
                var wallOffset = 0.0
                if let wall = configuration.obstacles.first {
                    let offset = world.obstacleOffsets[0]
                    wallOffset = offset.x
                    let polygon = wall.vertices(offset: offset)
                    for (b, rb) in runBodies.enumerated() {
                        for (i, j) in loopEdges(rb.loops) {
                            for k in polygon.indices where Geometry.segmentsIntersect(allPositions[b][i], allPositions[b][j], polygon[k], polygon[(k + 1) % polygon.count]) { wallCrossings += 1 }
                        }
                        insideWall += rb.boundary.filter { World.pointInRing(allPositions[b][$0], indices: Array(polygon.indices), positions: polygon) }.count
                    }
                }
                var within10h: [Double]?
                var within1mm: [Double]?
                if mode == "squeeze" {
                    var near10h: [Double] = []
                    var near1mm: [Double] = []
                    for (b, other) in [(0, 1), (1, 0)] {
                        let rings = world.bodies[other].kernel.reference.rings
                        let onBoundary = Set(runBodies[b].boundary)
                        let gaps = allPositions[b].indices.map { i in
                            onBoundary.contains(i) ? World.minimumGap(points: [allPositions[b][i]], rings: rings, positions: allPositions[other]) : Double.infinity
                        }
                        var l10 = 0.0
                        var l1 = 0.0
                        for (i, j) in loopEdges(runBodies[b].loops) {
                            let length = (allPositions[b][j] - allPositions[b][i]).length
                            if max(gaps[i], gaps[j]) < 10.0 * h0 { l10 += length }
                            if max(gaps[i], gaps[j]) < 1e-3 { l1 += length }
                        }
                        near10h.append(l10)
                        near1mm.append(l1)
                    }
                    within10h = near10h
                    within1mm = near1mm
                }
                let stored = world.storedEnergy(positions: allPositions)
                let mechanical = runBodies.indices.reduce(0.0) { $0 + kinetic($1) + gravityPotential($1) }
                let outer = result.segments.flatMap(\.outer)
                // Newton diagnostics of a substep come island after island, each starting at outer iteration 0.
                var islandRows: [[Int]] = []
                var islandDOFs: [[Int]] = []
                for segment in result.segments {
                    var chunks: [[WorldOuterDiagnostic]] = []
                    for d in segment.outer {
                        if d.outerIteration == 0 || chunks.isEmpty { chunks.append([d]) } else { chunks[chunks.count - 1].append(d) }
                    }
                    islandRows.append(zip(chunks, segment.islands).map { chunk, group in
                        let last = chunk.last!
                        return last.selfRows + group.count + last.crossRows + last.externalRows + last.groundRows
                    })
                    islandDOFs.append(segment.islands.map { world.makeLayout(bodyIndices: $0).dofCount })
                }
                let last = result.segments.last
                let record = MultiFrame(
                    phase: phase, frame: frameNumber, timeSeconds: world.time, stopReason: result.stopReason.rawValue,
                    substepStopReasons: result.segments.map(\.stopReason.rawValue), splits: result.splits,
                    splitCauses: result.splitCauses.map(\.rawValue),
                    splitDepths: result.segments.map(\.splitDepth), polylineLegs: result.segments.map(\.polylineLegs),
                    chordEvents: result.segments.enumerated().compactMap { piece, segment in
                        segment.chordEvent.map { e in
                            // Ground events carry edge owner Int.min and edge -1.
                            func local(_ owner: Int, _ index: Int) -> Double {
                                if owner == Int.min || index < 0 { return Double(index) }
                                return Double(index - (owner >= 0 ? layoutAll.particleOffsets[owner] : layoutAll.obstacleNodeOffsets[-1 - owner]))
                            }
                            return [Double(piece), Double(e.pointOwner), local(e.pointOwner, e.point), Double(e.edgeOwner),
                                    local(e.edgeOwner, e.edge0), local(e.edgeOwner, e.edge1), e.eventFraction]
                        }
                    },
                    seedRounds: result.segments.map(\.seedRounds),
                    seedConstraints: result.segments.map(\.seedConstraints), outerIterations: result.segments.map(\.outer.count),
                    maxRelativeLinearResidual: outer.map(\.relativeLinearResidual).max() ?? 0.0,
                    groundRows: last?.groundRows ?? 0, externalRows: last?.externalRows ?? 0, crossRows: last?.crossRows ?? 0,
                    selfRows: last?.selfRows ?? 0,
                    maxGroundRowsDuringSolve: outer.map(\.groundRows).max() ?? 0, maxExternalRowsDuringSolve: outer.map(\.externalRows).max() ?? 0,
                    maxCrossRowsDuringSolve: outer.map(\.crossRows).max() ?? 0,
                    minimumSubstepGroundGapMeters: result.segments.compactMap(\.minimumGroundGap).min(),
                    minimumSubstepExternalGapMeters: result.segments.compactMap(\.minimumExternalGap).min(),
                    minimumSubstepCrossGapMeters: result.segments.compactMap(\.minimumCrossGap).min(),
                    islands: result.segments.map(\.islands), islandDOFs: islandDOFs, islandLowRankRows: islandRows,
                    islandMerges: result.segments.map(\.islandMerges),
                    bodies: bodyFrames, crossBodyCrossings: crossCrossings, wallCrossings: wallCrossings, boundaryPointsInsideWall: insideWall,
                    contactLengthsWithin10hMeters: within10h, contactLengthsWithin1mmMeters: within1mm, wallOffsetMeters: wallOffset,
                    storedEnergyJ: stored, externalWorkJ: work, pathExternalWorkJ: path, dragDissipationJ: drag, materialDissipationJ: material,
                    cumulativeExternalWorkJ: cumulativeWork, cumulativeDragDissipationJ: cumulativeDrag, cumulativeMaterialDissipationJ: cumulativeMaterial,
                    energyResidualJ: (mechanical - energy0) + (stored - stored0) + cumulativeDrag + cumulativeMaterial - cumulativeWork,
                    cpuSeconds: cpu, newtonCPUSeconds: outer.reduce(0.0) { $0 + $1.cpuSeconds },
                    segmentCPUSeconds: result.segments.reduce(0.0) { $0 + $1.cpuSeconds },
                    ledgerCPUSeconds: result.segments.reduce(0.0) { $0 + $1.ledgerCPUSeconds },
                    threadCPUSeconds: threadCPU, wallSeconds: wall,
                    stateHash: stateHash(allPositions, world.bodies.map(\.kernel.state.velocities))
                )
                let recordLine = try encodeLine(record)
                try handle.write(contentsOf: recordLine)
                if let profileHandle {
                    try profileHandle.write(contentsOf: encodeLine(ProfileFrame(
                        kind: "frame", frame: frameNumber, cpuSeconds: cpu, threadCPUSeconds: threadCPU, wallSeconds: wall,
                        instructions: countersEnded.instructions - countersStarted.instructions,
                        cycles: countersEnded.cycles - countersStarted.cycles,
                        stopReason: record.stopReason, stateHash: record.stateHash, recordHash: try recordHash(recordLine),
                        outerIterations: record.outerIterations, islandDOFs: islandDOFs,
                        nanoseconds: frameProfile.nanoseconds, calls: frameProfile.calls, trace: Trace.drain()
                    )))
                }
                let gapText = [record.minimumSubstepGroundGapMeters, record.minimumSubstepExternalGapMeters, record.minimumSubstepCrossGapMeters]
                    .map { $0.map { String(format: "%.2e", $0) } ?? "-" }.joined(separator: "/")
                let v0 = bodyFrames[0].centroidVelocity
                print("phase=\(phase) frame=\(frameNumber) stop=\(record.stopReason) rows=g\(record.groundRows)/e\(record.externalRows)/c\(record.crossRows) gaps=\(gapText) v0=(\(String(format: "%.4f", v0[0])),\(String(format: "%.4f", v0[1]))) splits=\(record.splits) cpu=\(String(format: "%.3f", cpu))")
                if let failure = result.failure {
                    if let failureOutput {
                        let frozen = MultiFailure(
                            phase: phase, frame: frameNumber, stopReason: result.stopReason.rawValue, timeSeconds: failure.time, h: failure.h,
                            splitDepth: failure.splitDepth, seedRounds: failure.seedRounds, seedConstraintCount: failure.seedConstraints.count,
                            failingEvent: failure.failingEvent.map { [Double($0.point), Double($0.edge0), Double($0.edge1), $0.eventFraction] },
                            fills: failure.fills,
                            positions: failure.positions.map { $0.map(pair) }, velocities: failure.velocities.map { $0.map(pair) },
                            inertialTarget: failure.inertialTarget.map { $0.map(pair) }, initialIterate: failure.initialIterate.map { $0.map(pair) },
                            chordAnalysis: chordAnalysis(world: world, failure: failure)
                        )
                        try encodeLine(frozen).write(to: URL(fileURLWithPath: failureOutput))
                    }
                    print("MULTI mode=\(mode) status=failed phase=\(phase) frame=\(frameNumber) reason=\(result.stopReason.rawValue) depth=\(failure.splitDepth) h=\(failure.h)")
                    return
                }
                if stopAfterSeparation {
                    if record.maxCrossRowsDuringSolve > 0 || result.segments.contains(where: { $0.crossRows > 0 }) { contactStarted = true }
                    if contactStarted && separationFrame == nil
                        && result.segments.allSatisfy({ $0.crossRows == 0 && ($0.minimumCrossGap ?? 0.0) > h0 })
                        && outer.allSatisfy({ $0.crossRows == 0 }) {
                        separationFrame = frame
                    }
                    if let separationFrame, frame >= separationFrame + 60 { break }
                }
            }
        }
        print("MULTI mode=\(mode) status=completed frames=\(frameNumber)")
    }
}
