import Foundation

// Decision 272 phase 2 window dynamic gates, one real round normal balloon at zero gravity:
//   corner (I1-D3): a 0.3 m square window (corner radius 0 or 2 mm) moves along n = (1,1)/sqrt(2) at 0.3 m/s; its corner
//     starts 20 mm along -n from the midpoint of the outer boundary edge whose outward normal is closest to -n, and stops
//     after 40 mm (20 mm past the initial surface); then 1.0 s is observed.
//   resize (I1-D4): the right edge of a 0.3 m x 1.0 m window (corner radius 2 mm), 20 mm left of the balloon, moves
//     outward at 0.3 m/s for 1.0 s (keyframes every 0.25 s, so the top and bottom edges are re-split three times);
//     then 1.0 s is observed.
// One JSON line per frame is appended as the run goes.

struct WindowPushFrame: Codable {
    let frame: Int
    let timeSeconds: Double
    let windowRectangle: [Double]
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
    let minimumExternalGapMeters: Double?
    let minimumSubstepExternalGapMeters: Double?
    let centroidVelocity: [Double]
    let spinAngularVelocity: Double
    let rigidRemovedDeformationMeters: Double
    let maxRigidRemovedDisplacementMeters: Double
    let dentDepthMeters: Double
    let dentVertex: Int
    let strictSelfCrossings: Int
    let windowCrossings: Int
    let boundaryPointsInsideWindow: Int
    let invertedTriangles: Int
    let minimumTriangleAreaRatio: Double
    let kineticEnergyJ: Double
    let storedEnergyJ: Double
    let externalWorkJ: Double
    let pathExternalWorkJ: Double
    let resampleEnergyJ: Double
    let dragDissipationJ: Double
    let materialDissipationJ: Double
    let cumulativeExternalWorkJ: Double
    let cumulativePathExternalWorkJ: Double
    let cumulativeResampleEnergyJ: Double
    let cumulativeDragDissipationJ: Double
    let cumulativeMaterialDissipationJ: Double
    let energyResidualJ: Double
    let pathEnergyResidualJ: Double
    let windowIntervals: [Int]
    /// Substeps of this frame that entered a new keyframe interval, and the committed window node count after the frame
    /// (it changes only when the new interval re-splits an edge).
    let windowResplits: Int
    let windowNodeCount: Int
    let cpuSeconds: Double
    /// Part of cpuSeconds spent in the energy ledger (diagnostic, not needed by the solve).
    let ledgerCPUSeconds: Double
}

struct WindowPushHeader: Codable {
    let kind: String
    let taskID: String
    let startedAt: String
    let sourceCommit: String
    let asset: String
    let mode: String
    let cornerRadiusMeters: Double
    let quarterSegments: Int
    let speedMetersPerSecond: Double
    let pushDirection: [Double]
    let pushSeconds: Double
    let observeSeconds: Double
    let initialGapMeters: Double
    let supportVertex: Int
    let supportPoint: [Double]
    let targetEdge: [Int]
    let targetEdgeNormal: [Double]
    let targetEdgeLengthMeters: Double
    let initialWindowRectangle: [Double]
    let finalWindowRectangle: [Double]
    let windowKeyframeTimes: [Double]
    let totalInertialMassKg: Double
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
    let initialStoredEnergyJ: Double
}

struct WindowPushFailure: Codable {
    let frame: Int
    let stopReason: String
    let timeSeconds: Double
    let h: Double
    let splitDepth: Int
    let windowRectanglesStart: [[Double]]
    let windowRectanglesEnd: [[Double]]
    let seedRounds: Int
    let seedConstraintCount: Int
    let failingEvent: [Double]?
    let positions: [[[Double]]]
    let velocities: [[[Double]]]
    let inertialTarget: [[[Double]]]
    let initialIterate: [[[Double]]]
}

enum WindowPushError: Error { case usage(String) }

@main
enum WindowPushMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let tau = 0.04
    static let gap = 0.020
    static let speed = 0.3
    static let observeSeconds = 1.0

    static func argument(_ name: String, _ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func pair(_ value: Vec2) -> [Double] { [value.x, value.y] }
    static func rect(_ r: WindowRectangle) -> [Double] { [r.left, r.right, r.bottom, r.top] }

    static func encodeLine<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = try encoder.encode(value)
        data.append(0x0A)
        return data
    }

    /// Mass-weighted best rigid fit of the reference onto the current shape (same fit as rigidRemovedRMS); returns the
    /// largest distance to the fit and the largest displacement from the fit along `direction` (the dent depth).
    static func rigidRemoved(current: [Vec2], reference: [Vec2], masses: [Double], direction: Vec2) -> (maximum: Double, dent: Double, vertex: Int) {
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
        var dent = 0.0
        var vertex = 0
        for i in current.indices {
            let q = reference[i] - referenceCenter
            let fitted = currentCenter + Vec2(x: cos(angle) * q.x - sin(angle) * q.y, y: sin(angle) * q.x + cos(angle) * q.y)
            maximum = max(maximum, (current[i] - fitted).length)
            let along = Vec2.dot(current[i] - fitted, direction)
            if along > dent { dent = along; vertex = i }
        }
        return (maximum, dent, vertex)
    }

    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arguments = CommandLine.arguments
        guard let assets = argument("--assets", arguments), let massPath = argument("--mass-input", arguments),
              let output = argument("--output", arguments), let mode = argument("--mode", arguments),
              let radiusText = argument("--radius", arguments), let radius = Double(radiusText), mode == "corner" || mode == "resize" else {
            throw WindowPushError.usage("--assets --mass-input --output --mode corner|resize --radius r [--failure-output --commit --task]")
        }
        let commit = argument("--commit", arguments) ?? "unrecorded"
        let task = argument("--task", arguments) ?? "unrecorded"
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
        let s = 1.0 / 2.0.squareRoot()

        let direction: Vec2
        let pushSeconds: Double
        let keyframes: [WindowKeyframe]
        var support = outer[0]
        var targetEdge = [outer[0], outer[1]]
        var targetNormal = Vec2.zero
        if mode == "corner" {
            direction = Vec2(x: s, y: s)
            support = outer.min { Vec2.dot(asset.materialNormal[$0], direction) < Vec2.dot(asset.materialNormal[$1], direction) }!
            // Outer edge whose outward normal is closest to -n (the ring's orientation fixes the outward side).
            let orientation = ProbeGeometry.signedArea(asset.materialNormal, indices: outer) > 0.0 ? 1.0 : -1.0
            var best = -Double.infinity
            for k in outer.indices {
                let a = asset.materialNormal[outer[k]], b = asset.materialNormal[outer[(k + 1) % outer.count]]
                let e = (b - a) / (b - a).length
                let normal = Vec2(x: e.y, y: -e.x) * orientation
                if Vec2.dot(normal, -direction) > best { best = Vec2.dot(normal, -direction); targetEdge = [outer[k], outer[(k + 1) % outer.count]]; targetNormal = normal }
            }
            let midpoint = (asset.materialNormal[targetEdge[0]] + asset.materialNormal[targetEdge[1]]) * 0.5
            // The corner feature (apex for r = 0, arc tangent point at 45 degrees for r > 0) sits `gap` behind the edge
            // midpoint along -n; the window extends 0.3 m down and left from its top-right corner.
            let feature = midpoint - direction * gap
            let right = feature.x + radius * (1.0 - s)
            let top = feature.y + radius * (1.0 - s)
            let start = WindowRectangle(left: right - 0.3, right: right, bottom: top - 0.3, top: top)
            let travel = 2.0 * gap
            pushSeconds = travel / speed
            let shift = WindowRectangle(left: direction.x, right: direction.x, bottom: direction.y, top: direction.y) * travel
            keyframes = [WindowKeyframe(time: 0.0, rectangle: start), WindowKeyframe(time: pushSeconds, rectangle: start + shift)]
        } else {
            direction = Vec2(x: 1.0, y: 0.0)
            support = outer.min { asset.materialNormal[$0].x < asset.materialNormal[$1].x }!
            let ys = outer.map { asset.materialNormal[$0].y }
            let centerY = 0.5 * (ys.max()! + ys.min()!)
            let right = asset.materialNormal[support].x - gap
            let start = WindowRectangle(left: right - 0.3, right: right, bottom: centerY - 0.5, top: centerY + 0.5)
            pushSeconds = 1.0
            keyframes = (0...4).map { k in
                var r = start
                r.right += speed * 0.25 * Double(k)
                return WindowKeyframe(time: 0.25 * Double(k), rectangle: r)
            }
        }
        let window = KinematicWindow(radius: radius, keyframes: keyframes)
        let configuration = WorldConfiguration(windows: [window])
        var world = try World(bodies: [body], configuration: configuration)
        let masses = asset.materialMasses.map { $0 * totalMass / latexMass }
        let vertexCount = asset.raw.vertexCount
        let boundary = world.bodies[0].boundaryVertices

        func kinetic() -> Double {
            zip(world.bodies[0].kernel.state.velocities, world.bodies[0].kernel.state.inverseMasses).reduce(0.0) { $0 + 0.5 * $1.0.lengthSquared / $1.1 }
        }
        let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        let kinetic0 = kinetic()
        let formatter = ISO8601DateFormatter()
        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        try handle.write(contentsOf: encodeLine(WindowPushHeader(
            kind: "header", taskID: task, startedAt: formatter.string(from: Date()), sourceCommit: commit,
            asset: "Resources/meshes/round.balloonmesh", mode: mode, cornerRadiusMeters: radius, quarterSegments: window.quarterSegments,
            speedMetersPerSecond: speed, pushDirection: pair(direction), pushSeconds: pushSeconds, observeSeconds: observeSeconds,
            initialGapMeters: gap, supportVertex: support, supportPoint: pair(asset.materialNormal[support]),
            targetEdge: targetEdge, targetEdgeNormal: pair(targetNormal),
            targetEdgeLengthMeters: (asset.materialNormal[targetEdge[1]] - asset.materialNormal[targetEdge[0]]).length,
            initialWindowRectangle: rect(keyframes[0].rectangle), finalWindowRectangle: rect(keyframes[keyframes.count - 1].rectangle),
            windowKeyframeTimes: keyframes.map(\.time), totalInertialMassKg: totalMass, airDragCoefficient: airDrag,
            materialRelaxationTime: tau, dt: dt, substeps: substeps, maxSplitDepth: configuration.maxSplitDepth,
            seedRoundBudget: configuration.seedRoundBudget, kinematicQuadratureSpacing: configuration.kinematicQuadratureSpacing,
            particleCount: state.positions.count, boundaryVertexCount: boundary.count, shearModulusMu2D: world.bodies[0].shearModulusMu2D,
            initialStoredEnergyJ: stored0
        )))

        var cumulativeWork = 0.0
        var cumulativePath = 0.0
        var cumulativeResample = 0.0
        var cumulativeDrag = 0.0
        var cumulativeMaterial = 0.0
        var intervals = world.windowIntervals
        let frames = Int(((pushSeconds + observeSeconds) / dt).rounded())
        for frame in 1...frames {
            let cpuStarted = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: .zero)
            let cpu = Double(clock() - cpuStarted) / Double(CLOCKS_PER_SEC)
            let positions = world.bodies[0].kernel.state.positions
            let velocities = world.bodies[0].kernel.state.velocities
            let work = result.segments.reduce(0.0) { $0 + $1.externalWork }
            let path = result.segments.reduce(0.0) { $0 + $1.pathExternalWork }
            let resample = result.segments.reduce(0.0) { $0 + $1.resampleEnergy }
            let drag = result.segments.reduce(0.0) { $0 + $1.dragDissipation }
            let material = result.segments.reduce(0.0) { $0 + $1.materialDissipation }
            cumulativeWork += work
            cumulativePath += path
            cumulativeResample += resample
            cumulativeDrag += drag
            cumulativeMaterial += material
            var resplits = 0
            for segment in result.segments {
                if segment.windowIntervals != intervals { resplits += 1 }
                intervals = segment.windowIntervals
            }
            let centroid = zip(positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / totalMass
            let centroidVelocity = zip(velocities, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / totalMass
            var angular = 0.0
            var inertia = 0.0
            for i in positions.indices {
                let r = positions[i] - centroid
                angular += masses[i] * Vec2.cross(r, velocities[i] - centroidVelocity)
                inertia += masses[i] * r.lengthSquared
            }
            let local = rigidRemoved(current: Array(positions.prefix(vertexCount)), reference: asset.normal, masses: asset.masses, direction: direction)
            let frame0 = world.committedExternal[0]
            let polygon = frame0.corners.map { frame0.nodes[$0] }
            var windowCrossings = 0
            for i in outer.indices {
                let a = positions[outer[i]], b = positions[outer[(i + 1) % outer.count]]
                for j in polygon.indices where Geometry.segmentsIntersect(a, b, polygon[j], polygon[(j + 1) % polygon.count]) { windowCrossings += 1 }
            }
            let inside = boundary.filter { World.pointInRing(positions[$0], indices: Array(polygon.indices), positions: polygon) }.count
            let triangles = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let stored = world.storedEnergy(positions: [positions])
            let kineticEnergy = kinetic()
            let balance = (kineticEnergy - kinetic0) + (stored - stored0) + cumulativeDrag + cumulativeMaterial - cumulativeResample
            let record = WindowPushFrame(
                frame: frame, timeSeconds: world.time, windowRectangle: rect(window.rectangle(at: world.obstacleTime)),
                stopReason: result.stopReason.rawValue, substepStopReasons: result.segments.map(\.stopReason.rawValue),
                splits: result.splits, splitDepths: result.segments.map(\.splitDepth),
                seedRounds: result.segments.map(\.seedRounds), seedConstraints: result.segments.map(\.seedConstraints),
                outerIterations: result.segments.map(\.outer.count),
                maxRelativeLinearResidual: result.segments.flatMap(\.outer).map(\.relativeLinearResidual).max() ?? 0.0,
                externalRows: result.segments.last?.externalRows ?? 0,
                maxExternalRowsDuringSolve: result.segments.flatMap(\.outer).map(\.externalRows).max() ?? 0,
                minimumExternalGapMeters: result.segments.last?.minimumExternalGap,
                minimumSubstepExternalGapMeters: result.segments.compactMap(\.minimumExternalGap).min(),
                centroidVelocity: pair(centroidVelocity), spinAngularVelocity: angular / inertia,
                rigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: Array(positions.prefix(vertexCount)), reference: asset.normal, masses: asset.masses),
                maxRigidRemovedDisplacementMeters: local.maximum, dentDepthMeters: local.dent, dentVertex: local.vertex,
                strictSelfCrossings: ProbeGeometry.trueCrossings(positions, loops: asset.rings).count,
                windowCrossings: windowCrossings, boundaryPointsInsideWindow: inside,
                invertedTriangles: triangles.invertedCount, minimumTriangleAreaRatio: triangles.minimumSignedAreaRatio,
                kineticEnergyJ: kineticEnergy, storedEnergyJ: stored,
                externalWorkJ: work, pathExternalWorkJ: path, resampleEnergyJ: resample,
                dragDissipationJ: drag, materialDissipationJ: material,
                cumulativeExternalWorkJ: cumulativeWork, cumulativePathExternalWorkJ: cumulativePath,
                cumulativeResampleEnergyJ: cumulativeResample, cumulativeDragDissipationJ: cumulativeDrag,
                cumulativeMaterialDissipationJ: cumulativeMaterial,
                energyResidualJ: balance - cumulativeWork, pathEnergyResidualJ: balance - cumulativePath,
                windowIntervals: intervals, windowResplits: resplits, windowNodeCount: frame0.nodes.count,
                cpuSeconds: cpu, ledgerCPUSeconds: result.segments.reduce(0.0) { $0 + $1.ledgerCPUSeconds }
            )
            try handle.write(contentsOf: encodeLine(record))
            let gapText = record.minimumExternalGapMeters.map { String(format: "%.3e", $0) } ?? "nil"
            print("frame=\(frame) stop=\(record.stopReason) rows=\(record.externalRows) gap=\(gapText) v=(\(String(format: "%.4f", centroidVelocity.x)),\(String(format: "%.4f", centroidVelocity.y))) dent=\(String(format: "%.3e", local.dent)) seed=\(record.seedRounds)/\(record.seedConstraints) splits=\(record.splits) cpu=\(String(format: "%.3f", cpu))")
            if let failure = result.failure {
                if let failureOutput {
                    let frozen = WindowPushFailure(
                        frame: frame, stopReason: result.stopReason.rawValue, timeSeconds: failure.time, h: failure.h,
                        splitDepth: failure.splitDepth, windowRectanglesStart: failure.windowRectanglesStart.map(rect),
                        windowRectanglesEnd: failure.windowRectanglesEnd.map(rect), seedRounds: failure.seedRounds,
                        seedConstraintCount: failure.seedConstraints.count,
                        failingEvent: failure.failingEvent.map { [Double($0.point), Double($0.edge0), Double($0.edge1), $0.eventFraction] },
                        positions: failure.positions.map { $0.map(pair) }, velocities: failure.velocities.map { $0.map(pair) },
                        inertialTarget: failure.inertialTarget.map { $0.map(pair) }, initialIterate: failure.initialIterate.map { $0.map(pair) }
                    )
                    try encodeLine(frozen).write(to: URL(fileURLWithPath: failureOutput))
                }
                print("WINDOW-PUSH mode=\(mode) radius=\(radius) status=failed frame=\(frame) reason=\(result.stopReason.rawValue) depth=\(failure.splitDepth) h=\(failure.h)")
                return
            }
        }
        print("WINDOW-PUSH mode=\(mode) radius=\(radius) status=completed frames=\(frames)")
    }
}
