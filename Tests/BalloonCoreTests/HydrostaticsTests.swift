import Testing
import Foundation
@testable import BalloonCore

/// P1.5：液体静压净力等于液体重量；广域横向吸引方向正确。
@Suite final class HydrostaticsTests {
    func makeRound(liquidLiters: Double) -> (SoftBalloon, Region) {
        let n = 64
        let pts = ShapeBuilders.circle(vertexCount: n, radius: 0.1524)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n),
                            standardArea: PolygonMath.signedArea(pts), lambdaStd: BalloonCalibration.lambdaStd)
        let balloon = SoftBalloon(positions: pts, regions: [region])
        region.moles = 0.6
        region.liquidVolume = liquidLiters * 1e-3
        balloon.updateRegionGeometry()
        return (balloon, region)
    }

    @Test func testHydrostaticNetForceEqualsLiquidWeight() {
        let env = GasEnvironment.standardAir
        var opts = SolverOptions()
        opts.gravityEnabled = true
        for liters in [0.5, 2.0, 8.0] {
            let (balloon, region) = makeRound(liquidLiters: liters)
            balloon.updateMasses(env: env, options: opts)
            balloon.accumulateHydrostaticForces(env: env)
            var net = Vector2.zero
            for f in balloon.externalForces { net += f }
            let weight = PhysicsConstants.waterDensity * PhysicsConstants.standardGravity * region.liquidVolume
            #expect(abs(net.x - 0) <= weight * 1e-6, "liters \(liters)")
            #expect(abs(net.y - (-weight)) <= weight * 1e-3, "liters \(liters)")
            // 液面以上不受力（8 L时液面略高于圆心，故只检查顶部）
            for i in 0..<balloon.vertexCount where balloon.positions[i].y > 0.08 {
                #expect(abs(balloon.externalForces[i].length - 0) <= 1e-12, "liters \(liters) vertex \(i) at \(balloon.positions[i]) force \(balloon.externalForces[i])")
            }
        }
    }

    @Test func testLiquidMassCountsInInertiaButNotGravity() {
        let env = GasEnvironment.standardAir
        var opts = SolverOptions()
        opts.gravityEnabled = true
        opts.buoyancyEnabled = false
        opts.dragEnabled = false
        opts.shapeMatchingBeta = 0
        let (balloon, region) = makeRound(liquidLiters: 2.0)
        balloon.updateMasses(env: env, options: opts)
        let mLatexGas = PhysicsConstants.latexMass + region.gasMass
        #expect(abs(balloon.totalMass - (mLatexGas + region.liquidMass + opts.addedMassCoefficient * env.density * region.volume())) <= 1e-9)
    }

    @Test func testLateralAttractionPullsTowardRegion() throws {
        let (balloon, _) = makeRound(liquidLiters: 0)
        try balloon.beginExplicitRebuild(reason: "testLateralAttractionPullsTowardRegion_initial_fixture")
        balloon.translate(by: Vector2(x: 1.0, y: 0))
        try balloon.sealColdProvenance(reason: "testLateralAttractionPullsTowardRegion_initial_fixture")
        balloon.updateMasses(env: .standardAir, options: SolverOptions())
        balloon.accumulateLateralAttraction(minX: 0, maxX: 0.5)
        var net = Vector2.zero
        for f in balloon.externalForces { net += f }
        #expect(net.x < 0)
        #expect(abs(net.y - 0) <= 1e-12)
        // 半屏约2 s：k = (π/4)² ≈ 0.617每千克每米
        let expected = -(Double.pi / 4.0) * (Double.pi / 4.0) * balloon.totalMass * 0.5
        #expect(abs(net.x - expected) <= abs(expected) * 0.05)
    }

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

    /// A local fold that crosses an edge exactly through a vertex (a contact-plane coincidence; Notes' neck vertex
    /// on the knot chord under a water shake). The strict cavity refuses it as a crossing, so the fold rule must see
    /// it too: the cut point is that vertex. Exact dyadic coordinates at the bottom of the circle: edge 22 is
    /// horizontal, vertex 25 lies on it, its neighbours 24 and 26 are above and below.
    @Test func wetCavityResolvesALocalFoldThroughAVertex() throws {
        var p = Self.foldCircle()
        p[22] = HydroPoint(-0.03125, -0.09375); p[23] = HydroPoint(0.03125, -0.09375)
        p[24] = HydroPoint(0.015625, -0.078125); p[25] = HydroPoint(0, -0.09375)
        p[26] = HydroPoint(0.046875, -0.109375)
        #expect(throws: HydrostaticRefusal.intersectingBoundary) { try self.sealedFoldEvaluation(p, crossings: .strictOutline) }
        let before = LoopFoldStatistics.snapshot
        let e = try sealedFoldEvaluation(p, crossings: .withinLoop)
        let after = LoopFoldStatistics.snapshot
        #expect(after.folds == before.folds + 1)
        #expect(e.waterGradient.count == p.count)
        #expect(Set(e.sealVertexIndices) == Set([p.count - 2, 1]))
    }

    /// The load of the resolved outline, returned to the material vertices through the crossing edges, is
    /// the derivative of the resolved cavity's energy at fixed stock (central differences).
    @Test func localFoldLoadIsTheResolvedEnergyGradient() throws {
        let p = Self.twisted(Self.twisted(Self.foldCircle(), at: 22), at: 26)
        let n = p.count
        let sealed = try FixedDepthCavity.knotSealedOuter(outer: Array(0..<n), knots: [n - 2, 1], lips: [n - 1, 0],
                                                          nozzleVertices: Set([n - 3, n - 2, n - 1, 0, 1, 2]))
        let proposal = try Self.foldProposal(capacity: 1)
        func evaluate(_ q: [HydroPoint]) throws -> (energy: Double, gradient: [HydroPoint], folds: Int) {
            let r = try FixedDepthCavity.resolvingLoopFolds(positions: q, loops: [sealed], rings: [Array(0..<n)],
                                                            resolution: .withinLoop)
            let cavity = try FixedDepthCavity(positions: r.positions, outer: r.outer, depth: .fixed(Self.foldDepth))
            let e = try FixedDepthHydrostatic.evaluate(proposal: proposal, cavity: cavity,
                                                       context: .uniformSharedCavityApproximation)
            return (e.energy, r.materialGradient(e.totalGradient), r.folds)
        }
        let base = try evaluate(p)
        #expect(base.folds == 2)
        let scale = base.gradient.map { max(abs($0.x), abs($0.y)) }.max()!
        let h = 1e-7
        for v in [21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 10, 40] {
            for axis in 0..<2 {
                var plus = p, minus = p
                if axis == 0 { plus[v].x += h; minus[v].x -= h } else { plus[v].y += h; minus[v].y -= h }
                let fd = (try evaluate(plus).energy - evaluate(minus).energy) / (2 * h)
                let analytic = axis == 0 ? base.gradient[v].x : base.gradient[v].y
                #expect(abs(fd - analytic) <= 1e-4 * scale, "vertex \(v) axis \(axis): fd \(fd) analytic \(analytic)")
            }
        }
    }
}
