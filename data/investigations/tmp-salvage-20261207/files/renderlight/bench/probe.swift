import Foundation
import simd
// Inspect worst normal-difference vertices: neighbourhood geometry, distances, normals.
func probeCase(_ f: RLFile, _ fi: Int, _ v: Int) {
    let fr = f.frames[fi]
    let positions = fr.positions.map { Vector2(x: Double($0.x), y: Double($0.y)) }
    let base = r141CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops)
    let new = f1ReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops)
    var vb = fr.positions.map { BalloonMeshBuffers.Vertex(position: $0, inPlaneNormal: .zero) }
    var vn = vb
    r141ApplyCoherentNormals(to: &vb, positions: positions, triangles: f.triangles, distance: base)
    r141ApplyCoherentNormals(to: &vn, positions: positions, triangles: f.triangles, distance: new.map(Double.init))
    print("\(f.name) frame \(fi) \(phaseNames[fr.phase]) v\(v) (boundary \(fr.boundary.count)) pos \(fr.positions[v]) nOld \(vb[v].inPlaneNormal) nNew \(vn[v].inPlaneNormal)")
    for t in f.triangles where t.contains(v) {
        let e1 = positions[t[1]] - positions[t[0]], e2 = positions[t[2]] - positions[t[0]]
        print(String(format: "  tri %@ area %.3e  d_old %@  d_new %@", "\(t)" as NSString, abs(e1.cross(e2)) / 2,
                     t.map { String(format: "%.3e", base[$0]) }.joined(separator: ",") as NSString,
                     t.map { String(format: "%.3e", Double(new[$0])) }.joined(separator: ",") as NSString))
    }
    // previous/next frame normals at v (exact path), to see whether the exact normal is itself unstable
    for g in max(0, fi - 2)...min(f.frames.count - 1, fi + 2) {
        let p = f.frames[g].positions.map { Vector2(x: Double($0.x), y: Double($0.y)) }
        let d = r141CurrentReferenceDistances(positions: p, boundary: f.frames[g].boundary, loopSizes: f.loops)
        var w = f.frames[g].positions.map { BalloonMeshBuffers.Vertex(position: $0, inPlaneNormal: .zero) }
        r141ApplyCoherentNormals(to: &w, positions: p, triangles: f.triangles, distance: d)
        print("  exact frame \(g): n \(w[v].inPlaneNormal) |n| \(simd_length(w[v].inPlaneNormal))")
    }
}
