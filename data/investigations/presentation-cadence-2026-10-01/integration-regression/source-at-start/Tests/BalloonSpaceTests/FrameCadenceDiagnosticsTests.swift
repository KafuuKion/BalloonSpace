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
}
