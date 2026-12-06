import Foundation
// usage: xbench <rlin...>  env REPS STRIDE
let reps = Int(ProcessInfo.processInfo.environment["REPS"] ?? "2")!
let stride = Int(ProcessInfo.processInfo.environment["STRIDE"] ?? "1")!
var allBase = 0.0, allNew = 0.0, allCalls = 0, allValues = 0, allMismatch = 0
for path in CommandLine.arguments.dropFirst() {
    let f = loadRL(path)
    var tBase = 0.0, tNew = 0.0, calls = 0, mismatch = 0, values = 0
    for (fi, fr) in f.frames.enumerated() where fi % stride == 0 {
        let positions = fr.positions.map { Vector2(x: Double($0.x), y: Double($0.y)) }
        var base: [Double] = [], new: [Double]? = nil
        for r in 0..<reps {
            if r % 2 == 0 {
                let t0 = now(); base = r141CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops); let t1 = now()
                new = x2ReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops); let t2 = now()
                tBase += Double(t1 - t0); tNew += Double(t2 - t1)
            } else {
                let t0 = now(); new = x2ReferenceDistances(positions: fr.positions, boundary: fr.boundary, loopSizes: f.loops); let t1 = now()
                base = r141CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops); let t2 = now()
                tNew += Double(t1 - t0); tBase += Double(t2 - t1)
            }
            calls += 1
        }
        guard let n = new else { print("nil at", fi); continue }
        for i in 0..<base.count {
            values += 1
            if base[i].bitPattern != n[i].bitPattern { mismatch += 1; if mismatch < 5 { print("mismatch", f.name, fi, i, base[i], n[i]) } }
        }
    }
    allBase += tBase; allNew += tNew; allCalls += calls; allValues += values; allMismatch += mismatch
    print(String(format: "%-20@ base %7.1f us  new %7.1f us (%.2fx) values %d mismatches %d", f.name as NSString, tBase / Double(calls) / 1e3, tNew / Double(calls) / 1e3, tBase / tNew, values, mismatch))
}
print(String(format: "all: base %.1f us new %.1f us (%.2fx) values %d mismatches %d", allBase / Double(allCalls) / 1e3, allNew / Double(allCalls) / 1e3, allBase / allNew, allValues, allMismatch))
print("window Double evals per vertex", Double(x2Stats[0]) / Double(x2Stats[1]), "clear cells", Double(x2Stats[2]) / Double(max(x2Stats[3], 1)), "groups evaluated per vertex", Double(x2Stats[4]) / Double(x2Stats[1]), "of", Double(x2Stats[5]) / Double(x2Stats[1]))
