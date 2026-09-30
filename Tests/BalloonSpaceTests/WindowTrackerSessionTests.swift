import AppKit
import XCTest
import BalloonCore
@testable import BalloonSpace

private final class TrackerLocked<Value> {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func use<Result>(_ body: (inout Value) -> Result) -> Result {
        lock.lock(); defer { lock.unlock() }
        return body(&value)
    }
}

final class WindowTrackerSessionTests: XCTestCase {
    private func snapshot(_ generation: UInt64) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: Double(generation), windows: [
            WindowObstacle(id: Int(generation), frame: BoardRect(x: Double(generation), y: 0, width: 1, height: 1))
        ])
    }

    func testStopCancelsThreadBeforeItsRunLoopRegistration() {
        let tracker = WindowTracker()
        tracker.captureHz = 1
        let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let oldExited = expectation(description: "cancelled startup exited")
        let currentPublished = expectation(description: "replacement session published")
        let calls = TrackerLocked(0)
        tracker.beforeSessionRegisterForTesting = { generation in
            if generation == 1 {
                entered.signal()
                XCTAssertEqual(release.wait(timeout: .now() + 3), .success)
            }
        }
        tracker.onSessionExitForTesting = { if $0 == 1 { oldExited.fulfill() } }
        tracker.snapshotProviderForTesting = { generation in
            calls.use { $0 += 1 }
            return self.snapshot(generation)
        }
        tracker.onUpdate = { snapshot, _ in
            XCTAssertEqual(snapshot.windows.map(\.id), [3])
            currentPublished.fulfill()
        }
        defer { release.signal(); tracker.stop() }
        tracker.start(mode: .polling)
        XCTAssertEqual(entered.wait(timeout: .now() + 1), .success)
        tracker.stop() // Returns even though the unregistered thread is blocked.
        tracker.start(mode: .polling)
        wait(for: [currentPublished], timeout: 1)
        release.signal()
        wait(for: [oldExited], timeout: 1)
        XCTAssertEqual(calls.use { $0 }, 1)
    }

    func testCancelledQueryCannotPublishOrPolluteReplacementHistory() {
        let tracker = WindowTracker()
        tracker.captureHz = 1
        let original = BoardRect(x: 99, y: 0, width: 1, height: 1)
        tracker.setPreviousFramesForTesting([99: original])
        let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let replacement = expectation(description: "replacement history published")
        let oldExited = expectation(description: "cancelled query exited")
        tracker.onSessionExitForTesting = { if $0 == 1 { oldExited.fulfill() } }
        tracker.snapshotProviderForTesting = { generation in
            if generation == 1 {
                entered.signal()
                XCTAssertEqual(release.wait(timeout: .now() + 3), .success)
            } else {
                XCTAssertEqual(tracker.previousFramesForTesting(), [99: original])
            }
            return self.snapshot(generation)
        }
        tracker.onUpdate = { snapshot, _ in
            XCTAssertEqual(snapshot.windows.map(\.id), [3], "old query must be discarded")
            replacement.fulfill()
        }
        defer { release.signal(); tracker.stop() }
        tracker.start(mode: .polling)
        XCTAssertEqual(entered.wait(timeout: .now() + 1), .success)
        tracker.stop() // No join or refreshGate acquisition on the calling thread.
        tracker.start(mode: .polling)
        release.signal()
        wait(for: [replacement, oldExited], timeout: 1)
        XCTAssertEqual(tracker.previousFramesForTesting().keys.sorted(), [3])
    }

    func testStopBeforeRunEntryExitsWithoutLosingCancellation() {
        let tracker = WindowTracker()
        tracker.captureHz = 1
        tracker.snapshotProviderForTesting = { self.snapshot($0) }
        let atRunEntry = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let exited = expectation(description: "stopped before Run exited")
        tracker.beforeRunLoopForTesting = { _ in
            atRunEntry.signal()
            XCTAssertEqual(release.wait(timeout: .now() + 3), .success)
        }
        tracker.onSessionExitForTesting = { _ in exited.fulfill() }
        defer { release.signal(); tracker.stop() }
        tracker.start(mode: .polling)
        XCTAssertEqual(atRunEntry.wait(timeout: .now() + 1), .success)
        tracker.stop()
        release.signal()
        wait(for: [exited], timeout: 1)
        XCTAssertEqual(tracker.liveSessionCountForTesting, 0)
    }

    func testRapidStartsLeaveOneCurrentWorkerAndStopLeavesNone() {
        let tracker = WindowTracker()
        tracker.captureHz = 1
        let oldExited = expectation(description: "old sessions exited")
        oldExited.expectedFulfillmentCount = 19
        let latestPublished = expectation(description: "latest session published")
        let latestExited = expectation(description: "latest session exited")
        tracker.snapshotProviderForTesting = { self.snapshot($0) }
        tracker.onSessionExitForTesting = { generation in
            if generation == 20 { latestExited.fulfill() } else { oldExited.fulfill() }
        }
        tracker.onUpdate = { snapshot, _ in
            if snapshot.windows.first?.id == 20 { latestPublished.fulfill() }
        }
        defer { tracker.stop() }
        for _ in 0..<20 { tracker.start(mode: .polling) }
        wait(for: [oldExited, latestPublished], timeout: 2)
        XCTAssertEqual(tracker.liveSessionCountForTesting, 1)
        tracker.stop()
        wait(for: [latestExited], timeout: 1)
        XCTAssertEqual(tracker.liveSessionCountForTesting, 0)
    }

    func testSamplerDistinguishesExpiredPendingFailureAndConfirmedEmpty() {
        let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let reads = TrackerLocked(0)
        let rect = CGRect(x: 100, y: 850, width: 800, height: 50)
        let sampler = DockAXFrameSampler(readFrames: { _ in
            let count = reads.use { $0 += 1; return $0 }
            if count == 2 {
                entered.signal()
                XCTAssertEqual(release.wait(timeout: .now() + 3), .success)
                return ([], [:], false)
            }
            return (count == 1 ? [rect] : [], [:], true)
        }, trusted: { true })
        defer { release.signal() }
        let first = expectation(description: "initial reading")
        let base = ProcessInfo.processInfo.systemUptime
        XCTAssertEqual(sampler.snapshot(pids: [11], now: base, onSample: { first.fulfill() }).availability, .pending)
        wait(for: [first], timeout: 1)
        let fresh = sampler.snapshot(pids: [11], now: base + 0.01, requestSample: false)
        XCTAssertEqual(fresh.availability, .fresh)
        XCTAssertEqual(fresh.frames[11], [rect])
        XCTAssertEqual(sampler.snapshot(pids: [12], now: base + 0.01, requestSample: false).availability, .unavailable)
        let superseded = expectation(description: "old completion must not own new session")
        superseded.isInverted = true
        XCTAssertEqual(sampler.snapshot(pids: [11], now: base + 0.5,
            onSample: { superseded.fulfill() }).availability, .pending)
        XCTAssertEqual(entered.wait(timeout: .now() + 1), .success)
        let completed = expectation(description: "current completion owns pending request")
        _ = sampler.snapshot(pids: [11], now: base + 0.51, requestSample: false,
                             onSample: { completed.fulfill() })
        XCTAssertEqual(sampler.snapshot(pids: [11], now: base + 0.76, requestSample: false,
                             onSample: { completed.fulfill() }).availability, .unavailable)
        release.signal()
        wait(for: [completed], timeout: 1)
        XCTAssertEqual(sampler.snapshot(pids: [11], now: base + 0.8, requestSample: false).availability, .unavailable)
        let empty = expectation(description: "successful empty reading")
        _ = sampler.snapshot(pids: [11], now: base + 1, onSample: { empty.fulfill() })
        wait(for: [empty], timeout: 1)
        let confirmedEmpty = sampler.snapshot(pids: [11], now: base + 1.01, requestSample: false)
        XCTAssertEqual(confirmedEmpty.availability, .fresh)
        XCTAssertEqual(confirmedEmpty.frames[11], [])
        wait(for: [superseded], timeout: 0.05)
        XCTAssertEqual(reads.use { $0 }, 3, "completion and timeout never start independent AX loops")
    }

    private func rawWindows(dockVisible: Bool = true, ordinaryX: CGFloat = 1) -> [[String: Any]] {
        func window(_ id: Int, _ pid: Int, _ owner: String, _ layer: Int, _ frame: CGRect) -> [String: Any] {
            [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid,
             kCGWindowOwnerName as String: owner, kCGWindowLayer as String: layer,
             kCGWindowAlpha as String: 1.0, kCGWindowBounds as String: frame.dictionaryRepresentation]
        }
        let ordinary = window(2, 22, "Fixture", 0, CGRect(x: ordinaryX, y: 300, width: 100, height: 100))
        return dockVisible ? [window(1, 11, "Dock", 20, CGRect(x: 0, y: 0, width: 1000, height: 900)), ordinary] : [ordinary]
    }

    private func dockTracker(_ sampler: DockAXFrameSampler) -> WindowTracker {
        let tracker = WindowTracker(dockAXSampler: sampler)
        tracker.captureHz = 1
        tracker.boundsInsetPoints = 0
        tracker.dockIdentityForTesting = { $0 == 11 }
        tracker.dockEdgeForTesting = .bottom
        tracker.screenProbes = { [ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: 0, width: 1000, height: 900))] }
        tracker.pointsToMeters = { BoardRect(x: Double($0.minX), y: Double($0.minY),
                                             width: Double($0.width), height: Double($0.height)) }
        tracker.fullWindowIDsProviderForTesting = { [1, 2] }
        return tracker
    }

    func testPendingTimeoutKeepsEligibleDockWhileOrdinaryWindowUpdatesAndCGHideRemovesImmediately() {
        let pendingEntered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let reads = TrackerLocked(0)
        let sampler = DockAXFrameSampler(readFrames: { _ in
            let count = reads.use { $0 += 1; return $0 }
            if count == 2 {
                pendingEntered.signal()
                XCTAssertEqual(release.wait(timeout: .now() + 3), .success)
                return ([], [:], false)
            }
            return ([CGRect(x: 100, y: 850, width: 800, height: 50)], [:], true)
        }, trusted: { true })
        let tracker = dockTracker(sampler)
        let state = TrackerLocked((hidden: false, moved: false, first: false, retained: false, removed: false))
        tracker.rawWindowsProviderForTesting = {
            state.use { self.rawWindows(dockVisible: !$0.hidden, ordinaryX: $0.moved ? 2 : 1) }
        }
        let initial = expectation(description: "confirmed initial Dock")
        let retained = expectation(description: "timeout still publishes latest ordinary window")
        let hidden = expectation(description: "current CG absence removes Dock")
        tracker.onUpdate = { [weak tracker] snapshot, _ in
            guard let tracker else { return }
            let dock = snapshot.windows.first { $0.id == 1 }
            let phase = state.use { value -> Int in
                if !value.first { value.first = true; return 1 }
                if value.hidden {
                    if !value.removed { value.removed = true; return 3 }
                } else if value.moved && !value.retained { value.retained = true; return 2 }
                return 0
            }
            if phase == 1 {
                XCTAssertNotNil(dock)
                initial.fulfill()
            } else if phase == 2 {
                XCTAssertNotNil(dock, "expired pending AX must not create a fake disappearance")
                XCTAssertEqual(snapshot.windows.first { $0.id == 2 }?.frame.x, 2)
                let selected = tracker.currentDockDiagnostics["selectedBackgrounds"] as? [[String: Any]]
                XCTAssertEqual(selected?.first?["source"] as? String, "lastConfirmedAXList")
                XCTAssertEqual(selected?.first?["geometryFresh"] as? Bool, false)
                XCTAssertEqual(selected?.first?["axUnavailable"] as? Bool, true)
                XCTAssertGreaterThan(selected?.first?["confirmedAgeSeconds"] as? Double ?? 0, 0.25)
                retained.fulfill()
            } else if phase == 3 {
                XCTAssertNil(dock)
                hidden.fulfill()
            } else if !state.use({ $0.hidden }) {
                XCTAssertNotNil(dock)
            }
        }
        defer { release.signal(); tracker.stop() }
        tracker.start(mode: .polling)
        wait(for: [initial], timeout: 1)
        state.use { $0.moved = true }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { tracker.requestRefreshForTesting() }
        XCTAssertEqual(pendingEntered.wait(timeout: .now() + 1), .success)
        wait(for: [retained], timeout: 1)
        state.use { $0.hidden = true }
        tracker.requestRefreshForTesting()
        wait(for: [hidden], timeout: 0.5)
        XCTAssertEqual(reads.use { $0 }, 2, "timeout and CG-hide validation cannot launch independent AX work")
        release.signal()
    }

    func testSuccessfulEmptyAXResultConfirmsDockRemovalAfterExpiredPending() {
        let reads = TrackerLocked(0)
        let sampler = DockAXFrameSampler(readFrames: { _ in
            let count = reads.use { $0 += 1; return $0 }
            return (count == 1 ? [CGRect(x: 100, y: 850, width: 800, height: 50)] : [], [:], true)
        }, trusted: { true })
        let tracker = dockTracker(sampler)
        tracker.rawWindowsProviderForTesting = { self.rawWindows() }
        let first = expectation(description: "initial confirmed background")
        let none = expectation(description: "successful empty confirmation removes background")
        let seen = TrackerLocked(false)
        tracker.onUpdate = { snapshot, _ in
            if snapshot.windows.contains(where: { $0.id == 1 }) {
                if !seen.use({ let prior = $0; $0 = true; return prior }) { first.fulfill() }
            } else {
                XCTAssertTrue(seen.use { $0 }, "pending initial result cannot publish as confirmed absent")
                none.fulfill()
            }
        }
        defer { tracker.stop() }
        tracker.start(mode: .polling)
        wait(for: [first], timeout: 1)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { tracker.requestRefreshForTesting() }
        wait(for: [none], timeout: 1)
        XCTAssertEqual(reads.use { $0 }, 2)
        XCTAssertEqual(tracker.currentDockDiagnostics["complete"] as? Bool, true)
    }

    func testDegradedDockRetentionRequiresCurrentIdentityContainerAndScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 900)
        let rect = NSRect(x: 100, y: 0, width: 800, height: 50)
        let container = CGRect(x: 0, y: 0, width: 1000, height: 900)
        let previous = WindowTracker.ConfirmedDockBackground(pid: 11, cgContainer: container,
            pointFrame: rect, screen: screen, mainScreenTop: 900, edge: .bottom, confirmedAt: 1)
        func retained(id: Int = 1, pid: pid_t = 11, bounds: CGRect? = nil, onScreen: Bool = true,
                      screens: [NSRect]? = nil, top: CGFloat = 900, edge: DockGeometry.Edge = .bottom) -> [Int: NSRect] {
            WindowTracker.retainedDockBackgrounds([1: previous], windows: [
                .init(id: id, pid: pid, name: nil, cgBounds: bounds ?? container, onScreen: onScreen)
            ], mainScreenTop: top, screens: screens ?? [screen], edge: edge)
        }
        XCTAssertEqual(retained(), [1: rect])
        XCTAssertTrue(retained(id: 2).isEmpty)
        XCTAssertTrue(retained(pid: 12).isEmpty)
        XCTAssertTrue(retained(bounds: CGRect(x: 0, y: 0, width: 999, height: 900)).isEmpty)
        XCTAssertTrue(retained(onScreen: false).isEmpty)
        XCTAssertTrue(retained(screens: [NSRect(x: 1, y: 0, width: 1000, height: 900)]).isEmpty)
        XCTAssertTrue(retained(top: 901).isEmpty)
        XCTAssertTrue(retained(edge: .left).isEmpty)
        XCTAssertEqual(WindowTracker.dockPublicationDecision(needsAX: true, availability: .pending), .deferPending)
        XCTAssertEqual(WindowTracker.dockPublicationDecision(needsAX: false, availability: .pending), .publish)
        XCTAssertEqual(WindowTracker.dockPublicationDecision(needsAX: true, availability: .pending,
            confirmedCGInvalidated: true), .publish)
        XCTAssertEqual(WindowTracker.dockPublicationDecision(needsAX: true, availability: .unavailable), .publish)
        XCTAssertEqual(WindowTracker.dockPublicationDecision(needsAX: true, availability: .fresh), .publish)
    }
}
