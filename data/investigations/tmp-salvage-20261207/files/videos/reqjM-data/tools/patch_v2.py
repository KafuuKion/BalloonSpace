import sys
p = sys.argv[1]
s = open(p).read()
start = s.index('    /// Gas load on the free membrane (R13 neck under squeeze, R14 neck softness).\n    ///\n    /// The selected target')
end = s.index('    private func storeSelectedTerminalGoal(_ area: Double) throws {')
new = '''    /// Gas load on the free membrane (R13 neck under squeeze, R14 neck softness).
    ///
    /// The selected target is the free equilibrium of the gas amount: it does not see
    /// the live contour, so a balloon held by windows, walls or other balloons lost
    /// area (round: -18 % under a 60 % side squeeze) with no pressure response at
    /// all, and the free neck was only pulled back to its standard tube while the
    /// compressed body bottom folded into it (bulb and teeth).
    ///
    /// Here the gas keeps its volume while contact holds the contour: the area that
    /// contact holds inside the fitted free-equilibrium contour (bounded by the actual
    /// area deficit) drives a load area `gasLoadArea` (integrated in `endSubstep`, so
    /// it grows until the free membrane has restored the volume and relaxes when the
    /// contact ends). The free membrane carries that load along its own authored
    /// inflation path (standard -> MAX), on which the neck lengthens and widens
    /// together and the free body parts bulge. Nothing is added for any family.
    /// Neck softness is the neck's compliance to the load: the neck's own lengthening
    /// on the path (axial, measured from where it flares into the body) is multiplied
    /// by 1/gain (4 at softness 0 -> 0.25, 1 at 50, 0.25 at 100 -> 4, at most the
    /// MAX neck's lengthening); its width follows the path, so no waist forms.
    /// Without contact the load is zero and the goal is exactly the free equilibrium.
    private func gasLoadedBodyGoal(region: Region, free: [Vector2], target: SelectedDryTarget, pathArea: Double,
                                   keyframes: KeyframeSet, options: SolverOptions) -> [Vector2]? {
        gasLoadHeldNow = false; gasLoadDrive = 0
        guard Self.gasLoadNeckResponse, nozzle != nil,
              target.pressure > 0, region.moles > 0, region.frozenArea == nil,
              options.tensionScale > 0, !options.localNeckRigidMode,
              penetrationNow.count == vertexCount, lastPenetration.count == vertexCount,
              pathArea > 0, target.shapeCoordinate.isFinite else { gasLoadArea = 0; return nil }
        let ids = region.vertexIDs
        let peer = gasLoadPeerHeld.count == vertexCount
        func held(_ i: Int) -> Bool { penetrationNow[i] > 0 || lastPenetration[i] > 0 || (peer && gasLoadPeerHeld[i] > 0) }
        if ids.contains(where: held), let fitted = try? Self.selectedUniqueRigidShapeGoal(positions: workingPositions,
                                                         goal: free, masses: workingMasses, vertexIDs: ids) {
            let orientation: Double = region.signedBoundaryArea(in: fitted) >= 0 ? 1 : -1
            var heldArea = 0.0
            for i in ids where held(i) {
                let chord = fitted[nextVertex[i]] - fitted[prevVertex[i]], length = chord.length
                guard length > 1e-12 else { continue }
                let outward = Vector2(x: chord.y, y: -chord.x) * (orientation / length)
                let depth = (fitted[i] - workingPositions[i]).dot(outward)
                if depth > 0 { heldArea += depth * 0.5 * length }
            }
            let deficit = target.area - region.signedBoundaryArea(in: workingPositions)
            if heldArea.isFinite, deficit.isFinite, heldArea > 0 {
                gasLoadHeldNow = true; gasLoadDrive = min(heldArea, deficit)
            }
        }
        gasLoadArea = min(gasLoadArea, target.area)
        let load = gasLoadArea
        guard load.isFinite, load > target.area * 1e-6 else { return nil }
        // The authored path area is exactly quadratic on each keyframe segment.
        func frame(_ s: Double) -> [Vector2] { (0..<vertexCount).map { keyframes.position($0, s: s) } }
        func pathAreaAt(_ s: Double) -> Double { region.signedBoundaryArea(in: frame(s)) }
        func solve(_ lo: Double, _ hi: Double, from s: Double, want: Double) -> Double {
            let a = pathAreaAt(lo), m = pathAreaAt(0.5 * (lo + hi)), b = pathAreaAt(hi)
            func value(_ x: Double) -> Double {
                let t = (x - lo) / (hi - lo)
                return a + (4 * m - 3 * a - b) * t + (2 * a + 2 * b - 4 * m) * t * t
            }
            var l = s, h = hi
            if value(h) <= want { return hi }
            for _ in 0..<48 { let mid = 0.5 * (l + h); if value(mid) < want { l = mid } else { h = mid } }
            return 0.5 * (l + h)
        }
        let s0 = min(max(target.shapeCoordinate, -1), 1)
        // Path units: inside the path the free goal is the exact authored shape.
        let want = pathArea * (target.area + load) / target.area
        var sLoad = s0
        if s0 < 0 { sLoad = solve(-1, 0, from: s0, want: want) }
        if sLoad >= 0 && s0 < 1 { sLoad = solve(0, 1, from: max(sLoad, 0), want: want) }
        var loaded = frame(sLoad)
        let uniformArea = sLoad == s0 ? pathArea : region.signedBoundaryArea(in: loaded)
        guard uniformArea.isFinite, uniformArea > 0 else { return nil }
        let compliance = 1 / max(localNeckEffectiveGain(options: options), 1e-6)
        if compliance != 1, sLoad > s0, let neck = gasLoadNeck(keyframes) {
            let p0 = frame(s0), pMax = keyframes.max
            func axis(_ p: [Vector2]) -> (j: Vector2, u: Vector2, length: Double) {
                let k = (p[neck.rootA] + p[neck.rootB]) * 0.5, j = (p[neck.endA] + p[neck.endB]) * 0.5
                let d = k - j, l = d.length
                return (j, l > 1e-12 ? d * (1 / l) : Vector2(x: 0, y: -1), l)
            }
            let a0 = axis(p0), aL = axis(loaded), aM = axis(pMax)
            let lengthening = aL.length - a0.length
            var c = compliance
            if c > 1, lengthening > 1e-12 { c = min(c, max(1, (aM.length - a0.length) / lengthening)) }
            for i in 0..<vertexCount where neck.weights[i] > 0 {
                let grown = (loaded[i] - aL.j).dot(aL.u) - (p0[i] - a0.j).dot(a0.u)
                loaded[i] += aL.u * ((c - 1) * neck.weights[i] * grown)
            }
        }
        let scale = ((target.area + load) / uniformArea).squareRoot()
        let center = ids.reduce(Vector2.zero) { $0 + loaded[$1] } / Double(ids.count)
        loaded = loaded.map { center + ($0 - center) * scale }
        guard scale.isFinite, loaded.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        gasLoadShapeCoordinate = sLoad
        return loaded
    }

    /// Once per substep: integrate the held gas volume into the load (it grows while
    /// contact holds the contour inside its free equilibrium and the volume is not yet
    /// restored, falls when the free membrane overshoots) and relax it without contact.
    private func advanceGasLoad(dt: Double) {
        defer { gasLoadHeldNow = false; gasLoadDrive = 0 }
        guard dt > 0, gasLoadArea > 0 || gasLoadHeldNow else { return }
        if gasLoadHeldNow {
            gasLoadArea = max(0, gasLoadArea + gasLoadDrive * dt / (2 * referenceConstraintResponseSeconds))
        } else {
            gasLoadArea *= Foundation.exp(-dt / referenceConstraintResponseSeconds)
        }
        let floor = (regions.first(where: { !$0.isThroat })?.standardArea ?? 0) * 1e-7
        if !(gasLoadArea > floor) { gasLoadArea = 0 }
    }

    /// Neck of any registered outline, from its authored standard keyframe: walk both
    /// sides away from the mouth region to where the section first reaches twice its
    /// narrowest width (tube end / flare start); weight 1 up to there, smoothly 0 over
    /// the next half neck length. No family or index tables.
    private func gasLoadNeck(_ keyframes: KeyframeSet) -> GasLoadNeck? {
        guard let nz = nozzle, regions.indices.contains(nz.regionIndex), keyframes.standard.count == vertexCount else { return nil }
        let mouth = regions[nz.regionIndex].vertexIDs
        guard mouth.count >= 2, let first = mouth.first, let last = mouth.last else { return nil }
        let key = keyframes.standard.count &* 31 &+ first &* 7 &+ last
        if let cache = gasLoadNeckCache, cache.key == key { return cache.neck }
        // The mouth runs first -> ... -> last; the neck leaves it in the other direction.
        let forward = nextVertex[first] == mouth[1]
        func awayA(_ v: Int) -> Int { forward ? prevVertex[v] : nextVertex[v] }
        func awayB(_ v: Int) -> Int { forward ? nextVertex[v] : prevVertex[v] }
        let S = keyframes.standard
        var weights = [Double](repeating: 0, count: vertexCount)
        var a = first, b = last, arcA = 0.0, arcB = 0.0, narrowest = Double.infinity, end = 0.0
        var sideA: [(Int, Double)] = [(a, 0)], sideB: [(Int, Double)] = [(b, 0)]
        for step in 0..<(vertexCount / 2) {
            let na = awayA(a), nb = awayB(b)
            guard na != b, nb != a, na != nb else { break }
            arcA += S[a].distance(to: S[na]); arcB += S[b].distance(to: S[nb])
            a = na; b = nb
            sideA.append((a, arcA)); sideB.append((b, arcB))
            let width = S[a].distance(to: S[b])
            narrowest = min(narrowest, width)
            if step >= 2, width >= 2 * narrowest { end = 0.5 * (arcA + arcB); break }
        }
        var neck: GasLoadNeck? = nil
        if end > 0 {
            for (v, arc) in sideA + sideB {
                let t = arc / end
                let f = min(max((t - 1) / 0.5, 0), 1)
                weights[v] = max(weights[v], 1 - f * f * (3 - 2 * f))
            }
            neck = GasLoadNeck(weights: weights, rootA: first, rootB: last, endA: a, endB: b)
        }
        gasLoadNeckCache = (key, neck)
        return neck
    }

'''
s = s[:start] + new + s[end:]
old = '''    /// Neck weights derived from the authored standard keyframe (pure function of
    /// immutable keyframes and nozzle; recomputed when either changes).
    private var gasLoadNeckWeightCache: (key: Int, weights: [Double])?
    /// Last gas load (m^2 of free-equilibrium area held out by contact) and the
    /// coordinate it put on the authored path, for diagnostics.
    public private(set) var gasLoadArea: Double = 0
    public private(set) var gasLoadShapeCoordinate: Double = .nan
'''
new2 = '''    /// Neck geometry derived from the authored standard keyframe (pure function of
    /// immutable keyframes and mouth region; recomputed when either changes).
    struct GasLoadNeck { let weights: [Double]; let rootA: Int; let rootB: Int; let endA: Int; let endB: Int }
    private var gasLoadNeckCache: (key: Int, neck: GasLoadNeck?)?
    /// Gas load (m^2 of free-equilibrium area that contact holds out and the free
    /// membrane carries instead) and the authored-path coordinate it reached.
    public private(set) var gasLoadArea: Double = 0
    public private(set) var gasLoadShapeCoordinate: Double = .nan
    /// This substep's contact-held drive for the load (set by the body goal).
    private var gasLoadHeldNow = false
    private var gasLoadDrive = 0.0
'''
assert old in s
s = s.replace(old, new2)
o4 = '''        gasLoadArea = 0; gasLoadShapeCoordinate = .nan
        if let loaded = gasLoadedBodyGoal('''
assert o4 in s
s = s.replace(o4, '''        gasLoadShapeCoordinate = .nan
        if let loaded = gasLoadedBodyGoal(''')
old3 = '''        if gasLoadPeerHeld.count == vertexCount {
            for i in 0..<vertexCount { gasLoadPeerHeld[i] = gasLoadPeerHeld[i] == 2 ? 1 : 0 }
        }
'''
assert old3 in s
s = s.replace(old3, old3 + '''        advanceGasLoad(dt: dt)
''')
assert 'let tx_gasLoadShapeCoordinate=gasLoadShapeCoordinate;' in s
s = s.replace('let tx_gasLoadShapeCoordinate=gasLoadShapeCoordinate;', 'let tx_gasLoadShapeCoordinate=gasLoadShapeCoordinate;let tx_gasLoadHeldNow=gasLoadHeldNow;let tx_gasLoadDrive=gasLoadDrive;')
s = s.replace('gasLoadShapeCoordinate=tx_gasLoadShapeCoordinate;', 'gasLoadShapeCoordinate=tx_gasLoadShapeCoordinate;gasLoadHeldNow=tx_gasLoadHeldNow;gasLoadDrive=tx_gasLoadDrive;')
open(p, 'w').write(s)
print("patched")
