import AppKit
import XCTest
import BalloonCore
@testable import BalloonSpace

final class MinimizedWindowIdentityTests: XCTestCase {
    private let frame = CGRect(x: 120, y: 210, width: 640, height: 480)

    private func cg(_ id: Int, title: String? = "Report", frame: CGRect? = nil) -> TrackedWindowIdentity {
        TrackedWindowIdentity(id: id, pid: 42, title: title, frame: frame ?? self.frame)
    }

    private func ax(title: String? = "Report", frame: CGRect? = nil,
                    minimized: Bool? = true) -> AXWindowState {
        AXWindowState(title: title, frame: frame ?? self.frame, minimized: minimized)
    }

    func testUniquePIDTitleAndFrameConfirmsOnlyKnownOffscreenID() {
        let result = MinimizedWindowIdentity.confirmed(known: [101, 102], visible: [102],
            fullWindows: [cg(101), cg(102, frame: CGRect(x: 900, y: 80, width: 500, height: 300))],
            states: [42: [ax()]])
        XCTAssertEqual(result, [101])
    }

    func testDuplicateAXOrCGIdentityIsAmbiguous() {
        XCTAssertTrue(MinimizedWindowIdentity.confirmed(known: [101], visible: [],
            fullWindows: [cg(101)], states: [42: [ax(), ax()]]).isEmpty)
        XCTAssertTrue(MinimizedWindowIdentity.confirmed(known: [101, 102], visible: [],
            fullWindows: [cg(101), cg(102)], states: [42: [ax()]]).isEmpty)
    }

    func testMismatchOrIncompleteSiblingCannotConfirm() {
        let wrongFrame = CGRect(x: frame.minX + 2, y: frame.minY,
                                width: frame.width, height: frame.height)
        XCTAssertTrue(MinimizedWindowIdentity.confirmed(known: [101], visible: [],
            fullWindows: [cg(101)], states: [42: [ax(frame: wrongFrame)]]).isEmpty)
        XCTAssertTrue(MinimizedWindowIdentity.confirmed(known: [101], visible: [],
            fullWindows: [cg(101)], states: [42: [ax(), AXWindowState(title: nil, frame: nil, minimized: true)]]).isEmpty)
    }

    func testMissingAccessibilityPermissionFallsBackToRetainedOffscreen() {
        let sampler = MinimizedWindowSampler(readWindows: { _ in
            XCTFail("AX reader must not run without trust")
            return [self.ax()]
        }, trusted: { false })
        let sampled = expectation(description: "untrusted sample completes empty")
        XCTAssertTrue(sampler.snapshot(pids: [42], now: 20, onSample: { sampled.fulfill() }).isEmpty)
        wait(for: [sampled], timeout: 1)
        let events = WindowTracker.classifyWindowLifecycles(known: [101], visible: [], fullList: [101],
            confirmedMinimized: MinimizedWindowIdentity.confirmed(known: [101], visible: [],
                fullWindows: [cg(101)], states: sampler.snapshot(pids: [42], now: 20.01)))
        XCTAssertEqual(events, [WindowLifecycleEvent(windowID: 101, reason: .retainedOffscreen)])
    }

    func testUnavailableFullListRemainsUnconfirmedAndAbsentIDIsClosed() {
        XCTAssertEqual(WindowTracker.classifyWindowLifecycles(known: [101], visible: [], fullList: nil),
            [WindowLifecycleEvent(windowID: 101, reason: .unconfirmed)])
        XCTAssertEqual(WindowTracker.classifyWindowLifecycles(known: [101], visible: [], fullList: []),
            [WindowLifecycleEvent(windowID: 101, reason: .closed)])
    }
}
