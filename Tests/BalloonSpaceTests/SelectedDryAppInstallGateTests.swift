import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
final class SelectedDryAppInstallGateTests: XCTestCase {
    private final class Identity {}
    private let identity = Identity()
    private func context() -> SelectedDryAppInstallGate.Context {
        .init(worldIdentity: ObjectIdentifier(identity), epoch: UUID(), publication: 7, generation: 3,
            settings: NC7StableValidation.defaults(), obstacles: .empty, producerJoined: true, blocked: false)
    }
    func testDefaultOffAndLegacyDoesNotSelect() throws {
        #if !BALLOONSPACE_SELECTED_DRY_APP_COLD_RESTORE || !BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT || BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
        XCTAssertFalse(SelectedDryAppInstallGate.compiled)
        #endif
        let legacy = WorldPersistence.SavedWorld(version: 1, savedAt: Date(timeIntervalSince1970: 0),
            balloons: [], connections: [], nextGasSpeciesID: "air")
        XCTAssertFalse(try SelectedDryAppInstallGate.routesSelected(legacy, enabled: true))
        var selected = legacy; selected.version = 3
        XCTAssertThrowsError(try SelectedDryAppInstallGate.routesSelected(selected, enabled: false))
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        XCTAssertTrue(try SelectedDryAppInstallGate.routesSelected(selected, enabled: true))
        #endif
    }
    func testUnjoinedOrBlockedSourceNeverPrepares() throws {
        let expected = context()
        for variant in 0..<3 {
            var current = expected
            if variant == 0 { current.producerJoined = false }
            if variant == 1 { current.blocked = true }
            if variant == 2 { current.worldIdentity = nil }
            var prepares = 0, installs = 0
            XCTAssertThrowsError(try SelectedDryAppInstallGate.perform(expected: expected, current: { current },
                prepare: { prepares += 1; return 7 }, validateCandidate: { _ in }, install: { _ in installs += 1 }))
            XCTAssertEqual(prepares, 0); XCTAssertEqual(installs, 0)
        }
    }
    func testEpochPublicationSettingsGenerationAndObstaclesRecheckedAfterPreparation() throws {
        let expected = context()
        for variant in 0..<7 {
            var current = expected, installs = 0
            XCTAssertThrowsError(try SelectedDryAppInstallGate.perform(expected: expected, current: { current }, prepare: {
                switch variant {
                case 0: current.epoch = UUID()
                case 1: current.publication += 1
                case 2: current.generation += 1
                case 3: current.settings.gravity += 1
                case 4: current.obstacles.timestamp += 1
                case 5: current.producerJoined = false
                default: current.worldIdentity = nil
                }
                return 7
            }, validateCandidate: { _ in }, install: { _ in installs += 1 }))
            XCTAssertEqual(installs, 0)
        }
    }
    func testFailedCandidateValidationNeverInstallsOrPartiallyChangesActiveState() throws {
        struct Active: Equatable { var world: Int; var publication: Int; var settings: Int; var scope: Int }
        let expected = context(), original = Active(world: 1, publication: 2, settings: 3, scope: 4)
        var active = original
        XCTAssertThrowsError(try SelectedDryAppInstallGate.perform(expected: expected, current: { expected },
            prepare: { Active(world: 9, publication: 10, settings: 11, scope: 12) }, validateCandidate: { _ in
                throw NC7StorageFailure(operation: "test", reason: "changed candidate")
            }, install: { active = $0 }))
        XCTAssertEqual(active, original)
    }
    func testSingleInstallSeesCompleteValidatedStateAndNoContextChange() throws {
        let expected = context()
        var prepared = false, validated = false, installs = 0
        var active = (world: 1, publication: 2, settings: 3, scope: 4)
        try SelectedDryAppInstallGate.perform(expected: expected, current: { expected }, prepare: {
            prepared = true
            return (world: 9, publication: 10, settings: 11, scope: 12)
        }, validateCandidate: { candidate in
            XCTAssertTrue(prepared); XCTAssertEqual(candidate.publication, 10)
            XCTAssertEqual(active.world, 1); validated = true
        }, install: { candidate in
            XCTAssertTrue(validated); XCTAssertEqual(installs, 0)
            active = candidate; installs += 1
        })
        XCTAssertEqual(installs, 1); XCTAssertEqual(active.world, 9)
        XCTAssertEqual(active.publication, 10); XCTAssertEqual(active.settings, 11); XCTAssertEqual(active.scope, 12)
    }
    func testCanceledStartupGenerationCannotInstallAnAlreadyScheduledTicket() throws {
        var transfer = StartupCommandTransfer(), commands: [WorldCommand] = []
        transfer.beginStartup(pendingCommands: &commands)
        let generation = transfer.deferCommands([])
        let ticket = try XCTUnwrap(transfer.schedule(ready: true, expectedGeneration: generation))
        var expected = context(); expected.generation = ticket.generation
        transfer.cancelForWorldReplacement(pendingCommands: &commands)
        var current = expected; current.generation = transfer.generation
        var installed = false
        XCTAssertThrowsError(try SelectedDryAppInstallGate.perform(expected: expected, current: { current },
            prepare: { 7 }, validateCandidate: { _ in }, install: { _ in installed = true }))
        XCTAssertFalse(installed); XCTAssertFalse(transfer.matches(ticket.generation))
    }
    func testEmptyInitialPublicationIsRetainedBeforeReadyEvenWithoutAnotherStep() throws {
        let expected = context()
        var trace: [String] = [], ready = false, storageEligible = false
        let empty = WorldPersistence.SavedWorld(version: 3, savedAt: Date(timeIntervalSince1970: 0),
            balloons: [], connections: [], nextGasSpeciesID: "air")
        try SelectedDryAppInstallGate.perform(expected: expected, current: { expected }, prepare: { empty },
            validateCandidate: { _ in trace.append("validate") }, retain: { candidate in
                XCTAssertFalse(ready); XCTAssertTrue(candidate.balloons.isEmpty)
                trace.append("retain-exact-publication")
                return true
            }, install: { _ in
                XCTAssertEqual(trace.last, "retain-exact-publication")
                ready = true; storageEligible = true; trace.append("install-ready")
            })
        // No simulated producer step occurs. Empty-world freezing cannot erase
        // or delay the completed initial publication's retention.
        XCTAssertTrue(ready); XCTAssertTrue(storageEligible)
        XCTAssertEqual(trace, ["validate", "retain-exact-publication", "install-ready"])
    }
    func testInitialRetentionRefusalNeverInstalls() throws {
        let expected = context()
        var installed = false
        XCTAssertThrowsError(try SelectedDryAppInstallGate.perform(expected: expected, current: { expected },
            prepare: { 7 }, validateCandidate: { _ in }, retain: { _ in
                throw NC7StorageFailure(operation: "retention", reason: "settings mismatch")
            }, install: { _ in installed = true }))
        XCTAssertFalse(installed)
        XCTAssertThrowsError(try SelectedDryAppInstallGate.perform(expected: expected, current: { expected },
            prepare: { 7 }, validateCandidate: { _ in }, retain: { _ in false },
            install: { _ in installed = true }))
        XCTAssertFalse(installed)
    }
    func testEmptyStartupKeepsAndSchedulesDeferredConfigurationAfterAdmission() throws {
        var transfer = StartupCommandTransfer(released: true), commands: [WorldCommand] = []
        XCTAssertEqual(transfer.deferReleasedConfiguration([.setNextGas(species: .helium)],
            sourceGeneration: transfer.generation), .deferredConfiguration)
        transfer.beginStartup(pendingCommands: &commands)
        _ = transfer.appendReleasedConfiguration(pendingCommands: &commands)
        let generation = transfer.deferCommands([])
        let startup = try XCTUnwrap(transfer.schedule(ready: true, expectedGeneration: generation))
        XCTAssertTrue(transfer.consume(generation: startup.generation))
        transfer.completeStartup(admitted: true)
        let configuration = try XCTUnwrap(transfer.scheduleDeferredConfiguration())
        XCTAssertEqual(configuration.generation, generation)
        XCTAssertEqual(configuration.commands.count, 1)
        if case let .setNextGas(species) = configuration.commands[0] {
            XCTAssertEqual(species, .helium)
        } else { XCTFail("Configuration changed") }
        XCTAssertTrue(transfer.acknowledgeDeferredConfiguration(configuration))
        XCTAssertNil(transfer.scheduleDeferredConfiguration())
    }

}
#endif
