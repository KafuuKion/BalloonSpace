import XCTest
import BalloonCore
@testable import BalloonSpace

/// `PowerGovernor`的档位与理由表单测（决策184排期批一）。
///
/// 核心要断言的是§1架构那句话：「理由是当前状态的函数」——同样的`State`一定求出同样的`Decision`
/// （`Decision`是`Equatable`），多条理由同时成立时`reasons`只列出**决定了最终档位**的那些，
/// 弱理由被盖过时仍能在`allActive`里查到。
final class PowerGovernorTests: XCTestCase {

    // MARK: - 单条理由

    func testAllQuietGivesFullWithNoReasons() {
        let decision = PowerGovernor.evaluate(PowerGovernor.State())
        XCTAssertEqual(decision.level, .full)
        XCTAssertEqual(decision.reasons, [])
        XCTAssertEqual(decision.allActive, [])
        XCTAssertEqual(decision.explanation, "full：无理由要求降级")
    }

    func testNoBalloonsRequiresFrozen() {
        let decision = PowerGovernor.evaluate(PowerGovernor.State(noBalloons: true))
        XCTAssertEqual(decision.level, .frozen)
        XCTAssertEqual(decision.reasons, [.noBalloons])
    }

    func testScreenLockedRequiresFrozen() {
        let decision = PowerGovernor.evaluate(PowerGovernor.State(screenLocked: true))
        XCTAssertEqual(decision.level, .frozen)
        XCTAssertEqual(decision.reasons, [.screenLocked])
    }

    func testDisplayAsleepRequiresFrozen() {
        let decision = PowerGovernor.evaluate(PowerGovernor.State(displayAsleep: true))
        XCTAssertEqual(decision.level, .frozen)
        XCTAssertEqual(decision.reasons, [.displayAsleep])
    }

    func testSystemAsleepRequiresFrozen() {
        let decision = PowerGovernor.evaluate(PowerGovernor.State(systemAsleep: true))
        XCTAssertEqual(decision.level, .frozen)
        XCTAssertEqual(decision.reasons, [.systemAsleep])
    }

    func testSpaceHiddenRequiresIdleOnly() {
        // §4：切到别的Space只降到`idle`，不是`frozen`——这一条批一只接了输入，没有真探测器，
        // 但仲裁逻辑本身要先测对。
        let decision = PowerGovernor.evaluate(PowerGovernor.State(spaceHidden: true))
        XCTAssertEqual(decision.level, .idle)
        XCTAssertEqual(decision.reasons, [.spaceHidden])
    }

    // MARK: - 多条理由同时成立：取max，弱理由被盖过但仍能在allActive里查到

    func testStrongerReasonWinsButWeakerStillRecorded() {
        // spaceHidden（idle）与noBalloons（frozen）同时成立：最终档位是frozen，
        // reasons只列noBalloons；allActive两条都要有。
        let state = PowerGovernor.State(spaceHidden: true, noBalloons: true)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .frozen)
        XCTAssertEqual(decision.reasons, [.noBalloons])
        XCTAssertEqual(Set(decision.allActive.map { $0.reason }), [.spaceHidden, .noBalloons])
    }

    func testTwoReasonsAtSameLevelBothListed() {
        // 锁屏同时又没气球：两条都要求frozen，两条都要出现在reasons里（顺序按`Reason.allCases`固定）。
        let state = PowerGovernor.State(screenLocked: true, noBalloons: true)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .frozen)
        XCTAssertEqual(decision.reasons, [.noBalloons, .screenLocked])
        XCTAssertEqual(decision.explanation, "frozen：noBalloons, screenLocked")
    }

    // MARK: - 「理由是状态的函数」：同样的状态求两次，结果逐位相同；状态不再成立，档位自然退回full

    func testSameStateAlwaysYieldsSameDecision() {
        let state = PowerGovernor.State(displayAsleep: true, noBalloons: true)
        let a = PowerGovernor.evaluate(state)
        let b = PowerGovernor.evaluate(state)
        XCTAssertEqual(a, b)
    }

    func testReasonNoLongerHoldingDropsOutWithoutBookkeeping() {
        var state = PowerGovernor.State(screenLocked: true)
        XCTAssertEqual(PowerGovernor.evaluate(state).level, .frozen)
        // 「解锁了」不需要谁去回滚，下一次求值这条理由自己就不成立了
        state.screenLocked = false
        XCTAssertEqual(PowerGovernor.evaluate(state).level, .full)
    }

    // MARK: - 档位顺序

    func testLevelOrdering() {
        XCTAssertLessThan(PowerLevel.full, .reduced)
        XCTAssertLessThan(PowerLevel.reduced, .idle)
        XCTAssertLessThan(PowerLevel.idle, .frozen)
        XCTAssertLessThan(PowerLevel.frozen, .released)
    }

    // MARK: - 「会出生」的命令（§7无气球恢复的判据）

    func testSpawnCommandDetection() {
        XCTAssertTrue(PowerGovernor.isSpawnCommand(.addBalloon(shape: .round, color: .ice, count: 1)))
        XCTAssertTrue(PowerGovernor.isSpawnCommand(.restoreBalloon(shape: .round, color: .ice, position: .zero,
                                                                   fill: 1, species: .helium, tied: true,
                                                                   autoInflating: false, layer: .normal)))
        XCTAssertFalse(PowerGovernor.isSpawnCommand(.pause))
        XCTAssertFalse(PowerGovernor.isSpawnCommand(.resume))
        XCTAssertFalse(PowerGovernor.isSpawnCommand(.removeBalloon(id: 1)))
    }
}
