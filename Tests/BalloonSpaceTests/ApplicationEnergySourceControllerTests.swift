import XCTest
import AppKit
@testable import BalloonSpace

@MainActor
private final class TestApplicationProcessSource: ApplicationEnergyProcessSource {
    var processes: [ApplicationEnergyProcess] = []
    var handler: (@MainActor () -> Void)?
    var startCount = 0
    var stopCount = 0
    var snapshotCount = 0
    var snapshotObservedSubscription = false
    func start(onChange: @escaping @MainActor () -> Void) { startCount += 1; handler = onChange }
    func snapshot() -> [ApplicationEnergyProcess] {
        snapshotCount += 1
        snapshotObservedSubscription = handler != nil
        return processes
    }
    func stop() { stopCount += 1; handler = nil }
    func emit(_ processes: [ApplicationEnergyProcess]) { self.processes = processes; handler?() }
}

final class ApplicationEnergySourceControllerTests: XCTestCase {
    private static let own = "com.example.BalloonSpace"
    private static let target = "com.example.Editor"
    private static let other = "com.example.Browser"
    private static func process(_ bundle: String = target, _ pid: Int32 = 11, _ date: Date? = nil) -> ApplicationEnergyProcess {
        .init(bundleIdentifier: bundle, processIdentifier: pid, launchDate: date)
    }
    private static func settings(autoDeactivate: Bool = true) -> AppSettings {
        var settings = AppSettings()
        settings.applicationEnergySavingTargetBundleIdentifiers = [target]
        settings.applicationEnergySourceAutoDeactivate = autoDeactivate
        return settings
    }

    func testRealWorkspaceAdapterReceivesPublicNotificationOnMainActorAndStops() async {
        let changed = expectation(description: "workspace notification delivered on main actor")
        let source = await MainActor.run { WorkspaceApplicationEnergyProcessSource() }
        await MainActor.run {
            source.start {
                XCTAssertTrue(Thread.isMainThread)
                changed.fulfill()
            }
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        }
        await fulfillment(of: [changed], timeout: 2)
        let stopped = expectation(description: "stopped observer cannot deliver")
        stopped.isInverted = true
        await MainActor.run {
            source.start { stopped.fulfill() }
            // A callback queued before stop must fail the adapter's generation check.
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil)
            source.stop()
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        }
        await fulfillment(of: [stopped], timeout: 0.15)
    }

    func testStartupRegistersBeforeSnapshotAndPublishesAlreadyRunningTargetOnMainActor() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            source.processes = [Self.process()]
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            var states: [Bool] = []
            controller.onChange = { active, _ in XCTAssertTrue(Thread.isMainThread); states.append(active) }
            controller.start(settings: Self.settings())
            XCTAssertTrue(source.snapshotObservedSubscription)
            XCTAssertEqual(source.startCount, 1)
            XCTAssertEqual(states, [true])
            XCTAssertTrue(controller.isActive)
            controller.stop()
        }
    }

    func testCompleteLifecycleSnapshotsKeepMultipleInstancesAndDeduplicateEvents() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            var states: [Bool] = []
            controller.onChange = { active, _ in states.append(active) }
            controller.start(settings: Self.settings())
            source.emit([Self.process(), Self.process(Self.target, 12)])
            source.emit([Self.process(), Self.process(Self.target, 12)])
            source.emit([Self.process(Self.target, 12)])
            XCTAssertTrue(controller.isActive)
            source.emit([])
            source.emit([])
            XCTAssertEqual(states, [false, true, false])
            XCTAssertFalse(controller.retainedAfterExit)
            controller.stop()
        }
    }

    func testAuthoritativeSnapshotHandlesSamePIDReuseWithoutLaunchDatesAndStaleEvents() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            controller.start(settings: Self.settings())
            source.emit([Self.process()])
            source.emit([Self.process()]) // A delayed exit notification reads the still-running replacement.
            XCTAssertTrue(controller.isActive)
            source.emit([Self.process(Self.other)]) // Same PID, different non-target process.
            XCTAssertFalse(controller.isActive)
            source.emit([Self.process()])
            source.emit([])
            XCTAssertFalse(controller.isActive)
            controller.stop()
        }
    }

    func testOnlyObservesApplicationsWhileTargetsAreConfigured() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            controller.start(settings: AppSettings())
            source.emit([Self.process()])
            XCTAssertEqual(source.startCount, 0)
            XCTAssertEqual(source.snapshotCount, 0)

            controller.configure(settings: Self.settings())
            XCTAssertTrue(source.snapshotObservedSubscription)
            XCTAssertEqual(source.startCount, 1)
            XCTAssertEqual(source.snapshotCount, 1)
            XCTAssertTrue(controller.isActive)

            let queued = source.handler
            controller.configure(settings: AppSettings())
            queued?()
            XCTAssertFalse(controller.isActive)
            XCTAssertEqual(source.stopCount, 1)
            XCTAssertEqual(source.snapshotCount, 1)

            controller.configure(settings: Self.settings())
            XCTAssertEqual(source.startCount, 2)
            XCTAssertEqual(source.snapshotCount, 2)
            XCTAssertTrue(controller.isActive)
            controller.stop()
        }
    }

    func testTargetConfigurationUsesFreshSnapshotAndClearingListClearsPersistentSource() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            source.processes = [Self.process()]
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            var settings = Self.settings(autoDeactivate: false)
            controller.start(settings: settings)
            XCTAssertTrue(controller.retainedAfterExit)
            source.processes = [Self.process(Self.other, 12)]
            settings.applicationEnergySavingTargetBundleIdentifiers = [Self.other]
            controller.configure(settings: settings)
            XCTAssertEqual(controller.monitor.runningBundleByPID, [12: Self.other])
            settings.applicationEnergySavingTargetBundleIdentifiers = []
            controller.configure(settings: settings)
            XCTAssertFalse(controller.isActive)
            XCTAssertFalse(controller.retainedAfterExit)
            controller.stop()
        }
    }

    func testConfigurationChangesAutomaticPolicyWithoutDroppingRunningSource() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            source.processes = [Self.process()]
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            var settings = Self.settings()
            controller.start(settings: settings)
            settings.applicationEnergySourceAutoDeactivate = false
            controller.configure(settings: settings)
            XCTAssertTrue(controller.retainedAfterExit)
            settings.applicationEnergySourceAutoDeactivate = true
            settings.applicationEnergySourceRetained = true // A stale persisted key cannot override automatic policy.
            controller.configure(settings: settings)
            XCTAssertFalse(controller.retainedAfterExit)
            XCTAssertTrue(controller.isActive)
            source.emit([])
            XCTAssertFalse(controller.isActive)
            controller.stop()
        }
    }

    func testRetainedActivationIsActuallySavedAndDecodedAcrossOfflineTargetExit() async throws {
        try await MainActor.run {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BalloonSpace-D2-restart-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            print("D2 restart fixture retained at \(directory.path)")
            let file = directory.appendingPathComponent("settings.json")
            var settings = Self.settings(autoDeactivate: false)
            let source = TestApplicationProcessSource()
            source.processes = [Self.process()]
            let first = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            var saveError: Error?
            first.onChange = { _, retained in
                settings.applicationEnergySourceRetained = retained
                do { try JSONEncoder().encode(settings).write(to: file, options: .atomic) }
                catch { saveError = error }
            }
            first.start(settings: settings)
            XCTAssertNil(saveError)
            XCTAssertTrue(settings.applicationEnergySourceRetained) // Saved before last exit, not just after it.
            first.stop()
            let saved = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: file))
            let restartSource = TestApplicationProcessSource() // Target exited while BalloonSpace was stopped.
            let restarted = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: restartSource)
            restarted.start(settings: saved)
            XCTAssertTrue(restarted.isActive)
            XCTAssertTrue(restarted.retainedAfterExit)
            restarted.releaseRetainedSourceManually()
            XCTAssertFalse(restarted.isActive)
            restarted.stop()
        }
    }

    func testManualReleaseWhileRunningClearsOnlyLatchAndLastExitRetainsAgain() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            source.processes = [Self.process()]
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            controller.start(settings: Self.settings(autoDeactivate: false))
            controller.releaseRetainedSourceManually()
            XCTAssertFalse(controller.retainedAfterExit)
            XCTAssertTrue(controller.isActive)
            source.emit([])
            XCTAssertTrue(controller.retainedAfterExit)
            XCTAssertTrue(controller.isActive)
            controller.stop()
        }
    }

    func testSynchronousPersistenceConfigurationReentryDoesNotResurrectClearedLatch() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            source.processes = [Self.process()]
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            var settings = Self.settings(autoDeactivate: false)
            var count = 0
            controller.onChange = { _, retained in
                count += 1
                guard settings.applicationEnergySourceRetained != retained else { return }
                settings.applicationEnergySourceRetained = retained
                controller.configure(settings: settings) // Same synchronous path as SettingsStore.didChange.
            }
            controller.start(settings: settings)
            XCTAssertTrue(settings.applicationEnergySourceRetained)
            controller.releaseRetainedSourceManually()
            XCTAssertFalse(settings.applicationEnergySourceRetained)
            XCTAssertFalse(controller.retainedAfterExit)
            settings.applicationEnergySourceAutoDeactivate = true
            controller.configure(settings: settings)
            source.emit([])
            XCTAssertFalse(controller.isActive)
            XCTAssertEqual(count, 3)
            controller.stop()
            controller.onChange = nil
        }
    }

    func testStopIgnoresQueuedCallbackAndRepeatedStartDoesNotMultiplySubscriptions() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            controller.start(settings: Self.settings())
            controller.start(settings: Self.settings())
            XCTAssertEqual(source.startCount, 1)
            let queued = source.handler
            controller.stop()
            source.processes = [Self.process()]
            queued?()
            XCTAssertFalse(controller.isActive)
            XCTAssertEqual(source.stopCount, 1)
            controller.start(settings: Self.settings())
            XCTAssertEqual(source.startCount, 2)
            XCTAssertTrue(controller.isActive)
            controller.stop()
        }
    }

    func testBehaviorOnlyConfigurationDoesNotResnapshotOrChangeActivity() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            source.processes = [Self.process()]
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            var settings = Self.settings()
            controller.start(settings: settings)
            let snapshots = source.snapshotCount
            settings.applicationEnergySavingBehavior = .release
            controller.configure(settings: settings)
            XCTAssertEqual(source.snapshotCount, snapshots)
            XCTAssertTrue(controller.isActive)
            controller.stop()
        }
    }

    func testCombinedImportedConfigurationValidatesRetentionAgainstFinalTargets() async {
        await MainActor.run {
            let source = TestApplicationProcessSource()
            let controller = ApplicationEnergySourceController(ownBundleIdentifier: Self.own, source: source)
            controller.start(settings: AppSettings())
            var imported = Self.settings(autoDeactivate: false)
            imported.applicationEnergySourceRetained = true
            controller.configure(settings: imported)
            XCTAssertTrue(controller.isActive)
            imported.applicationEnergySavingTargetBundleIdentifiers = []
            controller.configure(settings: imported)
            XCTAssertFalse(controller.isActive)
            XCTAssertFalse(controller.retainedAfterExit)
            controller.stop()
        }
    }
}
