import Testing
import Foundation
import BalloonCore

@Suite final class WindowLifecycleEventTests {
    @Test func testCompetitionDropsPresentIDsAndRanksClosedAboveMinimized() {
        let events = [
            WindowLifecycleEvent(windowID: 20, reason: .minimized),
            WindowLifecycleEvent(windowID: 20, reason: .closed),
            WindowLifecycleEvent(windowID: 30, reason: .closed),
            WindowLifecycleEvent(windowID: 10, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 40, reason: .unconfirmed),
        ]
        let resolved = ObstacleSnapshot.resolvedWindowLifecycleEvents(
            presentWindowIDs: [30], events: events, removedWindowIDs: [20, 50])
        #expect(resolved == ([
            WindowLifecycleEvent(windowID: 10, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 20, reason: .closed),
            WindowLifecycleEvent(windowID: 40, reason: .unconfirmed),
            WindowLifecycleEvent(windowID: 50, reason: .closed),
        ]))
        #expect(ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: [30], events: events, removedWindowIDs: [20, 50]) == ([20, 50]))
    }

    @Test func testExplicitMinimizedEventIsNotUpgradedByTheLegacyRemovalList() {
        let events = [WindowLifecycleEvent(windowID: 7, reason: .minimized)]
        #expect(ObstacleSnapshot.resolvedWindowLifecycleEvents(
            presentWindowIDs: [], events: events, removedWindowIDs: [7]) == events)
        #expect(ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: [], events: events, removedWindowIDs: [7]) == [7])
        #expect(ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: [7], events: events, removedWindowIDs: [7]) == [])
    }

    @Test func testOffscreenReasonsDoNotDisconnect() {
        let events = [
            WindowLifecycleEvent(windowID: 1, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 2, reason: .unconfirmed),
        ]
        #expect(ObstacleSnapshot.disconnectingWindowIDs(presentWindowIDs: [], events: events).isEmpty)
    }
}
