import Foundation
import Metal
import BalloonCore

/// Exact-buffer consumer shared by a bounded diagnostic and the eventual admitted App path.
/// It cannot choose an appearance policy, mutate topology, or look up shape-wide indices.
struct SelectedHoleRenderUpload {
    enum Failure: Error { case missing, atlas, allocation }
    let binding: SelectedHoleRenderPayload.Binding
    let transportDigest: String
    let vertices: [BalloonMeshBuffers.Vertex]
    let indices: [UInt32]
    let physicalBoundary: [SIMD2<Float>]
    let loopSizes: [Int]
    let vertexBuffer: MTLBuffer
    let indexBuffer: MTLBuffer
    let vertexCount: Int
    let indexCount: Int

    init(snapshot: BalloonSnapshot, expected: SelectedHoleRenderPayload.Binding,
         registeredAtlasIdentity: String, device: MTLDevice) throws {
        guard let payload = snapshot.selectedHoleRenderPayload else { throw Failure.missing }
        guard registeredAtlasIdentity == expected.atlasIdentity else { throw Failure.atlas }
        let mesh = try payload.meshBuffers(expected: expected, balloonID: snapshot.id,
            shape: snapshot.shape.rawValue, physicalBoundary: snapshot.vertices,
            loopSizes: snapshot.loopSizes, layer: snapshot.layer)
        let vertexBytes = try SelectedHoleRenderPayload.checkedBytes(
            count: mesh.vertices.count, stride: MemoryLayout<BalloonMeshBuffers.Vertex>.stride)
        let indexBytes = try SelectedHoleRenderPayload.checkedBytes(
            count: mesh.indices.count, stride: MemoryLayout<UInt32>.stride)
        let vb = mesh.vertices.withUnsafeBytes { bytes in
            device.makeBuffer(bytes: bytes.baseAddress!, length: vertexBytes, options: .storageModeShared)
        }
        let ib = mesh.indices.withUnsafeBytes { bytes in
            device.makeBuffer(bytes: bytes.baseAddress!, length: indexBytes, options: .storageModeShared)
        }
        guard let vb, let ib else { throw Failure.allocation }
        binding = expected; transportDigest = payload.transportDigest
        vertices = mesh.vertices; indices = mesh.indices
        physicalBoundary = snapshot.vertices; loopSizes = snapshot.loopSizes
        vertexBuffer = vb; indexBuffer = ib
        vertexCount = mesh.vertices.count; indexCount = mesh.indices.count
    }
    /// Caller retains this value through command completion and applies unchanged production
    /// material/uniforms. The paired buffers never route through the mutable shape cache.
    func encodeGeometry(_ encoder: MTLRenderCommandEncoder) {
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: indexCount,
                                      indexType: .uint32, indexBuffer: indexBuffer, indexBufferOffset: 0)
    }
}
