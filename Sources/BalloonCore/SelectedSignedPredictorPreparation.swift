#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_SIGNED_PREDICTOR
#if BALLOON_SELECTED_HOLE_SIGNED_PREDICTOR
import Foundation

/// Default-off numerical orientation constraint. Explicitly dissipative.
/// Pure scratch construction; never an owner/geometry acceptance certificate.
enum SelectedSignedPredictorPreparation {
    typealias I = SoftBalloon.RestorationInterval
    struct Failure: Error { let reason: String; init(_ reason: String) { self.reason = reason } }
    struct CycleReceipt {
        let cycle: [Int]
        let alpha: Double
        let energyChange: I
        let linearError: [I]
        let worldAngularError: I
        let linearTolerance: Double
        let worldAngularTolerance: Double
    }
    struct Result {
        let points: [Vector2]
        let correctionUpperBounds: [Double]
        let receipts: [CycleReceipt]
        var changed: Bool { !receipts.isEmpty }
    }
    static func sameBits(_ a: [Vector2], _ b: [Vector2]) -> Bool {
        a.count == b.count && zip(a,b).allSatisfy {
            $0.x.bitPattern == $1.x.bitPattern && $0.y.bitPattern == $1.y.bitPattern
        }
    }
    static func finite(_ p: Vector2) -> Bool { p.x.isFinite && p.y.isFinite }
    static func area(_ p: [Vector2], _ cycle: [Int]) throws -> I {
        var result = I.zero
        for k in cycle.indices {
            let a = p[cycle[k]], b = p[cycle[(k+1)%cycle.count]]
            result = try result + (I(a.x)*I(b.y)-I(a.y)*I(b.x))*I(0.5)
        }
        return result
    }
    static func squaredDistance(_ a: Vector2, _ b: Vector2) throws -> I {
        let x = try I(a.x)-I(b.x), y = try I(a.y)-I(b.y)
        return try x*x+y*y
    }
    static func distanceUpper(_ a: Vector2, _ b: Vector2) throws -> Double {
        if a.x.bitPattern == b.x.bitPattern && a.y.bitPattern == b.y.bitPattern { return 0 }
        let squared = try squaredDistance(a,b)
        guard squared.hi >= 0 else { throw Failure("distance_unresolved") }
        let upper = SoftBalloon.restorationRoundedSquareRoot(squared.hi).nextUp
        guard upper.isFinite else { throw Failure("distance_overflow") }
        return upper
    }
    static func domain(_ p: [Vector2], _ cycles: [[Int]], edges: [(Int,Int)]? = nil) throws -> Bool {
        let actualEdges = edges ?? cycles.flatMap { c in c.indices.map { (c[$0],c[($0+1)%c.count]) } }
        var total = I.zero
        for (index,cycle) in cycles.enumerated() {
            let a = try area(p,cycle)
            guard index == 0 ? a.lo > 0 : a.hi < 0 else { return false }
            total = try total+a
        }
        for (i,j) in actualEdges {
            guard p.indices.contains(i),p.indices.contains(j),
                  try squaredDistance(p[i],p[j]).lo > 0 else { return false }
        }
        return total.lo > 0
    }
    /// Bernstein proof on represented rigid-base->chosen scratch segment only.
    /// This is not continuous physical topology coverage for start->final.
    static func signedSearchSegment(_ base: [Vector2], _ chosen: [Vector2], _ cycle: [Int]) throws -> Bool {
        let c0 = try area(base,cycle), end = try area(chosen,cycle)
        var quadratic = I.zero
        for k in cycle.indices {
            let i=cycle[k], j=cycle[(k+1)%cycle.count]
            let ax=try I(chosen[i].x)-I(base[i].x), ay=try I(chosen[i].y)-I(base[i].y)
            let bx=try I(chosen[j].x)-I(base[j].x), by=try I(chosen[j].y)-I(base[j].y)
            quadratic = try quadratic+(ax*by-ay*bx)*I(0.5)
        }
        let linear=try end-c0-quadratic
        var stack:[(I,I,I,Int)] = [(c0,try c0+linear*I(0.5),end,0)]
        var nodes=0
        while let (a,b,c,depth)=stack.popLast() {
            nodes += 1
            guard nodes <= 1024 else { return false }
            if a.hi < 0 && b.hi < 0 && c.hi < 0 { continue }
            guard a.hi < 0, c.hi < 0, depth < 16 else { return false }
            let ab=try (a+b)*I(0.5), bc=try (b+c)*I(0.5), mid=try (ab+bc)*I(0.5)
            stack.append((mid,bc,c,depth+1)); stack.append((a,ab,mid,depth+1))
        }
        return true
    }
    static func prepare(start:[Vector2], raw:[Vector2], velocities:[Vector2], masses:[Double],
                        dt:Double, cycles:[[Int]], edges:[(Int,Int)]? = nil) throws -> Result {
        let n=start.count
        guard SoftBalloon.restorationFloatingPointSupported(), (3...2048).contains(n),
              raw.count==n, velocities.count==n, masses.count==n, dt.isFinite,dt>0,
              [start,raw,velocities].allSatisfy({$0.allSatisfy(finite)}),
              masses.allSatisfy({$0.isFinite && $0>0}), (1...32).contains(cycles.count),
              cycles.allSatisfy({(3...n).contains($0.count)}),
              Set(cycles.flatMap{$0}).count==cycles.flatMap{$0}.count,
              cycles.flatMap({$0}).allSatisfy({(0..<n).contains($0)}) else { throw Failure("input") }
        let actualEdges = edges ?? cycles.flatMap { c in c.indices.map { (c[$0],c[($0+1)%c.count]) } }
        guard (1...n).contains(actualEdges.count),actualEdges.allSatisfy({(0..<n).contains($0.0) && (0..<n).contains($0.1) && $0.0 != $0.1}),
              Set(actualEdges.map{$0.0*n+$0.1}).count==actualEdges.count else { throw Failure("material_edges") }
        guard try domain(start,cycles,edges:actualEdges) else { throw Failure("accepted_start_domain") }
        let expected=start.indices.map { start[$0]+velocities[$0]*dt }
        guard sameBits(expected,raw) else { throw Failure("raw_prediction_binding") }
        let identity=Result(points:raw,correctionUpperBounds:Array(repeating:0,count:n),receipts:[])
        if try domain(raw,cycles,edges:actualEdges) { return identity }
        let areas=try cycles.map { try area(raw,$0) }
        var net=I.zero
        for a in areas { net=try net+a }
        guard areas[0].lo>0,net.lo>0 else { throw Failure("unsupported_outer_or_net_loss") }
        let bad=cycles.indices.dropFirst().filter { areas[$0].hi>=0 }
        guard !bad.isEmpty else { throw Failure("non_winding_domain_failure") }
        var points=raw, receipts=[CycleReceipt]()
        for ci in bad {
            let ids=cycles[ci], origin=start[ids[0]]
            var mass=0.0, center=Vector2.zero, translation=Vector2.zero
            for i in ids { mass += masses[i]; center += (start[i]-origin)*masses[i]; translation += velocities[i]*masses[i] }
            guard mass.isFinite,mass>0,finite(center),finite(translation) else { throw Failure("mass_sum") }
            center *= 1/mass; translation *= 1/mass
            let radii=ids.map { start[$0]-origin-center }
            var inertia=0.0,angular=0.0
            for (k,i) in ids.enumerated() {
                inertia += masses[i]*radii[k].lengthSquared
                angular += masses[i]*radii[k].cross(velocities[i]-translation)
            }
            guard inertia.isFinite,inertia>0,angular.isFinite else { throw Failure("inertia") }
            let omega=angular/inertia
            guard omega.isFinite else { throw Failure("angular") }
            let rigid=radii.map { translation+Vector2(x:-omega*$0.y,y:omega*$0.x) }
            let deformation=ids.enumerated().map { velocities[$0.element]-rigid[$0.offset] }
            func trial(_ alpha:Double) throws -> [Vector2] {
                var q=points
                for (k,i) in ids.enumerated() { q[i]=start[i]+(rigid[k]+deformation[k]*alpha)*dt }
                guard q.allSatisfy(finite) else { throw Failure("trial_arithmetic") }
                return q
            }
            let base=try trial(0)
            guard try area(base,ids).hi<0 else { throw Failure("rigid_base") }
            var lo=0.0,hi=1.0
            for _ in 0..<48 {
                let mid=(lo+hi)*0.5
                if try area(trial(mid),ids).hi<0 { lo=mid } else { hi=mid }
            }
            let alpha=lo*(63.0/64.0), candidate=try trial(alpha)
            guard alpha>0,try area(candidate,ids).hi<0,
                  try signedSearchSegment(base,candidate,ids) else { throw Failure("signed_search") }
            var px=I.zero,py=I.zero,L=I.zero,energy=I.zero,scale=I.zero
            var positionScale=0.0
            for i in ids {
                let before=velocities[i], after=(candidate[i]-start[i])*(1/dt)
                guard finite(after) else { throw Failure("effective_velocity") }
                let m=try I(masses[i]),dx=try I(after.x)-I(before.x),dy=try I(after.y)-I(before.y)
                px=try px+m*dx; py=try py+m*dy
                // Actual predictor positions, world origin; not only the split frame.
                let newL=try I(candidate[i].x)*I(after.y)-I(candidate[i].y)*I(after.x)
                let oldL=try I(raw[i].x)*I(before.y)-I(raw[i].y)*I(before.x)
                L=try L+m*(newL-oldL)
                energy=try energy+m*(dx*(I(after.x)+I(before.x))+dy*(I(after.y)+I(before.y)))*I(0.5)
                scale=try scale+m*(I(abs(after.x))+I(abs(after.y))+I(abs(before.x))+I(abs(before.y)))
                for p in [start[i],raw[i],candidate[i]] { positionScale=max(positionScale,max(abs(p.x),abs(p.y))) }
            }
            // Explicit acceptance policy, not a derived roundoff theorem.
            let gamma=Double(1024*ids.count)*Double.ulpOfOne
            let linearTolerance=try (I(gamma)*scale).hi
            let angularTolerance=try (I(gamma)*scale*I(max(positionScale,Double.ulpOfOne))).hi
            guard linearTolerance.isFinite,angularTolerance.isFinite,
                  max(abs(px.lo),abs(px.hi))<=linearTolerance,
                  max(abs(py.lo),abs(py.hi))<=linearTolerance,
                  max(abs(L.lo),abs(L.hi))<=angularTolerance,energy.hi<=0 else { throw Failure("momentum_energy") }
            receipts.append(CycleReceipt(cycle:ids,alpha:alpha,energyChange:energy,linearError:[px,py],
                worldAngularError:L,linearTolerance:linearTolerance,worldAngularTolerance:angularTolerance))
            points=candidate
        }
        guard try domain(points,cycles,edges:actualEdges) else { throw Failure("final_measurement_domain") }
        let changed=Set(receipts.flatMap{$0.cycle})
        for i in 0..<n where !changed.contains(i) {
            guard sameBits([points[i]],[raw[i]]) else { throw Failure("outside_cycle_mutation") }
        }
        let distances=try (0..<n).map { try distanceUpper(raw[$0],points[$0]) }
        return Result(points:points,correctionUpperBounds:distances,receipts:receipts)
    }
#if BALLOON_SELECTED_TOPOLOGY_PREDICTOR_EXPERIMENT
    /// A full-dt constrained predictor. Only deformation velocity is damped;
    /// the existing raw velocities, forces, target and owner are not rewritten.
    /// The caller retains the original predictor receipt and terminal accounting.
    // Candidate construction only. Original caps and interval certificates remain
    // the authority; no projected coordinate can be installed by this helper.
    private static func projectMaterialMomentumEnergy(start:[Vector2],raw:[Vector2],desired:[Vector2],
        masses:[Double],caps:[Double],next:[Int]) throws -> [Vector2] {
        let n=start.count,ids=Array(start.indices),origin=start[0]
        var total=0.0,center=Vector2.zero
        for i in ids {total+=masses[i];center+=(start[i]-origin)*masses[i]}
        guard total.isFinite,total>0 else {throw Failure("projection_mass")}
        center*=1/total
        let radii=ids.map{start[$0]-origin-center}
        var inertia=0.0,targetP=Vector2.zero,targetL=0.0,targetEnergy=0.0
        for i in ids {
            let d=raw[i]-start[i]
            inertia+=masses[i]*radii[i].lengthSquared
            targetP+=d*masses[i];targetL+=masses[i]*radii[i].cross(d)
            targetEnergy+=masses[i]*d.lengthSquared
        }
        guard inertia.isFinite,inertia>0,finite(targetP),targetL.isFinite,targetEnergy.isFinite,targetEnergy>0 else {throw Failure("projection_moments")}
        var q=desired,edgeA=Array(repeating:Vector2.zero,count:n),edgeB=edgeA,affine=edgeA,energyCorrection=edgeA
        for _ in 0..<128 {
            for i in ids {
                let j=next[i],x=q[i]+edgeA[i],y=q[j]+edgeB[i],d=x-y,length=d.length
                // Inward construction guard for coordinate roundoff; the final
                // interval test below still uses the unmodified physical cap.
                let coordinateScale=max(max(abs(x.x),abs(x.y)),max(abs(y.x),abs(y.y)))
                let radius=caps[i]-64*coordinateScale.ulp
                guard radius.isFinite,radius>0,length.isFinite else {throw Failure("projection_disk")}
                var a=x,b=y
                if length>radius {
                    let delta=d*(1-radius/length),sum=masses[i]+masses[j]
                    a=x-delta*(masses[j]/sum);b=y+delta*(masses[i]/sum)
                }
                edgeA[i]=x-a;edgeB[i]=y-b;q[i]=a;q[j]=b
            }
            let x=ids.map{q[$0]+affine[$0]}
            var P=Vector2.zero,L=0.0
            for i in ids {let d=x[i]-start[i];P+=d*masses[i];L+=masses[i]*radii[i].cross(d)}
            let dp=(P-targetP)*(1/total),dl=(L-targetL)/inertia
            for i in ids {
                let y=x[i]-dp+Vector2(x:dl*radii[i].y,y:-dl*radii[i].x)
                affine[i]=x[i]-y;q[i]=y
            }
            let e=ids.map{q[$0]+energyCorrection[$0]}
            var E=0.0
            for i in ids {E+=masses[i]*(e[i]-start[i]).lengthSquared}
            guard E.isFinite,E>=0 else {throw Failure("projection_energy")}
            let scale=E>targetEnergy ? sqrt(targetEnergy/E):1
            for i in ids {
                let y=start[i]+(e[i]-start[i])*scale
                energyCorrection[i]=e[i]-y;q[i]=y
            }
            guard q.allSatisfy(finite) else {throw Failure("projection_nonfinite")}
        }
        return q
    }
    static func strictMaterialFeasible(_ points:[Vector2],next:[Int],caps:[Double]) throws -> Bool {
        guard points.count==next.count,points.count==caps.count,
              next.allSatisfy({points.indices.contains($0)}),points.allSatisfy(finite),
              caps.allSatisfy({$0.isFinite && $0>0}) else {return false}
        for i in points.indices {if try squaredDistance(points[i],points[next[i]]).hi > (I(caps[i])*I(caps[i])).lo {return false}}
        return true
    }

    static func prepareTopology(start:[Vector2],raw:[Vector2],velocities:[Vector2],masses:[Double],
        dt:Double,cycles:[[Int]],edges:[(Int,Int)],caps:[Double],next:[Int],desired:[Vector2]? = nil,
        certify:([Vector2])->Bool) throws -> Result {
        let n=start.count,ids=Array(start.indices),target=desired ?? raw
        guard target.count==n,target.allSatisfy(finite) else {throw Failure("projection_target")}
        guard SoftBalloon.restorationFloatingPointSupported(),(3...512).contains(n),raw.count==n,
              velocities.count==n,masses.count==n,caps.count==n,next.count==n,
              dt.isFinite,dt>0,masses.allSatisfy({$0.isFinite && $0>0}),
              caps.allSatisfy({$0.isFinite && $0>0}),next.allSatisfy({(0..<n).contains($0)}),
              [start,raw,velocities].allSatisfy({$0.allSatisfy(finite)}),
              sameBits(start.indices.map{start[$0]+velocities[$0]*dt},raw),
              (1...32).contains(cycles.count),cycles.allSatisfy({(3...n).contains($0.count)}),
              cycles.flatMap({$0}).allSatisfy({(0..<n).contains($0)}),
              Set(cycles.flatMap{$0}).count==cycles.flatMap{$0}.count,
              (1...n).contains(edges.count),edges.allSatisfy({(0..<n).contains($0.0) && (0..<n).contains($0.1) && $0.0 != $0.1}),
              Set(edges.map{$0.0*n+$0.1}).count==edges.count,
              try domain(start,cycles,edges:edges) else {throw Failure("topology_input_or_epoch")}
        let origin=start[0]
        var mass=0.0,center=Vector2.zero,translation=Vector2.zero
        for i in ids {mass+=masses[i];center+=(start[i]-origin)*masses[i];translation+=velocities[i]*masses[i]}
        guard mass.isFinite,mass>0,finite(center),finite(translation) else {throw Failure("topology_mass")}
        center*=1/mass;translation*=1/mass
        let radii=ids.map{start[$0]-origin-center}
        var inertia=0.0,angular=0.0
        for i in ids {inertia+=masses[i]*radii[i].lengthSquared;angular+=masses[i]*radii[i].cross(velocities[i]-translation)}
        guard inertia.isFinite,inertia>0,angular.isFinite else {throw Failure("topology_inertia")}
        let omega=angular/inertia
        guard omega.isFinite else {throw Failure("topology_angular")}
        let rigid=radii.map{translation+Vector2(x:-omega*$0.y,y:omega*$0.x)}
        let targetVelocity=Self.sameBits(target,raw) ? velocities:ids.map{(target[$0]-start[$0])*(1/dt)}
        let deformation=ids.map{targetVelocity[$0]-rigid[$0]}
        var alpha=1.0
        // Existing 14-call canonical budget is owned by the caller. The raw
        // and stationary epoch calls leave at most12 bounded trial calls.
        for _ in 0..<12 {
            let desiredCandidate=ids.map{start[$0]+(rigid[$0]+deformation[$0]*alpha)*dt}
            let candidate=try projectMaterialMomentumEnergy(start:start,raw:raw,desired:desiredCandidate,masses:masses,caps:caps,next:next)
            defer {alpha*=0.5}
            guard candidate.allSatisfy(finite),try domain(candidate,cycles,edges:edges) else {continue}
            var material=true
            for i in ids {if try squaredDistance(candidate[i],candidate[next[i]]).hi > (I(caps[i])*I(caps[i])).lo {material=false;break}}
            if !material {continue}
            var px=I.zero,py=I.zero,L=I.zero,energy=I.zero,scale=I.zero
            var positionScale=0.0
            for i in ids {
                let before=velocities[i],after=(candidate[i]-start[i])*(1/dt)
                guard finite(after) else {throw Failure("topology_effective_velocity")}
                let m=try I(masses[i]),dx=try I(after.x)-I(before.x),dy=try I(after.y)-I(before.y)
                px=try px+m*dx;py=try py+m*dy
                let newL=try I(candidate[i].x)*I(after.y)-I(candidate[i].y)*I(after.x)
                let oldL=try I(raw[i].x)*I(before.y)-I(raw[i].y)*I(before.x)
                L=try L+m*(newL-oldL)
                energy=try energy+m*(dx*(I(after.x)+I(before.x))+dy*(I(after.y)+I(before.y)))*I(0.5)
                scale=try scale+m*(I(abs(after.x))+I(abs(after.y))+I(abs(before.x))+I(abs(before.y)))
                for p in [start[i],raw[i],candidate[i]] {positionScale=max(positionScale,max(abs(p.x),abs(p.y)))}
            }
            let gamma=Double(1024*n)*Double.ulpOfOne
            let linearTolerance=try (I(gamma)*scale).hi
            let angularTolerance=try (I(gamma)*scale*I(max(positionScale,Double.ulpOfOne))).hi
            guard linearTolerance.isFinite,angularTolerance.isFinite,
                  max(abs(px.lo),abs(px.hi))<=linearTolerance,max(abs(py.lo),abs(py.hi))<=linearTolerance,
                  max(abs(L.lo),abs(L.hi))<=angularTolerance,energy.hi<=0 else {continue}
            guard certify(candidate) else {continue}
            let receipt=CycleReceipt(cycle:ids,alpha:alpha,energyChange:energy,linearError:[px,py],
                worldAngularError:L,linearTolerance:linearTolerance,worldAngularTolerance:angularTolerance)
            return Result(points:candidate,correctionUpperBounds:try ids.map{try distanceUpper(raw[$0],candidate[$0])},receipts:[receipt])
        }
        throw Failure("topology_no_positive_certified_step")
    }
#endif

    static func terminalBudget(_ result:Result, entry:[Vector2], final:[Vector2], limit:Double) throws -> Bool {
        guard !limit.isNaN,limit>0,entry.count==final.count,entry.count==result.correctionUpperBounds.count else { return false }
        for i in entry.indices {
            let charge=result.correctionUpperBounds[i]
            guard charge.isFinite,charge>=0 else { return false }
            let total=try I(charge)+I(distanceUpper(entry[i],final[i]))
            guard total.hi<=limit else { return false }
        }
        return true
    }
    static func incidentCaps(_ result:Result, raw:[Vector2], final:[Vector2], next:[Int], caps:[Double]) throws -> Bool {
        let n=raw.count,affected=Set(result.receipts.flatMap{$0.cycle})
        guard final.count==n,next.count==n,caps.count==n,next.allSatisfy({(0..<n).contains($0)}) else { return false }
        for i in 0..<n where affected.contains(i) || affected.contains(next[i]) {
            let j=next[i]
            guard caps[i].isFinite,caps[i]>0 else { return false }
            if sameBits([raw[i],raw[j]],[final[i],final[j]]) { continue }
            let original=try squaredDistance(raw[i],raw[j]), candidate=try squaredDistance(final[i],final[j])
            let cap=try I(caps[i])*I(caps[i])
            guard candidate.hi<=max(cap.lo,original.lo) else { return false }
        }
        return true
    }
}
#endif

#endif
