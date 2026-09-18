import XCTest
import BalloonCore
@testable import BalloonSpace

/// 「静止降频之后点击气球要过零点几秒才跟手」（需求方2026-09-18）的回归测试。
///
/// 缺陷的形状：`idle`档下物理线程是5 Hz，而「该回`full`了」这个结论**只有物理线程算得出来**
/// （`QuietMotionDetector.observe`）。主线程在事件入口调`reevaluatePower()`时读到的
/// 是物理线程上一轮写下的「静止」，于是档位纹丝不动，鼠标按下发出的`grabBegin`
/// 要一直压到物理线程那1/5秒的一觉睡完才被消费。关掉「气球静止时降低演算频率」
/// （`powerSavingQuietMotionEnabled`）就没有`idle`档、也就没有这段延迟——与需求方的描述一致。
///
/// 这里测的是新加的`QuietWakeLatch`：它把「收到命令」这件事**立刻**接进档位求值，
/// 并告诉调用方要不要顺手把物理线程叫醒。`AppDelegate`那一侧的接线
/// （`enqueue(_:)`里的`request()`加信号量、`reevaluatePower()`里的`effectiveQuiet`、
/// 物理线程循环开头的`consume()`）用的正是这几个方法，没有第二份逻辑。
final class QuietWakeLatchTests: XCTestCase {

    /// 静止满阈值之后仲裁应当落在`idle`——这是缺陷的**前置条件**，先把它钉住，
    /// 否则下面那条「输入之后回full」可能只是因为压根没进过idle而误过。
    func testQuietWorldSettlesIntoIdle() {
        let latch = QuietWakeLatch()
        var state = PowerGovernor.State()
        state.allQuiet = latch.effectiveQuiet(physicsThreadQuiet: true)
        XCTAssertTrue(state.allQuiet)

        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .idle)
        XCTAssertEqual(decision.reasons, [.allQuiet])
    }

    /// **本条缺陷的主断言**：静止之后来一次输入，「下一帧」的档位必须已经是`full`。
    ///
    /// 关键在于`physicsThreadQuiet`这里**故意仍然喂true**——模拟的正是真实时序：
    /// 物理线程还没醒、还没重算，它写下的那份结论仍然是「静止」。改动前这一步求出的是`idle`。
    func testAnyCommandReturnsToFullOnTheSameEvaluation() {
        var latch = QuietWakeLatch()
        var state = PowerGovernor.State()
        state.allQuiet = latch.effectiveQuiet(physicsThreadQuiet: true)
        XCTAssertEqual(PowerGovernor.evaluate(state).level, .idle)

        // 鼠标按下 → `AppDelegate.enqueue([.grabBegin…])` → 这一行
        XCTAssertTrue(latch.request(), "第一次请求必须要求叫醒物理线程")

        // 紧接着的那一次`reevaluatePower()`，物理线程一步都还没跑
        state.allQuiet = latch.effectiveQuiet(physicsThreadQuiet: true)
        XCTAssertFalse(state.allQuiet, "请求还挂着时，物理线程那份旧结论不得作数")

        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .full, "输入到达之后当场就该回full，不等物理线程")
        XCTAssertEqual(decision.reasons, [])
        // `allActive`装的是`ReasonVerdict`（理由加它要求的档位），不是裸的`Reason`
        XCTAssertFalse(decision.allActive.contains { $0.reason == .allQuiet })
    }

    /// 同一次唤醒只叫醒物理线程一次：信号量的计数不能堆积，否则它醒来之后要白跑好几轮空tick。
    func testRepeatedRequestsSignalOnlyOnce() {
        var latch = QuietWakeLatch()
        XCTAssertTrue(latch.request())
        XCTAssertFalse(latch.request())
        XCTAssertFalse(latch.request())

        // 物理线程消费掉这一次之后，下一次输入又要重新叫醒
        XCTAssertTrue(latch.consume())
        XCTAssertTrue(latch.request())
    }

    /// 消费之后闩要真的放开，否则世界就再也回不去`idle`了——那等于把整条节能路径废掉。
    func testLatchReleasesAfterThePhysicsThreadConsumesIt() {
        var latch = QuietWakeLatch()
        latch.request()
        XCTAssertTrue(latch.consume())
        XCTAssertFalse(latch.consume(), "重复消费不应再要求`wake()`")
        XCTAssertFalse(latch.isPending)

        // 物理线程重新算出「静止」之后，档位照旧回得到`idle`
        var state = PowerGovernor.State()
        state.allQuiet = latch.effectiveQuiet(physicsThreadQuiet: true)
        XCTAssertEqual(PowerGovernor.evaluate(state).level, .idle)
    }

    /// 物理线程消费唤醒请求时对`QuietMotionDetector`调的那一下`wake()`：
    /// 静止计时必须**清零重算**，不能接着旧计时立刻又报「已经静止」。
    func testWakeResetsTheQuietTimerSoIdleCannotResumeImmediately() {
        var detector = makeDetector()
        let still = balloon()

        XCTAssertFalse(detector.observe(balloons: [still], now: 0, windowsChanged: false, interactionActive: false))
        XCTAssertFalse(detector.observe(balloons: [still], now: 1.0, windowsChanged: false, interactionActive: false))
        XCTAssertTrue(detector.observe(balloons: [still], now: 3.0, windowsChanged: false, interactionActive: false))

        // 收到命令（物理线程消费`QuietWakeLatch`时做的事）
        detector.wake()
        XCTAssertFalse(detector.observe(balloons: [still], now: 3.2, windowsChanged: false, interactionActive: false),
                       "唤醒之后必须重新积满持续时间阈值才算静止")
        XCTAssertFalse(detector.observe(balloons: [still], now: 4.5, windowsChanged: false, interactionActive: false))
        XCTAssertTrue(detector.observe(balloons: [still], now: 5.3, windowsChanged: false, interactionActive: false))
    }

    /// 端到端时序：静止 → 鼠标按下 → 物理线程醒来跑一步 → 手一直按着 → 松手后重新静止。
    /// 整条路上除了头尾两段，档位都必须是`full`。
    func testFullSequenceFromIdleThroughDragBackToIdle() {
        var latch = QuietWakeLatch()
        var detector = makeDetector()
        let still = balloon()
        var physicsQuiet = false

        func level() -> PowerLevel {
            var state = PowerGovernor.State()
            state.allQuiet = latch.effectiveQuiet(physicsThreadQuiet: physicsQuiet)
            return PowerGovernor.evaluate(state).level
        }

        // 静止满阈值，进idle
        physicsQuiet = detector.observe(balloons: [still], now: 0, windowsChanged: false, interactionActive: false)
        physicsQuiet = detector.observe(balloons: [still], now: 1.0, windowsChanged: false, interactionActive: false)
        physicsQuiet = detector.observe(balloons: [still], now: 3.0, windowsChanged: false, interactionActive: false)
        XCTAssertTrue(physicsQuiet)
        XCTAssertEqual(level(), .idle)

        // 鼠标按下：事件入口置闩，档位当场回full（物理线程还没动一下）
        XCTAssertTrue(latch.request())
        XCTAssertEqual(level(), .full)

        // 物理线程被信号量叫醒，循环开头消费闩、调`wake()`，再跑一步：球被拖着走
        if latch.consume() { detector.wake() }
        physicsQuiet = detector.observe(balloons: [balloon(x: 0.01)], now: 3.1,
                                        windowsChanged: false, interactionActive: true)
        XCTAssertFalse(physicsQuiet)
        XCTAssertEqual(level(), .full, "手还按着，不能降档")

        // 松手，球停下：要重新积满持续时间阈值才回得去idle
        physicsQuiet = detector.observe(balloons: [still], now: 3.2, windowsChanged: false, interactionActive: false)
        XCTAssertFalse(physicsQuiet)
        physicsQuiet = detector.observe(balloons: [still], now: 4.0, windowsChanged: false, interactionActive: false)
        XCTAssertFalse(physicsQuiet)
        XCTAssertEqual(level(), .full)
        physicsQuiet = detector.observe(balloons: [still], now: 6.5, windowsChanged: false, interactionActive: false)
        XCTAssertTrue(physicsQuiet)
        XCTAssertEqual(level(), .idle)
    }

    // MARK: - 构造（与`QuietMotionDetectorTests`同一份口径）

    private func makeDetector() -> QuietMotionDetector {
        QuietMotionDetector(velocityThresholdMetersPerSecond: 0.005, gasChangeFractionPerSecond: 0.001,
                            persistenceSeconds: 2.0)
    }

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
}
