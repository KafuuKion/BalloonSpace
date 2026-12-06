import Foundation
var calls = 0
for path in CommandLine.arguments.dropFirst() {
    let f = loadRL(path)
    for fr in f.frames { _ = f1tReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops); calls += 1 }
}
let names = ["setup", "grid", "qsearch", "candidates", "-", "winding", "cells total"]
for (i, n) in names.enumerated() where n != "-" { print(String(format: "%@ %.1f us/call", n, Double(phaseT[i]) / Double(calls) / 1e3)) }
print("candidates per cell", Double(candTotal) / Double(cellTotal), "cells per call", Double(cellTotal) / Double(calls))
