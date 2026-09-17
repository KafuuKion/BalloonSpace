import XCTest
@testable import BalloonSpace

/// 停/起状态机的单测（决策184排期批一，§7）。
///
/// 把「停」「起」抽成可注入的闭包（`PowerRuntimeController.Action`），这里不开真物理线程、
/// 不建真`CADisplayLink`，只核对：调用次数、调用顺序、恢复时「丢弃冻结时间」的钩子确实被触发、
/// 以及重复应用同一档位不会重复停/起（幂等）。
final class PowerRuntimeControllerTests: XCTestCase {

    /// 记录调用次数，方便断言「没有多停/多起一次」。
    final class Counters {
        var stops: [String: Int] = [:]
        var starts: [String: Int] = [:]
    }

    private func makeController(_ counters: Counters) -> PowerRuntimeController {
        let names = ["physicsThread", "displayLink", "windowTracker"]
        let actions = names.map { name in
            PowerRuntimeController.Action(
                name: name,
                stop: { counters.stops[name, default: 0] += 1 },
                start: { counters.starts[name, default: 0] += 1 }
            )
        }
        return PowerRuntimeController(actions: actions)
    }

    func testStartsUnfrozenAndFullIsNoOp() {
        let counters = Counters()
        let controller = makeController(counters)
        controller.apply(level: .full)
        XCTAssertFalse(controller.isFrozen)
        XCTAssertEqual(controller.callLog, [])
    }

    func testFreezeStopsAllActionsInOrder() {
        let counters = Counters()
        let controller = makeController(counters)
        controller.apply(level: .frozen)
        XCTAssertTrue(controller.isFrozen)
        XCTAssertEqual(controller.callLog, ["stop:physicsThread", "stop:displayLink", "stop:windowTracker"])
        XCTAssertEqual(counters.stops["physicsThread"], 1)
        XCTAssertEqual(counters.stops["displayLink"], 1)
        XCTAssertEqual(counters.stops["windowTracker"], 1)
        XCTAssertEqual(counters.starts.count, 0)
    }

    func testResumeStartsAllActionsInReverseOrder() {
        let counters = Counters()
        let controller = makeController(counters)
        controller.apply(level: .frozen)
        controller.apply(level: .full)
        XCTAssertFalse(controller.isFrozen)
        XCTAssertEqual(controller.callLog, [
            "stop:physicsThread", "stop:displayLink", "stop:windowTracker",
            "start:windowTracker", "start:displayLink", "start:physicsThread"
        ])
    }

    /// 幂等：仲裁者可能连续两次都求出`frozen`（例如先锁屏、又叠加无气球），
    /// 第二次`apply(level: .frozen)`不应该再停一遍。
    func testRepeatedFreezeIsIdempotent() {
        let counters = Counters()
        let controller = makeController(counters)
        controller.apply(level: .frozen)
        controller.apply(level: .frozen)
        controller.apply(level: .frozen)
        XCTAssertEqual(counters.stops["physicsThread"], 1, "重复应用同一档位不能重复停线程")
        XCTAssertEqual(controller.callLog.count, 3)
    }

    func testRepeatedResumeIsIdempotent() {
        let counters = Counters()
        let controller = makeController(counters)
        controller.apply(level: .frozen)
        controller.apply(level: .full)
        controller.apply(level: .full)
        controller.apply(level: .idle) // idle在批一还没有真正的降频动作，< frozen，不应触发停
        XCTAssertEqual(counters.starts["physicsThread"], 1, "已经在跑就不该重复起线程")
        XCTAssertEqual(counters.stops["physicsThread"], 1, "idle在批一不应该触发真正的停线程")
        XCTAssertFalse(controller.isFrozen)
    }

    /// `released`（第三批才会有理由要求它）在批一也会走到「停」这条分支——批一没有单独给它加
    /// 「丢弃世界」那一层，这里只核对它至少不会被当成「没事」而漏停。
    func testReleasedAlsoTriggersStop() {
        let counters = Counters()
        let controller = makeController(counters)
        controller.apply(level: .released)
        XCTAssertTrue(controller.isFrozen)
        XCTAssertEqual(counters.stops["physicsThread"], 1)
    }

    // MARK: - §7第3点：恢复时丢弃冻结期间的时间

    func testResumeHookFiresExactlyOnceOnTransitionOutOfFrozen() {
        let counters = Counters()
        let controller = makeController(counters)
        var discardCount = 0
        controller.onResumeDiscardingFrozenTime = { discardCount += 1 }

        controller.apply(level: .full) // 还没冻结过，不该触发
        XCTAssertEqual(discardCount, 0)

        controller.apply(level: .frozen)
        XCTAssertEqual(discardCount, 0, "进入冻结不触发「恢复」钩子")

        controller.apply(level: .frozen) // 重复冻结
        XCTAssertEqual(discardCount, 0)

        controller.apply(level: .full)
        XCTAssertEqual(discardCount, 1, "离开冻结恰好触发一次")

        controller.apply(level: .full) // 已经不冻结了，重复调用不该再触发
        XCTAssertEqual(discardCount, 1)
    }
}
