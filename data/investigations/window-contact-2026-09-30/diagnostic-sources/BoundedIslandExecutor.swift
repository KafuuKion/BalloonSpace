import Foundation
import Dispatch

/// Synchronous bounded island execution. Each lane executes a fixed strided sequence with exclusive mutable cache
/// ownership. Results are returned in input order after all lanes join; no worker writes any committed World state.
enum BoundedIslandExecutor {
    static func map<Result>(count: Int, maximumWorkers: Int, solve: @escaping (Int, Int?) -> Result) -> [Result] {
        precondition(count >= 0 && (1...8).contains(maximumWorkers))
        let workers = min(count, maximumWorkers, max(1, ProcessInfo.processInfo.activeProcessorCount))
        guard workers > 1 else { return (0..<count).map { solve($0, nil) } }
        let operation = Operation(solve)
        let output = OrderedResults<Result>(count: count)
        DispatchQueue.concurrentPerform(iterations: workers) { lane in
            // Fixed assignments prevent scheduling from changing cache history within a lane.
            var completed: [(Int, Result)] = []
            for task in stride(from: lane, to: count, by: workers) {
                completed.append((task, operation.solve(task, lane)))
            }
            output.store(completed)
        }
        return output.values()
    }

    /// The solver closure captures immutable value snapshots plus lane-exclusive caches. Swift cannot infer that
    /// ownership from the callback index; this wrapper records that contract without marking the entire World Sendable.
    private final class Operation<Result>: @unchecked Sendable {
        let solve: (Int, Int?) -> Result
        init(_ solve: @escaping (Int, Int?) -> Result) { self.solve = solve }
    }

    /// Array mutation (including Swift copy-on-write bookkeeping) is locked even when workers own different indices.
    private final class OrderedResults<Result>: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [Result?]
        init(count: Int) { storage = Array(repeating: nil, count: count) }
        func store(_ completed: [(Int, Result)]) {
            lock.lock()
            defer { lock.unlock() }
            for (index, result) in completed { storage[index] = result }
        }
        func values() -> [Result] {
            lock.lock()
            defer { lock.unlock() }
            return storage.map { $0! }
        }
    }
}
