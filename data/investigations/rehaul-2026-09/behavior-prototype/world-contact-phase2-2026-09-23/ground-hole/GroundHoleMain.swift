import Foundation

// Decision 272 phase 2 I2 dynamic gates (real assets, 271 face-only construction, 1.x standard-state masses):
//   drop (I2-D5):             round normal falls from 50 mm above the ground under g * weight/inertia, 3 s
//                             (--seconds overrides the duration).
//   drop-full-weight (I2-D5): the same with weight/inertia = 1 (stress variant, weight equal to the inertial mass).
//   ground-push (I2-D6):      round normal resting 2h above the ground; a straight wall 20 mm to its left stands still
//                             for 0.5 s, then moves +x at 0.3 m/s for 1.0 s and stops; 3 s. No friction anywhere.
//   hole-push (I2-D7):        donut normal translating +x at 0.3 m/s at zero gravity with a small disc fixture body
//                             (regular 24-gon, circumradius 18 mm) resting at the centre of its hole; 2 s.
// One JSON line per frame is appended as the run goes.

struct BodyFrame: Codable {
    let centroid: [Double]
    let centroidVelocity: [Double]
    let spinAngularVelocity: Double
    let boundaryVelocityRMS: Double
    let rigidRemovedDeformationMeters: Double
    let maxRigidRemovedDisplacementMeters: Double
    /// Largest upward displacement from the rigid fit among boundary points below the centroid (bottom flattening).
    let bottomFlatteningMeters: Double
    /// Boundary points within 1 mm of the ground and the x extent they span.
    let pointsNearGround: Int
    let nearGroundWidthMeters: Double
    let minimumGroundGapMeters: Double?
    let groundForceNewton: Double
    let strictSelfCrossings: Int
    let invertedTriangles: Int
    let minimumTriangleAreaRatio: Double
    let kineticEnergyJ: Double
    let gravityPotentialJ: Double
}

struct GroundHoleFrame: Codable {
    let frame: Int
    let timeSeconds: Double
    let stopReason: String
    let substepStopReasons: [String]
    let splits: Int
    let splitDepths: [Int]
    let seedRounds: [Int]
    let seedConstraints: [Int]
    let outerIterations: [Int]
    let maxRelativeLinearResidual: Double
    let groundRows: Int
    let externalRows: Int
    let crossRows: Int
    let maxGroundRowsDuringSolve: Int
    let maxExternalRowsDuringSolve: Int
    let maxCrossRowsDuringSolve: Int
    let minimumSubstepGroundGapMeters: Double?
    let minimumSubstepExternalGapMeters: Double?
    let minimumSubstepCrossGapMeters: Double?
    let bodies: [BodyFrame]
    let crossBodyCrossings: Int
    let wallCrossings: Int
    let boundaryPointsInsideWall: Int
    /// hole-push: disc boundary points outside the donut hole ring and disc points inside the donut material.
    let discPointsOutsideHole: Int
    let discPointsInDonutMaterial: Int
    let wallOffsetMeters: Double
    let storedEnergyJ: Double
    let externalWorkJ: Double
    let pathExternalWorkJ: Double
    let dragDissipationJ: Double
    let materialDissipationJ: Double
    let cumulativeExternalWorkJ: Double
    let cumulativePathExternalWorkJ: Double
    let cumulativeDragDissipationJ: Double
    let cumulativeMaterialDissipationJ: Double
    let energyResidualJ: Double
    let pathEnergyResidualJ: Double
    let cpuSeconds: Double
    let ledgerCPUSeconds: Double
}

struct BodyHeader: Codable {
    let name: String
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
}

struct GroundHoleHeader: Codable {
    let kind: String
    let taskID: String
    let startedAt: String
    let sourceCommit: String
    let mode: String
    let gravity: [Double]
    let groundY: Double?
    let wallKeyframes: [[Double]]
    let dt: Double
    let substeps: Int
    let frames: Int
    let materialRelaxationTime: Double
    let maxSplitDepth: Int
    let seedRoundBudget: Int
    let kinematicQuadratureSpacing: Double
    let bodies: [BodyHeader]
    let initialStoredEnergyJ: Double
    let initialLegal: Bool
}

struct GroundHoleFailure: Codable {
    let frame: Int
    let stopReason: String
    let timeSeconds: Double
    let h: Double
    let splitDepth: Int
    let seedRounds: Int
    let seedConstraintCount: Int
    let failingEvent: [Double]?
    let positions: [[[Double]]]
    let velocities: [[[Double]]]
    let inertialTarget: [[[Double]]]
    let initialIterate: [[[Double]]]
}

enum GroundHoleError: Error { case usage(String) }

/// A body of the run with the fixed data its metrics need.
struct RunBody {
    let name: String
    let massInput: String
    var kernel: Kernel
    let masses: [Double]
    let reference: [Vec2]
    let boundary: [Int]
    let loops: [AssetLoop]
    let triangles: [[Int]]
    let inertialMass: Double
    let weightMass: Double
    let ratio: Double
    let airDrag: Double
}

@main
enum GroundHoleMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let tau = 0.04
    static let g = 9.80665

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

    static func number(_ json: [String: Any], _ key: String) -> Double { (json[key] as! NSNumber).doubleValue }

    static func massJSON(_ path: String) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [String: Any]
    }

    /// 271 face-only real asset (shared inflation reference, knot distance rows only, normal material state) with the
    /// latex triangle-area shares scaled to the inertial mass and the asset air drag 0.5 rho Cd A_normal (Cd = 0.47).
    static func assetBody(_ shape: String, assets: String, massPath: String, translation: Vec2, velocity: Vec2) throws -> RunBody {
        let json = try massJSON(massPath)
        let inertial = number(json, "inertial_mass_kg")
        let normalArea = number(json, "normal_net_area_m2")
        let airDrag = 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * normalArea
        let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh"))
        precondition(abs(ProbeGeometry.netArea(asset.materialNormal, loops: asset.rings) - normalArea) < 1e-10)
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let latexMass = asset.materialMasses.reduce(0.0, +)
        var state = asset.makeMaterialState(frame: .normal, translation: translation)
        state.previousPositions = state.positions
        for vertex in state.inverseMasses.indices { state.inverseMasses[vertex] *= latexMass / inertial }
        state.velocities = Array(repeating: velocity, count: state.positions.count)
        let kernel = try Kernel(state: state, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau))
        return RunBody(
            name: shape, massInput: massPath, kernel: kernel, masses: asset.materialMasses.map { $0 * inertial / latexMass },
            reference: asset.materialNormal, boundary: asset.rings.flatMap(\.indices), loops: asset.rings,
            triangles: asset.materialTriangles, inertialMass: inertial, weightMass: number(json, "weight_mass_kg"),
            ratio: number(json, "weight_to_inertia_ratio"), airDrag: airDrag
        )
    }

    /// Regular N-gon disc fixture triangulated as a fan from its centre (last particle): material from the asset rule
    /// mu = EA / sqrt(A_normal), inertial mass from the same 1.x standard-state construction as the assets, distributed by
    /// triangle-area shares, air drag 0.5 rho Cd A.
    static func discBody(massPath: String, center: Vec2) throws -> RunBody {
        let json = try massJSON(massPath)
        let radius = number(json, "disc_radius_m")
        let count = (json["disc_vertex_count"] as! NSNumber).intValue
        let inertial = number(json, "inertial_mass_kg")
        let area = number(json, "normal_net_area_m2")
        let boundary = (0..<count).map { k in
            center + Vec2(x: cos(2.0 * Double.pi * Double(k) / Double(count)), y: sin(2.0 * Double.pi * Double(k) / Double(count))) * radius
        }
        let positions = boundary + [center]
        precondition(abs(Geometry.signedArea(positions: positions, indices: Array(0..<count)) - area) < 1e-15)
        let mu = ProbeMaterial.membraneEA / area.squareRoot()
        let triangles = (0..<count).map { [$0, ($0 + 1) % count, count] }
        let constraints = try triangles.map { try TriangleShapeConstraint(i0: $0[0], i1: $0[1], i2: $0[2], referencePositions: positions, shearModulusMu2D: mu) }
        var shares = Array(repeating: 0.0, count: positions.count)
        for t in triangles {
            let a = abs(Geometry.signedArea(positions: positions, indices: t)) / 3.0
            for v in t { shares[v] += a }
        }
        let total = shares.reduce(0.0, +)
        let masses = shares.map { inertial * $0 / total }
        let reference = ReferenceShape(
            restPositions: positions, rings: [Ring(indices: Array(0..<count), role: .outer)],
            distanceConstraints: [], angleConstraints: [],
            fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area), neck: nil, triangleConstraints: constraints
        )
        let airDrag = 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * area
        let kernel = try Kernel(
            state: ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count), inverseMasses: masses.map { 1.0 / $0 }),
            reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau)
        )
        return RunBody(
            name: "disc", massInput: massPath, kernel: kernel, masses: masses, reference: positions, boundary: Array(0..<count),
            loops: [AssetLoop(start: 0, count: count, kind: "outer")], triangles: triangles, inertialMass: inertial,
            weightMass: number(json, "weight_mass_kg"), ratio: number(json, "weight_to_inertia_ratio"), airDrag: airDrag
        )
    }

    /// Mass-weighted best rigid fit of the reference onto the current shape: largest distance to the fit and largest
    /// upward displacement from the fit among the boundary points below the current centroid.
    static func rigidRemoved(current: [Vec2], reference: [Vec2], masses: [Double], boundary: [Int]) -> (maximum: Double, bottom: Double) {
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
        var bottom = 0.0
        for i in current.indices {
            let q = reference[i] - referenceCenter
            let fitted = currentCenter + Vec2(x: cos(angle) * q.x - sin(angle) * q.y, y: sin(angle) * q.x + cos(angle) * q.y)
            maximum = max(maximum, (current[i] - fitted).length)
        }
        for i in boundary where current[i].y < currentCenter.y {
            let q = reference[i] - referenceCenter
            let fitted = currentCenter + Vec2(x: cos(angle) * q.x - sin(angle) * q.y, y: sin(angle) * q.x + cos(angle) * q.y)
            bottom = max(bottom, current[i].y - fitted.y)
        }
        return (maximum, bottom)
    }

    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arguments = CommandLine.arguments
        guard let assets = argument("--assets", arguments), let massDirectory = argument("--mass-dir", arguments),
              let output = argument("--output", arguments), let mode = argument("--mode", arguments),
              ["drop", "drop-full-weight", "ground-push", "hole-push"].contains(mode) else {
            throw GroundHoleError.usage("--assets --mass-dir --output --mode drop|drop-full-weight|ground-push|hole-push [--failure-output --commit --task]")
        }
        let commit = argument("--commit", arguments) ?? "unrecorded"
        let task = argument("--task", arguments) ?? "unrecorded"
        let failureOutput = argument("--failure-output", arguments)
        let roundMass = "\(massDirectory)/round-standard-mass.json"
        let secondsOverride = argument("--seconds", arguments).flatMap(Double.init)

        var runBodies: [RunBody] = []
        var configuration = WorldConfiguration()
        var gravity = Vec2(x: 0.0, y: -g)
        var seconds = 3.0
        var wallKeyframes: [KinematicKeyframe] = []
        var ratios: [Double] = []
        switch mode {
        case "drop", "drop-full-weight":
            var body = try assetBody("round", assets: assets, massPath: roundMass, translation: .zero, velocity: .zero)
            let lowest = body.kernel.state.positions.map(\.y).min()!
            configuration.ground = Ground(y: lowest - 0.050)
            if mode == "drop-full-weight" {
                body = RunBody(name: body.name, massInput: body.massInput, kernel: body.kernel, masses: body.masses, reference: body.reference,
                               boundary: body.boundary, loops: body.loops, triangles: body.triangles, inertialMass: body.inertialMass,
                               weightMass: body.inertialMass, ratio: 1.0, airDrag: body.airDrag)
            }
            runBodies = [body]
        case "ground-push":
            let body = try assetBody("round", assets: assets, massPath: roundMass, translation: .zero, velocity: .zero)
            let positions = body.kernel.state.positions
            let lowest = positions.map(\.y).min()!
            let groundY = lowest - 2.0 * SelfContactBarrier.activationDistance
            configuration.ground = Ground(y: groundY)
            let face = positions.map(\.x).min()! - 0.020
            let wall = [Vec2(x: face - 0.05, y: groundY - 0.05), Vec2(x: face, y: groundY - 0.05), Vec2(x: face, y: groundY + 0.5), Vec2(x: face - 0.05, y: groundY + 0.5)]
            wallKeyframes = [KinematicKeyframe(time: 0.5, offset: .zero), KinematicKeyframe(time: 1.5, offset: Vec2(x: 0.3, y: 0.0))]
            configuration.obstacles = [KinematicPolyline(vertices: wall, keyframes: wallKeyframes)]
            runBodies = [body]
        default:
            gravity = .zero
            seconds = 2.0
            let donut = try assetBody("donut", assets: assets, massPath: "\(massDirectory)/donut-standard-mass.json", translation: .zero, velocity: Vec2(x: 0.3, y: 0.0))
            let hole = donut.loops.first { $0.kind == "hole" }!.indices
            let center = hole.reduce(Vec2.zero) { $0 + donut.kernel.state.positions[$1] } / Double(hole.count)
            let disc = try discBody(massPath: "\(massDirectory)/disc-0.018-24-mass.json", center: center)
            runBodies = [donut, disc]
        }
        if let secondsOverride { seconds = secondsOverride }
        ratios = runBodies.map(\.ratio)
        // World.init checks the initial state strictly (bodies, holes, obstacles, ground) and throws when it is illegal.
        var world = try World(bodies: runBodies.map(\.kernel), configuration: configuration, weightRatios: ratios)
        let initialLegal = true

        func gravityPotential(_ b: Int) -> Double {
            let state = world.bodies[b].kernel.state
            return -zip(state.positions, runBodies[b].masses).reduce(0.0) { $0 + $1.1 * Vec2.dot(gravity * runBodies[b].ratio, $1.0) }
        }
        func kinetic(_ b: Int) -> Double {
            zip(world.bodies[b].kernel.state.velocities, runBodies[b].masses).reduce(0.0) { $0 + 0.5 * $1.0.lengthSquared * $1.1 }
        }
        let positions0 = world.bodies.map(\.kernel.state.positions)
        let stored0 = world.storedEnergy(positions: positions0)
        let energy0 = runBodies.indices.reduce(0.0) { $0 + kinetic($1) + gravityPotential($1) }
        let formatter = ISO8601DateFormatter()
        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        let frames = Int((seconds / dt).rounded())
        try handle.write(contentsOf: encodeLine(GroundHoleHeader(
            kind: "header", taskID: task, startedAt: formatter.string(from: Date()), sourceCommit: commit, mode: mode,
            gravity: pair(gravity), groundY: configuration.ground?.y,
            wallKeyframes: wallKeyframes.map { [$0.time, $0.offset.x, $0.offset.y] }, dt: dt, substeps: substeps, frames: frames,
            materialRelaxationTime: tau, maxSplitDepth: configuration.maxSplitDepth, seedRoundBudget: configuration.seedRoundBudget,
            kinematicQuadratureSpacing: configuration.kinematicQuadratureSpacing,
            bodies: runBodies.enumerated().map { b, body in
                let state = world.bodies[b].kernel.state
                return BodyHeader(
                    name: body.name, massInput: URL(fileURLWithPath: body.massInput).lastPathComponent, inertialMassKg: body.inertialMass,
                    weightMassKg: body.weightMass, weightToInertiaRatio: body.ratio, airDragCoefficient: body.airDrag,
                    shearModulusMu2D: world.bodies[b].shearModulusMu2D, particleCount: state.positions.count, boundaryVertexCount: body.boundary.count,
                    initialCentroid: pair(zip(state.positions, body.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / body.inertialMass),
                    initialVelocity: pair(state.velocities[0])
                )
            },
            initialStoredEnergyJ: stored0, initialLegal: initialLegal
        )))

        var cumulativeWork = 0.0
        var cumulativePath = 0.0
        var cumulativeDrag = 0.0
        var cumulativeMaterial = 0.0
        for frame in 1...frames {
            let cpuStarted = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: gravity)
            let cpu = Double(clock() - cpuStarted) / Double(CLOCKS_PER_SEC)
            let work = result.segments.reduce(0.0) { $0 + $1.externalWork }
            let path = result.segments.reduce(0.0) { $0 + $1.pathExternalWork }
            let drag = result.segments.reduce(0.0) { $0 + $1.dragDissipation }
            let material = result.segments.reduce(0.0) { $0 + $1.materialDissipation }
            cumulativeWork += work
            cumulativePath += path
            cumulativeDrag += drag
            cumulativeMaterial += material
            let allPositions = world.bodies.map(\.kernel.state.positions)
            let layoutAll = world.makeLayout(bodyIndices: Array(world.bodies.indices))
            let islandAll = world.islandPositions(layout: layoutAll, bodyPositions: allPositions)
            var bodyFrames: [BodyFrame] = []
            for (b, body) in runBodies.enumerated() {
                let state = world.bodies[b].kernel.state
                let centroid = zip(state.positions, body.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / body.inertialMass
                let centroidVelocity = zip(state.velocities, body.masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / body.inertialMass
                var angular = 0.0
                var inertia = 0.0
                for i in state.positions.indices {
                    let r = state.positions[i] - centroid
                    angular += body.masses[i] * Vec2.cross(r, state.velocities[i] - centroidVelocity)
                    inertia += body.masses[i] * r.lengthSquared
                }
                let boundaryRMS = (body.boundary.reduce(0.0) { $0 + state.velocities[$1].lengthSquared } / Double(body.boundary.count)).squareRoot()
                let local = rigidRemoved(current: state.positions, reference: body.reference, masses: body.masses, boundary: body.boundary)
                var near = 0
                var nearLow = Double.infinity
                var nearHigh = -Double.infinity
                var groundGap: Double?
                var groundForce = 0.0
                if let ground = configuration.ground {
                    for i in body.boundary {
                        let gap = state.positions[i].y - ground.y
                        groundGap = min(groundGap ?? gap, gap)
                        if gap < 1e-3 { near += 1; nearLow = min(nearLow, state.positions[i].x); nearHigh = max(nearHigh, state.positions[i].x) }
                    }
                    groundForce = -world.groundContact(layout: layoutAll, positions: islandAll, body: b, ground: ground).gradient.sorted { $0.key < $1.key }.reduce(0.0) { $0 + $1.value }
                }
                let triangles = ProbeGeometry.triangleMeasurement(current: state.positions, reference: body.reference, triangles: body.triangles)
                bodyFrames.append(BodyFrame(
                    centroid: pair(centroid), centroidVelocity: pair(centroidVelocity), spinAngularVelocity: angular / inertia,
                    boundaryVelocityRMS: boundaryRMS,
                    rigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: state.positions, reference: body.reference, masses: body.masses),
                    maxRigidRemovedDisplacementMeters: local.maximum, bottomFlatteningMeters: local.bottom,
                    pointsNearGround: near, nearGroundWidthMeters: near > 0 ? nearHigh - nearLow : 0.0,
                    minimumGroundGapMeters: groundGap, groundForceNewton: groundForce,
                    strictSelfCrossings: ProbeGeometry.trueCrossings(state.positions, loops: body.loops).count,
                    invertedTriangles: triangles.invertedCount, minimumTriangleAreaRatio: triangles.minimumSignedAreaRatio,
                    kineticEnergyJ: kinetic(b), gravityPotentialJ: gravityPotential(b)
                ))
            }
            var crossCrossings = 0
            if runBodies.count == 2 {
                for ra in runBodies[0].loops {
                    for i in 0..<ra.count {
                        let a = allPositions[0][ra.start + i], b = allPositions[0][ra.start + (i + 1) % ra.count]
                        for rb in runBodies[1].loops {
                            for j in 0..<rb.count where Geometry.segmentsIntersect(a, b, allPositions[1][rb.start + j], allPositions[1][rb.start + (j + 1) % rb.count]) {
                                crossCrossings += 1
                            }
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
                let state = world.bodies[0].kernel.state
                for loop in runBodies[0].loops {
                    for i in 0..<loop.count {
                        let a = state.positions[loop.start + i], b = state.positions[loop.start + (i + 1) % loop.count]
                        for j in polygon.indices where Geometry.segmentsIntersect(a, b, polygon[j], polygon[(j + 1) % polygon.count]) { wallCrossings += 1 }
                    }
                }
                insideWall = runBodies[0].boundary.filter { World.pointInRing(state.positions[$0], indices: Array(polygon.indices), positions: polygon) }.count
            }
            var outsideHole = 0
            var inMaterial = 0
            if mode == "hole-push" {
                let hole = runBodies[0].loops.first { $0.kind == "hole" }!.indices
                let donutRings = world.bodies[0].kernel.reference.rings
                for i in runBodies[1].boundary where !World.pointInRing(allPositions[1][i], indices: hole, positions: allPositions[0]) { outsideHole += 1 }
                for p in allPositions[1] where World.pointInMaterial(p, rings: donutRings, positions: allPositions[0]) { inMaterial += 1 }
            }
            let stored = world.storedEnergy(positions: allPositions)
            let mechanical = runBodies.indices.reduce(0.0) { $0 + kinetic($1) + gravityPotential($1) }
            let balance = (mechanical - energy0) + (stored - stored0) + cumulativeDrag + cumulativeMaterial
            let outer = result.segments.flatMap(\.outer)
            let record = GroundHoleFrame(
                frame: frame, timeSeconds: world.time, stopReason: result.stopReason.rawValue,
                substepStopReasons: result.segments.map(\.stopReason.rawValue), splits: result.splits,
                splitDepths: result.segments.map(\.splitDepth), seedRounds: result.segments.map(\.seedRounds),
                seedConstraints: result.segments.map(\.seedConstraints), outerIterations: result.segments.map(\.outer.count),
                maxRelativeLinearResidual: outer.map(\.relativeLinearResidual).max() ?? 0.0,
                groundRows: result.segments.last?.groundRows ?? 0, externalRows: result.segments.last?.externalRows ?? 0,
                crossRows: result.segments.last?.crossRows ?? 0,
                maxGroundRowsDuringSolve: outer.map(\.groundRows).max() ?? 0, maxExternalRowsDuringSolve: outer.map(\.externalRows).max() ?? 0,
                maxCrossRowsDuringSolve: outer.map(\.crossRows).max() ?? 0,
                minimumSubstepGroundGapMeters: result.segments.compactMap(\.minimumGroundGap).min(),
                minimumSubstepExternalGapMeters: result.segments.compactMap(\.minimumExternalGap).min(),
                minimumSubstepCrossGapMeters: result.segments.compactMap(\.minimumCrossGap).min(),
                bodies: bodyFrames, crossBodyCrossings: crossCrossings, wallCrossings: wallCrossings, boundaryPointsInsideWall: insideWall,
                discPointsOutsideHole: outsideHole, discPointsInDonutMaterial: inMaterial, wallOffsetMeters: wallOffset,
                storedEnergyJ: stored, externalWorkJ: work, pathExternalWorkJ: path, dragDissipationJ: drag, materialDissipationJ: material,
                cumulativeExternalWorkJ: cumulativeWork, cumulativePathExternalWorkJ: cumulativePath,
                cumulativeDragDissipationJ: cumulativeDrag, cumulativeMaterialDissipationJ: cumulativeMaterial,
                energyResidualJ: balance - cumulativeWork, pathEnergyResidualJ: balance - cumulativePath,
                cpuSeconds: cpu, ledgerCPUSeconds: result.segments.reduce(0.0) { $0 + $1.ledgerCPUSeconds }
            )
            try handle.write(contentsOf: encodeLine(record))
            let first = bodyFrames[0]
            let gapText = (record.minimumSubstepGroundGapMeters ?? record.minimumSubstepExternalGapMeters ?? record.minimumSubstepCrossGapMeters).map { String(format: "%.3e", $0) } ?? "nil"
            print("frame=\(frame) stop=\(record.stopReason) rows=g\(record.groundRows)/e\(record.externalRows)/c\(record.crossRows) gap=\(gapText) v0=(\(String(format: "%.4f", first.centroidVelocity[0])),\(String(format: "%.4f", first.centroidVelocity[1]))) splits=\(record.splits) cpu=\(String(format: "%.3f", cpu))")
            if let failure = result.failure {
                if let failureOutput {
                    let frozen = GroundHoleFailure(
                        frame: frame, stopReason: result.stopReason.rawValue, timeSeconds: failure.time, h: failure.h,
                        splitDepth: failure.splitDepth, seedRounds: failure.seedRounds, seedConstraintCount: failure.seedConstraints.count,
                        failingEvent: failure.failingEvent.map { [Double($0.point), Double($0.edge0), Double($0.edge1), $0.eventFraction] },
                        positions: failure.positions.map { $0.map(pair) }, velocities: failure.velocities.map { $0.map(pair) },
                        inertialTarget: failure.inertialTarget.map { $0.map(pair) }, initialIterate: failure.initialIterate.map { $0.map(pair) }
                    )
                    try encodeLine(frozen).write(to: URL(fileURLWithPath: failureOutput))
                }
                print("GROUND-HOLE mode=\(mode) status=failed frame=\(frame) reason=\(result.stopReason.rawValue) depth=\(failure.splitDepth) h=\(failure.h)")
                return
            }
        }
        print("GROUND-HOLE mode=\(mode) status=completed frames=\(frames)")
    }
}
