import Foundation

/// Same scalar as the visual field: delta-height = -a * (1-r²/R²)^3.
/// Positive signedDepth displaces gas; negative signedDepth adds capacity.
/// Boundaries are existing, validated, oriented material loops (holes clockwise).
package struct PressureDepthVolumeField: Sendable {
    package let center: SIMD2<Double>
    package let radius: Double
    package let signedDepth: Double

    package init(center: SIMD2<Double>, radius: Double, signedDepth: Double) {
        self.center = center
        self.radius = radius
        self.signedDepth = signedDepth
    }

    enum Failure: Error { case invalidInput, invalidOrientedDomain, unsupportedZeroExit }
    func displacedVolume(orientedLoops: [[SIMD2<Double>]]) throws -> Double {
        guard center.x.isFinite, center.y.isFinite, radius.isFinite, radius > 0,
              signedDepth.isFinite else { throw Failure.invalidInput }
        if signedDepth == 0 { return 0 }
        let rr = radius * radius
        guard rr.isFinite, rr > 0 else { throw Failure.invalidInput }
        let nodes = [-0.8611363115940526, -0.3399810435848563, 0.3399810435848563, 0.8611363115940526]
        let weights = [0.3478548451374539, 0.6521451548625461, 0.6521451548625461, 0.3478548451374539]
        func dot(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x*b.x+a.y*b.y }
        func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x*b.y-a.y*b.x }
        var measure = 0.0
        for loop in orientedLoops {
            guard loop.count >= 3, loop.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else { throw Failure.invalidInput }
            for i in loop.indices {
                let p = loop[i]-center, z = loop[(i+1)%loop.count]-center, d=z-p
                let aa=dot(d,d)
                if aa == 0 { continue }
                let bb=2*dot(p,d), cc=dot(p,p)-rr
                var cuts=[0.0,1.0]
                let disc=bb*bb-4*aa*cc
                if disc > 0 {
                    let root=sqrt(disc)
                    for t in [(-bb-root)/(2*aa),(-bb+root)/(2*aa)] where t>0 && t<1 { cuts.append(t) }
                }
                cuts.sort()
                let crossEdge=cross(p,z)
                for k in 0..<(cuts.count-1) {
                    let lo=cuts[k],hi=cuts[k+1],mid=(lo+hi)*0.5,half=(hi-lo)*0.5
                    let atMid=p+d*mid
                    if dot(atMid,atMid)<rr {
                        // Divergence theorem: g(s)=1/2*(1-1.5t+t²-.25t³).
                        // Along a straight edge this is degree six, so four-point
                        // Gauss integration is exact up to floating-point roundoff.
                        var integral=0.0
                        for j in nodes.indices {
                            let q=p+d*(mid+half*nodes[j]),t=dot(q,q)/rr
                            integral += weights[j]*0.5*(1-1.5*t+t*t-0.25*t*t*t)
                        }
                        measure += crossEdge*half*integral
                    } else {
                        // Outside support g(s)=R²/(8s); integrate its angular flux.
                        let a=p+d*lo,b=p+d*hi
                        measure += rr*0.125*atan2(cross(a,b),dot(a,b))
                    }
                }
            }
        }
        let wholeDisk=Double.pi*rr/4
        let roundoff=wholeDisk*1e-10
        guard measure.isFinite, measure >= -roundoff, measure <= wholeDisk+roundoff else {
            throw Failure.invalidOrientedDomain
        }
        return signedDepth * min(wholeDisk,max(0,measure))
    }
    #if BALLOON_SHARED_WET_REFERENCE_FUTURE
    /// Shape derivative of the same compact-support volume. For a straight
    /// oriented edge, the endpoint variation is its outward normal weighted
    /// by linear interpolation and the depth field. Four Gauss points integrate
    /// the degree-seven polynomial exactly after splitting at the support circle.
    func displacedGradient(points:[Vector2],cycles:[[Int]]) throws -> [HydroPoint] {
        var result=Array(repeating:HydroPoint(0,0),count:points.count)
        let rr=radius*radius
        guard rr.isFinite,rr>0,signedDepth.isFinite else {throw Failure.invalidInput}
        let nodes=[-0.8611363115940526,-0.3399810435848563,0.3399810435848563,0.8611363115940526]
        let weights=[0.3478548451374539,0.6521451548625461,0.6521451548625461,0.3478548451374539]
        for cycle in cycles {
            guard cycle.count>=3,cycle.allSatisfy({points.indices.contains($0)}) else {throw Failure.invalidInput}
            for i in cycle.indices {
                let a=cycle[i],b=cycle[(i+1)%cycle.count]
                let p=SIMD2(points[a].x-center.x,points[a].y-center.y)
                let d=SIMD2(points[b].x-points[a].x,points[b].y-points[a].y)
                let aa=d.x*d.x+d.y*d.y
                if aa==0 {continue}
                let bb=2*(p.x*d.x+p.y*d.y),cc=p.x*p.x+p.y*p.y-rr
                var cuts=[0.0,1.0];let disc=bb*bb-4*aa*cc
                if disc>0 {for t in [(-bb-sqrt(disc))/(2*aa),(-bb+sqrt(disc))/(2*aa)] where t>0 && t<1 {cuts.append(t)}}
                cuts.sort()
                for k in 0..<(cuts.count-1) {
                    let mid=(cuts[k]+cuts[k+1])*0.5,half=(cuts[k+1]-cuts[k])*0.5
                    let q=p+d*mid
                    if q.x*q.x+q.y*q.y>=rr {continue}
                    for j in nodes.indices {
                        let t=mid+half*nodes[j],q=p+d*t
                        let v=1-(q.x*q.x+q.y*q.y)/rr
                        let value=signedDepth*v*v*v*weights[j]*half
                        result[a].x += d.y*value*(1-t);result[a].y -= d.x*value*(1-t)
                        result[b].x += d.y*value*t;result[b].y -= d.x*value*t
                    }
                }
            }
        }
        return result
    }
    #endif

}

/// Uses the existing area-volume and membrane-pressure laws. No gas is created
/// or removed: (Pambient + Pmembrane(A)) * (V(A) - displacement) = nRT.
enum PressureDepthEquilibrium {
    enum Failure: Error { case invalidInput, noPositiveCapacityRoot, notBracketed, unresolved }
    struct Result {
        let area: Double
        let lowerArea: Double
        let upperArea: Double
        let gasVolume: Double
        let gaugePressure: Double
        let iterations: Int
        let stockResidualMoles: Double
    }
    static func solve(moles: Double, rt: Double, ambientPressure: Double,
                      displacedVolume: Double, minimumArea: Double, upperArea: Double,
                      areaTolerance: Double,
                      evaluate: (Double) throws -> (volume: Double, membranePressure: Double)) throws -> Result {
        guard moles.isFinite,moles>0,rt.isFinite,rt>0,ambientPressure.isFinite,ambientPressure>0,
              displacedVolume.isFinite,minimumArea.isFinite,upperArea.isFinite,upperArea>minimumArea,
              areaTolerance.isFinite,areaTolerance>0 else { throw Failure.invalidInput }
        func state(_ area: Double) throws -> (stock: Double, volume: Double, pressure: Double) {
            let e=try evaluate(area),v=e.volume-displacedVolume,p=ambientPressure+e.membranePressure
            guard e.volume.isFinite,e.volume>=0,p.isFinite,p>0 else { throw Failure.invalidInput }
            return (v>0 ? p*v/rt : 0,v,p)
        }
        var lo=minimumArea,hi=upperArea
        let low=try state(lo),high=try state(hi)
        guard low.stock<=moles else { throw Failure.noPositiveCapacityRoot }
        guard high.stock>=moles,high.volume>0 else { throw Failure.notBracketed }
        var iterations=0
        while hi-lo>areaTolerance {
            guard iterations<96 else { throw Failure.unresolved }
            let mid=lo+(hi-lo)*0.5
            if mid==lo || mid==hi { break }
            if try state(mid).stock<moles { lo=mid } else { hi=mid }
            iterations += 1
        }
        let area=lo+(hi-lo)*0.5,s=try state(area)
        guard s.volume>0 else { throw Failure.noPositiveCapacityRoot }
        return Result(area:area,lowerArea:lo,upperArea:hi,gasVolume:s.volume,gaugePressure:moles*rt/s.volume-ambientPressure,
                      iterations:iterations,stockResidualMoles:s.stock-moles)
    }
}

/// Capture together with the corresponding published World frame. The renderer
/// uses this source timestamp, never its own capture time, for expiry.
package struct PressureDepthRenderSample: Sendable {
    package let field: PressureDepthVolumeField
    package let sampledAt: Double
    package let maximumAge: Double
}
