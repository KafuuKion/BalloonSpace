import Foundation

// P3-D2a static and structural allocation gates: LF0 (asset premises, Q72 neck premise, convexity), LF2 and LF2b
// (uniform consistency), LF3 (exact constraint, Lambda bracket, delta), LF9b (convexity pre-condition).

enum LFGatesStatic {
    static let h = 1.0 / 240.0

    static func lf0(_ ctx: inout LFContext) throws {
        for shape in LFAssets.shapes {
            let part = try ctx.partition(shape)
            let again = try P3LFPartition.make(mesh: LFAssets.load(ctx.assets, shape), parameters: ctx.params)
            let reproducible = part.labels == again.labels && part.widthStd == again.widthStd && part.seeds == again.seeds
                && part.omega.count == again.omega.count
                && zip(part.omega, again.omega).allSatisfy { a, b in a.count == b.count && zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 } }
            let map = try ctx.map(shape, P3LFSetting(.baseline))
            let mesh = map.mesh
            let tub = map.tub
            var monotone = true, peaks = true, lambdaOK = true
            var minTriangleRatio = Double.infinity
            var worstLambda1 = 0.0, worstGeo = 0.0
            var enveloped: [String] = []
            for k in 0..<map.regionCount {
                let law = map.laws[k]
                monotone = monotone && law.area.isStrictlyIncreasing && law.stretchArea.isStrictlyIncreasing
                peaks = peaks && law.hasPeak && law.fPeak < law.fValley
                if !map.partition.isNeck[k] {
                    worstLambda1 = max(worstLambda1, law.lam1 / mesh.lambdaRef - 1)
                    let geo1 = mesh.lambdaStd * law.s1 / law.sStd
                    if geo1 > mesh.lambdaRef * (1 + 1e-3) { enveloped.append("R\(k) \(fmt(geo1 / mesh.lambdaRef - 1, 4))") }
                    worstGeo = max(worstGeo, geo1 / mesh.lambdaRef - 1)
                    lambdaOK = lambdaOK && law.lam1 <= mesh.lambdaRef * (1 + 1e-3) && law.lam1 < tub.law.clampLambda
                }
                for ti in map.partition.regionTriangles[k] {
                    let t = mesh.triangles[ti]
                    func area(_ f: Double) -> Double {
                        let a = mesh.rawPosition(t[0], fill: f), b = mesh.rawPosition(t[1], fill: f), c = mesh.rawPosition(t[2], fill: f)
                        return 0.5 * Vec2.cross(b - a, c - a)
                    }
                    let aN = area(0.5)
                    for i in 0...64 { minTriangleRatio = min(minTriangleRatio, area(Double(i) / 64) / aN) }
                }
            }
            // delta bracket monotonicity: sum_t A_t(X_raw(f + delta)) on a 201-point grid of delta, uniform and non-uniform states
            var deltaMonotone = true
            var states: [[Double]] = [0.05, 0.25, 0.5, 0.75, 0.95].map { [Double](repeating: $0, count: map.regionCount) }
            states.append((0..<map.regionCount).map { k in k % 2 == 0 ? 0.6 : 0.03 })
            for st in states {
                let base = map.baseVertexFills(st)
                var prev = -Double.infinity
                for i in 0...200 {
                    let d = -1 + 2 * Double(i) / 200
                    let a = map.netArea(vertexFills: base.map { min(max($0 + d, 0), 1) })
                    if a < prev - 1e-15 * abs(a) { deltaMonotone = false }
                    prev = a
                }
            }
            let ok = reproducible && monotone && peaks && lambdaOK && minTriangleRatio > 0 && deltaMonotone
            lfEmit(LFGateRow(gate: "LF0", shape: shape, setting: "registration", pass: ok,
                             detail: "K=\(map.regionCount) (neck region \(map.partition.neckRegion.map(String.init) ?? "none"): \(map.partition.neckRule)); reproducible \(reproducible); A_k and A~_k strictly increasing \(monotone); f_pk, f_valley solvable \(peaks); body lambda_k(1)/lambda_ref-1 max \(fmtE(worstLambda1)) (<= 1e-3 and below clamp \(fmt(tub.law.clampLambda, 4)): \(lambdaOK)); geometric A~_k(1) stretch excess max \(fmtE(worstGeo))\(enveloped.isEmpty ? "" : ", envelope lambda_k(1) = lambda_ref applied and reported for " + enveloped.joined(separator: ", ")); min triangle area ratio along the tri-state path \(fmt(minTriangleRatio, 4)); delta-bracket area monotone on 6 states \(deltaMonotone); D_half \(fmt(map.dHalf, 2))",
                             numbers: ["K": Double(map.regionCount), "minTriangleRatio": minTriangleRatio, "lambda1Excess": worstLambda1]))
            // Q72 premise of the neck: its skin rest (the deflated key frame) about the normal shape, so that the standard
            // state lies on its low branch (lambda_neck,std < lambda_pk)
            if let geo = map.neckStandardStretchGeometric {
                let q72 = geo < tub.lambdaPeak
                lfEmit(LFGateRow(gate: "LF0-Q72", shape: shape, setting: "asset", pass: q72,
                                 detail: "neck skin-rest stretch from the asset sqrt(A_neck(0.5)/A_neck(0)) = \(fmt(geo)) vs lambda_pk \(fmt(tub.lambdaPeak)); \(q72 ? "Q72 premise holds" : "asset not Q72-conform (Q57 sigma_neck neck), the gates use lambda_neck,std = \(fmt(ctx.params.neckStandardStretch ?? geo)) until the Q72 neck assets are registered")",
                                 numbers: ["neckStretch": geo]))
            }
            // convexity at h_ref for every setting (and the Q71 tiers)
            for s in lfSettings {
                for (tier, m) in LFGatesDynamic.neckTiers {
                    let mp = try ctx.map(shape, P3LFSetting(s, neckMultiplier: m))
                    let margin = mp.convexityMargins(h: ctx.params.hRef).min()!
                    lfEmit(LFGateRow(gate: "LF0-convex", shape: shape, setting: "\(s.rawValue) \(tier)", pass: margin > 0,
                                     detail: "min over regions of (min dP/dalpha + 1/(mu_k h_ref)) mu_k h_ref = \(fmt(margin, 4)) (design 0.1)"))
                }
            }
        }
    }

    static func lf2(_ ctx: inout LFContext) throws {
        for shape in ["notes", "bunny", "round", "donut"] {
            for s in lfSettings {
                let map = try ctx.map(shape, P3LFSetting(s))
                let drv = ctx.driver(map)
                // uniform placement from the deflated state through the peak and the valley to A_std, then skin leak to 0.2 A_std
                let up = drv.ramp(from: drv.deflatedArea, to: drv.standardArea, seconds: 10, h: h, mode: .uniform)
                let down = drv.ramp(from: drv.standardArea, to: drv.deflatedArea + 0.2 * (drv.standardArea - drv.deflatedArea), seconds: 10,
                                    h: h, mode: .uniform)
                let tr = lfRun(map, up + down, from: map.uniformState(fill: 0))
                let bitwise = tr.fills.allSatisfy { row in row.allSatisfy { $0 == row[0] } }
                let resid = tr.residual.max() ?? 0
                // non-uniform start: differences preserved up to rounding (clipping excepted)
                let nz = lfRun(map, drv.ramp(from: drv.deflatedArea, to: 0.3 * drv.standardArea + 0.7 * drv.deflatedArea, seconds: 3, h: h,
                                             mode: .inflate(map.nozzle)), from: map.uniformState(fill: 0)).final
                let aNZ = map.allocatedArea(nz.fill)
                let tr2 = lfRun(map, drv.ramp(from: aNZ, to: aNZ + 0.05 * (drv.standardArea - drv.deflatedArea), seconds: 1, h: h, mode: .uniform), from: nz)
                var diffDev = 0.0
                for row in tr2.fills {
                    for a in 0..<map.regionCount { for b in 0..<map.regionCount where row[a] > 0 && row[a] < 1 && row[b] > 0 && row[b] < 1 {
                        diffDev = max(diffDev, abs((row[a] - row[b]) - (nz.fill[a] - nz.fill[b])))
                    } }
                }
                // 2.6 solve with equal (zero) premiums on one monotone branch: uniform start stays uniform (body regions)
                var v = P3LFVariant(); v.uniformViaSolve = true; v.freezeNeck = true
                let mv = try ctx.map(shape, P3LFSetting(s), variant: v)
                var devA = 0.0, devC = 0.0, devCAll = 0.0
                for (f0, f1, isC) in [(0.005, 0.03, false), (0.7, 0.9, true)] {
                    let segs = drv.ramp(from: mv.totalArea.area(at: f0), to: mv.totalArea.area(at: f1), seconds: 1, h: h, mode: .uniform)
                    let t = lfRun(mv, segs, from: mv.uniformState(fill: f0))
                    for (i, row) in t.fills.enumerated() {
                        let F = mv.globalFill(area: t.target[i])
                        for k in mv.bodyRegions {
                            if isC { devC = max(devC, abs(row[k] - F)) } else { devA = max(devA, abs(row[k] - F)) }
                        }
                        if isC { for k in 0..<mv.regionCount { devCAll = max(devCAll, abs(row[k] - F)) } }
                    }
                }
                lfEmit(LFGateRow(gate: "LF2-rule", shape: shape, setting: s.rawValue, pass: bitwise && resid <= 1e-12 && diffDev <= 1e-14,
                                 detail: "equal-delta-f rule: bitwise uniform through peak and valley \(bitwise), residual \(fmtE(resid)), non-uniform differences preserved to \(fmtE(diffDev))"))
                let ok = devA <= 1e-12 && devC <= 1e-12
                lfEmit(LFGateRow(gate: "LF2-solve", shape: shape, setting: s.rawValue, pass: ok,
                                 detail: "equal-delta-f rule uniform start through peak and valley to A_std and leak to 0.2: bitwise uniform \(bitwise), residual \(fmtE(resid)); non-uniform start differences preserved to \(fmtE(diffDev)); 2.6 solve with equal premiums from a uniform start: A branch max |f_k - F| \(fmtE(devA)), C branch body \(fmtE(devC)) (neck held at its start fill: with Q72 the neck has its own law, so a uniform state is not an equilibrium with the neck free)",
                                 numbers: ["devA": devA, "devC": devC, "diffDev": diffDev]))
            }
        }
        // LF2b: uniform through the peak with mu scaled 1, 0.5, 0.25
        for shape in ["notes", "bunny"] {
            var digests: [UInt64] = []
            var allEqual = true
            for mu in [1.0, 0.5, 0.25] {
                var p = ctx.params; p.muScale = mu
                let map = try ctx.map(shape, P3LFSetting(.baseline), params: mu == 1 ? nil : p)
                let drv = ctx.driver(map)
                let segs = drv.ramp(from: drv.deflatedArea, to: drv.standardArea, seconds: 10, h: h, mode: .uniform)
                    + drv.ramp(from: drv.standardArea, to: drv.deflatedArea + 0.2 * (drv.standardArea - drv.deflatedArea), seconds: 10, h: h, mode: .uniform)
                let tr = lfRun(map, segs, from: map.uniformState(fill: 0))
                allEqual = allEqual && tr.fills.allSatisfy { row in row.allSatisfy { $0 == row[0] } }
                digests.append(lfDigest(tr))
            }
            let same = Set(digests).count == 1
            lfEmit(LFGateRow(gate: "LF2b", shape: shape, setting: "baseline", pass: allEqual && same,
                             detail: "uniform to A_std and leak to 0.2 A_std, mu x1, x0.5, x0.25: every region bitwise equal \(allEqual); trajectories bitwise independent of mu \(same)"))
        }
    }

    /// LF3 on a set of trajectories: exact constraint, Lambda bracket and the per-vertex delta.
    static func lf3(_ map: P3LocalFillMap, _ tr: LFTrajectory, name: String, setting: String, stride: Int = 12) {
        let resid = tr.residual.max() ?? 0
        var relBracket = 0.0
        for (i, w) in tr.bracket.enumerated() where !tr.quick[i] { relBracket = max(relBracket, w / max(1, abs(tr.lambda[i]))) }
        var dMax = 0.0, vRes = 0.0
        var bracketOK = true
        for i in Swift.stride(from: 0, to: tr.fills.count, by: stride) {
            let v = map.vertexFill(tr.fills[i], target: tr.target[i])
            dMax = max(dMax, abs(v.delta)); vRes = max(vRes, v.residualRelative); bracketOK = bracketOK && v.bracketOK
        }
        let ok = resid <= 1e-12 && relBracket <= 1e-12 && dMax <= 0.02 && vRes <= 1e-12 && bracketOK && tr.failure == nil
        lfEmit(LFGateRow(gate: "LF3", shape: map.mesh.shape, setting: setting + " " + name, pass: ok,
                         detail: "max |sum A_k - A_row|/A_row \(fmtE(resid)); Lambda bracket (relative) \(fmtE(relBracket)); per-vertex fill: max |delta| \(fmt(dMax, 4)), max |sum_t A_t(X_raw) - A_row|/A_row \(fmtE(vRes)), bracket ok \(bracketOK)",
                         numbers: ["residual": resid, "bracket": relBracket, "delta": dMax, "vertexResidual": vRes]))
    }

    static func lf3All(_ ctx: inout LFContext) throws {
        for s in lfSettings {
            for (shape, src) in [("notes", "nozzle"), ("notes", "cursorRH"), ("bunny", "cursorEar"), ("round", "nozzle"), ("donut", "nozzle")] {
                let map = try ctx.map(shape, P3LFSetting(s))
                let drv = ctx.driver(map)
                let source: P3LFSource = src == "cursorRH" ? LFGatesDynamic.notesCursorRH(map) : src == "cursorEar" ? LFGatesDynamic.bunnyCursorEar(map) : map.nozzle
                let tr = lfRun(map, LFOrder.inflation(drv, rate: lfRates[1], to: 1.10 * drv.standardArea, mode: .inflate(source)),
                               from: map.uniformState(fill: 0))
                lf3(map, tr, name: src + " 3s", setting: s.rawValue)
            }
        }
    }

    static func lf9b(_ ctx: inout LFContext) throws {
        for shape in ["notes", "bunny", "round"] {
            for s in lfSettings {
                let map = try ctx.map(shape, P3LFSetting(s))
                var v = P3LFVariant(); v.noSubsteps = true
                let raw = try ctx.map(shape, P3LFSetting(s), variant: v)
                let m240 = map.convexityMargins(h: 1.0 / 240).min()!, m120 = map.convexityMargins(h: 1.0 / 120).min()!
                let m60 = map.convexityMargins(h: 1.0 / 60).min()!
                let st = map.uniformState(fill: 0.02)
                let seg = P3LFSegment(targetArea: map.allocatedArea(st.fill) * 1.001, h: 1.0 / 60, mode: .inflate(map.nozzle))
                var rawFails = false, subOK = false
                if case .failure = raw.allocate(st, seg) { rawFails = true }
                if case let .success((_, d)) = map.allocate(st, seg) { subOK = d.substeps == 2 && d.convexityMargin > 0 }
                let ok = m240 > 0 && m120 > 0 && m60 <= 0 && rawFails && subOK
                lfEmit(LFGateRow(gate: "LF9b", shape: shape, setting: s.rawValue, pass: ok,
                                 detail: "self-check margin h=1/240 \(fmt(m240, 3)), 1/120 \(fmt(m120, 3)), 1/60 \(fmt(m60, 3)); h=1/60 without sub-steps refused \(rawFails); with sub-steps (m=2) solved \(subOK)"))
            }
        }
    }
}
