#if DEBUG && BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import XCTest
@testable import BalloonCore
@testable import BalloonSpace
import BalloonWorld2

/// Actual factory, codec, normalizer, startup-session and coordinator evidence.
/// No NSApplication, screen, SettingsStore, WorldPersistence instance or user store.
final class OrdinaryComposedSeamTests: XCTestCase {
    var resources: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"]!) }
    var obstacles: ObstacleSnapshot { .init(displays: [.init(id: 1, frame: .init(x: 0, y: 0, width: 8, height: 8))]) }
    func appSettings() -> AppSettings {
        var s = NC7StableValidation.defaults(); s.softness = 50; s.gravity = 0
        s.skinLeakEnabled = false; s.nozzleLeakEnabled = false; s.overInflationRecoveryEnabled = false
        s.globalSizeScale = 1; s.shapeSizeScale = [:]; s.shapeNeckSoftnessDefault = [:]
        return s
    }
    func drain(_ world: PhysicsWorld, _ commands: [WorldCommand]) throws -> WorldSnapshot {
        var value = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        for _ in 0..<6 {
            if value.ordinaryBirthProgress?.phase == .succeeded { break }
            value = try world.step(realElapsed: 0, obstacles: obstacles, commands: [])
        }
        XCTAssertEqual(value.ordinaryBirthProgress?.phase, .succeeded)
        return value
    }
    func gasFixture() throws -> (NC7OrdinaryWorldConstruction.Selection, PhysicsWorld, WorldSnapshot) {
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        let world = NC7OrdinaryWorldConstruction.makeWorld(settings: NC7AppliedSettings(settings: appSettings()).physics,
            rng: .init(seed: 7), selection: selection)
        var commands = selection.assets.map { WorldCommand.registerMesh($0) }
        commands += [.setNextGas(species: .air), .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 5, replaceAll: false))]
        for (n, asset) in selection.familyAssets.enumerated() {
            commands.append(.positionedBirth(shape: BalloonShape(rawValue: asset.shape)!, color: .ice,
                placement: .init(position: .init(x: 1 + Double(n), y: 4), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)))
        }
        commands.append(.ordinaryCommandFence(revision: 1))
        return (selection, world, try drain(world, commands))
    }
    func testRegeneratedActualContractProfileIdentityMatchesFinalPins() throws {
        let selection=try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        let (contract, _)=try NC7StableCheckpoint.makeContract(resources: resources, assets: selection.familyAssets)
        let root=URL(fileURLWithPath: ProcessInfo.processInfo.environment["ORDINARY_COMPOSED_SOURCE"]!)
        let declared=try CandidateJSONCodec.decode(Data(contentsOf: root.appendingPathComponent("packaging/NC7Ordinary1xStable-source-pins.json")))
        #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let profile="fluid", key="fluid_toolchain", backend="ordinary1x-local-neck-material-diagnostic-water/1"
        #elseif BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let profile="material", key="toolchain", backend="ordinary1x-local-neck-material/1"
        #else
        let profile="off", key="off_toolchain", backend="ordinary1x-material-off/1"
        #endif
        XCTAssertEqual(contract["sourcePins"], declared["source_pins"])
        XCTAssertEqual(contract["toolchain"], declared[key])
        XCTAssertEqual(contract["compiledBackend"], .text(backend))
        XCTAssertEqual(contract["fluidPolicy"], .text(OrdinaryFluidAppBridge.profileIdentity))
        if case let .array(registry)?=contract["gasRegistry"] {
            XCTAssertEqual(registry.count, OrdinaryFluidAppBridge.compiled ? 5 : 4)
        } else { XCTFail("Missing exact profile registry") }
        print("COMPOSED_CONTRACT_IDENTITY profile=\(profile) sha256=\(try CandidateDigest.canonical(contract))")
    }
    func testFactorySavedWorldNormalizerSecondFactoryFenceAndResize() throws {
        let (selection, first, snapshot) = try gasFixture()
        let saved = try WorldPersistence.savedForOrdinaryCapture(from: snapshot)
        try NC7StableValidation.world(saved)
        let raw = WorldPersistence.restoreCommands(from: saved, available: selection.assets.compactMap { BalloonShape(rawValue: $0.shape) }, colors: [.ice], limit: 200)
        let normalized = try NC7BirthCommandNormalizer.normalize(raw, assets: selection.assets,
            settings: first.settings, obstacles: obstacles, existing: [], resolveDecor: { _ in .none })
        let prepared = NC7OrdinarySubmission.prepare(normalized, revision: 1, replacementArchive: true)
        let second = NC7OrdinaryWorldConstruction.makeWorld(settings: first.settings, rng: .init(seed: 7), selection: selection)
        let restored = try drain(second, selection.assets.map { .registerMesh($0) } + prepared.commands)
        XCTAssertEqual(restored.balloons.count, 5)
        for (old, new) in zip(snapshot.balloons, restored.balloons) {
            XCTAssertEqual(old.ordinaryMaterialArchive, new.ordinaryMaterialArchive)
            XCTAssertEqual(old.ordinaryGasArchive, new.ordinaryGasArchive)
            XCTAssertEqual(first.gasNetwork(of: old.id)?.standardMolesPerChamber, second.gasNetwork(of: new.id)?.standardMolesPerChamber)
            #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
            XCTAssertNotNil(new.ordinaryMaterialArchive)
            #else
            XCTAssertNil(new.ordinaryMaterialArchive)
            #endif
        }
        let id = try XCTUnwrap(restored.balloons.first?.id)
        let resized = try second.step(realElapsed: 0, obstacles: obstacles, commands: [.setSizeMultiplier(id: id, value: 2)])
        XCTAssertEqual(resized.balloons.first?.sizeMultiplier, 2)
        XCTAssertEqual(resized.balloons.first?.ordinaryMaterialArchive, restored.balloons.first?.ordinaryMaterialArchive)
        // Version1 bodies without descriptors never acquire the new material recipe.
        var legacy = saved
        for i in legacy.balloons.indices { legacy.balloons[i].ordinaryMaterialArchive = nil }
        let legacyCommands = WorldPersistence.restoreCommands(from: legacy, available: selection.assets.compactMap { BalloonShape(rawValue: $0.shape) }, colors: [.ice], limit: 200)
        let third = NC7OrdinaryWorldConstruction.makeWorld(settings: first.settings, rng: .init(seed: 8), selection: selection)
        let legacyRestored = try drain(third, selection.assets.map { .registerMesh($0) } + NC7OrdinarySubmission.prepare(legacyCommands, revision: 1, replacementArchive: true).commands)
        XCTAssertTrue(legacyRestored.balloons.allSatisfy { $0.ordinaryMaterialArchive == nil })
    }
    func testRealReleaseCoordinatorHoldJoinCommitTeardownAndLateTermination() throws {
        let (_, _, snapshot) = try gasFixture()
        let saved = try WorldPersistence.savedForOrdinaryCapture(from: snapshot)
        var calls = [String](); let settings = appSettings(); let epoch = UUID()
        let joined = OrdinaryReleaseCoordinator.JoinedContext(epoch: epoch, publication: 3, producerJoined: true)
        let unjoined = OrdinaryReleaseCoordinator.JoinedContext(epoch: epoch, publication: 3, producerJoined: false)
        let commit: (OrdinaryReleaseCoordinator.JoinedContext, AppSettings) throws -> WorldPersistence.SavedWorld = { _, _ in calls.append("commit"); return saved }
        let teardown: (WorldPersistence.SavedWorld) -> Void = { archive in calls.append("teardown"); XCTAssertEqual(archive.balloons.count, 5) }
        _ = OrdinaryReleaseCoordinator.perform(context: joined, alreadyReleased: false, settings: settings,
            heldFailure: .precommitRefused("partial frame"), commit: commit, teardown: teardown)
        _ = OrdinaryReleaseCoordinator.perform(context: unjoined, alreadyReleased: false, settings: settings, commit: commit, teardown: teardown)
        XCTAssertTrue(calls.isEmpty)
        _ = OrdinaryReleaseCoordinator.perform(context: joined, alreadyReleased: false, settings: settings,
            commit: { _, _ in calls.append("failed commit"); throw OrdinaryReleaseCoordinator.BlockReason.commitFailed("injected") }, teardown: teardown)
        XCTAssertEqual(calls, ["failed commit"]); calls.removeAll()
        let result = OrdinaryReleaseCoordinator.perform(context: joined, alreadyReleased: false, settings: settings, commit: commit, teardown: teardown)
        XCTAssertTrue(result.permitsReplacement); XCTAssertEqual(calls, ["commit", "teardown"])
        var state = OrdinaryReleaseCoordinator.TerminationState.prepared; calls.removeAll()
        let held = OrdinaryReleaseCoordinator.prepareTermination(context: joined, alreadyReleased: true, settings: settings,
            state: &state, heldFailure: .precommitRefused("late partial frame"), commit: commit)
        if case .blocked(.persistenceHeld) = held {} else { XCTFail("Late hold bypassed") }
        XCTAssertTrue(calls.isEmpty)
    }
    func testPartialProducerFailureCannotCommitOlderAdmittedArchive() throws {
        let (_, _, priorSnapshot) = try gasFixture()
        let oldArchive = try WorldPersistence.savedForOrdinaryCapture(from: priorSnapshot)
        var hold = OrdinaryPersistenceHold(); var admitted = true; var mutationPending = false; var stopped = false
        let failure = OrdinaryPersistenceBoundary.recordProducerFailure("partially failed live frame", hold: &hold,
            invalidateAdmission: { admitted = false }, markMutationPending: { mutationPending = true }, requestStop: { stopped = true })
        XCTAssertFalse(admitted); XCTAssertTrue(mutationPending); XCTAssertTrue(stopped)
        var wroteOlder = false; var toreDown = false
        let joined = OrdinaryReleaseCoordinator.JoinedContext(epoch: UUID(), publication: 1, producerJoined: true)
        _ = OrdinaryReleaseCoordinator.perform(context: joined, alreadyReleased: false, settings: appSettings(), heldFailure: failure,
            commit: { _, _ in wroteOlder = true; return oldArchive }, teardown: { _ in toreDown = true })
        XCTAssertFalse(wroteOlder); XCTAssertFalse(toreDown)
    }
    func testClosedNamedResourcesWithHostileEarlierHoleEveryMissingAndCorruptPin() throws {
        let root = resources
        let owned = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"]!).appendingPathComponent("closed-selection-" + UUID().uuidString)
        for pin in NC7Ordinary1xDailyEntry.pinnedResources {
            let dst = owned.appendingPathComponent(pin.path)
            try FileManager.default.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contentsOf: root.appendingPathComponent(pin.path)).write(to: dst)
        }
        // A treble masquerading under an earlier-sorted donut filename is distinguishable.
        try Data(contentsOf: root.appendingPathComponent("meshes/treble.balloonmesh")).write(to: owned.appendingPathComponent("meshes/000-donut.balloonmesh"))
        let selected = try NC7OrdinaryWorldConstruction.prepareDaily(resources: owned)
        XCTAssertEqual(selected.holeAssets.map(\.shape), ["donut", "treble"])
        XCTAssertEqual(selected.holeAssets.first, try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("meshes/donut.balloonmesh"))))
        for pin in NC7Ordinary1xDailyEntry.pinnedResources {
            let target = owned.appendingPathComponent(pin.path); let bytes = try Data(contentsOf: target)
            let parked = target.appendingPathExtension("owned-parked")
            try FileManager.default.moveItem(at: target, to: parked)
            XCTAssertThrowsError(try NC7OrdinaryWorldConstruction.prepareDaily(resources: owned), pin.path)
            try FileManager.default.moveItem(at: parked, to: target)
            var corrupt = bytes; corrupt[0] ^= 1; try corrupt.write(to: target)
            XCTAssertThrowsError(try NC7OrdinaryWorldConstruction.prepareDaily(resources: owned), pin.path)
            try bytes.write(to: target)
        }
    }
    func testMaterialNeckCapabilityUsesCapturedDescriptorAndFreshActionSeams() throws {
        let (_, _, snapshot) = try gasFixture()
        var material = try XCTUnwrap(snapshot.balloons.first)
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        XCTAssertNotNil(material.ordinaryMaterialArchive)
        XCTAssertFalse(OrdinaryMaterialControlPolicy.permitsNeckEditing(material))
        XCTAssertFalse(OrdinaryMaterialControlPolicy.permitsNeckOverride(material, value: 49))
        XCTAssertTrue(OrdinaryMaterialControlPolicy.permitsNeckOverride(material, value: 50))
        material.neckSoftnessDefault = 73
        XCTAssertFalse(OrdinaryMaterialControlPolicy.permitsNeckOverride(material, value: nil))
        material.neckSoftnessDefault = 50
        XCTAssertTrue(OrdinaryMaterialControlPolicy.permitsNeckOverride(material, value: nil))
        #endif
        material.ordinaryMaterialArchive = nil; material.neckSoftnessDefault = 73
        XCTAssertTrue(OrdinaryMaterialControlPolicy.permitsNeckEditing(material))
        XCTAssertTrue(OrdinaryMaterialControlPolicy.permitsNeckOverride(material, value: 32))
        XCTAssertTrue(OrdinaryMaterialControlPolicy.permitsNeckOverride(material, value: nil))
        XCTAssertFalse(OrdinaryMaterialControlPolicy.permitsNeckOverride(nil, value: 50))
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ORDINARY_COMPOSED_SOURCE"]!)
        let source = try String(contentsOf: root.appendingPathComponent("Sources/BalloonSpace/ContextMenuController.swift"))
        XCTAssertTrue(source.contains("材料候选支持的颈部柔软度：50"))
        XCTAssertTrue(source.contains("OrdinaryMaterialControlPolicy.permitsNeckEditing(b)"))
        XCTAssertTrue(source.contains("self.snapshot()?.balloons.first { $0.id == id }"))
        XCTAssertEqual(source.components(separatedBy: "snapshot()?.balloons.first { $0.id == sender.tag }").count - 1, 2)
    }

    func testActualSourceConstructorCatchReleaseAndFluidControlSeams() throws {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ORDINARY_COMPOSED_SOURCE"]!)
        let source = try String(contentsOf: root.appendingPathComponent("Sources/BalloonSpace/AppDelegate.swift"))
        func body(_ begin: String, _ end: String) throws -> String {
            let a = try XCTUnwrap(source.range(of: begin)); let b = try XCTUnwrap(source.range(of: end, range: a.upperBound..<source.endIndex))
            return String(source[a.lowerBound..<b.lowerBound])
        }
        let cold = try body("    private func configureWorld()", "    /// 等第一份")
        let resume = try body("    private func reconfigureWorldAfterRelease()", "    /// 组装")
        for text in [cold, resume] {
            let validation = try XCTUnwrap(text.range(of: "validateStartupPlan"))
            let construction = try XCTUnwrap(text.range(of: "NC7OrdinaryWorldConstruction.makeWorld"))
            let mint = try XCTUnwrap(text.range(of: "mintIfSelected"))
            XCTAssertLessThan(validation.lowerBound, construction.lowerBound); XCTAssertLessThan(construction.lowerBound, mint.lowerBound)
        }
        let release = try body("    private func replaceWorldAfterRelease", "    private func reconfigureWorldAfterRelease")
        let daily = String(release.prefix(upTo: try XCTUnwrap(release.range(of: "        #else")).lowerBound))
        XCTAssertTrue(daily.contains("world = nil")); XCTAssertFalse(daily.contains("makeWorld(")); XCTAssertFalse(daily.contains("PhysicsWorld("))
        XCTAssertTrue(source.contains("self.ordinaryFailedFrame = (commands, obstacles, error)"))
        XCTAssertTrue(source.contains("invalidateAdmission: { self.ordinaryRestoreAdmission.invalidate() }"))
        XCTAssertTrue(source.contains("guard self.ordinaryCheckpointFailure == nil else"))
        let queuedPreflight = try XCTUnwrap(source.range(of: "OrdinaryMaterialCommandAdmission.project(commands, from: accepted, dailyPositionedBirths: true)"))
        let normalizer = try XCTUnwrap(source.range(of: "effectiveCommands = try NC7BirthCommandNormalizer.normalize"))
        XCTAssertLessThan(queuedPreflight.lowerBound, normalizer.lowerBound)
        let ipc = try String(contentsOf: root.appendingPathComponent("Sources/BalloonSpace/IPCCommands.swift"))
        XCTAssertTrue(ipc.contains("try self.settingsStore.updateAdmitted"))
        XCTAssertTrue(ipc.contains("try outcome.get()"))
        XCTAssertTrue(source.contains("fluidStartup:")); XCTAssertTrue(source.contains("fluidReady && self.ordinaryRestoreAdmission.canCommit"))
        XCTAssertTrue(source.contains("if ordinaryFluidSession?.isPending == true, let batch = prepared.batch"))
    }
    func testFluidPayloadRefusedByGasProfileAndWorld2BeforeMutation() throws {
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        let asset = selection.familyAssets[0]; let (_, gas) = try MeshInstantiation.makeBalloon(asset: asset)
        let fluid = Ordinary1xFluidArchive(chamberIndices: gas.chamberIndices, mixtures: gas.mixtures,
            autoInflateSpeciesID: "air", autoInflateEnabled: false, pendingByRegion: Array(repeating: [], count: gas.mixtures.count))
        let request = WorldCommand.restoreBalloon(shape: .round, color: .ice, position: .init(x: 2, y: 2), fill: 1,
            species: .air, tied: false, autoInflating: false, layer: .normal, ordinaryFluidArchive: fluid)
        let world = NC7OrdinaryWorldConstruction.makeWorld(settings: NC7AppliedSettings(settings: appSettings()).physics, rng: .init(seed: 1), selection: selection)
        XCTAssertThrowsError(try world.step(realElapsed: 0, obstacles: obstacles, commands: [.registerMesh(asset), request]))
        let scene = try World2FixedScene(bodies: [], settings: world.settings, assets: selection.assets)
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.setNextGas(species: .helium), request], obstacles: .empty))
        #if !BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
        XCTAssertThrowsError(try world.makeOrdinaryFluidStartupCapability())
        #endif
    }
    #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    func testFluidActualAppSessionCodecCaptureNormalizerConnectionsAndContinuation() throws {
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        let asset = try XCTUnwrap(selection.familyAssets.first { $0.shape == "round" })
        guard case let .authenticatedLocalNeck(recipe)? = selection.policies[.round] else { return XCTFail("No recipe") }
        let (_, gas) = try MeshInstantiation.makeBalloon(asset: asset, sizeScale: 0.75, materialPolicy: .authenticatedLocalNeck(recipe))
        var mixtures = gas.mixtures; mixtures[gas.chamberIndices[0]].liquidVolume = 0.00003213
        var queues = Array(repeating: [Ordinary1xFluidArchive.Ramp](), count: mixtures.count)
        queues[gas.chamberIndices[0]] = [.init(deltaMoles: 0.0001, speciesID: "helium", deltaLiquid: -0.0,
            duration: 0.75, elapsed: 0.125, vented: false, drainsLiquidToEmpty: false)]
        let fluid = Ordinary1xFluidArchive(chamberIndices: gas.chamberIndices, mixtures: mixtures,
            autoInflateSpeciesID: "hydrogen", autoInflateEnabled: false, pendingByRegion: queues)
        let bytes = try OrdinaryFluidAppBridge.strictEncode(fluid)
        XCTAssertEqual(try OrdinaryFluidAppBridge.strictEncode(OrdinaryFluidAppBridge.strictDecode(bytes)), bytes)
        let unknown = String(decoding: bytes, as: UTF8.self).dropLast() + ",\"unknown\":0}"
        XCTAssertThrowsError(try OrdinaryFluidAppBridge.strictDecode(Data(unknown.utf8)))
        let bodies = (0..<3).map { n in WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 1 + Double(n), y: 4,
            fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal", neckSoftnessDefault: 50,
            sizeScale: 0.75, sizeMultiplier: 1, autoInflateSpeciesID: "hydrogen",
            ordinaryMaterialArchive: recipe.archiveIdentity, ordinaryFluidArchive: fluid) }
        let archive = WorldPersistence.SavedWorld(version: 2, savedAt: Date(), balloons: bodies,
            connections: [.init(kind: "rubberBandBalloon", indexA: 0, indexB: 1)], nextGasSpeciesID: "helium")
        let settings = appSettings()
        try OrdinaryFluidAppBridge.validateArchive(archive, settings: settings, selection: selection)
        var bad = archive; bad.balloons[2].ordinaryFluidArchive = nil
        XCTAssertThrowsError(try OrdinaryFluidAppBridge.validateArchive(bad, settings: settings, selection: selection))
        let world = NC7OrdinaryWorldConstruction.makeWorld(settings: NC7AppliedSettings(settings: settings).physics,
            rng: .init(seed: 7), selection: selection)
        let session = try XCTUnwrap(OrdinaryFluidAppBridge.mintIfSelected(world: world, archive: archive))
        let raw = WorldPersistence.restoreCommands(from: archive, available: selection.assets.compactMap { BalloonShape(rawValue: $0.shape) }, colors: [.ice], limit: 200)
        let normalized = try NC7BirthCommandNormalizer.normalize(raw, assets: selection.assets, settings: world.settings,
            obstacles: obstacles, existing: [], resolveDecor: { _ in .none })
        let prepared = NC7OrdinarySubmission.prepare(normalized, revision: 1, replacementArchive: true)
        let promise = try WorldPersistence.StartupConnectionPromise(archive: archive, windows: [])
        session.queueBirth(prepared, expectedConnections: promise.expectedCount)
        var setup = selection.assets.map { WorldCommand.registerMesh($0) } + [.setNextGas(species: .helium)]
        XCTAssertNil(session.drain(commands: &setup, previous: nil))
        var snapshot = try world.step(realElapsed: 10, obstacles: obstacles, commands: setup)
        XCTAssertEqual(snapshot.simTime, 0); XCTAssertEqual(snapshot.ordinaryFluidStartupState, .setup)
        for _ in 0..<4 {
            var commands = [WorldCommand](); let control = session.drain(commands: &commands, previous: snapshot)
            snapshot = try world.step(realElapsed: 10, obstacles: obstacles, commands: commands, fluidStartup: control)
            XCTAssertEqual(snapshot.simTime, 0)
            if snapshot.ordinaryFluidStartupState == .awaitingConnections { break }
        }
        XCTAssertEqual(snapshot.ordinaryFluidStartupState, .awaitingConnections)
        XCTAssertThrowsError(try WorldPersistence.savedForOrdinaryCapture(from: snapshot))
        let ids = try XCTUnwrap(snapshot.ordinaryBirthProgress).results.sorted { $0.ordinal < $1.ordinal }.map(\.id)
        let links = try promise.bind(orderedBirthIDs: ids, windows: [])
        session.queueConnections([.ordinaryBeginConnectionBatch(revision: 2, requestedCount: links.count)] + links + [.ordinaryCommandFence(revision: 2)], revision: 2)
        for _ in 0..<2 {
            var commands = [WorldCommand](); let control = session.drain(commands: &commands, previous: snapshot)
            snapshot = try world.step(realElapsed: 10, obstacles: obstacles, commands: commands, fluidStartup: control)
            XCTAssertEqual(snapshot.simTime, 0)
        }
        XCTAssertEqual(snapshot.ordinaryFluidStartupState, .completed); XCTAssertFalse(session.isPending)
        let captured = try WorldPersistence.savedForOrdinaryCapture(from: snapshot)
        try NC7StableValidation.world(captured)
        XCTAssertEqual(captured.version, 2); XCTAssertEqual(captured.connections.count, 1)
        for body in captured.balloons {
            XCTAssertNil(body.ordinaryGasArchive)
            XCTAssertEqual(try OrdinaryFluidAppBridge.strictEncode(XCTUnwrap(body.ordinaryFluidArchive)), bytes)
        }
        var failedCapture = snapshot; failedCapture.ordinaryFluidCaptureFailure = .init(bodyID: ids[0], reason: "injected")
        XCTAssertThrowsError(try WorldPersistence.savedForOrdinaryCapture(from: failedCapture))
        let next = try world.step(realElapsed: PhysicsWorld.substepDuration, obstacles: obstacles, commands: [])
        XCTAssertGreaterThan(next.simTime, 0)
        XCTAssertEqual(try XCTUnwrap(next.balloons.first?.ordinaryFluidArchive).pendingByRegion[gas.chamberIndices[0]][0].elapsed.bitPattern,
            (0.125 + PhysicsWorld.substepDuration).bitPattern)
        // Once the exact startup receipt completed, a subsequent ordinary birth
        // uses the regular App submission path and is captured as version2.
        let fresh=WorldCommand.positionedBirth(shape: .round, color: .ice,
            placement: .init(position: .init(x: 5, y: 4), layer: .normal, neckSoftnessDefault: 50, sizeScale: 0.75))
        let later=try world.step(realElapsed: 0, obstacles: obstacles,
            commands: NC7OrdinarySubmission.prepare([fresh], revision: 3).commands)
        XCTAssertEqual(later.balloons.count, 4)
        XCTAssertEqual(later.ordinaryBirthProgress?.phase, .succeeded)
        XCTAssertEqual(later.ordinaryFluidStartupState, .completed)
        let laterCapture=try WorldPersistence.savedForOrdinaryCapture(from: later)
        try NC7StableValidation.world(laterCapture)
        XCTAssertEqual(laterCapture.version, 2)
        XCTAssertTrue(laterCapture.balloons.allSatisfy { $0.ordinaryGasArchive == nil && $0.ordinaryFluidArchive != nil })

    }
    #endif
}
#endif
