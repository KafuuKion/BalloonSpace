import Foundation
import QuartzCore

// All elapsed times use CACurrentMediaTime / Metal host time.
enum FrameCadenceDiagnostics {
    static let environmentVariable = "BALLOON_FRAME_CADENCE_DIAGNOSTICS"
    static let commandLineArgument = "--frame-cadence-diagnostics"
    // Native release bootstrap strips inherited BALLOON_* values. An explicit
    // read-only diagnostic launch remains possible without restoring fixture routes.
    static func isEnabled(environmentValue: String?, arguments: [String] = []) -> Bool {
        if environmentValue == "1" { return true }
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        return arguments.contains(commandLineArgument)
        #else
        return false
        #endif
    }
    static let enabled = isEnabled(environmentValue: ProcessInfo.processInfo.environment[environmentVariable],
                                   arguments: CommandLine.arguments)
}

struct FrameCadenceDiagnosticsSnapshot: Codable, Sendable {
    let enabled: Bool
    let sampledHostTime: Double
    let environmentVariable: String
    let surfaces: [SurfaceCadenceSnapshot]
    let physics: PhysicsCadenceSnapshot?

    private enum CodingKeys: String, CodingKey { case enabled, sampledHostTime, environmentVariable, surfaces, physics }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(sampledHostTime, forKey: .sampledHostTime)
        try c.encode(environmentVariable, forKey: .environmentVariable)
        try c.encode(surfaces, forKey: .surfaces)
        if let physics { try c.encode(physics, forKey: .physics) }
        else { try c.encodeNil(forKey: .physics) }
    }
}
struct CadenceWindowSnapshot: Codable, Sendable {
    let eventCount: Int
    let ratePerSecond: Double?
    let intervalMeanSeconds: Double?
    let intervalMaximumSeconds: Double?
    let summedValue: Double
    let lastEventAgeSeconds: Double?
    let observedSeconds: Double
    let truncated: Bool
}

private struct CadenceRing {
    private static let capacity = 2048
    private var times = Array(repeating: 0.0, count: capacity)
    private var values = Array(repeating: 0.0, count: capacity)
    private var next = 0
    private var used = 0
    private var newestTime: Double?
    private var overwrittenNewest: Double?
    mutating func append(time: Double, value: Double = 0) {
        if used == Self.capacity {
            overwrittenNewest = max(overwrittenNewest ?? times[next], times[next])
        }
        times[next] = time
        values[next] = value
        next = (next + 1) % Self.capacity
        used = min(used + 1, Self.capacity)
        newestTime = max(newestTime ?? time, time)
    }
    func capture() -> CadenceRingCapture {
        var entries: [(Double, Double)] = []
        entries.reserveCapacity(used)
        for i in 0..<used { entries.append((times[i], values[i])) }
        return CadenceRingCapture(entries: entries, newestTime: newestTime,
                                  overwrittenNewest: overwrittenNewest)
    }
}

private struct CadenceRingCapture {
    let entries: [(Double, Double)]
    let newestTime: Double?
    let overwrittenNewest: Double?
    func snapshot(now: Double, began: Double, width: Double) -> CadenceWindowSnapshot {
        let duration = max(0, min(width, now - began))
        let cutoff = now - duration
        let selected = entries.filter { $0.0 > cutoff && $0.0 <= now }.sorted { $0.0 < $1.0 }
        let truncated = overwrittenNewest.map { $0 > cutoff } ?? false
        var maximum: Double?
        var sumIntervals = 0.0
        var allIntervalsPositive = true
        if selected.count > 1 {
            for i in 1..<selected.count {
                let dt = selected[i].0 - selected[i - 1].0
                if dt <= 0 { allIntervalsPositive = false }
                maximum = max(maximum ?? dt, dt)
                sumIntervals += dt
            }
        }
        return CadenceWindowSnapshot(eventCount: selected.count,
            ratePerSecond: newestTime != nil && duration >= width && width > 0 && !truncated ? Double(selected.count) / duration : nil,
            intervalMeanSeconds: selected.count > 1 && allIntervalsPositive ? sumIntervals / Double(selected.count - 1) : nil,
            intervalMaximumSeconds: allIntervalsPositive ? maximum : nil, summedValue: selected.reduce(0) { $0 + $1.1 },
            lastEventAgeSeconds: newestTime.map { max(0, now - $0) },
            observedSeconds: duration, truncated: truncated)
    }
}

struct SurfaceCadenceSnapshot: Codable, Sendable {
    let displayID: Int
    let layer: String
    let generation: UInt64
    let submitted: CadenceWindowSnapshot
    let presented: CadenceWindowSnapshot
    let submittedTotal: UInt64
    let callbacksTotal: UInt64
    let validPresentedTotal: UInt64
    let zeroTimeCallbacks: UInt64
    let invalidTimeCallbacks: UInt64
    let futureTimeCallbacks: UInt64
    let nonIncreasingTimeCallbacks: UInt64
}

final class PresentationCadenceMeter: @unchecked Sendable {
    private let lock = NSLock()
    private let displayID: Int
    private let layer: String
    private let generation: UInt64
    private let began: Double
    private var active = true
    private var submitted = CadenceRing()
    private var presented = CadenceRing()
    private var submittedTotal: UInt64 = 0
    private var callbacksTotal: UInt64 = 0
    private var validPresentedTotal: UInt64 = 0
    private var zeroTimeCallbacks: UInt64 = 0
    private var invalidTimeCallbacks: UInt64 = 0
    private var futureTimeCallbacks: UInt64 = 0
    private var nonIncreasingTimeCallbacks: UInt64 = 0
    private var latestPresented: Double?
    init(displayID: Int, layer: String, generation: UInt64, at now: Double = CACurrentMediaTime()) {
        began = now
        self.displayID = displayID; self.layer = layer; self.generation = generation
    }
    func invalidate() { lock.lock(); active = false; lock.unlock() }
    func recordSubmission(at now: Double = CACurrentMediaTime()) {
        lock.lock(); defer { lock.unlock() }
        guard active else { return }
        submittedTotal += 1
        submitted.append(time: now)
    }
    // The callback does not retain a layer/window/renderer/drawable.
    func recordPresented(time: Double, at now: Double = CACurrentMediaTime()) {
        lock.lock(); defer { lock.unlock() }
        guard active else { return }
        callbacksTotal += 1
        if time == 0 { zeroTimeCallbacks += 1; return }
        guard time.isFinite, time > 0, time >= began else { invalidTimeCallbacks += 1; return }
        guard time <= now else { futureTimeCallbacks += 1; return }
        if let latestPresented, time <= latestPresented { nonIncreasingTimeCallbacks += 1 }
        self.latestPresented = max(latestPresented ?? time, time)
        validPresentedTotal += 1
        presented.append(time: time)
    }
    func snapshot(now: Double = CACurrentMediaTime(), width: Double = 1) -> SurfaceCadenceSnapshot? {
        lock.lock()
        guard active else { lock.unlock(); return nil }
        let s = submitted.capture(), p = presented.capture()
        let totals = (submittedTotal, callbacksTotal, validPresentedTotal, zeroTimeCallbacks,
                      invalidTimeCallbacks, futureTimeCallbacks, nonIncreasingTimeCallbacks)
        lock.unlock()
        return SurfaceCadenceSnapshot(displayID: displayID, layer: layer, generation: generation,
            submitted: s.snapshot(now: now, began: began, width: width),
            presented: p.snapshot(now: now, began: began, width: width),
            submittedTotal: totals.0, callbacksTotal: totals.1, validPresentedTotal: totals.2,
            zeroTimeCallbacks: totals.3, invalidTimeCallbacks: totals.4, futureTimeCallbacks: totals.5,
            nonIncreasingTimeCallbacks: totals.6)
    }
}

// Existing public Frame fields only. No new Core work/solver measurement.
struct PhysicsFrameWorkSnapshot: Codable, Sendable {
    let tick: Int
    let substeps: Int
    let committedSegments: Int
    let islandSolveCount: Int
    let maximumSolvedIslandBodyCount: Int
    let maximumFinalAwakeIslandCount: Int
    let sleepingBodyCount: Int
    let splitCount: Int
    let extraF1Segments: Int
    let seedDeferralRetries: Int
    let frozenIslandCount: Int
    let activeCrossContactRows: Int
}

struct PhysicsWorkTotalsSnapshot: Codable, Sendable {
    let observedFrames: UInt64
    let committedSegments: UInt64
    let islandSolves: UInt64
    let framesWithExactlyOneMaximumFinalAwakeIsland: UInt64
    let framesWithMultipleMaximumFinalAwakeIslands: UInt64
    let maximumSolvedIslandBodyCount: Int
    let maximumFinalAwakeIslandCount: Int
}

struct PhysicsCadenceSnapshot: Codable, Sendable {
    let generation: UInt64
    let acceptedPublications: CadenceWindowSnapshot
    let advancingPublications: CadenceWindowSnapshot
    let successfulPublicationTotal: UInt64
    let advancingPublicationTotal: UInt64
    let recoveredTerminationTotal: UInt64
    let rejectedAttemptTotal: UInt64
    let lastTick: Int?
    let lastWorldTime: Double?
    let latestWork: PhysicsFrameWorkSnapshot?
    let workTotals: PhysicsWorkTotalsSnapshot
}

final class PhysicsPublicationMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var began = CACurrentMediaTime()
    private var accepted = CadenceRing()
    private var advancing = CadenceRing()
    private var successes: UInt64 = 0
    private var advances: UInt64 = 0
    private var recoveries: UInt64 = 0
    private var failures: UInt64 = 0
    private var lastTick: Int?
    private var lastWorldTime: Double?
    private var latestWork: PhysicsFrameWorkSnapshot?
    private var workFrames: UInt64 = 0
    private var workSegments: UInt64 = 0
    private var workSolves: UInt64 = 0
    private var oneAwakeIslandFrames: UInt64 = 0
    private var multiAwakeIslandFrames: UInt64 = 0
    private var maxSolvedBodies = 0
    private var maxAwakeIslands = 0
    init(at now: Double = CACurrentMediaTime()) { began = now }
    // Existing App stop/reconfigure serialization must surround this reset.
    func reset(at now: Double = CACurrentMediaTime()) {
        lock.lock(); defer { lock.unlock() }
        generation += 1; began = now
        accepted = CadenceRing(); advancing = CadenceRing()
        successes = 0; advances = 0; recoveries = 0; failures = 0
        lastTick = nil; lastWorldTime = nil
        latestWork = nil
        workFrames = 0; workSegments = 0; workSolves = 0
        oneAwakeIslandFrames = 0; multiAwakeIslandFrames = 0
        maxSolvedBodies = 0; maxAwakeIslands = 0
    }
    func recordRejected() { lock.lock(); failures += 1; lock.unlock() }
    func recordRecoveredTermination() { lock.lock(); recoveries += 1; lock.unlock() }
    func recordAccepted(tick: Int, worldTime: Double, advancedTime: Double,
                        work: PhysicsFrameWorkSnapshot? = nil,
                        at now: Double = CACurrentMediaTime()) {
        lock.lock(); defer { lock.unlock() }
        successes += 1; accepted.append(time: now)
        if advancedTime.isFinite && advancedTime > 0 {
            advances += 1; advancing.append(time: now, value: advancedTime)
        }
        lastTick = tick; lastWorldTime = worldTime
        latestWork = work
        if let work {
            workFrames += 1
            workSegments += UInt64(work.committedSegments)
            workSolves += UInt64(work.islandSolveCount)
            if work.maximumFinalAwakeIslandCount == 1 { oneAwakeIslandFrames += 1 }
            if work.maximumFinalAwakeIslandCount > 1 { multiAwakeIslandFrames += 1 }
            maxSolvedBodies = max(maxSolvedBodies, work.maximumSolvedIslandBodyCount)
            maxAwakeIslands = max(maxAwakeIslands, work.maximumFinalAwakeIslandCount)
        }
    }
    func snapshot(now: Double = CACurrentMediaTime(), width: Double = 1) -> PhysicsCadenceSnapshot {
        lock.lock()
        let a = accepted.capture(), b = advancing.capture(), start = began
        let totals = (generation, successes, advances, recoveries, failures, lastTick, lastWorldTime)
        let work = latestWork
        let workTotals = PhysicsWorkTotalsSnapshot(observedFrames: workFrames,
            committedSegments: workSegments, islandSolves: workSolves,
            framesWithExactlyOneMaximumFinalAwakeIsland: oneAwakeIslandFrames,
            framesWithMultipleMaximumFinalAwakeIslands: multiAwakeIslandFrames,
            maximumSolvedIslandBodyCount: maxSolvedBodies, maximumFinalAwakeIslandCount: maxAwakeIslands)
        lock.unlock()
        return PhysicsCadenceSnapshot(generation: totals.0,
            acceptedPublications: a.snapshot(now: now, began: start, width: width),
            advancingPublications: b.snapshot(now: now, began: start, width: width),
            successfulPublicationTotal: totals.1, advancingPublicationTotal: totals.2,
            recoveredTerminationTotal: totals.3, rejectedAttemptTotal: totals.4,
            lastTick: totals.5, lastWorldTime: totals.6, latestWork: work, workTotals: workTotals)
    }
}
