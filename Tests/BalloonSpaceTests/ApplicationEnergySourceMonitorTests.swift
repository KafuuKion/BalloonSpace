import XCTest
@testable import BalloonSpace

final class ApplicationEnergySourceMonitorTests: XCTestCase {
    private let own = "com.example.BalloonSpace"
    private let targetA = "com.example.Editor"
    private let targetB = "com.example.Browser"
    private func process(_ bundle: String, _ pid: Int32, _ launchDate: Date? = nil) -> ApplicationEnergyProcess {
        ApplicationEnergyProcess(bundleIdentifier: bundle, processIdentifier: pid, launchDate: launchDate)
    }

    func testLegacySettingsDecodeAndD2SettingsRoundTrip() throws {
        let legacy = try JSONDecoder().decode(AppSettings.self, from: Data("{\"schemaVersion\":9}".utf8))
        XCTAssertEqual(legacy.applicationEnergySavingTargetBundleIdentifiers, [])
        XCTAssertEqual(legacy.applicationEnergySavingBehavior, .reduced)
        XCTAssertTrue(legacy.applicationEnergySourceAutoDeactivate)
        XCTAssertFalse(legacy.applicationEnergySourceRetained)
        var changed = legacy
        changed.applicationEnergySavingTargetBundleIdentifiers = [targetA, targetB]
        changed.applicationEnergySavingBehavior = .freezeHidden
        changed.applicationEnergySourceAutoDeactivate = false
        changed.applicationEnergySourceRetained = true
        let roundTrip = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(roundTrip.applicationEnergySavingTargetBundleIdentifiers, [targetA, targetB])
        XCTAssertEqual(roundTrip.applicationEnergySavingBehavior, .freezeHidden)
        XCTAssertFalse(roundTrip.applicationEnergySourceAutoDeactivate)
        XCTAssertTrue(roundTrip.applicationEnergySourceRetained)
    }

    func testStartupSnapshotAndDuplicateLaunchCountEachPIDOnce() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own)
        monitor.seed(alreadyRunning: [process(targetA, 11), process(targetA, 11), process(own, 1), process(targetB, 12)])
        XCTAssertTrue(monitor.isActive)
        XCTAssertEqual(monitor.runningTargetProcessCount, 1)
        monitor.receiveLaunch(process(targetA, 11))
        XCTAssertEqual(monitor.runningTargetProcessCount, 1)
    }

    func testMultiplePIDsRequireLastMatchingTermination() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own)
        monitor.receiveLaunch(process(targetA, 11)); monitor.receiveLaunch(process(targetA, 12))
        monitor.receiveTerminate(process(targetA, 11))
        XCTAssertTrue(monitor.isActive)
        monitor.receiveTerminate(process(targetA, 12))
        XCTAssertFalse(monitor.isActive)
    }

    func testDefaultAutoDeactivateClearsAfterLastTargetPIDOnly() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA, targetB], ownBundleIdentifier: own)
        monitor.seed(alreadyRunning: [process(targetA, 11), process(targetB, 12)])
        monitor.receiveTerminate(process(targetA, 11))
        XCTAssertTrue(monitor.isActive)
        monitor.receiveTerminate(process(targetB, 12))
        XCTAssertFalse(monitor.isActive)
        XCTAssertFalse(monitor.retainedAfterExit)
        let batteryStillApplies = PowerGovernor.evaluate(PowerGovernor.State(
            energySavingBattery: true, energySavingBehaviorLevel: .frozen,
            energySavingApplications: monitor.isActive, applicationEnergySavingBehaviorLevel: .released))
        XCTAssertEqual(batteryStillApplies.level, .frozen)
        XCTAssertEqual(batteryStillApplies.reasons, [.energySavingBattery])
    }

    func testAutoDeactivateOnlyClearsApplicationSourceAndRetentionCanBeReleased() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own,
                                                     autoDeactivateAfterLastTargetExit: false)
        monitor.seed(alreadyRunning: [process(targetA, 11)])
        monitor.receiveTerminate(process(targetA, 11))
        XCTAssertTrue(monitor.retainedAfterExit)
        XCTAssertTrue(monitor.isActive)
        monitor.releaseRetainedSourceManually()
        XCTAssertFalse(monitor.isActive)
        let otherReasons = PowerGovernor.evaluate(PowerGovernor.State(energySavingManual: true,
            energySavingBehaviorLevel: .frozen, energySavingApplications: monitor.isActive,
            applicationEnergySavingBehaviorLevel: .released))
        XCTAssertEqual(otherReasons.level, .frozen)
        XCTAssertEqual(otherReasons.reasons, [.energySavingManual])
    }

    func testTargetListChangesReseedSnapshotAndEmptyListDisablesSource() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own,
                                                     autoDeactivateAfterLastTargetExit: false)
        monitor.seed(alreadyRunning: [process(targetA, 11), process(targetB, 12)])
        monitor.setTargets([targetB], alreadyRunning: [process(targetA, 11), process(targetB, 12)])
        XCTAssertTrue(monitor.isActive)
        XCTAssertEqual(monitor.runningTargetProcessCount, 1)
        monitor.setTargets([], alreadyRunning: [])
        XCTAssertFalse(monitor.retainedAfterExit)
        XCTAssertFalse(monitor.isActive)
    }

    func testPIDReuseAndStaleTerminationDoNotEraseReplacement() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA, targetB], ownBundleIdentifier: own)
        monitor.receiveLaunch(process(targetA, 11))
        monitor.receiveLaunch(process(targetB, 11))
        XCTAssertEqual(monitor.runningTargetProcessCount, 1)
        monitor.receiveTerminate(process(targetA, 11))
        XCTAssertTrue(monitor.isActive)
        monitor.receiveTerminate(process(targetB, 11))
        XCTAssertFalse(monitor.isActive)
    }

    func testSameBundlePIDReuseRejectsStaleTerminationWhenLaunchDatesAreKnown() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own)
        let oldLaunch = Date(timeIntervalSince1970: 100)
        let newLaunch = Date(timeIntervalSince1970: 200)
        monitor.receiveLaunch(process(targetA, 11, oldLaunch))
        monitor.receiveLaunch(process(targetA, 11, newLaunch))
        monitor.receiveTerminate(process(targetA, 11, oldLaunch))
        XCTAssertTrue(monitor.isActive)
        XCTAssertEqual(monitor.runningTargetProcessCount, 1)
        monitor.receiveTerminate(process(targetA, 11, newLaunch))
        XCTAssertFalse(monitor.isActive)
    }

    func testUnknownAndDuplicateLifecycleEventsAreIdempotent() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own)
        monitor.receiveTerminate(process(targetA, 98))
        monitor.receiveLaunch(process(targetA, 11)); monitor.receiveLaunch(process(targetA, 11))
        monitor.receiveTerminate(process(targetA, 11)); monitor.receiveTerminate(process(targetA, 11))
        XCTAssertFalse(monitor.isActive)
        XCTAssertEqual(monitor.runningTargetProcessCount, 0)
    }

    func testConfigurationSnapshotDropsMissingPreviouslyTrackedPID() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own)
        monitor.seed(alreadyRunning: [process(targetA, 11)])
        monitor.setTargets([targetA, targetB], alreadyRunning: [process(targetB, 12)])
        XCTAssertEqual(monitor.runningBundleByPID, [12: targetB])
        monitor.receiveTerminate(process(targetB, 12))
        XCTAssertFalse(monitor.isActive)
    }

    func testTargetNormalizationFiltersSelfAndDuplicatesButPreservesCase() {
        XCTAssertEqual(ApplicationEnergyTargets.normalized([" ", "  \(targetA) ", targetA, own, "COM.example.Editor", targetB], ownBundleIdentifier: own), [targetA, "COM.example.Editor", targetB])
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [own, targetA], ownBundleIdentifier: own)
        monitor.seed(alreadyRunning: [process(own, 1), process(targetA, -1), process(targetA, 0)])
        XCTAssertFalse(monitor.isActive)
        XCTAssertEqual(monitor.targetBundleIdentifiers, [targetA])
    }

    func testStaleLaunchAndDateLessDuplicatePreserveKnownGeneration() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA, targetB], ownBundleIdentifier: own)
        let old = Date(timeIntervalSince1970: 100), current = Date(timeIntervalSince1970: 200)
        monitor.receiveLaunch(process(targetA, 11, current))
        monitor.receiveLaunch(process(targetB, 11, old))
        monitor.receiveLaunch(process(targetA, 11))
        XCTAssertEqual(monitor.runningLaunchDateByPID[11], current)
        monitor.receiveTerminate(process(targetA, 11))
        XCTAssertTrue(monitor.isActive)
        monitor.seed(alreadyRunning: [])
        XCTAssertFalse(monitor.isActive)
    }

    func testNonTargetPIDReplacementRemovesOldTarget() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own)
        monitor.receiveLaunch(process(targetA, 11, Date(timeIntervalSince1970: 100)))
        monitor.receiveLaunch(process(targetB, 11, Date(timeIntervalSince1970: 200)))
        XCTAssertFalse(monitor.isActive)
    }

    func testRetainingPolicyLatchesActivationBeforeAnyExit() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own, autoDeactivateAfterLastTargetExit: false)
        monitor.seed(alreadyRunning: [process(targetA, 11)])
        XCTAssertTrue(monitor.retainedAfterExit)
        monitor.releaseRetainedSourceManually()
        XCTAssertFalse(monitor.retainedAfterExit)
        XCTAssertTrue(monitor.isActive)
        monitor.receiveTerminate(process(targetA, 11))
        XCTAssertTrue(monitor.retainedAfterExit)
    }

    func testStartupClearsInvalidRetentionForEmptyTargetsOrAutomaticPolicy() {
        var empty = ApplicationEnergySourceMonitor(ownBundleIdentifier: own, autoDeactivateAfterLastTargetExit: false, retainedAfterExit: true)
        empty.seed(alreadyRunning: [])
        XCTAssertFalse(empty.isActive)
        let automatic = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own, retainedAfterExit: true)
        XCTAssertFalse(automatic.isActive)
    }

    func testChangingAutomaticPolicyWhileTargetRunsLatchesThenClearsOnlyRetention() {
        var monitor = ApplicationEnergySourceMonitor(targetBundleIdentifiers: [targetA], ownBundleIdentifier: own)
        monitor.seed(alreadyRunning: [process(targetA, 11)])
        monitor.setAutoDeactivateAfterLastTargetExit(false)
        XCTAssertTrue(monitor.retainedAfterExit)
        monitor.setAutoDeactivateAfterLastTargetExit(true)
        XCTAssertFalse(monitor.retainedAfterExit)
        XCTAssertTrue(monitor.isActive)
        monitor.receiveTerminate(process(targetA, 11))
        XCTAssertFalse(monitor.isActive)
    }
}
