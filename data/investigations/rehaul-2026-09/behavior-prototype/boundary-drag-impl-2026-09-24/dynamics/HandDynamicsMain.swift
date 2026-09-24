import Foundation

// Boundary drag implementation (task BFD-IMPL, docs/handoff/v2-boundary-drag-design-2026-09-24.md batches 2 and 3 with
// addendum A): the batch 1 runner (boundary-drag-b1-2026-09-24/bfd-scratch.diff) and the addendum scratch flags
// (visc-scratch.diff, rot-scratch.diff) on the formal implementation. The drag goes through WorldConfiguration.boundaryDrag:
// --form-share phi_f (default 1, the World default; 0 = decision 270 only), --visc-n/--visc-t/--rot-damp override the
// low-speed terms (absent: the World defaults 0.003, 0.003 m/s and 0.6/s when phi_f > 0, addendum A.3 / review X7).
// Rotation settings (addendum A.2): --lock-move 1 and --lock-grab 1 set "not allowed"; --toggle-at a,b switches both to
// "not allowed" at a and back to allowed at b (seconds of scenario time). --ramp T accelerates the cursor to --speed over
// T seconds (BD14(b)); --press side presses the rightmost outer vertex instead of the top one; --release-after S releases
// a move or follow hand S seconds into its hold phase (BD14(a)). The header records the Kernel parameters the World used;
// every record carries the orientation-hold reading (delta, kappa, torques) when a hold is active.
// --travel/--hold/--direction/--gravity/--after generalise the move, follow and throw scenarios, "drop" is a free fall
// from rest in the asset orientation and "table" writes the rigid-translation force and torque table of the seven assets.

// Phase 3 batch P3-B hand dynamics (design B.4 GD1-GD7). Asset bodies as in the phase-2 runners: 271 face-only
// construction, knot distance rows only, the normal-state 1.x inertial mass spread over the latex triangle-area shares,
// air drag 0.5 rho 0.47 A_normal, tau 0.04, gravity g * weight / inertia with g = 9.80665. Hands with the default 1.x
// coefficients (k = 26^2 M, c = 2 0.9 26 M, F = F_d = max(2 N, M g)); friction is not in this batch (mu = 0).
// The cursor is commanded at every piece end: step(dt: h, substeps: 1) with h = 1/240 s, so every record is one piece
// (for a piecewise-linear cursor this is the per-piece target of 1/120 s frames with 2 substeps; --frame 1 runs the
// 1/120 s x 2 schedule instead and records frames).
// Modes:
//   follow (GD1, GD3): grabbed at the top outer vertex, cursor +x at --speed for 0.5 m, then held 0.5 s.
//   still (GD2):       grabbed at the top outer vertex, cursor held 2 s, then +x at 0.05 m/s for 2 s.
//   wall (GD4, GD2):   grabbed at the rightmost outer vertex 20 mm left of a static wall, cursor +x at 0.3 m/s until
//                      50 mm inside the wall face, held 1 s, released, 1 s more.
//   throw (GD5):       follow at 1.0 m/s, released at the end of the 0.5 m (cursor still moving), 1 s more.
//   move (GD6):        move (mass-weighted centroid) pressed at the top outer vertex, cursor +x at --speed for 0.5 m,
//                      held 0.5 s.
//   ball (GD7, GD2):   round A settled alone 6 s on the ground (ballPresettle); round B hanging from a grab at its top outer vertex, bottom 30 mm above
//                      top(A) - 10 mm and 20 mm + ballApproach left of A; 0.5 s settling with the cursor held, then the
//                      cursor goes down 30 mm in 0.2 s (B's bottom then 10 mm below the top of A, plus the grab sag of
//                      about 1.7 mm), accelerates along that line to 0.3 m/s over ballRamp and keeps 0.3 m/s until B would
//                      have passed A, 0.5 s more. Records B's rotation and the closest A-B pair direction (the contact
//                      normal when the pair is within the barrier range).

let g = 9.80665
/// Ball mode: B hanging from its top vertex swings about the grab with a period of about 3.0 s. A cursor that accelerates
/// uniformly over one period leaves little residual swing, so B reaches A upright (in results-ball the rotation of B peaks
/// at -8.3 deg during the ramp, stays within -1.6 to -2.3 deg from 3.45 s to 4.5 s and within -0.6 to -1.6 deg until the
/// contact at 4.92 s); the approach is 0.5 x 0.3 x 3.0 m.
let ballRamp = 3.0
let ballApproach = 0.5 * 0.3 * ballRamp
/// Ball mode: A alone on the ground for this long before the scenario starts (it topples off its knot and comes to rest).
let ballPresettle = 6.0
let h0 = SelfContactBarrier.activationDistance

struct Body {
    var kernel: Kernel
    let masses: [Double]
    let outer: [Int]
    let loops: [AssetLoop]
    let triangles: [[Int]]
    let reference: [Vec2]
    let ratio: Double
    let inertial: Double
    let airDrag: Double
    let formShare: Double
}

struct HandRecord: Codable {
    let body: Int
    let kind: String
    let target: [Double]
    let anchor: [Double]
    let spring: [Double]
    let damping: [Double]
    let followError: Double
}

struct Record: Codable {
    let kind: String
    let step: Int
    let time: Double
    let stopReason: String
    let splits: Int
    let pieces: Int
    let cursor: [Double]
    let hands: [HandRecord]
    let handWorkJ: Double
    let handDissipationJ: Double
    let centroids: [[Double]]
    let centroidVelocities: [[Double]]
    /// Grabbed (or moved) body: de-rigidified velocities of the anchor-neighbourhood vertices (weight >= e^-2 of the peak,
    /// i.e. within 2 sigma of arc), as flat x, y pairs; for a move, the outer vertices within 2 sigma of arc of the press point.
    let neighbourhoodVelocities: [Double]
    /// Largest inward de-rigidified displacement of the windward outer vertices (reference normal . +x > 0.5) of the handled
    /// body against its shape at t = 0, and the largest de-rigidified displacement overall / its boundary mean / near the
    /// press point.
    let windwardIndentation: Double
    let deRigidMax: Double
    let deRigidMean: Double
    let deRigidNearPress: Double
    /// x extent of the handled body (m).
    let extentX: Double
    let minimumCrossGap: Double?
    let minimumExternalGap: Double?
    let minimumGroundGap: Double?
    let crossings: Int
    let inverted: Int
    let cpuSeconds: Double
    /// Ball mode: rotation of B (rad, mass-weighted rigid fit against t = 0) and the unit direction from the closest point
    /// of A's outer ring to the closest point of B's outer ring (vertex-segment pairs both ways) with that distance.
    let handledRotation: Double?
    let pairDirection: [Double]?
    let pairDistance: Double?
    /// Batch 1: unwrapped mass-weighted rigid-fit rotation of the handled body against t = 0 (rad), its angular velocity
    /// L / I about the mass centroid (rad/s), Newton (outer) iterations summed over the pieces and islands of the step,
    /// the GD6 dent without the nozzle vertices {0, 1, 2, 93, 94, 95}, the body-stagnation dent (outer vertices farther
    /// than 15 % of the perimeter in arc from the nozzle point), and the largest leeward outward de-rigidified
    /// displacement (reference normal . direction < -0.5, nozzle excluded). Windward/leeward use the motion direction.
    let rotation: Double
    let omega: Double
    let newtonIterations: Int
    let windwardDent: Double
    let bodyDent: Double
    let leewardBulge: Double
    /// The same dents with the windward set chosen every record from the rotated reference normals against the current
    /// centroid velocity direction (the motion direction while |v| < 0.05 m/s), nozzle excluded: follows a turning body.
    let dynamicWindwardDent: Double
    let dynamicBodyDent: Double
    /// Orientation hold of the handled body (addendum A.2.7), nil without a hold.
    let holdDelta: Double?
    let holdCorrelation: Double?
    let holdSpringTorque: Double?
    let holdDampingTorque: Double?
}

struct Header: Codable {
    let kind: String
    let mode: String
    let shape: String
    let state: String
    let speed: Double
    let dt: Double
    let substeps: Int
    let inertialMassKg: Double
    let weightRatio: Double
    let stiffness: Double
    let damping: Double
    let forceCap: Double
    let sigmaArcSupport: Int
    let width: Double
    let sourceCommit: String
    let taskID: String
    let startedAt: String
    let formDragShare: Double
    let formDragBeta: Double
    let referencePerimeter: Double
    let airDragC: Double
    let direction: [Double]
    let gravityOn: Bool
    let travel: Double
    let releaseTime: Double?
    let momentOfInertia: Double
    let viscousNormalSpeed: Double
    let viscousTangentialSpeed: Double
    let rotationalDampingRate: Double
    let lockMove: Bool
    let lockGrab: Bool
    let toggleAt: [Double]?
    let ramp: Double
}

enum RunError: Error { case usage(String) }

func argument(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func number(_ json: [String: Any], _ key: String) -> Double { (json[key] as! NSNumber).doubleValue }

func bounds(_ p: [Vec2]) -> (lower: Vec2, upper: Vec2) {
    (Vec2(x: p.map(\.x).min()!, y: p.map(\.y).min()!), Vec2(x: p.map(\.x).max()!, y: p.map(\.y).max()!))
}

nonisolated(unsafe) var dragArgument = BoundaryDragConfiguration.standard
nonisolated(unsafe) var tauArgument = 0.04
nonisolated(unsafe) var airScaleArgument = 1.0

func assetBody(_ shape: String, state: AssetFrame, assets: String, massDirectory: String, place: ([Vec2]) -> Vec2) throws -> Body {
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "\(massDirectory)/\(shape)-standard-mass.json"))) as! [String: Any]
    let inertial = number(json, "inertial_mass_kg")
    let airDrag = airScaleArgument * 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * number(json, "normal_net_area_m2")
    let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh"))
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    let latexMass = asset.materialMasses.reduce(0.0, +)
    let translation = place(asset.materialPositions(for: state))
    var particles = asset.makeMaterialState(frame: state, translation: translation)
    particles.previousPositions = particles.positions
    for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
    particles.velocities = Array(repeating: .zero, count: particles.positions.count)
    var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tauArgument))
    kernel.setFill(state == .deflated ? 0.0 : (state == .normal ? 0.5 : 1.0))
    // The same pass-down the World does (table mode evaluates the Kernel alone).
    try dragArgument.apply(to: &kernel)
    return Body(
        kernel: kernel, masses: asset.materialMasses.map { $0 * inertial / latexMass }, outer: asset.rings[0].indices, loops: asset.rings,
        triangles: asset.materialTriangles, reference: asset.materialPositions(for: state).map { $0 + translation },
        ratio: number(json, "weight_to_inertia_ratio"), inertial: inertial, airDrag: airDrag, formShare: dragArgument.formDragShare
    )
}

/// Closest pair between two outer rings (vertex of one against a segment of the other, both ways): the point on `a`, the
/// point on `b` and their distance.
func closestPair(_ a: [Vec2], ringA: [Int], _ b: [Vec2], ringB: [Int]) -> (onA: Vec2, onB: Vec2, distance: Double) {
    func project(_ p: Vec2, _ s0: Vec2, _ s1: Vec2) -> Vec2 {
        let d = s1 - s0
        let t = max(0.0, min(1.0, Vec2.dot(p - s0, d) / d.lengthSquared))
        return s0 + d * t
    }
    var best = (onA: Vec2.zero, onB: Vec2.zero, distance: Double.infinity)
    for (ring, other, vertices, points, fromA) in [(ringB, ringA, b, a, false), (ringA, ringB, a, b, true)] {
        for i in ring {
            for k in other.indices {
                let q = project(vertices[i], points[other[k]], points[other[(k + 1) % other.count]])
                let distance = (vertices[i] - q).length
                if distance < best.distance { best = fromA ? (vertices[i], q, distance) : (q, vertices[i], distance) }
            }
        }
    }
    return best
}

/// Mass-weighted rigid fit of `reference` onto `current`: aligned reference positions and the rotation.
func rigidFit(current: [Vec2], reference: [Vec2], masses: [Double]) -> (aligned: [Vec2], angle: Double) {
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
    return (reference.map { r in
        let d = r - cr
        return cx + Vec2(x: cs * d.x - sn * d.y, y: sn * d.x + cs * d.y)
    }, angle)
}

func angularVelocity(_ state: ParticleState, masses: [Double]) -> Double {
    let total = masses.reduce(0.0, +)
    let x = zip(state.positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    let v = zip(state.velocities, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    var angular = 0.0, inertia = 0.0
    for i in masses.indices {
        let r = state.positions[i] - x
        angular += masses[i] * Vec2.cross(r, state.velocities[i] - v)
        inertia += masses[i] * r.lengthSquared
    }
    return angular / inertia
}

struct TableRow: Codable {
    let angleDeg: Double
    let along: Double
    let lateral: Double
    let force: [Double]
    let torque: Double
    let leverArm: Double
    let angularAcceleration: Double
}

struct ZeroTorque: Codable {
    let angleDeg: Double
    let stable: Bool
    let slope: Double
    let naturalFrequency: Double?
    let rotationalDamping: Double
    let dampingRatio: Double?
}

struct AssetTable: Codable {
    let shape: String
    let inertialMassKg: Double
    let airDragC: Double
    let referencePerimeter: Double
    let beta: Double
    let identityRelative: Double
    let average72: Double
    let average360: Double
    let alongRange: [Double]
    let lateralMax: Double
    let leverArmMax: Double
    let angularAccelerationMax: Double
    let alongMinusY: Double
    let momentOfInertia: Double
    let zeroTorque: [ZeroTorque]
    let rows360: [TableRow]
}

/// BM9 / BM4 (scratch): rigid translation at |V| = 1 m/s in the reference (t = 0) configuration, force -grad D with
/// r = V h (independent of h), along/lateral coefficients over C, torque about the mass centroid, zero-torque directions,
/// their stability (d tau / d phi > 0 with phi the body-frame velocity angle), omega_n = sqrt(tau'/I) and the rotational
/// damping c = -d tau / d omega of the rigid field V + omega x r.
func table(shape: String, assets: String, massDirectory: String) throws -> AssetTable {
    let body = try assetBody(shape, state: .normal, assets: assets, massDirectory: massDirectory) { _ in .zero }
    let kernel = body.kernel
    let x0 = kernel.state.positions
    let masses = body.masses
    let total = masses.reduce(0.0, +)
    let c = zip(x0, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    let inertia = zip(x0, masses).reduce(0.0) { $0 + $1.1 * ($1.0 - c).lengthSquared }
    let h = 1.0 / 240.0
    func response(_ velocity: (Int) -> Vec2) -> (force: Vec2, torque: Double) {
        let x = x0.indices.map { x0[$0] + velocity($0) * h }
        let g = kernel.formDragEvaluation(positions: x, substepStart: x0, h: h).gradient
        var f = Vec2.zero, tau = 0.0
        for i in g.indices {
            f = f - g[i]
            tau += Vec2.cross(x0[i] - c, g[i] * -1.0)
        }
        return (f, tau)
    }
    func row(_ phi: Double) -> TableRow {
        let u = Vec2(x: cos(phi), y: sin(phi))
        let (f, tau) = response { _ in u }
        let along = -Vec2.dot(f, u) / body.airDrag
        let lateral = Vec2.dot(f, Vec2(x: -u.y, y: u.x)) / body.airDrag
        return TableRow(angleDeg: phi * 180.0 / .pi, along: along, lateral: lateral, force: [f.x, f.y], torque: tau, leverArm: abs(tau) / f.length, angularAcceleration: tau / inertia)
    }
    let rows = (0..<360).map { row(Double($0) * 2.0 * .pi / 360.0) }
    let rows72 = (0..<72).map { row(Double($0) * 2.0 * .pi / 72.0) }
    let p = kernel.parameters
    let identity = kernel.formDragBeta * kernel.formDragReferencePerimeter * (4.0 / (3.0 * .pi)) * (0.5 * (1.0 + p.leewardFraction) + p.tangentialRatio) / (p.formDragShare * p.airDragCoefficient) - 1.0
    func tau(_ phi: Double) -> Double { response { _ in Vec2(x: cos(phi), y: sin(phi)) }.torque }
    var zeros: [ZeroTorque] = []
    let n = 3600
    for k in 0..<n {
        var a = Double(k) * 2.0 * .pi / Double(n), b = Double(k + 1) * 2.0 * .pi / Double(n)
        var ta = tau(a)
        let tb = tau(b)
        if ta == 0.0 || ta * tb > 0.0 { continue }
        for _ in 0..<60 {
            let m = 0.5 * (a + b), tm = tau(m)
            if (tm > 0.0) == (ta > 0.0) { a = m; ta = tm } else { b = m }
        }
        let phi = 0.5 * (a + b)
        let d = 1e-5
        let slope = (tau(phi + d) - tau(phi - d)) / (2.0 * d)
        let u = Vec2(x: cos(phi), y: sin(phi))
        let w = 1e-4
        let tp = response { i in u + Vec2(x: -(x0[i] - c).y, y: (x0[i] - c).x) * w }.torque
        let tm = response { i in u - Vec2(x: -(x0[i] - c).y, y: (x0[i] - c).x) * w }.torque
        let damping = -(tp - tm) / (2.0 * w)
        let omegaN = slope > 0.0 ? sqrt(slope / inertia) : nil
        zeros.append(ZeroTorque(angleDeg: phi * 180.0 / .pi, stable: slope > 0.0, slope: slope, naturalFrequency: omegaN, rotationalDamping: damping, dampingRatio: omegaN.map { damping / (2.0 * inertia * $0) }))
    }
    let down = row(1.5 * .pi)
    return AssetTable(
        shape: shape, inertialMassKg: body.inertial, airDragC: body.airDrag, referencePerimeter: kernel.formDragReferencePerimeter, beta: kernel.formDragBeta,
        identityRelative: identity, average72: rows72.map(\.along).reduce(0.0, +) / 72.0, average360: rows.map(\.along).reduce(0.0, +) / 360.0,
        alongRange: [rows.map(\.along).min()!, rows.map(\.along).max()!], lateralMax: rows.map { abs($0.lateral) }.max()!,
        leverArmMax: rows.map(\.leverArm).max()!, angularAccelerationMax: rows.map { abs($0.angularAcceleration) }.max()!,
        alongMinusY: down.along, momentOfInertia: inertia, zeroTorque: zeros, rows360: rows
    )
}

func deRigidVelocities(_ state: ParticleState, masses: [Double], indices: [Int]) -> [Vec2] {
    let total = masses.reduce(0.0, +)
    let x = zip(state.positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    let v = zip(state.velocities, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    var angular = 0.0, inertia = 0.0
    for i in masses.indices {
        let r = state.positions[i] - x
        angular += masses[i] * Vec2.cross(r, state.velocities[i] - v)
        inertia += masses[i] * r.lengthSquared
    }
    let omega = angular / inertia
    return indices.map { i in
        let r = state.positions[i] - x
        return state.velocities[i] - (v + Vec2(x: -omega * r.y, y: omega * r.x))
    }
}

@main
enum HandDynamicsMain {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        guard let assets = argument("--assets"), let massDirectory = argument("--mass-dir"), let output = argument("--output"),
              let mode = argument("--mode"), ["follow", "still", "wall", "throw", "move", "ball", "drop", "table", "spin", "collide"].contains(mode) else {
            throw RunError.usage("--assets --mass-dir --output --mode follow|still|wall|throw|move|ball [--shape --state --speed --frame 1 --commit --task]")
        }
        dragArgument = BoundaryDragConfiguration(
            formDragShare: Double(argument("--form-share") ?? "1")!, leewardFraction: Double(argument("--lambda") ?? "1")!, tangentialRatio: 0.02,
            viscousNormalSpeed: argument("--visc-n").map { Double($0)! }, viscousTangentialSpeed: argument("--visc-t").map { Double($0)! },
            rotationalDampingRate: argument("--rot-damp").map { Double($0)! }
        )
        let lockMove = argument("--lock-move") == "1", lockGrab = argument("--lock-grab") == "1"
        let toggle = argument("--toggle-at").map { $0.split(separator: ",").map { Double($0)! } }
        let ramp = Double(argument("--ramp") ?? "0")!
        let releaseAfter = argument("--release-after").map { Double($0)! }
        tauArgument = Double(argument("--tau") ?? "0.04")!
        airScaleArgument = Double(argument("--air-scale") ?? "1")!
        if mode == "table" {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            var tables: [AssetTable] = []
            for shape in ["round", "notes", "donut", "heart", "bunny", "treble", "rabbit-cookie"] {
                let t = try table(shape: shape, assets: assets, massDirectory: massDirectory)
                print("\(shape) P_ref=\(t.referencePerimeter) identity=\(t.identityRelative) avg72=\(t.average72) avg360=\(t.average360) along=\(t.alongRange) lateral=\(t.lateralMax) lever=\(t.leverArmMax) alpha=\(t.angularAccelerationMax) down=\(t.alongMinusY)")
                for z in t.zeroTorque { print("   zero phi=\(String(format: "%.2f", z.angleDeg)) stable=\(z.stable) omegaN=\(z.naturalFrequency.map { String(format: "%.4f", $0) } ?? "-") zeta=\(z.dampingRatio.map { String(format: "%.4f", $0) } ?? "-")") }
                tables.append(t)
            }
            try encoder.encode(tables).write(to: URL(fileURLWithPath: output))
            return
        }
        let shape = argument("--shape") ?? "round"
        let stateName = argument("--state") ?? "normal"
        guard let state = AssetFrame(rawValue: stateName) else { throw RunError.usage("--state deflated|normal|max") }
        let speed = Double(argument("--speed") ?? "0.3")!
        let frameMode = argument("--frame") == "1"
        let commit = argument("--commit") ?? "working-tree"
        let task = argument("--task") ?? "P3-B-GD"
        let h = 1.0 / 240.0
        let (dt, substeps) = frameMode ? (1.0 / 120.0, 2) : (h, 1)
        let directionDeg = Double(argument("--direction") ?? "0")!
        let direction = mode == "drop" ? Vec2(x: 0.0, y: -1.0) : Vec2(x: cos(directionDeg * .pi / 180.0), y: sin(directionDeg * .pi / 180.0))
        let gravityOn = (argument("--gravity") ?? "1") == "1"
        let travelArgument = argument("--travel").map { Double($0)! }
        let holdArgument = argument("--hold").map { Double($0)! }
        let afterArgument = argument("--after").map { Double($0)! }
        var travelDistance = 0.0
        var hasHand = true
        let recordEvery = Int(argument("--record-every") ?? "1")!
        var cpuTotal = 0.0, newtonTotal = 0, newtonMax = 0, newtonMaxStep = 0, stepsDone = 0

        var configuration = WorldConfiguration()
        configuration.boundaryDrag = dragArgument
        configuration.handRotation = HandRotationSettings(allowRotationWhileMoving: !lockMove, allowSpinWhileGrabbed: !lockGrab)
        var bodies: [Body] = []
        var handled = 0
        var kind = HandKind.grab
        var pressVertex = 0
        var cursor0 = Vec2.zero
        // Cursor as a function of time and the release time (nil: never released).
        var cursorAt: (Double) -> Vec2 = { _ in .zero }
        var release: Double?
        var duration = 0.0
        var settle = 0.0
        switch mode {
        case "drop":
            let body = try assetBody(shape, state: state, assets: assets, massDirectory: massDirectory) { _ in .zero }
            bodies = [body]
            hasHand = false
            duration = holdArgument ?? 3.0
        case "collide":
            // BD8 (phase 2 D2 protocol): two round normal bodies 20 mm apart approach each other at 0.5 m/s each, no gravity.
            var a = try assetBody("round", state: .normal, assets: assets, massDirectory: massDirectory) { _ in .zero }
            let aBounds = bounds(a.kernel.state.positions)
            var b = try assetBody("round", state: .normal, assets: assets, massDirectory: massDirectory) { p in Vec2(x: aBounds.upper.x + 0.020 - bounds(p).lower.x, y: 0.0) }
            a.kernel.state.velocities = Array(repeating: Vec2(x: 0.5, y: 0.0), count: a.kernel.state.positions.count)
            b.kernel.state.velocities = Array(repeating: Vec2(x: -0.5, y: 0.0), count: b.kernel.state.positions.count)
            bodies = [a, b]
            hasHand = false
            duration = holdArgument ?? 0.6
        case "spin":
            // BD6: a free body spinning at --spin-deg deg/s about its mass centroid plus six smooth zero-mean ring modes
            // (normal fields cos(2 pi m s/P + phase), m = 1..6, random phases from --seed, rigid part removed) scaled to a
            // boundary RMS of --mode-rms m/s (0 = spin only).
            var body = try assetBody(shape, state: state, assets: assets, massDirectory: massDirectory) { _ in .zero }
            let x = body.kernel.state.positions
            let masses = body.masses
            let total = masses.reduce(0.0, +)
            let c = zip(x, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
            let ring = body.outer
            var arcs = [0.0]
            for k in 1..<ring.count { arcs.append(arcs[k - 1] + (x[ring[k]] - x[ring[k - 1]]).length) }
            let length = arcs.last! + (x[ring[0]] - x[ring.last!]).length
            let sign = ProbeGeometry.signedArea(x, indices: ring) > 0.0 ? 1.0 : -1.0
            var modal = Array(repeating: Vec2.zero, count: x.count)
            var seed = UInt64(argument("--seed") ?? "7")!
            func next() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
            for m in 1...6 {
                let phase = 2.0 * Double.pi * next()
                for (k, i) in ring.enumerated() {
                    let t = x[ring[(k + 1) % ring.count]] - x[ring[(k + ring.count - 1) % ring.count]]
                    let n = Vec2(x: t.y, y: -t.x) * (sign / t.length)
                    modal[i] += n * cos(2.0 * Double.pi * Double(m) * arcs[k] / length + phase)
                }
            }
            let mv = zip(modal, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
            var angular = 0.0, inertia = 0.0
            for i in x.indices { let r = x[i] - c; angular += masses[i] * Vec2.cross(r, modal[i] - mv); inertia += masses[i] * r.lengthSquared }
            let w = angular / inertia
            modal = x.indices.map { i in let r = x[i] - c; return modal[i] - mv - Vec2(x: -w * r.y, y: w * r.x) }
            let rms = sqrt(ring.reduce(0.0) { $0 + modal[$1].lengthSquared } / Double(ring.count))
            let target = Double(argument("--mode-rms") ?? "0")!
            let spin = Double(argument("--spin-deg") ?? "1")! * Double.pi / 180.0
            body.kernel.state.velocities = x.indices.map { i in
                let r = x[i] - c
                return Vec2(x: -spin * r.y, y: spin * r.x) + modal[i] * (rms > 0.0 ? target / rms : 0.0)
            }
            bodies = [body]
            hasHand = false
            duration = holdArgument ?? 8.0
        case "follow", "throw", "move", "still":
            let body = try assetBody(shape, state: state, assets: assets, massDirectory: massDirectory) { _ in .zero }
            bodies = [body]
            pressVertex = argument("--press") == "side"
                ? body.outer.max { body.kernel.state.positions[$0].x < body.kernel.state.positions[$1].x }!
                : body.outer.max { body.kernel.state.positions[$0].y < body.kernel.state.positions[$1].y }!
            cursor0 = body.kernel.state.positions[pressVertex]
            kind = (mode == "move" || argument("--hand") == "move") ? .move : .grab
            let v = speed
            if mode == "still" {
                cursorAt = { t in cursor0 + Vec2(x: 0.05 * max(0.0, t - 2.0), y: 0.0) }
                duration = 4.0
            } else {
                travelDistance = travelArgument ?? 0.5
                // With a ramp T the cursor accelerates uniformly to v over T (s = v t^2 / (2T)) and keeps v; the travel
                // then takes travel/v + T/2.
                let travel = v > 0.0 ? travelDistance / v + 0.5 * ramp : 0.0
                cursorAt = { t in
                    let s = min(t, travel)
                    let along = ramp > 0.0 && s < ramp ? 0.5 * v * s * s / ramp : v * (s - 0.5 * ramp)
                    return cursor0 + direction * min(along, travelDistance)
                }
                duration = travel + (mode == "throw" ? (afterArgument ?? 1.0) : (holdArgument ?? 0.5))
                if mode == "throw" { release = travel }
                if let releaseAfter, mode != "throw" { release = travel + releaseAfter }
            }
        case "wall":
            let body = try assetBody(shape, state: state, assets: assets, massDirectory: massDirectory) { _ in .zero }
            bodies = [body]
            pressVertex = body.outer.max { body.kernel.state.positions[$0].x < body.kernel.state.positions[$1].x }!
            cursor0 = body.kernel.state.positions[pressVertex]
            let face = cursor0.x + 0.020
            let wall = [Vec2(x: face, y: -1.0), Vec2(x: face + 0.3, y: -1.0), Vec2(x: face + 0.3, y: 1.0), Vec2(x: face, y: 1.0)]
            configuration.obstacles = [KinematicPolyline(vertices: wall)]
            let travel = 0.070 / 0.3
            cursorAt = { t in cursor0 + Vec2(x: 0.3 * min(t, travel), y: 0.0) }
            release = travel + 1.0
            duration = travel + 2.0
        default:
            var a = try assetBody("round", state: .normal, assets: assets, massDirectory: massDirectory) { _ in .zero }
            configuration.ground = Ground(y: bounds(a.kernel.state.positions).lower.y - 2.0 * h0)
            // A alone comes to rest first: placed knot down it stands on the knot and topples onto its side.
            var alone = try World(bodies: [a.kernel], configuration: configuration, weightRatios: [a.ratio])
            for n in 1...Int((ballPresettle / h).rounded()) {
                let result = alone.step(dt: h, substeps: 1, gravity: Vec2(x: 0.0, y: -g))
                guard result.stopReason.isSuccess else { throw RunError.usage("A presettle stopped: \(result.stopReason.rawValue) at step \(n)") }
                if n % 240 == 0 {
                    let state = alone.bodies[0].kernel.state
                    let kinetic = zip(state.velocities, a.masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared }
                    let centroid = zip(state.positions, a.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / a.inertial
                    print("presettle t=\(String(format: "%.2f", alone.time)) kineticJ=\(kinetic) centroid=(\(centroid.x),\(centroid.y))")
                }
            }
            a.kernel = alone.bodies[0].kernel
            let aBounds = bounds(a.kernel.state.positions)
            let b = try assetBody("round", state: .normal, assets: assets, massDirectory: massDirectory) { p in
                let q = bounds(p)
                return Vec2(x: aBounds.lower.x - 0.020 - ballApproach - q.upper.x, y: aBounds.upper.y - 0.010 - q.lower.y + 0.030)
            }
            bodies = [a, b]
            handled = 1
            settle = 0.5
            pressVertex = b.outer.max { b.kernel.state.positions[$0].y < b.kernel.state.positions[$1].y }!
            cursor0 = b.kernel.state.positions[pressVertex]
            let line = cursor0.y - 0.030
            let travel = (aBounds.upper.x - aBounds.lower.x) + (bounds(b.kernel.state.positions).upper.x - bounds(b.kernel.state.positions).lower.x) + 0.040
            // Down to the pressing line in 0.2 s, then along it: uniform acceleration to 0.3 m/s over one swing period of the
            // hanging B (no residual swing), then 0.3 m/s across A.
            cursorAt = { t in
                if t < 0.2 { return cursor0 + Vec2(x: 0.0, y: (line - cursor0.y) * t / 0.2) }
                let s = t - 0.2
                if s < ballRamp { return Vec2(x: cursor0.x + 0.5 * (0.3 / ballRamp) * s * s, y: line) }
                return Vec2(x: cursor0.x + ballApproach + 0.3 * min(s - ballRamp, travel / 0.3), y: line)
            }
            duration = 0.2 + ballRamp + travel / 0.3 + 0.5
        }

        var world = try World(bodies: bodies.map(\.kernel), configuration: configuration, weightRatios: bodies.map(\.ratio))
        let used = world.bodies[handled].kernel.parameters
        let gravityScale = Double(argument("--gravity-scale") ?? "1")!
        let gravity = gravityOn ? Vec2(x: 0.0, y: -g * gravityScale) : Vec2.zero
        // Ball mode: A (and B, held by nothing yet) settle first; B is held by its grab at the start position.
        let handledBody = bodies[handled]
        var anchor: HandAnchor
        if kind == .move {
            anchor = HandAnchor.move(kernel: handledBody.kernel, gravity: g)
        } else {
            anchor = HandAnchor.grab(kernel: handledBody.kernel, point: cursor0, gravity: g)
        }
        let moveOffset = anchor.target - cursor0
        if hasHand { world.beginHand(kind, anchor, body: handled) }
        let grabSupport = HandAnchor.grab(kernel: handledBody.kernel, point: cursor0, gravity: g)
        let peak = grabSupport.weights.max()!
        let neighbourhood = zip(grabSupport.particles, grabSupport.weights).filter { $0.1 >= peak * exp(-2.0) }.map(\.0)
        let reference0 = handledBody.kernel.state.positions
        let bodyBounds = bounds(reference0)
        let width = bodyBounds.upper.x - bodyBounds.lower.x
        // Outward normals of the outer ring at t = 0.
        let ring = handledBody.outer
        let orientation = ProbeGeometry.signedArea(reference0, indices: ring) > 0.0 ? 1.0 : -1.0
        let normals: [Vec2] = ring.indices.map { k in
            let t = reference0[ring[(k + 1) % ring.count]] - reference0[ring[(k + ring.count - 1) % ring.count]]
            let n = Vec2(x: t.y, y: -t.x) * orientation
            return n / n.length
        }
        let windward = ring.indices.filter { normals[$0].x > 0.5 }
        let nearPress = neighbourhood
        // Batch 1 dent sets (design 4 and BD1): nozzle vertices excluded; body stagnation excludes 15 % perimeter of arc on
        // both sides of the nozzle point (midpoint of the lips 95 and 0, i.e. the ring start).
        let nozzle: Set<Int> = [0, 1, 2, 93, 94, 95]
        var arc = [0.0]
        for k in 1..<ring.count { arc.append(arc[k - 1] + (reference0[ring[k]] - reference0[ring[k - 1]]).length) }
        let perimeter = arc[ring.count - 1] + (reference0[ring[0]] - reference0[ring[ring.count - 1]]).length
        let lipsHalf = 0.5 * (reference0[ring[0]] - reference0[ring[ring.count - 1]]).length
        let arcFromNozzle = ring.indices.map { k -> Double in
            let s = arc[k] + lipsHalf
            return min(s, perimeter - s)
        }
        let windwardDentSet = ring.indices.filter { Vec2.dot(normals[$0], direction) > 0.5 && !nozzle.contains(ring[$0]) }
        let bodyDentSet = windwardDentSet.filter { arcFromNozzle[$0] > 0.15 * perimeter }
        let leewardSet = ring.indices.filter { Vec2.dot(normals[$0], direction) < -0.5 && !nozzle.contains(ring[$0]) }
        let momentOfInertia: Double = {
            let c = zip(reference0, handledBody.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / handledBody.masses.reduce(0.0, +)
            return zip(reference0, handledBody.masses).reduce(0.0) { $0 + $1.1 * ($1.0 - c).lengthSquared }
        }()
        var previousAngle = 0.0
        var unwrapped = 0.0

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
            kind: "header", mode: mode, shape: mode == "ball" ? "round+round" : shape, state: stateName, speed: speed, dt: dt, substeps: substeps,
            inertialMassKg: handledBody.inertial, weightRatio: handledBody.ratio, stiffness: anchor.stiffness, damping: anchor.damping,
            forceCap: anchor.forceCap, sigmaArcSupport: neighbourhood.count, width: width, sourceCommit: commit, taskID: task,
            startedAt: ISO8601DateFormatter().string(from: Date()),
            formDragShare: used.formDragShare, formDragBeta: world.bodies[handled].kernel.formDragBeta, referencePerimeter: handledBody.kernel.formDragReferencePerimeter,
            airDragC: handledBody.airDrag, direction: [direction.x, direction.y], gravityOn: gravityOn, travel: travelDistance, releaseTime: release,
            momentOfInertia: momentOfInertia, viscousNormalSpeed: used.viscousNormalSpeed, viscousTangentialSpeed: used.viscousTangentialSpeed,
            rotationalDampingRate: used.rotationalDampingRate, lockMove: lockMove, lockGrab: lockGrab, toggleAt: toggle, ramp: ramp
        ))
        // Ball mode: settle with B held at its start (cursor fixed) before the drag starts.
        let settleSteps = Int((settle / dt).rounded())
        let steps = Int((duration / dt).rounded())
        var released = false
        var status = "completed"
        for n in 1...(settleSteps + steps) {
            let t = Double(n - settleSteps) * dt
            let cursor = n <= settleSteps ? cursor0 : cursorAt(t)
            if let toggle, toggle.count == 2 {
                if abs(t - dt - toggle[0]) < 0.5 * dt { world.setHandRotation(HandRotationSettings(allowRotationWhileMoving: false, allowSpinWhileGrabbed: false)) }
                if abs(t - dt - toggle[1]) < 0.5 * dt { world.setHandRotation(.allowed) }
            }
            if hasHand, let release, !released, t > release + 1e-12 {
                world.endHand(kind, body: handled)
                released = true
            }
            if hasHand && !released { world.moveHand(kind, to: kind == .move ? cursor + moveOffset : cursor, body: handled) }
            let started = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: gravity)
            let cpu = Double(clock() - started) / Double(CLOCKS_PER_SEC)
            let last = result.segments.last
            let hands = (last?.handReadings ?? []).map { r in
                HandRecord(body: r.body, kind: r.kind == .grab ? "grab" : "move", target: [r.target.x, r.target.y], anchor: [r.anchor.x, r.anchor.y],
                           spring: [r.spring.x, r.spring.y], damping: [r.damping.x, r.damping.y], followError: (r.anchor - r.target).length)
            }
            let states = world.bodies.map(\.kernel.state)
            let centroids = states.indices.map { b -> Vec2 in zip(states[b].positions, bodies[b].masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / bodies[b].inertial }
            let velocities = states.indices.map { b -> Vec2 in zip(states[b].velocities, bodies[b].masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / bodies[b].inertial }
            let current = states[handled].positions
            let fit = rigidFit(current: current, reference: reference0, masses: handledBody.masses)
            let (sn, cs) = (sin(fit.angle), cos(fit.angle))
            var indentation = -Double.infinity
            for k in windward {
                let i = ring[k]
                let n = Vec2(x: cs * normals[k].x - sn * normals[k].y, y: sn * normals[k].x + cs * normals[k].y)
                indentation = max(indentation, -Vec2.dot(current[i] - fit.aligned[i], n))
            }
            let boundary = handledBody.loops.flatMap(\.indices)
            let displacement = boundary.map { (current[$0] - fit.aligned[$0]).length }
            let near = nearPress.map { (current[$0] - fit.aligned[$0]).length }.max() ?? 0.0
            func dent(_ set: [Int], sign: Double) -> Double {
                var best = -Double.infinity
                for k in set {
                    let i = ring[k]
                    let n = Vec2(x: cs * normals[k].x - sn * normals[k].y, y: sn * normals[k].x + cs * normals[k].y)
                    best = max(best, sign * Vec2.dot(current[i] - fit.aligned[i], n))
                }
                return set.isEmpty ? 0.0 : best
            }
            var jump = fit.angle - previousAngle
            if jump > .pi { jump -= 2.0 * .pi }
            if jump < -.pi { jump += 2.0 * .pi }
            unwrapped += jump
            previousAngle = fit.angle
            let newton = result.segments.reduce(0) { $0 + $1.outer.count }
            let holdReading = last?.orientationReadings.first { $0.body == handled }
            let handledVelocity = zip(states[handled].velocities, handledBody.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / handledBody.masses.reduce(0.0, +)
            let flow = handledVelocity.length >= 0.05 ? handledVelocity / handledVelocity.length : direction
            let dynamicSet = ring.indices.filter { k in
                let n = Vec2(x: cs * normals[k].x - sn * normals[k].y, y: sn * normals[k].x + cs * normals[k].y)
                return Vec2.dot(n, flow) > 0.5 && !nozzle.contains(ring[k])
            }
            cpuTotal += cpu
            newtonTotal += newton
            stepsDone += 1
            if newton > newtonMax { newtonMax = newton; newtonMaxStep = n }
            let deRigid = deRigidVelocities(states[handled], masses: handledBody.masses, indices: neighbourhood).flatMap { [$0.x, $0.y] }
            let crossings = states.indices.reduce(0) { $0 + ProbeGeometry.trueCrossings(states[$1].positions, loops: bodies[$1].loops).count }
            let inverted = states.indices.reduce(0) { $0 + ProbeGeometry.triangleMeasurement(current: states[$1].positions, reference: bodies[$1].reference, triangles: bodies[$1].triangles).invertedCount }
            let pair = mode == "ball" ? closestPair(states[0].positions, ringA: bodies[0].outer, states[1].positions, ringB: bodies[1].outer) : nil
            let pairUnit = pair.map { ($0.onB - $0.onA) / $0.distance }
            if n % recordEvery == 0 || !result.stopReason.isSuccess { try write(Record(
                kind: "step", step: n, time: world.time, stopReason: result.stopReason.rawValue, splits: result.splits, pieces: result.segments.count,
                cursor: [cursor.x, cursor.y], hands: hands,
                handWorkJ: result.segments.reduce(0.0) { $0 + $1.handWork }, handDissipationJ: result.segments.reduce(0.0) { $0 + $1.handDissipation },
                centroids: centroids.map { [$0.x, $0.y] }, centroidVelocities: velocities.map { [$0.x, $0.y] },
                neighbourhoodVelocities: deRigid, windwardIndentation: indentation,
                deRigidMax: displacement.max()!, deRigidMean: displacement.reduce(0.0, +) / Double(displacement.count), deRigidNearPress: near,
                extentX: current.map(\.x).max()! - current.map(\.x).min()!,
                minimumCrossGap: last?.minimumCrossGap, minimumExternalGap: last?.minimumExternalGap, minimumGroundGap: last?.minimumGroundGap,
                crossings: crossings, inverted: inverted, cpuSeconds: cpu,
                handledRotation: mode == "ball" ? fit.angle : nil, pairDirection: pairUnit.map { [$0.x, $0.y] }, pairDistance: pair?.distance,
                rotation: unwrapped, omega: angularVelocity(states[handled], masses: handledBody.masses), newtonIterations: newton,
                windwardDent: dent(windwardDentSet, sign: -1.0), bodyDent: dent(bodyDentSet, sign: -1.0), leewardBulge: dent(leewardSet, sign: 1.0),
                dynamicWindwardDent: dent(dynamicSet, sign: -1.0), dynamicBodyDent: dent(dynamicSet.filter { arcFromNozzle[$0] > 0.15 * perimeter }, sign: -1.0),
                holdDelta: holdReading?.delta, holdCorrelation: holdReading?.correlation, holdSpringTorque: holdReading?.springTorque, holdDampingTorque: holdReading?.dampingTorque
            )) }
            if n % 60 == 0 { print("step=\(n) t=\(String(format: "%.3f", world.time)) stop=\(result.stopReason.rawValue) err=\(hands.first.map { String(format: "%.4f", $0.followError) } ?? "-") cross=\(crossings) inv=\(inverted) cpu=\(String(format: "%.3f", cpu))") }
            if !result.stopReason.isSuccess {
                status = "stopped:\(result.stopReason.rawValue) at step \(n)"
                break
            }
        }
        print("TOTALS steps=\(stepsDone) cpuTotalS=\(cpuTotal) cpuMeanMs=\(1e3 * cpuTotal / Double(max(stepsDone, 1))) newtonTotal=\(newtonTotal) newtonMean=\(Double(newtonTotal) / Double(max(stepsDone, 1))) newtonMax=\(newtonMax) newtonMaxStep=\(newtonMaxStep)")
        print("DONE mode=\(mode) shape=\(shape) state=\(stateName) speed=\(speed) formShare=\(used.formDragShare) visc=\(used.viscousNormalSpeed),\(used.viscousTangentialSpeed) rot=\(used.rotationalDampingRate) lockMove=\(lockMove) lockGrab=\(lockGrab) status=\(status)")
    }
}
