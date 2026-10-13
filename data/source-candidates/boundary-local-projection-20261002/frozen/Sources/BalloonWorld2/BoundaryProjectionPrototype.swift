import Foundation
import BalloonCore

// Isolated experimental driver. No App/World dispatch path calls this code.
// Every accepted motion is a full-cover boundary CCD segment with a positive final gap.
// Finite local XPBD rows replace the interior mesh Newton/Schur system.
private struct BPBody {
    let shape: String
    let offset: Int
    let count: Int
    let rings: [Ring]
    let rest: [Vec2]
    let masses: [Double]
    let area: Double
    let distances: [(Int, Int, Double, Double)]
    let initialKernel: Kernel
}

private struct BPRow {
    let ids: [Int]
    var weights: [Double]
    var normal: Vec2
    let target: Double
    var lambda = 0.0
}

private struct BPWindow {
    let indices: [Int]
    var start: [Vec2]
    var end: [Vec2]
}

private enum BPFailure: Error, CustomStringConvertible {
    case rejected(String)
    var description: String { switch self { case let .rejected(s): return s } }
}

private struct BPWorld {
    var bodies: [BPBody] = []
    var x: [Vec2] = []
    var v: [Vec2] = []
    var w: [Double] = []
    var edges: [(i0: Int, i1: Int)] = []
    var owners: [Int] = []
    var windows: [BPWindow] = []
    var ground: Double? = nil
    var time = 0.0
    var hand: HandAnchor? = nil
    var handPreviousTarget: Vec2? = nil
    var path: [[Vec2]] = []
    var traceEnabled = ProcessInfo.processInfo.environment["BP_TRACE"] == "1"
    var normalRows = 0
    var ccdEvents = 0
    var checkedMoves = 0
    var frictionWork = 0.0
    var deformationDissipation = 0.0
    var failureCandidate: [Vec2]? = nil
    var failureOrigin: [Vec2]? = nil
    var failureFeature: [Int] = []
    let skin = 2e-5
    let positiveFloor = 1e-7
    let sweeps = 6
    let contactSweeps = 12
    let eventBudget = 2
    let geometricPieces = 4

    mutating func add(asset: BalloonMeshAsset, shape: String, offset translation: Vec2) throws {
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        kernel.state.positions = kernel.state.positions.map { $0 + translation }
        let rest = Array(kernel.state.positions.prefix(asset.vertexCount))
        // Existing triangle-area masses are condensed with normalized positive MVC weights.
        // Concave assets have signed MVC weights: literal diagonal lumping yields negative masses.
        // No interior particle is evolved; total inertial mass is unchanged by this condensation.
        var masses = kernel.state.inverseMasses.prefix(asset.vertexCount).map { 1 / $0 }
        for (k, map) in asset.interior.meanValueWeights.enumerated() {
            let sum = map.weights.reduce(0.0) { $0 + max(0,$1) }
            guard sum > 0 else { throw BPFailure.rejected("invalid MVC mass weights") }
            let mass = 1 / kernel.state.inverseMasses[asset.vertexCount + k]
            for (i, weight) in zip(map.indices, map.weights) { masses[i] += mass * max(0,weight) / sum }
        }
        let originalMass = kernel.state.inverseMasses.reduce(0.0) { $0 + 1 / $1 }
        guard abs(masses.reduce(0,+) - originalMass) < 1e-12 else { throw BPFailure.rejected("mass condensation failed") }
        let offset = x.count
        let rings = kernel.reference.rings.map { Ring(indices: $0.indices.map { $0 + offset }, role: $0.role) }
        var distances: [(Int, Int, Double, Double)] = []
        for ring in rings {
            let ids = ring.indices
            for stride in [1,2,4,8] where stride * 4 <= ids.count {
                for k in ids.indices {
                    let i = ids[k], j = ids[(k + stride) % ids.count]
                    let length = (rest[i-offset] - rest[j-offset]).length
                    // A finite symmetric local metric. Longer spans propagate slow shape modes.
                    let stiffness = stride == 1 ? 20.0 : 2.0 / Double(stride)
                    distances.append((i,j,length,length / stiffness))
                }
            }
            for k in ids.indices { edges.append((ids[k],ids[(k+1)%ids.count])); owners.append(bodies.count) }
        }
        // Boundary model uses one consistent normal reference. Keep the product's knot stiffness but its
        // current reference length; importing a deflated knot target preloads the normal boundary model.
        for row in kernel.reference.distanceConstraints where row.region == .knot {
            let length=(rest[row.i]-rest[row.j]).length
            distances.append((row.i+offset,row.j+offset,length,length/row.extensionalRigidityEA))
        }
        bodies.append(BPBody(shape: shape, offset: offset, count: rest.count, rings: rings, rest: rest,
                             masses: masses, area: Geometry.netArea(positions: rest, rings: kernel.reference.rings),
                             distances: distances,initialKernel: kernel))
        x += rest; v += Array(repeating: .zero, count: rest.count); w += masses.map { 1 / $0 }
    }

    mutating func addWindow(_ points: [Vec2]) {
        let ids = Array(x.count..<(x.count+points.count))
        for k in ids.indices { edges.append((ids[k],ids[(k+1)%ids.count])); owners.append(-windows.count-1) }
        windows.append(BPWindow(indices: ids, start: points, end: points))
        x += points; v += Array(repeating: .zero, count: points.count); w += Array(repeating: 0, count: points.count)
    }

    static func rectangle(left: Double, right: Double, bottom: Double, top: Double) -> [Vec2] {
        [.init(x:left,y:bottom),.init(x:right,y:bottom),.init(x:right,y:top),.init(x:left,y:top)]
    }

    func allowed(_ a: Int, _ b: Int) -> Bool {
        if owners[a] < 0 && owners[b] < 0 { return false }
        let e = edges[a], f = edges[b]
        return e.i0 != f.i0 && e.i0 != f.i1 && e.i1 != f.i0 && e.i1 != f.i1
    }

    func closest(_ p: Vec2, _ a: Vec2, _ b: Vec2) -> (Vec2, Double) {
        let d = b-a
        let t = d.lengthSquared > 1e-24 ? min(1,max(0,Vec2.dot(p-a,d)/d.lengthSquared)) : 0
        return (a+d*t,t)
    }

    func nearest(_ e: (i0:Int,i1:Int), _ f: (i0:Int,i1:Int), at p: [Vec2]) -> (point:Int,a:Int,b:Int,t:Double,d:Double,n:Vec2) {
        var best = (point:e.i0,a:f.i0,b:f.i1,t:0.0,d:Double.infinity,n:Vec2.zero)
        for (point,a,b) in [(e.i0,f.i0,f.i1),(e.i1,f.i0,f.i1),(f.i0,e.i0,e.i1),(f.i1,e.i0,e.i1)] {
            let (q,t) = closest(p[point],p[a],p[b]); let delta = p[point]-q; let d = delta.length
            if d < best.d { best = (point,a,b,t,d,d > 1e-18 ? delta/d : .zero) }
        }
        return best
    }

    // Conservative swept boxes expanded by skin. All nonshared boundary pairs remain eligible.
    func nearPairs(from p: [Vec2], to q: [Vec2], band: Double) -> [(Int,Int)] {
        let boxes = edges.map { e -> (Double,Double,Double,Double) in
            (min(p[e.i0].x,p[e.i1].x,q[e.i0].x,q[e.i1].x)-band,
             max(p[e.i0].x,p[e.i1].x,q[e.i0].x,q[e.i1].x)+band,
             min(p[e.i0].y,p[e.i1].y,q[e.i0].y,q[e.i1].y)-band,
             max(p[e.i0].y,p[e.i1].y,q[e.i0].y,q[e.i1].y)+band)
        }
        let sorted = edges.indices.sorted { boxes[$0].0 < boxes[$1].0 || (boxes[$0].0 == boxes[$1].0 && $0 < $1) }
        var pairs: [(Int,Int)] = []
        for a in sorted.indices {
            let i = sorted[a]
            for b in (a+1)..<sorted.count {
                let j = sorted[b]
                if boxes[j].0 > boxes[i].1 { break }
                if boxes[i].3 >= boxes[j].2 && boxes[j].3 >= boxes[i].2 && allowed(i,j) { pairs.append((min(i,j),max(i,j))) }
            }
        }
        return pairs.sorted { $0.0 < $1.0 || ($0.0 == $1.0 && $0.1 < $1.1) }
    }

    func row(point: Int, a: Int, b: Int, t: Double, normal: Vec2) -> BPRow {
        BPRow(ids: [point,a,b], weights: [1,t-1,-t], normal: normal,target: skin)
    }

    func separation(_ r: BPRow, _ q: [Vec2]) -> Double {
        zip(r.ids,r.weights).reduce(0.0) { $0 + Vec2.dot(q[$1.0],r.normal)*$1.1 }
    }

    func refreshed(_ row:BPRow,at q:[Vec2],origin:[Vec2]) -> BPRow {
        if row.ids.count==1 {return row}
        var r=row
        let p=r.ids[0],a=r.ids[1],b=r.ids[2]
        let (target,t)=closest(q[p],q[a],q[b]),delta=q[p]-target
        r.weights=[1,t-1,-t]
        let e=q[b]-q[a]
        let (_,originT)=closest(origin[p],origin[a],origin[b])
        // Keep the approached edge side through an interior-to-endpoint transition during this local move.
        // Switching immediately to an unsigned endpoint distance admits a legal endpoint across an illegal path.
        if ((t>0 && t<1) || (originT>0 && originT<1)) && e.length>positiveFloor {
            let sign=Vec2.cross(origin[b]-origin[a],origin[p]-origin[a])>=0 ? 1.0 : -1.0
            r.normal=e.perpendicularCCW*(sign/e.length)
        } else if delta.length>positiveFloor {
            let n=delta/delta.length
            r.normal=Vec2.dot(n,row.normal)>=0 ? n : -n
        }
        return r
    }

    func mobility(_ row:BPRow,at q:[Vec2],sign:Double,direction:Vec2) -> [Vec2] {
        zip(row.ids,row.weights).map { i,c in
            var gradient=direction*c
            // Local active floor removes only a direction that would drive this vertex below the floor.
            // The equal reaction is an external ground impulse, not a discarded body contact.
            if row.ids.count>1,let ground,q[i].y<=ground+skin+1e-9,gradient.y*sign<0 {gradient.y=0}
            return gradient
        }
    }

    func projectNormal(_ row:inout BPRow,q:inout [Vec2],origin:[Vec2],accumulate:Bool) {
        row=refreshed(row,at:q,origin:origin)
        let residual=row.target-separation(row,q)
        let sign=residual>=0 ? 1.0 : -1.0
        let gradients=mobility(row,at:q,sign:sign,direction:row.normal)
        let effective=zip(row.ids,gradients).reduce(0.0) { $0+w[$1.0]*$1.1.lengthSquared }
        if effective<=0 {return}
        let change=accumulate ? max(-row.lambda,residual/effective) : max(0,residual/effective)
        if accumulate {row.lambda+=change}
        for (i,g) in zip(row.ids,gradients) {q[i]+=g*(w[i]*change)}
    }

    static func sweptSignedAreaMinimum(_ p:[Vec2],_ q:[Vec2],_ ids:[Int]) -> Double {
        let a=Geometry.signedArea(positions:p,indices:ids),sign=a>0 ? 1.0 : -1.0
        var b=0.0,c=0.0
        for k in ids.indices {
            let i=ids[k],j=ids[(k+1)%ids.count],di=q[i]-p[i],dj=q[j]-p[j]
            b+=0.5*(Vec2.cross(di,p[j])+Vec2.cross(p[i],dj));c+=0.5*Vec2.cross(di,dj)
        }
        var result=min(a*sign,(a+b+c)*sign)
        if c*sign>0 {
            let t = -b/(2*c)
            if t>0 && t<1 { result=min(result,(a+b*t+c*t*t)*sign) }
        }
        return result
    }

    mutating func safeMove(to proposal: [Vec2], h: Double, mu: Double = 0.6) throws {
        // A rotating PE contact may have a legal endpoint but an illegal straight chord. Follow a finite
        // piecewise path: advance a certified prefix, relinearize locally, then project the remaining goal.
        // Four pieces x three contact refreshes x two 12-sweep passes <= the old 13 x two 12-sweep budget.
        for _ in 0..<geometricPieces {
            if try safeMovePiece(to:proposal,h:h,mu:mu) {return}
        }
        throw BPFailure.rejected("geometric path budget exhausted")
    }

    mutating func safeMovePiece(to proposal: [Vec2], h: Double, mu: Double) throws -> Bool {
        let origin = x
        failureOrigin=origin
        var q = proposal
        var rows: [BPRow] = []
        var rowKeys=Set<Int>()
        for (a,b) in nearPairs(from: origin,to: proposal,band: skin) {
            let e=edges[a],f=edges[b]
            // A flat contact is a manifold: both endpoints of a source edge can reach the target.
            // One nearest feature per edge pair misses the second endpoint as the closest identity changes.
            for (point,i,j) in [(e.i0,f.i0,f.i1),(e.i1,f.i0,f.i1),(f.i0,e.i0,e.i1),(f.i1,e.i0,e.i1)] {
                let (target,t)=closest(origin[point],origin[i],origin[j])
                let delta=origin[point]-target,d=delta.length
                guard d > positiveFloor else { throw BPFailure.rejected("illegal starting gap \(d)") }
                let r=row(point:point,a:i,b:j,t:t,normal:delta/d)
                if d < skin*2 || separation(r,proposal)<skin {
                    let key=(point*x.count+i)*x.count+j
                    if rowKeys.insert(key).inserted {rows.append(r)}
                }
            }
        }
        if let y = ground {
            for i in w.indices where w[i] > 0 {
                rows.append(BPRow(ids:[i],weights:[1],normal:.init(x:0,y:1),target:y+skin))
            }
        }
        for extensionIndex in 0...eventBudget {
            // Newly discovered PE rows must not follow the ground row: they can move a previously grounded
            // endpoint below the floor on the final sweep. Keep external scalar rows last in every sweep.
            rows.sort { ($0.ids.count == 1 ? 1 : 0) < ($1.ids.count == 1 ? 1 : 0) }
            for _ in 0..<contactSweeps {
                for k in rows.indices {
                    projectNormal(&rows[k],q:&q,origin:origin,accumulate:true)
                }
            }
            // Bounded positional Coulomb friction, using the normal correction of this move.
            // Mass-weighted equal/opposite rows; no global LCP or exact friction convergence.
            for k in rows.indices where rows[k].lambda > 0 {
                let r = rows[k], tangent = r.normal.perpendicularCCW
                let slip = zip(r.ids,r.weights).reduce(0.0) { $0 + Vec2.dot(q[$1.0]-origin[$1.0],tangent)*$1.1 }
                let gradients=mobility(r,at:q,sign:slip>0 ? -1 : 1,direction:tangent)
                let effective=zip(r.ids,gradients).reduce(0.0) { $0+w[$1.0]*$1.1.lengthSquared }
                if effective<=0 {continue}
                let change = min(mu*r.lambda,max(-mu*r.lambda,-slip/effective))
                for (i,g) in zip(r.ids,gradients) { q[i] += g*(w[i]*change) }
                frictionWork += max(0,-change*slip/(h*h))
            }
            // Reproject normals after friction. Acceptance uses the true geometry below.
            for _ in 0..<contactSweeps {
                for k in rows.indices {
                    projectNormal(&rows[k],q:&q,origin:origin,accumulate:false)
                }
            }
            guard q.allSatisfy(\.isFinite) else { failureCandidate=q; throw BPFailure.rejected("nonfinite projection") }
            let displacements = zip(q,origin).map(-)
            checkedMoves += 1
            if let event = BoundaryCCD.earliestContactEvent(positions:origin,displacements:displacements,edges:edges,
                                                          owners:owners,includeSameOwner:true) {
                ccdEvents += 1
                guard event.point >= 0,event.fraction>1e-12 else {
                    failureFeature=[event.point,event.edge0,event.edge1]
                    failureCandidate=q; throw BPFailure.rejected("CCD event budget point=\(event.point) fraction=\(event.fraction)")
                }
                let prefix=zip(origin,displacements).map { $0+$1*(event.fraction*0.5) }
                let prefixDisplacements=zip(prefix,origin).map(-)
                guard BoundaryCCD.earliestContactFraction(positions:origin,displacements:prefixDisplacements,
                                                          edges:edges,owners:owners,includeSameOwner:true)==nil else {
                    failureCandidate=q;throw BPFailure.rejected("prefix continuous contact")
                }
                for (a,b) in nearPairs(from:prefix,to:prefix,band:positiveFloor) {
                    guard nearest(edges[a],edges[b],at:prefix).d>positiveFloor else {
                        failureCandidate=q;throw BPFailure.rejected("prefix positive gap failed")
                    }
                }
                for e in edges {
                    let start=origin[e.i1]-origin[e.i0],change=(prefix[e.i1]-prefix[e.i0])-start
                    let t=change.lengthSquared>0 ? min(1,max(0,-Vec2.dot(start,change)/change.lengthSquared)) : 0
                    guard (start+change*t).length>positiveFloor else { throw BPFailure.rejected("prefix collapsed edge") }
                }
                for body in bodies { for ring in body.rings {
                    guard Self.sweptSignedAreaMinimum(origin,prefix,ring.indices)>0 else {throw BPFailure.rejected("prefix ring inversion")}
                } }
                if let y=ground, prefix.indices.contains(where:{w[$0]>0 && prefix[$0].y-y<=positiveFloor}) {
                    failureCandidate=q;throw BPFailure.rejected("prefix ground positive gap failed")
                }
                normalRows+=rows.count;x=prefix
                if traceEnabled {path.append(x)}
                failureCandidate=q;failureFeature=[event.point,event.edge0,event.edge1]
                return false
            }
            var extra = false
            for (a,b) in nearPairs(from:q,to:q,band:skin) {
                let n = nearest(edges[a],edges[b],at:q)
                if n.d < positiveFloor {
                    // Repair the actual violating feature, not whichever different endpoint was closest at origin.
                    let delta=origin[n.point]-origin[n.a]*(1-n.t)-origin[n.b]*n.t
                    rows.append(row(point:n.point,a:n.a,b:n.b,t:n.t,normal:delta/delta.length)); extra=true
                }
            }
            if extra && extensionIndex < eventBudget { continue }
            guard !extra else { failureCandidate=q; throw BPFailure.rejected("positive gap projection stalled") }
            if let y = ground, q.indices.contains(where: { w[$0] > 0 && q[$0].y-y <= positiveFloor }) {
                failureCandidate=q; throw BPFailure.rejected("ground positive gap failed")
            }
            for body in bodies {
                for ring in body.rings {
                    let initial = Geometry.signedArea(positions:origin,indices:ring.indices)
                    guard initial*Geometry.signedArea(positions:q,indices:ring.indices)>0,
                          Self.sweptSignedAreaMinimum(origin,q,ring.indices)>0 else {
                        failureCandidate=q; throw BPFailure.rejected("ring inversion")
                    }
                }
            }
            guard edges.allSatisfy({ (q[$0.i0]-q[$0.i1]).length > positiveFloor }) else {
                failureCandidate=q; throw BPFailure.rejected("collapsed edge")
            }
            for e in edges {
                let start=origin[e.i1]-origin[e.i0],change=(q[e.i1]-q[e.i0])-start
                let t=change.lengthSquared>0 ? min(1,max(0,-Vec2.dot(start,change)/change.lengthSquared)) : 0
                guard (start+change*t).length > positiveFloor else {
                    failureCandidate=q; throw BPFailure.rejected("swept collapsed edge")
                }
            }
            normalRows += rows.count; x=q
            if traceEnabled { path.append(x) }
            return true
        }
        throw BPFailure.rejected("contact refresh budget exhausted")
    }

    func fit(_ body: BPBody, at positions: [Vec2]) -> (center:Vec2,restCenter:Vec2,angle:Double) {
        let total = body.masses.reduce(0,+)
        var c = Vec2.zero, r = Vec2.zero
        for i in 0..<body.count { c += positions[body.offset+i]*body.masses[i]; r += body.rest[i]*body.masses[i] }
        c=c/total; r=r/total
        var cosine=0.0,sine=0.0
        for i in 0..<body.count {
            let a=body.rest[i]-r,b=positions[body.offset+i]-c
            cosine += Vec2.dot(a,b)*body.masses[i]; sine += Vec2.cross(a,b)*body.masses[i]
        }
        return (c,r,atan2(sine,cosine))
    }

    mutating func substep(h: Double, windowFraction: Double) throws {
        let start=x
        var q=x
        // Existing material relaxation time 0.04s is applied only to deformation velocities.
        // Rigid translation/rotation remain, with finite quadratic air drag separately.
        for body in bodies {
            let total=body.masses.reduce(0,+), f=fit(body,at:x)
            var mean=Vec2.zero, angular=0.0, inertia=0.0
            for i in 0..<body.count { mean += v[body.offset+i]*body.masses[i] }
            mean=mean/total
            for i in 0..<body.count {
                let r=x[body.offset+i]-f.center
                angular += Vec2.cross(r,v[body.offset+i]-mean)*body.masses[i]; inertia += r.lengthSquared*body.masses[i]
            }
            let omega=angular/max(inertia,1e-20), decay=exp(-h/0.04)
            for i in 0..<body.count {
                let j=body.offset+i, rigid=mean+(x[j]-f.center).perpendicularCCW*omega
                let relative=v[j]-rigid
                deformationDissipation += 0.5*body.masses[i]*relative.lengthSquared*(1-decay*decay)
                let velocity=rigid+relative*decay
                let drag=1/(1+h*0.5*1.2*0.47*body.area/total*velocity.length)
                q[j] += velocity*(h*drag)
            }
        }
        for window in windows {
            for (k,i) in window.indices.enumerated() { q[i]=window.start[k]+(window.end[k]-window.start[k])*windowFraction }
        }
        try safeMove(to:q,h:h)
        var distanceLambda=bodies.map { Array(repeating:0.0,count:$0.distances.count) }
        var areaLambda=Array(repeating:0.0,count:bodies.count)
        var handLambda=Vec2.zero
        var handDampingLambda=Vec2.zero
        for _ in 0..<sweeps {
            q=x
            for (b,body) in bodies.enumerated() {
                for (k,row) in body.distances.enumerated() {
                    let (i,j,length,compliance)=row, delta=q[i]-q[j], actual=delta.length
                    if actual <= positiveFloor { continue }
                    let n=delta/actual, alpha=compliance/(h*h)
                    let dl=(-(actual-length)-alpha*distanceLambda[b][k])/(w[i]+w[j]+alpha)
                    distanceLambda[b][k]+=dl; q[i]+=n*(w[i]*dl); q[j]-=n*(w[j]*dl)
                }
                var gradient=Array(repeating:Vec2.zero,count:body.count)
                for ring in body.rings {
                    let sign=Geometry.signedArea(positions:q,indices:ring.indices)>0 ? 1.0 : -1.0
                    let factor=sign*(ring.role == .outer ? 1.0 : -1.0)
                    let ids=ring.indices
                    for k in ids.indices {
                        let prev=q[ids[(k+ids.count-1)%ids.count]],next=q[ids[(k+1)%ids.count]]
                        gradient[ids[k]-body.offset]=Vec2(x:next.y-prev.y,y:prev.x-next.x)*(0.5*factor)
                    }
                }
                let compliance=body.area*body.area/(body.masses.reduce(0,+)*100*100)
                let alpha=compliance/(h*h)
                let denominator=gradient.enumerated().reduce(alpha) { $0+w[body.offset+$1.offset]*$1.element.lengthSquared }
                let dl=(-(Geometry.netArea(positions:q,rings:body.rings)-body.area)-alpha*areaLambda[b])/denominator
                areaLambda[b]+=dl
                for i in gradient.indices { q[body.offset+i]+=gradient[i]*(w[body.offset+i]*dl) }
                let f=fit(body,at:q), c=cos(f.angle),s=sin(f.angle)
                let beta=1-exp(-26*26*h*h/Double(sweeps))
                for i in 0..<body.count {
                    let r=body.rest[i]-f.restCenter
                    let target=f.center+Vec2(x:c*r.x-s*r.y,y:s*r.x+c*r.y)
                    q[body.offset+i]+=(target-q[body.offset+i])*beta
                }
            }
            if let hand {
                let anchor=hand.anchor(positions:q)
                let effective=zip(hand.particles,hand.weights).reduce(0.0) { $0+w[$1.0]*$1.1*$1.1 }
                let alpha=1/(hand.stiffness*h*h)
                var dl=(-(anchor-hand.target)-handLambda*alpha)/(effective+alpha)
                let next=handLambda+dl, cap=hand.forceCap*h*h
                if next.length > cap { dl=next*(cap/next.length)-handLambda }
                handLambda+=dl
                for (i,weight) in zip(hand.particles,hand.weights) { q[i]+=dl*(w[i]*weight) }
                let startAnchor=hand.anchor(positions:start)
                let deltaTarget=hand.target-(handPreviousTarget ?? hand.target)
                let dampingAlpha=1/(hand.damping*h)
                let slip=hand.anchor(positions:q)-startAnchor-deltaTarget
                var dampingDL=(-slip-handDampingLambda*dampingAlpha)/(effective+dampingAlpha)
                let dampingNext=handDampingLambda+dampingDL, dampingCap=hand.dampingCap*h*h
                if dampingNext.length>dampingCap { dampingDL=dampingNext*(dampingCap/dampingNext.length)-handDampingLambda }
                handDampingLambda+=dampingDL
                for (i,weight) in zip(hand.particles,hand.weights) { q[i]+=dampingDL*(w[i]*weight) }
            }
            try safeMove(to:q,h:h)
        }
        for i in x.indices where w[i]>0 { v[i]=(x[i]-start[i])/h }
        handPreviousTarget=hand?.target
        time+=h
    }

    mutating func frame(dt: Double=1.0/60,substeps:Int=4) throws {
        let saved=self
        normalRows=0; ccdEvents=0; checkedMoves=0; frictionWork=0; deformationDissipation=0
        path=traceEnabled ? [x] : []
        let target=hand?.target, previousTarget=handPreviousTarget ?? target
        do {
            for piece in 1...substeps {
                if let target, let previousTarget { hand?.target=previousTarget+(target-previousTarget)*(Double(piece)/Double(substeps)) }
                try substep(h:dt/Double(substeps),windowFraction:Double(piece)/Double(substeps))
            }
        } catch {
            let candidate=failureCandidate,origin=failureOrigin,feature=failureFeature,rows=normalRows,events=ccdEvents,checks=checkedMoves
            self=saved; failureCandidate=candidate;failureOrigin=origin;failureFeature=feature
            normalRows=rows; ccdEvents=events; checkedMoves=checks
            throw error
        }
    }

    func metrics() -> [[String:Any]] {
        bodies.map { body in
            let p=Array(x[body.offset..<(body.offset+body.count)]), f=fit(body,at:x)
            let c=cos(f.angle),s=sin(f.angle)
            var rms=0.0,energy=0.0,momentum=Vec2.zero,angular=0.0,maxSpeed=0.0,edgeMin=Double.infinity,edgeMax=0.0
            for i in 0..<body.count {
                let r=body.rest[i]-f.restCenter,target=f.center+Vec2(x:c*r.x-s*r.y,y:s*r.x+c*r.y)
                rms+=(p[i]-target).lengthSquared; let velocity=v[body.offset+i]
                energy+=0.5*body.masses[i]*velocity.lengthSquared; momentum+=velocity*body.masses[i]
                angular+=Vec2.cross(p[i]-f.center,velocity)*body.masses[i]; maxSpeed=max(maxSpeed,velocity.length)
            }
            for ring in body.rings {
                let ids=ring.indices
                for k in ids.indices {
                    let ratio=(x[ids[k]]-x[ids[(k+1)%ids.count]]).length/(body.rest[ids[k]-body.offset]-body.rest[ids[(k+1)%ids.count]-body.offset]).length
                    edgeMin=min(edgeMin,ratio);edgeMax=max(edgeMax,ratio)
                }
            }
            var material=0.0
            for (i,j,length,compliance) in body.distances {
                let residual=(x[i]-x[j]).length-length;material+=residual*residual/(2*compliance)
            }
            let area=Geometry.netArea(positions:x,rings:body.rings),ca=body.area*body.area/(body.masses.reduce(0,+)*100*100)
            let cavity=(area-body.area)*(area-body.area)/(2*ca)
            let shape=0.5*26*26*body.masses.reduce(0,+)*rms/Double(body.count)
            return ["shape":body.shape,"areaRatio":Geometry.netArea(positions:x,rings:body.rings)/body.area,
                    "rigidFitRMSmm":sqrt(rms/Double(body.count))*1000,"centroid":[f.center.x,f.center.y],
                    "angle":f.angle,"kineticJ":energy,"momentum":[momentum.x,momentum.y],"angularMomentum":angular,
                    "materialPotentialJ":material,"cavityPotentialJ":cavity,"shapePotentialEstimateJ":shape,
                    "mechanicalEnergyEstimateJ":energy+material+cavity+shape,
                    "maxSpeed":maxSpeed,"edgeRatioMin":edgeMin,"edgeRatioMax":edgeMax,
                    "width":p.map(\.x).max()!-p.map(\.x).min()!,"height":p.map(\.y).max()!-p.map(\.y).min()!]
        }
    }

    func minimumGap() -> Double {
        var gap=Double.infinity
        for a in edges.indices { for b in (a+1)..<edges.count where allowed(a,b) { gap=min(gap,nearest(edges[a],edges[b],at:x).d) } }
        if let y=ground { for i in w.indices where w[i]>0 { gap=min(gap,x[i].y-y) } }
        return gap
    }
}

public enum BoundaryPrototypeDriver {
    private static func audit(tracePath:String,headerPath:String,output:String) throws {
        let headerData=try Data(contentsOf:URL(fileURLWithPath:headerPath))
        let headerLine=headerData.split(separator:10).first!
        let header=try JSONSerialization.jsonObject(with:Data(headerLine)) as! [String:Any]
        let edges=(header["edges"] as! [[Int]]).map { (i0:$0[0],i1:$0[1]) }
        let owners=header["owners"] as! [Int],rings=(header["rings"] as! [[[Int]]]).flatMap { $0 }
        let boundaryCount=(header["masses"] as! [[Double]]).reduce(0) { $0+$1.count }
        let bytes=try Data(contentsOf:URL(fileURLWithPath:tracePath))
        var cursor=0,moves=0,frames=0,minGap=Double.infinity,minEdge=Double.infinity,minArea=Double.infinity
        func u32() -> UInt32 { defer {cursor+=4}; return bytes.withUnsafeBytes { UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:cursor,as:UInt32.self)) } }
        func u64() -> UInt64 { defer {cursor+=8}; return bytes.withUnsafeBytes { UInt64(littleEndian:$0.loadUnaligned(fromByteOffset:cursor,as:UInt64.self)) } }
        let start=ProcessInfo.processInfo.systemUptime
        while cursor<bytes.count {
            let frame=Int(u64()),count=Int(u32()),points=Int(u32())
            var previous:[Vec2]?=nil
            for _ in 0..<count {
                var q:[Vec2]=[]
                for _ in 0..<points { q.append(Vec2(x:Double(bitPattern:u64()),y:Double(bitPattern:u64()))) }
                guard q.allSatisfy(\.isFinite) else { throw BPFailure.rejected("audit nonfinite frame \(frame)") }
                if let p=previous {
                    guard BoundaryCCD.earliestContactFraction(positions:p,displacements:zip(q,p).map(-),edges:edges,
                                                             owners:owners,includeSameOwner:true)==nil else {
                        throw BPFailure.rejected("audit continuous contact frame \(frame) move \(moves)")
                    }
                    for e in edges {
                        let initial=p[e.i1]-p[e.i0],delta=q[e.i1]-q[e.i0]-initial
                        let t=delta.lengthSquared>0 ? min(1,max(0,-Vec2.dot(initial,delta)/delta.lengthSquared)) : 0
                        minEdge=min(minEdge,(initial+delta*t).length)
                    }
                    for ring in rings { minArea=min(minArea,BPWorld.sweptSignedAreaMinimum(p,q,ring)) }
                    moves+=1
                }
                // Independent all-pairs replay of the actual stored Float64 geometry; no projection candidate pruning.
                for a in edges.indices { for b in (a+1)..<edges.count {
                    if owners[a]<0 && owners[b]<0 { continue }
                    let e=edges[a],f=edges[b]
                    if e.i0==f.i0 || e.i0==f.i1 || e.i1==f.i0 || e.i1==f.i1 { continue }
                    for (i,j,k) in [(e.i0,f.i0,f.i1),(e.i1,f.i0,f.i1),(f.i0,e.i0,e.i1),(f.i1,e.i0,e.i1)] {
                        let d=q[k]-q[j],t=min(1,max(0,Vec2.dot(q[i]-q[j],d)/d.lengthSquared))
                        minGap=min(minGap,(q[i]-q[j]-d*t).length)
                    }
                } }
                for i in 0..<boundaryCount { minGap=min(minGap,q[i].y) }
                previous=q
            }
            frames+=1
        }
        guard minGap>1e-7,minEdge>1e-7,minArea>0 else { throw BPFailure.rejected("audit positive geometry failed") }
        let result:[String:Any] = ["frames":frames,"moves":moves,"minGap":minGap,"sweptMinEdge":minEdge,
                                  "sweptMinOrientedRingArea":minArea,"continuousContacts":0,
                                  "seconds":ProcessInfo.processInfo.systemUptime-start,"status":"pass",
                                  "tracePath":tracePath,"headerPath":headerPath]
        try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:output))
        print(String(data:try JSONSerialization.data(withJSONObject:result,options:[.sortedKeys]),encoding:.utf8)!)
    }

    public static func run() throws {
        let args=CommandLine.arguments
        guard args.count>=4 else { throw BPFailure.rejected("usage boundaryprobe <repository> <chain|notes|baseline-chain> <output.ndjson> [frames]") }
        if args[2]=="audit" {
            guard args.count>=6 else { throw BPFailure.rejected("audit output trace header") }
            try audit(tracePath:args[4],headerPath:args[5],output:args[3]);return
        }
        let root=args[1],scene=args[2],url=URL(fileURLWithPath:args[3])
        let file=FileManager.default
        file.createFile(atPath:url.path,contents:nil)
        let handle=try FileHandle(forWritingTo:url)
        defer { try? handle.close() }
        var trace:FileHandle?=nil
        if ProcessInfo.processInfo.environment["BP_TRACE"]=="1" {
            file.createFile(atPath:url.path+".path",contents:nil)
            trace=try FileHandle(forWritingTo:URL(fileURLWithPath:url.path+".path"))
        }
        defer { try? trace?.close() }
        func writeTrace(frame:Int,path:[[Vec2]]) throws {
            guard let trace else {return}
            var record=Data()
            func append<T>(_ value:T) { var value=value;withUnsafeBytes(of:&value) { record.append(contentsOf:$0) } }
            append(UInt64(frame).littleEndian);append(UInt32(path.count).littleEndian);append(UInt32(path.first?.count ?? 0).littleEndian)
            for p in path { for q in p { append(q.x.bitPattern.littleEndian);append(q.y.bitPattern.littleEndian) } }
            try trace.write(contentsOf:record)
        }
        func write(_ row:[String:Any]) throws {
            var data=try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]);data.append(10)
            try handle.write(contentsOf:data)
        }
        func asset(_ shape:String) throws -> BalloonMeshAsset { try BalloonMeshAsset.load(Data(contentsOf:URL(fileURLWithPath:root+"/Resources/meshes/"+shape+".balloonmesh"))) }
        var world=BPWorld()
        var nextLeft=0.4,top=0.0
        let shapes=scene.contains("chain") ? ["bunny","donut","heart","bunny"] : ["notes"]
        for shape in shapes {
            let a=try asset(shape),p=a.keyframes.standard
            let minX=p.map(\.x).min()!,maxX=p.map(\.x).max()!,minY=p.map(\.y).min()!,maxY=p.map(\.y).max()!
            let bottomOffset=scene=="notes-centered" ? 0.753-0.5*(minY+maxY) : 0.005-minY
            let offset=Vec2(x:nextLeft-minX,y:bottomOffset)
            try world.add(asset:a,shape:shape,offset:offset)
            nextLeft+=maxX-minX+0.002; top=max(top,maxY+offset.y)
        }
        world.ground=0
        let initial=world.x
        let left=initial.map(\.x).min()!,right=initial.map(\.x).max()!,width=right-left
        if scene.contains("chain") {
            world.addWindow(BPWorld.rectangle(left:nextLeft+0.006,right:nextLeft+0.256,bottom:0,top:top+0.04))
            let k=world.bodies[0].initialKernel
            let anchor=k.state.positions.reduce(Vec2.zero,+)/Double(k.state.positions.count)
            world.hand=HandAnchor.grab(kernel:k,point:anchor,gravity:0)
            world.handPreviousTarget=anchor
        } else {
            world.addWindow(BPWorld.rectangle(left:left-0.30,right:left-0.002,bottom:-1,top:3))
            world.addWindow(BPWorld.rectangle(left:right+0.002,right:right+0.30,bottom:-1,top:3))
        }
        let frames=args.count>4 ? Int(args[4])! : (scene.contains("chain") ? 32 : 600)
        try write(["kind":"header","scene":scene,"frames":frames,"started":ISO8601DateFormatter().string(from:Date()),
                   "dt":1.0/60,"substeps":4,"materialSweeps":world.sweeps,"contactSweeps":world.contactSweeps,
                   "eventBudget":world.eventBudget,"skin":world.skin,"positiveFloor":world.positiveFloor,
                   "geometricPieces":world.geometricPieces,
                   "positions":world.x.map { [$0.x,$0.y] },"masses":world.bodies.map(\.masses),
                   "rings":world.bodies.map { $0.rings.map(\.indices) },"width":width,
                   "edges":world.edges.map { [$0.i0,$0.i1] },"owners":world.owners,"traceEnabled":trace != nil,
                   "notesProtocol":"NEW: compress 120f to20% width; hold120f; reverse120f; retreat windows then release240f. floor0, gravity0, tall rectangles [-1,3].",
                   "initialPlacement":scene=="notes-centered" ? "vertical bbox center0.753m in documented1.506m display" : "bottom5mm; extra floor squeeze stress case",
                   "baselineCompiled":scene=="baseline-chain"])
        var baseline:World? = nil
        var baselineAnchor=Vec2.zero
        if scene=="baseline-chain" {
            var config=WorldConfiguration();config.diagnostics = .none; config.islandParallelism=4
            config.cohortAssemblyParallelism=true;config.sparseBaseValuesBuffered=true;config.energyOnlyLineSearchTrials=true
            config.boundaryDrag = .decision270;config.ground=Ground(y:0);config.balloonFriction=0.6;config.windowFriction=0.6
            config.windows=[KinematicWindow(radius:0,keyframes:[WindowKeyframe(time:0,rectangle:WindowRectangle(left:nextLeft+0.006,right:nextLeft+0.256,bottom:0,top:top+0.04))])]
            baseline=try World(bodies:world.bodies.map(\.initialKernel),configuration:config)
            let k=baseline!.bodies[0].kernel;baselineAnchor=k.state.positions.reduce(Vec2.zero,+)/Double(k.state.positions.count)
            baseline!.beginHand(.grab,HandAnchor.grab(kernel:k,point:baselineAnchor,gravity:0),body:0)
        }
        let anchorStart=world.hand?.target ?? .zero
        for frame in 0..<frames {
            var stage="chain"
            if scene.contains("chain") {
                if frame<12 {
                    world.hand?.target=anchorStart+Vec2(x:Double(frame+1)/60*0.36,y:0)
                    baseline?.moveHand(.grab,to:baselineAnchor+Vec2(x:Double(frame+1)/60*0.36,y:0),body:0)
                } else if frame==12 { world.hand=nil;baseline?.endHand(.grab,body:0) }
            } else {
                let fraction:Double
                if frame<120 { fraction=Double(frame+1)/120;stage="compress" }
                else if frame<240 { fraction=1;stage="hold" }
                else if frame<360 { fraction=1-Double(frame-239)/120;stage="reverse" }
                else { fraction=0;stage="release" }
                let intrusion=0.4*width*fraction
                if frame==360 {
                    // Windows retreat sideways; remain fully eligible boundaries during release.
                    for k in world.windows.indices {
                        world.windows[k].start=world.windows[k].indices.map { world.x[$0] }
                        let translation=Vec2(x:k==0 ? -0.5 : 0.5,y:0)
                        world.windows[k].end=world.windows[k].start.map { $0+translation }
                    }
                } else if frame>360 {
                    for k in world.windows.indices { world.windows[k].start=world.windows[k].end }
                } else {
                    world.windows[0].start=world.windows[0].indices.map { world.x[$0] }
                    world.windows[1].start=world.windows[1].indices.map { world.x[$0] }
                    world.windows[0].end=BPWorld.rectangle(left:left-0.30+intrusion,right:left-0.002+intrusion,bottom:-1,top:3)
                    world.windows[1].end=BPWorld.rectangle(left:right+0.002-intrusion,right:right+0.30-intrusion,bottom:-1,top:3)
                }
            }
            let start=ProcessInfo.processInfo.systemUptime
            do {
                if baseline != nil {
                    let result=baseline!.step(dt:1.0/60,substeps:4,gravity:.zero)
                    let seconds=ProcessInfo.processInfo.systemUptime-start
                    try write(["kind":"frame","frame":frame,"stage":stage,"seconds":seconds,"time":baseline!.time,
                               "accepted":result.stopReason.isSuccess,"failedPieces":result.failedPieces.count,
                               "stopReason":String(describing:result.stopReason),"segments":result.segments.count,
                               "positions":baseline!.bodies.map { $0.kernel.state.positions.map { [$0.x,$0.y] } }])
                    if !result.stopReason.isSuccess { throw BPFailure.rejected("baseline \(result.stopReason)") }
                } else {
                    let before=world.x,timeBefore=world.time,velocityBefore=world.v
                    do { try world.frame() } catch {
                        try write(["kind":"failure","frame":frame,"stage":stage,"seconds":ProcessInfo.processInfo.systemUptime-start,
                                   "error":String(describing:error),"atomicPositions":world.x==before,"atomicTime":world.time==timeBefore,
                                   "atomicVelocities":world.v==velocityBefore,
                                   "time":world.time,"positions":world.x.map { [$0.x,$0.y] },
                                   "origin":(world.failureOrigin ?? []).map { [$0.x,$0.y] },"feature":world.failureFeature,
                                   "candidate":(world.failureCandidate ?? []).map { [$0.x,$0.y] },"ccdEvents":world.ccdEvents,"checkedMoves":world.checkedMoves])
                        throw error
                    }
                    let seconds=ProcessInfo.processInfo.systemUptime-start
                    try writeTrace(frame:frame,path:world.path)
                    try write(["kind":"frame","frame":frame,"stage":stage,"seconds":seconds,"time":world.time,
                               "accepted":true,"minGap":world.minimumGap(),"normalRows":world.normalRows,"ccdEvents":world.ccdEvents,
                               "checkedMoves":world.checkedMoves,"frictionWorkEstimate":world.frictionWork,
                               "deformationDissipation":world.deformationDissipation,"bodies":world.metrics(),
                               "positions":world.x.map { [$0.x,$0.y] },"velocities":world.v.map { [$0.x,$0.y] }])
                }
                try handle.synchronize()
            } catch {
                try handle.synchronize();baseline?.releaseCohortAssemblyResources();throw error
            }
        }
        baseline?.releaseCohortAssemblyResources()
        try write(["kind":"complete","finished":ISO8601DateFormatter().string(from:Date()),"frames":frames])
    }
}
