import Testing
import Foundation
@testable import BalloonCore

/// 帧末窗口接触搬运上限与「退避不把球突然弹开」的守门。决策181 的单帧位移上限（FrameDisplacementCap）
/// 2026-11-29 已从产品 PhysicsWorld 删去（产品数值端点路线一律跳过它），它的 6 条用例一并删除。
///
/// 2026-12-05 (known-issue review, docs/reviews/known-issues-20261205.md): the contact-transport clamp
/// (`clampContactTransport`, 需求方2026-09-18 第10条) is skipped for the App's World by design — owned
/// production bodies keep their shared-contact result ("Preserve the actual shared-contact result, not a
/// centroid budget"), and `maxContactTransportPerFrame` now bounds only the automatic window-recovery
/// component (`numericalWindowRecoveryBudget`). The user-visible defect item 10 named (a window sample
/// applied as one burst of transport) is handled in the App by `WindowFrameInterpolator` (缺陷B, applied to
/// live window samples in R141OwnedAppRuntime's physics step), guarded by WindowFrameInterpolationTests.
/// So these were retired:
/// - testWindowBurstTransportTeleportsWhenCapIsOff / testWindowBurstTransportIsCapped /
///   testContactTransportCapIsAdjustable: they fed a 2 Hz window jump straight into a reference World (which
///   rejects it, unsupported_moving_window) to exercise the clamp. On the App's World the same raw input moves
///   the balloon 76 mm in a contact frame with the setting at 40 mm or off (no clamp runs, 0 records); the App
///   never feeds that raw jump.
/// - testCapNeverFallsBelowTheWindowsOwnTravel: it guarded that the clamp keeps decision 172's sweep contract;
///   with no clamp on the App's World the contract is WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse.
/// - testContactTransportDoesNotReachIntoDecision181Scope: it needed the retreat onset to teleport more than
///   40 mm with decision 181 off. That pop came from retreating only after being crushed to an area deficit of
///   0.53 to 0.71; under the 2026-10-30 rule "被覆盖就直接触发退避" every band balloon retreats on the first
///   covered frame, so the pop is gone. Its R15 requirement (退避恢复不把球突然弹开) is
///   `testBandRetreatDoesNotPopTheBalloons` below, on the App's World.
///
/// 横带场景取自 `scripts/dev/band_main.swift` 的横带几何：屏幕中间一条横带被窗口铺满、上下各留一条比气球窄的白边。
@Suite final class FrameDisplacementCapTests {
    /// 13.6英寸1:8等效区域，与`CoveredScreenTests`、`band_main.swift`同口径。
    private let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)

    /// 中间横带的窗口组（`band`为横带占屏高的比例，横向铺`cols`个）。
    private func bandWindows(band: Double, cols: Int = 3) -> [WindowObstacle] {
        let h = board.height * band
        let y = board.minY + (board.height - h) / 2
        let w = board.width / Double(cols)
        return (0..<cols).map { c in
            WindowObstacle(id: 700 + c,
                           frame: BoardRect(x: board.minX + Double(c) * w, y: y, width: w, height: h),
                           previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
        }
    }

    /// R15「退避恢复不把球突然弹开」: six rounds settle where the App's placement puts them, then a band of
    /// windows covers 95 % of the screen height. Every balloon must leave the normal layer, and in the 15
    /// frames from each one's retreat the largest single-frame centroid move stays within 40 mm (the bound
    /// decision 181 used for this pop; before the direct-retreat rule the crushed balloons popped 96 to 123 mm).
    @Test func testBandRetreatDoesNotPopTheBalloons() throws {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 10
        let p = try ProductionWorld(settings, seed: 20260917, display: DisplayRegion(id: 1, frame: board))
        let empty = p.obstacles()
        try p.step(p.appBirths(.round, count: 6, obstacles: empty), empty)
        var guardCount = 0
        while p.world.balloonCount < 6 && guardCount < 30 { try p.step([], empty); guardCount += 1 }
        try #require(p.world.balloonCount == 6, "the six rounds were not born")
        // 先在没有窗口的屏幕上落定，再把横带压上来：需求方的实机情形是「窗口后来铺满」
        for _ in 0..<120 { try p.step([], empty) }
        let covered = p.obstacles(bandWindows(band: 0.95), timestamp: 1)
        var previous: [BalloonID: Vector2] = [:]
        for id in p.world.allIDs { previous[id] = try p.body(id).centroid }
        var onset: [BalloonID: Int] = [:]
        var peak = 0.0
        for f in 0..<240 {
            let snap = try p.step([], covered)
            for b in snap.balloons {
                let c = try p.body(b.id).centroid
                let d = previous[b.id].map { $0.distance(to: c) } ?? 0
                previous[b.id] = c
                if b.layer != .normal, onset[b.id] == nil { onset[b.id] = f }
                if let o = onset[b.id], f >= o, f <= o + 15 { peak = Swift.max(peak, d) }
            }
        }
        print("[band] onsets \(onset.values.sorted()) peak after onset \(peak * 1000) mm")
        #expect(onset.count == 6, "only \(onset.count) of 6 balloons left the normal layer under the band")
        #expect(peak <= 0.040, "retreat popped a balloon \(peak * 1000) mm in one frame")
    }

    /// 屏幕边墙不算：落地弹跳那种`windowID == nil`的接触是合法刚体运动，
    /// 决策147 明确说过不该被夹（实测落地弹跳12.4 mm/帧，本来也够不着闸，这条钉的是**口径**）。
    @Test func testScreenWallContactsAreNotClamped() throws {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 4
        settings.maxContactTransportPerFrame = 0.0005   // 夹到几乎必响，若边墙算数这里一定会响
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260918))
        let display = DisplayRegion(id: 1, frame: board)
        let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        _ = try world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        while world.balloonCount < 1 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        for _ in 0..<600 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        #expect(world.frameDisplacementClampCount == 0, "没有窗口的屏幕上不该有任何一帧被接触搬运闸夹住")
    }
}
