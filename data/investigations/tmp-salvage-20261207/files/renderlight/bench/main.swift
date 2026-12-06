import Foundation
import simd

// usage: bench <rlin files...>   env REPS (timing repeats per frame, default 3), STRIDE (frame stride, default 1)
let files = Array(CommandLine.arguments.dropFirst())
let reps = Int(ProcessInfo.processInfo.environment["REPS"] ?? "3")!
let stride = Int(ProcessInfo.processInfo.environment["STRIDE"] ?? "1")!
var allBase = 0.0, allNew = 0.0, allCalls = 0
var worstNormal: Float = 0
for path in files {
    let f = loadRL(path)
    var tBase = 0.0, tNew = 0.0, calls = 0
    var maxDistDiff = 0.0, maxRel = 0.0, maxNormalDiff: Float = 0, prodMismatch = 0
    var worstAt = ""
    for (fi, fr) in f.frames.enumerated() where fi % stride == 0 {
        let positions = fr.positions.map { Vector2(x: Double($0.x), y: Double($0.y)) }
        var base: [Double] = [], new: [Float] = []
        for r in 0..<reps {
            if r % 2 == 0 {
                let t0 = now(); base = r141CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops); let t1 = now()
                new = f1ReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops); let t2 = now()
                tBase += Double(t1 - t0); tNew += Double(t2 - t1)
            } else {
                let t0 = now(); new = f1ReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops); let t1 = now()
                base = r141CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops); let t2 = now()
                tNew += Double(t1 - t0); tBase += Double(t2 - t1)
            }
            calls += 1
        }
        for i in 0..<base.count {
            let d = abs(base[i] - Double(new[i]))
            if d > maxDistDiff { maxDistDiff = d }
            if (base[i] < 0) != (new[i] < 0) && base[i] != 0 { print("sign diff", f.name, fi, i, base[i], new[i]) }
        }
        var vb = fr.positions.map { BalloonMeshBuffers.Vertex(position: $0, inPlaneNormal: .zero) }
        var vn = vb
        r141ApplyCoherentNormals(to: &vb, positions: positions, triangles: f.triangles, distance: base)
        r141ApplyCoherentNormals(to: &vn, positions: positions, triangles: f.triangles, distance: new.map(Double.init))
        for i in 0..<vb.count {
            if vb[i].inPlaneNormal != fr.normals[i] { prodMismatch += 1 }
            let d = simd_length(vb[i].inPlaneNormal - vn[i].inPlaneNormal)
            if d > maxNormalDiff { maxNormalDiff = d; worstAt = "frame \(fi) \(phaseNames[max(fr.phase, 0)]) v\(i)" }
        }
        _ = maxRel
    }
    worstNormal = max(worstNormal, maxNormalDiff)
    allBase += tBase; allNew += tNew; allCalls += calls
    print(String(format: "%-20@ frames %4d: base %7.1f us  new %7.1f us  (%.2fx)  max|dd| %.2e m  max|dn| %.2e (%@)  prodNormalMismatch %d",
                 f.name as NSString, f.frames.count, tBase / Double(calls) / 1e3, tNew / Double(calls) / 1e3, tBase / tNew,
                 maxDistDiff, Double(maxNormalDiff), worstAt as NSString, prodMismatch))
}
print(String(format: "all: base %.1f us/call new %.1f us/call (%.2fx) worst normal diff %.2e", allBase / Double(allCalls) / 1e3, allNew / Double(allCalls) / 1e3, allBase / allNew, Double(worstNormal)))
