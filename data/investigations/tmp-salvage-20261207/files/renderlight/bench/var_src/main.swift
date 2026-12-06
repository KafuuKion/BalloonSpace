import Foundation
var calls = 0
var files = CommandLine.arguments.dropFirst().map(loadRL)
var t: UInt64 = 0
for _ in 0..<2 { for f in files { for fr in f.frames { let t0 = now(); _ = f1vReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops); t += now() - t0; calls += 1 } } }
print(String(format: "%.1f us/call", Double(t) / Double(calls) / 1e3))
