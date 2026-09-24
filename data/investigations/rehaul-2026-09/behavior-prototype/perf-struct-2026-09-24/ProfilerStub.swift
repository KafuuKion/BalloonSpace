import Foundation

// perf-struct 2026-09-24: copy of perf-profile-2026-09-24/ProfilerStub.swift plus a no-op `Trace`.
//
// No-op profiler with the API of Profiler.swift: the uninstrumented reference build compiles the unchanged Kernel.swift
// and World.swift with this file, so the harness is the same and only the timers are absent.

enum Prof {
    static let fine = false
    static let enabled = false
    static func snapshot() -> (nanoseconds: [UInt64], calls: [Int]) { ([], []) }
    static func nodeTable() -> [(name: String, parent: Int)] { [] }
}

@inline(__always) func prof<T>(_ name: String, _ body: () throws -> T) rethrows -> T { try body() }
@inline(__always) func profFine<T>(_ name: String, _ body: () throws -> T) rethrows -> T { try body() }

enum Trace {
    static let enabled = false
    @inline(__always) static func add(_ record: [Double]) {}
    static func drain() -> [[Double]] { [] }
}
