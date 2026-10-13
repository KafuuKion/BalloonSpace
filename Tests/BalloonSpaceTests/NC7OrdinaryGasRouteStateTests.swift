import Foundation
import XCTest
@testable import BalloonSpace

/// Pure tests only; no App, Core stepping, user storage, screen or GPU.
/// Authenticated resource/Core/native tests remain separate product gates.
final class NC7OrdinaryGasRouteStateTests: XCTestCase {
    func testOffLeavesEveryExistingArchiveRouteToItsExistingGate() throws {
        for version in [nil, 1, 2, 3, 999] as [Int?] {
            XCTAssertEqual(try NC7OrdinaryGasRouteState.startup(enabled: false,
                archiveVersion: version, selectedVersion: 3, archiveFamilies: ["donut", "unknown"]), .unchanged)
        }
    }
    func testFreshAndEmptyV3ShareSelectedActivation() throws {
        XCTAssertEqual(try NC7OrdinaryGasRouteState.startup(enabled: true,
            archiveVersion: nil, selectedVersion: 3, archiveFamilies: []), .freshSelected)
        XCTAssertEqual(try NC7OrdinaryGasRouteState.startup(enabled: true,
            archiveVersion: 3, selectedVersion: 3, archiveFamilies: []), .restoreSelected)
        let epoch = UUID()
        let fresh = NC7OrdinaryGasRouteState.installed(epoch: epoch, generation: 1)
        let restored = NC7OrdinaryGasRouteState.installed(epoch: epoch, generation: 1)
        XCTAssertEqual(fresh, restored)
        XCTAssertTrue(fresh.captureSelectedDryCold)
        XCTAssertFalse(fresh.shouldRetain(admitted: false))
        XCTAssertTrue(fresh.shouldRetain(admitted: true))
    }
    func testAllFiveFamiliesRestoreAndUnknownOrLegacyRefuse() throws {
        XCTAssertEqual(try NC7OrdinaryGasRouteState.startup(enabled: true,
            archiveVersion: 3, selectedVersion: 3,
            archiveFamilies: NC7OrdinaryGasRouteState.families.sorted()), .restoreSelected)
        for version in [0, 1, 2, 4, 999] {
            XCTAssertThrowsError(try NC7OrdinaryGasRouteState.startup(enabled: true,
                archiveVersion: version, selectedVersion: 3, archiveFamilies: []))
        }
        XCTAssertThrowsError(try NC7OrdinaryGasRouteState.admitFamily("round144"))
    }
    func testHoleOwnerPendingDoesNotBecomeLegacyAdmission() {
        for family in ["donut", "treble"] {
            XCTAssertThrowsError(try NC7OrdinaryGasRouteState.admitFamily(family)) {
                XCTAssertEqual($0 as? NC7OrdinaryGasRouteState.Failure, .holeOwnerPending)
            }
        }
    }
    func testResetKeepsEpochAndCaptureButInvalidatesOldGeneration() throws {
        let epoch = UUID()
        var state = NC7OrdinaryGasRouteState.installed(epoch: epoch, generation: 7)
        try state.require(epoch: epoch, generation: 7)
        state.advanceAfterReset(to: 8)
        XCTAssertTrue(state.captureSelectedDryCold)
        try state.require(epoch: epoch, generation: 8)
        XCTAssertThrowsError(try state.require(epoch: epoch, generation: 7))
        XCTAssertThrowsError(try state.require(epoch: UUID(), generation: 8))
        XCTAssertFalse(state.shouldRetain(admitted: false))
    }
    func testReleaseAndResumeCannotReuseAnOldBinding() throws {
        let oldEpoch = UUID(), newEpoch = UUID()
        var state = NC7OrdinaryGasRouteState.installed(epoch: oldEpoch, generation: 1)
        state.release()
        XCTAssertFalse(state.captureSelectedDryCold)
        XCTAssertThrowsError(try state.require(epoch: oldEpoch, generation: 1))
        state = .installed(epoch: newEpoch, generation: 3)
        try state.require(epoch: newEpoch, generation: 3)
        XCTAssertThrowsError(try state.require(epoch: oldEpoch, generation: 1))
    }
    func testNewBirthNeedsCurrentBindingAndRetainsOnlyAfterAdmission() throws {
        let epoch = UUID()
        let state = NC7OrdinaryGasRouteState.installed(epoch: epoch, generation: 2)
        for family in NC7OrdinaryGasRouteState.families {
            try state.require(epoch: epoch, generation: 2)
            try NC7OrdinaryGasRouteState.admitFamily(family)
        }
        XCTAssertFalse(state.shouldRetain(admitted: false))
        XCTAssertTrue(state.shouldRetain(admitted: true))
    }
}
