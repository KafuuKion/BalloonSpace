import Foundation
import BalloonCore

// P3-M gates for P3GasMediumMath.swift and P3RetreatController.swift. The 1.x side is the unchanged
// Sources/BalloonCore built as a module (plus the read-only Oracle1xShim.swift); run-math.sh builds and runs it.
// Usage: P3GasMediumTests <repository root>

struct GateLog {
    var passed = 0
    var failed = 0

    mutating func check(_ id: String, _ ok: Bool, _ detail: String) {
        print("\(ok ? "PASS" : "FAIL") \(id) \(detail)")
        if ok { passed += 1 } else { failed += 1 }
    }

    func finish() {
        print("RESULT passed=\(passed) failed=\(failed) total=\(passed + failed)")
    }
}

func e(_ x: Double) -> String { String(format: "%.3e", x) }
func vec(_ v: Vector2) -> Vec2 { Vec2(x: v.x, y: v.y) }
func rel(_ a: Double, _ b: Double) -> Double {
    let scale = max(abs(a), abs(b))
    return scale > 0 ? abs(a - b) / scale : 0
}

// MARK: - Gas fixtures from the 1.x construction

struct ChamberFixture {
    let shape: String
    let name: String
    let region: Region
    let response: P3ChamberResponse
    let standardMoles1x: Double
    let maxMoles1x: Double
    let lambdaAtMaxMoles1x: Double
    /// Shoelace area of the 2.x cell on the normal keyframe, computed here from the asset (A_goal(0.5)).
    let normalCellArea: Double
}

func loadChamberFixtures(root: String) throws -> [ChamberFixture] {
    var out: [ChamberFixture] = []
    let law = P3LatexLaw(c1: LatexLaw.calibrated.c1, c2: LatexLaw.calibrated.c2, t0: LatexLaw.calibrated.t0,
                         lambdaMax: LatexLaw.calibrated.lambdaMax, hardenExponent: LatexLaw.calibrated.hardenExponent)
    for shape in ["round", "donut", "heart", "notes", "treble", "bunny", "rabbit-cookie"] {
        let url = URL(fileURLWithPath: root).appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        let asset = try BalloonMeshAsset.load(try Data(contentsOf: url))
        let (soft, gas) = MeshInstantiation.makeBalloon(asset: asset)
        let deflated = asset.keyframes.deflated.map(vec)
        let normal = asset.keyframes.standard.map(vec)
        let maxFrame = asset.keyframes.max.map(vec)
        let allLoops = asset.loops.map { Array($0.start..<($0.start + $0.count)) }
        for ci in gas.chamberIndices {
            let region = soft.regions[ci]
            let chamberCurve = P3KeyframeAreaCurve(deflated: deflated, normal: normal, max: maxFrame, loops: [region.vertexIDs])
            // K = 1 shapes: the 2.x cell is the whole material (all loops); donut sectors use their own polygon.
            let cellLoops = gas.chamberIndices.count == 1 ? allLoops : [region.vertexIDs]
            let target = gas.chamberIndices.count == 1
                ? P3KeyframeAreaCurve(deflated: deflated, normal: normal, max: maxFrame, loops: allLoops) : chamberCurve
            let model: P3VolumeModel = region.volumeModel == .tube
                ? .tube(standardMembraneLength: max(region.perimeter0 * region.lambdaStd, 1e-9))
                : .blob(coefficient: region.volumeCoefficient)
            let response = P3ChamberResponse(chamberArea: chamberCurve, targetArea: target, deflatedArea: region.deflatedArea,
                                             perimeter0: region.perimeter0, thicknessScale: region.thicknessScale,
                                             volumeModel: model, law: law)
            out.append(ChamberFixture(shape: shape, name: region.name, region: region, response: response,
                                      standardMoles1x: gas.standardMolesPerChamber[ci], maxMoles1x: gas.maxMolesPerChamber[ci],
                                      lambdaAtMaxMoles1x: region.maxLambdaFraction * LatexLaw.calibrated.lambdaMax,
                                      normalCellArea: netArea(normal, cellLoops)))
        }
    }
    return out
}

// MARK: - Gas gates

func latexGates(_ log: inout GateLog) {
    let a = P3LatexLaw.calibrated, b = LatexLaw.calibrated
    let constantsEqual = a.c1 == b.c1 && a.c2 == b.c2 && a.t0 == b.t0 && a.lambdaMax == b.lambdaMax
        && a.hardenExponent == b.hardenExponent
    var worstTension = 0.0
    var worstSlope = 0.0
    for i in 0...400 {
        let lam = 0.95 + 4.9 * Double(i) / 400.0
        worstTension = max(worstTension, rel(a.tension(lam), b.tension(lam)))
        if abs(lam - 1.0) > 1e-4 && abs(lam - a.clampLambda) > 1e-4 {
            let h = 1e-6
            let fd = (a.tension(lam + h) - a.tension(lam - h)) / (2 * h)
            worstSlope = max(worstSlope, abs(fd - a.tensionDerivative(lam)) / max(abs(fd), 1.0))
        }
    }
    log.check("GM1", constantsEqual && worstTension == 0 && worstSlope < 1e-6,
              "2.x latex law vs 1.x LatexLaw.calibrated: constants bitwise=\(constantsEqual) tension worst rel=\(e(worstTension)) (401 stretches) dT/dlambda vs central difference worst=\(e(worstSlope))")
    var worstK = 0.0
    for i in 0...95 { worstK = max(worstK, rel(P3SoftnessResponse.responseTensionRatio(Double(i)), SoftnessMapping.tensionScale(Double(i)))) }
    func maxStep(_ count: Int) -> Double {
        var worst = 0.0
        for i in 0..<count {
            let s0 = 100.0 * Double(i) / Double(count), s1 = 100.0 * Double(i + 1) / Double(count)
            worst = max(worst, abs(P3SoftnessResponse.responseTensionRatio(s1) - P3SoftnessResponse.responseTensionRatio(s0)))
        }
        return worst
    }
    let step1000 = maxStep(1000), step10000 = maxStep(10000)
    let k100 = P3SoftnessResponse.responseTensionRatio(100), k50 = P3SoftnessResponse.responseTensionRatio(50)
    log.check("GM4", worstK < 4.5e-16 && k100 == 0 && k50 == 1 && step10000 < step1000 * 0.2,
              "k_r(s) equals 1.x SoftnessMapping.tensionScale to 2 ulp on s=0..95 (worst rel=\(e(worstK))), k_r(50)=\(k50) k_r(100)=\(k100); largest step over 1001 points=\(e(step1000)), over 10001 points=\(e(step10000))")
}

func constantGates(_ log: inout GateLog, fixtures: [ChamberFixture]) {
    var worstArea = 0.0, worstVolume = 0.0, worstPressure = 0.0, worstStd = 0.0
    var maxLines: [String] = []
    for c in fixtures {
        let r = c.response
        worstArea = max(worstArea, rel(r.chamberArea.area(at: 0.5), c.region.standardArea))
        for k in 0...10 {
            let f = Double(k) / 10.0
            let a = r.chamberArea.area(at: f)
            worstVolume = max(worstVolume, rel(r.volume(area: a), c.region.volume(area: a)))
            let lam = r.lambda(area: a)
            worstPressure = max(worstPressure, rel(r.membranePressure(area: a), c.region.membranePressure(atLambda: lam, law: .calibrated)))
        }
        worstStd = max(worstStd, rel(r.standardMoles, c.standardMoles1x))
        let lambda1 = r.lambda(area: r.chamberArea.area(at: 1.0))
        maxLines.append("\(c.shape)/\(c.name) n_max 2.x/1.x=\(String(format: "%.4f", r.limitMoles / c.maxMoles1x)) lambda(f=1)=\(String(format: "%.6f", lambda1)) 1.x lambda(n_max)=\(String(format: "%.6f", c.lambdaAtMaxMoles1x))")
    }
    log.check("GM2", worstArea < 1e-15 && worstVolume == 0 && worstPressure < 1e-14,
              "12 chambers of 7 shapes, same 1.x construction constants: A_raw(0.5) vs 1.x standardArea worst rel=\(e(worstArea)); volume model bitwise worst=\(e(worstVolume)); membrane pressure worst rel=\(e(worstPressure)) (11 fills each)")
    log.check("GS7", worstStd < 1e-9,
              "fixed n_std=N(0.5; s=50, standard air, V_L=0) vs 1.x GasNetwork.standardMolesPerChamber worst rel=\(e(worstStd)) over 12 chambers")
    for line in maxLines { print("INFO GS7 \(line)") }
}

struct FDSample {
    var n: Double
    var h: Double
}

func fillMapGates(_ log: inout GateLog, fixtures: [ChamberFixture]) {
    let softnesses = [0.5, 20, 50, 80, 95, 97.5, 99.5, 100]
    let pressures = [101_325.0, 101.325, 0.0]
    var maps = 0
    var monotoneFailures: [String] = []
    var pathFailures: [String] = []
    var worstInverseFill = 0.0, worstInverseMoles = 0.0
    var worstLowP = 0.0, worstLimitP = 0.0, worstLimitMu = 0.0, worstBranchState = 0.0
    var worstBlendValue = 0.0, worstBlendSlope = 0.0, worstBlendEndSlope = 0.0, worstPotentialJump = 0.0
    var worstLimitSlope = 0.0
    var worstG = 0.0, worstMu = 0.0, worstTarget = 0.0
    var fdCount = 0
    var nonFinite = 0
    var finiteChecked = 0
    var zeroTensionVacuumFailures = 0
    var zeroTensionMolesWorst = 0.0
    for c in fixtures {
        let r = c.response
        // The raw path area must be nondecreasing for the table to be a function of f.
        for k in 0..<64 where r.chamberArea.derivative(at: (Double(k) + 0.5) / 64.0) < 0 {
            pathFailures.append("\(c.shape)/\(c.name)@\(k)")
        }
        let vStd = r.standardVolume, vMax = r.volume(fill: 1.0)
        for s in softnesses {
            for p in pressures {
                for vL in [0.0, 0.5 * vStd, vStd, vMax] {
                    let map = P3FillMap(response: r, softness: s, ambientPressure: p, liquidVolume: vL)
                    maps += 1
                    let tag = "\(c.shape)/\(c.name) s=\(s) p=\(p) VL=\(e(vL))"
                    let nL = map.lowerMoles, n1 = map.limitMoles
                    let rt = P3GasConstants.rt
                    // GS6a: monotone table and exact inverse.
                    if n1 > nL {
                        for k in 1..<map.nodes.count {
                            if !(map.nodeMoles[k] > map.nodeMoles[k - 1]) { monotoneFailures.append("\(tag) node \(k)"); break }
                            for j in 1...7 {
                                let f = map.nodes[k - 1] + (map.nodes[k] - map.nodes[k - 1]) * Double(j) / 8.0
                                if map.molesDerivative(atFill: f) < 0 { monotoneFailures.append("\(tag) f=\(f)"); break }
                            }
                        }
                        for k in 1..<map.nodes.count {
                            let f = 0.5 * (map.nodes[k - 1] + map.nodes[k])
                            let n = map.moles(atFill: f)
                            let back = map.fill(forMoles: n)
                            worstInverseFill = max(worstInverseFill, abs(back - f))
                            worstInverseMoles = max(worstInverseMoles, rel(map.moles(atFill: back), n))
                        }
                    }
                    // GS6b: pressure and mu continuous across the branch boundaries.
                    if let v = map.belowGasVolume {
                        worstLowP = max(worstLowP, rel(nL * rt / v, map.equilibriumPressure(atFill: map.liquidFill)))
                    }
                    if n1 > 0 && vMax - vL > 0 {
                        let pLimit = n1 * rt / map.limitGasVolume
                        worstLimitP = max(worstLimitP, rel(pLimit, map.equilibriumPressure(atFill: 1.0)))
                        worstLimitMu = max(worstLimitMu, abs(rt * Foundation.log(pLimit / P3GasConstants.referencePressure)
                            - rt * Foundation.log(map.equilibriumPressure(atFill: 1.0) / P3GasConstants.referencePressure)) / rt)
                        let below = map.state(moles: n1 * (1 - 1e-10)), above = map.state(moles: n1 * (1 + 1e-10))
                        worstBranchState = max(worstBranchState, rel(below.pressure, above.pressure))
                        worstPotentialJump = max(worstPotentialJump,
                                                 abs(above.potential - below.potential) / ((abs(below.chemicalPotential) + rt) * n1))
                    }
                    // GS6c: g(n) C1 across N(1) itself and at the Hermite band ends.
                    if n1 > nL && n1 > 0 {
                        let below = map.state(moles: n1 * (1 - 1e-11)), above = map.state(moles: n1 * (1 + 1e-11))
                        worstLimitSlope = max(worstLimitSlope, abs(below.targetAreaDerivative - above.targetAreaDerivative)
                            / max(abs(below.targetAreaDerivative), abs(below.targetArea / n1)))
                    }
                    if map.blendEnd > map.blendStart {
                        let a = map.blendStart, b = map.blendEnd
                        if a > nL {
                            let below = map.state(moles: a * (1 - 1e-11)), above = map.state(moles: a * (1 + 1e-11))
                            worstBlendValue = max(worstBlendValue, rel(below.targetArea, above.targetArea))
                            let slopeScale = max(abs(below.targetAreaDerivative), abs(below.targetArea / a))
                            worstBlendSlope = max(worstBlendSlope, abs(below.targetAreaDerivative - above.targetAreaDerivative) / slopeScale)
                        }
                        let belowEnd = map.state(moles: b * (1 - 1e-11)), aboveEnd = map.state(moles: b * (1 + 1e-11))
                        worstBlendValue = max(worstBlendValue, rel(belowEnd.targetArea, aboveEnd.targetArea))
                        worstBlendEndSlope = max(worstBlendEndSlope, abs(belowEnd.targetAreaDerivative - aboveEnd.targetAreaDerivative)
                            / max(abs(belowEnd.targetArea / b), 1e-300))
                    }
                    // GS6d: G' = mu, mu' and g' against central differences, in the interior of smooth pieces.
                    var samples: [Double] = []
                    if map.belowGasVolume != nil { samples.append(0.5 * nL) }
                    if n1 > nL {
                        for k in stride(from: 1, to: map.nodes.count, by: max(1, map.nodes.count / 9)) {
                            samples.append(map.moles(atFill: 0.5 * (map.nodes[k - 1] + map.nodes[k])))
                        }
                        samples.append(n1 * (1 - 0.01))
                        samples.append(n1 * (1 + 0.01))
                    }
                    let nRef = max(n1, r.standardMoles)
                    samples.append(n1 > 0 ? 1.5 * n1 : nRef)
                    samples.append(n1 > 0 ? 1.1 * n1 : 0.3 * nRef)
                    let breaks = [nL, n1, map.blendStart, map.blendEnd] + map.nodes.map { map.moles(atFill: $0) }
                    for n in samples where n > 0 {
                        let h = 1e-6 * n
                        let st = map.state(moles: n)
                        finiteChecked += 1
                        if ![st.pressure, st.chemicalPotential, st.chemicalPotentialDerivative, st.targetArea,
                             st.targetAreaDerivative, st.potential].allSatisfy(\.isFinite) {
                            nonFinite += 1
                            continue
                        }
                        if breaks.contains(where: { abs($0 - n) <= 3 * h }) { continue }
                        let lo = map.state(moles: n - h), hi = map.state(moles: n + h)
                        let gFD = (hi.potential - lo.potential) / (2 * h)
                        worstG = max(worstG, abs(gFD - st.chemicalPotential) / (abs(st.chemicalPotential) + rt))
                        let muFD = (hi.chemicalPotential - lo.chemicalPotential) / (2 * h)
                        worstMu = max(worstMu, abs(muFD - st.chemicalPotentialDerivative) / (abs(st.chemicalPotentialDerivative) + 1e-3 * rt / n))
                        let gtFD = (hi.targetArea - lo.targetArea) / (2 * h)
                        worstTarget = max(worstTarget, abs(gtFD - st.targetAreaDerivative) / (abs(st.targetAreaDerivative) + 1e-3 * st.targetArea / n))
                        fdCount += 1
                    }
                    // GS6e special cases: zero tension in vacuum, and zero tension N = p V / RT.
                    if s == 100 && p == 0 {
                        if n1 != 0 { zeroTensionVacuumFailures += 1 }
                        for n in [1e-6, 1.0, 10.0].map({ $0 * r.standardMoles }) {
                            let st = map.state(moles: n)
                            finiteChecked += 1
                            if st.branch != .limit || st.fill != 1 || !st.chemicalPotential.isFinite { zeroTensionVacuumFailures += 1 }
                        }
                    }
                    if s == 100 && p > 0 {
                        for f in map.nodes {
                            zeroTensionMolesWorst = max(zeroTensionMolesWorst,
                                                        rel(map.moles(atFill: f), max(p * (r.volume(fill: f) - vL) / rt, 0)))
                        }
                    }
                }
            }
        }
    }
    log.check("GS6a", monotoneFailures.isEmpty && pathFailures.isEmpty && worstInverseFill < 1e-12 && worstInverseMoles < 1e-12,
              "\(maps) maps (12 chambers x s{0.5,20,50,80,95,97.5,99.5,100} x p{1,1e-3,0} atm x V_L{0,V_std/2,V_std,V(1)}): raw-path area decreasing at \(pathFailures.count) samples, N_k(f) not increasing at \(monotoneFailures.count) (\(monotoneFailures.prefix(3))); Phi(N(f)) worst |df|=\(e(worstInverseFill)), N(Phi(n)) worst rel=\(e(worstInverseMoles))")
    log.check("GS6b", worstLowP < 1e-12 && worstLimitP < 1e-12 && worstLimitMu < 1e-12 && worstBranchState < 1e-8 && worstPotentialJump < 1e-8,
              "branch ends: P below-deflated vs normal at N(f_L) worst rel=\(e(worstLowP)); P limit vs normal at N(1) worst rel=\(e(worstLimitP)), mu worst/RT=\(e(worstLimitMu)); state() at N(1)(1 +- 1e-10): P worst rel=\(e(worstBranchState)), G jump/((|mu|+RT)N)=\(e(worstPotentialJump))")
    log.check("GS6c", worstBlendValue < 1e-9 && worstBlendSlope < 1e-9 && worstBlendEndSlope < 1e-9 && worstLimitSlope < 1e-9,
              "g_k(n) (+-1e-11 rel, gates 1e-9 as in design GS6): slope jump across N(1) worst rel=\(e(worstLimitSlope)); Hermite band ends: value worst rel=\(e(worstBlendValue)), slope jump at start worst rel=\(e(worstBlendSlope)), at end /(g/n)=\(e(worstBlendEndSlope))")
    // Kinks the design does not smooth (reported, not gated): the raw keyframe path at f = 0.5 and the lower end N(f_L).
    for c in fixtures where c.shape == "round" || c.shape == "donut" && c.name == "s0" || c.shape == "notes" {
        let map = P3FillMap(response: c.response, softness: 50, ambientPressure: P3GasConstants.standardAtmosphere, liquidVolume: 0)
        let nStd = c.response.standardMoles
        let a = map.state(moles: nStd * (1 - 1e-9)), b = map.state(moles: nStd * (1 + 1e-9))
        let lowJump: String
        if map.belowGasVolume != nil {
            let l = map.state(moles: map.lowerMoles * (1 - 1e-9)), u = map.state(moles: map.lowerMoles * (1 + 1e-9))
            lowJump = e(abs(u.targetAreaDerivative - l.targetAreaDerivative) / max(abs(u.targetAreaDerivative), 1e-300))
        } else {
            lowJump = "no below-deflated branch"
        }
        print("INFO GS6c \(c.shape)/\(c.name) s=50 1 atm: dg/dn jump at n_std (raw path kink f=0.5) rel=\(e(abs(a.targetAreaDerivative - b.targetAreaDerivative) / abs(b.targetAreaDerivative))), dmu/dn jump rel=\(e(abs(a.chemicalPotentialDerivative - b.chemicalPotentialDerivative) / abs(b.chemicalPotentialDerivative))); dg/dn jump at N(f_L)=\(e(map.lowerMoles)) mol rel=\(lowJump)")
    }
    log.check("GS6d", worstG < 1e-6 && worstMu < 1e-5 && worstTarget < 1e-5 && fdCount > 1000,
              "\(fdCount) interior samples, central difference h=1e-6 n (gates 1e-6, 1e-5, 1e-5): G'=mu worst/(|mu|+RT)=\(e(worstG)); dmu/dn worst=\(e(worstMu)); dg/dn worst=\(e(worstTarget))")
    log.check("GS6e", nonFinite == 0 && zeroTensionVacuumFailures == 0 && zeroTensionMolesWorst < 1e-14,
              "\(finiteChecked) states at n>0: non-finite P, mu, mu', g, g' or G = \(nonFinite); s=100 with p_env=0: N(1)=0 and every n>0 in the limit branch, failures=\(zeroTensionVacuumFailures); s=100 with p_env>0: N=p(V-V_L)/RT worst rel=\(e(zeroTensionMolesWorst))")
}

/// Integral of the cell chemical potential mu(n) = state(n).chemicalPotential over [a, b] in n by 5-point
/// Gauss-Legendre (independent of the by-parts quadrature in f inside P3FillMap). mu grows like ln n, so a piece whose
/// ends differ by more than 1.5x is cut at geometric points (ratio at most 1.5), otherwise into two equal parts. A piece
/// that starts at n = 0 (normal branch from N(f_L) = 0, where mu ~ ln n at p_env = 0) starts at 1e-12 of its end; the
/// omitted part is below 1e-10 of the piece's integral.
func integrateMu(_ map: P3FillMap, from start: Double, to b: Double, worstMu: inout Double) -> Double {
    let a = start == 0 ? 1e-12 * b : start
    let rule: [(Double, Double)] = [(0.0, 128.0 / 225.0),
                                    (-0.538_469_310_105_683_1, 0.478_628_670_499_366_5), (0.538_469_310_105_683_1, 0.478_628_670_499_366_5),
                                    (-0.906_179_845_938_664_0, 0.236_926_885_056_189_1), (0.906_179_845_938_664_0, 0.236_926_885_056_189_1)]
    var cuts: [Double] = []
    if a > 0 && b / a > 1.5 {
        let m = Int((log(b / a) / log(1.5)).rounded(.up))
        cuts = (0...m).map { a * pow(b / a, Double($0) / Double(m)) }
        cuts[m] = b
    } else {
        cuts = [a, 0.5 * (a + b), b]
    }
    var sum = 0.0
    for k in 1..<cuts.count {
        let mid = 0.5 * (cuts[k - 1] + cuts[k]), half = 0.5 * (cuts[k] - cuts[k - 1])
        for (x, w) in rule {
            let mu = map.state(moles: mid + half * x).chemicalPotential
            worstMu = max(worstMu, abs(mu))
            sum += half * w * mu
        }
    }
    return sum
}

func potentialAndTargetGates(_ log: inout GateLog, fixtures: [ChamberFixture]) {
    let rt = P3GasConstants.rt
    var worstIntegral = 0.0, integrals = 0, pieces = 0
    var worstLowJump = 0.0, worstNodeJump = 0.0, jumps = 0
    var worstTarget = 0.0, targetSamples = 0
    var worstCell = 0.0, worstCellK1 = 0.0
    for c in fixtures {
        let r = c.response
        let vStd = r.standardVolume, vMax = r.volume(fill: 1.0)
        for s in [0.5, 20, 50, 80, 95, 97.5, 99.5, 100] {
            for p in [101_325.0, 101.325, 0.0] {
                for vL in [0.0, 0.5 * vStd, vStd, vMax] {
                    let map = P3FillMap(response: r, softness: s, ambientPressure: p, liquidVolume: vL)
                    let nL = map.lowerMoles, n1 = map.limitMoles
                    // GS6f continuity of G across N(f_L) and every table node's moles (1 +- 1e-10).
                    func jump(at n: Double) -> Double {
                        let lo = map.state(moles: n * (1 - 1e-10)), hi = map.state(moles: n * (1 + 1e-10))
                        return abs(hi.potential - lo.potential) / ((abs(lo.chemicalPotential) + rt) * n)
                    }
                    if map.belowGasVolume != nil { worstLowJump = max(worstLowJump, jump(at: nL)); jumps += 1 }
                    for k in 1..<max(map.nodeMoles.count - 1, 1) where map.nodeMoles[k] > nL {
                        worstNodeJump = max(worstNodeJump, jump(at: map.nodeMoles[k]))
                        jumps += 1
                    }
                    // GS6f G(b) - G(a) against the n-quadrature of mu, a in the lowest branch, b = 1.3 N(1), split at
                    // N(f_L), every node's moles and N(1) (mu is smooth between them).
                    let nRef = max(n1, r.standardMoles)
                    let a = map.belowGasVolume != nil ? 0.5 * nL : (n1 > 0 ? nL : 0.3 * nRef)
                    let b = n1 > 0 ? 1.3 * n1 : 1.3 * nRef
                    var cuts = [a, b]
                    for n in [nL] + map.nodeMoles where n > a && n < b { cuts.append(n) }
                    cuts.sort()
                    var quadrature = 0.0, worstMu = 0.0
                    for k in 1..<cuts.count where cuts[k] > cuts[k - 1] {
                        quadrature += integrateMu(map, from: cuts[k - 1], to: cuts[k], worstMu: &worstMu)
                        pieces += 1
                    }
                    let increment = map.state(moles: b).potential - map.state(moles: a).potential
                    worstIntegral = max(worstIntegral, abs(increment - quadrature) / ((worstMu + rt) * (b - a)))
                    integrals += 1
                    // GS6g g(n) is the 2.x cell curve A_goal on each branch (outside the Hermite band).
                    if n1 > nL {
                        for k in 1..<map.nodes.count {
                            let f = 0.5 * (map.nodes[k - 1] + map.nodes[k])
                            let n = map.moles(atFill: f)
                            if n >= map.blendStart { continue }
                            worstTarget = max(worstTarget, rel(map.state(moles: n).targetArea, r.targetArea.area(at: f)))
                            targetSamples += 1
                        }
                    }
                    if map.belowGasVolume != nil {
                        worstTarget = max(worstTarget, rel(map.state(moles: 0.5 * nL).targetArea, r.targetArea.area(at: map.liquidFill)))
                        targetSamples += 1
                    }
                    worstTarget = max(worstTarget, rel(map.state(moles: b).targetArea, r.targetArea.area(at: 1.0)))
                    targetSamples += 1
                }
            }
        }
        let standard = P3FillMap(response: r, softness: 50, ambientPressure: P3GasConstants.standardAtmosphere, liquidVolume: 0)
        let g = standard.state(moles: r.standardMoles).targetArea
        worstCell = max(worstCell, rel(g, c.normalCellArea))
        if c.shape != "donut" { worstCellK1 = max(worstCellK1, rel(g, c.normalCellArea)) }
    }
    log.check("GS6f", worstLowJump < 1e-8 && worstNodeJump < 1e-8 && worstIntegral < 1e-10,
              "same 1152 maps: state() G jump at N(f_L)(1 +- 1e-10) worst/((|mu|+RT)N)=\(e(worstLowJump)), at every interior node's moles worst=\(e(worstNodeJump)) (\(jumps) points); G(1.3 N(1)) - G(a) (a = N(f_L)/2 in the below-deflated branch, else N(f_L); 0.3 n_ref to 1.3 n_ref when N(1) = 0) vs 5-point Gauss-Legendre of mu dn on \(pieces) pieces cut at N(f_L), node moles and N(1) (geometric sub-cuts where a piece spans more than 1.5x): worst/((max|mu|+RT)(b-a))=\(e(worstIntegral)) over \(integrals) maps")
    log.check("GS6g", worstTarget < 1e-12 && worstCell < 1e-12,
              "g(n) vs the 2.x cell curve A_goal at the same fill on the normal branch outside the Hermite band, A_goal(f_L) below it and A_goal(1) beyond: \(targetSamples) samples worst rel=\(e(worstTarget)); g(n_std) at s=50, 1 atm, V_L=0 vs the shoelace area of the cell on the normal keyframe (K=1: all loops of the material) worst rel=\(e(worstCell)) (K=1 shapes \(e(worstCellK1)))")
}

func legacyEquilibriumGates(_ log: inout GateLog, fixtures: [ChamberFixture]) {
    // 1.x Region.equilibriumArea with the reference geometry (perimeterNow = l0, areaNow = A_defl makes the blob path
    // use lambda = sqrt(A / A_defl), the tube path always does) solves the same n = P_eq (V - V_L) / RT.
    var worstArea = 0.0, worstPressure = 0.0, compared = 0, skipped = 0
    let rt = P3GasConstants.rt
    for c in fixtures {
        let r = c.response
        let region = c.region
        let savedMoles = region.moles, savedLiquid = region.liquidVolume
        for s in [20.0, 50.0, 80.0, 100.0] {
            for p in [101_325.0, 50_662.5, 0.0] where !(s == 100 && p == 0) {
                for vL in [0.0, 0.5 * r.standardVolume] {
                    let map = P3FillMap(response: r, softness: s, ambientPressure: p, liquidVolume: vL)
                    let env = GasEnvironment(pressure: p, density: 1.2)
                    let lawMax = LatexLaw.calibrated.lambdaMax
                    for k in 1...15 {
                        let f = map.liquidFill + (1.0 - map.liquidFill) * Double(k) / 16.0
                        let n = map.moles(atFill: f)
                        let st = map.state(moles: n)
                        let a2 = r.chamberArea.area(at: st.fill)
                        let aMax = region.deflatedArea * lawMax * lawMax
                        // Stay inside the 1.x bisection bracket and below the 1.x zero-tension cap.
                        if a2 > aMax * (s == 100 ? 0.998 : 1.02) * 0.999 || n <= 0 { skipped += 1; continue }
                        region.moles = n
                        region.liquidVolume = vL
                        let a1 = region.equilibriumArea(perimeterNow: region.perimeter0, areaNow: region.deflatedArea, env: env,
                                                        law: .calibrated, tensionScale: P3SoftnessResponse.responseTensionRatio(s))
                        let p1 = n * rt / (region.volume(area: a1) - vL)
                        worstArea = max(worstArea, rel(a1, a2))
                        worstPressure = max(worstPressure, rel(p1, st.pressure))
                        compared += 1
                    }
                }
            }
        }
        region.moles = savedMoles
        region.liquidVolume = savedLiquid
    }
    log.check("GM3", worstArea < 1e-9 && worstPressure < 1e-8 && compared > 1000,
              "\(compared) states (12 chambers x s{20,50,80,100} x p{1,0.5,0} atm x V_L{0,V_std/2} x 15 fills, \(skipped) outside the 1.x bracket skipped): chamber area A_raw(Phi(n)) vs 1.x Region.equilibriumArea worst rel=\(e(worstArea)); pressure vs 1.x nRT/(V(A_eq)-V_L) worst rel=\(e(worstPressure))")
}

// MARK: - Hydrostatic gates

struct HydroFixture {
    let name: String
    let positions: [Vec2]
    let loops: [[Int]]
}

func netArea(_ x: [Vec2], _ loops: [[Int]]) -> Double {
    var a = 0.0
    for loop in loops {
        for k in loop.indices {
            let p = x[loop[k]], q = x[loop[(k + 1) % loop.count]]
            a += p.x * q.y - q.x * p.y
        }
    }
    return 0.5 * a
}

func hydroGates(_ log: inout GateLog, root: String) throws {
    var fixtures: [HydroFixture] = []
    for shape in ["round", "notes", "donut"] {
        let url = URL(fileURLWithPath: root).appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        let asset = try BalloonMeshAsset.load(try Data(contentsOf: url))
        let x = asset.keyframes.standard.map(vec)
        if shape == "donut" {
            fixtures.append(HydroFixture(name: "donut/s0", positions: x, loops: [asset.chambers[0].vertexIDs]))
            // The whole ring: outer loop counter-clockwise and the hole clockwise (a cavity with a hole).
            var loops = asset.loops.map { Array($0.start..<($0.start + $0.count)) }
            let outer = loops.indices.max { abs(netArea(x, [loops[$0]])) < abs(netArea(x, [loops[$1]])) }!
            for k in loops.indices where (netArea(x, [loops[k]]) > 0) != (k == outer) { loops[k].reverse() }
            fixtures.append(HydroFixture(name: "donut/ring", positions: x, loops: loops))
        } else {
            let outer = asset.loops[0]
            fixtures.append(HydroFixture(name: shape, positions: x, loops: [Array(outer.start..<(outer.start + outer.count))]))
        }
    }
    let angle = 0.3
    let up = Vec2(x: sin(angle), y: cos(angle))
    let w = 1000.0 * 9.81 * 0.2 // rho_w |g| D with D = 0.2 m
    func eval(_ fx: HydroFixture, _ x: [Vec2], _ aL: Double, offset: Double = 0) -> P3HydrostaticEvaluation {
        P3Hydrostatic.evaluate(positions: x, loops: fx.loops, up: up, heightOffset: offset, weightPerArea: w, liquidArea: aL)
    }
    func maxNorm(_ g: [Vec2]) -> Double { g.reduce(0.0) { max($0, $1.length) } }
    func maxDiff(_ a: [Vec2], _ b: [Vec2]) -> Double { zip(a, b).reduce(0.0) { max($0, ($1.0 - $1.1).length) } }
    // The central differences below stay away from A = A_L: there the gradient is continuous with a square-root
    // modulus (E6d), so a difference that straddles it is not a derivative test. E6b and E6c include A_L = A.
    let fractions = [0.3, 0.5, 0.9, 0.999, 1.0, 1.0 + 1e-6, 1.05]
    let smooth: Set<Double> = [0.3, 0.5, 0.9, 0.999, 1.0 + 1e-6, 1.05]
    var worstFD = 0.0, worstWet = 0.0, worstForce = 0.0, worstSide = 0.0, worstTorque = 0.0, notFullTorque = 0.0
    var worstOffsetGrad = 0.0, worstOffsetEnergy = 0.0, worstTranslate = 0.0
    var jumpLines: [String] = []
    var jumpOK = true
    for fx in fixtures {
        let a = netArea(fx.positions, fx.loops)
        let used = Set(fx.loops.flatMap { $0 })
        for fraction in fractions {
            let aL = a * fraction
            let ev = eval(fx, fx.positions, aL)
            let scale = maxNorm(ev.gradient)
            // E6a: gradient against central differences.
            let h = 1e-7
            for i in used where smooth.contains(fraction) {
                for axis in 0..<2 {
                    var xp = fx.positions, xm = fx.positions
                    if axis == 0 { xp[i].x += h; xm[i].x -= h } else { xp[i].y += h; xm[i].y -= h }
                    let fd = (eval(fx, xp, aL).energy - eval(fx, xm, aL).energy) / (2 * h)
                    let an = axis == 0 ? ev.gradient[i].x : ev.gradient[i].y
                    worstFD = max(worstFD, abs(fd - an) / scale)
                }
            }
            // E6b: fixed liquid mass (wet area, total force equals the liquid weight w A_L along -up).
            if !ev.isFull { worstWet = max(worstWet, rel(ev.wetArea, aL)) }
            let total = ev.gradient.reduce(Vec2.zero, +)
            worstForce = max(worstForce, rel(Vec2.dot(total, up), w * aL))
            worstSide = max(worstSide, abs(Vec2.dot(total, up.perpendicularCCW)) / (w * aL))
            // E6c: torque about the centroid vanishes for the exactly full cavity.
            var moment = Vec2.zero
            for loop in fx.loops {
                for k in loop.indices {
                    let p = fx.positions[loop[k]], q = fx.positions[loop[(k + 1) % loop.count]]
                    moment += (p + q) * Vec2.cross(p, q)
                }
            }
            let centroid = moment / (6.0 * a)
            var torque = 0.0
            for i in used { torque += Vec2.cross(fx.positions[i] - centroid, ev.gradient[i]) }
            let torqueScale = w * a * sqrt(a)
            if fraction == 1.0 { worstTorque = max(worstTorque, abs(torque) / torqueScale) }
            if fraction == 0.5 { notFullTorque = max(notFullTorque, abs(torque) / torqueScale) }
            // E6e: zero point and rigid translation leave the gradient unchanged (off the knife edge A_L = A, where
            // rounding may pick either branch and the square-root modulus gives about 1e-8).
            if !smooth.contains(fraction) { continue }
            let shifted = eval(fx, fx.positions, aL, offset: 1.0)
            worstOffsetGrad = max(worstOffsetGrad, maxDiff(shifted.gradient, ev.gradient) / scale)
            worstOffsetEnergy = max(worstOffsetEnergy, abs((shifted.energy - ev.energy) - w * aL) / (w * aL))
            let moved = fx.positions.map { $0 + up * 1.0 + up.perpendicularCCW * 0.37 }
            worstTranslate = max(worstTranslate, maxDiff(eval(fx, moved, aL).gradient, ev.gradient) / scale)
        }
        // E6d: gradient continuous across A = A_L: jump between A_L = A(1 - eps) (not full) and A(1 + eps) (full).
        var jumps: [Double] = []
        for eps in [1e-4, 1e-6, 1e-8, 1e-10] {
            let lo = eval(fx, fx.positions, a * (1 - eps)), hi = eval(fx, fx.positions, a * (1 + eps))
            if lo.isFull || !hi.isFull { jumpOK = false }
            jumps.append(maxDiff(lo.gradient, hi.gradient) / maxNorm(hi.gradient))
        }
        for k in 1..<jumps.count where !(jumps[k] < jumps[k - 1] / 3) { jumpOK = false }
        if !(jumps[jumps.count - 1] < 1e-4) { jumpOK = false }
        jumpLines.append("\(fx.name) " + jumps.map(e).joined(separator: " "))
    }
    log.check("E6a", worstFD < 1e-6,
              "round, notes (non-convex), donut sector, donut ring (\(fixtures.last!.loops.count) loops, hole clockwise); gravity tilted 0.3 rad; A_L/A in \(smooth.sorted()): gradient vs central difference (h=1e-7 m) worst/max|grad|=\(e(worstFD))")
    log.check("E6b", worstWet < 1e-12 && worstForce < 1e-12 && worstSide < 1e-12,
              "liquid mass fixed: wet area vs A_L worst rel=\(e(worstWet)); total force along up vs w A_L worst rel=\(e(worstForce)); sideways worst/(w A_L)=\(e(worstSide))")
    log.check("E6c", worstTorque < 1e-10,
              "exactly full cavity: torque about the area centroid /(w A^1.5)=\(e(worstTorque)) (half full, for contrast: \(e(notFullTorque)))")
    log.check("E6d", jumpOK,
              "gradient jump |grad(A_L=A(1-eps)) - grad(A_L=A(1+eps))|/max|grad| for eps 1e-4 1e-6 1e-8 1e-10: " + jumpLines.joined(separator: "; "))
    log.check("E6e", worstOffsetGrad < 1e-12 && worstOffsetEnergy < 1e-12 && worstTranslate < 1e-12,
              "height zero +1 m: gradient worst rel=\(e(worstOffsetGrad)), energy change vs w A_L worst rel=\(e(worstOffsetEnergy)); rigid translation (1 m up, 0.37 m sideways) gradient worst rel=\(e(worstTranslate))")
    // E6f: equilibrium area of a uniform scaling family with an area row does not depend on the height zero.
    var worstEquilibrium = 0.0
    var equilibriumLines: [String] = []
    for fx in fixtures {
        let a0 = netArea(fx.positions, fx.loops)
        let used = Set(fx.loops.flatMap { $0 })
        var c = Vec2.zero
        for i in used { c += fx.positions[i] }
        c = c / Double(used.count)
        for (label, liquid, goal) in [("full", a0, 0.9 * a0), ("half", 0.5 * a0, a0)] {
            let alpha = 1e-7
            func slope(_ s: Double, offset: Double, shift: Vec2) -> Double {
                let x = fx.positions.map { c + ($0 - c) * s + shift }
                let ev = P3Hydrostatic.evaluate(positions: x, loops: fx.loops, up: up, heightOffset: offset,
                                                weightPerArea: w, liquidArea: liquid)
                var d = (s * s * a0 - goal) / alpha * 2 * s * a0
                for i in used { d += Vec2.dot(ev.gradient[i], fx.positions[i] - c) }
                return d
            }
            func solve(offset: Double, shift: Vec2) -> Double {
                var lo = 0.5, hi = 1.5
                for _ in 0..<200 {
                    let mid = 0.5 * (lo + hi)
                    if slope(mid, offset: offset, shift: shift) < 0 { lo = mid } else { hi = mid }
                }
                return 0.5 * (lo + hi)
            }
            let s0 = solve(offset: 0, shift: .zero)
            let s1 = solve(offset: 1.0, shift: .zero)
            let s2 = solve(offset: 0, shift: up * 0.8)
            let d = max(abs(s1 * s1 - s0 * s0), abs(s2 * s2 - s0 * s0))
            worstEquilibrium = max(worstEquilibrium, d)
            equilibriumLines.append("\(fx.name)/\(label) A*/A0=\(String(format: "%.9f", s0 * s0))")
        }
    }
    log.check("E6f", worstEquilibrium < 1e-9,
              "equilibrium area of s(x - c) with (A - g)^2/(2 alpha) + E_liq, height zero +1 m and body lifted 0.8 m: worst |dA*|/A0=\(e(worstEquilibrium)); " + equilibriumLines.joined(separator: " "))
}

// MARK: - Retreat scenarios against the 1.x state machine

enum Frame1xCommand {
    case none, reset(P3RetreatLayer), spawnedBehind(P3RetreatLayer), manualOnce(P3RetreatLayer), disable
}

struct RetreatFrameInput {
    var shape: [Vec2]
    var contacts: [P3RetreatContact] = []
    var windows: [P3RetreatWindow] = []
    var crowded = false
    var deficit = 0.0
    var command: Frame1xCommand = .none
}

struct RetreatRecord: Equatable {
    var events: [String]
    var layer: String
    var compression: Double
    var crowd: Double
    var retreated: Double
    var blockers: [Int]
}

struct RetreatFlags {
    var pinned = false
    var removing = false
    var disabled = false
    var held = false
}

struct RetreatSliders {
    var squeeze = 50.0
    var balloonSqueeze = 80.0
    var deficit = 45.0
    var coverage = 0.9
    var hysteresis = 0.15
    var front = true
    var behind = true
    var behindProbability = 90.0

    var settings2x: P3RetreatSettings {
        P3RetreatSettings(maxSqueezeSlider: squeeze, maxBalloonSqueezeSlider: balloonSqueeze, maxAreaDeficitSlider: deficit,
                          coverageThreshold: coverage, coverageHysteresis: hysteresis, frontEnabled: front,
                          behindEnabled: behind, behindProbability: behindProbability)
    }

    func apply(_ s: inout PhysicsSettings) {
        s.maxSqueezeSlider = squeeze
        s.maxBalloonSqueezeSlider = balloonSqueeze
        s.maxAreaDeficitSlider = deficit
        s.retreatCoverageThreshold = coverage
        s.retreatCoverageHysteresis = hysteresis
        s.retreatFrontEnabled = front
        s.retreatBehindEnabled = behind
        s.retreatBehindProbability = behindProbability
    }
}

let retreatDt = 1.0 / 60.0
let discRadius = 0.15
let discCount = 64
let discCenter = Vec2(x: 0.5, y: 0.3)

func disc() -> [Vec2] {
    (0..<discCount).map { k in
        discCenter + Vec2(x: discRadius * cos(2.0 * Double.pi * Double(k) / Double(discCount)),
                          y: discRadius * sin(2.0 * Double.pi * Double(k) / Double(discCount)))
    }
}

/// Area-preserving squeeze by q along y (or along x).
func squeezed(_ q: Double, alongX: Bool = false) -> [Vec2] {
    disc().map { p in
        let d = p - discCenter
        return alongX ? discCenter + Vec2(x: d.x * (1 - q), y: d.y / (1 - q))
            : discCenter + Vec2(x: d.x / (1 - q), y: d.y * (1 - q))
    }
}

func eventString(_ event: P3RetreatEvent) -> String {
    switch event {
    case let .retreat(layer, reason, blockers): return "retreat \(layer.rawValue) \(reason.rawValue) \(blockers)"
    case let .returnToNormal(reason): return "return normal \(reason.rawValue) []"
    case .disabledReturn: return "disabledReturn normal  []"
    }
}

func eventString(_ event: Oracle1xRetreatEvent) -> String {
    "\(event.kind) \(event.layer.rawValue) \(event.reason) \(event.blockers)"
}

/// Runs the 2.x controller and the 1.x state machine glue on the same readings.
func runRetreat(_ frames: [RetreatFrameInput], sliders: RetreatSliders = RetreatSliders(), flags: RetreatFlags = RetreatFlags(),
                seed: UInt64 = 1234, freeSpan1x: Double = 1.0, settingsOverride: ((inout P3RetreatSettings) -> Void)? = nil)
    -> (twoX: [RetreatRecord], oneX: [RetreatRecord], speedLimit1x: Double) {
    Oracle1xKnobs.setFreeSpanReleaseFactor(freeSpan1x)
    let harness = Oracle1xRetreatHarness(radius: discRadius, count: discCount, seed: seed)
    sliders.apply(&harness.settings)
    harness.isPinned = flags.pinned
    harness.isRemoving = flags.removing
    harness.retreatDisabled = flags.disabled
    harness.isHeld = flags.held
    var settings = sliders.settings2x
    settingsOverride?(&settings)
    let free1x = harness.restPositions.map(vec)
    var state = P3RetreatState()
    var random = P3RetreatRandom(seed: seed)
    var layer = P3RetreatLayer.normal
    var disabled = flags.disabled
    var twoX: [RetreatRecord] = []
    var oneX: [RetreatRecord] = []
    var speedLimit = 0.0
    for input in frames {
        harness.setShape(input.shape.map { Vector2(x: $0.x - discCenter.x, y: $0.y - discCenter.y) })
        let windows1x = input.windows.map { w in
            WindowObstacle(id: w.id, frame: BoardRect(x: w.frame.x - discCenter.x, y: w.frame.y - discCenter.y,
                                                      width: w.frame.width, height: w.frame.height),
                           layer: w.blocksNormalLayer ? .normal : .behind)
        }
        // 1.x reads unit contact normals: feed it the direction of every contact force above 1e-4 N.
        let contacts1x = input.contacts.compactMap { c -> WindowContactObservation? in
            let length = sqrt(c.force.x * c.force.x + c.force.y * c.force.y)
            guard length > 1e-4 else { return nil }
            let normal = Vector2(x: c.force.x / length, y: c.force.y / length)
            switch c.source {
            case let .window(id): return WindowContactObservation(normal: normal, windowID: id)
            case .balloon: return WindowContactObservation(normal: normal, windowID: nil, isBalloon: true)
            case .wall: return WindowContactObservation(normal: normal, windowID: nil)
            }
        }
        let cover = harness.coverage(windows: windows1x)
        var readings = P3RetreatReadings(layer: layer, boundary: input.shape.map { $0 - discCenter },
                                         freeShape: free1x)
        readings.isPinned = flags.pinned
        readings.isRemoving = flags.removing
        readings.retreatDisabled = disabled
        readings.isHeld = flags.held
        readings.contacts = input.contacts
        readings.windows = input.windows.map { P3RetreatWindow(id: $0.id, frame: P3RetreatRect(
            x: $0.frame.x - discCenter.x, y: $0.frame.y - discCenter.y, width: $0.frame.width, height: $0.frame.height),
            blocksNormalLayer: $0.blocksNormalLayer) }
        readings.areaDeficit = input.deficit
        readings.coverage = cover.coverage
        readings.coveringWindowID = cover.windowID
        readings.crowded = input.crowded
        var commands: [P3RetreatCommand] = []
        let command1x: Oracle1xCommand
        switch input.command {
        case .none: command1x = .none
        case let .reset(l): commands = [.reset(layer: l)]; command1x = .reset(BalloonLayer(rawValue: l.rawValue)!)
        case let .spawnedBehind(l):
            commands = [.registerSpawnedBehind(layer: l)]; command1x = .spawnedBehind(BalloonLayer(rawValue: l.rawValue)!)
        case let .manualOnce(l):
            commands = [.registerManualOnce(layer: l)]; command1x = .manualOnce(BalloonLayer(rawValue: l.rawValue)!)
        case .disable: commands = [.disable]; command1x = .disable
        }
        let result = P3RetreatController.step(state: state, random: random, readings: readings, commands: commands,
                                              settings: settings, dt: retreatDt)
        state = result.state
        random = result.random
        layer = result.layer
        if case .disable = input.command { disabled = true }
        twoX.append(RetreatRecord(events: result.events.map(eventString), layer: layer.rawValue,
                                  compression: state.compressionDuration, crowd: state.crowdDuration,
                                  retreated: state.retreatedDuration, blockers: state.blockers))
        let ev1 = harness.frame(contacts: contacts1x, windows: windows1x, crowded: input.crowded, areaDeficit: input.deficit,
                                command: command1x, dt: retreatDt)
        speedLimit = max(speedLimit, harness.machine.speedLimitRemaining)
        oneX.append(RetreatRecord(events: ev1.map(eventString), layer: harness.layer.rawValue,
                                  compression: harness.machine.compressionDuration, crowd: harness.machine.crowdDuration,
                                  retreated: harness.machine.retreatedDuration, blockers: harness.machine.blockerIDs.sorted()))
    }
    Oracle1xKnobs.setFreeSpanReleaseFactor(0)
    return (twoX, oneX, speedLimit)
}

func firstEvent(_ records: [RetreatRecord], _ prefix: String) -> Int? {
    records.firstIndex { $0.events.contains { $0.hasPrefix(prefix) } }
}

func firstMismatch(_ a: [RetreatRecord], _ b: [RetreatRecord]) -> String {
    for (k, (x, y)) in zip(a, b).enumerated() where x != y {
        return "first mismatch at frame \(k): 2.x \(x) vs 1.x \(y)"
    }
    return "identical"
}

/// Frame index at which repeated additions of dt first reach `target` (the 1.x accumulation arithmetic).
func framesToReach(_ target: Double) -> Int {
    var t = 0.0, k = 0
    while true {
        t += retreatDt
        if t >= target { return k }
        k += 1
    }
}

func window(_ id: Int, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, normal: Bool = true) -> P3RetreatWindow {
    P3RetreatWindow(id: id, frame: P3RetreatRect(x: discCenter.x + x0, y: discCenter.y + y0, width: x1 - x0, height: y1 - y0),
                    blocksNormalLayer: normal)
}

let top = Vec2(x: 0, y: -1), bottom = Vec2(x: 0, y: 1)

func squeezeThenRelease(retreatFrames: Int = 12, clearAt: Int = 20, total: Int = 60) -> [RetreatFrameInput] {
    (0..<total).map { k in
        var f = RetreatFrameInput(shape: k < retreatFrames ? squeezed(0.6) : disc())
        if k < retreatFrames {
            f.contacts = [P3RetreatContact(source: .window(7), force: top), P3RetreatContact(source: .wall, force: bottom)]
        }
        f.windows = [k < clearAt ? window(7, -0.3, 0.02, 0.3, 0.5) : window(7, -0.3, 0.12, 0.3, 0.5)]
        return f
    }
}

func retreatGates(_ log: inout GateLog) {
    // H1a continuous squeeze, dwell-limited return.
    let a = runRetreat(squeezeThenRelease())
    let aTrigger = firstEvent(a.twoX, "retreat"), aReturn = firstEvent(a.twoX, "return")
    let expectedTrigger = framesToReach(P3RetreatTiming.squeezeDelay)
    let expectedReturn = expectedTrigger + 1 + framesToReach(P3RetreatTiming.minimumDwell)
    log.check("H1a", a.twoX == a.oneX && aTrigger == expectedTrigger && aReturn == expectedReturn,
              "continuous squeeze q=0.6 >= 0.5 against window 7 and the floor: retreat at frame \(String(describing: aTrigger)) (expected \(expectedTrigger), 0.16 s), blocker window moved off at frame 20, return at \(String(describing: aReturn)) (expected \(expectedReturn), 0.35 s dwell); 60 frames vs 1.x: \(firstMismatch(a.twoX, a.oneX))")
    // H1b intermittent squeeze: 0.1 s on, 0.033 s off, leaky integral at twice the rate.
    var frames: [RetreatFrameInput] = []
    for k in 0..<120 {
        let on = k % 8 < 6
        var f = RetreatFrameInput(shape: squeezed(on ? 0.6 : 0.3))
        f.contacts = [P3RetreatContact(source: .window(7), force: top), P3RetreatContact(source: .wall, force: bottom)]
        f.windows = [window(7, -0.3, 0.02, 0.3, 0.5)]
        frames.append(f)
    }
    let b = runRetreat(frames)
    var leak = 0.0, leakTrigger = -1
    for k in 0..<120 {
        if k % 8 < 6 { leak += retreatDt } else { leak = max(0, leak - retreatDt * 2) }
        if leak >= 0.16 { leakTrigger = k; break }
    }
    let bTrigger = firstEvent(b.twoX, "retreat")
    log.check("H1b", b.twoX == b.oneX && bTrigger == leakTrigger,
              "intermittent squeeze (6 frames on, 2 off): retreat at frame \(String(describing: bTrigger)), leaky integral reaches 0.16 s at \(leakTrigger); vs 1.x: \(firstMismatch(b.twoX, b.oneX))")
    // H1c crush with the Schmitt band, then a variant dipping below 0.8 of the threshold.
    func crushFrames(low: Double, count: Int, clearAt: Int) -> [RetreatFrameInput] {
        (0..<count).map { k in
            var f = RetreatFrameInput(shape: disc())
            f.deficit = k % 9 < 6 ? 0.46 : low
            f.windows = [k < clearAt ? window(3, -0.3, -0.05, 0.3, 0.5) : window(3, -0.3, 0.14, 0.3, 0.5)]
            return f
        }
    }
    let c1 = runRetreat(crushFrames(low: 0.40, count: 330, clearAt: 300))
    let c2 = runRetreat(crushFrames(low: 0.30, count: 330, clearAt: 300))
    // Dips just inside (0.37) and just below (0.35) the band edge 0.8 x 0.45 = 0.36 pin the Schmitt fraction to (0.778, 0.822).
    let c3 = runRetreat(crushFrames(low: 0.37, count: 330, clearAt: 300))
    let c4 = runRetreat(crushFrames(low: 0.35, count: 330, clearAt: 300))
    var crushed = 0, crushTrigger = -1, acc = 0.0
    for k in 0..<320 where k % 9 < 6 {
        acc += retreatDt
        crushed += 1
        if acc >= 3.0 { crushTrigger = k; break }
    }
    let c1Trigger = firstEvent(c1.twoX, "retreat"), c1Return = firstEvent(c1.twoX, "return")
    log.check("H1c", c1.twoX == c1.oneX && c2.twoX == c2.oneX && c1Trigger == crushTrigger && firstEvent(c2.twoX, "retreat") == nil
                && c1Return == 300 && c3.twoX == c3.oneX && firstEvent(c3.twoX, "retreat") == crushTrigger
                && c4.twoX == c4.oneX && firstEvent(c4.twoX, "retreat") == nil,
              "crush deficit 0.46 six frames, 0.40 three (inside the 0.36 to 0.45 Schmitt band): retreat at frame \(String(describing: c1Trigger)) after \(crushed) crushed frames (3.0 s, expected \(crushTrigger)), window cleared at 300, return at \(String(describing: c1Return)); dips to 0.30 decay at 3x and never retreat; dips to 0.37 retreat at \(String(describing: firstEvent(c3.twoX, "retreat"))), dips to 0.35 retreat at \(String(describing: firstEvent(c4.twoX, "retreat"))); vs 1.x: \(firstMismatch(c1.twoX, c1.oneX)) / \(firstMismatch(c2.twoX, c2.oneX)) / \(firstMismatch(c3.twoX, c3.oneX)) / \(firstMismatch(c4.twoX, c4.oneX))")
    // H1d cover (1.x also needs the worst squeeze, so the shape is squeezed), dwell-limited return.
    let coverFrames: [RetreatFrameInput] = (0..<90).map { k in
        var f = RetreatFrameInput(shape: squeezed(0.6))
        f.windows = [k < 40 ? window(11, -0.4, -0.2, 0.4, 0.2) : window(11, -0.4, 0.0, 0.4, 0.2)]
        return f
    }
    let d = runRetreat(coverFrames)
    let dTrigger = firstEvent(d.twoX, "retreat"), dReturn = firstEvent(d.twoX, "return")
    let coverTrigger = framesToReach(P3RetreatTiming.crowdDelay)
    log.check("H1d", d.twoX == d.oneX && dTrigger == coverTrigger && dReturn == coverTrigger + 1 + framesToReach(0.35),
              "cover 1.0 by window 11: retreat at frame \(String(describing: dTrigger)) (0.6 s, expected \(coverTrigger)), coverage 0.5 from frame 40, return at \(String(describing: dReturn)) (dwell-limited as in 1.x); vs 1.x: \(firstMismatch(d.twoX, d.oneX))")
    // H1e crowd: 0.6 s, return as soon as the layer is no longer crowded (no dwell).
    let crowdFrames: [RetreatFrameInput] = (0..<70).map { k in
        var f = RetreatFrameInput(shape: disc())
        f.crowded = k < 45
        return f
    }
    let crowd = runRetreat(crowdFrames)
    log.check("H1e", crowd.twoX == crowd.oneX && firstEvent(crowd.twoX, "retreat") == coverTrigger && firstEvent(crowd.twoX, "return") == 45,
              "crowded until frame 45: retreat at \(String(describing: firstEvent(crowd.twoX, "retreat"))), return at \(String(describing: firstEvent(crowd.twoX, "return"))) (no dwell); vs 1.x: \(firstMismatch(crowd.twoX, crowd.oneX))")
    // H1f spawned behind and H1g manual once: return on the first reading below 0.25 overlap, no dwell.
    let spawnFrames: [RetreatFrameInput] = (0..<20).map { k in
        var f = RetreatFrameInput(shape: disc())
        if k == 0 { f.command = .spawnedBehind(.behind) }
        f.windows = [k < 5 ? window(4, -0.3, -0.05, 0.3, 0.5) : window(4, -0.3, 0.16, 0.3, 0.5)]
        return f
    }
    let spawn = runRetreat(spawnFrames)
    let spawnReturn = firstEvent(spawn.twoX, "return")
    log.check("H1f", spawn.twoX == spawn.oneX && spawnReturn == 5,
              "spawned behind under window 4 (overlap > 0.25 until frame 5): return at frame \(String(describing: spawnReturn)) (within 1 to 12 frames of the window clearing); vs 1.x: \(firstMismatch(spawn.twoX, spawn.oneX))")
    let manualFrames: [RetreatFrameInput] = (0..<20).map { k in
        var f = RetreatFrameInput(shape: disc())
        if k == 0 { f.command = .manualOnce(.front) }
        f.windows = [k < 8 ? window(4, -0.3, -0.05, 0.3, 0.5) : window(4, -0.3, 0.16, 0.3, 0.5)]
        return f
    }
    let manual = runRetreat(manualFrames)
    // Moved once to the normal layer: 1.x only resets, so the ball stays exposed to squeeze retreat.
    var toNormal = squeezeThenRelease()
    toNormal[0].command = .manualOnce(.normal)
    let manualNormal = runRetreat(toNormal)
    let normalTrigger = firstEvent(manualNormal.twoX, "retreat")
    log.check("H1g", manual.twoX == manual.oneX && firstEvent(manual.twoX, "return") == 8
                && manualNormal.twoX == manualNormal.oneX && normalTrigger == expectedTrigger + 1
                && manualNormal.twoX[0].events.isEmpty && manualNormal.twoX[0].layer == "normal",
              "moved once to the front under window 4 until frame 8: return at \(String(describing: firstEvent(manual.twoX, "return"))); vs 1.x: \(firstMismatch(manual.twoX, manual.oneX)); moved once to the normal layer at frame 0 then squeezed as in H1a: squeeze retreat at \(String(describing: normalTrigger)) (expected \(expectedTrigger + 1), the command reset the timer), vs 1.x: \(firstMismatch(manualNormal.twoX, manualNormal.oneX))")
    // H1h seeded layer draws.
    var cycles: [RetreatFrameInput] = []
    for _ in 0..<8 {
        for k in 0..<40 {
            var f = RetreatFrameInput(shape: k < 12 ? squeezed(0.6) : disc())
            if k < 12 { f.contacts = [P3RetreatContact(source: .window(7), force: top), P3RetreatContact(source: .wall, force: bottom)] }
            f.windows = [window(7, -0.3, 0.2, 0.3, 0.5)]
            cycles.append(f)
        }
    }
    let r1 = runRetreat(cycles, seed: 99)
    let r2 = runRetreat(cycles, seed: 99)
    let held = runRetreat(cycles, flags: RetreatFlags(held: true), seed: 99)
    var behindOnly = RetreatSliders(); behindOnly.front = false
    let rb = runRetreat(cycles, sliders: behindOnly, seed: 99)
    func retreatLayers(_ records: [RetreatRecord]) -> [String] {
        let events: [String] = records.flatMap { $0.events }
        return events.filter { $0.hasPrefix("retreat") }.map { String($0.split(separator: " ")[1]) }
    }
    var even = RetreatSliders(); even.behindProbability = 50
    let rm = runRetreat(cycles, sliders: even, seed: 99)
    let layers = retreatLayers(r1.twoX), heldLayers = retreatLayers(held.twoX), behindLayers = retreatLayers(rb.twoX)
    let mixed = retreatLayers(rm.twoX)
    log.check("H1h", r1.twoX == r1.oneX && r1.twoX == r2.twoX && held.twoX == held.oneX && rb.twoX == rb.oneX
                && layers.count == 8 && heldLayers.allSatisfy { $0 == "front" } && behindLayers.allSatisfy { $0 == "behind" }
                && rm.twoX == rm.oneX && mixed.count == 8 && mixed.contains("front") && mixed.contains("behind"),
              "8 squeeze cycles, seed 99, behind chance 0.9: layers \(layers.joined(separator: ",")) equal to 1.x and to a rerun; behind chance 0.5: \(mixed.joined(separator: ",")) (both layers) equal to 1.x: \(firstMismatch(rm.twoX, rm.oneX)); held ball always front (\(heldLayers.count)); behind-only always behind (\(behindLayers.count))")
    // H1i balls that never retreat, and setRetreatDisabled during a retreat.
    let pinned = runRetreat(squeezeThenRelease(), flags: RetreatFlags(pinned: true))
    let removing = runRetreat(squeezeThenRelease(), flags: RetreatFlags(removing: true))
    let disabledRun = runRetreat(squeezeThenRelease(), flags: RetreatFlags(disabled: true))
    var bothOff = RetreatSliders(); bothOff.front = false; bothOff.behind = false
    let off = runRetreat(squeezeThenRelease(), sliders: bothOff)
    var disableFrames = squeezeThenRelease(total: 30)
    disableFrames[15].command = .disable
    let disable = runRetreat(disableFrames)
    let silent = [pinned, removing, disabledRun, off].allSatisfy { run in
        run.twoX == run.oneX && run.twoX.allSatisfy { $0.events.isEmpty }
    }
    log.check("H1i", silent && disable.twoX == disable.oneX && firstEvent(disable.twoX, "disabledReturn") == 15,
              "pinned, removing, retreat-disabled and both directions off: no events and equal to 1.x; setRetreatDisabled at frame 15 of a retreat: immediate return at \(String(describing: firstEvent(disable.twoX, "disabledReturn"))); vs 1.x: \(firstMismatch(disable.twoX, disable.oneX))")
    // H1j slider 0 and 100.
    var zero = RetreatSliders(); zero.squeeze = 0
    var hundred = RetreatSliders(); hundred.squeeze = 100
    let restContact: [RetreatFrameInput] = (0..<40).map { _ in
        var f = RetreatFrameInput(shape: disc())
        f.contacts = [P3RetreatContact(source: .window(7), force: top), P3RetreatContact(source: .wall, force: bottom)]
        f.windows = [window(7, -0.3, 0.2, 0.3, 0.5)]
        return f
    }
    let z = runRetreat(restContact, sliders: zero)
    let hard = Array(repeating: squeezeThenRelease(retreatFrames: 600, clearAt: 700, total: 600)[0], count: 600)
    let never = runRetreat(hard, sliders: hundred)
    log.check("H1j", z.twoX == z.oneX && firstEvent(z.twoX, "retreat") == expectedTrigger && never.twoX == never.oneX
                && firstEvent(never.twoX, "retreat") == nil,
              "slider 0: an opposed contact at q=0 retreats at frame \(String(describing: firstEvent(z.twoX, "retreat"))) (0.16 s); slider 100: no retreat in 600 frames at q=0.6")
    // H1k squeezed only between a balloon and the floor: no window blocker, so no retreat (1.x behavior).
    let pinch: [RetreatFrameInput] = (0..<120).map { _ in
        var f = RetreatFrameInput(shape: squeezed(0.9))
        f.contacts = [P3RetreatContact(source: .balloon, force: top), P3RetreatContact(source: .wall, force: bottom)]
        return f
    }
    let k = runRetreat(pinch)
    log.check("H1k", k.twoX == k.oneX && firstEvent(k.twoX, "retreat") == nil && (k.twoX.last?.compression ?? 0) > 1.0,
              "balloon-floor pinch q=0.9 >= 0.8: compression timer \(e(k.twoX.last?.compression ?? 0)) s but no window blocker, no retreat; equal to 1.x")
    // H1l cover return line floor at half the threshold.
    var low = RetreatSliders(); low.coverage = 0.1
    let floorFrames: [RetreatFrameInput] = (0..<120).map { k in
        var f = RetreatFrameInput(shape: squeezed(0.6))
        let hi = k < 70 ? 0.2 : (k < 95 ? 0.07 : 0.03)
        let box = P3RetreatRect.bounding(squeezed(0.6).map { $0 - discCenter })
        f.windows = [window(12, box.minX, box.minY, box.maxX, box.minY + box.height * hi)]
        return f
    }
    let fl = runRetreat(floorFrames, sliders: low)
    // The trigger line is clamped to [0.05, 1]: threshold 1.2 still covers at coverage 1.0, threshold 0.02 does not at 0.03.
    var above = RetreatSliders(); above.coverage = 1.2
    let fullCover: [RetreatFrameInput] = (0..<60).map { _ in
        var f = RetreatFrameInput(shape: squeezed(0.6))
        f.windows = [window(11, -0.4, -0.2, 0.4, 0.2)]
        return f
    }
    let clampHigh = runRetreat(fullCover, sliders: above)
    var tiny = RetreatSliders(); tiny.coverage = 0.02
    let sliver: [RetreatFrameInput] = (0..<60).map { _ in
        var f = RetreatFrameInput(shape: squeezed(0.6))
        let box = P3RetreatRect.bounding(squeezed(0.6).map { $0 - discCenter })
        f.windows = [window(12, box.minX, box.minY, box.maxX, box.minY + box.height * 0.03)]
        return f
    }
    let clampLow = runRetreat(sliver, sliders: tiny)
    log.check("H1l", fl.twoX == fl.oneX && firstEvent(fl.twoX, "retreat") != nil && firstEvent(fl.twoX, "return") == 95
                && clampHigh.twoX == clampHigh.oneX && firstEvent(clampHigh.twoX, "retreat") == coverTrigger
                && clampLow.twoX == clampLow.oneX && firstEvent(clampLow.twoX, "retreat") == nil,
              "cover threshold 0.1 (hysteresis 0.15): return line max(-0.05, 0.05); coverage 0.07 stays, 0.03 returns at frame \(String(describing: firstEvent(fl.twoX, "return"))); vs 1.x: \(firstMismatch(fl.twoX, fl.oneX)); trigger line clamped to [0.05, 1]: threshold 1.2 at coverage 1.0 retreats at \(String(describing: firstEvent(clampHigh.twoX, "retreat"))), threshold 0.02 at coverage 0.03 at \(String(describing: firstEvent(clampLow.twoX, "retreat"))); vs 1.x: \(firstMismatch(clampHigh.twoX, clampHigh.oneX)) / \(firstMismatch(clampLow.twoX, clampLow.oneX))")
    // H1m slider mapping.
    var mappingOK = true
    for (sq, bs, def, front, behind, prob) in [(50.0, 80.0, 45.0, true, true, 90.0), (0, 100, 100, true, false, 30),
                                               (100, 0, 0, false, true, 50), (37, 64, 12, false, false, 70)] {
        var ps = PhysicsSettings()
        let sl = RetreatSliders(squeeze: sq, balloonSqueeze: bs, deficit: def, front: front, behind: behind, behindProbability: prob)
        sl.apply(&ps)
        let s2 = sl.settings2x
        mappingOK = mappingOK && s2.squeezeThreshold == ps.squeezeThreshold && s2.balloonSqueezeThreshold == ps.balloonSqueezeThreshold
            && s2.areaDeficitThreshold == ps.areaDeficitThreshold && s2.behindChance == ps.behindRetreatChance
            && s2.canRetreat == (ps.retreatEnabled && (ps.retreatFrontEnabled || ps.retreatBehindEnabled))
    }
    log.check("H1m", mappingOK && Oracle1xKnobs.minRetreatDwellSeconds == P3RetreatTiming.minimumDwell
                && Oracle1xKnobs.squeezeReleaseMaxOverlap == P3RetreatTiming.squeezeReleaseMaxOverlap
                && Oracle1xKnobs.crushReleaseMaxOverlap == P3RetreatTiming.crushReleaseMaxOverlap
                && Oracle1xKnobs.crowdRetreatDelay == P3RetreatTiming.crowdDelay && Oracle1xKnobs.crushRetreatDelay == P3RetreatTiming.crushDelay
                && RetreatStateMachine.retreatDelay == P3RetreatTiming.squeezeDelay && RetreatStateMachine.safetyMargin == P3RetreatTiming.safetyMargin,
              "slider mapping equals 1.x PhysicsSettings on 4 settings; delays 0.16/0.6/3.0 s, dwell 0.35 s, release overlaps 0.30/0.25 and margin 18 mm equal to the 1.x constants")

    // H1n which windows and which overlap line each return reads. Window y0 = 0.077 gives overlap 0.27 of the disc's
    // safety zone (between 0.25 and 0.30), y0 = -0.05 gives 0.65 and y0 = 0.16 gives 0.024.
    let overlapLow = 0.077
    func holdThenClear(_ id: Int, heavyUntil: Int, midUntil: Int, _ k: Int) -> P3RetreatWindow {
        window(id, -0.3, k < heavyUntil ? -0.05 : (k < midUntil ? overlapLow : 0.16), 0.3, 0.5)
    }
    let zoneOverlap = P3RetreatController.overlapRatio([window(4, -0.3, overlapLow, 0.3, 0.5)],
                                                       box: P3RetreatRect.bounding(disc())) { _ in true }
    // Squeeze: blocker 7 drops to 0.27 at frame 20 while a non-blocking normal window 5 keeps 0.44 over the ball.
    let squeezeMid: [RetreatFrameInput] = (0..<60).map { k in
        var f = RetreatFrameInput(shape: k < 12 ? squeezed(0.6) : disc())
        if k < 12 { f.contacts = [P3RetreatContact(source: .window(7), force: top), P3RetreatContact(source: .wall, force: bottom)] }
        f.windows = [k < 20 ? window(7, -0.3, 0.02, 0.3, 0.5) : window(7, -0.3, overlapLow, 0.3, 0.5),
                     window(5, -0.3, -0.5, 0.3, -0.02)]
        return f
    }
    let nSqueeze = runRetreat(squeezeMid)
    // Crush, spawned behind and moved once: all normal windows against 0.25, so 0.27 holds them.
    let crushDelayFrames = framesToReach(P3RetreatTiming.crushDelay)
    let crushMid: [RetreatFrameInput] = (0..<300).map { k in
        var f = RetreatFrameInput(shape: disc())
        f.deficit = k < 200 ? 0.46 : 0
        f.windows = [holdThenClear(3, heavyUntil: 200, midUntil: 260, k)]
        return f
    }
    let nCrush = runRetreat(crushMid)
    func onceFrames(_ command: Frame1xCommand) -> [RetreatFrameInput] {
        (0..<30).map { k in
            var f = RetreatFrameInput(shape: disc())
            if k == 0 { f.command = command }
            f.windows = [holdThenClear(4, heavyUntil: 5, midUntil: 12, k)]
            return f
        }
    }
    let nSpawn = runRetreat(onceFrames(.spawnedBehind(.behind)))
    let nManual = runRetreat(onceFrames(.manualOnce(.front)))
    let nRuns = [nSqueeze, nCrush, nSpawn, nManual]
    log.check("H1n", nRuns.allSatisfy { $0.twoX == $0.oneX } && zoneOverlap > 0.25 && zoneOverlap < 0.30
                && firstEvent(nSqueeze.twoX, "retreat") == expectedTrigger && firstEvent(nSqueeze.twoX, "return") == expectedReturn
                && firstEvent(nCrush.twoX, "retreat") == crushDelayFrames && firstEvent(nCrush.twoX, "return") == 260
                && firstEvent(nSpawn.twoX, "return") == 12 && firstEvent(nManual.twoX, "return") == 12,
              "overlap \(String(format: "%.3f", zoneOverlap)) between 0.25 and 0.30: squeeze (blocker window 7 only, a non-blocking normal window 5 stays at 0.44) returns at \(String(describing: firstEvent(nSqueeze.twoX, "return"))) (expected \(expectedReturn)); crush (retreat at \(String(describing: firstEvent(nCrush.twoX, "retreat")))) held until the window clears at 260, returns at \(String(describing: firstEvent(nCrush.twoX, "return"))); spawned behind and moved once held until 12, return at \(String(describing: firstEvent(nSpawn.twoX, "return"))) and \(String(describing: firstEvent(nManual.twoX, "return"))); vs 1.x: " + nRuns.map { firstMismatch($0.twoX, $0.oneX) }.joined(separator: " / "))
    // H1o free span reference while the retreated shape is still squeezed: the zone (box + 18 mm each side) is
    // narrower than the free width, so the gate holds until the shape relaxes at frame 80.
    let stillSqueezed: [RetreatFrameInput] = (0..<120).map { k in
        var f = RetreatFrameInput(shape: k < 12 ? squeezed(0.6, alongX: true) : (k < 80 ? squeezed(0.3, alongX: true) : disc()))
        if k < 12 {
            f.contacts = [P3RetreatContact(source: .window(8), force: Vec2(x: 1, y: 0)), P3RetreatContact(source: .window(9), force: Vec2(x: -1, y: 0))]
        }
        let gap = 1.2 * 2 * discRadius
        f.windows = [window(8, -1.0, -0.5, -gap / 2, 0.5), window(9, gap / 2, -0.5, 1.0, 0.5)]
        return f
    }
    let o = runRetreat(stillSqueezed)
    let squeezedBox = P3RetreatRect.bounding(squeezed(0.3, alongX: true))
    log.check("H1o", o.twoX == o.oneX && firstEvent(o.twoX, "retreat") == expectedTrigger && firstEvent(o.twoX, "return") == 80,
              "squeezed between windows 8 and 9, gap 1.2 ball widths, retreated shape kept at q=0.3 (box width \(String(format: "%.3f", squeezedBox.width)) m < free width \(String(format: "%.3f", 2 * discRadius)) m) until frame 80: reference max(free, box) holds the return to \(String(describing: firstEvent(o.twoX, "return"))); vs 1.x: \(firstMismatch(o.twoX, o.oneX))")
    // H1p contact forces: only the direction of each per-object force above 1e-4 N counts.
    func scaledForces(_ frames: [RetreatFrameInput], _ scale: Double) -> [RetreatFrameInput] {
        frames.map { f in
            var g = f
            g.contacts = f.contacts.map { P3RetreatContact(source: $0.source, force: $0.force * scale) }
            return g
        }
    }
    let milli = runRetreat(scaledForces(squeezeThenRelease(), 3e-3))
    let large = runRetreat(scaledForces(squeezeThenRelease(), 40))
    let faint: [RetreatFrameInput] = (0..<60).map { _ in
        var f = RetreatFrameInput(shape: squeezed(0.6))
        f.contacts = [P3RetreatContact(source: .window(7), force: top), P3RetreatContact(source: .wall, force: bottom * 5e-5)]
        f.windows = [window(7, -0.3, 0.02, 0.3, 0.5)]
        return f
    }
    let sub = runRetreat(faint)
    let walls: [RetreatFrameInput] = (0..<60).map { _ in
        var f = RetreatFrameInput(shape: squeezed(0.6))
        f.contacts = [P3RetreatContact(source: .wall, force: top * 2), P3RetreatContact(source: .wall, force: bottom * 2)]
        return f
    }
    let wallPinch = runRetreat(walls)
    log.check("H1p", milli.twoX == a.twoX && large.twoX == a.twoX && milli.twoX == milli.oneX && large.twoX == large.oneX
                && sub.twoX == sub.oneX && firstEvent(sub.twoX, "retreat") == nil && (sub.twoX.last?.compression ?? 1) == 0
                && wallPinch.twoX == wallPinch.oneX && firstEvent(wallPinch.twoX, "retreat") == nil,
              "H1a with forces x3e-3 and x40 N: records equal to the unit-force run (\(firstMismatch(milli.twoX, a.twoX)) / \(firstMismatch(large.twoX, a.twoX))) and to 1.x fed the unit normals; window 7 at 1 N against a 5e-5 N floor contact (below 1e-4 N): no opposed pair, compression \(e(sub.twoX.last?.compression ?? 1)) s, no retreat; wall-wall pinch at 2 N: no retreat; vs 1.x: \(firstMismatch(sub.twoX, sub.oneX)) / \(firstMismatch(wallPinch.twoX, wallPinch.oneX))")

    // Declared differences.
    // HX1 free span release on by default: side windows 8 and 9 leave a 0.9 ball-width gap, then 1.2.
    let sideFrames: [RetreatFrameInput] = (0..<120).map { k in
        var f = RetreatFrameInput(shape: k < 12 ? squeezed(0.6, alongX: true) : disc())
        if k < 12 {
            f.contacts = [P3RetreatContact(source: .window(8), force: Vec2(x: 1, y: 0)), P3RetreatContact(source: .window(9), force: Vec2(x: -1, y: 0))]
        }
        let gap = (k < 80 ? 0.9 : 1.2) * 2 * discRadius
        f.windows = [window(8, -1.0, -0.5, -gap / 2, 0.5), window(9, gap / 2, -0.5, 1.0, 0.5)]
        return f
    }
    let gap2x = runRetreat(sideFrames)
    let gapDefault = runRetreat(sideFrames, freeSpan1x: 0)
    let return2x = firstEvent(gap2x.twoX, "return"), return1xDefault = firstEvent(gapDefault.oneX, "return")
    log.check("HX1", gap2x.twoX == gap2x.oneX && return2x == 80 && (return1xDefault ?? 999) < 80,
              "declared difference, free span gate on by default: squeezed between windows 8 and 9, gap 0.9 ball width until frame 80 then 1.2; 2.x returns at \(String(describing: return2x)) (equal to 1.x with freeSpanReleaseFactor=1: \(firstMismatch(gap2x.twoX, gap2x.oneX))); 1.x default (factor 0) returns into the narrow gap at \(String(describing: return1xDefault))")
    // HX2 cover reads only the coverage (design H.2 table, HD6); 1.x also needs worstSqueeze >= threshold.
    let bare: [RetreatFrameInput] = (0..<60).map { _ in
        var f = RetreatFrameInput(shape: disc())
        f.windows = [window(11, -0.4, -0.2, 0.4, 0.2)]
        return f
    }
    let hx2 = runRetreat(bare)
    log.check("HX2", firstEvent(hx2.twoX, "retreat") == coverTrigger && firstEvent(hx2.oneX, "retreat") == nil,
              "declared difference, cover without squeeze: unsqueezed ball fully covered by window 11; 2.x cover retreat at frame \(String(describing: firstEvent(hx2.twoX, "retreat"))), 1.x none (its cover also needs worstSqueeze >= 0.5)")
    log.check("HX3", a.speedLimit1x == 0.35 && !Oracle1xKnobs.driftOutOfCoverEnabled,
              "declared difference, no speed limit or drift: in H1a the 1.x glue lights speedLimitRemaining=\(a.speedLimit1x) s on retreat and return (retreatMaxSpeed clamp, frame displacement and transport caps follow it), 1.x driftOutOfCoverEnabled=\(Oracle1xKnobs.driftOutOfCoverEnabled) by default; the 2.x controller has no such state and emits the same events")
}

@main
struct P3GasMediumTests {
    static func main() throws {
        let root = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath
        var log = GateLog()
        latexGates(&log)
        let fixtures = try loadChamberFixtures(root: root)
        constantGates(&log, fixtures: fixtures)
        fillMapGates(&log, fixtures: fixtures)
        potentialAndTargetGates(&log, fixtures: fixtures)
        legacyEquilibriumGates(&log, fixtures: fixtures)
        try hydroGates(&log, root: root)
        retreatGates(&log)
        log.finish()
    }
}
