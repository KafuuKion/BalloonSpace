import Testing
@testable import BalloonCore

/// C40的自由缝返回门：只扩展挤压和压扁的窗口释放判据；默认 `freeSpanReleaseFactor` 保持 0。
@Suite(.serialized) struct FreeGapReleaseBackportTests {
    private let box = BoardRect(x: 0, y: 0, width: 0.30, height: 0.30)

    private func withFreeSpanFactor(_ factor: Double, _ body: () throws -> Void) rethrows {
        let saved = RetreatStateMachine.freeSpanReleaseFactor
        RetreatStateMachine.freeSpanReleaseFactor = factor
        defer { RetreatStateMachine.freeSpanReleaseFactor = saved }
        try body()
    }

    private func machine(blockers: Set<Int> = [1, 2], crowded: Bool = false,
                         covered: Bool = false, crushed: Bool = false,
                         spawnedBehind: Bool = false, manualOnce: Bool = false) -> RetreatStateMachine {
        var result = RetreatStateMachine()
        result.forceRetreat(blockers: blockers, crowded: crowded, covered: covered,
                            crushed: crushed, spawnedBehind: spawnedBehind,
                            manualOnce: manualOnce, speedLimitSeconds: 0)
        result.tickRetreated(1)
        return result
    }

    /// 两扇竖窗围出安全区内一条实际空隙，且分别由同一bundle的不同窗口构成。
    private func windows(gapWidth: Double, ids: (Int, Int) = (1, 2)) -> [WindowObstacle] {
        let zone = box.expanded(by: RetreatStateMachine.safetyMargin)
        let paneWidth = (zone.width - gapWidth) / 2
        return [
            WindowObstacle(id: ids.0,
                           frame: BoardRect(x: zone.minX, y: zone.minY,
                                            width: paneWidth, height: zone.height),
                           layer: .normal),
            WindowObstacle(id: ids.1,
                           frame: BoardRect(x: zone.minX + paneWidth + gapWidth, y: zone.minY,
                                            width: paneWidth, height: zone.height),
                           layer: .normal),
        ]
    }

    @Test func defaultFreeSpanReleaseFactorStaysZero() {
        #expect(RetreatStateMachine.freeSpanReleaseFactor == 0)
    }

    @Test func narrowRealGapBlocksSqueezeAndWiderGapAllowsRelease() {
        withFreeSpanFactor(1) {
            let narrow = windows(gapWidth: box.width * 0.5)
            var held = machine()
            let heldReleased = held.observeRetreated(windows: narrow, boundingBox: box, maxOverlap: 1.0)
            #expect(!heldReleased, "0.5倍球宽的实际空隙不能通过自由缝门")
            #expect(held.isRetreated)

            let wide = windows(gapWidth: box.width * 1.1)
            var released = machine()
            let wideReleased = released.observeRetreated(windows: wide, boundingBox: box)
            #expect(wideReleased, "1.1倍球宽的实际空隙应允许按挤压旧合同返回")
            #expect(!released.isRetreated)
        }
    }

    @Test func onlyRecordedSqueezeBlockersConstrainTheGap() {
        withFreeSpanFactor(1) {
            let narrowGapBelongsToOtherWindows = windows(gapWidth: box.width * 0.5, ids: (20, 30))
            var released = machine(blockers: [10])
            let didRelease = released.observeRetreated(windows: narrowGapBelongsToOtherWindows,
                                                       boundingBox: box)
            #expect(didRelease, "不在blockerIDs里的窗口不能把挤压退避的返回缝隙封住")
        }
    }

    @Test func sameNarrowGapUsesReleaseGateOnlyForSqueezeAndCrush() {
        withFreeSpanFactor(1) {
            let narrow = windows(gapWidth: box.width * 0.5)

            var squeeze = machine()
            let squeezeReleased = squeeze.observeRetreated(windows: narrow, boundingBox: box, maxOverlap: 1.0)
            #expect(!squeezeReleased)

            var crush = machine(crushed: true)
            let crushReleased = crush.observeCrushRelease(windows: narrow, boundingBox: box, maxOverlap: 1.0)
            #expect(!crushReleased, "压扁与挤压共用releaseBlocked")

            var covered = machine(covered: true)
            let coveredReleased = covered.observeCoverageRelease(coverage: 0.1, threshold: 0.5, hysteresis: 0.1)
            #expect(coveredReleased, "遮盖仍按自身coverage门限返回")

            var crowded = machine(crowded: true)
            let crowdedReleased = crowded.observeCrowdRelease(stillCrowded: false)
            #expect(crowdedReleased, "拥挤仍按拥挤解除返回")

            var manual = machine(blockers: [], manualOnce: true)
            let manualReleased = manual.observeManualMoveRelease(windows: narrow, boundingBox: box, maxOverlap: 1.0)
            #expect(manualReleased, "单次移动仍按旧重叠比合同返回")

            var spawnedBehind = machine(blockers: [], spawnedBehind: true)
            let spawnedReleased = spawnedBehind.observeSpawnBehindRelease(windows: narrow,
                                                                          boundingBox: box, maxOverlap: 1.0)
            #expect(spawnedReleased, "后层出生仍按旧重叠比合同返回")
        }
    }

    @Test func freeGapDoesNotHoldCompressedBalloonAfterAllWindowsLeave() {
        withFreeSpanFactor(1) {
            let restBox = BoardRect(x: box.minX - 0.05, y: box.minY - 0.05,
                                    width: 0.40, height: box.height + 0.10)
            #expect(!RetreatStateMachine.restShapeReleaseEnabled)
            var released = machine()
            let didRelease = released.observeRetreated(windows: [], boundingBox: box, restBox: restBox)
            #expect(didRelease, "窗口全离开后，压缩包围盒不能制造假的窄缝")
            #expect(!released.isRetreated)
        }
    }

    @Test func freeGapThresholdUsesRestWidthAndCurrentVerticalBand() {
        withFreeSpanFactor(1) {
            let restBox = BoardRect(x: -0.05, y: -0.05, width: 0.40, height: 0.40)
            let gap = 0.35 // Fits the current 0.30m box but not the free 0.40m balloon.
            let windows = [
                WindowObstacle(id: 1, frame: .init(x: -1, y: -1, width: 1.15 - gap / 2, height: 2)),
                WindowObstacle(id: 2, frame: .init(x: 0.15 + gap / 2, y: -1, width: 1, height: 2))
            ]
            var held = machine()
            let didRelease = held.observeRetreated(windows: windows, boundingBox: box, restBox: restBox,
                                                   maxOverlap: 1.0)
            #expect(!didRelease)
            #expect(held.isRetreated)
        }
    }
}
