import XCTest
import BalloonCore
@testable import BalloonSpace

final class ScopedConnectionCommandQueueTests: XCTestCase {
    func testOnlySingleDisconnectCommandsEnterQueueAndDrainConsumesBatch() {
        var queue = ScopedConnectionCommandQueue()
        let scope = NSObject()
        XCTAssertFalse(queue.enqueue(.disconnect(ids: [7], kinds: .all), scope: scope))
        XCTAssertTrue(queue.enqueue(.disconnectConnection(id: 0), scope: scope))
        XCTAssertTrue(queue.enqueue(.disconnectConnection(id: 9), scope: scope))
        let batch = queue.drain()
        XCTAssertEqual(ScopedConnectionCommandQueue.commands(in: batch, matching: scope),
                       [.disconnectConnection(id: 0), .disconnectConnection(id: 9)])
        XCTAssertTrue(queue.drain().isEmpty)
    }

    func testExecutionFiltersEachRetainedOwnerEvenAfterBatchWasDrained() {
        var queue = ScopedConnectionCommandQueue()
        let old = NSObject(), current = NSObject()
        queue.enqueue(.disconnectConnection(id: 0), scope: old)
        queue.enqueue(.disconnectConnection(id: 0), scope: current)
        let batch = queue.drain()
        XCTAssertEqual(ScopedConnectionCommandQueue.commands(in: batch, matching: current), [.disconnectConnection(id: 0)])
        XCTAssertTrue(ScopedConnectionCommandQueue.commands(in: batch, matching: nil).isEmpty)
        XCTAssertTrue(ScopedConnectionCommandQueue.commands(in: batch, matching: NSObject()).isEmpty)
    }

    func testReleaseClearsPendingScopedCommands() {
        var queue = ScopedConnectionCommandQueue()
        let scope = NSObject()
        queue.enqueue(.disconnectConnection(id: 0), scope: scope)
        queue.clear()
        XCTAssertTrue(queue.drain().isEmpty)
        queue.enqueue(.disconnectConnection(id: 1), scope: scope)
        XCTAssertEqual(ScopedConnectionCommandQueue.commands(in: queue.drain(), matching: scope), [.disconnectConnection(id: 1)])
    }
}
