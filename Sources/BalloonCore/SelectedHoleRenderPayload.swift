import Foundation
import CryptoKit

/// Immutable transport only. This type does not grant owner, geometry or visual authority.
/// Construction stays inside BalloonCore; an authorized publication bridge is deliberately
/// absent until the selected owner and final appearance policy are separately accepted.
public struct SelectedHoleRenderPayload: Equatable, Sendable {
    public struct Binding: Equatable, Sendable {
        public let balloonID: BalloonID
        public let shape: String
        public let incarnation: UUID
        public let revision: UInt64
        public let committedRoot: String
        public let sourceIdentity: String
        public let atlasIdentity: String
        public let referenceIdentity: String
        public let policyIdentity: String
        public let materialIdentity: String
        public let geometryDigest: String
        public let attributeDigest: String
        public let readbackDigest: String
    }
    public enum Failure: Error, Equatable {
        case identity, counts, index, nonfinite, physicalBoundary, stale, overflow
    }
    public let binding: Binding
    public let physicalBoundary: [SIMD2<Float>]
    public let loopSizes: [Int]
    public let worldFloat: [SIMD2<Float>]
    public let uvFloat: [SIMD2<Float>]
    public let indices: [UInt32]
    public let lambda: [Float]
    public let regionShape: [Float]
    public let boundaryDistance: [Float]
    /// Hash of exact transported Float bit patterns and ordered indices, not a V5 certificate.
    public let transportDigest: String
    #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
    public private(set) var geometricLineage: SelectedHoleRenderLineage? = nil
    #endif

    init(binding: Binding, physicalBoundary: [SIMD2<Float>], loopSizes: [Int],
         worldFloat: [SIMD2<Float>], uvFloat: [SIMD2<Float>], indices: [UInt32],
         lambda: [Float], regionShape: [Float], boundaryDistance: [Float]) throws {
        guard ["donut", "treble"].contains(binding.shape),
              [binding.committedRoot, binding.sourceIdentity, binding.atlasIdentity,
               binding.referenceIdentity, binding.policyIdentity, binding.materialIdentity,
               binding.geometryDigest, binding.attributeDigest, binding.readbackDigest]
                .allSatisfy({ !$0.isEmpty }) else { throw Failure.identity }
        let count = worldFloat.count
        guard count > 0, count <= Int(UInt32.max), physicalBoundary.count <= count,
              loopSizes.count == 2, loopSizes.allSatisfy({ $0 >= 3 }),
              uvFloat.count == count, lambda.count == count, regionShape.count == count,
              boundaryDistance.count == count, !indices.isEmpty, indices.count % 3 == 0
        else { throw Failure.counts }
        var boundaryCount = 0
        for size in loopSizes {
            let sum = boundaryCount.addingReportingOverflow(size)
            guard !sum.overflow else { throw Failure.overflow }; boundaryCount = sum.partialValue
        }
        guard boundaryCount == physicalBoundary.count else { throw Failure.counts }
        guard indices.allSatisfy({ Int($0) < count }) else { throw Failure.index }
        guard worldFloat.allSatisfy(Self.finite), uvFloat.allSatisfy(Self.finite),
              physicalBoundary.allSatisfy(Self.finite),
              lambda.allSatisfy({ $0.isFinite }), regionShape.allSatisfy({ $0.isFinite }),
              boundaryDistance.allSatisfy({ $0.isFinite }) else { throw Failure.nonfinite }
        guard Self.sameBits(physicalBoundary, Array(worldFloat.prefix(boundaryCount)))
        else { throw Failure.physicalBoundary }
        _ = try Self.checkedBytes(count: count, stride: MemoryLayout<BalloonMeshBuffers.Vertex>.stride)
        _ = try Self.checkedBytes(count: indices.count, stride: MemoryLayout<UInt32>.stride)
        self.binding = binding; self.physicalBoundary = physicalBoundary; self.loopSizes = loopSizes
        self.worldFloat = worldFloat; self.uvFloat = uvFloat; self.indices = indices
        self.lambda = lambda; self.regionShape = regionShape; self.boundaryDistance = boundaryDistance
        var bytes = Data("selected-hole-render-transport/1".utf8)
        func word(_ value: UInt64) { var x = value.bigEndian; withUnsafeBytes(of: &x) { bytes.append(contentsOf: $0) } }
        func string(_ value: String) { let data = Data(value.utf8); word(UInt64(data.count)); bytes.append(data) }
        string(String(binding.balloonID)); string(binding.shape); string(binding.incarnation.uuidString)
        word(binding.revision)
        for value in [binding.committedRoot, binding.sourceIdentity, binding.atlasIdentity,
                      binding.referenceIdentity, binding.policyIdentity, binding.materialIdentity,
                      binding.geometryDigest, binding.attributeDigest, binding.readbackDigest] { string(value) }
        word(UInt64(loopSizes.count)); for size in loopSizes { word(UInt64(size)) }
        for points in [physicalBoundary, worldFloat, uvFloat] {
            word(UInt64(points.count)); for p in points { word(UInt64(p.x.bitPattern)); word(UInt64(p.y.bitPattern)) }
        }
        for values in [lambda, regionShape, boundaryDistance] {
            word(UInt64(values.count)); for value in values { word(UInt64(value.bitPattern)) }
        }
        word(UInt64(indices.count)); for index in indices { word(UInt64(index)) }
        transportDigest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
    private static func finite(_ p: SIMD2<Float>) -> Bool { p.x.isFinite && p.y.isFinite }
    private static func sameBits(_ a: [SIMD2<Float>], _ b: [SIMD2<Float>]) -> Bool {
        guard a.count == b.count else { return false }
        return a.indices.allSatisfy { a[$0].x.bitPattern == b[$0].x.bitPattern && a[$0].y.bitPattern == b[$0].y.bitPattern }
    }
    public static func checkedBytes(count: Int, stride: Int) throws -> Int {
        guard count >= 0, stride > 0 else { throw Failure.overflow }
        let result = count.multipliedReportingOverflow(by: stride)
        guard !result.overflow else { throw Failure.overflow }; return result.partialValue
    }
    /// Expected binding must come from the same authorized publication, independently of this payload.
    /// A caller copying `binding` from this payload proves transport only, never freshness/authority.
    public func meshBuffers(expected: Binding, balloonID: BalloonID, shape: String,
                            physicalBoundary: [SIMD2<Float>], loopSizes: [Int],
                            layer: BalloonLayer) throws -> BalloonMeshBuffers {
        guard expected == binding, balloonID == binding.balloonID, shape == binding.shape
        else { throw Failure.stale }
        guard Self.sameBits(physicalBoundary, self.physicalBoundary), loopSizes == self.loopSizes
        else { throw Failure.physicalBoundary }
        var verts = worldFloat.indices.map { i in
            BalloonMeshBuffers.Vertex(position: worldFloat[i], uv: uvFloat[i], lambda: lambda[i],
                                      boundaryDistance: boundaryDistance[i], regionShape: regionShape[i])
        }
        // Same production Float formula/order/thresholds; only the triangle source is dynamic.
        var grad = [SIMD2<Float>](repeating: .zero, count: verts.count)
        for start in stride(from: 0, to: indices.count, by: 3) {
            let i0 = Int(indices[start]), i1 = Int(indices[start + 1]), i2 = Int(indices[start + 2])
            let p0 = verts[i0].position, p1 = verts[i1].position, p2 = verts[i2].position
            let f0 = verts[i0].boundaryDistance, f1 = verts[i1].boundaryDistance, f2 = verts[i2].boundaryDistance
            let e1 = p1 - p0, e2 = p2 - p0
            let det = e1.x * e2.y - e1.y * e2.x
            if abs(det) < 1e-12 { continue }
            let d1 = f1 - f0, d2 = f2 - f0
            let g = SIMD2<Float>((d1 * e2.y - d2 * e1.y) / det, (d2 * e1.x - d1 * e2.x) / det)
            let w = abs(det) * 0.5
            grad[i0] += g * w; grad[i1] += g * w; grad[i2] += g * w
        }
        for i in 0..<verts.count {
            let g = grad[i]
            let len = (g.x * g.x + g.y * g.y).squareRoot()
            verts[i].inPlaneNormal = len > 1e-9 ? SIMD2(-g.x / len, -g.y / len) : SIMD2(0, 0)
            guard Self.finite(verts[i].inPlaneNormal), Self.finite(g), len.isFinite
            else { throw Failure.nonfinite }
        }
        return BalloonMeshBuffers(vertices: verts, indices: indices, balloonID: balloonID, layer: layer)
    }
    #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
    func attachingGeometricLineage(_ lineage: SelectedHoleRenderLineage) throws -> Self {
        guard geometricLineage == nil, lineage.geometryDigest == binding.geometryDigest else {throw Failure.identity}
        var copy=self;copy.geometricLineage=lineage;return copy
    }
    public var finalVisualTransportDigest: String {
        guard let lineage=geometricLineage else {return transportDigest}
        return SHA256.hash(data:Data((transportDigest+"/"+lineage.digest).utf8)).map{String(format:"%02x",$0)}.joined()
    }
    #endif

}
