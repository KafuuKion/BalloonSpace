import Foundation

// SSF-Q67 batch, gate LF0c (docs/handoff/v2-single-cavity-local-fill-design-2026-09-24.md section 8): the gas-limit
// structure of the P3-M declared chamber response on the SSF-Q67 assets, with the red controls R-LF14b and R-LF14c.
// Compiled with Kernel.swift (Vec2), P3GasMediumMath.swift and WorldGas.swift of the working tree (run-lf0c.sh).
//   * lambda(1) = sqrt(A~(1) / A_defl) (A~ = P3ChamberResponse.stretchArea, the chamber table on (D, N, M_SSF)) within
//     5e-4 relative of fraction * lambda_max and below clampLambda; no kink fill (lambda = 1 or the hardening clamp) in
//     [0.5, 1];
//   * dP_max = membranePressure(fill: 1) equals the one of the same asset without the neck term (max = M_SSF, no field)
//     within 1e-9 relative;
//   * interfaces: volume(fill:) on chamberArea, membranePressure(fill:) on stretchArea, bitwise, on 65 fills;
//   * n_max / n_std reported, with the same asset without the neck term and 1.x (oracle registration-1x.json).
// R-LF14b: the pressure on the whole chamber (stretchArea = chamberArea, the P3-M reading before this batch).
// R-LF14c: lambda(1) of the body taken on the triangles outside the neck mask (MVC interior points of the Q67 max,
//   the original draft's "triangles outside the neck mask"): lambda_std sqrt(sum A_M / sum A_N) over those triangles.
// donut (six ring sectors) is refused by the P3-D1 registration, so LF0c (a gate on the registered P3ChamberResponse)
// does not apply; its six chamber lambda_k(1) are reported, not gated, on A~ and on the actual chamber areas (the
// sectors of the source flow are not similar copies: the spread is that of the SSF max itself).
// Usage: lf0c <assets dir> <oracle registration-1x.json> <fraction> <out.json>

struct Row: Codable {
    var shape: String
    var registrable: Bool
    var lambda1: Double?
    var lambda1Rel: Double?
    var clampLambda: Double?
    var interiorKinks: Int?
    var dPmaxKPa: Double?
    var dPmaxRelToNoNeck: Double?
    var interfaceBitwise: Bool?
    var nMaxOverStd: Double?
    var nMaxOverStdNoNeck: Double?
    var nMaxOverStd1x: Double?
    var standardMoles: Double?
    var limitMoles: Double?
    var passed: Bool
    var gated: Bool
    var redLF14b: [String: Double]?
    var redLF14bRed: Bool?
    var redLF14c: [String: Double]?
    var redLF14cRed: Bool?
    var chambersLambda1: [[String: Double]]?
}

func arg(_ i: Int) -> String { CommandLine.arguments[i] }

@main
struct LF0cMain {
    static func main() throws {
        let dir = URL(fileURLWithPath: arg(1))
        let oracle = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: arg(2)))) as! [[String: Any]]
        let fraction = Double(arg(3))!
        var rows: [Row] = []
        var allPassed = true, allRed = true
        for shape in ["round", "notes", "bunny", "heart", "treble", "rabbit-cookie", "donut"] {
            let url = dir.appendingPathComponent("\(shape).balloonmesh")
            let data = try Data(contentsOf: url)
            let file = try JSONDecoder().decode(GasMeshFile.self, from: data)
            let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            guard let delta = file.maxNeckDisplacement else { throw NSError(domain: "lf0c", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(shape): no maxNeckDisplacement"]) }
            let law = P3LatexLaw.calibrated
            let target = fraction * law.lambdaMax
            let pts: ([GasMeshFile.Point]) -> [Vec2] = { $0.map { Vec2(x: $0.x, y: $0.y) } }
            let D = pts(file.keyframes.deflated), N = pts(file.keyframes.standard), M = pts(file.keyframes.max)
            let MS = zip(M, pts(delta)).map { $0.0 - $0.1 }
            // R-LF14c ingredients: the neck mask of the sidecar frame and the MVC interior points
            let side = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("\(shape).ssf.json"))) as! [String: Any]
            let neck = side["neck"] as! [String: Any]
            let O = (neck["O"] as! [NSNumber]).map { $0.doubleValue }
            let nz = json["nozzle"] as! [String: Any]
            let axd = nz["axis"] as! [String: Any]
            var ax = Vec2(x: (axd["x"] as! NSNumber).doubleValue, y: (axd["y"] as! NSNumber).doubleValue)
            ax = ax / ax.length
            let pp = Vec2(x: -ax.y, y: ax.x)
            let uJ = (neck["uJ"] as! NSNumber).doubleValue, Lb = (neck["Lb"] as! NSNumber).doubleValue, a2 = (neck["a2"] as! NSNumber).doubleValue
            let interior = json["interior"] as! [String: Any]
            let weights = interior["meanValueWeights"] as! [[String: Any]]
            let tris = (interior["triangles"] as! [[NSNumber]]).map { $0.map { $0.intValue } }
            func material(_ B: [Vec2]) -> [Vec2] {
                var X = B
                for w in weights {
                    let idx = (w["indices"] as! [NSNumber]).map { $0.intValue }, val = (w["weights"] as! [NSNumber]).map { $0.doubleValue }
                    var s = Vec2.zero
                    for (i, c) in zip(idx, val) { s = s + B[i] * c }
                    X.append(s)
                }
                return X
            }
            let XN = material(N), XM = material(M)
            func triArea(_ X: [Vec2], _ t: [Int]) -> Double { 0.5 * Vec2.cross(X[t[1]] - X[t[0]], X[t[2]] - X[t[0]]) }
            var bodyN = 0.0, bodyM = 0.0
            for t in tris {
                let c = (XN[t[0]] + XN[t[1]] + XN[t[2]]) / 3.0
                let r = c - Vec2(x: O[0], y: O[1])
                let u = Vec2.dot(r, ax), w = abs(Vec2.dot(r, pp))
                if u > uJ - Lb && w <= a2 { continue }       // inside the neck mask
                bodyN += triArea(XN, t)
                bodyM += triArea(XM, t)
            }
            if file.chambers.count != 1 {
                // donut: per chamber lambda_k(1) on A~ and on the actual areas (the registration refuses the asset)
                var ch: [[String: Double]] = []
                for c in file.chambers {
                    let tilde = P3KeyframeAreaCurve(deflated: D, normal: N, max: MS, loops: [c.vertexIDs])
                    let actual = P3KeyframeAreaCurve(deflated: D, normal: N, max: M, loops: [c.vertexIDs])
                    let aStd = tilde.area(at: 0.5), aDefl = aStd / (c.lambdaStd * c.lambdaStd)
                    ch.append(["lambda1Stretch": (tilde.area(at: 1.0) / aDefl).squareRoot(), "lambda1Actual": (actual.area(at: 1.0) / aDefl).squareRoot()])
                }
                let worst = ch.map { abs($0["lambda1Stretch"]! / target - 1) }.max()!
                let ok = worst <= 5e-4 && ch.allSatisfy { $0["lambda1Stretch"]! < law.clampLambda }
                rows.append(Row(shape: shape, registrable: false, lambda1: ch.map { $0["lambda1Stretch"]! }.max(), lambda1Rel: worst, clampLambda: law.clampLambda,
                                passed: ok, gated: false, chambersLambda1: ch))
                print("\(shape): not registrable (six ring sectors), reported only: lambda_k(1) on A~ \(ch.map { String(format: "%.5f", $0["lambda1Stretch"]!) }) actual \(ch.map { String(format: "%.5f", $0["lambda1Actual"]!) }) worst rel \(String(format: "%.2e", worst)), below clamp \(ch.allSatisfy { $0["lambda1Stretch"]! < law.clampLambda })")
                continue
            }
            let reg = try WorldGasRegistration.make(file: file, law: law)
            let r = reg.response
            let plain = GasMeshFile(shape: file.shape, vertexCount: file.vertexCount, loops: file.loops,
                                keyframes: GasMeshFile.Keyframes(deflated: file.keyframes.deflated, standard: file.keyframes.standard,
                                                                 max: MS.map { GasMeshFile.Point(x: $0.x, y: $0.y) }),
                                chambers: file.chambers, throats: file.throats)
            let noNeck = try WorldGasRegistration.make(file: plain, law: law).response
            let lambda1 = r.lambda(fill: 1.0)
            let lamRel = abs(lambda1 / target - 1)
            let kinks = r.kinkFills().filter { $0 >= 0.5 && $0 <= 1.0 }.count
            let dp = r.membranePressure(fill: 1.0), dp0 = noNeck.membranePressure(fill: 1.0)
            var bitwise = true
            for k in 0...64 {
                let f = Double(k) / 64.0
                bitwise = bitwise && r.volume(fill: f) == r.volume(area: r.chamberArea.area(at: f))
                    && r.membranePressure(fill: f) == r.membranePressure(area: r.stretchArea.area(at: f))
                    && r.membranePressure(fill: f) == noNeck.membranePressure(fill: f)
            }
            let ok = lamRel <= 5e-4 && lambda1 < law.clampLambda && kinks == 0 && abs(dp / dp0 - 1) <= 1e-9 && bitwise
            allPassed = allPassed && ok
            let o = oracle.first { ($0["shape"] as! String) == shape }!
            let x1 = (o["maxMoles"] as! NSNumber).doubleValue / (o["standardMoles"] as! NSNumber).doubleValue
            // R-LF14b: pressure on the whole chamber (stretchArea = chamberArea)
            let whole = P3ChamberResponse(chamberArea: r.chamberArea, targetArea: r.targetArea, deflatedArea: r.deflatedArea, perimeter0: r.perimeter0,
                                          thicknessScale: r.thicknessScale, volumeModel: r.volumeModel, law: law)
            let lamW = whole.lambda(fill: 1.0)
            let kinkW = whole.kinkFills().filter { $0 >= 0.5 && $0 <= 1.0 }.count
            let red14b = abs(lamW / target - 1) > 5e-4 || lamW >= law.clampLambda || kinkW > 0 || abs(whole.membranePressure(fill: 1.0) / dp0 - 1) > 1e-9
            // R-LF14c: body lambda(1) on the triangles outside the neck mask
            let lamC = r.lambdaStdOfChamber(reg) * (bodyM / bodyN).squareRoot()
            let red14c = abs(lamC / target - 1) > 5e-4 || lamC >= law.clampLambda
            allRed = allRed && red14b && red14c
            rows.append(Row(shape: shape, registrable: true, lambda1: lambda1, lambda1Rel: lamRel, clampLambda: law.clampLambda, interiorKinks: kinks,
                            dPmaxKPa: dp / 1e3, dPmaxRelToNoNeck: abs(dp / dp0 - 1), interfaceBitwise: bitwise,
                            nMaxOverStd: r.limitMoles / r.standardMoles, nMaxOverStdNoNeck: noNeck.limitMoles / noNeck.standardMoles, nMaxOverStd1x: x1,
                            standardMoles: r.standardMoles, limitMoles: r.limitMoles, passed: ok, gated: true,
                            redLF14b: ["lambda1": lamW, "interiorKinks": Double(kinkW), "dPmaxKPa": whole.membranePressure(fill: 1.0) / 1e3,
                                       "nMaxOverStd": whole.limitMoles / whole.standardMoles], redLF14bRed: red14b,
                            redLF14c: ["lambda1": lamC, "lambda1Rel": abs(lamC / target - 1)], redLF14cRed: red14c))
            print("\(shape): lambda1 \(String(format: "%.6f", lambda1)) rel \(String(format: "%.2e", lamRel)) kinks \(kinks) dPmax \(String(format: "%.2f", dp / 1e3)) kPa rel \(String(format: "%.1e", abs(dp / dp0 - 1))) bitwise \(bitwise) nMax/nStd \(String(format: "%.4f", r.limitMoles / r.standardMoles)) noNeck \(String(format: "%.4f", noNeck.limitMoles / noNeck.standardMoles)) 1.x \(String(format: "%.4f", x1)) passed \(ok) | R-LF14b lambda1 \(String(format: "%.4f", lamW)) dPmax \(String(format: "%.1f", whole.membranePressure(fill: 1.0) / 1e3)) kPa nMax/nStd \(String(format: "%.2f", whole.limitMoles / whole.standardMoles)) red \(red14b) | R-LF14c lambda1 \(String(format: "%.4f", lamC)) red \(red14c)")
        }
        print("LF0c passed \(allPassed) redControlsRed \(allRed)")
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(["fraction": ["value": fraction], "passed": ["all": allPassed ? 1 : 0], "redControlsRed": ["all": allRed ? 1 : 0]]).write(to: URL(fileURLWithPath: arg(4) + ".head.json"))
        try enc.encode(rows).write(to: URL(fileURLWithPath: arg(4)))
    }
}

extension P3ChamberResponse {
    /// lambda_std of the chamber (A_std / A_defl)
    func lambdaStdOfChamber(_ reg: WorldGasRegistration) -> Double { reg.chamber.lambdaStd }
}
