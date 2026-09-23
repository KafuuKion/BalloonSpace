import Foundation

struct F42FrozenState: Codable {
    let sourceCommit: String
    let asset: String
    let frame: Int
    let fill: Double
    let dtSeconds: Double
    let substeps: Int
    let positionsMeters: [[Double]]
    let previousPositionsMeters: [[Double]]
    let velocitiesMetersPerSecond: [[Double]]
    let inverseMassesPerKilogram: [Double]
    let grabVertex: Int
    let grabTargetMeters: [Double]
    let grabComplianceMetersPerNewton: Double
}

struct F42Outer: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBeforeJoules: Double
    let phiAfterJoules: Double
    let actualDecreaseJoules: Double
    let unscaledNewtonMaximumDisplacementMeters: Double?
    let gradientDotDirectionJoules: Double?
    let materialScale: Double?
    let ccdFraction: Double?
    let ccdFirstEdgeVertices: [Int]?
    let ccdSecondEdgeVertices: [Int]?
    let feasibilityScaleBeforeLineSearch: Double?
    let lineSearchHalvings: Int?
    let acceptedScale: Double
    let relativeLinearResidual: Double
    let positiveCurvatureRowCount: Int
    let fixedEdgeDegenerateContactCount: Int
    let positiveCurvatureDirectionalIncrementJoules: Double
}

struct F42Report: Codable {
    let date: String
    let taskID: String
    let mode: String
    let formalKernelCommit: String
    let frozenInputSourceCommit: String
    let frame: Int
    let inputPositionsMeters: [[Double]]
    let inputPreviousPositionsMeters: [[Double]]
    let inputVelocitiesMetersPerSecond: [[Double]]
    let stopReason: String
    let failure: String?
    let outputPositionsMeters: [[Double]]
    let outputVelocitiesMetersPerSecond: [[Double]]
    let strictCrossingCount: Int
    let invertedTriangleCount: Int
    let minimumBoundaryGapMeters: Double
    let elapsedSeconds: Double
    let outerDiagnostics: [F42Outer]
}

@main
enum F42ReplayMain {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let inputIndex = arguments.firstIndex(of: "--input"), inputIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count,
              let modeIndex = arguments.firstIndex(of: "--mode"), modeIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let inputURL = URL(fileURLWithPath: arguments[inputIndex + 1])
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let mode = arguments[modeIndex + 1]
        let formalCommit = stringArgument("--formal-commit", in: arguments) ?? "unrecorded"
        let frozen = try JSONDecoder().decode(F42FrozenState.self, from: Data(contentsOf: inputURL))
        let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(frozen.asset).balloonmesh"))
        let reference = try asset.makeSharedInflationReference()
        var state = asset.makeMaterialState(frame: .normal)
        state.positions = frozen.positionsMeters.map(vec)
        state.previousPositions = frozen.previousPositionsMeters.map(vec)
        state.velocities = frozen.velocitiesMetersPerSecond.map(vec)
        state.inverseMasses = frozen.inverseMassesPerKilogram
        var kernel = try Kernel(state: state, reference: reference)
        kernel.setFill(frozen.fill)
        kernel.setGrab(GrabConstraint(vertex: frozen.grabVertex, target: vec(frozen.grabTargetMeters), compliance: frozen.grabComplianceMetersPerNewton))
        let result = try kernel.stepGlobalMaterialExperiment(
            dt: frozen.dtSeconds,
            substeps: frozen.substeps,
            gravity: .zero,
            ground: nil,
            areaCoupling: .sharedCavity,
            selfContact: .areaWeightedBarrier,
            shapeEnergy: .compressionResistant
        )
        let crossings = ProbeGeometry.trueCrossings(result.positions, loops: asset.rings)
        let triangles = ProbeGeometry.triangleMeasurement(current: result.positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
        let report = F42Report(
            date: "2026-09-22",
            taskID: "contact-geometric-curvature-freeze-2026-09-22",
            mode: mode,
            formalKernelCommit: formalCommit,
            frozenInputSourceCommit: frozen.sourceCommit,
            frame: frozen.frame,
            inputPositionsMeters: frozen.positionsMeters,
            inputPreviousPositionsMeters: frozen.previousPositionsMeters,
            inputVelocitiesMetersPerSecond: frozen.velocitiesMetersPerSecond,
            stopReason: result.stopReason.rawValue,
            failure: result.failure?.rawValue,
            outputPositionsMeters: result.positions.map(pair),
            outputVelocitiesMetersPerSecond: result.velocities.map(pair),
            strictCrossingCount: crossings.count,
            invertedTriangleCount: triangles.invertedCount,
            minimumBoundaryGapMeters: minimumBoundaryGap(positions: result.positions, loops: asset.rings),
            elapsedSeconds: result.elapsedSeconds,
            outerDiagnostics: result.outerDiagnostics.map { outer in
                F42Outer(
                    substepIndex: outer.substepIndex,
                    outerIteration: outer.outerIteration,
                    phiBeforeJoules: outer.energyBefore,
                    phiAfterJoules: outer.energyAfter,
                    actualDecreaseJoules: outer.energyBefore - outer.energyAfter,
                    unscaledNewtonMaximumDisplacementMeters: outer.unscaledNewtonMaximumDisplacement,
                    gradientDotDirectionJoules: outer.gradientDotDirection,
                    materialScale: outer.materialScale,
                    ccdFraction: outer.ccdFraction,
                    ccdFirstEdgeVertices: edgeVertices(outer.ccdFirstEdge, rings: reference.rings),
                    ccdSecondEdgeVertices: edgeVertices(outer.ccdSecondEdge, rings: reference.rings),
                    feasibilityScaleBeforeLineSearch: outer.feasibilityScaleBeforeLineSearch,
                    lineSearchHalvings: outer.lineSearchHalvings,
                    acceptedScale: outer.acceptedStepScale,
                    relativeLinearResidual: outer.relativeLinearResidual,
                    positiveCurvatureRowCount: outer.positiveCurvatureRowCount,
                    fixedEdgeDegenerateContactCount: outer.fixedEdgeDegenerateContactCount,
                    positiveCurvatureDirectionalIncrementJoules: outer.positiveCurvatureDirectionalIncrement
                )
            }
        )
        try ProbeOutput.writeJSON(report, to: outputURL)
        print("F42-CURVATURE mode=\(mode) stop=\(report.stopReason) failure=\(report.failure ?? "none") outers=\(report.outerDiagnostics.count) crossings=\(report.strictCrossingCount) inversions=\(report.invertedTriangleCount) gap=\(report.minimumBoundaryGapMeters) wall=\(report.elapsedSeconds)")
    }

    static func stringArgument(_ name: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }

    static func vec(_ value: [Double]) -> Vec2 { Vec2(x: value[0], y: value[1]) }
    static func pair(_ value: Vec2) -> [Double] { [value.x, value.y] }

    static func edgeVertices(_ id: BoundaryEdgeID?, rings: [Ring]) -> [Int]? {
        guard let id else { return nil }
        let indices = rings[id.ring].indices
        return [indices[id.edge], indices[(id.edge + 1) % indices.count]]
    }

    static func minimumBoundaryGap(positions: [Vec2], loops: [AssetLoop]) -> Double {
        let edges = ProbeGeometry.boundaryEdges(loops)
        var minimum = Double.infinity
        for firstIndex in edges.indices {
            for second in edges[(firstIndex + 1)...] {
                let first = edges[firstIndex]
                if first.a == second.a || first.a == second.b || first.b == second.a || first.b == second.b { continue }
                minimum = min(minimum, segmentDistance(positions[first.a], positions[first.b], positions[second.a], positions[second.b]))
            }
        }
        return minimum
    }

    static func segmentDistance(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2) -> Double {
        let crossings = [Vec2.cross(b - a, c - a), Vec2.cross(b - a, d - a), Vec2.cross(d - c, a - c), Vec2.cross(d - c, b - c)]
        if crossings[0] * crossings[1] < 0.0 && crossings[2] * crossings[3] < 0.0 { return 0.0 }
        return min(pointSegmentDistance(a, c, d), pointSegmentDistance(b, c, d), pointSegmentDistance(c, a, b), pointSegmentDistance(d, a, b))
    }

    static func pointSegmentDistance(_ point: Vec2, _ start: Vec2, _ end: Vec2) -> Double {
        let edge = end - start
        let squared = edge.lengthSquared
        guard squared > 0.0 else { return (point - start).length }
        let fraction = max(0.0, min(1.0, Vec2.dot(point - start, edge) / squared))
        return (point - (start + edge * fraction)).length
    }
}
