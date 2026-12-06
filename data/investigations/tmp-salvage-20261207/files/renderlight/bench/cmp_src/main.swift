import Foundation
// Robust interleaved timing: per frame, each variant REPS times in rotating order; keep the per-frame minimum.
let reps = Int(ProcessInfo.processInfo.environment["REPS"] ?? "5")!
let names = ["prod", "prod+cellwinding", "X (per-vertex SIMD)", "X2 (vertex-lane SIMD)", "X3 (top-3 lanes)"]
var sums = [Double](repeating: 0, count: names.count), frames = 0, mism = [Int](repeating: 0, count: names.count)
for path in CommandLine.arguments.dropFirst() {
    let f = loadRL(path)
    var fs = [Double](repeating: 0, count: names.count)
    for fr in f.frames {
        let positions = fr.positions.map { Vector2(x: Double($0.x), y: Double($0.y)) }
        var mins = [UInt64](repeating: .max, count: names.count)
        var outs = [[Double]](repeating: [], count: names.count)
        for r in 0..<reps {
            for j in 0..<names.count {
                let v = (j + r) % names.count
                let t0 = now()
                switch v {
                case 0: outs[0] = r141CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops)
                case 1: outs[1] = p2CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops)
                case 2: outs[2] = xReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops)!
                case 3: outs[3] = x2ReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops)!
                default: outs[4] = x3ReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops)!
                }
                mins[v] = min(mins[v], now() - t0)
            }
        }
        for v in 0..<names.count {
            fs[v] += Double(mins[v])
            for i in outs[0].indices where outs[0][i].bitPattern != outs[v][i].bitPattern { mism[v] += 1 }
        }
        frames += 1
    }
    print(f.name, names.indices.map { String(format: "%@ %.1f", names[$0], fs[$0] / Double(f.frames.count) / 1e3) }.joined(separator: " | "), "us/call (per-frame min)")
    for v in 0..<names.count { sums[v] += fs[v] }
}
print("ALL", names.indices.map { String(format: "%@ %.1f us (%.2fx)", names[$0], sums[$0] / Double(frames) / 1e3, sums[0] / sums[$0]) }.joined(separator: " | "), "mismatches", mism)
