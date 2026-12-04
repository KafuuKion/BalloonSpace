import Testing
import Foundation
@testable import BalloonCore

/// 「退避与返回来回跳、观感接近闪动」那一条的回归防护（需求方1.1.0 实机第4条，2026-09-18 夜）。
///
/// 1.1.0 的四条返回判据全是**无记忆的几何比较**，换层频率没有任何上界：几何量一旦在门限两侧抖，
/// 换层就跟着抖，而**换层本身就是一种闪烁**（决策164 的注释里记过一次 600 帧 301 次，
/// 即每秒 30 次）。本轮加的是一道纯时间闸 `RetreatStateMachine.minRetreatDwellSeconds`：
/// 刚退避完的这段时间里，几何说可以回也不回。
///
/// 三件事分开钉：(一) 闸真的拦得住；(二) 时间一到就放行、不改任何一条判据的几何口径；
/// (三) 不该被它管的那两条（「后层出生／存档恢复」与「仅移动一次」）确实不受影响——
/// 前者 `RetreatRestoreTests` 钉着「1 到 12 帧就回来」，后者与菜单置灰同源（决策213），
/// 两条都不能被这道闸改掉。
///
/// 另外钉住「自由缝宽」那条纯函数（`freeSpanWidth`）：它是第5条（钻缝）留下的旗子，
/// 默认关，但函数本身必须算对，否则将来打开时没人知道它错在哪。
@Suite final class RetreatFlickerHysteresisTests {

    private let box = BoardRect(x: 0, y: 0, width: 0.3, height: 0.3)

    /// 完全让开的窗口表（几何上「可以回去了」）。
    private func clearWindows() -> [WindowObstacle] { [] }

    private func retreated(crushed: Bool = false) -> RetreatStateMachine {
        var m = RetreatStateMachine()
        m.forceRetreat(blockers: [1], crowded: false, crushed: crushed, speedLimitSeconds: 0)
        return m
    }

    // MARK: - 一、闸拦得住

    @Test func testSqueezeReleaseWaitsOutTheMinimumDwell() {
        let saved = RetreatStateMachine.minRetreatDwellSeconds
        RetreatStateMachine.minRetreatDwellSeconds = 0.35
        defer { RetreatStateMachine.minRetreatDwellSeconds = saved }

        var m = retreated()
        // 窗口已经完全让开，1.1.0 会在这一帧就放行
        do { let observed = m.observeRetreated(windows: clearWindows(), boundingBox: box); #expect(!observed, "刚退避的这一帧不许回去，哪怕窗口已经全让开") }
        #expect(m.isRetreated)

        // 走到 0.3333 s 仍然不许
        for _ in 0..<20 { m.tickRetreated(1.0 / 60.0) }
        do { let observed = m.observeRetreated(windows: clearWindows(), boundingBox: box); #expect(!observed) }
        #expect(m.isRetreated)

        // 满 0.35 s 就放行
        m.tickRetreated(1.0 / 60.0)
        do { let observed = m.observeRetreated(windows: clearWindows(), boundingBox: box); #expect(observed, "停留时间一满，几何说可以回就该回") }
        #expect(!m.isRetreated)
    }

    /// 「压扁」那条走同一道闸（它与「挤压」是同一类：世界判出来的退避）。
    @Test func testCrushReleaseWaitsOutTheSameDwell() {
        let saved = RetreatStateMachine.minRetreatDwellSeconds
        RetreatStateMachine.minRetreatDwellSeconds = 0.35
        defer { RetreatStateMachine.minRetreatDwellSeconds = saved }

        var m = retreated(crushed: true)
        do { let observed = m.observeCrushRelease(windows: clearWindows(), boundingBox: box); #expect(!observed) }
        m.tickRetreated(0.36)
        do { let observed = m.observeCrushRelease(windows: clearWindows(), boundingBox: box); #expect(observed) }
    }

    /// 「遮盖」那条同样走这道闸（它自己的回滞是**空间**上的，与时间这道不重叠）。
    @Test func testCoverageReleaseWaitsOutTheSameDwell() {
        let saved = RetreatStateMachine.minRetreatDwellSeconds
        RetreatStateMachine.minRetreatDwellSeconds = 0.35
        defer { RetreatStateMachine.minRetreatDwellSeconds = saved }

        var m = RetreatStateMachine()
        m.forceRetreat(blockers: [], crowded: false, covered: true, speedLimitSeconds: 0)
        do { let observed = !m.observeCoverageRelease(coverage: 0, threshold: 0.9, hysteresis: 0.15); #expect(observed) }
        m.tickRetreated(0.36)
        do { let observed = m.observeCoverageRelease(coverage: 0, threshold: 0.9, hysteresis: 0.15); #expect(observed) }
    }

    /// 闸关掉（0）时逐位等于 1.1.0：同一帧就放行。
    @Test func testZeroDwellReproducesTheOldBehaviourExactly() {
        let saved = RetreatStateMachine.minRetreatDwellSeconds
        RetreatStateMachine.minRetreatDwellSeconds = 0
        defer { RetreatStateMachine.minRetreatDwellSeconds = saved }

        var m = retreated()
        do { let observed = m.observeRetreated(windows: clearWindows(), boundingBox: box); #expect(observed) }
    }

    // MARK: - 二、换层频率的上界

    /// 这道闸的意义是**上界**：无论几何怎么摆，一秒之内换不了几次。
    /// 用一条「窗口在门限两侧每帧来回抖」的最坏输入直接量：1.1.0 会每两帧就放行一次。
    @Test func testDwellBoundsTheLayerFlipRateUnderWorstCaseGeometry() {
        let zone = box.expanded(by: RetreatStateMachine.safetyMargin)
        func window(ratio: Double) -> WindowObstacle {
            WindowObstacle(id: 1,
                           frame: BoardRect(x: zone.minX, y: zone.minY,
                                            width: zone.width, height: zone.height * ratio),
                           velocity: .zero, layer: .normal, cornerRadius: 0)
        }
        // 奇数帧「松开了」（0.20）、偶数帧「还压着」（0.40），门限0.30 正在中间
        func flips(dwell: Double) -> Int {
            let saved = RetreatStateMachine.minRetreatDwellSeconds
            RetreatStateMachine.minRetreatDwellSeconds = dwell
            defer { RetreatStateMachine.minRetreatDwellSeconds = saved }
            var m = retreated()
            var count = 0
            for k in 0..<600 {                                   // 10 s
                m.tickRetreated(1.0 / 60.0)
                if m.observeRetreated(windows: [window(ratio: k % 2 == 0 ? 0.40 : 0.20)], boundingBox: box) {
                    count += 1
                    m.forceRetreat(blockers: [1], crowded: false, speedLimitSeconds: 0)
                }
            }
            return count
        }
        let before = flips(dwell: 0)
        let after = flips(dwell: 0.35)
        #expect(before > 200, "改前：每两帧就换一次层，10 s 里几百次（这就是闪动）")
        #expect(after <= 30, "改后：10 s 里最多 10/0.35 ≈ 28 次")
        #expect(after > 0, "但不能一次都不回——那是1.0.0 那条「退避后不回来」")
    }

    // MARK: - 三、不该被它管的两条

    /// 「后层出生／存档恢复」不受这道闸管：`RetreatRestoreTests` 钉着它要在 1 到 12 帧里回来。
    @Test func testSpawnBehindReleaseIgnoresTheDwell() {
        let saved = RetreatStateMachine.minRetreatDwellSeconds
        RetreatStateMachine.minRetreatDwellSeconds = 5.0          // 故意调得很大
        defer { RetreatStateMachine.minRetreatDwellSeconds = saved }

        var m = RetreatStateMachine()
        m.forceRetreat(blockers: [], crowded: false, spawnedBehind: true, speedLimitSeconds: 0)
        do { let observed = m.observeSpawnBehindRelease(windows: clearWindows(), boundingBox: box); #expect(observed, "存档恢复的球要尽快回来，不该被滞回拦住") }
    }

    /// 「仅移动一次」同样不受管：它与菜单置灰同源（决策213），加闸就会出现
    /// 「置灰说留不住、实际留住了 0.35 s」这种两头对不上的局面。
    @Test func testManualOnceReleaseIgnoresTheDwell() {
        let saved = RetreatStateMachine.minRetreatDwellSeconds
        RetreatStateMachine.minRetreatDwellSeconds = 5.0
        defer { RetreatStateMachine.minRetreatDwellSeconds = saved }

        var m = RetreatStateMachine()
        m.forceRetreat(blockers: [], crowded: false, manualOnce: true, speedLimitSeconds: 0)
        do { let observed = m.observeManualMoveRelease(windows: clearWindows(), boundingBox: box); #expect(observed) }
        // 与菜单那条纯函数同源：两边对同一份输入必须给同一个答案
        #expect(!(RetreatStateMachine.canHoldManualMove(windows: clearWindows(), boundingBox: box,
                                                            maxOverlap: PhysicsWorld.crushReleaseMaxOverlap)))
    }

    // MARK: - 四、自由缝宽（第5条留下的旗子，默认关）

    @Test func testFreeSpanWidthMeasuresTheWidestClearRun() {
        let zone = BoardRect(x: 0, y: 0, width: 1.0, height: 0.3)
        func wall(_ x: Double, _ w: Double, height: Double = 0.3) -> WindowObstacle {
            WindowObstacle(id: 1, frame: BoardRect(x: x, y: 0, width: w, height: height),
                           velocity: .zero, layer: .normal, cornerRadius: 0)
        }
        // 没有窗口：整条横带都是空的
        #expect(abs(RetreatStateMachine.freeSpanWidth(windows: [], zone: zone, include: { _ in true }) - 1.0) <= 1e-9)
        // 左右各一堵，中间留 0.2：最宽的一条空处就是那 0.2
        #expect(abs((RetreatStateMachine.freeSpanWidth(windows: [wall(0, 0.4), wall(0.6, 0.4)],
                                                         zone: zone, include: { _ in true })) - 0.2) <= 1e-9)
        // 两堵重叠：合并之后右边那条 0.5 才是最宽的
        #expect(abs((RetreatStateMachine.freeSpanWidth(windows: [wall(0, 0.5), wall(0.3, 0.2)],
                                                         zone: zone, include: { _ in true })) - 0.5) <= 1e-9)
        // 竖向只擦到一点点的窗口不算挡路（`freeSpanMinVerticalOverlap` 默认 0.50）
        #expect(abs((RetreatStateMachine.freeSpanWidth(windows: [wall(0.4, 0.2, height: 0.10)],
                                                         zone: zone, include: { _ in true })) - 1.0) <= 1e-9, "只压住三分之一高度的窗口不该把整条横带否掉（决策194 那一族几何走的就是这一支）")
    }

    /// 旗子打开时，一条比球窄的缝确实拦住返回；关掉（默认）时逐位等于 1.1.0。
    @Test func testFreeSpanGateBlocksAGapNarrowerThanTheBalloon() {
        let zone = box.expanded(by: RetreatStateMachine.safetyMargin)
        // 两扇竖向铺满安全区的窗口，中间留 0.5 倍球宽的缝
        let gap = box.width * 0.5
        let leftW = (zone.width - gap) / 2
        let windows = [
            WindowObstacle(id: 1, frame: BoardRect(x: zone.minX, y: zone.minY, width: leftW, height: zone.height),
                           velocity: .zero, layer: .normal, cornerRadius: 0),
            WindowObstacle(id: 1, frame: BoardRect(x: zone.minX + leftW + gap, y: zone.minY,
                                                   width: leftW, height: zone.height),
                           velocity: .zero, layer: .normal, cornerRadius: 0)
        ]
        let savedDwell = RetreatStateMachine.minRetreatDwellSeconds
        let savedSpan = RetreatStateMachine.freeSpanReleaseFactor
        RetreatStateMachine.minRetreatDwellSeconds = 0
        defer {
            RetreatStateMachine.minRetreatDwellSeconds = savedDwell
            RetreatStateMachine.freeSpanReleaseFactor = savedSpan
        }
        // 面积重叠比在这个构造里本来就过不了默认门限，所以把门限放宽到 1.0，只考这一道闸。
        RetreatStateMachine.freeSpanReleaseFactor = 0
        var open = retreated()
        do { let observed = open.observeRetreated(windows: windows, boundingBox: box, maxOverlap: 1.0); #expect(observed, "关着这道闸时，面积门限一放宽就放行——这正是把球放回窄缝的那一下") }

        RetreatStateMachine.freeSpanReleaseFactor = 0.60
        var gated = retreated()
        do { let observed = !gated.observeRetreated(windows: windows, boundingBox: box, maxOverlap: 1.0); #expect(observed, "缝只有 0.5 倍球宽，塞不进去，不该放行") }
        #expect(gated.isRetreated)
    }
}
