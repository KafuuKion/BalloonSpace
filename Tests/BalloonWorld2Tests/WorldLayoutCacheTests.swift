import Foundation
import XCTest
@testable import BalloonWorld2

final class WorldLayoutCacheTests: XCTestCase {
    private func kernel(scale: Double = 1, relaxation: Double = 0) throws -> Kernel {
        let points = [Vec2(x: 0, y: 0), Vec2(x: 0.1 * scale, y: 0), Vec2(x: 0, y: 0.1 * scale)]
        let edges = (0..<3).map { i in
            DistanceConstraint(i: i, j: (i + 1) % 3, restLength: (points[(i + 1) % 3] - points[i]).length, extensionalRigidityEA: PrototypeDefaults.membraneEA)
        }
        let shape = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: points, shearModulusMu2D: 60)
        let area = 0.005 * scale * scale
        let reference = ReferenceShape(restPositions: points, rings: [Ring(indices: [0, 1, 2], role: .outer)], distanceConstraints: edges, angleConstraints: [], fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area), neck: nil, triangleConstraints: [shape])
        return try Kernel(state: ParticleState(positions: points, velocities: Array(repeating: .zero, count: 3), inverseMasses: Array(repeating: 1, count: 3)), reference: reference, parameters: KernelParameters(dampingRate: 0, materialRelaxationTime: relaxation))
    }

    private func world(_ kernels: [Kernel], capacity: Int = 16, externalCount: Int = 0) throws -> World {
        var config = WorldConfiguration()
        config.layoutCacheCapacity = capacity
        config.inputHoldMode = true
        config.boundaryDrag = nil
        config.obstacles = (0..<externalCount).map { _ in KinematicPolyline(vertices: [Vec2(x: 2, y: 2), Vec2(x: 3, y: 2), Vec2(x: 2, y: 3)], keyframes: [.init(time: 0, offset: .zero), .init(time: 1, offset: .zero)]) }
        return try World(bodies: kernels, configuration: config)
    }

    /// Includes every layout field, preserving integer order and floating-point weight bits.
    private func fingerprint(_ a: IslandLayout) -> [String] {
        func graphs(_ targets: [BoundaryIntegratedContact.TargetGraph]) -> String {
            targets.map { "\($0.edges.map { [$0.a, $0.b] })|\($0.incoming)|\($0.outgoing)|\($0.vertices)" }.joined(separator: ";")
        }
        return [String(describing: a.bodyIndices), String(describing: a.particleOffsets), String(describing: a.particleCounts), String(describing: a.obstacleNodeOffsets), String(a.particleCount), String(describing: a.bodyDOFMaps), String(describing: a.dofByParticle), String(a.dofCount), String(describing: a.rowDOFs), String(describing: a.rowOffsets), String(a.includeDragCoupling), String(describing: a.bodyRings.map { $0.map { [$0.indices.description, $0.role.rawValue] } }), graphs(a.bodyTargets), String(describing: a.bodySources), String(describing: a.bodySourceWeights.map { $0.map(\.bitPattern) }), graphs(a.obstacleTargets), String(describing: a.obstacleSources), String(describing: a.obstacleCornerNodes), String(describing: a.ccdEdges.map { [$0.i0, $0.i1] }), String(describing: a.ccdOwners), String(describing: a.ccdNozzleExcluded), String(describing: a.ccdNozzleKnot), String(describing: a.bodyEdges.map { [$0.i0, $0.i1] }), String(describing: a.bodyEdgeOwners), String(describing: a.admitted), String(describing: a.windowEdges.map { [$0.external.description, $0.edges.map { [$0.i0, $0.i1] }.description] })]
    }

    private func assertExact(_ value: World, bodies: [Int], frames: [ExternalFrame] = [], file: StaticString = #filePath, line: UInt = #line) {
        let expected = fingerprint(value.makeLayoutUncached(bodyIndices: bodies, external: frames))
        XCTAssertEqual(fingerprint(value.makeLayout(bodyIndices: bodies, external: frames)), expected, file: file, line: line)
        XCTAssertEqual(fingerprint(value.makeLayout(bodyIndices: bodies, external: frames)), expected, file: file, line: line)
    }

    func testWorldCopiesBodyInsertionRemovalGrabAndSoftnessKeepExactLayouts() throws {
        var value = try world([kernel()])
        assertExact(value, bodies: [0])
        let copy = value
        assertExact(copy, bodies: [0])
        XCTAssertGreaterThan(value.layoutCacheReadings.hits, 0)
        value.setGrab(GrabConstraint(vertex: 1, target: .zero), body: 0)
        assertExact(value, bodies: [0])
        XCTAssertNotEqual(value.makeLayoutCacheKey(bodyIndices: [0], external: []), copy.makeLayoutCacheKey(bodyIndices: [0], external: []))
        value.setGrab(nil, body: 0)
        value.setSoftness(25, body: 0)
        assertExact(value, bodies: [0])
        var larger = try kernel(scale: 2)
        larger.state.positions = larger.state.positions.map { $0 + Vec2(x: 1, y: 0) }
        let added = try value.insertBody(larger)
        assertExact(value, bodies: [0, added])
        assertExact(value, bodies: [added, 0])
        try value.removeBody(at: 0)
        assertExact(value, bodies: [0])
        assertExact(copy, bodies: [0])
    }

    func testMassFreedomReferenceScaleAndRelaxationAreExactKeys() throws {
        let original = try kernel()
        var fixed = original
        fixed.state.inverseMasses[0] = 0
        var heavier = original
        heavier.state.inverseMasses = [2, 3, 4]
        let base = try world([original])
        let key = base.makeLayoutCacheKey(bodyIndices: [0], external: [])
        for alternative in [fixed, try kernel(), try kernel(scale: 2), try kernel(relaxation: 0.01)] {
            let other = try world([alternative])
            XCTAssertNotEqual(key, other.makeLayoutCacheKey(bodyIndices: [0], external: []))
            assertExact(other, bodies: [0])
        }
        let sameTopology = try world([heavier])
        XCTAssertEqual(key, sameTopology.makeLayoutCacheKey(bodyIndices: [0], external: []))
        assertExact(sameTopology, bodies: [0])
    }

    func testExternalTopologyChangesAndTranslationKeepExactLayouts() throws {
        let value = try world([kernel()], externalCount: 1)
        let nodes = [Vec2(x: 2, y: 2), Vec2(x: 3, y: 2), Vec2(x: 3, y: 3), Vec2(x: 2, y: 3)]
        let original = ExternalFrame(nodes: nodes, weights: Array(repeating: 1, count: 4), corners: [0, 1, 2, 3], window: nil, translation: .zero)
        assertExact(value, bodies: [0], frames: [original])
        let firstKey = value.makeLayoutCacheKey(bodyIndices: [0], external: [original])
        var translated = original
        translated.nodes = nodes.map { $0 + Vec2(x: 10, y: -1) }
        XCTAssertEqual(firstKey, value.makeLayoutCacheKey(bodyIndices: [0], external: [translated]))
        assertExact(value, bodies: [0], frames: [translated])
        var resampled = original
        resampled.nodes.append(Vec2(x: 2.5, y: 2))
        resampled.weights.append(1)
        var corners = original
        corners.corners = [0, 1, 3]
        var window = original
        let rectangle = WindowRectangle(left: 2, right: 3, bottom: 2, top: 3)
        window.window = (KinematicWindow(radius: 0, keyframes: [.init(time: 0, rectangle: rectangle), .init(time: 1, rectangle: rectangle)]), rectangle)
        for changed in [resampled, corners, window] {
            XCTAssertNotEqual(firstKey, value.makeLayoutCacheKey(bodyIndices: [0], external: [changed]))
            assertExact(value, bodies: [0], frames: [changed])
        }
    }

    func testAllKeyFieldsNozzleAdmissionSignedZeroAndEviction() throws {
        let source = try world([kernel()])
        let baseline = source.makeLayoutCacheKey(bodyIndices: [0], external: [])
        let b = baseline.bodies[0]
        func key(excluded: Set<Int>? = nil, knot: Set<Int>? = nil, admitted: [Bool] = [], weights: [UInt64]? = nil, drag: Bool? = nil) -> WorldLayoutCache.Key {
            let body = WorldLayoutCache.BodyKey(referenceIdentity: b.referenceIdentity, particleCount: b.particleCount, freeParticles: b.freeParticles, grabVertex: b.grabVertex, materialRelaxationActive: b.materialRelaxationActive, needsDragCoupling: drag ?? b.needsDragCoupling, boundaryVertices: b.boundaryVertices, boundaryWeightBits: weights ?? b.boundaryWeightBits, excludedEdges: excluded, knotEdges: knot, admitted: admitted)
            return WorldLayoutCache.Key(bodyIndices: [0], bodies: [body], external: [], areaCoupling: baseline.areaCoupling, shapeEnergy: baseline.shapeEnergy)
        }
        let variants = [key(excluded: [0]), key(knot: [1]), key(admitted: [true]), key(admitted: [false]), key(weights: [Double(0).bitPattern]), key(weights: [Double(-0.0).bitPattern]), key(drag: !b.needsDragCoupling), WorldLayoutCache.Key(bodyIndices: [0], bodies: baseline.bodies, external: [], areaCoupling: .localCells, shapeEnergy: .scaleInvariantShear)]
        let cache = WorldLayoutCache(capacity: 2)
        for variant in variants {
            XCTAssertNotEqual(variant, baseline)
            _ = cache.layout(for: variant) { source.makeLayoutUncached(bodyIndices: [0], external: []) }
            _ = cache.layout(for: variant) { XCTFail("exact key must hit"); return source.makeLayoutUncached(bodyIndices: [0], external: []) }
        }
        XCTAssertEqual(cache.readings.misses, variants.count)
        XCTAssertEqual(cache.readings.hits, variants.count)
        XCTAssertEqual(cache.readings.count, 2)
    }

    func testZeroCapacityAndParallelCopyReadsMatchUncachedLayout() throws {
        let initialKernel = try kernel()
        let disabled = try world([initialKernel], capacity: 0)
        assertExact(disabled, bodies: [0])
        XCTAssertEqual(disabled.layoutCacheReadings.count, 0)
        let enabled = try world([initialKernel])
        DispatchQueue.concurrentPerform(iterations: 32) { task in
            var copy = enabled
            if task % 2 == 0 { copy.setGrab(GrabConstraint(vertex: task % 3, target: .zero), body: 0) }
            assertExact(copy, bodies: [0])
        }
        XCTAssertGreaterThan(enabled.layoutCacheReadings.hits, 0)
        XCTAssertLessThanOrEqual(enabled.layoutCacheReadings.count, 16)
    }
    func testCommittedStatesAndAcceptanceMatchZeroCapacityReference() throws {
        let initial = try kernel()
        var cached = try world([initial], capacity: 16)
        var uncached = try world([initial], capacity: 0)
        func stateBits(_ world: World) -> [[UInt64]] {
            world.bodies.map { body in
                body.kernel.state.positions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
                    + body.kernel.state.velocities.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
                    + body.kernel.state.previousPositions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
                    + body.kernel.state.inverseMasses.map(\.bitPattern)
            }
        }
        for frame in 0..<8 {
            if frame == 2 {
                let grab = GrabConstraint(vertex: 1, target: Vec2(x: 0.100001, y: 0))
                cached.setGrab(grab, body: 0)
                uncached.setGrab(grab, body: 0)
            }
            if frame == 5 { cached.setGrab(nil, body: 0); uncached.setGrab(nil, body: 0) }
            let a = cached.step(dt: 1.0 / 240, substeps: 1, gravity: Vec2(x: 0, y: -0.01))
            let b = uncached.step(dt: 1.0 / 240, substeps: 1, gravity: Vec2(x: 0, y: -0.01))
            XCTAssertEqual(a.stopReason, b.stopReason)
            XCTAssertEqual(a.failure?.reason, b.failure?.reason)
            XCTAssertEqual(a.segments.count, b.segments.count)
            XCTAssertEqual(a.splits, b.splits)
            XCTAssertEqual(a.splitCauses, b.splitCauses)
            XCTAssertEqual(a.failedOuterIterations, b.failedOuterIterations)
            XCTAssertEqual(cached.time.bitPattern, uncached.time.bitPattern)
            XCTAssertEqual(stateBits(cached), stateBits(uncached))
            assertExact(cached, bodies: [0])
        }
    }

    /// Compare all physical diagnostics, including failed/split/retry records; only measured CPU time is excluded.
    private func physicalFingerprint(_ value: Any) -> String {
        if let value = value as? Double { return "Double:\(value.bitPattern)" }
        if let value = value as? Float { return "Float:\(value.bitPattern)" }
        let mirror = Mirror(reflecting: value)
        if mirror.children.isEmpty { return String(reflecting: value) }
        var children = mirror.children.compactMap { child -> String? in
            if child.label == "cpuSeconds" || child.label == "ledgerCPUSeconds" { return nil }
            return "\(child.label ?? "_"):\(physicalFingerprint(child.value))"
        }
        // Sets and dictionaries carry no physics visitation order; arrays and tuples retain their full order.
        if mirror.displayStyle == .set || mirror.displayStyle == .dictionary { children.sort() }
        return "\(String(reflecting: type(of: value))){\(children.joined(separator: ";"))}"
    }

    func testFullStepMovingWindowGrabFailureAndRetryMatchUncachedBitwise() throws {
        guard ProcessInfo.processInfo.environment["VECLIB_MAXIMUM_THREADS"] == "1" else { throw XCTSkip("requires the established VECLIB_MAXIMUM_THREADS=1 differential protocol") }
        let initial = try kernel()
        let rectangle = WindowRectangle(left: 0.13, right: 0.2, bottom: -0.1, top: 0.2)
        let window = KinematicWindow(radius: 0, keyframes: [.init(time: 0, rectangle: rectangle), .init(time: 1, rectangle: rectangle)])
        for forceFailure in [false, true] {
            let scenario = forceFailure ? "forced one-outer cap" : "default outer budget"
            var referenceConfig = WorldConfiguration()
            referenceConfig.layoutCacheCapacity = 0
            referenceConfig.boundaryDrag = nil
            referenceConfig.windows = [window]
            referenceConfig.inputHoldMode = true
            if forceFailure {
                referenceConfig.outerIterationBudget = 1
                referenceConfig.outerIterationCap = 1
                referenceConfig.maxSplitDepth = 1
            }
            var cachedConfig = referenceConfig
            cachedConfig.layoutCacheCapacity = 16
            var cached = try World(bodies: [initial], configuration: cachedConfig)
            var uncached = try World(bodies: [initial], configuration: referenceConfig)
            var successfulFrames = 0
            var failedFrames = 0
            var retryPieces = 0
            for frame in 0..<12 {
                let moving = WindowRectangle(left: 0.13 - Double(frame) * 0.0002, right: 0.2 - Double(frame) * 0.0002, bottom: -0.1, top: 0.2)
                try cached.streamWindow(at: 0, rectangle: moving, until: cached.obstacleTime + 1.0 / 240)
                try uncached.streamWindow(at: 0, rectangle: moving, until: uncached.obstacleTime + 1.0 / 240)
                if frame == 3 {
                    let grab = GrabConstraint(vertex: 1, target: Vec2(x: 0.15, y: 0.05))
                    cached.setGrab(grab, body: 0)
                    uncached.setGrab(grab, body: 0)
                }
                if frame == 6 { cached.setGrab(nil, body: 0); uncached.setGrab(nil, body: 0) }
                let previousTime = cached.time
                let a = cached.step(dt: 1.0 / 240, substeps: 1, gravity: Vec2(x: 0, y: -0.01))
                let b = uncached.step(dt: 1.0 / 240, substeps: 1, gravity: Vec2(x: 0, y: -0.01))
                XCTAssertEqual(physicalFingerprint(a), physicalFingerprint(b), "\(scenario) full result frame=\(frame)")
                XCTAssertEqual(physicalFingerprint(cached.bodies.map { $0.kernel.state }), physicalFingerprint(uncached.bodies.map { $0.kernel.state }), "\(scenario) state frame=\(frame)")
                XCTAssertEqual(cached.time.bitPattern, uncached.time.bitPattern, scenario)
                XCTAssertEqual(cached.obstacleTime.bitPattern, uncached.obstacleTime.bitPattern, scenario)
                XCTAssertEqual(physicalFingerprint(cached.pairFilter), physicalFingerprint(uncached.pairFilter), scenario)
                if a.failure == nil && a.stopReason.isSuccess && !a.segments.isEmpty {
                    successfulFrames += 1
                    XCTAssertGreaterThan(cached.time, previousTime, "\(scenario) successful frame must commit simulation time")
                    XCTAssertTrue(a.segments.allSatisfy { $0.stopReason.isSuccess }, "\(scenario) successful frame must contain accepted pieces")
                }
                if a.failure != nil { failedFrames += 1 }
                retryPieces += a.splits
            }
            if forceFailure {
                XCTAssertGreaterThan(failedFrames, 0, "forced one-outer cap must exercise transactional rejection")
                XCTAssertGreaterThan(retryPieces, 0, "failed pieces must exercise split retries")
            } else {
                XCTAssertGreaterThan(successfulFrames, 0, "default outer budget must exercise successful physical commits")
                XCTAssertGreaterThan(cached.time, 0, "default outer budget must advance the physical world")
            }
            XCTAssertGreaterThan(cached.layoutCacheReadings.hits, 0, scenario)
        }
    }

}
