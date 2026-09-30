import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class FixedSceneFrameTests: XCTestCase {
    func testLegacyFrameDisplacementMetadataUpdatesWithoutChangingWorldFrames() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let baseline = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        let changed = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        for value in [0.001, 0.025, 0.15, 1.0] {
            var metadata = settings
            metadata.maxFrameDisplacement = value
            let expected = try baseline.step(realElapsed: 1.0 / 240.0, commands: [.applySettings(settings)])
            let actual = try changed.step(realElapsed: 1.0 / 240.0, commands: [.applySettings(metadata)])
            XCTAssertEqual(actual, expected)
            XCTAssertEqual(changed.settings.maxFrameDisplacement, value)
            let persisted = try JSONDecoder().decode(PhysicsSettings.self, from: JSONEncoder().encode(changed.settings))
            XCTAssertEqual(persisted.maxFrameDisplacement, value)
        }
        let before = changed.snapshot()
        let retained = changed.settings
        for invalid in [Double.nan, Double.infinity, -Double.infinity, -0.001, 0, 0.0005, 1.01] {
            var metadata = settings
            metadata.maxFrameDisplacement = invalid
            XCTAssertThrowsError(try changed.step(realElapsed: 0, commands: [.openNozzle(id: 1), .applySettings(metadata)]))
            XCTAssertEqual(changed.snapshot(), before)
            XCTAssertEqual(changed.settings, retained)
        }
    }

    func testNeckPreferencesKeepBirthDefaultAcrossSettingsRestoreAndResizeWithoutPhysicalMapping() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.shapeNeckSoftnessDefault = ["round": 23]
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        let before = scene.snapshot().bodies[0]
        let beforeRender = try scene.renderSnapshotBalloons()[0]
        var changed = settings
        changed.shapeNeckSoftnessDefault["round"] = 88
        _ = try scene.step(realElapsed: 0, commands: [.applySettings(changed), .setNeckSoftnessOverride(id: 1, value: 28)])
        let modified = try scene.renderSnapshotBalloons()[0]
        XCTAssertEqual(modified.neckSoftnessDefault, 23)
        XCTAssertEqual(modified.neckSoftnessOverride, 28)
        XCTAssertEqual(modified.vertices, beforeRender.vertices)
        XCTAssertEqual(modified.fillRatio, beforeRender.fillRatio)
        XCTAssertEqual(scene.snapshot().bodies[0], before)
        _ = try scene.step(realElapsed: 0, commands: [.setNeckSoftnessOverride(id: 1, value: nil),
                                                     .addBalloon(shape: .round, color: .ice, count: 1)])
        let born = try scene.renderSnapshotBalloons()
        XCTAssertEqual(born.map(\.neckSoftnessDefault), [23, 88])
        XCTAssertNil(born[0].neckSoftnessOverride)
        _ = try scene.step(realElapsed: 0, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 2, y: 0),
                            fill: 1, species: .air, tied: true, autoInflating: false, layer: .normal,
                            neckSoftnessOverride: 17, neckSoftnessDefault: 41),
            .setSizeMultiplier(id: 1, value: 1.5)
        ])
        let restored = try scene.renderSnapshotBalloons()
        XCTAssertEqual(restored.map(\.neckSoftnessDefault), [23, 88, 41])
        XCTAssertEqual(restored[2].neckSoftnessOverride, 17)
        XCTAssertEqual(restored[0].sizeMultiplier, 1.5)
        XCTAssertNil(restored[0].neckSoftnessOverride)
        _ = try scene.step(realElapsed: 0, commands: [.setSizeMultiplier(id: 3, value: 1.25)])
        let resizedRestore = try scene.renderSnapshotBalloons()[2]
        XCTAssertEqual(resizedRestore.neckSoftnessDefault, 41)
        XCTAssertEqual(resizedRestore.neckSoftnessOverride, 17)
        let snapshot = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .setNeckSoftnessOverride(id: 1, value: 10), .setNeckSoftnessOverride(id: 2, value: .nan)
        ]))
        XCTAssertEqual(scene.snapshot(), snapshot)
        XCTAssertNil(try scene.renderSnapshotBalloons()[0].neckSoftnessOverride)
    }

    func testFiniteCursorInputsMatchUniformInflationFramesExactly() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.allowOverInflation = true
        settings.overInflationRecoverySlider = 0
        settings.singleInflateVolume = 0.00001
        settings.singleDeflateVolume = 0.00001
        settings.autoInflateRate = 0.00001
        let nozzle = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        let cursor = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        let point = Vector2(x: 0.3, y: -0.2)
        let modes: [InflateMode] = [.once, .deflateOnce, .toStandard, .toMax, .toEmpty]
        for mode in modes {
            XCTAssertEqual(try nozzle.step(realElapsed: 1.0 / 240.0, commands: [.inflate(id: 1, mode: mode, cursor: nil)]),
                           try cursor.step(realElapsed: 1.0 / 240.0, commands: [.inflate(id: 1, mode: mode, cursor: point)]))
        }
        for deflate in [false, true] {
            XCTAssertEqual(try nozzle.step(realElapsed: 1.0 / 240.0, commands: [.inflateHoldBegin(id: 1, deflate: deflate, cursor: nil)]),
                           try cursor.step(realElapsed: 1.0 / 240.0, commands: [.inflateHoldBegin(id: 1, deflate: deflate, cursor: point)]))
            XCTAssertEqual(try nozzle.step(realElapsed: 1.0 / 240.0, commands: [.inflateHoldEnd]),
                           try cursor.step(realElapsed: 1.0 / 240.0, commands: [.inflateHoldEnd]))
        }
        let before = cursor.snapshot()
        XCTAssertThrowsError(try cursor.step(realElapsed: 0, commands: [.openNozzle(id: 1), .inflate(id: 1, mode: .once, cursor: Vector2(x: .nan, y: 0))]))
        XCTAssertThrowsError(try cursor.step(realElapsed: 0, commands: [.inflateHoldBegin(id: 1, deflate: false, cursor: Vector2(x: 0, y: .infinity))]))
        XCTAssertEqual(cursor.snapshot(), before)
    }

    func testN4FrameDiagnosticsUseCommittedStepAndDefaultToZeroWithoutAWorldStep() throws {
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: roundAsset())], settings: settings)

        let snapshot = scene.snapshot()
        XCTAssertEqual(snapshot.splitCount, 0)
        XCTAssertEqual(snapshot.extraF1Segments, 0)
        XCTAssertEqual(snapshot.seedDeferralRetries, 0)
        XCTAssertEqual(snapshot.frozenIslandCount, 0)
        XCTAssertEqual(snapshot.recoveryCount, 0)
        XCTAssertEqual(snapshot.windowAdmittedToDeferredTransitions, 0)

        let frame = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(frame.substeps, 1)
        XCTAssertGreaterThan(frame.committedSegments, 0)
        XCTAssertEqual(frame.splitCount, 0)
        XCTAssertEqual(frame.extraF1Segments, 0)
        XCTAssertEqual(frame.seedDeferralRetries, 0)
        XCTAssertEqual(frame.frozenIslandCount, 0)
        XCTAssertEqual(frame.recoveryCount, 0)
        XCTAssertEqual(frame.windowAdmittedToDeferredTransitions, 0)

        let paused = try scene.step(realElapsed: 1.0 / 240.0, commands: [.pause])
        XCTAssertEqual(paused.substeps, 0)
        XCTAssertEqual(paused.splitCount, 0)
        XCTAssertEqual(paused.extraF1Segments, 0)
        XCTAssertEqual(paused.seedDeferralRetries, 0)
        XCTAssertEqual(paused.frozenIslandCount, 0)
        XCTAssertEqual(paused.recoveryCount, 0)
        XCTAssertEqual(paused.windowAdmittedToDeferredTransitions, 0)
    }

    func testEnvironmentPressureMediumAndGravityUseTheWorldTransition() throws {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.singlePuffSmoothingDuration = 0
        let airDensity = try World2ProductProbe.makeGasSettings(settings).ambientDensity
        settings.ambientMedium = .helium
        let heliumDensity = try World2ProductProbe.makeGasSettings(settings).ambientDensity
        XCTAssertLessThan(heliumDensity, airDensity)
        settings.ambientMedium = .liquidWater
        XCTAssertGreaterThan(try World2ProductProbe.makeGasSettings(settings).ambientDensity, airDensity)

        settings.ambientMedium = .air
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: roundAsset())], settings: settings)
        let before = scene.snapshot().bodies[0]
        let beforePressure = try scene.renderSnapshotBalloons()[0].pressureDeltaPa
        var changed = settings
        changed.ambientPressure *= 1.1
        changed.ambientMedium = .helium
        changed.gravity = 1.23
        let scheduled = try scene.step(realElapsed: 0, commands: [.applySettings(changed)]).bodies[0]
        XCTAssertEqual(scheduled.standardMoles, before.standardMoles, accuracy: 1e-12)
        let firstPiece = try scene.step(realElapsed: 1.0 / 240.0).bodies[0]
        XCTAssertEqual(firstPiece.standardMoles, before.standardMoles, accuracy: 1e-12)
        XCTAssertNotEqual(try scene.renderSnapshotBalloons()[0].pressureDeltaPa, beforePressure)
        var gasOnly = changed
        gasOnly.singleInflateVolume *= 2
        XCTAssertNoThrow(try scene.step(realElapsed: 0, commands: [.applySettings(gasOnly)]))
    }

    func testRuntimeGravityAndGasSettingsReachTheCommittedWorld() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.singlePuffSmoothingDuration = 0
        settings.overInflationRecoverySlider = 0
        let baseline = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        let changed = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        let initialMoles = baseline.snapshot().bodies[0].totalMoles
        _ = try baseline.step(realElapsed: 0, commands: [.inflate(id: 1, mode: .once, cursor: nil)])
        let standard = try baseline.step(realElapsed: 1.0 / 240.0)

        var update = settings
        update.gravity = 1.23
        update.maxBalloonCount += 1
        update.singleInflateVolume *= 2
        _ = try changed.step(realElapsed: 0, commands: [.applySettings(update),
                                                       .inflate(id: 1, mode: .once, cursor: nil)])
        let after = try changed.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(after.bodies[0].totalMoles - initialMoles,
                       2 * (standard.bodies[0].totalMoles - initialMoles), accuracy: 1e-10)

        var unsupported = update
        unsupported.softness = 55
        let before = changed.snapshot()
        XCTAssertNoThrow(try changed.step(realElapsed: 0, commands: [.applySettings(unsupported)]))
        XCTAssertEqual(changed.snapshot().bodies[0].totalMoles, before.bodies[0].totalMoles)
    }

    func testGlobalSoftnessAppliesToExistingAndNewWorld2Bodies() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.singlePuffSmoothingDuration = 0
        settings.singleInflateVolume = 0.0001
        settings.overInflationRecoverySlider = 0

        func inflateAndAdvance(_ scene: World2FixedScene, id: BalloonID = 1) throws -> [SIMD2<Float>] {
            _ = try scene.step(realElapsed: 0, commands: [
                .inflate(id: id, mode: .once, cursor: nil),
                .inflate(id: id, mode: .once, cursor: nil),
                .inflate(id: id, mode: .once, cursor: nil),
                .inflate(id: id, mode: .once, cursor: nil)
            ])
            _ = try scene.step(realElapsed: 0.25)
            return try XCTUnwrap(scene.renderSnapshotBalloons().first { $0.id == id }).vertices
        }

        let newBody = try World2FixedScene(bodies: [], settings: settings, assets: [asset])
        _ = try newBody.step(realElapsed: 0.25)
        var frozenDefault = settings
        frozenDefault.softness = 0
        _ = try newBody.step(realElapsed: 0.25, commands: [.applySettings(frozenDefault),
                                                         .addBalloon(shape: .round, color: .ice, count: 1)])
        _ = try newBody.step(realElapsed: 0.25)
        let born = try XCTUnwrap(newBody.renderSnapshotBalloons().first)
        let newbornShape = born.vertices
        let newbornAfterInflation = try inflateAndAdvance(newBody)
        let newbornMotion = zip(newbornShape, newbornAfterInflation)
            .map { hypot(Double($0.x - $1.x), Double($0.y - $1.y)) }.max() ?? 0
        XCTAssertLessThan(newbornMotion, 0.0011, "a body born at global softness zero must retain its birth form")

        var ordinarySettings = settings
        ordinarySettings.softness = 50
        let existing = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: ordinarySettings)
        _ = try existing.step(realElapsed: 0.25)
        var soften = ordinarySettings
        soften.softness = 0
        _ = try existing.step(realElapsed: 0.5, commands: [.applySettings(soften)])
        let frozenExistingShape = try existing.renderSnapshotBalloons()[0].vertices
        let afterExistingInflation = try inflateAndAdvance(existing)
        let existingMotion = zip(frozenExistingShape, afterExistingInflation)
            .map { hypot(Double($0.x - $1.x), Double($0.y - $1.y)) }.max() ?? 0
        XCTAssertLessThan(existingMotion, 0.0011, "runtime global softness zero must freeze the current form")

        let restoredGas = World2FixedScene.InitialBody.RestoredGas(
            fillRatio: 1, components: [.init(speciesID: "air", moleFraction: 1)], tied: true,
            autoInflating: false, autoInflateSpeciesID: "air", birthScale: 1, sizeMultiplier: 1)
        let restored = try World2FixedScene(
            bodies: [.init(id: 2, asset: asset, offset: Vector2(x: 2, y: 0), restoredGas: restoredGas)],
            settings: frozenDefault)
        _ = try restored.step(realElapsed: 0.5)
        let restoredInitial = try XCTUnwrap(restored.renderSnapshotBalloons().first).vertices
        let restoredAfterInflation = try inflateAndAdvance(restored, id: 2)
        let restoredMotion = zip(restoredInitial, restoredAfterInflation)
            .map { hypot(Double($0.x - $1.x), Double($0.y - $1.y)) }.max() ?? 0
        XCTAssertLessThan(restoredMotion, 0.0011, "an archive-restored body must inherit current global softness")

        let ordinary = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: ordinarySettings)
        _ = try ordinary.step(realElapsed: 0.25)
        let ordinaryInitial = try ordinary.renderSnapshotBalloons()[0].vertices
        let ordinaryAfterInflation = try inflateAndAdvance(ordinary)
        let ordinaryMotion = zip(ordinaryInitial, ordinaryAfterInflation)
            .map { hypot(Double($0.x - $1.x), Double($0.y - $1.y)) }.max() ?? 0
        XCTAssertGreaterThan(ordinaryMotion, 1e-5, "the 50-softness control must remain deformable")
    }

    func testExperimentalIslandCommitOptInAdvancesARealRoundWhileDefaultRemainsOff() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let baseline = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        let candidate = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings,
                                             automaticSeedDeferralEnabled: true)
        let baselineFrame = try baseline.step(realElapsed: 1.0 / 240.0)
        let candidateFrame = try candidate.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(candidateFrame.bodies.count, 1)
        XCTAssertTrue(baselineFrame.boundedCommits.isEmpty)
        XCTAssertTrue(candidateFrame.boundedCommits.isEmpty)
        XCTAssertEqual(candidateFrame.bodies[0].massCentroid, baselineFrame.bodies[0].massCentroid)
        XCTAssertEqual(try candidate.renderSnapshotBalloons()[0].vertices,
                       try baseline.renderSnapshotBalloons()[0].vertices)
    }

    func testExperimentalIslandCommitKeepsRealRoundSnapshotReadableDuringWindowIngress() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let outline = asset.keyframes.standard.prefix(asset.vertexCount)
        let right = try XCTUnwrap(outline.map(\.x).max())
        let bottom = try XCTUnwrap(outline.map(\.y).min()) - 0.02
        let top = try XCTUnwrap(outline.map(\.y).max()) + 0.02
        let initialWindow = BoardRect(x: right + 0.002, y: bottom, width: 0.04, height: top - bottom)
        let scene = try World2FixedScene(
            bodies: [.init(id: 73, asset: asset)], settings: settings,
            obstacles: ObstacleSnapshot(windows: [WindowObstacle(id: 20, frame: initialWindow)]),
            automaticSeedDeferralEnabled: true)
        let initialCenterX = scene.snapshot().bodies[0].massCentroid.x
        var previous = initialWindow
        var contactFrames = 0
        var retreatFrames = 0
        var largestDisplacement = 0.0
        for frameIndex in 1...12 {
            let current = BoardRect(x: initialWindow.minX - Double(frameIndex) * 0.0015,
                                    y: bottom, width: initialWindow.width, height: initialWindow.height)
            let frame = try scene.step(realElapsed: 1.0 / 240.0,
                                       obstacles: ObstacleSnapshot(windows: [
                                        WindowObstacle(id: 20, frame: current, previousFrame: previous)]))
            let snapshot = try scene.renderWorldSnapshot()
            XCTAssertEqual(frame.worldTime, Double(frameIndex) / 240, accuracy: 1e-12)
            XCTAssertEqual(frame.substeps, 1)
            XCTAssertGreaterThanOrEqual(frame.committedSegments, 1)
            XCTAssertEqual(snapshot.tick, frame.tick)
            XCTAssertEqual(snapshot.balloons.map(\.id), [73])
            XCTAssertTrue(snapshot.balloons[0].vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            XCTAssertEqual(snapshot.retreatDiagnostics.count, 1)
            XCTAssertTrue(frame.boundedCommits.allSatisfy {
                $0.finalCorrection.isFinite && $0.positiveEnergyResidual.isFinite && $0.energyAllowance.isFinite
            })
            if snapshot.balloons[0].contactNormals.contains(where: { $0.windowID == 20 }) {
                contactFrames += 1
            }
            if snapshot.retreatDiagnostics[0].isRetreated { retreatFrames += 1 }
            largestDisplacement = max(largestDisplacement,
                                      abs(frame.bodies[0].massCentroid.x - initialCenterX))
            previous = current
        }
        print("N4 round window ingress: contactFrames=\(contactFrames) retreatFrames=\(retreatFrames) largestCentroidDisplacement=\(largestDisplacement)")
        XCTAssertGreaterThan(contactFrames + retreatFrames, 0)
        XCTAssertGreaterThan(largestDisplacement, 0.0001)
    }

    func testExperimentalIslandCommitKeepsSqueezedRealRoundSnapshotReadable() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let outline = asset.keyframes.standard.prefix(asset.vertexCount)
        let left = try XCTUnwrap(outline.map(\.x).min())
        let right = try XCTUnwrap(outline.map(\.x).max())
        let bottom = try XCTUnwrap(outline.map(\.y).min()) - 0.02
        let top = try XCTUnwrap(outline.map(\.y).max()) + 0.02
        let initialLeft = BoardRect(x: left - 0.042, y: bottom, width: 0.04, height: top - bottom)
        let initialRight = BoardRect(x: right + 0.002, y: bottom, width: 0.04, height: top - bottom)
        let scene = try World2FixedScene(bodies: [.init(id: 73, asset: asset)], settings: settings,
                                         obstacles: ObstacleSnapshot(windows: [
                                            WindowObstacle(id: 10, frame: initialLeft),
                                            WindowObstacle(id: 20, frame: initialRight)]),
                                         automaticSeedDeferralEnabled: true)
        var previousLeft = initialLeft
        var previousRight = initialRight
        var bothContactFrames = 0
        var largestSegmentCount = 0
        for frameIndex in 1...16 {
            let shift = Double(frameIndex) * 0.0015
            let currentLeft = BoardRect(x: initialLeft.minX + shift, y: bottom,
                                        width: initialLeft.width, height: initialLeft.height)
            let currentRight = BoardRect(x: initialRight.minX - shift, y: bottom,
                                         width: initialRight.width, height: initialRight.height)
            let before = scene.snapshot()
            let frame: World2FixedScene.Frame
            do {
                frame = try scene.step(realElapsed: 1.0 / 240.0,
                                       obstacles: ObstacleSnapshot(windows: [
                                        WindowObstacle(id: 10, frame: currentLeft, previousFrame: previousLeft),
                                        WindowObstacle(id: 20, frame: currentRight, previousFrame: previousRight)]))
            } catch {
                XCTAssertEqual(scene.snapshot(), before, "A failed squeezed frame must not publish any trial state")
                XCTFail("Real round failed at squeezed frame \(frameIndex): \(error)")
                return
            }
            let snapshot = try scene.renderWorldSnapshot()
            XCTAssertEqual(snapshot.tick, frame.tick)
            XCTAssertEqual(frame.worldTime, Double(frameIndex) / 240, accuracy: 1e-12)
            XCTAssertTrue(snapshot.balloons[0].vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            let contacts = Set(snapshot.balloons[0].contactNormals.compactMap(\.windowID))
            if contacts.contains(10) && contacts.contains(20) { bothContactFrames += 1 }
            largestSegmentCount = max(largestSegmentCount, frame.committedSegments)
            previousLeft = currentLeft
            previousRight = currentRight
        }
        print("N4 round two-window squeeze: bothContactFrames=\(bothContactFrames) largestSegmentCount=\(largestSegmentCount)")
        XCTAssertGreaterThan(bothContactFrames, 0)
    }

    func testRestoreCommandPreservesLegacyGasSizeAndNextGasSelection() throws {
        let asset = try roundAsset()
        let scene = try World2FixedScene(bodies: [], settings: PhysicsSettings(), assets: [asset])
        let point = Vector2(x: 0.25, y: 0.35)
        let frame = try scene.step(realElapsed: 0, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: point, fill: 0.75,
                            species: .helium, tied: false, autoInflating: true, layer: .normal,
                            sizeScale: 1.4, sizeMultiplier: 1.4),
            .addBalloon(shape: .round, color: .ice, count: 1)
        ])
        XCTAssertEqual(frame.bodies.count, 2)
        XCTAssertEqual(frame.bodies[0].gasSpeciesID, GasSpecies.helium.rawValue)
        XCTAssertEqual(frame.bodies[0].totalMoles / frame.bodies[0].standardMoles, 0.75, accuracy: 1e-10)
        XCTAssertEqual(frame.bodies[0].massCentroid.x, point.x, accuracy: 0.05)
        XCTAssertEqual(frame.bodies[0].massCentroid.y, point.y, accuracy: 0.05)
        XCTAssertFalse(frame.bodies[0].isNozzleTied)
        XCTAssertTrue(frame.bodies[0].isAutoInflating)
        XCTAssertEqual(frame.bodies[0].autoInflateSpeciesID, GasSpecies.helium.rawValue)
        XCTAssertEqual(frame.bodies[0].sizeScale, 1.4, accuracy: 1e-12)
        XCTAssertEqual(frame.bodies[0].sizeMultiplier, 1.4, accuracy: 1e-12)
        XCTAssertEqual(frame.bodies[1].gasSpeciesID, GasSpecies.air.rawValue)
        XCTAssertEqual(frame.nextGasSpeciesID, GasSpecies.air.rawValue)
    }

    private func roundAsset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh"))
        return try BalloonMeshAsset.load(data)
    }

    private func assertSameFrame(_ actual: BoardRect, _ expected: BoardRect,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1e-12, file: file, line: line)
        XCTAssertEqual(actual.maxX, expected.maxX, accuracy: 1e-12, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 1e-12, file: file, line: line)
        XCTAssertEqual(actual.maxY, expected.maxY, accuracy: 1e-12, file: file, line: line)
    }

    func testRenderSnapshotReadsPhysicalStretchRegionNozzleGasAndLayer() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings)
        let initial = try XCTUnwrap(scene.renderSnapshotBalloons().first)
        XCTAssertEqual(initial.vertices.count, asset.vertexCount)
        XCTAssertEqual(initial.lambdaPerVertex.count, asset.vertexCount)
        XCTAssertEqual(initial.regionShape.count, asset.chambers.count + asset.throats.count)
        let last = asset.vertexCount - 1
        let firstEdge = hypot(Double(initial.vertices[0].x - initial.vertices[last].x),
                              Double(initial.vertices[0].y - initial.vertices[last].y)) / asset.unstretchedEdgeLength[last]
        let secondEdge = hypot(Double(initial.vertices[1].x - initial.vertices[0].x),
                               Double(initial.vertices[1].y - initial.vertices[0].y)) / asset.unstretchedEdgeLength[0]
        XCTAssertEqual(Double(initial.lambdaPerVertex[0]), min((firstEdge + secondEdge) * 0.5, asset.lambdaMax), accuracy: 1e-5)
        let chamber = asset.chambers[0]
        var twiceArea = 0.0
        for edge in chamber.vertexIDs.indices {
            let a = initial.vertices[chamber.vertexIDs[edge]]
            let b = initial.vertices[chamber.vertexIDs[(edge + 1) % chamber.vertexIDs.count]]
            twiceArea += Double(a.x * b.y - a.y * b.x)
        }
        let table = try XCTUnwrap(asset.areaTables.first { $0.regionName == chamber.name })
        XCTAssertEqual(Double(initial.regionShape[0]), table.shapeParameter(forArea: abs(twiceArea) * 0.5), accuracy: 1e-5)
        let lips = asset.nozzle.lips
        let lipWidth = hypot(Double(initial.vertices[lips[0]].x - initial.vertices[lips[1]].x),
                             Double(initial.vertices[lips[0]].y - initial.vertices[lips[1]].y))
        XCTAssertEqual(Double(initial.nozzle.lipWidth), lipWidth, accuracy: 1e-6)
        XCTAssertEqual(hypot(Double(initial.nozzle.axis.x), Double(initial.nozzle.axis.y)), 1, accuracy: 1e-6)
        XCTAssertEqual(initial.dominantSpecies, .air)
        XCTAssertTrue(initial.pressureDeltaPa.isFinite)

        _ = try scene.step(realElapsed: 0, commands: [.setLayer(ids: [7], layer: .behind),
                                                     .setSizeMultiplier(id: 7, value: 2),
                                                     .setGas(id: 7, species: .helium)])
        let beforePiece = try XCTUnwrap(scene.renderSnapshotBalloons().first)
        XCTAssertEqual(beforePiece.layer, .normal)
        XCTAssertFalse(beforePiece.layerIsExplicit)
        _ = try scene.step(realElapsed: 1.0 / 240.0)
        let changed = try XCTUnwrap(scene.renderSnapshotBalloons().first)
        XCTAssertEqual(changed.layer, .behind)
        XCTAssertTrue(changed.layerIsExplicit)
        XCTAssertEqual(changed.dominantSpecies, .helium)
        XCTAssertEqual(changed.sizeMultiplier, 2)
        let changedLipWidth = hypot(Double(changed.vertices[lips[0]].x - changed.vertices[lips[1]].x),
                                    Double(changed.vertices[lips[0]].y - changed.vertices[lips[1]].y))
        XCTAssertEqual(Double(changed.nozzle.lipWidth), changedLipWidth, accuracy: 1e-6)
        XCTAssertGreaterThan(changedLipWidth, lipWidth * 1.5)
        let changedFirstEdge = hypot(Double(changed.vertices[0].x - changed.vertices[last].x),
                                     Double(changed.vertices[0].y - changed.vertices[last].y)) / (asset.unstretchedEdgeLength[last] * 2)
        let changedSecondEdge = hypot(Double(changed.vertices[1].x - changed.vertices[0].x),
                                      Double(changed.vertices[1].y - changed.vertices[0].y)) / (asset.unstretchedEdgeLength[0] * 2)
        XCTAssertEqual(Double(changed.lambdaPerVertex[0]), min((changedFirstEdge + changedSecondEdge) * 0.5, asset.lambdaMax), accuracy: 1e-5)
        var changedTwiceArea = 0.0
        for edge in chamber.vertexIDs.indices {
            let a = changed.vertices[chamber.vertexIDs[edge]]
            let b = changed.vertices[chamber.vertexIDs[(edge + 1) % chamber.vertexIDs.count]]
            changedTwiceArea += Double(a.x * b.y - a.y * b.x)
        }
        XCTAssertEqual(Double(changed.regionShape[0]), table.shapeParameter(forArea: abs(changedTwiceArea) * 0.5 / 4), accuracy: 1e-5)
    }

    func testExplicitConnectionCommandsReadCommittedEndpointsAndSharedNode() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9,
                                                        activationLength: 0.001, bindDuration: 1,
                                                        pinDampingRatio: 0.9)
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset),
                                                 .init(id: 20, asset: asset, offset: Vector2(x: 0.6, y: 0))],
                                         settings: settings, connectionTuning: tuning)
        let empty = try scene.renderSnapshotConnections()
        XCTAssertTrue(empty.connections.isEmpty)
        XCTAssertTrue(empty.sharedNozzleNodes.isEmpty)
        _ = try scene.step(realElapsed: 0, commands: [.connect(idA: 10, idB: 20),
                                                     .bindForever(ids: [10, 20])])
        let rendered = try scene.renderSnapshotConnections()
        XCTAssertEqual(rendered.connections.count, 1)
        XCTAssertEqual(rendered.connections[0].kind, .rubberBandBalloon)
        XCTAssertEqual(rendered.connections[0].balloonA, 10)
        XCTAssertEqual(rendered.connections[0].balloonB, 20)
        XCTAssertTrue(rendered.connections[0].isActive)
        XCTAssertEqual(rendered.connections[0].points.count, 8)
        let balloons = try scene.renderSnapshotBalloons()
        XCTAssertEqual(rendered.connections[0].endpointA.x, balloons[0].nozzle.base.x, accuracy: 1e-6)
        XCTAssertEqual(rendered.connections[0].endpointB.x, balloons[1].nozzle.base.x, accuracy: 1e-6)
        XCTAssertEqual(rendered.sharedNozzleNodes.count, 1)
        XCTAssertEqual(rendered.sharedNozzleNodes[0].members, [10, 20])
        XCTAssertTrue(rendered.sharedNozzleNodes[0].position.x.isFinite)
        _ = try scene.step(realElapsed: 0, commands: [.disconnect(ids: [10], kinds: .all)])
        let separated = try scene.renderSnapshotConnections()
        XCTAssertTrue(separated.connections.isEmpty)
        XCTAssertTrue(separated.sharedNozzleNodes.isEmpty)
        let point = try XCTUnwrap(scene.renderSnapshotBalloons().last?.nozzle.base)
        _ = try scene.step(realElapsed: 0, commands: [.pin(id: 20, worldPoint: Vector2(x: Double(point.x), y: Double(point.y)))])
        XCTAssertTrue(try XCTUnwrap(scene.renderSnapshotBalloons().last).isPinned)
        _ = try scene.step(realElapsed: 0, commands: [.unpin(id: 20)])
        XCTAssertFalse(try XCTUnwrap(scene.renderSnapshotBalloons().last).isPinned)
    }

    func testWindowBandKeepsStableIdentityThroughCompactionAndTrackingGap() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let first = BoardRect(x: 1, y: 0, width: 0.2, height: 0.2)
        let second = BoardRect(x: 2, y: 0, width: 0.2, height: 0.2)
        let third = BoardRect(x: 3, y: 0, width: 0.2, height: 0.2)
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9,
                                                        activationLength: 0.001, bindDuration: 1)
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings,
                                         obstacles: ObstacleSnapshot(windows: [
                                            WindowObstacle(id: 10, frame: first), WindowObstacle(id: 20, frame: second)]),
                                         connectionTuning: tuning)
        _ = try scene.step(realElapsed: 0, commands: [
            .connectToWindow(id: 7, windowID: 20, localPoint: Vector2(x: 0.1, y: 0.1))])
        let original = try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
        XCTAssertEqual(original.windowID, 20)
        XCTAssertTrue(original.isActive)

        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 20, frame: second, previousFrame: second)]))
        let compacted = try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
        XCTAssertEqual(compacted.windowID, 20)
        XCTAssertTrue(compacted.isActive)

        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: .empty)
        let absent = try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
        XCTAssertEqual(absent.windowID, 20)
        XCTAssertFalse(absent.isActive)
        XCTAssertEqual(absent.endpointB, compacted.endpointB)
        XCTAssertTrue(absent.points.isEmpty)

        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 30, frame: third)]))
        let unrelated = try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
        XCTAssertEqual(unrelated.windowID, 20)
        XCTAssertFalse(unrelated.isActive)

        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 30, frame: third, previousFrame: third),
            WindowObstacle(id: 20, frame: second)]))
        let restored = try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
        XCTAssertEqual(restored.windowID, 20)
        XCTAssertTrue(restored.isActive)
        XCTAssertEqual(restored.endpointB, original.endpointB)
        XCTAssertEqual(restored.points.count, 8)
    }

    func testConfirmedWindowRemovalDisconnectsOnlyThatBandAfterDeferredSubstep() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let frameA = BoardRect(x: 1, y: 0, width: 0.2, height: 0.2)
        let frameB = BoardRect(x: 2, y: 0, width: 0.2, height: 0.2)
        let a = WindowObstacle(id: 10, frame: frameA)
        let b = WindowObstacle(id: 20, frame: frameB)
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9,
                                                        activationLength: 0.001, bindDuration: 1)
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings,
                                         obstacles: ObstacleSnapshot(windows: [a, b]), connectionTuning: tuning)
        _ = try scene.step(realElapsed: 0, commands: [
            .connectToWindow(id: 7, windowID: 10, localPoint: Vector2(x: 0.1, y: 0.1)),
            .connectToWindow(id: 7, windowID: 20, localPoint: Vector2(x: 0.1, y: 0.1))])
        XCTAssertEqual(try scene.renderSnapshotConnections().connections.count, 2)
        _ = try scene.step(realElapsed: 0.001,
                           obstacles: ObstacleSnapshot(windows: [a], removedWindowIDs: [20]))
        XCTAssertEqual(try scene.renderSnapshotConnections().connections.count, 2,
                       "No physical piece has committed the removal yet")
        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [a]))
        let surviving = try scene.renderSnapshotConnections().connections
        XCTAssertEqual(surviving.count, 1)
        XCTAssertEqual(surviving.first?.windowID, 10)
        XCTAssertTrue(surviving.first?.isActive == true)
        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [a, b]))
        XCTAssertEqual(try scene.renderSnapshotConnections().connections.map(\.windowID), [10],
                       "Reusing a window ID must not resurrect a closed connection")
    }

    func testNormalLayerGrabCommandsCommitAndRelease() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings)
        let start = try XCTUnwrap(scene.snapshot().bodies.first)
        let point = try XCTUnwrap(start.boundaryPositions.first)
        let grabbed = try scene.step(realElapsed: 0, commands: [.grabBegin(id: 7, worldPoint: point)])
        XCTAssertTrue(grabbed.bodies[0].isGrabbed)
        XCTAssertTrue(try XCTUnwrap(scene.renderSnapshotBalloons().first).isGrabbed)
        let moved = try scene.step(realElapsed: 1.0 / 240.0,
                                   commands: [.grabMove(worldPoint: Vector2(x: point.x + 0.002, y: point.y))])
        XCTAssertTrue(moved.bodies[0].isGrabbed)
        XCTAssertEqual(moved.worldTime, 1.0 / 240.0, accuracy: 1e-12)
        let released = try scene.step(realElapsed: 0, commands: [.grabEnd])
        XCTAssertFalse(released.bodies[0].isGrabbed)
    }

    private func retreatedGrabScene() throws -> World2FixedScene {
        var settings = PhysicsSettings()
        settings.gravity = 0
        let window = WindowObstacle(id: 10, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: roundAsset(), layer: .behind)],
                                        settings: settings, obstacles: ObstacleSnapshot(windows: [window]))
        _ = try scene.step(realElapsed: 1.0 / 240,
                           commands: [.setLayer(ids: [7], layer: .behind, sticky: false)])
        XCTAssertEqual(scene.snapshot().bodies[0].layer, .behind)
        return scene
    }

    func testRetreatedGrabPromotesFrontMovesAndRestoresBehindWithoutExplicitLayer() throws {
        let scene = try retreatedGrabScene()
        let initial = scene.snapshot().bodies[0]
        let point = try XCTUnwrap(initial.boundaryPositions.first)
        let grabbed = try scene.step(realElapsed: 1.0 / 240,
                                     commands: [.grabBegin(id: 7, worldPoint: point)])
        XCTAssertEqual(grabbed.bodies[0].layer, .front)
        XCTAssertFalse(grabbed.bodies[0].layerIsExplicit)
        XCTAssertTrue(grabbed.bodies[0].isGrabbed)
        XCTAssertTrue(try XCTUnwrap(scene.renderSnapshotBalloons().first).isGrabbed)
        var moved = grabbed
        for _ in 0..<8 {
            moved = try scene.step(realElapsed: 1.0 / 240,
                                   commands: [.grabMove(worldPoint: Vector2(x: point.x + 0.01, y: point.y))])
        }
        XCTAssertEqual(moved.bodies[0].layer, .front)
        XCTAssertTrue(moved.bodies[0].isGrabbed)
        XCTAssertEqual(moved.sleepingBodyCount, 0)
        XCTAssertNotEqual(moved.bodies[0].boundaryPositions, grabbed.bodies[0].boundaryPositions)
        let ended = try scene.step(realElapsed: 1.0 / 240, commands: [.grabEnd])
        XCTAssertEqual(ended.bodies[0].layer, .behind)
        XCTAssertFalse(ended.bodies[0].layerIsExplicit)
        XCTAssertFalse(ended.bodies[0].isGrabbed)
    }

    func testZeroTimeStartupAndManualRetreatGrabKeepPromotionAtFirstPiece() throws {
        let asset = try roundAsset()
        for restored in [false, true] {
            var settings = PhysicsSettings()
            settings.gravity = 0
            let gas: World2FixedScene.InitialBody.RestoredGas? = restored
                ? .init(fillRatio: 1, components: [.init(speciesID: "air", moleFraction: 1)], tied: true,
                        autoInflating: false, autoInflateSpeciesID: "air", birthScale: 1, sizeMultiplier: 1) : nil
            let window = WindowObstacle(id: 10, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))
            let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset, layer: .behind, restoredGas: gas)],
                                            settings: settings, obstacles: ObstacleSnapshot(windows: [window]))
            let point = try XCTUnwrap(scene.snapshot().bodies[0].boundaryPositions.first)
            let commands: [WorldCommand] = (restored ? [] : [.setLayer(ids: [7], layer: .behind, sticky: false)])
                + [.grabBegin(id: 7, worldPoint: point)]
            let queued = try scene.step(realElapsed: 0, commands: commands)
            XCTAssertTrue(queued.bodies[0].isGrabbed)
            let firstPiece = try scene.step(realElapsed: 1.0 / 240,
                commands: [.grabMove(worldPoint: Vector2(x: point.x + 0.002, y: point.y))])
            XCTAssertEqual(firstPiece.bodies[0].layer, .front)
            XCTAssertFalse(firstPiece.bodies[0].layerIsExplicit)
            XCTAssertTrue(firstPiece.bodies[0].isGrabbed)
            _ = try scene.step(realElapsed: 0, commands: [.grabEnd])
            let released = try scene.step(realElapsed: 1.0 / 240)
            XCTAssertEqual(released.bodies[0].layer, .behind)
            XCTAssertFalse(released.bodies[0].isGrabbed)
        }
    }

    func testExplicitLayerWhileGrabbedCancelsTemporaryLayerRestoration() throws {
        let scene = try retreatedGrabScene()
        let point = try XCTUnwrap(scene.snapshot().bodies[0].boundaryPositions.first)
        _ = try scene.step(realElapsed: 1.0 / 240, commands: [.grabBegin(id: 7, worldPoint: point)])
        let explicit = try scene.step(realElapsed: 1.0 / 240,
                                     commands: [.setLayer(ids: [7], layer: .front, sticky: true)])
        XCTAssertTrue(explicit.bodies[0].layerIsExplicit)
        let ended = try scene.step(realElapsed: 1.0 / 240, commands: [.grabEnd])
        XCTAssertEqual(ended.bodies[0].layer, .front)
        XCTAssertTrue(ended.bodies[0].layerIsExplicit)
        XCTAssertFalse(ended.bodies[0].isGrabbed)
    }

    func testInvalidGrabBatchKeepsOriginalLayerAndDoesNotLeavePromotionRecord() throws {
        let scene = try retreatedGrabScene()
        let before = scene.snapshot()
        let point = try XCTUnwrap(before.bodies[0].boundaryPositions.first)
        XCTAssertThrowsError(try scene.step(realElapsed: 1.0 / 240,
            commands: [.grabBegin(id: 7, worldPoint: point), .grabMove(worldPoint: Vector2(x: Double.nan, y: 0))]))
        XCTAssertEqual(scene.snapshot().bodies, before.bodies)
        XCTAssertEqual(scene.snapshot().tick, before.tick)
        let ended = try scene.step(realElapsed: 0, commands: [.grabEnd])
        XCTAssertEqual(ended.bodies[0].layer, .behind)
        XCTAssertFalse(ended.bodies[0].isGrabbed)
    }

    func testTerminationOnlyRejectsNonEndsAndRollsBackValidatorFailure() throws {
        let scene = try retreatedGrabScene()
        let point = try XCTUnwrap(scene.snapshot().bodies[0].boundaryPositions.first)
        _ = try scene.step(realElapsed: 1.0 / 240, commands: [
            .grabBegin(id: 7, worldPoint: point),
            .surfaceForceBegin(id: 7, worldPoint: point, mode: .press, boosted: false),
            .inflateHoldBegin(id: 7, deflate: false, cursor: nil)
        ])
        let before = scene.snapshot()
        let beforeRender = try scene.renderWorldSnapshot()
        XCTAssertThrowsError(try scene.endGesturesAfterRejectedFrame([]))
        XCTAssertThrowsError(try scene.endGesturesAfterRejectedFrame([.grabEnd, .setOverloaded(true)]))
        XCTAssertEqual(scene.snapshot(), before)
        XCTAssertThrowsError(try scene.endGesturesAfterRejectedFrame([.surfaceForceEnd, .inflateHoldEnd, .grabEnd]) { _, _ in
            throw World2FixedScene.SceneError.invalidFrame
        })
        XCTAssertEqual(scene.snapshot(), before)
        XCTAssertEqual(try scene.renderWorldSnapshot(), beforeRender)
        // The rolled-back surface tag and physical grab must still agree, rather than just drawing an old snapshot.
        let retained = try scene.step(realElapsed: 0, commands: [.surfaceForceSet(mode: .pull, boosted: true)])
        XCTAssertTrue(retained.bodies[0].isGrabbed)
        let (released, snapshot) = try scene.endGesturesAfterRejectedFrame([.surfaceForceEnd, .inflateHoldEnd, .grabEnd, .grabEnd])
        XCTAssertFalse(released.bodies[0].isGrabbed)
        XCTAssertFalse(snapshot.balloons[0].isGrabbed)
        XCTAssertEqual(released.bodies[0].boundaryPositions, before.bodies[0].boundaryPositions)
        XCTAssertEqual(released.bodies[0].boundaryVelocities, before.bodies[0].boundaryVelocities)
        XCTAssertEqual(released.worldTime, before.worldTime)
        XCTAssertEqual(released.bodies[0].layer, .front, "真实层级归还在下一接受piece提交")
        let continued = try scene.step(realElapsed: 1.0 / 240)
        XCTAssertEqual(continued.bodies[0].layer, .behind)
        XCTAssertFalse(continued.bodies[0].isGrabbed)
    }

    func testTerminationOnlyPreservesQueuedBirthsRemainderAndGasUntilNormalStep() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.overInflationRecoverySlider = 0
        settings.skinLeakEnabled = false
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        let point = try XCTUnwrap(scene.snapshot().bodies[0].boundaryPositions.first)
        _ = try scene.step(realElapsed: 0, commands: [
            .grabBegin(id: 1, worldPoint: point), .inflateHoldBegin(id: 1, deflate: false, cursor: nil)
        ])
        let restores: [WorldCommand] = [3.0, 6.0, 9.0].map { x in
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: x, y: 0), fill: 1,
                            species: .air, tied: true, autoInflating: false, layer: .normal)
        }
        let before = try scene.step(realElapsed: 0.8 / 240, commands: restores)
        XCTAssertEqual(before.bodies.count, 3)
        XCTAssertGreaterThan(before.timeRemainder, 0)
        let (released, _) = try scene.endGesturesAfterRejectedFrame([.inflateHoldEnd, .grabEnd])
        XCTAssertEqual(released.bodies.count, before.bodies.count)
        XCTAssertEqual(released.bodies.map(\.boundaryPositions), before.bodies.map(\.boundaryPositions))
        XCTAssertEqual(released.bodies.map(\.boundaryVelocities), before.bodies.map(\.boundaryVelocities))
        XCTAssertEqual(released.bodies.map(\.totalMoles), before.bodies.map(\.totalMoles))
        XCTAssertEqual(released.timeRemainder, before.timeRemainder)
        XCTAssertEqual(released.worldTime, before.worldTime)
        XCTAssertEqual(released.substeps, 0)
        let continued = try scene.step(realElapsed: 0.2 / 240)
        XCTAssertEqual(continued.bodies.count, 4, "原排队出生仅在正常step继续")
        XCTAssertEqual(continued.bodies[0].totalMoles, before.bodies[0].totalMoles, accuracy: 1e-12)
        XCTAssertFalse(continued.bodies[0].isGrabbed)
    }

    func testSurfaceCursorPullRequiresCurrentGrabAndRejectsInvalidCommandsAtomically() throws {
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: roundAsset()),
                                                 .init(id: 2, asset: roundAsset(), offset: Vector2(x: 2, y: 0))],
                                        settings: PhysicsSettings())
        let point = try XCTUnwrap(scene.snapshot().bodies[0].boundaryPositions.first)
        let before = scene.snapshot()
        let invalidBatches: [[WorldCommand]] = [
            [.surfaceForceBegin(id: 1, worldPoint: point, mode: .press, boosted: false)],
            [.grabBegin(id: 1, worldPoint: point), .surfaceForceBegin(id: 2, worldPoint: point, mode: .press, boosted: false)],
            [.grabBegin(id: 1, worldPoint: point), .surfaceForceBegin(id: 1, worldPoint: Vector2(x: .infinity, y: 0), mode: .press, boosted: false)],
            [.surfaceForceMove(worldPoint: point)], [.surfaceForceSet(mode: .pull, boosted: true)]
        ]
        for commands in invalidBatches {
            XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: commands))
            XCTAssertEqual(scene.snapshot(), before)
        }
        _ = try scene.step(realElapsed: 0, commands: [.grabBegin(id: 1, worldPoint: point),
            .surfaceForceBegin(id: 1, worldPoint: point, mode: .press, boosted: false)])
        let held = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.surfaceForceMove(worldPoint: Vector2(x: .nan, y: 0))]))
        XCTAssertEqual(scene.snapshot(), held)
        _ = try scene.step(realElapsed: 0, commands: [.surfaceForceEnd, .surfaceForceEnd])
        XCTAssertTrue(scene.snapshot().bodies[0].isGrabbed, "surface结束不重复释放由grabEnd拥有的锚点")
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.surfaceForceMove(worldPoint: point)]))
        XCTAssertFalse(try scene.step(realElapsed: 0, commands: [.grabEnd]).bodies[0].isGrabbed)
    }

    func testMixedGasRestoreKeepsMinorityAndFutureInflationSelection() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.allowOverInflation = true
        settings.singlePuffSmoothingDuration = 0
        settings.singleInflateVolume = 0.0001
        settings.overInflationRecoverySlider = 0
        let original = try World2FixedScene(bodies: [.init(id: 4, asset: asset)], settings: settings)
        let savedFrame = try original.step(realElapsed: 1.0 / 240.0,
                                           commands: [.setNextGas(species: .helium),
                                                      .inflate(id: 4, mode: .once, cursor: nil)])
        let saved = savedFrame.bodies[0]
        XCTAssertEqual(saved.gasComposition.count, 2)
        XCTAssertGreaterThan(saved.gasComposition[0].moles, 0)
        XCTAssertGreaterThan(saved.gasComposition[1].moles, 0)
        XCTAssertEqual(try original.renderGasSpeciesInUse(), [.air, .helium])
        let centroid = saved.boundaryPositions.reduce(Vector2.zero, +) / Double(saved.boundaryPositions.count)
        let components = saved.gasComposition.map {
            World2FixedScene.InitialBody.RestoredGas.Component(speciesID: $0.speciesID,
                                                                moleFraction: $0.moles / saved.totalMoles)
        }
        let restore = World2FixedScene.InitialBody.RestoredGas(
            fillRatio: saved.totalMoles / saved.standardMoles, components: components,
            tied: saved.isNozzleTied, autoInflating: saved.isAutoInflating,
            autoInflateSpeciesID: saved.autoInflateSpeciesID,
            birthScale: saved.sizeScale / saved.sizeMultiplier, sizeMultiplier: saved.sizeMultiplier)
        let resumed = try World2FixedScene(bodies: [.init(id: 4, asset: asset, restoredGas: restore,
                                                           restoredCentroid: centroid)],
                                           settings: settings, nextGas: .helium)
        let restored = resumed.snapshot().bodies[0]
        XCTAssertEqual(restored.totalMoles, saved.totalMoles, accuracy: 1e-10)
        XCTAssertEqual(restored.gasComposition.map(\.speciesID), saved.gasComposition.map(\.speciesID))
        for (a, b) in zip(restored.gasComposition, saved.gasComposition) {
            XCTAssertEqual(a.moles, b.moles, accuracy: 1e-10)
        }
        XCTAssertEqual(restored.gasMolarMass, saved.gasMolarMass, accuracy: 1e-12)
        XCTAssertEqual(try resumed.renderGasSpeciesInUse(), [.air, .helium])
        XCTAssertEqual(resumed.snapshot().nextGasSpeciesID, "helium")
        let restoredCentroid = restored.boundaryPositions.reduce(Vector2.zero, +) / Double(restored.boundaryPositions.count)
        XCTAssertEqual(restoredCentroid.x, centroid.x, accuracy: 1e-12)
        XCTAssertEqual(restoredCentroid.y, centroid.y, accuracy: 1e-12)

        let existingNext = try original.step(realElapsed: 1.0 / 240.0,
                                             commands: [.setNextGas(species: .hydrogen),
                                                        .inflate(id: 4, mode: .once, cursor: nil)]).bodies[0]
        let resumedNext = try resumed.step(realElapsed: 1.0 / 240.0,
                                           commands: [.setNextGas(species: .hydrogen),
                                                      .inflate(id: 4, mode: .once, cursor: nil)]).bodies[0]
        XCTAssertEqual(existingNext.gasComposition.map(\.speciesID), ["air", "helium", "hydrogen"])
        XCTAssertEqual(resumedNext.gasComposition.map(\.speciesID), existingNext.gasComposition.map(\.speciesID))
        XCTAssertEqual(try resumed.renderGasSpeciesInUse(), [.air, .helium, .hydrogen])
        XCTAssertEqual(resumedNext.totalMoles, existingNext.totalMoles, accuracy: 1e-10)
        for (a, b) in zip(resumedNext.gasComposition, existingNext.gasComposition) {
            XCTAssertEqual(a.moles, b.moles, accuracy: 1e-10)
        }
    }

    func testPerBodyGasCommandsUseStableIDsAndCommittedGas() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset),
                                                  .init(id: 20, asset: asset, offset: Vector2(x: 1, y: 0))],
                                         settings: settings)
        let initial = scene.snapshot()
        let scheduled = try scene.step(realElapsed: 0, commands: [.inflate(id: 20, mode: .once, cursor: nil)])
        XCTAssertEqual(scheduled.bodies.map(\.totalMoles), initial.bodies.map(\.totalMoles))
        let inflated = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(inflated.bodies[0].totalMoles, initial.bodies[0].totalMoles, accuracy: 1e-12)
        XCTAssertGreaterThan(inflated.bodies[1].totalMoles, initial.bodies[1].totalMoles)
        let deflated = try scene.step(realElapsed: 1.0 / 240.0,
                                      commands: [.inflate(id: 20, mode: .deflateOnce, cursor: nil)])
        XCTAssertLessThan(deflated.bodies[1].totalMoles, inflated.bodies[1].totalMoles)

        let compacted = try scene.step(realElapsed: 1.0 / 240.0, commands: [.removeBalloon(id: 10)])
        XCTAssertEqual(compacted.bodies.map(\.id), [20])
        let afterCompaction = try scene.step(realElapsed: 1.0 / 240.0,
                                             commands: [.inflate(id: 20, mode: .toMax, cursor: nil)])
        XCTAssertGreaterThan(afterCompaction.bodies[0].totalMoles, compacted.bodies[0].totalMoles)
        let born = try scene.step(realElapsed: 0, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        XCTAssertEqual(born.bodies.map(\.id), [20, 21])
        let newBody = try scene.step(realElapsed: 0, commands: [.openNozzle(id: 21), .autoInflate(id: 21, on: true)])
        XCTAssertTrue(newBody.bodies[0].isNozzleTied)
        XCTAssertFalse(newBody.bodies[0].isAutoInflating)
        XCTAssertFalse(newBody.bodies[1].isNozzleTied)
        XCTAssertTrue(newBody.bodies[1].isAutoInflating)
        let retied = try scene.step(realElapsed: 0, commands: [.autoInflate(id: 21, on: false),
                                                               .tieNozzle(id: 21)])
        XCTAssertFalse(retied.bodies[1].isAutoInflating)
        XCTAssertTrue(retied.bodies[1].isNozzleTied)
    }

    func testPerBodyGasTargetsAndQ24AutoUntie() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings)
        let initial = scene.snapshot().bodies[0].totalMoles
        let maxed = try scene.step(realElapsed: 1.0 / 240.0,
                                   commands: [.inflate(id: 7, mode: .toMax, cursor: nil)])
        XCTAssertGreaterThan(maxed.bodies[0].totalMoles, initial)
        let towardStandard = try scene.step(realElapsed: 1.0 / 240.0,
                                            commands: [.inflate(id: 7, mode: .toStandard, cursor: nil)])
        XCTAssertLessThan(towardStandard.bodies[0].totalMoles, maxed.bodies[0].totalMoles)
        _ = try scene.step(realElapsed: 0, commands: [.inflate(id: 7, mode: .toEmpty, cursor: nil)])
        var empty = scene.snapshot()
        for _ in 0..<16 { empty = try scene.step(realElapsed: 8.0 / 240.0, maxSubsteps: 8) }
        XCTAssertLessThan(empty.bodies[0].totalMoles, empty.bodies[0].standardMoles * 0.01)
        XCTAssertFalse(empty.bodies[0].isNozzleTied, "Q24 unties when the committed fill falls below 1%")
        let retied = try scene.step(realElapsed: 0, commands: [.inflate(id: 7, mode: .once, cursor: nil)])
        XCTAssertTrue(retied.bodies[0].isNozzleTied, "positive input auto-ties before its scheduled gas commits")
    }

    func testPerBodyGasRejectionIsAtomicForUnknownCursorAndRemovingIDs() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset)], settings: settings)
        let control = try World2FixedScene(bodies: [.init(id: 10, asset: asset)], settings: settings)
        let before = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .inflate(id: 10, mode: .once, cursor: nil), .inflate(id: 999, mode: .once, cursor: nil)
        ]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .openNozzle(id: 10), .inflate(id: 10, mode: .once, cursor: Vector2(x: .nan, y: 0))
        ]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.autoInflate(id: 999, on: true)]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.tieNozzle(id: 999)]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.setGas(id: 10, species: .liquidWater)]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .removeBalloon(id: 10), .inflate(id: 10, mode: .once, cursor: nil)
        ]))
        XCTAssertEqual(scene.snapshot(), before)
        XCTAssertEqual(try scene.step(realElapsed: 1.0 / 240.0),
                       try control.step(realElapsed: 1.0 / 240.0),
                       "rejected batches leave neither a scheduled gas channel nor a changed nozzle")
        _ = try scene.step(realElapsed: 1.0 / 240.0, commands: [.removeBalloon(id: 10)])
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.inflate(id: 10, mode: .once, cursor: nil)]))
    }

    func testInflateHoldUsesActualAdvancedTimeAndOneStableID() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.overInflationRecoverySlider = 0
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset),
                                                 .init(id: 20, asset: asset, offset: Vector2(x: 1, y: 0))],
                                         settings: settings)
        let initial = scene.snapshot()
        let began = try scene.step(realElapsed: 0, commands: [
            .inflateHoldBegin(id: 20, deflate: false, cursor: nil)
        ])
        XCTAssertEqual(began.bodies.map(\.totalMoles), initial.bodies.map(\.totalMoles))
        let h = 1.0 / 240.0
        let afterOne = try scene.step(realElapsed: h)
        let expected = settings.ambientPressure * settings.singleInflateVolume
            / (P3GasConstants.rt * WorldGasSettings.inflateHoldPeriod) * h
        XCTAssertEqual(afterOne.bodies[0].totalMoles, initial.bodies[0].totalMoles, accuracy: 1e-12)
        XCTAssertEqual(afterOne.bodies[1].totalMoles - initial.bodies[1].totalMoles,
                       expected, accuracy: 1e-9)
        let afterTwo = try scene.step(realElapsed: 4 * h, maxSubsteps: 1)
        XCTAssertEqual(afterTwo.advancedTime, h, accuracy: 1e-12)
        XCTAssertEqual(afterTwo.bodies[1].totalMoles - afterOne.bodies[1].totalMoles,
                       expected, accuracy: 1e-9, "dropped whole steps do not add held gas")
        let deflated = try scene.step(realElapsed: h, commands: [.inflateHoldSet(deflate: true)])
        XCTAssertEqual(deflated.bodies[1].totalMoles - afterTwo.bodies[1].totalMoles,
                       -expected, accuracy: 1e-9)
        let switched = try scene.step(realElapsed: h, commands: [
            .inflateHoldBegin(id: 10, deflate: false, cursor: nil)
        ])
        XCTAssertEqual(switched.bodies[1].totalMoles, deflated.bodies[1].totalMoles, accuracy: 1e-12)
        XCTAssertGreaterThan(switched.bodies[0].totalMoles, deflated.bodies[0].totalMoles)
        let paused = try scene.step(realElapsed: h, commands: [.pause])
        XCTAssertEqual(paused.bodies.map(\.totalMoles), switched.bodies.map(\.totalMoles))
        let resumed = try scene.step(realElapsed: h, commands: [.resume])
        XCTAssertGreaterThan(resumed.bodies[0].totalMoles, paused.bodies[0].totalMoles)
        let ended = try scene.step(realElapsed: h, commands: [.inflateHoldEnd])
        XCTAssertEqual(ended.bodies.map(\.totalMoles), resumed.bodies.map(\.totalMoles))
        let afterRelease = try scene.step(realElapsed: h)
        XCTAssertEqual(afterRelease.bodies.map(\.totalMoles), ended.bodies.map(\.totalMoles))
    }

    func testInflateHoldRejectionAndRemovalKeepTheGestureAtomic() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.overInflationRecoverySlider = 0
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset),
                                                 .init(id: 20, asset: asset, offset: Vector2(x: 1, y: 0))],
                                         settings: settings)
        _ = try scene.step(realElapsed: 0, commands: [.inflateHoldBegin(id: 20, deflate: false, cursor: nil)])
        let before = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .inflateHoldBegin(id: 10, deflate: true, cursor: nil),
            .inflateHoldBegin(id: 999, deflate: false, cursor: nil)
        ]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .inflateHoldBegin(id: 10, deflate: true, cursor: Vector2(x: 0, y: .infinity))
        ]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .removeBalloon(id: 20), .inflateHoldBegin(id: 20, deflate: false, cursor: nil)
        ]))
        XCTAssertEqual(scene.snapshot(), before)
        let advanced = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(advanced.bodies[0].totalMoles, before.bodies[0].totalMoles, accuracy: 1e-12)
        XCTAssertGreaterThan(advanced.bodies[1].totalMoles, before.bodies[1].totalMoles)
        let removed = try scene.step(realElapsed: 1.0 / 240.0, commands: [.removeBalloon(id: 20)])
        XCTAssertEqual(removed.bodies.map(\.id), [10])
        let idle = try scene.step(realElapsed: 1.0 / 240.0, commands: [.inflateHoldSet(deflate: true)])
        XCTAssertEqual(idle.bodies[0].totalMoles, removed.bodies[0].totalMoles, accuracy: 1e-12)
        XCTAssertEqual(try scene.step(realElapsed: 0, commands: [.inflateHoldEnd]).bodies.map(\.id), [10])
    }

    func testSetGasAndSetNextGasUseStableIDsAndFutureBirths() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.overInflationRecoverySlider = 0
        settings.gasMolarMass[GasSpecies.air.rawValue] = 31.0e-3
        settings.gasMolarMass[GasSpecies.helium.rawValue] = 5.0e-3
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset),
                                                 .init(id: 20, asset: asset, offset: Vector2(x: 1, y: 0))],
                                         settings: settings)
        let initial = scene.snapshot()
        XCTAssertEqual(initial.bodies[0].gasMolarMass, 31.0e-3, accuracy: 1e-12)
        XCTAssertEqual(initial.bodies[1].gasMolarMass, 31.0e-3, accuracy: 1e-12)
        let replaced = try scene.step(realElapsed: 0, commands: [
            .inflate(id: 20, mode: .once, cursor: nil), .setGas(id: 20, species: .helium)
        ])
        XCTAssertEqual(replaced.bodies.map(\.totalMoles), initial.bodies.map(\.totalMoles),
                       "equal-mole replacement changes the species without changing the fill")
        XCTAssertEqual(replaced.bodies.map(\.gasSpeciesID), ["air", "helium"])
        XCTAssertEqual(replaced.bodies[1].gasMolarMass, 5.0e-3, accuracy: 1e-12)
        let afterStep = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(afterStep.bodies[1].totalMoles, initial.bodies[1].totalMoles, accuracy: 1e-12,
                       "setGas discards the pending inflate ramp")
        let compacted = try scene.step(realElapsed: 1.0 / 240.0, commands: [.removeBalloon(id: 10)])
        XCTAssertEqual(compacted.bodies.map(\.id), [20])
        let born = try scene.step(realElapsed: 0, commands: [
            .setNextGas(species: .hydrogen), .addBalloon(shape: .round, color: .ice, count: 1)
        ])
        XCTAssertEqual(born.bodies.map(\.id), [20, 21])
        XCTAssertEqual(born.bodies.map(\.gasSpeciesID), ["helium", "hydrogen"])
        XCTAssertEqual(born.bodies[0].gasMolarMass, 5.0e-3, accuracy: 1e-12)
        XCTAssertEqual(born.bodies[1].gasMolarMass, 2.016e-3, accuracy: 1e-12)
        XCTAssertEqual(born.bodies[1].totalMoles, born.bodies[1].standardMoles, accuracy: 1e-12)
    }

    func testSpeciesValidationAndFailedBatchDoNotChangeNextBirthGas() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.customGases = [GasDefinition(id: " xenon ", name: "氙气", molarMass: 131.293e-3)]
        let xenon = try JSONDecoder().decode(GasSpecies.self, from: Data("\"xenon\"".utf8))
        let missing = try JSONDecoder().decode(GasSpecies.self, from: Data("\"missing\"".utf8))
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset)], settings: settings)
        let control = try World2FixedScene(bodies: [.init(id: 10, asset: asset)], settings: settings)
        let before = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.setGas(id: 999, species: .helium)]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.setGas(id: 10, species: missing)]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.setNextGas(species: .liquidWater)]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .setNextGas(species: xenon), .setGas(id: 10, species: .liquidWater)
        ]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .removeBalloon(id: 10), .setGas(id: 10, species: .helium)
        ]))
        XCTAssertEqual(scene.snapshot(), before)
        let birth = WorldCommand.addBalloon(shape: .round, color: .ice, count: 1)
        XCTAssertEqual(try scene.step(realElapsed: 0, commands: [birth]),
                       try control.step(realElapsed: 0, commands: [birth]))
        let custom = try scene.step(realElapsed: 0, commands: [
            .setGas(id: 10, species: xenon), .setNextGas(species: xenon), birth
        ])
        XCTAssertEqual(custom.bodies.map(\.gasSpeciesID), ["xenon", "air", "xenon"])
        XCTAssertEqual(custom.bodies[0].gasMolarMass, 131.293e-3, accuracy: 1e-12)
        XCTAssertEqual(custom.bodies[2].gasMolarMass, 131.293e-3, accuracy: 1e-12)
    }

    func testExistingBalloonAccumulatesSelectedGasesAndDeflatesProportionally() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.allowOverInflation = true
        settings.singlePuffSmoothingDuration = 0
        settings.singleInflateVolume = 0.0001
        settings.singleDeflateVolume = 0.0001
        settings.overInflationRecoverySlider = 0
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset)], settings: settings)
        let initial = scene.snapshot().bodies[0]
        let queued = try scene.step(realElapsed: 0, commands: [
            .setNextGas(species: .helium), .inflate(id: 10, mode: .once, cursor: nil),
            .setNextGas(species: .hydrogen)
        ])
        XCTAssertEqual(queued.bodies[0].gasComposition.map(\.speciesID), ["air"])
        let mixed = try scene.step(realElapsed: 1.0 / 240.0)
        let helium = mixed.bodies[0].gasComposition.first { $0.speciesID == "helium" }?.moles ?? 0
        XCTAssertGreaterThan(helium, 0, "the queued puff keeps the gas selected when it was issued")
        XCTAssertEqual(mixed.bodies[0].gasComposition.reduce(0) { $0 + $1.moles }, mixed.bodies[0].totalMoles, accuracy: 1e-12)
        XCTAssertGreaterThan(mixed.bodies[0].gasComposition[0].moles, 0)
        let hydrogenMix = try scene.step(realElapsed: 1.0 / 240.0, commands: [.inflate(id: 10, mode: .once, cursor: nil)])
        XCTAssertEqual(Set(hydrogenMix.bodies[0].gasComposition.map(\.speciesID)), ["air", "helium", "hydrogen"])
        let mass = hydrogenMix.bodies[0].gasComposition.reduce(0) { total, component in
            let molar = component.speciesID == "air" ? 28.97e-3 : component.speciesID == "helium" ? 4.0026e-3 : 2.016e-3
            return total + component.moles * molar
        }
        XCTAssertEqual(hydrogenMix.bodies[0].gasMolarMass, mass / hydrogenMix.bodies[0].totalMoles, accuracy: 1e-12)
        let before = hydrogenMix.bodies[0].gasComposition
        let deflated = try scene.step(realElapsed: 1.0 / 240.0, commands: [.inflate(id: 10, mode: .deflateOnce, cursor: nil)])
        for (a, b) in zip(before, deflated.bodies[0].gasComposition) {
            XCTAssertEqual(a.moles / hydrogenMix.bodies[0].totalMoles,
                           b.moles / deflated.bodies[0].totalMoles, accuracy: 1e-10)
        }
        XCTAssertGreaterThan(deflated.bodies[0].totalMoles, initial.totalMoles)
        let resized = try scene.step(realElapsed: 0, commands: [.setSizeMultiplier(id: 10, value: 2)]).bodies[0]
        let capacityRatio = resized.standardMoles / deflated.bodies[0].standardMoles
        XCTAssertEqual(resized.totalMoles / resized.standardMoles,
                       deflated.bodies[0].totalMoles / deflated.bodies[0].standardMoles, accuracy: 1e-10)
        XCTAssertEqual(resized.gasComposition.map(\.speciesID), deflated.bodies[0].gasComposition.map(\.speciesID))
        for (old, new) in zip(deflated.bodies[0].gasComposition, resized.gasComposition) {
            XCTAssertEqual(new.moles, old.moles * capacityRatio, accuracy: 1e-10 * new.moles)
        }
        XCTAssertEqual(resized.gasMolarMass, deflated.bodies[0].gasMolarMass, accuracy: 1e-12)
    }

    func testHeldInflationUsesCurrentSelectionOnAnExistingBalloon() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.allowOverInflation = true
        settings.overInflationRecoverySlider = 0
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset)], settings: settings)
        let helium = try scene.step(realElapsed: 1.0 / 240.0, commands: [
            .setNextGas(species: .helium), .inflateHoldBegin(id: 10, deflate: false, cursor: nil)
        ])
        XCTAssertGreaterThan(helium.bodies[0].gasComposition.first { $0.speciesID == "helium" }?.moles ?? 0, 0)
        let hydrogen = try scene.step(realElapsed: 1.0 / 240.0, commands: [.setNextGas(species: .hydrogen)])
        XCTAssertGreaterThan(hydrogen.bodies[0].gasComposition.first { $0.speciesID == "hydrogen" }?.moles ?? 0, 0)
        XCTAssertEqual(Set(hydrogen.bodies[0].gasComposition.map(\.speciesID)), ["air", "helium", "hydrogen"])
        _ = try scene.step(realElapsed: 0, commands: [.inflateHoldEnd])
    }

    func testN3DisplayWallsUseCommittedFramesAndBoundaryMode() throws {
        let asset = try roundAsset()
        let first = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 1.5, height: 2))
        let second = DisplayRegion(id: 2, frame: BoardRect(x: 0.5, y: -1, width: 1.5, height: 2))
        let scene = try World2FixedScene(bodies: [.init(id: 11, asset: asset)], settings: PhysicsSettings(),
                                         obstacles: ObstacleSnapshot(displays: [first, second]))
        XCTAssertEqual(scene.boundaryPairs(for: 11)?.count, 4)
        XCTAssertTrue(scene.boundaryPairs(for: 11)!.allSatisfy { $0.1 == .deferred })
        _ = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertTrue(scene.boundaryPairs(for: 11)!.allSatisfy { $0.1 == .admitted })
        var connected = PhysicsSettings()
        connected.boundaryMode = .connected
        let pending = try scene.step(realElapsed: 0, commands: [.applySettings(connected)])
        XCTAssertEqual(pending.substeps, 0)
        XCTAssertEqual(scene.boundaryPairs(for: 11)?.count, 4, "settings wait for a committed physical piece")
        _ = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(scene.boundaryPairs(for: 11)?.count, 3, "connected mode opens the shared display seam")
        let beforeReject = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 0, obstacles: ObstacleSnapshot(displays: [first, first])))
        XCTAssertEqual(scene.snapshot(), beforeReject)
    }

    func testQ22DisplayBirthAvoidsNormalWindowsAndIsReproducible() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let display = DisplayRegion(id: 7, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))
        let covered = BoardRect(x: -2, y: -2, width: 2, height: 4)
        let obstacles = ObstacleSnapshot(displays: [display],
                                         windows: [WindowObstacle(id: 23, frame: covered)])
        let seed = RandomSource(seed: 0xB411_00A)
        let a = try World2FixedScene(bodies: [], settings: settings, obstacles: obstacles,
                                     assets: [asset], rng: seed)
        let b = try World2FixedScene(bodies: [], settings: settings, obstacles: obstacles,
                                     assets: [asset], rng: seed)
        let command = WorldCommand.addBalloon(shape: .round, color: .ice, count: 1)
        let bornA = try a.step(realElapsed: 0, commands: [command])
        let bornB = try b.step(realElapsed: 0, commands: [command])
        XCTAssertEqual(bornA, bornB)
        XCTAssertEqual(bornA.bodies.count, 1)
        let body = bornA.bodies[0]
        let box = BoardRect(x: body.boundaryPositions.map(\.x).min()!,
                            y: body.boundaryPositions.map(\.y).min()!,
                            width: body.boundaryPositions.map(\.x).max()! - body.boundaryPositions.map(\.x).min()!,
                            height: body.boundaryPositions.map(\.y).max()! - body.boundaryPositions.map(\.y).min()!)
        XCTAssertGreaterThan(box.minX, covered.maxX)
        XCTAssertLessThanOrEqual(box.maxX, display.frame.maxX)
        XCTAssertTrue(body.boundaryVelocities.allSatisfy { $0 == .zero })
        XCTAssertEqual(body.totalMoles, body.standardMoles, accuracy: 1e-12)
        XCTAssertEqual(try a.step(realElapsed: 0, commands: [command]),
                       try b.step(realElapsed: 0, commands: [command]))
        XCTAssertEqual(try a.step(realElapsed: 1.0 / 240.0),
                       try b.step(realElapsed: 1.0 / 240.0))
    }

    func testQ22FallbackUsesMinimumOverlapWhenNoWindowFreeCenterExists() {
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1, height: 1))
        let band = WindowObstacle(id: 9, frame: BoardRect(x: 0.2, y: 0, width: 0.6, height: 1))
        var rng = RandomSource(seed: 42)
        let placement = World2FixedScene.spawnPosition(halfWidth: 0.15, halfHeight: 0.15,
                                                       displays: [display], windows: [band], others: [], rng: &rng)
        XCTAssertFalse(placement.fits)
        XCTAssertEqual(placement.center.x, 0.15, accuracy: 1e-12)
        XCTAssertEqual(placement.center.y, 0.15, accuracy: 1e-12)
    }

    func testQ22HalfBoxGridFindsNarrowClearCornerAfterRandomAttempts() {
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1, height: 1))
        let windows = [WindowObstacle(id: 1, frame: BoardRect(x: 0, y: 0, width: 0.734, height: 1)),
                       WindowObstacle(id: 2, frame: BoardRect(x: 0.734, y: 0, width: 0.266, height: 0.734))]
        var rng = RandomSource(seed: 42)
        let placement = World2FixedScene.spawnPosition(halfWidth: 0.1, halfHeight: 0.1,
                                                       displays: [display], windows: windows, others: [], rng: &rng)
        XCTAssertTrue(placement.fits)
        XCTAssertEqual(placement.center.x, 0.835, accuracy: 1e-12)
        XCTAssertEqual(placement.center.y, 0.835, accuracy: 1e-12)
        var expectedRNG = RandomSource(seed: 42)
        for _ in 0..<(64 * 3 + 1) { _ = expectedRNG.next() }
        XCTAssertEqual(rng.state, expectedRNG.state, "64 display selections, 64 random points and one grid phase were consumed")
    }

    func testN3RemovingBodySurvivesUntilOutsideEveryDisplay() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let onScreen = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let scene = try World2FixedScene(bodies: [.init(id: 11, asset: asset)], settings: settings,
                                         obstacles: ObstacleSnapshot(displays: [onScreen]))
        let marked = try scene.step(realElapsed: 0, commands: [.removeBalloon(id: 11)])
        XCTAssertEqual(marked.bodies.map(\.isRemoving), [true])
        let stillVisible = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(stillVisible.bodies.map(\.id), [11])
        XCTAssertTrue(stillVisible.bodies[0].isRemoving)
        let away = DisplayRegion(id: 1, frame: BoardRect(x: 10, y: 10, width: 2, height: 2))
        let removed = try scene.step(realElapsed: 1.0 / 240.0,
                                     obstacles: ObstacleSnapshot(displays: [away]))
        XCTAssertTrue(removed.bodies.isEmpty)
    }

    func testN3SoftDragTemporarilyExcludesDisplayWalls() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.boundaryMode = .soft
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let scene = try World2FixedScene(bodies: [.init(id: 11, asset: asset)], settings: settings,
                                         obstacles: ObstacleSnapshot(displays: [display]))
        XCTAssertEqual(scene.boundaryPairs(for: 11)?.count, 4)
        let began = try scene.step(realElapsed: 0, commands: [.dragBegin(id: 11, worldPoint: .zero)])
        XCTAssertTrue(began.bodies[0].isGrabbed)
        XCTAssertEqual(scene.boundaryPairs(for: 11)?.count, 4, "wall changes wait for a physical step")
        _ = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(scene.boundaryPairs(for: 11)?.count, 0)
        let moved = try scene.step(realElapsed: 1.0 / 240.0,
                                   commands: [.dragMove(worldPoint: Vector2(x: 0.01, y: 0))])
        XCTAssertGreaterThan(moved.bodies[0].massCentroid.x, began.bodies[0].massCentroid.x)
        let ended = try scene.step(realElapsed: 0, commands: [.dragEnd])
        XCTAssertFalse(ended.bodies[0].isGrabbed)
        XCTAssertEqual(scene.boundaryPairs(for: 11)?.count, 0)
        _ = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(scene.boundaryPairs(for: 11)?.count, 4)
        let beforeReject = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 0,
                                            commands: [.dragMove(worldPoint: Vector2(x: 0.1, y: 0))]))
        XCTAssertEqual(scene.snapshot(), beforeReject)
    }

    func testI1MetadataCommandsAreAtomicAndSelectionSurvivesBodyCompaction() throws {
        let asset = try roundAsset()
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset),
                                                  .init(id: 20, asset: asset, offset: Vector2(x: 1, y: 0))],
                                         settings: PhysicsSettings())
        let color = BalloonColor(key: "custom", red: 0.2, green: 0.3, blue: 0.4, alpha: 1)
        let decor = BalloonDecor(slots: [1], tints: [0], seed: 73)
        let changed = try scene.step(realElapsed: 0, commands: [.setColor(id: 20, color: color),
                                                                 .setDecor(id: 20, decor: decor),
                                                                 .selectionChanged(ids: [20])])
        XCTAssertEqual(changed.bodies[1].color, color)
        XCTAssertEqual(changed.bodies[1].decor, decor)
        XCTAssertTrue(changed.bodies[1].isSelected)
        let beforeFailure = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.selectionChanged(ids: [10]),
                                                                       .setColor(id: 999, color: color)]))
        XCTAssertEqual(scene.snapshot(), beforeFailure)
        let removed = try scene.step(realElapsed: 1.0 / 240.0, commands: [.removeBalloon(id: 10)])
        XCTAssertEqual(removed.bodies.map(\.id), [20])
        XCTAssertTrue(removed.bodies[0].isSelected)
    }

    func testN5ProductReadingsSurviveDisabledSegmentDiagnostics() throws {
        let asset = try roundAsset()
        let kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let body = Array(kernel.state.positions.prefix(asset.vertexCount))
        let right = body.map(\.x).max()!
        let bottom = body.map(\.y).min()! - 0.1
        let top = body.map(\.y).max()! + 0.1
        let gap = SelfContactBarrier.activationDistance * 0.5
        let frame = BoardRect(x: right + gap, y: bottom, width: 0.1, height: top - bottom)
        let obstacle = WindowObstacle(id: 42, frame: frame)
        var allConfig = WorldConfiguration()
        allConfig.windows = [KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: 0, rectangle: WindowRectangle(left: frame.minX, right: frame.maxX,
                                                                bottom: frame.minY, top: frame.maxY))
        ])]
        var noneConfig = allConfig
        noneConfig.diagnostics = .none
        var all = try World(bodies: [kernel], configuration: allConfig)
        var none = try World(bodies: [kernel], configuration: noneConfig)
        let initialAll = all.productBodyReadings(windowIDs: [42])
        let initialNone = none.productBodyReadings(windowIDs: [42])
        XCTAssertEqual(initialAll, initialNone)
        XCTAssertFalse(initialNone[0].contactNormals.isEmpty)
        XCTAssertTrue(initialNone[0].contactNormals.allSatisfy { $0.windowID == 42 && $0.normal.x < 0 })
        XCTAssertFalse(initialNone[0].isGrabbed)
        XCTAssertFalse(initialNone[0].isPinned)
        XCTAssertTrue(initialNone[0].areaResidual.isFinite)
        var deferred = try World(bodies: [kernel], configuration: {
            var configuration = noneConfig
            configuration.windows = []
            return configuration
        }())
        _ = try deferred.insertWindow(allConfig.windows[0])
        XCTAssertTrue(deferred.productBodyReadings(windowIDs: [42])[0].contactNormals.isEmpty)
        let point = body[body.count / 4]
        let anchor = HandAnchor.grab(kernel: kernel, point: point, gravity: 0)
        all.beginHand(.grab, anchor, body: 0)
        none.beginHand(.grab, anchor, body: 0)
        XCTAssertTrue(none.productBodyReadings(windowIDs: [42])[0].isGrabbed)
        all.setPinned(true, body: 0)
        none.setPinned(true, body: 0)
        XCTAssertTrue(none.productBodyReadings(windowIDs: [42])[0].isGrabbed)
        XCTAssertTrue(none.productBodyReadings(windowIDs: [42])[0].isPinned)
        all.setPinned(false, body: 0)
        none.setPinned(false, body: 0)
        all.endHand(.grab, body: 0)
        none.endHand(.grab, body: 0)
        let solvedAll = all.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
        let solvedNone = none.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
        XCTAssertNil(solvedAll.failure)
        XCTAssertNil(solvedNone.failure)
        XCTAssertEqual(all.bodies[0].kernel.state.positions, none.bodies[0].kernel.state.positions)
        XCTAssertEqual(all.bodies[0].kernel.state.velocities, none.bodies[0].kernel.state.velocities)
        XCTAssertEqual(all.productBodyReadings(windowIDs: [42]), none.productBodyReadings(windowIDs: [42]))
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: PhysicsSettings(),
                                         obstacles: ObstacleSnapshot(windows: [obstacle]))
        XCTAssertEqual(scene.snapshot().bodies[0].contactNormals, initialNone[0].contactNormals)
        XCTAssertEqual(scene.snapshot().bodies[0].areaResidual, initialNone[0].areaResidual)
    }

    func testN2WindowIDsSurviveRemovalCompactionAndStreaming() throws {
        let a = BoardRect(x: 2, y: 2, width: 0.3, height: 0.2)
        let b = BoardRect(x: 4, y: 2, width: 0.3, height: 0.2)
        let scene = try World2FixedScene(bodies: [], settings: PhysicsSettings(),
                                         obstacles: ObstacleSnapshot(windows: [
                                            WindowObstacle(id: 10, frame: a), WindowObstacle(id: 20, frame: b)
                                         ]))
        XCTAssertEqual(scene.snapshot().windows.map(\.id), [10, 20])
        let b1 = BoardRect(x: 4.02, y: 2, width: 0.31, height: 0.2)
        let c = BoardRect(x: 6, y: 2, width: 0.3, height: 0.2)
        let first = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 20, frame: b1, previousFrame: b), WindowObstacle(id: 30, frame: c)
        ]))
        XCTAssertEqual(first.windows.map(\.id), [20, 30])
        XCTAssertEqual(first.windows.map(\.keyframeCount), [2, 1])
        assertSameFrame(first.windows[0].frame, b1)
        assertSameFrame(first.windows[1].frame, c)
        let b2 = BoardRect(x: 4.04, y: 2, width: 0.32, height: 0.2)
        let second = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 30, frame: c, previousFrame: c),
            WindowObstacle(id: 20, frame: b2, previousFrame: b1)
        ]))
        XCTAssertEqual(second.windows.map(\.id), [20, 30])
        XCTAssertEqual(second.windows.map(\.keyframeCount), [2, 2])
        assertSameFrame(second.windows[0].frame, b2)
        let beforeReject = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 1.0 / 240.0, commands: [.pause],
                                            obstacles: ObstacleSnapshot(windows: [
                                                WindowObstacle(id: 20, frame: b2), WindowObstacle(id: 20, frame: c)
                                            ])))
        XCTAssertEqual(scene.snapshot(), beforeReject)
        let last = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 30, frame: c, previousFrame: c)
        ]))
        XCTAssertEqual(last.windows.map(\.id), [30])
        assertSameFrame(last.windows[0].frame, c)
    }

    func testN2DiscontinuityAndPauseResumeReinsertAtCommittedBoundary() throws {
        let a = BoardRect(x: 2, y: 2, width: 0.3, height: 0.2)
        let b = BoardRect(x: 2.02, y: 2, width: 0.3, height: 0.2)
        let c = BoardRect(x: 2.04, y: 2, width: 0.3, height: 0.2)
        let scene = try World2FixedScene(bodies: [], settings: PhysicsSettings(),
                                         obstacles: ObstacleSnapshot(windows: [WindowObstacle(id: 5, frame: a)]))
        let moved = try scene.step(realElapsed: 1.0 / 240.0, obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 5, frame: b, previousFrame: a)
        ]))
        XCTAssertEqual(moved.windows[0].keyframeCount, 2)
        let noStep = try scene.step(realElapsed: 0, obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 5, frame: c, previousFrame: b)
        ]))
        assertSameFrame(noStep.windows[0].frame, b)
        let discontinuous = try scene.step(realElapsed: 1.0 / 240.0,
                                           obstacles: ObstacleSnapshot(windows: [
                                            WindowObstacle(id: 5, frame: c, previousFrame: b)
                                           ]), obstacleDiscontinuity: true)
        assertSameFrame(discontinuous.windows[0].frame, c)
        XCTAssertEqual(discontinuous.windows[0].keyframeCount, 1)
        let d = BoardRect(x: 2.06, y: 2, width: 0.3, height: 0.2)
        _ = try scene.step(realElapsed: 0, commands: [.pause], obstacles: ObstacleSnapshot(windows: [
            WindowObstacle(id: 5, frame: d, previousFrame: c)
        ]))
        let resumed = try scene.step(realElapsed: 1.0 / 240.0, commands: [.resume],
                                     obstacles: ObstacleSnapshot(windows: [
                                        WindowObstacle(id: 5, frame: d, previousFrame: c)
                                     ]))
        assertSameFrame(resumed.windows[0].frame, d)
        XCTAssertEqual(resumed.windows[0].keyframeCount, 1)
    }

    func testInitiallyOverlappingBodiesAreExcludedAcrossLayers() throws {
        let asset = try roundAsset()
        let bodies = [World2FixedScene.InitialBody(id: 1, asset: asset, layer: .normal),
                      World2FixedScene.InitialBody(id: 2, asset: asset, layer: .behind)]
        let scene = try World2FixedScene(bodies: bodies, settings: PhysicsSettings())
        XCTAssertEqual(scene.snapshot().pairs.map(\.state), [.excluded])
        XCTAssertEqual(scene.snapshot().activeCrossContactRows, 0)
        let frame = try scene.step(realElapsed: 1.0 / 60.0, maxSubsteps: 4)
        XCTAssertEqual(frame.bodies.count, 2)
        XCTAssertEqual(frame.pairs.map(\.state), [.excluded])
        XCTAssertEqual(frame.substeps, 4)
        XCTAssertEqual(frame.worldTime, 1.0 / 60.0, accuracy: 1e-12)
        XCTAssertThrowsError(try World2FixedScene(
            bodies: [World2FixedScene.InitialBody(id: 1, asset: asset),
                     World2FixedScene.InitialBody(id: 2, asset: asset)],
            settings: PhysicsSettings()
        ))
    }

    func testNearSameLayerBodiesProduceCrossContactRows() throws {
        let asset = try roundAsset()
        let standard = asset.keyframes.standard
        let width = standard.map(\.x).max()! - standard.map(\.x).min()!
        let gap = SelfContactBarrier.activationDistance * 0.5
        let scene = try World2FixedScene(
            bodies: [.init(id: 11, asset: asset),
                     .init(id: 12, asset: asset, offset: Vector2(x: width + gap, y: 0))],
            settings: PhysicsSettings()
        )
        let initial = scene.snapshot()
        XCTAssertEqual(initial.pairs.map(\.state), [.admitted])
        XCTAssertGreaterThan(initial.activeCrossContactRows, 0)
    }

    func testSeparatedSameLayerPairAdmitsAndLayerSwitchChangesFilter() throws {
        let asset = try roundAsset()
        let standard = asset.keyframes.standard
        let width = standard.map(\.x).max()! - standard.map(\.x).min()!
        let scene = try World2FixedScene(
            bodies: [World2FixedScene.InitialBody(id: 3, asset: asset),
                     World2FixedScene.InitialBody(id: 4, asset: asset,
                                                  offset: Vector2(x: width + 0.01, y: 0))],
            settings: PhysicsSettings()
        )
        XCTAssertEqual(scene.snapshot().pairs.map(\.state), [.admitted])
        let front = try scene.step(realElapsed: 1.0 / 240.0,
                                   commands: [.setLayer(ids: [4], layer: .front)])
        XCTAssertEqual(front.bodies.map(\.layer), [.normal, .front])
        XCTAssertEqual(front.pairs.map(\.state), [.excluded])
        let restored = try scene.step(realElapsed: 1.0 / 240.0,
                                      commands: [.setLayer(ids: [4], layer: .normal)])
        XCTAssertEqual(restored.pairs.map(\.state), [.admitted])
    }

    func testManualOnceLayerReturnsWhenRetreatIsDisabled() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 5, asset: asset)], settings: settings)
        _ = try scene.step(realElapsed: 1.0 / 240.0,
                           commands: [.setLayer(ids: [5], layer: .front, sticky: false)])
        let moved = try XCTUnwrap(scene.renderSnapshotBalloons().first)
        XCTAssertEqual(moved.layer, .front)
        XCTAssertFalse(moved.layerIsExplicit)
        _ = try scene.step(realElapsed: 1.0 / 240.0,
                           commands: [.setRetreatDisabled(id: 5, disabled: true)])
        let returned = try XCTUnwrap(scene.renderSnapshotBalloons().first)
        XCTAssertEqual(returned.layer, .normal)
        XCTAssertTrue(returned.retreatDisabled)
        XCTAssertFalse(returned.layerIsExplicit)
    }

    func testFrameTimeScalePauseAndInvalidMutationBatchAreAtomic() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.timeScale = 2
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings)
        let first = try scene.step(realElapsed: 1.0 / 60.0, maxSubsteps: 4)
        XCTAssertEqual(first.tick, 1)
        XCTAssertEqual(first.substeps, 4)
        XCTAssertEqual(first.advancedTime, 1.0 / 60.0, accuracy: 1e-12)
        XCTAssertEqual(first.worldTime, 1.0 / 60.0, accuracy: 1e-12)
        XCTAssertEqual(first.effectiveTimeScale, 2)
        XCTAssertEqual(first.achievedTimeScale, 1, accuracy: 1e-12)

        let paused = try scene.step(realElapsed: 1.0 / 60.0, commands: [.pause])
        XCTAssertEqual(paused.tick, 2)
        XCTAssertEqual(paused.substeps, 0)
        XCTAssertEqual(paused.worldTime, first.worldTime)
        var slowed = settings
        slowed.timeScale = 0.5
        let resumed = try scene.step(realElapsed: 1.0 / 60.0,
                                     commands: [.applySettings(slowed), .resume])
        XCTAssertEqual(resumed.advancedTime, 1.0 / 240.0, accuracy: 1e-12)
        XCTAssertEqual(resumed.substeps, 1)
        XCTAssertEqual(resumed.tick, 3)

        let beforeRejection = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 1.0 / 60.0,
                                            commands: [.pause, .addBalloon(shape: .heart, color: .ice, count: 1)]))
        XCTAssertThrowsError(try scene.step(realElapsed: 1.0 / 60.0,
                                            commands: [.removeBalloon(id: 999)]))
        XCTAssertEqual(scene.snapshot(), beforeRejection)
    }

    func testN1BirthQueueRemovalCompactionAndStableIDs() throws {
        let asset = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [], settings: settings, assets: [asset])
        XCTAssertTrue(scene.snapshot().bodies.isEmpty)
        XCTAssertFalse(scene.hasPendingBirths)
        let born = try scene.step(realElapsed: 0, commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        XCTAssertEqual(born.bodies.map(\.id), [1, 2])
        XCTAssertTrue(scene.hasPendingBirths)
        XCTAssertEqual(born.pairs.map(\.state), [.deferred])
        XCTAssertTrue(born.bodies.allSatisfy { $0.totalMoles > 0 && $0.shape == .round })
        let queued = try scene.step(realElapsed: 0)
        XCTAssertEqual(queued.bodies.map(\.id), [1, 2, 3])
        XCTAssertFalse(scene.hasPendingBirths)
        XCTAssertTrue(queued.pairs.allSatisfy { $0.state == .deferred })
        let removing = try scene.step(realElapsed: 0, commands: [.removeBalloon(id: 2)])
        XCTAssertEqual(removing.bodies.map(\.isRemoving), [false, true, false])
        let removed = try scene.step(realElapsed: 1.0 / 240.0)
        XCTAssertEqual(removed.bodies.map(\.id), [1, 3])
        let switched = try scene.step(realElapsed: 1.0 / 240.0,
                                      commands: [.setLayer(ids: [3], layer: .front)])
        XCTAssertEqual(switched.bodies.map(\.layer), [.normal, .front])
        let newBirth = try scene.step(realElapsed: 0,
                                      commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        XCTAssertEqual(newBirth.bodies.map(\.id), [1, 3, 4])
        XCTAssertEqual(newBirth.pairs.last?.state, .excluded)
    }

    func testQ73PhysicalSizeKeepsCentroidVelocityAndStandardGasRatio() throws {
        let asset = try roundAsset()
        let base = try World2FixedScene(bodies: [], settings: PhysicsSettings(), assets: [asset])
        let baseline = try base.step(realElapsed: 0,
                                     commands: [.addBalloon(shape: .round, color: .ice, count: 1)]).bodies[0]
        var settings = PhysicsSettings()
        settings.globalSizeScale = 2
        settings.shapeSizeScale[BalloonShape.round.rawValue] = 1.5
        let scene = try World2FixedScene(bodies: [], settings: settings, assets: [asset])
        let born = try scene.step(realElapsed: 0,
                                  commands: [.addBalloon(shape: .round, color: .ice, count: 1)]).bodies[0]
        XCTAssertEqual(born.id, 1)
        XCTAssertEqual(born.sizeScale, 3)
        let baselineWidth = baseline.boundaryPositions.map(\.x).max()! - baseline.boundaryPositions.map(\.x).min()!
        let bornWidth = born.boundaryPositions.map(\.x).max()! - born.boundaryPositions.map(\.x).min()!
        XCTAssertEqual(bornWidth / baselineWidth, 3, accuracy: 1e-9)
        let moving = try scene.step(realElapsed: 1.0 / 240.0).bodies[0]
        let centroid = moving.boundaryPositions.reduce(Vector2.zero, +) * (1.0 / Double(moving.boundaryPositions.count))
        XCTAssertTrue(moving.boundaryVelocities.contains { $0.length > 0 })
        let resized = try scene.step(realElapsed: 0, commands: [.setSizeMultiplier(id: 1, value: 2)]).bodies[0]
        XCTAssertEqual(resized.sizeScale, 6)
        XCTAssertEqual(resized.sizeMultiplier, 2)
        let newCentroid = resized.boundaryPositions.reduce(Vector2.zero, +) * (1.0 / Double(resized.boundaryPositions.count))
        XCTAssertEqual(newCentroid.x, centroid.x, accuracy: 1e-10)
        XCTAssertEqual(newCentroid.y, centroid.y, accuracy: 1e-10)
        for (old, new) in zip(moving.boundaryPositions, resized.boundaryPositions) {
            XCTAssertEqual(new.x - centroid.x, 2 * (old.x - centroid.x), accuracy: 1e-9)
            XCTAssertEqual(new.y - centroid.y, 2 * (old.y - centroid.y), accuracy: 1e-9)
        }
        XCTAssertEqual(resized.boundaryVelocities, moving.boundaryVelocities)
        XCTAssertEqual(resized.totalMoles / resized.standardMoles,
                       moving.totalMoles / moving.standardMoles, accuracy: 1e-10)
        var future = settings
        future.globalSizeScale = 1
        future.shapeSizeScale[BalloonShape.round.rawValue] = 1
        let unchanged = try scene.step(realElapsed: 0, commands: [.applySettings(future)]).bodies[0]
        XCTAssertEqual(unchanged.sizeScale, 6)
        let secondResize = try scene.step(realElapsed: 0,
                                          commands: [.setSizeMultiplier(id: 1, value: 4)]).bodies[0]
        XCTAssertEqual(secondResize.sizeScale, 12)
        let rejected = scene.snapshot()
        XCTAssertThrowsError(try scene.step(realElapsed: 0,
                                            commands: [.pause, .setSizeMultiplier(id: 1, value: .nan)]))
        XCTAssertEqual(scene.snapshot(), rejected)
        let advanced = try scene.step(realElapsed: 1.0 / 240.0).bodies[0]
        XCTAssertEqual(advanced.id, 1)
        XCTAssertEqual(advanced.sizeScale, 12)
    }

    func testQ73WorldReplacementPreservesScheduledGasAndPerParticleMassPath() throws {
        let asset = try roundAsset()
        let first = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var world = try World(bodies: [first])
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        let registration = try WorldGasRegistration.make(file: file)
        world.registerGas(body: 0, registration: registration, tied: false, molePath: true,
                          knotThickness: WorldMassDistribution.productKnotThickness, perParticle: true)
        try world.setNextGas(.helium)
        world.gasInflateOnce(body: 0)
        let beforeCell = world.gas.cell(0)!
        let pending = world.gas.channels[0].remaining(after: world.inputTime)
        XCTAssertGreaterThan(pending, 0)
        let scaled = try World2ProductProbe.scaledAsset(asset, by: 2)
        var replacement = try World2ProductProbe.makeKernel(asset: scaled, latexMass: PhysicsSettings().latex.latexMass)
        let oldState = world.bodies[0].kernel.state
        let center = oldState.positions.prefix(asset.vertexCount).reduce(Vec2.zero, +) / Double(asset.vertexCount)
        replacement.state.positions = oldState.positions.map { center + ($0 - center) * 2 }
        replacement.state.velocities = oldState.velocities
        let scaledFile = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(scaled))
        let scaledRegistration = try WorldGasRegistration.make(file: scaledFile)
        try world.replaceBodySize(at: 0, kernel: replacement, registration: scaledRegistration)
        let afterCell = world.gas.cell(0)!
        let capacityRatio = afterCell.standardMoles / beforeCell.standardMoles
        XCTAssertEqual(afterCell.moles / afterCell.standardMoles,
                       beforeCell.moles / beforeCell.standardMoles, accuracy: 1e-10)
        XCTAssertEqual(world.gas.channels[0].remaining(after: world.inputTime), pending * capacityRatio,
                       accuracy: 1e-10)
        XCTAssertEqual(afterCell.tied, beforeCell.tied)
        XCTAssertNotNil(afterCell.distribution)
        XCTAssertEqual(afterCell.weightRatios?.count, oldState.positions.count)
        XCTAssertEqual(world.bodies[0].kernel.state.velocities, oldState.velocities)
        let stepped = world.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
        XCTAssertNil(stepped.failure)
        XCTAssertGreaterThan(world.gas.cell(0)!.mixture.components.first { $0.species.id == "helium" }?.moles ?? 0, 0,
                             "a pending puff keeps its species after physical size replacement")
    }

    func testN4GasAndPressureInputWorkPartitionByBody() throws {
        let asset = try roundAsset()
        let first = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var second = first
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 1, y: 0) }
        var world = try World(bodies: [first, second])
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        let registration = try WorldGasRegistration.make(file: file)
        for body in 0..<2 {
            world.registerGas(body: body, registration: registration, tied: false, molePath: true,
                              knotThickness: WorldMassDistribution.productKnotThickness, perParticle: true)
        }
        world.enableEnvironment(gravity: .zero)
        try world.setEnvironment(pressure: world.gas.settings.ambientPressure * 1.1)
        var firstInput = WorldGasPieceInput()
        firstInput.total = registration.standardMoles * 0.001
        var secondInput = WorldGasPieceInput()
        secondInput.total = registration.standardMoles * 0.002
        let inputs: [WorldGasPieceInput?] = [firstInput, secondInput]
        let positions = world.bodies.map(\.kernel.state.positions)
        let h = 1.0 / 240.0
        let gasAll = world.gasInputWork(x1: positions, h: h, inputs: inputs)
        let gasFirst = world.gasInputWork(x1: positions, h: h, inputs: inputs, bodyIndices: [0])
        let gasSecond = world.gasInputWork(x1: positions, h: h, inputs: inputs, bodyIndices: [1])
        XCTAssertGreaterThan(abs(gasFirst) + abs(gasSecond), 1e-12)
        XCTAssertEqual(gasFirst + gasSecond, gasAll, accuracy: 1e-10)
        let mediumAll = try XCTUnwrap(world.mediumRecord(x0: positions, x1: positions, h: h,
                                                          inputs: inputs, gravity: .zero, ledger: true))
        let mediumFirst = try XCTUnwrap(world.mediumRecord(x0: positions, x1: positions, h: h,
                                                            inputs: inputs, gravity: .zero, ledger: true,
                                                            bodyIndices: [0]))
        let mediumSecond = try XCTUnwrap(world.mediumRecord(x0: positions, x1: positions, h: h,
                                                             inputs: inputs, gravity: .zero, ledger: true,
                                                             bodyIndices: [1]))
        XCTAssertGreaterThan(abs(mediumFirst.mediumChangeWork) + abs(mediumSecond.mediumChangeWork), 1e-12)
        XCTAssertEqual(mediumFirst.mediumChangeWork + mediumSecond.mediumChangeWork,
                       mediumAll.mediumChangeWork, accuracy: 1e-10)
    }

    func testN4VariableMassRowsPartitionUniformAndPerParticlePaths() throws {
        let asset = try roundAsset()
        var first = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        first.state.velocities = first.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
        var second = first
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 1, y: 0) }
        var world = try World(bodies: [first, second])
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        let registration = try WorldGasRegistration.make(file: file)
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        world.registerGas(body: 1, registration: registration, tied: true, molePath: true,
                          knotThickness: WorldMassDistribution.productKnotThickness, perParticle: true)
        _ = world.applyGasMassUpdate() // Synchronize each registered mass before changing its gas species.
        try world.setGas(.helium, body: 0)
        try world.setGas(.carbonDioxide, body: 1)
        func kinetic(_ state: ParticleState) -> Double {
            state.velocities.indices.reduce(0.0) { sum, p in
                sum + (state.inverseMasses[p] > 0
                    ? 0.5 * state.velocities[p].lengthSquared / state.inverseMasses[p] : 0.0)
            }
        }
        let before = world.bodies.map { kinetic($0.kernel.state) }
        let change = world.applyGasMassUpdate()
        let after = world.bodies.map { kinetic($0.kernel.state) }
        XCTAssertLessThan(change.byBody[0].outflow, 0)
        XCTAssertGreaterThan(change.byBody[1].loss, 0)
        XCTAssertEqual(change.byBody.reduce(0.0) { $0 + $1.loss }, change.loss, accuracy: 1e-12)
        XCTAssertEqual(change.byBody.reduce(0.0) { $0 + $1.outflow }, change.outflow, accuracy: 1e-12)
        for body in 0..<2 {
            XCTAssertEqual(after[body] - before[body] + change.byBody[body].loss - change.byBody[body].outflow,
                           0, accuracy: 1e-12)
        }
    }

    func testFixedSubstepRemainderCarriesOnlyFractionalTime() throws {
        let scene = try World2FixedScene(bodies: [.init(id: 8, asset: roundAsset())],
                                         settings: PhysicsSettings())
        let first = try scene.step(realElapsed: 1.0 / 480.0)
        XCTAssertEqual(first.substeps, 0)
        XCTAssertEqual(first.worldTime, 0)
        XCTAssertEqual(first.timeRemainder, 1.0 / 480.0, accuracy: 1e-12)
        let second = try scene.step(realElapsed: 1.0 / 480.0)
        XCTAssertEqual(second.substeps, 1)
        XCTAssertEqual(second.worldTime, 1.0 / 240.0, accuracy: 1e-12)
        XCTAssertEqual(second.timeRemainder, 0, accuracy: 1e-12)
        let capped = try scene.step(realElapsed: 1.0 / 30.0, maxSubsteps: 4)
        XCTAssertEqual(capped.substeps, 4)
        XCTAssertEqual(capped.advancedTime, 1.0 / 60.0, accuracy: 1e-12)
        XCTAssertEqual(capped.timeRemainder, 0, accuracy: 1e-12)
    }
}
