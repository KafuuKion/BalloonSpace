import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class World2SnapshotReadbackTests: XCTestCase {
    func testNormalBalloonRejectsSnapshotUntilStepDurationIsMeasured() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 3, asset: asset)], settings: settings)
        let before = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
        XCTAssertEqual(before.reason, "无")
        XCTAssertEqual(before.enteredTick, -1)
        XCTAssertFalse(before.isRetreated)
        XCTAssertFalse(before.releaseSatisfied)
        XCTAssertEqual(before.verdict, "普通层，正常")
        XCTAssertEqual(before.layer, .normal)
        XCTAssertEqual(before.speedLimitRemaining, 0)
        XCTAssertEqual(before.normalLayerEntryRemaining, 0)
        XCTAssertEqual(before.crowding, 0)
        XCTAssertEqual(before.crowdingReleaseBelow, 1)
        XCTAssertEqual(before.coverageReleaseBelow, RetreatStateMachine.coverageReleaseThreshold(
            threshold: settings.retreatCoverageThreshold, hysteresis: settings.retreatCoverageHysteresis))
        XCTAssertEqual(before.allWindowOverlapLimit, P3RetreatTiming.crushReleaseMaxOverlap)
        XCTAssertEqual(before.blockerOverlapLimit, P3RetreatTiming.squeezeReleaseMaxOverlap)
        XCTAssertThrowsError(try scene.renderWorldSnapshot())
        XCTAssertEqual(scene.snapshot().tick, 0)

        let frame = try scene.step(realElapsed: 1.0 / 240.0)
        let diagnostic = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
        let snapshot = try scene.renderWorldSnapshot()
        XCTAssertEqual(snapshot.tick, frame.tick)
        XCTAssertEqual(snapshot.simTime, frame.worldTime, accuracy: 1e-12)
        XCTAssertEqual(snapshot.effectiveTimeScale, frame.effectiveTimeScale)
        XCTAssertEqual(snapshot.isPaused, frame.isPaused)
        XCTAssertGreaterThan(snapshot.stepDuration, 0)
        XCTAssertEqual(snapshot.frameDisplacementClampCount, 0)
        XCTAssertEqual(snapshot.gasSpeciesInUse, [.air])
        XCTAssertTrue(snapshot.connections.isEmpty)
        XCTAssertTrue(snapshot.sharedNozzleNodes.isEmpty)
        XCTAssertEqual(snapshot.balloons.map(\.id), [3])
        XCTAssertEqual(snapshot.retreatDiagnostics, [diagnostic])
        XCTAssertEqual(diagnostic.reason, "无")
        XCTAssertEqual(diagnostic.enteredTick, -1)
        XCTAssertTrue(diagnostic.areaDeficit.isFinite)
        XCTAssertTrue(diagnostic.worstSqueeze.isFinite)
    }

    func testCommittedDisplayCrowdingIsAPositiveRatio() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(
            bodies: [.init(id: 1, asset: asset)], settings: settings,
            obstacles: ObstacleSnapshot(displays: [
                DisplayRegion(id: 1, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))]))
        _ = try scene.step(realElapsed: 1.0 / 240.0)
        let diagnostic = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
        XCTAssertGreaterThan(diagnostic.crowding, 0)
        XCTAssertTrue(diagnostic.crowding.isFinite)
        XCTAssertEqual(try scene.renderWorldSnapshot().retreatDiagnostics, [diagnostic])
    }

    func testCrowdedDisplayFeedsRetreatControllerAndReleasesWhenAreaReturns() throws {
        let asset = try roundAsset()
        let outline = asset.keyframes.standard.prefix(asset.vertexCount)
        let minX = outline.map(\.x).min()!, maxX = outline.map(\.x).max()!
        let minY = outline.map(\.y).min()!, maxY = outline.map(\.y).max()!
        let tight = DisplayRegion(id: 1, frame: BoardRect(
            x: minX - 0.005, y: minY - 0.005,
            width: maxX - minX + 0.010, height: maxY - minY + 0.010))
        let open = DisplayRegion(id: 1, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.retreatFrontEnabled = false
        settings.retreatBehindEnabled = true
        let scene = try World2FixedScene(bodies: [.init(id: 11, asset: asset)], settings: settings,
                                         obstacles: ObstacleSnapshot(displays: [tight]))
        XCTAssertGreaterThan(try XCTUnwrap(scene.renderRetreatDiagnostics().first).crowding, 1)
        var retreated: RetreatDiagnostic?
        for _ in 0..<8 {
            _ = try scene.step(realElapsed: 1, maxSubsteps: 32)
            let current = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
            if current.isRetreated { retreated = current; break }
        }
        XCTAssertEqual(retreated?.reason, "拥挤")
        XCTAssertEqual(retreated?.layer, .behind)
        XCTAssertEqual(retreated?.blockerIDs, [])

        let frame = try scene.step(realElapsed: 1.0 / 240.0,
                                   obstacles: ObstacleSnapshot(displays: [open]))
        let returned = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
        XCTAssertLessThan(returned.crowding, 1)
        XCTAssertFalse(returned.isRetreated)
        XCTAssertEqual(frame.bodies[0].layer, .normal)
    }

    func testManualRetreatRecordsEntryTickAndReturnsOnTheNextCommittedFrame() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 5, asset: asset)], settings: settings)
        let moved = try scene.step(realElapsed: 1.0 / 240.0,
                                   commands: [.setLayer(ids: [5], layer: .front, sticky: false)])
        XCTAssertEqual(moved.bodies[0].layer, .front)
        let retreated = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
        XCTAssertTrue(retreated.isRetreated)
        XCTAssertEqual(retreated.reason, "仅单次移动")
        XCTAssertEqual(retreated.layer, .front)
        XCTAssertFalse(retreated.layerIsExplicit)
        XCTAssertFalse(retreated.isPinned)
        XCTAssertEqual(retreated.enteredTick, 0)
        XCTAssertEqual(retreated.blockerIDs, [])
        XCTAssertEqual(retreated.blockersStillTracked, [])
        XCTAssertEqual(retreated.retreatedSeconds, 0, accuracy: 1e-12)
        XCTAssertEqual(retreated.speedLimitRemaining, 0)
        XCTAssertEqual(retreated.normalLayerEntryRemaining, 0)
        XCTAssertTrue(retreated.releaseSatisfied)
        XCTAssertEqual(retreated.verdict, "返回判据已成立，下一帧应当回普通层；仍停在这里就是缺陷")
        let snapshot = try scene.renderWorldSnapshot()
        XCTAssertEqual(snapshot.tick, 1)
        XCTAssertEqual(snapshot.retreatDiagnostics, [retreated])
        XCTAssertEqual(snapshot.balloons[0].layer, .front)
        XCTAssertFalse(snapshot.balloons[0].layerIsExplicit)

        let returned = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(returned.bodies[0].layer, .normal)
        let after = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
        XCTAssertFalse(after.isRetreated)
        XCTAssertEqual(after.reason, "无")
        XCTAssertEqual(after.enteredTick, -1)
        XCTAssertEqual(after.layer, .normal)
        XCTAssertEqual(after.verdict, "普通层，正常")
        XCTAssertEqual(try scene.renderWorldSnapshot().retreatDiagnostics, [after])
    }

    func testWindowAbsenceClearsBeadsAndReappearanceRebuildsThemInTheSnapshot() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let kept = BoardRect(x: 2, y: 0, width: 0.2, height: 0.2)
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9,
                                                        activationLength: 0.001, bindDuration: 1)
        let scene = try World2FixedScene(
            bodies: [.init(id: 7, asset: asset)], settings: settings,
            obstacles: ObstacleSnapshot(windows: [WindowObstacle(id: 20, frame: kept)]),
            connectionTuning: tuning)
        _ = try scene.step(realElapsed: 0, commands: [
            .connectToWindow(id: 7, windowID: 20, localPoint: Vector2(x: 0.1, y: 0.1))])
        let connected = try scene.renderWorldSnapshot()
        XCTAssertEqual(connected.connections.count, 1)
        XCTAssertEqual(connected.connections[0].windowID, 20)
        XCTAssertTrue(connected.connections[0].isActive)
        XCTAssertEqual(connected.connections[0].points.count, 8)
        XCTAssertEqual(connected.retreatDiagnostics[0].reason, "无")
        XCTAssertEqual(connected.gasSpeciesInUse, [.air])

        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: .empty)
        let absent = try scene.renderWorldSnapshot()
        XCTAssertEqual(absent.connections[0].windowID, 20)
        XCTAssertFalse(absent.connections[0].isActive)
        XCTAssertTrue(absent.connections[0].points.isEmpty)
        XCTAssertEqual(absent.connections[0].endpointB, connected.connections[0].endpointB)
        XCTAssertEqual(absent.retreatDiagnostics[0].reason, "无")
        XCTAssertEqual(absent.retreatDiagnostics[0].isRetreated, false)

        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 20, frame: kept)]))
        let restored = try scene.renderWorldSnapshot()
        XCTAssertEqual(restored.connections[0].windowID, 20)
        XCTAssertTrue(restored.connections[0].isActive)
        XCTAssertEqual(restored.connections[0].points.count, 8)
        XCTAssertEqual(restored.connections[0].endpointB, connected.connections[0].endpointB)
    }

    func testMixedGasSnapshotKeepsTheMinoritySpecies() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.allowOverInflation = true
        settings.singlePuffSmoothingDuration = 0
        settings.singleInflateVolume = 0.0001
        settings.overInflationRecoverySlider = 0
        let scene = try World2FixedScene(bodies: [.init(id: 4, asset: asset)], settings: settings)
        let frame = try scene.step(realElapsed: 1.0 / 240.0,
                                   commands: [.setNextGas(species: .helium),
                                              .inflate(id: 4, mode: .once, cursor: nil)])
        XCTAssertEqual(Set(frame.bodies[0].gasComposition.map(\.speciesID)), ["air", "helium"])
        XCTAssertTrue(frame.bodies[0].gasComposition.allSatisfy { $0.moles > 0 })
        let snapshot = try scene.renderWorldSnapshot()
        XCTAssertEqual(snapshot.gasSpeciesInUse, [.air, .helium])
        XCTAssertEqual(snapshot.balloons[0].totalMoles, frame.bodies[0].totalMoles, accuracy: 1e-10)
        XCTAssertEqual(snapshot.balloons[0].dominantSpecies.rawValue, frame.bodies[0].gasSpeciesID)
        XCTAssertEqual(snapshot.retreatDiagnostics.map(\.id), [4])
    }

    func testRetreatBlockerIdentitySurvivesEarlierRemovalBlockerRemovalAndReturn() throws {
        let asset = try roundAsset()
        let standard = asset.keyframes.standard
        let minX = standard.map(\.x).min()!, maxX = standard.map(\.x).max()!
        let minY = standard.map(\.y).min()!, maxY = standard.map(\.y).max()!
        let cover = BoardRect(x: minX - 1, y: minY - 1, width: maxX - minX + 2, height: maxY - minY + 2)
        let earlier = BoardRect(x: maxX + 3, y: 0, width: 0.2, height: 0.2)
        let other = BoardRect(x: maxX + 5, y: 0, width: 0.2, height: 0.2)
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.retreatFrontEnabled = false
        settings.retreatBehindEnabled = true
        let scene = try World2FixedScene(bodies: [.init(id: 8, asset: asset)], settings: settings)
        func windows(_ ids: [Int], frames: [Int: BoardRect], streaming: Bool) -> ObstacleSnapshot {
            ObstacleSnapshot(windows: ids.map { id in
                WindowObstacle(id: id, frame: frames[id]!, previousFrame: streaming ? frames[id] : nil)
            })
        }
        let frames = [10: earlier, 20: cover, 30: other]
        _ = try scene.step(realElapsed: 1.0 / 240.0, maxSubsteps: 1,
                           obstacles: windows([10, 20, 30], frames: frames, streaming: false))
        var committed: RetreatDiagnostic?
        var last = ""
        for _ in 0..<8 {
            let frame = try scene.step(realElapsed: 1, maxSubsteps: 32,
                                       obstacles: windows([10, 20, 30], frames: frames, streaming: true))
            let diagnostic = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
            last = "t=\(frame.worldTime) reason=\(diagnostic.reason) coverage=\(diagnostic.coverage) layer=\(diagnostic.layer)"
            if diagnostic.isRetreated {
                committed = diagnostic
                break
            }
        }
        let retreated = try XCTUnwrap(committed, "cover retreat did not commit within 8 capped frames; last \(last)")
        XCTAssertEqual(retreated.reason, "遮盖")
        XCTAssertEqual(retreated.blockerIDs, [20])
        XCTAssertEqual(scene.retreatControllerBlockerIndices(for: 8), [1])
        XCTAssertEqual(retreated.blockersStillTracked, [20])
        XCTAssertGreaterThan(retreated.blockerOverlap, 0.2)
        XCTAssertEqual(try scene.renderWorldSnapshot().retreatDiagnostics, [retreated])
        let enteredTick = retreated.enteredTick

        _ = try scene.step(realElapsed: 1.0 / 240.0,
                           obstacles: windows([20, 30], frames: frames, streaming: true))
        let shifted = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
        XCTAssertEqual(shifted.blockerIDs, [20])
        XCTAssertEqual(scene.retreatControllerBlockerIndices(for: 8), [0])
        XCTAssertEqual(shifted.blockersStillTracked, [20])
        XCTAssertGreaterThan(shifted.blockerOverlap, 0.2)
        XCTAssertEqual(shifted.enteredTick, enteredTick)
        XCTAssertFalse(shifted.blockerIDs.contains(30))
        XCTAssertEqual(try scene.renderWorldSnapshot().retreatDiagnostics, [shifted])

        _ = try scene.step(realElapsed: 1.0 / 240.0,
                           obstacles: windows([30], frames: frames, streaming: true))
        let absent = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
        XCTAssertTrue(absent.isRetreated)
        XCTAssertEqual(absent.blockerIDs, [20])
        XCTAssertEqual(scene.retreatControllerBlockerIndices(for: 8), [])
        XCTAssertEqual(absent.blockersStillTracked, [])
        XCTAssertEqual(absent.blockerOverlap, 0, accuracy: 1e-12)
        XCTAssertEqual(absent.enteredTick, enteredTick)
        XCTAssertFalse(absent.releaseSatisfied)
        XCTAssertEqual(try scene.renderWorldSnapshot().retreatDiagnostics, [absent])

        _ = try scene.step(realElapsed: 1.0 / 240.0,
                           obstacles: windows([30, 20], frames: frames, streaming: true))
        let returned = try XCTUnwrap(scene.renderRetreatDiagnostics().first)
        XCTAssertEqual(returned.blockerIDs, [20])
        XCTAssertEqual(scene.retreatControllerBlockerIndices(for: 8), [1])
        XCTAssertEqual(returned.blockersStillTracked, [20])
        XCTAssertGreaterThan(returned.blockerOverlap, 0.2)
        XCTAssertEqual(returned.enteredTick, enteredTick)
        XCTAssertFalse(returned.blockerIDs.contains(30))
        XCTAssertEqual(try scene.renderWorldSnapshot().retreatDiagnostics, [returned])
    }

    private func roundAsset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh"))
        return try BalloonMeshAsset.load(data)
    }
}
