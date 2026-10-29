#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Explicit oriented fluid cycles and a separate membrane edge set.
/// No inventory, material or archive permission follows from this geometry value.
public struct RegionBoundaryDomain: Equatable, Sendable {
    public struct Edge: Equatable, Hashable, Sendable {
        public let start:Int; public let end:Int
        public init(start:Int,end:Int) {self.start=start;self.end=end}
    }
    public enum Failure:Error {case invalidTopology,invalidPositions}
    public let cycles:[[Int]]
    public let membraneEdges:[Edge]
    public let vertexCount:Int
    public init(cycles:[[Int]],membraneEdges:[Edge],vertexCount:Int) throws {
        let members=cycles.flatMap{$0}
        guard vertexCount>=3,!cycles.isEmpty,cycles.allSatisfy({$0.count>=3}),
              Set(members).count==members.count,members.allSatisfy({(0..<vertexCount).contains($0)}),
              Set(membraneEdges).count==membraneEdges.count,!membraneEdges.isEmpty else {throw Failure.invalidTopology}
        let signedEdges=Set(cycles.flatMap {ids in ids.indices.map{Edge(start:ids[$0],end:ids[($0+1)%ids.count])}})
        guard membraneEdges.allSatisfy({signedEdges.contains($0)}) else {throw Failure.invalidTopology}
        self.cycles=cycles;self.membraneEdges=membraneEdges;self.vertexCount=vertexCount
    }
    /// Caller preserves the independent final-boundary topology/mesh guard.
    public func signedArea(in p:[Vector2])->Double {
        guard p.count==vertexCount,p.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {return .nan}
        let origin=p[cycles[0][0]];var area=0.0
        for ids in cycles {for k in ids.indices {let a=p[ids[k]]-origin,b=p[ids[(k+1)%ids.count]]-origin;area += a.cross(b)*0.5}}
        return area
    }
    public func gradient(in p:[Vector2])->[Vector2] {
        guard p.count==vertexCount,p.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {return Array(repeating:Vector2(x:.nan,y:.nan),count:vertexCount)}
        var g=Array(repeating:Vector2.zero,count:vertexCount)
        for ids in cycles {for k in ids.indices {
            let i=ids[k],prev=ids[(k+ids.count-1)%ids.count],next=ids[(k+1)%ids.count]
            g[i]=Vector2(x:0.5*(p[next].y-p[prev].y),y: -0.5*(p[next].x-p[prev].x))
        }}
        return g
    }
    public func perimeter(in p:[Vector2])->Double {
        guard p.count==vertexCount else {return .nan}
        return membraneEdges.reduce(0){$0+p[$1.start].distance(to:p[$1.end])}
    }
    /// Strict fluid interior: every boundary, virtual root cap and hole is excluded.
    public func containsInterior(_ point: Vector2, in positions: [Vector2]) throws -> Bool {
#if (BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
        guard positions.count == vertexCount else { throw Failure.invalidPositions }
        let domain = try OrientedBoundaryDomain(outer: cycles[0], holes: Array(cycles.dropFirst()))
        return try domain.containsInterior(point, in: positions)
#else
        throw Failure.invalidTopology
#endif
    }
    public func validateSuccessors(_ next:[Int]) throws {
        guard next.count==vertexCount,membraneEdges.allSatisfy({next[$0.start]==$0.end}) else {throw Failure.invalidTopology}
    }
}
#endif
