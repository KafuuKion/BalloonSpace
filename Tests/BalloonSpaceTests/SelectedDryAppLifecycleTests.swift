import Foundation
import AppKit
import Darwin
import XCTest
@testable import BalloonCore
@testable import BalloonSpace

#if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE
final class SelectedDryAppLifecycleTests: XCTestCase {
    private final class StorageFault {
        var armed = false
        func check(_ stage: String) throws {
            if armed && stage == "before-rename" {
                throw NC7StorageFailure(operation: "injected-storage", reason: "before-rename")
            }
        }
    }
    private struct Fixture {
        let app: AppDelegate
        let settings: SettingsStore
        let root: URL
        let input: WorldPersistence.SavedWorld
        let fault: StorageFault
    }
    private var variant: String { ProcessInfo.processInfo.environment["LIFECYCLE_VARIANT"] ?? "default" }
    private func pumpMain() {
        let settled = expectation(description: "production main-queue consumers")
        DispatchQueue.main.async { DispatchQueue.main.async { settled.fulfill() } }
        wait(for: [settled], timeout: 5)
    }
    private func fixture(count: Int = 0, links: String = "none") throws -> Fixture {
        XCTAssertTrue(Thread.isMainThread)
        let resources = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"]))
        let allowed = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["BALLOON_LIFECYCLE_EXPORT_ROOT"]))
        let root = allowed.appendingPathComponent("lease-" + UUID().uuidString, isDirectory: true)
        // Rejection must occur before any namespace/lease operation outside exports.
        XCTAssertThrowsError(try NC7StableCheckpoint.prepareLifecycleFixture(resources: resources,
            root: URL(fileURLWithPath: "/Library/Application Support/BalloonSpace-forbidden-fixture")))
        let alias = allowed.appendingPathComponent("alias-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: allowed)
        XCTAssertThrowsError(try NC7StableCheckpoint.prepareLifecycleFixture(resources: resources,
            root: alias.appendingPathComponent("refused", isDirectory: true)))
        XCTAssertThrowsError(try NC7StableCheckpoint.prepareLifecycleFixture(resources: resources,
            root: allowed.appendingPathComponent("../refused-escape", isDirectory: true)))
        var rendererCalls = 0
        let noPresentation = LayerManager(presentationEnabled: false, rendererFactory: { rendererCalls += 1; return nil })
        XCTAssertNil(noPresentation.renderer); XCTAssertEqual(rendererCalls, 0)
        print("LIFECYCLE_CONTAINMENT_REJECTIONS realNamespace=PASS symlink=PASS pathEscape=PASS rendererFactoryCalls=0")
        let fault = StorageFault()
        try NC7OrdinaryAppCandidate.prepareLifecycleFixtureResources(resources)
        try NC7StableCheckpoint.prepareLifecycleFixture(resources: resources, root: root, fault: fault.check)
        var settings = NC7StableValidation.defaults()
        settings.gravity = 0; settings.softness = 50
        settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
        settings.overInflationRecoveryEnabled = false
        settings.powerSavingNoBalloonsEnabled = false; settings.powerSavingQuietMotionEnabled = false
        settings.powerSavingSpaceHiddenEnabled = false; settings.powerSavingFullscreenEnabled = false
        settings.powerSavingScreenLockEnabled = true; settings.idlePowerSavingEnabled = true
        settings.energySavingModeManualEnabled = false; settings.energySavingModeOnBatteryEnabled = false
        settings.energySavingModeLowPowerEnabled = false
        settings = settings.clamped()
        try NC7StableCheckpoint.saveSettings(settings)
        let selection = NC7OrdinaryAppCandidate.preparedWorldSelection
        let recipeAsset = try XCTUnwrap(selection.familyAssets.first { $0.shape == "round" })
        let physics = NC7AppliedSettings(settings: settings).physics
        let world = PhysicsWorld(settings: physics, rng: RandomSource(seed: 7), birthMaterialPolicies: selection.policies,
            selectedDryReferenceBirths: true, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        let regions = [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 8, height: 5))]
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: regions, windows: [])
        var commands: [WorldCommand] = [.registerMesh(recipeAsset), .setNextGas(species: .air),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: count, replaceAll: false))]
        for i in 0..<count {
            commands.append(.positionedBirth(shape: .round, color: .ice,
                placement: .init(position: .init(x: 1 + Double(i), y: 2), layer: .normal,
                    neckSoftnessDefault: 50, sizeScale: 1)))
        }
        commands.append(.ordinaryCommandFence(revision: 1))
        var snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands, captureSelectedDryCold: true)
        for _ in 0..<16 where world.hasPendingBirths {
            snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: [], captureSelectedDryCold: true)
        }
        XCTAssertFalse(world.hasPendingBirths)
        XCTAssertEqual(snapshot.balloons.count, count)
        guard snapshot.balloons.count == count else {
            throw NC7StorageFailure(operation: "fixture-birth", reason: "Actual birth batch did not complete")
        }
        var linkCommands: [WorldCommand] = []
        let ids = snapshot.balloons.map(\.id)
        if links == "ordered" { linkCommands = [.connect(idA: ids[0], idB: ids[1]), .connect(idA: ids[1], idB: ids[2])] }
        else if links == "shared" { linkCommands = [.bindForever(ids: ids)] }
        else if links == "one" { linkCommands = [.connect(idA: ids[0], idB: ids[1])] }
        if !linkCommands.isEmpty {
            snapshot = try world.step(realElapsed: 0, obstacles: obstacles,
                commands: [.ordinaryBeginConnectionBatch(revision: 2, requestedCount: linkCommands.count)]
                    + linkCommands + [.ordinaryCommandFence(revision: 2)], captureSelectedDryCold: true)
            XCTAssertEqual(snapshot.ordinaryConnectionReceipt?.results.count, linkCommands.count)
        }
        let input = try WorldPersistence.savedForOrdinaryCapture(from: snapshot)
        // Durable fixture input is seeded through the unchanged real checkpoint policy/lease.
        XCTAssertTrue(try NC7StableCheckpoint.observeRuntimeWorld(input, admitted: true,
            provenance: .init(epoch: world.ordinaryWorldEpoch, publication: snapshot.ordinaryPublication, settings: settings)))
        let outcome = NC7StableCheckpoint.saveWorldOutcome(input, settings: settings,
            epoch: world.ordinaryWorldEpoch, publication: snapshot.ordinaryPublication)
        if case .failed(let failure) = outcome { XCTFail("Fixture input commit failed: \(failure)") }
        try NC7StableCheckpoint.drain()
        let store = SettingsStore()
        let persistence = WorldPersistence()
        let app = try AppDelegate(isolatedSettings: store, persistence: persistence, leaseRoot: root, regions: regions)
        XCTAssertTrue(app.lifecycleSummary().rendererAbsent)
        var info = stat(); XCTAssertEqual(lstat(root.path, &info), 0)
        XCTAssertEqual(info.st_uid, getuid()); XCTAssertEqual(info.st_mode & 0o777, 0o700)
        print("LIFECYCLE_IO_ROOT path=\(root.path) uid=\(info.st_uid) mode=700 lease=real flock=real presentation=none")
        return Fixture(app: app, settings: store, root: root, input: input, fault: fault)
    }
    private func finish(_ f: Fixture) {
        f.app.lifecycleStopAndDetach()
        XCTAssertTrue(f.app.lifecycleSummary().joined)
        do { try NC7StableCheckpoint.finishLifecycleFixture() }
        catch { XCTFail("Isolated lease close/drain failed: \(error)") }
        let state = f.app.lifecycleSummary()
        print("LIFECYCLE_PATHS variant=\(variant) paths=" + state.paths.joined(separator: ","))
        print("LIFECYCLE_CONTEXT_CLOSED root=\(f.root.path)")
    }
    private func start(_ f: Fixture) throws {
        try f.app.lifecycleConfigureStartup()
        f.app.lifecycleReleaseStartup()
        pumpMain()
        XCTAssertEqual(f.app.lifecycleSummary().startupPhase, "ready")
        XCTAssertTrue(f.app.lifecycleSummary().storageEligible)
    }
    private func verifyRetained(_ f: Fixture) throws {
        let state = f.app.lifecycleSummary(), retained = try NC7StableCheckpoint.lifecycleRetentionSummary()
        XCTAssertTrue(state.storageEligible); XCTAssertTrue(state.admissionCanCommit)
        XCTAssertEqual(state.epoch, retained.epoch)
        XCTAssertEqual(state.snapshot?.ordinaryPublication, retained.publication)
        XCTAssertEqual(state.appliedSettings, retained.settings)
        XCTAssertEqual(retained.currentSettings, f.settings.settings)
        XCTAssertFalse(retained.mutationPending)
        XCTAssertEqual(try retained.payload.map(CandidateDigest.canonical), retained.digest)
        XCTAssertTrue(try XCTUnwrap(state.snapshot?.selectedDryColdPublication).matches(try XCTUnwrap(state.snapshot)))
    }
    private func currentWorldBytes(_ f: Fixture) throws -> Data { try Data(contentsOf: f.root.appendingPathComponent("world.json")) }
    private func stocks(_ w: WorldPersistence.SavedWorld) throws -> [[[SelectedDryColdScalar]]] {
        try w.balloons.map { try SelectedDryColdPayload.decode(try XCTUnwrap($0.selectedDryColdPayloadJSON)).decodedInventory().inventories }
    }
    func testEmptyFrozenStartupRetainsBeforeImmediateRelease() throws {
        let f = try fixture(); defer { finish(f) }
        try start(f); try verifyRetained(f)
        let state = f.app.lifecycleSummary()
        XCTAssertTrue(state.joined); XCTAssertTrue(try XCTUnwrap(state.archive).balloons.isEmpty)
        XCTAssertFalse(state.paths.contains("accepted-real-producer-publication"))
        XCTAssertTrue(f.app.lifecycleRequestRelease())
        XCTAssertNil(f.app.lifecycleSummary().worldIdentity)
        XCTAssertEqual(try XCTUnwrap(NC7StableCheckpoint.readWorld()).version, 3)
        XCTAssertTrue(f.app.lifecycleSummary().paths.contains("replaceWorldAfterRelease-after-durable-commit"))
    }
    func testSelectedStartupPreservesStocksAndOrderedLinks() throws {
        let shared = variant == "shared"
        let f = try fixture(count: shared ? 2 : 3, links: shared ? "shared" : "ordered"); defer { finish(f) }
        try start(f); try verifyRetained(f)
        let state = f.app.lifecycleSummary(), archive = try XCTUnwrap(state.archive)
        XCTAssertEqual(try stocks(archive), try stocks(f.input))
        XCTAssertEqual(archive.connections.map(\.kind), f.input.connections.map(\.kind))
        let receipt = try XCTUnwrap(state.snapshot?.ordinaryConnectionReceipt)
        XCTAssertEqual(receipt.results.count, f.input.connections.count)
        XCTAssertEqual(receipt.requestedCount, f.input.connections.count)
        XCTAssertEqual(receipt.completedPublication, state.snapshot?.ordinaryPublication)
        XCTAssertEqual(receipt.results.map(\.ordinal), Array(0..<f.input.connections.count))
        XCTAssertTrue(receipt.results.allSatisfy { $0.connectionID != nil || $0.sharedMembers != nil })
        XCTAssertEqual(state.snapshot?.ordinaryBirthProgress?.phase, .succeeded)
        if shared { XCTAssertEqual(state.snapshot?.sharedNozzleNodes.count, 1) }
        f.app.lifecycleStopAndDetach()
        XCTAssertTrue(f.app.lifecycleRequestRelease())
        let saved = try XCTUnwrap(NC7StableCheckpoint.readWorld())
        XCTAssertEqual(try stocks(saved), try stocks(archive))
        XCTAssertEqual(saved.connections.map(\.kind), archive.connections.map(\.kind))
        XCTAssertEqual(try NC7StableCheckpoint.readSettings(), f.settings.settings)
    }
    func testActualProducerJoinedReleaseAndFreshResume() throws {
        let f = try fixture(count: 1); defer { finish(f) }
        try start(f)
        let firstEpoch = f.app.lifecycleSummary().epoch
        let accepted = expectation(description: "real producer accepted publication")
        accepted.assertForOverFulfill = false
        f.app.lifecycleStartProducer { _ in accepted.fulfill() }
        wait(for: [accepted], timeout: 10)
        f.app.lifecycleFreezeProducer()
        XCTAssertTrue(f.app.lifecycleSummary().joined)
        XCTAssertTrue(f.app.lifecycleSummary().paths.contains("physics-exit-semaphore-consumed"))
        try verifyRetained(f)
        let before = try XCTUnwrap(f.app.lifecycleSummary().archive)
        XCTAssertTrue(f.app.lifecycleRequestRelease())
        XCTAssertNil(f.app.lifecycleSummary().worldIdentity)
        XCTAssertEqual(try stocks(try XCTUnwrap(NC7StableCheckpoint.readWorld())), try stocks(before))
        f.app.lifecycleResume()
        f.app.lifecycleReleaseStartup()
        pumpMain()
        f.app.lifecycleFreezeProducer()
        XCTAssertEqual(f.app.lifecycleSummary().startupPhase, "ready")
        XCTAssertNotEqual(f.app.lifecycleSummary().epoch, firstEpoch)
        XCTAssertEqual(try stocks(try XCTUnwrap(f.app.lifecycleSummary().archive)), try stocks(before))
        try verifyRetained(f)
    }
    func testStaleGenerationAndChangedContextCannotInstall() throws {
        let f = try fixture(); defer { finish(f) }
        try f.app.lifecycleConfigureStartup()
        let generation = f.app.lifecycleSummary().generation
        XCTAssertEqual(f.app.lifecycleSubmit([.setNextGas(species: .helium)], sourceGeneration: generation), .deferredConfiguration)
        let prior = try NC7StableCheckpoint.lifecycleRetentionSummary(), disk = try currentWorldBytes(f)
        f.app.lifecycleReleaseStartup(expectedGeneration: generation)
        if variant == "generation" {
            f.app.lifecycleCancelStartupGeneration()
            XCTAssertEqual(f.app.lifecycleSubmit([.setNextGas(species: .hydrogen)],
                sourceGeneration: f.app.lifecycleSummary().generation), .deferredConfiguration)
        } else { f.app.lifecycleInjectExpectedContext(variant) }
        pumpMain()
        let state = f.app.lifecycleSummary(), after = try NC7StableCheckpoint.lifecycleRetentionSummary()
        XCTAssertNil(state.worldIdentity); XCTAssertFalse(state.storageEligible)
        XCTAssertNotEqual(state.startupPhase, "ready")
        XCTAssertEqual(after.digest, prior.digest); XCTAssertEqual(after.payload, prior.payload)
        XCTAssertEqual(try currentWorldBytes(f), disk)
        if variant == "generation" { XCTAssertEqual(state.configurationOwnership.released, 1) }
        else { XCTAssertEqual(state.configurationOwnership.deferred, 1); XCTAssertTrue(state.quarantined) }
    }
    func testRealAndInjectedRetentionRefusalsKeepStateAtomic() throws {
        let f = try fixture(); defer { finish(f) }
        try f.app.lifecycleConfigureStartup()
        if variant == "real-settings" {
            var changed = f.settings.settings; changed.maxBalloonCount += 1
            try NC7StableCheckpoint.saveSettings(changed)
        } else { NC7StableCheckpoint.lifecycleRetentionFault = variant == "throw" ? .throwing : .refuse }
        let before = try NC7StableCheckpoint.lifecycleRetentionSummary(), disk = try currentWorldBytes(f)
        f.app.lifecycleReleaseStartup(); pumpMain()
        let state = f.app.lifecycleSummary(), after = try NC7StableCheckpoint.lifecycleRetentionSummary()
        XCTAssertNil(state.worldIdentity); XCTAssertNil(state.snapshot); XCTAssertFalse(state.storageEligible)
        XCTAssertTrue(state.quarantined); XCTAssertTrue(state.startupPending)
        XCTAssertEqual(before.digest, after.digest); XCTAssertEqual(before.payload, after.payload)
        XCTAssertEqual(before.epoch, after.epoch); XCTAssertEqual(before.publication, after.publication)
        XCTAssertEqual(before.settings, after.settings); XCTAssertTrue(after.mutationPending)
        XCTAssertEqual(try currentWorldBytes(f), disk)
        XCTAssertEqual(f.app.lifecycleSubmit([.setNextGas(species: .helium)], sourceGeneration: state.generation), .unavailable)
    }
    func testPendingAndConnectionPreflightRefusalCannotInstall() throws {
        let f = try fixture(count: 2, links: "one"); defer { finish(f) }
        try f.app.lifecycleConfigureStartup()
        let before = try NC7StableCheckpoint.lifecycleRetentionSummary(), disk = try currentWorldBytes(f)
        if variant == "pending" { f.app.lifecycleInjectPendingCommand() }
        else { SelectedDryAppReplacement.lifecycleConnectionPreflightInjection = true }
        f.app.lifecycleReleaseStartup(); pumpMain()
        let state = f.app.lifecycleSummary(), after = try NC7StableCheckpoint.lifecycleRetentionSummary()
        XCTAssertNil(state.worldIdentity); XCTAssertFalse(state.storageEligible); XCTAssertNotEqual(state.startupPhase, "ready")
        XCTAssertTrue(state.quarantined)
        XCTAssertEqual(before.digest, after.digest); XCTAssertEqual(before.payload, after.payload)
        XCTAssertEqual(try currentWorldBytes(f), disk)
        if variant == "pending" { XCTAssertEqual(state.pendingCommandCount, 1) }
        else { XCTAssertTrue(state.paths.contains("prepareSelectedDryCandidate")) }
    }
    func testSettingsAndDeferredConfigurationKeepPublicationOwnership() throws {
        let f = try fixture(); defer { finish(f) }
        if variant == "settings" {
            try start(f)
            let before = try NC7StableCheckpoint.lifecycleRetentionSummary(), identity = f.app.lifecycleSummary().worldIdentity
            try f.settings.updateAdmitted { $0.maxBalloonCount += 1 }
            let queued = f.app.lifecycleSummary().pendingCommandCount
            XCTAssertGreaterThan(queued, 0)
            let after = try NC7StableCheckpoint.lifecycleRetentionSummary()
            XCTAssertEqual(before.digest, after.digest); XCTAssertEqual(before.settings, after.settings)
            XCTAssertNotEqual(after.currentSettings, after.settings)
            XCTAssertFalse(f.app.lifecycleRequestRelease())
            XCTAssertEqual(f.app.lifecycleSummary().worldIdentity, identity)
            XCTAssertEqual(f.app.lifecycleSummary().pendingCommandCount, queued)
        } else {
            try f.app.lifecycleConfigureStartup()
            XCTAssertEqual(f.app.lifecycleSubmit([.setNextGas(species: .helium)],
                sourceGeneration: f.app.lifecycleSummary().generation), .deferredConfiguration)
            f.app.lifecycleReleaseStartup()
            if variant == "stale-deferred" {
                let canceled = expectation(description: "generation changes before deferred consumer")
                DispatchQueue.main.async {
                    f.app.lifecycleCancelStartupGeneration()
                    _ = f.app.lifecycleSubmit([.setNextGas(species: .hydrogen)], sourceGeneration: f.app.lifecycleSummary().generation)
                    canceled.fulfill()
                }
                wait(for: [canceled], timeout: 5)
            }
            pumpMain()
            let once = f.app.lifecycleSummary()
            f.app.lifecycleScheduleDeferredConfiguration(); pumpMain()
            XCTAssertEqual(f.app.lifecycleSummary().pendingGasCommands, once.pendingGasCommands)
            if variant == "stale-deferred" {
                XCTAssertEqual(once.pendingGasCommands, 0); XCTAssertEqual(once.configurationOwnership.released, 1)
            } else {
                XCTAssertEqual(once.pendingGasCommands, 1); XCTAssertEqual(once.configurationOwnership.deferred, 0)
                XCTAssertEqual(once.paths.filter { $0 == "acknowledgeDeferredConfiguration" }.count, 1)
                XCTAssertEqual(f.app.lifecycleSummary().archive?.nextGasSpeciesID, "air")
            }
        }
    }
    func testActualQuitAndLeaseFailurePreserveLiveAndPendingState() throws {
        let f = try fixture(); defer { finish(f) }
        try start(f)
        let failing = variant == "storage-fault"
        if failing {
            XCTAssertEqual(f.app.lifecycleSubmit([.setNextGas(species: .helium)],
                sourceGeneration: f.app.lifecycleSummary().generation), .accepted)
        }
        let before = f.app.lifecycleSummary(), retained = try NC7StableCheckpoint.lifecycleRetentionSummary(), disk = try currentWorldBytes(f)
        f.fault.armed = failing
        let reply = f.app.lifecyclePrepareQuit()
        if failing {
            XCTAssertEqual(reply, .terminateCancel)
            pumpMain()
            let after = f.app.lifecycleSummary()
            XCTAssertEqual(after.worldIdentity, before.worldIdentity)
            XCTAssertEqual(after.pendingCommandCount, before.pendingCommandCount)
            XCTAssertEqual(try NC7StableCheckpoint.lifecycleRetentionSummary().digest, retained.digest)
            XCTAssertEqual(try currentWorldBytes(f), disk); XCTAssertTrue(after.quarantined)
            XCTAssertFalse(f.app.lifecycleRequestRelease())
        } else {
            XCTAssertEqual(reply, .terminateNow)
            f.app.lifecycleCompleteQuit()
            XCTAssertTrue(f.app.lifecycleSummary().joined)
            XCTAssertEqual(try stocks(try XCTUnwrap(NC7StableCheckpoint.readWorld())), try stocks(try XCTUnwrap(before.archive)))
        }
    }
}
#endif

#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
final class SelectedDryCompiledIdentityTests: XCTestCase {
    func testLeaseRejectsForeignProfileWithoutCurrentWrite() throws {
        let resources = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"]))
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        let (identity, bindings) = try NC7StableCheckpoint.makeContract(resources: resources, assets: selection.familyAssets)
        let allowed = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["BALLOON_LIFECYCLE_EXPORT_ROOT"]), isDirectory: true)
        XCTAssertTrue(allowed.path.hasPrefix("~/Documents/Dev/BalloonSpace/exports/"))
        XCTAssertEqual(allowed.resolvingSymlinksInPath(), allowed)
        let root = allowed.appendingPathComponent("identity-lease-" + UUID().uuidString, isDirectory: true)
        let validate: (String, CandidateJSON) throws -> Void = { try NC7StableValidation.payload($0, $1, bindings: bindings) }
        let lease = try NC7StableLease(root: root, identity: identity, validate: validate)
        let settings = NC7StableValidation.defaults()
        XCTAssertEqual(try lease.save("settings.json", kind: "settings", payload: NC7StableValidation.json(settings)), .durable)
        try lease.closeAfterDrain()
        let current = try Data(contentsOf: root.appendingPathComponent("settings.json"))
        guard case let .object(originalFields) = identity, case let .object(originalProfile)? = originalFields[CandidateText("toolchain")] else {
            return XCTFail("Compiled identity profile object")
        }
        var fields = originalFields, profile = originalProfile
        profile[CandidateText("selectedRouting")] = .bool(!SelectedDryAppInstallGate.compiled)
        fields[CandidateText("toolchain")] = .object(profile)
        let foreign = CandidateJSON.object(fields)
        XCTAssertNotEqual(try CandidateDigest.canonical(identity), try CandidateDigest.canonical(foreign))
        XCTAssertThrowsError(try NC7StableLease(root: root, identity: foreign, validate: validate))
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("settings.json")), current)
        let reopened = try NC7StableLease(root: root, identity: identity, validate: validate)
        XCTAssertEqual(try reopened.payload("settings.json", kind: "settings"), try NC7StableValidation.json(settings))
        try reopened.closeAfterDrain()
        print("IDENTITY_PROFILE_REJECTION_PASS root=\(root.path) currentSHA256=\(CandidateDigest.sha256(current))")
    }

    func testCompiledContractMatchesExplicitSourceAndProfile() throws {
        let resources = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"]))
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        let (contract, _) = try NC7StableCheckpoint.makeContract(resources: resources, assets: selection.familyAssets)
        guard case let .object(fields) = contract else { return XCTFail("Contract object") }
        let expectedURL = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["BALLOON_FINAL_IDENTITY_INPUTS"]))
        let expected = try CandidateJSONCodec.decode(Data(contentsOf: expectedURL))
        guard case let .object(expectedFields) = expected, let sourcePins = expectedFields[CandidateText("sourcePins")] else { return XCTFail("Expected identity inputs") }
        XCTAssertEqual(fields[CandidateText("sourcePins")], sourcePins)
        XCTAssertEqual(fields[CandidateText("toolchain")], expectedFields[CandidateText("profile")])
        XCTAssertEqual(fields[CandidateText("mechanicalAcceptance")], .bool(false))
        XCTAssertEqual(fields[CandidateText("selectedRouteEnabled")], .bool(SelectedDryAppInstallGate.compiled))
        #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE
        XCTAssertEqual(fields[CandidateText("executionScope")], .text("isolated-lifecycle-fixture-only/no-presentation"))
        #else
        XCTAssertEqual(fields[CandidateText("executionScope")], .text("source-candidate/no-activation-authority"))
        #endif
        XCTAssertThrowsError(try NC7StableCheckpoint.makeContract(resources: resources, assets: selection.familyAssets,
            materialEnabled: !NC7OrdinaryWorldConstruction.materialCompiled))
        let digest = try CandidateDigest.canonical(contract)
        XCTAssertEqual(try NC7StableCheckpoint.compatibilityNamespace(contract), "BalloonSpace-NC7-Ordinary1x/v3/" + digest)
        print("IDENTITY_CONTRACT_PASS profile=\(ProcessInfo.processInfo.environment["LIFECYCLE_PROFILE_NAME"] ?? "unknown") digest=\(digest)")
    }
}
#endif
