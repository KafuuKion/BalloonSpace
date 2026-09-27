import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class ProductAssetBridgeTests: XCTestCase {
    private func roundAsset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh"))
        return try BalloonMeshAsset.load(data)
    }

    func testProductRoundAssetConstructsPackagedWorld() throws {
        let asset = try roundAsset()
        let probe = try World2ProductProbe(asset: asset, settings: PhysicsSettings())
        let initial = probe.snapshot()
        XCTAssertEqual(initial.boundaryLoops, asset.loops)
        XCTAssertEqual(initial.boundaryPositions, asset.keyframes.standard)
        XCTAssertEqual(initial.balloonID, 1)
        XCTAssertGreaterThan(initial.gas.totalMoles, 0)
        XCTAssertEqual(initial.gas.fillRatio, 1, accuracy: 1e-10)
        XCTAssertTrue(initial.gas.pressureDeltaPa.isFinite)
        XCTAssertEqual(initial.gas.dominantSpecies, .air)
        XCTAssertTrue(initial.nozzle.isTied)
        XCTAssertGreaterThan(initial.nozzle.lipWidth, 0)
        let sample = try probe.step(dt: 1.0 / 240.0)
        XCTAssertEqual(sample.boundaryVertexCount, asset.vertexCount)
        XCTAssertEqual(sample.materialParticleCount, asset.vertexCount + asset.interior.interiorPoints.count)
        XCTAssertEqual(sample.worldTime, 1.0 / 240.0, accuracy: 1e-12)
        XCTAssertEqual(sample.boundaryPositions.count, asset.vertexCount)
    }

    func testPauseResumeAndCommandBatchRejectionAreAtomic() throws {
        let probe = try World2ProductProbe(asset: roundAsset(), settings: PhysicsSettings())
        let initial = probe.snapshot()
        XCTAssertThrowsError(try probe.applyCommands([.pause, .addBalloon(shape: .round, color: .ice, count: 1)]))
        XCTAssertEqual(probe.snapshot(), initial)

        var rotationOnly = PhysicsSettings()
        rotationOnly.handRotationOptions = HandRotationOptions(allowRotationWhileMoving: false,
                                                               allowSpinWhileGrabbed: false)
        try probe.applyCommands([.applySettings(rotationOnly), .pause])
        XCTAssertTrue(probe.snapshot().isPaused)
        XCTAssertEqual(try probe.step(), probe.snapshot())
        var unsupported = rotationOnly
        unsupported.gravity += 1
        XCTAssertThrowsError(try probe.applyCommands([.resume, .applySettings(unsupported)]))
        XCTAssertTrue(probe.snapshot().isPaused)
        try probe.applyCommands([.resume])
        XCTAssertFalse(probe.snapshot().isPaused)
        XCTAssertGreaterThan(try probe.step().worldTime, initial.worldTime)
    }

    func testStaticWindowMapsAndDynamicObstacleIsRejected() throws {
        let asset = try roundAsset()
        let frame = BoardRect(x: 1, y: 1, width: 0.2, height: 0.15)
        let window = WindowObstacle(id: 42, frame: frame, layer: .normal, cornerRadius: 0.01)
        let probe = try World2ProductProbe(asset: asset, settings: PhysicsSettings(),
                                           obstacles: ObstacleSnapshot(windows: [window]))
        let mapped = try XCTUnwrap(probe.snapshot().staticWindows.first)
        XCTAssertEqual(mapped.id, 42)
        XCTAssertEqual(mapped.frame.minX, frame.minX, accuracy: 1e-12)
        XCTAssertEqual(mapped.frame.maxX, frame.maxX, accuracy: 1e-12)
        XCTAssertEqual(mapped.frame.minY, frame.minY, accuracy: 1e-12)
        XCTAssertEqual(mapped.frame.maxY, frame.maxY, accuracy: 1e-12)
        XCTAssertEqual(mapped.layer, .normal)
        XCTAssertEqual(mapped.cornerRadius, 0.01)
        XCTAssertEqual(try probe.step().staticWindows, [mapped])

        var moving = window
        moving.previousFrame = frame
        XCTAssertThrowsError(try World2ProductProbe(asset: asset, settings: PhysicsSettings(),
                                                     obstacles: ObstacleSnapshot(windows: [moving])))
        XCTAssertThrowsError(try World2ProductProbe(asset: asset, settings: PhysicsSettings(),
                                                     obstacles: ObstacleSnapshot(displays: [DisplayRegion(id: 0, frame: frame)])))
    }

    func testSingleBodyGasCommandsAndSnapshotReadCommittedGas() throws {
        let probe = try World2ProductProbe(asset: roundAsset(), settings: PhysicsSettings(), balloonID: 7)
        let initial = probe.snapshot()
        try probe.applyCommands([.inflate(id: 7, mode: .once, cursor: nil)])
        XCTAssertEqual(probe.snapshot().gas.totalMoles, initial.gas.totalMoles)
        let inflated = try probe.step()
        XCTAssertGreaterThan(inflated.gas.totalMoles, initial.gas.totalMoles)
        XCTAssertGreaterThan(inflated.gas.fillRatio, initial.gas.fillRatio)
        XCTAssertTrue(inflated.gas.pressureDeltaPa.isFinite)

        try probe.applyCommands([.inflate(id: 7, mode: .deflateOnce, cursor: nil)])
        let deflated = try probe.step()
        XCTAssertLessThan(deflated.gas.totalMoles, inflated.gas.totalMoles)
        try probe.applyCommands([.autoInflate(id: 7, on: true)])
        XCTAssertTrue(probe.snapshot().gas.isAutoInflating)
        try probe.applyCommands([.autoInflate(id: 7, on: false), .openNozzle(id: 7)])
        XCTAssertFalse(probe.snapshot().gas.isAutoInflating)
        XCTAssertFalse(probe.snapshot().nozzle.isTied)
        try probe.applyCommands([.tieNozzle(id: 7)])
        XCTAssertTrue(probe.snapshot().gas.isTied)
    }

    func testRejectedGasBatchLeavesNoScheduledInflation() throws {
        let asset = try roundAsset()
        let probe = try World2ProductProbe(asset: asset, settings: PhysicsSettings())
        let control = try World2ProductProbe(asset: asset, settings: PhysicsSettings())
        XCTAssertThrowsError(try probe.applyCommands([.inflate(id: 1, mode: .once, cursor: nil),
                                                       .inflate(id: 99, mode: .once, cursor: nil)]))
        XCTAssertThrowsError(try probe.applyCommands([.inflate(id: 1, mode: .once, cursor: Vector2(x: 0, y: 0))]))
        XCTAssertEqual(try probe.step(), try control.step())

        var unsupported = PhysicsSettings()
        unsupported.softness = 40
        XCTAssertThrowsError(try World2ProductProbe(asset: asset, settings: unsupported))
        XCTAssertThrowsError(try probe.applyCommands([.setGas(id: 1, species: .helium)]))
    }

    func testGasTargetRampsChangeCommittedMoles() throws {
        let probe = try World2ProductProbe(asset: roundAsset(), settings: PhysicsSettings())
        let initial = probe.snapshot().gas.totalMoles
        try probe.applyCommands([.inflate(id: 1, mode: .toMax, cursor: nil)])
        let towardMax = try probe.step().gas.totalMoles
        XCTAssertGreaterThan(towardMax, initial)
        try probe.applyCommands([.inflate(id: 1, mode: .toStandard, cursor: nil)])
        let towardStandard = try probe.step().gas.totalMoles
        XCTAssertLessThan(towardStandard, towardMax)
        try probe.applyCommands([.inflate(id: 1, mode: .toEmpty, cursor: nil)])
        let towardEmpty = try probe.step().gas.totalMoles
        XCTAssertLessThan(towardEmpty, towardStandard)
    }

    func testOverloadSettingAndAlarmEdgesAreIndependentAndAtomic() throws {
        let probe = try World2ProductProbe(asset: roundAsset(), settings: PhysicsSettings())
        XCTAssertFalse(probe.snapshot().reduceSolverIterationsWhenOverloaded)
        XCTAssertFalse(probe.snapshot().isOverloaded)
        try probe.applyCommands([.setOverloaded(true)])
        XCTAssertFalse(probe.snapshot().reduceSolverIterationsWhenOverloaded)
        XCTAssertTrue(probe.snapshot().isOverloaded)

        var enabled = PhysicsSettings()
        enabled.reduceSolverIterationsWhenOverloaded = true
        try probe.applyCommands([.applySettings(enabled)])
        XCTAssertTrue(probe.snapshot().reduceSolverIterationsWhenOverloaded)
        XCTAssertTrue(probe.snapshot().isOverloaded)
        let accepted = probe.snapshot()
        XCTAssertThrowsError(try probe.applyCommands([.setOverloaded(false), .addBalloon(shape: .round, color: .ice, count: 1)]))
        XCTAssertEqual(probe.snapshot(), accepted)

        try probe.applyCommands([.setOverloaded(false)])
        XCTAssertTrue(probe.snapshot().reduceSolverIterationsWhenOverloaded)
        XCTAssertFalse(probe.snapshot().isOverloaded)
        try probe.applyCommands([.applySettings(PhysicsSettings())])
        XCTAssertFalse(probe.snapshot().reduceSolverIterationsWhenOverloaded)
    }
}
