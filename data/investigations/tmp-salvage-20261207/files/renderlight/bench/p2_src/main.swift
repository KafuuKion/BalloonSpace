import Foundation
let reps = Int(ProcessInfo.processInfo.environment["REPS"] ?? "2")!
var tb = 0.0, tn = 0.0, calls = 0, values = 0, mism = 0
for path in CommandLine.arguments.dropFirst() {
    let f = loadRL(path)
    var b1 = 0.0, n1 = 0.0, c1 = 0
    for fr in f.frames {
        let positions = fr.positions.map { Vector2(x: Double($0.x), y: Double($0.y)) }
        var a: [Double] = [], b: [Double] = []
        for r in 0..<reps {
            if r % 2 == 0 { let t0 = now(); a = r141CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops); let t1 = now(); b = p2CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops); let t2 = now(); b1 += Double(t1 - t0); n1 += Double(t2 - t1) }
            else { let t0 = now(); b = p2CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops); let t1 = now(); a = r141CurrentReferenceDistances(positions: positions, boundary: fr.boundary, loopSizes: f.loops); let t2 = now(); n1 += Double(t1 - t0); b1 += Double(t2 - t1) }
            c1 += 1
        }
        for i in a.indices { values += 1; if a[i].bitPattern != b[i].bitPattern { mism += 1 } }
    }
    print(String(format: "%-20@ base %.1f us new %.1f us (%.2fx)", f.name as NSString, b1 / Double(c1) / 1e3, n1 / Double(c1) / 1e3, b1 / n1))
    tb += b1; tn += n1; calls += c1
}
print(String(format: "all base %.1f new %.1f (%.2fx) values %d mismatches %d", tb / Double(calls) / 1e3, tn / Double(calls) / 1e3, tb / tn, values, mism))
