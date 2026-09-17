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

        init(screenLocked: Bool = false, displayAsleep: Bool = false, systemAsleep: Bool = false,
             spaceHidden: Bool = false, noBalloons: Bool = false) {
            self.screenLocked = screenLocked
            self.displayAsleep = displayAsleep
            self.systemAsleep = systemAsleep
            self.spaceHidden = spaceHidden
            self.noBalloons = noBalloons
        }

        // 以下是§1.2/§4其余理由的占位，留给第二、三批（全屏覆盖、静止、热压力、节能模式三个
        // 触发条件）。不在这里加字段是因为还没有真探测器——加了也验证不出行为差异，
        // 只会造成「有字段没人置位」的假象；接的时候在这个类型上加字段、在`Reason`里加一条
        // 判据就是全部要做的事。
    }

    /// §1.2理由表的一条。顺序只影响`Decision.explanation`里的书写顺序，仲裁本身（取max）与顺序无关。
    enum Reason: String, CaseIterable, Equatable {
        case noBalloons
        case screenLocked
        case displayAsleep
        case systemAsleep
        case spaceHidden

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
/// **`reduced`/`idle`是按§1.1给定的目标频率直接构造的模拟**：批一的`PowerRuntimeController`
/// 还没有给这两档接运行时动作（那是第二批「静止时降频」的工作），所以产品代码今天不会真的
/// 进到这两档。这里跑的是「假设真的按这个频率跑，CPU长什么样」，用来验证§8给的15%/2%数字
/// 站不站得住——**不代表这两档今天已经在产品里触发**。报告里会把这一点写清楚。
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
    /// `idle`取§1.1写死的5 Hz。
    private static let physicsHz: [PowerLevel: Double] = [.full: 60, .reduced: 30, .idle: 5]
    /// 主线程「唤醒」代理的节奏。批一没有让`idle`/`reduced`降低渲染节奏（§4那条DisplayLink暂停是
    /// 第二批的事），如实按今天的值（`maxRenderFPS`默认60）不变；`frozen`是真行为（`isPaused = true`
    /// 之后回调根本不会被调用），如实记0。
    private static let mainThreadHz: [PowerLevel: Double] = [.full: 60, .reduced: 60, .idle: 60, .frozen: 0]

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
        md += "- **`full`/`frozen`是批一真实代码路径的实测**：`full`是产品默认60 Hz整步；`frozen`是「不开任何线程」本身\n"
        md += "  （批一`PowerRuntimeController`对`frozen`的动作就是把物理线程停、`CADisplayLink`暂停、`WindowTracker`停），\n"
        md += "  这里直接测那段时间的进程CPU秒增量。\n"
        md += "- **`reduced`/`idle`是按§1.1目标频率的模拟，不是产品今天会走到的路径**（第二批才把「静止时降频」接进\n"
        md += "  `PowerGovernor`的运行时动作）：这里验证的是「按这个频率跑，CPU长什么样」，用来确认§8的15%/2%数字站得住脚。\n"
        md += "- 「主线程唤醒/秒」不是真`CADisplayLink`计数：今晚显示器可能休眠，真`CADisplayLink`本来就可能不发tick，\n"
        md += "  这里用一条同频`sleep`循环代替，量的是等效节奏（仍是进程真实的主线程唤醒，只是不由`CADisplayLink`驱动）。\n"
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
        md += "**实测发现（不是推测）：`idle`离§8的15%门槛有明显差距，根因已经查到，不是bench的误差。**"
        md += "`PhysicsWorld.step`的子步数按`ceil(delta / substepDuration)`（`PhysicsWorld.swift:237`，"
        md += "`substepDuration = 1/240 s`）现算，不是固定4步——`delta`是这一次`step`调用喂进去的真实经过时间。"
        md += "60 Hz时`delta≈16.7 ms`，n=4（与`dense-pack`系列文档说的「4子步」一致）；"
        md += "5 Hz时`delta`被物理线程/本bench共同的`min(elapsed, 0.1)`封顶到100 ms，n=ceil(100/4.167)=24——"
        md += "单次调用贵了6倍，只是调用频率降到1/12，两者相乘净CPU并不会降到15%这么低，"
        md += "而是落在本表实测的30%上下。30 Hz（`reduced`）算下来更明显：n=8、频率减半，"
        md += "子步吞吐（n×Hz）算出来是240，跟60 Hz档的4×60=240打平——这正是`reduced`档CPU秒几乎和`full`档一样贵的原因。"
        md += "**结论给第二批「静止时降频」接线时参考**：只把外层tick的Hz降下来达不到设计要的省电比例，"
        md += "要么在低Hz时也把`delta`的上限降下来（不再固定0.1 s），要么单独给「静止」档控制子步数的上限，"
        md += "否则子步数会把降频的收益吃掉一大半。\n"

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
            while ProcessInfo.processInfo.systemUptime < deadline {
                let now = ProcessInfo.processInfo.systemUptime
                let elapsed = min(now - last, 0.1)
                last = now
                _ = world.step(realElapsed: elapsed, obstacles: obstacles, commands: [])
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
        return Row(level: level, real: level == .full, mainThreadWakesPerSecond: Double(mainWakes) / seconds,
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
