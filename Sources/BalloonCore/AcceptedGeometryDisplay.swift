import Foundation
import CryptoKit

/// Additive, geometry-only seam for the recovered 1.x BalloonCore API.
/// This asset cannot instantiate a SoftBalloon or replace a live collision shape.
public struct AcceptedGeometryDisplayAsset: Sendable {
    public enum Failure: Error { case rejected(String) }
    public enum Scope: Sendable { case isolatedPreview, livePhysicsScene }
    /// Explicit caller-owned shader channels, never inferred from donor historical fields.
    public struct Appearance: Sendable {
        public let lambda: [Float]
        public let regionShape: [Float]
        public init(lambda: [Float], regionShape: [Float]) {
            self.lambda = lambda; self.regionShape = regionShape
        }
    }
    public struct Nozzle: Decodable, Sendable {
        public let axis: Vector2
        public let vertices: [Int]
        public let lips: [Int]
        public let knot: [Int]
        public let regionName: String
    }
    private struct Point: Decodable, Sendable { let x: Double; let y: Double }
    private struct Weights: Decodable, Sendable { let indices: [Int]; let weights: [Double] }
    private struct Keyframes: Decodable, Sendable {
        let deflated: [Point]; let standard: [Point]; let max: [Point]
    }
    private struct Interior: Decodable, Sendable {
        let triangles: [[Int]]; let meanValueWeights: [Weights]
        let interiorPoints: [Point]; let uv: [Point]; let boundaryDistance: [Double]
    }
    /// Deliberate whitelist: lambdaMax, chambers/throats, displacement and metadata
    /// have no field in this decoder and cannot become behavior inputs.
    private struct Payload: Decodable, Sendable {
        let schema: String; let shape: String; let units: String; let vertexCount: Int
        let keyframes: Keyframes; let loops: [LoopInfo]; let nozzle: Nozzle; let interior: Interior
    }
    private struct Contract: Decodable { let physics_contract: String }
    private struct Envelope: Decodable {
        let format: String; let family: String; let geometry_revision: String
        let consumer_contract: Contract; let geometry_payload: Payload
    }
    private struct Identity: Sendable {
        let hash: String; let bytes: Int; let boundary: Int; let interior: Int; let triangles: Int
    }
    private static let identities: [String: Identity] = [
        "round": Identity(hash: "77787f0a5698d1362bb39d6e70983a269cc1e7e4dadc169d2f97ffcd045e9a81", bytes: 217133, boundary: 166, interior: 578, triangles: 1320),
        "heart": Identity(hash: "c467ebaf67a953dadc01f687af2de31f95a018abc662f67eabeca3f94143c91e", bytes: 705268, boundary: 199, interior: 880, triangles: 1957),
        "bunny": Identity(hash: "ac6a2171e82c0a877444a38ee387a3f94d353ed09adeb4dec648203605d15fec", bytes: 1802064, boundary: 235, interior: 982, triangles: 2197),
        "rabbit-cookie": Identity(hash: "c9498f8bc0fe63a66592627da6b3a059940b766ddd0ac96cc1d1280dedc2f447", bytes: 2027243, boundary: 226, interior: 1085, triangles: 2394),
        "donut": Identity(hash: "25ec6b0b44b3b040513e145d490063d680159bd67d60141b06e49b0129f68dfb", bytes: 2903827, boundary: 243, interior: 1175, triangles: 2593),
        "notes": Identity(hash: "84bbf6696a93f645a4f11b499f70c4799494920f27f799fbcb4d7dd1c331781d", bytes: 3929720, boundary: 267, interior: 1145, triangles: 2555),
        "treble": Identity(hash: "773a42ea842cb35a1278b271c8f30a98e4f86bbd0b04422849f1d27efb8edb64", bytes: 3921039, boundary: 285, interior: 1110, triangles: 2505),
    ]
    public static let indexSHA256 = "087316d54b9a5de0efe0df0d290abbfc64ab5dc40bd37c0730bf646dd4d0888f"
    public let family: String
    public let sourceSHA256: String
    public let revision: String
    /// Unmodified opaque provenance; heterogeneous notes metadata is not interpreted.
    public let sourceBytes: Data
    private let payload: Payload
    public var boundaryCount: Int { payload.vertexCount }
    public var vertexCount: Int { boundaryCount + payload.interior.interiorPoints.count }
    public var loops: [LoopInfo] { payload.loops }
    public var nozzle: Nozzle { payload.nozzle }

    public static func load(indexData: Data, resourceData: Data, family: String) throws -> Self {
        guard let identity = identities[family] else { throw Failure.rejected("unknown-family") }
        func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        // Byte admission precedes JSON decoding. Altered/duplicate/nonfinite JSON is rejected
        // by the closed digest gate; callers cannot supply an alternative expected hash.
        guard digest(indexData) == indexSHA256 else { throw Failure.rejected("index-hash") }
        guard resourceData.count == identity.bytes, digest(resourceData) == identity.hash else {
            throw Failure.rejected("resource-hash-or-length")
        }
        let envelope = try JSONDecoder().decode(Envelope.self, from: resourceData)
        let revision = family == "notes" ? "notes-C1-flow-transition-20261013-design-only"
            : "selected-natural-A-L30-W2-20261004"
        let expectedPhysicsContract = family == "notes" ? "unassigned; all earlier lifecycle certificates and 0.2 hash admission remain bound to original approved resource" : "unassigned"
        guard envelope.format == "balloon-selection-geometry/1.0", envelope.family == family,
              envelope.geometry_revision == revision, envelope.consumer_contract.physics_contract == expectedPhysicsContract
        else { throw Failure.rejected("envelope-identity") }
        let asset = Self(family: family, sourceSHA256: identity.hash, revision: revision,
                         sourceBytes: resourceData, payload: envelope.geometry_payload)
        try asset.validate(identity: identity)
        return asset
    }

    private func validate(identity: Identity) throws {
        let p = payload, i = p.interior
        func finite(_ p: Point) -> Bool { p.x.isFinite && p.y.isFinite }
        guard p.schema == "balloonmesh/1.1", p.shape == family,
              p.units == "meters, standard keyframe scaled so the 12in round balloon has diameter 0.3048",
              p.vertexCount == identity.boundary, i.interiorPoints.count == identity.interior,
              i.meanValueWeights.count == identity.interior, i.triangles.count == identity.triangles,
              i.uv.count == vertexCount, i.boundaryDistance.count == vertexCount,
              i.interiorPoints.allSatisfy(finite), i.uv.allSatisfy(finite),
              i.boundaryDistance.allSatisfy({ $0.isFinite && $0 >= 0 })
        else { throw Failure.rejected("geometry-count-or-units") }
        for points in [p.keyframes.deflated, p.keyframes.standard, p.keyframes.max] {
            guard points.count == boundaryCount, points.allSatisfy(finite) else {
                throw Failure.rejected("keyframe")
            }
        }
        var end = 0
        for (j, loop) in p.loops.enumerated() {
            guard loop.start == end, loop.count >= 3, loop.count <= boundaryCount - end,
                  loop.kind == (j == 0 ? .outer : .hole) else { throw Failure.rejected("loop") }
            end += loop.count
        }
        guard end == boundaryCount, p.loops.count == (["donut", "treble"].contains(family) ? 2 : 1),
              let outer = p.loops.first else { throw Failure.rejected("loop-coverage") }
        let n = outer.count
        guard p.nozzle.vertices == [n-3,n-2,n-1,0,1,2], p.nozzle.lips == [n-1,0],
              p.nozzle.knot == [n-2,1], p.nozzle.axis.x == 0, p.nozzle.axis.y == -1,
              p.nozzle.regionName == "nozzle" else { throw Failure.rejected("nozzle") }
        for w in i.meanValueWeights {
            guard !w.indices.isEmpty, w.indices.count == w.weights.count,
                  Set(w.indices).count == w.indices.count,
                  w.indices.allSatisfy({ $0 >= 0 && $0 < boundaryCount }),
                  w.weights.allSatisfy({ $0.isFinite }), abs(w.weights.reduce(0,+)-1) < 1e-10
            else { throw Failure.rejected("weights") }
        }
        guard i.triangles.allSatisfy({ $0.count == 3 && Set($0).count == 3 &&
            $0.allSatisfy({ $0 >= 0 && $0 < vertexCount }) }) else { throw Failure.rejected("triangles") }
        let reconstructed = reconstruct(p.keyframes.standard)
        for (a,b) in zip(reconstructed, i.interiorPoints) {
            guard abs(a.x-b.x) < 2e-14, abs(a.y-b.y) < 2e-14 else { throw Failure.rejected("standard-mapping") }
        }
        for position in [0.0, 1.0, 2.0] { try validateTriangles(points(at: position)) }
    }

    private func reconstruct(_ boundary: [Point]) -> [Point] {
        payload.interior.meanValueWeights.map { w in
            var x = 0.0, y = 0.0
            for (index, weight) in zip(w.indices, w.weights) {
                x += boundary[index].x * weight; y += boundary[index].y * weight
            }
            return Point(x: x, y: y)
        }
    }
    private func points(at position: Double) throws -> [Point] {
        guard position.isFinite, position >= 0, position <= 2 else { throw Failure.rejected("display-position") }
        let frames = [payload.keyframes.deflated, payload.keyframes.standard, payload.keyframes.max]
        if position == 1 { return frames[1] + payload.interior.interiorPoints }
        if position == 0 || position == 2 {
            let boundary = frames[Int(position)]
            return boundary + reconstruct(boundary)
        }
        let lo = position < 1 ? 0 : 1, t = position < 1 ? position : position - 1
        let boundary = zip(frames[lo],frames[lo+1]).map { a,b in
            Point(x: (1-t)*a.x+t*b.x, y: (1-t)*a.y+t*b.y)
        }
        return boundary + reconstruct(boundary)
    }
    private func validateTriangles(_ points: [Point]) throws {
        for t in payload.interior.triangles {
            let a = points[t[0]], b = points[t[1]], c = points[t[2]]
            let area = (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)
            guard area.isFinite, area > 0 else { throw Failure.rejected("nonpositive-triangle") }
        }
    }

    /// Actual 1.x buffer seam. Only isolated preview is supported: do not publish
    /// these positions beside a different live collision/picking/nozzle snapshot.
    /// `position` selects geometry references (0=D,1=N,2=MAX); it is not fill/pressure.
    /// No world transform, smoothing, subdivision or legacy window projection occurs.
    public func makeBuffers(scope: Scope, balloonID: BalloonID, layer: BalloonLayer,
                            position: Double, appearance: Appearance) throws -> BalloonMeshBuffers {
        guard case .isolatedPreview = scope else { throw Failure.rejected("live-physics-mapping-unassigned") }
        guard appearance.lambda.count == vertexCount, appearance.regionShape.count == vertexCount,
              appearance.lambda.allSatisfy({ $0.isFinite && $0 > 0 }),
              appearance.regionShape.allSatisfy({ $0.isFinite }) else { throw Failure.rejected("appearance-channels") }
        let points = try points(at: position)
        try validateTriangles(points)
        var vertices: [BalloonMeshBuffers.Vertex] = []
        vertices.reserveCapacity(vertexCount)
        for j in points.indices {
            let p = points[j], uv = payload.interior.uv[j]
            let vertex = BalloonMeshBuffers.Vertex(position: SIMD2(Float(p.x),Float(p.y)),
                uv: SIMD2(Float(uv.x),Float(uv.y)), lambda: appearance.lambda[j],
                boundaryDistance: Float(payload.interior.boundaryDistance[j]), regionShape: appearance.regionShape[j])
            guard vertex.position.x.isFinite, vertex.position.y.isFinite, vertex.uv.x.isFinite,
                  vertex.uv.y.isFinite, vertex.boundaryDistance.isFinite else { throw Failure.rejected("float-overflow") }
            vertices.append(vertex)
        }
        // Verify actual cast-to-Float geometry, rather than assuming Double acceptance transfers.
        var gradients = [SIMD2<Float>](repeating: .zero, count: vertexCount)
        for t in payload.interior.triangles {
            let a = vertices[t[0]], b = vertices[t[1]], c = vertices[t[2]]
            let e1 = b.position-a.position, e2 = c.position-a.position
            let exactCastDet = (Double(b.position.x)-Double(a.position.x))*(Double(c.position.y)-Double(a.position.y))
                - (Double(b.position.y)-Double(a.position.y))*(Double(c.position.x)-Double(a.position.x))
            guard exactCastDet > 0 else { throw Failure.rejected("nonpositive-float-triangle") }
            let det = e1.x*e2.y-e1.y*e2.x
            // Match the existing 1.x gradient normal convention, using accepted topology.
            if abs(det) >= 1e-12 {
                let d1 = b.boundaryDistance-a.boundaryDistance, d2 = c.boundaryDistance-a.boundaryDistance
                let g = SIMD2<Float>((d1*e2.y-d2*e1.y)/det,(d2*e1.x-d1*e2.x)/det) * (abs(det)*0.5)
                for j in t { gradients[j] += g }
            }
        }
        for j in vertices.indices {
            let g = gradients[j], length = (g.x*g.x+g.y*g.y).squareRoot()
            let normal: SIMD2<Float> = length > 1e-9 ? -g/length : .zero
            guard normal.x.isFinite, normal.y.isFinite else { throw Failure.rejected("normal-nonfinite") }
            vertices[j].inPlaneNormal = normal
        }
        return BalloonMeshBuffers(vertices: vertices,
            indices: payload.interior.triangles.flatMap { $0.map { UInt32($0) } }, balloonID: balloonID, layer: layer)
    }
}
