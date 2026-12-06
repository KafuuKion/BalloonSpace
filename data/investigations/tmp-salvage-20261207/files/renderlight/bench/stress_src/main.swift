import Foundation
import simd
// Synthetic stress: loops with holes, duplicate points, exact horizontal/collinear runs (floor contact),
// query points on vertices, on edges, on vertex y lines, far outside. Compares prod, patched, brute force.
struct RNG { var s: UInt64; mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) } }
func brute(_ positions: [Vector2], _ boundary: [SIMD2<Float>], _ loopSizes: [Int]) -> [Double] {
    let points = boundary.map { Vector2(x: Double($0.x), y: Double($0.y)) }
    var edges: [(a: Vector2, e: Vector2, lengthSquared: Double)] = []
    var start = 0
    for count in loopSizes { for j in 0..<count { let a = points[start + j], b = points[start + (j + 1) % count]; let e = b - a; edges.append((a, e, e.x * e.x + e.y * e.y)) }; start += count }
    var distances = [Double](repeating: 0, count: positions.count)
    for i in points.count..<positions.count {
        let p = positions[i]
        var minimumSquared = Double.infinity, winding = 0
        for edge in edges {
            let delta = p - edge.a
            let t = edge.lengthSquared > 0 ? min(1, max(0, (delta.x * edge.e.x + delta.y * edge.e.y) / edge.lengthSquared)) : 0
            let residual = delta - edge.e * t
            minimumSquared = min(minimumSquared, residual.x * residual.x + residual.y * residual.y)
            let bY = edge.a.y + edge.e.y, side = edge.e.cross(delta)
            if edge.a.y <= p.y && bY > p.y && side > 0 { winding += 1 }
            if edge.a.y > p.y && bY <= p.y && side < 0 { winding -= 1 }
        }
        distances[i] = minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)
    }
    return distances
}
var rng = RNG(s: UInt64(ProcessInfo.processInfo.environment["SEED"] ?? "7")!)
let cases = Int(ProcessInfo.processInfo.environment["CASES"] ?? "3000")!
var values = 0, mA = 0, mB = 0, mC = 0
for c in 0..<cases {
    let cx = rng.next() * 4 - 0.5, cy = rng.next() * 3 - 0.2
    let r = 0.05 + rng.next() * 0.3
    let n = 40 + Int(rng.next() * 260)
    var loops: [[SIMD2<Float>]] = []
    var outer: [SIMD2<Float>] = []
    let wob = rng.next() * 0.4, k = 2 + Int(rng.next() * 6), ph = rng.next() * 6
    for j in 0..<n {
        let a = Double(j) / Double(n) * 2 * Double.pi
        let rr = r * (1 + wob * sin(Double(k) * a + ph))
        outer.append(SIMD2(Float(cx + rr * cos(a)), Float(cy + rr * sin(a))))
    }
    // flat floor run: clamp y to a floor value exactly (collinear run, like contact)
    if c % 3 == 0 { let floorY = Float(cy - r * 0.6) * (c % 6 == 0 ? 0 : 1) + (c % 6 == 0 ? 8.881784e-16 : 0); for j in outer.indices where outer[j].y < floorY { outer[j].y = floorY } }
    // duplicate points
    if c % 4 == 1 { let j = Int(rng.next() * Double(n - 2)); outer.insert(outer[j], at: j) }
    // exact horizontal run at a vertex y
    if c % 5 == 2 { let j = Int(rng.next() * Double(n - 6)); for q in 1...4 { outer[j + q].y = outer[j].y } }
    loops.append(outer)
    if c % 2 == 0 {
        let m = 12 + Int(rng.next() * 40), hr = r * 0.25
        var hole: [SIMD2<Float>] = []
        for j in 0..<m { let a = -Double(j) / Double(m) * 2 * Double.pi; hole.append(SIMD2(Float(cx + hr * cos(a)), Float(cy + hr * sin(a)))) }
        loops.append(hole)
    }
    let boundary = loops.flatMap { $0 }
    let loopSizes = loops.map(\.count)
    var positions = boundary.map { Vector2(x: Double($0.x), y: Double($0.y)) }
    var fpos = boundary
    for q in 0..<(200 + Int(rng.next() * 900)) {
        var p: SIMD2<Float>
        switch q % 7 {
        case 0: p = boundary[Int(rng.next() * Double(boundary.count))]                      // on a vertex
        case 1: let j = Int(rng.next() * Double(boundary.count - 1)); p = (boundary[j] + boundary[j + 1]) * 0.5   // near/on an edge
        case 2: let j = Int(rng.next() * Double(boundary.count)); p = SIMD2(Float(cx + (rng.next() - 0.5) * 3 * r), boundary[j].y)  // on a vertex y line
        case 3: p = SIMD2(Float(cx + (rng.next() - 0.5) * 20 * r), Float(cy + (rng.next() - 0.5) * 20 * r))   // far outside
        default: p = SIMD2(Float(cx + (rng.next() - 0.5) * 2.4 * r), Float(cy + (rng.next() - 0.5) * 2.4 * r))
        }
        fpos.append(p); positions.append(Vector2(x: Double(p.x), y: Double(p.y)))
    }
    let a = r141CurrentReferenceDistances(positions: positions, boundary: boundary, loopSizes: loopSizes)
    let b = p2CurrentReferenceDistances(positions: positions, boundary: boundary, loopSizes: loopSizes)
    let z = brute(positions, boundary, loopSizes)
    let x = xReferenceDistances(positions: fpos, boundary: boundary, loopSizes: loopSizes)
    for i in a.indices {
        values += 1
        if a[i].bitPattern != z[i].bitPattern { mA += 1 }
        if b[i].bitPattern != z[i].bitPattern { mB += 1; if mB < 5 { print("patched mismatch case \(c) i \(i): \(b[i]) vs \(z[i])") } }
        if let x, x[i].bitPattern != z[i].bitPattern { mC += 1; if mC < 5 { print("X mismatch case \(c) i \(i): \(x[i]) vs \(z[i])") } }
    }
}
print("cases \(cases) values \(values): prod vs brute \(mA), patched vs brute \(mB), X vs brute \(mC) mismatches")
