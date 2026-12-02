import XCTest
@testable import BalloonCore

/// 窗口帧逐帧插值（需求方2026-09-18 第10条：「窗口快照30 Hz 与物理60 Hz 之间的搬运一口气施加，
/// 缓慢移窗时气球隔几帧才更新挤压态、变化大就瞬移；节能静止档还会把捕获降到2 Hz」）。
///
/// 这里只测纯值变换本身：同一份原始快照被连续几个物理帧消费时，喂给物理的矩形应当**逐帧走一小段**，
/// 而不是第一帧跳完、其余帧原地不动。
final class WindowFrameInterpolationTests: XCTestCase {

    func testWindowRemovalSignalSurvivesFrameInterpolation() {
        var interpolator = WindowFrameInterpolator()
        let raw = ObstacleSnapshot(removedWindowIDs: [23], windowLifecycleEvents: [
            WindowLifecycleEvent(windowID: 23, reason: .closed),
            WindowLifecycleEvent(windowID: 24, reason: .minimized),
            WindowLifecycleEvent(windowID: 25, reason: .retainedOffscreen),
        ])
        let presented = interpolator.step(raw: raw, dt: 1.0 / 60.0)
        XCTAssertEqual(presented.removedWindowIDs, [23])
        XCTAssertEqual(presented.windowLifecycleEvents, raw.windowLifecycleEvents)
    }

    func testDockAllLayerFlagSurvivesIntermediateFramesAndMetadataChange() {
        var interpolator = WindowFrameInterpolator()
        let start = BoardRect(x: 0, y: 0, width: 0.04, height: 0.2)
        let end = BoardRect(x: 0, y: 0, width: 0.06, height: 0.2)
        let velocity = Vector2(x: 0.1, y: 0)
        let first = ObstacleSnapshot(timestamp: 0, windows: [WindowObstacle(id: 20, frame: start, velocity: velocity, blocksAllBalloonLayers: true)])
        XCTAssertTrue(interpolator.step(raw: first, dt: 1.0 / 60).windows[0].blocksAllBalloonLayers)
        var next = ObstacleSnapshot(timestamp: 1.0 / 30, windows: [WindowObstacle(id: 20, frame: end, previousFrame: start, velocity: velocity, blocksAllBalloonLayers: true)])
        let middle = interpolator.step(raw: next, dt: 1.0 / 60)
        XCTAssertEqual(middle.windows.map(\.id), [20])
        XCTAssertTrue(middle.windows[0].blocksAllBalloonLayers)
        XCTAssertEqual(middle.windows[0].velocity, velocity)
        XCTAssertEqual(middle.windows[0].previousFrame, start)
        XCTAssertGreaterThan(middle.windows[0].frame.width, start.width)
        XCTAssertLessThan(middle.windows[0].frame.width, end.width)
        XCTAssertTrue(interpolator.step(raw: next, dt: 1.0 / 60).windows[0].blocksAllBalloonLayers)
        next.windows[0].blocksAllBalloonLayers = false
        let changed = interpolator.step(raw: next, dt: 1.0 / 60)
        XCTAssertFalse(changed.windows[0].blocksAllBalloonLayers)
        XCTAssertEqual(changed.windows[0].id, 20)
        XCTAssertEqual(changed.windows[0].velocity, .zero) // The same sample has finished moving.
        XCTAssertEqual(changed.windows[0].frame, end)
    }

    private let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    private let physicsDt = 1.0 / 60.0

    /// 一个以`speed`（米每秒）向右匀速走的窗口；`previousFrame`与`velocity`按**相邻两次采样**差分，
    /// 与`WindowTracker.refresh()`同一口径。
    private func sample(index: Int, captureHz: Double, speed: Double) -> ObstacleSnapshot {
        let interval = 1.0 / captureHz
        let now = Double(index) * interval
        let x = speed * now
        let frame = BoardRect(x: x, y: 0.4, width: 0.6, height: 0.6)
        let previous = index > 0
            ? BoardRect(x: speed * (now - interval), y: 0.4, width: 0.6, height: 0.6)
            : nil
        return ObstacleSnapshot(timestamp: now, displays: [display],
                                windows: [WindowObstacle(id: 1, frame: frame, previousFrame: previous,
                                                         velocity: Vector2(x: speed, y: 0), layer: .normal)])
    }

    /// 按`captureHz`采样、按60 Hz消费，收集每个物理帧**喂给物理**的矩形位移（米）。
    private func presentedSteps(captureHz: Double, speed: Double, frames: Int,
                                interpolate: Bool) -> [Double] {
        var interpolator = WindowFrameInterpolator()
        var held = sample(index: 0, captureHz: captureHz, speed: speed)
        var sampleIndex = 0
        var lastX: Double?
        var out: [Double] = []
        let framesPerSample = Int((60.0 / captureHz).rounded())
        for f in 0..<frames {
            if f > 0 && f % framesPerSample == 0 {
                sampleIndex += 1
                held = sample(index: sampleIndex, captureHz: captureHz, speed: speed)
            }
            let fed = interpolate ? interpolator.step(raw: held, dt: physicsDt) : held
            let x = fed.windows[0].frame.minX
            if let l = lastX { out.append(x - l) }
            lastX = x
        }
        return out
    }

    // MARK: - 缺陷本身

    /// 先证明缺陷真的在：不插值时，30 Hz 采样下位移集中在「换采样」那一帧，其余帧为0。
    func testWithoutInterpolationDisplacementArrivesInOneBurst() {
        let steps = presentedSteps(captureHz: 30, speed: 0.5, frames: 60, interpolate: false)
        let moving = steps.filter { $0 > 1e-9 }
        let still = steps.filter { $0 <= 1e-9 }
        XCTAssertFalse(moving.isEmpty)
        XCTAssertFalse(still.isEmpty, "不插值时应当有整帧原地不动的帧")
        // 每两个物理帧走一次，一次走满两帧的量
        XCTAssertEqual(moving.max() ?? 0, 0.5 / 30.0, accuracy: 1e-9,
                       "一口气施加的那一帧位移应当等于一整个采样间隔的窗口位移")
    }

    /// 改后：同样的30 Hz 采样，每个物理帧都走一小段，且正好是一帧的真实位移。
    func testInterpolationSpreadsDisplacementEvenlyAt30Hz() {
        let steps = presentedSteps(captureHz: 30, speed: 0.5, frames: 60, interpolate: true)
        // 头两帧是插值器的起步（第一份采样全额呈现、第二份才有段可插），从第3帧起量稳态
        let steady = Array(steps.dropFirst(4))
        let expected = 0.5 * physicsDt
        for s in steady {
            XCTAssertEqual(s, expected, accuracy: expected * 0.02,
                           "稳态下每个物理帧的呈现位移应当等于`速度 × 一帧`")
        }
        XCTAssertLessThanOrEqual(steady.max() ?? 0, expected * 1.02,
                                 "不该再有一口气走两帧的尖峰")
    }

    /// 静止档那一档（2 Hz 采样、30个物理帧吃一份）：峰值要从「一次走满30帧」降到「一帧的量」。
    func testInterpolationAlsoCoversTheTwoHertzQuietBand() {
        let speed = 0.5
        let before = presentedSteps(captureHz: 2, speed: speed, frames: 120, interpolate: false)
        let after = presentedSteps(captureHz: 2, speed: speed, frames: 120, interpolate: true)
        XCTAssertEqual(before.max() ?? 0, speed / 2.0, accuracy: 1e-9, "改前一次走满半秒的位移")
        XCTAssertLessThanOrEqual(after.max() ?? 0, speed * physicsDt * 1.05,
                                 "改后单帧位移应当回到`速度 × 一帧`量级")
        // 总位移不变：插值只是把同样的距离摊到这一段时间里
        XCTAssertEqual(after.reduce(0, +), before.reduce(0, +), accuracy: speed / 2.0,
                       "插值不该凭空增减总位移")
    }

    /// 采样与物理同频时**逐位**回到原值：不给既有的同频路径引入任何滞后。
    func testSameRateSamplingIsBitIdentical() {
        var interpolator = WindowFrameInterpolator()
        for i in 0..<30 {
            let raw = sample(index: i, captureHz: 60, speed: 0.5)
            let fed = interpolator.step(raw: raw, dt: physicsDt)
            XCTAssertEqual(fed.windows[0].frame, raw.windows[0].frame,
                           "同频时呈现值必须与原始采样逐位相同（第\(i)帧）")
        }
    }

    // MARK: - 边界

    /// `previousFrame`要换成**上一帧真正喂进去的**那个矩形：`PhysicsWorld`的采样间扫掠与
    /// `windowContactRamp`都按它判「上一次这个窗口在哪」，还给原始值等于白插值。
    func testPreviousFrameFollowsWhatWasActuallyPresented() {
        var interpolator = WindowFrameInterpolator()
        _ = interpolator.step(raw: sample(index: 0, captureHz: 30, speed: 0.5), dt: physicsDt)
        let second = sample(index: 1, captureHz: 30, speed: 0.5)
        let a = interpolator.step(raw: second, dt: physicsDt)
        let b = interpolator.step(raw: second, dt: physicsDt)
        XCTAssertNotEqual(a.windows[0].frame, second.windows[0].frame, "第一帧不该直接跳到采样位置")
        XCTAssertEqual(b.windows[0].previousFrame, a.windows[0].frame,
                       "下一帧的`previousFrame`应当是上一帧真正呈现过的矩形")
    }

    /// 速度照抄原始采样值：插值不改变窗口真的走多快，只改变这段位移分几帧走完。
    func testVelocityIsTakenFromTheRawSample() {
        var interpolator = WindowFrameInterpolator()
        _ = interpolator.step(raw: sample(index: 0, captureHz: 30, speed: 0.5), dt: physicsDt)
        let fed = interpolator.step(raw: sample(index: 1, captureHz: 30, speed: 0.5), dt: physicsDt)
        XCTAssertEqual(fed.windows[0].velocity.x, 0.5, accuracy: 1e-12)
    }

    /// 刚出现的窗口直接全额呈现，它的渐进由决策173 的`windowContactRamp`负责，两条机制不叠加。
    func testNewlyAppearedWindowIsPresentedInFull() throws {
        var interpolator = WindowFrameInterpolator()
        _ = interpolator.step(raw: sample(index: 0, captureHz: 30, speed: 0.5), dt: physicsDt)
        var second = sample(index: 1, captureHz: 30, speed: 0.5)
        let newcomer = WindowObstacle(id: 77, frame: BoardRect(x: 1.5, y: 0.2, width: 0.4, height: 0.4),
                                      previousFrame: nil, velocity: .zero, layer: .normal)
        second.windows.append(newcomer)
        for _ in 0..<2 {
            let fed = interpolator.step(raw: second, dt: physicsDt)
            let presented = try XCTUnwrap(fed.windows.first { $0.id == newcomer.id })
            XCTAssertEqual(presented.frame, newcomer.frame)
            XCTAssertNil(presented.previousFrame)
        }
    }

    func testReappearingWindowDoesNotInterpolateFromBeforeAnUnconsumedAbsence() {
        var interpolator = WindowFrameInterpolator()
        _ = interpolator.step(raw: sample(index: 0, captureHz: 30, speed: 0.5), dt: physicsDt)
        var reappeared = sample(index: 2, captureHz: 30, speed: 0.5)
        reappeared.windows[0].previousFrame = nil
        reappeared.windows[0].velocity = .zero

        for _ in 0..<3 {
            let fed = interpolator.step(raw: reappeared, dt: physicsDt)
            XCTAssertEqual(fed.windows, reappeared.windows)
        }
    }

    /// 一段插值最长不超过`maxSegmentSeconds`：一次长时间断采（冻结后恢复）不该被摊成几秒钟的慢动作。
    func testLongGapIsCappedBySegmentLimit() {
        var interpolator = WindowFrameInterpolator()
        var first = sample(index: 0, captureHz: 30, speed: 0.5)
        _ = interpolator.step(raw: first, dt: physicsDt)
        // 隔了5秒才来第二份
        first.timestamp += 5
        first.windows[0].previousFrame = first.windows[0].frame
        first.windows[0].frame = BoardRect(x: 1.0, y: 0.4, width: 0.6, height: 0.6)
        var frames = 0
        var reached = false
        for _ in 0..<120 {
            let fed = interpolator.step(raw: first, dt: physicsDt)
            frames += 1
            if abs(fed.windows[0].frame.minX - 1.0) < 1e-9 { reached = true; break }
        }
        XCTAssertTrue(reached, "补位没走完")
        XCTAssertLessThanOrEqual(Double(frames) * physicsDt, interpolator.maxSegmentSeconds + physicsDt,
                                 "断采后的补位时间被`maxSegmentSeconds`封顶")
    }

    /// `reset()`之后下一份采样直接全额呈现（换算比例变化、物理线程重开之后走这条）。
    func testResetMakesNextSampleFullyPresented() {
        var interpolator = WindowFrameInterpolator()
        _ = interpolator.step(raw: sample(index: 0, captureHz: 30, speed: 0.5), dt: physicsDt)
        interpolator.reset()
        let second = sample(index: 1, captureHz: 30, speed: 0.5)
        let fed = interpolator.step(raw: second, dt: physicsDt)
        XCTAssertEqual(fed.windows[0].frame, second.windows[0].frame)
        XCTAssertEqual(interpolator.interpolatingWindowCount, 0)
    }

    /// 「没有窗口在动」看的是**插值前**的真实速度（缺陷B(2)）：
    /// 同一份快照被连续几帧消费时窗口表逐位不变，但它的速度仍然非零，静止判据必须据此拒绝降档。
    func testAnyWindowMovingReadsRawVelocity() {
        let moving = sample(index: 1, captureHz: 2, speed: 0.5).windows
        XCTAssertTrue(WindowFrameInterpolator.anyWindowMoving(moving),
                      "2 Hz采样下这份快照会被30个物理帧重复消费，速度必须仍然读得出来")
        let still = [WindowObstacle(id: 1, frame: BoardRect(x: 0, y: 0, width: 0.5, height: 0.5),
                                    previousFrame: BoardRect(x: 0, y: 0, width: 0.5, height: 0.5),
                                    velocity: .zero, layer: .normal)]
        XCTAssertFalse(WindowFrameInterpolator.anyWindowMoving(still))
    }
}
