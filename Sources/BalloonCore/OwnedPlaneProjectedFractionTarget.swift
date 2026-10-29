#if BALLOON_DONUT_PRODUCT_PREPARATION
/// Immutable value classification of ONE successful existing plane construction.
/// This is not plane/endpoint/motion certification or invocation authority.
struct OwnedPlaneProjectedFractionTarget {
    enum Kind:String { case originalStationary="original_stationary", constrainedStationary="constrained_stationary", moving="moving" }
    enum Failure:String,Error,CustomStringConvertible {
        case input="input_or_capacity", support="changed_support_mismatch", nonfinite="nonfinite_movement"
        var description:String {rawValue}
    }
    let raw:[Vector2]
    let target:[Vector2]
    let changedSupport:Set<Int>
    let chargedPlaneChecks:Int
    let kind:Kind
    let rawRequestDisplacement:Double
    let projectionDisplacement:Double
    let constructionDisplacement:Double

    init(epoch:[Vector2],raw:[Vector2],construction:SoftBalloon.OwnedRecoveryPlaneConstruction) throws {
        let n=epoch.count,target=construction.pose
        guard (3...256).contains(n),raw.count==n,target.count==n,
              epoch.allSatisfy(HoleGeometryKernel.finite),raw.allSatisfy(HoleGeometryKernel.finite),target.allSatisfy(HoleGeometryKernel.finite),
              construction.changedSupport.count<=n,construction.changedSupport.allSatisfy({raw.indices.contains($0)}),
              construction.chargedPlaneChecks>=0,
              construction.chargedPlaneChecks<=SoftBalloon.RestorationWorkBudget.ownedRecoveryPlaneCheckLimit else {throw Failure.input}
        let changed=Set(raw.indices.filter{raw[$0] != target[$0]})
        guard changed==construction.changedSupport,construction.projectedVertexCount==changed.count,
              raw.indices.allSatisfy({changed.contains($0) ||
                (raw[$0].x.bitPattern==target[$0].x.bitPattern && raw[$0].y.bitPattern==target[$0].y.bitPattern)}) else {throw Failure.support}
        func maximum(_ a:[Vector2],_ b:[Vector2]) throws -> Double {
            var value=0.0
            for i in a.indices {
                let d=a[i]-b[i],length=d.length
                guard HoleGeometryKernel.finite(d),length.isFinite else {throw Failure.nonfinite}
                value=Swift.max(value,length)
            }
            return value
        }
        rawRequestDisplacement=try maximum(raw,epoch)
        projectionDisplacement=try maximum(target,raw)
        constructionDisplacement=try maximum(target,epoch)
        if raw==epoch {kind = .originalStationary}
        else if target==epoch {
            guard !changed.isEmpty else {throw Failure.support}
            kind = .constrainedStationary
        } else {kind = .moving}
        self.raw=raw;self.target=target;changedSupport=changed;chargedPlaneChecks=construction.chargedPlaneChecks
    }
}
#endif
