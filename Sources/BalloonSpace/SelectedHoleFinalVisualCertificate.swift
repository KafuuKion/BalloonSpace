#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
import Foundation
import CryptoKit
@testable import BalloonCore

/// Detached display-only certificate for the ACTUAL final Float buffer coordinates.
/// Call independently for world and UV using the same final triangles and explicit loops.
/// No body, material, contact, provenance, or physical-admission authority is granted.
enum SelectedHoleFinalVisualCertificate {
    static let version = "selected-hole-final-float-explicit-loop-certificate/1"
    static let maximumVertices = 8192
    static let maximumTriangles = 16384
    static let maximumBoundaryVertices = 4096
    static let maximumBoundaryPairs = 8_386_560 // 4096 * 4095 / 2
    enum Failure: Error, Equatable {
        case bounds, nonfinite, loopMembership, faceTopology, edgeIncidence
        case eulerBoundary, disconnected, vertexLink, boundaryGeometry
        case nonpositiveFace, exactPartition, arithmetic
    }
    struct Receipt: Equatable {
        let minimumDoubleArea: Double
        let vertexCount: Int
        let triangleCount: Int
        let loopCounts: [Int]
        let boundaryPairChecks: Int
        let exactDyadicPositive: Bool
        let exactPartition: Bool
        /// Binds exact Float bits, ordered triangles and explicit ordered loop IDs.
        let inputDigest: String
    }
    private struct Edge: Hashable {
        let a: Int, b: Int
        var reverse: Edge { Edge(a: b, b: a) }
        var undirected: Edge { a < b ? self : reverse }
    }
    private struct Face: Hashable {
        let a: Int, b: Int, c: Int
        init(_ t: [Int]) { let s = t.sorted(); a = s[0]; b = s[1]; c = s[2] }
    }
    private static func edges(_ ids: [Int]) -> [Edge] {
        ids.indices.map { Edge(a: ids[$0], b: ids[($0 + 1) % ids.count]) }
    }
    private static func reach(_ adjacency: [Int: Set<Int>], from first: Int) -> Set<Int> {
        var seen = Set<Int>(), pending = [first]
        while let i = pending.popLast() {
            if !seen.insert(i).inserted { continue }
            pending.append(contentsOf: (adjacency[i] ?? []).subtracting(seen).sorted(by: >))
        }
        return seen
    }
    private static func onSegment(_ p: Vector2, _ a: Vector2, _ b: Vector2) throws -> Bool {
        guard p.x >= min(a.x,b.x), p.x <= max(a.x,b.x),
              p.y >= min(a.y,b.y), p.y <= max(a.y,b.y) else { return false }
        return try HoleV2Dyadic.sign(a,b,p) == 0
    }
    private static func intersects(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2) throws -> Bool {
        if max(a.x,b.x) < min(c.x,d.x) || max(c.x,d.x) < min(a.x,b.x)
            || max(a.y,b.y) < min(c.y,d.y) || max(c.y,d.y) < min(a.y,b.y) { return false }
        if try onSegment(a,c,d) || onSegment(b,c,d) || onSegment(c,a,b) || onSegment(d,a,b) { return true }
        let ac = try HoleV2Dyadic.sign(a,b,c), ad = try HoleV2Dyadic.sign(a,b,d)
        let ca = try HoleV2Dyadic.sign(c,d,a), cb = try HoleV2Dyadic.sign(c,d,b)
        return ac * ad < 0 && ca * cb < 0
    }
    private static func winding(_ p: Vector2, _ loop: [Int], _ q: [Vector2]) throws -> Int? {
        var result = 0
        for e in edges(loop) {
            let a=q[e.a],b=q[e.b]
            if try onSegment(p,a,b) { return nil }
            if a.y <= p.y, b.y > p.y, try HoleV2Dyadic.sign(a,b,p) > 0 { result += 1 }
            if a.y > p.y, b.y <= p.y, try HoleV2Dyadic.sign(a,b,p) < 0 { result -= 1 }
        }
        return result
    }
    private static func cross(_ a: Vector2, _ b: Vector2) throws -> HoleV2Dyadic {
        try HoleV2Dyadic(a.x).multiplied(HoleV2Dyadic(b.y))
            .subtracting(HoleV2Dyadic(a.y).multiplied(HoleV2Dyadic(b.x)))
    }
    static func check(points: [SIMD2<Float>], triangles: [[Int]], loops: [[Int]]) throws -> Receipt {
        guard (1...maximumVertices).contains(points.count),
              (1...maximumTriangles).contains(triangles.count), loops.count == 2,
              loops.allSatisfy({ (3...maximumBoundaryVertices).contains($0.count) }) else { throw Failure.bounds }
        let members = loops.flatMap { $0 }
        guard members.count <= maximumBoundaryVertices else { throw Failure.bounds }
        guard Set(members).count == members.count,
              members.allSatisfy({ points.indices.contains($0) }) else { throw Failure.loopMembership }
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw Failure.nonfinite }
        let n=points.count, boundary=Set(members)
        var incidence=[Edge:[Edge]](),links=Array(repeating: [(Int,Int)](), count:n)
        var faces=Set<Face>(),used=Set<Int>()
        for t in triangles {
            guard t.count == 3, Set(t).count == 3, t.allSatisfy({ points.indices.contains($0) }),
                  faces.insert(Face(t)).inserted else { throw Failure.faceTopology }
            used.formUnion(t)
            for k in 0..<3 {
                let e=Edge(a:t[k],b:t[(k+1)%3]); incidence[e.undirected,default:[]].append(e)
                guard incidence[e.undirected]!.count <= 2 else { throw Failure.edgeIncidence }
                links[t[k]].append((t[(k+1)%3],t[(k+2)%3]))
            }
        }
        let expected=Set(loops.flatMap(edges));var exposed=Set<Edge>(),adjacency=[Int:Set<Int>]()
        for (key, entries) in incidence {
            if entries.count == 1 { exposed.insert(entries[0]) }
            else if entries.count != 2 || entries[0] != entries[1].reverse { throw Failure.edgeIncidence }
            adjacency[key.a,default:[]].insert(key.b);adjacency[key.b,default:[]].insert(key.a)
        }
        guard exposed == expected, used == Set(0..<n), n-incidence.count+triangles.count == 0 else { throw Failure.eulerBoundary }
        guard reach(adjacency,from:0).count == n else { throw Failure.disconnected }
        for v in 0..<n {
            var link=[Int:Set<Int>]()
            for (a,b) in links[v] { link[a,default:[]].insert(b);link[b,default:[]].insert(a) }
            guard let first=link.keys.min(),reach(link,from:first).count == link.count else { throw Failure.vertexLink }
            let degrees=link.values.map { $0.count }
            guard degrees.allSatisfy({ $0 == 1 || $0 == 2 }),
                  degrees.filter({ $0 == 1 }).count == (boundary.contains(v) ? 2 : 0) else { throw Failure.vertexLink }
        }
        let q=points.map { Vector2(x:Double($0.x),y:Double($0.y)) }
        let tol=PreparedApprovedHoleGeometry.areaTolerance
        var pairs=0,minimum=Double.infinity
        do {
            // Keep existing tolerance semantics; exact checks below supplement them.
            let domain=try OrientedBoundaryDomain(outer:loops[0],holes:[loops[1]])
            try domain.validate(in:q,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:tol)
            var loopSum=try HoleV2Dyadic(0)
            for (index, loop) in loops.enumerated() {
                var area=try HoleV2Dyadic(0)
                for k in loop.indices {
                    let a=q[loop[k]],b=q[loop[(k+1)%loop.count]],previous=q[loop[(k+loop.count-1)%loop.count]]
                    area=try area.adding(cross(a,b))
                    if try onSegment(b,previous,a) || onSegment(previous,a,b) { throw Failure.boundaryGeometry }
                }
                let oriented=index == 0 ? area : area.negated()
                guard try oriented.subtracting(HoleV2Dyadic(2*tol)).sign > 0 else { throw Failure.boundaryGeometry }
                loopSum=try loopSum.adding(area)
            }
            let boundaryEdges=loops.enumerated().flatMap { ci, ids in edges(ids).map { (ci,$0) } }
            for i in boundaryEdges.indices {
                for j in (i+1)..<boundaryEdges.count {
                    pairs += 1;guard pairs <= maximumBoundaryPairs else { throw Failure.bounds }
                    let (ci,a)=boundaryEdges[i],(cj,b)=boundaryEdges[j]
                    if ci == cj && (a.a == b.b || a.b == b.a) { continue }
                    if try intersects(q[a.a],q[a.b],q[b.a],q[b.b]) { throw Failure.boundaryGeometry }
                }
            }
            guard try winding(q[loops[1][0]],loops[0],q) == 1,
                  try loopSum.subtracting(HoleV2Dyadic(2*tol)).sign > 0 else { throw Failure.boundaryGeometry }
            var faceSum=try HoleV2Dyadic(0)
            for t in triangles {
                let a=q[t[0]],b=q[t[1]],c=q[t[2]]
                let determinant=(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)
                let exact=try HoleV2Dyadic.orientation(a,b,c)
                guard determinant.isFinite,determinant > tol,
                      try exact.subtracting(HoleV2Dyadic(tol)).sign > 0 else { throw Failure.nonpositiveFace }
                minimum=min(minimum,determinant);faceSum=try faceSum.adding(exact)
            }
            guard try faceSum.subtracting(loopSum).sign == 0 else { throw Failure.exactPartition }
        } catch let failure as Failure { throw failure }
          catch is HoleV2Dyadic.Failure { throw Failure.arithmetic }
          catch { throw Failure.boundaryGeometry }
        var data=Data(version.utf8)
        func word(_ value:UInt64) { var x=value.bigEndian;withUnsafeBytes(of:&x) { data.append(contentsOf:$0) } }
        word(UInt64(n));for p in points { word(UInt64(p.x.bitPattern));word(UInt64(p.y.bitPattern)) }
        for rows in [triangles,loops] { word(UInt64(rows.count));for row in rows { word(UInt64(row.count));for i in row { word(UInt64(i)) } } }
        let digest=SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        return Receipt(minimumDoubleArea:minimum,vertexCount:n,triangleCount:triangles.count,
            loopCounts:loops.map { $0.count },boundaryPairChecks:pairs,exactDyadicPositive:true,
            exactPartition:true,inputDigest:digest)
    }
}

#endif
