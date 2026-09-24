import Foundation

// Integration of P3-A, P3-C1 and P3-D1: the P3-B hand dynamics runner (phase3-p3b-grab-2026-09-24/dynamics/
// HandDynamicsMain.swift, design B.4 GD1-GD7) with friction coefficients (--balloon-mu, --window-mu; the P3-B runs were
// mu = 0), the one energy ledger of the World (ledgerInput, ledgerDissipation, gravity work, stored and kinetic energy per
// record) and the combination mode "combo". Asset bodies as in the phase-2 runners: 271 face-only construction, knot
// distance rows only, the normal-state 1.x inertial mass spread over the latex triangle-area shares, air drag 0.5 rho 0.47
// A_normal, tau 0.04, gravity g * weight / inertia with g = 9.80665 (the gas body: W(n)/M(n) of the World). Hands with the
// default 1.x coefficients (k = 26^2 M, c = 2 0.9 26 M, F = F_d = max(2 N, M g)).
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
//   combo:             round A settled alone 6 s on the ground as in ball (mu = 0 there, as in P3-B), round B the same
//                      settled state 50 mm to the left of A, registered as a gas body; B grabbed at its top outer vertex
//                      and inflated by the P3-D1 hold rate (inflateHold +1) from t = 0; the cursor goes +x at 0.3 m/s
//                      until 40 mm past the closing of the gap (0.3 s), holds 0.5 s (B pressed against A), then B is
//                      released and the hold ends; 1 s more.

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
    /// Friction of the record's pieces: frames, dissipation and input work of the moving geometry (J).
    let frictionFrames: Int
    let frictionDissipationJ: Double
    let frictionInputWorkJ: Double
    /// The World's one ledger (J): Sum ledgerInput and Sum ledgerDissipation of the record's pieces, the gravity work
    /// Sum_i m_i g r (x1 - x0) with the masses and weight ratio of the piece, kinetic and stored energy at its end, and the
    /// cumulative residual Delta KE + Delta Pi - gravity work + dissipation - input since the first record's start.
    let ledgerInputJ: Double
    let ledgerDissipationJ: Double
    let gravityWorkJ: Double
    let kineticJ: Double
    let storedJ: Double
    let residualJ: Double
    let rows: [String: Double]
    /// Gas body (combo): committed moles, inertial mass and weight ratio at the record's end.
    let gasMoles: Double?
    let gasInertialMassKg: Double?
    let gasWeightRatio: Double?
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
    let balloonFriction: Double
    let windowFriction: Double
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

func assetBody(_ shape: String, state: AssetFrame, assets: String, massDirectory: String, place: ([Vec2]) -> Vec2) throws -> Body {
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "\(massDirectory)/\(shape)-standard-mass.json"))) as! [String: Any]
    let inertial = number(json, "inertial_mass_kg")
    let airDrag = 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * number(json, "normal_net_area_m2")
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
    var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04))
    kernel.setFill(state == .deflated ? 0.0 : (state == .normal ? 0.5 : 1.0))
    return Body(
        kernel: kernel, masses: asset.materialMasses.map { $0 * inertial / latexMass }, outer: asset.rings[0].indices, loops: asset.rings,
        triangles: asset.materialTriangles, reference: asset.materialPositions(for: state).map { $0 + translation },
        ratio: number(json, "weight_to_inertia_ratio"), inertial: inertial, airDrag: airDrag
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
              let mode = argument("--mode"), ["follow", "still", "wall", "throw", "move", "ball", "combo"].contains(mode) else {
            throw RunError.usage("--assets --mass-dir --output --mode follow|still|wall|throw|move|ball|combo [--shape --state --speed --frame 1 --balloon-mu --window-mu --commit --task]")
        }
        let shape = argument("--shape") ?? "round"
        let stateName = argument("--state") ?? "normal"
        guard let state = AssetFrame(rawValue: stateName) else { throw RunError.usage("--state deflated|normal|max") }
        let speed = Double(argument("--speed") ?? "0.3")!
        let frameMode = argument("--frame") == "1"
        let commit = argument("--commit") ?? "working-tree"
        let task = argument("--task") ?? "P3-INTEG-ACD"
        let balloonMu = Double(argument("--balloon-mu") ?? "0")!
        let windowMu = Double(argument("--window-mu") ?? "0")!
        let h = 1.0 / 240.0
        let (dt, substeps) = frameMode ? (1.0 / 120.0, 2) : (h, 1)

        var configuration = WorldConfiguration()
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
        case "follow", "throw", "move", "still":
            let body = try assetBody(shape, state: state, assets: assets, massDirectory: massDirectory) { _ in .zero }
            bodies = [body]
            pressVertex = body.outer.max { body.kernel.state.positions[$0].y < body.kernel.state.positions[$1].y }!
            cursor0 = body.kernel.state.positions[pressVertex]
            kind = mode == "move" ? .move : .grab
            let v = mode == "throw" ? 1.0 : speed
            if mode == "still" {
                cursorAt = { t in cursor0 + Vec2(x: 0.05 * max(0.0, t - 2.0), y: 0.0) }
                duration = 4.0
            } else {
                let travel = 0.5 / v
                cursorAt = { t in cursor0 + Vec2(x: v * min(t, travel), y: 0.0) }
                duration = travel + (mode == "throw" ? 1.0 : 0.5)
                if mode == "throw" { release = travel }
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
        case "combo":
            var a = try assetBody("round", state: .normal, assets: assets, massDirectory: massDirectory) { _ in .zero }
            configuration.ground = Ground(y: bounds(a.kernel.state.positions).lower.y - 2.0 * h0)
            var alone = try World(bodies: [a.kernel], configuration: configuration, weightRatios: [a.ratio])
            for n in 1...Int((ballPresettle / h).rounded()) {
                let result = alone.step(dt: h, substeps: 1, gravity: Vec2(x: 0.0, y: -g))
                guard result.stopReason.isSuccess else { throw RunError.usage("A presettle stopped: \(result.stopReason.rawValue) at step \(n)") }
            }
            a.kernel = alone.bodies[0].kernel
            let aBounds = bounds(a.kernel.state.positions)
            let shift = Vec2(x: -(aBounds.upper.x - aBounds.lower.x) - 0.050, y: 0.0)
            var b = a
            b.kernel.state.positions = a.kernel.state.positions.map { $0 + shift }
            b.kernel.state.previousPositions = b.kernel.state.positions
            b = Body(kernel: b.kernel, masses: a.masses, outer: a.outer, loops: a.loops, triangles: a.triangles,
                     reference: a.reference.map { $0 + shift }, ratio: a.ratio, inertial: a.inertial, airDrag: a.airDrag)
            bodies = [a, b]
            handled = 1
            pressVertex = b.outer.max { b.kernel.state.positions[$0].y < b.kernel.state.positions[$1].y }!
            cursor0 = b.kernel.state.positions[pressVertex]
            let travel = 0.050 + 0.040
            cursorAt = { t in cursor0 + Vec2(x: 0.3 * min(t, travel / 0.3), y: 0.0) }
            release = travel / 0.3 + 0.5
            duration = travel / 0.3 + 1.5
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

        configuration.balloonFriction = balloonMu
        configuration.windowFriction = windowMu
        var world = try World(bodies: bodies.map(\.kernel), configuration: configuration, weightRatios: bodies.map(\.ratio))
        if mode == "combo" {
            world.setGasSettings(WorldGasSettings())
            world.registerGas(body: 1, registration: try WorldGasRegistration.load(url: URL(fileURLWithPath: assets).appendingPathComponent("round.balloonmesh")))
            world.gasHold(1, body: 1)
        }
        let gravity = Vec2(x: 0.0, y: -g)
        // Ball mode: A (and B, held by nothing yet) settle first; B is held by its grab at the start position.
        let handledBody = bodies[handled]
        var anchor: HandAnchor
        if kind == .move {
            anchor = HandAnchor.move(kernel: handledBody.kernel, gravity: g)
        } else {
            anchor = HandAnchor.grab(kernel: handledBody.kernel, point: cursor0, gravity: g)
        }
        let moveOffset = anchor.target - cursor0
        world.beginHand(kind, anchor, body: handled)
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
            startedAt: ISO8601DateFormatter().string(from: Date()), balloonFriction: balloonMu, windowFriction: windowMu
        ))
        func kinetic(_ world: World) -> Double {
            world.bodies.reduce(0.0) { total, body in
                total + zip(body.kernel.state.velocities, body.kernel.state.inverseMasses).reduce(0.0) { $0 + ($1.1 > 0.0 ? 0.5 * $1.0.lengthSquared / $1.1 : 0.0) }
            }
        }
        let kinetic0 = kinetic(world)
        let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        var cumulative = (input: 0.0, dissipation: 0.0, gravity: 0.0)
        var rowTotals: [String: Double] = [:]
        // Ball mode: settle with B held at its start (cursor fixed) before the drag starts.
        let settleSteps = Int((settle / dt).rounded())
        let steps = Int((duration / dt).rounded())
        var released = false
        var status = "completed"
        for n in 1...(settleSteps + steps) {
            let t = Double(n - settleSteps) * dt
            let cursor = n <= settleSteps ? cursor0 : cursorAt(t)
            if let release, !released, t > release + 1e-12 {
                world.endHand(kind, body: handled)
                if mode == "combo" { world.gasHold(nil, body: handled) }
                released = true
            }
            if !released { world.moveHand(kind, to: kind == .move ? cursor + moveOffset : cursor, body: handled) }
            let before = world.bodies.map(\.kernel.state.positions)
            let started = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: gravity)
            let cpu = Double(clock() - started) / Double(CLOCKS_PER_SEC)
            // One record is one piece (substeps 1 with dt = h) unless --frame 1; the gravity work then uses the frame end.
            var gravityWork = 0.0
            for b in world.bodies.indices {
                let state = world.bodies[b].kernel.state
                let ratio = world.weightRatio(body: b)
                for i in state.positions.indices where state.inverseMasses[i] > 0.0 {
                    gravityWork += Vec2.dot(gravity * ratio, state.positions[i] - before[b][i]) / state.inverseMasses[i]
                }
            }
            let input = result.segments.reduce(0.0) { $0 + $1.ledgerInput }
            let dissipation = result.segments.reduce(0.0) { $0 + $1.ledgerDissipation }
            cumulative = (cumulative.input + input, cumulative.dissipation + dissipation, cumulative.gravity + gravityWork)
            for segment in result.segments {
                let named: [(String, Double)] = [
                    ("externalWork", segment.externalWork), ("frictionInputWork", segment.frictionInputWork), ("resampleEnergy", segment.resampleEnergy),
                    ("admissionEnergy", segment.admissionEnergy), ("releaseEnergy", segment.releaseEnergy), ("separationAdmission", segment.separationAdmission),
                    ("separationRelease", segment.separationRelease), ("gasInputWork", segment.gasInputWork), ("handWork", segment.handWork),
                    ("massOutflowKinetic", segment.gas?.massOutflowKinetic ?? 0.0), ("dragDissipation", segment.dragDissipation),
                    ("materialDissipation", segment.materialDissipation), ("frictionDissipation", segment.frictionDissipation),
                    ("handDissipation", segment.handDissipation), ("massAccretionLoss", segment.gas?.massAccretionLoss ?? 0.0),
                ]
                for (name, value) in named { rowTotals[name, default: 0.0] += value }
            }
            let kineticNow = kinetic(world)
            let storedNow = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
            let residual = kineticNow - kinetic0 + storedNow - stored0 - cumulative.gravity + cumulative.dissipation - cumulative.input
            let cell = world.gas.cell(handled)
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
            let deRigid = deRigidVelocities(states[handled], masses: handledBody.masses, indices: neighbourhood).flatMap { [$0.x, $0.y] }
            let crossings = states.indices.reduce(0) { $0 + ProbeGeometry.trueCrossings(states[$1].positions, loops: bodies[$1].loops).count }
            let inverted = states.indices.reduce(0) { $0 + ProbeGeometry.triangleMeasurement(current: states[$1].positions, reference: bodies[$1].reference, triangles: bodies[$1].triangles).invertedCount }
            let pair = mode == "ball" || mode == "combo" ? closestPair(states[0].positions, ringA: bodies[0].outer, states[1].positions, ringB: bodies[1].outer) : nil
            let direction = pair.map { ($0.onB - $0.onA) / $0.distance }
            try write(Record(
                kind: "step", step: n, time: world.time, stopReason: result.stopReason.rawValue, splits: result.splits, pieces: result.segments.count,
                cursor: [cursor.x, cursor.y], hands: hands,
                handWorkJ: result.segments.reduce(0.0) { $0 + $1.handWork }, handDissipationJ: result.segments.reduce(0.0) { $0 + $1.handDissipation },
                centroids: centroids.map { [$0.x, $0.y] }, centroidVelocities: velocities.map { [$0.x, $0.y] },
                neighbourhoodVelocities: deRigid, windwardIndentation: indentation,
                deRigidMax: displacement.max()!, deRigidMean: displacement.reduce(0.0, +) / Double(displacement.count), deRigidNearPress: near,
                extentX: current.map(\.x).max()! - current.map(\.x).min()!,
                minimumCrossGap: last?.minimumCrossGap, minimumExternalGap: last?.minimumExternalGap, minimumGroundGap: last?.minimumGroundGap,
                crossings: crossings, inverted: inverted, cpuSeconds: cpu,
                handledRotation: mode == "ball" || mode == "combo" ? fit.angle : nil, pairDirection: direction.map { [$0.x, $0.y] }, pairDistance: pair?.distance,
                frictionFrames: result.segments.reduce(0) { $0 + $1.frictionFrames },
                frictionDissipationJ: result.segments.reduce(0.0) { $0 + $1.frictionDissipation },
                frictionInputWorkJ: result.segments.reduce(0.0) { $0 + $1.frictionInputWork },
                ledgerInputJ: input, ledgerDissipationJ: dissipation, gravityWorkJ: gravityWork, kineticJ: kineticNow, storedJ: storedNow,
                residualJ: residual, rows: rowTotals,
                gasMoles: cell?.moles, gasInertialMassKg: cell.map { _ in HandAnchor.inertialMass(world.bodies[handled].kernel) }, gasWeightRatio: cell.map { _ in world.weightRatio(body: handled) }
            ))
            if n % 60 == 0 { print("step=\(n) t=\(String(format: "%.3f", world.time)) stop=\(result.stopReason.rawValue) err=\(hands.first.map { String(format: "%.4f", $0.followError) } ?? "-") cross=\(crossings) inv=\(inverted) cpu=\(String(format: "%.3f", cpu))") }
            if !result.stopReason.isSuccess {
                status = "stopped:\(result.stopReason.rawValue) at step \(n)"
                break
            }
        }
        print("DONE mode=\(mode) shape=\(shape) state=\(stateName) speed=\(speed) status=\(status)")
    }
}
