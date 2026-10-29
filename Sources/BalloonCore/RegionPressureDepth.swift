import Foundation
#if BALLOON_DONUT_PRODUCT_PREPARATION
extension Region {
    func refreshPressureDepthVolume(points: [Vector2]) throws {
        guard let field = pressureDepthField, field.signedDepth != 0 else {
            pressureDepthDisplacedVolume = 0
            return
        }
        guard liquidVolume == 0, moles > 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
        let ids = boundaryDomain?.cycles ?? [vertexIDs]
        guard ids.flatMap({$0}).allSatisfy({points.indices.contains($0)}) else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        let loops = ids.map { cycle in cycle.map { SIMD2<Double>(points[$0].x, points[$0].y) } }
        let displaced = try field.displacedVolume(orientedLoops: loops)
        let measuredArea = signedBoundaryArea(in: points)
        let baseVolume = unpressedVolume(area: measuredArea)
        guard baseVolume-displaced > 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
        pressureDepthDisplacedVolume = displaced
    }
}
#endif
