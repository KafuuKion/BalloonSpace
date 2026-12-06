
    /// Candidate rule extent: on every frame end with water where only an any-ring cut makes the outline simple,
    /// how much of the sealed outline's area and how many material vertices the cut removes.
    static func remoteExtent(_ p: ProductionWorld, _ id: BalloonID) -> (fraction: Double, vertices: Int, ring: Int)? {
        guard let b = p.world.body(of: id),
              let wet = (try? b.legacyRegionReferences())?.compactMap(\.selectedWetCavity).first,
              wet.stock.volume.value > 0,
              let sealed = try? FixedDepthCavity.knotSealedOuter(outer: wet.outer, knots: wet.knots, lips: wet.lips,
                                                                 nozzleVertices: wet.nozzleVertices) else { return nil }
        let q = b.positions.map { HydroPoint($0.x, $0.y) }
        if (try? FixedDepthCavity(positions: q, outer: sealed, holes: wet.holes, depth: .fixed(1))) != nil { return nil }
        if let local = try? FixedDepthCavity.resolvingLocalFolds(positions: q, loops: [sealed] + wet.holes,
                rings: [wet.outer] + wet.holes, localRing: SoftBalloon.numericalSelfContactLocalRing),
           (try? FixedDepthCavity(positions: local.positions, outer: local.outer, holes: local.holes, depth: .fixed(1))) != nil {
            return nil
        }
        var ring = SoftBalloon.numericalSelfContactLocalRing
        var resolved: LocalFoldResolution?
        while ring < wet.outer.count {
            ring *= 2
            if let r = try? FixedDepthCavity.resolvingLocalFolds(positions: q, loops: [sealed] + wet.holes,
                    rings: [wet.outer] + wet.holes, localRing: ring),
               (try? FixedDepthCavity(positions: r.positions, outer: r.outer, holes: r.holes, depth: .fixed(1))) != nil {
                resolved = r; break
            }
        }
        guard let r = resolved else { return (1, -1, -1) }
        let whole = abs(PolygonMath.signedArea(sealed.map { b.positions[$0] }))
        let kept = abs(PolygonMath.signedArea(r.outer.map { Vector2(x: r.positions[$0].x, y: r.positions[$0].y) }))
        let removed = sealed.count - r.outer.filter { $0 < r.materialCount }.count
        return (1 - kept / max(whole, 1e-18), removed, ring)
    }

    @Test(arguments: ["notes", "rabbit-cookie", "heart", "bunny"])
    func remoteExtentUnderPress(family: String) throws {
        let saved = SelectedWetCavity.localFoldRing
        SelectedWetCavity.localFoldRing = 1_000_000
        defer { SelectedWetCavity.localFoldRing = saved }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let r = Recorder(p, id, "\(family) water press 0.8 (any ring)")
        fill(r, water: true)
        var frames = 0, worstFraction = 0.0, worstVertices = 0, worstRing = 0
        var fractions: [Double] = []
        r.afterStep = {
            if let e = Self.remoteExtent(p, id) {
                frames += 1; fractions.append(e.fraction)
                if e.fraction > worstFraction { worstFraction = e.fraction; worstVertices = e.vertices; worstRing = e.ring }
            }
        }
        try press(r, ratio: 0.8)
        fractions.sort()
        let median = fractions.isEmpty ? 0 : fractions[fractions.count / 2]
        print("[remoteextent] \(r.summary)")
        print("[remoteextent] \(family): \(frames) frame ends need a remote cut; cut-out area median \(median), worst \(worstFraction) (\(worstVertices) vertices, ring <= \(worstRing))")
    }

    @Test func notesEmptiedRouteAnyRing() throws {
        let saved = SelectedWetCavity.localFoldRing
        SelectedWetCavity.localFoldRing = 1_000_000
        defer { SelectedWetCavity.localFoldRing = saved }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("notes")
        let r = Recorder(p, id, "notes emptied route (any ring)")
        var worst = 0.0, remoteFrames = 0
        r.afterStep = { if let e = Self.remoteExtent(p, id) { remoteFrames += 1; worst = max(worst, e.fraction) } }
        fill(r, water: true)
        r.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
        for _ in 0..<239 { r.step() }
        for _ in 0..<2 {
            _ = try? p.world.validateSharedWaterInput(balloonID: id)
            r.step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<119 { r.step() }
        }
        print("[remoteextent] \(r.summary); water \(try p.gas(id).totalLiquidVolume); remote-cut frame ends \(remoteFrames), worst cut-out area \(worst)")
    }

    /// The App's World: a pure-water body (emptied, then two water puffs) fully deflated, against the same body with
    /// air. Refusals, what is left, and the peak vertex speed during the deflate.
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func pureWaterDeflate(family: String) throws {
        for water in [true, false] {
            let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
            let r = Recorder(p, id, "\(family) \(water ? "pure water" : "air") deflate")
            fill(r, water: true)
            r.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<239 { r.step() }
            for _ in 0..<2 {
                if water { _ = try? p.world.validateSharedWaterInput(balloonID: id) }
                r.step([.setNextGas(species: water ? .liquidWater : .air), .inflate(id: id, mode: .once, cursor: nil)])
                for _ in 0..<59 { r.step() }
            }
            for _ in 0..<120 { r.step() }
            let before = try p.gas(id)
            let (w0, n0) = (before.totalLiquidVolume, before.totalMoles)
            var peak = 0.0
            r.afterStep = { if let b = p.world.body(of: id) { peak = max(peak, b.velocities.map(\.length).max() ?? 0) } }
            r.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<239 { r.step() }
            let g = try p.gas(id)
            print("[purewater] \(r.summary); before water \(w0) gas \(n0), after water \(g.totalLiquidVolume) gas \(g.totalMoles), deflate peak speed \(peak) m/s")
        }
    }
