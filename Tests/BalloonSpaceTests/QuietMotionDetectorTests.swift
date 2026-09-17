import XCTest
import BalloonCore
@testable import BalloonSpace

/// `QuietMotionDetector`的单测（§3「静止时降频」，决策184排期批二）：构造快照序列离屏验证，
/// 不需要真的跑物理线程或建窗口。核心断言：
/// - 静止要持续满`persistenceSeconds`才成立，不是一帧不动就立刻判定；
/// - 顶点动了、气量变了、窗口表变了、有交互在进行，任一条都让它立刻不成立；
/// - `wake()`只清计时不清历史，`reset()`连历史一起清（对应物理线程重开时的"完全不确定"）。
final class QuietMotionDetectorTests: XCTestCase {

    /// 一只边长1的方形气球（4顶点足够验证位移计算），`x`是整体平移量、`totalMoles`是气量。
    private func balloon(id: BalloonID = 1, x: Float = 0, totalMoles: Double = 1.0) -> BalloonSnapshot {
        BalloonSnapshot(
            id: id, shape: .round, color: .ice, layer: .normal,
            vertices: [SIMD2<Float>(x, 0), SIMD2<Float>(x + 1, 0), SIMD2<Float>(x + 1, 1), SIMD2<Float>(x, 1)],
            loopSizes: [4], lambdaPerVertex: [1, 1, 1, 1], regionShape: [0],
            nozzle: NozzleSnapshot(base: .zero, axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: totalMoles, fillRatio: 1,
            dominantSpecies: .air, centroid: SIMD2(x + 0.5, 0.5))
    }

    private func makeDetector() -> QuietMotionDetector {
        QuietMotionDetector(velocityThresholdMetersPerSecond: 0.005, gasChangeFractionPerSecond: 0.001,
                            persistenceSeconds: 2.0)
    }

    // MARK: - 基本时间线：不动的气球要过`persistenceSeconds`才判定静止

    func testStationaryBalloonBecomesQuietOnlyAfterPersistenceWindow() {
        var detector = makeDetector()
        let still = balloon()

        // 第一次采样：还没有"上一次"可比，不能确认任何事。
        XCTAssertFalse(detector.observe(balloons: [still], now: 0, windowsChanged: false, interactionActive: false))
        // t=1s：确实没动，但静止计时才刚起算（since=1.0），还不满2秒。
        XCTAssertFalse(detector.observe(balloons: [still], now: 1.0, windowsChanged: false, interactionActive: false))
        // t=3s：从since=1.0算起已经过了2秒，满足persistenceSeconds。
        XCTAssertTrue(detector.observe(balloons: [still], now: 3.0, windowsChanged: false, interactionActive: false))
        // 继续不动，应当保持静止。
        XCTAssertTrue(detector.observe(balloons: [still], now: 4.0, windowsChanged: false, interactionActive: false))
    }

    // MARK: - 顶点速度超阈值：立刻不算静止，并且清零计时

    func testFastMovingBalloonNeverQuiet() {
        var detector = makeDetector()
        XCTAssertFalse(detector.observe(balloons: [balloon(x: 0)], now: 0, windowsChanged: false, interactionActive: false))
        // 1秒内平移1米 = 1 m/s，远超5 mm/s阈值。
        XCTAssertFalse(detector.observe(balloons: [balloon(x: 1)], now: 1.0, windowsChanged: false, interactionActive: false))
        XCTAssertFalse(detector.observe(balloons: [balloon(x: 2)], now: 2.0, windowsChanged: false, interactionActive: false))
    }

    /// 已经积累了一段静止时间之后，一次明显的移动要能打断——不是"平均速度低就行"。
    func testMovementInterruptsAnAlreadyAccumulatingQuietPeriod() {
        var detector = makeDetector()
        _ = detector.observe(balloons: [balloon(x: 0)], now: 0, windowsChanged: false, interactionActive: false)
        _ = detector.observe(balloons: [balloon(x: 0)], now: 1.0, windowsChanged: false, interactionActive: false)
        // 还没到2秒，这时来一次大位移。
        XCTAssertFalse(detector.observe(balloons: [balloon(x: 0.5)], now: 1.5, windowsChanged: false, interactionActive: false))
        // 打断之后即使立刻又不动了，也要重新起算2秒（since从1.5之后第一次"没动"的那一刻，也就是
        // t=2.5起算），不能沿用之前攒的时间：t=3.5只过了1秒，还不够；t=4.5过了2秒，才满足。
        XCTAssertFalse(detector.observe(balloons: [balloon(x: 0.5)], now: 2.5, windowsChanged: false, interactionActive: false))
        XCTAssertFalse(detector.observe(balloons: [balloon(x: 0.5)], now: 3.5, windowsChanged: false, interactionActive: false))
        XCTAssertTrue(detector.observe(balloons: [balloon(x: 0.5)], now: 4.5, windowsChanged: false, interactionActive: false))
    }

    // MARK: - 气量变化率超阈值

    func testGasChangeRateAboveThresholdBlocksQuiet() {
        var detector = makeDetector()
        _ = detector.observe(balloons: [balloon(totalMoles: 1.0)], now: 0, windowsChanged: false, interactionActive: false)
        _ = detector.observe(balloons: [balloon(totalMoles: 1.0)], now: 1.0, windowsChanged: false, interactionActive: false)
        // 2秒内摩尔数从1.0变到1.05：相对变化率2.5%/s，远超0.1%/s阈值。
        XCTAssertFalse(detector.observe(balloons: [balloon(totalMoles: 1.05)], now: 3.0, windowsChanged: false, interactionActive: false))
    }

    func testGasChangeBelowThresholdDoesNotBlockQuiet() {
        var detector = makeDetector()
        _ = detector.observe(balloons: [balloon(totalMoles: 1.0)], now: 0, windowsChanged: false, interactionActive: false)
        _ = detector.observe(balloons: [balloon(totalMoles: 1.0)], now: 1.0, windowsChanged: false, interactionActive: false)
        // 2秒内变化0.01%（远低于0.1%/s×2s=0.2%）：应当仍然判定静止。
        XCTAssertTrue(detector.observe(balloons: [balloon(totalMoles: 1.0001)], now: 3.0, windowsChanged: false, interactionActive: false))
    }

    // MARK: - 窗口表变化 / 交互进行中：直接否决，不看气球本身

    func testWindowsChangedBlocksQuietEvenIfNothingMoved() {
        var detector = makeDetector()
        let still = balloon()
        _ = detector.observe(balloons: [still], now: 0, windowsChanged: false, interactionActive: false)
        _ = detector.observe(balloons: [still], now: 1.0, windowsChanged: false, interactionActive: false)
        XCTAssertFalse(detector.observe(balloons: [still], now: 3.0, windowsChanged: true, interactionActive: false),
                       "窗口表变了，即使气球没动也不该判定静止")
    }

    func testInteractionActiveBlocksQuietEvenIfNothingMoved() {
        var detector = makeDetector()
        let still = balloon()
        _ = detector.observe(balloons: [still], now: 0, windowsChanged: false, interactionActive: false)
        _ = detector.observe(balloons: [still], now: 1.0, windowsChanged: false, interactionActive: true)
        XCTAssertFalse(detector.observe(balloons: [still], now: 3.0, windowsChanged: false, interactionActive: true),
                       "有交互在进行（抓取/球皮外力/框选/拾取）不该判定静止")
    }

    // MARK: - `wake()`只清计时、`reset()`连历史一起清

    func testWakeClearsTimerButKeepsComparisonHistory() {
        var detector = makeDetector()
        let still = balloon()
        _ = detector.observe(balloons: [still], now: 0, windowsChanged: false, interactionActive: false)
        _ = detector.observe(balloons: [still], now: 1.0, windowsChanged: false, interactionActive: false)
        XCTAssertTrue(detector.observe(balloons: [still], now: 3.0, windowsChanged: false, interactionActive: false))

        // §3唤醒条件「收到任何命令」：调用wake()之后即使气球依然静止，也要重新计满2秒才行。
        detector.wake()
        XCTAssertFalse(detector.observe(balloons: [still], now: 3.1, windowsChanged: false, interactionActive: false))
        XCTAssertTrue(detector.observe(balloons: [still], now: 5.2, windowsChanged: false, interactionActive: false))
    }

    func testResetClearsHistorySoNextObserveIsAgainInconclusive() {
        var detector = makeDetector()
        let still = balloon()
        _ = detector.observe(balloons: [still], now: 0, windowsChanged: false, interactionActive: false)
        _ = detector.observe(balloons: [still], now: 1.0, windowsChanged: false, interactionActive: false)
        XCTAssertTrue(detector.observe(balloons: [still], now: 3.0, windowsChanged: false, interactionActive: false))

        // 物理线程重开（离开frozen）时调用：连"上一次快照"都不认了。
        detector.reset()
        XCTAssertFalse(detector.observe(balloons: [still], now: 3.01, windowsChanged: false, interactionActive: false),
                       "reset之后第一次观测没有比较基准，不能直接判定静止")
    }

    // MARK: - 新气球出现：按保险处理，不假设"新气球=静止"

    func testNewBalloonAppearingIsNotTreatedAsQuiet() {
        var detector = makeDetector()
        _ = detector.observe(balloons: [balloon(id: 1)], now: 0, windowsChanged: false, interactionActive: false)
        _ = detector.observe(balloons: [balloon(id: 1)], now: 1.0, windowsChanged: false, interactionActive: false)
        // 第二只气球在prevMap里找不到对应项。
        XCTAssertFalse(detector.observe(balloons: [balloon(id: 1), balloon(id: 2)], now: 1.5,
                                        windowsChanged: false, interactionActive: false))
    }
}
