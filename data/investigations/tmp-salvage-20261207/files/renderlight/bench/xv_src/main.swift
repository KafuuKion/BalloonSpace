import Foundation
let files = CommandLine.arguments.dropFirst().map(loadRL)
var best = UInt64.max
for _ in 0..<3 {
    var total: UInt64 = 0
    for f in files { for fr in f.frames { let t0 = now(); _ = xvReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops); total += now() - t0 } }
    best = min(best, total)
}
print(String(format: "%.1f us/call", Double(best) / Double(files.map(\.frames.count).reduce(0, +)) / 1e3))
