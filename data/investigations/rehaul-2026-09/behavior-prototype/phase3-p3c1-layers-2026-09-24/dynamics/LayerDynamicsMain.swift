import Foundation

// Phase 3 batch P3-C1 layer dynamics (design C.4 CD1 and the task's two runs). Asset bodies as in the phase-2 and P3-B
// runners: 271 face-only construction, knot distance rows only, the normal-state 1.x inertial mass spread over the latex
// triangle-area shares, air drag 0.5 rho 0.47 A_normal, tau 0.04, gravity g * weight / inertia with g = 9.80665; mu = 0
// (friction is another track). Frames of 1/120 s with 2 substeps; one ndjson record per frame, written as it is computed.
// Modes:
//   rejoin-free:    two round normal bodies at rest, zero gravity; A (back layer) overlaps B (normal) by 30 % of the normal
//                   net area (B to the right of A); at t = 0 A returns to the normal layer; 2 s.
//   rejoin-ground:  CD1: the same pair standing on the ground (lowest points 2h above it) with gravity; A (back) and B settle
//                   apart from each other for 1 s, then A returns to the normal layer; 2 s more.
//   exclude-rejoin: zero gravity; A moves at 0.3 m/s toward B at rest (tips 2 mm apart); two frames after the first frame
//                   with cross-body rows A goes to the front layer (excluded while in contact), 0.25 s later back to the
//                   normal layer (deferred while it overlaps B, admitted once apart); 2 s in total.
//   rejoin-stacked-<p>: CD1 stacked (added by the review fixes): B is A translated along +y so that they overlap by p % of
//                   the normal net area (p = 30, 10, 3), A stands on the ground (lowest point 2h above it), gravity; at t = 0
//                   A (back) returns to the normal layer, so E_sep has to lift B against its weight; 4 s.

let g = 9.80665
let h0 = SelfContactBarrier.activationDistance

struct Body {
    var kernel: Kernel
    let masses: [Double]
    let outer: [Int]
    let triangles: [[Int]]
    let ratio: Double
    let inertial: Double
}

struct BodyRecord: Codable {
    let layer: String
    let centroid: [Double]
    let centroidVelocity: [Double]
    let centroidSpeed: Double
    let maxVertexSpeed: Double
    /// Largest de-rigidified displacement against the body's shape at t = 0 (mass-weighted rigid fit).
    let deRigidMax: Double
    let kineticEnergy: Double
    let invertedTriangles: Int
}

struct Record: Codable {
    let kind: String
    let frame: Int
    let time: Double
    let stopReason: String
    let splits: Int
    let pieces: Int
    let pairState: String
    let overlapArea: Double
    let separationEnergy: Double
    let storedEnergy: Double
    let admissionEnergy: Double
    let releaseEnergy: Double
    let separationAdmission: Double
    let separationRelease: Double
    let dragDissipation: Double
    let materialDissipation: Double
    let transitions: [String]
    let crossRows: Int
    let minimumCrossGap: Double?
    let minimumGroundGap: Double?
    let admittedCrossing: Bool
    let islands: [[Int]]
    let bodies: [BodyRecord]
    let cpuSeconds: Double
}

struct Header: Codable {
    let kind: String
    let mode: String
    let dt: Double
    let substeps: Int
    let inertialMassKg: Double
    let weightRatio: Double
    let normalNetAreaM2: Double
    let initialOverlapM2: Double
    let separationPressureNPerM: Double
    let initialSeparationEnergyJ: Double
    let cd1EnergyBoundJ: Double
    let sourceCommit: String
    let taskID: String
    let startedAt: String
}

struct Summary: Codable {
    let kind: String
    let mode: String
    let frames: Int
    let failures: Int
    let splits: Int
    let admittedCrossingFrames: Int
    let invertedFrames: Int
    let switchTime: Double?
    let excludeTime: Double?
    let deferredTime: Double?
    let admittedTime: Double?
    let separationDuration: Double?
    let maxCentroidSpeedA: Double
    let maxCentroidSpeedB: Double
    let maxVertexSpeed: Double
    let maxVertexSpeedWhileDeferred: Double
    let maxDeRigid: Double
    let maxDeRigidWhileDeferred: Double
    let maxSeparationEnergy: Double
    let bookedSeparationAdmission: Double
    let bookedSeparationRelease: Double
    let bookedAdmission: Double
    let bookedRelease: Double
    let minimumCrossGapAfterAdmission: Double?
    let finalCentroidDistance: Double
    let meanCPUms: Double
}

enum RunError: Error { case usage(String) }

func argument(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func number(_ json: [String: Any], _ key: String) -> Double { (json[key] as! NSNumber).doubleValue }

func assetBody(_ shape: String, assets: String, massDirectory: String, translation: Vec2, velocity: Vec2) throws -> Body {
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "\(massDirectory)/\(shape)-standard-mass.json"))) as! [String: Any]
    let inertial = number(json, "inertial_mass_kg")
    let airDrag = 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * number(json, "normal_net_area_m2")
    let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh"))
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    let latexMass = asset.materialMasses.reduce(0.0, +)
    var particles = asset.makeMaterialState(frame: .normal, translation: translation)
    particles.previousPositions = particles.positions
    for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
    particles.velocities = Array(repeating: velocity, count: particles.positions.count)
    var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04))
    kernel.setFill(0.5)
    return Body(kernel: kernel, masses: asset.materialMasses.map { $0 * inertial / latexMass }, outer: asset.rings[0].indices,
                triangles: asset.materialTriangles, ratio: number(json, "weight_to_inertia_ratio"), inertial: inertial)
}

func overlap(_ world: World) -> Double {
    let a = world.bodies[0].kernel, b = world.bodies[1].kernel
    let n = a.state.positions.count
    return PolygonOverlapMath.overlap(positions: a.state.positions + b.state.positions, first: a.reference.rings,
                                      second: b.reference.rings.map { Ring(indices: $0.indices.map { $0 + n }, role: $0.role) }).area
}

func rigidFitResidual(current: [Vec2], reference: [Vec2], masses: [Double]) -> Double {
    let total = masses.reduce(0.0, +)
    let cx = zip(current, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    let cr = zip(reference, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    var s = 0.0, c = 0.0
    for i in current.indices {
        let r = reference[i] - cr, x = current[i] - cx
        s += masses[i] * Vec2.cross(r, x)
        c += masses[i] * Vec2.dot(r, x)
    }
    let angle = atan2(s, c)
    let (sn, cs) = (sin(angle), cos(angle))
    var worst = 0.0
    for i in current.indices {
        let d = reference[i] - cr
        worst = max(worst, (current[i] - (cx + Vec2(x: cs * d.x - sn * d.y, y: sn * d.x + cs * d.y))).length)
    }
    return worst
}

func pairName(_ key: WorldPairKey) -> String {
    switch key {
    case .bodies(let a, let b): return "bodies(\(a),\(b))"
    case .external(let b, let k): return "external(\(b),\(k))"
    case .ground(let b): return "ground(\(b))"
    }
}

@main
enum LayerDynamicsMain {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        let stackedShares = ["rejoin-stacked-30": 0.3, "rejoin-stacked-10": 0.1, "rejoin-stacked-3": 0.03]
        guard let assets = argument("--assets"), let massDirectory = argument("--mass-dir"), let output = argument("--output"),
              let mode = argument("--mode"), ["rejoin-free", "rejoin-ground", "exclude-rejoin"].contains(mode) || stackedShares[mode] != nil else {
            throw RunError.usage("--assets --mass-dir --output --mode rejoin-free|rejoin-ground|exclude-rejoin|rejoin-stacked-30|rejoin-stacked-10|rejoin-stacked-3 [--commit --task]")
        }
        let stackedShare = stackedShares[mode]
        let commit = argument("--commit") ?? "working-tree"
        let task = argument("--task") ?? "P3-C1-LD"
        let dt = 1.0 / 120.0
        let substeps = 2
        let massJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "\(massDirectory)/round-standard-mass.json"))) as! [String: Any]
        let normalArea = number(massJSON, "normal_net_area_m2")

        // Placement: B is A translated by s along +x (along +y when stacked); for the rejoin runs s gives a 30 % overlap of the
        // normal net area (the stacked share when stacked).
        var probeA = try assetBody("round", assets: assets, massDirectory: massDirectory, translation: .zero, velocity: .zero)
        let positionsA = probeA.kernel.state.positions
        let rings = probeA.kernel.reference.rings
        let n = positionsA.count
        let axis = stackedShare == nil ? Vec2(x: 1.0, y: 0.0) : Vec2(x: 0.0, y: 1.0)
        func overlapAt(_ s: Double) -> Double {
            PolygonOverlapMath.overlap(positions: positionsA + positionsA.map { $0 + axis * s }, first: rings,
                                       second: rings.map { Ring(indices: $0.indices.map { $0 + n }, role: $0.role) }).area
        }
        let width = stackedShare == nil ? positionsA.map(\.x).max()! - positionsA.map(\.x).min()! : positionsA.map(\.y).max()! - positionsA.map(\.y).min()!
        var s: Double
        if mode == "exclude-rejoin" {
            // Rightmost point of A and leftmost point of B (= A shifted) 2 mm apart.
            s = width + 0.002
        } else {
            var lower = 0.0, upper = width
            for _ in 0..<80 {
                let middle = 0.5 * (lower + upper)
                if overlapAt(middle) > (stackedShare ?? 0.3) * normalArea { lower = middle } else { upper = middle }
            }
            s = 0.5 * (lower + upper)
        }
        let lowest = positionsA.map(\.y).min()!
        let groundY = lowest - 2.0 * h0
        var configuration = WorldConfiguration()
        let onGround = mode == "rejoin-ground" || stackedShare != nil
        let gravity = onGround ? Vec2(x: 0.0, y: -g) : .zero
        if onGround { configuration.ground = Ground(y: groundY) }
        probeA = try assetBody("round", assets: assets, massDirectory: massDirectory, translation: .zero, velocity: mode == "exclude-rejoin" ? Vec2(x: 0.3, y: 0.0) : .zero)
        let bodyB = try assetBody("round", assets: assets, massDirectory: massDirectory, translation: axis * s, velocity: .zero)
        let bodies = [probeA, bodyB]
        let layers: [WorldLayer] = mode == "exclude-rejoin" ? [.normal, .normal] : [.back, .normal]
        var world = try World(bodies: bodies.map(\.kernel), configuration: configuration, weightRatios: bodies.map(\.ratio), layers: layers)
        let initialOverlap = overlap(world)
        let potential = world.separationPotential(0, 1)
        let initialEnergy = world.separationEnergy(0, 1, positions: world.bodies.map(\.kernel.state.positions))
        let reference = world.bodies.map(\.kernel.state.positions)

        FileManager.default.createFile(atPath: output, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: output) else { throw RunError.usage("cannot write \(output)") }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func write<T: Encodable>(_ value: T) throws {
            var data = try encoder.encode(value)
            data.append(0x0A)
            handle.write(data)
        }
        let formatter = ISO8601DateFormatter()
        try write(Header(kind: "header", mode: mode, dt: dt, substeps: substeps, inertialMassKg: bodies[0].inertial, weightRatio: bodies[0].ratio,
                         normalNetAreaM2: normalArea, initialOverlapM2: initialOverlap, separationPressureNPerM: potential.pressure,
                         initialSeparationEnergyJ: initialEnergy, cd1EnergyBoundJ: 0.5 * bodies[0].inertial * 0.7 * 0.7,
                         sourceCommit: commit, taskID: task, startedAt: formatter.string(from: Date())))
        print("mode=\(mode) offset=\(s) overlap=\(initialOverlap) (\(initialOverlap / normalArea) of A_normal) P_sep=\(potential.pressure) E_sep0=\(initialEnergy) bound=\(0.5 * bodies[0].inertial * 0.49)")

        let settle = mode == "rejoin-ground" ? 1.0 : 0.0
        let total = settle + (stackedShare == nil ? 2.0 : 4.0)
        let frames = Int((total / dt).rounded())
        var switchTime: Double?, excludeTime: Double?, deferredTime: Double?, admittedTime: Double?
        var contactFrame: Int?
        var failures = 0, splits = 0, crossingFrames = 0, invertedFrames = 0
        var maxSpeedA = 0.0, maxSpeedB = 0.0, maxVertex = 0.0, maxVertexDeferred = 0.0, maxDeRigid = 0.0, maxDeRigidDeferred = 0.0, maxSeparation = 0.0
        var bookedSepOn = 0.0, bookedSepOff = 0.0, bookedAdmission = 0.0, bookedRelease = 0.0
        var minGapAfter: Double?
        var cpu = 0.0
        for frame in 1...frames {
            let t0 = world.time
            switch mode {
            case "rejoin-ground":
                if switchTime == nil && t0 >= settle - 1e-9 { world.setLayer(.normal, body: 0); switchTime = t0 }
            case "exclude-rejoin":
                if let c = contactFrame, frame == c + 2 { world.setLayer(.front, body: 0); excludeTime = t0 }
                if let e = excludeTime, switchTime == nil, t0 >= e + 0.25 - 1e-9 { world.setLayer(.normal, body: 0); switchTime = t0 }
            default:
                // rejoin-free and rejoin-stacked-<p>
                if frame == 1 { world.setLayer(.normal, body: 0); switchTime = t0 }
            }
            let started = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: gravity)
            let seconds = Double(clock() - started) / Double(CLOCKS_PER_SEC)
            cpu += seconds
            if !result.stopReason.isSuccess { failures += 1 }
            splits += result.splits
            var transitions: [String] = []
            var sepOn = 0.0, sepOff = 0.0, admission = 0.0, release = 0.0, drag = 0.0, material = 0.0
            for segment in result.segments {
                for transition in segment.pairTransitions {
                    transitions.append("\(pairName(transition.pair)):\(transition.from.rawValue)->\(transition.to.rawValue)@\(transition.time)")
                    if case .bodies = transition.pair {
                        if transition.to == .deferred && deferredTime == nil { deferredTime = transition.time }
                        if transition.to == .admitted && switchTime != nil && admittedTime == nil { admittedTime = transition.time }
                    }
                }
                sepOn += segment.separationAdmission
                sepOff += segment.separationRelease
                admission += segment.admissionEnergy
                release += segment.releaseEnergy
                drag += segment.dragDissipation
                material += segment.materialDissipation
            }
            bookedSepOn += sepOn; bookedSepOff += sepOff; bookedAdmission += admission; bookedRelease += release
            let crossRows = result.segments.map(\.crossRows).max() ?? 0
            if mode == "exclude-rejoin" && contactFrame == nil && crossRows > 0 { contactFrame = frame }
            let positions = world.bodies.map(\.kernel.state.positions)
            let state = world.pairState(0, 1)
            let admittedCrossing = state == .admitted && World.ringSetsIntersect(world.bodies[0].kernel.reference.rings, positions[0], world.bodies[1].kernel.reference.rings, positions[1])
            if admittedCrossing { crossingFrames += 1 }
            var bodyRecords: [BodyRecord] = []
            var inverted = 0
            for (k, body) in world.bodies.enumerated() {
                let st = body.kernel.state
                let masses = bodies[k].masses
                let total = masses.reduce(0.0, +)
                let c = zip(st.positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
                let v = zip(st.velocities, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
                let vmax = st.velocities.map(\.length).max()!
                let deRigid = rigidFitResidual(current: st.positions, reference: reference[k], masses: masses)
                let flipped = bodies[k].triangles.filter { t in Vec2.cross(st.positions[t[1]] - st.positions[t[0]], st.positions[t[2]] - st.positions[t[0]]) <= 0.0 }.count
                inverted += flipped
                let kinetic = zip(st.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared }
                bodyRecords.append(BodyRecord(layer: "\(world.layers[k])", centroid: [c.x, c.y], centroidVelocity: [v.x, v.y], centroidSpeed: v.length,
                                              maxVertexSpeed: vmax, deRigidMax: deRigid, kineticEnergy: kinetic, invertedTriangles: flipped))
                if switchTime != nil {
                    if k == 0 { maxSpeedA = max(maxSpeedA, v.length) } else { maxSpeedB = max(maxSpeedB, v.length) }
                    maxVertex = max(maxVertex, vmax)
                    maxDeRigid = max(maxDeRigid, deRigid)
                    if state == .deferred { maxVertexDeferred = max(maxVertexDeferred, vmax); maxDeRigidDeferred = max(maxDeRigidDeferred, deRigid) }
                }
            }
            if inverted > 0 { invertedFrames += 1 }
            let separation = world.separationEnergy(0, 1, positions: positions)
            maxSeparation = max(maxSeparation, state == .deferred ? separation : 0.0)
            let gap = result.segments.last?.minimumCrossGap
            if admittedTime != nil, let gap { minGapAfter = min(minGapAfter ?? gap, gap) }
            try write(Record(
                kind: "frame", frame: frame, time: world.time, stopReason: result.stopReason.rawValue, splits: result.splits, pieces: result.segments.count,
                pairState: state.rawValue, overlapArea: overlap(world), separationEnergy: state == .deferred ? separation : 0.0,
                storedEnergy: world.storedEnergy(positions: positions), admissionEnergy: admission, releaseEnergy: release,
                separationAdmission: sepOn, separationRelease: sepOff, dragDissipation: drag, materialDissipation: material,
                transitions: transitions, crossRows: crossRows, minimumCrossGap: gap, minimumGroundGap: result.segments.last?.minimumGroundGap,
                admittedCrossing: admittedCrossing, islands: result.segments.last?.islands ?? [], bodies: bodyRecords, cpuSeconds: seconds
            ))
            if !result.stopReason.isSuccess { print("frame \(frame) failed: \(result.stopReason)"); break }
        }
        let cA = world.bodies[0].kernel.state.positions, cB = world.bodies[1].kernel.state.positions
        let distance = (cB.reduce(Vec2.zero, +) / Double(cB.count) - cA.reduce(Vec2.zero, +) / Double(cA.count)).length
        let summary = Summary(
            kind: "summary", mode: mode, frames: frames, failures: failures, splits: splits, admittedCrossingFrames: crossingFrames,
            invertedFrames: invertedFrames, switchTime: switchTime, excludeTime: excludeTime, deferredTime: deferredTime, admittedTime: admittedTime,
            separationDuration: admittedTime.flatMap { a in (mode == "exclude-rejoin" ? switchTime : deferredTime).map { a - $0 } },
            maxCentroidSpeedA: maxSpeedA, maxCentroidSpeedB: maxSpeedB, maxVertexSpeed: maxVertex, maxVertexSpeedWhileDeferred: maxVertexDeferred,
            maxDeRigid: maxDeRigid, maxDeRigidWhileDeferred: maxDeRigidDeferred, maxSeparationEnergy: maxSeparation,
            bookedSeparationAdmission: bookedSepOn, bookedSeparationRelease: bookedSepOff, bookedAdmission: bookedAdmission, bookedRelease: bookedRelease,
            minimumCrossGapAfterAdmission: minGapAfter, finalCentroidDistance: distance, meanCPUms: 1000.0 * cpu / Double(frames)
        )
        try write(summary)
        handle.closeFile()
        let data = try encoder.encode(summary)
        print(String(data: data, encoding: .utf8)!)
    }
}
