    // MARK: Wet cavity material loop folds (LoopFoldResolution)

    /// Circle, vertex 0 at the top, counter-clockwise; nozzle as NC7 (vertices n-3...2, knots n-2 and 1,
    /// lips n-1 and 0).
    static func foldCircle(n: Int = 48, radius: Double = 0.1) -> [HydroPoint] {
        (0..<n).map { k in
            let a = Double.pi / 2 + 2 * Double.pi * Double(k) / Double(n)
            return HydroPoint(radius * cos(a), radius * sin(a))
        }
    }
    /// Swapping vertices i+1 and i+2 twists the outline: edges i and i+2 cross (ring distance 2), and the
    /// short loop between them is an outward fold.
    static func twisted(_ p: [HydroPoint], at i: Int) -> [HydroPoint] {
        var q = p; q.swapAt(i + 1, i + 2); return q
    }
    static let foldDepth = 0.05
    static func foldProposal(water: Double = 2e-4, gas: Double = 0.01, capacity: Double) throws -> LiquidInventoryProposal {
        let stock = try LiquidInventory(water: CubicMetres(water),
                                        gases: [GasSpeciesAmount(speciesID: "air", moles: GasMoles(gas))])
        return try stock.proposeBookkeepingPiece(pump: .zero, requestedOutput: .zero,
                                                 unverifiedCavityCapacity: CubicMetres(capacity))
    }
    func sealedFoldEvaluation(_ p: [HydroPoint],
                              crossings: WetCrossingResolution) throws -> VariableCapacityHydrostatic.Evaluation {
        let n = p.count
        let area = FixedDepthCavity.areaWithBound(p, Array(0..<n)).value
        var gradient = Array(repeating: HydroPoint(0, 0), count: n)
        for a in 0..<n {
            let b = (a + 1) % n, e = p[b] - p[a], normal = HydroPoint(e.y, -e.x) * (0.5 * Self.foldDepth)
            gradient[a] = gradient[a] + normal; gradient[b] = gradient[b] + normal
        }
        let capacity = area * Self.foldDepth
        return try VariableCapacityHydrostatic.evaluateLocallySealed(proposal: Self.foldProposal(capacity: capacity),
            positions: p, outer: Array(0..<n), knots: [n - 2, 1], lips: [n - 1, 0],
            nozzleVertices: Set([n - 3, n - 2, n - 1, 0, 1, 2]), capacity: capacity, capacityGradient: gradient,
            context: .uniformSharedCavityApproximation, crossings: crossings)
    }
    static let localRing = WetCrossingResolution.localRing(SoftBalloon.numericalSelfContactLocalRing)

    /// A local twist under water: the strict cavity refuses it; with the dry invariant's local ring, and with the
    /// App's default (every crossing within one loop), it is evaluated on the outline with the fold cut out (net
    /// water force still equals the water weight, checked inside the evaluation); the seal stays the knot chord.
    @Test func wetCavityResolvesLocalFolds() throws {
        #expect(SelectedWetCavity.crossingResolution == .withinLoop)
        let circle = Self.foldCircle()
        let n = circle.count
        let plain = try sealedFoldEvaluation(circle, crossings: .strictOutline)
        for twist in [[22], [20, 25]] {
            var p = circle
            for i in twist { p = Self.twisted(p, at: i) }
            #expect(throws: HydrostaticRefusal.intersectingBoundary) { try self.sealedFoldEvaluation(p, crossings: .strictOutline) }
            var levels: [Double] = []
            for crossings in [Self.localRing, .withinLoop] {
                let before = LoopFoldStatistics.snapshot
                let e = try sealedFoldEvaluation(p, crossings: crossings)
                let after = LoopFoldStatistics.snapshot
                #expect(after.evaluations == before.evaluations + 1)
                #expect(after.folds == before.folds + twist.count)
                #expect(e.waterGradient.count == n && e.totalGradient.count == n)
                #expect(Set(e.sealVertexIndices) == Set([n - 2, 1]))
                // The fold is a few square millimetres: the level moves by much less than a millimetre.
                #expect(abs(e.reference.level - plain.reference.level) < 1e-3)
                levels.append(e.reference.level)
            }
            #expect(levels[0] == levels[1])
        }
    }

    /// A remote crossing of one loop (a body pressed flat under water): the bottom arc 17...31 runs backwards, so
    /// edges 16 and 31 cross 14 edges apart along the loop. The local ring refuses it; the App's default resolves
    /// it by cutting the shorter side (the reversed arc) out at the crossing point, which raises the level; the
    /// seal stays the knot chord. A crossing between two loops refuses under every option.
    @Test func wetCavityResolvesARemoteCrossingWithinALoop() throws {
        let circle = Self.foldCircle()
        let n = circle.count
        var p = circle
        for i in 0...14 { p[17 + i] = circle[31 - i] }
        let plain = try sealedFoldEvaluation(circle, crossings: .strictOutline)
        #expect(throws: HydrostaticRefusal.intersectingBoundary) { try self.sealedFoldEvaluation(p, crossings: .strictOutline) }
        #expect(throws: HydrostaticRefusal.intersectingBoundary) { try self.sealedFoldEvaluation(p, crossings: Self.localRing) }
        let before = LoopFoldStatistics.snapshot
        let e = try sealedFoldEvaluation(p, crossings: .withinLoop)
        let after = LoopFoldStatistics.snapshot
        #expect(after.folds == before.folds + 1)
        #expect(e.waterGradient.count == n && e.totalGradient.count == n)
        #expect(Set(e.sealVertexIndices) == Set([n - 2, 1]))
        #expect(e.reference.level > plain.reference.level)

        // A hole whose vertex is pulled out through the outer wall crosses between loops.
        let hole = (0..<24).map { k -> HydroPoint in
            let a = 2 * Double.pi * Double(k) / 24
            return HydroPoint(0.05 * cos(a), 0.05 * sin(a))
        }
        var both = circle + hole
        both[n + 12] = HydroPoint(-0.15, 0)
        let holeIDs = Array(n..<(n + 24))
        let sealed = try FixedDepthCavity.knotSealedOuter(outer: Array(0..<n), knots: [n - 2, 1], lips: [n - 1, 0],
                                                          nozzleVertices: Set([n - 3, n - 2, n - 1, 0, 1, 2]))
        for crossings in [Self.localRing, .withinLoop] {
            #expect(throws: HydrostaticRefusal.intersectingBoundary) {
                _ = try FixedDepthCavity.resolvingLoopFolds(positions: both, loops: [sealed, holeIDs],
                                                            rings: [Array(0..<n), holeIDs], resolution: crossings)
            }
        }
    }
