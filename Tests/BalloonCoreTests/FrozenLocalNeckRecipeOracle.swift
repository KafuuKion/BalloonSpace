import Foundation
@testable import BalloonCore
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
// Frozen source arithmetic oracle from recipe8a25650b; no production routing.
struct FrozenLocalNeckRecipeOracle {
    typealias Failure = LocalNeckMaterialRecipe.Failure
    let asset: BalloonMeshAsset
    let identity: String
    let rightJoin: Int
    let leftJoin: Int
    init(_ recipe: LocalNeckMaterialRecipe) { asset = recipe.asset; identity = recipe.identity; rightJoin = recipe.rightJoin; leftJoin = recipe.leftJoin }
    struct Prepared {
        let identity: String
        let rest: [Double]
        let originalRest: [Double]
        let standardLengths: [Double]
        let localEdges: [Int]
    }

    /// Prepares exact edge ownership BEFORE installing it into the fresh object.
    /// 50 µm is an absolute reserve at the sole admitted 1× size; no scale policy
    /// or non-default material-law calibration is implied.
    func prepareForInstallation(_ balloon: SoftBalloon) throws -> Prepared {
        let n = asset.vertexCount
        guard balloon.law == .calibrated, balloon.vertexCount == n,
              balloon.latexMass == PhysicsConstants.latexMass,
              balloon.loopRanges.count == 1,
              balloon.keyframeSet?.standard == asset.keyframes.standard,
              balloon.regions.count == 2, balloon.regions[0].name == "body",
              balloon.regions[0].lambdaStd == BalloonCalibration.lambdaStd,
              balloon.regions[0].thicknessScale == 1,
              balloon.regions[1].name == "nozzle" else { throw Failure.ownerMismatch }
        let local = Array(2..<rightJoin) + Array((n - 1 - leftJoin)..<(n - 3))
        let standard = (0..<n).map { asset.keyframes.standard[$0].distance(to: asset.keyframes.standard[($0 + 1) % n]) }
        var rest = balloon.restEdgeLengths
        let capLambda = 0.999 * balloon.law.lambdaMax
        for edge in local {
            let next = (edge + 1) % n
            let d = asset.keyframes.deflated[edge].distance(to: asset.keyframes.deflated[next])
            let x = asset.keyframes.max[edge].distance(to: asset.keyframes.max[next])
            let old = rest[edge]
            // Edge midpoint in material-row coordinates, traversed root→body on
            // each side. Row22 is shoulder start, join is retained-body boundary.
            let right = edge < rightJoin
            let row = right ? Double(edge) + 0.5 : Double(n) - 1.5 - Double(edge)
            let join = Double(right ? rightJoin : leftJoin)
            let t = min(max((row - 22) / (join - 22), 0), 1)
            let smooth = t * t * (3 - 2 * t)
            let seed = min(d * (1 - smooth) + old * smooth, standard[edge])
            // Geometry reaches Float-backed render/snapshot paths. Envelope both
            // representations so rounding does not consume the stated reserve.
            func floatLength(_ frame: [Vector2]) -> Double {
                let a = Vector2(x: Double(Float(frame[edge].x)), y: Double(Float(frame[edge].y)))
                let b = Vector2(x: Double(Float(frame[next].x)), y: Double(Float(frame[next].y)))
                return a.distance(to: b)
            }
            let endpoint = max(max(d, max(standard[edge], x)),
                max(floatLength(asset.keyframes.deflated), max(floatLength(asset.keyframes.standard), floatLength(asset.keyframes.max))))
            let floor = max(endpoint / (0.95 * capLambda), (endpoint + 0.00005) / capLambda)
            // Tiny outward numeric guard, not a cap relaxation. Endpoint reserve
            // is rechecked below rather than assumed from rounded coordinates.
            let selected = max(seed, floor * (1 + 1e-12))
            guard selected.isFinite, selected > 0, selected <= 1.30 * max(d, old),
                  selected <= standard[edge], standard[edge] > 0, x > 0 else { throw Failure.invalidReference }
            let cap = capLambda * selected
            guard cap - endpoint >= max(0.00005, 0.05 * cap) else { throw Failure.reserveFailure }
            rest[edge] = selected
        }
        return Prepared(identity: identity, rest: rest, originalRest: balloon.restEdgeLengths,
                        standardLengths: standard, localEdges: local)
    }

}
#endif
