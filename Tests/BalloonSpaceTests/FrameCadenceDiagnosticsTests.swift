import XCTest
import Foundation
import Dispatch
#if CADENCE_COUNTER_STANDALONE
@testable import CadenceDiagnosticsProbe
#else
@testable import BalloonSpace
#endif

final class FrameCadenceDiagnosticsTests: XCTestCase {
    private func meter(_ display: Int = 1, _ layer: String = "normal", _ generation: UInt64 = 1,
                       at now: Double = 10) -> PresentationCadenceMeter {
        PresentationCadenceMeter(displayID: display, layer: layer, generation: generation, at: now)
    }

    func testOptInRequiresExactOneAndDisabledPayloadIsExplicit() throws {
        for value in [nil, "", "0", "true", "yes", " 1", "1 ", "2"] as [String?] {
            XCTAssertFalse(FrameCadenceDiagnostics.isEnabled(environmentValue: value))
        }
        XCTAssertTrue(FrameCadenceDiagnostics.isEnabled(environmentValue: "1"))
        let payload = FrameCadenceDiagnosticsSnapshot(enabled: false, sampledHostTime: 10,
            environmentVariable: FrameCadenceDiagnostics.environmentVariable, surfaces: [], physics: nil)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any])
        XCTAssertEqual(json["enabled"] as? Bool, false)
        XCTAssertTrue(json["physics"] is NSNull)
        XCTAssertEqual((json["surfaces"] as? [Any])?.count, 0)
        XCTAssertEqual(Set(json.keys), Set(["enabled", "sampledHostTime", "environmentVariable", "surfaces", "physics"]))
    }

    func testFirstEventWarmupAndRightClosedWindowBoundary() throws {
        let m = meter()
        m.recordPresented(time: 10.25, at: 10.25)
        let warm = try XCTUnwrap(m.snapshot(now: 10.5))
        XCTAssertEqual(warm.presented.eventCount, 1)
        XCTAssertEqual(warm.presented.observedSeconds, 0.5)
        XCTAssertNil(warm.presented.ratePerSecond) // No startup extrapolation from one event.
        XCTAssertNil(warm.presented.intervalMeanSeconds)
        let ready = try XCTUnwrap(m.snapshot(now: 11))
        XCTAssertEqual(ready.presented.ratePerSecond, 1)
        let excluded = try XCTUnwrap(m.snapshot(now: 11.25)) // Window is (10.25, 11.25].
        XCTAssertEqual(excluded.presented.eventCount, 0)
        XCTAssertEqual(excluded.presented.ratePerSecond, 0)
        XCTAssertEqual(excluded.presented.lastEventAgeSeconds, 1)
        let atStart = meter()
        atStart.recordPresented(time: 10, at: 10)
        XCTAssertEqual(atStart.snapshot(now: 11)?.validPresentedTotal, 1)
        XCTAssertEqual(atStart.snapshot(now: 11)?.presented.eventCount, 0)
    }

    func testNoCallbackZeroFutureAndIllegalTimesNeverProducePresentationRate() throws {
        let m = meter()
        m.recordSubmission(at: 10.1)
        let waiting = try XCTUnwrap(m.snapshot(now: 11))
        XCTAssertEqual(waiting.submittedTotal, 1)
        XCTAssertEqual(waiting.callbacksTotal, 0)
        XCTAssertNil(waiting.presented.ratePerSecond) // No callback is not proven dropped.
        m.recordPresented(time: 0, at: 11)
        m.recordPresented(time: 11.01, at: 11)
        for value in [Double.nan, Double.infinity, -1, 9.9] { m.recordPresented(time: value, at: 11) }
        let invalid = try XCTUnwrap(m.snapshot(now: 11))
        XCTAssertEqual(invalid.callbacksTotal, 6)
        XCTAssertEqual(invalid.zeroTimeCallbacks, 1)
        XCTAssertEqual(invalid.futureTimeCallbacks, 1)
        XCTAssertEqual(invalid.invalidTimeCallbacks, 4)
        XCTAssertEqual(invalid.validPresentedTotal, 0)
        XCTAssertNil(invalid.presented.ratePerSecond)
    }

    func testDisplayAndLayerBucketsNeverAggregatePresentationRate() throws {
        var buckets: [SurfaceCadenceSnapshot] = []
        for display in [1, 2] {
            for layer in ["normal", "front", "behind"] {
                let m = meter(display, layer)
                for i in 1...60 { m.recordPresented(time: 10 + Double(i) / 60, at: 11) }
                let s = try XCTUnwrap(m.snapshot(now: 11))
                XCTAssertEqual(s.presented.eventCount, 60)
                XCTAssertEqual(try XCTUnwrap(s.presented.ratePerSecond), 60, accuracy: 1e-12)
                XCTAssertEqual(try XCTUnwrap(s.presented.intervalMeanSeconds), 1.0 / 60, accuracy: 1e-12)
                buckets.append(s)
            }
        }
        XCTAssertEqual(Set(buckets.map { "\($0.displayID)/\($0.layer)" }).count, 6)
        XCTAssertEqual(buckets.count, 6) // API supplies buckets, no sum/max pretending to be display fps.
    }

    func testOutOfOrderAndEqualTimestampIntervals() throws {
        let m = meter()
        for t in [10.4, 10.2, 10.3] { m.recordPresented(time: t, at: 11) }
        let sorted = try XCTUnwrap(m.snapshot(now: 11))
        XCTAssertEqual(sorted.nonIncreasingTimeCallbacks, 2)
        XCTAssertEqual(try XCTUnwrap(sorted.presented.intervalMeanSeconds), 0.1, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(sorted.presented.intervalMaximumSeconds), 0.1, accuracy: 1e-12)
        m.recordPresented(time: 10.3, at: 11)
        let duplicate = try XCTUnwrap(m.snapshot(now: 11))
        XCTAssertEqual(duplicate.validPresentedTotal, 4)
        XCTAssertNil(duplicate.presented.intervalMeanSeconds)
        XCTAssertNil(duplicate.presented.intervalMaximumSeconds) // Never invert zero duration.
    }

    func testInvalidatedSurfaceCannotPolluteSameKeyRebuiltGeneration() throws {
        let old = meter(1, "normal", 1)
        old.recordPresented(time: 10.1, at: 10.1)
        old.invalidate()
        let new = meter(1, "normal", 2, at: 11)
        old.recordPresented(time: 11.1, at: 11.1)
        old.recordSubmission(at: 11.1)
        XCTAssertNil(old.snapshot(now: 12))
        let clean = try XCTUnwrap(new.snapshot(now: 12))
        XCTAssertEqual(clean.generation, 2)
        XCTAssertEqual(clean.validPresentedTotal, 0)
        XCTAssertNil(clean.presented.ratePerSecond)
    }

    func testRingTruncationIsUnavailableAndStaleKnownPresentationIsZero() throws {
        let m = meter(at: 0)
        for i in 1...2050 { m.recordPresented(time: Double(i) / 10000, at: 1) }
        let overflow = try XCTUnwrap(m.snapshot(now: 1))
        XCTAssertTrue(overflow.presented.truncated)
        XCTAssertNil(overflow.presented.ratePerSecond)
        XCTAssertEqual(overflow.validPresentedTotal, 2050)
        let stale = try XCTUnwrap(m.snapshot(now: 2))
        XCTAssertFalse(stale.presented.truncated)
        XCTAssertEqual(stale.presented.eventCount, 0)
        XCTAssertEqual(stale.presented.ratePerSecond, 0)
        XCTAssertEqual(try XCTUnwrap(stale.presented.lastEventAgeSeconds), 1.795, accuracy: 1e-12)
    }

    func testPhysicsZeroAdvanceRejectionRecoveryAndResetStayDistinct() throws {
        let m = PhysicsPublicationMeter(at: 10)
        m.recordAccepted(tick: 70, worldTime: 30, advancedTime: 0, at: 10.25)
        m.recordRejected()
        m.recordRecoveredTermination()
        m.recordAccepted(tick: 71, worldTime: 30.125, advancedTime: 0.125, at: 10.5)
        let s = m.snapshot(now: 11)
        XCTAssertEqual(s.successfulPublicationTotal, 2)
        XCTAssertEqual(s.advancingPublicationTotal, 1)
        XCTAssertEqual(s.rejectedAttemptTotal, 1)
        XCTAssertEqual(s.recoveredTerminationTotal, 1)
        XCTAssertEqual(s.acceptedPublications.ratePerSecond, 2)
        XCTAssertEqual(s.advancingPublications.ratePerSecond, 1)
        XCTAssertEqual(s.advancingPublications.summedValue, 0.125)
        m.reset(at: 12)
        XCTAssertNil(m.snapshot(now: 12.5).lastWorldTime)
        m.recordAccepted(tick: 3, worldTime: 30.25, advancedTime: 0.125, at: 12.5)
        let rebuilt = m.snapshot(now: 13)
        XCTAssertEqual(rebuilt.generation, 1)
        XCTAssertEqual(rebuilt.successfulPublicationTotal, 1)
        XCTAssertEqual(rebuilt.advancingPublications.summedValue, 0.125) // Not restored absolute time 30.25.
        XCTAssertEqual(rebuilt.lastTick, 3)
        XCTAssertEqual(rebuilt.lastWorldTime, 30.25)
        XCTAssertEqual(rebuilt.recoveredTerminationTotal, 0)
    }

    func testConcurrentCallbacksHaveExactLifetimeCountAndOrderedIntervals() throws {
        let m = meter(at: 1)
        DispatchQueue.concurrentPerform(iterations: 2000) { i in
            m.recordPresented(time: 1 + Double(i + 1) / 10000, at: 2)
        }
        let s = try XCTUnwrap(m.snapshot(now: 2))
        XCTAssertEqual(s.callbacksTotal, 2000)
        XCTAssertEqual(s.validPresentedTotal, 2000)
        XCTAssertEqual(s.presented.eventCount, 2000)
        XCTAssertFalse(s.presented.truncated)
        XCTAssertEqual(try XCTUnwrap(s.presented.intervalMeanSeconds), 0.0001, accuracy: 1e-12)
    }

    /// A diagnostic summary fixture representing two superseded solves and one final solve.
    /// This is not a real Scene.Frame and does not claim a production path-merge was executed.
    private func workFixture(tick: Int = 1, substeps: Int = 1, segments: Int = 1,
                             solves: Int = 3, solvedBodies: Int = 4, finalAwake: Int = 1) -> PhysicsFrameWorkSnapshot {
        PhysicsFrameWorkSnapshot(tick: tick, substeps: substeps, committedSegments: segments,
            islandSolveCount: solves, maximumSolvedIslandBodyCount: solvedBodies,
            maximumFinalAwakeIslandCount: finalAwake, sleepingBodyCount: 0,
            splitCount: 0, extraF1Segments: 0, seedDeferralRetries: 0,
            frozenIslandCount: 0, activeCrossContactRows: 7)
    }

    func testSolveWorkIncludingSupersededRecordsIsNotFinalIslandOrWorkerCount() throws {
        let m = PhysicsPublicationMeter(at: 10)
        let work = workFixture()
        m.recordAccepted(tick: work.tick, worldTime: 0.01, advancedTime: 0.01, work: work, at: 10.1)
        let first = m.snapshot(now: 11)
        XCTAssertEqual(first.latestWork?.islandSolveCount, 3)
        XCTAssertEqual(first.latestWork?.maximumFinalAwakeIslandCount, 1)
        XCTAssertEqual(first.latestWork?.maximumSolvedIslandBodyCount, 4)
        XCTAssertEqual(first.latestWork?.activeCrossContactRows, 7)
        XCTAssertEqual(first.workTotals.islandSolves, 3)
        XCTAssertEqual(first.workTotals.committedSegments, 1)
        XCTAssertEqual(first.workTotals.framesWithExactlyOneMaximumFinalAwakeIsland, 1)
        XCTAssertEqual(first.workTotals.framesWithMultipleMaximumFinalAwakeIslands, 0)
        // A following multi-island frame preserves independent maxima and cumulative solve work.
        let multi = workFixture(tick: 2, substeps: 2, segments: 2, solves: 5, solvedBodies: 2, finalAwake: 2)
        m.recordAccepted(tick: multi.tick, worldTime: 0.02, advancedTime: 0.01, work: multi, at: 10.2)
        let second = m.snapshot(now: 11)
        XCTAssertEqual(second.workTotals.observedFrames, 2)
        XCTAssertEqual(second.workTotals.islandSolves, 8)
        XCTAssertEqual(second.workTotals.committedSegments, 3)
        XCTAssertEqual(second.workTotals.maximumSolvedIslandBodyCount, 4)
        XCTAssertEqual(second.workTotals.maximumFinalAwakeIslandCount, 2)
        XCTAssertEqual(second.workTotals.framesWithExactlyOneMaximumFinalAwakeIsland, 1)
        XCTAssertEqual(second.workTotals.framesWithMultipleMaximumFinalAwakeIslands, 1)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(second)) as? [String: Any])
        XCTAssertNil(object["workerCount"]) // Solve record counts are never exported as worker measurements.
    }

    func testZeroSubstepSuccessRejectionTerminationAndLegacyNoWorkStaySeparate() throws {
        let m = PhysicsPublicationMeter(at: 10)
        let zero = workFixture(substeps: 0, segments: 0, solves: 0, solvedBodies: 0, finalAwake: 0)
        m.recordAccepted(tick: 1, worldTime: 30, advancedTime: 0, work: zero, at: 10.1)
        m.recordRejected()
        m.recordRecoveredTermination()
        let afterEnds = m.snapshot(now: 11)
        XCTAssertEqual(afterEnds.successfulPublicationTotal, 1)
        XCTAssertEqual(afterEnds.advancingPublicationTotal, 0)
        XCTAssertEqual(afterEnds.rejectedAttemptTotal, 1)
        XCTAssertEqual(afterEnds.recoveredTerminationTotal, 1)
        XCTAssertEqual(afterEnds.latestWork?.substeps, 0)
        XCTAssertEqual(afterEnds.workTotals.observedFrames, 1)
        XCTAssertEqual(afterEnds.workTotals.committedSegments, 0)
        XCTAssertEqual(afterEnds.workTotals.islandSolves, 0)
        XCTAssertEqual(afterEnds.workTotals.framesWithExactlyOneMaximumFinalAwakeIsland, 0)
        XCTAssertEqual(afterEnds.workTotals.framesWithMultipleMaximumFinalAwakeIslands, 0)
        // Existing call sites without work retain cadence semantics, never inherit an older work payload.
        m.recordAccepted(tick: 2, worldTime: 30.125, advancedTime: 0.125, at: 10.2)
        let legacy = m.snapshot(now: 11)
        XCTAssertEqual(legacy.successfulPublicationTotal, 2)
        XCTAssertEqual(legacy.advancingPublicationTotal, 1)
        XCTAssertNil(legacy.latestWork)
        XCTAssertEqual(legacy.workTotals.observedFrames, 1)
        XCTAssertEqual(legacy.workTotals.islandSolves, 0)
    }

    func testWorkGenerationResetClearsLatestTotalsAndPreviousMaxima() throws {
        let m = PhysicsPublicationMeter(at: 10)
        m.recordAccepted(tick: 9, worldTime: 30, advancedTime: 0.1, work: workFixture(tick: 9), at: 10.1)
        m.reset(at: 12)
        let empty = m.snapshot(now: 13)
        XCTAssertEqual(empty.generation, 1)
        XCTAssertNil(empty.latestWork)
        XCTAssertEqual(empty.workTotals.observedFrames, 0)
        XCTAssertEqual(empty.workTotals.committedSegments, 0)
        XCTAssertEqual(empty.workTotals.islandSolves, 0)
        XCTAssertEqual(empty.workTotals.framesWithExactlyOneMaximumFinalAwakeIsland, 0)
        XCTAssertEqual(empty.workTotals.framesWithMultipleMaximumFinalAwakeIslands, 0)
        XCTAssertEqual(empty.workTotals.maximumSolvedIslandBodyCount, 0)
        XCTAssertEqual(empty.workTotals.maximumFinalAwakeIslandCount, 0)
        let restored = workFixture(tick: 1, solves: 1, solvedBodies: 1)
        m.recordAccepted(tick: 1, worldTime: 30.1, advancedTime: 0.1, work: restored, at: 12.5)
        let next = m.snapshot(now: 13)
        XCTAssertEqual(next.latestWork?.tick, 1)
        XCTAssertEqual(next.workTotals.observedFrames, 1)
        XCTAssertEqual(next.workTotals.islandSolves, 1)
        XCTAssertEqual(next.workTotals.maximumSolvedIslandBodyCount, 1)
    }
}
