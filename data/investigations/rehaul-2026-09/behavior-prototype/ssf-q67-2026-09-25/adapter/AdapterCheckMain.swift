import Foundation

// SSF-Q67 batch: the two uses of unstretchedEdgeLength in probe/AssetAdapter.swift on the SSF-Q67 assets against the
// legacy assets (Resources/meshes) of the same shape.
//   (1) boundary mass partition ProbeAsset.masses (2.8 g by the rest length of the two adjacent ring edges): the share of
//       the neck rows (vertices with normal u > u_J - L_b of the SSF sidecar frame) and of the knot block;
//   (2) makeReferenceShape ring distance constraints (tension-only rows in the Kernel): rest length = the asset field;
//       the stretch |x_i - x_j| / rest at the max key frame on the neck-body edges and on the body edges;
//   and what the 2.x World kernels read: materialMasses (normal triangle areas) and the shared-inflation reference with
//   the knot row only (the construction of WorldTests.assetKernel and the P3-D1 runners), bitwise between the two assets.
// Usage: adapter-check <q67 assets dir> <legacy assets dir>

func arg(_ i: Int) -> String { CommandLine.arguments[i] }

@main
struct AdapterCheckMain {
    static func main() throws {
        let q67 = URL(fileURLWithPath: arg(1)), legacy = URL(fileURLWithPath: arg(2))
        for shape in ["round", "notes", "bunny", "heart", "treble", "rabbit-cookie", "donut"] {
            let a = try AssetAdapter.load(q67.appendingPathComponent("\(shape).balloonmesh"))
            let l = try AssetAdapter.load(legacy.appendingPathComponent("\(shape).balloonmesh"))
            let side = try JSONSerialization.jsonObject(with: Data(contentsOf: q67.appendingPathComponent("\(shape).ssf.json"))) as! [String: Any]
            let neck = side["neck"] as! [String: Any]
            let O = (neck["O"] as! [NSNumber]).map { $0.doubleValue }
            var ax = Vec2(x: a.raw.nozzle.axis.x, y: a.raw.nozzle.axis.y)
            ax = ax / ax.length
            let uJ = (neck["uJ"] as! NSNumber).doubleValue, Lb = (neck["Lb"] as! NSNumber).doubleValue
            let u = a.normal.map { Vec2.dot($0 - Vec2(x: O[0], y: O[1]), ax) }
            let nozzle = Set(a.raw.nozzle.vertices)
            let neckRows = (0..<a.raw.vertexCount).filter { u[$0] > uJ - Lb && !nozzle.contains($0) }
            func share(_ p: ProbeAsset, _ ids: [Int]) -> Double { ids.reduce(0.0) { $0 + p.masses[$1] } / ProbeMaterial.latexMassKg }
            // (2) ring constraints at the max key frame
            func stretch(_ p: ProbeAsset, neckEdges: Bool) -> (Double, Double) {
                let ref = p.makeReferenceShape()
                var lo = Double.infinity, hi = 0.0
                for c in ref.distanceConstraints where c.region != .knot {
                    let isNeck = neckRows.contains(c.i) && neckRows.contains(c.j)
                    if isNeck != neckEdges { continue }
                    let r = ProbeGeometry.distance(p.max[c.i], p.max[c.j]) / c.restLength
                    lo = min(lo, r); hi = max(hi, r)
                }
                return (lo, hi)
            }
            let (nl, nh) = stretch(a, neckEdges: true), (bl, bh) = stretch(a, neckEdges: false)
            let (lnl, lnh) = stretch(l, neckEdges: true)
            // the Q67 max over the compiled rest (the field before this batch, bitwise the legacy one): what the ring rows
            // would read had the field not been regenerated
            var ol = Double.infinity, oh = 0.0
            for c in l.makeReferenceShape().distanceConstraints where c.region != .knot && neckRows.contains(c.i) && neckRows.contains(c.j) {
                let r = ProbeGeometry.distance(a.max[c.i], a.max[c.j]) / c.restLength
                ol = min(ol, r); oh = max(oh, r)
            }
            // what the World kernels read
            let matSame = a.materialMasses == l.materialMasses
            let refA = try a.makeSharedInflationReference(), refL = try l.makeSharedInflationReference()
            let knotA = refA.distanceConstraints.filter { $0.region == .knot }, knotL = refL.distanceConstraints.filter { $0.region == .knot }
            let knotSame = knotA.count == 1 && knotL.count == 1 && knotA[0].restLength == knotL[0].restLength
            let slackRest = zip(refA.distanceConstraints, refL.distanceConstraints).allSatisfy { $0.0.region == .knot || $0.0.restLength == $0.1.restLength }
            print("\(shape): boundary mass share neck rows Q67 \(String(format: "%.4f", share(a, neckRows))) legacy \(String(format: "%.4f", share(l, neckRows))), knot block Q67 \(String(format: "%.4f", share(a, Array(nozzle)))) legacy \(String(format: "%.4f", share(l, Array(nozzle)))) | ring rows at max: neck-body edges Q67 \(String(format: "%.3f", nl))..\(String(format: "%.3f", nh)) (over the compiled rest \(String(format: "%.3f", ol))..\(String(format: "%.3f", oh)); legacy asset at its own max \(String(format: "%.3f", lnl))..\(String(format: "%.3f", lnh))), body edges Q67 \(String(format: "%.3f", bl))..\(String(format: "%.3f", bh)) | World path: materialMasses bitwise \(matSame), knot row rest bitwise \(knotSame) (Q67 \(knotA[0].restLength)), shared-reference ring rests are the normal lengths bitwise \(slackRest), neck term field \(a.maxNeckDisplacement != nil)")
        }
    }
}
