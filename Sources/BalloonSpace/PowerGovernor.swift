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
// `frozen`（停线程、画面停在最后一帧、不隐藏），批三接`LayerManager`时把这三条改回`frozenHidden`
// 是唯一要动的地方。
//
// 批二（`docs/power-saving-design.md`§3/§4，排期第二批）新增四样东西，都在本文件：
// 4. `QuietMotionDetector`：§3「静止时降频」的判据，纯值状态机（喂快照序列吐"是否已静止满
//    持续时间阈值"），不碰系统API，可离屏单测（`Tests/BalloonSpaceTests/QuietMotionDetectorTests.swift`）。
//    真正的接线（物理线程侧读快照喂给它、`idle`档改用固定dt绕开子步数暴涨）在`AppDelegate.swift`。
// 5. `ThermalPressureMonitor`+`PowerPolicy`：§4「热压力」（默认关）的判据与三个可配参数，
//    同样是"外部记账、内部纯函数"——`PowerGovernor.evaluate`本身仍然不含任何计时器状态。
// 6. `PowerGovernor.isInteractionBeginCommand`/`isInteractionEndCommand`：给`QuietMotionDetector`
//    判"是否有交互进行中"用（抓取/球皮外力/拖拽/按住充放气），因为这几类手势没有对应的
//    `WorldSnapshot`字段（`isGrabbed`除外），只能从命令流的Begin/End配对推断。
// 7. `PowerGovernor.idlePhysicsHz`/`idleCaptureHz`/`quietCatchUpInterval`：§1.1/§3写死的目标频率
//    与保险间隔，不是用户可配项（跟热压力的三个参数不同），所以直接做成常量。

/// 节能档位（§1.1）。数值越大要求越激进，仲裁时取参与理由里最大的那个。
enum PowerLevel: Int, Comparable, CaseIterable, CustomStringConvertible {
    case full
    case reduced
    case idle
    case frozen
    /// 释放所有资源（§1.1「released」）。这一批没有任何理由会打到这一档
    /// （节能模式的四选一行为是第三批的事），先把值留着，级别顺序不用等它接线才定。
    case released

    static func < (lhs: PowerLevel, rhs: PowerLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var description: String {
        switch self {
        case .full: return "full"
        case .reduced: return "reduced"
        case .idle: return "idle"
        case .frozen: return "frozen"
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

        init(screenLocked: Bool = false, displayAsleep: Bool = false, systemAsleep: Bool = false,
             spaceHidden: Bool = false, noBalloons: Bool = false, allQuiet: Bool = false,
             thermalSustained: Bool = false) {
            self.screenLocked = screenLocked
            self.displayAsleep = displayAsleep
            self.systemAsleep = systemAsleep
            self.spaceHidden = spaceHidden
            self.noBalloons = noBalloons
            self.allQuiet = allQuiet
            self.thermalSustained = thermalSustained
        }

        // 以下是§1.2/§4其余理由的占位，留给第三批（全屏覆盖、节能模式三个触发条件）。
        // 不在这里加字段是因为还没有真探测器——加了也验证不出行为差异，只会造成
        // 「有字段没人置位」的假象；接的时候在这个类型上加字段、在`Reason`里加一条判据就是全部要做的事。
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

        /// 这条理由此刻要求的档位；`nil`表示此刻不成立，不参与仲裁的max。
        func level(for state: State) -> PowerLevel? {
            switch self {
            case .noBalloons:
                return state.noBalloons ? .frozen : nil
            case .screenLocked, .displayAsleep, .systemAsleep:
                // 设计上这三条该是`frozenHidden`（§1.1，另把覆盖层隐藏），批一收敛成`frozen`，
                // 理由见本文件顶注——隐藏覆盖层要改`LayerManager`，不在批一的文件归属里。
                let active: Bool
                switch self {
                case .screenLocked: active = state.screenLocked
                case .displayAsleep: active = state.displayAsleep
                case .systemAsleep: active = state.systemAsleep
                default: active = false
                }
                return active ? .frozen : nil
            case .spaceHidden:
                return state.spaceHidden ? .idle : nil
            case .allQuiet:
                // §3「静止时降频」：批二新增，见`QuietMotionDetector`。
                return state.allQuiet ? .idle : nil
            case .thermal:
                // §4「热压力」：默认关（`PowerPolicy.thermalMitigationEnabled`），
                // 关闭时`state.thermalSustained`恒为false，这条理由天然不参与仲裁。
                return state.thermalSustained ? .reduced : nil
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
        case .addBalloon, .restoreBalloon: return true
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

// MARK: - §4 热压力（默认关，新增待办二）

/// 热压力降级的三个参数（§4「热压力升高降到reduced」，需求方定案「新增待办二」）。
/// 本批不加设置界面（排期批三），默认值先按需求方定案的那组写死；批三接设置项时把这个值换成
/// 从`AppSettings`换算来的，不需要再碰`PowerGovernor`或`ThermalPressureMonitor`本体。
struct PowerPolicy: Equatable {
    /// 「设备发热时降低速率」，默认**关**。
    var thermalMitigationEnabled: Bool = false
    /// 「从哪一档开始」：`.serious`或`.critical`，默认`.serious`。
    var thermalStartLevel: ProcessInfo.ThermalState = .serious
    /// 「持续多久才生效」，秒，默认30（避免一次短暂的编译把它触发）。
    var thermalPersistenceSeconds: Double = 30

    init(thermalMitigationEnabled: Bool = false, thermalStartLevel: ProcessInfo.ThermalState = .serious,
         thermalPersistenceSeconds: Double = 30) {
        self.thermalMitigationEnabled = thermalMitigationEnabled
        self.thermalStartLevel = thermalStartLevel
        self.thermalPersistenceSeconds = thermalPersistenceSeconds
    }
}

/// 热压力的「持续够久了没有」计时（§4，新增待办二）：`ProcessInfo.thermalState`只有四档、
/// 没有温度数值，能配的只是"从哪一档开始"与"持续多久"。这个类型只做记账，
/// 不碰`ProcessInfo`本身——真实的轮询在`AppDelegate`（`ProcessInfo.processInfo.thermalState`），
/// 这里传入的`state`可以是真实值也可以是测试构造的假值，因此可以离屏单测
/// （`Tests/BalloonSpaceTests/ThermalPressureMonitorTests.swift`）。
struct ThermalPressureMonitor: Equatable {
    var policy: PowerPolicy
    private var elevatedSince: Double?

    init(policy: PowerPolicy = PowerPolicy()) { self.policy = policy }

    /// `now`是单调递增的时钟秒数（产品代码传`ProcessInfo.processInfo.systemUptime`，测试可以随意构造）。
    /// 返回「现在是否应当要求`reduced`」。
    mutating func observe(state: ProcessInfo.ThermalState, now: Double) -> Bool {
        guard policy.thermalMitigationEnabled else { elevatedSince = nil; return false }
        guard ThermalPressureMonitor.rank(state) >= ThermalPressureMonitor.rank(policy.thermalStartLevel) else {
            elevatedSince = nil
            return false
        }
        let since = elevatedSince ?? now
        elevatedSince = since
        return now - since >= policy.thermalPersistenceSeconds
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
/// **`reduced`仍然是按§1.1目标频率的模拟**：`reduced`档的物理/渲染/捕获频率是「节能模式」
/// 三个可配数字（§5，建议默认15/20/10），要等排期批三接设置项才会有真实值，本批`PowerPolicy`
/// 只接了热压力会把governor决策打到`reduced`这个结论，还没有对应的运行时动作
/// （`AppDelegate.applyIdleSpecificActions(level:)`只处理`idle`，`reduced`留给批三）。
enum PowerBench {
    struct Row {
        var level: PowerLevel
        var real: Bool
        var mainThreadWakesPerSecond: Double
        var stepsPerSecond: Double
        var cpuSeconds: Double
        var cpuPercent: Double
    }

    /// 目标节奏（Hz）。`reduced`取现有「减速」机制第一档（`slowDownFactor = 2`）的口径，
    /// `idle`取§1.1写死的5 Hz（`PowerGovernor.idlePhysicsHz`）。
    private static let physicsHz: [PowerLevel: Double] = [.full: 60, .reduced: 30, .idle: PowerGovernor.idlePhysicsHz]
    /// 主线程「唤醒」代理的节奏。`idle`档批二起真的把`CADisplayLink.preferredFrameRateRange`降到
    /// `PowerGovernor.idleDisplayHz`（`AppDelegate.applyIdleSpecificActions(level:)`），这里跟着改；
    /// `reduced`还没有运行时动作，如实按今天的值（`maxRenderFPS`默认60）不变；`frozen`是真行为
    /// （`isPaused = true`之后回调根本不会被调用），如实记0。
    private static let mainThreadHz: [PowerLevel: Double] = [.full: 60, .reduced: 60,
                                                             .idle: PowerGovernor.idleDisplayHz, .frozen: 0]

    static func run(seconds: Double, outputDirectory: String) {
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

        let full = measure(level: .full, seconds: seconds)
        let reduced = measure(level: .reduced, seconds: seconds)
        let idle = measure(level: .idle, seconds: seconds)
        let frozen = measureFrozen(seconds: seconds)
        let rows = [full, reduced, idle, frozen]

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
        md += "- **`reduced`仍是按§1.1目标频率的模拟**：「节能模式」的三个可配速率数字要等批三接设置项才有真实值，\n"
        md += "  本批只接了热压力会把governor决策打到`reduced`这个结论，还没有对应的运行时动作。\n"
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
                        row.level.description, row.real ? "实测" : "模拟",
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
        md += "`reduced`（30 Hz模拟）维持批一的现象没有变——它还没有接运行时动作，此表继续按§1.1目标频率模拟仅供参考。\n"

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
        case .released:
            return ("批一未接线", "—")
        }
    }

    /// `full`/`reduced`/`idle`：真起一条后台线程按目标Hz跑`world.step`，量它的CPU秒；
    /// 同时用调用bench的这条线程（诊断模式下就是应用的真主线程）按`mainThreadHz`睡循环，代理「主线程唤醒」。
    private static func measure(level: PowerLevel, seconds: Double) -> Row {
        let hz = physicsHz[level] ?? 60
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let world = PhysicsWorld(settings: PhysicsSettings(), rng: RandomSource(seed: 20260917))
        _ = world.step(realElapsed: 0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        while world.balloonCount < 3 { _ = world.step(realElapsed: 1.0 / hz, obstacles: obstacles, commands: []) }

        var steps = 0
        var measuredCPU: Double = 0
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
                _ = world.step(realElapsed: realElapsedForStep, obstacles: obstacles, commands: [])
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
        let cpu = measuredCPU
        return Row(level: level, real: level == .full || level == .idle,
                  mainThreadWakesPerSecond: Double(mainWakes) / seconds,
                  stepsPerSecond: Double(steps) / seconds, cpuSeconds: cpu, cpuPercent: cpu / seconds * 100)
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
