import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class SeedDeferralRetryTests: XCTestCase {
    private let h = 1.0 / 240.0

    private func strip() throws -> Kernel {
        let rail0 = (0...4).map { Vec2(x: Double($0) * 0.01 / 4.0, y: 0) }
        let positions = rail0 + rail0.map { $0 + Vec2(x: 0, y: 0.001) }
        let n = rail0.count
        var ring = [0] + Array(n..<(2 * n)) + Array((1..<n).reversed())
        if Geometry.signedArea(positions: positions, indices: ring) < 0 { ring.reverse() }
        var triangles: [TriangleShapeConstraint] = []
        for j in 0..<(n - 1) {
            for var vertices in [[j, n + j, n + j + 1], [j, n + j + 1, j + 1]] {
                if Geometry.signedArea(positions: positions, indices: vertices) < 0 { vertices.swapAt(1, 2) }
                triangles.append(try TriangleShapeConstraint(i0: vertices[0], i1: vertices[1], i2: vertices[2],
                                                             referencePositions: positions, shearModulusMu2D: 60))
            }
        }
        let area = abs(Geometry.signedArea(positions: positions, indices: ring))
        let reference = ReferenceShape(restPositions: positions,
                                       rings: [Ring(indices: ring, role: .outer)],
                                       distanceConstraints: [], angleConstraints: [],
                                       fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area),
                                       neck: nil, triangleConstraints: triangles)
        let state = ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count),
                                  inverseMasses: Array(repeating: 1e4, count: positions.count))
        return try Kernel(state: state, reference: reference,
                          parameters: KernelParameters(dampingRate: 0, materialRelaxationTime: 0))
    }

    private func roundAsset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    private func window(bottom: Double, top: Double, velocityY: Double, delay: Double = 0) -> KinematicWindow {
        func rectangle(_ shift: Double) -> WindowRectangle {
            WindowRectangle(left: -0.01, right: 0.02, bottom: bottom + shift, top: top + shift)
        }
        var keyframes = [WindowKeyframe(time: 0, rectangle: rectangle(0))]
        if delay > 0 { keyframes.append(WindowKeyframe(time: delay, rectangle: rectangle(0))) }
        keyframes.append(WindowKeyframe(time: delay + 1, rectangle: rectangle(velocityY)))
        return KinematicWindow(radius: 0, keyframes: keyframes)
    }

    private func squeezingWorld(copiesPerSide: Int = 1, delay: Double = 0,
                                productIslandSeed: Bool = false,
                                productIslandCommit: Bool = false) throws -> World {
        let gap = 0.5 * SelfContactBarrier.activationDistance
        let lower = window(bottom: -gap - 0.01, top: -gap, velocityY: 1.5, delay: delay)
        let upper = window(bottom: 0.001 + gap, top: 0.001 + gap + 0.01, velocityY: -1.5, delay: delay)
        var world = try World(bodies: [strip()], configuration: WorldConfiguration(
            boundaryDrag: .decision270,
            windows: Array(repeating: lower, count: copiesPerSide) + Array(repeating: upper, count: copiesPerSide),
            productIslandSeed: productIslandSeed, productIslandCommit: productIslandCommit,
            inputHoldMode: true
        ))
        world.setFill(0.7, body: 0)
        return world
    }

    private func settings() -> PhysicsSettings {
        var settings = PhysicsSettings()
        settings.maxSqueezeSlider = 100
        settings.retreatBehindEnabled = false
        settings.retreatFrontEnabled = false
        return settings
    }

    func testRealWindowFailureSelectsAndCommitsOneDeferredPair() throws {
        var world = try squeezingWorld()
        let originalPositions = world.bodies[0].kernel.state.positions
        let initial = World2SeedDeferralRetry.run(world: &world, dt: h, substeps: 1,
                                                   gravity: .zero, settings: settings(),
                                                   bodyIDs: [73], windowIDs: [20, 10], enabled: false)
        XCTAssertEqual(initial.result.stopReason, .seedInfeasible)
        XCTAssertNotNil(initial.result.failure?.seedCertificate)
        XCTAssertNotNil(initial.selection)
        XCTAssertFalse(initial.attempted)
        XCTAssertEqual(world.time, 0)
        XCTAssertEqual(world.bodies[0].kernel.state.positions, originalPositions)
        XCTAssertEqual(world.pairState(body: 0, external: 0), .admitted)
        XCTAssertEqual(world.pairState(body: 0, external: 1), .admitted)

        let retried = World2SeedDeferralRetry.run(world: &world, dt: h, substeps: 1,
                                                   gravity: .zero, settings: settings(),
                                                   bodyIDs: [73], windowIDs: [20, 10], enabled: true)
        XCTAssertTrue(retried.attempted)
        XCTAssertNil(retried.result.failure)
        XCTAssertEqual(world.time, h, accuracy: 1e-15)
        guard let selection = retried.selection else { return XCTFail("missing window selection") }
        XCTAssertEqual(world.pairState(body: 0, external: selection.externalIndex), .deferred)
        XCTAssertEqual(world.layers, [.normal])
        let release = retried.result.segments.flatMap(\.pairTransitions).first {
            $0.pair == .external(body: 0, external: selection.externalIndex)
                && $0.from == .admitted && $0.to == .deferred
        }
        XCTAssertNotNil(release)
        XCTAssertLessThan(release?.switchedEnergy ?? 0, 0)
        let bookedRelease = retried.result.segments.reduce(0.0) { $0 + $1.releaseEnergy }
        XCTAssertEqual(bookedRelease, release?.switchedEnergy ?? 0, accuracy: 1e-15,
                       "the deferred pair's removed contact potential must enter the segment ledger once")
        XCTAssertTrue(retried.result.segments.allSatisfy { $0.stopReason.isSuccess })
    }

    func testDisallowedSettingLeavesFailedFrameAtomic() throws {
        var world = try squeezingWorld()
        let before = world.bodies[0].kernel.state.positions
        var disabled = settings()
        disabled.retreatFrontEnabled = true
        let result = World2SeedDeferralRetry.run(world: &world, dt: h, substeps: 1,
                                                  gravity: .zero, settings: disabled,
                                                  bodyIDs: [73], windowIDs: [20, 10], enabled: true)
        XCTAssertEqual(result.result.stopReason, .seedInfeasible)
        XCTAssertNil(result.selection)
        XCTAssertFalse(result.attempted)
        XCTAssertEqual(world.time, 0)
        XCTAssertEqual(world.bodies[0].kernel.state.positions, before)
        XCTAssertTrue(world.windowDeferrals.isEmpty)
    }

    func testFailedOnePairRetryRestoresAllCommittedState() throws {
        var world = try squeezingWorld(copiesPerSide: 2)
        let before = world
        let outcome = World2SeedDeferralRetry.run(world: &world, dt: h, substeps: 1,
                                                   gravity: .zero, settings: settings(),
                                                   bodyIDs: [73], windowIDs: [10, 11, 20, 21], enabled: true)
        XCTAssertEqual(outcome.result.stopReason, .seedInfeasible)
        XCTAssertTrue(outcome.attempted)
        XCTAssertNotNil(outcome.selection)
        XCTAssertEqual(world.time, before.time)
        XCTAssertEqual(world.inputTime, before.inputTime)
        XCTAssertEqual(world.obstacleTime, before.obstacleTime)
        XCTAssertEqual(world.bodies[0].kernel.state.positions, before.bodies[0].kernel.state.positions)
        XCTAssertEqual(world.bodies[0].kernel.state.velocities, before.bodies[0].kernel.state.velocities)
        XCTAssertEqual(world.bodies[0].kernel.fill, before.bodies[0].kernel.fill)
        XCTAssertEqual(world.pairAdmitted, before.pairAdmitted)
        XCTAssertEqual(world.pairEvents.count, before.pairEvents.count)
        XCTAssertEqual(world.pairFilter.transitions, before.pairFilter.transitions)
        XCTAssertEqual(world.retreat.random, before.retreat.random)
        XCTAssertEqual(world.retreat.events, before.retreat.events)
        XCTAssertEqual(world.retreat.frames, before.retreat.frames)
        XCTAssertTrue(world.windowDeferrals.isEmpty)
    }

    func testDeferredTransitionStartsAtLaterFailedSegment() throws {
        var world = try squeezingWorld(delay: h)
        let before = world
        let failed = World2SeedDeferralRetry.run(world: &world, dt: 2 * h, substeps: 2,
                                                 gravity: .zero, settings: settings(),
                                                 bodyIDs: [73], windowIDs: [20, 10], enabled: false)
        XCTAssertEqual(failed.result.failure?.reason, .seedInfeasible)
        XCTAssertGreaterThanOrEqual(failed.result.failure?.time ?? 0, h)
        XCTAssertEqual(world.time, before.time, "the failed product frame rolls back its successful first segment")

        let retried = World2SeedDeferralRetry.run(world: &world, dt: 2 * h, substeps: 2,
                                                  gravity: .zero, settings: settings(),
                                                  bodyIDs: [73], windowIDs: [20, 10], enabled: true)
        XCTAssertTrue(retried.attempted)
        XCTAssertNil(retried.result.failure)
        XCTAssertEqual(world.time, 2 * h, accuracy: 1e-15)
        guard let selection = retried.selection else { return XCTFail("missing window selection") }
        let transitions = retried.result.segments.flatMap(\.pairTransitions).filter {
            $0.pair == .external(body: 0, external: selection.externalIndex)
                && $0.from == .admitted && $0.to == .deferred
        }
        XCTAssertEqual(transitions.count, 1)
        guard let transition = transitions.first else { return }
        XCTAssertGreaterThanOrEqual(transition.time, h,
                                    "Q79 must switch the pair at the failed segment, never at frame start")
        XCTAssertTrue(retried.result.segments.contains { $0.time <= h && $0.pairTransitions.isEmpty })
    }

    func testExplicitF1BudgetDeepensOnlyWithinItsCap() throws {
        var ordinary = try squeezingWorld(copiesPerSide: 2)
        let baseline = ordinary.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertEqual(baseline.failure?.splitDepth, 3)
        XCTAssertEqual(baseline.productExtraSegments, 0)

        var bounded = try squeezingWorld(copiesPerSide: 2)
        let two = bounded.step(dt: h, substeps: 1, gravity: .zero, productExtraSegmentBudget: 2)
        XCTAssertEqual(two.productExtraSegments, 2)
        XCTAssertEqual(two.failure?.splitDepth, 4)
        XCTAssertEqual(bounded.time, two.failure?.time,
                       "earlier split pieces may commit, but the failed shortest piece must remain at its start")
        XCTAssertEqual(bounded.bodies[0].kernel.state.positions, two.failure?.positions[0])

        var deepest = try squeezingWorld(copiesPerSide: 2)
        let six = deepest.step(dt: h, substeps: 1, gravity: .zero, productExtraSegmentBudget: 64)
        XCTAssertEqual(six.failure?.splitDepth, 6)
        XCTAssertLessThanOrEqual(six.productExtraSegments, 64)
        XCTAssertEqual(deepest.time, six.failure?.time)
        XCTAssertEqual(deepest.bodies[0].kernel.state.positions, six.failure?.positions[0])
    }

    func testN4SeedPreGroupsKeepDistantBodyFeasibleWhenFirstFails() throws {
        let gap = 0.5 * SelfContactBarrier.activationDistance
        let lower = window(bottom: -gap - 0.01, top: -gap, velocityY: 1.5)
        let upper = window(bottom: 0.001 + gap, top: 0.001 + gap + 0.01, velocityY: -1.5)
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var world = try World(bodies: [strip(), distant], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [lower, upper], inputHoldMode: true
        ))
        world.setFill(0.7, body: 0)
        world.setFill(0.7, body: 1)
        let x0 = world.bodies.map(\.kernel.state.positions)
        let y = world.bodies.indices.map { world.inertialTarget(body: $0, h: h, gravity: .zero) }
        let seeds = world.feasibleIslandSeeds(x0: x0, y: y, from: world.externalFrames(at: 0),
                                              to: world.externalFrames(at: h))
        XCTAssertEqual(seeds.groups, [[0], [1]])
        XCTAssertEqual(seeds.groupOutcomes.count, 2)
        guard seeds.groupOutcomes.count == 2 else { return }
        XCTAssertEqual(seeds.groupOutcomes[0].reason, .seedInfeasible)
        XCTAssertNotNil(seeds.groupOutcomes[0].certificate)
        XCTAssertNotNil(seeds.groupOutcomes[1].z)
        XCTAssertEqual(seeds.groupOutcomes[1].reason, .converged)
    }

    func testQ79StillUsesRealWindowCertificateWithGroupedSeed() throws {
        var world = try squeezingWorld(productIslandSeed: true)
        let outcome = World2SeedDeferralRetry.run(world: &world, dt: h, substeps: 1,
                                                  gravity: .zero, settings: settings(),
                                                  bodyIDs: [73], windowIDs: [20, 10], enabled: true)
        XCTAssertTrue(outcome.attempted)
        XCTAssertNil(outcome.result.failure)
        guard let selection = outcome.selection else { return XCTFail("missing grouped-seed window selection") }
        XCTAssertEqual(world.pairState(body: 0, external: selection.externalIndex), .deferred)
    }

    func testN4AcceptanceScopesAnInvalidDistantIsland() throws {
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let world = try World(bodies: [strip(), distant])
        let x0 = world.bodies.map(\.kernel.state.positions)
        var x = x0
        x[1][0] = x[1][5]
        let frames = world.committedExternal
        XCTAssertNil(world.acceptance(x0: x0, x: x, from: frames, to: frames,
                                      via: [], bodyIndices: [0]).violation)
        XCTAssertEqual(world.acceptance(x0: x0, x: x, from: frames, to: frames,
                                        via: [], bodyIndices: [1]).violation?.reason, .invalidTopology)
        XCTAssertEqual(world.acceptance(x0: x0, x: x, from: frames, to: frames,
                                        via: []).violation?.reason, .invalidTopology)
    }

    func testN4PartialSolveRetainsDistantCandidateAndChecksFrozenBox() throws {
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let world = try World(bodies: [strip(), distant], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true
        ))
        let x0 = world.bodies.map(\.kernel.state.positions)
        let result = world.solveSegment(initialIterate: x0, inertialTarget: x0, h: h,
                                        forcedFailureBodies: [0])
        XCTAssertEqual(result.stopReason, .stalled)
        XCTAssertEqual(result.failedIslands, [[0]])
        XCTAssertEqual(result.successfulIslands, [[1]])
        XCTAssertEqual(result.positions[0], x0[0])
        XCTAssertTrue(zip(result.positions[1], x0[1]).allSatisfy { ($0 - $1).length < 1e-12 })
        XCTAssertTrue(result.frozenBoxOverlaps.isEmpty)

        let farBox = (lower: Vec2(x: 0.1, y: 0), upper: Vec2(x: 0.11, y: 0.001))
        XCTAssertTrue(world.frozenIslandOverlaps(moving: [[1]], frozen: [[0]],
                                                 pathBounds: [1: farBox], x0: x0).isEmpty)
        let approachingBox = (lower: Vec2(x: 0.009, y: 0), upper: Vec2(x: 0.11, y: 0.001))
        let overlaps = world.frozenIslandOverlaps(moving: [[1]], frozen: [[0]],
                                                  pathBounds: [1: approachingBox], x0: x0)
        XCTAssertEqual(overlaps.count, 1)
        XCTAssertEqual(overlaps.first?.moving, [1])
        XCTAssertEqual(overlaps.first?.frozen, [0])
    }

    func testN4StaticFrozenGeometryBlocksApproachingGrab() throws {
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.013, y: 0) }
        moving.setGrab(GrabConstraint(vertex: 0, target: Vec2(x: 0.005, y: 0), compliance: 1e-6))
        let world = try World(bodies: [strip(), moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true
        ))
        let x0 = world.bodies.map(\.kernel.state.positions)
        let frames = world.committedExternal
        let free = world.solveIsland(layout: world.makeLayout(bodyIndices: [1], external: frames),
                                     islandIndex: 0, initialIterate: [x0[1]], substepStart: [x0[1]],
                                     inertialTarget: [x0[1]], h: h, external: frames)
        let held = world.resolveMovingIslandAgainstFrozen(moving: [1], frozen: [0], x0: x0, y: x0,
                                                           from: frames, to: frames, h: h)
        XCTAssertTrue(free.stopReason.isSuccess)
        guard let held else { return XCTFail("the moving island did not re-solve against fixed frozen geometry") }
        XCTAssertTrue(held.stopReason.isSuccess)
        let freeMin = free.positions[0].map(\.x).min()!
        let heldMin = held.positions[1].map(\.x).min()!
        let frozenMax = x0[0].map(\.x).max()!
        print("N4 static contact freeMin=\(freeMin) heldMin=\(heldMin) frozenMax=\(frozenMax)")
        XCTAssertGreaterThan(heldMin, frozenMax)
        XCTAssertLessThan(freeMin, heldMin)
    }

    func testN4PartialSolveRechecksApproachAgainstFrozenIsland() throws {
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.013, y: 0) }
        moving.setGrab(GrabConstraint(vertex: 0, target: Vec2(x: 0.005, y: 0), compliance: 1e-6))
        let world = try World(bodies: [strip(), moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true
        ))
        let x0 = world.bodies.map(\.kernel.state.positions)
        let result = world.solveSegment(initialIterate: x0, inertialTarget: x0, h: h,
                                        forcedFailureBodies: [0])
        XCTAssertEqual(result.stopReason, .stalled)
        XCTAssertEqual(result.failedIslands, [[0]])
        XCTAssertEqual(result.successfulIslands, [[1]])
        XCTAssertEqual(result.staticContactRechecks.count, 1)
        XCTAssertEqual(result.staticContactRechecks.first?.moving, [1])
        XCTAssertEqual(result.staticContactRechecks.first?.frozen, [0])
        XCTAssertTrue(result.frozenBoxOverlaps.isEmpty)
        XCTAssertGreaterThan(result.positions[1].map(\.x).min()!, x0[0].map(\.x).max()!)
    }

    func testN4FailedIslandDoesNotSuppressSuccessfulPathMerge() throws {
        var approaching = try strip()
        approaching.state.positions = approaching.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        approaching.setGrab(GrabConstraint(vertex: 0, target: Vec2(x: 0.121, y: 0), compliance: 1e-6))
        var target = try strip()
        target.state.positions = target.state.positions.map { $0 + Vec2(x: 0.119, y: 0) }
        let world = try World(bodies: [strip(), approaching, target], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true
        ))
        let x0 = world.bodies.map(\.kernel.state.positions)
        let result = world.solveSegment(initialIterate: x0, inertialTarget: x0, h: h,
                                        forcedFailureBodies: [0])
        XCTAssertEqual(result.failedIslands.first, [0])
        XCTAssertGreaterThanOrEqual(result.islandMerges, 1,
                                    "successful islands whose paths meet must merge even if an unrelated island failed")
        XCTAssertTrue(result.islandSolves.contains { $0.bodies == [1, 2] })
    }

    func testN4OptInPartialPieceHoldsOnlyFailedIslandAndClosesKineticRows() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        moving.state.velocities = moving.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
        var world = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true, productIslandCommit: true
        ))
        let start = world.bodies.map(\.kernel.state)
        let x0 = start.map(\.positions)
        let potentialStart = world.storedEnergy(positions: x0, external: world.committedExternal)
        let y = world.bodies.indices.map { world.inertialTarget(body: $0, h: h, gravity: .zero) }
        let seeds = world.feasibleIslandSeeds(x0: x0, y: y, from: world.committedExternal,
                                              to: world.committedExternal)
        XCTAssertEqual(seeds.groupOutcomes[0].reason, .seedBudgetExhausted)
        XCTAssertNotNil(seeds.groupOutcomes[1].z)

        var defaultWorld = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true
        ))
        guard case .failed = defaultWorld.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("partial commit must remain disabled without its explicit switch")
        }
        XCTAssertEqual(defaultWorld.time, 0)
        XCTAssertEqual(defaultWorld.bodies.map(\.kernel.state.positions), x0)

        let outcome = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0)
        guard case .committed(let piece) = outcome else {
            return XCTFail("the opt-in N4 segment did not partially commit")
        }
        XCTAssertEqual(world.time, h, accuracy: 1e-15)
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertEqual(world.bodies[0].kernel.state.positions, x0[0])
        XCTAssertTrue(world.bodies[0].kernel.state.velocities.allSatisfy { $0 == .zero })
        XCTAssertGreaterThan(world.bodies[1].kernel.state.positions[0].x, x0[1][0].x)
        XCTAssertEqual(piece.islandKinetic.map(\.bodies), [[0], [1]])
        let directBefore = start.reduce(0.0) { total, state in
            total + state.velocities.indices.reduce(0.0) { sum, p in
                sum + 0.5 / state.inverseMasses[p] * Vec2.dot(state.velocities[p], state.velocities[p])
            }
        }
        let directAfter = world.bodies.reduce(0.0) { total, body in
            let state = body.kernel.state
            return total + state.velocities.indices.reduce(0.0) { sum, p in
                sum + 0.5 / state.inverseMasses[p] * Vec2.dot(state.velocities[p], state.velocities[p])
            }
        }
        XCTAssertEqual(piece.islandKinetic.reduce(0.0) { $0 + $1.before }, directBefore, accuracy: 1e-15)
        XCTAssertEqual(piece.islandKinetic.reduce(0.0) { $0 + $1.after }, directAfter, accuracy: 1e-15)
        XCTAssertEqual(piece.heldKineticLoss, piece.islandKinetic[0].before, accuracy: 1e-15)
        XCTAssertEqual(piece.islandKinetic[0].after, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandKinetic[1].heldLoss, 0)
        let ordinaryDissipation = piece.dragDissipation + piece.materialDissipation
            + piece.frictionDissipation + piece.handDissipation + (piece.gas?.massAccretionLoss ?? 0)
            + (piece.retreatHolds > 0 ? piece.retreatHoldDissipation : 0)
        XCTAssertEqual(piece.ledgerDissipation, ordinaryDissipation + piece.heldKineticLoss, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.map(\.bodies), [[0], [1]])
        let potentialEnd = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions),
                                              external: world.committedExternal)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.storedStart }, potentialStart, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.storedEnd }, potentialEnd, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.externalWork }, piece.externalWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.pathExternalWork }, piece.pathExternalWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.dragDissipation }, piece.dragDissipation, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.materialDissipation }, piece.materialDissipation, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.frictionDissipation }, piece.frictionDissipation, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.frictionInputWork }, piece.frictionInputWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.fillInputWork }, piece.gasInputWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.handWork }, piece.handWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.handDissipation }, piece.handDissipation, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.retreatHoldDissipation }, piece.retreatHoldDissipation, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.softnessChangeWork }, piece.softnessChangeWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.separationDriveWork }, piece.separationDriveWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.admissionEnergy }, piece.admissionEnergy, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.releaseEnergy }, piece.releaseEnergy, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.separationAdmission }, piece.separationAdmission, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.separationRelease }, piece.separationRelease, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.resampleEnergy }, piece.resampleEnergy, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.gasMoleWork }, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.mediumChangeWork }, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.ledgerInput }, piece.ledgerInput, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.ledgerDissipation }
                       + piece.islandKinetic.reduce(0.0) { $0 + $1.heldLoss },
                       piece.ledgerDissipation, accuracy: 1e-12)
        let islandResiduals = zip(piece.islandEnergy, piece.islandKinetic).map { $0.ledgerResidual(kinetic: $1) }
        let wholeResidual = directAfter - directBefore + potentialEnd - potentialStart
            + piece.ledgerDissipation - piece.ledgerInput
        XCTAssertEqual(islandResiduals.reduce(0, +), wholeResidual, accuracy: 1e-12)
        XCTAssertTrue(islandResiduals.allSatisfy { abs($0) < 1e-12 })
        XCTAssertEqual(piece.freezeCountedBodies, [0])
        XCTAssertEqual(piece.consecutiveFreezeCounts, [1, 0])
        XCTAssertEqual(world.consecutiveFreezeCounts, [1, 0])
        guard case .committed = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the next legal segment should reset the previous frozen body's streak")
        }
        XCTAssertEqual(world.consecutiveFreezeCounts, [0, 0])
    }

    func testF1SplitsBeforeProductIslandFreeze() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var world = try World(bodies: [failing, distant], configuration: WorldConfiguration(
            boundaryDrag: .decision270, maxSplitDepth: 1,
            productIslandSeed: true, productIslandCommit: true
        ))
        let result = world.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(result.stopReason.isSuccess)
        XCTAssertEqual(result.splits, 1, "a failed coarse piece must split before F2 can hold its island")
        XCTAssertEqual(result.segments.count, 2)
        XCTAssertTrue(result.segments.allSatisfy { $0.splitDepth == 1 })
        XCTAssertTrue(result.segments.contains { $0.frozenIslands == [[0]] })
    }

    func testF1ExtraBudgetIsUsedBeforeProductIslandFreeze() throws {
        var world = try squeezingWorld(copiesPerSide: 2, productIslandSeed: true,
                                       productIslandCommit: true)
        let result = world.step(dt: h, substeps: 1, gravity: .zero, productExtraSegmentBudget: 2)
        XCTAssertTrue(result.stopReason.isSuccess)
        XCTAssertEqual(result.productExtraSegments, 2)
        XCTAssertTrue(result.segments.contains { $0.splitDepth == 4 },
                      "F1 should spend its extra split before a product island is held")
        XCTAssertTrue(result.segments.allSatisfy { $0.frozenIslands.isEmpty || $0.splitDepth == 4 })
    }

    func testBoundedLeafCommitAcceptsOnlyCertifiedCapReplay() throws {
        var strained = try strip()
        for p in 5..<10 { strained.state.velocities[p] = Vec2(x: 0, y: -0.2) }
        func makeWorld(_ policy: WorldBoundedCommitPolicy?) throws -> World {
            try World(bodies: [strained], configuration: WorldConfiguration(
                boundaryDrag: .decision270, outerIterationBudget: 1, outerIterationCap: 1,
                maxSplitDepth: 0, productIslandSeed: true, productIslandCommit: true,
                productBoundedCommit: policy, diagnostics: .none
            ))
        }
        var held = try makeWorld(nil)
        let start = held.bodies[0].kernel.state.positions
        guard case .failed(let probe) = held.advanceSegment(h: h, gravity: .zero, splitDepth: 0,
                                                             allowPartialCommit: false) else {
            return XCTFail("the unconverged control must fail before F2")
        }
        XCTAssertEqual(probe.reason, .outerBudgetExhausted)
        let heldResult = held.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(heldResult.stopReason.isSuccess)
        XCTAssertEqual(heldResult.segments.first?.frozenIslands, [[0]])
        XCTAssertEqual(held.bodies[0].kernel.state.positions, start)

        var permissive = WorldBoundedCommitPolicy.standard
        permissive.maximumCorrection = 1
        permissive.maximumPositiveEnergyResidual = 1
        permissive.kineticEnergyFraction = 1
        permissive.energyFloor = 1
        var moving = try makeWorld(permissive)
        let result = moving.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(result.stopReason.isSuccess)
        XCTAssertEqual(result.segments.first?.boundedUnconvergedCommit, true)
        XCTAssertEqual(result.segments.first?.frozenIslands, [])
        XCTAssertNotEqual(moving.bodies[0].kernel.state.positions, start)
        XCTAssertTrue(result.segments.first?.boundedEnergyResidual.isFinite == true)
        XCTAssertEqual(moving.configuration.diagnostics, .none)
        var direct = try World(bodies: [strained], configuration: WorldConfiguration(
            boundaryDrag: .decision270, outerIterationBudget: 1, outerIterationCap: 1,
            commitAtCap: true, maxSplitDepth: 0, productIslandSeed: true,
            productIslandCommit: true, diagnostics: .none
        ))
        let directResult = direct.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertEqual(directResult.segments.first?.stopReason, .completed)
        XCTAssertEqual(moving.bodies[0].kernel.state.positions, direct.bodies[0].kernel.state.positions)
        XCTAssertEqual(moving.bodies[0].kernel.state.velocities, direct.bodies[0].kernel.state.velocities)

        var strict = permissive
        strict.maximumCorrection = 1e-12
        var rejected = try makeWorld(strict)
        let rejectedResult = rejected.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(rejectedResult.stopReason.isSuccess)
        XCTAssertEqual(rejectedResult.segments.first?.frozenIslands, [[0]])
        XCTAssertFalse(rejectedResult.segments.first?.boundedUnconvergedCommit ?? true)
        XCTAssertEqual(rejected.bodies[0].kernel.state.positions, start)
    }

    func testBoundedStandardAcceptsSmallCorrectionAndFreezesLargeOne() throws {
        for (speed, shouldCommit) in [(0.001, true), (0.2, false)] {
            var shape = try strip()
            for p in 5..<10 { shape.state.velocities[p] = Vec2(x: 0, y: -speed) }
            var world = try World(bodies: [shape], configuration: WorldConfiguration(
                boundaryDrag: .decision270, outerIterationBudget: 1, outerIterationCap: 1,
                maxSplitDepth: 0, productIslandSeed: true, productIslandCommit: true,
                productBoundedCommit: .standard, diagnostics: .none
            ))
            let result = world.step(dt: h, substeps: 1, gravity: .zero)
            XCTAssertTrue(result.stopReason.isSuccess)
            XCTAssertEqual(result.segments.first?.boundedUnconvergedCommit, shouldCommit)
            if shouldCommit {
                XCTAssertTrue(result.segments.first?.boundedEnergyResidual.isFinite == true)
                XCTAssertLessThanOrEqual(result.segments.first?.boundedEnergyResidual ?? .infinity,
                                         result.segments.first?.boundedEnergyAllowance ?? -.infinity)
                XCTAssertLessThanOrEqual(result.segments.first?.boundedMaximumCorrection ?? .infinity, 1e-5)
                var converged = try World(bodies: [shape], configuration: WorldConfiguration(
                    boundaryDrag: .decision270, outerIterationBudget: 1, outerIterationCap: 64,
                    maxSplitDepth: 0, productIslandSeed: true, productIslandCommit: true,
                    diagnostics: .none
                ))
                let reference = converged.step(dt: h, substeps: 1, gravity: .zero)
                XCTAssertTrue(reference.stopReason.isSuccess)
                XCTAssertTrue(reference.segments.allSatisfy { $0.frozenIslands.isEmpty })
                let velocityError = zip(world.bodies[0].kernel.state.velocities,
                                        converged.bodies[0].kernel.state.velocities)
                    .map { ($0 - $1).length }.max() ?? .infinity
                XCTAssertLessThan(velocityError, 1e-4)
                print("Q77 bounded velocity difference from converged reference: \(velocityError) m/s")
            } else {
                XCTAssertEqual(result.segments.first?.frozenIslands, [[0]])
            }
        }
    }

    func testF4CertificateAttributionPrecedesLastEventAndFallbackNamesIsland() {
        let last = WorldSeedConstraint(point: 0, edge0: -1, edge1: -1, pointOwner: 0,
                                       edgeOwner: Int.min, edgeParameter: 0, normal: Vec2(x: 1, y: 0), eventFraction: 0.5)
        let certified = WorldSeedConstraint(point: 0, edge0: -1, edge1: -1, pointOwner: 1,
                                            edgeOwner: Int.min, edgeParameter: 0, normal: Vec2(x: 1, y: 0), eventFraction: 0.5)
        let certificate = WorldSeedInfeasibilityCertificate(kind: .nnls, rows: [
            WorldSeedCertificateRow(rowIndex: 0, weight: 1, constraint: certified)
        ])
        let first = World.SeedOutcome(z: nil, reason: .seedInfeasible, rounds: 1,
                                      constraints: [last, certified], failingEvent: last,
                                      certificate: certificate)
        func grouped(_ outcome: World.SeedOutcome) -> World.IslandSeedOutcome {
            World.IslandSeedOutcome(seed: outcome, candidate: [], groups: [[0, 1]],
                                    groupOutcomes: [outcome], merges: 0)
        }
        XCTAssertEqual(World.freezeAttribution(failedIslands: [[0, 1]], groupedSeed: grouped(first)), [1])
        var withoutCertificate = first
        withoutCertificate.certificate = nil
        XCTAssertEqual(World.freezeAttribution(failedIslands: [[0, 1]], groupedSeed: grouped(withoutCertificate)), [0])
        withoutCertificate.failingEvent = nil
        XCTAssertEqual(World.freezeAttribution(failedIslands: [[0, 1]], groupedSeed: grouped(withoutCertificate)), [0, 1])
        XCTAssertEqual(World.freezeAttribution(failedIslands: [[0, 1]], groupedSeed: nil), [0, 1])
        XCTAssertTrue(World.freezeAttribution(failedIslands: [], groupedSeed: grouped(first)).isEmpty)
    }

    func testF4OuterBudgetNamesLargestFinalCorrectionAndBreaksTiesByBody() {
        var exhausted = WorldExhaustedIsland(bodies: [1, 2], correctionRatios: [3, 2],
                                            maximumCorrectionByBody: [[0.02, 0.04], [0.3, 0.1]])
        XCTAssertEqual(World.freezeAttribution(failedIslands: [[1, 2]], groupedSeed: nil,
                                               exhaustedIslands: [exhausted]), [1])
        exhausted.maximumCorrectionByBody[1] = [0.3, 0.3]
        XCTAssertEqual(World.freezeAttribution(failedIslands: [[1, 2]], groupedSeed: nil,
                                               exhaustedIslands: [exhausted]), [1])
        exhausted.maximumCorrectionByBody[1] = [.nan, 0.2]
        XCTAssertEqual(World.freezeAttribution(failedIslands: [[1, 2]], groupedSeed: nil,
                                               exhaustedIslands: [exhausted]), [2])
        exhausted.maximumCorrectionByBody[1] = [.nan, .nan]
        XCTAssertEqual(World.freezeAttribution(failedIslands: [[1, 2]], groupedSeed: nil,
                                               exhaustedIslands: [exhausted]), [1, 2])
        let other = WorldExhaustedIsland(bodies: [3, 4], correctionRatios: [2],
                                         maximumCorrectionByBody: [[0.01, 0.04]])
        exhausted.maximumCorrectionByBody[1] = [0.5, 0.2]
        XCTAssertEqual(World.freezeAttribution(failedIslands: [[1, 2], [3, 4]], groupedSeed: nil,
                                               exhaustedIslands: [exhausted, other]), [1, 4])
    }

    func testF4RecoveryChoiceUsesMaterialDensityOnlyAfterCountTie() throws {
        let relaxed = try strip()
        var strained = try strip()
        strained.state.positions[0].x += 0.0001
        let relaxedDensity = relaxed.materialStrainEnergyDensity(shapeEnergy: .scaleInvariantShear)
        let strainedDensity = strained.materialStrainEnergyDensity(shapeEnergy: .scaleInvariantShear)
        XCTAssertEqual(relaxedDensity, 0, accuracy: 1e-12)
        XCTAssertGreaterThan(strainedDensity, relaxedDensity)
        XCTAssertNil(World.recoveryBody(counts: [23, 23], strainDensities: [relaxedDensity, strainedDensity]))
        XCTAssertEqual(World.recoveryBody(counts: [24, 24], strainDensities: [relaxedDensity, strainedDensity]), 1)
        XCTAssertEqual(World.recoveryBody(counts: [25, 24], strainDensities: [relaxedDensity, strainedDensity]), 0)
        XCTAssertEqual(World.recoveryBody(counts: [24, 24], strainDensities: [strainedDensity, strainedDensity]), 0)
    }

    func testF4RecoveryPoseMatchesMassCentroidAndPrincipalOrientation() throws {
        var posed = try strip()
        let c = cos(0.3), s = sin(0.3)
        posed.state.positions = posed.state.positions.map { point in
            Vec2(x: c * point.x - s * point.y + 0.1,
                 y: s * point.x + c * point.y + 0.1)
        }
        var world = try World(bodies: [posed], configuration: WorldConfiguration(boundaryDrag: .decision270))
        guard let recovered = world.recoveryPose(body: 0) else { return XCTFail("missing rigidly posed reference") }
        XCTAssertEqual(recovered.count, posed.state.positions.count)
        for (actual, expected) in zip(recovered, posed.state.positions) {
            XCTAssertEqual(actual.x, expected.x, accuracy: 1e-10)
            XCTAssertEqual(actual.y, expected.y, accuracy: 1e-10)
        }
    }

    func testF4RecoveryPoseDoesNotMoveKinematicParticle() throws {
        var pinned = try strip()
        pinned.state.inverseMasses[0] = 0
        pinned.state.positions[0].x -= 0.0001
        let world = try World(bodies: [pinned], configuration: WorldConfiguration(boundaryDrag: .decision270))
        XCTAssertNil(world.recoveryPose(body: 0))
    }

    func testF4StreakDoesNotReachTheDefaultThresholdWhenLaterSegmentsSucceed() throws {
        var failing = try strip()
        failing.state.positions[5].x += 0.00005
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        moving.state.velocities = moving.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
        var world = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, ground: Ground(y: -0.1),
            windows: [window(bottom: 0.1, top: 0.11, velocityY: 0)],
            productIslandSeed: true, productIslandCommit: true,
            productRecoveryThreshold: 24
        ))
        var counts: [Int] = []
        var recoveries = 0
        for _ in 0..<8 {
            guard case .committed(let diagnostic) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
                XCTFail("segment \(counts.count + 1) did not commit")
                return
            }
            counts.append(diagnostic.consecutiveFreezeCounts.max() ?? 0)
            recoveries += diagnostic.recoveryCount
        }
        print("N4_F4_STREAK counts=\(counts) recoveries=\(recoveries)")
        XCTAssertEqual(counts, [1, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(recoveries, 0)
    }

    func testF4ExperimentalBoundaryRecoveryIsSingleBodyAndBooksOneJump() throws {
        var failing = try strip()
        failing.state.positions[5].x += 0.00005
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        moving.state.velocities = moving.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
        var baseline = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, ground: Ground(y: -0.1),
            windows: [window(bottom: 0.1, top: 0.11, velocityY: 0)],
            productIslandSeed: true, productIslandCommit: true
        ))
        var recovery = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, ground: Ground(y: -0.1),
            windows: [window(bottom: 0.1, top: 0.11, velocityY: 0)],
            productIslandSeed: true, productIslandCommit: true,
            productRecoveryThreshold: 1
        ))
        guard case .committed(let ordinary) = baseline.advanceSegment(h: h, gravity: .zero, splitDepth: 0),
              case .committed(let rebuilt) = recovery.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("both experimental frozen pieces must commit")
        }
        XCTAssertNil(ordinary.recoveredBody)
        XCTAssertEqual(rebuilt.recoveredBody, 0)
        XCTAssertEqual(recovery.recoveryCount, 1)
        XCTAssertEqual(recovery.consecutiveFreezeCounts, [0, 0])
        XCTAssertEqual(rebuilt.recoveryDeferredPairs, [.bodies(0, 1), .external(body: 0, external: 0), .ground(body: 0)])
        XCTAssertEqual(recovery.pairState(0, 1), .deferred)
        XCTAssertEqual(recovery.pairState(body: 0, external: 0), .deferred)
        XCTAssertFalse(recovery.pairFilter.groundAdmitted[0])
        XCTAssertEqual(recovery.bodies[0].kernel.state.velocities, Array(repeating: .zero, count: 10))
        XCTAssertNotEqual(recovery.bodies[0].kernel.state.positions, baseline.bodies[0].kernel.state.positions)
        XCTAssertEqual(recovery.bodies[1].kernel.state.positions, baseline.bodies[1].kernel.state.positions)
        let before = baseline.storedEnergy(positions: baseline.bodies.map(\.kernel.state.positions),
                                           external: baseline.committedExternal)
        let after = recovery.storedEnergy(positions: recovery.bodies.map(\.kernel.state.positions),
                                          external: recovery.committedExternal)
        XCTAssertGreaterThan(abs(rebuilt.recoveryEnergy), 1e-15)
        XCTAssertEqual(rebuilt.recoveryEnergy, after - before, accuracy: 1e-12)
        XCTAssertEqual(rebuilt.islandEnergy.reduce(0.0) { $0 + $1.storedEnd }, after, accuracy: 1e-12)
        XCTAssertEqual(rebuilt.islandEnergy.reduce(0.0) { $0 + $1.recoveryEnergy },
                       rebuilt.recoveryEnergy, accuracy: 1e-12)
        XCTAssertEqual(rebuilt.islandEnergy.reduce(0.0) { $0 + $1.ledgerInput },
                       rebuilt.ledgerInput, accuracy: 1e-12)
        XCTAssertEqual(rebuilt.islandEnergy.reduce(0.0) { $0 + $1.ledgerDissipation }
                       + rebuilt.islandKinetic.reduce(0.0) { $0 + $1.heldLoss },
                       rebuilt.ledgerDissipation, accuracy: 1e-12)
        XCTAssertTrue(zip(rebuilt.islandEnergy, rebuilt.islandKinetic)
            .allSatisfy { abs($0.ledgerResidual(kinetic: $1)) < 1e-10 })
        XCTAssertEqual(rebuilt.ledgerInput - ordinary.ledgerInput, rebuilt.recoveryEnergy, accuracy: 1e-12)
        XCTAssertEqual(rebuilt.ledgerDissipation, ordinary.ledgerDissipation, accuracy: 1e-12)
        XCTAssertEqual(rebuilt.heldKineticLoss, ordinary.heldKineticLoss, accuracy: 1e-12)
    }

    func testF4TwoFrozenIslandsRecoverAtMostOneBodyPerPiece() throws {
        var first = try strip()
        for p in 5..<10 { first.state.velocities[p] = Vec2(x: 0, y: -10) }
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        for p in 5..<10 { second.state.velocities[p] = Vec2(x: 0, y: -10) }
        var world = try World(bodies: [first, second], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true, productIslandCommit: true,
            productRecoveryThreshold: 1
        ))
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("both frozen islands must allow an experimental partial piece")
        }
        XCTAssertEqual(piece.frozenIslands, [[0], [1]])
        XCTAssertEqual(piece.freezeCountedBodies, [0, 1])
        guard let recovered = piece.recoveredBody else { return XCTFail("missing one-body recovery") }
        XCTAssertTrue([0, 1].contains(recovered))
        XCTAssertEqual(world.recoveryCount, 1)
        XCTAssertEqual(world.consecutiveFreezeCounts[recovered], 0)
        XCTAssertEqual(world.consecutiveFreezeCounts[1 - recovered], 1)
        XCTAssertTrue(world.bodies[0].kernel.state.velocities.allSatisfy { $0 == .zero })
        XCTAssertTrue(world.bodies[1].kernel.state.velocities.allSatisfy { $0 == .zero })
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.recoveryEnergy }, piece.recoveryEnergy, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.storedEnd },
                       world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions),
                                          external: world.committedExternal), accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.ledgerInput }, piece.ledgerInput, accuracy: 1e-12)
        XCTAssertTrue(zip(piece.islandEnergy, piece.islandKinetic)
            .allSatisfy { abs($0.ledgerResidual(kinetic: $1)) < 1e-10 })
    }

    func testN4IslandLedgerPartitionsMovingWindowWork() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        moving.state.velocities = moving.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
        let gap = 0.5 * SelfContactBarrier.activationDistance
        func rectangle(_ lift: Double) -> WindowRectangle {
            WindowRectangle(left: 0.09, right: 0.12, bottom: 0.001 + gap + lift,
                            top: 0.011 + gap + lift)
        }
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: rectangle(0)),
            WindowKeyframe(time: h, rectangle: rectangle(0.2 * gap))
        ])
        var world = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [window], productIslandSeed: true,
            productIslandCommit: true
        ))
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the held island and moving window did not produce an accepted partial piece")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertEqual(piece.islandEnergy.count, 2)
        XCTAssertGreaterThan(abs(piece.pathExternalWork), 1e-15)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.externalWork }, piece.externalWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.pathExternalWork }, piece.pathExternalWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy[0].externalWork, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy[0].pathExternalWork, 0, accuracy: 1e-15)
    }

    func testN4IslandLedgerPartitionsWindowFrictionWorkAndLoss() throws {
        let first = try strip()
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let gap = 0.5 * SelfContactBarrier.activationDistance
        func rectangle(_ shift: Double) -> WindowRectangle {
            WindowRectangle(left: 0.09 + shift, right: 0.12 + shift,
                            bottom: 0.001 + gap, top: 0.011 + gap)
        }
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: rectangle(0)),
            WindowKeyframe(time: h, rectangle: rectangle(0.0001))
        ])
        let world = try World(bodies: [first, second], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [window], windowFriction: 0.4
        ))
        let x0 = world.bodies.map(\.kernel.state.positions)
        let frames0 = world.committedExternal
        let friction = world.frictionFrames(x0: x0, external: frames0)
        XCTAssertFalse(friction.isEmpty)
        var x1 = x0
        x1[1] = x1[1].map { $0 + Vec2(x: 0.0002, y: 0) }
        let frames1 = world.externalFrames(at: h)
        let wholeLoss = world.frictionDissipation(friction, x1: x1, external: frames1, h: h)
        let wholeWork = world.frictionInputWork(friction, x1: x1, external: frames1, h: h)
        let firstLoss = world.frictionDissipation(friction, x1: x1, external: frames1, h: h, bodyIndices: [0])
        let secondLoss = world.frictionDissipation(friction, x1: x1, external: frames1, h: h, bodyIndices: [1])
        let firstWork = world.frictionInputWork(friction, x1: x1, external: frames1, h: h, bodyIndices: [0])
        let secondWork = world.frictionInputWork(friction, x1: x1, external: frames1, h: h, bodyIndices: [1])
        XCTAssertEqual(firstLoss, 0, accuracy: 1e-15)
        XCTAssertEqual(firstWork, 0, accuracy: 1e-15)
        XCTAssertGreaterThan(secondLoss, 0)
        XCTAssertGreaterThan(abs(secondWork), 1e-15)
        XCTAssertEqual(firstLoss + secondLoss, wholeLoss, accuracy: 1e-12)
        XCTAssertEqual(firstWork + secondWork, wholeWork, accuracy: 1e-12)
    }

    func testN4IslandLedgerPartitionsNonzeroHandWork() throws {
        let first = try strip()
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var world = try World(bodies: [first, second], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true, productIslandCommit: true,
            inputHoldMode: true
        ))
        let original = GrabConstraint(vertex: 0, target: Vec2(x: 0.1, y: 0), compliance: 1e-5)
        let moved = GrabConstraint(vertex: 0, target: Vec2(x: 0.102, y: 0), compliance: 1e-5)
        world.setGrab(original, body: 1)
        let grabs0: [GrabConstraint?] = [nil, original]
        world.setGrab(moved, body: 1)
        let positions = world.bodies.map(\.kernel.state.positions)
        let rows = world.islandEnergyRows(groups: [[0], [1]], x0: positions, x1: positions,
                                          from: world.committedExternal, to: world.committedExternal,
                                          h: h, fills0: world.bodies.map(\.kernel.fill), grabs0: grabs0)
        let whole = world.inputWork(x0: positions, x1: positions, h: h,
                                    fills0: world.bodies.map(\.kernel.fill), grabs0: grabs0)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].handWork, 0, accuracy: 1e-15)
        XCTAssertGreaterThan(abs(rows[1].handWork), 1e-10)
        XCTAssertEqual(rows[1].handWork, whole.hand, accuracy: 1e-12)
    }

    func testN4IslandLedgerPartitionsHandDampingAndTargetWork() throws {
        let first = try strip()
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var world = try World(bodies: [first, second], configuration: WorldConfiguration(
            boundaryDrag: .decision270, inputHoldMode: true
        ))
        let anchor = HandAnchor.move(kernel: world.bodies[1].kernel, gravity: 0)
        world.beginHand(.move, anchor, body: 1)
        world.moveHand(.move, to: anchor.target + Vec2(x: 0.002, y: 0), body: 1)
        let x0 = world.bodies.map(\.kernel.state.positions)
        world.prepareHandPiece(from: 0, to: h, x0: x0, h: h)
        var x1 = x0
        x1[1] = x1[1].map { $0 + Vec2(x: 0.0001, y: 0) }
        let whole = try XCTUnwrap(world.handRecord(x0: x0, x1: x1))
        let a = try XCTUnwrap(world.handRecord(x0: x0, x1: x1, bodyIndices: [0]))
        let b = try XCTUnwrap(world.handRecord(x0: x0, x1: x1, bodyIndices: [1]))
        XCTAssertEqual(a.work, 0, accuracy: 1e-15)
        XCTAssertEqual(a.dissipation, 0, accuracy: 1e-15)
        XCTAssertGreaterThan(abs(b.work), 1e-10)
        XCTAssertGreaterThan(b.dissipation, 0)
        XCTAssertEqual(a.work + b.work, whole.work, accuracy: 1e-12)
        XCTAssertEqual(a.dissipation + b.dissipation, whole.dissipation, accuracy: 1e-12)
    }

    func testN4PartialPieceBooksNonzeroHandRowsOnce() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var world = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true, productIslandCommit: true,
            inputHoldMode: true
        ))
        let anchor = HandAnchor.move(kernel: world.bodies[1].kernel, gravity: 0)
        world.beginHand(.move, anchor, body: 1)
        world.moveHand(.move, to: anchor.target + Vec2(x: 0.0002, y: 0), body: 1)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("hand input on the successful island must permit the partial piece")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertGreaterThan(abs(piece.handWork), 1e-12)
        XCTAssertGreaterThan(piece.handDissipation, 0)
        XCTAssertEqual(piece.islandEnergy[0].handWork, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy[0].handDissipation, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.handWork }, piece.handWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.handDissipation }, piece.handDissipation, accuracy: 1e-12)
    }

    func testN4IslandLedgerPartitionsOrientationHoldWorkAndDamping() throws {
        let first = try strip()
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var world = try World(bodies: [first, second], configuration: WorldConfiguration(
            boundaryDrag: .decision270,
            handRotation: HandRotationSettings(allowRotationWhileMoving: false)
        ))
        world.beginHand(.move, HandAnchor.move(kernel: world.bodies[1].kernel, gravity: 0), body: 1)
        world.setOrientationTargetRate(1, body: 1)
        let x0 = world.bodies.map(\.kernel.state.positions)
        world.prepareHandPiece(from: 0, to: h, x0: x0, h: h)
        let angle = 0.01
        let center = Vec2(x: 0.105, y: 0.0005)
        var x1 = x0
        x1[1] = x1[1].map { point in
            let d = point - center
            return center + Vec2(x: cos(angle) * d.x - sin(angle) * d.y,
                                 y: sin(angle) * d.x + cos(angle) * d.y)
        }
        let whole = try XCTUnwrap(world.handRecord(x0: x0, x1: x1))
        let a = try XCTUnwrap(world.handRecord(x0: x0, x1: x1, bodyIndices: [0]))
        let b = try XCTUnwrap(world.handRecord(x0: x0, x1: x1, bodyIndices: [1]))
        XCTAssertEqual(a.work, 0, accuracy: 1e-15)
        XCTAssertEqual(a.dissipation, 0, accuracy: 1e-15)
        XCTAssertGreaterThan(abs(b.work), 1e-12)
        XCTAssertGreaterThan(b.dissipation, 0)
        XCTAssertEqual(a.work + b.work, whole.work, accuracy: 1e-12)
        XCTAssertEqual(a.dissipation + b.dissipation, whole.dissipation, accuracy: 1e-12)
    }

    func testN4IslandLedgerPartitionsRigidRetreatHoldDissipation() throws {
        let first = try strip()
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let x0 = [first.state.positions, second.state.positions]
        var x1 = x0
        x1[1] = x1[1].map { $0 + Vec2(x: 0.0002, y: 0) }
        let hold = WorldRetreatHoldState(start: 0, velocity: .zero, angularVelocity: 0, reason: .squeeze)
        let a = try XCTUnwrap(WorldRetreatHoldTerm(body: 0, state: first.state, x0: x0[0],
                                                   hold: hold, weight: 1, rate: 250, h: h, deadzoneSpeed: 0.04))
        let b = try XCTUnwrap(WorldRetreatHoldTerm(body: 1, state: second.state, x0: x0[1],
                                                   hold: hold, weight: 1, rate: 250, h: h, deadzoneSpeed: 0.04))
        let terms = [a, b]
        let whole = World.retreatHoldDissipation(terms, positions: x1)
        let firstIsland = World.retreatHoldDissipation(terms, positions: x1, bodyIndices: [0])
        let secondIsland = World.retreatHoldDissipation(terms, positions: x1, bodyIndices: [1])
        XCTAssertEqual(firstIsland, 0, accuracy: 1e-15)
        XCTAssertGreaterThan(secondIsland, 0)
        XCTAssertEqual(firstIsland + secondIsland, whole, accuracy: 1e-12)
    }

    func testN4PartialPiecePartitionsNonzeroSoftnessChangeWork() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.enumerated().map { index, point in
            point + Vec2(x: 0.1, y: index >= 5 ? 0.0005 : 0)
        }
        moving.state.velocities = moving.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
        var world = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true, productIslandCommit: true
        ))
        world.setSoftness(100, body: 1)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("softness command on the successful island must permit the partial piece")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertGreaterThan(abs(piece.softnessChangeWork), 1e-11)
        XCTAssertEqual(piece.islandEnergy[0].softnessChangeWork, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.softnessChangeWork }, piece.softnessChangeWork, accuracy: 1e-12)
    }

    func testN4DistantDeferredDrivePairPrejoinsOneIslandAndCannotBeSplit() throws {
        let first = try strip()
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var world = try World(bodies: [first], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true, separationDrive: .standard
        ))
        XCTAssertEqual(try world.insertBody(second), 1)
        XCTAssertEqual(world.deferredBodyPairs.count, 1)
        let x0 = world.bodies.map(\.kernel.state.positions)
        let terms = world.separationDriveTerms(.standard, x0: x0, y: x0, h: h, gravity: .zero)
        XCTAssertEqual(terms.count, 1)
        let boxes: [(lower: Vec2, upper: Vec2)] = [
            (Vec2(x: 0, y: 0), Vec2(x: 0.01, y: 0.001)),
            (Vec2(x: 0.1, y: 0), Vec2(x: 0.11, y: 0.001))
        ]
        let links = terms.map { ($0.a, $0.b) }
        XCTAssertEqual(world.interactionGroups(boxes: boxes, margin: SelfContactBarrier.activationDistance,
                                               driveLinks: links), [[0, 1]])
        var ordinary = try World(bodies: [first], configuration: WorldConfiguration(
            boundaryDrag: .decision270, separationDrive: .standard
        ))
        _ = try ordinary.insertBody(second)
        XCTAssertEqual(ordinary.interactionGroups(boxes: boxes, margin: SelfContactBarrier.activationDistance,
                                                  driveLinks: links), [[0], [1]])
        var x1 = x0
        x1[1] = x1[1].map { $0 + Vec2(x: 0.0001, y: 0) }
        let joined = try XCTUnwrap(World.separationDriveWorkByIslands(terms, groups: [[0, 1]], x0: x0, x1: x1))
        XCTAssertEqual(joined.count, 1)
        XCTAssertGreaterThan(abs(joined[0]), 1e-12)
        XCTAssertNil(World.separationDriveWorkByIslands(terms, groups: [[0], [1]], x0: x0, x1: x1))
    }

    func testN4PartialPieceBooksNonzeroDeferredPairDriveOnce() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var first = try strip()
        first.state.positions = first.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.105, y: 0) }
        var world = try World(bodies: [failing, first], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true,
            productIslandCommit: true, separationDrive: .standard
        ))
        XCTAssertEqual(try world.insertBody(second), 2)
        XCTAssertEqual(world.deferredBodyPairs.count, 2)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("driven deferred pair must remain one successful island in a partial piece")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertTrue(piece.islandEnergy.contains { $0.bodies == [1, 2] })
        XCTAssertGreaterThan(abs(piece.separationDriveWork), 1e-12)
        XCTAssertEqual(piece.islandEnergy.first { $0.bodies == [0] }?.separationDriveWork ?? .nan, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy.reduce(0.0) { $0 + $1.separationDriveWork },
                       piece.separationDriveWork, accuracy: 1e-12)
    }

    func testN4PairSwitchesBookBodyAndExternalOwnersOnce() {
        let events = [
            WorldPairTransition(time: 0, pair: .bodies(0, 1), from: .admitted, to: .excluded,
                                block: nil, switchedEnergy: -0.003, separationSwitched: 0),
            WorldPairTransition(time: 0, pair: .external(body: 2, external: 0), from: .deferred, to: .admitted,
                                block: nil, switchedEnergy: 0.004, separationSwitched: -0.001),
            WorldPairTransition(time: 0, pair: .ground(body: 0), from: .excluded, to: .deferred,
                                block: nil, switchedEnergy: 0, separationSwitched: 0.002),
            WorldPairTransition(time: 0, pair: .wall(body: 1, wall: 0), from: .deferred, to: .excluded,
                                block: nil, switchedEnergy: 0, separationSwitched: -0.0005)
        ]
        guard let rows = World.pairSwitchesByIslands(events, groups: [[0], [1, 2]]) else {
            return XCTFail("all pair owners must belong to a group")
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].admission, 0)
        XCTAssertEqual(rows[0].release, 0)
        XCTAssertEqual(rows[0].separationAdmission, 0.002, accuracy: 1e-15)
        XCTAssertEqual(rows[1].admission, 0.004, accuracy: 1e-15)
        XCTAssertEqual(rows[1].release, -0.003, accuracy: 1e-15)
        XCTAssertEqual(rows[1].separationRelease, -0.0015, accuracy: 1e-15)
        XCTAssertNil(World.pairSwitchesByIslands(events, groups: [[0], [1]]))
    }

    func testN4PartialPieceBooksNonzeroWindowReleaseOnItsIsland() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let gap = 0.5 * SelfContactBarrier.activationDistance
        let rectangle = WindowRectangle(left: 0.09, right: 0.12,
                                        bottom: 0.001 + gap, top: 0.011 + gap)
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: rectangle),
            WindowKeyframe(time: 1, rectangle: rectangle)
        ])
        var world = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [window], productIslandSeed: true,
            productIslandCommit: true
        ))
        world.setLayer(.front, body: 1)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("releasing the successful island's admitted window must permit a partial piece")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertLessThan(piece.releaseEnergy, 0)
        XCTAssertEqual(piece.islandEnergy[0].releaseEnergy, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy[1].releaseEnergy, piece.releaseEnergy, accuracy: 1e-12)
    }

    func testN4WindowIntervalResplitJumpBelongsToItsIsland() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let gap = 0.5 * SelfContactBarrier.activationDistance
        let rectangle = WindowRectangle(left: 0.09, right: 0.11999,
                                        bottom: 0.001 + gap, top: 0.011 + gap)
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: rectangle),
            WindowKeyframe(time: 0.001, rectangle: rectangle),
            WindowKeyframe(time: 1, rectangle: WindowRectangle(
                left: rectangle.left, right: rectangle.right + 0.00002,
                bottom: rectangle.bottom, top: rectangle.top))
        ])
        var world = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [window], productIslandSeed: true,
            productIslandCommit: true
        ))
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the interval crossing must allow the distant successful island to commit")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertEqual(piece.islandEnergy[0].resampleEnergy, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.resampleEnergy }, piece.resampleEnergy, accuracy: 1e-12)
        XCTAssertGreaterThan(abs(piece.resampleEnergy), 1e-14)
    }

    func testN4StreamedWindowResampleSourceBelongsToItsBody() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let gap = 0.5 * SelfContactBarrier.activationDistance
        let rectangle = WindowRectangle(left: 0.09, right: 0.11999,
                                        bottom: 0.001 + gap, top: 0.011 + gap)
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: rectangle),
            WindowKeyframe(time: 1, rectangle: rectangle)
        ])
        var world = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [window], productIslandSeed: true,
            productIslandCommit: true
        ))
        try world.streamWindow(at: 0, rectangle: WindowRectangle(
            left: rectangle.left, right: rectangle.right + 0.00002,
            bottom: rectangle.bottom, top: rectangle.top), until: 1)
        XCTAssertEqual(world.pendingWindowResampleByBody[0][0], 0, accuracy: 1e-15)
        XCTAssertEqual(world.pendingWindowResampleByBody[0].reduce(0, +), world.pendingWindowResamples[0], accuracy: 1e-12)
        XCTAssertGreaterThan(abs(world.pendingWindowResampleByBody[0][1]), 1e-14)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the streamed window must allow the distant successful island to commit")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertEqual(piece.islandEnergy[0].resampleEnergy, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.resampleEnergy }, piece.resampleEnergy, accuracy: 1e-12)
        XCTAssertGreaterThan(abs(piece.resampleEnergy), 1e-14)
    }

    func testN4WindowRemovalReleaseBelongsToItsBodyAndIsland() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var moving = try strip()
        moving.state.positions = moving.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let gap = 0.5 * SelfContactBarrier.activationDistance
        let rectangle = WindowRectangle(left: 0.09, right: 0.12,
                                        bottom: 0.001 + gap, top: 0.011 + gap)
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: rectangle),
            WindowKeyframe(time: 1, rectangle: rectangle)
        ])
        var world = try World(bodies: [failing, moving], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [window], productIslandSeed: true,
            productIslandCommit: true
        ))
        try world.removeWindow(at: 0)
        XCTAssertEqual(world.pendingWindowReleaseByBody[0], 0, accuracy: 1e-15)
        XCTAssertLessThan(world.pendingWindowReleaseByBody[1], 0)
        XCTAssertEqual(world.pendingWindowReleaseByBody.reduce(0, +), world.pendingWindowReleaseEnergy, accuracy: 1e-12)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the surviving island must commit after window removal")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertEqual(piece.islandEnergy[0].releaseEnergy, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy[1].releaseEnergy, piece.releaseEnergy, accuracy: 1e-12)
        XCTAssertLessThan(piece.releaseEnergy, 0)
    }

    func testRemovedWindowReindexesRetreatAndCompressionBlockers() throws {
        var retreat = WorldRetreat(bodyCount: 1, seed: 0)
        retreat.states[0].reason = .squeeze
        retreat.states[0].blockers = [1, 2]
        retreat.states[0].compressionBlockers = [1, 2]
        retreat.removeWindow(at: 0)
        XCTAssertEqual(retreat.states[0].blockers, [0, 1])
        XCTAssertEqual(retreat.states[0].compressionBlockers, [0, 1])
        retreat.removeWindow(at: 0)
        XCTAssertEqual(retreat.states[0].blockers, [0])
        XCTAssertEqual(retreat.states[0].compressionBlockers, [0])
        retreat.removeWindow(at: 0)
        XCTAssertEqual(retreat.states[0].blockers, [])
        XCTAssertEqual(retreat.states[0].compressionBlockers, [])
    }

    func testN4InsertedWindowSeparationSourceBelongsToOverlappedBody() throws {
        var first = try strip()
        for p in 5..<10 { first.state.velocities[p] = Vec2(x: 0, y: -10) }
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var world = try World(bodies: [first, second], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true, productIslandCommit: true,
            windowSeparation: true
        ))
        let rectangle = WindowRectangle(left: 0.102, right: 0.104, bottom: 0, top: 0.0002)
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: rectangle),
            WindowKeyframe(time: 1, rectangle: rectangle)
        ])
        let external = try world.insertWindow(window)
        let positions = world.bodies.map(\.kernel.state.positions)
        let frames = world.committedExternal
        let firstEnergy = world.windowSeparationEnergy(body: 0, external: external, positions: positions, frames: frames)
        let secondEnergy = world.windowSeparationEnergy(body: 1, external: external, positions: positions, frames: frames)
        XCTAssertEqual(firstEnergy, 0, accuracy: 1e-15)
        XCTAssertGreaterThan(secondEnergy, 0)
        XCTAssertEqual(firstEnergy + secondEnergy, world.pairFilter.insertedSeparation, accuracy: 1e-12)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the distant overlapped island must commit while the other island freezes")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertEqual(piece.islandEnergy[0].separationAdmission, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.separationAdmission },
                       piece.separationAdmission, accuracy: 1e-12)
        XCTAssertGreaterThan(piece.separationAdmission, 0)
    }

    func testN4RemovedDeferredWindowSeparationReleaseBelongsToOverlappedBody() throws {
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let rectangle = WindowRectangle(left: 0.102, right: 0.104, bottom: 0, top: 0.0002)
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: rectangle),
            WindowKeyframe(time: 1, rectangle: rectangle)
        ])
        var world = try World(bodies: [second], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true,
            productIslandCommit: true, windowSeparation: true
        ))
        let external = try world.insertWindow(window)
        guard case .committed = world.advanceSegment(h: 1e-6, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the inserted overlapping window must survive a committed short piece")
        }
        XCTAssertFalse(world.pairAdmitted[0][external])
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        _ = try world.insertBody(failing)
        try world.removeWindow(at: 0)
        XCTAssertLessThan(world.pendingWindowSeparationReleaseByBody[0], 0)
        XCTAssertEqual(world.pendingWindowSeparationReleaseByBody[1], 0, accuracy: 1e-15)
        XCTAssertEqual(world.pendingWindowSeparationReleaseByBody.reduce(0, +),
                       world.pendingWindowSeparationRelease, accuracy: 1e-12)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the distant island must commit after deferred window removal")
        }
        XCTAssertEqual(piece.frozenIslands, [[1]])
        XCTAssertEqual(piece.islandEnergy[0].separationRelease, piece.separationRelease, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy[1].separationRelease, 0, accuracy: 1e-15)
        XCTAssertLessThan(piece.separationRelease, 0)
    }

    func testN4PartialPiecePartitionsBothVariableMassRows() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        let asset = try roundAsset()
        var light = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        light.state.positions = light.state.positions.map { $0 + Vec2(x: 1, y: 0) }
        light.state.velocities = light.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
        var heavy = light
        heavy.state.positions = heavy.state.positions.map { $0 + Vec2(x: 1, y: 0) }
        var world = try World(bodies: [failing, light, heavy], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true, productIslandCommit: true
        ))
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        let registration = try WorldGasRegistration.make(file: file)
        world.registerGas(body: 1, registration: registration, tied: true, molePath: true)
        world.registerGas(body: 2, registration: registration, tied: true, molePath: true,
                          knotThickness: WorldMassDistribution.productKnotThickness, perParticle: true)
        _ = world.applyGasMassUpdate()
        try world.setGas(.helium, body: 1)
        try world.setGas(.carbonDioxide, body: 2)
        let before = world.bodies.map(\.kernel.state)
        let storedBefore = world.storedEnergy(positions: before.map(\.positions), external: world.committedExternal)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("two gas islands must commit while the thin-strip island freezes")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertEqual(piece.islandEnergy.map(\.bodies), [[0], [1], [2]])
        XCTAssertEqual(piece.islandEnergy[0].massAccretionLoss, 0, accuracy: 1e-15)
        XCTAssertEqual(piece.islandEnergy[0].massOutflowKinetic, 0, accuracy: 1e-15)
        XCTAssertLessThan(piece.islandEnergy[1].massOutflowKinetic, 0)
        XCTAssertGreaterThan(piece.islandEnergy[2].massAccretionLoss, 0)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.massAccretionLoss },
                       piece.gas?.massAccretionLoss ?? .nan, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.massOutflowKinetic },
                       piece.gas?.massOutflowKinetic ?? .nan, accuracy: 1e-12)
        func kinetic(_ state: ParticleState) -> Double {
            state.velocities.indices.reduce(0.0) { sum, p in
                sum + (state.inverseMasses[p] > 0
                    ? 0.5 * state.velocities[p].lengthSquared / state.inverseMasses[p] : 0.0)
            }
        }
        XCTAssertEqual(piece.islandKinetic.reduce(0) { $0 + $1.before },
                       before.reduce(0) { $0 + kinetic($1) }, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.ledgerInput }, piece.ledgerInput, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.ledgerDissipation }
                       + piece.islandKinetic.reduce(0) { $0 + $1.heldLoss },
                       piece.ledgerDissipation, accuracy: 1e-12)
        let storedAfter = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions),
                                             external: world.committedExternal)
        let kineticAfter = world.bodies.reduce(0.0) { $0 + kinetic($1.kernel.state) }
        let wholeResidual = kineticAfter - before.reduce(0) { $0 + kinetic($1) }
            + storedAfter - storedBefore + piece.ledgerDissipation - piece.ledgerInput
        let residuals = zip(piece.islandEnergy, piece.islandKinetic).map { $0.ledgerResidual(kinetic: $1) }
        XCTAssertTrue(residuals.allSatisfy(\.isFinite))
        XCTAssertEqual(residuals.reduce(0, +), wholeResidual, accuracy: 1e-10)
    }

    func testN4PartialPiecePartitionsRealNozzleJetWork() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        let asset = try roundAsset()
        var jetBody = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        jetBody.state.positions = jetBody.state.positions.map { $0 + Vec2(x: 1, y: 0) }
        var world = try World(bodies: [failing, jetBody], configuration: WorldConfiguration(
            boundaryDrag: .decision270, productIslandSeed: true, productIslandCommit: true
        ))
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        let registration = try WorldGasRegistration.make(file: file)
        world.registerGas(body: 1, registration: registration, tied: false, molePath: true)
        let flow = registration.nozzle?.flow(cell: try XCTUnwrap(world.gas.cell(1)),
                                             settings: world.gas.settings,
                                             positions: world.bodies[1].kernel.state.positions, h: h)
        XCTAssertLessThan(try XCTUnwrap(flow).openOutflow, 0)
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the open-nozzle island must commit while the strip island freezes")
        }
        XCTAssertEqual(piece.frozenIslands, [[0]])
        XCTAssertEqual(piece.islandEnergy[0].jetWork, 0, accuracy: 1e-15)
        XCTAssertGreaterThan(abs(piece.islandEnergy[1].jetWork), 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.jetWork }, piece.jetWork, accuracy: 1e-12)
        XCTAssertEqual(piece.islandEnergy.reduce(0) { $0 + $1.ledgerInput }, piece.ledgerInput, accuracy: 1e-12)
    }

    func testN4GasMassResidualMatchesUnchangedGasAndPlainControls() throws {
        let asset = try roundAsset()
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        let registration = try WorldGasRegistration.make(file: file)
        func run(_ step: Double, changed: Bool, registered: Bool = true) throws -> [Double] {
            var failing = try strip()
            for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
            var light = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
            light.state.positions = light.state.positions.map { $0 + Vec2(x: 1, y: 0) }
            light.state.velocities = light.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
            var heavy = light
            heavy.state.positions = heavy.state.positions.map { $0 + Vec2(x: 1, y: 0) }
            var world = try World(bodies: [failing, light, heavy], configuration: WorldConfiguration(
                boundaryDrag: .decision270, productIslandSeed: true, productIslandCommit: true
            ))
            if registered {
                world.registerGas(body: 1, registration: registration, tied: true, molePath: true)
                world.registerGas(body: 2, registration: registration, tied: true, molePath: true,
                                  knotThickness: WorldMassDistribution.productKnotThickness, perParticle: true)
                _ = world.applyGasMassUpdate()
            }
            if changed {
                try world.setGas(.helium, body: 1)
                try world.setGas(.carbonDioxide, body: 2)
            }
            let initialStates = world.bodies.map(\.kernel.state)
            let initialWorld = world
            guard case .committed(let piece) = world.advanceSegment(h: step, gravity: .zero, splitDepth: 0) else {
                XCTFail("N4 control must commit at step \(step)")
                return []
            }
            XCTAssertEqual(piece.frozenIslands, [[0]])
            if !registered && !changed {
                for b in [1, 2] {
                    let initial = initialStates[b]
                    let final = world.bodies[b].kernel.state
                    let velocityLoss = initial.velocities.indices.reduce(0.0) { total, particle in
                        let inverseMass = initial.inverseMasses[particle]
                        guard inverseMass > 0 else { return total }
                        let difference = final.velocities[particle] - initial.velocities[particle]
                        return total + 0.5 / inverseMass * Vec2.dot(difference, difference)
                    }
                    let translation = zip(initial.positions, final.positions).reduce(Vec2.zero) { $0 + $1.1 - $1.0 }
                        / Double(initial.positions.count)
                    let maxDeformation = zip(initial.positions, final.positions).map {
                        let difference = $1 - $0 - translation
                        return Vec2.dot(difference, difference).squareRoot()
                    }.max() ?? 0
                    var rigidPositions = initialStates.map(\.positions)
                    rigidPositions[b] = rigidPositions[b].map { $0 + translation }
                    let rigidEnergy = initialWorld.storedEnergy(
                        positions: rigidPositions, external: initialWorld.externalFrames(at: 0), bodyIndices: [b])
                    let epsilon = 1e-3
                    var plus = world.bodies.map(\.kernel.state.positions)
                    var minus = plus
                    for particle in final.positions.indices {
                        let difference = final.positions[particle] - initial.positions[particle]
                        plus[b][particle] = plus[b][particle] + epsilon * difference
                        minus[b][particle] = minus[b][particle] - epsilon * difference
                    }
                    let external = initialWorld.externalFrames(at: 0)
                    let ePlus = initialWorld.storedEnergy(positions: plus, external: external, bodyIndices: [b])
                    let eMinus = initialWorld.storedEnergy(positions: minus, external: external, bodyIndices: [b])
                    let gradientDotDelta = (ePlus - eMinus) / (2 * epsilon)
                    let bregman = gradientDotDelta - (piece.islandEnergy[b].storedEnd - piece.islandEnergy[b].storedStart)
                    let residual = piece.islandEnergy[b].ledgerResidual(kinetic: piece.islandKinetic[b])
                    XCTAssertEqual(rigidEnergy, piece.islandEnergy[b].storedStart, accuracy: 1e-12)
                    XCTAssertEqual(residual + velocityLoss + bregman, 0, accuracy: 1e-10,
                                   "the plain round residual must be explained by implicit-Euler numerical loss")
                    print("N4 round residual decomposition h=\(step) b=\(b) residual=\(residual) velocityLoss=\(velocityLoss) bregman=\(bregman) gradDotDelta=\(gradientDotDelta) meanDx=\(translation) maxDeformation=\(maxDeformation) storedStart=\(piece.islandEnergy[b].storedStart) rigidEnergy=\(rigidEnergy) storedEnd=\(piece.islandEnergy[b].storedEnd)")
                }
            }
            return zip(piece.islandEnergy, piece.islandKinetic).map { $0.ledgerResidual(kinetic: $1) }
        }
        for step in [h, h / 2] {
            let plain = try run(step, changed: false, registered: false)
            let baseline = try run(step, changed: false)
            let changed = try run(step, changed: true)
            XCTAssertEqual(plain.count, 3)
            XCTAssertEqual(baseline.count, 3)
            XCTAssertEqual(changed.count, 3)
            for body in 1..<3 {
                XCTAssertLessThan(plain[body], -1e-4, "the round asset has a residual without gas")
                XCTAssertLessThan(abs(baseline[body] - plain[body]), 5e-8)
                XCTAssertLessThan(abs(changed[body] - baseline[body]), 5e-8,
                                  "variable mass must not add an unbooked island residual")
            }
        }
    }

    func testN4MediumWorkPartitionsNonzeroGravityByBody() throws {
        let first = try strip()
        var second = try strip()
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        var world = try World(bodies: [first, second], configuration: WorldConfiguration(boundaryDrag: .decision270))
        world.enableEnvironment(gravity: .zero)
        let x0 = world.bodies.map(\.kernel.state.positions)
        var x1 = x0
        x1[1] = x1[1].map { $0 + Vec2(x: 0, y: 0.001) }
        let input: [WorldGasPieceInput?] = [nil, nil]
        let gravity = Vec2(x: 0, y: -9.8)
        let whole = try XCTUnwrap(world.mediumRecord(x0: x0, x1: x1, h: h, inputs: input,
                                                     gravity: gravity, ledger: true))
        let a = try XCTUnwrap(world.mediumRecord(x0: x0, x1: x1, h: h, inputs: input,
                                                 gravity: gravity, ledger: true, bodyIndices: [0]))
        let b = try XCTUnwrap(world.mediumRecord(x0: x0, x1: x1, h: h, inputs: input,
                                                 gravity: gravity, ledger: true, bodyIndices: [1]))
        XCTAssertEqual(a.gravityWork, 0, accuracy: 1e-15)
        XCTAssertLessThan(b.gravityWork, 0)
        XCTAssertEqual(a.gravityWork + b.gravityWork, whole.gravityWork, accuracy: 1e-12)
    }

    func testN4FrozenWindowIngressCannotUseAnInfiniteNextStartRelease() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let incoming = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: WindowRectangle(left: -0.03, right: -0.02, bottom: -0.005, top: 0.005)),
            WindowKeyframe(time: h, rectangle: WindowRectangle(left: -0.005, right: 0.005, bottom: -0.005, top: 0.005))
        ])
        var world = try World(bodies: [failing, distant], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [incoming], productIslandSeed: true,
            productIslandCommit: true
        ))
        let x0 = world.bodies.map(\.kernel.state.positions)
        XCTAssertEqual(world.pairState(body: 0, external: 0), .admitted)
        XCTAssertNil(world.pairBlock(body: 0, external: 0, positions: x0,
                                     frames: world.externalFrames(at: 0)).block)
        let endCheck = world.pairBlock(body: 0, external: 0, positions: x0,
                                       frames: world.externalFrames(at: h))
        XCTAssertNotNil(endCheck.block)
        XCTAssertNil(endCheck.energy, "an already-admitted pair at this frozen end state has no finite switch energy")
        let hypotheticalNextStart = world.invalidAdmittedWindows(positions: x0, frames: world.externalFrames(at: h))
        XCTAssertEqual(hypotheticalNextStart.map(\.body), [0])
        XCTAssertEqual(hypotheticalNextStart.map(\.external), [0])
        guard case .failed = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("a frozen island may not be committed through an admitted window")
        }
        XCTAssertEqual(world.time, 0)
        XCTAssertEqual(world.bodies.map(\.kernel.state.positions), x0)
        XCTAssertEqual(world.pairState(body: 0, external: 0), .admitted)

        let crossing = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: WindowRectangle(left: -0.03, right: -0.02, bottom: -0.005, top: 0.005)),
            WindowKeyframe(time: h, rectangle: WindowRectangle(left: 0.02, right: 0.03, bottom: -0.005, top: 0.005))
        ])
        var tunneling = try World(bodies: [failing, distant], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [crossing], productIslandSeed: true,
            productIslandCommit: true
        ))
        let startFrames = tunneling.externalFrames(at: 0)
        let endFrames = tunneling.externalFrames(at: h)
        XCTAssertNil(tunneling.pairBlock(body: 0, external: 0, positions: x0, frames: startFrames).block)
        XCTAssertNil(tunneling.pairBlock(body: 0, external: 0, positions: x0, frames: endFrames).block)
        XCTAssertNotNil(tunneling.pathViolation(x0: x0, x: x0, from: startFrames, to: endFrames),
                        "a window may cross a held island even when both endpoint pairs are strictly legal")
        guard case .failed = tunneling.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("the partial commit must reject a window that tunnels through a frozen island")
        }
        XCTAssertEqual(tunneling.time, 0)
        XCTAssertEqual(tunneling.bodies.map(\.kernel.state.positions), x0)
    }

    func testF3DefersOnlyTheFrozenWindowPairBeforeTheImpossiblePiece() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        for (left, right) in [(-0.005, 0.005), (0.02, 0.03)] {
            let window = KinematicWindow(radius: 0, keyframes: [
                WindowKeyframe(time: 0, rectangle: WindowRectangle(left: -0.03, right: -0.02, bottom: -0.005, top: 0.005)),
                WindowKeyframe(time: h, rectangle: WindowRectangle(left: left, right: right, bottom: -0.005, top: 0.005))
            ])
            var world = try World(bodies: [failing, distant], configuration: WorldConfiguration(
                boundaryDrag: .decision270, windows: [window], maxSplitDepth: 0,
                productIslandSeed: true, productIslandCommit: true
            ))
            let before = world.bodies.map(\.kernel.state.positions)
            let result = world.step(dt: h, substeps: 1, gravity: .zero)
            XCTAssertTrue(result.stopReason.isSuccess, "frozen-window F3 retry stopped: \(result.stopReason)")
            XCTAssertEqual(result.segments.count, 1)
            XCTAssertEqual(world.time, h, accuracy: 1e-12)
            XCTAssertEqual(world.bodies[0].kernel.state.positions, before[0])
            XCTAssertEqual(world.pairState(body: 0, external: 0), .deferred)
            XCTAssertEqual(world.pairState(body: 1, external: 0), .admitted)
            if let piece = result.segments.first {
                XCTAssertEqual(piece.frozenIslands, [[0]])
                XCTAssertTrue(piece.releaseEnergy.isFinite)
                XCTAssertTrue(piece.pathExternalWork.isFinite)
            }
        }
    }

    func testF3CanDeferTwoEnteringWindowsWithoutLosingTheCommittedPiece() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let windows = [(-0.03, -0.02, -0.005, 0.005), (-0.04, -0.03, -0.008, 0.002)].map { startLeft, startRight, endLeft, endRight in
            KinematicWindow(radius: 0, keyframes: [
                WindowKeyframe(time: 0, rectangle: WindowRectangle(left: startLeft, right: startRight, bottom: -0.005, top: 0.005)),
                WindowKeyframe(time: h, rectangle: WindowRectangle(left: endLeft, right: endRight, bottom: -0.005, top: 0.005))
            ])
        }
        var world = try World(bodies: [failing, distant], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: windows, maxSplitDepth: 0,
            productIslandSeed: true, productIslandCommit: true
        ))
        let before = world.bodies.map(\.kernel.state.positions)
        let result = world.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(result.stopReason.isSuccess, "two frozen-window F3 retries stopped: \(result.stopReason)")
        XCTAssertEqual(result.segments.count, 1)
        XCTAssertEqual(world.time, h, accuracy: 1e-12)
        XCTAssertEqual(world.bodies[0].kernel.state.positions, before[0])
        for external in windows.indices {
            XCTAssertEqual(world.pairState(body: 0, external: external), .deferred)
            XCTAssertEqual(world.pairState(body: 1, external: external), .admitted)
        }
        if let piece = result.segments.first {
            XCTAssertEqual(piece.frozenIslands, [[0]])
            XCTAssertTrue(piece.releaseEnergy.isFinite)
            XCTAssertTrue(piece.pathExternalWork.isFinite)
        }
    }

    func testF3CanDeferTwoSweptWindowsWithLegalEndpoints() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let windows = [(-0.04, -0.03, 0.02, 0.03), (-0.03, -0.02, 0.03, 0.04)].map {
            startLeft, startRight, endLeft, endRight in
            KinematicWindow(radius: 0, keyframes: [
                WindowKeyframe(time: 0, rectangle: WindowRectangle(left: startLeft, right: startRight,
                                                                     bottom: -0.005, top: 0.005)),
                WindowKeyframe(time: h, rectangle: WindowRectangle(left: endLeft, right: endRight,
                                                                     bottom: -0.005, top: 0.005))
            ])
        }
        var world = try World(bodies: [failing, distant], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: windows, maxSplitDepth: 0,
            productIslandSeed: true, productIslandCommit: true
        ))
        let before = world.bodies.map(\.kernel.state.positions)
        let initial = world.externalFrames(at: 0)
        let final = world.externalFrames(at: h)
        for external in windows.indices {
            XCTAssertNil(world.pairBlock(body: 0, external: external, positions: before, frames: initial).block)
            XCTAssertNil(world.pairBlock(body: 0, external: external, positions: before, frames: final).block)
        }
        let result = world.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(result.stopReason.isSuccess, "two swept-window F3 retries stopped: \(result.stopReason)")
        XCTAssertEqual(world.time, h, accuracy: 1e-12)
        XCTAssertEqual(world.bodies[0].kernel.state.positions, before[0])
        XCTAssertEqual(result.segments.first?.frozenIslands, [[0]])
        for external in windows.indices {
            XCTAssertEqual(world.pairState(body: 0, external: external), .deferred)
            XCTAssertEqual(world.pairState(body: 1, external: external), .admitted)
        }
    }

    func testF3DeferredWindowReadmitsAfterItsPathLeavesTheFrozenBody() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let outside = WindowRectangle(left: -0.03, right: -0.02, bottom: -0.005, top: 0.005)
        let inside = WindowRectangle(left: -0.005, right: 0.005, bottom: -0.005, top: 0.005)
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: outside),
            WindowKeyframe(time: h, rectangle: inside),
            WindowKeyframe(time: 2 * h, rectangle: outside),
            WindowKeyframe(time: 3 * h, rectangle: outside)
        ])
        var world = try World(bodies: [failing, distant], configuration: WorldConfiguration(
            boundaryDrag: .decision270, windows: [window], maxSplitDepth: 0,
            productIslandSeed: true, productIslandCommit: true
        ))
        let entering = world.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(entering.stopReason.isSuccess)
        XCTAssertEqual(world.pairState(body: 0, external: 0), .deferred)
        let leaving = world.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(leaving.stopReason.isSuccess)
        XCTAssertEqual(world.pairState(body: 0, external: 0), .deferred)
        let readmitted = world.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(readmitted.stopReason.isSuccess)
        XCTAssertEqual(world.pairState(body: 0, external: 0), .admitted)
        XCTAssertEqual(world.time, 3 * h, accuracy: 1e-12)
        XCTAssertTrue(readmitted.segments.flatMap(\.pairTransitions).contains {
            $0.pair == .external(body: 0, external: 0) && $0.from == .deferred && $0.to == .admitted
        })
    }

    func testF3ProductDiagnosticsOffMatchesLedgerOnState() throws {
        var failing = try strip()
        for p in 5..<10 { failing.state.velocities[p] = Vec2(x: 0, y: -10) }
        var distant = try strip()
        distant.state.positions = distant.state.positions.map { $0 + Vec2(x: 0.1, y: 0) }
        let window = KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: WindowRectangle(left: -0.03, right: -0.02, bottom: -0.005, top: 0.005)),
            WindowKeyframe(time: h, rectangle: WindowRectangle(left: -0.005, right: 0.005, bottom: -0.005, top: 0.005))
        ])
        var configuration = WorldConfiguration(boundaryDrag: .decision270, windows: [window],
                                               maxSplitDepth: 0, productIslandSeed: true,
                                               productIslandCommit: true, windowSeparation: true)
        var ledgerOn = try World(bodies: [failing, distant], configuration: configuration)
        configuration.diagnostics = .none
        var ledgerOff = try World(bodies: [failing, distant], configuration: configuration)
        let on = ledgerOn.step(dt: h, substeps: 1, gravity: .zero)
        let off = ledgerOff.step(dt: h, substeps: 1, gravity: .zero)
        XCTAssertTrue(on.stopReason.isSuccess)
        XCTAssertTrue(off.stopReason.isSuccess)
        XCTAssertEqual(ledgerOff.time, ledgerOn.time)
        XCTAssertEqual(ledgerOff.bodies.map(\.kernel.state.positions), ledgerOn.bodies.map(\.kernel.state.positions))
        XCTAssertEqual(ledgerOff.bodies.map(\.kernel.state.velocities), ledgerOn.bodies.map(\.kernel.state.velocities))
        XCTAssertEqual(ledgerOff.pairState(body: 0, external: 0), ledgerOn.pairState(body: 0, external: 0))
        XCTAssertEqual(ledgerOff.pairState(body: 0, external: 0), .deferred)
    }
}
