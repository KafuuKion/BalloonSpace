import Foundation

// Transport only: not a pressure mapper/coordinator. World queue can revoke a host
// without sync-dispatching to main (main may already be blocked in queue.sync).
// MainActor owns actual coordinator teardown and sink neutralization.
final class PressureHostCancellationClock: @unchecked Sendable {
    private let lock = NSLock()
    private var epoch = UUID()
    func current() -> UUID { lock.lock(); defer { lock.unlock() }; return epoch }
    func isCurrent(_ expected: UUID) -> Bool { lock.lock(); defer { lock.unlock() }; return expected == epoch }
    @discardableResult func revoke() -> UUID {
        lock.lock(); defer { lock.unlock() }
        let old = epoch; epoch = UUID(); return old
    }
}
