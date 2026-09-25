import Foundation

// Phase 3 P3-A dynamic runs with friction (real assets, 271 face-only construction, 1.x standard-state masses, the
// decision 273-278 combination; tau 0.04, dt 1/120 s, 2 substeps unless --substeps). Friction coefficients come as mu
// values (--ball-mu, --window-mu; run-friction.sh maps the Q13 sliders). Modes:
//   drop:        --shape S --state deflated|normal|max, lowest point --height m (default 0.020) above the ground,
//                --seconds s (default 10). Phase 2 D10 (height 0.020) and D5 (round normal, height 0.050).
//   push:        phase 2 D6: round normal resting 2h above the ground, straight wall 20 mm to its left, still for 0.5 s,
//                +x at 0.3 m/s for 1.0 s, then still; 3 s.
//   rebound:     phase 2 D13 / first-batch D2: two round normal head-on at 0.5 m/s each, 20 mm apart, zero gravity, no
//                air drag, --tau, --substeps; stops 60 frames after separation.
//   squeeze:     phase 2 D8: two round normal at zero gravity, 20 mm apart, grabbed at their outermost vertices, targets
//                move --approach m (default 0.060) each toward the other in 0.5 s, hold --hold s (default 1.0), release,
//                2 s more.
//   carry:       FD1: round normal lying on its side (knot to the right, so the rolling it gets from the window turns
//                the knot upward), in its static equilibrium orientation, on the top edge of an r = 2 mm
//                window (2h gap), gravity with the round's weight ratio; settles 0.5 s, then the window translates at
//                0.2 m/s for 2 s.
//   press-slide: FD2: round A lying on its side (knot left) on the ground (2h gap), round B (rotation searched near
//                pi, which ends at the search bound 220 degrees: knot up-left) 5 mm above A's top;
//                B is grabbed at its topmost vertex with compliance 0.05 m/N; the target moves down --press m (default
//                0.045) in 0.3 s, holds 0.2 s, moves +x 0.2 m in 1 s, holds 0.5 s (the normal load follows from the
//                indentation of the two soft balls and is read from the grab force).
//   ear:         FD6: bunny normal and round normal at zero gravity; the round is held at its rightmost vertex for the
//                whole run; the bunny's right ear tip (vertex 34), 5 mm left of the round, is grabbed and its target
//                moves 35 mm into the round's side in 0.5 s, holds 0.25 s, released; 2.5 s more.
//   ear-throw:   FD6 ear_capture protocol: bunny normal at rest, round deflated thrown at 0.8 m/s at the right ear tip
//                from one body length away, zero gravity; 2.5 s.
//   stack-rest:  FD7: round A lying on its side (knot left) on the ground, round B on its side (knot right) 2h above
//                A's top point (both in static equilibrium orientation); 2 s.
//   pyramid-rest: FD7 variant: two rounds on their sides (knots outward) 2h apart on the ground, a third round on its
//                side (knot right) lowered into the notch until 2h to 2.5h from the nearer; 2 s.
//   wall-rest:   FD7: round on the ground 2h from a static straight wall on its left, rotation searched near pi (knot
//                up has no resting minimum; the search ends at its bound, 220 degrees, knot up-left), so the round
//                rolls toward the wall and comes to rest leaning on it; 2 s.
// Static equilibrium orientation: the rotation near the given angle (within +-40 degrees) that minimizes the centroid
// height above the lowest boundary point (the round is not a circle: its knot sticks out). Near +-90 degrees the minimum
// is at +-65.8 degrees; near 180 degrees (knot up) there is none and the search ends at 220 degrees.
// --outer-budget n replaces the Newton outer budget 8 (diagnostic runs only); --creep v replaces v_eps = 1e-4 m/s.
// Since the Newton outer cap (docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 4.1) --outer-budget n sets both
// the nominal budget and the cap to n (a solve unconverged after n outers fails and is split); --commit-at-cap adds the
// data diagnostic commitAtCap, so "--outer-budget n --commit-at-cap" is the earlier "budget n, committed as before".
// --boundary-drag decision270 runs the World with the decision 270 isotropic drag (phi_f = 0, bitwise the World before
// the boundary drag merge; diagnostic runs only, the default is the World default).
// Every body uses the normal-state 1.x construction of its shape (latex triangle shares scaled to the inertial mass,
// gravity g * weight / inertia). One JSON line per frame is appended as the run goes.

struct BodyFrame: Codable {
    let centroid: [Double]
    let centroidVelocity: [Double]
    let spinAngularVelocity: Double
    let boundaryVelocityRMS: Double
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
    let inertiaMomentKgM2: Double
    let lowestPoint: [Double]
    let lowestPointVelocity: [Double]
    let grabForce: [Double]?
}

/// Closest boundary points of two bodies: gap, normal (from b to a) and the relative velocity of the point on a against
/// the foot on b (edge velocity interpolated), split along the normal and the tangent.
struct PairFrame: Codable {
    let a: Int
    let b: Int
    let gapMeters: Double
    let normal: [Double]
    let relativeNormalSpeed: Double
    let relativeTangentialSpeed: Double
    let point: [Double]
}

struct FrictionRecord: Codable {
    let frame: Int
    let timeSeconds: Double
    let stopReason: String
    let substepStopReasons: [String]
    let splits: Int
    let splitCauses: [String]
    let outerIterations: [Int]
    let groundRows: Int
    let externalRows: Int
    let crossRows: Int
    let maxFrictionRowsDuringSolve: Int
    let frictionFrames: [Int]
    let minimumSubstepGroundGapMeters: Double?
    let minimumSubstepExternalGapMeters: Double?
    let minimumSubstepCrossGapMeters: Double?
    let bodies: [BodyFrame]
    let pairs: [PairFrame]
    let crossBodyCrossings: Int
    let wallCrossings: Int
    let boundaryPointsInsideWall: Int
    let externalOffset: [Double]
    let externalVelocity: [Double]
    let storedEnergyJ: Double
    let externalWorkJ: Double
    let dragDissipationJ: Double
    let materialDissipationJ: Double
    let frictionDissipationJ: Double
    let minimumPieceFrictionDissipationJ: Double
    let handWorkJ: Double
    let cumulativeFrictionDissipationJ: Double
    let cumulativeMaterialDissipationJ: Double
    let cumulativeDragDissipationJ: Double
    let cumulativeExternalWorkJ: Double
    let cumulativeHandWorkJ: Double
    /// Work of the moving window or polyline through friction (`WorldSegmentDiagnostic.frictionInputWork`), this frame and
    /// since the start.
    let frictionInputWorkJ: Double
    let cumulativeFrictionInputWorkJ: Double
    /// Change of kinetic + weight potential + stored energy + drag + material + friction dissipation - external work -
    /// hand work - friction input work since the start.
    let energyResidualJ: Double
    /// ear: bunny ear vertices inside the round's convex hull and their deepest distance to the hull boundary.
    let earVerticesInHull: Int?
    let earDepthInHullMeters: Double?
    let cpuSeconds: Double
}

struct BodyHeader: Codable {
    let name: String
    let state: String
    let inertialMassKg: Double
    let weightToInertiaRatio: Double
    let airDragCoefficient: Double
    let rotationRadians: Double
    let particleCount: Int
    let initialCentroid: [Double]
    let initialVelocity: [Double]
    let grabVertex: Int?
}

struct FrictionHeader: Codable {
    let kind: String
    let taskID: String
    let startedAt: String
    let sourceCommit: String
    let mode: String
    let parameters: [String: String]
    let balloonFriction: Double
    let windowFriction: Double
    let frictionCreepSpeed: Double
    let gravity: [Double]
    let groundY: Double?
    let dt: Double
    let substeps: Int
    let frames: Int
    let materialRelaxationTime: Double
    let bodies: [BodyHeader]
    let initialStoredEnergyJ: Double
}

struct FrictionFailure: Codable {
    let frame: Int
    let stopReason: String
    let timeSeconds: Double
    let h: Double
    let splitDepth: Int
    let positions: [[[Double]]]
    let velocities: [[[Double]]]
}

enum RunError: Error { case usage(String) }

struct RunBody {
    let name: String
    let state: AssetFrame
    var kernel: Kernel
    let masses: [Double]
    let reference: [Vec2]
    let boundary: [Int]
    let loops: [AssetLoop]
    let triangles: [[Int]]
    let inertialMass: Double
    let ratio: Double
    let airDrag: Double
    let rotation: Double
}

@main
enum FrictionMain {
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

    static func rotate(_ p: Vec2, _ angle: Double, about c: Vec2) -> Vec2 {
        let q = p - c
        return c + Vec2(x: cos(angle) * q.x - sin(angle) * q.y, y: sin(angle) * q.x + cos(angle) * q.y)
    }

    /// Static equilibrium orientation near `guess` (radians): the rotation about the mass centroid, searched in 0.05 degree
    /// steps within +-40 degrees, that minimizes the centroid height above the lowest boundary point (a local minimum of the
    /// potential of a rigid body resting on a flat support).
    static func restingRotation(positions: [Vec2], masses: [Double], boundary: [Int], guess: Double) -> Double {
        let total = masses.reduce(0.0, +)
        let c = zip(positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
        var best = (angle: guess, height: Double.infinity)
        for step in -800...800 {
            let angle = guess + Double(step) * 0.05 * Double.pi / 180.0
            let lowest = boundary.map { rotate(positions[$0], angle, about: c).y }.min()!
            if c.y - lowest < best.height { best = (angle, c.y - lowest) }
        }
        return best.angle
    }

    /// 271 face-only real asset at keyframe `state` (fill 0, 0.5, 1), normal-state latex shares scaled to the inertial
    /// mass, asset air drag unless `drag` is false; `rotation` (radians, about the mass centroid) is applied to the
    /// keyframe positions before `place` maps them to a translation.
    static func assetBody(
        _ shape: String, state: AssetFrame, assets: String, massDirectory: String, tau: Double, drag: Bool = true,
        velocity: Vec2 = .zero, rotation: Double? = nil, restingGuess: Double? = nil, place: ([Vec2]) -> Vec2
    ) throws -> RunBody {
        let massPath = "\(massDirectory)/\(shape)-standard-mass.json"
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: massPath))) as! [String: Any]
        let inertial = number(json, "inertial_mass_kg")
        let normalArea = number(json, "normal_net_area_m2")
        let airDrag = drag ? 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * normalArea : 0.0
        let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh"))
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let latexMass = asset.materialMasses.reduce(0.0, +)
        let masses = asset.materialMasses.map { $0 * inertial / latexMass }
        let keyframe = asset.materialPositions(for: state)
        let boundary = asset.rings.flatMap(\.indices)
        let angle = rotation ?? restingGuess.map { restingRotation(positions: keyframe, masses: masses, boundary: boundary, guess: $0) } ?? 0.0
        let center = zip(keyframe, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / inertial
        let rotated = keyframe.map { rotate($0, angle, about: center) }
        let translation = place(rotated)
        var particles = asset.makeMaterialState(frame: state)
        particles.positions = rotated.map { $0 + translation }
        particles.previousPositions = particles.positions
        for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
        particles.velocities = Array(repeating: velocity, count: particles.positions.count)
        var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau))
        switch state {
        case .deflated: kernel.setFill(0.0)
        case .normal: kernel.setFill(0.5)
        case .max: kernel.setFill(1.0)
        }
        return RunBody(
            name: shape, state: state, kernel: kernel, masses: masses, reference: rotated.map { $0 + translation },
            boundary: boundary, loops: asset.rings, triangles: asset.materialTriangles, inertialMass: inertial,
            ratio: number(json, "weight_to_inertia_ratio"), airDrag: airDrag, rotation: angle
        )
    }

    static func loopEdges(_ loops: [AssetLoop]) -> [(Int, Int)] {
        loops.flatMap { loop in (0..<loop.count).map { (loop.start + $0, loop.start + ($0 + 1) % loop.count) } }
    }

    static func closestPair(_ a: RunBody, _ pa: [Vec2], _ va: [Vec2], _ b: RunBody, _ pb: [Vec2], _ vb: [Vec2], indices: (Int, Int)) -> PairFrame {
        var best = (gap: Double.infinity, point: Vec2.zero, foot: Vec2.zero, i: 0, e: (0, 0), t: 0.0)
        let edges = loopEdges(b.loops)
        for i in a.boundary {
            for (e0, e1) in edges {
                let d = pb[e1] - pb[e0]
                let t = d.lengthSquared > 0.0 ? min(max(Vec2.dot(pa[i] - pb[e0], d) / d.lengthSquared, 0.0), 1.0) : 0.0
                let foot = pb[e0] + d * t
                let gap = (pa[i] - foot).length
                if gap < best.gap { best = (gap, pa[i], foot, i, (e0, e1), t) }
            }
        }
        let normal = best.gap > 0.0 ? (best.point - best.foot) / best.gap : Vec2(x: 0.0, y: 1.0)
        let relative = va[best.i] - (vb[best.e.0] * (1.0 - best.t) + vb[best.e.1] * best.t)
        return PairFrame(
            a: indices.0, b: indices.1, gapMeters: best.gap, normal: pair(normal), relativeNormalSpeed: Vec2.dot(relative, normal),
            relativeTangentialSpeed: Vec2.cross(normal, relative), point: pair(best.point)
        )
    }

    /// Convex hull (monotone chain), counter-clockwise.
    static func convexHull(_ points: [Vec2]) -> [Vec2] {
        let sorted = points.sorted { $0.x < $1.x || ($0.x == $1.x && $0.y < $1.y) }
        var lower: [Vec2] = []
        for p in sorted {
            while lower.count >= 2 && Vec2.cross(lower[lower.count - 1] - lower[lower.count - 2], p - lower[lower.count - 2]) <= 0.0 { lower.removeLast() }
            lower.append(p)
        }
        var upper: [Vec2] = []
        for p in sorted.reversed() {
            while upper.count >= 2 && Vec2.cross(upper[upper.count - 1] - upper[upper.count - 2], p - upper[upper.count - 2]) <= 0.0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arguments = CommandLine.arguments
        let modes = ["drop", "push", "rebound", "squeeze", "carry", "press-slide", "ear", "ear-throw", "stack-rest", "pyramid-rest", "wall-rest"]
        guard let assets = argument("--assets", arguments), let massDirectory = argument("--mass-dir", arguments),
              let output = argument("--output", arguments), let mode = argument("--mode", arguments), modes.contains(mode) else {
            throw RunError.usage("--assets --mass-dir --output --mode \(modes.joined(separator: "|")) [--ball-mu --window-mu --shape --state --height --seconds --tau --substeps --hold --approach --failure-output --commit --task]")
        }
        let commit = argument("--commit", arguments) ?? "unrecorded"
        let task = argument("--task", arguments) ?? "unrecorded"
        let failureOutput = argument("--failure-output", arguments)
        let shape = argument("--shape", arguments) ?? "round"
        let stateName = argument("--state", arguments) ?? "normal"
        guard let state = AssetFrame(rawValue: stateName) else { throw RunError.usage("--state deflated|normal|max") }
        let tau = Double(argument("--tau", arguments) ?? "0.04")!
        let substeps = Int(argument("--substeps", arguments) ?? "2")!
        let hold = Double(argument("--hold", arguments) ?? "1.0")!
        let approach = Double(argument("--approach", arguments) ?? "0.060")!
        let height = Double(argument("--height", arguments) ?? "0.020")!
        let seconds = Double(argument("--seconds", arguments) ?? "10")!
        let press = Double(argument("--press", arguments) ?? "0.045")!
        let ballMu = Double(argument("--ball-mu", arguments) ?? "0")!
        let windowMu = Double(argument("--window-mu", arguments) ?? "0")!
        var parameters: [String: String] = ["tau": "\(tau)", "substeps": "\(substeps)"]
        // Diagnostic: print every outer iteration of every piece to stdout.
        let dumpOuter = arguments.contains("--dump-outer")

        // resting: rotate to the static equilibrium orientation near this angle (-pi/2: knot to the left, pi: knot up).
        func body(_ name: String, _ frame: AssetFrame = .normal, drag: Bool = true, velocity: Vec2 = .zero, resting: Double? = nil, place: ([Vec2]) -> Vec2) throws -> RunBody {
            try assetBody(name, state: frame, assets: assets, massDirectory: massDirectory, tau: tau, drag: drag, velocity: velocity,
                          restingGuess: resting, place: place)
        }

        var configuration = WorldConfiguration()
        configuration.balloonFriction = ballMu
        configuration.windowFriction = windowMu
        if let creep = argument("--creep", arguments).flatMap(Double.init) {
            configuration.frictionCreepSpeed = creep
            parameters["creep"] = "\(creep)"
        }
        if let budget = argument("--outer-budget", arguments).flatMap(Int.init) {
            // Diagnostic only (the nominal budget is 8, the cap 32).
            configuration.outerIterationBudget = budget
            configuration.outerIterationCap = budget
            parameters["outerBudget"] = "\(budget)"
        }
        if arguments.contains("--commit-at-cap") {
            configuration.commitAtCap = true
            parameters["commitAtCap"] = "true"
        }
        if let drag = argument("--boundary-drag", arguments) {
            guard drag == "decision270" else { throw RunError.usage("--boundary-drag decision270") }
            configuration.boundaryDrag = .decision270
            parameters["boundaryDrag"] = drag
        }
        var gravity = Vec2(x: 0.0, y: -g)
        var runBodies: [RunBody] = []
        var frames = 0
        var grabVertices: [Int?] = []
        var grabCompliance = PrototypeDefaults.grabCompliance
        var stopAfterSeparation = false
        var grabPath: ((Double, Int) -> Vec2?)?
        var earVertices: [Int] = []
        switch mode {
        case "drop":
            let a = try body(shape, state) { _ in .zero }
            configuration.ground = Ground(y: bounds(a.kernel.state.positions).lower.y - height)
            runBodies = [a]
            frames = Int((seconds / dt).rounded())
            parameters["shape"] = shape
            parameters["state"] = stateName
            parameters["height"] = "\(height)"
            parameters["seconds"] = "\(seconds)"
        case "push":
            let a = try body("round") { _ in .zero }
            let positions = a.kernel.state.positions
            let groundY = positions.map(\.y).min()! - 2.0 * h0
            configuration.ground = Ground(y: groundY)
            let face = positions.map(\.x).min()! - 0.020
            let wall = [Vec2(x: face - 0.05, y: groundY - 0.05), Vec2(x: face, y: groundY - 0.05), Vec2(x: face, y: groundY + 0.5), Vec2(x: face - 0.05, y: groundY + 0.5)]
            configuration.obstacles = [KinematicPolyline(vertices: wall, keyframes: [KinematicKeyframe(time: 0.5, offset: .zero), KinematicKeyframe(time: 1.5, offset: Vec2(x: 0.3, y: 0.0))])]
            runBodies = [a]
            frames = 360
        case "rebound":
            gravity = .zero
            let a = try body("round", drag: false, velocity: Vec2(x: 0.5, y: 0.0)) { _ in .zero }
            let aBounds = bounds(a.kernel.state.positions)
            let b = try body("round", drag: false, velocity: Vec2(x: -0.5, y: 0.0)) { p in Vec2(x: aBounds.upper.x + 0.020 - bounds(p).lower.x, y: 0.0) }
            runBodies = [a, b]
            frames = 600
            stopAfterSeparation = true
        case "squeeze":
            gravity = .zero
            let a = try body("round") { _ in .zero }
            let aBounds = bounds(a.kernel.state.positions)
            let b = try body("round") { p in Vec2(x: aBounds.upper.x + 0.020 - bounds(p).lower.x, y: 0.0) }
            runBodies = [a, b]
            let pa = a.kernel.state.positions, pb = b.kernel.state.positions
            let outerA = a.loops[0].indices, outerB = b.loops[0].indices
            grabVertices = [outerA.min { pa[$0].x < pa[$1].x }!, outerB.max { pb[$0].x < pb[$1].x }!]
            let starts = [pa[grabVertices[0]!], pb[grabVertices[1]!]]
            grabPath = { end, b in
                guard end <= 0.5 + hold + 1e-9 else { return nil }
                return starts[b] + Vec2(x: (b == 0 ? 1.0 : -1.0) * approach * min(end / 0.5, 1.0), y: 0.0)
            }
            frames = Int(((0.5 + hold + 2.0) / dt).rounded())
            parameters["hold"] = "\(hold)"
            parameters["approach"] = "\(approach)"
        case "carry":
            let a = try body("round", resting: 0.5 * Double.pi) { p in Vec2(x: -0.5 * (bounds(p).lower.x + bounds(p).upper.x), y: 2.0 * h0 - bounds(p).lower.y) }
            let rect = WindowRectangle(left: -0.4, right: 1.0, bottom: -0.1, top: 0.0)
            let moved = WindowRectangle(left: rect.left + 0.4, right: rect.right + 0.4, bottom: rect.bottom, top: rect.top)
            configuration.windows = [KinematicWindow(radius: 0.002, keyframes: [WindowKeyframe(time: 0.5, rectangle: rect), WindowKeyframe(time: 2.5, rectangle: moved)])]
            runBodies = [a]
            frames = 300
        case "press-slide":
            let a = try body("round", resting: -0.5 * Double.pi) { p in Vec2(x: -0.5 * (bounds(p).lower.x + bounds(p).upper.x), y: -bounds(p).lower.y) }
            configuration.ground = Ground(y: -2.0 * h0)
            let top = bounds(a.kernel.state.positions).upper.y
            let b = try body("round", resting: Double.pi) { p in Vec2(x: -0.5 * (bounds(p).lower.x + bounds(p).upper.x), y: top + 0.005 - bounds(p).lower.y) }
            runBodies = [a, b]
            let pb = b.kernel.state.positions
            let grab = b.loops[0].indices.max { pb[$0].y < pb[$1].y }!
            grabVertices = [nil, grab]
            grabCompliance = 0.05
            let start = pb[grab]
            grabPath = { end, body in
                guard body == 1 else { return nil }
                let down = press * min(end / 0.3, 1.0)
                let across = 0.2 * min(max(end - 0.5, 0.0) / 1.0, 1.0)
                return start + Vec2(x: across, y: -down)
            }
            frames = 240
            parameters["press"] = "\(press)"
        case "ear":
            gravity = .zero
            let bunny = try body("bunny") { _ in .zero }
            let pb = bunny.kernel.state.positions
            let tip = pb[34]
            let round = try body("round") { p in
                let q = bounds(p)
                return Vec2(x: tip.x + 0.005 - q.lower.x, y: tip.y - 0.5 * (q.lower.y + q.upper.y))
            }
            runBodies = [bunny, round]
            let pr = round.kernel.state.positions
            let hold = round.loops[0].indices.max { pr[$0].x < pr[$1].x }!
            grabVertices = [34, hold]
            earVertices = Array(24...43)
            let holdAt = pr[hold]
            grabPath = { end, b in
                if b == 1 { return holdAt }
                guard end <= 0.75 + 1e-9 else { return nil }
                return tip + Vec2(x: 0.035 * min(end / 0.5, 1.0), y: 0.0)
            }
            frames = Int((3.25 / dt).rounded())
        case "ear-throw":
            gravity = .zero
            let bunny = try body("bunny") { _ in .zero }
            let tip = bunny.kernel.state.positions[34]
            let round = try body("round", .deflated, velocity: Vec2(x: -0.8, y: 0.0)) { p in
                let q = bounds(p)
                return Vec2(x: tip.x + (q.upper.x - q.lower.x) - q.lower.x, y: tip.y - 0.5 * (q.lower.y + q.upper.y))
            }
            runBodies = [bunny, round]
            earVertices = Array(24...43)
            frames = 300
        case "stack-rest":
            let a = try body("round", resting: -0.5 * Double.pi) { p in Vec2(x: -0.5 * (bounds(p).lower.x + bounds(p).upper.x), y: -bounds(p).lower.y) }
            configuration.ground = Ground(y: -2.0 * h0)
            let pa = a.kernel.state.positions
            let topX = pa[a.boundary.max { pa[$0].y < pa[$1].y }!].x
            let top = bounds(pa).upper.y
            let b = try body("round", resting: 0.5 * Double.pi) { p in
                let bottom = a.boundary.min { p[$0].y < p[$1].y }!
                return Vec2(x: topX - p[bottom].x, y: top + 2.0 * h0 - bounds(p).lower.y)
            }
            runBodies = [a, b]
            frames = 240
        case "pyramid-rest":
            let a = try body("round", resting: -0.5 * Double.pi) { p in Vec2(x: -bounds(p).upper.x, y: -bounds(p).lower.y) }
            configuration.ground = Ground(y: -2.0 * h0)
            let b = try body("round", resting: 0.5 * Double.pi) { p in Vec2(x: 2.0 * h0 - bounds(p).lower.x, y: -bounds(p).lower.y) }
            let pa = a.kernel.state.positions, pb = b.kernel.state.positions
            let ca = zip(pa, a.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / a.inertialMass
            let cb = zip(pb, b.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / b.inertialMass
            let c = try body("round", resting: 0.5 * Double.pi) { p in
                // Lowered from above the notch until 2h to 2.5h short of touching the nearer bottom ball.
                let q = bounds(p)
                var shift = Vec2(x: 0.5 * (ca.x + cb.x) - 0.5 * (q.lower.x + q.upper.x), y: max(bounds(pa).upper.y, bounds(pb).upper.y) + 0.05 - q.lower.y)
                let ring = [Ring(indices: a.loops[0].indices, role: .outer)]
                func gap(_ s: Vec2) -> Double {
                    let moved = p.map { $0 + s }
                    var g = Double.infinity
                    for other in [pa, pb] {
                        g = min(g, World.minimumGap(points: a.boundary.map { moved[$0] }, rings: ring, positions: other),
                                World.minimumGap(points: a.boundary.map { other[$0] }, rings: ring, positions: moved))
                    }
                    return g
                }
                // Conservative advancement: a downward move shorter than the gap cannot reach either ball.
                var current = gap(shift)
                while current > 2.5 * h0 {
                    shift = shift - Vec2(x: 0.0, y: 0.9 * (current - 2.0 * h0))
                    current = gap(shift)
                }
                return shift
            }
            runBodies = [a, b, c]
            frames = 240
        default:  // wall-rest
            let a = try body("round", resting: Double.pi) { p in Vec2(x: -bounds(p).lower.x, y: -bounds(p).lower.y) }
            configuration.ground = Ground(y: -2.0 * h0)
            let face = -2.0 * h0
            configuration.obstacles = [KinematicPolyline(vertices: [Vec2(x: face - 0.05, y: -0.05), Vec2(x: face, y: -0.05), Vec2(x: face, y: 0.5), Vec2(x: face - 0.05, y: 0.5)],
                                                         keyframes: [KinematicKeyframe(time: 0.0, offset: .zero)])]
            runBodies = [a]
            frames = 240
        }
        parameters["ballMu"] = "\(ballMu)"
        parameters["windowMu"] = "\(windowMu)"
        if grabVertices.isEmpty { grabVertices = Array(repeating: nil, count: runBodies.count) }

        let formatter = ISO8601DateFormatter()
        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }

        var world = try World(bodies: runBodies.map(\.kernel), configuration: configuration, weightRatios: runBodies.map(\.ratio))
        func gravityPotential(_ b: Int) -> Double {
            -zip(world.bodies[b].kernel.state.positions, runBodies[b].masses).reduce(0.0) { $0 + $1.1 * Vec2.dot(gravity * runBodies[b].ratio, $1.0) }
        }
        func kinetic(_ b: Int) -> Double {
            zip(world.bodies[b].kernel.state.velocities, runBodies[b].masses).reduce(0.0) { $0 + 0.5 * $1.0.lengthSquared * $1.1 }
        }
        let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        let energy0 = runBodies.indices.reduce(0.0) { $0 + kinetic($1) + gravityPotential($1) }
        try handle.write(contentsOf: encodeLine(FrictionHeader(
            kind: "header", taskID: task, startedAt: formatter.string(from: Date()), sourceCommit: commit, mode: mode,
            parameters: parameters, balloonFriction: ballMu, windowFriction: windowMu, frictionCreepSpeed: configuration.frictionCreepSpeed,
            gravity: pair(gravity), groundY: configuration.ground?.y, dt: dt, substeps: substeps, frames: frames,
            materialRelaxationTime: tau,
            bodies: runBodies.enumerated().map { b, rb in
                let s = world.bodies[b].kernel.state
                return BodyHeader(
                    name: rb.name, state: rb.state.rawValue, inertialMassKg: rb.inertialMass, weightToInertiaRatio: rb.ratio,
                    airDragCoefficient: rb.airDrag, rotationRadians: rb.rotation, particleCount: s.positions.count,
                    initialCentroid: pair(zip(s.positions, rb.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / rb.inertialMass),
                    initialVelocity: pair(s.velocities[0]), grabVertex: grabVertices[b]
                )
            },
            initialStoredEnergyJ: stored0
        )))

        var cumulative = (work: 0.0, drag: 0.0, material: 0.0, friction: 0.0, hand: 0.0, frictionInput: 0.0)
        var contactStarted = false
        var separationFrame: Int?
        for frame in 1...frames {
            if let grabPath {
                let end = world.time + dt
                for b in runBodies.indices {
                    guard let vertex = grabVertices[b] else { continue }
                    world.setGrab(grabPath(end, b).map { GrabConstraint(vertex: vertex, target: $0, compliance: grabCompliance) }, body: b)
                }
            }
            let cpuStarted = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: gravity)
            let cpu = Double(clock() - cpuStarted) / Double(CLOCKS_PER_SEC)
            let work = result.segments.reduce(0.0) { $0 + $1.externalWork }
            let drag = result.segments.reduce(0.0) { $0 + $1.dragDissipation }
            let material = result.segments.reduce(0.0) { $0 + $1.materialDissipation }
            let friction = result.segments.reduce(0.0) { $0 + $1.frictionDissipation }
            let hand = result.segments.reduce(0.0) { $0 + $1.handWork }
            let frictionInput = result.segments.reduce(0.0) { $0 + $1.frictionInputWork }
            cumulative.frictionInput += frictionInput
            cumulative.work += work
            cumulative.drag += drag
            cumulative.material += material
            cumulative.friction += friction
            cumulative.hand += hand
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
                let referenceCenter = zip(reference, rb.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / rb.inertialMass
                var dot = 0.0
                var cross = 0.0
                for i in s.positions.indices {
                    dot += rb.masses[i] * Vec2.dot(reference[i] - referenceCenter, s.positions[i] - centroid)
                    cross += rb.masses[i] * Vec2.cross(reference[i] - referenceCenter, s.positions[i] - centroid)
                }
                let angle = atan2(cross, dot)
                var maximum = 0.0
                for i in s.positions.indices {
                    let q = reference[i] - referenceCenter
                    let fitted = centroid + Vec2(x: cos(angle) * q.x - sin(angle) * q.y, y: sin(angle) * q.x + cos(angle) * q.y)
                    maximum = max(maximum, (s.positions[i] - fitted).length)
                }
                var groundGap: Double?
                var groundForce = 0.0
                if let ground = configuration.ground {
                    groundGap = rb.boundary.map { s.positions[$0].y - ground.y }.min()
                    groundForce = -world.groundContact(layout: layoutAll, positions: islandAll, body: b, ground: ground).gradient.sorted { $0.key < $1.key }.reduce(0.0) { $0 + $1.value }
                }
                let lowest = rb.boundary.min { s.positions[$0].y < s.positions[$1].y }!
                let grabForce = world.bodies[b].kernel.grab.map { pair(($0.target - s.positions[$0.vertex]) / $0.compliance) }
                let triangles = ProbeGeometry.triangleMeasurement(current: s.positions, reference: reference, triangles: rb.triangles)
                bodyFrames.append(BodyFrame(
                    centroid: pair(centroid), centroidVelocity: pair(centroidVelocity), spinAngularVelocity: angular / inertia,
                    boundaryVelocityRMS: boundaryRMS,
                    residualSpeedRMS: ProbeGeometry.residualSpeedRMS(positions: s.positions, velocities: s.velocities, masses: rb.masses),
                    rigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: s.positions, reference: reference, masses: rb.masses),
                    maxRigidRemovedDisplacementMeters: maximum, minimumGroundGapMeters: groundGap, groundForceNewton: groundForce,
                    strictSelfCrossings: ProbeGeometry.trueCrossings(s.positions, loops: rb.loops).count,
                    invertedTriangles: triangles.invertedCount, minimumTriangleAreaRatio: triangles.minimumSignedAreaRatio,
                    kineticEnergyJ: kinetic(b), translationalKineticEnergyJ: 0.5 * rb.inertialMass * centroidVelocity.lengthSquared,
                    spinKineticEnergyJ: 0.5 * angular * angular / inertia, inertiaMomentKgM2: inertia,
                    lowestPoint: pair(s.positions[lowest]), lowestPointVelocity: pair(s.velocities[lowest]), grabForce: grabForce
                ))
            }
            var pairs: [PairFrame] = []
            var crossCrossings = 0
            for a in runBodies.indices {
                for b in runBodies.indices where b > a {
                    let sa = world.bodies[a].kernel.state, sb = world.bodies[b].kernel.state
                    pairs.append(closestPair(runBodies[a], sa.positions, sa.velocities, runBodies[b], sb.positions, sb.velocities, indices: (a, b)))
                    for (i, j) in loopEdges(runBodies[a].loops) {
                        for (k, l) in loopEdges(runBodies[b].loops) where Geometry.segmentsIntersect(allPositions[a][i], allPositions[a][j], allPositions[b][k], allPositions[b][l]) {
                            crossCrossings += 1
                        }
                    }
                }
            }
            var wallCrossings = 0
            var insideWall = 0
            var externalOffset = Vec2.zero
            var externalVelocity = Vec2.zero
            let frames1 = world.committedExternal
            if let frame = frames1.first {
                let polygon = frame.corners.map { frame.nodes[$0] }
                for (b, rb) in runBodies.enumerated() {
                    for (i, j) in loopEdges(rb.loops) {
                        for k in polygon.indices where Geometry.segmentsIntersect(allPositions[b][i], allPositions[b][j], polygon[k], polygon[(k + 1) % polygon.count]) { wallCrossings += 1 }
                    }
                    insideWall += rb.boundary.filter { World.pointInRing(allPositions[b][$0], indices: Array(polygon.indices), positions: polygon) }.count
                }
                if let window = configuration.windows.first {
                    let r0 = window.rectangle(at: 0.0), r1 = window.rectangle(at: world.time), r2 = window.rectangle(at: world.time + 1e-6)
                    externalOffset = Vec2(x: r1.left - r0.left, y: r1.bottom - r0.bottom)
                    externalVelocity = Vec2(x: (r2.left - r1.left) / 1e-6, y: 0.0)
                } else if let obstacle = configuration.obstacles.first {
                    externalOffset = world.obstacleOffsets[0]
                    externalVelocity = (obstacle.offset(at: world.time + 1e-6) - obstacle.offset(at: world.time)) / 1e-6
                }
            }
            var earCount: Int?
            var earDepth: Double?
            if !earVertices.isEmpty {
                let hull = convexHull(runBodies[1].boundary.map { allPositions[1][$0] })
                var count = 0
                var depth = 0.0
                for v in earVertices {
                    let p = allPositions[0][v]
                    if World.pointInRing(p, indices: Array(hull.indices), positions: hull) {
                        count += 1
                        var d = Double.infinity
                        for k in hull.indices { d = min(d, World.pointSegmentDistance(p, hull[k], hull[(k + 1) % hull.count])) }
                        depth = max(depth, d)
                    }
                }
                earCount = count
                earDepth = depth
            }
            let stored = world.storedEnergy(positions: allPositions)
            let mechanical = runBodies.indices.reduce(0.0) { $0 + kinetic($1) + gravityPotential($1) }
            let outer = result.segments.flatMap(\.outer)
            let last = result.segments.last
            let record = FrictionRecord(
                frame: frame, timeSeconds: world.time, stopReason: result.stopReason.rawValue,
                substepStopReasons: result.segments.map(\.stopReason.rawValue), splits: result.splits,
                splitCauses: result.splitCauses.map(\.rawValue), outerIterations: result.segments.map(\.outer.count),
                groundRows: last?.groundRows ?? 0, externalRows: last?.externalRows ?? 0, crossRows: last?.crossRows ?? 0,
                maxFrictionRowsDuringSolve: outer.map(\.frictionRows).max() ?? 0, frictionFrames: result.segments.map(\.frictionFrames),
                minimumSubstepGroundGapMeters: result.segments.compactMap(\.minimumGroundGap).min(),
                minimumSubstepExternalGapMeters: result.segments.compactMap(\.minimumExternalGap).min(),
                minimumSubstepCrossGapMeters: result.segments.compactMap(\.minimumCrossGap).min(),
                bodies: bodyFrames, pairs: pairs, crossBodyCrossings: crossCrossings, wallCrossings: wallCrossings,
                boundaryPointsInsideWall: insideWall, externalOffset: pair(externalOffset), externalVelocity: pair(externalVelocity),
                storedEnergyJ: stored, externalWorkJ: work, dragDissipationJ: drag, materialDissipationJ: material,
                frictionDissipationJ: friction, minimumPieceFrictionDissipationJ: result.segments.map(\.frictionDissipation).min() ?? 0.0,
                handWorkJ: hand, cumulativeFrictionDissipationJ: cumulative.friction, cumulativeMaterialDissipationJ: cumulative.material,
                cumulativeDragDissipationJ: cumulative.drag, cumulativeExternalWorkJ: cumulative.work, cumulativeHandWorkJ: cumulative.hand,
                frictionInputWorkJ: frictionInput, cumulativeFrictionInputWorkJ: cumulative.frictionInput,
                energyResidualJ: (mechanical - energy0) + (stored - stored0) + cumulative.drag + cumulative.material + cumulative.friction
                    - cumulative.work - cumulative.hand - cumulative.frictionInput,
                earVerticesInHull: earCount, earDepthInHullMeters: earDepth, cpuSeconds: cpu
            )
            try handle.write(contentsOf: encodeLine(record))
            let v0 = bodyFrames[0].centroidVelocity
            print("frame=\(frame) stop=\(record.stopReason) rows=g\(record.groundRows)/e\(record.externalRows)/c\(record.crossRows)/f\(record.maxFrictionRowsDuringSolve) v0=(\(String(format: "%.4f", v0[0])),\(String(format: "%.4f", v0[1]))) splits=\(record.splits) cpu=\(String(format: "%.3f", cpu))")
            if dumpOuter {
                for (k, segment) in result.segments.enumerated() {
                    print("  piece \(k) \(segment.stopReason.rawValue) " + segment.outer.map { o in
                        "[\(o.outerIteration) E0=\(String(format: "%.9e", o.energyBefore)) E1=\(String(format: "%.9e", o.energyAfter)) a=\(String(format: "%.3g", o.acceptedStepScale)) c\(o.crossRows) f\(o.frictionRows)]"
                    }.joined(separator: " "))
                }
            }
            if let failure = result.failure {
                if let failureOutput {
                    try encodeLine(FrictionFailure(
                        frame: frame, stopReason: result.stopReason.rawValue, timeSeconds: failure.time, h: failure.h, splitDepth: failure.splitDepth,
                        positions: failure.positions.map { $0.map(pair) }, velocities: failure.velocities.map { $0.map(pair) }
                    )).write(to: URL(fileURLWithPath: failureOutput))
                }
                print("FRICTION mode=\(mode) status=failed frame=\(frame) reason=\(result.stopReason.rawValue) depth=\(failure.splitDepth) h=\(failure.h)")
                return
            }
            if stopAfterSeparation {
                if outer.contains(where: { $0.crossRows > 0 }) || result.segments.contains(where: { $0.crossRows > 0 }) { contactStarted = true }
                if contactStarted && separationFrame == nil
                    && result.segments.allSatisfy({ $0.crossRows == 0 && ($0.minimumCrossGap ?? 0.0) > h0 })
                    && outer.allSatisfy({ $0.crossRows == 0 }) {
                    separationFrame = frame
                }
                if let separationFrame, frame >= separationFrame + 60 { break }
            }
        }
        print("FRICTION mode=\(mode) status=completed")
    }
}
