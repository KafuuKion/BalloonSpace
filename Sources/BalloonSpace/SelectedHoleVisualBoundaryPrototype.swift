#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
import Foundation
import BalloonCore

/// Detached comparison component. No snapshot publication, upload, or draw API.
/// These are initial-coordinate displacements, not certified final mesh positions.
enum SelectedHoleVisualBoundaryPrototype {
    enum Failure: Error { case counts, indices, nonfinite }
    struct BoundaryResult {
        let physical: [SIMD2<Float>]
        let preSmoothed: [SIMD2<Float>]
        let smoothed: [SIMD2<Float>]
        let strengths: [Float]
        let initialCoordinateDisplacements: [SIMD2<Float>]
    }

    /// Reuses the accepted App's existing boundary implementation verbatim.
    /// Subsequent ordered geometric replay must include overwritten original IDs.
    static func boundary(vertices: [BalloonMeshBuffers.Vertex], asset: BalloonMeshAsset,
                         nozzle: Set<Int>, contacts: Set<Int>) throws -> BoundaryResult {
        let n = asset.vertexCount
        let originalCount = n + asset.interior.meanValueWeights.count
        guard n > 0, vertices.count >= originalCount,
              nozzle.union(contacts).allSatisfy({ $0 >= 0 && $0 < n }) else { throw Failure.counts }
        guard vertices.allSatisfy({ $0.position.x.isFinite && $0.position.y.isFinite && $0.regionShape.isFinite }) else { throw Failure.nonfinite }
        let physical = vertices.prefix(n).map(\.position)
        var temporary = vertices
        // level 0 is used only to obtain accepted loops and boundary smoothing.
        // Its asset indices never become the dynamic mesh's indices.
        let boundaryMesh = BalloonRenderMesh.build(asset: asset, level: 0)
        boundaryMesh.smoothBoundary(&temporary, passes: 2, weight: 0.35, skipping: nozzle)
        let pre = temporary.prefix(n).map(\.position)
        let strengths = vertices.prefix(n).map { min(max(-$0.regionShape, 0), 1) }
        let after = DeflatedRenderSmoothing.smoothedBoundary(pre, loops: boundaryMesh.loops,
            fixed: nozzle.union(contacts), strengths: strengths, physicalBoundary: physical, iterations: 6)
        var delta = [SIMD2<Float>](repeating: .zero, count: originalCount)
        for i in 0..<n { delta[i] = after[i] - physical[i] }
        for (k, weights) in asset.interior.meanValueWeights.enumerated() {
            guard weights.indices.count == weights.weights.count,
                  weights.indices.allSatisfy({ $0 >= 0 && $0 < n }) else { throw Failure.indices }
            var d = SIMD2<Float>.zero
            for (i, w) in zip(weights.indices, weights.weights) {
                // Production pre-smoothing intentionally does not move interiors.
                d += (after[i] - pre[i]) * Float(w)
            }
            // Replay the effective Float displacement of the original production update.
            delta[n + k] = (vertices[n + k].position + d) - vertices[n + k].position
        }
        return BoundaryResult(physical: physical, preSmoothed: pre, smoothed: after,
                              strengths: strengths, initialCoordinateDisplacements: delta)
    }

    /// Call only after final Float world/UV and explicit visual-loop certificates.
    /// Accumulation uses submitted dynamic indices, never asset triangles.
    static func normals(vertices: [BalloonMeshBuffers.Vertex], indices: [UInt32]) throws -> [SIMD2<Float>] {
        guard indices.count % 3 == 0,
              indices.allSatisfy({ Int($0) < vertices.count }) else { throw Failure.indices }
        var gradients = [SIMD2<Float>](repeating: .zero, count: vertices.count)
        for offset in stride(from: 0, to: indices.count, by: 3) {
            let i = Int(indices[offset]), j = Int(indices[offset + 1]), k = Int(indices[offset + 2])
            let e1 = vertices[j].position - vertices[i].position
            let e2 = vertices[k].position - vertices[i].position
            let determinant = e1.x * e2.y - e1.y * e2.x
            guard determinant.isFinite else { throw Failure.nonfinite }
            if abs(determinant) < 1e-12 { continue }
            let d1 = vertices[j].boundaryDistance - vertices[i].boundaryDistance
            let d2 = vertices[k].boundaryDistance - vertices[i].boundaryDistance
            let gradient = SIMD2<Float>((d1 * e2.y - d2 * e1.y) / determinant,
                                         (d2 * e1.x - d1 * e2.x) / determinant)
            let weighted = gradient * (abs(determinant) * 0.5)
            gradients[i] += weighted; gradients[j] += weighted; gradients[k] += weighted
        }
        return try gradients.map { gradient in
            let length = (gradient.x * gradient.x + gradient.y * gradient.y).squareRoot()
            guard length.isFinite else { throw Failure.nonfinite }
            return length > 1e-9 ? -gradient / length : .zero
        }
    }
}
#endif
