import Foundation
import BalloonCore
import BalloonMeshKit
import BalloonSolverV3

/// Validates the exact native mesh used by the renderer and V3 world before
/// a generated revision can replace the previous candidate.
enum CustomShapeV2Validation {
    static let revision = "svg-v2-static-and-inflation/1"
    static let dynamicStepCount = 30
    private static let minimumHoleRatio = 0.30

    struct Report: Codable, Equatable, Sendable {
        let revision: String
        let nativeAssetSHA256: String
        let previewMeshSHA256: String
        let checkedKeyframes: Int
        let checkedDynamicSteps: Int
        let minimumTriangleArea: Double
        let minimumHoleAreaRatio: Double
        let initialMoles: Double
        let finalMoles: Double

        var passed: Bool {
            revision == CustomShapeV2Validation.revision && checkedKeyframes == 3 &&
                checkedDynamicSteps == dynamicStepCount &&
                minimumTriangleArea.isFinite && minimumTriangleArea > 0 &&
                minimumHoleAreaRatio.isFinite && minimumHoleAreaRatio >= minimumHoleRatio &&
                initialMoles.isFinite && initialMoles > 0 && finalMoles.isFinite && finalMoles > initialMoles
        }
    }

    static func validate(_ asset: BalloonMeshAssetV2, input: CustomShapeGeometryInput,
                         nativeAssetSHA256: String, previewMeshSHA256: String) throws -> Report {
        let n = asset.vertexCount
        guard (16...4096).contains(n), asset.loops.count == input.holes.count + 1,
              asset.loops.count <= 32, asset.restEdgeLengths.count == n,
              asset.restEdgeLengths.allSatisfy({ $0.isFinite && $0 > 0 }),
              asset.interior.interiorPoints.count == asset.interior.meanValueWeights.count else { throw staticFailure }
        var next = 0
        for (i, loop) in asset.loops.enumerated() {
            guard loop.start == next, loop.count >= 3, loop.count <= n - next,
                  loop.kind == (i == 0 ? .outer : .hole) else { throw staticFailure }
            next += loop.count
        }
        let oc = asset.loops[0].count
        guard next == n, oc >= 16, asset.nozzle.vertices == [oc - 3, oc - 2, oc - 1, 0, 1, 2],
              asset.nozzle.lips == [oc - 1, 0], asset.nozzle.knot == [oc - 2, 1],
              abs(asset.nozzle.axis.length - 1) <= 1e-8 else { throw staticFailure }

        let standard = asset.referenceOutlines.standard
        let deflated = asset.referenceOutlines.deflated
        let max = asset.referenceOutlines.max
        guard deflated == asset.restPositions, [deflated, standard, max].allSatisfy({ $0.count == n }),
              !asset.interior.triangles.isEmpty else { throw staticFailure }
        for (index, row) in asset.interior.meanValueWeights.enumerated() {
            guard !row.indices.isEmpty, row.indices.count == row.weights.count,
                  row.indices.allSatisfy({ standard.indices.contains($0) }),
                  row.weights.allSatisfy({ $0.isFinite && $0 >= 0 }),
                  abs(row.weights.reduce(0, +) - 1) <= 1e-6,
                  reconstruct(row, standard).distance(to: asset.interior.interiorPoints[index]) < 2e-6 else {
                throw staticFailure
            }
        }
        let fullCount = n + asset.interior.interiorPoints.count
        guard asset.interior.triangles.allSatisfy({ face in
            face.count == 3 && Set(face).count == 3 && face.allSatisfy { $0 >= 0 && $0 < fullCount }
        }) else { throw staticFailure }

        let restAreas = loopAreas(deflated, asset.loops)
        var minTriangle = Double.infinity
        for frame in [deflated, standard, max] {
            try Task.checkCancellation()
            guard let minimum = checkedGeometry(frame, asset: asset, input: input) else { throw staticFailure }
            minTriangle = Swift.min(minTriangle, minimum)
        }

        // Exercise the V3 birth and inflation paths on the actual v2 asset and
        // check all whole-boundary and render triangles at every physics step.
        var settings = PhysicsSettings()
        settings.gravity = 0
        let world = SolverV3RuntimeWorld(settings: settings)
        world.registerAssetV2(asset)
        let birth = PositionedBalloonBirth(position: .zero, layer: .normal,
                                           neckSoftnessDefault: 50, sizeScale: 1, initialFill: 0.8)
        let birthSnapshot = world.step(dt: 0, commands: [
            .positionedBirth(shape: .custom(asset.shape), color: .rose, placement: birth),
        ])
        guard let initial = birthSnapshot.balloons.first, birthSnapshot.balloons.count == 1,
              initial.shape.rawValue == asset.shape, initial.vertices.count == n,
              initial.totalMoles.isFinite, initial.totalMoles > 0 else { throw dynamicFailure }
        var finalMoles = initial.totalMoles
        var minHoleRatio = asset.loops.count > 1 ? Double.infinity : 1.0
        for frame in 0..<dynamicStepCount {
            try Task.checkCancellation()
            let commands: [WorldCommand] = frame == 0 ? [
                .inflate(id: initial.id, mode: .toStandard, cursor: nil),
            ] : []
            let snapshot = world.step(dt: 1.0 / 120, commands: commands)
            guard let body = snapshot.balloons.first, snapshot.balloons.count == 1,
                  body.loopSizes == asset.loops.map(\.count), body.totalMoles.isFinite,
                  body.pressureDeltaPa.isFinite else { throw dynamicFailure }
            let points = body.vertices.map { Vector2(x: Double($0.x), y: Double($0.y)) }
            guard let minimum = checkedGeometry(points, asset: asset, input: input) else { throw dynamicFailure }
            minTriangle = Swift.min(minTriangle, minimum)
            let areas = loopAreas(points, asset.loops)
            for hole in areas.indices.dropFirst() {
                minHoleRatio = Swift.min(minHoleRatio, areas[hole] / restAreas[hole])
            }
            finalMoles = body.totalMoles
        }
        let report = Report(revision: revision, nativeAssetSHA256: nativeAssetSHA256, previewMeshSHA256: previewMeshSHA256,
                            checkedKeyframes: 3, checkedDynamicSteps: dynamicStepCount, minimumTriangleArea: minTriangle,
                            minimumHoleAreaRatio: minHoleRatio, initialMoles: initial.totalMoles, finalMoles: finalMoles)
        guard report.passed else { throw dynamicFailure }
        return report
    }

    private static func checkedGeometry(_ points: [Vector2], asset: BalloonMeshAssetV2,
                                        input: CustomShapeGeometryInput) -> Double? {
        guard points.count == asset.vertexCount, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let polygons = asset.loops.map { Array(points[$0.start..<($0.start + $0.count)]) }
        guard CustomShapeStandardNeckBoundary.samplingPreservesTopology(
            outer: polygons[0], holes: Array(polygons.dropFirst()),
            originalOuter: Resampler.makeCounterClockwise(input.outer),
            originalHoles: input.holes.map(Resampler.makeClockwise)
        ) else { return nil }
        let allPoints = points + asset.interior.meanValueWeights.map { reconstruct($0, points) }
        var least = Double.infinity
        for face in asset.interior.triangles {
            let a = allPoints[face[0]], b = allPoints[face[1]], c = allPoints[face[2]]
            let area = (b - a).cross(c - a) * 0.5
            guard area.isFinite, area > 0 else { return nil }
            least = Swift.min(least, area)
        }
        return least
    }

    private static func reconstruct(_ row: InteriorMesh.Weights, _ boundary: [Vector2]) -> Vector2 {
        zip(row.indices, row.weights).reduce(.zero) { $0 + boundary[$1.0] * $1.1 }
    }

    private static func loopAreas(_ points: [Vector2], _ loops: [LoopInfo]) -> [Double] {
        loops.map { PolygonMath.signedArea(of: points, indices: Array($0.start..<($0.start + $0.count))) }
    }

    private static let staticFailure = CustomShapeGenerationFailure(code: "v2_static_validation",
        reason: "候选未通过静态轮廓、孔洞或网格检查。请调整SVG或气嘴、颈部设置后重新生成。原草稿和已有结果已保留。")
    private static let dynamicFailure = CustomShapeGenerationFailure(code: "v2_dynamic_validation",
        reason: "候选未通过V3充气过程中的轮廓、孔洞或网格检查。请调整SVG或气嘴、颈部设置后重新生成。原草稿和已有结果已保留。")
}
