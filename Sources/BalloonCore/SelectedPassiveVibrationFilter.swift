#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Pure selected-reference filter. No position, history, gas or owner writes.
/// Owner calls only at the existing end-filter seam after velocity retention.
enum SelectedPassiveVibrationFilter {
    static let cycleVersion = "selected-passive-signed-area-cycles/1"
    static let version = "selected-passive-vibration-area-rate-v1"
    static let instantaneousVersion = "selected-instantaneous-empty-deformation-v1"
    enum Failure: Error { case invalidInput, arithmeticUnresolved }
    struct Bounds { let lower: Double; let upper: Double }
    struct Receipt {
        let reason: String
        let alpha: Double
        let attempts: Int
        let energyEvaluated: Bool
        let energyBefore: Bounds
        let energyAfter: Bounds
        let linearError: [Bounds]
        let angularError: Bounds
        let linearBudget: Double
        let angularBudget: Double
        let protectedAreaCount: Int
    }
    struct Result { let velocities: [Vector2]; let memory: [Vector2]; let receipt: Receipt }

    /// Outward operations enclose exact real operations on represented inputs.
    /// Zero identities avoid spurious subnormal intervals where exact equality is known.
    private struct I {
        var lo: Double; var hi: Double
        init(_ x: Double) { lo=x; hi=x }
        init(_ l: Double, _ h: Double) { lo=l; hi=h }
        var valid: Bool { lo.isFinite && hi.isFinite && lo <= hi }
        var zero: Bool { lo == 0 && hi == 0 }
        var bounds: Bounds { Bounds(lower:lo,upper:hi) }
        static func + (a:I,b:I)->I {
            guard a.valid,b.valid else { return I(-.infinity,.infinity) }
            if a.zero { return b }; if b.zero { return a }
            return I((a.lo+b.lo).nextDown,(a.hi+b.hi).nextUp)
        }
        static prefix func - (a:I)->I { I(-a.hi,-a.lo) }
        static func - (a:I,b:I)->I { a + (-b) }
        static func * (a:I,b:I)->I {
            guard a.valid,b.valid else { return I(-.infinity,.infinity) }
            if a.zero || b.zero { return I(0) }
            // Same products and the same first-wins min/max as [p0,p1,p2,p3].min/max.
            // An endpoint pair with one bit pattern duplicates two of those products.
            if a.lo.bitPattern == a.hi.bitPattern {
                let p0=a.lo*b.lo, p1=a.lo*b.hi
                if !p0.isFinite || !p1.isFinite { return I(-.infinity,.infinity) }
                return I((p1<p0 ? p1:p0).nextDown,(p1>p0 ? p1:p0).nextUp)
            }
            if b.lo.bitPattern == b.hi.bitPattern {
                let p0=a.lo*b.lo, p1=a.hi*b.lo
                if !p0.isFinite || !p1.isFinite { return I(-.infinity,.infinity) }
                return I((p1<p0 ? p1:p0).nextDown,(p1>p0 ? p1:p0).nextUp)
            }
            let p0=a.lo*b.lo, p1=a.lo*b.hi, p2=a.hi*b.lo, p3=a.hi*b.hi
            if !p0.isFinite || !p1.isFinite || !p2.isFinite || !p3.isFinite { return I(-.infinity,.infinity) }
            var lo=p0
            if p1<lo {lo=p1}
            if p2<lo {lo=p2}
            if p3<lo {lo=p3}
            var hi=p0
            if p1>hi {hi=p1}
            if p2>hi {hi=p2}
            if p3>hi {hi=p3}
            return I(lo.nextDown,hi.nextUp)
        }
        static func / (a:I,b:I)->I {
            guard a.valid,b.valid, b.lo>0 || b.hi<0 else { return I(-.infinity,.infinity) }
            if a.zero { return I(0) }
            return a * I((1/b.hi).nextDown,(1/b.lo).nextUp)
        }
        func square()->I {
            guard valid else { return I(-.infinity,.infinity) }
            if zero { return I(0) }
            let a=lo*lo,b=hi*hi
            return I(lo<=0 && hi>=0 ? 0 : max(0,min(a,b).nextDown),max(a,b).nextUp)
        }
        var maxAbs:Double { max(abs(lo),abs(hi)) }
    }
    private struct IV { var x:I; var y:I }
    private struct Split { let rigid:[Vector2]; let nonrigid:[Vector2]; let center:Vector2; let angular:Double; let translation:Vector2 }
    private struct Metrics { let energy:I; let px:I; let py:I; let angular:I }
    private static func finite(_ v:Vector2)->Bool { v.x.isFinite && v.y.isFinite }
    private static func add(_ a:Vector2,_ b:Vector2)->Vector2 { Vector2(x:a.x+b.x,y:a.y+b.y) }
    private static func sub(_ a:Vector2,_ b:Vector2)->Vector2 { Vector2(x:a.x-b.x,y:a.y-b.y) }
    private static func mul(_ a:Vector2,_ x:Double)->Vector2 { Vector2(x:a.x*x,y:a.y*x) }
    private static func dot(_ a:Vector2,_ b:Vector2)->Double { a.x*b.x+a.y*b.y }
    private static func split(_ q:[Vector2],_ v:[Vector2],_ m:[Double]) throws -> Split {
        let n=q.count,base=q[0]
        var total=0.0,c=Vector2(x:0,y:0),vc=Vector2(x:0,y:0)
        for i in 0..<n { total += m[i]; c=add(c,mul(sub(q[i],base),m[i])); vc=add(vc,mul(v[i],m[i])) }
        guard total.isFinite,total>0,finite(c),finite(vc) else { throw Failure.arithmeticUnresolved }
        c=mul(c,1/total);vc=mul(vc,1/total)
        var inertia=0.0,angular=0.0
        var r=[Vector2]();r.reserveCapacity(n)
        for i in 0..<n {
            let x=sub(sub(q[i],base),c),dv=sub(v[i],vc);r.append(x)
            inertia += m[i]*dot(x,x);angular += m[i]*(x.x*dv.y-x.y*dv.x)
        }
        guard inertia.isFinite,inertia>=0,angular.isFinite,
              inertia>0 || r.allSatisfy({$0.x==0 && $0.y==0}) else { throw Failure.arithmeticUnresolved }
        let w=inertia>0 ? angular/inertia : 0
        guard w.isFinite else { throw Failure.arithmeticUnresolved }
        var rigid=[Vector2](),u=[Vector2]()
        for i in 0..<n {
            let rv=add(vc,Vector2(x:-w*r[i].y,y:w*r[i].x)),uv=sub(v[i],rv)
            guard finite(rv),finite(uv) else { throw Failure.arithmeticUnresolved }
            rigid.append(rv);u.append(uv)
        }
        return Split(rigid:rigid,nonrigid:u,center:add(base,c),angular:w,translation:vc)
    }
    /// True mass-metric nonrigid energy: E-P²/2M-L_com²/2I_com.
    /// A represented approximate rigid field is subtracted in interval arithmetic
    /// first; exact nonrigid energy is invariant to this subtraction and avoids
    /// cancellation from a large world translation.
    private static func metrics(_ q:[Vector2],_ v:[Vector2],_ m:[Double]) throws -> Metrics {
        let s=try split(q,v,m),base=q[0],n=q.count
        var M=I(0),rx=I(0),ry=I(0),px=I(0),py=I(0),J=I(0),L=I(0),E=I(0)
        var originalPX=I(0),originalPY=I(0),originalL=I(0)
        for i in 0..<n {
            let mass=I(m[i]),x=I(q[i].x)-I(base.x),y=I(q[i].y)-I(base.y)
            let cx=I(s.center.x)-I(base.x),cy=I(s.center.y)-I(base.y)
            let vx=I(v[i].x)-I(s.translation.x)+I(s.angular)*(y-cy)
            let vy=I(v[i].y)-I(s.translation.y)-I(s.angular)*(x-cx)
            M=M+mass;rx=rx+mass*x;ry=ry+mass*y;px=px+mass*vx;py=py+mass*vy
            J=J+mass*(x.square()+y.square());L=L+mass*(x*vy-y*vx)
            E=E+I(0.5)*mass*(vx.square()+vy.square())
            originalPX=originalPX+mass*I(v[i].x);originalPY=originalPY+mass*I(v[i].y)
            originalL=originalL+mass*(x*I(v[i].y)-y*I(v[i].x))
        }
        guard M.valid,M.lo>0 else { throw Failure.arithmeticUnresolved }
        let inertia=J-(rx.square()+ry.square())/M
        let momentumEnergy=(px.square()+py.square())/(I(2)*M)
        let lc=L-(rx*py-ry*px)/M
        var energy=E-momentumEnergy
        if q.allSatisfy({ $0.x==base.x && $0.y==base.y }) {
            // Exactly coincident q: no rotational degree of freedom.
        } else {
            guard inertia.valid,inertia.lo>0 else { throw Failure.arithmeticUnresolved }
            energy=energy-lc.square()/(I(2)*inertia)
        }
        guard energy.valid,energy.hi>=0,originalPX.valid,originalPY.valid,originalL.valid else { throw Failure.arithmeticUnresolved }
        energy=I(max(0,energy.lo),max(0,energy.hi))
        return Metrics(energy:energy,px:originalPX,py:originalPY,angular:originalL)
    }
    private static func areaGradient(_ q:[Vector2],_ cycles:[[Int]]) throws -> [IV] {
        let members=cycles.flatMap{$0}
        guard !cycles.isEmpty,cycles.allSatisfy({$0.count>=3}),Set(members).count==members.count,
              members.allSatisfy({q.indices.contains($0)}) else { throw Failure.invalidInput }
        var g=[IV](repeating:IV(x:I(0),y:I(0)),count:q.count)
        for ids in cycles { for k in ids.indices {
            let a=q[ids[(k+ids.count-1)%ids.count]],b=q[ids[(k+1)%ids.count]],i=ids[k]
            g[i]=IV(x:I(0.5)*(I(b.y)-I(a.y)),y:I(0.5)*(I(a.x)-I(b.x)))
        }}
        return g
    }
    private static func rate(_ g:[IV],_ v:[Vector2])->I {
        var result=I(0)
        for i in v.indices { result=result+g[i].x*I(v[i].x)+g[i].y*I(v[i].y) }
        return result
    }
    private static func gradientSatisfied(_ g:[IV],_ before:[Vector2],_ after:[Vector2])->Bool {
        let b=rate(g,before),a=rate(g,after)
        return b.valid && a.valid && a.lo>=min(b.hi,0)
    }
    private static func errorReceipt(_ q:[Vector2],_ before:[Vector2],_ after:[Vector2],_ m:[Double]) throws -> (I,I,I,Double,Double) {
        // Direct difference encloses actual represented momentum change without
        // subtracting two large independently rounded momentum totals.
        var px=I(0),py=I(0),L=I(0),linearScale=I(0),angularScale=I(0)
        let base=q[0]
        var total=I(0),centerX=I(0),centerY=I(0)
        for i in q.indices {
            total=total+I(m[i]);centerX=centerX+I(m[i])*(I(q[i].x)-I(base.x));centerY=centerY+I(m[i])*(I(q[i].y)-I(base.y))
        }
        guard total.valid,total.lo>0 else { throw Failure.arithmeticUnresolved }
        centerX=centerX/total;centerY=centerY/total
        guard centerX.valid,centerY.valid else { throw Failure.arithmeticUnresolved }
        for i in q.indices {
            let mass=I(m[i]),dx=I(after[i].x)-I(before[i].x),dy=I(after[i].y)-I(before[i].y)
            let x=I(q[i].x)-I(base.x),y=I(q[i].y)-I(base.y)
            px=px+mass*dx;py=py+mass*dy;L=L+mass*(x*dy-y*dx)
            let speed=I(abs(before[i].x))+I(abs(before[i].y))+I(abs(after[i].x))+I(abs(after[i].y))
            linearScale=linearScale+mass*speed
            angularScale=angularScale+mass*(I((x-centerX).maxAbs)+I((y-centerY).maxAbs))*speed
        }
        // Explicit accepted roundoff contract, dimensioned by physical moments.
        // This is checked, not asserted to follow automatically from the port.
        L=L-centerX*py+centerY*px
        let count=Double(q.count),eps=Double.ulpOfOne
        let t=128*count*eps
        guard t.isFinite,t<0.5,px.valid,py.valid,L.valid,linearScale.valid,angularScale.valid else { throw Failure.arithmeticUnresolved }
        let gamma=(t/(1-t)).nextUp
        let lb=(I(gamma)*linearScale).hi,ab=(I(gamma)*angularScale).hi
        guard lb.isFinite,ab.isFinite else { throw Failure.arithmeticUnresolved }
        return (px,py,L,lb,ab)
    }
    static func step(positions q:[Vector2],velocitiesAfterRetention v:[Vector2],masses m:[Double],memory:[Vector2],dt:Double,gamma:Double,tau:Double,protectedAreaVertexIDs:[[Int]] = [], instantaneous:Bool = false) throws -> Result {
        try step(positions:q,velocitiesAfterRetention:v,masses:m,memory:memory,dt:dt,gamma:gamma,tau:tau,
                 protectedAreaCycles:protectedAreaVertexIDs.map{[$0]}, instantaneous:instantaneous)
    }
    /// One entry is one signed fluid-domain gradient; multiple cycles are not independent floors.
    static func step(positions q:[Vector2],velocitiesAfterRetention v:[Vector2],masses m:[Double],memory:[Vector2],dt:Double,gamma:Double,tau:Double,protectedAreaCycles:[[[Int]]], instantaneous:Bool = false) throws -> Result {
        guard dt.isFinite,gamma.isFinite,tau.isFinite else { throw Failure.invalidInput }
        let empty=Bounds(lower:0,upper:0)
        func identity(_ reason:String,_ lag:[Vector2],_ e:Bounds?=nil,_ attempts:Int=0)->Result {
            Result(velocities:v,memory:lag,receipt:Receipt(reason:reason,alpha:0,attempts:attempts,energyEvaluated:e != nil,energyBefore:e ?? empty,energyAfter:e ?? empty,linearError:[empty,empty],angularError:empty,linearBudget:0,angularBudget:0,protectedAreaCount:protectedAreaCycles.count))
        }
        // Existing disabled/zero-strength branch: preserve lag as well as velocity.
        guard gamma>0,tau>0,dt>0 else { return identity("disabled",memory) }
        guard !q.isEmpty,q.count==v.count,q.count==m.count,q.allSatisfy(finite),v.allSatisfy(finite),m.allSatisfy({$0.isFinite && $0>0}) else { throw Failure.invalidInput }
        let baseline=try split(q,v,m),u=baseline.nonrigid
        if memory.count != q.count { return identity("initialized",u) }
        guard memory.allSatisfy(finite) else { throw Failure.invalidInput }
        let old=try split(q,memory,m).nonrigid,g=min(gamma,1),k = -expm1(-dt/tau)
        guard k.isFinite,k>=0,k<=1 else { throw Failure.arithmeticUnresolved }
        var raw=[Vector2]()
        for i in q.indices {
            let updated=add(old[i],mul(sub(u[i],old[i]),k))
            let delta=instantaneous ? mul(u[i],-g) : mul(sub(updated,u[i]),g)
            guard finite(delta) else { throw Failure.arithmeticUnresolved };raw.append(delta)
        }
        let d=try split(q,raw,m).nonrigid
        var ud=0.0,dd=0.0
        for i in q.indices { ud += m[i]*dot(u[i],d[i]);dd += m[i]*dot(d[i],d[i]) }
        guard ud.isFinite,dd.isFinite,dd>=0 else { throw Failure.arithmeticUnresolved }
        let gradients=try protectedAreaCycles.map { try areaGradient(q,$0) }
        let before:Metrics
        do { before=try metrics(q,v,m) }
        catch { return identity("identity_metric_unresolved",u) }
        var alpha=dd>0 && ud<0 ? min(1,-2*ud/dd) : 0
        guard alpha.isFinite,alpha>=0 else { throw Failure.arithmeticUnresolved }
        for gradient in gradients {
            let rv=rate(gradient,v),rd=rate(gradient,d)
            guard rv.valid,rd.valid else { throw Failure.arithmeticUnresolved }
            // Conservative candidate bound; final represented output is checked.
            if rd.lo<0 {
                let bound=max(rv.lo,0)/(-rd.lo)
                alpha=min(alpha,bound>0 ? bound.nextDown : 0)
            }
        }
        if alpha<=0 { return identity("identity_filter",u,before.energy.bounds) }
        if alpha<1 { alpha=alpha.nextDown }
        // Fixed bounded arithmetic attempts; never increases solver/guard budgets.
        for attempt in 1...8 {
            let candidate=zip(v,d).map { add($0.0,mul($0.1,alpha)) }
            guard candidate.allSatisfy(finite) else { throw Failure.arithmeticUnresolved }
            let after:Metrics
            let errors:(I,I,I,Double,Double)
            do { after=try metrics(q,candidate,m);errors=try errorReceipt(q,v,candidate,m) }
            catch { alpha *= 0.5;continue }
            let okay=after.energy.hi<=before.energy.lo && gradients.allSatisfy({gradientSatisfied($0,v,candidate)})
                && errors.0.maxAbs<=errors.3 && errors.1.maxAbs<=errors.3 && errors.2.maxAbs<=errors.4
            if okay {
                // Use the represented applied delta, not an uncommitted proposal.
                var lag=[Vector2]()
                for i in q.indices { lag.append(add(u[i],mul(sub(candidate[i],v[i]),1/g))) }
                guard lag.allSatisfy(finite) else { throw Failure.arithmeticUnresolved }
                lag=try split(q,lag,m).nonrigid
                return Result(velocities:candidate,memory:lag,receipt:Receipt(reason:"certified_filter",alpha:alpha,attempts:attempt,energyEvaluated:true,energyBefore:before.energy.bounds,energyAfter:after.energy.bounds,linearError:[errors.0.bounds,errors.1.bounds],angularError:errors.2.bounds,linearBudget:errors.3,angularBudget:errors.4,protectedAreaCount:gradients.count))
            }
            alpha *= 0.5
        }
        return identity("identity_arithmetic_fallback",u,before.energy.bounds,8)
    }
}
#else
import Foundation

/// Pure selected-reference filter. No position, history, gas or owner writes.
/// Owner calls only at the existing end-filter seam after velocity retention.
enum SelectedPassiveVibrationFilter {
    static let version = "selected-passive-vibration-area-rate-v1"
    static let instantaneousVersion = "selected-instantaneous-empty-deformation-v1"
    enum Failure: Error { case invalidInput, arithmeticUnresolved }
    struct Bounds { let lower: Double; let upper: Double }
    struct Receipt {
        let reason: String
        let alpha: Double
        let attempts: Int
        let energyEvaluated: Bool
        let energyBefore: Bounds
        let energyAfter: Bounds
        let linearError: [Bounds]
        let angularError: Bounds
        let linearBudget: Double
        let angularBudget: Double
        let protectedAreaCount: Int
    }
    struct Result { let velocities: [Vector2]; let memory: [Vector2]; let receipt: Receipt }

    /// Outward operations enclose exact real operations on represented inputs.
    /// Zero identities avoid spurious subnormal intervals where exact equality is known.
    private struct I {
        var lo: Double; var hi: Double
        init(_ x: Double) { lo=x; hi=x }
        init(_ l: Double, _ h: Double) { lo=l; hi=h }
        var valid: Bool { lo.isFinite && hi.isFinite && lo <= hi }
        var zero: Bool { lo == 0 && hi == 0 }
        var bounds: Bounds { Bounds(lower:lo,upper:hi) }
        static func + (a:I,b:I)->I {
            guard a.valid,b.valid else { return I(-.infinity,.infinity) }
            if a.zero { return b }; if b.zero { return a }
            return I((a.lo+b.lo).nextDown,(a.hi+b.hi).nextUp)
        }
        static prefix func - (a:I)->I { I(-a.hi,-a.lo) }
        static func - (a:I,b:I)->I { a + (-b) }
        static func * (a:I,b:I)->I {
            guard a.valid,b.valid else { return I(-.infinity,.infinity) }
            if a.zero || b.zero { return I(0) }
            let p=[a.lo*b.lo,a.lo*b.hi,a.hi*b.lo,a.hi*b.hi]
            if p.contains(where: {!$0.isFinite}) { return I(-.infinity,.infinity) }
            return I(p.min()!.nextDown,p.max()!.nextUp)
        }
        static func / (a:I,b:I)->I {
            guard a.valid,b.valid, b.lo>0 || b.hi<0 else { return I(-.infinity,.infinity) }
            if a.zero { return I(0) }
            return a * I((1/b.hi).nextDown,(1/b.lo).nextUp)
        }
        func square()->I {
            guard valid else { return I(-.infinity,.infinity) }
            if zero { return I(0) }
            let a=lo*lo,b=hi*hi
            return I(lo<=0 && hi>=0 ? 0 : max(0,min(a,b).nextDown),max(a,b).nextUp)
        }
        var maxAbs:Double { max(abs(lo),abs(hi)) }
    }
    private struct IV { var x:I; var y:I }
    private struct Split { let rigid:[Vector2]; let nonrigid:[Vector2]; let center:Vector2; let angular:Double; let translation:Vector2 }
    private struct Metrics { let energy:I; let px:I; let py:I; let angular:I }
    private static func finite(_ v:Vector2)->Bool { v.x.isFinite && v.y.isFinite }
    private static func add(_ a:Vector2,_ b:Vector2)->Vector2 { Vector2(x:a.x+b.x,y:a.y+b.y) }
    private static func sub(_ a:Vector2,_ b:Vector2)->Vector2 { Vector2(x:a.x-b.x,y:a.y-b.y) }
    private static func mul(_ a:Vector2,_ x:Double)->Vector2 { Vector2(x:a.x*x,y:a.y*x) }
    private static func dot(_ a:Vector2,_ b:Vector2)->Double { a.x*b.x+a.y*b.y }
    private static func split(_ q:[Vector2],_ v:[Vector2],_ m:[Double]) throws -> Split {
        let n=q.count,base=q[0]
        var total=0.0,c=Vector2(x:0,y:0),vc=Vector2(x:0,y:0)
        for i in 0..<n { total += m[i]; c=add(c,mul(sub(q[i],base),m[i])); vc=add(vc,mul(v[i],m[i])) }
        guard total.isFinite,total>0,finite(c),finite(vc) else { throw Failure.arithmeticUnresolved }
        c=mul(c,1/total);vc=mul(vc,1/total)
        var inertia=0.0,angular=0.0
        var r=[Vector2]();r.reserveCapacity(n)
        for i in 0..<n {
            let x=sub(sub(q[i],base),c),dv=sub(v[i],vc);r.append(x)
            inertia += m[i]*dot(x,x);angular += m[i]*(x.x*dv.y-x.y*dv.x)
        }
        guard inertia.isFinite,inertia>=0,angular.isFinite,
              inertia>0 || r.allSatisfy({$0.x==0 && $0.y==0}) else { throw Failure.arithmeticUnresolved }
        let w=inertia>0 ? angular/inertia : 0
        guard w.isFinite else { throw Failure.arithmeticUnresolved }
        var rigid=[Vector2](),u=[Vector2]()
        for i in 0..<n {
            let rv=add(vc,Vector2(x:-w*r[i].y,y:w*r[i].x)),uv=sub(v[i],rv)
            guard finite(rv),finite(uv) else { throw Failure.arithmeticUnresolved }
            rigid.append(rv);u.append(uv)
        }
        return Split(rigid:rigid,nonrigid:u,center:add(base,c),angular:w,translation:vc)
    }
    /// True mass-metric nonrigid energy: E-P²/2M-L_com²/2I_com.
    /// A represented approximate rigid field is subtracted in interval arithmetic
    /// first; exact nonrigid energy is invariant to this subtraction and avoids
    /// cancellation from a large world translation.
    private static func metrics(_ q:[Vector2],_ v:[Vector2],_ m:[Double]) throws -> Metrics {
        let s=try split(q,v,m),base=q[0],n=q.count
        var M=I(0),rx=I(0),ry=I(0),px=I(0),py=I(0),J=I(0),L=I(0),E=I(0)
        var originalPX=I(0),originalPY=I(0),originalL=I(0)
        for i in 0..<n {
            let mass=I(m[i]),x=I(q[i].x)-I(base.x),y=I(q[i].y)-I(base.y)
            let cx=I(s.center.x)-I(base.x),cy=I(s.center.y)-I(base.y)
            let vx=I(v[i].x)-I(s.translation.x)+I(s.angular)*(y-cy)
            let vy=I(v[i].y)-I(s.translation.y)-I(s.angular)*(x-cx)
            M=M+mass;rx=rx+mass*x;ry=ry+mass*y;px=px+mass*vx;py=py+mass*vy
            J=J+mass*(x.square()+y.square());L=L+mass*(x*vy-y*vx)
            E=E+I(0.5)*mass*(vx.square()+vy.square())
            originalPX=originalPX+mass*I(v[i].x);originalPY=originalPY+mass*I(v[i].y)
            originalL=originalL+mass*(x*I(v[i].y)-y*I(v[i].x))
        }
        guard M.valid,M.lo>0 else { throw Failure.arithmeticUnresolved }
        let inertia=J-(rx.square()+ry.square())/M
        let momentumEnergy=(px.square()+py.square())/(I(2)*M)
        let lc=L-(rx*py-ry*px)/M
        var energy=E-momentumEnergy
        if q.allSatisfy({ $0.x==base.x && $0.y==base.y }) {
            // Exactly coincident q: no rotational degree of freedom.
        } else {
            guard inertia.valid,inertia.lo>0 else { throw Failure.arithmeticUnresolved }
            energy=energy-lc.square()/(I(2)*inertia)
        }
        guard energy.valid,energy.hi>=0,originalPX.valid,originalPY.valid,originalL.valid else { throw Failure.arithmeticUnresolved }
        energy=I(max(0,energy.lo),max(0,energy.hi))
        return Metrics(energy:energy,px:originalPX,py:originalPY,angular:originalL)
    }
    private static func areaGradient(_ q:[Vector2],_ ids:[Int]) throws -> [IV] {
        guard ids.count>=3,Set(ids).count==ids.count,ids.allSatisfy({q.indices.contains($0)}) else { throw Failure.invalidInput }
        var g=[IV](repeating:IV(x:I(0),y:I(0)),count:q.count)
        for k in ids.indices {
            let a=q[ids[(k+ids.count-1)%ids.count]],b=q[ids[(k+1)%ids.count]],i=ids[k]
            g[i]=IV(x:I(0.5)*(I(b.y)-I(a.y)),y:I(0.5)*(I(a.x)-I(b.x)))
        }
        return g
    }
    private static func rate(_ g:[IV],_ v:[Vector2])->I {
        var result=I(0)
        for i in v.indices { result=result+g[i].x*I(v[i].x)+g[i].y*I(v[i].y) }
        return result
    }
    private static func gradientSatisfied(_ g:[IV],_ before:[Vector2],_ after:[Vector2])->Bool {
        let b=rate(g,before),a=rate(g,after)
        return b.valid && a.valid && a.lo>=min(b.hi,0)
    }
    private static func errorReceipt(_ q:[Vector2],_ before:[Vector2],_ after:[Vector2],_ m:[Double]) throws -> (I,I,I,Double,Double) {
        // Direct difference encloses actual represented momentum change without
        // subtracting two large independently rounded momentum totals.
        var px=I(0),py=I(0),L=I(0),linearScale=I(0),angularScale=I(0)
        let base=q[0]
        var total=I(0),centerX=I(0),centerY=I(0)
        for i in q.indices {
            total=total+I(m[i]);centerX=centerX+I(m[i])*(I(q[i].x)-I(base.x));centerY=centerY+I(m[i])*(I(q[i].y)-I(base.y))
        }
        guard total.valid,total.lo>0 else { throw Failure.arithmeticUnresolved }
        centerX=centerX/total;centerY=centerY/total
        guard centerX.valid,centerY.valid else { throw Failure.arithmeticUnresolved }
        for i in q.indices {
            let mass=I(m[i]),dx=I(after[i].x)-I(before[i].x),dy=I(after[i].y)-I(before[i].y)
            let x=I(q[i].x)-I(base.x),y=I(q[i].y)-I(base.y)
            px=px+mass*dx;py=py+mass*dy;L=L+mass*(x*dy-y*dx)
            let speed=I(abs(before[i].x))+I(abs(before[i].y))+I(abs(after[i].x))+I(abs(after[i].y))
            linearScale=linearScale+mass*speed
            angularScale=angularScale+mass*(I((x-centerX).maxAbs)+I((y-centerY).maxAbs))*speed
        }
        // Explicit accepted roundoff contract, dimensioned by physical moments.
        // This is checked, not asserted to follow automatically from the port.
        L=L-centerX*py+centerY*px
        let count=Double(q.count),eps=Double.ulpOfOne
        let t=128*count*eps
        guard t.isFinite,t<0.5,px.valid,py.valid,L.valid,linearScale.valid,angularScale.valid else { throw Failure.arithmeticUnresolved }
        let gamma=(t/(1-t)).nextUp
        let lb=(I(gamma)*linearScale).hi,ab=(I(gamma)*angularScale).hi
        guard lb.isFinite,ab.isFinite else { throw Failure.arithmeticUnresolved }
        return (px,py,L,lb,ab)
    }
    static func step(positions q:[Vector2],velocitiesAfterRetention v:[Vector2],masses m:[Double],memory:[Vector2],dt:Double,gamma:Double,tau:Double,protectedAreaVertexIDs:[[Int]] = [], instantaneous:Bool = false) throws -> Result {
        guard dt.isFinite,gamma.isFinite,tau.isFinite else { throw Failure.invalidInput }
        let empty=Bounds(lower:0,upper:0)
        func identity(_ reason:String,_ lag:[Vector2],_ e:Bounds?=nil,_ attempts:Int=0)->Result {
            Result(velocities:v,memory:lag,receipt:Receipt(reason:reason,alpha:0,attempts:attempts,energyEvaluated:e != nil,energyBefore:e ?? empty,energyAfter:e ?? empty,linearError:[empty,empty],angularError:empty,linearBudget:0,angularBudget:0,protectedAreaCount:protectedAreaVertexIDs.count))
        }
        // Existing disabled/zero-strength branch: preserve lag as well as velocity.
        guard gamma>0,tau>0,dt>0 else { return identity("disabled",memory) }
        guard !q.isEmpty,q.count==v.count,q.count==m.count,q.allSatisfy(finite),v.allSatisfy(finite),m.allSatisfy({$0.isFinite && $0>0}) else { throw Failure.invalidInput }
        let baseline=try split(q,v,m),u=baseline.nonrigid
        if memory.count != q.count { return identity("initialized",u) }
        guard memory.allSatisfy(finite) else { throw Failure.invalidInput }
        let old=try split(q,memory,m).nonrigid,g=min(gamma,1),k = -expm1(-dt/tau)
        guard k.isFinite,k>=0,k<=1 else { throw Failure.arithmeticUnresolved }
        var raw=[Vector2]()
        for i in q.indices {
            let updated=add(old[i],mul(sub(u[i],old[i]),k))
            let delta=instantaneous ? mul(u[i],-g) : mul(sub(updated,u[i]),g)
            guard finite(delta) else { throw Failure.arithmeticUnresolved };raw.append(delta)
        }
        let d=try split(q,raw,m).nonrigid
        var ud=0.0,dd=0.0
        for i in q.indices { ud += m[i]*dot(u[i],d[i]);dd += m[i]*dot(d[i],d[i]) }
        guard ud.isFinite,dd.isFinite,dd>=0 else { throw Failure.arithmeticUnresolved }
        let gradients=try protectedAreaVertexIDs.map { try areaGradient(q,$0) }
        let before:Metrics
        do { before=try metrics(q,v,m) }
        catch { return identity("identity_metric_unresolved",u) }
        var alpha=dd>0 && ud<0 ? min(1,-2*ud/dd) : 0
        guard alpha.isFinite,alpha>=0 else { throw Failure.arithmeticUnresolved }
        for gradient in gradients {
            let rv=rate(gradient,v),rd=rate(gradient,d)
            guard rv.valid,rd.valid else { throw Failure.arithmeticUnresolved }
            // Conservative candidate bound; final represented output is checked.
            if rd.lo<0 {
                let bound=max(rv.lo,0)/(-rd.lo)
                alpha=min(alpha,bound>0 ? bound.nextDown : 0)
            }
        }
        if alpha<=0 { return identity("identity_filter",u,before.energy.bounds) }
        if alpha<1 { alpha=alpha.nextDown }
        // Fixed bounded arithmetic attempts; never increases solver/guard budgets.
        for attempt in 1...8 {
            let candidate=zip(v,d).map { add($0.0,mul($0.1,alpha)) }
            guard candidate.allSatisfy(finite) else { throw Failure.arithmeticUnresolved }
            let after:Metrics
            let errors:(I,I,I,Double,Double)
            do { after=try metrics(q,candidate,m);errors=try errorReceipt(q,v,candidate,m) }
            catch { alpha *= 0.5;continue }
            let okay=after.energy.hi<=before.energy.lo && gradients.allSatisfy({gradientSatisfied($0,v,candidate)})
                && errors.0.maxAbs<=errors.3 && errors.1.maxAbs<=errors.3 && errors.2.maxAbs<=errors.4
            if okay {
                // Use the represented applied delta, not an uncommitted proposal.
                var lag=[Vector2]()
                for i in q.indices { lag.append(add(u[i],mul(sub(candidate[i],v[i]),1/g))) }
                guard lag.allSatisfy(finite) else { throw Failure.arithmeticUnresolved }
                lag=try split(q,lag,m).nonrigid
                return Result(velocities:candidate,memory:lag,receipt:Receipt(reason:"certified_filter",alpha:alpha,attempts:attempt,energyEvaluated:true,energyBefore:before.energy.bounds,energyAfter:after.energy.bounds,linearError:[errors.0.bounds,errors.1.bounds],angularError:errors.2.bounds,linearBudget:errors.3,angularBudget:errors.4,protectedAreaCount:gradients.count))
            }
            alpha *= 0.5
        }
        return identity("identity_arithmetic_fallback",u,before.energy.bounds,8)
    }
}
#endif
