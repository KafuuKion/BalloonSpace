import Foundation
var calls = 0
let files = CommandLine.arguments.dropFirst().map(loadRL)
var total: UInt64 = 0
for f in files { for fr in f.frames { let t0 = now(); _ = xtReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops); total += now() - t0; calls += 1 } }
let names = ["edges+buckets", "tree", "grid", "alloc", "cell box/q/spread", "q search", "candidates+groupbox", "cell winding", "vertex loop"]
for (i, n) in names.enumerated() { print(String(format: "%-22@ %6.1f us/call", n as NSString, Double(xtT[i]) / Double(calls) / 1e3)) }
print(String(format: "total %.1f us/call", Double(total) / Double(calls) / 1e3))
