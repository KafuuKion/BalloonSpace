import Foundation
import CoreGraphics
import ImageIO
import Metal
import XCTest
import BalloonCore
@testable import BalloonSpace

// Preparation only. Reuses ordinary production admission, birth, physics and renderer.
// Does not start an app, validate its executable identity, or exercise material-profile mechanics.
// Compile this test only in an isolated ordinary-profile copy after source identity is verified.
#if BALLOON_NC7_ORDINARY_FAMILY_EXTENSION && BALLOON_NC7_ORDINARY_APP_CANDIDATE && BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT
// BEGIN FIRST_REJECTED_EPOCH_DIAGNOSTIC_COLLECTOR
// Diagnostic fixture collection only. Never calls back into a body or changes physics.
private final class OrdinaryRejectedEpochReplayCapture {
    // All-frame rolling observer: no fixed-step assumption.
    static let maximumEventsPerTransaction = 128
    static let maximumPasses = 12
    static let maximumErrors = 16
    static let maximumOutputBytes = 32 * 1024 * 1024
    static let outputFilename = "ordinary-two-heart-first-rejected-epoch-replay.json"

    private final class Transaction {
        let context: [String: Any]
        let observedStep: Int
        var events: [[String: Any]] = []
        var passes = Set<Int>()
        var phases: [String: Int] = [:]
        var errors: [String] = []
        var overflow = false
        var coreComplete = true
        var ended = false
        var terminalCall: Int?
        init(context: [String: Any], observedStep: Int) {
            self.context = context; self.observedStep = observedStep
        }
        func error(_ message: String) {
            if errors.count < OrdinaryRejectedEpochReplayCapture.maximumErrors { errors.append(message) }
            else { overflow = true }
        }
    }
    private final class BodyState {
        let id: BalloonID
        var identity: ObjectIdentifier?
        var context: [String: Any]?
        var current: Transaction?
        var retained: Transaction?
        var successfulTransactionsDiscarded = 0
        var otherTransactionsDiscarded = 0
        var transactionsBegun = 0
        var unclassifiedEnds = 0
        var eventsIgnoredAfterRetention = 0
        var errors: [String] = []
        var overflow = false
        init(id: BalloonID) { self.id = id }
        func error(_ message: String) {
            if errors.count < OrdinaryRejectedEpochReplayCapture.maximumErrors { errors.append(message) }
            else { overflow = true }
        }
    }
    private let expectedIDs: [BalloonID]
    private let states: [BalloonID: BodyState]
    private var identities: [ObjectIdentifier: BalloonID] = [:]
    private var windowOpened = false
    private var windowClosed = false
    private var unexpectedIdentityEvents = 0
    private var outOfWindowEvents = 0
    private var currentStep = 0
    private(set) var firstCompleteFailureStep: Int?
    var shouldStop: Bool { firstCompleteFailureStep != nil }
    func setStep(_ step: Int) { currentStep = step }

    init(expectedIDs: [BalloonID]) {
        self.expectedIDs = expectedIDs
        self.states = Dictionary(uniqueKeysWithValues: expectedIDs.map { ($0, BodyState(id: $0)) })
    }
    func bind(_ identity: ObjectIdentifier, to id: BalloonID) {
        guard let state = states[id] else { return }
        guard state.identity == nil || state.identity == identity,
              identities[identity] == nil || identities[identity] == id else {
            state.error("identity_binding_changed")
            return
        }
        state.identity = identity
        identities[identity] = id
    }
    func openWindow() { windowOpened = true }
    func closeWindow() {
        guard !windowClosed else { return }
        windowClosed = true
        for id in expectedIDs {
            guard let state = states[id] else { continue }
            if state.current != nil {
                state.error("transaction_missing_end_at_window_close")
                state.current = nil
            }
        }
    }
    // Values are pre-bounded, immutable snapshots supplied by Core. This callback
    // performs constant-size bookkeeping and dictionary copies only; no serialization,
    // topology scans, body reads, assertions, throws, or physics calls happen here.
    func observe(_ identity: ObjectIdentifier, phase: String, values: [String: Any]) {
        guard windowOpened && !windowClosed else { outOfWindowEvents += 1; return }
        guard let id = identities[identity], let state = states[id] else {
            unexpectedIdentityEvents += 1
            return
        }
        if state.retained != nil { state.eventsIgnoredAfterRetention += 1; return }
        if phase == "substep_context" {
            if state.current != nil { state.error("substep_context_before_transaction_end") }
            state.context = values
            return
        }
        if phase == "begin" {
            if state.current != nil { state.error("new_begin_before_previous_end") }
            let transaction = Transaction(context: state.context ?? [:], observedStep: currentStep)
            transaction.terminalCall = values["terminalCall"] as? Int
            if state.context == nil { transaction.error("missing_substep_context") }
            if transaction.terminalCall == nil
                || state.context?["terminalCall"] as? Int != transaction.terminalCall {
                transaction.error("substep_context_terminal_call_mismatch")
            }
            state.current = transaction
            state.transactionsBegun += 1
        }
        guard let transaction = state.current else {
            state.error("event_without_begin:" + phase)
            return
        }
        let allowed = ["begin", "scratch", "proposal_input", "proposal_ready", "pass_rows", "pass_result",
                       "pass_candidate", "pass_motion", "pass_decision", "pass_end", "query_result",
                       "epoch_target", "epoch_blocker", "end"]
        if !allowed.contains(phase) { transaction.error("unknown_phase:" + phase); return }
        if values["terminalCall"] as? Int != transaction.terminalCall {
            transaction.error("event_terminal_call_mismatch")
        }
        if values["complete"] as? Bool != true { transaction.coreComplete = false }
        if values["overflow"] as? Bool != false { transaction.overflow = true }
        if phase.hasPrefix("pass_") {
            if let pass = values["pass"] as? Int, pass >= 1 && pass <= Self.maximumPasses {
                transaction.passes.insert(pass)
            } else { transaction.error("pass_out_of_range_or_missing") }
        }
        transaction.phases[phase, default: 0] += 1
        if transaction.events.count < Self.maximumEventsPerTransaction {
            transaction.events.append(["phase": phase, "values": values])
        } else { transaction.overflow = true }
        if phase == "end" {
            if let passCount = values["sharedOuterPasses"] as? Int,
               passCount >= 0 && passCount <= Self.maximumPasses {
                let expectedPasses = passCount == 0 ? Set<Int>() : Set(1...passCount)
                if transaction.passes != expectedPasses { transaction.error("incomplete_shared_pass_sequence") }
            } else { transaction.error("invalid_shared_pass_count") }
            transaction.ended = true
            state.current = nil
            guard let acceptedMotionEntered = values["acceptedMotionEntered"] as? Bool,
                  let accepted = values["accepted"] as? Bool else {
                state.unclassifiedEnds += 1
                state.error("end_missing_acceptance_classification")
                return
            }
            if !accepted {
                // Completeness is bounded bookkeeping over at most128 events.
                // Never let a malformed buffer hide a later complete rejection.
                if transactionObject(transaction)["complete"] as? Bool == true {
                    state.retained = transaction
                    firstCompleteFailureStep = transaction.observedStep
                } else {
                    state.otherTransactionsDiscarded += 1
                    state.error("incomplete_rejected_transaction_discarded")
                }
            } else if accepted {
                state.successfulTransactionsDiscarded += 1
            } else {
                state.otherTransactionsDiscarded += 1
            }
        }
    }
    private func transactionObject(_ transaction: Transaction) -> [String: Any] {
        let contextComplete = transaction.context["complete"] as? Bool == true
            && transaction.context["overflow"] as? Bool == false
        var passCoverage: [[String: Any]] = []
        var passCoverageComplete = true
        var eventsByPass: [Int: [[String: Any]]] = [:]
        for event in transaction.events {
            guard let phase = event["phase"] as? String, phase.hasPrefix("pass_"),
                  let values = event["values"] as? [String: Any], let pass = values["pass"] as? Int else { continue }
            eventsByPass[pass, default: []].append(event)
        }
        for pass in transaction.passes.sorted() {
            let events = eventsByPass[pass] ?? []
            let endEvents = events.filter { $0["phase"] as? String == "pass_end" }
            let endValues = endEvents.first?["values"] as? [String: Any]
            let stage = endValues?["stageReached"] as? String ?? "missing"
            let stages = ["rows_pending", "rows_built", "qp_returned", "candidate_built", "gates_evaluated"]
            let rank = stages.firstIndex(of: stage)
            let names = events.compactMap { $0["phase"] as? String }
            let rows = names.filter { $0 == "pass_rows" }.count
            let results = names.filter { $0 == "pass_result" }.count
            let candidates = names.filter { $0 == "pass_candidate" }.count
            let decisions = names.filter { $0 == "pass_decision" }.count
            let motions = names.filter { $0 == "pass_motion" }.count
            let decisionValues = events.first { $0["phase"] as? String == "pass_decision" }?["values"] as? [String: Any]
            let endpointPairCount = decisionValues?["endpointPairCount"] as? Int
            let motionCovered = decisions == 0 ? motions <= 1
                : (endpointPairCount == 0 ? motions == 1 : ((endpointPairCount ?? -1) > 0 && motions == 0))
            let covered = endEvents.count == 1 && rank != nil && rows <= 1 && results <= 1
                && candidates <= 1 && decisions <= 1 && motionCovered
                && ((rank ?? -1) < 1 || rows == 1) && ((rank ?? -1) < 2 || results == 1)
                && ((rank ?? -1) < 3 || candidates == 1) && ((rank ?? -1) < 4 || decisions == 1)
            passCoverageComplete = passCoverageComplete && covered
            passCoverage.append(["pass": pass, "stageReached": stage, "complete": covered,
                "passRowsCount": rows, "passResultCount": results, "passCandidateCount": candidates,
                "passDecisionCount": decisions, "passMotionCount": motions, "motionCoverageComplete": motionCovered,
                "passEndCount": endEvents.count])
        }
        let endValues = transaction.events.last?["values"] as? [String: Any] ?? [:]
        let acceptedMotionEntered = endValues["acceptedMotionEntered"] as? Bool == true
        let acceptedModeCoverage = !acceptedMotionEntered || ((transaction.phases["proposal_input"] ?? 0) > 0
            && transaction.phases["epoch_target"] == 1 && transaction.phases["epoch_blocker"] == 1)
        let failurePhase = acceptedMotionEntered ? "accepted_motion"
            : ((transaction.phases["epoch_target"] ?? 0) > 0 ? "epoch_admission"
                : ((transaction.phases["proposal_input"] ?? 0) > 0 ? "target_or_invalid_seed" : "ccd_or_preproposal"))
        let unavailableState = transaction.events.compactMap { event -> [String: Any]? in
            guard event["phase"] as? String == "pass_result",
                  let values = event["values"] as? [String: Any], values["delta"] is NSNull else { return nil }
            return ["phase": "pass_result", "pass": values["pass"] ?? NSNull(),
                    "reason": values["reason"] ?? "unknown", "unavailable": ["delta", "qp_selection"],
                    "meaning": "QP did not return a successful candidate; unavailable state is not fabricated"]
        }
        let notComputed = ["proposal_input", "proposal_ready", "epoch_target", "epoch_blocker"]
            .filter { (transaction.phases[$0] ?? 0) == 0 }
        let snapshotAvailabilityValid = transaction.events.allSatisfy { event in
            guard let values = event["values"] as? [String: Any] else { return false }
            if values["complete"] as? Bool == true { return true }
            guard event["phase"] as? String == "pass_result", values["delta"] is NSNull,
                  values["qp_selection"] is NSNull, let reason = values["reason"] as? String,
                  !reason.isEmpty, reason != "committed", reason != "solved",
                  let pass = values["pass"] as? Int else { return false }
            return (eventsByPass[pass] ?? []).contains { candidate in
                guard candidate["phase"] as? String == "pass_end",
                      let end = candidate["values"] as? [String: Any] else { return false }
                return end["stageReached"] as? String == "qp_returned"
            }
        }
        let complete = transaction.ended && contextComplete && passCoverageComplete && acceptedModeCoverage
            && snapshotAvailabilityValid
            && !transaction.overflow && transaction.errors.isEmpty
            && transaction.phases["begin"] == 1 && transaction.phases["end"] == 1
            && transaction.phases["scratch"] == 1
            && endValues["accepted"] as? Bool == false && endValues["terminalReason"] is String
        return ["complete": complete, "overflow": transaction.overflow,
            "stepAfterCompletedBirth": transaction.observedStep,
            "failurePhase": failurePhase, "terminalReason": endValues["terminalReason"] ?? "unknown",
            "completenessDefinition": "ended bounded event stream covers every reached stage; failed-QP state may be explicitly unavailable",
            "unavailableState": unavailableState, "notComputedStages": notComputed,
            "terminalCall": transaction.terminalCall.map { $0 as Any } ?? NSNull(),
            "coreSnapshotsComplete": transaction.coreComplete, "snapshotAvailabilityValid": snapshotAvailabilityValid,
            "substepContextComplete": contextComplete,
            "errors": transaction.errors, "eventCount": transaction.events.count,
            "distinctPasses": transaction.passes.sorted(), "phaseCounts": transaction.phases,
            "passCoverageComplete": passCoverageComplete, "passCoverage": passCoverage,
            "substepContext": transaction.context, "events": transaction.events]
    }
    func write(to output: URL, sourceID: String, originalStatus: String,
               originalFailureStep: Any) {
        let bodies: [[String: Any]] = expectedIDs.compactMap { id in
            guard let state = states[id] else { return nil }
            return ["id": id, "identityBound": state.identity != nil,
                "transactionsBegun": state.transactionsBegun,
                "successfulTransactionsDiscarded": state.successfulTransactionsDiscarded,
                "otherTransactionsDiscarded": state.otherTransactionsDiscarded,
                "unclassifiedEnds": state.unclassifiedEnds,
                "eventsIgnoredAfterRetention": state.eventsIgnoredAfterRetention,
                "collectorErrors": state.errors, "collectorOverflow": state.overflow,
                "firstTerminalRejection": state.retained.map { transactionObject($0) as Any } ?? NSNull(),
                "outcome": state.retained == nil ? "no_terminal_rejection_retained" : "first_rejection_retained"]
        }
        let captureComplete = windowOpened && windowClosed && unexpectedIdentityEvents == 0
            && outOfWindowEvents == 0 && expectedIDs.count == 2 && states.values.allSatisfy { state in
                state.identity != nil && (state.transactionsBegun > 0 || shouldStop) && state.errors.isEmpty
                    && !state.overflow && state.unclassifiedEnds == 0
                    && (state.retained.map { transactionObject($0)["complete"] as? Bool == true } ?? true)
            }
        var capture: [String: Any] = ["schema": "ordinary-first-terminal-rejection-replay-v3",
            "scope": "all-frame rolling diagnostic-only value snapshots; original trajectory, guards and result unchanged",
            "sourceID": sourceID, "stepAfterCompletedBirth": firstCompleteFailureStep.map { $0 as Any } ?? NSNull(),
            "firstCompleteFailureStep": firstCompleteFailureStep.map { $0 as Any } ?? NSNull(),
            "lastObservedTrajectoryStep": currentStep, "collectionStoppedAfterFirstCompleteFailure": shouldStop,
            "stepsAfterCaptureStopped": firstCompleteFailureStep.map { Swift.max(0, currentStep - $0) } ?? 0,
            "expectedBodyIDs": expectedIDs,
            "windowOpened": windowOpened, "windowClosed": windowClosed,
            "unexpectedIdentityEvents": unexpectedIdentityEvents, "outOfWindowEvents": outOfWindowEvents,
            "maximumRetainedTransactionsPerBody": 1, "maximumTemporaryTransactionsPerBody": 1,
            "maximumRetainedTransactionsTotal": 1, "captureBeginsAtStep": 1,
            "observerCostScope": "bounded rolling buffers; context/begin snapshots on every terminal call until first complete rejection or trajectory end; not a performance benchmark",
            "maximumEventsPerTransaction": Self.maximumEventsPerTransaction,
            "maximumDistinctPassesPerTransaction": Self.maximumPasses,
            "maximumOutputBytes": Self.maximumOutputBytes,
            "doubleEncoding": "New scalar/geometry fields: UInt64 Double bitPattern in sixteen lowercase hexadecimal digits; existing rankDiagnostic preserves original numeric values",
            "originalResultFilename": "ordinary-two-heart-gravity-contact.json",
            "originalResultStatus": originalStatus, "originalFailureStepAfterCompletedBirth": originalFailureStep,
            "bodies": bodies, "captureComplete": captureComplete, "outputSizeLimitExceeded": false]
        do {
            var data = try JSONSerialization.data(withJSONObject: capture, options: [.prettyPrinted, .sortedKeys])
            if data.count > Self.maximumOutputBytes {
                capture["outputSizeLimitExceeded"] = true
                capture["discardedSerializedBytes"] = data.count
                capture["bodies"] = []
                capture["captureComplete"] = false
                capture["captureError"] = "output_exceeds_32_MiB_limit; no partial event stream published"
                data = try JSONSerialization.data(withJSONObject: capture, options: [.prettyPrinted, .sortedKeys])
            }
            try data.write(to: output.appendingPathComponent(Self.outputFilename), options: .atomic)
        } catch {
            // A diagnostic-write problem must never replace the original physics failure.
            print("ORDINARY_REJECTED_EPOCH_CAPTURE_WRITE_FAILED: \(error)")
        }
    }
}

// END FIRST_REJECTED_EPOCH_DIAGNOSTIC_COLLECTOR
final class OrdinaryRoundHeartOffscreenProofTests: XCTestCase {
// BEGIN FIRST_REJECTED_EPOCH_DIAGNOSTIC_COLLECTOR_TESTS
    private func emitSyntheticTerminalTrace(_ capture: OrdinaryRejectedEpochReplayCapture,
        identity: ObjectIdentifier, call: Int, accepted: Bool, acceptedMotion: Bool = false,
        failedQP: Bool = false, includeContext: Bool = true,
        incompleteRows: Bool = false, malformedSuccessfulQP: Bool = false) {
        func emit(_ phase: String, _ extras: [String: Any] = [:]) {
            var values: [String: Any] = ["terminalCall": call, "complete": true, "overflow": false]
            for (key, value) in extras { values[key] = value }
            capture.observe(identity, phase: phase, values: values)
        }
        if includeContext { emit("substep_context") }
        emit("begin"); emit("scratch")
        if failedQP || acceptedMotion { emit("proposal_input") }
        if acceptedMotion { emit("epoch_target"); emit("epoch_blocker") }
        if failedQP {
            emit("pass_rows", ["pass": 1, "complete": !incompleteRows])
            let delta: Any = malformedSuccessfulQP ? [[0.0, 0.0]] : NSNull()
            emit("pass_result", ["pass": 1, "complete": false, "delta": delta,
                "qp_selection": NSNull(), "reason": malformedSuccessfulQP ? "committed" : "qp_budget"])
            emit("pass_end", ["pass": 1, "stageReached": "qp_returned"])
        }
        emit("end", ["sharedOuterPasses": failedQP ? 1 : 0, "accepted": accepted,
            "acceptedMotionEntered": acceptedMotion,
            "terminalReason": accepted ? "committed" : (failedQP ? "qp_budget" : "synthetic_ccd_rejection")])
    }

    func testRollingTerminalCaptureBeforeAndAfterOldWindowAndIncompleteSkip() {
        for failureStep in [3, 120] {
            let body = NSObject(), other = NSObject()
            let capture = OrdinaryRejectedEpochReplayCapture(expectedIDs: [1, 2])
            capture.bind(ObjectIdentifier(body), to: 1); capture.bind(ObjectIdentifier(other), to: 2)
            capture.openWindow(); capture.setStep(1)
            emitSyntheticTerminalTrace(capture, identity: ObjectIdentifier(body), call: 1, accepted: true)
            XCTAssertFalse(capture.shouldStop)
            capture.setStep(failureStep)
            emitSyntheticTerminalTrace(capture, identity: ObjectIdentifier(body), call: 2, accepted: false)
            XCTAssertTrue(capture.shouldStop)
            XCTAssertEqual(capture.firstCompleteFailureStep, failureStep)
            capture.closeWindow(); capture.closeWindow()
        }
        let body = NSObject()
        let capture = OrdinaryRejectedEpochReplayCapture(expectedIDs: [1, 2])
        capture.bind(ObjectIdentifier(body), to: 1); capture.openWindow(); capture.setStep(4)
        emitSyntheticTerminalTrace(capture, identity: ObjectIdentifier(body), call: 1,
            accepted: false, includeContext: false)
        XCTAssertFalse(capture.shouldStop, "Missing context is flagged, not promoted to a complete failure")
        capture.setStep(5)
        emitSyntheticTerminalTrace(capture, identity: ObjectIdentifier(body), call: 2,
            accepted: false, acceptedMotion: true)
        XCTAssertTrue(capture.shouldStop)
        XCTAssertEqual(capture.firstCompleteFailureStep, 5)
    }

    func testRollingTerminalCaptureFailedQPHasExplicitUnavailableState() throws {
        let body = NSObject(), other = NSObject()
        let capture = OrdinaryRejectedEpochReplayCapture(expectedIDs: [1, 2])
        capture.bind(ObjectIdentifier(body), to: 1); capture.bind(ObjectIdentifier(other), to: 2)
        capture.openWindow(); capture.setStep(90)
        emitSyntheticTerminalTrace(capture, identity: ObjectIdentifier(body), call: 1, accepted: false, failedQP: true)
        XCTAssertTrue(capture.shouldStop)
        capture.closeWindow()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("terminal-capture-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        capture.write(to: directory, sourceID: "synthetic-collector-test", originalStatus: "FAILED", originalFailureStep: 90)
        let data = try Data(contentsOf: directory.appendingPathComponent(OrdinaryRejectedEpochReplayCapture.outputFilename))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["captureComplete"] as? Bool, true)
        let bodies = try XCTUnwrap(root["bodies"] as? [[String: Any]])
        let transaction = try XCTUnwrap(bodies.first?["firstTerminalRejection"] as? [String: Any])
        XCTAssertEqual(transaction["complete"] as? Bool, true)
        XCTAssertEqual(transaction["coreSnapshotsComplete"] as? Bool, false)
        XCTAssertEqual(transaction["terminalReason"] as? String, "qp_budget")
        let unavailable = try XCTUnwrap(transaction["unavailableState"] as? [[String: Any]])
        XCTAssertEqual(unavailable.count, 1)
        XCTAssertEqual(unavailable[0]["unavailable"] as? [String], ["delta", "qp_selection"])
    }

    func testRollingTerminalCaptureRejectsUnrelatedIncompleteSnapshots() {
        for malformedSuccess in [false, true] {
            let body = NSObject()
            let capture = OrdinaryRejectedEpochReplayCapture(expectedIDs: [1, 2])
            capture.bind(ObjectIdentifier(body), to: 1); capture.openWindow(); capture.setStep(70)
            emitSyntheticTerminalTrace(capture, identity: ObjectIdentifier(body), call: 1,
                accepted: false, failedQP: true, incompleteRows: !malformedSuccess,
                malformedSuccessfulQP: malformedSuccess)
            XCTAssertFalse(capture.shouldStop)
            XCTAssertNil(capture.firstCompleteFailureStep)
        }
    }

    func testRollingTerminalCaptureNoRejectionDiscardsSuccessfulBuffers() throws {
        let body = NSObject(), other = NSObject()
        let capture = OrdinaryRejectedEpochReplayCapture(expectedIDs: [1, 2])
        capture.bind(ObjectIdentifier(body), to: 1); capture.bind(ObjectIdentifier(other), to: 2)
        capture.openWindow()
        for step in 1...3 {
            capture.setStep(step)
            emitSyntheticTerminalTrace(capture, identity: ObjectIdentifier(body), call: step, accepted: true)
            emitSyntheticTerminalTrace(capture, identity: ObjectIdentifier(other), call: step, accepted: true)
        }
        capture.closeWindow(); capture.closeWindow()
        XCTAssertFalse(capture.shouldStop)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("terminal-capture-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        capture.write(to: directory, sourceID: "synthetic-collector-test", originalStatus: "PASS", originalFailureStep: NSNull())
        let data = try Data(contentsOf: directory.appendingPathComponent(OrdinaryRejectedEpochReplayCapture.outputFilename))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["captureComplete"] as? Bool, true)
        XCTAssertTrue(root["firstCompleteFailureStep"] is NSNull)
        let bodies = try XCTUnwrap(root["bodies"] as? [[String: Any]])
        XCTAssertTrue(bodies.allSatisfy { $0["firstTerminalRejection"] is NSNull })
        XCTAssertTrue(bodies.allSatisfy { $0["successfulTransactionsDiscarded"] as? Int == 3 })
    }
// END FIRST_REJECTED_EPOCH_DIAGNOSTIC_COLLECTOR_TESTS
    private func require(_ condition: Bool, _ message: String) throws {
        guard condition else {
            XCTFail(message)
            throw NSError(domain: "OrdinaryOffscreenProof", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
    }

    // Separate owner-lifecycle witness. The v3 replay collector and trajectory
    // assertions below retain their existing schema and success/failure meaning.
    private func stepWithOwnerFailureCapture(_ world: PhysicsWorld, output: URL,
        sourceID: String, realElapsed: Double, obstacles: ObstacleSnapshot,
        commands: [WorldCommand]) throws -> WorldSnapshot {
        do { return try world.step(realElapsed: realElapsed, obstacles: obstacles, commands: commands) }
        catch let failure as WorldStepFailure {
            let destination = output.appendingPathComponent("first-owner-failure.json")
            if !FileManager.default.fileExists(atPath: destination.path) {
                do { try failure.diagnosticData(sourceID: sourceID).write(to: destination, options: .atomic) }
                catch {
                    // Artifact I/O must not replace the original physical failure.
                    NSLog("Owner failure witness write failed: %@", String(describing: error))
                }
            }
            throw failure
        }
    }

    private func nonwhitePixelCount(_ url: URL, side: Int) throws -> Int {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        try require(image.width == side && image.height == side, "PNG dimensions differ from fixed view")
        var rgba = [UInt8](repeating: 255, count: side * side * 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side)))
        }
        let covered = stride(from: 0, to: rgba.count, by: 4).filter {
            rgba[$0] < 250 || rgba[$0 + 1] < 250 || rgba[$0 + 2] < 250
        }.count
        try require(covered > 100, "Decoded production PNG is blank or nearly blank")
        return covered
    }

    func testRoundAndHeartOrdinaryBirthThen120StepsOffscreen() throws {
        try runOrdinaryBirthThen120StepsOffscreen(shapes: [.round, .heart],
            arm: "candidate-only", resultFilename: "ordinary-round-heart-captures.json")
    }

    func testBunnyRabbitCookieAndNotesOrdinaryBirthThen120StepsOffscreen() throws {
        try runOrdinaryBirthThen120StepsOffscreen(shapes: [.bunny, .rabbitCookie, .notes],
            arm: "r7-candidate-only", resultFilename: "ordinary-bunny-rabbit-cookie-notes-captures.json")
    }

    private func runOrdinaryBirthThen120StepsOffscreen(shapes: [BalloonShape],
                                                      arm: String, resultFilename: String) throws {
        let env = ProcessInfo.processInfo.environment
        let resources = URL(fileURLWithPath: try XCTUnwrap(env["ORDINARY_PROOF_RESOURCES"]))
        let output = URL(fileURLWithPath: try XCTUnwrap(env["ORDINARY_PROOF_OUTPUT"]))
        let sourceID = try XCTUnwrap(env["ORDINARY_PROOF_SOURCE_ID"])
        try require(!sourceID.isEmpty, "Missing source identity")
        try require(NC7Ordinary1xDailyEntry.compiled, "Ordinary daily profile must be compiled")
        // Same complete resource admission and five-family factory as ordinary daily entry.
        // In particular, donut and treble bytes remain legacy even though not stepped here.
        try NC7Ordinary1xDailyEntry.validateResourceSet(at: resources)
        let assets = try NC7OrdinaryAppCandidate.loadFamilyAssets(at: resources.appendingPathComponent("NC7"))
        XCTAssertEqual(Set(assets.map(\.shape)), Set(["round", "heart", "bunny", "rabbit-cookie", "notes"]))
        try require(!FileManager.default.fileExists(atPath: output.path), "Output directory must be fresh; refusing stale artifacts")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var rows: [[String: Any]] = []
        for shape in shapes {
            let asset = try XCTUnwrap(assets.first { $0.shape == shape.rawValue })
            try require(asset.usesNC7OrdinaryExactBoundary, "Expected admitted exact-boundary asset")
            let renderer = try XCTUnwrap(BalloonRenderer())
            renderer.register(asset: asset)
            var settings = PhysicsSettings()
            settings.gravity = 0; settings.softness = 50
            settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
            settings.overInflationRecoverySlider = 0
            settings.shapeSizeScale = [:]; settings.globalSizeScale = 1
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
            let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1,
                frame: BoardRect(x: 0, y: 0, width: 4, height: 4))], windows: [])
            let dt = 1.0 / 60.0
            // Production positioned-birth initializes standard fill 1, air, tied, scale 1.
            // Its built-in prewarm is retained and reported, never relabelled raw static geometry.
            var snapshot = try stepWithOwnerFailureCapture(world, output: output, sourceID: sourceID, realElapsed: dt, obstacles: obstacles, commands: [
                .registerMesh(asset), .setNextGas(species: .air),
                .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 1, replaceAll: false)),
                .positionedBirth(shape: shape, color: .ice, placement: .init(position: .init(x: 2, y: 2),
                    layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)),
                .ordinaryCommandFence(revision: 1)])
            var birthSteps = 1
            while snapshot.ordinaryBirthProgress?.phase != .succeeded && birthSteps < 600 {
                snapshot = try stepWithOwnerFailureCapture(world, output: output, sourceID: sourceID, realElapsed: dt, obstacles: obstacles, commands: [])
                birthSteps += 1
            }
            let receipt = try XCTUnwrap(snapshot.ordinaryBirthProgress)
            try require(receipt.phase == .succeeded && receipt.batch.revision == 1
                && receipt.batch.purpose == .birth && receipt.batch.requestedCount == 1
                && !receipt.batch.replaceAll && receipt.results.count == 1,
                "Birth receipt is incomplete or belongs to another request")
            try require(snapshot.balloons.count == 1 && receipt.results[0].ordinal == 0
                && receipt.results[0].id == snapshot.balloons[0].id, "Birth result ID does not bind actual balloon")
            let birthTick = snapshot.tick, birthSimTime = snapshot.simTime
            var previousTick = snapshot.tick
            var previousSimTime = snapshot.simTime
            var previous: BalloonSnapshot?
            let side = 512, span = 512.0 / 900.0
            let origin = Vector2(x: 2 - span / 2, y: 2 - span / 2)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                width: side, height: side, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]; descriptor.storageMode = .shared
            let texture = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
            for step in 0...120 {
                if step > 0 {
                    snapshot = try stepWithOwnerFailureCapture(world, output: output, sourceID: sourceID, realElapsed: dt, obstacles: obstacles, commands: [])
                    try require(snapshot.tick > previousTick && snapshot.tick - birthTick == step, "World tick did not advance exactly once per step")
                    try require(snapshot.simTime > previousSimTime, "Simulation time did not advance")
                    previousTick = snapshot.tick; previousSimTime = snapshot.simTime
                }
                let b = try XCTUnwrap(snapshot.balloons.first)
                try require(snapshot.balloons.count == 1 && b.id == receipt.results[0].id,
                    "Runtime balloon count or identity changed")
                try require(b.vertices.count == asset.vertexCount && !b.vertices.isEmpty,
                    "Runtime boundary topology changed")
                try require(b.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "Nonfinite boundary")
                try require(b.pressureDeltaPa.isFinite && b.fillRatio.isFinite && b.totalMoles.isFinite
                    && b.totalMoles > 0, "Invalid pressure, fill or inventory")
                guard [0, 60, 120].contains(step) else { continue }
                let v = b.vertices
                let neck = asset.nozzle.vertices
                let rootA = try XCTUnwrap(neck.first), rootB = try XCTUnwrap(neck.last)
                let knot = asset.nozzle.knot, lip = asset.nozzle.lips
                try require(neck.count >= 3 && knot.count == 2 && lip.count == 2
                    && (neck + knot + lip).allSatisfy { v.indices.contains($0) }, "Invalid nozzle topology")
                func distance(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Double {
                    let d = a - b; return sqrt(Double(d.x*d.x + d.y*d.y))
                }
                func area(_ ids: [Int]) -> Double {
                    var twice = 0.0
                    for i in ids.indices {
                        let a = v[ids[i]], z = v[ids[(i + 1) % ids.count]]
                        twice += Double(a.x) * Double(z.y) - Double(a.y) * Double(z.x)
                    }
                    return twice / 2
                }
                let body = try XCTUnwrap(asset.chambers.first { $0.name == "body" })
                try require(body.vertexIDs.count >= 3 && body.vertexIDs.allSatisfy { v.indices.contains($0) },
                    "Invalid body topology")
                let xs = body.vertexIDs.map { Double(v[$0].x) }, ys = body.vertexIDs.map { Double(v[$0].y) }
                let bodyArea = area(body.vertexIDs), neckArea = area(neck)
                try require(bodyArea > 0 && neckArea > 0, "Body or nozzle signed area collapsed")
                let clipped = v.contains { Double($0.x) <= origin.x || Double($0.x) >= origin.x + span
                    || Double($0.y) <= origin.y || Double($0.y) >= origin.y + span }
                try require(!clipped, "Fixed 900 px/m capture must not crop the shape")
                let rendered = renderer.render(texture: texture, balloons: [b], windows: [],
                    origin: origin, sizeMeters: .init(x: span, y: span))
                try require(rendered, "Production renderer did not draw")
                var bgra = [UInt8](repeating: 0, count: side * side * 4)
                bgra.withUnsafeMutableBytes {
                    texture.getBytes($0.baseAddress!, bytesPerRow: side * 4,
                        from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
                }
                let alphaCoverage = (0..<(side * side)).filter { bgra[4 * $0 + 3] > 8 }.count
                let edgeHasAlpha = (0..<side).contains { i in
                    [i, (side - 1) * side + i, i * side, i * side + side - 1]
                        .contains { bgra[4 * $0 + 3] > 8 }
                }
                try require(alphaCoverage > 100 && !edgeHasAlpha, "Rendered alpha is empty or cropped at image edges")
                let png = output.appendingPathComponent("\(shape.rawValue)-step\(step).png")
                RenderPreview.write(texture: texture, width: side, height: side, to: png)
                let nonwhitePixels = try nonwhitePixelCount(png, side: side)
                var row: [String: Any] = ["shape": shape.rawValue, "stepAfterCompletedBirth": step,
                    "birthWorldStepCalls": birthSteps, "sourceID": sourceID,
                    "worldTick": snapshot.tick, "ticksSinceBirth": snapshot.tick - birthTick,
                    "simTimeSinceBirthSeconds": snapshot.simTime - birthSimTime,
                    "geometryIdentity": asset.nc7OrdinaryGeometryIdentity ?? "",
                    "geometrySourceSHA256": asset.sourceSHA256 ?? "",
                    "vertices": v.map { [Double($0.x), Double($0.y)] }, "loopSizes": b.loopSizes,
                    "bodySignedAreaM2": bodyArea, "neckSignedAreaM2": neckArea,
                    "bodyWidthM": xs.max()! - xs.min()!, "bodyHeightM": ys.max()! - ys.min()!,
                    "neckRootWidthM": distance(v[rootA], v[rootB]),
                    "neckKnotWidthM": distance(v[knot[0]], v[knot[1]]),
                    "neckLipWidthM": distance(v[lip[0]], v[lip[1]]),
                    "neckRootToLipM": distance((v[rootA]+v[rootB])/2, (v[lip[0]]+v[lip[1]])/2),
                    "pressureDeltaPa": b.pressureDeltaPa, "fillRatio": b.fillRatio,
                    "totalMoles": b.totalMoles, "dominantSpecies": b.dominantSpecies.rawValue,
                    "liquidSurfaceCount": b.liquidSurfaces?.count ?? 0, "clipped": clipped,
                    "png": png.lastPathComponent, "decodedNonwhitePixelCount": nonwhitePixels, "alphaCoveredPixels": alphaCoverage]
                if let p = previous {
                    row["maxVertexMotionSincePreviousCaptureM"] = zip(p.vertices, v).map { distance($0.0, $0.1) }.max()!
                    row["centroidMotionSincePreviousCaptureM"] = distance(p.centroid, b.centroid)
                    row["moleChangeSincePreviousCapture"] = b.totalMoles - p.totalMoles
                }
                rows.append(row); previous = b
            }
        }
        let result: [String: Any] = ["scope": "ordinary profile production-loader and positioned-birth offscreen diagnostic; not app startup or material-profile acceptance",
            "arm": arm, "sourceID": sourceID, "profile": "nc7-ordinary1x-daily", "dtSeconds": 1.0/60,
            "inputFill": 1, "inputGas": "air", "inputSizeScale": 1, "inputSoftness": 50,
            "inputNeckSoftnessDefault": 50, "inputGravity": 0, "pixelsPerMeter": 900,
            "captures": rows, "wetResponseTested": false, "pressurePerturbationTested": false]
        try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent(resultFilename))
    }

    // A new bounded scenario, not a reproduction of the undocumented October 6 run.
    // No renderer, AppDelegate, WindowTracker, persistence or production edits.
    func testTwoHeartsGravityFloorContactFor3600Steps() throws {
        let env = ProcessInfo.processInfo.environment
        let resources = URL(fileURLWithPath: try XCTUnwrap(env["ORDINARY_PROOF_RESOURCES"]))
        let output = URL(fileURLWithPath: try XCTUnwrap(env["ORDINARY_PROOF_OUTPUT"]))
        let sourceID = try XCTUnwrap(env["ORDINARY_PROOF_SOURCE_ID"])
        try require(!sourceID.isEmpty && NC7Ordinary1xDailyEntry.compiled, "Missing source identity or ordinary profile")
        try NC7Ordinary1xDailyEntry.validateResourceSet(at: resources)
        let assets = try NC7OrdinaryAppCandidate.loadFamilyAssets(at: resources.appendingPathComponent("NC7"))
        let asset = try XCTUnwrap(assets.first { $0.shape == "heart" })
        try require(asset.usesNC7OrdinaryExactBoundary, "Expected admitted ordinary heart")
        try require(!FileManager.default.fileExists(atPath: output.path), "Output must be fresh")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.ambientPressure = PhysicsConstants.standardAtmosphere; settings.ambientMedium = .air
        settings.timeScale = 1; settings.softness = 50
        settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        settings.shapeSizeScale = [:]; settings.globalSizeScale = 1
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))
        // Static synthetic window floor. Ordinary contact/retreat defaults remain enabled.
        let floor = WindowObstacle(id: 901, frame: BoardRect(x: 0, y: 0, width: 4, height: 0.6),
            previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0)
        func obstacles(_ time: Double) -> ObstacleSnapshot {
            ObstacleSnapshot(timestamp: time, displays: [display], windows: [floor])
        }
        let dt = 1.0 / 60.0
        let birthPositions = [Vector2(x: 2, y: 1.2), Vector2(x: 2, y: 1.6)]
        var commands: [WorldCommand] = [.registerMesh(asset), .setNextGas(species: .air),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 2, replaceAll: false))]
        for position in birthPositions {
            commands.append(.positionedBirth(shape: .heart, color: .ice,
                placement: .init(position: position, layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)))
        }
        commands.append(.ordinaryCommandFence(revision: 1))
        // Zero world elapsed time isolates birth/prewarm from the measured 60 seconds.
        // Production birth still performs its own four quiet prewarm substeps per balloon.
        var snapshot = try stepWithOwnerFailureCapture(world, output: output, sourceID: sourceID, realElapsed: 0, obstacles: obstacles(0), commands: commands)
        var birthCalls = 1
        while snapshot.ordinaryBirthProgress?.phase != .succeeded && birthCalls < 600 {
            snapshot = try stepWithOwnerFailureCapture(world, output: output, sourceID: sourceID, realElapsed: 0, obstacles: obstacles(0), commands: [])
            birthCalls += 1
        }
        let receipt = try XCTUnwrap(snapshot.ordinaryBirthProgress)
        try require(receipt.phase == .succeeded && receipt.batch.revision == 1
            && receipt.batch.purpose == .birth && receipt.batch.requestedCount == 2
            && !receipt.batch.replaceAll && receipt.results.count == 2,
            "Two-heart birth receipt did not complete")
        let ids = receipt.results.sorted { $0.ordinal < $1.ordinal }.map(\.id)
        try require(receipt.results.map(\.ordinal).sorted() == [0, 1] && Set(ids).count == 2
            && Set(snapshot.balloons.map(\.id)) == Set(ids), "Birth IDs do not bind the two actual hearts")
        let birthTick = snapshot.tick, birthTime = snapshot.simTime
        let epoch = try XCTUnwrap(snapshot.ordinaryWorldEpoch)
        let foldResetsAtBirth = SoftBalloon.diagnosticFoldResets
        let bodyIDs = try XCTUnwrap(asset.chambers.first { $0.name == "body" }).vertexIDs
        let neckIDs = asset.nozzle.vertices
        try require(bodyIDs.count >= 3 && neckIDs.count >= 3
            && (bodyIDs + neckIDs).allSatisfy { (0..<asset.vertexCount).contains($0) }, "Invalid heart chamber topology")
        let initialMoles = Dictionary(uniqueKeysWithValues: snapshot.balloons.map { ($0.id, $0.totalMoles) })
        func speciesInventory(_ b: BalloonSnapshot) throws -> (ids: [String], totals: [Double]) {
            let a = try XCTUnwrap(b.ordinaryGasArchive)
            try a.validate()
            try require(!a.autoInflateEnabled, "Unexpected automatic gas inlet")
            let totals = a.speciesIDs.indices.map { i in a.mixtures.reduce(0.0) { $0 + $1.moles[i] } }
            return (ids: a.speciesIDs, totals: totals)
        }
        var initialSpecies: [BalloonID: (ids: [String], totals: [Double])] = [:]
        for b in snapshot.balloons { initialSpecies[b.id] = try speciesInventory(b) }
        var samples: [[String: Any]] = []
        var previousPositions: [BalloonID: [Vector2]] = [:]
        var floorContactFrames = 0, nonNormalBalloonFrames = 0, selfIntersectionBalloonFrames = 0
        var maxVertexStep = 0.0, maxSpeed = 0.0, maxMoleError = 0.0
        var minBodyArea = Double.infinity, minNeckArea = Double.infinity, maxBodyArea = 0.0
        var minimumFloorSDF = Double.infinity, minimumHardFloorSDF = Double.infinity
        var floorVerticesChecked = 0, hardFloorVerticesChecked = 0, hardFloorViolationVertices = 0
        var worstFloor: [String: Any] = [:], worstHardFloor: [String: Any] = [:]
        // A conservative 16-operation binary64 error envelope covers this fixed
        // zero-radius rectangle SDF, including both axes and the outside hypot.
        // The coordinate/extent scale keeps it numerical rather than a permitted
        // macroscopic penetration; raw distances and the applied bound are reported.
        func floorRoundoff(_ p: Vector2) -> Double {
            let u = Double.ulpOfOne * 0.5, gamma16 = (16 * u) / (1 - 16 * u)
            let scale = abs(p.x) + abs(p.y) + abs(floor.frame.minX) + abs(floor.frame.minY)
                + abs(floor.frame.width) + abs(floor.frame.height) + abs(floor.frame.maxX) + abs(floor.frame.maxY)
            return gamma16 * scale
        }
        var completedSteps = 0, observingStep = 0
        var result: [String: Any] = ["scope": "new two-heart ordinary gravity/static-window-contact diagnostic",
            "arm": "r7-candidate-only", "sourceID": sourceID, "profile": "nc7-ordinary1x-daily",
            "geometryIdentity": asset.nc7OrdinaryGeometryIdentity ?? "",
            "geometrySourceSHA256": asset.sourceSHA256 ?? "", "seed": 7,
            "requestedBirthPositionsM": birthPositions.map { [$0.x, $0.y] },
            "displayRectM": [0, 0, 4, 4], "windowFloorID": 901, "windowFloorRectM": [0, 0, 4, 0.6],
            "windowFloorCornerRadiusM": 0, "windowFloorLayer": "normal", "windowFloorBlocksAllLayers": false,
            "dtSeconds": dt, "requestedPostBirthSteps": 3600, "requestedPostBirthSimSeconds": 60,
            "birthWorldStepCalls": birthCalls, "birthWorldElapsedSeconds": birthTime,
            "inputFill": 1, "inputGas": "air", "inputSizeScale": 1, "inputSoftness": 50,
            "inputNeckSoftnessDefault": 50, "inputGravityMPerS2": settings.gravity,
            "ambientPressurePa": world.currentEnvironment.pressure,
            "ambientTemperatureK": world.currentEnvironment.temperature,
            "ambientDensityKgPerM3": world.currentEnvironment.density,
            "gravityVectorMPerS2": [world.currentEnvironment.gravity.x, world.currentEnvironment.gravity.y],
            "skinLeakEnabled": false, "nozzleLeakEnabled": false, "overInflationRecoverySlider": 0,
            "boundaryMode": "hard", "otherPhysicsSettings": "unchanged pinned PhysicsSettings defaults",
            "totalResetCount": NSNull(), "totalResetCountObservable": false,
            "resetObservationLimit": "Fold counter covers only foldRigidFallbackTick; recoverCollapsedBalloon repairs before snapshots and only logs. Preserve raw native stdout/stderr.",
            "foldRigidFallbackEnabled": SoftBalloon.foldRigidFallbackEnabled,
            "balloonPairContactMeasured": false, "performanceBenchmark": false,
            "historicalOctober6Reproduction": false, "status": "RUNNING"]
        func jsonNumber(_ value: Double) -> Any {
            if value.isFinite { return value }
            return String(describing: value)
        }
        var failure: Error?
// BEGIN FIRST_REJECTED_EPOCH_DIAGNOSTIC_SETUP
        let rejectedEpochCapture = OrdinaryRejectedEpochReplayCapture(expectedIDs: ids)
        let previousTerminalReplayHook = SoftBalloon.diagnosticTerminalReplayHook
        defer { SoftBalloon.diagnosticTerminalReplayHook = previousTerminalReplayHook }
// END FIRST_REJECTED_EPOCH_DIAGNOSTIC_SETUP
        do {
            for step in 0...3600 {
                observingStep = step
                if step > 0 {
// BEGIN FIRST_REJECTED_EPOCH_DIAGNOSTIC_WINDOW_OPEN
                    rejectedEpochCapture.setStep(step)
                    if step == 1 {
                        rejectedEpochCapture.openWindow()
                        SoftBalloon.diagnosticTerminalReplayHook = { identity, phase, values in
                            rejectedEpochCapture.observe(identity, phase: phase, values: values)
                            if rejectedEpochCapture.shouldStop {
                                // Stop Core snapshot construction immediately; later
                                // trajectory steps update only the scalar step count.
                                SoftBalloon.diagnosticTerminalReplayHook = nil
                                rejectedEpochCapture.closeWindow()
                            }
                        }
                    }
// END FIRST_REJECTED_EPOCH_DIAGNOSTIC_WINDOW_OPEN
                    snapshot = try stepWithOwnerFailureCapture(world, output: output, sourceID: sourceID, realElapsed: dt, obstacles: obstacles(Double(step) * dt), commands: [])
// BEGIN FIRST_REJECTED_EPOCH_DIAGNOSTIC_WINDOW_CLOSE
                    // No per-frame buffer retention or extra physics calls.
                    // The callback closes immediately at the first complete failure.
// END FIRST_REJECTED_EPOCH_DIAGNOSTIC_WINDOW_CLOSE
                    completedSteps = step
                }
                try require(snapshot.tick - birthTick == step && snapshot.ordinaryWorldEpoch == epoch,
                    "Tick sequence or world epoch changed at step \(step)")
                try require(world.currentEnvironment.gravity == Vector2(x: 0, y: -PhysicsConstants.standardGravity)
                    && world.currentEnvironment.pressure == PhysicsConstants.standardAtmosphere,
                    "Gravity or ambient pressure changed at step \(step)")
                // Double accumulation slack only: 1 ns across 3600 additions, not a timing/performance budget.
                try require(abs(snapshot.simTime - birthTime - Double(step) * dt) <= 1e-9
                    && !snapshot.isPaused && snapshot.effectiveTimeScale == 1, "Simulation clock changed at step \(step)")
                try require(Set(snapshot.balloons.map(\.id)) == Set(ids) && snapshot.balloons.count == 2,
                    "Balloon stock/identity changed at step \(step)")
                var frameTouchesFloor = false
                for b in snapshot.balloons.sorted(by: { $0.id < $1.id }) {
                    let body = try XCTUnwrap(world.debugBody(of: b.id))
// BEGIN FIRST_REJECTED_EPOCH_DIAGNOSTIC_BIND
                    if step == 0 { rejectedEpochCapture.bind(ObjectIdentifier(body), to: b.id) }
// END FIRST_REJECTED_EPOCH_DIAGNOSTIC_BIND
                    try require(b.shape == .heart && b.vertices.count == asset.vertexCount
                        && body.vertexCount == asset.vertexCount && b.loopSizes.reduce(0, +) == asset.vertexCount,
                        "Heart topology changed at step \(step), id \(b.id)")
                    try require(body.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite }
                        && body.velocities.allSatisfy { $0.x.isFinite && $0.y.isFinite }
                        && b.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite }
                        && b.pressureDeltaPa.isFinite && b.fillRatio.isFinite && b.totalMoles.isFinite
                        && b.totalMoles > 0, "Nonfinite or invalid state at step \(step), id \(b.id)")
                    func area(_ indices: [Int]) -> Double {
                        // Translate before shoelace to avoid cancellation from world-position offsets.
                        let origin = body.positions[indices[0]]
                        return indices.indices.reduce(0.0) { sum, i in
                            let p = body.positions[indices[i]] - origin
                            let q = body.positions[indices[(i + 1) % indices.count]] - origin
                            return sum + p.x * q.y - p.y * q.x
                        } / 2
                    }
                    let bodyArea = area(bodyIDs), neckArea = area(neckIDs)
                    // Independent of recorded contact normals and the repair's support set.
                    // A current normal-layer frame whose whole interval is beyond the
                    // birth/window ramp has a genuinely hard static rectangular floor.
                    let hardFloor = b.layer == .normal && !SoftBalloon.contactLambdaFalloff
                        && snapshot.simTime - birthTime - dt >= PhysicsWorld.newWindowRampSeconds
                    var frameMinimumSDF = Double.infinity, frameMinimumTopGap = Double.infinity
                    var frameFloorViolations = 0
                    for (vi, p) in body.positions.enumerated() {
                        let distance = floor.sdf.evaluate(p).distance, tolerance = floorRoundoff(p)
                        floorVerticesChecked += 1
                        frameMinimumSDF = min(frameMinimumSDF, distance)
                        if p.x >= floor.frame.minX && p.x <= floor.frame.maxX {
                            frameMinimumTopGap = min(frameMinimumTopGap, p.y - floor.frame.maxY)
                        }
                        let witness: [String: Any] = ["stepAfterCompletedBirth": step, "id": b.id, "vertex": vi,
                            "signedDistanceM": distance, "topPlaneGapM": p.y - floor.frame.maxY,
                            "roundoffToleranceM": tolerance, "positionM": [p.x, p.y]]
                        if distance < minimumFloorSDF { minimumFloorSDF = distance; worstFloor = witness }
                        if hardFloor {
                            hardFloorVerticesChecked += 1
                            if distance < minimumHardFloorSDF { minimumHardFloorSDF = distance; worstHardFloor = witness }
                            if !distance.isFinite || distance < -tolerance { frameFloorViolations += 1 }
                        }
                    }
                    hardFloorViolationVertices += frameFloorViolations
                    let hardFloorOK = frameFloorViolations == 0
                    let crossed = body.hasTrueSelfIntersection()
                    selfIntersectionBalloonFrames += crossed ? 1 : 0
                    nonNormalBalloonFrames += b.layer == .normal ? 0 : 1
                    minBodyArea = min(minBodyArea, bodyArea); maxBodyArea = max(maxBodyArea, bodyArea)
                    minNeckArea = min(minNeckArea, neckArea); maxSpeed = max(maxSpeed, body.maxSpeed())
                    var vertexStep = 0.0
                    if let previous = previousPositions[b.id] {
                        vertexStep = zip(previous, body.positions).map { $0.0.distance(to: $0.1) }.max() ?? 0
                    }
                    previousPositions[b.id] = body.positions
                    maxVertexStep = max(maxVertexStep, vertexStep)
                    let contacts = b.contactNormals.filter { $0.windowID == floor.id }.count
                    frameTouchesFloor = frameTouchesFloor || contacts > 0
                    let n0 = try XCTUnwrap(initialMoles[b.id])
                    let moleError = abs(b.totalMoles - n0)
                    maxMoleError = max(maxMoleError, moleError)
                    let inventory = try speciesInventory(b), initialInventory = try XCTUnwrap(initialSpecies[b.id])
                    try require(inventory.ids == initialInventory.ids
                        && inventory.totals.count == initialInventory.totals.count
                        && inventory.ids.count == inventory.totals.count,
                        "Species IDs/order or inventory length changed at step \(step), id \(b.id)")
                    let species = inventory.totals, species0 = initialInventory.totals
                    let conservationOK = moleError <= max(1e-15, n0 * 1e-9)
                        && zip(species, species0).allSatisfy { abs($0.0 - $0.1) <= max(1e-15, abs($0.1) * 1e-9) }
                    let geometryOK = bodyArea.isFinite && neckArea.isFinite && bodyArea > 0 && neckArea > 0
                        && body.maxSpeed().isFinite && vertexStep.isFinite && !body.isUnrecoverable && !crossed
                    let stockOK = b.nozzle.isTied && !b.isAutoInflating && b.dominantSpecies == .air
                        && b.sizeScale == 1 && b.sizeMultiplier == 1
                    if step % 60 == 0 || !geometryOK || !conservationOK || !stockOK || !hardFloorOK {
                        samples.append(["stepAfterCompletedBirth": step, "id": b.id, "worldTick": snapshot.tick,
                            "simTimeSinceBirthSeconds": snapshot.simTime - birthTime, "layer": b.layer.rawValue,
                            "verticesM": body.positions.map { [$0.x, $0.y] },
                            "bodySignedAreaM2": jsonNumber(bodyArea), "neckSignedAreaM2": jsonNumber(neckArea),
                            "maxVertexSpeedMPerS": jsonNumber(body.maxSpeed()), "maxVertexMotionSincePreviousStepM": jsonNumber(vertexStep),
                            "pressureDeltaPa": b.pressureDeltaPa, "fillRatio": b.fillRatio,
                            "totalMoles": b.totalMoles, "speciesIDs": inventory.ids, "speciesTotalsMoles": species,
                            "absoluteMoleError": moleError, "floorContactVertexCount": contacts,
                            "minimumActualFloorSDFM": jsonNumber(frameMinimumSDF),
                            "minimumTopPlaneGapWithinFloorSpanM": jsonNumber(frameMinimumTopGap),
                            "hardFloorAssertionActive": hardFloor, "hardFloorViolationVertices": frameFloorViolations,
                            "contactOrientationAttempts": body.contactOrientationAttempts,
                            "contactOrientationCommits": body.contactOrientationCommits,
                            "contactOrientationRejections": body.contactOrientationRejections,
                            "contactOrientationLastReason": body.contactOrientationLastReason,
                            "contactOrientationLastProposedCorrectionM": jsonNumber(body.contactOrientationLastProposedCorrection),
                            "contactOrientationMaximumProposedCorrectionM": jsonNumber(body.contactOrientationMaximumProposedCorrection),
                            "contactOrientationMaximumAcceptedCorrectionM": jsonNumber(body.contactOrientationMaximumCorrection),
                            "terminalCCDRejections": body.terminalCCDRejections,
                            "terminalResidualCCDAdmission": ["terminalCallCount": body.terminalConstraintCalls,
                                "residualCount": body.terminalResidualCCDSeeds, "eventLimit": 1,
                                "skipped": body.terminalResidualCCDWitnessesSkipped,
                                "first": body.terminalFirstResidualCCDWitness.map { $0 as Any } ?? NSNull()] as [String: Any],
                            "terminalAcceptedEpochAdmission": ["contract": "immutable_epoch_to_final",
                                "sharedOuterLimit": 12, "sharedMotionLimit": 14,
                                "lastSharedOuterPasses": body.terminalLastSharedNonlinearPasses,
                                "lastMotionCertificates": body.terminalLastMotionCertificates,
                                "corrections": body.terminalEpochMotionCorrections,
                                "lastReason": body.terminalLastEpochMotionReason,
                                "rejections": body.terminalEpochMotionRejections,
                                "lastTargetCorrectionM": jsonNumber(body.terminalLastEpochCorrectionDisplacement),
                                "eventLimit": 1, "skipped": body.terminalEpochMotionWitnessesSkipped,
                                "first": body.terminalFirstEpochMotionWitness.map { $0 as Any } ?? NSNull()] as [String: Any],
                            "terminalLastReason": body.terminalLastReason,
                            "terminalLastCCDDisplacementM": jsonNumber(body.terminalLastCCDDisplacement),
                            "terminalLastRestorationDisplacementM": jsonNumber(body.terminalLastRestorationDisplacement),
                            "terminalLastCombinedDisplacementM": jsonNumber(body.terminalLastCombinedDisplacement),
                            "terminalMaximumCombinedDisplacementM": jsonNumber(body.terminalMaximumCombinedDisplacement),
                            "contactOrientationLastOuterPasses": body.contactOrientationLastOuterPasses,
                            "contactOrientationLastQPPivots": body.contactOrientationLastQPPivots,
                            "contactOrientationUnresolvedPriorCaps": body.contactOrientationLastUnresolvedPriorCaps,
                            "terminalCapRejectionWitnesses": ["eventLimit": 8, "retention": "first_then_latest7", "dropped": body.terminalCapWitnessesDropped,
                                "events": body.terminalCapRejectionWitnesses] as [String: Any],
                            "restorationDependentWorkingSet": ["pivotCount": body.restorationDependentPivots,
                                "eventLimit": 4, "retention": "first_then_latest3", "dropped": body.restorationDependentDecisionsDropped,
                                "events": body.restorationDependentDecisions] as [String: Any],
                            "restorationBudgetRejectionWitnesses": ["eventLimit": 4, "retention": "first_then_latest3",
                                "dropped": body.restorationBudgetWitnessesDropped, "events": body.restorationBudgetRejectionWitnesses] as [String: Any],
                            "restorationRankRejectionWitnesses": ["eventLimit": 4, "retention": "first_then_latest3", "dropped": body.restorationRankWitnessesDropped,
                                "events": body.restorationRankRejectionWitnesses] as [String: Any],
                            "isUnrecoverableAfterWorldStep": body.isUnrecoverable, "trueBodySelfIntersection": crossed,
                            "frameDisplacementClampCount": snapshot.frameDisplacementClampCount,
                            "foldResetCounterDelta": SoftBalloon.diagnosticFoldResets - foldResetsAtBirth])
                    }
                    try require(geometryOK, "Post-step geometry invariant failed at step \(step), id \(b.id)")
                    try require(hardFloorOK, "Independent all-vertex hard-floor feasibility failed at step \(step), id \(b.id), min SDF \(frameMinimumSDF)")
                    try require(stockOK && conservationOK, "Stock or closed-gas conservation failed at step \(step), id \(b.id)")
                }
                if frameTouchesFloor { floorContactFrames += 1 }
                try require(SoftBalloon.diagnosticFoldResets == foldResetsAtBirth, "Observed fold fallback reset at step \(step)")
            }
            try require(floorContactFrames > 0, "No actual window-floor contact observed; contact case was not exercised")
            result["status"] = "POST_STEP_INVARIANTS_PASSED_RESET_COVERAGE_PARTIAL"
        } catch {
            result["status"] = "FAILED"
            result["failureStepAfterCompletedBirth"] = observingStep
            result["failure"] = String(describing: error)
            result["failureSnapshot"] = snapshot.balloons.map { b in
                ["id": b.id, "verticesM": b.vertices.map { [jsonNumber(Double($0.x)), jsonNumber(Double($0.y))] },
                 "pressureDeltaPa": jsonNumber(b.pressureDeltaPa), "totalMoles": jsonNumber(b.totalMoles)] as [String: Any]
            }
            failure = error
        }
        result["floorFeasibilityScope"] = "Actual static window-floor SDF for all live Double vertices each frame; assertion only for current normal layer after a fully hard ramp interval, with falloff disabled. Other obstacles are not this fixture's scope."
        result["floorRoundoffPolicy"] = "gamma16 (binary64 unit roundoff) times the absolute point coordinates and floor coordinates/extents; covers both axes of the fixed zero-radius SDF. Raw distances and per-witness tolerances retained."
        result["floorVerticesChecked"] = floorVerticesChecked
        result["hardFloorVerticesChecked"] = hardFloorVerticesChecked
        result["hardFloorViolationVertices"] = hardFloorViolationVertices
        result["minimumActualFloorSDFM"] = jsonNumber(minimumFloorSDF)
        result["minimumHardFloorSDFM"] = jsonNumber(minimumHardFloorSDF)
        result["worstFloorWitness"] = worstFloor; result["worstHardFloorWitness"] = worstHardFloor
        result["fixtureChange"] = "R5 adds independent per-frame all-vertex floor diagnostics and feasibility assertion; all earlier guards and physics inputs/calls retained."
        result["samples"] = samples; result["completedPostBirthSteps"] = completedSteps
        result["actualPostBirthSimSeconds"] = snapshot.simTime - birthTime
        result["floorContactFrames"] = floorContactFrames
        result["nonNormalBalloonFrames"] = nonNormalBalloonFrames
        result["selfIntersectionBalloonFrames"] = selfIntersectionBalloonFrames
        result["foldResetCounterDelta"] = SoftBalloon.diagnosticFoldResets - foldResetsAtBirth
        result["frameDisplacementClampCount"] = snapshot.frameDisplacementClampCount
        result["minBodySignedAreaM2"] = jsonNumber(minBodyArea); result["maxBodySignedAreaM2"] = jsonNumber(maxBodyArea)
        result["minNeckSignedAreaM2"] = jsonNumber(minNeckArea); result["maxVertexSpeedMPerS"] = jsonNumber(maxSpeed)
        result["maxVertexMotionPerStepM"] = jsonNumber(maxVertexStep); result["maxAbsoluteMoleError"] = jsonNumber(maxMoleError)
        try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent("ordinary-two-heart-gravity-contact.json"))
// BEGIN FIRST_REJECTED_EPOCH_DIAGNOSTIC_WRITE
        SoftBalloon.diagnosticTerminalReplayHook = nil
        rejectedEpochCapture.closeWindow()
        rejectedEpochCapture.write(to: output, sourceID: sourceID,
            originalStatus: result["status"] as? String ?? "UNKNOWN",
            originalFailureStep: result["failureStepAfterCompletedBirth"] ?? NSNull())
// END FIRST_REJECTED_EPOCH_DIAGNOSTIC_WRITE
        if let failure { throw failure }
    }
}
#endif
