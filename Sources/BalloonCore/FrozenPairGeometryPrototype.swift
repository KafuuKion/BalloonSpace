#if BALLOON_DONUT_FROZEN_PAIR_TRANSPORT && BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
#if FROZEN_PAIR_STANDALONE_TYPECHECK
@testable import BalloonCore
#endif

// Uses the existing bounded directed-dyadic arithmetic. An ambiguous sign refuses;
// no adaptive precision retry, epsilon, or ordinary floating predicate substitutes.
enum FrozenPairGeometryPrototype {
    enum Failure: Error { case scope, topology, nonfinite, uncertain, touching }
    enum Relation { case disjoint, properCrossing, containment }
    typealias I = BoundedDyadic.Interval
    final class Query {
        let context: BoundedDyadic.Context
        let scan:FrozenPairTransportPrototype.ScanLedger
        private(set) var edgePairChecks=0
        private(set) var containmentEdges=0
        init(shared:BoundedDyadic.Context? = nil,scan:FrozenPairTransportPrototype.ScanLedger) throws {
            self.scan=scan
            if let shared {context=shared}
            else {context = try BoundedDyadic.Context(limits: .init());try context.beginAttempt();try context.beginTier(128)}
        }
        func scalar(_ x: Double) throws -> I {
            let e=try BoundedDyadic.fromDoubleBits(x.bitPattern,context)
            return try BoundedDyadic.interval(e,e,context)
        }
        func sub(_ a:I,_ b:I) throws -> I {try BoundedDyadic.binary(.subtract,a,b,context)}
        func add(_ a:I,_ b:I) throws -> I {try BoundedDyadic.binary(.add,a,b,context)}
        func mul(_ a:I,_ b:I) throws -> I {try BoundedDyadic.binary(.multiply,a,b,context)}
        func sign(_ x:I) throws -> Int {
            let zero=try scalar(0)
            if try BoundedDyadic.compareEndpoints(x.lower,zero.upper,context)>0{return 1}
            if try BoundedDyadic.compareEndpoints(x.upper,zero.lower,context)<0{return -1}
            if try BoundedDyadic.compareEndpoints(x.lower,zero.lower,context)==0,
               try BoundedDyadic.compareEndpoints(x.upper,zero.upper,context)==0{return 0}
            throw Failure.uncertain
        }
        func orientation(_ a:Vector2,_ b:Vector2,_ p:Vector2) throws -> Int {
            let ax=try scalar(a.x),ay=try scalar(a.y),bx=try scalar(b.x),by=try scalar(b.y),px=try scalar(p.x),py=try scalar(p.y)
            return try sign(sub(mul(sub(bx,ax),sub(py,ay)),mul(sub(by,ay),sub(px,ax))))
        }
        func cycles(_ p:[Vector2],_ next:[Int]) throws -> [[Int]] {
            try scan.charge(p.count,passes:7,site:"joint_topology_inputs")
            guard (3...256).contains(p.count),p.count==next.count,
                  p.allSatisfy({$0.x.isFinite && $0.y.isFinite}),next.sorted()==Array(p.indices) else{throw Failure.scope}
            var seen=Set<Int>(),result:[[Int]]=[]
            for start in p.indices where !seen.contains(start) {
                var c:[Int]=[],i=start
                while !seen.contains(i){seen.insert(i);c.append(i);i=next[i]}
                guard i==start,c.count>=3 else{throw Failure.topology};result.append(c)
            }
            return result
        }
        func contains(_ p:Vector2,_ q:[Vector2],_ next:[Int]) throws -> Bool {
            var inside=false
            for i in q.indices {
                try scan.charge(1,site:"joint_containment_edge")
                containmentEdges+=1;guard containmentEdges<=131072 else{throw Failure.scope}
                let a=q[i],b=q[next[i]]
                if (a.y>p.y) != (b.y>p.y) {
                    let s=try orientation(a,b,p)
                    guard s != 0 else{throw Failure.touching}
                    if (b.y>a.y && s>0) || (b.y<a.y && s<0){inside.toggle()}
                }
            }
            return inside
        }
        func relation(_ p:[[Vector2]],_ next:[[Int]]) throws -> Relation {
            guard p.count==2,next.count==2 else{throw Failure.scope}
            let cs=[try cycles(p[0],next[0]),try cycles(p[1],next[1])]
            try scan.charge(p[0].count+p[1].count,passes:8,site:"joint_aabb_scans")
            // Exact comparisons of represented finite coordinates provide a cheap
            // sufficient certificate; successful separated frames avoid all edge pairs.
            if p[0].map(\.x).max()! < p[1].map(\.x).min()! || p[1].map(\.x).max()! < p[0].map(\.x).min()! ||
               p[0].map(\.y).max()! < p[1].map(\.y).min()! || p[1].map(\.y).max()! < p[0].map(\.y).min()! {return .disjoint}
            func on(_ x:Vector2,_ a:Vector2,_ b:Vector2)->Bool {
                x.x>=min(a.x,b.x) && x.x<=max(a.x,b.x) && x.y>=min(a.y,b.y) && x.y<=max(a.y,b.y)
            }
            for i in p[0].indices {
                let a=p[0][i],b=p[0][next[0][i]]
                for j in p[1].indices {
                    try scan.charge(1,site:"joint_edge_pair")
                    edgePairChecks+=1;guard edgePairChecks<=65536 else{throw Failure.scope}
                    let c=p[1][j],d=p[1][next[1][j]]
                    if max(min(a.x,b.x),min(c.x,d.x))>min(max(a.x,b.x),max(c.x,d.x)) || max(min(a.y,b.y),min(c.y,d.y))>min(max(a.y,b.y),max(c.y,d.y)){continue}
                    let x=try orientation(a,b,c),y=try orientation(a,b,d),z=try orientation(c,d,a),w=try orientation(c,d,b)
                    if x*y<0 && z*w<0{return .properCrossing}
                    if (x==0 && on(c,a,b)) || (y==0 && on(d,a,b)) || (z==0 && on(a,c,d)) || (w==0 && on(b,c,d)){throw Failure.touching}
                }
            }
            for owner in 0..<2 {for cycle in cs[owner] {
                if try contains(p[owner][cycle[0]],p[1-owner],next[1-owner]){return .containment}
            }}
            return .disjoint
        }
        // Sufficient simultaneous affine-motion certificate. Both endpoint supports
        // include every physical vertex. The original accepted start is never moved.
        func separated(_ p:[[Vector2]],direction n:Vector2) throws -> Bool {
            guard p.count==2,p.allSatisfy({(3...256).contains($0.count)}),n.x.isFinite,n.y.isFinite,n.lengthSquared>0 else{throw Failure.scope}
            try scan.charge(p[0].count+p[1].count,site:"joint_support_projection")
            let nx=try scalar(n.x),ny=try scalar(n.y)
            func projection(_ p:Vector2)throws->I{try add(mul(scalar(p.x),nx),mul(scalar(p.y),ny))}
            var lower=try projection(p[0][0]).lower,upper=try projection(p[1][0]).upper
            for q in p[0].dropFirst(){let v=try projection(q);if try BoundedDyadic.compareEndpoints(v.lower,lower,context)<0{lower=v.lower}}
            for q in p[1].dropFirst(){let v=try projection(q);if try BoundedDyadic.compareEndpoints(v.upper,upper,context)>0{upper=v.upper}}
            return try BoundedDyadic.compareEndpoints(lower,upper,context)>0
        }
    }
}

#endif
