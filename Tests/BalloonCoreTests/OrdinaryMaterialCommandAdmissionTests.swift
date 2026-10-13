import Foundation
import XCTest
@testable import BalloonCore

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
final class OrdinaryMaterialCommandAdmissionTests: XCTestCase {
    func testCurrentUnsupportedTransitionRefusesBeforeSettingsOrMeshMutation() throws {
        let recipe = try self.recipe(); var invalid=settings(); invalid.softness=101
        let world=self.world(recipe, settings: invalid), before=world.materialPreflightState
        assertAdmissionRefusal(try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.applySettings(settings())] + birthBatch(recipe)))
        XCTAssertEqual(world.settings, invalid); XCTAssertEqual(world.materialPreflightState, before)
        XCTAssertEqual(world.balloonCount, 0); XCTAssertNil(world.firstProvenanceFrameFailure)
        XCTAssertTrue(world.provenancePhaseEvents.isEmpty)
    }

    func testReplayedEnvelopeDiscardsUnsupportedControlAndAcceptsFollowingCommand() throws {
        let recipe=try self.recipe(), world=self.world(recipe, settings: settings())
        let first=try world.step(realElapsed: 0, obstacles: obstacles, commands: birthBatch(recipe))
        let id=try XCTUnwrap(first.balloons.first?.id)
        let replay: [WorldCommand] = [.ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth,
            requestedCount: 0, replaceAll: false)), .setNeckSoftnessOverride(id: id, value: 70),
            .ordinaryCommandFence(revision: 1), .setColor(id: id, color: .cream)]
        let next=try world.step(realElapsed: 0, obstacles: obstacles, commands: replay)
        XCTAssertEqual(next.balloons.first?.color, .cream); XCTAssertEqual(next.balloons.first?.neckSoftnessDefault, 50)
        XCTAssertNil(next.balloons.first?.neckSoftnessOverride); XCTAssertNil(world.firstProvenanceFrameFailure)
    }

    func testPendingUnclosedMaterialBatchRejectsSettingsBeforeConsumption() throws {
        let recipe=try self.recipe(), world=self.world(recipe, settings: settings())
        _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.registerMesh(recipe.sourceBoundAsset),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 2, replaceAll: false)), positioned()])
        let before=world.materialPreflightState; var invalid=settings(); invalid.softness=101
        assertAdmissionRefusal(try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.setNextGas(species: .helium), .applySettings(invalid)]))
        XCTAssertEqual(world.materialPreflightState, before); XCTAssertEqual(world.settings, settings())
        XCTAssertEqual(world.balloonCount, 0); XCTAssertNil(world.firstProvenanceFrameFailure)
        let completed=try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [positioned(), .ordinaryCommandFence(revision: 1)])
        XCTAssertEqual(completed.balloons.count, 2); XCTAssertEqual(completed.ordinaryBirthProgress?.phase, .succeeded)
        XCTAssertTrue(completed.balloons.allSatisfy { $0.dominantSpecies == .air })
    }
    private func recipe() throws -> LocalNeckMaterialRecipe {
        let root = URL(fileURLWithPath: try XCTUnwrap(
            ProcessInfo.processInfo.environment["ORDINARY_MATERIAL_RESOURCES"]))
        let recipe = try LocalNeckMaterialRecipe.prepare(
            indexData: Data(contentsOf: root.appendingPathComponent("NC7/accepted-index.json")),
            resourceData: Data(contentsOf: root.appendingPathComponent("NC7/assets/round.nc7geometry.json")),
            family: "round", policy: .current1xSingleBodyV1)
        XCTAssertEqual(recipe.archiveIdentity.resourceSHA256,
            "77787f0a5698d1362bb39d6e70983a269cc1e7e4dadc169d2f97ffcd045e9a81")
        return recipe
    }

    private func settings() -> PhysicsSettings {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.softness = 50
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        settings.shapeSizeScale = [:]
        settings.globalSizeScale = 1
        settings.shapeNeckSoftnessDefault = [:]
        return settings
    }

    private var obstacles: ObstacleSnapshot {
        .init(timestamp: 0, displays: [.init(id: 1,
            frame: .init(x: 0, y: 0, width: 4, height: 4))], windows: [])
    }

    private func world(_ recipe: LocalNeckMaterialRecipe, settings: PhysicsSettings) -> PhysicsWorld {
        PhysicsWorld(settings: settings, rng: RandomSource(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(recipe)])
    }

    private func positioned(neck: Double = 50, size: Double = 1) -> WorldCommand {
        .positionedBirth(shape: .round, color: .ice, placement: .init(
            position: .init(x: 2, y: 2), layer: .normal,
            neckSoftnessDefault: neck, sizeScale: size))
    }

    private func birthBatch(_ recipe: LocalNeckMaterialRecipe,
                            request: WorldCommand? = nil) -> [WorldCommand] {
        [.registerMesh(recipe.sourceBoundAsset), .setNextGas(species: .air),
         .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth,
            requestedCount: 1, replaceAll: false)),
         request ?? positioned(), .ordinaryCommandFence(revision: 1)]
    }

    private func restore(_ recipe: LocalNeckMaterialRecipe,
                         descriptor: OrdinaryMaterialArchive?, captured: Double,
                         override: Double? = nil) throws -> WorldCommand {
        let (_, gas) = try MeshInstantiation.makeBalloon(asset: recipe.sourceBoundAsset)
        return .restoreBalloon(shape: .round, color: .ice, position: .init(x: 2, y: 2),
            fill: 1, species: .air, tied: true, autoInflating: false, layer: .normal,
            neckSoftnessOverride: override, neckSoftnessDefault: captured,
            sizeScale: 1, sizeMultiplier: 1, ordinaryGasArchive: gas.ordinaryArchive,
            ordinaryMaterialArchive: descriptor)
    }

    private func archiveBatch(_ recipe: LocalNeckMaterialRecipe,
                              request: WorldCommand) -> [WorldCommand] {
        [.registerMesh(recipe.sourceBoundAsset),
         .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .archive,
            requestedCount: 1, replaceAll: false)),
         request, .ordinaryCommandFence(revision: 1)]
    }

    private func assertAdmissionRefusal<T>(_ operation: @autoclosure () throws -> T,
                                          file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try operation(), file: file, line: line) { error in
            XCTAssertTrue(error is OrdinaryMaterialCommandFailure,
                "Expected recoverable admission refusal, got \(error)", file: file, line: line)
        }
    }

    private struct OwnerState: Equatable {
        let body: ObjectIdentifier
        let gas: ObjectIdentifier
        let generation: UInt64
        let incarnation: UUID
        let material: OrdinaryMaterialArchive?
        let words: [UInt64]
        let optionalWords: [UInt64?]
        let localRest: [Int: Double]
        let standardStrain: [Int: Double]
        let references: [LocalNeckThermodynamicReference?]
        let inventory: Ordinary1xGasArchive
    }

    private func ownerState(_ body: SoftBalloon, _ gas: GasNetwork) -> OwnerState {
        var values = body.positions.flatMap { [$0.x, $0.y] }
        values += body.velocities.flatMap { [$0.x, $0.y] }
        values += body.masses + body.latexMassPerVertex + body.restEdgeLengths + [body.latexMass]
        values += gas.standardMolesPerChamber
        for region in body.regions {
            values += [region.deflatedArea, region.standardArea, region.standardVolume,
                region.volumeCoefficient, region.lambdaStd, region.thicknessScale,
                region.perimeter0, region.area, region.perimeter, region.moles, region.liquidVolume]
        }
        return .init(body: ObjectIdentifier(body), gas: ObjectIdentifier(gas),
            generation: body.provenanceCommittedGeneration, incarnation: body.provenanceIncarnation,
            material: body.ordinaryMaterialArchive, words: values.map(\.bitPattern),
            optionalWords: body.regions.flatMap { [$0.targetArea?.bitPattern, $0.mechanicalPerimeter0?.bitPattern] },
            localRest: body.localNeckRestLengths, standardStrain: body.localNeckStandardStrain,
            references: body.regions.map(\.localMaterialReference), inventory: gas.ordinaryArchive)
    }

    func testMixedColorAndUnsupportedNeckRefusesBeforeFrameOwnershipAndRecovers() throws {
        let recipe = try self.recipe(), world = self.world(recipe, settings: settings())
        let initial = try world.step(realElapsed: 0, obstacles: obstacles, commands: birthBatch(recipe))
        let id = try XCTUnwrap(initial.balloons.first?.id)
        let body = try XCTUnwrap(world.body(of: id)), gas = try XCTUnwrap(world.gasNetwork(of: id))
        let owner = ownerState(body, gas), queue = world.materialPreflightState
        let configured = world.settings, options = world.materialGlobalOptions
        world.provenanceFailureInjector = { _, _ in nil }
        let phases = world.provenancePhaseEvents
        let commands: [WorldCommand] = [.setColor(id: id, color: .rose),
            .setNeckSoftnessOverride(id: id, value: 70)]

        assertAdmissionRefusal(try OrdinaryMaterialCommandAdmission.project(
            commands, from: world.ordinaryMaterialCommandState))
        assertAdmissionRefusal(try world.step(realElapsed: 0, obstacles: obstacles, commands: commands))

        XCTAssertNil(world.firstProvenanceFrameFailure)
        XCTAssertNil(body.provenanceFailureReason)
        XCTAssertNil(body.provenanceFirstFailureWitness)
        XCTAssertEqual(world.balloonCount, 1)
        XCTAssertEqual(world.settings, configured)
        XCTAssertEqual(world.materialPreflightState, queue)
        XCTAssertEqual(world.provenancePhaseEvents, phases)
        XCTAssertEqual(ownerState(body, gas), owner)
        XCTAssertTrue(world.body(of: id) === body)
        XCTAssertTrue(world.gasNetwork(of: id) === gas)
        XCTAssertEqual(world.materialGlobalOptions.softness, options.softness)
        XCTAssertEqual(world.materialGlobalOptions.tensionScale, options.tensionScale)
        XCTAssertEqual(world.materialGlobalOptions.beta, options.beta)
        XCTAssertEqual(world.materialGlobalOptions.isRigid, options.isRigid)

        let unchanged = try world.step(realElapsed: 0, obstacles: obstacles, commands: [])
        XCTAssertEqual(unchanged.balloons, initial.balloons)
        XCTAssertEqual(unchanged.tick, initial.tick + 1)
        XCTAssertEqual(unchanged.ordinaryPublication, initial.ordinaryPublication + 1)
        XCTAssertEqual(unchanged.simTime, initial.simTime)
        let accepted = try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.setColor(id: id, color: .cream), .setNeckSoftnessOverride(id: id, value: 50)])
        XCTAssertEqual(accepted.balloons.first?.color, .cream)
        XCTAssertEqual(accepted.balloons.first?.neckSoftnessOverride, 50)
        XCTAssertEqual(ownerState(body, gas), owner)
        XCTAssertNil(world.firstProvenanceFrameFailure)
    }

    func testProjectedSettingsBeforeBirthDetermineAdmission() throws {
        let recipe = try self.recipe()
        var initial = settings(); initial.shapeNeckSoftnessDefault["round"] = 70
        var admitted = settings(); admitted.shapeSizeScale["round"] = 0.5
        let world = self.world(recipe, settings: initial)
        let commands: [WorldCommand] = [.registerMesh(recipe.sourceBoundAsset),
            .applySettings(admitted), .addBalloon(shape: .round, color: .ice, count: 1)]
        let projected = try OrdinaryMaterialCommandAdmission.project(commands,
            from: world.ordinaryMaterialCommandState)
        XCTAssertEqual(projected.settings, admitted)
        XCTAssertEqual(projected.pending.count, 1)
        XCTAssertTrue(try XCTUnwrap(projected.pending.first).material)
        let frame = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        let balloon = try XCTUnwrap(frame.balloons.first)
        XCTAssertEqual(balloon.neckSoftnessDefault, 50)
        XCTAssertEqual(balloon.sizeScale, 0.5)
        XCTAssertEqual(world.body(of: balloon.id)?.ordinaryMaterialArchive, recipe.archiveIdentity)

        let empty = self.world(recipe, settings: settings())
        let unsupported: [WorldCommand] = [.applySettings(initial),
            .addBalloon(shape: .round, color: .ice, count: 1)]
        assertAdmissionRefusal(try OrdinaryMaterialCommandAdmission.project(unsupported,
            from: empty.ordinaryMaterialCommandState))
        assertAdmissionRefusal(try empty.step(realElapsed: 0, obstacles: obstacles, commands: unsupported))
        XCTAssertEqual(empty.settings, settings())
        XCTAssertEqual(empty.balloonCount, 0)
        XCTAssertFalse(empty.hasPendingBirths)
        XCTAssertNil(empty.firstProvenanceFrameFailure)
    }

    func testRawAddBeforeSettingsUsesFinalBatchPreferences() throws {
        let recipe = try self.recipe()
        var initial = settings(); initial.shapeNeckSoftnessDefault["round"] = 70
        initial.shapeSizeScale["round"] = 2
        var final = settings(); final.shapeSizeScale["round"] = 0.5
        let world = self.world(recipe, settings: initial)
        let commands: [WorldCommand] = [.registerMesh(recipe.sourceBoundAsset),
            .addBalloon(shape: .round, color: .ice, count: 1), .applySettings(final)]
        let projected = try OrdinaryMaterialCommandAdmission.project(commands,
            from: world.ordinaryMaterialCommandState)
        let pending = try XCTUnwrap(projected.pending.first)
        XCTAssertNil(pending.capturedDefault)
        XCTAssertNil(pending.sizeScale)
        XCTAssertEqual(projected.settings, final)
        let frame = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        let balloon = try XCTUnwrap(frame.balloons.first)
        XCTAssertEqual(balloon.neckSoftnessDefault, 50)
        XCTAssertEqual(balloon.sizeScale, 0.5)
        XCTAssertEqual(world.body(of: balloon.id)?.localNeckMaterialSizeScale, 0.5)
        XCTAssertEqual(world.settings, final)
    }

    func testDailyProjectionAndPositionedCoreBirthFreezeExplicitPreferences() throws {
        let recipe = try self.recipe()
        var initial = settings(); initial.shapeSizeScale["round"] = 0.5
        var final = settings(); final.shapeNeckSoftnessDefault["round"] = 70
        final.shapeSizeScale["round"] = 2
        let world = self.world(recipe, settings: initial)
        let daily: [WorldCommand] = [.addBalloon(shape: .round, color: .ice, count: 1), .applySettings(final)]
        let projected = try OrdinaryMaterialCommandAdmission.project(daily,
            from: world.ordinaryMaterialCommandState, dailyPositionedBirths: true)
        let pending = try XCTUnwrap(projected.pending.first)
        XCTAssertEqual(pending.capturedDefault, 50)
        XCTAssertEqual(pending.sizeScale, 0.5)
        XCTAssertEqual(projected.settings, final)
        assertAdmissionRefusal(try OrdinaryMaterialCommandAdmission.project(daily,
            from: world.ordinaryMaterialCommandState))

        let normalized: [WorldCommand] = [.registerMesh(recipe.sourceBoundAsset),
            positioned(neck: 50, size: 0.5), .applySettings(final)]
        let normalizedProjection = try OrdinaryMaterialCommandAdmission.project(normalized,
            from: world.ordinaryMaterialCommandState)
        XCTAssertEqual(normalizedProjection.pending.first?.capturedDefault, pending.capturedDefault)
        XCTAssertEqual(normalizedProjection.pending.first?.sizeScale, pending.sizeScale)
        let frame = try world.step(realElapsed: 0, obstacles: obstacles, commands: normalized)
        let balloon = try XCTUnwrap(frame.balloons.first)
        XCTAssertEqual(balloon.neckSoftnessDefault, 50)
        XCTAssertEqual(balloon.sizeScale, 0.5)
        XCTAssertEqual(world.settings.neckSoftnessDefault(for: "round"), 70)
        XCTAssertEqual(world.body(of: balloon.id)?.ordinaryMaterialArchive, recipe.archiveIdentity)
        XCTAssertNil(world.firstProvenanceFrameFailure)
    }

    func testDescriptorlessNon50RestoreRemainsOrdinaryUnderMaterialBirthPolicy() throws {
        let recipe = try self.recipe()
        var configured = settings(); configured.shapeNeckSoftnessDefault["round"] = 70
        let world = self.world(recipe, settings: configured)
        let request = try restore(recipe, descriptor: nil, captured: 70)
        let commands = archiveBatch(recipe, request: request)
        let projected = try OrdinaryMaterialCommandAdmission.project(commands,
            from: world.ordinaryMaterialCommandState)
        XCTAssertFalse(try XCTUnwrap(projected.pending.first).material)
        var materialConstructions = 0
        world.materialBirthConstructionObserver = { _, _, _ in materialConstructions += 1 }
        let frame = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        let balloon = try XCTUnwrap(frame.balloons.first), body = try XCTUnwrap(world.body(of: balloon.id))
        XCTAssertEqual(balloon.neckSoftnessDefault, 70)
        XCTAssertNil(balloon.ordinaryMaterialArchive)
        XCTAssertNil(body.localNeckMaterialIdentity)
        XCTAssertEqual(materialConstructions, 0)
        let changed = try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.setNeckSoftnessOverride(id: balloon.id, value: 37)])
        XCTAssertEqual(changed.balloons.first?.neckSoftnessOverride, 37)
        XCTAssertTrue(world.body(of: balloon.id) === body)
        XCTAssertNil(body.ordinaryMaterialArchive)
    }

    func testOverride50WithCaptured70AdmittedButClearingOverrideRefuses() throws {
        let recipe = try self.recipe(), world = self.world(recipe, settings: settings())
        let request = try restore(recipe, descriptor: recipe.archiveIdentity, captured: 70, override: 50)
        let commands = archiveBatch(recipe, request: request)
        let projected = try OrdinaryMaterialCommandAdmission.project(commands,
            from: world.ordinaryMaterialCommandState)
        let pending = try XCTUnwrap(projected.pending.first)
        XCTAssertTrue(pending.material)
        XCTAssertEqual(pending.capturedDefault, 70)
        XCTAssertEqual(pending.override, 50)
        let frame = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        let balloon = try XCTUnwrap(frame.balloons.first), body = try XCTUnwrap(world.body(of: balloon.id))
        let gas = try XCTUnwrap(world.gasNetwork(of: balloon.id)), before = ownerState(body, gas)
        XCTAssertEqual(balloon.neckSoftnessDefault, 70)
        XCTAssertEqual(balloon.neckSoftnessOverride, 50)
        XCTAssertEqual(body.ordinaryMaterialArchive, recipe.archiveIdentity)
        _ = try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.setNeckSoftnessOverride(id: balloon.id, value: 50)])
        let clear: [WorldCommand] = [.setNeckSoftnessOverride(id: balloon.id, value: nil)]
        assertAdmissionRefusal(try OrdinaryMaterialCommandAdmission.project(clear,
            from: world.ordinaryMaterialCommandState))
        assertAdmissionRefusal(try world.step(realElapsed: 0, obstacles: obstacles, commands: clear))
        XCTAssertEqual(ownerState(body, gas), before)
        XCTAssertNil(world.firstProvenanceFrameFailure)
        let next = try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.setColor(id: balloon.id, color: .rose)])
        XCTAssertEqual(next.balloons.first?.color, .rose)
        XCTAssertEqual(next.balloons.first?.neckSoftnessDefault, 70)
        XCTAssertEqual(next.balloons.first?.neckSoftnessOverride, 50)

        let empty = self.world(recipe, settings: settings())
        let withoutOverride = archiveBatch(recipe,
            request: try restore(recipe, descriptor: recipe.archiveIdentity, captured: 70))
        var constructions = 0
        empty.materialBirthConstructionObserver = { _, _, _ in constructions += 1 }
        assertAdmissionRefusal(try OrdinaryMaterialCommandAdmission.project(withoutOverride,
            from: empty.ordinaryMaterialCommandState))
        assertAdmissionRefusal(try empty.step(realElapsed: 0, obstacles: obstacles, commands: withoutOverride))
        XCTAssertEqual(constructions, 0)
        XCTAssertEqual(empty.balloonCount, 0)
        XCTAssertFalse(empty.hasPendingBirths)
        XCTAssertNil(empty.firstProvenanceFrameFailure)
    }

    func testUnusedNon50FamilyDefaultsAreAcceptedForLiveMaterialBody() throws {
        let recipe = try self.recipe(), world = self.world(recipe, settings: settings())
        let initial = try world.step(realElapsed: 0, obstacles: obstacles, commands: birthBatch(recipe))
        let id = try XCTUnwrap(initial.balloons.first?.id), body = try XCTUnwrap(world.body(of: id))
        var configured = settings()
        for shape in BalloonShape.allCases where shape != .round {
            configured.shapeNeckSoftnessDefault[shape.rawValue] = 70
        }
        var state = world.ordinaryMaterialCommandState
        state.materialShapes = [.round, .heart, .bunny, .rabbitCookie, .notes]
        let commands: [WorldCommand] = [.applySettings(configured), .setColor(id: id, color: .rose)]
        let projected = try OrdinaryMaterialCommandAdmission.project(commands, from: state)
        XCTAssertEqual(projected.settings, configured)
        XCTAssertTrue(projected.pending.isEmpty)
        let frame = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        XCTAssertEqual(world.settings, configured)
        XCTAssertEqual(frame.balloons.first?.neckSoftnessDefault, 50)
        XCTAssertEqual(frame.balloons.first?.color, .rose)
        XCTAssertTrue(world.body(of: id) === body)
        XCTAssertEqual(body.ordinaryMaterialArchive, recipe.archiveIdentity)
        XCTAssertNil(world.firstProvenanceFrameFailure)
    }

    func testGlobalSoftnessZeroInteriorAndHundredRetainOrdinaryOptions() throws {
        let recipe = try self.recipe()
        for softness in [0.0, 37.0, 100.0] {
            var configured = settings(); configured.softness = softness
            let world = self.world(recipe, settings: configured)
            let commands = birthBatch(recipe)
            let projected = try OrdinaryMaterialCommandAdmission.project(commands,
                from: world.ordinaryMaterialCommandState)
            XCTAssertEqual(projected.settings.softness, softness)
            let frame = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
            let balloon = try XCTUnwrap(frame.balloons.first), body = try XCTUnwrap(world.body(of: balloon.id))
            XCTAssertEqual(world.settings.softness, softness)
            XCTAssertEqual(world.materialGlobalOptions.softness, softness)
            XCTAssertEqual(world.materialGlobalOptions.isRigid, softness == 0)
            XCTAssertEqual(world.materialGlobalOptions.tensionScale,
                softness == 0 ? 1 : softness == 100 ? 0 : SoftnessMapping.tensionScale(softness))
            XCTAssertEqual(world.materialGlobalOptions.beta,
                softness == 0 ? 1 : SoftnessMapping.shapeMatchingBeta(softness))
            XCTAssertEqual(balloon.neckSoftnessDefault, 50)
            XCTAssertEqual(body.ordinaryMaterialArchive, recipe.archiveIdentity)
            XCTAssertEqual(frame.simTime, 0)

            var next = configured; next.softness = 50
            _ = try OrdinaryMaterialCommandAdmission.project([.applySettings(next)],
                from: world.ordinaryMaterialCommandState)
            _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.applySettings(next)])
            XCTAssertEqual(world.settings.softness, 50)
            XCTAssertEqual(world.materialGlobalOptions.softness, softness)
            XCTAssertTrue(world.body(of: balloon.id) === body)
            XCTAssertNil(world.firstProvenanceFrameFailure)
        }
    }
}
#endif
