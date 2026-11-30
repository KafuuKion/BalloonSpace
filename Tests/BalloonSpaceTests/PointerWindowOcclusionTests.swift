import AppKit
import XCTest
import BalloonCore
@testable import BalloonSpace

private final class PointerFixtureState<Value> {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func use<Result>(_ body: (inout Value) -> Result) -> Result {
        lock.lock(); defer { lock.unlock() }
        return body(&value)
    }
}

final class PointerWindowOcclusionTests: XCTestCase {
    private let point = NSPoint(x: 700, y: 500)
    private let rect = NSRect(x: 600, y: 400, width: 200, height: 200)
    private func probes() -> [SurfaceProbe] {
        [BalloonLayer.behind, .normal, .front].map {
            SurfaceProbe(displayID: 1, layer: $0, screenFrame: NSRect(x: 0, y: 0, width: 1000, height: 900))
        }
    }
    private func sample(_ regions: [NSRect]) -> PointerWindowSnapshot {
        .sampled(at: 10, interval: 1.0 / 60, regions: regions)
    }
    private func flags(_ sample: PointerWindowSnapshot, layer: BalloonLayer = .behind,
                       held: Bool = false, windows: [WindowObstacle] = [], cursor: NSPoint? = nil) -> [Bool] {
        LayerManager.clickThroughFlags(surfaces: probes(), screenPoint: cursor ?? point,
            worldPoint: .zero, hitLayer: layer, windows: windows, capturesRegardlessOfHit: held,
            pointerWindows: sample, now: 10.1)
    }
    private func raw(_ id: Int, pid: Int = 22, layer: Int = 0, owner: String = "Fixture",
                     alpha: Double = 1, frame: CGRect) -> [String: Any] {
        [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid,
         kCGWindowOwnerName as String: owner, kCGWindowLayer as String: layer,
         kCGWindowAlpha as String: alpha, kCGWindowBounds as String: frame.dictionaryRepresentation]
    }
    private func tracker() -> WindowTracker {
        let tracker = WindowTracker(dockAXSampler: DockAXFrameSampler(trusted: { false }),
                                    minimizedSampler: MinimizedWindowSampler(trusted: { false }))
        tracker.captureHz = 1
        tracker.dockIdentityForTesting = { _ in false }
        tracker.screenProbes = { [ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: 0, width: 1000, height: 900))] }
        tracker.pointsToMeters = { BoardRect(x: Double($0.minX), y: Double($0.minY),
                                             width: Double($0.width), height: Double($0.height)) }
        tracker.displayRegions = { [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1000, height: 900))] }
        tracker.fullWindowIDsProviderForTesting = { [] }
        return tracker
    }

    func testFullPointWindowProtectsBehindWhenPhysicsTableIsFilteredOrInset() {
        XCTAssertEqual(flags(sample([rect])), [true, true, true])
        XCTAssertFalse(LayerManager.layerIsVisible(.behind, at: .zero, windows: [],
            screenPoint: point, pointerWindows: sample([rect]), now: 10.1))
        let border = NSPoint(x: 601, y: 500)
        XCTAssertFalse(LayerManager.layerIsVisible(.behind, at: .zero, windows: [],
            screenPoint: border, pointerWindows: sample([rect]), now: 10.1))
        XCTAssertEqual(flags(sample([rect]), layer: .normal), [true, false, true])
        XCTAssertEqual(flags(sample([rect]), layer: .front), [true, true, false])
        XCTAssertEqual(flags(sample([rect]), held: true), [true, false, false])
    }

    func testSuccessfulEmptyRawSampleOverridesStalePhysicalWindow() {
        let old = WindowObstacle(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        XCTAssertEqual(flags(sample([]), windows: [old]), [true, false, true])
    }

    func testUnavailableAndExpiredSamplesRejectNewPressAndReleaseIdleCapture() {
        for invalid in [PointerWindowSnapshot.unavailable(at: 10),
                        PointerWindowSnapshot(timestamp: 9, validUntil: 10, regions: [])] {
            XCTAssertFalse(LayerManager.newPressAllowed(surfaces: probes(), screenPoint: point,
                dockRegions: [], dockEdge: .bottom, pointerWindows: invalid, now: 10.1))
            for layer in [BalloonLayer.behind, .normal, .front] {
                XCTAssertEqual(flags(invalid, layer: layer), [true, true, true])
                XCTAssertEqual(flags(invalid, layer: layer, held: true), [true, false, false],
                    "admitted continuation/end must survive independently of new-press freshness")
            }
        }
    }

    func testRawPointExtractionIncludesSmallFullScreenFloatingButExcludesDockAndInvisible() {
        let rows = [raw(1, frame: CGRect(x: 600, y: 300, width: 200, height: 200)),
                    raw(2, frame: CGRect(x: 1, y: 2, width: 20, height: 10)),
                    raw(3, frame: CGRect(x: 0, y: 0, width: 1000, height: 900)),
                    raw(4, layer: 8, frame: CGRect(x: 5, y: 5, width: 30, height: 30)),
                    raw(6, alpha: 0, frame: CGRect(x: 1, y: 1, width: 100, height: 100)),
                    raw(7, layer: -1, frame: CGRect(x: 1, y: 1, width: 100, height: 100)),
                    raw(8, pid: 33, layer: 20, owner: "Dock", frame: CGRect(x: 0, y: 0, width: 1000, height: 900)),
                    raw(9, pid: 44, layer: 20, frame: CGRect(x: 0, y: 0, width: 1000, height: 900))]
        let result = WindowTracker.pointerWindowRegions(rows, ownPID: 99, mainScreenTop: 900, dockPIDs: [44])
        XCTAssertEqual(result.count, 4)
        XCTAssertEqual(result[0], rect)
        XCTAssertEqual(result[1], NSRect(x: 1, y: 888, width: 20, height: 10))
        XCTAssertEqual(result[2], NSRect(x: 0, y: 0, width: 1000, height: 900))
    }

    func testOwnSettingsWindowProtectsOnlyTheCoveredPartOfABehindBalloon() {
        let overlay = raw(1, pid: 99, layer: LayerManager.windowLevel(for: .normal).rawValue,
                          frame: CGRect(x: 0, y: 0, width: 1000, height: 900))
        let settings = raw(2, pid: 99, layer: NSWindow.Level.normal.rawValue,
                           frame: CGRect(x: 600, y: 300, width: 200, height: 200))
        let regions = WindowTracker.pointerWindowRegions([overlay, settings], ownPID: 99,
                                                         mainScreenTop: 900, dockPIDs: [])
        XCTAssertEqual(regions, [rect])
        XCTAssertEqual(flags(sample(regions)), [true, true, true])
        XCTAssertEqual(flags(sample(regions), cursor: NSPoint(x: 599, y: 500)), [true, false, true])
    }

    func testRealTrackerPublishesRawBeforeFilteredPhysicsCallback() {
        let tracker = tracker(), rawPublished = expectation(description: "raw unfiltered"), physicsPublished = expectation(description: "filtered physics")
        let exited = expectation(description: "worker exited")
        tracker.onSessionExitForTesting = { _ in exited.fulfill() }
        tracker.filter.normalWindows = false
        tracker.boundsInsetPoints = 80
        tracker.rawWindowsProviderForTesting = { [self.raw(1, frame: CGRect(x: 600, y: 300, width: 200, height: 200))] }
        let observed = PointerFixtureState(false)
        tracker.onPointerWindowsUpdate = { value in
            guard let regions = value.regions else { return }
            XCTAssertEqual(regions, [self.rect]); observed.use { $0 = true }; rawPublished.fulfill()
        }
        tracker.onUpdate = { value, _ in
            XCTAssertTrue(observed.use { $0 }); XCTAssertEqual(value.windows.count, 0); physicsPublished.fulfill()
        }
        tracker.start(mode: .polling)
        wait(for: [rawPublished, physicsPublished], timeout: 2)
        tracker.stop(); wait(for: [exited], timeout: 2)
    }

    func testRealTrackerFailedQueryAndStopPublishUnavailableInsteadOfEmpty() {
        let tracker = tracker(), valid = expectation(description: "valid"), failed = expectation(description: "query failure"), stopped = expectation(description: "stop"), exited = expectation(description: "worker exited")
        let phase = PointerFixtureState(0)
        tracker.onSessionExitForTesting = { _ in exited.fulfill() }
        tracker.rawWindowsProviderForTesting = {
            phase.use { $0 == 0 } ? [self.raw(1, frame: CGRect(x: 600, y: 300, width: 200, height: 200))] : nil
        }
        tracker.onPointerWindowsUpdate = { value in
            if value.regions != nil { phase.use { $0 = 1 }; valid.fulfill() }
            else { phase.use { state in
                if state == 1 { state = 2; failed.fulfill() }
                else if state == 3 { state = 4; stopped.fulfill() }
            } }
        }
        tracker.start(mode: .polling); wait(for: [valid], timeout: 2)
        tracker.requestRefreshForTesting(); wait(for: [failed], timeout: 2)
        phase.use { $0 = 3 }; tracker.stop(); wait(for: [stopped, exited], timeout: 2)
    }

    func testCancelledOldRawQueryCannotPublishIntoRestartedTracker() {
        let tracker = tracker(), entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let latest = expectation(description: "replacement raw sample"), exited = expectation(description: "both workers exited")
        exited.expectedFulfillmentCount = 2
        let calls = PointerFixtureState(0)
        tracker.onSessionExitForTesting = { _ in exited.fulfill() }
        tracker.rawWindowsProviderForTesting = {
            let n = calls.use { $0 += 1; return $0 }
            if n == 1 { entered.signal(); XCTAssertEqual(release.wait(timeout: .now() + 3), .success) }
            return [self.raw(n, frame: CGRect(x: n == 1 ? 10 : 600, y: 300, width: 200, height: 200))]
        }
        tracker.onPointerWindowsUpdate = { value in
            guard let regions = value.regions else { return }
            XCTAssertEqual(regions, [self.rect]); latest.fulfill()
        }
        tracker.start(mode: .polling)
        XCTAssertEqual(entered.wait(timeout: .now() + 1), .success)
        tracker.stop(); tracker.start(mode: .polling); release.signal()
        wait(for: [latest], timeout: 2); tracker.stop(); wait(for: [exited], timeout: 2)
    }

    func testSamplingLeaseExpiresWithoutRenderOrAnotherTrackerCallback() {
        let expired = expectation(description: "capture released independently")
        let state = PointerWindowOcclusion { expired.fulfill() }
        XCTAssertTrue(state.update(.sampled(at: ProcessInfo.processInfo.systemUptime, interval: 1.0 / 60, regions: [])))
        wait(for: [expired], timeout: 2)
        XCTAssertFalse(state.snapshot.isCurrent())
    }

    func testOldQueuedSampleCannotUndoInvalidationOrNewerLease() {
        var released = 0
        let state = PointerWindowOcclusion { released += 1 }
        let now = ProcessInfo.processInfo.systemUptime
        XCTAssertTrue(state.update(.unavailable(at: now)))
        XCTAssertFalse(state.update(.sampled(at: now - 1, interval: 1, regions: [])))
        XCTAssertNil(state.snapshot.regions); XCTAssertEqual(released, 1)
        XCTAssertTrue(state.update(.sampled(at: ProcessInfo.processInfo.systemUptime, interval: 1, regions: [])))
        XCTAssertTrue(state.snapshot.isCurrent())
    }

    func testBehindRopeHitUsesRawPointVisibilityWithNoPhysicalWindows() {
        let id = BalloonID()
        let center = SIMD2<Float>(300, 500)
        let balloon = BalloonSnapshot(id: id, shape: .round, color: .ice, layer: .behind,
            vertices: [center + SIMD2(-5,-5), center + SIMD2(5,-5), center + SIMD2(5,5), center + SIMD2(-5,5)],
            loopSizes: [4], lambdaPerVertex: [1,1,1,1], regionShape: [0],
            nozzle: NozzleSnapshot(base: center, axis: SIMD2(0,-1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false, isAutoInflating: false,
            pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1, dominantSpecies: .air, centroid: center)
        let rope = ConnectionSnapshot(kind: .rubberBandWindow, balloonA: id, balloonB: nil, windowID: 1,
            endpointA: center, endpointB: SIMD2(900,500), isActive: true, id: 1)
        let world = WorldSnapshot(tick: 0, simTime: 0, balloons: [balloon], connections: [rope], sharedNozzleNodes: [],
            isPaused: true, effectiveTimeScale: 1, stepDuration: 0)
        func hit(_ raw: PointerWindowSnapshot) -> ConnectionSnapshot? {
            LayerManager.visibleConnectionHit(snapshot: world, surfaces: probes(), screenPoint: point,
                worldPoint: Vector2(x: 700, y: 500), pointsToMeters: 1, windows: [], pointerWindows: raw, now: 10.1)
        }
        XCTAssertNotNil(hit(sample([])))
        XCTAssertNil(hit(sample([rect])))
    }
}
