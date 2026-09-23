import Foundation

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
