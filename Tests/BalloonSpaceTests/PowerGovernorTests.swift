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
        // §4：切到别的Space只降到`idle`，不是`frozen`——批二已经接上真探测器
        // （`AppDelegate.activeSpaceChanged()`/`LayerManager.isOnActiveSpace`），仲裁逻辑本身
        // 不变，这里继续按批一的写法测「给定输入求出什么档位」。
        let decision = PowerGovernor.evaluate(PowerGovernor.State(spaceHidden: true))
        XCTAssertEqual(decision.level, .idle)
        XCTAssertEqual(decision.reasons, [.spaceHidden])
    }

    // MARK: - 批二新增理由：allQuiet（§3）、thermal（§4）

    func testAllQuietRequiresIdleOnly() {
        let decision = PowerGovernor.evaluate(PowerGovernor.State(allQuiet: true))
        XCTAssertEqual(decision.level, .idle)
        XCTAssertEqual(decision.reasons, [.allQuiet])
        XCTAssertEqual(decision.explanation, "idle：allQuiet")
        XCTAssertFalse(decision.level >= .frozen)
    }

    func testScreenLockExplanationIsFrozenAndPausesDisplayLink() {
        let decision = PowerGovernor.evaluate(PowerGovernor.State(screenLocked: true))
        XCTAssertEqual(decision.explanation, "frozen：screenLocked")
        XCTAssertTrue(decision.level >= .frozen)
    }

    func testThermalSustainedRequiresReducedOnly() {
        let decision = PowerGovernor.evaluate(PowerGovernor.State(thermalSustained: true))
        XCTAssertEqual(decision.level, .reduced)
        XCTAssertEqual(decision.reasons, [.thermal])
    }

    /// allQuiet与noBalloons同时成立：noBalloons更强（frozen > idle），但allQuiet仍应出现在allActive里。
    func testAllQuietLosesToNoBalloonsButStillRecorded() {
        let state = PowerGovernor.State(noBalloons: true, allQuiet: true)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .frozen)
        XCTAssertEqual(decision.reasons, [.noBalloons])
        XCTAssertEqual(Set(decision.allActive.map { $0.reason }), [.noBalloons, .allQuiet])
    }

    /// thermal（reduced）与allQuiet（idle）同时成立：idle更强，reasons只列allQuiet。
    func testAllQuietBeatsThermalWhenBothActive() {
        let state = PowerGovernor.State(allQuiet: true, thermalSustained: true)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .idle)
        XCTAssertEqual(decision.reasons, [.allQuiet])
        XCTAssertEqual(Set(decision.allActive.map { $0.reason }), [.allQuiet, .thermal])
    }

    // MARK: - 批二：交互命令的Begin/End判据（`QuietMotionDetector`的`interactionActive`输入用）

    func testInteractionBeginCommandDetection() {
        XCTAssertTrue(PowerGovernor.isInteractionBeginCommand(.grabBegin(id: 1, worldPoint: .zero)))
        XCTAssertTrue(PowerGovernor.isInteractionBeginCommand(
            .surfaceForceBegin(id: 1, worldPoint: .zero, mode: .press, boosted: false)))
        XCTAssertTrue(PowerGovernor.isInteractionBeginCommand(.dragBegin(id: 1, worldPoint: .zero)))
        XCTAssertTrue(PowerGovernor.isInteractionBeginCommand(.inflateHoldBegin(id: 1, deflate: false, cursor: nil)))
        XCTAssertFalse(PowerGovernor.isInteractionBeginCommand(.pause))
        XCTAssertFalse(PowerGovernor.isInteractionBeginCommand(.grabEnd))
    }

    func testInteractionEndCommandDetection() {
        XCTAssertTrue(PowerGovernor.isInteractionEndCommand(.grabEnd))
        XCTAssertTrue(PowerGovernor.isInteractionEndCommand(.surfaceForceEnd))
        XCTAssertTrue(PowerGovernor.isInteractionEndCommand(.dragEnd))
        XCTAssertTrue(PowerGovernor.isInteractionEndCommand(.inflateHoldEnd))
        XCTAssertFalse(PowerGovernor.isInteractionEndCommand(.resume))
        XCTAssertFalse(PowerGovernor.isInteractionEndCommand(.grabBegin(id: 1, worldPoint: .zero)))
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
        // 批三新增`frozenHidden`，插在frozen与released之间。
        XCTAssertLessThan(PowerLevel.frozen, .frozenHidden)
        XCTAssertLessThan(PowerLevel.frozenHidden, .released)
    }

    // MARK: - 批三：§6逐项开关（默认true=与批一二逐位不变）

    func testSavingSubTogglesDefaultToTrueAndDoNotChangeExistingBehavior() {
        // 不传任何新参数，行为要跟批一二写的用例完全一样——default必须是true。
        let state = PowerGovernor.State(noBalloons: true)
        XCTAssertEqual(PowerGovernor.evaluate(state).level, .frozen, "子开关默认true，不应该改变既有行为")
    }

    func testNoBalloonsSubToggleOffSuppressesReason() {
        let state = PowerGovernor.State(noBalloons: true, noBalloonsSavingEnabled: false)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .full, "关掉「没有气球时暂停」子开关后，这条理由不该再参与仲裁")
        XCTAssertEqual(decision.allActive, [])
    }

    func testScreenLockSubToggleOffSuppressesAllThreeReasons() {
        for state in [
            PowerGovernor.State(screenLocked: true, screenLockSavingEnabled: false),
            PowerGovernor.State(displayAsleep: true, screenLockSavingEnabled: false),
            PowerGovernor.State(systemAsleep: true, screenLockSavingEnabled: false)
        ] {
            XCTAssertEqual(PowerGovernor.evaluate(state).level, .full,
                          "关掉「锁屏或显示器休眠时暂停」子开关后，锁屏/休眠/会话切换三条理由都不该参与仲裁")
        }
    }

    func testQuietMotionSubToggleOffSuppressesAllQuiet() {
        let state = PowerGovernor.State(allQuiet: true, quietMotionSavingEnabled: false)
        XCTAssertEqual(PowerGovernor.evaluate(state).level, .full)
    }

    func testSpaceHiddenSubToggleOffSuppressesSpaceHidden() {
        let state = PowerGovernor.State(spaceHidden: true, spaceHiddenSavingEnabled: false)
        XCTAssertEqual(PowerGovernor.evaluate(state).level, .full)
    }

    // MARK: - 批三：§2全屏判据骨架（`fullscreenCovered`目前恒为false，这里只测纯值逻辑）

    func testFullscreenWindowReasonRequiresFrozenHiddenWhenCoveredAndEnabled() {
        let state = PowerGovernor.State(fullscreenSavingEnabled: true, fullscreenCovered: true)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .frozenHidden)
        XCTAssertEqual(decision.reasons, [.fullscreenWindow])
    }

    func testFullscreenWindowReasonSuppressedWhenSubToggleOff() {
        let state = PowerGovernor.State(fullscreenSavingEnabled: false, fullscreenCovered: true)
        XCTAssertEqual(PowerGovernor.evaluate(state).level, .full)
    }

    func testFullscreenWindowReasonDefaultsToNotCovered() {
        // 批三骨架：`AppDelegate`目前恒传`fullscreenCovered = false`（未接运行时探测），
        // 默认构造的State不应该无缘无故要求frozenHidden。
        XCTAssertEqual(PowerGovernor.evaluate(PowerGovernor.State()).level, .full)
    }

    // MARK: - 批三：§5节能模式三个触发条件与「启用时」四选一

    func testEnergySavingManualTriggersConfiguredBehaviorLevel() {
        for level in [PowerLevel.reduced, .frozen, .frozenHidden, .released] {
            let state = PowerGovernor.State(energySavingManual: true, energySavingBehaviorLevel: level)
            let decision = PowerGovernor.evaluate(state)
            XCTAssertEqual(decision.level, level)
            XCTAssertEqual(decision.reasons, [.energySavingManual])
        }
    }

    func testEnergySavingBatteryTriggerRequiresBothEnableAndActualCondition() {
        // `energySavingBattery`已经是"触发开关 && 真的在用电池"相与之后的结果（调用方算好才写进来，
        // 与`thermalSustained`同样的约定），这里只测"这条理由自己的开关"（`false`时不参与仲裁）。
        let off = PowerGovernor.State(energySavingBattery: false, energySavingBehaviorLevel: .reduced)
        XCTAssertEqual(PowerGovernor.evaluate(off).level, .full)
        let on = PowerGovernor.State(energySavingBattery: true, energySavingBehaviorLevel: .reduced)
        let decision = PowerGovernor.evaluate(on)
        XCTAssertEqual(decision.level, .reduced)
        XCTAssertEqual(decision.reasons, [.energySavingBattery])
    }

    func testEnergySavingLowPowerTrigger() {
        let state = PowerGovernor.State(energySavingLowPower: true, energySavingBehaviorLevel: .frozenHidden)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .frozenHidden)
        XCTAssertEqual(decision.reasons, [.energySavingLowPower])
    }

    /// 三个触发条件"任一成立即启用"（§5）：手动关着、电池触发成立，仍然要启用。
    func testAnyEnergySavingTriggerIsEnoughRegardlessOfOthers() {
        let state = PowerGovernor.State(energySavingManual: false, energySavingBattery: true,
                                        energySavingLowPower: false, energySavingBehaviorLevel: .released)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .released)
        XCTAssertEqual(decision.reasons, [.energySavingBattery])
    }

    /// 多个触发同时成立时，`reasons`列出全部（它们都要求同一个档位，`allActive`与`reasons`应该相同）。
    func testMultipleEnergySavingTriggersAllListedWhenSameLevel() {
        let state = PowerGovernor.State(energySavingManual: true, energySavingBattery: true,
                                        energySavingLowPower: true, energySavingBehaviorLevel: .frozen)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .frozen)
        XCTAssertEqual(Set(decision.reasons), [.energySavingManual, .energySavingBattery, .energySavingLowPower])
    }

    /// 节能模式（reduced）与更强的批一二理由（frozen）同时成立时，取max——与§1架构一致，
    /// 不需要节能模式自己再判一次"有没有更紧急的理由"。
    func testEnergySavingModeLosesToStrongerExistingReason() {
        let state = PowerGovernor.State(noBalloons: true, energySavingManual: true, energySavingBehaviorLevel: .reduced)
        let decision = PowerGovernor.evaluate(state)
        XCTAssertEqual(decision.level, .frozen)
        XCTAssertEqual(decision.reasons, [.noBalloons])
        XCTAssertEqual(Set(decision.allActive.map { $0.reason }), [.noBalloons, .energySavingManual])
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
