import Foundation

// perf-struct 2026-09-24: copy of perf-profile-2026-09-24/Profiler.swift plus the per-outer trace `Trace` (appended at
// the end); the profiler itself is unchanged.
//
// Exclusive-time call-tree profiler for the perf profile of 2026-09-24. `prof("name") { ... }` charges the wall time
// (CLOCK_UPTIME_RAW, commpage read, no system call) spent in the closure to the tree node reached by the current path
// plus "name", minus the time of nested prof calls, which go to their own child nodes. Nodes are identified by path, so
// the same bucket name under different callers (Newton assembly, line-search energy, ledger) is kept apart.
// Single-threaded use only; the data kernel runs on one thread.
// PROFILE_FINE=1 also enables the fine buckets (per-triangle shape/dissipation split) whose timer overhead is large.

struct ProfNode {
    let name: String
    let parent: Int
    var children: [Int] = []
    var nanoseconds: UInt64 = 0
    var calls: Int = 0
}

final class ProfState {
    var nodes: [ProfNode] = [ProfNode(name: "root", parent: -1)]
    var current = 0
    var last: UInt64 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    var frameNanoseconds: [UInt64] = []
    var frameCalls: [Int] = []

    @inline(__always) func charge() {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        nodes[current].nanoseconds &+= now &- last
        last = now
    }

    @inline(__always) func enter(_ name: String) {
        charge()
        var child = -1
        for c in nodes[current].children where nodes[c].name == name { child = c; break }
        if child < 0 {
            child = nodes.count
            nodes.append(ProfNode(name: name, parent: current))
            nodes[current].children.append(child)
        }
        nodes[child].calls += 1
        current = child
    }

    @inline(__always) func exit() {
        charge()
        current = nodes[current].parent
    }
}

enum Prof {
    nonisolated(unsafe) static let state = ProfState()
    static let fine: Bool = ProcessInfo.processInfo.environment["PROFILE_FINE"] == "1"
    static let enabled = true

    /// Per-node time and call deltas since the previous snapshot, indexed by node id (nodes created since are appended).
    static func snapshot() -> (nanoseconds: [UInt64], calls: [Int]) {
        state.charge()
        var t: [UInt64] = []
        var c: [Int] = []
        for (i, node) in state.nodes.enumerated() {
            let previousT = i < state.frameNanoseconds.count ? state.frameNanoseconds[i] : 0
            let previousC = i < state.frameCalls.count ? state.frameCalls[i] : 0
            t.append(node.nanoseconds - previousT)
            c.append(node.calls - previousC)
        }
        state.frameNanoseconds = state.nodes.map(\.nanoseconds)
        state.frameCalls = state.nodes.map(\.calls)
        return (t, c)
    }

    static func nodeTable() -> [(name: String, parent: Int)] { state.nodes.map { ($0.name, $0.parent) } }
}

@inline(__always) func prof<T>(_ name: String, _ body: () throws -> T) rethrows -> T {
    Prof.state.enter(name)
    defer { Prof.state.exit() }
    return try body()
}

@inline(__always) func profFine<T>(_ name: String, _ body: () throws -> T) rethrows -> T {
    if !Prof.fine { return try body() }
    Prof.state.enter(name)
    defer { Prof.state.exit() }
    return try body()
}

/// Per-outer-iteration trace of the instrumented solveIsland (one array of numbers per outer, drained by the harness
/// every frame). Recorded only by the trace arm; it reads values the solver already computed and changes none.
enum Trace {
    nonisolated(unsafe) static var records: [[Double]] = []
    static let enabled = true
    @inline(__always) static func add(_ record: [Double]) { records.append(record) }
    static func drain() -> [[Double]] {
        let out = records
        records.removeAll(keepingCapacity: true)
        return out
    }
}
