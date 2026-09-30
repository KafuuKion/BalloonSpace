import Foundation
import Dispatch
import XCTest
@testable import BalloonWorld2

// Measures concurrently in-flight material callbacks; this is not an OS thread or CPU utilization reading.
final class CohortLaneOccupancyTests: XCTestCase {
    private final class Gate: @unchecked Sendable {
        private let condition = NSCondition()
        private var active = 0, maximum = 0, arrived = 0, timeouts = 0
        private var released = false
        private var events: [String] = []
        let phase: String
        init(phase: String) { self.phase = phase }
        func work(island: Int, body: Int) -> Int {
            condition.lock()
            active += 1; arrived += 1; maximum = max(maximum, active)
            events.append("\(phase),enter,\(island),\(body),\(active)")
            if arrived == 4 { released = true; condition.broadcast() }
            let deadline = Date(timeIntervalSinceNow: 5)
            while !released {
                if !condition.wait(until: deadline) { timeouts += 1; released = true; condition.broadcast() }
            }
            condition.unlock()
            // Deterministic callback work remains inside the counted region.
            var value = island * 100 + body
            for _ in 0..<1024 { value = (value &* 1664525 &+ 1013904223) & 0x7fffffff }
            condition.lock()
            events.append("\(phase),exit,\(island),\(body),\(active)")
            active -= 1
            condition.unlock()
            return value
        }
        func summary() -> (active: Int, maximum: Int, arrivals: Int, timeouts: Int, events: [String]) {
            condition.lock(); defer { condition.unlock() }
            return (active, maximum, arrived, timeouts, events)
        }
    }
    func testActualOuterCallersAndHelpersStayWithinFourAcrossRestart() throws {
        guard ProcessInfo.processInfo.activeProcessorCount >= 4 else { throw XCTSkip("Four active CPUs required") }
        for counts in [[2, 2], [3, 1], [2, 1, 1], [4, 4], [6, 1], [4, 1, 1]] {
            let team = BoundedAssemblyTeam()
            let budgets = BoundedAssemblyTeam.budgets(bodyCounts: counts, cap: 4)
            for phase in ["beforeRestart", "afterRestart"] {
                let gate = Gate(phase: phase)
                let results: [[Int]]
                do {
                    // Exactly the production nesting: outer fixed lanes, caller lane0 and dedicated team helpers.
                    let session = team.acquire(budgets: budgets)
                    results = BoundedIslandExecutor.map(count: counts.count, maximumWorkers: 4) { island, _ in
                        session.cohort(island).map(count: counts[island]) { body in gate.work(island: island, body: body) }
                    }
                }
                let observed = gate.summary()
                XCTAssertEqual(observed.timeouts, 0, "Gate must have seen all four actual callback lanes before release")
                XCTAssertEqual(observed.arrivals, counts.reduce(0, +))
                XCTAssertEqual(observed.maximum, 4, "Actual callback occupancy must reach four and never exceed four")
                XCTAssertEqual(observed.active, 0)
                XCTAssertEqual(results.map(\.count), counts)
                let oracle = counts.enumerated().map { island, count in (0..<count).map { body -> Int in
                    var value = island * 100 + body
                    for _ in 0..<1024 { value = (value &* 1664525 &+ 1013904223) & 0x7fffffff }
                    return value
                } }
                XCTAssertEqual(results, oracle)
                XCTAssertEqual(team.helperCount, budgets.reduce(0, +) - budgets.count)
                for event in observed.events { print("cohort-lane-event,\(counts),\(event)") }
                team.stopHelpers()
                XCTAssertEqual(team.helperCount, 0)
                print("cohort-lane-lifecycle,\(counts),\(phase),joined,0")
            }
        }
    }
}
