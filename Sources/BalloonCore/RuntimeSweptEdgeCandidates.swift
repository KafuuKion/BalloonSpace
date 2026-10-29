#if BALLOON_PHYSICAL_DRAWABLE_EPOCHS_R1
import Foundation
#if RUNTIME_SWEEP_STANDALONE_TEST
@testable import BalloonCore
#endif

/// Immutable per-process ablation selection, captured by each owner at construction.
/// Default R1 retains canonical coverage. R2 is explicitly requested by the harness.
enum RuntimeContactAblation {
    static let swept = ProcessInfo.processInfo.environment["BALLOON_RUNTIME_CONTACT_MODE"] == "swept-r2"
}

struct RuntimeSweptEdgeCandidates {
    struct Edge: Hashable { let a: Int; let b: Int }
    struct Box { let edge: Edge; let x0: Double; let x1: Double; let y0: Double; let y1: Double }
    let edges: [Edge]
    let allowed: Set<CoveragePair>
    let capacity: Int
    init(pairs: [CoveragePair], capacity: Int, vertexCount: Int) throws {
        guard pairs.count <= capacity, capacity <= 100_000 else { throw CoverageFailure.overflow }
        var set = Set<Edge>()
        for pair in pairs {
            guard pair.vertices.count == 4, Set(pair.vertices).count == 4 else { throw CoverageFailure.invalidTopology }
            set.insert(Edge(a: pair.vertices[0], b: pair.vertices[1]))
            set.insert(Edge(a: pair.vertices[2], b: pair.vertices[3]))
        }
        guard set.count <= 4096 else { throw CoverageFailure.overflow }
        guard vertexCount >= 3, set.count == vertexCount,
              Set(set.map(\.a)) == Set(0..<vertexCount),
              Set(set.map(\.b)) == Set(0..<vertexCount) else { throw CoverageFailure.invalidTopology }
        edges = set.sorted { $0.a == $1.a ? $0.b < $1.b : $0.a < $1.a }
        allowed = Set(pairs); self.capacity = capacity
    }
    /// The box contains every point of the bilinear swept edge for t,s in [0,1].
    /// Only strict separation prunes. Equality/touching always reaches narrow phase.
    func candidates(from a: [CoveragePoint], to b: [CoveragePoint], retained: [CoverageEpisode]) throws -> [CoveragePair] {
        guard a.count == b.count, a.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              b.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw CoverageFailure.invalidPose }
        var boxes = [Box](); boxes.reserveCapacity(edges.count)
        for e in edges {
            guard a.indices.contains(e.a), a.indices.contains(e.b) else { throw CoverageFailure.invalidTopology }
            let points = [a[e.a], a[e.b], b[e.a], b[e.b]]
            boxes.append(Box(edge:e, x0:points.map(\.x).min()!, x1:points.map(\.x).max()!,
                             y0:points.map(\.y).min()!, y1:points.map(\.y).max()!))
        }
        boxes.sort { $0.x0 == $1.x0 ? $0.edge.a < $1.edge.a : $0.x0 < $1.x0 }
        var result = Set<CoveragePair>()
        // Retained episodes are explicitly reconciled, including broadphase-separated release.
        for episode in retained {
            guard allowed.contains(episode.pair), result.count < capacity else { throw CoverageFailure.invalidTopology }
            result.insert(episode.pair)
        }
        var active = [Box](), visits = 0
        for box in boxes {
            active.removeAll { $0.x1 < box.x0 }
            for other in active {
                visits += 1
                guard visits <= 100_000 else { throw CoverageFailure.certificateBudget }
                if other.y1 < box.y0 || box.y1 < other.y0 { continue }
                let p = other.edge, q = box.edge
                // Preserve the caller's directed pair ordering, even for a noncanonical domain.
                for pair in [CoveragePair(p.a,p.b,q.a,q.b), CoveragePair(q.a,q.b,p.a,p.b)] where allowed.contains(pair) {
                    result.insert(pair)
                    guard result.count <= capacity else { throw CoverageFailure.overflow }
                }
            }
            active.append(box)
        }
        return result.sorted()
    }

    /// Separate complete adjacency gate. A fixed axis strictly separates both rays
    /// at both endpoints; affine interpolation then separates them throughout.
    /// Outward-rounded interval arithmetic bounds every dot product. Ambiguity refuses.
    func validateAdjacentSweep(from a: [CoveragePoint], to b: [CoveragePoint]) throws {
        struct I {
            let lo: Double; let hi: Double
            init(_ x: Double) { lo=x; hi=x }
            init(_ lo: Double,_ hi: Double) { self.lo=lo.isFinite && hi.isFinite ? lo : .nan; self.hi=lo.isFinite && hi.isFinite ? hi : .nan }
            static func sub(_ a:I,_ b:I)->I { I((a.lo-b.hi).nextDown,(a.hi-b.lo).nextUp) }
            static func add(_ a:I,_ b:I)->I { I((a.lo+b.lo).nextDown,(a.hi+b.hi).nextUp) }
            static func mul(_ a:I,_ b:I)->I {
                let p=[a.lo*b.lo,a.lo*b.hi,a.hi*b.lo,a.hi*b.hi]
                guard p.allSatisfy(\.isFinite) else { return I(.nan,.nan) }
                return I(p.min()!.nextDown,p.max()!.nextUp)
            }
        }
        guard a.count == b.count else { throw CoverageFailure.invalidPose }
        var next=[Int:Int](), previous=[Int:Int]()
        for e in edges {
            guard next.updateValue(e.b,forKey:e.a) == nil,
                  previous.updateValue(e.a,forKey:e.b) == nil else { throw CoverageFailure.invalidTopology }
        }
        for (v,n) in next {
            guard let p=previous[v], a.indices.contains(v),a.indices.contains(n),a.indices.contains(p) else {
                throw CoverageFailure.invalidTopology
            }
            let px=a[p].x-a[v].x,py=a[p].y-a[v].y,nx=a[n].x-a[v].x,ny=a[n].y-a[v].y
            let pl=hypot(px,py),nl=hypot(nx,ny)
            guard pl.isFinite,nl.isFinite,pl>0,nl>0 else { throw CoverageFailure.invalidPose }
            let dx=nx/nl-px/pl,dy=ny/nl-py/pl
            guard dx.isFinite,dy.isFinite else { throw CoverageFailure.invalidPose }
            for q in [a,b] {
                let px: I = I.sub(I(q[p].x), I(q[v].x)), py: I = I.sub(I(q[p].y), I(q[v].y))
                let nx: I = I.sub(I(q[n].x), I(q[v].x)), ny: I = I.sub(I(q[n].y), I(q[v].y))
                let lx: I = I.mul(px,I(dx)), ly: I = I.mul(py,I(dy))
                let rx: I = I.mul(nx,I(dx)), ry: I = I.mul(ny,I(dy))
                let left: I = I.add(lx,ly), right: I = I.add(rx,ry)
                guard left.hi.isFinite,right.lo.isFinite,left.hi<0,right.lo>0 else {
                    throw CoverageFailure.pairRejected("runtime_adjacent_sweep_unresolved")
                }
            }
        }
    }
}
#endif
