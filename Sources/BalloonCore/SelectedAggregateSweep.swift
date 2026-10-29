#if BALLOON_SELECTED_AGGREGATE_SWEEP_EXPERIMENT && BALLOON_DONUT_RUNTIME_CANDIDATE && BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_SIGNED_PREDICTOR && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
import Foundation
/// Numerical proposal selector only; never creates physical admission authority.
final class SelectedAggregateSweep {
    static let maximumEndpointChecks=14
    static let maximumDomainChecks=84
    struct Failure:Error {let reason:String;init(_ reason:String){self.reason=reason}}
    struct State {let q:[Vector2];let h:[Vector2];let v:[Vector2]}
    struct Result {let state:State;let alpha:Double;let reason:String}
    let start:State
    let next:[Int]
    let caps:[Double]
    let domains:[OrientedBoundaryDomain]
    private(set) var endpointChecks=0
    private(set) var domainChecks=0
    private(set) var consumed=false
    init(start:State,next:[Int],caps:[Double],domains:[OrientedBoundaryDomain]) throws {
        self.start=start;self.next=next;self.caps=caps;self.domains=domains
        let n=start.q.count
        guard (3...512).contains(n),next.count==n,caps.count==n,domains.count==3,
              next.allSatisfy({$0>=0 && $0<n}),caps.allSatisfy({$0.isFinite && $0>0}),finite(start) else {throw Failure("invalid_checkpoint_input")}
        guard feasible(start.q) else {throw Failure("checkpoint_infeasible")}
    }
    private func finite(_ s:State)->Bool {
        s.q.count==start.q.count && s.h.count==start.q.count && s.v.count==start.q.count
          && [s.q,s.h,s.v].allSatisfy{$0.allSatisfy{$0.x.isFinite && $0.y.isFinite}}
    }
    private func feasible(_ q:[Vector2])->Bool {
        guard endpointChecks<Self.maximumEndpointChecks else{return false};endpointChecks+=1
        guard q.allSatisfy({$0.x.isFinite && $0.y.isFinite && abs($0.x)<=65536 && abs($0.y)<=65536}),
              (try? SelectedSignedPredictorPreparation.strictMaterialFeasible(q,next:next,caps:caps)) == true else{return false}
        let fp=q.map{Vector2(x:Double(Float($0.x)),y:Double(Float($0.y)))}
        do {for p in [q,fp] {for domain in domains {
            guard domainChecks<Self.maximumDomainChecks else{return false};domainChecks+=1
            try domain.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
        }};return true} catch{return false}
    }
#if BALLOON_SELECTED_AGGREGATE_DIRECTION_EXPERIMENT && BALLOON_SELECTED_AGGREGATE_SWEEP_EXPERIMENT && BALLOON_DONUT_RUNTIME_CANDIDATE && BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_SIGNED_PREDICTOR && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
    var remainingDirectionEndpointChecks:Int { Self.maximumEndpointChecks-endpointChecks }
    func directionEndpoint(_ q:[Vector2])->Bool { feasible(q) }
#endif
    func select(full:State)throws->Result {
        guard !consumed else{throw Failure("ledger_reused")};consumed=true
        guard finite(full) else{throw Failure("nonfinite_full_state")}
        if feasible(full.q){return Result(state:full,alpha:1,reason:"full_feasible")}
        var alpha=1.0
        for _ in 0..<12 {
            alpha*=0.5
            func mix(_ a:[Vector2],_ b:[Vector2])->[Vector2]{a.indices.map{a[$0]+(b[$0]-a[$0])*alpha}}
            let s=State(q:mix(start.q,full.q),h:mix(start.h,full.h),v:mix(start.v,full.v))
            guard finite(s) else{throw Failure("nonfinite_partial_state")}
            if feasible(s.q) {
                guard !SelectedSignedPredictorPreparation.sameBits(s.q,start.q) else {throw Failure("no_representable_progress")}
                return Result(state:s,alpha:alpha,reason:"positive_partial_feasible")
            }
        }
        throw Failure("no_positive_feasible_step")
    }
}
#endif
