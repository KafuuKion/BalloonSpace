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

/// Persistent helper threads are independent of the outer GCD pool. Sessions serialize World copies before cache use.
/// Threads retain State only; State never owns the team or thread handles, so deinit can stop and join them.
final class BoundedAssemblyTeam: @unchecked Sendable {
    private final class Job: @unchecked Sendable {
        let generation: UInt64
        var run: (() -> Void)?
        let finished: () -> Void
        init(generation: UInt64, run: @escaping () -> Void, finished: @escaping () -> Void) { self.generation = generation; self.run = run; self.finished = finished }
    }
    private final class State: @unchecked Sendable {
        let condition = NSCondition()
        let exits = DispatchGroup()
        var slots: [Job?] = []
        var ready = 0
        var stopping = false
        var generation: UInt64 = 0
        var activeBatches = 0
        func loop(_ id: Int) {
            condition.lock()
            ready += 1
            condition.broadcast()
            var lastGeneration: UInt64 = 0
            while true {
                while slots[id] == nil && !stopping { condition.wait() }
                if stopping { condition.unlock(); return }
                let job = slots[id]!
                slots[id] = nil
                precondition(job.generation > lastGeneration)
                lastGeneration = job.generation
                condition.unlock()
                job.run?()
                // Release every input closure before signaling batch completion. The session still owns the team.
                job.run = nil
                job.finished()
                condition.lock()
            }
        }
    }
    private final class Batch<Result>: @unchecked Sendable {
        let generation: UInt64
        let condition = NSCondition()
        var storage: [Result?]
        var remaining: Int
        init(count: Int, lanes: Int, generation: UInt64) {
            self.generation = generation; storage = Array(repeating: nil, count: count); remaining = lanes
        }
        func store(_ values: [(Int, Result)], generation: UInt64) {
            precondition(generation == self.generation)
            condition.lock()
            for (index, value) in values { precondition(storage[index] == nil); storage[index] = value }
            condition.unlock()
        }
        func complete(generation: UInt64) {
            precondition(generation == self.generation)
            condition.lock()
            remaining -= 1
            precondition(remaining >= 0)
            condition.broadcast()
            condition.unlock()
        }
        func values() -> [Result] {
            condition.lock()
            defer { condition.unlock() }
            while remaining > 0 { condition.wait() }
            return storage.map { $0! }
        }
    }
    final class Session: @unchecked Sendable {
        private let owner: BoundedAssemblyTeam
        private(set) var budgets: [Int]
        private var helpers: [[Int]]
        fileprivate init(owner: BoundedAssemblyTeam, budgets: [Int]) {
            self.owner = owner; self.budgets = budgets
            helpers = []
            prepare(budgets: budgets)
        }
        func prepare(budgets: [Int]) {
            precondition(!budgets.isEmpty && budgets.allSatisfy { $0 >= 1 })
            owner.verifyQuiescent()
            owner.ensureHelpers(budgets.reduce(0, +) - budgets.count)
            self.budgets = budgets
            var next = 0
            helpers = budgets.map { budget in
                let result = Array(next..<(next + budget - 1)); next += budget - 1; return result
            }
        }
        deinit { owner.releaseLease() }
        func cohort(_ index: Int) -> Cohort { Cohort(session: self, index: index) }
        fileprivate func map<Result>(_ index: Int, count: Int, work: @escaping (Int) -> Result) -> [Result] {
            owner.map(count: count, helpers: helpers[index], work: work)
        }
    }
    struct Cohort: @unchecked Sendable {
        private let session: Session
        private let index: Int
        fileprivate init(session: Session, index: Int) { self.session = session; self.index = index }
        var budget: Int { session.budgets[index] }
        func map<Result>(count: Int, work: @escaping (Int) -> Result) -> [Result] {
            session.map(index, count: count, work: work)
        }
    }
    private let lease = NSCondition()
    private let state = State()
    private var leased = false
    private var threads: [Thread] = []

    static func budgets(bodyCounts: [Int], cap: Int) -> [Int] {
        precondition((1...4).contains(cap) && bodyCounts.allSatisfy { $0 > 0 })
        guard bodyCounts.count < cap, bodyCounts.contains(where: { $0 > 1 }) else { return Array(repeating: 1, count: bodyCounts.count) }
        var result = Array(repeating: 1, count: bodyCounts.count)
        var spare = cap - bodyCounts.count
        while spare > 0 {
            var winner: Int?
            for i in bodyCounts.indices where bodyCounts[i] > result[i] {
                if winner == nil || bodyCounts[i] - result[i] > bodyCounts[winner!] - result[winner!] { winner = i }
            }
            guard let i = winner else { break }
            result[i] += 1; spare -= 1
        }
        return result
    }
    /// Acquire before starting the outer executor, with no World cache lock held. No helper is created for all-ones.
    func acquire(budgets: [Int]) -> Session {
        precondition(!budgets.isEmpty && budgets.allSatisfy { $0 >= 1 })
        let helperCount = budgets.reduce(0, +) - budgets.count
        precondition(helperCount <= 3)
        lease.lock()
        while leased { lease.wait() }
        leased = true
        lease.unlock()
        ensureHelpers(helperCount)
        return Session(owner: self, budgets: budgets)
    }
    private func releaseLease() {
        lease.lock(); leased = false; lease.broadcast(); lease.unlock()
    }
    private func ensureHelpers(_ count: Int) {
        precondition((0...3).contains(count))
        guard count > threads.count else { return }
        state.condition.lock()
        for id in threads.count..<count {
            state.slots.append(nil)
            let state = self.state
            state.exits.enter()
            let thread = Thread {
                state.loop(id)
                state.exits.leave()
            }
            thread.name = "BalloonWorld2.material.\(id)"
            // Match the creating physics caller; helpers stay dormant between synchronous material batches.
            thread.qualityOfService = Thread.current.qualityOfService
            threads.append(thread)
            thread.start()
        }
        while state.ready < count { state.condition.wait() }
        state.condition.unlock()
    }
    private func map<Result>(count: Int, helpers: [Int], work: @escaping (Int) -> Result) -> [Result] {
        guard !helpers.isEmpty else { return (0..<count).map(work) }
        let lanes = helpers.count + 1
        precondition(count >= lanes)
        state.condition.lock()
        precondition(!state.stopping && state.ready >= threads.count && state.generation < UInt64.max)
        state.generation += 1
        state.activeBatches += 1
        let generation = state.generation
        let batch = Batch<Result>(count: count, lanes: lanes, generation: generation)
        for (offset, helper) in helpers.enumerated() {
            precondition(state.slots[helper] == nil)
            let lane = offset + 1
            state.slots[helper] = Job(generation: generation, run: {
                var values: [(Int, Result)] = []
                for task in stride(from: lane, to: count, by: lanes) { values.append((task, work(task))) }
                batch.store(values, generation: generation)
            }, finished: { batch.complete(generation: generation) })
        }
        state.condition.broadcast()
        state.condition.unlock()
        var values: [(Int, Result)] = []
        for task in stride(from: 0, to: count, by: lanes) { values.append((task, work(task))) }
        batch.store(values, generation: generation)
        batch.complete(generation: generation)
        let result = batch.values()
        state.condition.lock(); state.activeBatches -= 1; state.condition.unlock()
        return result
    }
    private func verifyQuiescent() {
        state.condition.lock()
        precondition(state.activeBatches == 0 && state.slots.allSatisfy { $0 == nil })
        state.condition.unlock()
    }
    /// Logical join: every worker loop has returned before handles/state are reset. Next positive lease lazily wakes.
    func stopHelpers() {
        lease.lock()
        while leased { lease.wait() }
        leased = true
        lease.unlock()
        state.condition.lock()
        precondition(state.activeBatches == 0 && state.slots.allSatisfy { $0 == nil })
        state.stopping = true
        state.condition.broadcast()
        state.condition.unlock()
        state.exits.wait()
        threads.removeAll()
        state.condition.lock()
        state.slots.removeAll(); state.ready = 0; state.stopping = false
        state.condition.unlock()
        releaseLease()
    }
    /// Test-only read, never consulted by scheduling or physics.
    var helperCount: Int {
        lease.lock()
        while leased { lease.wait() }
        let count = threads.count
        lease.unlock()
        return count
    }
    deinit { stopHelpers() }
}
