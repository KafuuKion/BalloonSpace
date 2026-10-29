#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
#if (BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Shared geometry-only extraction from the reviewed ordinary144 preparation.
/// No resource selection, physical law, owner graph or family admission.
public enum HoleGeometryKernel {
    public enum Failure: Error { case topology(String) }
    public struct Frames: Decodable, Equatable, Sendable {
        public let deflated: [Vector2]
        public let standard: [Vector2]
        public let max: [Vector2]
    }
    public struct Loop: Decodable, Equatable, Sendable {
        public let kind: String
        public let start: Int
        public let count: Int
    }
    public struct Nozzle: Decodable, Equatable, Sendable {
        public let regionName: String
        public let vertices: [Int]
        public let knot: [Int]
        public let lips: [Int]
        public let axis: Vector2
    }
    public struct Weights: Decodable, Equatable, Sendable {
        public let indices: [Int]
        public let weights: [Double]
    }
    public struct Mapping: Decodable, Equatable, Sendable {
        public let triangles: [[Int]]
        public let interiorPoints: [Vector2]
        public let meanValueWeights: [Weights]
        public let boundaryDistance: [Double]
        public let uv: [Vector2]
    }
    public struct AreaTable: Equatable, Sendable {
        public let regionName: String
        public let values: [Double]
    }
    public struct Edge: Hashable, Sendable {
        public let a: Int
        public let b: Int
        fileprivate var reversed: Edge { Edge(a: b, b: a) }
        fileprivate var undirected: Edge { a < b ? self : reversed }
    }
    public struct TopologyReceipt: Equatable, Sendable {
        public let vertices: Int
        public let triangles: Int
        public let uniqueEdges: Int
        public let exposedEdges: Int
        public let eulerCharacteristic: Int
    }
    static func finite(_ p: Vector2) -> Bool { p.x.isFinite && p.y.isFinite }
    static func interpolate(_ frames: Frames, _ s: Double) -> [Vector2] {
        // Exact approved stored keyframes at their endpoints; no subtraction/addition round trip.
        if s == -1 { return frames.deflated }
        if s == 0 { return frames.standard }
        if s == 1 { return frames.max }
        let a = s <= 0 ? frames.deflated : frames.standard
        let b = s <= 0 ? frames.standard : frames.max
        let t = s <= 0 ? s + 1 : s
        return zip(a, b).map { $0 + ($1 - $0) * t }
    }
    static func map(_ boundary: [Vector2], mapping: Mapping, float: Bool) -> [Vector2] {
        let p = float ? boundary.map { Vector2(x: Double(Float($0.x)), y: Double(Float($0.y))) } : boundary
        var mesh = p
        for row in mapping.meanValueWeights {
            if float {
                var x: Float = 0, y: Float = 0
                for (i, w) in zip(row.indices, row.weights) {
                    // Explicit product then sum. Not a compiled Metal/FMA certificate.
                    let px = Float(p[i].x) * Float(w), py = Float(p[i].y) * Float(w)
                    x = x + px; y = y + py
                }
                mesh.append(Vector2(x: Double(x), y: Double(y)))
            } else {
                var q = Vector2.zero
                for (i, w) in zip(row.indices, row.weights) { q += p[i] * w }
                mesh.append(q)
            }
        }
        return mesh
    }
    static func determinant(_ p: [Vector2], _ t: [Int]) -> Double {
        (p[t[1]] - p[t[0]]).cross(p[t[2]] - p[t[0]])
    }
    static func validateTopology(_ triangles: [[Int]], boundary: Set<Edge>, boundaryCount: Int, totalCount: Int) throws -> TopologyReceipt {
        var incidence: [Edge: [Edge]] = [:], used: Set<Int> = [], links = Array(repeating: [Edge](), count: totalCount)
        var triangleKeys: Set<[Int]> = []
        for t in triangles {
            guard t.count == 3, Set(t).count == 3, t.allSatisfy({ (0..<totalCount).contains($0) }), triangleKeys.insert(t.sorted()).inserted else {
                throw Failure.topology( "Malformed, duplicate or out-of-range triangle.")
            }
            used.formUnion(t)
            for k in 0..<3 {
                let e = Edge(a: t[k], b: t[(k + 1) % 3])
                incidence[e.undirected, default: []].append(e)
                links[t[k]].append(Edge(a: t[(k + 1) % 3], b: t[(k + 2) % 3]))
            }
        }
        var exposed: Set<Edge> = []
        for edges in incidence.values {
            if edges.count == 1 { exposed.insert(edges[0]) }
            else if edges.count != 2 || edges[0] != edges[1].reversed {
                throw Failure.topology( "Edge incidence is not an oriented two-manifold.")
            }
        }
        guard used == Set(0..<totalCount), exposed == boundary, totalCount - incidence.count + triangles.count == 0 else {
            throw Failure.topology( "Wrong annulus Euler characteristic or physical boundary exposure.")
        }
        var adjacency = Array(repeating: Set<Int>(), count: totalCount)
        for edge in incidence.keys { adjacency[edge.a].insert(edge.b); adjacency[edge.b].insert(edge.a) }
        var reached: Set<Int> = [], pending = [0]
        while let vertex = pending.popLast() {
            if reached.insert(vertex).inserted { pending += Array(adjacency[vertex]) }
        }
        guard reached.count == totalCount else { throw Failure.topology( "Disconnected full mesh.") }
        // Every vertex link must be one connected path (boundary) or cycle (interior).
        for v in 0..<totalCount {
            var neighbors: [Int: Set<Int>] = [:]
            for e in links[v] { neighbors[e.a, default: []].insert(e.b); neighbors[e.b, default: []].insert(e.a) }
            var seen: Set<Int> = [], stack = [neighbors.keys.first!]
            while let id = stack.popLast() { if seen.insert(id).inserted { stack += Array(neighbors[id]!) } }
            let degrees = neighbors.values.map { $0.count }
            guard seen.count == neighbors.count, degrees.allSatisfy({ $0 == 1 || $0 == 2 }),
                  degrees.filter({ $0 == 1 }).count == (v < boundaryCount ? 2 : 0) else {
                throw Failure.topology( "Disconnected or nonmanifold vertex link.")
            }
        }
        return TopologyReceipt(vertices: totalCount, triangles: triangles.count, uniqueEdges: incidence.count,
                               exposedEdges: exposed.count, eulerCharacteristic: 0)
    }
}
#endif
#endif
