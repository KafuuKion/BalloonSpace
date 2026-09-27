import XCTest
import BalloonCore

final class WindowLifecycleEventTests: XCTestCase {
    func testCompetitionDropsPresentIDsAndRanksClosedAboveMinimized() {
        let events = [
            WindowLifecycleEvent(windowID: 20, reason: .minimized),
            WindowLifecycleEvent(windowID: 20, reason: .closed),
            WindowLifecycleEvent(windowID: 30, reason: .closed),
            WindowLifecycleEvent(windowID: 10, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 40, reason: .unconfirmed),
        ]
        let resolved = ObstacleSnapshot.resolvedWindowLifecycleEvents(
            presentWindowIDs: [30], events: events, removedWindowIDs: [20, 50])
        XCTAssertEqual(resolved, [
            WindowLifecycleEvent(windowID: 10, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 20, reason: .closed),
            WindowLifecycleEvent(windowID: 40, reason: .unconfirmed),
            WindowLifecycleEvent(windowID: 50, reason: .closed),
        ])
        XCTAssertEqual(ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: [30], events: events, removedWindowIDs: [20, 50]), [20, 50])
    }

    func testExplicitMinimizedEventIsNotUpgradedByTheLegacyRemovalList() {
        let events = [WindowLifecycleEvent(windowID: 7, reason: .minimized)]
        XCTAssertEqual(ObstacleSnapshot.resolvedWindowLifecycleEvents(
            presentWindowIDs: [], events: events, removedWindowIDs: [7]), events)
        XCTAssertEqual(ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: [], events: events, removedWindowIDs: [7]), [7])
        XCTAssertEqual(ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: [7], events: events, removedWindowIDs: [7]), [])
    }

    func testOffscreenReasonsDoNotDisconnect() {
        let events = [
            WindowLifecycleEvent(windowID: 1, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 2, reason: .unconfirmed),
        ]
        XCTAssertTrue(ObstacleSnapshot.disconnectingWindowIDs(presentWindowIDs: [], events: events).isEmpty)
    }
}
