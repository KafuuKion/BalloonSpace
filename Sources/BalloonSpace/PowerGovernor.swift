import Foundation
import BalloonCore

// 节能方案第一批（`docs/power-saving-design.md` §1、§7、§8、排期批一）。
//
// 这个文件装三样东西，都是这一批要交付的：
// 1. `PowerLevel` / `PowerGovernor`：纯值逻辑的仲裁者。输入当前系统状态，输出档位 + 理由表。
//    不碰任何系统API、不持有线程/窗口/CADisplayLink引用，所以可以离屏单测（见
//    `Tests/BalloonSpaceTests/PowerGovernorTests.swift`）。
// 2. `PowerRuntimeController`：把仲裁结果接到「停/起」这一层的状态机。它自己也不知道「停」
//    「起」具体做什么——那是`AppDelegate`注入的闭包（真正的物理线程/CADisplayLink/WindowTracker
//    停止与重启逻辑留在`AppDelegate.swift`，因为它们需要`self`持有的那些真实资源）。
// 3. `PowerBench`：`--power-bench`诊断模式的实现（§8 的离屏验证口径）。
//
// §1.1 的六档里，这一批只真正驱动`frozen`（真正停线程）；`reduced`/`idle`/`frozenHidden`/`released`
// 留着接口但运行时动作是空的——`frozenHidden`本该额外隐藏覆盖层，但那要改`LayerManager`
// （批一的文件归属不含它，另一位代理在改），所以批一把「锁屏/显示器休眠/会话切换」先收敛成
// `frozen`（停线程、画面停在最后一帧、不隐藏）。
//
// **批三更新**：`LayerManager`已经在批三的文件归属里，`frozenHidden`因此真正落地成独立档位
// （见下面`PowerLevel`），但只给**节能模式**新增的「冻结并隐藏」用——批一/二那三条
// （锁屏/显示器休眠/会话切换）按原文档留在`frozen`，不在批三任务范围内顺带升级
// （升级它们是额外变更，任务没有要求，不做，避免给已经测试过的批一行为引入不必要的风险）。
//
// 批二（`docs/power-saving-design.md`§3/§4，排期第二批）新增四样东西，都在本文件：
// 4. `QuietMotionDetector`：§3「静止时降频」的判据，纯值状态机（喂快照序列吐"是否已静止满
//    持续时间阈值"），不碰系统API，可离屏单测（`Tests/BalloonSpaceTests/QuietMotionDetectorTests.swift`）。
//    真正的接线（物理线程侧读快照喂给它、`idle`档改用固定dt绕开子步数暴涨）在`AppDelegate.swift`。
// 5. `ThermalPressureMonitor`+`PowerPolicy`：§4「热压力」（默认关）的判据与可配参数
//    （需求方2026-09-18变更：判据从`thermalState`档位改成用户输入的温度数值，读不到温度时回退到档位），
//    同样是"外部记账、内部纯函数"——`PowerGovernor.evaluate`本身仍然不含任何计时器状态。
// 6. `PowerGovernor.isInteractionBeginCommand`/`isInteractionEndCommand`：给`QuietMotionDetector`
//    判"是否有交互进行中"用（抓取/球皮外力/拖拽/按住充放气），因为这几类手势没有对应的
//    `WorldSnapshot`字段（`isGrabbed`除外），只能从命令流的Begin/End配对推断。
// 7. `PowerGovernor.idlePhysicsHz`/`idleCaptureHz`/`quietCatchUpInterval`：§1.1/§3写死的目标频率
//    与保险间隔，不是用户可配项（跟热压力的三个参数不同），所以直接做成常量。
//
// 批三（`docs/power-saving-design.md`§5/§6/§7，排期第三批）新增：
// 8. `PowerLevel.frozenHidden`：节能模式「冻结并隐藏」用（见上方顶注）。
// 9. `State`新增：`fullscreenCovered`+`fullscreenSavingEnabled`（§2全屏判据，**骨架，未接线**——
//    见`FullscreenPauseEvaluator`顶注）；`noBalloonsSavingEnabled`/`screenLockSavingEnabled`/
//    `quietMotionSavingEnabled`/`spaceHiddenSavingEnabled`（§6「逐项开关」，默认true=与批一二
//    行为逐位相同）；`energySavingManual`/`energySavingBattery`/`energySavingLowPower`+
//    `energySavingBehaviorLevel`（§5节能模式的三个触发条件与「启用时」四选一）。
//    这批新增字段全部默认在"不改变既有行为"的那一侧（开关默认true、触发默认false），
//    因此`PowerGovernorTests`里批一二写的用例不用改一个字符就应该继续通过。
// 10. `FullscreenPauseEvaluator`：§2判据的纯值实现（新增待办一的结论：`allowedBounds`用`frame`，
//     判据要加"气球质心不在菜单栏/Dock留白内"兜底）。**只实现判据本身，不接运行时探测**——
//     真正判断"这块屏此刻是否被铺满"需要遍历`NSScreen`与实时窗口表，属于跨系统API的胶水代码，
//     而本次交付机器锁屏、无法开窗口验证渲染是否符合预期，为了不引入一段无法肉眼核实的运行时
//     路径，这里只把纯值判据写清楚、测清楚，`AppDelegate`侧的`powerState.fullscreenCovered`
//     恒为默认值`false`（`Reason.fullscreenWindow`因此天然不参与仲裁），留给下一批接线。
// 11. `EnergySavingBehavior`（`AppSettings.swift`）到`PowerLevel`的映射：见该文件。

/// 节能档位（§1.1）。数值越大要求越激进，仲裁时取参与理由里最大的那个。
enum PowerLevel: Int, Comparable, CaseIterable, CustomStringConvertible {
    case full
    case reduced
    case idle
    case frozen
    /// 冻结且隐藏覆盖层（§1.1「frozenHidden」）：批三新增，节能模式「冻结并隐藏」落在这一档
    /// （批一二那三条锁屏/休眠/会话切换原样留在`frozen`，见本文件顶注）。
    case frozenHidden
    /// 释放所有资源（§1.1「released」）：批三接上——节能模式「释放所有资源」落在这一档，
    /// 恢复逻辑见`AppDelegate.applyReleaseLifecycleActions(level:)`。
    case released

    static func < (lhs: PowerLevel, rhs: PowerLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var description: String {
        switch self {
        case .full: return "full"
        case .reduced: return "reduced"
        case .idle: return "idle"
        case .frozen: return "frozen"
        case .frozenHidden: return "frozenHidden"
        case .released: return "released"
        }
    }
}

/// 节能仲裁者（架构§1）：「每一帧（或每次相关事件）：level = max(每条理由此刻要求的档位)；应用level」。
/// 关键是每条理由都是对`State`求值的纯函数，不是一次性事件——状态不再成立时，
/// 它要求的档位下一次求值自然从max里消失，不需要谁去记账「解除」。
enum PowerGovernor {
    /// 喂给仲裁者的当前系统状态（§1.2 理由表的自变量）。全部是纯值，测试可以随意构造，
    /// 不需要真的锁屏、真的让显示器休眠。
    struct State: Equatable {
        /// 锁屏（`com.apple.screenIsLocked`）。
        var screenLocked = false
        /// 显示器休眠（`NSWorkspace.screensDidSleepNotification`）。
        var displayAsleep = false
        /// 会话切走前台（`NSWorkspace.sessionDidResignActiveNotification`，`AppDelegate`里Q34
        /// 注释说的「会话切换」；这个通知也在系统休眠时触发，本项目没有单独监听
        /// `NSWorkspace.willSleepNotification`，用它顶「系统休眠」这一条）。
        var systemAsleep = false
        /// 用户切到了别的Space（§4「切到别的Space降到idle」）。
        ///
        /// **这一批只接这个输入，没有接真正的探测器**：`AppDelegate`目前恒传`false`。
        /// 排期表把「Space切换」的探测器放在第二批，这里先把仲裁逻辑（含它要求`idle`这一档）
        /// 写对、测对，接探测器时只需要在一个地方把这个字段置位，不用再碰`PowerGovernor`。
        var spaceHidden = false
        /// 世界里一只气球都没有，且没有排队等出生的命令（§1.2 `noBalloons`；口径见
        /// `AppDelegate.computeNoBalloons()`的注释）。
        var noBalloons = false
        /// 世界「静止」判据已经持续满§3的持续时间阈值（决策184排期批二）。由`QuietMotionDetector`
        /// 在物理线程侧算好，这里只接收结论——`PowerGovernor.evaluate`本身仍然不含任何计时器状态。
        var allQuiet = false
        /// 热压力已经在配置的起始档以上持续满配置的秒数（§4「热压力」，默认关，新增待办二）。
        /// 由`ThermalPressureMonitor`按`PowerPolicy`算好；策略关闭时这个字段恒为`false`。
        var thermalSustained = false

        // MARK: 批三新增——§6「逐项开关」（默认true=与批一二行为逐位相同，不额外记账）

        /// 「没有气球时暂停」子开关。
        var noBalloonsSavingEnabled = true
        /// 「锁屏或显示器休眠时暂停」子开关，同时管`screenLocked`/`displayAsleep`/`systemAsleep`三条。
        var screenLockSavingEnabled = true
        /// 「气球静止时降低演算频率」子开关。
        var quietMotionSavingEnabled = true
        /// 「切到其他Space时暂停渲染」子开关。
        var spaceHiddenSavingEnabled = true
        /// 「有窗口铺满屏幕时暂停」子开关（§2）。
        var fullscreenSavingEnabled = true
        /// §2全屏覆盖判据的结论。R141路线由`AppDelegate.r141FullscreenCovered`按`WindowTracker`
        /// 同一采样里的铺满窗口与`FullscreenPauseEvaluator`求值（2026-12-03接线）。
        var fullscreenCovered = false

        // MARK: 批三新增——§5节能模式的三个触发条件与「启用时」四选一

        /// 「立即启用」（手动触发，镜像设置与菜单栏勾选）。
        var energySavingManual = false
        /// 「使用电池时自动启用」：调用方已经把「这条触发是否打开」与「现在是否真的在用电池」
        /// 相与算好才写进来（与`thermalSustained`同样的"外部记账、内部纯函数"约定）。
        var energySavingBattery = false
        /// 「系统低电量模式时自动启用」：同上，调用方已经把触发开关与
        /// `ProcessInfo.isLowPowerModeEnabled`相与算好。
        var energySavingLowPower = false
        /// 节能模式启用时的「四选一」行为（§5：降低速率/冻结当前状态/冻结并隐藏/释放所有资源）。
        /// 三个触发条件里任一成立，仲裁要求的档位就是这个值。
        var energySavingBehaviorLevel: PowerLevel = .reduced
        /// D2独立来源：目标应用进程或明确保留状态成立时触发。
        var energySavingApplications = false
        var applicationEnergySavingBehaviorLevel: PowerLevel = .reduced

        /// 用户在菜单栏一级点了「释放所有资源」（需求方2026-09-18菜单变更第4项）。
        /// 与上面三个触发条件并列，但要求的档位固定是`released`——它就是「释放所有资源」本身，
        /// 不经过「启用时」那个四选一。点「启动渲染」时由`AppDelegate`清掉。
        var manualRelease = false

        /// The performance alert's 「中止」 action (v1 §4.1.4.1 「关闭渲染窗口，保留主进程」): freeze and hide the
        /// overlays, keep the world. Cleared by 「重启渲染」.
        var performanceSuspend = false

        init(screenLocked: Bool = false, displayAsleep: Bool = false, systemAsleep: Bool = false,
             spaceHidden: Bool = false, noBalloons: Bool = false, allQuiet: Bool = false,
             thermalSustained: Bool = false,
             noBalloonsSavingEnabled: Bool = true, screenLockSavingEnabled: Bool = true,
             quietMotionSavingEnabled: Bool = true, spaceHiddenSavingEnabled: Bool = true,
             fullscreenSavingEnabled: Bool = true, fullscreenCovered: Bool = false,
             energySavingManual: Bool = false, energySavingBattery: Bool = false,
             energySavingLowPower: Bool = false, energySavingBehaviorLevel: PowerLevel = .reduced,
             manualRelease: Bool = false, energySavingApplications: Bool = false,
             applicationEnergySavingBehaviorLevel: PowerLevel = .reduced) {
            self.screenLocked = screenLocked
            self.displayAsleep = displayAsleep
            self.systemAsleep = systemAsleep
            self.spaceHidden = spaceHidden
            self.noBalloons = noBalloons
            self.allQuiet = allQuiet
            self.thermalSustained = thermalSustained
            self.noBalloonsSavingEnabled = noBalloonsSavingEnabled
            self.screenLockSavingEnabled = screenLockSavingEnabled
            self.quietMotionSavingEnabled = quietMotionSavingEnabled
            self.spaceHiddenSavingEnabled = spaceHiddenSavingEnabled
            self.fullscreenSavingEnabled = fullscreenSavingEnabled
            self.fullscreenCovered = fullscreenCovered
            self.energySavingManual = energySavingManual
            self.energySavingBattery = energySavingBattery
            self.energySavingLowPower = energySavingLowPower
            self.energySavingBehaviorLevel = energySavingBehaviorLevel
            self.energySavingApplications = energySavingApplications
            self.applicationEnergySavingBehaviorLevel = applicationEnergySavingBehaviorLevel
            self.manualRelease = manualRelease
        }
    }

    /// §1.2理由表的一条。顺序只影响`Decision.explanation`里的书写顺序，仲裁本身（取max）与顺序无关。
    enum Reason: String, CaseIterable, Equatable {
        case noBalloons
        case screenLocked
        case displayAsleep
        case systemAsleep
        case spaceHidden
        case allQuiet
        case thermal
        /// §2「全屏窗口时暂停」。
        case fullscreenWindow
        /// §5节能模式的三个触发条件。
        case energySavingManual
        case energySavingBattery
        case energySavingLowPower
        case energySavingApplications
        /// 菜单栏一级「释放所有资源」（需求方2026-09-18菜单变更第4项）。
        case manualRelease
        /// 性能警报后行为「中止」。
        case performanceSuspend

        /// 这条理由此刻要求的档位；`nil`表示此刻不成立，不参与仲裁的max。
        func level(for state: State) -> PowerLevel? {
            switch self {
            case .noBalloons:
                return (state.noBalloonsSavingEnabled && state.noBalloons) ? .frozen : nil
            case .screenLocked, .displayAsleep, .systemAsleep:
                // 设计上这三条该是`frozenHidden`（§1.1，另把覆盖层隐藏），批一收敛成`frozen`，
                // 理由见本文件顶注——升级成`frozenHidden`不在批三任务范围内，不做。
                guard state.screenLockSavingEnabled else { return nil }
                let active: Bool
                switch self {
                case .screenLocked: active = state.screenLocked
                case .displayAsleep: active = state.displayAsleep
                case .systemAsleep: active = state.systemAsleep
                default: active = false
                }
                return active ? .frozen : nil
            case .spaceHidden:
                return (state.spaceHiddenSavingEnabled && state.spaceHidden) ? .idle : nil
            case .allQuiet:
                // §3「静止时降频」：批二新增，见`QuietMotionDetector`。
                return (state.quietMotionSavingEnabled && state.allQuiet) ? .idle : nil
            case .thermal:
                // §4「热压力」：默认关（`PowerPolicy.thermalMitigationEnabled`），
                // 关闭时`state.thermalSustained`恒为false，这条理由天然不参与仲裁。
                return state.thermalSustained ? .reduced : nil
            case .fullscreenWindow:
                // §2：`fullscreenCovered`由R141路线按铺满窗口求值，见`AppDelegate.r141FullscreenCovered`。
                return (state.fullscreenSavingEnabled && state.fullscreenCovered) ? .frozenHidden : nil
            case .energySavingManual:
                return state.energySavingManual ? state.energySavingBehaviorLevel : nil
            case .energySavingBattery:
                return state.energySavingBattery ? state.energySavingBehaviorLevel : nil
            case .energySavingLowPower:
                return state.energySavingLowPower ? state.energySavingBehaviorLevel : nil
            case .energySavingApplications:
                return state.energySavingApplications ? state.applicationEnergySavingBehaviorLevel : nil
            case .manualRelease:
                // 用户直接要的就是「释放所有资源」，不看「启用时」那个四选一。
                return state.manualRelease ? .released : nil
            case .performanceSuspend:
                return state.performanceSuspend ? .frozenHidden : nil
            }
        }
    }

    /// 一条理由的判定结果：成立时要求的档位。
    struct ReasonVerdict: Equatable {
        var reason: Reason
        var level: PowerLevel
    }

    /// 仲裁结果：最终档位 + 促成它的理由。
    struct Decision: Equatable {
        var level: PowerLevel
        /// 决定了最终档位的理由（可能不止一条，例如锁屏时同时又没气球，两条都要求`frozen`）。
        var reasons: [Reason]
        /// 全部成立的理由，无论有没有决定最终档位（弱理由即使成立也可能被更强的盖过）。
        var allActive: [ReasonVerdict]

        /// 给日志/诊断用的一行解释，同样的状态一定输出同样的字符串（§1「理由是状态的函数」在这里
        /// 体现为：`Decision`是`Equatable`，两次同样的`evaluate(_:)`调用结果可以直接`==`比较）。
        var explanation: String {
            guard level != .full else { return "full：无理由要求降级" }
            return "\(level)：" + reasons.map { $0.rawValue }.joined(separator: ", ")
        }
    }

    /// 求值。§1架构的「每次都重新对当前状态求值」在这里就是：不含任何记忆，纯函数。
    static func evaluate(_ state: State) -> Decision {
        var allActive: [ReasonVerdict] = []
        for reason in Reason.allCases {
            if let level = reason.level(for: state) { allActive.append(ReasonVerdict(reason: reason, level: level)) }
        }
        let level = allActive.map { $0.level }.max() ?? .full
        let reasons = allActive.filter { $0.level == level }.map { $0.reason }
        return Decision(level: level, reasons: reasons, allActive: allActive)
    }

    /// 「会出生」的命令（§7「无气球」恢复的判据：加回气球或收到任何会出生的命令时立刻恢复）。
    static func isSpawnCommand(_ command: WorldCommand) -> Bool {
        switch command {
        case .addBalloon, .positionedBirth, .restoreBalloon, .ordinaryBeginBirthBatch: return true
        default: return false
        }
    }

    /// §3「没有进行中的交互」判据用（决策184排期批二）：这些命令标记着一段持续手势的**开始**
    /// （抓取、球皮外力、拖拽、按住持续充放气）。之所以要从命令流推断而不是看`WorldSnapshot`，
    /// 是因为这几类手势里只有「抓取」在快照上留了痕迹（`BalloonSnapshot.isGrabbed`），
    /// 球皮外力/拖拽/按住充放气都是`PhysicsWorld`内部状态，没有对外的快照字段——
    /// `AppDelegate.enqueue(_:)`按这一对判据维护一个「手势进行中」标志，与`isGrabbed`一起
    /// 喂给`QuietMotionDetector`的`interactionActive`。
    static func isInteractionBeginCommand(_ command: WorldCommand) -> Bool {
        switch command {
        case .grabBegin, .surfaceForceBegin, .dragBegin, .inflateHoldBegin: return true
        default: return false
        }
    }

    /// 上面那一类手势的**结束**。两者不对称也没关系——`gestureCommandActive`只在看到过
    /// begin之后才可能是true，看到end就清；从没见过begin的end（理论上不该发生）清成false也无害。
    static func isInteractionEndCommand(_ command: WorldCommand) -> Bool {
        switch command {
        case .grabEnd, .surfaceForceEnd, .dragEnd, .inflateHoldEnd: return true
        default: return false
        }
    }

    /// idle档目标频率（§1.1写死，不是用户可配项，与热压力的三个参数不同）：物理5 Hz、捕获2 Hz。
    static let idlePhysicsHz: Double = 5
    static let idleCaptureHz: Double = 2
    /// idle档`CADisplayLink.preferredFrameRateRange`的首选帧率（§4「暂停CADisplayLink」）。
    static let idleDisplayHz: Double = 2
    /// §3「一条保险」：即使判定静止，也每隔这么久强制用真实经过时间跑一次完整tick
    /// （而不是`idle`档平时喂的固定小dt），防止判据本身漏判的缓慢过程（例如极慢的漏气）
    /// 因为「世界时间以约1/12倍速流逝」被无限期搁置。
    static let quietCatchUpInterval: Double = 2
}

// MARK: - §2 全屏窗口时暂停（批三判据；2026-12-03在R141路线接线）

/// §2判据的纯值实现：给定一块屏幕的`frame`（含菜单栏/Dock）与`visibleFrame`（不含）、
/// 该屏上`.normal`层窗口的矩形列表、以及该屏上全部气球的质心与层级，判断"这块屏此刻是否
/// 应该按§2暂停"。
///
/// 判据（§2原文 + 新增待办一的结论，全部成立才算"应该暂停"）：
/// - 某个`.normal`层窗口的矩形覆盖该屏`frame`面积的≥`coverageThreshold`（98%，§2建议值）——
///   用`frame`而不是`visibleFrame`，是因为`data/perf/fullscreen-corner-area-2026-09-17.md`
///   （批一新增待办一）实测确认`ObstacleSnapshot.allowedBounds`今天用的就是`frame`
///   （`DisplayManager.refresh()`传的是`screen.frame`），判据要在同一口径下做才不会
///   "以为铺满了，其实允许区域还留着一整条菜单栏"。
/// - 这块屏上没有`.front`层气球（§2需求方接受的例外：前方层的气球画在窗口之上，暂停会被感知到）。
/// - 没有气球的质心落在菜单栏/Dock那条留白里（`frame`减去`visibleFrame`的差集）——这是
///   新增待办一报告建议的兜底：菜单栏留白本身装不下一只**完整**的气球（高度差6到8倍），
///   但**被压扁**之后有可能装得下，那种情形下气球其实看得见，不能被判定"全屏、可以暂停"。
///
/// **这个类型只实现判据，不接运行时探测**：真正判断"现在是哪块屏、上面有哪些窗口/气球"
/// 需要遍历`NSScreen.screens`与最新的`ObstacleSnapshot`/`WorldSnapshot`，属于`AppDelegate`
/// 层的胶水代码；本次交付机器锁屏、无法开窗口肉眼验证渲染是否符合预期，为了不引入一段
/// 无法核实的运行时路径，这里只保证判据本身正确（`FullscreenPauseEvaluatorTests`离屏单测），
/// `PowerGovernor.State.fullscreenCovered`留给下一批接线时调用这个类型来求值。
///
/// 2026-12-03接线（R141路线）：`WindowTracker`在同一次采样里报出铺满某屏的普通层窗口
/// （`windowCoversScreen`），`AppDelegate.r141FullscreenCovered`对世界所用的每块屏调用
/// `screenQualifiesForPause`，全部成立才置`fullscreenCovered`。
enum FullscreenPauseEvaluator {
    /// 一块屏幕的两种边界口径。
    struct Screen: Equatable {
        /// 含菜单栏/Dock（`ObstacleSnapshot.allowedBounds`今天用的口径）。
        var frame: BoardRect
        /// 不含菜单栏/Dock（`NSScreen.visibleFrame`）。
        var visibleFrame: BoardRect
    }

    /// 这块屏上的一只气球：质心+层级。
    struct BalloonOnScreen: Equatable {
        var centroid: Vector2
        var layer: BalloonLayer
    }

    /// §2建议的覆盖率门限。
    static let coverageThreshold = 0.98

    static func screenQualifiesForPause(screen: Screen, normalWindowFrames: [BoardRect],
                                        balloons: [BalloonOnScreen]) -> Bool {
        guard screen.frame.width > 0, screen.frame.height > 0,
              screen.visibleFrame.width > 0, screen.visibleFrame.height > 0 else { return false }
        guard windowCoversScreen(normalWindowFrames, screenFrame: screen.visibleFrame) else { return false }
        guard !balloons.contains(where: { $0.layer == .front }) else { return false }
        // 兜底：质心落在frame里但visibleFrame外（菜单栏/Dock留白），说明这只球其实看得见
        for b in balloons where screen.frame.contains(b.centroid) && !screen.visibleFrame.contains(b.centroid) {
            return false
        }
        return true
    }

    /// The window half of the criterion: some window covers at least `coverageThreshold` of
    /// `screenFrame`. `WindowTracker` uses it to report only covering windows (scale-free, any unit).
    static func windowCoversScreen(_ windowFrames: [BoardRect], screenFrame: BoardRect) -> Bool {
        windowFrames.contains { coverageRatio(window: $0, screen: screenFrame) >= coverageThreshold }
    }

    /// 窗口矩形覆盖屏幕`frame`面积的比例（交集面积 / 屏幕面积）。
    private static func coverageRatio(window: BoardRect, screen: BoardRect) -> Double {
        let ix0 = max(window.minX, screen.minX), iy0 = max(window.minY, screen.minY)
        let ix1 = min(window.maxX, screen.maxX), iy1 = min(window.maxY, screen.maxY)
        let iw = max(0, ix1 - ix0), ih = max(0, iy1 - iy0)
        let screenArea = screen.width * screen.height
        guard screenArea > 0 else { return 0 }
        return (iw * ih) / screenArea
    }
}

// MARK: - §4 热压力（默认关，新增待办二）

/// 热压力降级的参数（§4「热压力升高降到reduced」，需求方定案「新增待办二」）。
/// 批三起这些值从`AppSettings`换算而来（`SettingsStore.powerPolicy`），
/// `PowerGovernor`/`ThermalPressureMonitor`本体因此不需要认识`AppSettings`。
///
/// **需求方2026-09-18变更**：判据由「从哪一档开始」改成用户输入的温度数值
/// （`thermalThresholdCelsius`）。`thermalStartLevel`没有删掉，降级成**回退档**——
/// 本机读不到温度时（无传感器、私有接口失效、被沙箱挡住，见`TemperatureSource`顶注）
/// 仍按变更之前那套`ProcessInfo.thermalState`档位判据走，默认仍是`.serious`。
struct PowerPolicy: Equatable {
    /// 「设备发热时降低速率」，默认**关**。
    var thermalMitigationEnabled: Bool = false
    /// 「温度阈值」，摄氏度，默认85。
    ///
    /// 依据：常见桌面／笔记本 SoC 的降频区间大致落在 90 到 100 °C 附近，超过就由系统自己开始
    /// 压频率；85 留出约 5 到 15 °C 的余量，让应用**先于**系统降频把自己的负载降下来，
    /// 这才是这条设置存在的意义（等系统降频了再降，画面已经先卡过一轮了）。
    /// 具体机型差异很大，所以做成用户可改（界面范围 40 到 110），不写死。
    var thermalThresholdCelsius: Double = 85
    /// **回退档**：读不到温度时沿用的`ProcessInfo.thermalState`起始档，
    /// `.serious`或`.critical`，默认`.serious`（与2026-09-18变更之前一致）。
    var thermalStartLevel: ProcessInfo.ThermalState = .serious
    /// 「持续多久才生效」，秒，默认30（避免一次短暂的编译把它触发）。
    var thermalPersistenceSeconds: Double = 30
    /// 温度口径的释放迟滞，摄氏度，默认2。只作用于已经进入降速后的释放门限。
    var thermalReleaseHysteresisCelsius: Double = 2

    init(thermalMitigationEnabled: Bool = false, thermalThresholdCelsius: Double = 85,
         thermalStartLevel: ProcessInfo.ThermalState = .serious,
         thermalPersistenceSeconds: Double = 30,
         thermalReleaseHysteresisCelsius: Double = 2) {
        self.thermalMitigationEnabled = thermalMitigationEnabled
        self.thermalThresholdCelsius = thermalThresholdCelsius
        self.thermalStartLevel = thermalStartLevel
        self.thermalPersistenceSeconds = thermalPersistenceSeconds
        self.thermalReleaseHysteresisCelsius = thermalReleaseHysteresisCelsius
    }
}

/// 热压力的「烫了没有」判定加「持续够久了没有」计时（§4，新增待办二，需求方2026-09-18变更）。
///
/// 判据有两套，按「这台机器读不读得到温度」二选一，每次`observe`现判：
/// 1. **温度口径（首选）**：`temperatureSource`给出摄氏度，与`policy.thermalThresholdCelsius`比。
///    这是需求方2026-09-18明确要的那套。
/// 2. **档位口径（回退）**：温度源为 nil 或读不到（无传感器、私有接口失效，见`TemperatureSource`
///    顶注）时，沿用变更之前的`ProcessInfo.thermalState`档位判据（`policy.thermalStartLevel`）。
///
/// 这个类型自己不碰`ProcessInfo`：传入的`state`可以是真实值也可以是测试构造的假值，
/// 温度也从注入的`TemperatureSource`来（单测注`FixedTemperatureSource`），
/// 因此整条判据可以离屏单测（`Tests/BalloonSpaceTests/ThermalPressureMonitorTests.swift`）。
///
/// 不再是`Equatable`：持有的`TemperatureSource`是协议存在值，合成不了`==`，而且全仓没有人比较过它。
struct ThermalPressureMonitor {
    var policy: PowerPolicy
    /// 温度来源。产品代码接`HIDTemperatureSource.shared`，单测接`FixedTemperatureSource`，
    /// nil 表示「不提供温度」，等价于每次都读不到，直接走档位回退。
    var temperatureSource: TemperatureSource?
    private var elevatedSince: Double?
    /// 最近一次`observe`的温度读数，摄氏度；nil 表示那一次走的是档位回退。
    /// 只给诊断与单测用，界面的「当前温度」自己读`HIDTemperatureSource.shared`
    /// （策略关着的时候本类型不去读传感器，界面却仍要显示读不读得到）。
    private(set) var lastTemperatureCelsius: Double?
    /// 上一次`observe`的结论，只为下面那条**释放迟滞**服务。
    private var isSustaining = false

    /// 温度口径的释放迟滞：已经降速之后，要掉到`阈值 - policy.thermalReleaseHysteresisCelsius`以下才恢复。
    ///
    /// 为什么2026-09-18变更**必须**加这个、而之前的档位口径不需要：
    /// `ProcessInfo.thermalState`只有四档，系统自己已经把抖动吸收掉了，跨档是稀有事件；
    /// 换成连续的温度数值之后，机身温度在负载下本来就在几度的范围里上下跳，采样又是5秒一次
    /// （`AppDelegate.thermalPollIntervalSeconds`）。没有迟滞的话，温度贴着阈值来回过线会让
    /// `reduced`与`full`每5秒切一次——**帧率来回跳比一直降速更难看**，而且每次切档都要
    /// 重设`CADisplayLink`速率与物理步长，本身还有成本。
    ///
    /// 只做在**释放**这一侧，不做在进入侧：进入侧也放宽的话，温度贴着阈值时会提前触发降速；
    /// 贴着阈值却攒不满持续时间阈值因而干脆不触发，是更保守、也更符合"用户填的就是这个数"的结果。
    init(policy: PowerPolicy = PowerPolicy(), temperatureSource: TemperatureSource? = nil) {
        self.policy = policy
        self.temperatureSource = temperatureSource
    }

    /// `now`是单调递增的时钟秒数（产品代码传`ProcessInfo.processInfo.systemUptime`，测试可以随意构造）。
    /// 返回「现在是否应当要求`reduced`」。
    mutating func observe(state: ProcessInfo.ThermalState, now: Double) -> Bool {
        guard policy.thermalMitigationEnabled else {
            // 策略关着时连传感器都不去读：这是个私有接口调用，没必要为一个不生效的判据付成本。
            elevatedSince = nil
            lastTemperatureCelsius = nil
            isSustaining = false
            return false
        }
        let elevated: Bool
        if let celsius = temperatureSource?.currentTemperatureCelsius() {
            lastTemperatureCelsius = celsius
            // 已经在降速时用放宽后的门限判"还烫着没有"。
            let threshold = isSustaining
                ? policy.thermalThresholdCelsius - policy.thermalReleaseHysteresisCelsius
                : policy.thermalThresholdCelsius
            elevated = celsius >= threshold
        } else {
            // 读不到温度：回退到2026-09-18变更之前的档位判据。档位本身已经够迟滞，不再叠加。
            lastTemperatureCelsius = nil
            elevated = ThermalPressureMonitor.rank(state) >= ThermalPressureMonitor.rank(policy.thermalStartLevel)
        }
        guard elevated else {
            elevatedSince = nil
            isSustaining = false
            return false
        }
        let since = elevatedSince ?? now
        elevatedSince = since
        isSustaining = now - since >= policy.thermalPersistenceSeconds
        return isSustaining
    }

    private static func rank(_ state: ProcessInfo.ThermalState) -> Int {
        switch state {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        @unknown default: return 0
        }
    }
}

// MARK: - §3 静止时降频

/// 「静止时降频」的判据（§3，决策184排期批二）：纯值状态机，喂连续的`BalloonSnapshot`数组
/// （即`WorldSnapshot.balloons`）与两个外部布尔（窗口表是否变化、有没有交互进行中），
/// 吐出「这一刻是否已经静止满`persistenceSeconds`」。不碰任何系统API、不持有线程/锁，
/// 因此可以用构造出来的快照序列离屏单测（`Tests/BalloonSpaceTests/QuietMotionDetectorTests.swift`），
/// 不需要真的跑物理线程或建窗口。
///
/// 判据（全部成立才算「这一刻静止」）：
/// - 每只气球顶点的最大位移换算出的速度 < `velocityThresholdMetersPerSecond`
/// - 每只气球`totalMoles`的变化率 < `gasChangeFractionPerSecond`（相对上一次采样值）
/// - 没有交互进行中
/// - 窗口表没变
///
/// 持续满足以上条件超过`persistenceSeconds`（编排者口径2秒，方案没给具体数）才认为「已经静止」；
/// 期间只要有一条不成立就立刻清零——「收到任何命令」这条唤醒条件不在这里判（那是瞬时事件，
/// 由`AppDelegate.enqueue(_:)`调`wake()`直接清零，不需要等下一次`observe`才发现）。
struct QuietMotionDetector {
    /// 5 mm/s：编排者口径（方案§3建议2 mm/s「屏幕上约0.25 px/s」，任务把默认值定为5 mm/s，
    /// 这里以任务口径为准并记录差异）。
    var velocityThresholdMetersPerSecond: Double
    /// 0.1%/s：§3原文给的数（"气量变化率<标准气量的0.1%/s"；这里用「相对上一次采样值的变化率」
    /// 近似"标准气量"，因为在应用层拿不到"标准气量"这个参考值，只有`totalMoles`当前值可比）。
    var gasChangeFractionPerSecond: Double
    /// 2秒：编排者口径（方案没给具体数）。
    var persistenceSeconds: Double

    private var quietSince: Double?
    private var previous: [BalloonID: BalloonSnapshot]?
    private var previousTime: Double?

    init(velocityThresholdMetersPerSecond: Double = 0.005,
         gasChangeFractionPerSecond: Double = 0.001,
         persistenceSeconds: Double = 2.0) {
        self.velocityThresholdMetersPerSecond = velocityThresholdMetersPerSecond
        self.gasChangeFractionPerSecond = gasChangeFractionPerSecond
        self.persistenceSeconds = persistenceSeconds
    }

    /// 重开物理线程（离开`frozen`）时调用：批一之前的约定是「冻结期间的时间被丢弃」，
    /// 静止计时同理清空成「还不确定」，不能带着冻结前的记忆继续计时。
    mutating func reset() {
        quietSince = nil
        previous = nil
        previousTime = nil
    }

    /// 收到任何命令/新气球时立刻调用（§3唤醒条件「收到任何命令」）：清零静止计时，
    /// 但不清空`previous`——下一次`observe`仍然可以正常比较位移，只是"已经静止多久"重新起算。
    mutating func wake() {
        quietSince = nil
    }

    /// 每次拿到新快照调用一次。`now`是单调递增的时钟秒数。返回"这一刻是否已经静止满`persistenceSeconds`"。
    @discardableResult
    mutating func observe(balloons: [BalloonSnapshot], now: Double,
                          windowsChanged: Bool, interactionActive: Bool) -> Bool {
        defer {
            previous = Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0) })
            previousTime = now
        }
        guard let prevMap = previous, let prevTime = previousTime, now > prevTime else {
            // 第一次采样，或时钟没有前进（重复调用/测试没有推进时间）：证据不足，既不能确认静止
            // 也不该武断地清零已经积累的计时——直接按当前计时状态回答，不新增任何判断。
            return quietSince.map { now - $0 >= persistenceSeconds } ?? false
        }
        let dt = now - prevTime
        var stillQuiet = !windowsChanged && !interactionActive
        if stillQuiet {
            outer: for b in balloons {
                guard let p = prevMap[b.id], p.vertices.count == b.vertices.count else {
                    // 新出现的气球：正常情况下`noBalloons`/出生命令已经会把governor直接打回full，
                    // 这里只是保险，不假设"新气球=静止"。
                    stillQuiet = false
                    break outer
                }
                var maxDisplacementSquared: Float = 0
                for i in 0..<b.vertices.count {
                    let d = b.vertices[i] - p.vertices[i]
                    let distSq = d.x * d.x + d.y * d.y
                    if distSq > maxDisplacementSquared { maxDisplacementSquared = distSq }
                }
                let speed = Double(maxDisplacementSquared.squareRoot()) / dt
                if speed >= velocityThresholdMetersPerSecond { stillQuiet = false; break outer }
                let molesChange = abs(b.totalMoles - p.totalMoles)
                let rate = p.totalMoles > 1e-9 ? (molesChange / p.totalMoles) / dt : 0
                if rate >= gasChangeFractionPerSecond { stillQuiet = false; break outer }
            }
        }
        if stillQuiet {
            let since = quietSince ?? now
            quietSince = since
            return now - since >= persistenceSeconds
        } else {
            quietSince = nil
            return false
        }
    }
}

/// 「收到输入就立刻回`full`」的闩（需求方2026-09-18：点击气球之后要过零点几秒才跟手，
/// 把「气球静止时降低演算频率」关掉就正常）。
///
/// 改动前的唤醒通路是：`AppDelegate.enqueue(_:)`置一个跨线程标志 → **物理线程下一轮循环**
/// 才对`QuietMotionDetector`调`wake()`、算出「不静止」、再异步回主线程重新求值。
/// `idle`档的物理线程是5 Hz（`PowerGovernor.idlePhysicsHz`），那个「下一轮」最坏要等1/5秒——
/// 需求方量到的「零点几秒」正是这一段：档位一直停在`idle`，鼠标按下发出的`grabBegin`
/// 也就一直压在`pendingCommands`里没人消费。
///
/// **两条路径都得改，缺一条还是慢**：
/// 1. **求值侧**：`reevaluatePower()`不能只读物理线程写下的那个「静止」结论——那一份算的是
///    **这次输入到达之前**的世界。只要还有没被消费的唤醒请求，「静止」就一律按false算
///    （`effectiveQuiet`），于是事件入口那一次`reevaluatePower()`当场把档位打回`full`，
///    不必等物理线程醒来、更不必等它异步派发回主线程。
/// 2. **执行侧**：物理线程在`idle`档是`sleep(1/5秒)`，档位在主线程变了它并不知道。
///    `request()`返回「需要叫醒物理线程」时，`AppDelegate`给信号量发一下把那一觉打断。
///
/// 做成值类型是为了能离屏单测整条时序（`Tests/BalloonSpaceTests/QuietWakeLatchTests.swift`）；
/// `AppDelegate`里那一份由`lock`保护，与`pendingCommands`同一把锁（它们本来就必须一起看：
/// 「队列里有新命令」与「该唤醒了」是同一件事的两面）。
struct QuietWakeLatch: Equatable {
    /// 还没被物理线程消费掉的唤醒请求。
    private(set) var isPending = false

    /// 事件入口（任何命令到达）调用。返回**是否需要叫醒物理线程**。
    ///
    /// 已经置位过的不重复叫：它要么正在跑（下一轮循环开头自然会`consume()`），要么已经收到过
    /// 信号在往醒里走。重复发信号会让信号量攒下多余的计数，物理线程随后白跑几轮空tick。
    /// 这条保证了「未消费的唤醒请求至多对应一次未处理的信号」。
    @discardableResult
    mutating func request() -> Bool {
        if isPending { return false }
        isPending = true
        return true
    }

    /// 物理线程每轮循环开头调用。返回true表示这一轮要对`QuietMotionDetector`调一次`wake()`。
    mutating func consume() -> Bool {
        defer { isPending = false }
        return isPending
    }

    /// 送进`PowerGovernor.State.allQuiet`的值。
    ///
    /// **为什么必须与`isPending`相与**：`physicsThreadQuiet`是物理线程上一轮写下的，
    /// 它描述的是这次输入到达**之前**的世界。请求还挂着就说明物理线程还没把这次输入算进去，
    /// 这时拿那份旧结论去仲裁，得到的正是「还在静止，继续idle」——这条缺陷本身。
    func effectiveQuiet(physicsThreadQuiet: Bool) -> Bool {
        physicsThreadQuiet && !isPending
    }
}

/// 停/起的编排（§7 四条恢复逻辑落地时共用的状态机）。
///
/// 只负责「进入`frozen`（或更激进）时按什么顺序停、离开时按什么顺序起」，完全不知道「停」
/// 「起」具体做什么——那由外部注入的闭包决定，这样可以离屏单测调用次数与顺序（见
/// `Tests/BalloonSpaceTests/PowerRuntimeControllerTests.swift`），不需要真的开物理线程、
/// 真的建`CADisplayLink`。
final class PowerRuntimeController {
    /// 一组可停可起的动作。`stop()`/`start()`都必须是幂等的：仲裁者按新状态重新求值，
    /// 可能连续两次都落在`frozen`（例如先锁屏、又叠加无气球），这时不能重复停/起——
    /// `apply(level:)`本身已经用`isFrozen`去抖，这里的幂等是给「重复调用`apply`但状态没变」
    /// 之外的调用方式留一层保险。
    struct Action {
        var name: String
        var stop: () -> Void
        var start: () -> Void
    }

    private(set) var actions: [Action]
    /// 当前是不是已经处于「停」的状态。
    private(set) var isFrozen = false
    /// 供测试核对调用顺序，形如`"stop:physicsThread"`，按发生顺序追加。
    private(set) var callLog: [String] = []
    /// 恢复时触发一次（§7第3点「丢弃冻结期间的时间」）。在全部`start()`调用完之后触发。
    /// 批一里各个真正的动作（物理线程重开新`Thread`、`lastRenderTime`清零）已经各自做到了
    /// 「丢弃」，这个钩子留给需要额外一步的场景（当前`AppDelegate`没有用到，测试单独核对它会被调用）。
    var onResumeDiscardingFrozenTime: () -> Void = {}

    init(actions: [Action]) { self.actions = actions }

    /// 按最新的仲裁结果更新运行状态。`level >= .frozen`即为「该停」——`released`（第三批才会有
    /// 理由要求它）目前也会走到这条「停」的分支，这批还没有专门给它加「丢弃世界」那一层，
    /// 到第三批接节能模式时如果要在`released`与`frozen`之间再细分，在这里加一层判断即可，
    /// 不影响已经写好的批一逻辑。
    func apply(level: PowerLevel) {
        let shouldFreeze = level >= .frozen
        if shouldFreeze && !isFrozen {
            for action in actions {
                callLog.append("stop:\(action.name)")
                action.stop()
            }
            isFrozen = true
        } else if !shouldFreeze && isFrozen {
            for action in actions.reversed() {
                callLog.append("start:\(action.name)")
                action.start()
            }
            isFrozen = false
            onResumeDiscardingFrozenTime()
        }
    }
}

// MARK: - `--power-bench`（§8）

/// `--power-bench`离屏实测（决策184排期批一）。不开窗口、不用`nextDrawable`——纯粹起后台线程按
/// 各档「应当」的节奏跑`PhysicsWorld.step`，量`world.step`调用次数/秒与该线程CPU秒
/// （`thread_info(THREAD_BASIC_INFO)`，与`WindowTracker.threadCPUSeconds()`同一口径）。
///
/// **`full`与`frozen`是这一批真实代码路径的实测**：`full`就是产品默认的60 Hz整步；`frozen`
/// 就是「不开任何线程」本身（批一的`PowerRuntimeController`对`frozen`的动作就是不留线程），
/// 这里直接测量那段时间里进程的CPU秒增量。
///
/// **批二（决策184排期批二）更新：`idle`现在也是真实代码路径的实测。**
/// `AppDelegate.startPhysicsThread()`已经接了§3「静止时降频」的运行时动作——`idle`档喂给
/// `world.step`的`realElapsed`不再是变长的真实间隔，而是`full`档固定的`1/physicsHz`
/// （每`PowerGovernor.quietCatchUpInterval`秒插一次真实间隔的"2秒保险"），这里原样复刻同一套
/// 逻辑，所以量出来的就是产品今天真的会走到的样子，不再是"假设"。
///
/// **批三更新：`reduced`档现在也有真运行时动作了**（见下面`measureReducedReal`），
/// `AppDelegate.applyRateSpecificActions(level:)`（原名`applyIdleSpecificActions`）已经把
/// 「节能模式」三个可配数字（§5，默认15/20/10）接进`reduced`分支——下表里`reduced`一行仍是
/// 按§1.1目标频率（30 Hz）的历史模拟，留着与批一二数字可比；新增的
/// `reduced（批三真运行时动作，maxSubsteps=4）`一行才是产品今天真的会走到的路径。
enum PowerBench {
    struct Row {
        var level: PowerLevel
        var real: Bool
        var mainThreadWakesPerSecond: Double
        var stepsPerSecond: Double
        var cpuSeconds: Double
        var cpuPercent: Double
        /// 表格显示用的标签，默认空串时退回`level.description`。批三加这个字段是因为
        /// `reducedReal`（真运行时动作）与既有`reduced`（模拟）同一个`level`，需要在同一张表里
        /// 分开显示、又不改变`verdict(row:)`按`level`分支判口径的逻辑（两行都还是"§8未定门槛"）。
        var label: String = ""
    }

    /// 目标节奏（Hz）。`reduced`取现有「减速」机制第一档（`slowDownFactor = 2`）的口径，
    /// `idle`取§1.1写死的5 Hz（`PowerGovernor.idlePhysicsHz`）。
    private static let physicsHz: [PowerLevel: Double] = [.full: 60, .reduced: 30, .idle: PowerGovernor.idlePhysicsHz]
    /// 主线程「唤醒」代理的节奏。`idle`档批二起真的把`CADisplayLink.preferredFrameRateRange`降到
    /// `PowerGovernor.idleDisplayHz`（`AppDelegate.applyRateSpecificActions(level:)`），这里跟着改；
    /// 这张表里的`reduced`（模拟）行如实按今天的历史值（`maxRenderFPS`默认60）不变，批三新增的
    /// `measureReducedReal`另有自己的主线程唤醒目标（见该函数）；`frozen`是真行为
    /// （`isPaused = true`之后回调根本不会被调用），如实记0。
    private static let mainThreadHz: [PowerLevel: Double] = [.full: 60, .reduced: 60,
                                                             .idle: PowerGovernor.idleDisplayHz, .frozen: 0]

    static func run(seconds: Double, outputDirectory: String) throws {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)

        // 诊断模式下`NSApp.setActivationPolicy(.prohibited)`（见`AppDelegate.diagnosticArguments`），
        // 进程不可见、不在前台——第一次跑这个bench时量到`full`/`reduced`两档的循环节奏被压到
        // 8到9 Hz左右、跟请求的Hz完全对不上，像是macOS对不可见进程的后台线程做了粗粒度的定时器
        // 合并（App Nap一类的机制）。这里显式声明一段「不要休眠、按用户交互对待」的活动，
        // 撑住整个测量过程，避免这类系统级节流把bench自己的数字弄假。
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .idleDisplaySleepDisabled],
            reason: "power-bench离屏测量（决策184批一）：避免App Nap一类的后台节流污染读数"
        )
        defer { ProcessInfo.processInfo.endActivity(activity) }

        let full = try measure(level: .full, seconds: seconds)
        let reduced = try measure(level: .reduced, seconds: seconds)
        let idle = try measure(level: .idle, seconds: seconds)
        let frozen = measureFrozen(seconds: seconds)
        // 批三新增：`reduced`档真运行时动作的实测（§1「节能模式、四种行为」，`AppDelegate`侧的
        // 实现见`startPhysicsThread()`里`level == .reduced`分支——真实`elapsed`+`maxSubsteps`
        // 封顶在4，理由见`measureReducedReal`顶注）。与上面`reduced`（仍按§1.1目标频率模拟）
        // 并列一行，`level`相同、`label`不同，方便同表对比"模拟"与"真运行时动作"的差距。
        let reducedReal = try measureReducedReal(seconds: seconds)
        let rows = [full, reduced, reducedReal, idle, frozen]

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateTag = dateFormatter.string(from: Date())

        var md = "# 节能档位离屏实测（--power-bench，\(dateTag)）\n\n"
        md += "- 机器与构建：\(hostDescription())\n"
        md += "- 每档跑\(String(format: "%.1f", seconds)) s，3只标准圆形气球，无窗口障碍物。\n"
        md += "- **`full`/`idle`/`frozen`是真实代码路径的实测**：`full`是产品默认60 Hz整步；`idle`复刻\n"
        md += "  `AppDelegate.startPhysicsThread()`批二接的运行时动作（固定小`realElapsed`+2秒保险，§3）；\n"
        md += "  `frozen`是「不开任何线程」本身（`PowerRuntimeController`对`frozen`的动作就是把物理线程停、\n"
        md += "  `CADisplayLink`暂停、`WindowTracker`停），这里直接测那段时间的进程CPU秒增量。\n"
        md += "- **`reduced`一行仍是按§1.1目标频率（30 Hz）的模拟**，留着与批一二的历史数字可比；\n"
        md += "  **`reduced（批三真运行时动作，maxSubsteps=4）`是批三新增的真实路径**，Hz取自\n"
        md += "  `AppSettings`默认值（§5建议15/20/10），与`AppDelegate.startPhysicsThread()`的\n"
        md += "  `level == .reduced`分支同一套逻辑（真实elapsed+`maxSubsteps`封顶4，见该函数注释）。\n"
        md += "- 「主线程唤醒/秒」不是真`CADisplayLink`计数：今晚显示器可能休眠，真`CADisplayLink`本来就可能不发tick，\n"
        md += "  这里用一条同频`sleep`循环代替，量的是等效节奏（仍是进程真实的主线程唤醒，只是不由`CADisplayLink`驱动）；\n"
        md += "  `idle`档的目标节奏跟着`PowerGovernor.idleDisplayHz`（批二`CADisplayLink.preferredFrameRateRange`降到的首选帧率）。\n"
        md += "  **`full`档的吞吐口径按物理线程的`step`计数，不用这个代理值**——`frozen`档的这一列如实记0，因为\n"
        md += "  `isPaused = true`之后回调确实不会被调用，这一条是真实行为。\n\n"
        md += "| 档位 | 实测/模拟 | 主线程唤醒/秒(代理) | 物理step/秒 | 物理线程CPU秒 | 相对full的CPU% | §8口径 | 达标 |\n"
        md += "|---|---|---|---|---|---|---|---|\n"
        for row in rows {
            let relativePercent = full.cpuSeconds > 0 ? row.cpuSeconds / full.cpuSeconds * 100 : 0
            let (criterion, pass) = verdict(row: row, full: full, relativePercent: relativePercent)
            md += String(format: "| %@ | %@ | %.2f | %.2f | %.4f | %.2f%% | %@ | %@ |\n",
                        row.label.isEmpty ? row.level.description : row.label, row.real ? "实测" : "模拟",
                        row.mainThreadWakesPerSecond, row.stepsPerSecond, row.cpuSeconds, relativePercent,
                        criterion, pass)
        }
        md += "\n口径见`docs/power-saving-design.md`§8：idle档CPU秒≤full档15%；frozen档CPU秒≤full档2%且主线程唤醒≤2次/秒；full档数字不变（本批没有历史基线可比，这里建立基线）。\n\n"
        md += "**批二结论：`idle`档改喂固定小`realElapsed`（§3那条子步数对策）之后是否达到§8的15%门槛，见上表`idle`行的「达标」列。**"
        md += "批一记的根因是`PhysicsWorld.step`的子步数按`ceil(delta / substepDuration)`（`PhysicsWorld.swift:237`，"
        md += "`substepDuration = 1/240 s`）现算，不是固定4步；批一的`idle`模拟直接把变长的真实间隔（5 Hz下被"
        md += "`min(elapsed, 0.1)`封顶到100 ms）喂给`step`，算出n=ceil(100/4.167)=24子步，单次贵6倍，"
        md += "抵消掉大半降频收益，实测卡在30%上下。批二的对策（`AppDelegate.startPhysicsThread()`）：`idle`档不再喂真实间隔，"
        md += "改喂full档固定的`1/physicsHz`（60 Hz下≈16.7 ms，n=4，与full档同价），只让调用频率本身降到`idlePhysicsHz`（5 Hz）；"
        md += "另外每`PowerGovernor.quietCatchUpInterval`秒（2秒保险）插一次真实间隔的完整tick，防止漏气一类缓慢过程被无限期搁置。"
        md += "`reduced`（30 Hz模拟）维持批一的现象没有变——它只是历史对照，不是产品今天会走到的路径。"
        md += "**`reduced（批三真运行时动作，maxSubsteps=4）`是产品今天真会走到的路径**，"
        md += "见上表该行的CPU秒/相对full的比值；§8没有给`reduced`定门槛，这里只报数字供参考。\n"

        let path = "\(outputDirectory)/power-bench-\(dateTag).md"
        try? md.write(toFile: path, atomically: true, encoding: .utf8)
        print(md)
    }

    private static func verdict(row: Row, full: Row, relativePercent: Double) -> (String, String) {
        switch row.level {
        case .full:
            return ("与本设计落地前不变（无历史基线，本批建立基线）", "—")
        case .reduced:
            return ("§8未定门槛（仅供参考）", "—")
        case .idle:
            let ok = relativePercent <= 15
            return ("≤ full的15%", ok ? "达标" : "未达标")
        case .frozen:
            let ok = relativePercent <= 2 && row.mainThreadWakesPerSecond <= 2 && row.stepsPerSecond <= 2
            return ("≤ full的2%，且唤醒≤2次/秒", ok ? "达标" : "未达标")
        case .frozenHidden, .released:
            return ("PowerBench不测这一档（不开线程/不建表面，与frozen同价）", "—")
        }
    }

    /// `full`/`reduced`/`idle`：真起一条后台线程按目标Hz跑`world.step`，量它的CPU秒；
    /// 同时用调用bench的这条线程（诊断模式下就是应用的真主线程）按`mainThreadHz`睡循环，代理「主线程唤醒」。
    private static func measure(level: PowerLevel, seconds: Double) throws -> Row {
        let hz = physicsHz[level] ?? 60
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let world = PhysicsWorld(settings: PhysicsSettings(), rng: RandomSource(seed: 20260917))
        _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        while world.balloonCount < 3 { _ = try world.step(realElapsed: 1.0 / hz, obstacles: obstacles, commands: []) }

        var steps = 0
        var measuredCPU: Double = 0
        var physicsFailure: Error?
        let physicsDone = DispatchSemaphore(value: 0)
        let thread = Thread {
            // CPU秒必须在线程退出**之前**、自己给自己量（`thread_info`要拿活线程的port）。
            // 最早的写法是把`mach_thread_self()`存到外层变量、等`physicsDone.wait()`回来后再从
            // bench主线程查——量出来的数字时对时不对（`reduced`/`idle`偶发读到0），
            // 像是线程一返回`Thread`自己的清理就让那个port失效了，判据卡在两次调度之间的窗口上。
            // 改成线程结束前的最后一步在**自己身上**查，不再依赖外部在什么时机去读，就稳定了。
            let machThread = mach_thread_self()
            var last = ProcessInfo.processInfo.systemUptime
            let deadline = last + seconds
            let tick = 1.0 / hz
            var lastQuietCatchUp = last
            while ProcessInfo.processInfo.systemUptime < deadline {
                let now = ProcessInfo.processInfo.systemUptime
                let elapsed = min(now - last, 0.1)
                last = now
                // 批二起`idle`档复刻`AppDelegate.startPhysicsThread()`真实接的运行时动作：喂给
                // `world.step`的不是变长的真实间隔，而是full档固定的`1/physicsHz`，每
                // `PowerGovernor.quietCatchUpInterval`秒插一次真实间隔（"2秒保险"）——与生产代码
                // 同一段逻辑，这里独立复制一份是因为bench故意不依赖`AppDelegate`（离屏、不建应用）。
                let realElapsedForStep: Double
                if level == .idle {
                    if now - lastQuietCatchUp >= PowerGovernor.quietCatchUpInterval {
                        lastQuietCatchUp = now
                        realElapsedForStep = elapsed
                    } else {
                        realElapsedForStep = 1.0 / (physicsHz[.full] ?? 60)
                    }
                } else {
                    lastQuietCatchUp = now
                    realElapsedForStep = elapsed
                }
                do { _ = try world.step(realElapsed: realElapsedForStep, obstacles: obstacles, commands: []) }
                catch { physicsFailure = error; break }
                steps += 1
                let spent = ProcessInfo.processInfo.systemUptime - now
                if spent < tick { Thread.sleep(forTimeInterval: tick - spent) }
            }
            measuredCPU = threadCPUSeconds(machThread)
            physicsDone.signal()
        }
        thread.name = "PowerBench.Physics.\(level)"
        // 与生产的物理线程（`AppDelegate.startPhysicsThread()`）同一档QoS：`.default`在这个
        // 不可见、`.prohibited`的诊断进程里会被系统更粗地节流，量出来的Hz会失真（见`run(_:)`顶注）。
        thread.qualityOfService = .userInteractive
        thread.start()

        let mainHz = max(mainThreadHz[level] ?? 60, 1)
        var mainWakes = 0
        let mainTick = 1.0 / mainHz
        let mainStart = ProcessInfo.processInfo.systemUptime
        while ProcessInfo.processInfo.systemUptime - mainStart < seconds {
            mainWakes += 1
            let now = ProcessInfo.processInfo.systemUptime
            let spent = ProcessInfo.processInfo.systemUptime - now
            if spent < mainTick { Thread.sleep(forTimeInterval: mainTick - spent) }
        }
        physicsDone.wait()
        if let failure = physicsFailure { throw failure }
        let cpu = measuredCPU
        return Row(level: level, real: level == .full || level == .idle,
                  mainThreadWakesPerSecond: Double(mainWakes) / seconds,
                  stepsPerSecond: Double(steps) / seconds, cpuSeconds: cpu, cpuPercent: cpu / seconds * 100)
    }

    /// 批三：`reduced`档真运行时动作的实测（任务项5）。
    ///
    /// **为什么不能照抄`idle`那套"喂固定小dt"**：`idle`允许世界以慢动作流逝（判据已经是"静止"，
    /// 慢动作看不出来），但`reduced`是节能模式手动/电池/低电量/热压力触发的，气球此刻很可能正在动
    /// （吹气、下落、被拖拽），§5原文把"降低速率"和"冻结当前状态"分成两档不同的行为，
    /// 暗含"降低速率"仍然是**真实时间**的模拟——用户预期看到的是"更新更少、但速度不变"，
    /// 不是"更新更少、而且世界变慢了"。
    ///
    /// **所以这里喂真实`elapsed`，但把`maxSubsteps`封顶在4**（决策196/决策188给核心轨的建议
    /// hunk，`PhysicsWorld.step(...,maxSubsteps:)`）：60 Hz下`delta≈16.7ms`本来就算出4子步，
    /// 4并不是"降低子步数"（§5明确不建议做的是把它降到4以下），只是**不让**它随外层Hz降低、
    /// `delta`变大而按`ceil(delta/substepDuration)`线性升高（决策188记的批一根因：5 Hz下不封顶
    /// 会算出24子步，单次贵6倍，抵消掉大半降频收益）。用4作为上限意味着每次调用的成本
    /// 与`full`档打平，总成本正比于调用频率之比（约`reducedPhysicsHz/physicsHz`），
    /// 这正是`AppDelegate.startPhysicsThread()`里`level == .reduced`分支实际使用的同一套逻辑，
    /// 这里独立复刻一份（bench故意不依赖`AppDelegate`，离屏、不建应用）。
    ///
    /// 目标Hz直接读`AppSettings()`的默认值（§5建议的15/20/10），不在这里另写一份数字：
    /// 默认值将来改动时这份bench会自动跟着变，不需要两处同步。
    private static func measureReducedReal(seconds: Double) throws -> Row {
        let hz = Double(AppSettings().energySavingReducedPhysicsHz)
        let mainHz = max(Double(AppSettings().energySavingReducedRenderFPS), 1)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let world = PhysicsWorld(settings: PhysicsSettings(), rng: RandomSource(seed: 20260917))
        _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        while world.balloonCount < 3 {
            _ = try world.step(realElapsed: 1.0 / hz, obstacles: obstacles, commands: [], maxSubsteps: 4)
        }

        var steps = 0
        var measuredCPU: Double = 0
        var physicsFailure: Error?
        let physicsDone = DispatchSemaphore(value: 0)
        let thread = Thread {
            let machThread = mach_thread_self()
            var last = ProcessInfo.processInfo.systemUptime
            let deadline = last + seconds
            let tick = 1.0 / hz
            while ProcessInfo.processInfo.systemUptime < deadline {
                let now = ProcessInfo.processInfo.systemUptime
                let elapsed = min(now - last, 0.1)
                last = now
                do { _ = try world.step(realElapsed: elapsed, obstacles: obstacles, commands: [], maxSubsteps: 4) }
                catch { physicsFailure = error; break }
                steps += 1
                let spent = ProcessInfo.processInfo.systemUptime - now
                if spent < tick { Thread.sleep(forTimeInterval: tick - spent) }
            }
            measuredCPU = threadCPUSeconds(machThread)
            physicsDone.signal()
        }
        thread.name = "PowerBench.Physics.reducedReal"
        thread.qualityOfService = .userInteractive
        thread.start()

        var mainWakes = 0
        let mainTick = 1.0 / mainHz
        let mainStart = ProcessInfo.processInfo.systemUptime
        while ProcessInfo.processInfo.systemUptime - mainStart < seconds {
            mainWakes += 1
            let now = ProcessInfo.processInfo.systemUptime
            let spent = ProcessInfo.processInfo.systemUptime - now
            if spent < mainTick { Thread.sleep(forTimeInterval: mainTick - spent) }
        }
        physicsDone.wait()
        if let failure = physicsFailure { throw failure }
        let cpu = measuredCPU
        return Row(level: .reduced, real: true, mainThreadWakesPerSecond: Double(mainWakes) / seconds,
                  stepsPerSecond: Double(steps) / seconds, cpuSeconds: cpu, cpuPercent: cpu / seconds * 100,
                  label: "reduced（批三真运行时动作，maxSubsteps=4）")
    }

    /// `frozen`：真行为——不开任何线程，直接量这段时间里进程本身的CPU秒增量。
    private static func measureFrozen(seconds: Double) -> Row {
        let cpu0 = processCPUSeconds()
        Thread.sleep(forTimeInterval: seconds)
        let cpu1 = processCPUSeconds()
        let cpu = max(cpu1 - cpu0, 0)
        return Row(level: .frozen, real: true, mainThreadWakesPerSecond: 0, stepsPerSecond: 0,
                  cpuSeconds: cpu, cpuPercent: cpu / seconds * 100)
    }

    /// 单线程累计CPU秒（user + system）。与`WindowTracker.threadCPUSeconds()`同一口径，
    /// 这里独立复制一份——诊断工具允许各自持一份小工具函数（`balloonbench`的`hostDescription()`也是这样），
    /// 不值得为了共享几行代码去改`WindowTracker.swift`的访问级别。
    private static func threadCPUSeconds(_ machThread: thread_t) -> Double {
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_info(machThread, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
        }
        if kr != KERN_SUCCESS { return 0 }
        let user = Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1e6
        let system = Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1e6
        return user + system
    }

    /// 整个进程累计CPU秒（user + system）。与`PerformanceMonitor.processCPUSeconds()`同一口径，独立复制一份，理由同上。
    private static func processCPUSeconds() -> Double {
        var info = task_thread_times_info()
        var count = mach_msg_type_number_t(MemoryLayout<task_thread_times_info>.size / MemoryLayout<natural_t>.size)
        let live = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_THREAD_TIMES_INFO), $0, &count)
            }
        }
        var basic = task_basic_info()
        var basicCount = mach_msg_type_number_t(MemoryLayout<task_basic_info>.size / MemoryLayout<natural_t>.size)
        let terminated = withUnsafeMutablePointer(to: &basic) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(basicCount)) {
                task_info(mach_task_self_, task_flavor_t(TASK_BASIC_INFO), $0, &basicCount)
            }
        }
        var total = 0.0
        if live == KERN_SUCCESS {
            total += Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1e6
            total += Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1e6
        }
        if terminated == KERN_SUCCESS {
            total += Double(basic.user_time.seconds) + Double(basic.user_time.microseconds) / 1e6
            total += Double(basic.system_time.seconds) + Double(basic.system_time.microseconds) / 1e6
        }
        return total
    }

    private static func hostDescription() -> String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        let cpu = String(cString: buf)
        let mem = ProcessInfo.processInfo.physicalMemory / (1024 * 1024 * 1024)
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        #if DEBUG
        let cfg = "debug"
        #else
        let cfg = "release (-O)"
        #endif
        return "\(cpu), \(mem) GB, macOS \(os), swift build -c \(cfg)"
    }
}
