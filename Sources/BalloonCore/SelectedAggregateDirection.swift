#if BALLOON_SELECTED_AGGREGATE_DIRECTION_EXPERIMENT && BALLOON_SELECTED_AGGREGATE_SWEEP_EXPERIMENT && BALLOON_DONUT_RUNTIME_CANDIDATE && BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_SIGNED_PREDICTOR && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
import Foundation
/// Numerical construction only; never grants owner or motion authority.
enum SelectedAggregateDirection {
    static var enabled=false
    static let maximumPairs=128,maximumRows=512,maximumDiscoveryTests=3_000_000
    struct Attempt {let result:SelectedAggregateSweep.Result?;let receipt:[String:Any]}
    struct Key:Hashable {let a:Int,b:Int,c:Int,d:Int}
    struct Feature {let pair:SoftBalloon.RestorationPair;let normal:Vector2;let graph:[Int];let rows:[SoftBalloon.RestorationRow]}
    static func attempt(start:SelectedAggregateSweep.State,full:SelectedAggregateSweep.State,
        baseline:SelectedAggregateSweep.Result,masses:[Double],next:[Int],domains:[OrientedBoundaryDomain],
        target:Double,remainingChecks:Int,endpoint:([Vector2])->Bool)->Attempt {
        var trace:[[String:Any]]=[],tests=0,features:[Key:Feature]=[:]
        func finish(_ status:String,_ result:SelectedAggregateSweep.Result?=nil)->Attempt {
            Attempt(result:result,receipt:["status":status,"baselinePartialFallback":result == nil,
                "baselineAlpha":baseline.alpha,"candidateAlpha":baseline.alpha*2,"retainedPairs":features.count,
                "discoveryTests":tests,"maximumDiscoveryTests":maximumDiscoveryTests,
                "maximumRetainedAndDiscoveredPairs":maximumPairs,"maximumRows":maximumRows,
                "remainingEndpointChecksAtEntry":remainingChecks,"maximumQPPivotsPerSolve":128,"trace":trace,
                "positionCorrectionChargedThroughHistory":true,"qIsNotAffineAfterRepair":result != nil])
        }
        guard baseline.alpha>0,baseline.alpha<1,target.isFinite,domains.count==3,remainingChecks>0,
              start.q.count==masses.count,next.count==masses.count else{return finish("not_applicable_or_no_budget")}
        let alpha=baseline.alpha*2
        func mix(_ a:[Vector2],_ b:[Vector2])->[Vector2]{alpha == 1 ? b:a.indices.map{a[$0]+(b[$0]-a[$0])*alpha}}
        let desired=SelectedAggregateSweep.State(q:mix(start.q,full.q),h:mix(start.h,full.h),v:mix(start.v,full.v))
        guard [desired.q,desired.h,desired.v].allSatisfy({$0.allSatisfy{$0.x.isFinite && $0.y.isFinite}}),
              let baseArea=try? domains[1].signedMeasure(in:baseline.state.q).area else{return finish("nonfinite_desired")}
        let baseResidual=abs(target-baseArea)
        var q=desired.q
        func sorted(_ keys:Set<Key>)->[Key]{keys.sorted{[$0.a,$0.b,$0.c,$0.d].lexicographicallyPrecedes([$1.a,$1.b,$1.c,$1.d])}}
        func discover(_ q:[Vector2])throws->Set<Key> {
            var found=Set<Key>()
            for domain in domains {for represented in [false,true] {
                let p=represented ? q.map{Vector2(x:Double(Float($0.x)),y:Double(Float($0.y)))}:q
                for i in domain.edges.indices {for j in domain.edges.indices where j>i {
                    let a=domain.edges[i],b=domain.edges[j]
                    if a.cycle==b.cycle && (a.a==b.b || a.b==b.a){continue}
                    guard tests<maximumDiscoveryTests else{throw SelectedAggregateSweep.Failure("discovery_budget")};tests+=1
                    if intersects(p[a.a],p[a.b],p[b.a],p[b.b],tolerance:PreparedApprovedHoleGeometry.lengthTolerance) {
                        let key=a.a<b.a ? Key(a:a.a,b:a.b,c:b.a,d:b.b):Key(a:b.a,b:b.b,c:a.a,d:a.b)
                        found.insert(key)
                        guard found.count<=maximumPairs else{throw SelectedAggregateSweep.Failure("discovered_pair_budget")}
                    }
                }}
            }}
            return found
        }
        func construct(_ k:Key)->Feature? {
            var graph=next;graph[k.a]=k.b;graph[k.c]=k.d
            var best:(SoftBalloon.RestorationPair,Vector2,Double,Double)?
            for (e,a,b) in [(k.a,k.c,k.d),(k.c,k.a,k.b)] {for sign in [-1.0,1.0] {
                let pair=SoftBalloon.RestorationPair(i:k.a,j:k.c,edge:e,a:a,b:b,sign:sign)
                guard let n=SoftBalloon.restorationFixedAxisNormal(pair,reference:start.q,successors:graph) else{continue}
                var lower=Double.infinity
                do {for v in [a,b] {for w in [e,graph[e]] {
                    let dx=try SoftBalloon.RestorationInterval(start.q[v].x)-SoftBalloon.RestorationInterval(start.q[w].x)
                    let dy=try SoftBalloon.RestorationInterval(start.q[v].y)-SoftBalloon.RestorationInterval(start.q[w].y)
                    let g=try dx*SoftBalloon.RestorationInterval(n.x)+dy*SoftBalloon.RestorationInterval(n.y);lower=min(lower,g.lo)
                }}}catch{continue}
                guard lower>0 else{continue};let score=lower/n.length
                if best==nil || score>best!.3 {best=(pair,n,lower,score)}
            }}
            guard let best,let rows=SoftBalloon.restorationFixedAxisRows(best.0,reference:start.q,anchor:desired.q,successors:graph) else{return nil}
            let protected=rows.map{SoftBalloon.RestorationRow(coefficients:$0.coefficients,rhs:($0.rhs+best.2).nextUp,name:$0.name)}
            guard protected.allSatisfy({$0.rhs.isFinite}) else{return nil}
            return Feature(pair:best.0,normal:best.1,graph:graph,rows:protected)
        }
        for pass in 0..<remainingChecks {
            let valid=endpoint(q)
            guard let area=try? domains[1].signedMeasure(in:q).area,area.isFinite else{return finish("nonfinite_area")}
            if valid {
                let sides=features.values.allSatisfy{SoftBalloon.restorationFixedAxisSeparates($0.pair,normal:$0.normal,from:start.q,to:q,successors:$0.graph)}
                guard sides else{return finish("retained_reference_side_failed")}
                guard abs(target-area)<baseResidual else{return finish("no_target_residual_improvement")}
                trace.append(["pass":pass,"endpointValid":true,"area":area,"targetResidual":target-area,"retainedSidesValid":true])
                let state=SelectedAggregateSweep.State(q:q,h:desired.h,v:desired.v)
                return finish("coupled_direction_static_feasible",SelectedAggregateSweep.Result(state:state,alpha:alpha,reason:"coupled_direction_static_feasible"))
            }
            do {
                let threats=try discover(q);var added=0
                for key in sorted(threats) where features[key]==nil {
                    guard features.count<maximumPairs,let feature=construct(key) else{return finish("unsupported_reference_feature_or_pair_budget")}
                    features[key]=feature;added+=1
                }
                guard added>0 else{return finish("no_new_supported_feature")}
                let rows=sorted(Set(features.keys)).flatMap{features[$0]!.rows}
                guard rows.count<=maximumRows else{return finish("row_budget")}
                let solved=SoftBalloon.solveRestorationQP(masses:masses,rows:rows)
                trace.append(["pass":pass,"endpointValid":false,"area":area,"targetResidual":target-area,
                    "threats":sorted(threats).map{[$0.a,$0.b,$0.c,$0.d]},"addedPairs":added,"rows":rows.count,"QPReason":solved.reason,"QPPivots":solved.pivots])
                guard let delta=solved.delta else{return finish("QP_refused_"+solved.reason)}
                q=desired.q.indices.map{desired.q[$0]+delta[$0]}
                guard q.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else{return finish("nonfinite_QP_candidate")}
            }catch{return finish("discovery_refused_"+String(reflecting:error))}
        }
        return finish("shared_endpoint_budget_exhausted_unchecked_last_proposal")
    }
    private static func onSegment(_ p: Vector2, _ a: Vector2, _ b: Vector2, tolerance: Double) -> Bool {
        let edge = b - a
        if edge.length == 0 { return (p - a).length <= tolerance }
        return abs(edge.cross(p - a)) <= tolerance * edge.length &&
            p.x >= min(a.x, b.x) - tolerance && p.x <= max(a.x, b.x) + tolerance &&
            p.y >= min(a.y, b.y) - tolerance && p.y <= max(a.y, b.y) + tolerance
    }
    private static func intersects(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2, tolerance: Double) -> Bool {
        if onSegment(a, c, d, tolerance: tolerance) || onSegment(b, c, d, tolerance: tolerance) ||
           onSegment(c, a, b, tolerance: tolerance) || onSegment(d, a, b, tolerance: tolerance) { return true }
        let ab = b - a, cd = d - c
        let c1 = ab.cross(c - a), c2 = ab.cross(d - a), c3 = cd.cross(a - c), c4 = cd.cross(b - c)
        return ((c1 < 0 && c2 > 0) || (c1 > 0 && c2 < 0)) &&
               ((c3 < 0 && c4 > 0) || (c3 > 0 && c4 < 0))
    }
}
#endif
