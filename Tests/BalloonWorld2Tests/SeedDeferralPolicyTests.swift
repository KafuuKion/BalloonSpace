import XCTest
import BalloonCore
@testable import BalloonWorld2

final class SeedDeferralPolicyTests: XCTestCase {
    private func row(_ index: Int, body: Int, external: Int, weight: Double?) -> WorldSeedCertificateRow {
        WorldSeedCertificateRow(rowIndex: index, weight: weight,
                                constraint: event(body: body, external: external))
    }

    private func event(body: Int, external: Int) -> WorldSeedConstraint {
        WorldSeedConstraint(point: 0, edge0: 1, edge1: 2, pointOwner: body,
                            edgeOwner: -1 - external, edgeParameter: 0.5,
                            normal: Vec2(x: 1, y: 0), eventFraction: 0.5)
    }

    private func select(_ certificate: WorldSeedInfeasibilityCertificate?,
                        event: WorldSeedConstraint? = nil, settings: PhysicsSettings = PhysicsSettings(),
                        reason: WorldStopReason = .seedInfeasible,
                        bodyIDs: [BalloonID] = [50, 10], windowIDs: [Int] = [8, 3],
                        firstWindowExternal: Int = 0) -> World2SeedDeferralPolicy.Selection? {
        var settings = settings
        settings.maxSqueezeSlider = 100
        settings.retreatBehindEnabled = false
        settings.retreatFrontEnabled = false
        return World2SeedDeferralPolicy.select(reason: reason, certificate: certificate,
                                               failingEvent: event, settings: settings,
                                               bodyIDs: bodyIDs, windowIDs: windowIDs,
                                               firstWindowExternal: firstWindowExternal)
    }

    func testSumsWindowRowsAndIgnoresLastBodyEvent() {
        var bodyEvent = event(body: 0, external: 0)
        bodyEvent.edgeOwner = 1
        let certificate = WorldSeedInfeasibilityCertificate(kind: .nnls, rows: [
            row(2, body: 0, external: 0, weight: 0.4),
            row(0, body: 0, external: 0, weight: 0.3),
            row(1, body: 1, external: 1, weight: 0.6),
            WorldSeedCertificateRow(rowIndex: 3, weight: 1.5, constraint: bodyEvent)
        ])
        let selected = select(certificate, event: bodyEvent)
        XCTAssertEqual(selected?.bodyID, 50)
        XCTAssertEqual(selected?.windowID, 8)
        XCTAssertEqual(selected?.source, .certificate)
    }

    func testStableIDsBreakBodyThenWindowTies() {
        let bodyTie = WorldSeedInfeasibilityCertificate(kind: .nnls, rows: [
            row(0, body: 0, external: 0, weight: 0.5), row(1, body: 1, external: 1, weight: 0.5)
        ])
        XCTAssertEqual(select(bodyTie)?.bodyID, 10)

        let windowTie = WorldSeedInfeasibilityCertificate(kind: .nnls, rows: [
            row(0, body: 0, external: 0, weight: 0.5), row(1, body: 0, external: 1, weight: 0.5)
        ])
        XCTAssertEqual(select(windowTie)?.windowID, 3)
    }

    func testOnlyExactSettingAndSeedFailureAllowSuggestion() {
        let certificate = WorldSeedInfeasibilityCertificate(kind: .nnls, rows: [row(0, body: 0, external: 0, weight: 1)])
        var settings = PhysicsSettings()
        settings.maxSqueezeSlider = 99
        settings.retreatBehindEnabled = false
        settings.retreatFrontEnabled = false
        XCTAssertNil(World2SeedDeferralPolicy.select(reason: .seedInfeasible, certificate: certificate,
                                                     failingEvent: nil, settings: settings,
                                                     bodyIDs: [50], windowIDs: [8], firstWindowExternal: 0))
        settings.maxSqueezeSlider = 100
        settings.retreatBehindEnabled = true
        XCTAssertNil(World2SeedDeferralPolicy.select(reason: .seedInfeasible, certificate: certificate,
                                                     failingEvent: nil, settings: settings,
                                                     bodyIDs: [50], windowIDs: [8], firstWindowExternal: 0))
        settings.retreatBehindEnabled = false
        settings.retreatFrontEnabled = true
        XCTAssertNil(World2SeedDeferralPolicy.select(reason: .seedInfeasible, certificate: certificate,
                                                     failingEvent: nil, settings: settings,
                                                     bodyIDs: [50], windowIDs: [8], firstWindowExternal: 0))
        XCTAssertNil(select(certificate, reason: .seedSolverFailed))
    }

    func testZeroNormAndMissingCertificateUseLastWindowEventOnly() {
        let zeroNorm = WorldSeedInfeasibilityCertificate(kind: .zeroNorm,
                                                          rows: [row(0, body: 0, external: 0, weight: nil)])
        let lastWindow = event(body: 1, external: 1)
        XCTAssertEqual(select(zeroNorm, event: lastWindow)?.source, .lastEvent)
        XCTAssertEqual(select(nil, event: lastWindow)?.windowID, 3)

        var lastBody = lastWindow
        lastBody.edgeOwner = 0
        XCTAssertNil(select(nil, event: lastBody))
        XCTAssertNil(select(nil, event: event(body: 0, external: 0), firstWindowExternal: 1),
                     "an obstacle outside the window range cannot be deferred as a window")
    }

    func testNNLSWithoutWindowSupportDoesNotFallbackToLastEvent() {
        var bodyEvent = event(body: 0, external: 0)
        bodyEvent.edgeOwner = 1
        let bodyOnly = WorldSeedInfeasibilityCertificate(kind: .nnls,
                                                         rows: [WorldSeedCertificateRow(rowIndex: 0, weight: 1,
                                                                                        constraint: bodyEvent)])
        XCTAssertNil(select(bodyOnly, event: event(body: 0, external: 0)))
        let outsideWindow = WorldSeedInfeasibilityCertificate(kind: .nnls,
                                                               rows: [row(0, body: 0, external: 0, weight: 1)])
        XCTAssertNil(select(outsideWindow, event: event(body: 0, external: 1),
                            firstWindowExternal: 1))
    }

    func testFrozenScreenWallConstraintCannotMasqueradeAsWindow() {
        // Screen half-plane owners are Int.min; real window owners are -1 - externalIndex.
        var wall = event(body: 0, external: 0)
        wall.edgeOwner = Int.min
        var frozen = WorldFrozenSegment(time: 0, h: 1.0 / 1920.0,
                                        positions: [], velocities: [], inverseMasses: [],
                                        inertialTarget: [], initialIterate: [], fills: [], grabs: [])
        frozen.reason = .seedInfeasible
        frozen.failingEvent = wall
        frozen.seedCertificate = WorldSeedInfeasibilityCertificate(
            kind: .nnls, rows: [WorldSeedCertificateRow(rowIndex: 0, weight: 1, constraint: wall)]
        )
        XCTAssertNil(select(frozen.seedCertificate, event: frozen.failingEvent))
        frozen.seedCertificate = nil
        XCTAssertNil(select(frozen.seedCertificate, event: frozen.failingEvent),
                     "the missing-certificate fallback must also reject the screen wall")
    }
}
