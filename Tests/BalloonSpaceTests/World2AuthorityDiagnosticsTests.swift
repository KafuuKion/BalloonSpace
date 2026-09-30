import XCTest
@testable import BalloonSpace

final class World2AuthorityDiagnosticsTests: XCTestCase {
    func testUnpublishedWorld2SnapshotCannotReportHealthy() {
        let snapshot = DisplayDiagnostics.addingWorld2Status(to: DisplayStateSnapshot(),
                                                             authority: "not-published",
                                                             failure: nil)

        let anomalies = DisplayDiagnostics.analyze(snapshot)
        XCTAssertTrue(anomalies.contains { $0.code == "world2SnapshotNotPublished" }, "\(anomalies)")
        XCTAssertTrue(DisplayDiagnostics.report(snapshot).contains("2.x权威状态：not-published"))
    }

    func testWorld2FailureIsFatalAndPreservedVerbatim() {
        let failure = "2.x frame rejected: fixed scene step failed: outerBudgetExhausted"
        let snapshot = DisplayDiagnostics.addingWorld2Status(to: DisplayStateSnapshot(),
                                                             authority: "not-published",
                                                             failure: failure)

        let anomaly = DisplayDiagnostics.analyze(snapshot).first { $0.code == "world2Failure" }
        XCTAssertEqual(anomaly?.severity, .fatal)
        XCTAssertEqual(anomaly?.detail, "2.x后端失败：\(failure)")
        XCTAssertTrue(DisplayDiagnostics.report(snapshot).contains(failure))
    }

    func testStalledAuthorityIsFatalEvenWithoutFailureText() {
        let snapshot = DisplayDiagnostics.addingWorld2Status(to: DisplayStateSnapshot(),
                                                             authority: "stalled",
                                                             failure: nil)

        let anomaly = DisplayDiagnostics.analyze(snapshot).first { $0.code == "world2AuthorityStalled" }
        XCTAssertEqual(anomaly?.severity, .fatal)
        XCTAssertTrue(DisplayDiagnostics.report(snapshot).contains("2.x权威后端已停摆"))
    }

    func testPublishedAndNotRequestedStatesDoNotAddBackendAnomaly() {
        for authority in ["published", "not-requested"] {
            let snapshot = DisplayDiagnostics.addingWorld2Status(to: DisplayStateSnapshot(),
                                                                 authority: authority,
                                                                 failure: nil)
            let backendCodes = DisplayDiagnostics.analyze(snapshot).map(\.code).filter { $0.hasPrefix("world2") }
            XCTAssertTrue(backendCodes.isEmpty, "\(authority): \(backendCodes)")
        }
    }

    func testAddingWorld2StatusLeavesSourceSnapshotUnchanged() {
        let source = DisplayStateSnapshot()
        let enriched = DisplayDiagnostics.addingWorld2Status(to: source,
                                                              authority: "published",
                                                              failure: nil)

        XCTAssertNil(source.world2Authority)
        XCTAssertNil(source.world2Failure)
        XCTAssertEqual(enriched.world2Authority, "published")
        XCTAssertNil(enriched.world2Failure)
    }
}
