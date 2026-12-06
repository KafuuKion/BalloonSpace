import Foundation
import simd

enum BalloonMeshBuffers { struct Vertex { var position: SIMD2<Float>; var inPlaneNormal: SIMD2<Float> } }

struct RLFrame {
    var phase: Int
    var boundary: [SIMD2<Float>]
    var positions: [SIMD2<Float>]
    var normals: [SIMD2<Float>]
}
struct RLFile {
    var name: String
    var loops: [Int]
    var triangles: [[Int]]
    var frames: [RLFrame]
}
let phaseNames = ["free", "grab", "drag", "release", "squeeze", "hold", "retract", "deflate", "puff1", "puff2", "puff3"]

func loadRL(_ path: String) -> RLFile {
    let data = try! Data(contentsOf: URL(fileURLWithPath: path))
    var off = 4
    func i32() -> Int { let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: Int32.self) }; off += 4; return Int(v) }
    func f32() -> Float { let v = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: Float.self) }; off += 4; return v }
    let nl = i32(); let loops = (0..<nl).map { _ in i32() }
    let nt = i32(); let tris = (0..<nt).map { _ in [i32(), i32(), i32()] }
    let nf = i32()
    var frames: [RLFrame] = []
    for _ in 0..<nf {
        let ph = i32(), nb = i32(), nv = i32()
        let b = (0..<nb).map { _ in SIMD2(f32(), f32()) }
        var p: [SIMD2<Float>] = [], n: [SIMD2<Float>] = []
        p.reserveCapacity(nv); n.reserveCapacity(nv)
        for _ in 0..<nv { p.append(SIMD2(f32(), f32())); n.append(SIMD2(f32(), f32())) }
        frames.append(RLFrame(phase: ph, boundary: b, positions: p, normals: n))
    }
    return RLFile(name: (path as NSString).lastPathComponent, loops: loops, triangles: tris, frames: frames)
}

@inline(__always) func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
