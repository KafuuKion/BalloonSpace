import AppKit
import BalloonCore
import BalloonMeshKit
import QuartzCore
import UniformTypeIdentifiers
// 「使用电池时自动启用」节能模式（§5三个触发条件之一）要查"现在是不是在用电池供电"，
// 标准做法是IOKit的电源信息API（只读查询、不需要任何权限）——见`isOnBatteryPower()`。
import IOKit.ps

/// Owned under the App lock. Backend queue readings are published by the physics thread,
/// so the main thread never reads a mutable scene while a birth transaction is running.
struct BirthWorkState {
    private(set) var inFlight = false
    private(set) var backendPending = false

    mutating func begin(commands: [WorldCommand]) {
        inFlight = backendPending || commands.contains(where: PowerGovernor.isSpawnCommand)
    }

    mutating func complete(backendPending: Bool) {
        self.backendPending = backendPending
        inFlight = false
    }

    func isEmptyWorld(hasBalloons: Bool, pendingCommands: [WorldCommand], hasDeferredStartup: Bool) -> Bool {
        !hasBalloons && !hasDeferredStartup && !inFlight && !backendPending
            && !pendingCommands.contains(where: PowerGovernor.isSpawnCommand)
    }
}

/// 图案叠加设置变了之后要不要重建纹理数组/预解析（图案批次5，`AppDelegate.applyOverlaySettings`用）。
///
/// 抽成不依赖`AppDelegate`/`NSWindow`/真实渲染器的纯函数，是为了能在无屏环境下单独验证这条判据——
/// 「哪些字段变化触发哪一步重建」是这次接线里唯一有分支、值得单独钉住的逻辑，其余都是直传赋值。
enum OverlaySettingsSync {
    struct Decision: Equatable {
        /// 图像库变了：要重新栅格化每张图、重建纹理数组（`BalloonRenderer.setPatternImages`）。
        var rebuildTextures: Bool
        /// 图像库、逐类型配置或颜色预设三者之一变了：要重新预解析（`BalloonRenderer.setShapeOverlays`）。
        /// 图像库变了也要重新预解析，因为预解析里的片索引来自`inkSliceOf`，那份映射由
        /// `setPatternImages`重建，旧的预解析会指向错的片。
        var rebuildPrepared: Bool
    }

    private static func sameRenderInputs(_ a: [PatternImage], _ b: [PatternImage]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { old, new in
            old.id == new.id && old.sha256 == new.sha256 &&
            old.pixelWidth == new.pixelWidth && old.pixelHeight == new.pixelHeight &&
            old.isMonochrome == new.isMonochrome && old.hasAlpha == new.hasAlpha
        }
    }

    /// `previous == nil`表示启动路径（没有"上一次"设置可比较），两项都做一次。
    static func decide(previous: AppSettings?, current: AppSettings) -> Decision {
        // Names are editable labels. They never change decoded pixels, slice
        // order, or the prepared overlay data consumed by the renderer.
        let imagesChanged = previous.map {
            !sameRenderInputs($0.patternImages, current.patternImages)
        } ?? true
        let preparedChanged = imagesChanged
            || previous?.shapeOverlays != current.shapeOverlays
            || previous?.colors != current.colors
        return Decision(rebuildTextures: imagesChanged, rebuildPrepared: preparedChanged)
    }
}

/// App生命周期（P3接入 + P6核心）：软体`PhysicsWorld`在物理线程按60 Hz推进，窗口追踪线程提供米制障碍物快照，
/// 主线程按显示刷新把最新世界快照交给`LayerManager`绘制。命令经带锁队列进入物理线程（UI层P4接入时复用）。
/// 启动参数`--measure-tracking <polling|event|auto> <秒>`只跑追踪线程并把CPU占用写到`data/perf/`后退出（Q31实测）。
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let displays = DisplayManager()
    private let tracker = WindowTracker()
    private let layers: LayerManager
    private let presentationEnabled: Bool
    private let worldPersistenceFactory: () -> WorldPersistence
    private lazy var worldPersistence = worldPersistenceFactory()
    private var world: PhysicsWorld!
    #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
    private var r141OwnedRuntime: R141OwnedAppRuntime?
    private var r141SaveError: Error?
    private var r141InputVisible = false
    #endif
    /// The candidate can also supply an explicitly requested App snapshot after its archive is readable.
    private var world2BackendCandidate: World2BackendCandidate?
    /// Cached at startup (before IPC) or released-world reconstruction (under lock). Legacy diagnostics use nil.
    private var world2ConfiguredIslandParallelism: Int?
    private var world2ConfiguredCohortAssemblyParallelism: Bool?
    private var world2ConfiguredSparseBaseValuesBuffered: Bool?
    /// Physics-thread writer. An unsupported command, snapshot, or archive ends this experimental authority for the run.
    private var world2AuthoritativeActive = false
    /// Explicit experiment starts from two fresh balloons and never reads or writes the user's saved world.
    private var world2IsolatedPreview: Bool {
        World2BackendCandidate.isolatedPreviewEnabled(arguments: CommandLine.arguments)
    }
    /// Once a 2.x frame has reached the App, never publish a divergent 1.x shadow frame after a 2.x failure.
    private var world2AuthorityStalled = false
    private var world2AuthorityRequested = true
    /// Main-thread selection used when an unplaced add command becomes a positioned restore command.
    private var nextSpawnGas: GasSpecies = .air
    /// Diagnostic-only reason for an explicit 2.x authority that never published or later stalled.
    private var world2FailureReason: String?
    private var physicsThread: Thread?
    private var running = true
    let lock = NSRecursiveLock()
    var latestObstacles = ObstacleSnapshot.empty
    private var pendingCommands: [WorldCommand] = []
    private var scopedConnectionCommands = ScopedConnectionCommandQueue()
    /// 主线程写、物理线程读，与pendingCommands共用lock；Core静态开关只由物理线程更新。
    private var liquidSurfaceVisibleForPhysics = true
    private var latestSnapshot: WorldSnapshot?
    /// UI identity published with its accepted snapshot; read and written under lock.
    private var latestConnectionScope: AnyObject?
    /// Protected by `lock` with `latestSnapshot`; preserving Q80 mixed gas requires the 2.x archive.
    private var latestWorld2Archive: WorldPersistence.SavedWorld?
    /// Used once when the physics world is rebuilt after release, so a pending asynchronous disk write is not reread.
    private var startupArchiveOverride: WorldPersistence.SavedWorld?
    /// 出生命令分多帧执行，连接必须等计划内气球全部拿到实际新ID后再补。
    /// 三条重建路径都写这一个状态，物理线程在产出快照后按同一顺序完成恢复。
    private struct ConnectionRestoration {
        let saved: WorldPersistence.SavedWorld
        let replacing: Set<BalloonID>
        let restoredCount: Int
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        var startupPromise: WorldPersistence.StartupConnectionPromise? = nil
        #endif
        var sourceGeneration: Int
    }
    private var pendingConnectionRestoration: ConnectionRestoration?
    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    private var ordinaryRestoreAdmission = NC7RestoreAdmission()
    private var ordinarySubmissionRevision: UInt64 = 0
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    private struct SelectedDryPendingRestore {
        let archive: WorldPersistence.SavedWorld
        let settings: AppSettings
        let worldIdentity: ObjectIdentifier?
        let epoch: UUID?
        let publication: UInt64
        let generation: Int
    }
    private var selectedDryPendingRestore: SelectedDryPendingRestore?
    private var selectedDryWorldActive = false
    /// Correlated with world/generation/command admission under the same App lock.
    private var ordinaryGasRouteState = NC7OrdinaryGasRouteState()
    #endif
    #endif
    /// Keep the 1.x replay until the first complete 2.x archive has actually been published. Startup commands are
    /// assembled after configureWorld2Backend, so clearing the replay during configuration would be overwritten.
    private var world2StartupConnectionsInArchive = false
    private var trackingMetrics = WindowTrackingMetrics(mode: .auto, effectiveMode: .polling, sampleRateHz: 0, queryDurationMilliseconds: 0, cpuSeconds: 0, accessibilityTrusted: false)
    private var displayLink: CADisplayLink?
    private var statusItem: NSStatusItem!
    private var statusMetricsItem: NSMenuItem?
    private var appMetricsItem: NSMenuItem?
    private let physicsPublicationMetrics: PhysicsPublicationMeter? = FrameCadenceDiagnostics.enabled ? PhysicsPublicationMeter() : nil
    private var frameCount = 0
    private var fpsSampleStart = ProcessInfo.processInfo.systemUptime
    private var physicsStepDurations: [Double] = []
    private var physicsThreadCPU: Double = 0
    private var physicsMachThread: thread_t = 0
    let settingsStore: SettingsStore
    /// 图案叠加系统出生解析用的应用层随机源（图案批次4，IF-7）。
    ///
    /// **独立于`configureWorld()`里传给`PhysicsWorld`的那份`RandomSource`**：那份决定物理的
    /// 随机序列，参考对照A到E靠的就是它；这一份只喂给`OverlayResolver.resolve`，消耗多少次
    /// 都不影响物理，核心的确定性因此不受影响。用系统随机播种，不需要跨启动可复现。
    private var overlayRNG = RandomSource(seed: UInt64.random(in: UInt64.min...UInt64.max))
    /// 本次运行的构建版本（`Resources/BuildInfo.txt`里的git短号）。
    /// 做成可见的是为了立刻看出「跑的是不是刚打的包」：需求方2026-09-16遇到过「改动已提交但bundle没重新打包，
    /// 于是跑的是旧版本」，从界面上完全看不出来。状态栏菜单与`balloonctl ping`都会报它。
    /// 发行版本号，`CFBundleShortVersionString`加`CFBundleVersion`（例如「0.5.0 (5)」）。
    /// 需求方2026-09-17：option点菜单栏图标看到的那行只有git短号，版本号也要显示进来。
    let appVersion: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "v\(short) (\(build))"
    }()
    let buildRevision: String = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("BuildInfo.txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "未打包" }
        for line in text.split(separator: "\n") where line.hasPrefix("revision=") {
            return String(line.dropFirst("revision=".count))
        }
        return "未知"
    }()
    private let hotkeys = HotkeyManager()
    private var settingsWindow: SettingsWindowController?
    private var customShapeDraftsWindow: CustomShapeDraftLibraryController?
    #if BALLOONSPACE_SVG_FUTURE
    @MainActor private var revisionAuthoringModel: CustomShapeDraftWizardModel?
    @MainActor private var revisionAuthoringBusy = false
    @MainActor private var revisionAuthoringStage = "idle"
    @MainActor private var revisionAuthoringError: String?
    #endif

    private var loadedAssets: [BalloonMeshAsset] = []
    /// Explicit future-profile startup selection. Never auto-import all drafts.
    /// Set before configureWorldState; live revision replacement is not this API.
    var customShapeStartupCandidates: [CustomShapeCandidateStore.Snapshot] = []
    private(set) var customShapeWorldAssetReferences: [String: CustomShapeWorldAssetReference] = [:]
    let performance = PerformanceMonitor()
    lazy var ipc: IPCServer = {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        // Preserve the existing permission identity while keeping Unix sockets
        // independent of the (potentially long) persistent state path.
        return IPCServer(directory: NC7OrdinaryAppCandidate.ipcDirectory)
        #endif
        if NC7OrdinaryAppCandidate.svgFutureSelected { return IPCServer(directory: NC7OrdinaryAppCandidate.supportDirectory) }
        if NC7OrdinaryAppCandidate.selected { return IPCServer(directory: NC7OrdinaryAppCandidate.ipcDirectory) }
        guard world2IsolatedPreview else { return IPCServer() }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent(NC7OrdinaryAppCandidate.applicationSupportName + "/World2Preview", isDirectory: true)
        return IPCServer(directory: base)
    }()
    /// 「中止」后渲染表面被销毁，重启渲染前不再绘制。
    private var renderingSuspended = false
    /// 上一帧的实际间隔（GPU占用换算用）。
    private var lastFrameInterval: Double = 1.0 / 60.0
    /// 「无选择时，对象为最后选择的气球」（需求4.1.4.5）。
    private var lastSelectedID: BalloonID?
    /// 渲染节流（需求4.1.4.1「最大渲染帧率」）：上一次实际绘制的时刻。
    private var lastRenderTime: Double = 0
    /// 「减速」性能警报后行为可多次触发，这里记累计的分频倍数。
    private var slowDownFactor = 1

    override init() {
        layers = LayerManager()
        settingsStore = SettingsStore.shared
        worldPersistenceFactory = { WorldPersistence.shared }
        presentationEnabled = true
        thermalMonitor = ThermalPressureMonitor(temperatureSource: HIDTemperatureSource.shared)
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(patternImageRestored),
            name: PatternImageLibrary.didRestore, object: nil)
    }

    #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE && BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    private var lifecyclePaths: [String] = []
    private var lifecyclePublicationObserver: ((WorldSnapshot) -> Void)?
    init(isolatedSettings: SettingsStore, persistence: WorldPersistence, leaseRoot: URL,
         regions: [DisplayRegion]) throws {
        try NC7StableCheckpoint.requireLifecycleFixture(leaseRoot)
        layers = LayerManager(presentationEnabled: false)
        settingsStore = isolatedSettings
        worldPersistenceFactory = { persistence }
        presentationEnabled = false
        thermalMonitor = ThermalPressureMonitor(temperatureSource: nil)
        super.init()
        displays.installLifecycleFixtureRegions(regions)
        running = false
        currentPowerLevel = .frozen
        powerState.screenLocked = true
        powerRuntime.apply(level: .frozen)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged(_:)),
            name: SettingsStore.didChange, object: settingsStore)
        recordLifecyclePath("construct-no-presentation")
    }
    #endif

    private func recordLifecyclePath(_ path: String) {
        #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE && BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        lock.lock(); lifecyclePaths.append(path); lock.unlock()
        #endif
    }

    // MARK: 节能仲裁（决策184排期批一，`PowerGovernor.swift`）

    /// 喂给`PowerGovernor`的当前系统状态。只有通知回调与`computeNoBalloons()`会写它，
    /// `reevaluatePower()`读它求值——单一写入路径，不需要额外加锁（都在主线程，见`reevaluatePower()`顶部的判断）。
    private var powerState = PowerGovernor.State()
    @MainActor private lazy var applicationEnergySource = ApplicationEnergySourceController(
        ownBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
    /// 「停/起」编排；`Action`闭包在`makePowerRuntimeController()`里接到真正的物理线程/`CADisplayLink`/`WindowTracker`。
    private lazy var powerRuntime = makePowerRuntimeController()
    /// 物理线程「join」的等价物：`Thread`没有公开的join API，改用信号量——停线程前置`running = false`，
    /// 等这个信号量之后再确认旧线程已经跑完当前一轮，才能安全地起新线程（避免短暂的两条线程同时读写`world`）。
    private var physicsThreadDone: DispatchSemaphore?

    // MARK: 节能仲裁批二新增状态（决策184排期批二，`docs/power-saving-design.md`§3/§4）

    /// §3静止判据的状态机；只在物理线程里读写（`observe()`/`reset()`）——保持单一写者，
    /// 跨线程的"该唤醒了"请求走`quietWakeLatch`（下面，`lock`保护），不直接暴露给别的线程改，
    /// 避免两个线程同时改同一个结构体。
    private var quietDetector = QuietMotionDetector()
    /// 由`enqueue(_:)`（可能来自主线程或`IPCServer`的队列）置位，物理线程每轮循环检查一次、
    /// 消费后清零、再对`quietDetector`调用一次`wake()`（`lock`保护，与`pendingCommands`同一把锁）。
    ///
    /// 需求方2026-09-18：这个标志**还要参与档位求值**，见`QuietWakeLatch.effectiveQuiet`——
    /// 只置位不参与求值时，事件入口那一次`reevaluatePower()`读到的仍是物理线程上一轮写的
    /// 「静止」，档位留在`idle`，于是`grabBegin`要等物理线程那1/5秒的一觉睡完才被消费。
    private var quietWakeLatch = QuietWakeLatch()
    /// 打断物理线程那一觉用（需求方2026-09-18「点击气球过零点几秒才跟手」）。
    ///
    /// 物理线程每轮末尾要等到下一个tick才继续，`idle`档那是1/5秒。原来用`Thread.sleep`，
    /// 睡下去就什么也叫不醒；改成可超时的信号量等待之后，`enqueue(_:)`在
    /// `QuietWakeLatch.request()`说「需要叫醒」时发一次信号，把剩下的时间直接跳过。
    /// 超时那条路径与原来的`sleep`等价（同样时长、同样不占CPU），所以`full`档行为逐位不变。
    ///
    /// 信号计数不会堆积：`request()`保证「未消费的唤醒请求至多对应一次未处理的信号」，
    /// 最坏情况是物理线程多跑一轮正常的tick。
    private let physicsWakeSignal = DispatchSemaphore(value: 0)
    /// 障碍物快照出现了一次**不连续**（需求方2026-09-18 第10条）：换算比例、显示器布局或Space变了，
    /// 或追踪线程刚从冻结中恢复。比例和冻结路径同时会调`tracker.resetVelocityHistory()`——同一个不连续，
    /// 物理线程侧的`WindowFrameInterpolator`也必须跟着丢状态，否则它会拿旧比例下的「上一帧呈现位置」
    /// 当新一段插值的起点，把一次比例跳变摊成一段几十帧的假移动。
    /// 与上面那个唤醒闩同一条约定：主线程置位、物理线程消费后清零，`lock`保护。
    /// （合并时改的一处引用：这条原来写的是`pendingQuietWake`，退避轨已把它换成`QuietWakeLatch`。）
    private var pendingObstacleDiscontinuity = false
    /// A tracker sample can be overwritten before the next physics frame or while physics is frozen.
    /// 这里按窗口ID保留目前最明确的一条生命周期原因，物理线程消费时再和当前窗口列表对消。
    private var pendingWindowLifecycleEvents: [Int: WindowLifecycleReason] = [:]
    /// Keep a second reset for a tracker query started after a Space or display-layout change.
    /// A query already in flight may publish old rectangles after the event.
    private var resetObstaclesAfterTrackingTime: Double?
    /// 「有交互进行中」信号之一（§3「没有进行中的交互」：抓取/球皮外力/拖拽/按住持续充放气）。
    /// `enqueue(_:)`按看到的命令Begin/End维护；框选看`router.activeMarquee`，
    /// 物理线程直接读这两处，与`settingsStore.settings.physicsHz`
    /// 同样的既有跨线程只读约定，最坏情况晚一个tick才看到变化，不影响正确性。
    private var gestureCommandActive = false
    /// governor最新求出的档位；物理线程按它决定喂给`world.step`的`realElapsed`该怎么算
    /// （§3「必须处理的一个细节」）。`reevaluatePower()`在主线程写，物理线程每轮循环随
    /// `latestObstacles`一起读，同一把`lock`。
    private var currentPowerLevel: PowerLevel = .full
    /// Last `PowerGovernor` explanation for the level above. Ping reads it; the governor policy is unchanged.
    private var currentPowerExplanation: String = "full：无理由要求降级"
    /// 「安静」是否成立，由物理线程按`quietDetector`的结论写、`reevaluatePower()`读，同一把`lock`——
    /// `powerState`本身保持"只在主线程写"的既有约定不被打破。
    private var allQuietFlag = false
    /// idle专属动作（捕获降频、DisplayLink分频）的去抖：记录上一次真正应用到位的档位。
    /// `PowerRuntimeController.isFrozen`只管"冻结与否"这个二元状态，`idle`这一档本批新增的动作
    /// 需要单独一层去抖，否则每次`reevaluatePower()`都会重复停起追踪线程。
    private var appliedLevel: PowerLevel = .full
    /// 热压力监测（§4，默认关；`PowerPolicy`的参数来自设置，见`settingsChanged`里的回填）。
    /// 只在主线程（通知回调与轮询定时器）读写，不需要跨线程保护。
    ///
    /// 需求方2026-09-18变更：判据从`ProcessInfo.thermalState`档位改成用户输入的温度数值，
    /// 温度由`HIDTemperatureSource.shared`读（IOKit HID 私有接口）。这里注入的是共享实例，
    /// 设置界面的「当前温度」读的是同一个，不会各开一个`IOHIDEventSystemClient`。
    /// **私有接口读不到时不是故障**：`currentTemperatureCelsius()`返回 nil，
    /// `ThermalPressureMonitor`自动回退到变更之前那套档位判据（风险与回退见`TemperatureSource.swift`顶注）。
    private var thermalMonitor: ThermalPressureMonitor
    /// `CADisplayLink.preferredFrameRateRange`：`full`/`reduced`维持现状的60档，`idle`降到接近
    /// 静止画面该有的速率（§4「暂停CADisplayLink」，macOS 14起的API）；`frozen`已经在批一里整条
    /// `isPaused`，不需要再管速率。
    private static let fullFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
    private static let idleFrameRateRange = CAFrameRateRange(minimum: 1, maximum: 10, preferred: Float(PowerGovernor.idleDisplayHz))
    /// §4「热压力」定时兜底复查的间隔：状态没变化时也要靠时间推进本身触发复查
    /// （"持续够久了没有"是累计出来的结论，不能只靠`thermalStateDidChangeNotification`这类边沿事件）。
    ///
    /// 2026-09-18变更后这同时也是**温度采样间隔**：判据改成温度数值之后，
    /// `thermalStateDidChangeNotification`不再够用（温度天天在变，档位可能一直停在`nominal`），
    /// 真正推动判据的是这条定时器。5秒不改成更短：一次采样要跨进程把几十个传感器事件各拷一遍，
    /// 而这是个**省电**功能；机身温度也不是几秒内会跳几十度的量，配合默认30秒的持续时间阈值，
    /// 5秒的分辨率足够（阈值判定最多晚5秒生效）。
    private static let thermalPollIntervalSeconds: TimeInterval = 5

    // MARK: 节能仲裁批三新增状态（决策184排期批三，`docs/power-saving-design.md`§5/§6/§7）

    /// 「使用电池时自动启用」缓存值：IOKit的电源查询有真实成本（不像`isLowPowerModeEnabled`
    /// 那样是一次属性读取），不适合在`reevaluatePower()`里每次都现查——`reevaluatePower()`
    /// 可能被`frameTick()`每帧调用。改成定时轮询（`powerSourcePollIntervalSeconds`）写这个缓存，
    /// `reevaluatePower()`只读缓存。只在主线程读写。
    private var isOnBatteryPowerCached = false
    private static let powerSourcePollIntervalSeconds: TimeInterval = 5

    /// 「冻结并隐藏」的覆盖层隐藏状态去抖（`LayerManager.setOverlayHidden(_:)`），
    /// 与`appliedLevel`（idle/reduced专属速率动作的去抖）分开管，互不影响。
    private var overlayHiddenForPowerSaving = false

    /// §5「降低速率」附带三项降级的去抖，各自独立（用户可以只开其中一项）。
    private var reducedLightingOverrideActive = false
    private var reducedSubdivisionOverrideActive = false
    private var reducedSweepOverrideActive = false

    /// §1.1「released」是否已经把世界丢弃（§7第1点，`teardownWorldForRelease()`/
    /// `reconfigureWorldAfterRelease()`成对维护）。只在主线程读写。
    private var worldReleased = false {
        didSet {
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            settingsWindow?.model.isWorldReleased = worldReleased
            refreshEffectiveTimeScaleReadout()
            #endif
        }
    }

    /// 用户在菜单栏一级点过「释放所有资源」（需求方2026-09-18菜单变更第4项）。
    /// 与设置里那三个节能触发条件并列，作为`PowerGovernor`的又一条理由参与仲裁；
    /// 点「启动渲染」时清掉。只在主线程读写（与`worldReleased`同一条约定）。
    private var manualReleaseRequested = false

    // MARK: 屏幕重配与帧循环看门狗（轨八，需求方2026-09-18 第21条）

    /// 上一次`frameTick(_:)`真正被调用的时刻（`systemUptime`）。看门狗与诊断快照读它。
    private var lastFrameTickAt: Double = ProcessInfo.processInfo.systemUptime
    /// 帧循环看门狗。**必须是`Timer`而不是`CADisplayLink`**：要监视的正是`CADisplayLink`本身
    /// 不再回调这件事，监视器不能与被监视者同生共死。`Timer`挂在主线程run loop上，
    /// 与显示器的存亡无关。
    private var frameLoopWatchdog: Timer?
    /// 看门狗判「帧循环停了」的门限（秒）。`idle`档的`preferredFrameRateRange`最低可到1 Hz
    /// （`idleFrameRateRange`），3秒是它的三倍，留足余量又能在人眼可察觉的时间内自愈。
    static let frameLoopStallSeconds: Double = 3.0
    private var frameLoopStallCount = 0
    /// 屏幕参数变化的去抖：一条通知先排一个延后的工作项，窗口期内再来就取消重排（最后一条为准）。
    /// 口径与`ScreenChangeCoalescer`的纯函数逐条等价。
    private var pendingScreenChange: DispatchWorkItem?
    /// 上一次重配之后的主屏允许区域（米）。下一次重配按它把气球位置映射到新区域；
    /// 几何没变时不动气球（需求方那一次插拔连发四条通知，其中三条几何完全一样）。
    private var lastMainRegion: BoardRect?

    /// 只跑诊断、不进主循环的启动参数。这些模式下必须把激活策略设成`.prohibited`：
    /// `main.swift`默认是`.regular`，诊断模式又在`applyAppearanceSettings()`之前就返回，
    /// 于是会在Dock里冒出来甚至抢走焦点，打扰正在并行工作的人（需求方2026-09-16要求测试一律离屏）。
    private static let diagnosticArguments = [
        "--measure-tracking", "--render-bench", "--render-preview", "--lighting-preview", "--settings-preview",
        "--rope-preview", "--material-preview", "--pattern-stability", "--overlay-preview",
        "--overlay-stability", "--gravity-preview", "--puff-preview", "--power-bench", "--icon-render",
        "--world2-bridge-smoke"
    ]

    /// Normal UI launch options are checked separately from the early-return diagnostic modes.
    static func unknownInteractiveArgument(in arguments: [String]) -> String? {
        let supported: Set<String> = [
            "--debug-menu", NC7OrdinaryAppCandidate.launchArgument, NC7OrdinaryAppCandidate.familiesLaunchArgument, World2BackendCandidate.launchArgument,
            World2BackendCandidate.authorityLaunchArgument,
            World2BackendCandidate.legacyWorld1LaunchArgument,
            World2BackendCandidate.experimentalConnectionsLaunchArgument,
            World2BackendCandidate.experimentalSeedDeferralLaunchArgument,
            World2BackendCandidate.isolatedPreviewLaunchArgument
        ]
        return arguments.dropFirst().first { $0.hasPrefix("--") && !supported.contains($0) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(futurePressureWillSleep(_:)),
            name: NSWorkspace.willSleepNotification, object: nil)
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        do {
            try startR141OwnedRuntime()
            #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
            readyForDocumentOpen = true
            drainDocumentOpens()
            #endif
        }
        catch {
            FileHandle.standardError.write(Data(("BalloonSpace startup failed: \(error)\n").utf8))
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            if !LiquidReleaseBootstrap.isHeadless { NSAlert(error: error).runModal() }
            #endif
            exit(1)
        }
        return
        #endif
        let args = CommandLine.arguments
        if args.contains(where: { AppDelegate.diagnosticArguments.contains($0) }) {
            NSApp.setActivationPolicy(.prohibited)
        }
        if let idx = args.firstIndex(of: "--measure-tracking") {
            let mode = WindowTracker.Mode(rawValue: args.count > idx + 1 ? args[idx + 1] : "auto") ?? .auto
            let seconds = args.count > idx + 2 ? Double(args[idx + 2]) ?? 60 : 60
            runTrackingMeasurement(mode: mode, seconds: seconds)
            return
        }
        if args.contains("--world2-bridge-smoke") {
            do {
                let sample = try World2ProductSmoke.run(assets: loadMeshAssets(), settings: effectivePhysicsSettings)
                print("world2-bridge-smoke shape=round boundary=\(sample.boundaryVertexCount) material=\(sample.materialParticleCount) segments=\(sample.committedSegments) time=\(sample.worldTime)")
                NSApp.terminate(nil)
            } catch {
                FileHandle.standardError.write(Data("BalloonSpace: 2.x产品资产桥接失败：\(error)\n".utf8))
                exit(1)
            }
            return
        }
        #if !BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let idx = args.firstIndex(of: "--render-bench") {
            let counts = (args.count > idx + 1 ? args[idx + 1] : "20,60,200").split(separator: ",").compactMap { Int($0) }
            let out = args.count > idx + 2 ? args[idx + 2] : "data/perf"
            runPhysicsDiagnostic { try RenderPreview.bench(counts: counts, seconds: 10, outputDirectory: out) }
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--power-bench") {
            let seconds = args.count > idx + 1 ? (Double(args[idx + 1]) ?? 5) : 5
            let out = args.count > idx + 2 ? args[idx + 2] : "data/perf"
            runPhysicsDiagnostic { try PowerBench.run(seconds: seconds, outputDirectory: out) }
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--icon-render") {
            let out = args.count > idx + 1 ? args[idx + 1] : "Resources/AppIcon/layers"
            let shape = args.count > idx + 2 ? args[idx + 2] : "rabbit-cookie"
            let colorName = args.count > idx + 3 ? args[idx + 3] : "蓝色"
            let material = args.count > idx + 4 ? args[idx + 4] : "crystal"
            let size = args.count > idx + 5 ? (Int(args[idx + 5]) ?? 1024) : 1024
            runPhysicsDiagnostic { try RenderPreview.renderIcon(shapeName: shape, colorPresetName: colorName, material: material,
                                     sizePixels: size, outputDirectory: out) }
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--settings-preview") {
            let out = args.count > idx + 1 ? args[idx + 1] : "data/assets/settings-preview"
            SettingsPreview.run(outputDirectory: out)
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--material-preview") {
            let out = args.count > idx + 1 ? args[idx + 1] : "data/assets/material-preview"
            let shape = args.count > idx + 2 ? args[idx + 2] : "round"
            runPhysicsDiagnostic { try RenderPreview.materials(outputDirectory: out, shapeName: shape) }
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--overlay-preview") {
            let out = args.count > idx + 1 ? args[idx + 1] : "data/assets/overlay-preview"
            runPhysicsDiagnostic { try RenderPreview.overlayPreview(outputDirectory: out) }
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--pattern-stability") {
            let shape = args.count > idx + 1 ? args[idx + 1] : "round"
            let pattern = args.count > idx + 2 ? args[idx + 2] : "agate"
            runPhysicsDiagnostic { try RenderPreview.patternStability(shapeName: shape, patternName: pattern) }
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--overlay-stability") {
            let shape = args.count > idx + 1 ? args[idx + 1] : "round"
            runPhysicsDiagnostic { try RenderPreview.overlayStability(shapeName: shape) }
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--lighting-preview") {
            let out = args.count > idx + 1 ? args[idx + 1] : "data/assets/lighting-preview"
            runPhysicsDiagnostic { try RenderPreview.lighting(outputDirectory: out) }
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--puff-preview") {
            let dir = idx + 1 < args.count ? args[idx + 1] : FileManager.default.currentDirectoryPath
            let shape = idx + 2 < args.count ? args[idx + 2] : "rabbit-cookie"
            let puffs = idx + 3 < args.count ? (Int(args[idx + 3]) ?? 3) : 3
            runPhysicsDiagnostic { try RenderPreview.puffPreview(outputDirectory: dir, shapeName: shape, puffs: puffs) }
            exit(0)
        }
        if let idx = args.firstIndex(of: "--gravity-preview") {
            let out = args.count > idx + 1 ? args[idx + 1] : "data/assets/gravity-preview"
            runPhysicsDiagnostic { try RenderPreview.gravityRender(outputDirectory: out) }
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--render-preview") {
            let out = args.count > idx + 1 ? args[idx + 1] : "data/assets/render-preview"
            runPhysicsDiagnostic { try RenderPreview.run(outputDirectory: out) }
            NSApp.terminate(nil)
            return
        }
        // 橡皮筋预览（决策150）：逐个松弛量出一张图，同时打印下垂量
        if let idx = args.firstIndex(of: "--rope-preview") {
            let out = args.count > idx + 1 ? args[idx + 1] : "data/assets/rope-preview"
            for slack in [0.0, 0.15, 0.40] { runPhysicsDiagnostic { try RenderPreview.ropePreview(outputDirectory: out, slack: slack) } }
            NSApp.terminate(nil)
            return
        }
        #endif
        // 走到这里说明没有任何诊断模式匹配。此时若命令行里还留着`--`开头的参数，说明是打错或用了这个
        // 二进制不认识的诊断参数——**不能当成正常启动**：那会在屏幕上开出覆盖窗口，打扰正在并行工作的人
        // （2026-09-16就因为旧二进制不认`--gravity-preview`而误启动过一次完整实例）。
        if let unknown = Self.unknownInteractiveArgument(in: args) {
            FileHandle.standardError.write(Data("BalloonSpace: 不认识的参数\(unknown)，不启动界面。诊断模式见AppDelegate.diagnosticArguments\n".utf8))
            NSApp.setActivationPolicy(.prohibited)
            NSApp.terminate(nil)
            return
        }
        applyAppearanceSettings()
        applyDisplaySelection()
        displays.refresh()
        backfillDefaultBalloonSize()
        // 启动时也要按「默认气球大小」定显示比例，否则启动用的是出厂的1/8、而**任何一次**涉及显示的
        // 设置变更（包括拨「仅在主显示器上运行」这个开关本身）都会改用按百分比算出来的那一份，
        // 换算比例整体跳变一次：已有气球的屏幕位置与大小当场变，实测最大横向跳变384.8点。
        // 顺序必须在`refresh()`之后再`refresh()`一次，因为`pointsPerMeter`是在`refresh`里按`displayScale`算的。
        //
        // 决策179 第一次加这两行时炸了（0.10.0 实机一只气球都看不到，已回退成0.10.1）。
        // 真因不在这里，在配置迁移：老配置的「默认气球大小」被`AppSettings.clamped()`钉死在下限0.1%
        // （见决策183 与`clamped()`里的注释），这两行只是第一个把那个0.1%换算出来的地方——
        // 换出来的`pointsPerMeter`是4.96，一只球在屏幕上1.5点宽。哨兵值修好之后这两行才是安全的，
        // `StartupDisplayScaleTests`守着这一条。
        applyDisplayScale()
        displays.refresh()
        configureWorld()
        configureMainMenu()
        configureStatusItem()
        layers.rebuild(displays: displays)

        tracker.pointsToMeters = { [displays] rect in displays.toWorld(rect) }
        tracker.displayRegions = { [displays] in displays.regions }
        tracker.screenProbes = { [weak self] in self?.cachedScreenProbes ?? [] }
        refreshScreenProbeCache()
        tracker.onPointerWindowsUpdate = { [weak self] value in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
                guard self.r141OwnedRuntime == nil else { return }
                #endif
                guard self.layers.updatePointerWindows(value) else { return }
                self.layers.updateClickThrough(at: NSEvent.mouseLocation)
            }
        }
        tracker.onUpdate = { [weak self] obstacles, metrics in
            guard let self else { return }
            self.lock.lock()
            self.notePendingWindowLifecycle(obstacles)
            self.latestObstacles = obstacles
            self.trackingMetrics = metrics
            if let eventTime = self.resetObstaclesAfterTrackingTime, obstacles.timestamp > eventTime {
                self.pendingObstacleDiscontinuity = true
                self.resetObstaclesAfterTrackingTime = nil
            }
            self.lock.unlock()
            // 第一份真窗口表到了，这才让启动气球出生（决策164）
            self.releaseStartupBalloonsIfReady(gotWindowSnapshot: true)
        }
        configureInteraction()
        applyLightingSettings()
        applyOverlaySettings(previous: nil)
        tracker.captureHz = Double(settingsStore.settings.captureHz)
        tracker.boundsInsetPoints = CGFloat(settingsStore.settings.windowBoundsInset)
        tracker.filter = settingsStore.settings.windowObstacleFilter
        tracker.start(mode: trackerMode())
        startPhysicsThread()
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged(_:)),
                                               name: SettingsStore.didChange, object: nil)
        hotkeys.perform = { [weak self] action in self?.runHotkey(action) }
        applyHotkeySettings(settingsStore.settings)
        // 每60秒存一次世界状态（架构4.3）
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.saveWorldState() }
        if settingsStore.settings.launchAtLogin { settingsStore.applyLaunchAtLogin(true) }
        performance.settings = { [weak self] in self?.settingsStore.settings ?? AppSettings() }
        performance.gpuSample = { [weak self] in
            guard let self else { return (0, 1) }
            return (self.layers.renderer?.lastGPUSeconds ?? 0, self.lastFrameInterval)
        }
        performance.performAction = { [weak self] action in self?.applyPerformanceAction(action) }
        performance.overloadChanged = { [weak self] overloaded in self?.enqueue([.setOverloaded(overloaded)]) }
        performance.start()
        configureIPC()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Q34：锁屏、屏幕休眠、会话切换期间暂停物理与绘制（Mission Control无公开通知，不处理）。
        // 决策184排期批一：这六个通知原来共用`pauseForSystem`/`resumeFromSystem`两个选择器，只发
        // `.pause`/`.resume`；现在拆成各自的选择器，每个先置`powerState`里对应的那一位、
        // 再调用同样的`pauseForSystem()`/`resumeFromSystem()`发命令（语义不变，见那两个方法的注释），
        // 最后`reevaluatePower()`——`PowerGovernor`才能按理由表分清「因为哪一条」而不是笼统的一条。
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(displayDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(displayDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(sessionDidResign), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(sessionDidBecomeActive), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(screenDidLock), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(screenDidUnlock), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        // 决策184排期批二：切到别的Space降到idle（§4）、热压力默认关但仍接上判据（§4，新增待办二）。
        ws.addObserver(self, selector: #selector(activeSpaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(checkThermalPressure),
                                               name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        Timer.scheduledTimer(withTimeInterval: AppDelegate.thermalPollIntervalSeconds, repeats: true) { [weak self] _ in
            self?.checkThermalPressure()
        }
        // 决策184排期批三：节能模式「使用电池时自动启用」（§5）。电源状态没有公开的"变了"通知
        // （不像低电量模式有`NSProcessInfoPowerStateDidChange`），只能轮询——理由与轮询间隔见
        // `isOnBatteryPowerCached`的注释。低电量模式本身不轮询：`reevaluatePower()`已经在
        // `frameTick()`里被高频调用，直接现读`ProcessInfo.processInfo.isLowPowerModeEnabled`
        // 成本可忽略，另外挂一条通知让它在被冻结、`frameTick`没有在跑时也能立刻反应。
        isOnBatteryPowerCached = AppDelegate.isOnBatteryPower()
        Timer.scheduledTimer(withTimeInterval: AppDelegate.powerSourcePollIntervalSeconds, repeats: true) { [weak self] _ in
            guard let self else { return }
            let onBattery = AppDelegate.isOnBatteryPower()
            guard onBattery != self.isOnBatteryPowerCached else { return }
            self.isOnBatteryPowerCached = onBattery
            self.reevaluatePower()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(reevaluatePowerFromNotification),
                                               name: NSNotification.Name.NSProcessInfoPowerStateDidChange,
                                               object: nil)
        // 热压力/节能模式相关设置由`PowerPolicy`/`powerState`承载，启动时先按当前设置回填一次
        // （`settingsChanged`之后每次设置变更也会重新回填，见该方法）。
        thermalMonitor.policy = settingsStore.powerPolicy
        rebuildDisplayLink()
        lastMainRegion = DisplayManager.mainRegion(of: displays.regions)
        // 帧循环看门狗（轨八）：`CADisplayLink`绑在某一块显示器上，那块屏没了就不再回调，
        // 而渲染、点击穿透、自检落盘全都挂在它下面。用一条与显示器无关的`Timer`盯着它。
        frameLoopWatchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkFrameLoopWatchdog()
        }
        // Apply the startup application reason after every stoppable runtime resource exists.
        startApplicationEnergySourceMonitoring()
    }

    #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
    private var r141LifecycleObserversInstalled = false
    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    private var r141PowerMonitoringStarted = false
    private var r141PowerSourceTimer: Timer?
    private var r141ThermalTimer: Timer?
    private var r141PowerArbitrating = false
    private var r141PowerReevaluationPending = false
    private var r141AppliedCaptureHz: Double?
    private var r141TrackerFrozen = false
    #endif
    /// Reuses the product's display/settings/tracker startup for launch and resume.
    private func startR141OwnedRuntime(resumingEnergyRelease: Bool = false) throws {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        if LiquidReleaseBootstrap.isHeadless { NSApp.setActivationPolicy(.prohibited) }
        else { applyAppearanceSettings() }
        #else
        NSApp.setActivationPolicy(.prohibited)
        #endif
        applyDisplaySelection(); displays.refresh(); backfillDefaultBalloonSize(); applyDisplayScale(); displays.refresh()
        refreshScreenProbeCache()
        loadedAssets = try loadMeshAssets()
        registeredShapes = [.donut] + loadedAssets.compactMap { BalloonShape(rawValue: $0.shape) }.filter { $0 != .donut }
        let runtime = try R141OwnedAppRuntime(layers: layers, displays: displays, ipc: ipc,
            settings: effectivePhysicsSettings, assets: loadedAssets, customReferences: customShapeWorldAssetReferences)
        tracker.pointsToMeters = { [displays] rect in displays.toWorld(rect) }
        tracker.displayRegions = { [displays] in displays.regions }
        tracker.screenProbes = { [weak self] in self?.cachedScreenProbes ?? [] }
        tracker.captureHz = Double(settingsStore.settings.captureHz)
        tracker.boundsInsetPoints = CGFloat(settingsStore.settings.windowBoundsInset)
        tracker.filter = settingsStore.settings.windowObstacleFilter
        // The native entry returns before legacy tracker wiring. Dock click
        // protection is independent of whether Dock is a physics obstacle.
        tracker.onPointerWindowsUpdate = { [weak self, weak runtime] value in
            DispatchQueue.main.async {
                guard let self, let runtime, self.r141OwnedRuntime === runtime else { return }
                runtime.updatePointerWindows(value)
            }
        }
        tracker.onUpdate = { [weak self, weak runtime] snapshot, metrics in
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            if let self {
                self.lock.lock(); self.latestObstacles = snapshot; self.trackingMetrics = metrics; self.lock.unlock()
            }
            #endif
            runtime?.updateObstacles(snapshot)
        }
        tracker.start(mode: trackerMode())
        r141OwnedRuntime = runtime
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        runtime.nativeResetCountOnLaunch = !resumingEnergyRelease && settingsStore.settings.resetCountOnLaunch
        runtime.nativeStartupBirths = NC7BirthCommandNormalizer.defaultBirths(
            settings: settingsStore.settings, shapes: availableShapes(), colors: settingsStore.balloonColors,
            resolveDecor: { self.resolveOverlayDecor(shape: $0) })
        #endif
        runtime.onPauseChanged = { [weak self, weak runtime] in
            guard let self, let runtime, self.r141OwnedRuntime === runtime,
                  let model = self.settingsWindow?.model else { return }
            let paused = runtime.productMenuState().paused
            if model.isPaused != paused { model.isPaused = paused }
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            self.refreshEffectiveTimeScaleReadout()
            #endif
        }
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        runtime.onEffectiveTimeScaleChanged = { [weak self, weak runtime] in
            guard let self, let runtime, self.r141OwnedRuntime === runtime else { return }
            self.refreshEffectiveTimeScaleReadout()
        }
        #endif
        runtime.onPauseChanged?()
        runtime.onPointerHoldRetired = { [weak self, weak runtime] identity in
            guard let self, let runtime, self.r141OwnedRuntime === runtime else { return }
            self.router.retirePointerHold(identity)
        }
        runtime.onSnapshot = { [weak self] (snapshot: WorldSnapshot) in
            guard let self else { return }
            self.lock.lock(); self.latestSnapshot = snapshot; self.lock.unlock()
            if let scale = self.r141OwnedRuntime?.previewPointsToMeters() {
                self.router.pointsToMeters = scale
            }
            #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
            self.drainDocumentOpens()
            #endif
        }
        runtime.onProductIPC = { [weak self] command, args in
            guard let self else { throw IPCError("App unavailable") }
            return try self.runIPC(command: command, args: args)
        }
        runtime.onProductHotkey = { [weak self] action in self?.runHotkey(action) }
        #if BALLOONSPACE_SVG_FUTURE
        runtime.onProductAuthoringIPC = { [weak self] command, args in
            try MainActor.assumeIsolated {
                guard let self else { throw IPCError("App unavailable") }
                return try self.revisionAuthoringIPC(command, args)
            }
        }
        #endif

        #if BALLOONSPACE_SVG_FUTURE
        runtime.onOwnedOverlayFixture = { [weak self, weak runtime] in
            guard let self, let runtime else { throw IPCError("App unavailable") }
            // The runtime dispatches this diagnostic callback synchronously to main.
            return try MainActor.assumeIsolated {
                try runtime.exerciseOwnedOverlayEdit(store: self.settingsStore)
            }
        }
        #endif
        runtime.onProductUI = { [weak self] visible in
            self?.r141ConfigureVisibleUI(visible)
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            if let self, visible { self.layers.setOverlayHidden(self.overlayHiddenForPowerSaving) }
            #endif
        }
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        runtime.onPowerReady = { [weak self] in self?.reevaluatePower() }
        runtime.onRecoveredFailedWorld = { [weak self, weak runtime] in
            guard let self, let runtime, self.r141OwnedRuntime === runtime else { return }
            self.resetRestoredWorldInput()
        }
        runtime.onStartupCheckpointRefused = { [weak self, weak runtime] preserved in
            guard let self, let runtime, self.r141OwnedRuntime === runtime else { return }
            self.reportRefusedStartupCheckpoint(preserved)
        }
        runtime.onBalloonPowerTransition = { [weak self, weak runtime] in
            guard let self, let runtime, self.r141OwnedRuntime === runtime else { return }
            self.reevaluatePower()
        }
        #endif
        runtime.onProductMenu = { [weak self] action in
            guard let self, let owned = self.r141OwnedRuntime else { throw IPCError("App unavailable") }
            // Reuse the actual product menu factory, target and Objective-C
            // selector. AppKit dispatches it without displaying a popup.
            #if BALLOONSPACE_SVG_FUTURE
            if action.hasPrefix("nozzle:") {
                guard ProcessInfo.processInfo.environment["BALLOON_R141_NOZZLE_PRODUCT"] == "1",
                      owned.productMenuState().paused,
                      let id = Int(action.dropFirst("nozzle:".count)),
                      let snapshot = owned.currentCommandMetadata(),
                      let balloon = snapshot.balloons.first(where: { $0.id == id }) else {
                    throw IPCError("Target nozzle menu requires explicit private paused future run")
                }
                let controller = self.contextMenu
                let priorSnapshot = controller.snapshot, priorSend = controller.send
                let priorWindows = controller.windows, priorPermits = controller.permitsCommand
                controller.snapshot = { snapshot }
                controller.windows = { owned.productMenuState().windows }
                controller.permitsCommand = { owned.permitsProductMenuCommand($0) }
                controller.send = { [weak self] commands in self?.enqueue(commands) }
                defer {
                    controller.snapshot = priorSnapshot; controller.send = priorSend
                    controller.windows = priorWindows; controller.permitsCommand = priorPermits
                }
                let nativeMenu = controller.build(for: id, selection: [id])
                let title = balloon.nozzle.isTied ? L("解开气嘴") : L("气嘴打结")
                guard let leaf = nativeMenu.items.first(where: { $0.title == title }), leaf.isEnabled else {
                    throw IPCError("Existing target nozzle menu leaf missing or disabled")
                }
                let before = owned.productBatchCount()
                nativeMenu.performActionForItem(at: nativeMenu.index(of: leaf))
                let after = owned.productBatchCount()
                guard after > before else { throw IPCError("Existing nozzle menu dispatched no command") }
                return ["dispatched": .bool(true), "target": .number(Double(id)),
                    "title": .string(leaf.title), "tiedBefore": .bool(balloon.nozzle.isTied),
                    "selector": .string(leaf.action.map(NSStringFromSelector) ?? ""),
                    "commandBatches": .number(Double(after-before)), "menuShown": .bool(false),
                    "path": .string("ContextMenuController.build -> actual NSMenu action -> AppDelegate.enqueue -> owned queue")]
            }
            #endif
            let item: NSMenuItem, menu: NSMenu, index: Int
            if action.hasPrefix("nextGas:") {
                let species = String(action.dropFirst("nextGas:".count))
                let menus = self.balloonActionItems().compactMap { $0.submenu }
                guard let existingMenu = menus.first(where: { candidate in
                    candidate.items.contains { $0.action == #selector(self.setNextGasAll(_:)) && ($0.representedObject as? String) == species }
                }), let leaf = existingMenu.items.first(where: {
                    $0.action == #selector(self.setNextGasAll(_:)) && ($0.representedObject as? String) == species
                }) else { throw IPCError("Existing next-content menu leaf missing") }
                item = leaf; menu = existingMenu; index = existingMenu.index(of: leaf)
            } else {
                guard let top = self.balloonActionItems().first(where: { ($0.representedObject as? String) == action }) else {
                    throw IPCError("No existing product menu item for action")
                }
                item = top; menu = NSMenu(title: "BalloonSpace"); menu.autoenablesItems = false
                menu.addItem(top); index = 0
            }
            let before = owned.productBatchCount()
            menu.performActionForItem(at: index)
            let after = owned.productBatchCount()
            guard after > before else { throw IPCError("Native menu action enqueued no product command") }
            return ["dispatched": .bool(true), "title": .string(item.title),
                "action": .string(action), "selector": .string(item.action.map(NSStringFromSelector) ?? ""),
                "commandBatches": .number(Double(after - before)), "menuShown": .bool(false)]
        }
        runtime.onProductSave = { [weak self] in
            guard let self else { throw IPCError("App unavailable") }
            self.saveWorldState()
            if let error = self.r141SaveError { throw error }
        }
        // This startup route returns before the ordinary observer is installed.
        settingsStore.ordinaryUpdateAdmission = { [weak self, weak runtime] settings in
            guard let self else { return }
            try runtime?.validateSettingsUpdate(settings, replacing: self.settingsStore.settings)
        }
        #if BALLOONSPACE_SVG_FUTURE
        settingsStore.ownedSettingsCommit = { [weak runtime] settings in
            guard let runtime else { throw IPCError("Owned runtime unavailable for settings") }
            try runtime.commitProductSettings(settings)
        }
        #endif
        Localization.current = settingsStore.settings.language
        applyLightingSettings()
        applyOverlaySettings(previous: nil)
        runtime.applyCadence(physicsHz: settingsStore.settings.physicsHz,
            maxRenderFPS: settingsStore.settings.maxRenderFPS)
        if !r141LifecycleObserversInstalled {
            NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged(_:)),
                name: SettingsStore.didChange, object: settingsStore)
            let workspace = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                         NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                         NSWorkspace.activeSpaceDidChangeNotification] {
                workspace.addObserver(self, selector: #selector(r141SystemLifecycleChanged(_:)), name: name, object: nil)
            }
            for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
                DistributedNotificationCenter.default().addObserver(self,
                    selector: #selector(r141SystemLifecycleChanged(_:)), name: Notification.Name(name), object: nil)
            }
            NotificationCenter.default.addObserver(self, selector: #selector(r141ScreensChanged),
                name: NSApplication.didChangeScreenParametersNotification, object: nil)
            r141LifecycleObserversInstalled = true
        }
        runtime.start()
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        r141AppliedCaptureHz = nil; r141TrackerFrozen = false
        // An already-running target may freeze/hide the very first frame. Keep
        // settings and source controls reachable even before presentation opens.
        if !LiquidReleaseBootstrap.isHeadless { configureNativeProductMenus() }
        if !r141PowerMonitoringStarted {
            r141PowerMonitoringStarted = true
            isOnBatteryPowerCached = AppDelegate.isOnBatteryPower()
            r141PowerSourceTimer = Timer.scheduledTimer(withTimeInterval: AppDelegate.powerSourcePollIntervalSeconds, repeats: true) { [weak self] _ in
                guard let self else { return }
                let value = AppDelegate.isOnBatteryPower()
                guard value != self.isOnBatteryPowerCached else { return }
                self.isOnBatteryPowerCached = value
                self.reevaluatePower()
            }
            NotificationCenter.default.addObserver(self, selector: #selector(reevaluatePowerFromNotification),
                name: NSNotification.Name.NSProcessInfoPowerStateDidChange, object: nil)
            if !LiquidReleaseBootstrap.isHeadless {
                NotificationCenter.default.addObserver(self, selector: #selector(checkThermalPressure),
                    name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
            }
            MainActor.assumeIsolated { startApplicationEnergySourceMonitoring() }
        }
        r141UpdateThermalPolicy()
        reevaluatePower()
        if !LiquidReleaseBootstrap.isHeadless, settingsStore.settings.launchAtLogin {
            settingsStore.applyLaunchAtLogin(true)
        }
        #endif
    }

    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE || BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
    private func resetRestoredWorldInput() {
        // An ID remembered by the old World may later be assigned to a different balloon.
        lastSelectedID = nil
        colorTargetID = nil
        router.cancelCurrentInteraction(notifyWorld: false)
        contextMenu.endTrackingForWorldReplacement()
        layers.r141UpdatePointerCapture()
    }
    #endif

    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    private func reportRefusedStartupCheckpoint(_ preserved: URL) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("未能恢复上次的世界")
        alert.informativeText = L("应用已打开一个新世界。上次的存档未被改动。") + "\n\n" + preserved.path
        alert.addButton(withTitle: L("继续"))
        alert.addButton(withTitle: L("在 Finder 中显示原存档"))
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting([preserved])
        }
    }
    #endif

    private func r141ConfigureVisibleUI(_ visible: Bool) {
        precondition(Thread.isMainThread)
        if !visible {
            layers.invalidateFuturePressure()
            // Queue matching Ends while the visible router still owns its world input.
            router.cancelCurrentInteraction()
            router.captureEverything = false
            r141InputVisible = false
            if let backgroundClickMonitor { NSEvent.removeMonitor(backgroundClickMonitor) }
            backgroundClickMonitor = nil
            if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
            flagsMonitor = nil
            if let localFlagsMonitor { NSEvent.removeMonitor(localFlagsMonitor) }
            localFlagsMonitor = nil
            hotkeys.stop()
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            if !LiquidReleaseBootstrap.isHeadless { configureNativeProductMenus() }
            #else
            statusItem?.isVisible = false
            NSApp.mainMenu = nil
            #endif
            applyDockActivationPolicy()
            return
        }
        r141InputVisible = true
        applyAppearanceSettings()
        layers.router = router
        router.snapshot = { [weak self] in
            guard let self else { return nil }
            return self.r141OwnedRuntime?.productInputSnapshot(self.currentSnapshot())
        }
        router.selectedIDsForInput = { [weak self] in self?.r141OwnedRuntime?.productBalloonIDs() }
        router.isCurrentWorldPresented = { [weak self] in self?.r141OwnedRuntime?.isCurrentWorldPresented() ?? false }
        router.allowsNewPointerHold = { [weak self] in self?.r141OwnedRuntime?.allowsNewPointerHold() ?? false }
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        router.toWorld = { [displays] point in displays.toWorld(point) }
        router.pointsToMeters = 1 / displays.pointsPerMeter
        #else
        router.toWorld = { [weak self] point in self?.r141OwnedRuntime?.previewWorldPoint(point) ?? .zero }
        #endif
        router.send = { [weak self] commands in
            guard let self, self.r141InputVisible else { return }
            if commands.count == 1, case let .grabMove(point) = commands[0],
               let gesture = self.router.pressureGestureIdentity, let runtime = self.r141OwnedRuntime {
                runtime.offerOrdinaryGrabMove(point, gesture: gesture)
                return
            }
            for command in commands {
                switch command {
                case let .grabBegin(id, _): self.lastSelectedID = id
                case let .selectionChanged(ids): if let last = ids.last { self.lastSelectedID = last }
                default: break
                }
            }
            self.enqueue(commands, startupGeneration: nil, pressureGesture: self.router.pressureGestureIdentity)
        }
        // Reuse the existing clipped/occlusion-aware LayerManager rope hit route.
        // Hit testing follows the draw; menu actions and drag lifetime follow the accepted World.
        layers.connectionHitState = { [weak self] in
            self?.r141OwnedRuntime?.productConnectionHitState() ?? .init(snapshot: nil, scope: nil)
        }
        router.connectionState = { [weak self] in
            self?.r141OwnedRuntime?.productConnectionState() ?? .init(snapshot: nil, scope: nil)
        }
        router.connectionScope = { [weak self] in self?.r141OwnedRuntime?.productConnectionState().scope }
        router.beginConnectionDrag = { [weak self] request in
            guard let self, self.r141InputVisible else { return false }
            return self.r141OwnedRuntime?.beginProductConnectionDrag(request) ?? false
        }
        router.moveConnectionDrag = { [weak self] point, scope in
            self?.r141OwnedRuntime?.moveProductConnectionDrag(point, scope: scope)
        }
        router.endConnectionDrag = { [weak self] scope, cancelled in
            self?.r141OwnedRuntime?.endProductConnectionDrag(scope: scope, cancelled: cancelled)
        }
        router.bindings = settingsStore.settings.interactionBindings
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        router.onMarquee = { [weak self] rect in
            guard let self else { return }
            self.layers.showMarquee(rect, displays: self.displays)
        }
        #else
        router.onMarquee = { [weak self] rect in self?.layers.r141SetPreviewMarquee(rect) }
        #endif
        router.openContextMenu = { [weak self] id, selection, point, done in
            guard let self, self.r141InputVisible, let runtime = self.r141OwnedRuntime else { done(); return }
            // Removal can start between mouse-down and menu presentation.
            let available = Set(runtime.productBalloonIDs(selectedOnly: false))
            let surviving = selection.filter { available.contains($0) }
            guard let first = surviving.first else { done(); return }
            let representative = id.flatMap { surviving.contains($0) ? $0 : nil } ?? first
            self.contextMenu.show(for: representative, selection: surviving, at: point, onClose: done)
        }
        router.onMenuClosed = { [weak self] in self?.layers.r141UpdatePointerCapture() }
        contextMenu.send = { [weak self] commands in
            guard let self, self.r141InputVisible else { return }
            self.enqueue(commands)
        }
        contextMenu.openSettings = { [weak self] in
            DispatchQueue.main.async { [weak self] in self?.openSettings() }
        }
        contextMenu.snapshot = { [weak self] in self?.currentCommandTargetSnapshot() }
        contextMenu.readSubmittedDecor = { [weak self] in self?.r141OwnedRuntime?.productSubmittedBalloonDecor($0) }
        contextMenu.readSubmittedSizeMultiplier = { [weak self] in self?.r141OwnedRuntime?.productSubmittedBalloonSizeMultiplier($0) }
        contextMenu.readSubmittedRetreatDisabled = { [weak self] in self?.r141OwnedRuntime?.productSubmittedRetreatDisabled($0) }
        contextMenu.connectionState = router.connectionState
        contextMenu.connectionScope = router.connectionScope
        router.openConnectionMenu = { [weak self] connection, scope, point, done in
            guard let self, self.r141InputVisible else { done(); return }
            self.contextMenu.showConnection(connection, scope: scope, at: point,
                worldPoint: self.router.toWorld(point), endpointTolerance: 6 * self.router.pointsToMeters,
                onClose: done)
        }
        contextMenu.sendScopedConnectionCommand = { [weak self] command, scope in
            guard let self, self.r141InputVisible, let runtime = self.r141OwnedRuntime else { return }
            do { try runtime.submit([command], connectionScope: scope) }
            catch { NSLog("R16 connection command rejected: %@", String(describing: error)) }
        }
        contextMenu.reconnectConnection = { [weak self] request in
            guard let self, let id = request.connection.id else { return }
            self.contextMenu.sendScopedConnectionCommand?(
                .reconnectConnectionToWindowEdge(connectionID: id, windowID: request.windowID,
                    anchor: request.anchor), request.scope)
        }
        contextMenu.permitsCommand = { [weak self] command in
            guard let self, self.r141InputVisible else { return false }
            return self.r141OwnedRuntime?.permitsProductMenuCommand(command) ?? false
        }
        contextMenu.pauseState = { [weak self] in self?.r141OwnedRuntime?.productMenuState().paused ?? true }
        contextMenu.setPaused = { [weak self] value in
            guard let self, self.r141InputVisible else { return }
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            guard let runtime = self.r141OwnedRuntime else { return }
            self.setNativeProductPaused(value, runtime: runtime)
            #else
            self.r141OwnedRuntime?.setProductPaused(value)
            #endif
        }
        contextMenu.windows = { [weak self] in self?.r141OwnedRuntime?.productMenuState().windows ?? [] }
        contextMenu.maxBalloonCount = { [weak self] in self?.r141OwnedRuntime?.productMenuState().maxBalloonCount ?? 0 }
        contextMenu.readSubmittedAutoInflate = { [weak self] in self?.r141OwnedRuntime?.productSubmittedAutoInflate($0) }
        contextMenu.shapes = { [weak self] in self?.registeredShapes ?? [] }
        contextMenu.shapeName = { [weak self] shape in self?.placementShapeName(shape) ?? shape.displayName }
        contextMenu.gasEntries = { [weak self] next in
            self?.gasMenuEntries(nextContents: next) ?? MenuStructure.gasMenuEntries(nextContents: next)
        }
        contextMenu.colors = { [weak self] in self?.settingsStore.balloonColors ?? BalloonColor.presets }
        contextMenu.pickCustomColor = { [weak self] id in self?.pickColor(for: id) }
        contextMenu.resolveDecor = { [weak self] shape in self?.resolveOverlayDecor(shape: shape) ?? .none }
        contextMenu.overlayConfig = { [weak self] shape in self?.settingsStore.settings.shapeOverlays[shape.rawValue] }
        contextMenu.resolveDecorForSelection = { [weak self] shape, selection in
            self?.resolveOverlayDecor(shape: shape, selection: selection) ?? .none
        }
        // The normal product installs these in configureInteraction, which this
        // candidate does not enter. Keep held puff direction changes connected.
        if flagsMonitor == nil {
            flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
                guard let self, self.r141InputVisible else { return }
                let pressureDelivery = MainActor.assumeIsolated { self.futurePressureHost?.captureAuxiliary(event) }
                self.layers.r141RecordModifierChange(event.modifierFlags)
                self.router.flagsChanged(event.modifierFlags, timestamp: event.timestamp)
                MainActor.assumeIsolated { pressureDelivery?() }
            }
        }
        if localFlagsMonitor == nil {
            localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
                guard let self, self.r141InputVisible else { return event }
                let pressureDelivery = MainActor.assumeIsolated { self.futurePressureHost?.captureAuxiliary(event) }
                self.layers.r141RecordModifierChange(event.modifierFlags)
                self.router.flagsChanged(event.modifierFlags, timestamp: event.timestamp)
                MainActor.assumeIsolated { pressureDelivery?() }
                return event
            }
        }
        if backgroundClickMonitor == nil {
            backgroundClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseUp]) { [weak self] event in
                guard let self, self.r141InputVisible else { return }
                if event.type == .leftMouseUp || event.type == .rightMouseUp {
                    if self.router.endHoldFromOtherApp(at: event.timestamp, rightButton: event.type == .rightMouseUp) {
                        self.layers.r141UpdatePointerCapture()
                    }
                } else {
                    self.router.backgroundClick(for: event)
                }
            }
        }
        if let scale = r141OwnedRuntime?.previewPointsToMeters() {
            router.pointsToMeters = scale
        }
        hotkeys.perform = { [weak self] action in
            guard let self, self.r141InputVisible else { return }
            self.runHotkey(action)
        }
        applyHotkeySettings(settingsStore.settings)
        refreshR141Menus()
    }

    private func refreshR141Menus() {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        if !LiquidReleaseBootstrap.isHeadless { configureNativeProductMenus() }
        #else
        guard r141InputVisible else { return }
        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            statusItem.button?.image = AppDelegate.statusBarIcon()
            statusItem.button?.toolTip = "BalloonSpace R141"
        }
        func controls() -> NSMenu {
            let menu = NSMenu(title: "BalloonSpace R141")
            let hotkeyNames = Set([HotkeyAction.inflateAllToMax.rawValue])
            for item in balloonActionItems() where hotkeyNames.contains(item.representedObject as? String ?? "") || item.action == #selector(inflateAll) || item.action == #selector(deflateAllOnce) || item.action == #selector(deflateAllToEmpty) {
                if item.action == #selector(inflateAll) { item.keyEquivalent = "i" }
                if item.action == #selector(deflateAllToEmpty) { item.keyEquivalent = "e" }
                menu.addItem(item)
            }
            let additions = NSMenu(title: L("新增气球"))
            additions.autoenablesItems = false
            for item in addBalloonItems() { additions.addItem(item) }
            menu.addItem(MenuStructure.submenuParent(L("新增气球"), submenu: additions, enabled: true))
            menu.addItem(menuItem(L("移除全部气球"), #selector(removeAllBalloons), ""))
            menu.addItem(.separator())
            menu.addItem(menuItem(L("暂停") + "/" + L("解除暂停"), #selector(r141ToggleOwnedPause), "p"))
            menu.addItem(menuItem(L("保存当前状态"), #selector(r141SaveOwnedFromMenu), "s"))
            menu.addItem(menuItem(L("设置…"), #selector(openSettings), ","))
            menu.addItem(menuItem(L("隐藏气球"), #selector(r141HideOwnedPreview), ""))
            menu.addItem(menuItem(L("退出 BalloonSpace") + " R141", #selector(quit), "q"))
            return menu
        }
        statusItem.menu = controls(); statusItem.isVisible = settingsStore.settings.showMenuBarIcon
        let main = NSMenu(); let item = NSMenuItem(title: "BalloonSpace R141", action: nil, keyEquivalent: "")
        item.submenu = controls(); main.addItem(item); NSApp.mainMenu = main
        #endif
    }
    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    /// Same normal product menu factories as the 1.2.2 lifecycle, with current actions.
    private func configureNativeProductMenus() {
        configureMainMenu()
        if statusItem == nil { configureStatusItem() }
        else { statusItem?.menu?.delegate = self; rebuildStatusMenu() }
        statusItem?.isVisible = settingsStore.settings.showMenuBarIcon
        applyDockActivationPolicy()
    }
    #endif
    @objc private func r141SystemLifecycleChanged(_ note: Notification) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.r141SystemLifecycleChanged(note) }
            return
        }
        var interruptsInput = false
        switch note.name {
        case NSWorkspace.activeSpaceDidChangeNotification:
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            if layers.nativeDesktopRequested, !layers.isOnActiveSpace, router.isActive {
                // This Space has no desktop surface to deliver the matching release.
                layers.invalidateFuturePressure()
                router.cancelCurrentInteraction()
            }
            #endif
            // The previous Space's window table cannot own a new press here.
            r141OwnedRuntime?.updatePointerWindows(.unavailable(at: ProcessInfo.processInfo.systemUptime))
            return
        case NSWorkspace.screensDidSleepNotification:
            powerState.displayAsleep = true
            interruptsInput = true
        case NSWorkspace.screensDidWakeNotification:
            powerState.displayAsleep = false
        case NSWorkspace.sessionDidResignActiveNotification:
            powerState.systemAsleep = true
            interruptsInput = true
        case NSWorkspace.sessionDidBecomeActiveNotification:
            powerState.systemAsleep = false
        case Notification.Name("com.apple.screenIsLocked"):
            powerState.screenLocked = true
            interruptsInput = true
        case Notification.Name("com.apple.screenIsUnlocked"):
            powerState.screenLocked = false
        default: return
        }
        // A resume notification can arrive after input is already available.
        // Only entering an interruption retires the active input here.
        if interruptsInput {
            layers.invalidateFuturePressure()
            router.cancelCurrentInteraction()
        }
        r141RefreshSystemSuspension()
    }
    private func r141RefreshSystemSuspension() {
        let s = settingsStore.settings
        let enabled = s.idlePowerSavingEnabled && s.powerSavingScreenLockEnabled
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        reevaluatePower()
        #else
        r141OwnedRuntime?.setSystemSuspended(enabled && (powerState.displayAsleep || powerState.systemAsleep || powerState.screenLocked))
        #endif
    }
    @objc private func r141ScreensChanged() {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        let nextProbes = sampleScreenProbes()
        if r141OwnedRuntime != nil, layers.nativeDesktopRequested, layers.pointerMappingReady,
           !nextProbes.isEmpty, nextProbes == cachedScreenProbes {
            let report = layers.debugSurfaceReport
            if !DisplayManager.needsFallbackRestart(screenCount: nextProbes.count,
                                                   regionCount: displays.regions.count,
                                                   surfaceCount: report.count,
                                                   allSurfacesHaveDevice: report.allHaveDevice) {
                return
            }
        }
        #endif
        r141OwnedRuntime?.beginDisplayMappingChange()
        layers.invalidateFuturePressure()
        router.cancelCurrentInteraction()
        applyDisplaySelection(); applyDisplayScale(); displays.refresh()
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        cachedScreenProbes = nextProbes
        #else
        refreshScreenProbeCache()
        #endif
        tracker.resetVelocityHistory()
        do {
            try r141OwnedRuntime?.refreshDisplayMapping()
            try r141OwnedRuntime?.refreshPresentation(rebuildDesktop: true)
        }
        catch { NSLog("R141 screen update failed: %@", String(describing: error)) }
    }
    @objc private func r141ToggleOwnedPause() {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        togglePause()
        #else
        r141OwnedRuntime?.togglePaused()
        #endif
    }
    @objc private func r141SaveOwnedFromMenu() { saveWorldState() }
    @objc private func r141HideOwnedPreview() { try? r141OwnedRuntime?.setPreviewVisible(false) }
    #endif

    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    private var ordinaryTerminationState = OrdinaryReleaseCoordinator.TerminationState.unprepared

    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        let userQuit = requestingUserQuit
        requestingUserQuit = false
        #endif
        #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
        if let drafts = customShapeDraftsWindow, !LiquidReleaseBootstrap.isHeadless {
            guard !drafts.isSavingDraft else { return .terminateCancel }
            if drafts.hasUnsavedDrafts {
                let alert = NSAlert()
                alert.messageText = L("舍弃未保存的修改？")
                alert.informativeText = L("已保存的草稿会保留，当前未保存的修改会被舍弃。")
                alert.addButton(withTitle: L("继续编辑"))
                alert.addButton(withTitle: L("舍弃修改"))
                guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            }
        }
        #endif
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        r141OwnedRuntime?.beginTermination()
        do {
            if let warning = try r141OwnedRuntime?.saveForTermination() {
                FileHandle.standardError.write(Data(("R141 quit: \(warning)\n").utf8))
                #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
                if userQuit, !LiquidReleaseBootstrap.isHeadless {
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = L("当前世界未保存")
                    alert.informativeText = L("模拟已停止。退出不会保存本次修改，也不会覆盖已有存档。")
                    alert.addButton(withTitle: L("取消"))
                    alert.addButton(withTitle: L("不保存并退出"))
                    guard alert.runModal() == .alertSecondButtonReturn else {
                        r141OwnedRuntime?.cancelTermination()
                        return .terminateCancel
                    }
                }
                #endif
            }
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            try NC7StableCheckpoint.drain()
            #endif
        }
        catch {
            r141OwnedRuntime?.cancelTermination()
            FileHandle.standardError.write(Data(("R141 save failed; quit canceled: \(error)\n").utf8))
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            if !LiquidReleaseBootstrap.isHeadless { NSAlert(error: error).runModal() }
            #endif
            return .terminateCancel
        }
        tracker.stop()
        r141OwnedRuntime?.stop()
        return .terminateNow
        #else
        return prepareApplicationTermination()
        #endif
    }
    private func prepareApplicationTermination() -> NSApplication.TerminateReply {
        recordLifecyclePath("prepareApplicationTermination")
        lock.lock(); let heldFailure = ordinaryCheckpointFailure; lock.unlock()
        if let heldFailure {
            enterOrdinaryCheckpointQuarantine(heldFailure)
            return .terminateCancel
        }
        // Never hold App lock while joining: publication needs that lock to finish.
        // Only the physics producer is stopped here; other cleanup waits for approval.
        let wasRunning = running
        stopPhysicsThreadForPowerSaving()
        lock.lock()
        // A publication refusal may have arrived during the join.
        if let failure = ordinaryCheckpointFailure {
            lock.unlock()
            enterOrdinaryCheckpointQuarantine(failure)
            return .terminateCancel
        }
        let joined = world.map { OrdinaryReleaseCoordinator.JoinedContext(epoch: $0.ordinaryWorldEpoch,
            publication: latestSnapshot?.ordinaryPublication ?? 0,
            producerJoined: !running && physicsThread == nil && physicsThreadDone == nil) }
        let outcome = OrdinaryReleaseCoordinator.prepareTermination(context: joined,
            alreadyReleased: worldReleased, settings: settingsStore.settings,
            state: &ordinaryTerminationState, heldFailure: ordinaryCheckpointFailure,
            commit: { try NC7StableCheckpoint.commitForRelease(context: $0, settings: $1) })
        lock.unlock()
        if case let .blocked(reason) = outcome {
            lock.lock()
            if case let .commitFailed(message) = reason { ordinaryCheckpointHold.latch(.storageUncertain(message)) }
            ordinaryLifecycleBlock = "退出已取消：检查点未完成，当前世界与待处理命令已保留；\(reason)"
            currentPowerExplanation = ordinaryLifecycleBlock!
            lock.unlock()
            // Preserve pending commands, admission, layers and startup generation.
            // Frozen/paused producers remain stopped; an active producer resumes.
            if case let .commitFailed(message) = reason {
                enterOrdinaryCheckpointQuarantine(.storageUncertain(message))
            } else if wasRunning { startPhysicsThread() }
            NSLog("NC7 quit canceled; live world retained: %@", String(describing: reason))
            return .terminateCancel
        }
        // Final storage check is still cancelable. No post-approval drain may exit.
        do { try NC7StableCheckpoint.drain() }
        catch {
            ordinaryTerminationState = .unprepared
            enterOrdinaryCheckpointQuarantine(.storageUncertain(String(describing: error)))
            return .terminateCancel
        }
        return .terminateNow
    }
    #endif

    func applicationWillHide(_ notification: Notification) {
        layers.invalidateFuturePressure()
        router.cancelCurrentInteraction()
    }
    @objc private func futurePressureWillSleep(_ notification: Notification) {
        let retired = layers.futurePressureCancellation.revoke()
        if Thread.isMainThread { layers.retireFuturePressure(cancelledEpoch: retired) }
        else { DispatchQueue.main.async { [weak self] in self?.layers.retireFuturePressure(cancelledEpoch: retired) } }
    }
    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self, name: NSWorkspace.willSleepNotification, object: nil)

        layers.invalidateFuturePressure()
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        r141OwnedRuntime?.stop()
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        r141PowerSourceTimer?.invalidate(); r141PowerSourceTimer = nil
        r141ThermalTimer?.invalidate(); r141ThermalTimer = nil
        MainActor.assumeIsolated { applicationEnergySource.stop() }
        do { try LiquidReleaseBootstrap.closeStorageIfNeeded() }
        catch { FileHandle.standardError.write(Data(("BalloonSpace storage close failed: \(error)\n").utf8)) }
        #endif
        return
        #endif
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        // Termination is no longer cancelable here. Never report an unprepared
        // shutdown as a successful checkpoint, and never commit/cancel twice.
        let cleaned = OrdinaryReleaseCoordinator.completeTermination(state: &ordinaryTerminationState) {
            self.finishApplicationTermination()
        }
        if !cleaned { NSLog("NC7 termination cleanup skipped: no new prepared termination") }
        #else
        saveWorldState()
        finishApplicationTermination()
        #endif
    }

    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    /// Storage quarantine is intentionally not an in-process recovery path.
    /// Keep the only live accepted state and every pending command frozen.
    private func enterOrdinaryCheckpointQuarantine(_ incoming: OrdinaryPersistenceFailure) {
        recordLifecyclePath("enterOrdinaryCheckpointQuarantine")
        precondition(Thread.isMainThread)
        lock.lock()
        let failure = ordinaryCheckpointHold.latch(incoming)
        let showNotice = ordinaryCheckpointHold.claimNotice()
        lock.unlock()
        // Called without App lock: stop/join can finish its final publication.
        powerRuntime.apply(level: .frozen)
        lock.lock()
        currentPowerLevel = .frozen
        currentPowerExplanation = "保存受阻：状态仅在内存，世界已冻结，新变更已阻止"
        lock.unlock()
        layers.powerLevel = .frozen
        let notice = "保存受阻 · 状态仅在内存 · 已冻结"
        statusMetricsItem?.title = notice
        appMetricsItem?.title = notice
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        // Offscreen candidate runs must never present a modal dialog over the
        // user's desktop. Preserve the same freeze/quarantine behavior and
        // send the actionable detail to the process log (stderr when launched
        // with the candidate runbook's log redirection).
        let logLine = "R141 checkpoint quarantine: \(failure.description)\n"
        fputs(logLine, stderr)
        if let data = logLine.data(using: .utf8) {
            let logURL = R141OwnedAppRuntime.output.deletingLastPathComponent().appendingPathComponent("R141-offscreen.log")
            if let handle = try? FileHandle(forWritingTo: logURL) {
                try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                try? data.write(to: logURL, options: .atomic)
            }
        }
        return
        #endif
        guard showNotice && presentationEnabled else { return }
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "保存受阻：当前状态仅在内存中"
            alert.informativeText = "世界已冻结，待处理命令已保留，新变更和自动保存已暂停。" + failure.storageExplanation
                + "目前没有安全的进程内恢复路径。请保持应用打开，强制退出或崩溃可能丢失尚未确认保存的状态。\n\n" + failure.description
            alert.addButton(withTitle: "保持冻结")
            alert.runModal()
        }
    }
    #endif

    private func finishApplicationTermination() {
        if presentationEnabled {
            MainActor.assumeIsolated { applicationEnergySource.stop() }
            ipc.stop()
        }
        running = false
        lock.lock()
        startupTransfer.cancel()
        birthWork = BirthWorkState()
        lock.unlock()
        displayLink?.invalidate()
        frameLoopWatchdog?.invalidate()
        pendingScreenChange?.cancel()
        tracker.stop()
    }

    // MARK: 世界与物理线程

    private var colorTargetID: BalloonID?
    /// 已注册资产的形状（出生时按形状选择）。
    private var registeredShapes: [BalloonShape] = []
    private var registeredCustomShapeNames: [String: String] = [:]
    /// 交互（P4）。
    private let router = InputRouter()
    // Future seam: nil by default; install only with verified responder/router hooks.
    private var futurePressureHost: AppKitPressureHost<BalloonID>? {
        layers.futurePressureHost
    }
    private let contextMenu = ContextMenuController()
    private var mouseMonitor: Any?
    private var backgroundClickMonitor: Any?
    private var flagsMonitor: Any?
    private var localFlagsMonitor: Any?

    private func configureWorld() {
        do { try configureWorldState() }
        catch {
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            NC7StableCheckpoint.failClosed(error)
            #else
            FileHandle.standardError.write(Data(("World configuration failed: \(error)\n").utf8))
            exit(EXIT_FAILURE)
            #endif
        }
    }
    private func configureWorldState() throws {
        recordLifecyclePath("configureWorld")
        worldConfiguredAt = Date()
        let initialSettings = NC7AppliedSettings(settings: settingsStore.settings)
        let assets = try loadMeshAssets()
        let available = assets.compactMap { BalloonShape(rawValue: $0.shape) }.filter { settingsStore.enabledShapes.contains($0) }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        // Restore the admitted world directly. Spawn toggles do not change its catalog,
        // colors or indices, and no legacy startup normalization runs in this profile.
        let saved = settingsStore.settings.resetCountOnLaunch ? nil : worldPersistence.load()
        #else
        let saved: WorldPersistence.SavedWorld?
        if world2IsolatedPreview || settingsStore.settings.resetCountOnLaunch { saved = nil }
        else if let previous = worldPersistence.load() {
            saved = try WorldPersistence.startupArchiveForCustomAssets(from: previous,
                available: available.isEmpty ? assets.compactMap { BalloonShape(rawValue: $0.shape) } : available,
                colors: settingsStore.balloonColors, limit: settingsStore.settings.maxBalloonCount,
                references: customShapeWorldAssetReferences)
        } else { saved = nil }
        #endif
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do {
            try NC7StableCheckpoint.validateStartupPlan(saved, settings: initialSettings.settings)
            #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
            _ = try NC7OrdinaryGasProductFactory.startup(saved, settings: initialSettings.settings,
                selection: NC7OrdinaryAppCandidate.preparedWorldSelection)
            #endif
            let selectedRoute = try SelectedDryAppInstallGate.routesSelected(saved)
            if let saved, !selectedRoute {
                let commands = WorldPersistence.restoreCommands(from: saved,
                    available: assets.compactMap { BalloonShape(rawValue: $0.shape) },
                    colors: settingsStore.balloonColors, limit: initialSettings.settings.maxBalloonCount)
                try NC7StableValidation.demand(commands.count == saved.balloons.count, "Incomplete startup archive commands")
            }
        } catch { throw error }
        startupArchivePrepared = true
        #endif
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let saved, saved.version == SelectedDryAppBridge.version {
            lock.lock()
            do { try stageSelectedDryRestore(saved, settings: initialSettings.settings, assets: assets) }
            catch { lock.unlock(); throw error }
            lock.unlock()
            return
        }
        #endif
        world = try NC7OrdinaryWorldConstruction.makeRoutedWorld(settings: initialSettings.physics,
                             rng: RandomSource(seed: UInt64(Date().timeIntervalSince1970)))
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        ordinaryMaterialState = world.ordinaryMaterialCommandState
        settingsStore.ordinaryUpdateAdmission = { [weak self] settings in
            try self?.validateOrdinarySettingsUpdate(settings)
        }
        do { ordinaryFluidSession = try OrdinaryFluidAppBridge.mintIfSelected(world: world, archive: saved) }
        catch { throw error }
        #endif
        configureWorld2Backend(assets: assets, startupArchive: saved)
        startupArchiveOverride = saved
        lock.lock()
        latestObstacles = ObstacleSnapshot(timestamp: 0, displays: displays.regions, windows: [])
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        ordinarySubmittedSettings = initialSettings.settings
        #endif
        pendingCommands.append(contentsOf: assets.map { WorldCommand.registerMesh($0) })
        registeredShapes = assets.compactMap { BalloonShape(rawValue: $0.shape) }
        loadedAssets = assets
        // **出生要等第一份真窗口表**（决策164）。原来这里紧接着就把启动气球压进队列，
        // 而`tracker.start`还没调用、第一份快照要等一个采样周期才回调，于是这段时间里
        // `spawnPosition`看到的`windows`是空的，那64次过滤全部通过、第一个随机点直接返回——
        // 气球就生在窗口里。实测出生穿透384到711 mm、单帧质心位移492 mm（合29.5 m/s）,
        // 比「窗口表已到齐」的同一场景还要差2.4倍。这正是「启动时才闪烁」的由来。
        startupTransfer.beginStartup(pendingCommands: &pendingCommands)
        let startupCommands = startupBalloonCommands()
        if let species = startupTransfer.appendReleasedConfiguration(pendingCommands: &pendingCommands) {
            nextSpawnGas = species
        }
        let startupGeneration = startupTransfer.deferCommands(startupCommands)
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if NC7OrdinaryGasProductFactory.compiled {
            ordinaryGasRouteState = .installed(epoch: world.ordinaryWorldEpoch, generation: startupGeneration)
            selectedDryWorldActive = ordinaryGasRouteState.captureSelectedDryCold
        }
        #endif
        pendingConnectionRestoration?.sourceGeneration = startupGeneration
        birthWork.complete(backendPending: world2AuthorityRequested
            ? world2BackendCandidate?.hasPendingBirths == true : world.hasPendingBirths)
        lock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + AppDelegate.startupSpawnGraceSeconds) { [weak self] in
            self?.releaseStartupBalloonsIfReady(gotWindowSnapshot: false, expectedGeneration: startupGeneration)
        }
    }

    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    /// Caller owns App lock. Only initial startup or a durably released World may
    /// stage this route. Existing live remap keeps its explicit refusal policy.
    private func stageSelectedDryRestore(_ archive: WorldPersistence.SavedWorld,
                                        settings: AppSettings, assets: [BalloonMeshAsset]) throws {
        recordLifecyclePath("stageSelectedDryRestore")
        try NC7StableValidation.demand(try SelectedDryAppInstallGate.routesSelected(archive),
            "Not a selected startup archive")
        try NC7StableValidation.demand(world == nil && physicsThread == nil && physicsThreadDone == nil
            && selectedDryPendingRestore == nil && pendingCommands.isEmpty && !scopedConnectionCommands.hasPending
            && ordinaryCheckpointFailure == nil, "Selected startup requires an empty joined App slot")
        // Do not allocate or publish a placeholder World. No producer starts
        // until the complete candidate has passed birth and connection admission.
        running = false
        loadedAssets = assets
        registeredShapes = NC7OrdinaryAppCandidate.preparedWorldSelection.familyAssets.compactMap { BalloonShape(rawValue: $0.shape) }
        settingsStore.ordinaryUpdateAdmission = { [weak self] settings in
            try self?.validateOrdinarySettingsUpdate(settings)
        }
        latestObstacles = ObstacleSnapshot(timestamp: 0, displays: displays.regions, windows: [])
        world2BackendCandidate = nil
        world2AuthorityRequested = false; world2AuthoritativeActive = false; world2AuthorityStalled = false
        world2FailureReason = nil; world2StartupConnectionsInArchive = false
        world2ConfiguredIslandParallelism = nil; world2ConfiguredCohortAssemblyParallelism = nil
        world2ConfiguredSparseBaseValuesBuffered = nil
        startupTransfer.beginStartup(pendingCommands: &pendingCommands)
        _ = startupTransfer.appendReleasedConfiguration(pendingCommands: &pendingCommands)
        let generation = startupTransfer.deferCommands([])
        selectedDryPendingRestore = SelectedDryPendingRestore(archive: archive, settings: settings,
            worldIdentity: world.map { ObjectIdentifier($0) }, epoch: world?.ordinaryWorldEpoch,
            publication: latestSnapshot?.ordinaryPublication ?? 0, generation: generation)
        ordinaryStorageEligible = false
        worldConfiguredAt = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + AppDelegate.startupSpawnGraceSeconds) { [weak self] in
            self?.releaseStartupBalloonsIfReady(gotWindowSnapshot: false, expectedGeneration: generation)
        }
    }

    private func completeSelectedDryRestore(_ ticket: StartupCommandTransfer.Ticket) {
        recordLifecyclePath("completeSelectedDryRestore")
        precondition(Thread.isMainThread)
        lock.lock()
        guard let pending = selectedDryPendingRestore, pending.generation == ticket.generation,
              startupTransfer.matches(ticket.generation), ordinaryCheckpointFailure == nil else {
            lock.unlock(); return
        }
        lock.unlock()
        // Never join while holding the publication lock. The staging predicate
        // already requires no producer, but retain the real lifecycle check here.
        stopPhysicsThreadForPowerSaving()
        lock.lock()
        let obstacles = latestObstacles
        let expected = SelectedDryAppInstallGate.Context(worldIdentity: pending.worldIdentity,
            epoch: pending.epoch, publication: pending.publication, generation: pending.generation,
            settings: pending.settings, obstacles: obstacles, producerJoined: true, blocked: false)
        let current = { [self] in
            SelectedDryAppInstallGate.Context(worldIdentity: world.map { ObjectIdentifier($0) },
                epoch: world?.ordinaryWorldEpoch, publication: latestSnapshot?.ordinaryPublication ?? 0,
                generation: startupTransfer.generation, settings: settingsStore.settings, obstacles: latestObstacles,
                producerJoined: !running && physicsThread == nil && physicsThreadDone == nil,
                blocked: ordinaryCheckpointFailure != nil || ordinaryProvenanceFailure != nil
                    || !pendingCommands.isEmpty || scopedConnectionCommands.hasPending
                    || selectedDryPendingRestore?.generation != pending.generation
                    || !startupTransfer.matches(ticket.generation))
        }
        do {
            try SelectedDryAppInstallGate.perform(expected: expected, current: current, prepare: {
                self.recordLifecyclePath("prepareSelectedDryCandidate")
                return try SelectedDryAppReplacement.prepare(archive: pending.archive, settings: pending.settings,
                    selection: NC7OrdinaryAppCandidate.preparedWorldSelection, obstacles: obstacles,
                    rng: RandomSource(seed: UInt64(Date().timeIntervalSince1970)), producerJoined: current().producerJoined,
                    emptyPolicy: .completionInstantaneous, onsetPolicy: .quinticCompensatedFromEmpty)
            }, validateCandidate: { prepared in
                let snapshot = prepared.core.snapshot
                let physics = NC7AppliedSettings(settings: pending.settings).physics
                try NC7StableValidation.demand(prepared.settings == pending.settings
                    && prepared.core.world.ordinaryWorldEpoch != pending.epoch
                    && snapshot.ordinaryWorldEpoch == prepared.core.world.ordinaryWorldEpoch
                    && prepared.core.world.settings == physics && !prepared.core.world.hasPendingBirths
                    && prepared.core.world.firstProvenanceFrameFailure == nil
                    && prepared.admission.canCommit && prepared.admission.terminalFailure == nil
                    && SelectedDryAppBridge.settingsMatch(snapshot, physics: physics)
                    && prepared.archive.version == SelectedDryAppBridge.version,
                    "Selected candidate changed before installation")
            }, retain: { prepared in
                // This existing method validates and binds the complete payload,
                // settings and canonical digest in memory. It performs no disk
                // commit or callback into App code. Keep the App lock held through
                // this final fallible operation and the following assignments.
                // Empty/paused startup must not wait for another physics step.
                return try NC7StableCheckpoint.observeRuntimeWorld(prepared.archive, admitted: true,
                    provenance: .init(epoch: prepared.core.world.ordinaryWorldEpoch,
                        publication: prepared.core.snapshot.ordinaryPublication, settings: prepared.settings))
            }, install: { [self] prepared in
                // No fallible work, callback to client code, candidate mutation or
                // unlock may be added between this final gate and the assignments.
                precondition(startupTransfer.consume(generation: ticket.generation))
                world = prepared.core.world
                latestSnapshot = prepared.core.snapshot
                latestConnectionScope = startupTransfer.connectionScope
                latestWorld2Archive = nil
                latestOrdinaryArchive = prepared.archive
                ordinaryRestoreAdmission = prepared.admission
                ordinarySubmissionRevision = prepared.core.snapshot.ordinaryAppliedCommandRevision
                ordinarySubmittedSettings = prepared.settings
                ordinaryMaterialState = prepared.core.world.ordinaryMaterialCommandState
                ordinaryAdmissionBeforePending = nil; ordinarySettingsBeforePending = nil
                ordinaryFluidSession = nil; ordinaryFluidConnectionCount = 0
                ordinaryFailedFrame = nil; ordinaryProvenanceFailure = nil
                pendingConnectionRestoration = nil
                scopedConnectionCommands.clear()
                nextSpawnGas = prepared.nextGas
                startupArchiveOverride = nil; startupArchivePrepared = false
                selectedDryWorldActive = true; selectedDryPendingRestore = nil
                if NC7OrdinaryGasProductFactory.compiled {
                    ordinaryGasRouteState = .installed(epoch: world.ordinaryWorldEpoch, generation: ticket.generation)
                }
                birthWork.complete(backendPending: false)
                startupTransfer.completeStartup(admitted: true)
                // Retention above succeeded for this exact initial publication,
                // including an empty World that may immediately become frozen.
                ordinaryStorageEligible = true
                recordLifecyclePath("installed-and-retained-initial-publication")
            })
        } catch {
            let failure = ordinaryCheckpointHold.latch(.precommitRefused(String(describing: error)))
            lock.unlock()
            enterOrdinaryCheckpointQuarantine(failure)
            return
        }
        scheduleOrdinaryDeferredStartupConfiguration()
        let shouldStart = currentPowerLevel < .frozen
        lock.unlock()
        if shouldStart { startPhysicsThread() }
    }
    #endif

    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    /// Caller owns App lock. Keep deferred configuration ownership until its
    /// existing enqueue/acknowledge path accepts this exact startup generation.
    private func scheduleOrdinaryDeferredStartupConfiguration() {
        recordLifecyclePath("scheduleOrdinaryDeferredStartupConfiguration")
        if let ticket = startupTransfer.scheduleDeferredConfiguration() {
            let envelope = ordinaryDeferredStartupSettings
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let result = self.enqueue(ticket.commands, startupGeneration: nil,
                    sourceGeneration: ticket.generation, settingsEnvelope: envelope)
                if result == .accepted {
                    self.lock.lock()
                    if self.startupTransfer.acknowledgeDeferredConfiguration(ticket) {
                        self.ordinaryDeferredStartupSettings = nil
                        self.recordLifecyclePath("acknowledgeDeferredConfiguration")
                    }
                    self.lock.unlock()
                }
            }
        }
    }
    #endif

    /// 等第一份真窗口表到达后才发的启动出生命令（决策164）。nil表示已经发过。
    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    // Settings attached to the last enqueued applySettings fence, not a later
    // SettingsStore write whose command may not have been submitted yet.
    private var ordinarySubmittedSettings: AppSettings?
    // A failed lease may be latched. Do not let a later timer turn a safely
    // canceled lifecycle request into failClosed termination of the live world.
    // Captured using the same obstacle frames as the retained publication.
    private var latestOrdinaryArchive: WorldPersistence.SavedWorld?
    private var ordinaryStorageEligible = false
    private var ordinaryPowerArbitration = OrdinaryPowerArbitrationGate()
    private var ordinaryDeferredStartupSettings: NC7AppliedSettings?
    private var ordinaryFluidSession: OrdinaryFluidAppBridge.Session?
    private var ordinaryFluidConnectionCount = 0
    private var ordinaryMaterialState: OrdinaryMaterialCommandAdmission.State?
    private var ordinaryAdmissionBeforePending: NC7RestoreAdmission?
    private var ordinarySettingsBeforePending: AppSettings?
    // Failed in-flight commands are diagnostic intent, never executable replay.
    private var ordinaryFailedFrame: (commands: [WorldCommand], obstacles: ObstacleSnapshot, error: Error)?
    private var ordinaryCheckpointHold = OrdinaryPersistenceHold()
    private var ordinaryCheckpointFailure: OrdinaryPersistenceFailure? { ordinaryCheckpointHold.failure }
    private var ordinaryLifecycleBlock: String?
    #endif
    private var startupArchivePrepared = false
    private var startupTransfer = StartupCommandTransfer(released: true)
    private var birthWork = BirthWorkState()
    /// 兜底：等不到窗口表也不能永远不出生（没授权、没窗口、追踪线程起不来都可能）。
    private static let startupSpawnGraceSeconds = 1.5
    private var worldConfiguredAt = Date()

    /// 把延后的启动出生命令放出去。由第一份追踪回调触发，超时后由主线程定时兜底。
    private func releaseStartupBalloonsIfReady(gotWindowSnapshot: Bool, expectedGeneration: Int? = nil) {
        recordLifecyclePath("releaseStartupBalloonsIfReady")
        lock.lock()
        let timedOut = Date().timeIntervalSince(worldConfiguredAt) > AppDelegate.startupSpawnGraceSeconds
        guard let ticket = startupTransfer.schedule(ready: gotWindowSnapshot || timedOut,
                                                   expectedGeneration: expectedGeneration) else {
            lock.unlock()
            return
        }
        // Keep ownership until the main-queue consumer validates this exact intent.
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
            self.lock.lock(); let selected = self.selectedDryPendingRestore != nil; self.lock.unlock()
            if selected { self.completeSelectedDryRestore(ticket); return }
            #endif
            self.enqueue(ticket.commands, startupGeneration: ticket.generation,
                         sourceGeneration: ticket.generation)
        }
    }

    /// 启动时的气球（需求4.1.4.3）：「启动时重置气球数量」勾选时按「默认气球数量」新增，
    /// 不勾选时从上次退出的世界快照恢复；数量静默截断到「最大气球数量」。
    /// 「启动时随机气球颜色 / 类型」决定是轮流取配置里的第一项还是随机。
    private func startupBalloonCommands() -> [WorldCommand] {
        lock.lock()
        defer { lock.unlock() }
        let s = settingsStore.settings
        pendingConnectionRestoration = nil
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        // Isolated interactive run: keep the live App path but start with one
        // approved donut so IPC inflate/deflate commands exercise this World.
        startupArchiveOverride = nil
        return [.addBalloon(shape: .donut, color: .ice, decor: .none, count: 1)]
        #endif
        if world2IsolatedPreview {
            startupArchiveOverride = nil
            return [
                .addBalloon(shape: .round, color: .ice, decor: .none, count: 1),
                .addBalloon(shape: .bunny, color: .ice, decor: .none, count: 1)
            ]
        }
        let saved = s.resetCountOnLaunch ? nil : (startupArchivePrepared
            ? startupArchiveOverride : (startupArchiveOverride ?? worldPersistence.load()))
        startupArchiveOverride = nil
        startupArchivePrepared = false
        if !s.resetCountOnLaunch, let saved {
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            lock.lock()
            ordinaryRestoreAdmission.begin(count: saved.balloons.count, connections: !saved.connections.isEmpty,
                epoch: world.ordinaryWorldEpoch, publication: latestSnapshot?.ordinaryPublication ?? 0)
            guard let gasID = saved.nextGasSpeciesID, let species = GasSpecies(rawValue: gasID) else {
                NC7StableCheckpoint.failClosed("Missing captured next gas species")
            }
            nextSpawnGas = species
            pendingCommands.append(.setNextGas(species: species))
            NC7StableCheckpoint.mutationPending()
            lock.unlock()
            #endif
            let rawCommands: [WorldCommand]
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            rawCommands = WorldPersistence.restoreCommands(from: saved, available: restoreShapes(),
                colors: settingsStore.balloonColors, limit: s.maxBalloonCount)
            #else
            do {
                rawCommands = try WorldPersistence.restoreCommandsForCustomAssets(from: saved,
                    available: restoreShapes(), colors: settingsStore.balloonColors, limit: s.maxBalloonCount,
                    references: customShapeWorldAssetReferences)
            } catch {
                NSLog("BalloonSpace custom startup restore refused: %@", String(describing: error))
                return []
            }
            #endif
            let commands = rawCommands
            if !commands.isEmpty && !saved.connections.isEmpty {
                pendingConnectionRestoration = ConnectionRestoration(saved: saved, replacing: [], restoredCount: commands.count, sourceGeneration: startupTransfer.generation)
            }
            return commands
        }
        let count = min(s.defaultBalloonCount, s.maxBalloonCount)
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        lock.lock()
        ordinaryRestoreAdmission.begin(count: count, connections: false, archive: false,
            epoch: world.ordinaryWorldEpoch, publication: latestSnapshot?.ordinaryPublication ?? 0)
        NC7StableCheckpoint.mutationPending()
        lock.unlock()
        return NC7BirthCommandNormalizer.defaultBirths(settings: s, shapes: availableShapes(),
            colors: settingsStore.balloonColors, resolveDecor: { self.resolveOverlayDecor(shape: $0) })
        #else
        guard count > 0 else { return [] }
        let shapes = availableShapes()
        let colors = settingsStore.balloonColors
        guard !shapes.isEmpty, !colors.isEmpty else { return [] }
        return (0..<count).map { k in
            let shape = s.randomShapeOnLaunch ? shapes[Int.random(in: 0..<shapes.count)] : shapes[k % shapes.count]
            let color = s.randomColorOnLaunch ? colors[Int.random(in: 0..<colors.count)] : colors[k % colors.count]
            return makeSpawnCommand(shape: shape, color: color, index: k)
        }
        #endif
    }

    /// 寻找可容纳气球的出生位置与层级（需求：初始启动与新增时刷新在可容纳位置，无可容纳位置触发退避至behind层正常运行）
    private func makeSpawnCommand(shape: BalloonShape, color: BalloonColor, index: Int = 0) -> WorldCommand {
        let decor = resolveOverlayDecor(shape: shape)
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        return NC7BirthCommandNormalizer.newBalloon(shape: shape, color: color, decor: decor)
        #else
        return .addBalloon(shape: shape, color: color, decor: decor, count: 1)
        #endif
    }

    /// 归一化出生位置。daily使用独立的新生命令，真正的restore保留存档库存。
    private func normalizeSpawnCommands(_ commands: [WorldCommand]) -> [WorldCommand] {
        lock.lock()
        let obstacles = latestObstacles
        let existing = latestSnapshot?.balloons ?? []
        lock.unlock()
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do {
            return try NC7BirthCommandNormalizer.normalize(commands, assets: loadedAssets,
                settings: effectivePhysicsSettings, obstacles: obstacles, existing: existing,
                resolveDecor: { self.resolveOverlayDecor(shape: $0) })
        } catch { NC7StableCheckpoint.failClosed(error) }
        #else
        var occupied = existing.map { balloon -> BoardRect in
            let points = balloon.vertices
            let xs = points.map { Double($0.x) }, ys = points.map { Double($0.y) }
            return BoardRect(x: xs.min() ?? 0, y: ys.min() ?? 0,
                             width: (xs.max() ?? 0) - (xs.min() ?? 0),
                             height: (ys.max() ?? 0) - (ys.min() ?? 0))
        }
        var result: [WorldCommand] = []
        func place(_ command: WorldCommand) -> WorldCommand {
            guard case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating,
                                          layer, decor, explicit, retreatDisabled, softnessOverride,
                                          softnessDefault, sizeScale, multiplier, ordinaryGasArchive, ordinaryMaterialArchive, ordinaryFluidArchive) = command,
                  let asset = loadedAssets.first(where: { $0.shape == shape.rawValue }) else { return command }
            let scale = sizeScale ?? effectivePhysicsSettings.sizeScale(for: shape.rawValue)
            // Invalid archives go through the backend's explicit rejection rather than a placement precondition.
            guard scale.isFinite, scale > 0 else { return command }
            let bounds = StartupPlacement.assetBounds(asset: asset, sizeScale: scale)
            let placement = StartupPlacement.choose(bounds: bounds, preferred: position, layer: layer,
                layerIsExplicit: explicit, retreatDisabled: retreatDisabled, displays: obstacles.displays,
                windows: obstacles.windows, occupied: occupied, index: occupied.count)
            occupied.append(BoardRect(x: placement.position.x + bounds.x, y: placement.position.y + bounds.y,
                                      width: bounds.width, height: bounds.height))
            return .restoreBalloon(shape: shape, color: color, position: placement.position, fill: fill,
                                  species: species, tied: tied, autoInflating: autoInflating,
                                  layer: placement.layer, decor: decor, layerIsExplicit: explicit,
                                  retreatDisabled: retreatDisabled, neckSoftnessOverride: softnessOverride,
                                  neckSoftnessDefault: softnessDefault, sizeScale: sizeScale,
                                  sizeMultiplier: multiplier, ordinaryGasArchive: ordinaryGasArchive, ordinaryMaterialArchive: ordinaryMaterialArchive, ordinaryFluidArchive: ordinaryFluidArchive)
        }
        for command in commands {
            if case let .addBalloon(shape, color, decor, count) = command {
                for _ in 0..<max(count, 0) {
                    let colorDecor = decor == .none ? resolveOverlayDecor(shape: shape) : decor
                    let scale = effectivePhysicsSettings.sizeScale(for: shape.rawValue)
                    // A non-finite preferred position requests the placement search, never a physics input.
                    result.append(place(.restoreBalloon(shape: shape, color: color,
                        position: Vector2(x: .nan, y: .nan), fill: 1, species: nextSpawnGas.isLiquid ? .air : nextSpawnGas, tied: true,
                        autoInflating: false, layer: .normal, decor: colorDecor, layerIsExplicit: false,
                        retreatDisabled: false, neckSoftnessOverride: nil,
                        neckSoftnessDefault: effectivePhysicsSettings.neckSoftnessDefault(for: shape.rawValue),
                        sizeScale: scale, sizeMultiplier: 1)))
                }
            } else if case .restoreBalloon = command {
                result.append(place(command))
            } else {
                result.append(command)
            }
        }
        return result
        #endif
    }

    private func configureWorld2Backend(assets: [BalloonMeshAsset],
                                        startupArchive: WorldPersistence.SavedWorld?) {
        lock.lock()
        latestConnectionScope = nil
        lock.unlock()
        nextSpawnGas = GasSpecies(rawValue: startupArchive?.nextGasSpeciesID ?? "air") ?? .air
        let arguments = CommandLine.arguments
        let legacyRequested = NC7OrdinaryAppCandidate.svgFutureSelected || NC7Ordinary1xDailyEntry.profileRequested
            || NC7OrdinaryAppCandidate.selected || arguments.contains(World2BackendCandidate.legacyWorld1LaunchArgument)
        let authorityRequested = !legacyRequested
        world2AuthorityRequested = authorityRequested
        // The daily profile never constructs a World2 backend, even if a caller
        // bypasses main admission and passes an experimental World2 argument.
        guard !NC7Ordinary1xDailyEntry.profileRequested,
              authorityRequested || arguments.contains(World2BackendCandidate.launchArgument) else {
            world2BackendCandidate = nil
            world2ConfiguredIslandParallelism = nil
            world2ConfiguredCohortAssemblyParallelism = nil
            world2ConfiguredSparseBaseValuesBuffered = nil
            world2AuthoritativeActive = false
            world2StartupConnectionsInArchive = false
            world2FailureReason = nil
            return
        }
        let explicitTuning = World2BackendCandidate.experimentalConnectionTuning(arguments: arguments)
        let connectionTuning = explicitTuning ?? (legacyRequested ? nil : World2BackendCandidate.defaultConnectionTuning)
        let automaticSeedDeferralEnabled = World2BackendCandidate.experimentalSeedDeferralEnabled(arguments: arguments)
        let canRestore = (startupArchive?.connections.isEmpty ?? true) || connectionTuning != nil
        let initialArchive = authorityRequested && canRestore && !settingsStore.settings.resetCountOnLaunch
            ? startupArchive : nil
        world2StartupConnectionsInArchive = connectionTuning != nil
            && initialArchive?.connections.isEmpty == false
        var candidateSettings = World2BackendCandidate.isolatedPreviewSettings(effectivePhysicsSettings,
                                                                               arguments: arguments)
        if authorityRequested {
            candidateSettings = World2BackendCandidate.uniformGasSettings(candidateSettings)
        }
        physicsPublicationMetrics?.reset()
        world2BackendCandidate = World2BackendCandidate(assets: assets, settings: candidateSettings,
                                                        connectionTuning: connectionTuning,
                                                        automaticSeedDeferralEnabled: automaticSeedDeferralEnabled,
                                                        initialArchive: initialArchive)
        world2ConfiguredIslandParallelism = authorityRequested
            ? world2BackendCandidate?.configuredIslandParallelism : nil
        world2ConfiguredCohortAssemblyParallelism = authorityRequested
            ? world2BackendCandidate?.configuredCohortAssemblyParallelism : nil
        world2ConfiguredSparseBaseValuesBuffered = authorityRequested
            ? world2BackendCandidate?.configuredSparseBaseValuesBuffered : nil
        world2FailureReason = world2BackendCandidate?.fallbackReason
        if let reason = world2FailureReason { NSLog("World2 candidate stopped: %@", reason) }
        world2AuthoritativeActive = authorityRequested && canRestore && world2BackendCandidate?.fallbackReason == nil
        if authorityRequested && !canRestore {
            world2FailureReason = "startup connection restoration needs explicit G parameters"
            NSLog("World2 authority stays off: startup connection restoration needs explicit G parameters")
        }
    }

    /// 已启用且有资产的形状。没有资产时退回程序化圆形。
    func availableShapes() -> [BalloonShape] {
        let enabled = Set(settingsStore.enabledShapes)
        let usable = registeredShapes.filter { enabled.contains($0) }
        if !usable.isEmpty { return usable }
        if !registeredShapes.isEmpty { return registeredShapes }
        return [.round]
    }

    private func restoreShapes() -> [BalloonShape] {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        // Spawn toggles do not rewrite the geometry of an existing saved balloon.
        return registeredShapes
        #else
        return availableShapes()
        #endif
    }

    /// 启动时读`Resources/meshes/*.balloonmesh`（P3资产接入）：世界据此按形状出生，渲染器据此建轮廓细分网格。
    /// 打包后在`.app/Contents/Resources/meshes/`；开发时回退到仓库路径，方便`swift run`直接跑。
    private func loadMeshAssets() throws -> [BalloonMeshAsset] {
        let fm = FileManager.default
        // Preloaded and authenticated before AppDelegate/settings initialization.
        // Failure never reaches this seam; no selected family may fall back.
        let candidates = NC7OrdinaryAppCandidate.selectedAssets
        precondition(!NC7OrdinaryAppCandidate.selected || !candidates.isEmpty, "NC7 startup was not prepared")
        if NC7Ordinary1xDailyEntry.profileRequested && !NC7OrdinaryAppCandidate.svgFutureSelected {
            // This future loader does not alter the frozen first-release family selection.
            guard customShapeStartupCandidates.isEmpty else { throw CustomShapeError.unavailable([]) }
            let selection = NC7OrdinaryAppCandidate.preparedWorldSelection
            precondition(selection.assets.count == 7, "Daily startup selection was not prepared")
            // The full unchanged resource set was authenticated before this seam.
            // Hole ownership is still pending, so this increment registers five.
            let assets = NC7OrdinaryGasProductFactory.compiled ? selection.familyAssets : selection.assets
            for asset in assets { layers.register(asset: asset) }
            return assets
        }
        var roots: [URL] = []
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("meshes") { roots.append(bundled) }
        if !NC7Ordinary1xDailyEntry.profileRequested {
            roots.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/meshes"))
            let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
            roots.append(exe.deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources/meshes"))
        }
        var loaded: [BalloonMeshAsset] = candidates
        var seen = Set(loaded.map(\.shape))
        for candidate in candidates { layers.register(asset: candidate) }
        for root in roots {
            guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            var foundAnyInRoot = false
            for name in names.sorted() where name.hasSuffix(".balloonmesh") {
                guard let data = try? Data(contentsOf: root.appendingPathComponent(name)),
                      let asset = try? BalloonMeshAsset.load(data) else { continue }
                foundAnyInRoot = true
                guard !seen.contains(asset.shape) else { continue }
                seen.insert(asset.shape)
                loaded.append(asset)
                layers.register(asset: asset)
            }
            if foundAnyInRoot { break }
        }
        let selected = try CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).loadSelected()
        let startupSnapshots = selected + customShapeStartupCandidates
        let custom = try CustomShapeStartupAssetCollection.load(baseAssets: loaded,
            snapshots: startupSnapshots, registerAsset: { [layers] asset in layers.register(asset: asset) })
        customShapeWorldAssetReferences = custom.references
        registeredCustomShapeNames = customShapeSettingsNames()
        loaded = custom.assets
        if loaded.isEmpty { NSLog("BalloonSpace: 没找到资产，退回程序化圆形与占位绘制") }
        return loaded
    }

    /// P4：把鼠标事件接到`InputRouter`，并用全局监视器按命中测试开关点击穿透。
    private func configureInteraction() {
        layers.router = router
        // 渲染层发现「画不出来」时抓快照（决策137的后续）：以前这里只有一条NSLog，需求方要去Console里翻，
        // 实际上从来没抓到过。现在同一时刻直接写一个文件，把文件发过来就够。
        layers.onDiagnosticNeeded = { [weak self] reason in
            guard let self else { return }
            DispatchQueue.main.async { self.writeDisplayState(reason: reason) }
        }
        router.send = { [weak self] commands in
            guard let self else { return }
            // 记住「最后选择的气球」，快捷键在无选中时以它为对象（需求4.1.4.5）
            for c in commands {
                switch c {
                case let .grabBegin(id, _): self.lastSelectedID = id
                case let .selectionChanged(ids): if let last = ids.last { self.lastSelectedID = last }
                default: break
                }
            }
            self.enqueue(commands)
        }
        router.bindings = settingsStore.settings.interactionBindings
        router.snapshot = { [weak self] in
            guard let self else { return nil }
            self.lock.lock(); defer { self.lock.unlock() }
            return self.latestSnapshot
        }
        router.toWorld = { [displays] point in displays.toWorld(point) }
        syncRouterScale()
        router.onMarquee = { [weak self] rect in
            guard let self else { return }
            DispatchQueue.main.async { self.layers.showMarquee(rect, displays: self.displays) }
        }
        router.openContextMenu = { [weak self] id, selection, point, done in
            guard let self else { done(); return }
            self.contextMenu.show(for: id, selection: selection, at: point, onClose: done)
        }
        contextMenu.send = { [weak self] commands in self?.enqueue(commands) }
        contextMenu.openSettings = { [weak self] in
            DispatchQueue.main.async { [weak self] in self?.openSettings() }
        }
        contextMenu.snapshot = router.snapshot
        let readConnectionState: () -> ConnectionInteractionState = { [weak self] in
            guard let self else { return .init(snapshot: nil, scope: nil) }
            self.lock.lock(); defer { self.lock.unlock() }
            return .init(snapshot: self.latestSnapshot, scope: self.latestConnectionScope)
        }
        layers.connectionHitState = nil
        router.connectionState = readConnectionState
        contextMenu.connectionState = readConnectionState
        contextMenu.connectionScope = { readConnectionState().scope }
        router.connectionScope = contextMenu.connectionScope
        router.openConnectionMenu = { [weak self] connection, scope, point, done in
            guard let self else { done(); return }
            self.contextMenu.showConnection(connection, scope: scope, at: point,
                                            worldPoint: self.router.toWorld(point),
                                            endpointTolerance: 6 * self.router.pointsToMeters,
                                            onClose: done)
        }
        contextMenu.sendScopedConnectionCommand = { [weak self] command, scope in
            guard let self else { return }
            self.lock.lock()
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            guard self.ordinaryCheckpointFailure == nil, self.startupTransfer.phase == .ready,
                  self.ordinaryRestoreAdmission.canCommit,
                  scope === self.startupTransfer.connectionScope else {
                self.lock.unlock(); NSLog("NC7 connection command rejected: stale operation or pending batch"); return
            }
            #endif
            let queued = self.scopedConnectionCommands.enqueue(command, scope: scope)
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            if queued { self.ordinaryRestoreAdmission.invalidate(); NC7StableCheckpoint.mutationPending() }
            #endif
            self.lock.unlock()
            if queued { self.wakeFromQuiet() }
        }
        contextMenu.reconnectConnection = { [weak self] request in
            guard let self, let id = request.connection.id else { return }
            self.contextMenu.sendScopedConnectionCommand?(
                .reconnectConnectionToWindowEdge(connectionID: id, windowID: request.windowID,
                                                 anchor: request.anchor), request.scope)
        }
        // 「仅移动一次」的置灰判据要最新的窗口表（需求方2026-09-18定案）。
        // 与`snapshot`同一把锁；这里单独一个闭包而不是把两者合成一个，是因为菜单在同一次构建里
        // 只读一次窗口表，`ContextMenuController`自己会把结果算好再传给`MenuStructure`。
        contextMenu.windows = { [weak self] in
            guard let self else { return [] }
            self.lock.lock(); defer { self.lock.unlock() }
            return self.latestObstacles.windows
        }
        contextMenu.shapes = { [weak self] in self?.registeredShapes ?? [] }
        contextMenu.shapeName = { [weak self] shape in self?.placementShapeName(shape) ?? shape.displayName }
        // 颜色列表接到设置里的颜色配置（需求方2026-09-18菜单变更第1项「补齐到与菜单栏一致」）。
        // 在此之前这条线**从来没接过**，右键菜单一直用`ContextMenuController`里那个默认闭包
        // （`BalloonColor.presets`，硬编码三色），菜单栏用的却是`settingsStore.balloonColors`——
        // 决策167 统一的是两处的**结构**，颜色**来源**的分叉一直留着，这一行才是真正的修复。
        // 「更换颜色」子菜单读的是同一个闭包，一并跟着补齐。
        contextMenu.colors = { [weak self] in self?.settingsStore.balloonColors ?? BalloonColor.presets }
        // 出生解析接到右键菜单的「新增气球」（图案批次5，见`resolveOverlayDecor`的文档）
        contextMenu.resolveDecor = { [weak self] shape in self?.resolveOverlayDecor(shape: shape) ?? .none }
        // 已有气球「图案」子菜单与「更换图案」（图案批次6，IF-8）
        contextMenu.overlayConfig = { [weak self] shape in self?.settingsStore.settings.shapeOverlays[shape.rawValue] }
        contextMenu.resolveDecorForSelection = { [weak self] shape, selection in
            self?.resolveOverlayDecor(shape: shape, selection: selection) ?? .none
        }
        // 设置页「颜色配置」每行的「增加1个此颜色的气球」（决策167）
        AddOneBalloonButton.send = { [weak self] commands in self?.enqueue(commands) }
        AddOneBalloonButton.shapes = { [weak self] in self?.registeredShapes ?? [] }
        AddOneBalloonButton.resolveDecor = { [weak self] shape in self?.resolveOverlayDecor(shape: shape) ?? .none }
        contextMenu.maxBalloonCount = { [weak self] in self?.world?.settings.maxBalloonCount ?? 20 }
        contextMenu.pickCustomColor = { [weak self] id in self?.pickColor(for: id) }
        // 全局鼠标移动：决定覆盖窗口这一刻是否吃事件。
        // 只靠它不行：`addGlobalMonitorForEvents`**只收其他应用的事件**，一旦覆盖窗口变成可交互、
        // 光标落在它上面，鼠标移动就归本应用，这个监视器不再触发，穿透永远关不回去，
        // 此后所有点击都被覆盖窗口吃掉，用户只能用command+tab切走（需求方2026-09-16）。
        // 因此真正的判定放在每帧的`frameTick`里轮询光标位置，这个监视器只是让离开气球时反应更快。
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
            guard let self else { return }
            self.layers.updateClickThrough(at: NSEvent.mouseLocation)
        }
        // 点到气球之外解除选择（决策148）。必须走全局监视器：光标不在气球上时覆盖窗口是穿透的，
        // 本地事件根本到不了。监视器只旁观、不吞事件，所以系统原生动作不受影响（需求4.1.1的底线）。
        backgroundClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            self?.router.backgroundClick(for: event)
        }
        router.onBackgroundClick = { [weak self] in
            self?.wakeFromQuiet()
        }
        // 修饰键中途变化（需求方2026-09-15）：全局监视器需要辅助功能授权，没授权时退化为「按下时定方向」
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            let pressureDelivery = MainActor.assumeIsolated { self?.futurePressureHost?.captureAuxiliary(event) }
            self?.router.flagsChanged(event.modifierFlags, timestamp: event.timestamp)
            MainActor.assumeIsolated { pressureDelivery?() }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            let pressureDelivery = MainActor.assumeIsolated { self?.futurePressureHost?.captureAuxiliary(event) }
            self?.router.flagsChanged(event.modifierFlags, timestamp: event.timestamp)
            MainActor.assumeIsolated { pressureDelivery?() }
            return event
        }
    }


    private func colorForCustomPicker(_ id: BalloonID) -> BalloonColor? {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime { return runtime.productSubmittedBalloonColor(id) }
        #endif
        return currentCommandTargetSnapshot()?.balloons.first(where: { $0.id == id })?.color
    }

    /// 取色器换色。
    private func pickColor(for id: BalloonID) {
        // 传入这只气球当前的颜色，方便微调（需求方2026-09-16）
        guard let now = colorForCustomPicker(id) else { return }
        let panel = NSColorPanel.shared
        panel.showsAlpha = true
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.color = NSColor(srgbRed: now.red, green: now.green, blue: now.blue, alpha: now.alpha)
        panel.setTarget(self)
        panel.setAction(#selector(colorPanelChanged(_:)))
        colorTargetID = id
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func colorPanelChanged(_ sender: NSColorPanel) {
        guard let id = colorTargetID, let rgb = sender.color.usingColorSpace(.sRGB),
              var color = colorForCustomPicker(id) else { return }
        // The picker edits tint/opacity, not the independently chosen finish or pattern.
        color.key = "custom"
        color.red = Double(rgb.redComponent)
        color.green = Double(rgb.greenComponent)
        color.blue = Double(rgb.blueComponent)
        color.alpha = Double(rgb.alphaComponent)
        enqueue([.setColor(id: id, color: color)])
    }

    /// 调用方持有`lock`。同一窗口ID只保留确认等级更高的原因。
    /// 快照里只有移除ID、没有生命周期事件时，按旧口径记成关闭。已经有事件的ID不会被这个字段改成关闭。
    private func notePendingWindowLifecycle(_ obstacles: ObstacleSnapshot) {
        for event in obstacles.windowLifecycleEvents {
            let existing = pendingWindowLifecycleEvents[event.windowID]
            if existing == nil || event.reason.confirmationRank > existing!.confirmationRank {
                pendingWindowLifecycleEvents[event.windowID] = event.reason
            }
        }
        let explicitIDs = Set(obstacles.windowLifecycleEvents.map(\.windowID))
        for id in obstacles.removedWindowIDs where !explicitIDs.contains(id) {
            let existing = pendingWindowLifecycleEvents[id]
            if existing == nil || WindowLifecycleReason.closed.confirmationRank > existing!.confirmationRank {
                pendingWindowLifecycleEvents[id] = .closed
            }
        }
    }

    /// 起物理线程。决策184批一之后这个方法不再只在启动时调一次——`PowerRuntimeController`
    /// 离开`frozen`时也会调它（「起」这一层动作）。每次调用都是一条全新的`Thread`：
    /// `last`在闭包顶部重新取一次`systemUptime`，冻结期间跳过的时间因此天然被丢弃
    /// （§7第3点），不需要另外记账「冻结了多久」再补偿。
    private func runPhysicsDiagnostic(_ operation: () throws -> Void) {
        do { try operation() }
        catch {
            FileHandle.standardError.write(Data(("Physics diagnostic failed: \(error)\n").utf8))
            exit(1)
        }
    }

    private var ordinaryProvenanceFailure: String?

    private func startPhysicsThread() {
        recordLifecyclePath("startPhysicsThread")
        lock.lock()
        var provenanceStopped = ordinaryProvenanceFailure != nil || world == nil
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        provenanceStopped = provenanceStopped || selectedDryPendingRestore != nil
        #endif
        lock.unlock()
        guard !provenanceStopped else { return }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        lock.lock(); let quarantined = ordinaryCheckpointFailure != nil; lock.unlock()
        guard !quarantined else { return }
        #endif
        running = true
        let done = DispatchSemaphore(value: 0)
        physicsThreadDone = done
        // 每次重开物理线程都是"重新出生"的语境（批一：新`Thread`、`last`重取`systemUptime`，
        // 冻结期间的时间天然丢弃）；静止计时同理清零，不带着上一段的"已经静止多久"继续算
        // （§7第3点同一精神）。这里安全：调用点保证旧线程（如果有）已经通过
        // `stopPhysicsThreadForPowerSaving()`的信号量确认完全退出。
        quietDetector.reset()
        let t = Thread { [weak self] in
            guard let self else { done.signal(); return }
            defer { done.signal() }
            self.physicsMachThread = mach_thread_self()
            var last = ProcessInfo.processInfo.systemUptime
            // 以下两个只在这条线程自己手里，不需要锁：`previousWindows`给§3"窗口表变了没有"判据用，
            // `lastQuietCatchUp`给§3"2秒保险"用。线程重开时自然清零，与`quietDetector.reset()`一致。
            var previousWindows: [WindowObstacle] = []
            var lastQuietCatchUp = ProcessInfo.processInfo.systemUptime
            var lastReportedQuiet = false
            var lastReportedEmpty: Bool? = nil
            var gestureTerminationFollowup = false
            // 窗口帧插值（需求方2026-09-18 第10条）。与上面两个一样只在这条线程手里，不需要锁；
            // 线程重开时天然是空的，等于一次`reset()`——与`quietDetector.reset()`同一个精神。
            var windowInterpolator = WindowFrameInterpolator()
            while self.running {
                let now = ProcessInfo.processInfo.systemUptime
                let elapsed = now - last
                last = now
                // Bound scaled world time below; a normal factor-64 tick exceeds 0.1 wall seconds.

                self.lock.lock()
                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                guard self.ordinaryCheckpointFailure == nil else {
                    self.running = false
                    self.lock.unlock()
                    break
                }
                #endif
                let level = self.currentPowerLevel
                // `raw`＝`WindowTracker`按`captureHz`采样的**原始**快照。物理要吃的是下面插值过的那一份，
                // 但「窗口有没有在动」这个判据必须看原始的（缺陷B(2)，见`windowsChanged`那一行）。
                var raw = self.latestObstacles
                let pendingEvents = self.pendingWindowLifecycleEvents
                    .map { WindowLifecycleEvent(windowID: $0.key, reason: $0.value) }
                self.pendingWindowLifecycleEvents.removeAll()
                let scopedBatch = self.scopedConnectionCommands.drain()
                // This is the physics thread's actual owner, never a UI read of candidate.scene.
                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                let executionScope: AnyObject? = self.startupTransfer.connectionScope
                #else
                let executionScope: AnyObject? = self.world2AuthorityRequested
                    ? self.world2BackendCandidate?.connectionScope : self.world
                #endif
                var commands = self.pendingCommands + ScopedConnectionCommandQueue.commands(
                    in: scopedBatch, matching: executionScope)
                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                do {
                    // Fresh owner state includes pending Core births and projected accepted commands.
                    self.ordinaryMaterialState = try OrdinaryMaterialCommandAdmission.project(commands,
                        from: self.world.ordinaryMaterialCommandState)
                } catch {
                    if let prior = self.ordinaryAdmissionBeforePending { self.ordinaryRestoreAdmission = prior }
                    self.ordinarySubmittedSettings = self.ordinarySettingsBeforePending ?? self.ordinarySubmittedSettings
                    self.ordinaryAdmissionBeforePending = nil; self.ordinarySettingsBeforePending = nil
                    self.pendingCommands.removeAll()
                    self.lock.unlock()
                    NSLog("NC7 consumed control batch refused without World mutation: %@", String(describing: error))
                    continue
                }
                let fluidControl = self.ordinaryFluidSession?.drain(commands: &commands, previous: self.latestSnapshot)
                let publicationSettings = self.ordinarySubmittedSettings
                let freshStartupReady = self.startupTransfer.phase == .ready
                #endif
                let liquidSurfaceVisible = self.liquidSurfaceVisibleForPhysics
                self.birthWork.begin(commands: commands)
                self.pendingCommands.removeAll()
                let forcedWake = self.quietWakeLatch.consume()
                let discontinuity = self.pendingObstacleDiscontinuity
                self.pendingObstacleDiscontinuity = false
                self.lock.unlock()
                let presentWindowIDs = Set(raw.windows.map(\.id))
                raw.windowLifecycleEvents = ObstacleSnapshot.resolvedWindowLifecycleEvents(
                    presentWindowIDs: presentWindowIDs, events: pendingEvents)
                raw.removedWindowIDs = ObstacleSnapshot.disconnectingWindowIDs(
                    presentWindowIDs: presentWindowIDs, events: raw.windowLifecycleEvents)
                if forcedWake { self.quietDetector.wake() }
                if discontinuity { windowInterpolator.reset() }

                // 「没有窗口在动」（§3静止判据的一项）必须按**插值前**的真实量算，两条都要（缺陷B(2)）：
                // 一是窗口表逐位变了没有，二是`WindowTracker`差分出的真实速度还在不在。
                // 只看第一条不够：静止档把采样降到2 Hz之后，同一份快照要被30个物理帧消费，
                // 其中29帧「窗口表没变」，静止判据于是在窗口**正在被拖动**的时候成立，
                // 采样再降一档、位移再乘一档——需求方看到的「缓慢移窗时隔几帧才更新、变化大就瞬移」
                // 有一半是这么来的。只看第二条也不够：窗口瞬间跳位（换Space、显示器重排）时
                // 差分速度可能恰好落在epsilon以内，但窗口表实实在在变了。
                let windowsChanged = raw.windows != previousWindows
                    || WindowFrameInterpolator.anyWindowMoving(raw.windows)
                previousWindows = raw.windows

                // §3「必须处理的一个细节」+ 决策188的真实发现：子步数按`ceil(delta/substepDuration)`
                // 现算，5 Hz时`delta`会被这条线程自己的`min(elapsed,0.1)`封顶到100 ms、算出24子步
                // （60 Hz是4步），单次贵6倍抵消掉大半降频收益。`idle`档改喂full档固定的`1/physicsHz`
                // 当`realElapsed`：子步数稳定在4步、与full档同价，调用频率仍按idle目标Hz降下来，
                // 净效果才接近§8要的"降到约1/12"。世界因此以约1/12倍速流逝——静止的气球看不出来，
                // 一动就会被下面的`quietDetector`判定"不静止"，governor下一轮就会把档位收回`full`，
                // 那时候喂的又是真实`elapsed`。每隔`PowerGovernor.quietCatchUpInterval`秒改喂一次
                // 真实`elapsed`（"2秒保险"），防止漏气这类缓慢过程因为世界内部时钟被搁置太久而
                // 看起来"卡住"——这只追平"最近一轮"的真实时间，不是把idle期间累积的全部时间差补齐，
                // 与设计原文"代价是0.5 Hz，可以忽略"的说法一致（这是保险，不是精确重新同步）。
                // 批三：`reduced`档用真实`elapsed`但把`maxSubsteps`封顶在4——与`idle`那套
                // "喂固定小dt"是两种不同的对策（`reduced`不能像`idle`那样让世界慢动作，见
                // `PowerBench.measureReducedReal`顶注同一段理由），4正是`full`档正常状态下的
                // 子步数，只是"不让它随外层Hz降低、`delta`变大而升高"，不是"降低子步数"
                // （§5明确不建议做的是把它降到4以下）。
                // Keep the per-call budget at four fixed 240Hz steps, after applying the performance time scale.
                let maxSubstepsForStep: Int? = 4
                let baseElapsedForStep: Double
                let idleFixedStep: Bool
                if level == .idle {
                    if now - lastQuietCatchUp >= PowerGovernor.quietCatchUpInterval {
                        lastQuietCatchUp = now
                        idleFixedStep = false
                        baseElapsedForStep = elapsed
                    } else {
                        idleFixedStep = true
                        baseElapsedForStep = 1.0 / Double(max(self.settingsStore.settings.physicsHz, 1))
                    }
                } else if level == .reduced {
                    idleFixedStep = false
                    lastQuietCatchUp = now
                    baseElapsedForStep = elapsed
                } else {
                    idleFixedStep = false
                    lastQuietCatchUp = now
                    baseElapsedForStep = elapsed
                }
                // Q65：「减速」必须减慢世界时间。仅降低外层演算频率会使每轮的
                // realElapsed同比变大，每实际秒仍求解相同数量的子步。把该轮经过的
                // 时间按分频缩小，并将同一值交给窗口插值，场景与障碍物才以相同倍速运动。
                let scheduledElapsed = Self.scheduledStepElapsed(baseElapsedForStep,
                    slowDownFactor: self.slowDownFactor,
                    idleFixedStep: idleFixedStep)
                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                // Fresh startup/resume only: births/connections drain with time held.
                // Retirement-based live reset is not stalled by this gate.
                let realElapsedForStep = OrdinaryRestoreRoutePolicy.elapsed(scheduledElapsed,
                    startupReady: freshStartupReady, restoring: false)
                #else
                let realElapsedForStep = scheduledElapsed
                #endif

                // 窗口帧插值（缺陷B(1)）：`dt`用喂给世界的那一份`realElapsedForStep`而不是墙上时钟的
                // `elapsed`——插值推进的是**世界时间**，与`world.step`看到的时间必须同一把尺子，
                // 否则`idle`档的慢动作世界里窗口会按真实时间跑，一帧走的比世界该走的多十几倍。
                let obstacles = windowInterpolator.step(raw: raw, dt: realElapsedForStep)
                PhysicsWorld.liquidSurfacesEnabled = liquidSurfaceVisible
                self.lock.lock()
                let lastSnapshot = self.latestSnapshot
                let lastArchive = self.latestWorld2Archive
                let lastConnectionScope = self.latestConnectionScope
                let wasStalled = self.world2AuthorityStalled
                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
                let captureSelectedDryCold = self.selectedDryWorldActive
                #else
                let captureSelectedDryCold = false
                #endif
                self.lock.unlock()
                var nextSnapshot = lastSnapshot
                if !self.world2AuthorityRequested {
                    do {
                        nextSnapshot = try self.world.step(realElapsed: realElapsedForStep, obstacles: obstacles,
                            commands: commands, maxSubsteps: maxSubstepsForStep,
                            fluidStartup: {
                                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                                return fluidControl
                                #else
                                return nil
                                #endif
                            }(), captureSelectedDryCold: captureSelectedDryCold)
                    } catch let refusal as OrdinaryMaterialCommandFailure {
                        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                        self.lock.lock()
                        if let prior = self.ordinaryAdmissionBeforePending { self.ordinaryRestoreAdmission = prior }
                        self.ordinarySubmittedSettings = self.ordinarySettingsBeforePending ?? self.ordinarySubmittedSettings
                        self.ordinaryAdmissionBeforePending = nil; self.ordinarySettingsBeforePending = nil
                        self.ordinaryMaterialState = self.world.ordinaryMaterialCommandState
                        self.lock.unlock()
                        #endif
                        NSLog("NC7 control refused; valid World retained: %@", refusal.reason)
                        continue
                    } catch {
                        let message = String(describing: error)
                        self.lock.lock()
                        self.ordinaryProvenanceFailure = message
                        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                        self.ordinaryFailedFrame = (commands, obstacles, error)
                        self.ordinaryStorageEligible = false
                        let failure = OrdinaryPersistenceBoundary.recordProducerFailure(message,
                            hold: &self.ordinaryCheckpointHold,
                            invalidateAdmission: { self.ordinaryRestoreAdmission.invalidate() },
                            markMutationPending: { NC7StableCheckpoint.mutationPending() },
                            requestStop: { self.running = false; self.physicsWakeSignal.signal() })
                        #else
                        self.running = false
                        #endif
                        self.lock.unlock()
                        NSLog("BalloonSpace physics stopped: %@", message)
                        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                        DispatchQueue.main.async { [weak self] in self?.enterOrdinaryCheckpointQuarantine(failure) }
                        #else
                        DispatchQueue.main.async {
                            let alert = NSAlert()
                            alert.messageText = "Physics stopped"
                            alert.informativeText = message + "\nThe displayed image is the last accepted frame. Restart the simulation to rebuild it."
                            alert.alertStyle = .critical
                            alert.runModal()
                        }
                        #endif
                        // Use the normal thread cleanup/signal below; no later physics.
                        break
                    }
                }
                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                var nextConnectionScope: AnyObject? = executionScope
                #else
                var nextConnectionScope: AnyObject? = self.world2AuthorityRequested ? lastConnectionScope : self.world
                #endif
                var world2Archive = self.world2AuthorityRequested ? lastArchive : nil
                var acceptedWorld2Cadence: (tick: Int, time: Double, advance: Double, work: PhysicsFrameWorkSnapshot?)?
                var recoveredTerminationPublished = false
                if let candidate = self.world2BackendCandidate,
                   !wasStalled || !commands.isEmpty || windowsChanged || discontinuity || gestureTerminationFollowup {
                    // A recovered release may have queued the original layer for the next accepted piece.
                    // Try once, then retain the existing stalled behavior if normal physics still rejects it.
                    gestureTerminationFollowup = false
                    switch candidate.step(realElapsed: realElapsedForStep,
                                          maxSubsteps: maxSubstepsForStep,
                                          commands: commands, obstacles: obstacles,
                                          discontinuity: discontinuity) {
                    case let .frame(frame, productSnapshot):
                        if self.world2AuthorityRequested {
                            do {
                                world2Archive = try candidate.archive()
                                nextSnapshot = productSnapshot
                                let work = self.physicsPublicationMetrics != nil ? PhysicsFrameWorkSnapshot(
                                    tick: frame.tick, substeps: frame.substeps, committedSegments: frame.committedSegments,
                                    islandSolveCount: frame.islandSolveCount,
                                    maximumSolvedIslandBodyCount: frame.maximumSolvedIslandBodyCount,
                                    maximumFinalAwakeIslandCount: frame.maximumFinalAwakeIslandCount,
                                    sleepingBodyCount: frame.sleepingBodyCount, splitCount: frame.splitCount,
                                    extraF1Segments: frame.extraF1Segments, seedDeferralRetries: frame.seedDeferralRetries,
                                    frozenIslandCount: frame.frozenIslandCount, activeCrossContactRows: frame.activeCrossContactRows) : nil
                                acceptedWorld2Cadence = (frame.tick, frame.worldTime, frame.advancedTime,
                                    work)
                                self.world2AuthoritativeActive = true
                                self.lock.lock()
                                self.world2AuthorityStalled = false
                                self.world2FailureReason = nil
                                self.lock.unlock()
                            } catch {
                                self.lock.lock()
                                self.world2FailureReason = "archive rejected: \(error)"
                                self.world2AuthorityStalled = true
                                self.lock.unlock()
                            }
                        }
                    case let .fellBack(reason):
                        if self.world2AuthorityRequested { self.physicsPublicationMetrics?.recordRejected() }
                        NSLog("World2 frame rejected, retaining last committed state: %@", reason)
                        if self.world2AuthorityRequested, let released = candidate.recoveredTerminationSnapshot {
                            do {
                                world2Archive = try candidate.archive()
                                nextSnapshot = released
                                recoveredTerminationPublished = true
                                gestureTerminationFollowup = true
                            } catch {
                                NSLog("World2 gesture release archive unavailable: %@", String(describing: error))
                            }
                        }
                        self.lock.lock()
                        self.world2FailureReason = reason
                        self.world2AuthorityStalled = self.world2AuthorityRequested
                        self.lock.unlock()
                    case .inactive:
                        if !candidate.isWaitingForInitialArchive {
                            self.lock.lock()
                            self.world2FailureReason = candidate.fallbackReason ?? "candidate became inactive"
                            self.world2AuthorityStalled = self.world2AuthorityRequested
                            self.lock.unlock()
                        }
                    }
                }
                if self.world2AuthorityRequested {
                    // Archive success is part of acceptance, including a recovered gesture-termination frame.
                    let actualScope = self.world2BackendCandidate?.connectionScope
                    if acceptedWorld2Cadence != nil || recoveredTerminationPublished {
                        nextConnectionScope = actualScope
                    } else if let previous = lastConnectionScope, let actualScope, previous === actualScope {
                        nextConnectionScope = previous
                    } else {
                        // Retain the old pixels while preventing their IDs from targeting a replacement scene.
                        nextConnectionScope = nil
                    }
                }
                let snapshot = nextSnapshot ?? WorldSnapshot(tick: 0, simTime: 0, balloons: [],
                    connections: [], sharedNozzleNodes: [], isPaused: false,
                    effectiveTimeScale: 0, stepDuration: 0)

                // §3「没有进行中的交互」：抓取看快照（`isGrabbed`对物理有真正的持久状态），
                // 球皮外力/拖拽/按住充放气看`gestureCommandActive`（没有对应的快照字段，只能从
                // 命令流的Begin/End推断），框选看`activeMarquee`。
                let interactionActive = self.gestureCommandActive || self.router.activeMarquee != nil
                    || snapshot.balloons.contains { $0.isGrabbed }
                // 批三：静止判据的持续时间阈值开放成设置项（§6「静止时降频开关与阈值」）。
                // 只在这条线程里写`quietDetector`（既有的单一写者约定，见该属性的注释），
                // 直接读`settingsStore.settings`是既有跨线程只读约定（与`physicsHz`同样的用法）。
                self.quietDetector.persistenceSeconds = self.settingsStore.settings.quietMotionPersistenceSeconds
                let quiet = self.quietDetector.observe(balloons: snapshot.balloons, now: now,
                                                       windowsChanged: windowsChanged,
                                                       interactionActive: interactionActive)

                self.lock.lock()
                if world2Archive != nil && self.world2StartupConnectionsInArchive {
                    // The first complete 2.x archive owns these connections. Until it exists, retain the
                    // restoration record instead of consuming links from a rejected startup.
                    if self.pendingConnectionRestoration?.replacing.isEmpty == true {
                        self.pendingConnectionRestoration = nil
                    }
                    self.world2StartupConnectionsInArchive = false
                }
                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                // An autosave failure can arrive while Core finishes its current tick.
                // Keep that World in memory; never re-admit or drain another command.
                guard self.ordinaryCheckpointFailure == nil else {
                    self.running = false
                    self.lock.unlock()
                    break
                }
                // Check before assigning latestSnapshot or scheduling restoration links.
                guard self.ordinaryRestoreAdmission.acceptsPublication(snapshot) else {
                    self.lock.unlock(); continue
                }
                if let restoration = self.pendingConnectionRestoration,
                   self.startupTransfer.isCurrent(restoration.sourceGeneration),
                   let ids = self.ordinaryRestoreAdmission.completedArchiveIDs(snapshot) {
                    let connectionCommands: [WorldCommand]
                    do {
                        guard let promise = restoration.startupPromise else {
                            throw NC7StorageFailure(operation: "startup-connections", reason: "Missing pre-begin promise")
                        }
                        connectionCommands = try promise.bind(orderedBirthIDs: ids, windows: raw.windows)
                    } catch {
                        let failure = OrdinaryPersistenceBoundary.recordProducerFailure(String(describing: error),
                            hold: &self.ordinaryCheckpointHold, invalidateAdmission: { self.ordinaryRestoreAdmission.invalidate() },
                            markMutationPending: { NC7StableCheckpoint.mutationPending() },
                            requestStop: { self.running = false; self.physicsWakeSignal.signal() })
                        self.ordinaryStorageEligible = false
                        self.lock.unlock()
                        DispatchQueue.main.async { [weak self] in self?.enterOrdinaryCheckpointQuarantine(failure) }
                        break
                    }
                    guard self.ordinarySubmissionRevision < UInt64.max else { NC7StableCheckpoint.failClosed("Submission revision exhausted") }
                    self.ordinarySubmissionRevision += 1
                    let fencedConnections: [WorldCommand] = [.ordinaryBeginConnectionBatch(revision: self.ordinarySubmissionRevision, requestedCount: connectionCommands.count)]
                        + connectionCommands + [.ordinaryCommandFence(revision: self.ordinarySubmissionRevision)]
                    if self.ordinaryFluidSession != nil {
                        self.ordinaryFluidSession?.queueConnections(fencedConnections, revision: self.ordinarySubmissionRevision)
                    } else { self.pendingCommands.append(contentsOf: fencedConnections) }
                    self.ordinaryRestoreAdmission.connectionsQueued(after: snapshot.ordinaryPublication,
                        revision: self.ordinarySubmissionRevision, commands: connectionCommands)
                    self.pendingConnectionRestoration = nil
                }
                #else
                if let restoration = self.pendingConnectionRestoration,
                   self.startupTransfer.isCurrent(restoration.sourceGeneration),
                   let connectionCommands = WorldPersistence.connectionCommandsIfReady(
                    from: restoration.saved, replacing: restoration.replacing,
                    restoredCount: restoration.restoredCount, snapshot: snapshot,
                    windows: raw.windows) {
                    self.pendingCommands.append(contentsOf: connectionCommands)
                    self.pendingConnectionRestoration = nil
                }
                #endif
                self.birthWork.complete(backendPending: self.world2AuthorityRequested
                    ? self.world2BackendCandidate?.hasPendingBirths == true : self.world.hasPendingBirths)
                self.latestSnapshot = snapshot
                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                self.ordinaryMaterialState = self.world.ordinaryMaterialCommandState
                self.ordinaryAdmissionBeforePending = nil; self.ordinarySettingsBeforePending = nil
                #endif
                #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
                self.ordinaryRestoreAdmission.observe(snapshot,
                    deferred: self.startupTransfer.hasPending,
                    births: self.world.hasPendingBirths, queuedCommands: !self.pendingCommands.isEmpty || self.scopedConnectionCommands.hasPending || self.ordinaryFluidSession?.isPending == true,
                    pendingConnections: self.pendingConnectionRestoration != nil, windows: raw.windows)
                if let message = self.ordinaryRestoreAdmission.terminalFailure {
                    let failure = OrdinaryPersistenceBoundary.recordProducerFailure(message,
                        hold: &self.ordinaryCheckpointHold,
                        invalidateAdmission: { self.ordinaryRestoreAdmission.invalidate() },
                        markMutationPending: { NC7StableCheckpoint.mutationPending() },
                        requestStop: { self.running = false; self.physicsWakeSignal.signal() })
                    self.ordinaryStorageEligible = false
                    self.lock.unlock()
                    DispatchQueue.main.async { [weak self] in self?.enterOrdinaryCheckpointQuarantine(failure) }
                    break
                }
                #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
                let gasRouteReadyToRetain = !NC7OrdinaryGasProductFactory.compiled
                    || self.ordinaryGasRouteState.shouldRetain(admitted: self.ordinaryRestoreAdmission.canCommit
                        && self.ordinaryMaterialState?.targets.contains(where: { $0.removing }) == false)
                #else
                let gasRouteReadyToRetain = true
                #endif
                if !gasRouteReadyToRetain {
                    self.ordinaryStorageEligible = false
                } else {
                    do {
                        let fluidReady = snapshot.ordinaryFluidStartupState == .notSelected || snapshot.ordinaryFluidStartupState == .completed
                        if !fluidReady { self.ordinaryStorageEligible = false }
                        let capturedArchive = try WorldPersistence.savedForOrdinaryCapture(from: snapshot, windows: raw.windows, allowPending: !fluidReady)
                        let retained = try NC7StableCheckpoint.observeRuntimeWorld(
                            capturedArchive,
                            admitted: fluidReady && self.ordinaryRestoreAdmission.canCommit && snapshot.ordinaryWorldEpoch != nil
                                && publicationSettings.map {
                                    let physics = NC7AppliedSettings(settings: $0).physics
                                    return physics == self.world.settings && SelectedDryAppBridge.settingsMatch(snapshot, physics: physics)
                                } == true,
                            provenance: publicationSettings.flatMap { settings in snapshot.ordinaryWorldEpoch.map { epoch in
                                OrdinaryReleaseCoordinator.Publication(epoch: epoch,
                                    publication: snapshot.ordinaryPublication, settings: settings)
                            } })
                        self.ordinaryStorageEligible = retained
                        if retained { self.latestOrdinaryArchive = capturedArchive }
                        // Core/admission completion differs from publication-bound storage eligibility.
                        self.startupTransfer.completeStartup(admitted: fluidReady && self.ordinaryRestoreAdmission.canCommit)
                        self.scheduleOrdinaryDeferredStartupConfiguration()
                    } catch {
                        // Pure publication capture does not enter the lease or write bytes.
                        let failure = self.ordinaryCheckpointHold.latch(.precommitRefused(String(describing: error)))
                        self.ordinaryRestoreAdmission.invalidate()
                        self.running = false
                        // Producer owns this lock. It must finish and signal before main joins.
                        DispatchQueue.main.async { [weak self] in self?.enterOrdinaryCheckpointQuarantine(failure) }
                    }
                }
                #endif
                self.latestConnectionScope = nextConnectionScope
                if let published = acceptedWorld2Cadence {
                    self.physicsPublicationMetrics?.recordAccepted(tick: published.tick,
                        worldTime: published.time, advancedTime: published.advance,
                        work: published.work)
                }
                if recoveredTerminationPublished { self.physicsPublicationMetrics?.recordRecoveredTermination() }
                self.latestWorld2Archive = world2Archive
                self.allQuietFlag = quiet
                self.physicsStepDurations.append(snapshot.stepDuration)
                if self.physicsStepDurations.count > 600 { self.physicsStepDurations.removeFirst(self.physicsStepDurations.count - 600) }
                #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE && BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
                let lifecycleObserver = self.ordinaryStorageEligible ? self.lifecyclePublicationObserver : nil
                if self.ordinaryStorageEligible { self.recordLifecyclePath("accepted-real-producer-publication") }
                #endif
                self.lock.unlock()
                #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE && BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
                lifecycleObserver?(snapshot)
                #endif

                // 「安静」结论翻转时才主动请主线程重新求值（边沿触发）：`full`档下气球通常一直在动，
                // 这条几乎不会触发，不给§8要求"不变"的full路径添加每tick一次的主线程派发开销；
                // `idle`档下这是退出idle最主要的通路，不能只靠被压低速率的`CADisplayLink`兜底
                // （那条路径在idle下可能被降到每秒几次，达不到"立刻回full"的要求）。
                let currentEmpty = snapshot.balloons.isEmpty
                if quiet != lastReportedQuiet || currentEmpty != lastReportedEmpty {
                    lastReportedQuiet = quiet
                    lastReportedEmpty = currentEmpty
                    DispatchQueue.main.async { [weak self] in self?.reevaluatePower() }
                }

                // 「物理演算频率」与「减速」后行为都作用在这里；idle档用§1.1写死的5 Hz，
                // reduced档用§5可配的演算Hz（批三新增，默认20）。
                let targetHz: Double
                switch level {
                case .idle: targetHz = PowerGovernor.idlePhysicsHz
                case .reduced: targetHz = Double(max(self.settingsStore.settings.energySavingReducedPhysicsHz, 1))
                default: targetHz = Double(self.settingsStore.settings.physicsHz)
                }
                let tick = Double(self.slowDownFactor) / Double(max(targetHz, 1))
                let spent = ProcessInfo.processInfo.systemUptime - now
                // **这一觉必须能被输入打断**（需求方2026-09-18「点击气球之后过零点几秒才跟手」）：
                // `idle`档的tick是1/5秒，原来的`Thread.sleep`睡满了才会回到循环开头去看队列，
                // 鼠标按下发出的`grabBegin`最坏就要压在队列里200 ms。改成可超时的信号量等待，
                // `enqueue(_:)`收到命令时发一次信号把剩下的时间跳过；超时路径与`sleep`等价。
                if spent < tick {
                    _ = self.physicsWakeSignal.wait(timeout: .now() + (tick - spent))
                } else {
                    // 超出tick时微让步 0.5ms 给系统调度器与渲染线程，防止物理线程死霸占单核 100%
                    Thread.sleep(forTimeInterval: 0.0005)
                }
            }
        }
        t.name = "BalloonSpace.Physics"
        t.qualityOfService = .userInteractive
        physicsThread = t
        t.start()
    }

    /// 真正停物理线程（决策184批一，§7）：`running`置假，等旧线程跑完当前一轮再返回——
    /// `Thread`没有公开的join API，用信号量顶替。返回之后再调`startPhysicsThread()`
    /// 是安全的：旧的`while self.running`循环这时一定已经退出，不会有两条线程同时读写`world`。
    private func stopPhysicsThreadForPowerSaving() {
        recordLifecyclePath("stopPhysicsThreadForPowerSaving")
        guard physicsThread != nil || physicsThreadDone != nil else { return }
        precondition(Thread.current !== physicsThread, "Cannot join the physics producer from itself")
        running = false
        physicsWakeSignal.signal()
        physicsThreadDone?.wait()
        recordLifecyclePath("physics-exit-semaphore-consumed")
        physicsThreadDone = nil
        physicsThread = nil
    }

    func enqueue(_ commands: [WorldCommand]) {
        enqueue(commands, startupGeneration: nil)
    }

    func appearanceIPCWorldGeneration() -> UUID? {
        #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
        return r141OwnedRuntime?.worldFileCaptureGeneration()
        #else
        return nil
        #endif
    }

    /// IPC acknowledgement is admission/queueing, never a World-step receipt.
    /// Owned submit can accept a subset then throw; propagate it without replay.
    func enqueueIPC(_ commands: [WorldCommand], worldGeneration: UUID? = nil) throws -> String {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime {
            try runtime.submit(commands, worldGeneration: worldGeneration)
            return commands.isEmpty ? "ignored" : "queued"
        }
        #endif
        if worldGeneration != nil { throw IPCError(L("当前世界已切换，请重试此命令。")) }
        switch enqueueWithResult(commands) {
        case .accepted: return "queued"
        case .scheduled: return "scheduled"
        case .deferredConfiguration: return "deferred"
        case .ignored: return "ignored"
        case .canceled: throw IPCError("Command submission canceled")
        case .unavailable: throw IPCError("Command submission unavailable")
        case .rejectedBusy: throw IPCError("Command submission rejected: busy")
        case let .rejectedUnsupportedControl(reason): throw IPCError(reason)
        }
    }

    func enqueueWithResult(_ commands: [WorldCommand]) -> StartupCommandTransfer.SubmissionResult {
        enqueue(commands, startupGeneration: nil)
    }

    @discardableResult
    private func enqueue(_ commands: [WorldCommand], startupGeneration: Int?, ordinaryRestorationBatch: Bool = false,
                         ordinaryResetBatch: Bool = false, sourceGeneration: Int? = nil,
                         settingsEnvelope: NC7AppliedSettings? = nil,
                         pressureGesture: PressureRouterGestureID? = nil) -> StartupCommandTransfer.SubmissionResult {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime {
            do {
                try runtime.submit(commands, pressureGesture: pressureGesture, coalescingPairConnection: true)
                return commands.isEmpty ? .ignored : .accepted
            }
            catch { FileHandle.standardError.write(Data(("R141 product input refused: \(error)\n").utf8)); return .unavailable }
        }
        #endif
        if commands.contains(where: { if case .pause = $0 { return true }; return false }) {
            let retired = layers.futurePressureCancellation.revoke()
            if Thread.isMainThread { layers.retireFuturePressure(cancelledEpoch: retired) }
            else { DispatchQueue.main.async { [weak self] in self?.layers.retireFuturePressure(cancelledEpoch: retired) } }
        }
        guard !commands.isEmpty || startupGeneration != nil || ordinaryRestorationBatch || ordinaryResetBatch else { return .ignored }
        // Capture identity before crossing the main queue. Never relabel old work
        // with the current world's generation or a new submission revision.
        lock.lock()
        let source = sourceGeneration ?? startupTransfer.generation
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard ordinaryCheckpointFailure == nil else { lock.unlock(); return .unavailable }
        let requestsRetirement = ordinaryResetBatch || commands.contains { command in
            if case .removeBalloon = command { return true }
            return false
        }
        guard !requestsRetirement || OrdinaryRestoreRoutePolicy.permitsRetirement(startupReady: startupTransfer.phase == .ready) else {
            lock.unlock(); return .rejectedBusy
        }
        let originAdmission = startupTransfer.admission(commands, sourceGeneration: source,
            startupGeneration: startupGeneration, reset: ordinaryResetBatch)
        if originAdmission == .deferredConfiguration {
            // Raw intent is held under the source lock even for an off-main producer.
            let result = startupTransfer.deferReleasedConfiguration(commands, sourceGeneration: source)
            if startupTransfer.phase == .starting, let settingsEnvelope {
                ordinaryDeferredStartupSettings = settingsEnvelope
            }
            lock.unlock()
            return result
        }
        guard originAdmission == .accepted else {
            lock.unlock()
            NSLog("NC7 command terminated before scheduling: unavailable or canceled source")
            return originAdmission
        }
        #endif
        lock.unlock()
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.enqueue(commands, startupGeneration: startupGeneration,
                ordinaryRestorationBatch: ordinaryRestorationBatch, ordinaryResetBatch: ordinaryResetBatch,
                sourceGeneration: source, settingsEnvelope: settingsEnvelope) }
            return .scheduled
        }
        lock.lock()
        let sourceIsCurrent = startupTransfer.isCurrent(source)
            && (startupGeneration.map { startupTransfer.matches($0) } ?? true)
        lock.unlock()
        guard sourceIsCurrent else { NSLog("NC7 command canceled: source generation expired"); return .canceled }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        lock.lock()
        let lifecycleResult = startupTransfer.admission(commands, sourceGeneration: source,
            startupGeneration: startupGeneration, reset: ordinaryResetBatch)
        lock.unlock()
        guard lifecycleResult == .accepted else {
            NSLog("NC7 command rejected: world is unavailable during release/startup")
            return lifecycleResult
        }
        lock.lock(); let restoring = ordinaryRestoreAdmission.isRestoring; lock.unlock()
        if restoring && startupGeneration == nil && !ordinaryRestorationBatch && !ordinaryResetBatch {
            let safe = commands.allSatisfy { command in
                switch command {
                case .registerMesh, .applySettings, .setNextGas, .selectionChanged, .pause, .resume, .removeBalloon: return true
                default: return false
                }
            }
            guard safe else { NSLog("NC7 command rejected: restoration is incomplete; original world retained"); return .unavailable }
        }
        #endif
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        let effectiveCommands: [WorldCommand]
        lock.lock()
        do {
            guard let state = ordinaryMaterialState else { lock.unlock(); return .unavailable }
            #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
            if NC7OrdinaryGasProductFactory.compiled {
                try ordinaryGasRouteState.require(epoch: world.ordinaryWorldEpoch, generation: startupTransfer.generation)
                try NC7OrdinaryGasProductFactory.validateCommands(commands,
                    selection: NC7OrdinaryAppCandidate.preparedWorldSelection)
            }
            #endif
            let accepted = try OrdinaryMaterialCommandAdmission.project(pendingCommands, from: state)
            _ = try OrdinaryMaterialCommandAdmission.project(commands, from: accepted, dailyPositionedBirths: true)
            // Check the whole request before placement, decoration RNG or selected gas changes.
            effectiveCommands = try NC7BirthCommandNormalizer.normalize(commands, assets: loadedAssets,
                settings: accepted.settings, obstacles: latestObstacles, existing: latestSnapshot?.balloons ?? [],
                resolveDecor: { self.resolveOverlayDecor(shape: $0) })
            _ = try OrdinaryMaterialCommandAdmission.project(effectiveCommands, from: accepted)
        } catch {
            lock.unlock(); NSLog("NC7 control rejected before mutation: %@", String(describing: error))
            return .rejectedUnsupportedControl(String(describing: error))
        }
        lock.unlock()
        #else
        let effectiveCommands = normalizeSpawnCommands(commands).map { command -> WorldCommand in
            if world2AuthorityRequested, case let .applySettings(settings) = command {
                return .applySettings(World2BackendCandidate.uniformGasSettings(settings))
            }
            return command
        }
        #endif
        lock.lock()
        guard startupTransfer.isCurrent(source) else {
            lock.unlock(); NSLog("NC7 command canceled: source generation expired"); return .canceled
        }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        let finalAdmission = startupTransfer.admission(commands, sourceGeneration: source,
            startupGeneration: startupGeneration, reset: ordinaryResetBatch)
        guard finalAdmission == .accepted else {
            lock.unlock(); NSLog("NC7 command rejected: lifecycle changed before admission"); return finalAdmission
        }
        #endif
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        // Recheck before consuming a ticket or changing any admission state.
        guard !requestsRetirement || OrdinaryRestoreRoutePolicy.permitsRetirement(startupReady: startupTransfer.phase == .ready) else {
            lock.unlock(); return .rejectedBusy
        }
        #endif
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        if startupGeneration != nil, var restoration = pendingConnectionRestoration {
            do {
                let promise = try WorldPersistence.StartupConnectionPromise(archive: restoration.saved,
                    windows: latestObstacles.windows)
                restoration.startupPromise = promise
                ordinaryRestoreAdmission.plannedConnections(count: promise.expectedCount)
                ordinaryFluidConnectionCount = promise.expectedCount
                pendingConnectionRestoration = promise.expectedCount == 0 ? nil : restoration
            } catch {
                let failure = OrdinaryPersistenceBoundary.recordProducerFailure(String(describing: error),
                    hold: &ordinaryCheckpointHold, invalidateAdmission: { self.ordinaryRestoreAdmission.invalidate() },
                    markMutationPending: { NC7StableCheckpoint.mutationPending() },
                    requestStop: { self.running = false; self.physicsWakeSignal.signal() })
                lock.unlock()
                DispatchQueue.main.async { [weak self] in self?.enterOrdinaryCheckpointQuarantine(failure) }
                return .unavailable
            }
        }
        #endif
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if NC7OrdinaryGasProductFactory.compiled {
            do { try ordinaryGasRouteState.require(epoch: world.ordinaryWorldEpoch, generation: startupTransfer.generation) }
            catch { lock.unlock(); return .canceled }
        }
        #endif
        for command in effectiveCommands {
            if case let .setNextGas(species) = command { nextSpawnGas = species }
        }
        if let generation = startupGeneration {
            guard startupTransfer.consume(generation: generation) else {
                lock.unlock()
                return .canceled
            }
        }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard ordinaryCheckpointFailure == nil else { lock.unlock(); return .unavailable }
        if ordinaryResetBatch {
            // A partial fresh startup may already contain bodies. Retirement needs
            // physical time, so it cannot run under the fresh-startup dt-zero gate.
            guard startupTransfer.phase == .ready else { lock.unlock(); return .rejectedBusy }
            // Invalidate old producers before assigning the reset revision,
            // at the same lock boundary as admission and queue publication.
            startupTransfer.cancelForReset(pendingCommands: &pendingCommands)
            #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
            if NC7OrdinaryGasProductFactory.compiled {
                ordinaryGasRouteState.advanceAfterReset(to: startupTransfer.generation)
                selectedDryWorldActive = ordinaryGasRouteState.captureSelectedDryCold
            }
            #endif
            scopedConnectionCommands.clear()
            latestConnectionScope = nil
            pendingConnectionRestoration = nil
        }
        let hasRequests = NC7BirthCommandNormalizer.requestedBirthCount(effectiveCommands) > 0
        if hasRequests && ordinaryRestoreAdmission.hasPendingBirthBatch && startupGeneration == nil
            && !ordinaryResetBatch && !ordinaryRestorationBatch {
            lock.unlock(); NSLog("NC7 birth rejected: an earlier batch is still pending"); return .rejectedBusy
        }
        guard ordinarySubmissionRevision < UInt64.max else { NC7StableCheckpoint.failClosed("Submission revision exhausted") }
        ordinarySubmissionRevision += 1
        let prepared = NC7OrdinarySubmission.prepare(effectiveCommands, revision: ordinarySubmissionRevision,
            reset: ordinaryResetBatch, replacementArchive: ordinaryRestorationBatch
                || (startupGeneration != nil && ordinaryRestoreAdmission.isRestoring),
            forceBirthBatch: startupGeneration != nil || ordinaryResetBatch)
        if ordinaryAdmissionBeforePending == nil {
            ordinaryAdmissionBeforePending = ordinaryRestoreAdmission
            ordinarySettingsBeforePending = ordinarySubmittedSettings
        }
        ordinaryRestoreAdmission.submitted(prepared, revision: ordinarySubmissionRevision,
            epoch: world.ordinaryWorldEpoch, publication: latestSnapshot?.ordinaryPublication ?? 0)
        ordinarySubmittedSettings = NC7AppliedSettings.lastAcceptedSettings(commands: effectiveCommands,
            envelope: settingsEnvelope, previous: ordinarySubmittedSettings)
        if ordinaryFluidSession?.isPending == true, let batch = prepared.batch {
            guard startupGeneration != nil, batch.purpose == .archive, batch.replaceAll else {
                lock.unlock(); return .unavailable
            }
            ordinaryFluidSession?.queueBirth(prepared, expectedConnections: ordinaryFluidConnectionCount)
        } else { pendingCommands.append(contentsOf: prepared.commands) }
        NC7StableCheckpoint.mutationPending()
        #else
        pendingCommands.append(contentsOf: effectiveCommands)
        startupTransfer.completeStartup(admitted: true)
        #endif
        allQuietFlag = false
        let needsPhysicsWake = quietWakeLatch.request()
        lock.unlock()
        for command in effectiveCommands {
            if PowerGovernor.isInteractionBeginCommand(command) { gestureCommandActive = true }
            if PowerGovernor.isInteractionEndCommand(command) { gestureCommandActive = false }
        }
        reevaluatePower()
        if needsPhysicsWake { physicsWakeSignal.signal() }
        return .accepted
    }

    /// A desktop click cancels quiet-motion saving; system lock and sleep state are owned by system notifications.
    func wakeFromQuiet() {
        lock.lock()
        allQuietFlag = false
        let needsPhysicsWake = quietWakeLatch.request()
        lock.unlock()
        reevaluatePower()
        if needsPhysicsWake { physicsWakeSignal.signal() }
    }

    // MARK: 节能仲裁的求值与接线（决策184排期批一）

    @MainActor private func startApplicationEnergySourceMonitoring() {
        applicationEnergySource.onChange = { [weak self] _, retained in
            guard let self else { return }
            if self.settingsStore.settings.applicationEnergySourceRetained != retained {
                self.settingsStore.update { $0.applicationEnergySourceRetained = retained }
            }
            self.reevaluatePower()
        }
        applicationEnergySource.start(settings: settingsStore.settings)
    }

    private func applyApplicationEnergySourceSettings() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.applyApplicationEnergySourceSettings() }
            return
        }
        MainActor.assumeIsolated {
            applicationEnergySource.configure(settings: settingsStore.settings)
        }
    }

    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    /// Owned runtimes do not use the legacy thread/World release controller.
    /// Reuse its pure governor, but apply the result only to the owned lifecycle.
    private func r141ReevaluatePower() {
        precondition(Thread.isMainThread)
        guard !r141PowerArbitrating else { r141PowerReevaluationPending = true; return }
        r141PowerArbitrating = true
        defer {
            r141PowerArbitrating = false
            if r141PowerReevaluationPending {
                r141PowerReevaluationPending = false
                DispatchQueue.main.async { [weak self] in self?.reevaluatePower() }
            }
        }
        let s = settingsStore.settings
        var state = PowerGovernor.State()
        state.noBalloonsSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingNoBalloonsEnabled
        state.noBalloons = state.noBalloonsSavingEnabled && !worldReleased && (r141OwnedRuntime?.noBalloonsForPower() ?? false)
        state.screenLockSavingEnabled = s.idlePowerSavingEnabled && s.powerSavingScreenLockEnabled
        state.screenLocked = powerState.screenLocked
        state.displayAsleep = powerState.displayAsleep
        state.systemAsleep = powerState.systemAsleep
        state.thermalSustained = powerState.thermalSustained
        state.energySavingManual = s.energySavingModeManualEnabled
        state.energySavingBattery = s.energySavingModeOnBatteryEnabled && isOnBatteryPowerCached
        state.energySavingLowPower = s.energySavingModeLowPowerEnabled && ProcessInfo.processInfo.isLowPowerModeEnabled
        state.energySavingBehaviorLevel = s.energySavingBehavior.powerLevel
        state.energySavingApplications = MainActor.assumeIsolated { applicationEnergySource.isActive }
        state.applicationEnergySavingBehaviorLevel = s.applicationEnergySavingBehavior.powerLevel
        state.manualRelease = manualReleaseRequested
        let decision = PowerGovernor.evaluate(state)
        lock.lock()
        let previousLevel = currentPowerLevel
        currentPowerLevel = decision.level; currentPowerExplanation = decision.explanation
        lock.unlock()

        if worldReleased {
            // A weaker freeze still owns the stopped session; no unnecessary load.
            guard decision.level < .frozen else { return }
            do {
                try startR141OwnedRuntime(resumingEnergyRelease: true)
                worldReleased = false
                configureNativeProductMenus()
            } catch {
                NSLog("R22 restore failed; checkpoint retained: %@", String(describing: error))
                return
            }
        }
        guard let runtime = r141OwnedRuntime else { return }
        let frozen = decision.level >= .frozen
        if frozen { layers.invalidateFuturePressure(); router.cancelCurrentInteraction() }
        let lightingChanged = applyReducedBalloonLighting(level: decision.level)
        runtime.applyPower(level: decision.level, physicsHz: s.physicsHz, maxRenderFPS: s.maxRenderFPS,
            reducedPhysicsHz: s.energySavingReducedPhysicsHz, reducedRenderFPS: s.energySavingReducedRenderFPS)
        refreshEffectiveTimeScaleReadout()
        layers.powerLevel = decision.level
        // Do not rebuild a user-hidden desktop merely because a source exits.
        let shouldHide = decision.level >= .frozenHidden
        let visibilityChanged = overlayHiddenForPowerSaving != shouldHide
        overlayHiddenForPowerSaving = shouldHide
        if layers.nativeDesktopVisible {
            if visibilityChanged { layers.setOverlayHidden(shouldHide) }
            if previousLevel == .frozenHidden, decision.level == .frozen {
                runtime.refreshRevealedFrozenWorld()
            }
        }
        if lightingChanged && !frozen && previousLevel < .frozen && layers.nativeDesktopVisible {
            try? runtime.refreshPresentation()
        }
        let captureHz = Double(decision.level == .reduced ? min(s.captureHz, s.energySavingReducedCaptureHz) : s.captureHz)
        // Keep startup tracking alive until there is a checkpoint to suspend.
        if runtime.canWriteCheckpoint {
            if frozen {
                if !r141TrackerFrozen { tracker.stop(); r141TrackerFrozen = true }
            } else if r141TrackerFrozen || r141AppliedCaptureHz != captureHz {
                tracker.stop(); tracker.resetVelocityHistory()
                tracker.captureHz = captureHz; tracker.start(mode: trackerMode())
                r141TrackerFrozen = false
            }
            r141AppliedCaptureHz = captureHz
        }
        if decision.level == .released, runtime.canWriteCheckpoint {
            if !r141ReleaseOwnedResources(runtime) {
                lock.lock(); currentPowerLevel = .frozen
                currentPowerExplanation = "frozen：释放保存失败，保留当前世界与待处理命令"; lock.unlock()
                if manualReleaseRequested {
                    // A refused manual release does not own a persistent freeze.
                    manualReleaseRequested = false
                    if decision.reasons == [.manualRelease] { r141PowerReevaluationPending = true }
                    if !LiquidReleaseBootstrap.isHeadless, let error = r141SaveError {
                        DispatchQueue.main.async {
                            let alert = NSAlert(error: error)
                            alert.messageText = L("无法释放所有资源，当前世界已保留。")
                            alert.runModal()
                        }
                    }
                }
            }
        }
    }

    private func r141ReleaseOwnedResources(_ runtime: R141OwnedAppRuntime) -> Bool {
        runtime.beginTermination()
        do {
            try runtime.saveCheckpoint()
            try NC7StableCheckpoint.drain()
        } catch {
            runtime.cancelTermination()
            r141SaveError = error
            NSLog("R22 release save failed; live state retained: %@", String(describing: error))
            return false
        }
        let savedPhysics = effectivePhysicsSettings
        // No dead weak-runtime closure may block changing or clearing sources
        // while released. Physics changes need the live session's admission.
        settingsStore.ownedSettingsCommit = nil
        settingsStore.ordinaryUpdateAdmission = { settings in
            guard NC7AppliedSettings(settings: settings).physics == savedPhysics else {
                throw IPCError("Resume rendering before changing physics settings; released checkpoint retained")
            }
        }
        r141ConfigureVisibleUI(false)
        tracker.stop(); r141TrackerFrozen = true
        runtime.stop(); r141OwnedRuntime = nil
        layers.renderer?.r141OwnedGeometry = [:]
        lock.lock(); latestSnapshot = nil; lock.unlock()
        worldReleased = true
        configureNativeProductMenus()
        return true
    }
    #endif

    /// 「无气球」的口径（§7）：世界里一只气球都没有，且没有排队等出生的命令。
    ///
    /// 两者都要看：只看气球数的话，「刚发出出生命令、物理线程还没来得及消费」的一瞬间会被
    /// 误判成无气球，把线程停下——线程一旦停了，队列里那条命令就再也没人处理，气球永远生不出来。
    /// 启动时的出生命令还压在`startupTransfer`里、没搬进`pendingCommands`那段窗口
    /// （决策164，等第一份真窗口表）同样按「有命令待发」处理，否则应用会在出生第一只气球之前
    /// 就把自己冻住。
    private func computeNoBalloons() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return birthWork.isEmptyWorld(hasBalloons: !(latestSnapshot?.balloons.isEmpty ?? true),
            pendingCommands: pendingCommands, hasDeferredStartup: startupTransfer.isDeferred)
    }

    /// 把当前系统状态喂给`PowerGovernor`，把结论接到`powerRuntime`这一层。由通知回调
    /// （锁屏/休眠/会话切换）与`frameTick`（兜底探测「无气球」）共同触发，也由`enqueue(_:)`
    /// 在收到出生命令时触发。是幂等的——重复用同样的状态调用不会重复停/起
    /// （`PowerRuntimeController.apply`按`isFrozen`去抖）。
    ///
    /// 只在主线程执行：`IPCServer`跑在自己的队列上，`enqueue(_:)`可能从那条队列触发这里，
    /// 而这里最终会碰`displayLink`（AppKit/CoreAnimation对象）与`tracker`，都要求主线程。
    private func reevaluatePower() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in self?.reevaluatePower() }
            return
        }
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        r141ReevaluatePower()
        return
        #endif
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        // Backfill can synchronously notify settingsChanged -> reevaluatePower.
        // Defer nested arbitration so resume constructs only one fresh World.
        guard ordinaryPowerArbitration.begin() else { return }
        defer {
            if ordinaryPowerArbitration.finish() {
                DispatchQueue.main.async { [weak self] in self?.reevaluatePower() }
            }
        }
        lock.lock(); let checkpointFailure = ordinaryCheckpointFailure; lock.unlock()
        if let checkpointFailure {
            enterOrdinaryCheckpointQuarantine(checkpointFailure)
            return
        }
        #endif
        // §6「逐项开关」：总开关（`idlePowerSavingEnabled`）关闭时，下面五条批一二的理由全部
        // 不参与仲裁，行为等价于批一二没有这些设置项之前——这是"全部默认开启，逐位不变"的由来
        // （每个子开关默认true，总开关默认true）。
        let s = settingsStore.settings
        let globalOn = s.idlePowerSavingEnabled
        powerState.noBalloonsSavingEnabled = globalOn && s.powerSavingNoBalloonsEnabled
        powerState.screenLockSavingEnabled = globalOn && s.powerSavingScreenLockEnabled
        powerState.quietMotionSavingEnabled = globalOn && s.powerSavingQuietMotionEnabled
        powerState.spaceHiddenSavingEnabled = globalOn && s.powerSavingSpaceHiddenEnabled
        powerState.fullscreenSavingEnabled = globalOn && s.powerSavingFullscreenEnabled
        // `worldReleased`时世界被故意清空（`teardownWorldForRelease()`），`computeNoBalloons()`
        // 会照实返回true——如果让它参与仲裁，`noBalloons`这条理由自己就会要求`frozen`，
        // 而`released`一旦退到`frozen`就不再`< .frozen`，`reconfigureWorldAfterRelease()`
        // 永远等不到触发的那一刻，变成死锁（"因为没气球所以冻结，因为冻结所以一直没气球"）。
        // `released`本身已经由energySaving那条理由单独把关，不需要`noBalloons`这条重复兜底。
        powerState.noBalloons = worldReleased ? false : computeNoBalloons()
        // §3「静止时降频」：结论由物理线程算好（`quietDetector`只在那条线程上被读写），这里只取数——
        // `powerState`本身保持"只在主线程写"的既有约定。§4的`spaceHidden`/`thermalSustained`
        // 由`activeSpaceChanged()`/`checkThermalPressure()`直接在主线程写，不需要在这里重算。
        lock.lock()
        // 需求方2026-09-18：不能直接用`allQuietFlag`。那是物理线程上一轮写的，描述的是
        // **这次输入到达之前**的世界；还挂着未消费的唤醒请求时它一定是过时的，
        // 照用就会得出「还在静止，继续idle」，鼠标按下要等物理线程那一觉睡完才跟手。
        powerState.allQuiet = quietWakeLatch.effectiveQuiet(physicsThreadQuiet: allQuietFlag)
        lock.unlock()
        // §5节能模式的三个触发条件：手动镜像设置本身；电池/低电量在"这条触发是否打开"与
        // "现在是否真的成立"之间相与——与`thermalSustained`同样"外部记账、内部纯函数"的约定，
        // `PowerGovernor`不需要认识`AppSettings`。
        powerState.energySavingManual = s.energySavingModeManualEnabled
        powerState.energySavingBattery = s.energySavingModeOnBatteryEnabled && isOnBatteryPowerCached
        powerState.energySavingLowPower = presentationEnabled && s.energySavingModeLowPowerEnabled && ProcessInfo.processInfo.isLowPowerModeEnabled
        powerState.energySavingBehaviorLevel = s.energySavingBehavior.powerLevel
        powerState.energySavingApplications = presentationEnabled && MainActor.assumeIsolated { applicationEnergySource.isActive }
        powerState.applicationEnergySavingBehaviorLevel = s.applicationEnergySavingBehavior.powerLevel
        // 菜单栏一级「释放所有资源」（需求方2026-09-18菜单变更第4项）：与上面三个触发条件并列的
        // 第四条理由，只是它要求的档位固定是`released`，不看「启用时」那个四选一。
        powerState.manualRelease = manualReleaseRequested

        let decision = PowerGovernor.evaluate(powerState)

        // §7第1点「released恢复」：要在物理线程被`powerRuntime.apply`重新起动**之前**把世界/表面
        // 准备好，否则线程会先摸到还没重建的`world`。用`< .frozen`（而不是`< .released`）判断
        // "是不是该恢复了"：`frozen`/`frozenHidden`/`released`都是"世界不需要真的跑"的状态，
        // 世界可以放心地留在丢弃状态直到真正要恢复渲染/演算那一刻，避免"released退到frozen但
        // 仍然锁屏"这种中间态里出现一次没有意义的重建。
        if worldReleased && decision.level < .frozen {
            guard reconfigureWorldAfterRelease() else { return }
            worldReleased = false
        }

        powerRuntime.apply(level: decision.level)
        lock.lock()
        currentPowerLevel = decision.level
        currentPowerExplanation = decision.explanation
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        if let blocked = ordinaryLifecycleBlock { currentPowerExplanation += "；" + blocked }
        if let failure = ordinaryCheckpointFailure {
            currentPowerExplanation += "；检查点故障：自动保存暂停，当前世界仍保留（\(failure)）"
        }
        #endif
        lock.unlock()
        applyRateSpecificActions(level: decision.level)
        // 窗口取色跟着档位走（`WindowLightSampler`在`idle`及以上停止抓屏）
        layers.powerLevel = decision.level
        applyOverlayHiddenState(level: decision.level)
        applyReducedDegradeActions(level: decision.level)

        // 世界的丢弃要在物理线程"停"之后——`powerRuntime.apply`在`decision.level >= .frozen`时
        // 已经同步停完物理线程/`CADisplayLink`/追踪线程（`released >= frozen`必然触发这一分支），
        // 所以这里可以放心地把`world`换掉。
        if !worldReleased && decision.level >= .released {
            worldReleased = teardownWorldForRelease()
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            if !worldReleased {
                // A withheld checkpoint retains a frozen live world, not a
                // released world. Keep the visible diagnostic state truthful.
                powerRuntime.apply(level: .frozen)
                lock.lock()
                currentPowerLevel = .frozen
                currentPowerExplanation = "frozen：释放被阻止；已保留当前世界与待处理命令"
                lock.unlock()
                layers.powerLevel = .frozen
                applyRateSpecificActions(level: .frozen)
            }
            #endif
        }
    }

    /// idle/reduced专属的运行时动作（§4「捕获自适应降频」「暂停CADisplayLink」批二；
    /// §5「降低速率」的三个可配速率批三新增）。与`PowerRuntimeController`分开管——那个类只认
    /// "冻结与否"这个二元状态（批一），idle/reduced是介于`full`与`frozen`之间的档位，需要的是
    /// "调低速率"而不是"停掉"，所以单独按档位变化去抖，避免每次`reevaluatePower()`都重复停起
    /// 追踪线程。（原名`applyIdleSpecificActions`，批三加了`reduced`分支后改名。）
    private func applyRateSpecificActions(level: PowerLevel) {
        guard level != appliedLevel else { return }
        defer { appliedLevel = level }
        // frozen及以上：物理线程/`CADisplayLink`/追踪线程已经被`powerRuntime`整体停下，这里的
        // 降频动作没有意义；离开frozen时`makePowerRuntimeController()`里"起"的那几个闭包已经把
        // captureHz设回用户设置，不需要在这里重复处理，等下一次真正落在`full`/`idle`/`reduced`时
        // 这个函数自然会被再调用一次（`level != appliedLevel`）来决定这些值该是什么。
        guard level < .frozen && presentationEnabled else { return }
        let s = settingsStore.settings
        switch level {
        case .idle:
            tracker.stop()
            tracker.captureHz = PowerGovernor.idleCaptureHz
            tracker.start(mode: trackerMode())
            displayLink?.preferredFrameRateRange = AppDelegate.idleFrameRateRange
        case .reduced:
            // §5建议默认15/20/10（演算Hz走`startPhysicsThread()`里的`targetHz`分支，这里管
            // 渲染fps与捕获Hz）。
            tracker.stop()
            tracker.captureHz = Double(s.energySavingReducedCaptureHz)
            tracker.start(mode: trackerMode())
            let fps = Float(max(s.energySavingReducedRenderFPS, 1))
            displayLink?.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: fps, preferred: fps)
        default:
            tracker.stop()
            tracker.captureHz = Double(s.captureHz)
            tracker.start(mode: trackerMode())
            displayLink?.preferredFrameRateRange = AppDelegate.fullFrameRateRange
        }
    }

    // MARK: §4 Space切换与热压力（决策184排期批二）

    /// 切到别的Space降到`idle`（§4）：判断覆盖层是否还在当前Space可见
    /// （`LayerManager.isOnActiveSpace`，`NSWindow.isOnActiveSpace`）。真实时间的"丢弃"不需要
    /// 额外代码——`idle`档本来就是靠§3那套"固定小dt"实现的，物理线程本身从没停过，`last`一直
    /// 跟着真实时钟走，没有"跳过的时间"需要补偿（§7第3点在这里是结构上自动满足）。
    @objc private func activeSpaceChanged() {
        lock.lock()
        pendingObstacleDiscontinuity = true
        resetObstaclesAfterTrackingTime = ProcessInfo.processInfo.systemUptime
        lock.unlock()
        powerState.spaceHidden = !layers.isOnActiveSpace
        reevaluatePower()
    }

    /// §4「热压力」（默认关，新增待办二）：由`ProcessInfo.thermalStateDidChangeNotification`
    /// 触发立刻复查，另外每隔`thermalPollIntervalSeconds`兜底复查——"持续够久了没有"是时间
    /// 累计出来的结论，状态没变化时也需要靠时间推进本身触发复查，不能只靠边沿事件。
    ///
    /// 2026-09-18变更后温度也在这里采（`thermalMonitor`内部向注入的`HIDTemperatureSource`要），
    /// 所以这条定时器从"兜底"变成了主要推动力（见`thermalPollIntervalSeconds`）。
    /// `state:`照旧传真实档位：温度读不到时`ThermalPressureMonitor`拿它走回退判据。
    @objc private func checkThermalPressure() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.checkThermalPressure() }
            return
        }
        let previous = powerState.thermalSustained
        sampleThermalPressure()
        if previous != powerState.thermalSustained { reevaluatePower() }
    }

    private func sampleThermalPressure() {
        powerState.thermalSustained = thermalMonitor.observe(state: ProcessInfo.processInfo.thermalState,
                                                             now: ProcessInfo.processInfo.systemUptime)
    }

    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    private func r141UpdateThermalPolicy() {
        guard !LiquidReleaseBootstrap.isHeadless else { return }
        var policy = settingsStore.powerPolicy
        policy.thermalMitigationEnabled = policy.thermalMitigationEnabled && settingsStore.settings.idlePowerSavingEnabled
        guard policy != thermalMonitor.policy else { return }
        thermalMonitor.policy = policy
        if policy.thermalMitigationEnabled {
            if r141ThermalTimer == nil {
                r141ThermalTimer = Timer.scheduledTimer(withTimeInterval: Self.thermalPollIntervalSeconds, repeats: true) { [weak self] _ in
                    self?.checkThermalPressure()
                }
            }
        } else {
            r141ThermalTimer?.invalidate(); r141ThermalTimer = nil
        }
        // Sample a new policy immediately. Disabling resets elapsed time without a sensor read.
        sampleThermalPressure()
    }
    #endif

    // MARK: §5 节能模式（决策184排期批三，`docs/power-saving-design.md`§5/§6/§7）

    /// `NSProcessInfoPowerStateDidChange`（低电量模式变化）的桥接——`reevaluatePower()`本身
    /// 不是`@objc`（很多调用点不需要走选择器），这里包一层。
    @objc private func reevaluatePowerFromNotification() { reevaluatePower() }

    /// 「使用电池时自动启用」（§5）要查的电源状态：取第一个电源的`kIOPSPowerSourceStateKey`，
    /// 等于`kIOPSBatteryPowerValue`即为电池供电。只读查询，不需要任何权限/entitlement。
    /// 查不到任何电源（例如台式机没有电池）时保守地当作"不在用电池"——不应该无缘无故触发节能模式。
    private static func isOnBatteryPower() -> Bool {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        guard let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: AnyObject]
            else { continue }
            if let state = description[kIOPSPowerSourceStateKey] as? String {
                return state == kIOPSBatteryPowerValue
            }
        }
        return false
    }

    /// 节能模式「冻结并隐藏」的额外动作（§1.1`frozenHidden`，批三）：`powerRuntime`只认
    /// `>= .frozen`这一个二元阈值（物理线程/`CADisplayLink`/追踪线程已经被它停掉），
    /// 这里单独管"要不要额外把覆盖窗口隐藏"，独立去抖（`overlayHiddenForPowerSaving`），
    /// 不跟`appliedLevel`（idle/reduced专属速率动作用的去抖）混在一起。
    /// `released`不需要在这里隐藏——`teardownWorldForRelease()`会把表面整个销毁，
    /// 比"隐藏"更彻底，也不需要再额外调用`setOverlayHidden`。
    private func applyOverlayHiddenState(level: PowerLevel) {
        let shouldHide = level == .frozenHidden
        guard shouldHide != overlayHiddenForPowerSaving else { return }
        overlayHiddenForPowerSaving = shouldHide
        layers.setOverlayHidden(shouldHide)
    }

    @discardableResult
    private func applyReducedBalloonLighting(level: PowerLevel) -> Bool {
        let lightingOff = level == .reduced && settingsStore.settings.energySavingReducedDisableLighting
        guard lightingOff != reducedLightingOverrideActive else { return false }
        reducedLightingOverrideActive = lightingOff
        applyLightingSettings()
        return true
    }

    /// §5「降低速率」附带的三项降级（关光照/降细分/固定扫掠），每项默认关、用户手动开启（定案）。
    /// 只在`level == .reduced`时生效；离开`reduced`（不论去到哪个档位）都要恢复到用户原本的设置。
    private func applyReducedDegradeActions(level: PowerLevel) {
        let active = level == .reduced
        let s = settingsStore.settings
        applyReducedBalloonLighting(level: level)
        let lowerSubdivision = active && s.energySavingReducedLowerSubdivision
        if lowerSubdivision != reducedSubdivisionOverrideActive {
            reducedSubdivisionOverrideActive = lowerSubdivision
            layers.renderer?.setSubdivisionLevel(lowerSubdivision ? 1 : 2)
            layers.invalidateFrameCache()
        }
        let fixedSweep = active && s.energySavingReducedFixedSweep
        if fixedSweep != reducedSweepOverrideActive {
            reducedSweepOverrideActive = fixedSweep
            // `PhysicsWorld.membraneIterations`是`Sources/BalloonCore`里的`public static var`
            // （批二"架构7.2的L梯度"已经在用它算每子步扫掠次数），从这里改不需要碰`BalloonCore`
            // 任何文件。2是决策95实测的安全下限（1会发散），4是默认——不是"降低子步数"
            // （§5不建议做的是子步数本身，这里动的是膜约束的扫掠次数，是两个不同的旋钮）。
            PhysicsWorld.membraneIterations = fixedSweep ? 2 : 4
        }
    }

    /// 进入`released`（节能模式「释放所有资源」，§1.1）：世界被丢弃，界面文案
    /// 「等同于重新启动一次应用」。**在物理线程已经被`powerRuntime.apply`停下之后才调用**
    /// （`reevaluatePower()`保证了这个顺序），不会有线程还在跑、`world`却被换掉的竞态。
    @discardableResult
    private func teardownWorldForRelease() -> Bool {
        recordLifecyclePath("teardownWorldForRelease")
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        lock.lock()
        if let failure = ordinaryCheckpointFailure {
            lock.unlock()
            DispatchQueue.main.async { [weak self] in self?.enterOrdinaryCheckpointQuarantine(failure) }
            return false
        }
        guard let world else { lock.unlock(); return false }
        let joined = OrdinaryReleaseCoordinator.JoinedContext(epoch: world.ordinaryWorldEpoch,
            publication: latestSnapshot?.ordinaryPublication ?? 0,
            producerJoined: !running && physicsThread == nil && physicsThreadDone == nil)
        let outcome = OrdinaryReleaseCoordinator.perform(context: joined, alreadyReleased: worldReleased,
            settings: settingsStore.settings, heldFailure: ordinaryCheckpointFailure,
            commit: { try NC7StableCheckpoint.commitForRelease(context: $0, settings: $1) },
            teardown: { self.replaceWorldAfterRelease(archiveForRestart: $0) })
        if case let .blocked(reason) = outcome {
            if case let .commitFailed(message) = reason {
                let failure = ordinaryCheckpointHold.latch(.storageUncertain(message))
                DispatchQueue.main.async { [weak self] in self?.enterOrdinaryCheckpointQuarantine(failure) }
            }
            NSLog("NC7 release blocked; live world and pending commands retained: %@", String(describing: reason))
        }
        let replaced = outcome.permitsReplacement
        lock.unlock()
        if replaced { layers.teardown() }
        return replaced
        #else
        saveWorldState()
        lock.lock()
        let archive = world2IsolatedPreview ? nil : (latestWorld2Archive ?? (world2AuthorityRequested ? worldPersistence.load() : nil))
        replaceWorldAfterRelease(archiveForRestart: archive)
        lock.unlock()
        layers.teardown()
        return true
        #endif
    }

    /// Caller holds App lock; DAILY reaches here only after a durable release
    /// commit. Cold/unadmitted, stale, incompatible and failed commits never clear.
    private func replaceWorldAfterRelease(archiveForRestart: WorldPersistence.SavedWorld?) {
        recordLifecyclePath("replaceWorldAfterRelease-after-durable-commit")
        latestSnapshot = nil
        latestConnectionScope = nil
        scopedConnectionCommands.clear()
        latestWorld2Archive = nil
        world2AuthorityStalled = false
        startupTransfer.cancelForWorldReplacement(pendingCommands: &pendingCommands)
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        ordinaryRestoreAdmission.cancelForWorldReplacement()
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        selectedDryPendingRestore = nil
        selectedDryWorldActive = false
        ordinaryGasRouteState.release()
        #endif
        ordinaryFluidSession = nil
        ordinaryFluidConnectionCount = 0
        ordinaryMaterialState = nil
        ordinaryAdmissionBeforePending = nil; ordinarySettingsBeforePending = nil
        latestOrdinaryArchive = nil
        NC7StableCheckpoint.mutationPending()
        #endif
        birthWork = BirthWorkState()
        pendingConnectionRestoration = nil
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        world = nil
        ordinarySubmittedSettings = nil
        ordinaryStorageEligible = false
        startupArchivePrepared = false
        startupArchiveOverride = archiveForRestart
        // No placeholder construction or capability mint while released.
        #else
        let replacementSettings = NC7AppliedSettings(settings: settingsStore.settings)
        world = PhysicsWorld(settings: replacementSettings.physics,
                             rng: RandomSource(seed: UInt64(Date().timeIntervalSince1970)))
        ordinaryProvenanceFailure = nil // Explicit joined producer/world replacement only.
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        ordinarySubmittedSettings = replacementSettings.settings
        #endif
        startupArchiveOverride = archiveForRestart
        configureWorld2Backend(assets: loadedAssets, startupArchive: archiveForRestart)
        // 新的`PhysicsWorld`实例不认识任何形状——`registerMesh`是世界侧的状态，跟渲染器
        // 各自独立（`configureWorld()`启动时就是这样接的）。不重发一遍的话，接下来
        // `reconfigureWorldAfterRelease()`发的出生命令会因为"形状未注册"悄悄失败。
        // 直接进`pendingCommands`（不走`startupTransfer`那条要等窗口表的队列）：
        // 物理线程重启后的第一轮循环就该处理它们，早于要等第一份窗口表才放出来的出生命令。
        pendingCommands.append(contentsOf: loadedAssets.map { WorldCommand.registerMesh($0) })
        #endif
    }

    /// 离开`released`：按「启动时的气球」同一套规则重新出生（§7第1点「遵守用户的设置」）——
    /// 复用`startupBalloonCommands()`（若用户开了「退出应用时记住气球数量与类型」就从
    /// `WorldPersistence`恢复，否则按「默认气球数量」等启动默认新增）与`startupTransfer`
    /// 的延迟出生机制（决策164：等第一份真窗口表才出生，避免生在窗口里）——与应用真正启动时
    /// 走的是完全同一条代码路径，不是另写一套。**必须在`powerRuntime.apply`重启物理线程/
    /// 追踪线程之前调用**（`reevaluatePower()`保证了这个顺序），否则物理线程会在表面/世界
    /// 重建完成之前就摸到它们。
    private func reconfigureWorldAfterRelease() -> Bool {
        recordLifecyclePath("reconfigureWorldAfterRelease")
        // 轨八：退出`released`要按**当前**几何重来一遍，不能只`rebuild`表面。
        // 需求方第21条「选『释放所有资源』再『启动渲染』也不恢复」就栽在这里：
        // 分辨率变更之后`displayScale`还是旧屏幕那一份、`CADisplayLink`还绑在已经拔掉的屏上，
        // 于是新出生的气球要么大4倍要么小4倍，而且一帧也画不出来。
        if presentationEnabled {
        refreshScreenProbeCache()
        applyDisplaySelection()
        backfillDefaultBalloonSize()
        applyDisplayScale()
        displays.refresh()
        syncRouterScale()
        }
        lock.lock()
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        let resumeSettings = NC7AppliedSettings(settings: settingsStore.settings)
        let resumeArchive = resumeSettings.settings.resetCountOnLaunch ? nil : startupArchiveOverride
        do {
            try NC7StableCheckpoint.validateStartupPlan(resumeArchive, settings: resumeSettings.settings)
            #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
            _ = try NC7OrdinaryGasProductFactory.startup(resumeArchive, settings: resumeSettings.settings,
                selection: NC7OrdinaryAppCandidate.preparedWorldSelection)
            #endif
            let selectedRoute = try SelectedDryAppInstallGate.routesSelected(resumeArchive)
            if let resumeArchive, !selectedRoute {
                let commands = WorldPersistence.restoreCommands(from: resumeArchive,
                    available: loadedAssets.compactMap { BalloonShape(rawValue: $0.shape) },
                    colors: settingsStore.balloonColors, limit: resumeSettings.settings.maxBalloonCount)
                try NC7StableValidation.demand(commands.count == resumeArchive.balloons.count, "Incomplete resumed archive commands")
            }
        } catch {
            let failure = ordinaryCheckpointHold.latch(.precommitRefused(String(describing: error)))
            lock.unlock()
            enterOrdinaryCheckpointQuarantine(failure)
            return false
        }
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let resumeArchive, resumeArchive.version == SelectedDryAppBridge.version {
            do { try stageSelectedDryRestore(resumeArchive, settings: resumeSettings.settings, assets: loadedAssets) }
            catch {
                let failure = ordinaryCheckpointHold.latch(.precommitRefused(String(describing: error)))
                lock.unlock(); enterOrdinaryCheckpointQuarantine(failure); return false
            }
            lock.unlock()
            worldConfiguredAt = Date()
            if presentationEnabled {
            layers.rebuild(displays: displays)
            rebuildDisplayLink()
            layers.releaseClickCapture()
            }
            lastMainRegion = DisplayManager.mainRegion(of: displays.regions)
            return true
        }
        #endif
        do {
            world = try NC7OrdinaryWorldConstruction.makeRoutedWorld(settings: resumeSettings.physics,
                rng: RandomSource(seed: UInt64(Date().timeIntervalSince1970)))
            ordinaryMaterialState = world.ordinaryMaterialCommandState
            ordinaryFluidSession = try OrdinaryFluidAppBridge.mintIfSelected(world: world, archive: resumeArchive)
        }
        catch {
            let failure = ordinaryCheckpointHold.latch(.precommitRefused(String(describing: error)))
            lock.unlock(); enterOrdinaryCheckpointQuarantine(failure); return false
        }
        ordinaryProvenanceFailure = nil
        ordinarySubmittedSettings = resumeSettings.settings
        ordinaryStorageEligible = false
        startupArchiveOverride = resumeArchive
        startupArchivePrepared = true
        pendingCommands.append(contentsOf: loadedAssets.map { .registerMesh($0) })
        #endif
        latestObstacles = ObstacleSnapshot(timestamp: 0, displays: displays.regions, windows: [])
        startupTransfer.beginStartup(pendingCommands: &pendingCommands)
        scopedConnectionCommands.clear()
        latestConnectionScope = nil
        pendingConnectionRestoration = nil
        let startupCommands = startupBalloonCommands()
        if let species = startupTransfer.appendReleasedConfiguration(pendingCommands: &pendingCommands) {
            nextSpawnGas = species
        }
        let startupGeneration = startupTransfer.deferCommands(startupCommands)
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if NC7OrdinaryGasProductFactory.compiled {
            ordinaryGasRouteState = .installed(epoch: world.ordinaryWorldEpoch, generation: startupGeneration)
            selectedDryWorldActive = ordinaryGasRouteState.captureSelectedDryCold
        }
        #endif
        pendingConnectionRestoration?.sourceGeneration = startupGeneration
        birthWork.complete(backendPending: world2AuthorityRequested
            ? world2BackendCandidate?.hasPendingBirths == true : world.hasPendingBirths)
        lock.unlock()
        worldConfiguredAt = Date()
        if presentationEnabled {
        layers.rebuild(displays: displays)
        rebuildDisplayLink()
        layers.releaseClickCapture()
        }
        lastMainRegion = DisplayManager.mainRegion(of: displays.regions)
        return true
    }

    /// 组装`PowerRuntimeController`：把「停」「起」接到真正的物理线程/`CADisplayLink`/`WindowTracker`。
    /// 停的顺序是物理线程→`CADisplayLink`→追踪线程；起是反过来（追踪线程先恢复，物理与渲染
    /// 起来时窗口障碍物已经是新的，不会有一瞬间的空障碍物快照）。
    private func makePowerRuntimeController() -> PowerRuntimeController {
        let physics = PowerRuntimeController.Action(
            name: "physicsThread",
            stop: { [weak self] in self?.stopPhysicsThreadForPowerSaving() },
            start: { [weak self] in self?.startPhysicsThread() }
        )
        let display = PowerRuntimeController.Action(
            name: "displayLink",
            stop: { [weak self] in self?.displayLink?.isPaused = true },
            start: { [weak self] in
                guard let self else { return }
                // 丢弃冻结期间的时间（§7第3点）：`lastRenderTime`清零后，`frameTick`里
                // `if lastRenderTime > 0 { lastFrameInterval = ... }`的判据天然跳过这次冻结期间的
                // 巨大假间隔，不需要另开一条特判分支。
                self.lastRenderTime = 0
                // 看门狗的计时也要一起清零（轨八）：冻结期间`lastFrameTickAt`一直停在冻结那一刻，
                // 不清的话解冻后第一次看门狗必然误判成停摆、白重建一次link。
                self.lastFrameTickAt = ProcessInfo.processInfo.systemUptime
                self.displayLink?.isPaused = false
            }
        )
        let tracker = PowerRuntimeController.Action(
            name: "windowTracker",
            stop: { [weak self] in if self?.presentationEnabled == true { self?.tracker.stop() } },
            start: { [weak self] in
                guard let self else { return }
                guard self.presentationEnabled else { return }
                self.tracker.captureHz = Double(self.settingsStore.settings.captureHz)
                self.tracker.start(mode: self.trackerMode())
                // 冻结期间窗口可能真的动了；不清空的话第一份差分会拿冻结前的旧帧算速度。
                // 量级上不会炸——分母（冻结时长）同样巨大，算出来的速度反而趋于0——但仍按
                // §7「丢弃冻结期间的时间」的精神清一次，让恢复后的第一份快照干净。
                self.tracker.resetVelocityHistory()
                // 同一次不连续，插值器也要丢状态（见`pendingObstacleDiscontinuity`注释）
                self.lock.lock()
                self.pendingObstacleDiscontinuity = true
                self.lock.unlock()
            }
        )
        return PowerRuntimeController(actions: [physics, display, tracker])
    }

    @objc private func frameTick(_ link: CADisplayLink) {
        layers.tickFuturePressure() // ages signal; never refreshes sample timestamp
        // 看门狗的心跳（轨八）：放在最前面，任何早退分支都已经记过这一帧。
        lastFrameTickAt = ProcessInfo.processInfo.systemUptime
        // 「无气球」这一条没有系统通知可监听，靠这里兜底探测（决策184批一）：只在没被锁屏/休眠
        // 冻结时才会跑到（`CADisplayLink`那三条冻结原因一旦成立，`isPaused = true`之后这个回调
        // 根本不会被调用），而这几条本来就还在跑，多这一次求值的开销可以忽略。
        reevaluatePower()
        // 「最大渲染帧率」：跳帧使间隔≥1/f（架构第5节）。`reduced`档用§5可配的渲染fps
        // （批三新增，默认15），其余档位不变——`displayLink.preferredFrameRateRange`
        // 已经在`applyRateSpecificActions`里跟着降了，这里是双保险（与`idle`档一贯的做法一致，
        // `idle`没有单独的渲染fps设置，那条路径只靠`preferredFrameRateRange`）。
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock(); let levelForRender = currentPowerLevel; lock.unlock()
        let renderFPS = levelForRender == .reduced ? settingsStore.settings.energySavingReducedRenderFPS
                                                   : settingsStore.settings.maxRenderFPS
        let minInterval = Double(slowDownFactor) / Double(max(renderFPS, 1))
        if now - lastRenderTime < minInterval - 1e-4 { return }
        if lastRenderTime > 0 { lastFrameInterval = now - lastRenderTime }
        lastRenderTime = now
        // 窗口表要在`updateClickThrough`**之前**刷新：分层穿透判据（需求方2026-09-18 第6条）
        // 要拿它判断「光标点是不是落在某个普通层窗口里」。原来只在下面的渲染分支里刷，
        // `renderingSuspended`时它会一直停在旧值上，点击穿透就会按过时的窗口位置判。
        lock.lock()
        layers.windows = latestObstacles.windows
        lock.unlock()
        // 每帧按光标位置更新点击穿透：全局监视器收不到本应用自己的事件，只靠它会把穿透永远关着
        layers.updateClickThrough(at: NSEvent.mouseLocation)
        // 框选矩形每帧兜底（决策161）：一次性的收起回调会被嵌套的菜单事件循环与表面重建丢掉
        router.reconcileMarquee()
        // 启动出生的超时兜底（决策164）：等不到窗口表也不能永远不出生
        releaseStartupBalloonsIfReady(gotWindowSnapshot: false)
        if renderingSuspended { return }
        lock.lock()
        let snapshot = latestSnapshot
        lock.unlock()
        if let snapshot {
            layers.render(snapshot, displays: displays)
        }
        checkDisplayHealth()
        updateFrameStatistics()
    }

    @objc private func resetBalloons() {
        let ids = allBalloonIDs()
        let shape = registeredShapes.first ?? .round
        let decor = resolveOverlayDecor(shape: shape)
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        enqueue(NC7BirthCommandNormalizer.resetBirths(ids: ids, shape: shape, color: .ice, decor: decor), startupGeneration: nil, ordinaryResetBatch: true)
        #else
        enqueue(ids.map { .removeBalloon(id: $0) } + [.addBalloon(shape: shape, color: .ice, decor: decor, count: 3)])
        #endif
    }

    @objc private func addBalloon() {
        let shape = registeredShapes.isEmpty ? .round : registeredShapes[Int.random(in: 0..<registeredShapes.count)]
        // 颜色从设置里的颜色配置随机（需求方2026-09-18菜单变更第1项的同一条毛病：
        // 这里原本硬编码`[.ice, .rose, .cream]`三色，用户在设置里加的颜色永远抽不到）。
        // 形状仍按`registeredShapes`，不改成`availableShapes()`——那会顺带引入「只出生已启用类型」
        let colors = settingsStore.balloonColors
        let color = colors.isEmpty ? BalloonColor.ice : colors[Int.random(in: 0..<colors.count)]
        enqueue([makeSpawnCommand(shape: shape, color: color)])
    }

    @objc private func inflateAll() {
        let ids = hotkeyTargets(selectedOnly: false)
        enqueue(ids.map { .inflate(id: $0, mode: .once, cursor: nil) })
    }

    @objc private func heliumAll() {
        let ids = allBalloonIDs()
        enqueue(ids.map { .setGas(id: $0, species: .helium) })
    }

    @objc private func requestAccessibility() {
        _ = WindowTracker.requestAccessibility(prompt: true)
    }

    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    private var requestingUserQuit = false
    #endif

    @objc private func quit() {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        requestingUserQuit = true
        defer { requestingUserQuit = false }
        #endif
        NSApplication.shared.terminate(nil)
    }

    // MARK: 菜单栏动作（需求方2026-09-17需求5）

    private func allBalloonIDs() -> [BalloonID] {
        currentCommandTargetSnapshot()?.balloons.map { $0.id } ?? []
    }

    @objc private func deflateAllOnce() {
        enqueue(allBalloonIDs().map { .inflate(id: $0, mode: .deflateOnce, cursor: nil) })
    }

    @objc private func deflateAllToEmpty() {
        enqueue(allBalloonIDs().map { .inflate(id: $0, mode: .toEmpty, cursor: nil) })
    }

    @objc private func disableAutoInflateAll() {
        enqueue(allBalloonIDs().map { .autoInflate(id: $0, on: false) })
    }

    @objc private func removeAllBalloons() {
        enqueue(allBalloonIDs().map { .removeBalloon(id: $0) })
    }

    @objc private func setGasAll(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let species = gasMenuSpecies(raw) else { return }
        enqueue(allBalloonIDs().map { .setGas(id: $0, species: species) })
    }

    @objc private func setNextGasAll(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let species = gasMenuSpecies(raw) else { return }
        enqueue([.setNextGas(species: species)])
    }

    @objc private func addBalloonFromMenu(_ sender: NSMenuItem) {
        guard let parts = sender.representedObject as? [String], parts.count >= 2,
              let shape = BalloonShape(rawValue: parts[0]) else { return }
        var color = settingsStore.balloonColors.first { $0.key == parts[1] } ?? .ice
        // 第三项是花纹；空串表示「按颜色配置」，即不覆盖预设里存着的那个（决策167）
        if parts.count >= 3, !parts[2].isEmpty { color.pattern = parts[2] }
        enqueue([makeSpawnCommand(shape: shape, color: color)])
    }

    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    private func setNativeProductPaused(_ paused: Bool, runtime: R141OwnedAppRuntime) {
        if paused {
            runtime.setProductPaused(true)
            return
        }
        do {
            if settingsStore.settings.timeScalePercent == 0 {
                try settingsStore.updateAdmitted { $0.timeScalePercent = AppSettings().timeScalePercent }
            }
            try runtime.resumeProductFromUserPause()
        } catch {
            NSAlert(error: error).runModal()
        }
    }
    #endif

    @objc private func togglePause() {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        if let runtime = r141OwnedRuntime {
            setNativeProductPaused(!runtime.productMenuState().paused, runtime: runtime)
        }
        return
        #endif
        lock.lock(); let paused = latestSnapshot?.isPaused ?? false; lock.unlock()
        enqueue([paused ? .resume : .pause])
    }

    /// 勾选项改的是设置本身，改完存回`SettingsStore`，设置界面与菜单栏看到的是同一份。
    private func mutateSettings(_ body: (inout AppSettings) -> Void) {
        settingsStore.update(body)
    }

    @objc private func toggleOverInflation() { mutateSettings { $0.allowOverInflation.toggle() } }
    @objc private func toggleOverInflationRecovery() { mutateSettings { $0.overInflationRecoveryEnabled.toggle() } }
    private func applyHotkeySettings(_ settings: AppSettings) {
        hotkeys.apply(settings: settings)
        if let model = settingsWindow?.model, model.conflicts != hotkeys.conflicts {
            model.conflicts = hotkeys.conflicts
        }
    }

    @objc private func toggleGlobalHotkeys() { mutateSettings { $0.globalHotkeys.toggle() } }
    @objc private func toggleRetreatBehind() { mutateSettings { $0.retreatBehindEnabled.toggle() } }
    @objc private func toggleRetreatFront() { mutateSettings { $0.retreatFrontEnabled.toggle() } }

    /// 菜单栏「禁用退避」（需求方2026-09-18菜单变更第3项）：勾上＝两个方向都不许退避。
    /// 取消勾选时两个一起打开（回到出厂状态）——只记住其中一个原来是关的，会让「取消禁用」
    /// 之后仍然有一半不能退，与勾选项的字面意思对不上。
    @objc private func toggleRetreatDisabledAll() {
        mutateSettings { s in
            let disabled = !s.retreatBehindEnabled && !s.retreatFrontEnabled
            s.retreatBehindEnabled = disabled
            s.retreatFrontEnabled = disabled
        }
    }

    /// 菜单栏「图案配置…」（图案批次6，Q49第一档的姊妹入口）：打开设置页并跳到图案页签。
    /// 不设`patternJumpShape`——菜单栏没有选中的气球，不知道该跳哪个形状；「气球配置」里
    /// 逐形状的「图案…」按钮才会设具体`shape`（`SettingsTabs.swift`，批次5已接）。
    @objc private func openPatternSettings() {
        openSettings()
        settingsWindow?.model.selectedTab = .patterns
    }

    /// Reopening the utility explicitly opens settings, including when overlays are its visible windows.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    /// 打开设置窗口（需求4.1.4）。
    @objc func openSettings() {
        if settingsWindow == nil {
            let controller = SettingsWindowController()
            controller.model.usesDisplayScaleFallback = displays.usedFallbackScale
            displays.onScaleSourceChanged = { [weak model = controller.model] usesFallback in
                model?.usesDisplayScaleFallback = usesFallback
            }
            controller.model.send = { [weak self] commands in self?.enqueue(commands) }
            controller.model.applyRenderingSliderPreview = { [weak self] settings in
                self?.applyRenderingSliderPreview(settings)
            }
            #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
            controller.model.tryTogglePause = { [weak self] in
                guard let self else { return false }
                // 「释放所有资源」期间没有运行时：吞掉这次点击，不落到 R141 不消费的旧命令队列。
                if self.worldReleased { return true }
                guard let runtime = self.r141OwnedRuntime else { return false }
                #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
                self.setNativeProductPaused(!runtime.productMenuState().paused, runtime: runtime)
                #else
                runtime.togglePaused()
                #endif
                return true
            }
            #endif
            controller.model.resolveDecor = { [weak self] shape in self?.resolveOverlayDecor(shape: shape) ?? .none }
            controller.model.availableShapes = registeredShapes
            controller.model.customShapeNames = registeredCustomShapeNames
            controller.model.meshAssets = meshAssetsByShape
            controller.model.restartRendering = { [weak self] in self?.renderFromSettings() }
            controller.model.requestQuit = { [weak self] in self?.quit() }
            controller.model.removeAllBalloons = { [weak self] in self?.removeAllBalloons() }
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            controller.model.isWorldReleased = worldReleased
            controller.model.grabSpinControlAvailable = true
            #endif
            controller.model.openCustomShapeDrafts = { [weak self] in self?.openCustomShapeDrafts() }
            #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
            controller.model.openDroppedBalloonSpaceFiles = { [weak self] urls in self?.enqueueDocumentOpen(urls) }
            #endif
            controller.model.preparePressureCalibration = { [weak self] in self?.prepareFuturePressureCalibration() }
            controller.model.releaseApplicationEnergySource = { [weak self] in
                self?.applicationEnergySource.releaseRetainedSourceManually()
            }
            // 还在用的内容物（IF-5）：设置页据此禁止删除仍被使用的自定义气体
            controller.model.gasSpeciesInUse = { [weak self] in
                guard let self else { return [] }
                self.lock.lock(); defer { self.lock.unlock() }
                return Set((self.latestSnapshot?.gasSpeciesInUse ?? []).map { $0.rawValue })
            }
            controller.restoreActivationPolicy = { [weak self] in
                // windowWillClose时窗口尚可见，下一主线程tick再检查所有普通窗口。
                self?.applyDockActivationPolicy()
            }
            settingsWindow = controller
        }
        lock.lock()
        settingsWindow?.model.isPaused = latestSnapshot?.isPaused ?? false
        lock.unlock()
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime { settingsWindow?.model.isPaused = runtime.productMenuState().paused }
        #endif
        settingsWindow?.model.conflicts = hotkeys.conflicts
        settingsWindow?.model.availableShapes = registeredShapes
        settingsWindow?.model.customShapeNames = registeredCustomShapeNames
        settingsWindow?.model.meshAssets = meshAssetsByShape
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        refreshEffectiveTimeScaleReadout()
        #endif
        settingsWindow?.show()
    }

    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    private func refreshEffectiveTimeScaleReadout() {
        guard let model = settingsWindow?.model else { return }
        let scale = worldReleased ? nil : r141OwnedRuntime?.productEffectiveTimeScale()
        if model.effectiveTimeScale != scale { model.effectiveTimeScale = scale }
    }
    #endif

    private func placementShapeName(_ shape: BalloonShape) -> String {
        SettingsModel.configurableShapeName(shape, among: registeredShapes, names: registeredCustomShapeNames)
    }

    private func customShapeSettingsNames() -> [String: String] {
        #if BALLOONSPACE_SVG_FUTURE
        guard !customShapeWorldAssetReferences.isEmpty else { return [:] }
        let store = CustomShapeStore(root: customShapeStorageRoot)
        let recovered = (try? CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).loadRecoveredNames()) ?? [:]
        var names: [String: String] = [:]
        for rawValue in customShapeWorldAssetReferences.keys {
            names[rawValue] = recovered[rawValue]
            if let id = CustomShapeID(rawValue: rawValue), let draft = try? store.loadDraft(id: id) {
                names[rawValue] = draft.record.displayName
            }
        }
        return names
        #else
        return [:]
        #endif
    }

    private var customShapeStorageRoot: URL {
        #if BALLOONSPACE_SVG_FUTURE && BALLOONSPACE_NC7_ORDINARY1X_DAILY
        // Use the already prepared product lease root, including its explicit
        // isolated STATE_ROOT override, for drafts and selected candidates alike.
        return NC7StableCheckpoint.rootURL.appendingPathComponent("custom-shapes", isDirectory: true)
        #else
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(NC7OrdinaryAppCandidate.applicationSupportName + "/custom-shapes", isDirectory: true)
        #endif
    }

    @MainActor
    private func useCustomShapeCandidate(_ snapshot: CustomShapeCandidateStore.Snapshot) throws {
        guard CustomShapeAuthoringProvider.availableInProfile, !world2AuthoritativeActive else {
            throw CustomShapeError.invalidInput("此候选当前使用既有 World1 后端；请在 SVG 开发构建中使用 --legacy-world1-backend。")
        }
        let m = snapshot.bundle.manifest
        if let old = customShapeWorldAssetReferences[m.id.rawValue],
           old.assetSHA256 != m.assetSHA256 || old.sourceSHA256 != m.sourceSHA256 {
            throw CustomShapeError.invalidInput("此形状已有不同内容正在使用，不能静默替换其恢复引用。")
        }
        // Validate the full collection before selecting or publishing new registrations.
        let merged = try CustomShapeStartupAssetCollection.load(baseAssets: loadedAssets,
            snapshots: [snapshot], registerAsset: { _ in })
        guard let asset = merged.assets.first(where: { $0.shape == m.id.rawValue }),
              let shape = BalloonShape(rawValue: asset.shape) else { throw CustomShapeError.conflict }
        try CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).select(snapshot)
        var birthCommands: [WorldCommand] = [.registerMesh(asset)]
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime {
            guard let reference = merged.references[asset.shape] else { throw CustomShapeError.conflict }
            // Do not advertise a live selectable asset before actual World registration.
            try runtime.registerCustomAsset(asset, reference: reference)
            // Owned saves restore meshes from the verified catalog, not queued mesh bytes.
            birthCommands.removeAll()
        }
        #endif
        if !loadedAssets.contains(where: { $0.shape == asset.shape }) { layers.register(asset: asset) }
        loadedAssets = merged.assets
        customShapeWorldAssetReferences.merge(merged.references) { _, new in new }
        registeredShapes = loadedAssets.compactMap { BalloonShape(rawValue: $0.shape) }
        registeredCustomShapeNames = customShapeSettingsNames()
        settingsWindow?.model.availableShapes = registeredShapes
        settingsWindow?.model.customShapeNames = registeredCustomShapeNames
        settingsWindow?.model.meshAssets = meshAssetsByShape
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if r141OwnedRuntime != nil {
            if r141InputVisible { r141ConfigureVisibleUI(true) }
        } else { rebuildStatusMenu() }
        #else
        rebuildStatusMenu()
        #endif
        birthCommands.append(makeSpawnCommand(shape: shape, color: settingsStore.balloonColors.first ?? .rose))
        let submission = enqueueWithResult(birthCommands)
        if case .unavailable = submission {
            throw CustomShapeError.invalidInput("已保留候选选择，但当前运行世界拒绝创建；没有替换原有气球。")
        }
    }

    @MainActor
    private func prepareFuturePressureCalibration() {
        guard let model = settingsWindow?.model else { return }
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        guard let runtime = r141OwnedRuntime else { model.pressureCalibrationMessageKey = "当前运行路径未提供压力消费。"; return }
        if model.pressureCalibrationController?.isSessionActive == true,
           let host = layers.futurePressureHost,
           layers.futurePressureCancellation.isCurrent(host.cancellationEpoch) {
            return
        }
        model.pressureCalibrationController?.invalidate()
        model.pressureCalibrationController = nil
        do {
            let host = try layers.prepareFuturePressureHostForSettings()
            let calibration = try host.installCalibration(behavior: .generic, stage: 1)
            model.pressureCalibrationController = try runtime.makeFuturePressureSettings(
                host: host, calibration: calibration, preferredMode: settingsStore.settings.pressureModePreference,
                saveModePreference: { [weak self] mode in
                    guard let self else { throw IPCError("Pressure settings owner unavailable") }
                    try self.settingsStore.updateAdmitted { $0.pressureModePreference = mode }
                })
            model.pressureCalibrationMessageKey = "已绑定当前气球画布。压力默认关闭；校准后可选择局部按压或加力。"
        } catch {
            layers.invalidateFuturePressure()
            model.pressureCalibrationMessageKey = "未建立校准。请确认气球画布可用后重试。"
            NSLog("Pressure calibration setup failed: %@", String(describing: error))
        }
        #else
        model.pressureCalibrationMessageKey = "当前运行路径尚未接入压力消费。"
        #endif
    }

    @MainActor
    private func openCustomShapeDrafts() {
        customShapeDraftLibrary().show()
    }

    @MainActor private lazy var portableOpenSelection = CustomShapePortableOpenSelection()

    @MainActor
    private func customShapeDraftLibrary() -> CustomShapeDraftLibraryController {
        if let existing = customShapeDraftsWindow { return existing }
        let store = CustomShapeStore(root: customShapeStorageRoot)
        let controller = CustomShapeDraftLibraryController(store: store, portableOpenSelection: portableOpenSelection)
        controller.onUseCandidate = { [weak self] snapshot in
            guard let self else { throw CustomShapeError.unavailable([]) }
            try self.useCustomShapeCandidate(snapshot)
        }
        controller.onSaved = { [weak self] record in
            guard let self, self.customShapeWorldAssetReferences[record.id.rawValue] != nil else { return }
            self.registeredCustomShapeNames[record.id.rawValue] = record.displayName
            self.settingsWindow?.model.customShapeNames = self.registeredCustomShapeNames
        }
        controller.onClosed = { [weak self] in
            self?.applyDockActivationPolicy()
        }
        customShapeDraftsWindow = controller
        return controller
    }

    /// 已注册资产按形状建的索引（图案批次5）：`OverlayCanvasView`画标准态轮廓要用，
    /// 与`registeredShapes`同一份来源（`loadedAssets`），只是多带了顶点数据。
    private var meshAssetsByShape: [String: BalloonMeshAsset] {
        Dictionary(uniqueKeysWithValues: loadedAssets.map { ($0.shape, $0) })
    }

    /// 性能警报后行为（需求4.1.4.1四选一，第三十批第19条加「无」）。
    private func applyPerformanceAction(_ action: PerformanceAction) {
        switch action {
        case .none:
            // 「无」在`PerformanceMonitor.sample()`里已经直接return，不会走到这里；
            // 留这一支只是让`PerformanceAction`新增case后这个switch仍然穷尽（轨六新增，
            // 是本轨唯一touch这个文件的一行，其余逻辑未动）。
            break
        case .pause:
            enqueue([.pause])
        case .slowDown:
            // 降频由tick与captureHz执行，模拟时间由performanceAdjustedElapsed同步减半。
            slowDownFactor = min(slowDownFactor * 2, 64)
            tracker.stop()
            tracker.captureHz = max(Double(settingsStore.settings.captureHz) / Double(slowDownFactor), 1)
            tracker.start(mode: trackerMode())
            NSLog("BalloonSpace: 性能警报后行为「减速」，当前分频%d", slowDownFactor)
        case .suspendRender:
            renderingSuspended = true
            layers.teardown()
        case .quit:
            NSApplication.shared.terminate(nil)
        }
    }

    /// Scale wall elapsed before limiting world elapsed. The four-step budget is stricter than the
    /// former 0.1-second overload limit; idle's fixed small dt retains its existing policy.
    static func scheduledStepElapsed(_ elapsed: Double, slowDownFactor: Int, idleFixedStep: Bool) -> Double {
        let scaled = performanceAdjustedElapsed(elapsed, slowDownFactor: slowDownFactor)
        return idleFixedStep ? scaled : min(scaled, 4.0 / 240.0)
    }

    static func performanceAdjustedElapsed(_ elapsed: Double, slowDownFactor: Int) -> Double {
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        return elapsed / Double(max(slowDownFactor, 1))
    }

    private func renderFromSettings() {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        if worldReleased {
            startRenderingFromRelease()
            return
        }
        #endif
        restartRendering()
    }

    /// 「重启渲染」（需求4.1.4.1）：重建全部覆盖表面与Metal资源，同时解除减速与中止。
    ///
    /// 这也是第21条的**兜底**路径（需求方原话「做不到就在保持气球的前提下直接重开渲染」）。
    /// 改前它在新几何上其实重建不到位，这正是需求方说「选『释放所有资源』再『启动渲染』也不恢复」的
    /// 原因（那条走的是`reconfigureWorldAfterRelease()`，同样只`rebuild`不重算比例）：
    /// - 没有重算`displayScale`：比例还停在旧屏幕的物理宽度上，气球要么4倍大要么1/4小；
    /// - 没有重建`CADisplayLink`：帧循环已经因为原来那块屏被拔掉而停了，重建多少张表面都没人画。
    /// 补上这两步之后它才真的「重开到新几何」。世界（气球）本身不动，符合「保持气球」。
    @objc func restartRendering() {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime {
            applyLightingSettings(); applyOverlaySettings(previous: nil)
            do { try runtime.refreshPresentation() }
            catch { NSLog("R141 presentation refresh failed: %@", String(describing: error)) }
            return
        }
        #endif
        renderingSuspended = false
        slowDownFactor = 1
        tracker.stop()
        tracker.captureHz = Double(settingsStore.settings.captureHz)
        tracker.start(mode: trackerMode())
        performance.reset()
        layers.teardown()
        refreshScreenProbeCache()
        applyDisplaySelection()
        backfillDefaultBalloonSize()
        applyDisplayScale()
        displays.refresh()
        syncRouterScale()
        tracker.resetVelocityHistory()
        layers.rebuild(displays: displays)
        for asset in loadedAssets { layers.register(asset: asset) }
        applyLightingSettings()
        rebuildDisplayLink()
        layers.releaseClickCapture()
        lock.lock()
        latestObstacles.displays = displays.regions
        pendingObstacleDiscontinuity = true
        resetObstaclesAfterTrackingTime = ProcessInfo.processInfo.systemUptime
        lock.unlock()
        lastMainRegion = DisplayManager.mainRegion(of: displays.regions)
    }

    /// 世界层面的暂停/恢复（`PhysicsWorld.isPaused`）。语义与决策184批一之前完全一样——照发
    /// `.pause`/`.resume`，不管其他理由怎么样（这是既有行为，批一没有改它；§7第2点「手动暂停
    /// 不能被系统事件解除」是设计文档里记的一个已知缺陷，不在批一范围内）。批一只是在这两条之外
    /// **另加了一层**：`reevaluatePower()`决定要不要真的把物理线程/`CADisplayLink`/`WindowTracker`停下来。
    @objc private func pauseForSystem() { layers.invalidateFuturePressure(); enqueue([.pause]) }
    @objc private func resumeFromSystem() { enqueue([.resume]) }

    // MARK: 节能仲裁的系统状态入口（决策184排期批一）

    @objc private func displayDidSleep() { powerState.displayAsleep = true; pauseForSystem(); reevaluatePower() }
    @objc private func displayDidWake() {
        powerState.displayAsleep = false
        resumeIfSystemActive()
    }
    @objc private func sessionDidResign() { powerState.systemAsleep = true; pauseForSystem(); reevaluatePower() }
    @objc private func sessionDidBecomeActive() {
        powerState.systemAsleep = false
        resumeIfSystemActive()
    }
    @objc private func screenDidLock() { powerState.screenLocked = true; pauseForSystem(); reevaluatePower() }
    @objc private func screenDidUnlock() {
        powerState.screenLocked = false
        resumeIfSystemActive()
    }
    private func resumeIfSystemActive() {
        if !powerState.screenLocked && !powerState.displayAsleep && !powerState.systemAsleep {
            resumeFromSystem()
        }
        reevaluatePower()
    }

    /// 屏幕几何的主线程缓存（`WindowTracker.screenProbes`读它）。
    ///
    /// **`NSScreen`只能在主线程读**，而追踪线程每帧都要用「主屏上沿」把CG窗口坐标翻成AppKit坐标
    /// （`WindowTracker.mainScreenTopPoints`）。改动前那一行是在追踪线程上直接读`NSScreen.screens`
    /// 与`NSScreen.main`的：既不线程安全，退路取的又是「键窗口所在的屏」而不是主屏。
    /// 启动、屏幕参数变化、显示相关设置变更三处刷新，与`displays.refresh()`同步。
    private var cachedScreenProbes: [ScreenProbe] = []

    /// 只读访问（诊断用）。
    var currentScreenProbes: [ScreenProbe] { cachedScreenProbes }

    func refreshScreenProbeCache() {
        cachedScreenProbes = sampleScreenProbes()
    }

    private func sampleScreenProbes() -> [ScreenProbe] {
        NSScreen.screens.map { screen in
            let id = displays.displayID(of: screen)
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            let mirroring = CGDisplayIsInMirrorSet(id) != 0
            #else
            let mirroring = false
            #endif
            return ScreenProbe(displayID: Int(id), frame: screen.frame, visibleFrame: screen.visibleFrame,
                               backingScaleFactor: Double(screen.backingScaleFactor),
                               physicalWidthMillimeters: Double(CGDisplayScreenSize(id).width),
                               isInMirrorSet: mirroring)
        }
    }

    /// 屏幕参数变化的入口：只负责去抖，真正的重配在`applyScreenReconfiguration(reason:)`。
    ///
    /// 改前这里是直接干活的，而且**只做了两件半事**：`refreshScreenProbeCache()`、
    /// `displays.refresh()`、重建表面、把新区域推给世界。四样东西没做，正是需求方第21条的两条症状：
    /// 1. **没有重算`displayScale`**——`applyDisplayScale()`只在启动与设置变更两处被调。
    ///    `displayScale`是按**主屏物理宽度**定的（「默认气球大小」是屏宽的百分比），换一块屏
    ///    就该重算。需求方 2026-09-18 21:24:04 的日志里`displayScaleDrift`是致命项：
    ///    外接4K（1204.1 mm）换回内置屏（290.5 mm）之后`displayScale`还停在0.362660，
    ///    `pointsPerMeter`因此是2134.55而不是515.01，差4.14倍——反方向（接上外接屏）则是
    ///    气球缩到1/4、全部挤在左下角，看起来就是「整个渲染不可见」。
    ///    `restartRendering()`与「释放所有资源→启动渲染」都没有重算这一项，所以两条都恢复不了。
    /// 2. **没有重建`CADisplayLink`**——它是`NSScreen.main?.displayLink(...)`建的，绑在建它的
    ///    那块显示器上；那块屏拔掉之后回调就不再来（实测：21:24:02 之后逐帧的抓屏取色彻底停止，
    ///    进程还活着但再没有一条自检快照落盘，而当时`displayScaleDrift`是持续成立的致命项）。
    ///    帧循环一停，`layers.render`与`updateClickThrough`都不再被调，(甲)(乙)两条症状同源。
    /// 3. **没有恢复点击穿透**——见`LayerManager.releaseClickCapture()`的注释。
    /// 4. **没有把气球位置映射到新布局**，也没有在重建失败时兜底。
    @objc private func screensChanged() {
        pendingScreenChange?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.pendingScreenChange = nil
            self?.applyScreenReconfiguration(reason: "屏幕参数变化（NSApplication.didChangeScreenParametersNotification）")
        }
        pendingScreenChange = item
        DispatchQueue.main.asyncAfter(deadline: .now() + ScreenChangeCoalescer.quietWindow, execute: item)
    }

    /// 一次完整的屏幕重配（正路）。顺序不能改：比例 → 区域 → 表面 → 世界 → 帧循环 → 穿透。
    func applyScreenReconfiguration(reason: String) {
        let oldMain = lastMainRegion ?? DisplayManager.mainRegion(of: displays.regions)
        let oldScale = displays.pointsPerMeter
        let oldRegions = displays.regions
        // 1. 屏幕几何缓存与「哪些屏参与」。`applyDisplaySelection()`要在`refresh()`之前：
        //    仅主屏/选定显示器这两档的筛选结果直接影响`displays`数组。
        refreshScreenProbeCache()
        applyDisplaySelection()
        // 2. **换算比例**。先回填百分比（哨兵值0的老配置），再按新主屏的物理宽度重算`displayScale`，
        //    最后`refresh()`用它算出新的`pointsPerMeter`与允许区域。这三行就是(甲)的主修。
        backfillDefaultBalloonSize()
        applyDisplayScale()
        displays.refresh()
        // 3. 比例的两个陈旧持有者（决策184归1、归2）：设置变更路径上已经有这两行，重配路径漏了。
        syncRouterScale()
        tracker.resetVelocityHistory()
        // 4. 表面。断屏释放表面（§4「显示器断开时释放该屏的表面」，决策184排期批二）：没有屏幕就
        //    没有地方画，留着Metal层空耗资源。屏幕回来时下一条通知会正常重建。
        if NSScreen.screens.isEmpty {
            layers.teardown()
        } else {
            layers.rebuild(displays: displays)
        }
        // 5. 世界：新的允许区域，以及把气球位置映射到新布局。
        let newMain = DisplayManager.mainRegion(of: displays.regions)
        lock.lock()
        latestObstacles.displays = displays.regions
        if oldScale != displays.pointsPerMeter || oldRegions != displays.regions {
            pendingObstacleDiscontinuity = true
            resetObstaclesAfterTrackingTime = ProcessInfo.processInfo.systemUptime
        }
        lock.unlock()
        remapBalloonsForNewLayout(from: oldMain, to: newMain)
        lastMainRegion = newMain
        // 6. 帧循环：`CADisplayLink`可能绑在刚拔掉的那块屏上，无条件重建一次。
        rebuildDisplayLink()
        // 7. 点击穿透：先无条件放回穿透，再按当前光标重判一次，不等下一帧。
        layers.releaseClickCapture()
        layers.updateClickThrough(at: NSEvent.mouseLocation)
        // 8. 兜底：正路没把几何真的重建出来时，走「保持世界、整套重开渲染」。
        let report = layers.debugSurfaceReport
        if DisplayManager.needsFallbackRestart(screenCount: NSScreen.screens.count,
                                               regionCount: displays.regions.count,
                                               surfaceCount: report.count,
                                               allSurfacesHaveDevice: report.allHaveDevice) {
            NSLog("BalloonSpace: 屏幕重配后几何没重建成（屏%d 区域%d 表面%d 设备齐全=%@），走兜底重开渲染",
                  NSScreen.screens.count, displays.regions.count, report.count,
                  report.allHaveDevice ? "是" : "否")
            restartRendering()
        }
        writeDisplayState(reason: reason)
    }

    /// 把气球位置从旧主屏区域映射到新主屏区域（需求「合理、可靠地把断开前的气球位置与状态映射到
    /// 新布局」）。走的是「当前快照→存档结构→映射位置→`WorldPersistence.restoreCommands`」，
    /// 与启动时从存档恢复**完全同一条路径**，所以形状/颜色/气量/气体/打结/自动充气/层级/图案/
    /// 显式层级/禁用退避一路跟着走；连接在重生后由既有的连接恢复机制补。
    ///
    /// 只在主屏区域真的变了时才做：几何没变的那几条通知（需求方那次四条里有三条）不动气球。
    private func remapBalloonsForNewLayout(from old: BoardRect?, to new: BoardRect?) {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        lock.lock(); let quarantined = ordinaryCheckpointFailure != nil; lock.unlock()
        guard !quarantined else { return }
        #endif
        guard let old, let new, !DisplayManager.regionsEquivalent(old, new) else { return }
        guard old.width > 0, old.height > 0, new.width > 0, new.height > 0 else { return }
        lock.lock()
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard ordinaryRestoreAdmission.canCommit && !startupTransfer.isDeferred && pendingCommands.isEmpty else {
            lock.unlock(); NSLog("NC7 screen remap rejected: world is not fully admitted; old record retained"); return
        }
        // Source368 cannot attest the absence of pending gas/liquid ramps.
        // Until the codec bridge supplies a source-owner witness, refuse replacement
        // here: no admission mutation, connection replacement or removal enqueue.
        if let reason = OrdinaryRestoreRoutePolicy.refusal(route: .liveReplacement,
            capability: .unattestedPendingState, freshEmptyWorld: false,
            capturedPublicationStillCurrent: true) {
            ordinaryLifecycleBlock = "屏幕重配被拒绝；当前世界已保留：" + reason
            lock.unlock()
            NSLog("NC7 live remap refused before admission/removal: %@", reason)
            return
        }
        #endif
        let snapshot = latestSnapshot
        let windows = latestObstacles.windows
        lock.unlock()
        guard let snapshot, !snapshot.balloons.isEmpty else { return }
        // **每只球都已经在新区域里**就不动。比例修好之后允许区域的**宽度**（米）其实与屏幕
        //    无关——`displayScale`正比于主屏物理宽度，`pointsPerMeter = 点/毫米 × displayScale × 1000`
        //    里的物理宽度因此约掉，区域宽恒等于 3.32 m（需求方两份日志里外接屏与内置屏都是
        //    3.3203，正是这个道理），只有**高度**随宽高比变。所以绝大多数重配根本不需要动气球，
        //    只有被新区域切掉的那几只才需要。
        if snapshot.balloons.allSatisfy({ new.contains(Vector2(x: Double($0.centroid.x),
                                                               y: Double($0.centroid.y))) }) { return }
        // 边距取气球外接框的半宽中位数的量级——直接用最大的那只的半宽，夹回来的球整只可见
        let halfWidth = snapshot.balloons.map { b -> Double in
            guard !b.vertices.isEmpty else { return 0 }
            let xs = b.vertices.map { Double($0.x) }
            return (xs.max()! - xs.min()!) / 2
        }.max() ?? 0
        let saved: WorldPersistence.SavedWorld
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        saved = WorldPersistence.saved(from: snapshot, windows: windows)
        #else
        do { saved = try WorldPersistence.savedForCustomCapture(from: snapshot, windows: windows,
            references: customShapeWorldAssetReferences) }
        catch { NSLog("BalloonSpace custom remap capture refused: %@", String(describing: error)); return }
        #endif
        let moved = WorldPersistence.remapped(saved, from: old, to: new, margin: halfWidth)
        let restore: [WorldCommand]
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        restore = WorldPersistence.restoreCommands(from: moved, available: restoreShapes(),
            colors: settingsStore.balloonColors, limit: settingsStore.settings.maxBalloonCount)
        #else
        do { restore = try WorldPersistence.restoreCommandsForCustomAssets(from: moved,
            available: restoreShapes(), colors: settingsStore.balloonColors,
            limit: settingsStore.settings.maxBalloonCount, references: customShapeWorldAssetReferences) }
        catch { NSLog("BalloonSpace custom remap restore refused: %@", String(describing: error)); return }
        #endif
        guard !restore.isEmpty else { return }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        lock.lock()
        ordinaryRestoreAdmission.begin(count: restore.count, connections: !moved.connections.isEmpty,
            epoch: world.ordinaryWorldEpoch, publication: latestSnapshot?.ordinaryPublication ?? 0)
        NC7StableCheckpoint.mutationPending()
        lock.unlock()
        #endif
        if !moved.connections.isEmpty {
            lock.lock()
            pendingConnectionRestoration = ConnectionRestoration(saved: moved, replacing: Set(snapshot.balloons.map(\.id)), restoredCount: restore.count, sourceGeneration: startupTransfer.generation)
            lock.unlock()
        }
        NSLog("BalloonSpace: 屏幕重配，%d只气球按相对位置从%@映射到%@",
              restore.count, DisplayDiagnostics.fmt(old), DisplayDiagnostics.fmt(new))
        enqueue(snapshot.balloons.map { WorldCommand.removeBalloon(id: $0.id) } + restore,
            startupGeneration: nil, ordinaryRestorationBatch: true)
    }

    /// 重建`CADisplayLink`（轨八）。
    ///
    /// `NSScreen.displayLink(target:selector:)`建出来的link绑在**那一块**显示器上；那块屏被拔掉、
    /// 或者整组显示器被重配之后，回调不再来，而且没有任何API能问它「你还活着吗」。
    /// 所以每次屏幕重配、每次「重启渲染」、以及看门狗发现帧循环停摆时都整条重建一次——
    /// 重建的成本只是一个对象，远小于「渲染永久停摆、只能重开应用」。
    ///
    /// 重建后要把速率按当前档位重置（`applyRateSpecificActions`只在档位**变化**时才写速率，
    /// 新link拿的是默认速率），并把看门狗的计时清零，否则新link还没来第一帧就被判成停摆。
    private func rebuildDisplayLink() {
        displayLink?.invalidate()
        let screen = NSScreen.main ?? NSScreen.screens.first
        let link = screen?.displayLink(target: self, selector: #selector(frameTick(_:)))
        lock.lock(); let level = currentPowerLevel; lock.unlock()
        link?.preferredFrameRateRange = frameRateRange(for: level)
        link?.add(to: .main, forMode: .common)
        link?.isPaused = level >= .frozen
        displayLink = link
        lastFrameTickAt = ProcessInfo.processInfo.systemUptime
        lastRenderTime = 0
        if link == nil { NSLog("BalloonSpace: 重建CADisplayLink失败（NSScreen为nil），看门狗会再试") }
    }

    /// 某个档位下`CADisplayLink`该用的速率。`applyRateSpecificActions(level:)`只在档位**变化**时
    /// 才写速率，而`rebuildDisplayLink()`建出来的是一条全新的link（默认速率），
    /// 档位没变时那条路径不会来补，所以这里单独给一份同口径的取值。
    private func frameRateRange(for level: PowerLevel) -> CAFrameRateRange {
        switch level {
        case .idle: return AppDelegate.idleFrameRateRange
        case .reduced:
            let fps = Float(max(settingsStore.settings.energySavingReducedRenderFPS, 1))
            return CAFrameRateRange(minimum: 1, maximum: fps, preferred: fps)
        default: return AppDelegate.fullFrameRateRange
        }
    }

    /// 帧循环停摆的判据（纯函数，看门狗与测试共用）。`>= .frozen`时`displayLink.isPaused`本来就是
    /// true、不回调是**正常**的，不能报停摆。
    static func frameLoopStalled(level: PowerLevel, secondsSinceLastTick: Double,
                                 threshold: Double = AppDelegate.frameLoopStallSeconds) -> Bool {
        guard level < .frozen else { return false }
        return secondsSinceLastTick > threshold
    }

    /// 每秒一次的帧循环看门狗。这是「渲染再也不回来」的最后一道闸：不管`CADisplayLink`为什么
    /// 不回调（拔屏、显示器重配、系统内部状态），只要该跑的档位下超过门限没有一帧，就重建link、
    /// 顺手把点击穿透放回安全值，并落一份诊断快照（限流，只报前三次）。
    private func checkFrameLoopWatchdog() {
        lock.lock(); let level = currentPowerLevel; lock.unlock()
        let idle = ProcessInfo.processInfo.systemUptime - lastFrameTickAt
        guard AppDelegate.frameLoopStalled(level: level, secondsSinceLastTick: idle) else { return }
        frameLoopStallCount += 1
        // 限流：`NSScreen.main`长期为nil（全部显示器都不在）时这条会每3秒来一次，不刷屏
        if frameLoopStallCount <= 10 {
            NSLog("BalloonSpace: 帧循环已经%.1f秒没有回调（档位%@），重建CADisplayLink（第%d次）",
                  idle, level.description, frameLoopStallCount)
        }
        // 穿透先放回去：帧循环停着的时候`updateClickThrough`没人调，覆盖窗口可能正吃着全屏点击
        layers.releaseClickCapture()
        rebuildDisplayLink()
        if frameLoopStallCount <= 3 { writeDisplayState(reason: "帧循环停摆，已重建CADisplayLink") }
    }

    // MARK: 显示器状态诊断（决策137的后续）

    /// 上一次落盘的时刻与已落盘的份数（异常触发的那条要限流，否则每秒一份）。
    private var lastDisplayStateWrite: Date?
    private var displayStateWriteCount = 0
    private var healthCheckFrame = 0

    /// 按当前设置**应当**是多少显示比例，用来抓`applyDisplayScale`没被调用这类漂移。
    private var expectedDisplayScale: Double? {
        AppDelegate.displayScale(percent: settingsStore.settings.defaultBalloonSizePercent,
                                 screenWidthPoints: displays.mainScreenWidthPoints,
                                 screenWidthMillimeters: displays.mainScreenWidthMillimeters)
    }

    /// 抓一份显示器与覆盖层的完整状态。`balloonctl displays`与自动落盘走同一条路径。
    func captureDisplayState(reason: String) -> DisplayStateSnapshot {
        lock.lock()
        let snapshot = latestSnapshot
        let windowCount = latestObstacles.windows.count
        let level = currentPowerLevel
        lock.unlock()
        return DisplayDiagnostics.capture(reason: reason, displays: displays, layers: layers,
                                         snapshot: snapshot, settings: settingsStore.settings,
                                         boundaryMode: effectivePhysicsSettings.boundaryMode,
                                         renderingSuspended: renderingSuspended,
                                         trackedWindowCount: windowCount,
                                         appVersion: appVersion, buildRevision: buildRevision,
                                         expectedDisplayScale: expectedDisplayScale,
                                         // 轨八：帧循环的四项。第21条查到最后真因就在这里，
                                         // 而当时这份快照里一个字段都看不出来。
                                         frameLoop: (level: level,
                                                     secondsSinceLastTick: ProcessInfo.processInfo.systemUptime - lastFrameTickAt,
                                                     hasLink: displayLink != nil,
                                                     linkPaused: displayLink?.isPaused ?? false,
                                                     stallCount: frameLoopStallCount))
    }

    /// 抓一份并写到`~/Library/Logs/BalloonSpace/display-state-<时间>.log`。返回文件路径。
    @discardableResult
    func writeDisplayState(reason: String) -> (url: URL?, anomalies: [DisplayAnomaly]) {
        let snapshot = captureDisplayState(reason: reason)
        let anomalies = DisplayDiagnostics.analyze(snapshot)
        let url = DisplayDiagnostics.write(snapshot, anomalies: anomalies)
        lastDisplayStateWrite = Date()
        displayStateWriteCount += 1
        if let url {
            NSLog("BalloonSpace: 显示器状态快照已写到%@（异常%d项：%@）", url.path, anomalies.count,
                  anomalies.map { $0.code }.joined(separator: "、"))
        }
        return (url, anomalies)
    }

    /// 每秒一次的自检：一旦分析出致命项就落盘（限流：至少间隔30秒、一次运行最多20份）。
    /// 这样即使需求方没来得及跑`balloonctl displays`，文件也已经在那里了。
    private func checkDisplayHealth() {
        healthCheckFrame += 1
        guard healthCheckFrame % 60 == 0 else { return }
        guard displayStateWriteCount < 20 else { return }
        if let last = lastDisplayStateWrite, Date().timeIntervalSince(last) < 30 { return }
        let snapshot = captureDisplayState(reason: "自检发现异常")
        let anomalies = DisplayDiagnostics.analyze(snapshot)
        guard anomalies.contains(where: { $0.severity == .fatal }) else { return }
        if let url = DisplayDiagnostics.write(snapshot, anomalies: anomalies) {
            NSLog("BalloonSpace: 自检发现%d项显示器异常，快照写到%@（%@）", anomalies.count, url.path,
                  anomalies.map { $0.code }.joined(separator: "、"))
        }
        lastDisplayStateWrite = Date()
        displayStateWriteCount += 1
    }

    // MARK: 快捷键动作（需求4.1.4.5逐项）

    /// 当前快照里的气球ID；`selected`为选中的，无选中时退回「最后选择的气球」（需求原文）。
    private func hotkeyTargets(selectedOnly: Bool) -> [BalloonID] {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime {
            return runtime.productBalloonIDs(selectedOnly: selectedOnly, fallingBackTo: lastSelectedID)
        }
        #endif
        let snap = currentCommandTargetSnapshot()
        guard let snap else { return [] }
        let selected = snap.balloons.filter { $0.isSelected }.map { $0.id }
        if !selectedOnly { return snap.balloons.map { $0.id } }
        if !selected.isEmpty { return selected }
        if let last = lastSelectedID, snap.balloons.contains(where: { $0.id == last }) { return [last] }
        return []
    }

    private func randomBalloonID() -> BalloonID? {
        let ids = hotkeyTargets(selectedOnly: false)
        return ids.isEmpty ? nil : ids[Int.random(in: 0..<ids.count)]
    }

    private func randomBalloonCommand() -> WorldCommand {
        let shapes = availableShapes()
        return randomColorBalloonCommand(shape: shapes[Int.random(in: 0..<shapes.count)])
    }

    /// 指定类型、随机颜色（需求方2026-09-18菜单变更第1项：颜色随机，**图案不额外随机**，
    /// 按该类型的图案配置由`resolveOverlayDecor`解析）。菜单栏「新增气球→某形状→随机颜色」用。
    private func randomColorBalloonCommand(shape: BalloonShape) -> WorldCommand {
        let colors = settingsStore.balloonColors
        let color = colors.isEmpty ? BalloonColor.ice : colors[Int.random(in: 0..<colors.count)]
        return makeSpawnCommand(shape: shape, color: color)
    }

    /// 出生解析的唯一入口（方案§5.4，图案批次4；批次5把它接到所有「新增气球」的路径上）。
    ///
    /// 按这一类气球的配置解析出叠加位与颜色的选择，没配置时`OverlayResolver.resolve`直接返回
    /// `.none`，行为与图案系统接入之前完全一致。**所有构造`.addBalloon`命令的地方都必须经过
    /// 这一个函数**，不能各自散落一份判断——批次4就是因为只接了`randomBalloonCommand()`一处，
    /// 从菜单或右键新增的球永远没有图案，而且这种缺口不报错、只是「看起来没起作用」，很不容易查。
    func resolveOverlayDecor(shape: BalloonShape) -> BalloonDecor {
        OverlayResolver.resolve(shape: shape, config: settingsStore.settings.shapeOverlays[shape.rawValue],
                                library: settingsStore.settings.patternImages, random: &overlayRNG)
    }

    /// 已有气球「更换图案」的入口（图案批次6，IF-8；`ContextMenuController.resolveDecorForSelection`）。
    ///
    /// 与出生解析共用同一份`OverlayResolver`与应用层随机源`overlayRNG`，只是把这一类型配置的
    /// `selection`换成调用方给的`selection`（右键菜单勾选/取消某一位时传`.fixed(ids)`，
    /// 「随机换一组」传配置本身的`selection`）——这样`tint`的抽取（随机颜色列表）仍然走
    /// `OverlayResolver.resolve`本来那段逻辑，不必在`ContextMenuController`里另写一份，也不需要
    /// 另开一份随机源。**`enabled`强制置真**：这是用户对着某一只球的显式操作，不受类型级「要不要
    /// 叠图案」开关影响——用户在右键菜单里勾了某一位，就该看到它，即便这一类型整体没打开图案。
    /// 没有配置时退回一个空配置（没有可用叠加位，`OverlayResolver.resolve`本就会返回`.none`）。
    func resolveOverlayDecor(shape: BalloonShape, selection: OverlaySelection) -> BalloonDecor {
        var config = settingsStore.settings.shapeOverlays[shape.rawValue] ?? ShapeOverlayConfig()
        config.enabled = true
        config.selection = selection
        return OverlayResolver.resolve(shape: shape, config: config,
                                       library: settingsStore.settings.patternImages, random: &overlayRNG)
    }

    /// 叠加位重排/删除后修正已出生气球的`decor`下标（图案批次6，方案§5.3、决策197「批次6要接的口」）。
    ///
    /// `OverlaySlotEditor.moveUp`/`moveDown`/`moveToFront`/`moveToBack`/`removeSlot`（`SettingsTabs.swift`
    /// 调用）改的只是`AppSettings.shapeOverlays`这份配置本身；已经出生、`decor.slots`里存着旧下标的
    /// 气球不会跟着变——`settingsChanged`每次设置变更都会调用本函数，对比新旧`shapeOverlays`，
    /// 对受影响形状的每只气球用`OverlaySlotEditor.indexRemap`/`remapDecor`算出修正后的`decor`，
    /// 与当前值不同才发`setDecor`（大多数设置变更这一形状的叠加位数组根本没变，映射是恒等的，
    /// 不必对着没变的球发空命令）。`previous == nil`（启动路径）没有旧配置可比，直接跳过——
    /// 场上原本就没有气球，无需修正。
    private func fixupOverlayIndices(previous: AppSettings?, current: AppSettings) {
        #if BALLOONSPACE_SVG_FUTURE && BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if r141OwnedRuntime != nil { return } // Already applied atomically on the owned queue.
        #endif
        guard let previous, previous.shapeOverlays != current.shapeOverlays else { return }
        let balloons = currentCommandTargetSnapshot()?.balloons ?? []
        var commands: [WorldCommand] = []
        for shape in BalloonShape.allCases {
            let before = previous.shapeOverlays[shape.rawValue]?.slots ?? []
            let after = current.shapeOverlays[shape.rawValue]?.slots ?? []
            guard before != after else { continue }
            let map = OverlaySlotEditor.indexRemap(before: before, after: after)
            for b in balloons where b.shape == shape && !b.decor.slots.isEmpty {
                let fixed = OverlaySlotEditor.remapDecor(b.decor, using: map)
                if fixed != b.decor { commands.append(.setDecor(id: b.id, decor: fixed)) }
            }
        }
        if !commands.isEmpty { enqueue(commands) }
    }

    func runHotkey(_ action: HotkeyAction) {
        switch action {
        case .addRandomBalloon:
            enqueue([randomBalloonCommand()])
        case .addSelectedCountBalloons:
            enqueue((0..<max(settingsStore.settings.defaultBalloonCount, 1)).map { _ in randomBalloonCommand() })
        case .removeRandomBalloon:
            if let id = randomBalloonID() { enqueue([.removeBalloon(id: id)]) }
        case .removeSelectedBalloons:
            enqueue(hotkeyTargets(selectedOnly: true).map { .removeBalloon(id: $0) })
        case .inflateRandomOnce:
            if let id = randomBalloonID() { enqueue([.inflate(id: id, mode: .once, cursor: nil)]) }
        case .inflateSelectedOnce:
            enqueue(hotkeyTargets(selectedOnly: true).map { .inflate(id: $0, mode: .once, cursor: nil) })
        case .inflateSelectedToStandard:
            enqueue(hotkeyTargets(selectedOnly: true).map { .inflate(id: $0, mode: .fillToStandard, cursor: nil) })
        case .inflateAllToStandard:
            enqueue(hotkeyTargets(selectedOnly: false).map { .inflate(id: $0, mode: .fillToStandard, cursor: nil) })
        case .inflateRandomToMax:
            if let id = randomBalloonID() { enqueue([.inflate(id: id, mode: .toMax, cursor: nil)]) }
        case .inflateSelectedToMax:
            enqueue(hotkeyTargets(selectedOnly: true).map { .inflate(id: $0, mode: .toMax, cursor: nil) })
        case .inflateAllToMax:
            enqueue(hotkeyTargets(selectedOnly: false).map { .inflate(id: $0, mode: .toMax, cursor: nil) })
        case .deflateRandomOnce:
            if let id = randomBalloonID() { enqueue([.inflate(id: id, mode: .deflateOnce, cursor: nil)]) }
        case .deflateSelectedOnce:
            enqueue(hotkeyTargets(selectedOnly: true).map { .inflate(id: $0, mode: .deflateOnce, cursor: nil) })
        case .connectSelected:
            let ids = hotkeyTargets(selectedOnly: true)
            if let command = ConnectionInteractionRequest.connectPair(ids, in: currentCommandTargetSnapshot()) {
                enqueue([command])
            }
        case .bindSelectedForever:
            let ids = hotkeyTargets(selectedOnly: true)
            if ids.count > 1 { enqueue([.bindForever(ids: ids)]) }
        case .disconnectAll, .disconnectAllBalloonToBalloon, .disconnectAllBalloonToWindow:
            // 三个动作的对象都是全部气球，差别只在连接种类（IF-4的`kinds`）。
            // 原来靠「挑出有该类连接的气球、再逐球全解」来近似，会误伤同一只球的另一类连接。
            let kinds: ConnectionKinds
            switch action {
            case .disconnectAllBalloonToBalloon: kinds = .rubberBandBalloon
            case .disconnectAllBalloonToWindow: kinds = .rubberBandWindow
            default: kinds = .all
            }
            enqueue([.disconnect(ids: hotkeyTargets(selectedOnly: false), kinds: kinds)])
        case .openRandomNozzle:
            if let id = randomBalloonID() { enqueue([.openNozzle(id: id)]) }
        case .openSelectedNozzle:
            enqueue(hotkeyTargets(selectedOnly: true).map { .openNozzle(id: $0) })
        case .openAllNozzles:
            enqueue(hotkeyTargets(selectedOnly: false).map { .openNozzle(id: $0) })
        case .autoInflateRandom:
            if let id = randomBalloonID() { enqueue([.autoInflate(id: id, on: true)]) }
        case .autoInflateSelected:
            enqueue(hotkeyTargets(selectedOnly: true).map { .autoInflate(id: $0, on: true) })
        case .autoInflateAll:
            enqueue(hotkeyTargets(selectedOnly: false).map { .autoInflate(id: $0, on: true) })
        }
    }

    // MARK: 设置的应用

    /// 追踪模式：设置里的选择直接对应`WindowTracker.Mode`。
    private func trackerMode() -> WindowTracker.Mode {
        WindowTracker.Mode(rawValue: settingsStore.settings.trackingMode.rawValue) ?? .auto
    }

    /// Dock与菜单栏图标（需求4.1.4.1）。Dock图标关掉时用`.accessory`，这样应用不占用Dock也不抢焦点。
    private func applyAppearanceSettings() {
        let s = settingsStore.settings
        Localization.current = s.language
        applyDockActivationPolicy()
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        statusItem?.isVisible = !LiquidReleaseBootstrap.isHeadless && s.showMenuBarIcon
        #elseif BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        statusItem?.isVisible = r141InputVisible && s.showMenuBarIcon
        #else
        statusItem?.isVisible = s.showMenuBarIcon
        #endif
    }

    private func applyDockActivationPolicy() {
        // 所有设置/草稿窗口关闭后才按偏好恢复，不让仍在编辑的普通窗口失去Dock身份。
        // 窗口可见性在MainActor读取，并等windowWillClose完成后再判断。
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let settingsOpen = self.settingsWindow?.window?.isVisible ?? false
            let draftsOpen = self.customShapeDraftsWindow?.hasVisibleWindows ?? false
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            if LiquidReleaseBootstrap.isHeadless { NSApp.setActivationPolicy(.prohibited); return }
            #elseif BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
            if self.r141OwnedRuntime != nil && !self.r141InputVisible && !settingsOpen && !draftsOpen {
                NSApp.setActivationPolicy(.prohibited)
                return
            }
            #endif
            NSApp.setActivationPolicy(self.settingsStore.settings.showDockIcon || settingsOpen || draftsOpen ? .regular : .accessory)
        }
    }

    /// 哪些显示器参与渲染与演算（需求方2026-09-16追加）：默认只有主显示器，
    /// 关掉「仅在主显示器上运行」之后「多显示器行为」的五种模式才真正起作用。
    private func applyDisplaySelection() {
        let s = settingsStore.settings
        displays.mainOnly = s.mainDisplayOnly
        displays.mode = AppDelegate.effectiveBoundaryMode(s)
        displays.selectedDisplayIDs = s.selectedDisplayIDs
    }

    /// 世界与`DisplayManager`真正该用的边界模式（需求方2026-09-18）。
    ///
    /// **「仅在主显示器上运行」开着时一律按硬边界**，不管「多显示器行为」那一栏选的是什么。
    /// 只有一块允许区域时，软边界的语义（被拖动中的气球不受边界约束，好让它跨到另一块屏上去）
    /// 没有去处：拖出屏幕就是把球丢了，再也拿不回来。设置界面那一栏在仅主屏时本来就是灰的
    /// （`SettingsView`的`.disabled(model.settings.mainDisplayOnly)`），但**存下来的值还在**——
    /// 用户先选软边界、再打开仅主屏，界面看不出来、行为却照着软边界走，需求方报的正是这一幕。
    ///
    /// 所有把模式同步出去的地方都要经过这里：`applyDisplaySelection`（`displays.mode`）、
    /// `effectivePhysicsSettings`（世界的`PhysicsSettings.boundaryMode`，覆盖启动建世界、
    /// `released`恢复建世界、`settingsChanged`三条路径）、以及诊断快照。
    static func effectiveBoundaryMode(_ s: AppSettings) -> BoundaryMode {
        s.mainDisplayOnly ? .hard : s.multiDisplayMode
    }

    /// 送进`PhysicsWorld`的物理设置。**世界只该从这里拿设置**，不要直接用
    /// `settingsStore.physicsSettings`——那一份照抄界面，没有「仅主屏强制硬边界」这一层。
    var effectivePhysicsSettings: PhysicsSettings {
        NC7AppliedSettings(settings: settingsStore.settings).physics
    }

    /// 图案叠加设置到渲染层（图案批次5，把批次1到4一直没接的口补上）。
    ///
    /// **批次4之前这里什么都没有**：`BalloonRenderer.setPatternImages`／`setShapeOverlays`从批次1
    /// 起就存在，却从没被任何调用点触发过——图案系统在真实App里完全不生效，只有离屏诊断命令
    /// （直接塞`overlayForTesting`）能看到效果。现在启动路径与`settingsChanged`都调用本函数。
    ///
    /// 纹理数组与预解析（`setPatternImages`／`setShapeOverlays`）只在图像库、逐类型配置或颜色预设
    /// 真的变了时才重建——纹理装配要重新栅格化每张图，代价比其余几个标量高得多，不值得每次设置
    /// 变更（哪怕是改一下按压力度）都做一遍。`previous == nil`（启动路径）时无条件跑一次。
    /// 弧面强度/墨遮盖力/拉伸淡出/层数上限只是几个标量赋值，每次都同步，省不了几行代码。
    private func applyOverlaySettings(previous: AppSettings?) {
        let s = settingsStore.settings
        applyOverlaySliders(s)
        OverlayResolver.defaultMaxLayers = s.maxOverlayLayers
        guard let renderer = layers.renderer else { return }
        let decision = OverlaySettingsSync.decide(previous: previous, current: s)
        // 必须先重建纹理数组再重建预解析：`setShapeOverlays`要用`inkSliceOf`把`imageID`换成片索引，
        // 图像库变了（新增/删除/替换）之后片索引的映射跟着变，顺序反了的话`setShapeOverlays`
        // 用的是上一版的映射，图案会短暂对错纹理。
        if decision.rebuildTextures {
            renderer.setPatternImages(s.patternImages)
        }
        if decision.rebuildPrepared {
            renderer.setShapeOverlays(s.shapeOverlays, images: s.patternImages, colorPresets: s.colors)
        }
    }

    private func applyOverlaySliders(_ settings: AppSettings) {
        BalloonRenderer.patternCurvature = Float(settings.patternCurvature)
        BalloonRenderer.overlayInkCoverage = Float(settings.overlayInkCoverage)
        BalloonRenderer.overlayStretchFade = Float(settings.overlayStretchFade)
    }

    private func applyRenderingSliderPreview(_ settings: AppSettings) {
        applyOverlaySliders(settings)
        applyLightingSettings(settings)
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime {
            do { try runtime.refreshPresentation() }
            catch { NSLog("R141 settings preview redraw failed: %@", String(describing: error)) }
        }
        #endif
    }

    @objc private func patternImageRestored() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.patternImageRestored() }
            return
        }
        applyOverlaySettings(previous: nil)
        // Reimport restores the same ID and doesn't change the settings or World tick.
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime {
            do { try runtime.refreshPresentation() }
            catch { NSLog("R141 restored pattern redraw failed: %@", String(describing: error)) }
            return
        }
        #endif
        layers.invalidateFrameCache()
    }

    /// 光照设置到渲染层（需求4.2.3.3，P7）。
    private func applyLightingSettings(_ preview: AppSettings? = nil) {
        let s = preview ?? settingsStore.settings
        layers.renderer?.liquidSurfaceVisible = s.liquidSurfaceVisible
        lock.lock()
        liquidSurfaceVisibleForPhysics = s.liquidSurfaceVisible
        lock.unlock()
        // §5「降低速率」附带降级之一「关闭气球间的反射与透射光」（`reducedLightingOverrideActive`，
        // 批三，`applyReducedDegradeActions`维护）：与`lightingEnabled`本身相与，
        // 用户自己关掉光照时这里恒为false，两者不冲突。只影响"气球之间"的光照装配
        // （决策94实测CPU每帧1.136 ms那部分），不碰`specularGain`（自身镜面高光，不是决策94测的那部分）。
        let lightingOn = s.lightingEnabled
        layers.renderer?.interBalloonLightingEnabled = lightingOn && !reducedLightingOverrideActive
        layers.renderer?.lightingGain = lightingOn ? Float(s.lightingGain) : 0
        layers.renderer?.specularGain = Float(s.specularGain)
        layers.renderer?.maxLightsPerBalloon = lightingOn ? s.maxLightsPerBalloon : 0
        layers.windowLightColorMultiplier = s.windowLightingMultiplier
        layers.windowsAsLightSources = lightingOn && s.windowsAsLightSources
        layers.windowLighting = lightingOn && s.windowLighting
        // EDR高光开关注入`LayerManager`：只是把值传过去，`settingsChanged`里那条判据变化时
        // 触发的`rebuild(displays:)`才是真正按新值建表面的地方（像素格式建表面时钉死，改值本身不生效）。
        layers.edrHighlightsEnabled = s.edrHighlightsEnabled
    }

    /// 「默认气球大小」首次运行时按1:8显示比例反推成屏幕宽度百分比（需求4.1.4.3）。
    private func backfillDefaultBalloonSize() {
        guard let percent = AppDelegate.backfillPercent(current: settingsStore.settings.defaultBalloonSizePercent,
                                                        screenWidthPoints: displays.mainScreenWidthPoints,
                                                        screenWidthMillimeters: displays.mainScreenWidthMillimeters)
        else { return }
        settingsStore.update { $0.defaultBalloonSizePercent = percent }
    }

    /// 要不要回填「默认气球大小」、回填成多少；nil表示这次不回填。
    ///
    /// **抽成纯函数是因为0.10.0 的显示回归正是栽在这条判据上**：哨兵值0在`SettingsStore.load`里
    /// 被`clamped()`抬到下限0.1，判据于是永远不成立，老配置的百分比被钉死在0.1%，
    /// 而0.10.0 把`applyDisplayScale`挪到启动路径之后，这个0.1%当场变成4.96 pt/m、气球1.5点宽。
    /// 现在这条判据可以被离屏测试直接驱动。
    static func backfillPercent(current: Double, screenWidthPoints: Double,
                                screenWidthMillimeters: Double) -> Double? {
        guard current <= 0 else { return nil }
        // 读不到屏幕物理尺寸时**不能**回填：那会把兜底值（4%，与这块屏无关）永久写进配置，
        // 而回填判据只认「还没有值」，写进去之后再也不会重算。
        guard screenWidthPoints > 0, screenWidthMillimeters > 0 else { return nil }
        return SettingsStore.defaultBalloonSizePercent(screenWidthPoints: screenWidthPoints,
                                                       screenWidthMillimeters: screenWidthMillimeters)
    }

    /// 「默认气球大小」到显示比例的换算；nil表示保持当前比例不动。启动与设置变更走同一份。
    static func displayScale(percent: Double, screenWidthPoints: Double,
                             screenWidthMillimeters: Double) -> Double? {
        let baseline = SettingsStore.baselineBalloonSizePercent(screenWidthPoints: screenWidthPoints,
                                                                screenWidthMillimeters: screenWidthMillimeters)
        guard baseline > 0, percent > 0 else { return nil }
        return (1.0 / 8.0) * (percent / baseline)
    }

    /// `InputRouter.pointsToMeters`的换算系数（决策184归1）：抽成纯函数是因为`AppDelegate`本身
    /// 不好直接实例化去测——`configureInteraction()`只在启动时设过一次这个值，`settingsChanged`的
    /// 显示分支把`pointsPerMeter`换了之后从来没跟着更新，命中判定与拖拽增益按旧比例算，
    /// 差值正好是新旧`pointsPerMeter`之比。
    static func routerPointsToMeters(pointsPerMeter: Double) -> Double {
        1.0 / max(pointsPerMeter, 1e-9)
    }

    /// 把`router.pointsToMeters`同步到`displays.pointsPerMeter`的当前值。启动路径（`configureInteraction`）
    /// 与设置变更路径（`settingsChanged`显示分支，`displays.refresh()`之后）都必须调用同一份，
    /// 否则两处各算一次、比例改了只有一处跟着变。
    private func syncRouterScale() {
        router.pointsToMeters = AppDelegate.routerPointsToMeters(pointsPerMeter: displays.pointsPerMeter)
    }

    /// 「默认气球大小」到显示比例：百分比越大，同样的世界尺寸在屏幕上越大，等价于缩小演算区域再放大到屏幕
    /// （需求4.1.4.3明确「该设置不改变物理演算」）。
    private func applyDisplayScale() {
        // 基准是「显示比例1:8」那个点，不能用含缩小系数的出厂默认值：两边都含0.7的话一除就抵消，缩小没生效
        let percent = settingsStore.settings.defaultBalloonSizePercent
        displays.defaultBalloonSizePercent = percent
        guard let scale = AppDelegate.displayScale(percent: percent,
                                                   screenWidthPoints: displays.mainScreenWidthPoints,
                                                   screenWidthMillimeters: displays.mainScreenWidthMillimeters)
        else { return }
        displays.displayScale = scale
    }

    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    func validateOrdinarySettingsUpdate(_ settings: AppSettings) throws {
        lock.lock(); defer { lock.unlock() }
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let pending = selectedDryPendingRestore {
            try NC7StableValidation.demand(settings == pending.settings,
                "Settings change waits for selected restoration")
        }
        #endif
        guard let state = ordinaryMaterialState else { return }
        _ = try OrdinaryMaterialCommandAdmission.project(pendingCommands + [.applySettings(NC7AppliedSettings(settings: settings).physics)], from: state)
    }
    #endif

    #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
    private func r141SettingsChanged(_ note: Notification, runtime: R141OwnedAppRuntime) {
        let previous = note.userInfo?["previous"] as? AppSettings
        let s = settingsStore.settings
        applyAppearanceSettings()
        applyLightingSettings()
        applyOverlaySettings(previous: previous)
        fixupOverlayIndices(previous: previous, current: s)
        let physics = NC7AppliedSettings(settings: s).physics
        if previous.map({ NC7AppliedSettings(settings: $0).physics != physics }) ?? true {
            do {
                try runtime.submitSettings(s, replacing: previous)
                // Preserve a real physics change even while the World is paused.
                if runtime.canWriteCheckpoint { try runtime.saveCheckpoint(); r141SaveError = nil }
            } catch {
                r141SaveError = error
                NSLog("R141 settings/save failed; live state retained: %@", String(describing: error))
            }
        }
        // UI/power-only changes were already durably committed by SettingsStore.
        // They must not request a numerical checkpoint from a failed World.
        // Decor remapping/checkpoint identity is owned by commitProductSettings.
        if previous?.interactionBindings != s.interactionBindings { router.cancelCurrentInteraction() }
        router.bindings = s.interactionBindings
        if r141InputVisible { applyHotkeySettings(s) } else { hotkeys.stop() }
        // Liquid reapplies cadence through the power governor below, with the real reduced limits.
        #if !BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        if previous?.physicsHz != s.physicsHz || previous?.maxRenderFPS != s.maxRenderFPS {
            runtime.applyCadence(physicsHz: s.physicsHz, maxRenderFPS: s.maxRenderFPS)
        }
        #endif
        if previous?.launchAtLogin != s.launchAtLogin,
           let message = settingsStore.applyLaunchAtLogin(s.launchAtLogin) {
            NSLog("BalloonSpace: 登录项设置失败：%@", message)
        }
        if previous?.language != s.language {
            // Updating menu titles must not reassign the router and revoke calibrations.
            refreshR141Menus()
            DispatchQueue.main.async { [weak self] in self?.customShapeDraftsWindow?.refreshLocalizedInterface() }
            settingsWindow?.refreshLocalizedInterface()
        }
        var displayMappingChanged = false
        if previous?.multiDisplayMode != s.multiDisplayMode
            || previous?.selectedDisplayIDs != s.selectedDisplayIDs
            || previous?.mainDisplayOnly != s.mainDisplayOnly
            || previous?.defaultBalloonSizePercent != s.defaultBalloonSizePercent {
            router.cancelCurrentInteraction()
            applyDisplaySelection(); backfillDefaultBalloonSize()
            runtime.beginDisplayMappingChange()
            applyDisplayScale(); displays.refresh()
            refreshScreenProbeCache()
            tracker.resetVelocityHistory()
            do {
                try runtime.refreshDisplayMapping()
                displayMappingChanged = true
            }
            catch { NSLog("R141 display update failed: %@", String(describing: error)) }
        }
        if previous?.trackingMode != s.trackingMode || previous?.captureHz != s.captureHz {
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            let restartImmediately = !runtime.canWriteCheckpoint && !r141TrackerFrozen
            r141AppliedCaptureHz = nil
            #else
            let restartImmediately = true
            #endif
            if restartImmediately {
                tracker.stop()
                tracker.captureHz = Double(s.captureHz)
            }
            tracker.boundsInsetPoints = CGFloat(s.windowBoundsInset)
            tracker.filter = s.windowObstacleFilter
            if restartImmediately { tracker.start(mode: trackerMode()) }
        } else {
            tracker.boundsInsetPoints = CGFloat(s.windowBoundsInset)
            tracker.filter = s.windowObstacleFilter
        }
        do { try runtime.refreshPresentation(rebuildDesktop: displayMappingChanged) }
        catch { NSLog("R141 settings redraw failed: %@", String(describing: error)) }
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        applyApplicationEnergySourceSettings()
        reevaluatePower()
        #else
        r141RefreshSystemSuspension()
        #endif
    }
    #endif

    @objc private func settingsChanged(_ note: Notification) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.settingsChanged(note) }
            return
        }
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        r141UpdateThermalPolicy()
        if worldReleased, r141OwnedRuntime == nil {
            applyAppearanceSettings()
            configureNativeProductMenus()
            applyApplicationEnergySourceSettings()
            reevaluatePower()
            return
        }
        #endif
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime {
            r141SettingsChanged(note, runtime: runtime)
            return
        }
        #endif
        let previous = note.userInfo?["previous"] as? AppSettings
        if presentationEnabled { applyApplicationEnergySourceSettings() }
        let s = settingsStore.settings
        if presentationEnabled {
            applyAppearanceSettings()
            applyLightingSettings()
            applyOverlaySettings(previous: previous)
        }
        fixupOverlayIndices(previous: previous, current: s)
        let settingsEnvelope = NC7AppliedSettings(settings: s)
        enqueue([.applySettings(settingsEnvelope.physics)], startupGeneration: nil, settingsEnvelope: settingsEnvelope)
        guard presentationEnabled else { return }
        router.bindings = s.interactionBindings
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if r141InputVisible { applyHotkeySettings(s) } else { hotkeys.stop() }
        #else
        applyHotkeySettings(s)
        #endif
        if previous?.launchAtLogin != s.launchAtLogin {
            if let message = settingsStore.applyLaunchAtLogin(s.launchAtLogin) {
                NSLog("BalloonSpace: 登录项设置失败：%@", message)
            }
        }
        // Refresh localized settings content on the existing window and controller.
        if previous?.language != s.language {
            configureMainMenu()
            configureStatusItem()
            applyAppearanceSettings()
            DispatchQueue.main.async { [weak self] in
                self?.customShapeDraftsWindow?.refreshLocalizedInterface()
            }
            settingsWindow?.refreshLocalizedInterface()
        }
        // 显示相关：多显示器模式、选定显示器、默认气球大小、EDR高光开关
        // （最后一条切的是像素格式`.rgba16Float`/`.bgra8Unorm`——`CAMetalLayer`的像素格式在建表面时钉死，
        // 运行中改不了，只能靠这里触发的`layers.rebuild(displays:)`整块重建表面）
        if previous?.multiDisplayMode != s.multiDisplayMode
            || previous?.selectedDisplayIDs != s.selectedDisplayIDs
            || previous?.mainDisplayOnly != s.mainDisplayOnly
            || previous?.defaultBalloonSizePercent != s.defaultBalloonSizePercent
            || previous?.edrHighlightsEnabled != s.edrHighlightsEnabled {
            refreshScreenProbeCache()
            applyDisplaySelection()
            // 设置界面「恢复默认」把百分比写回哨兵值0，这里要当场重新回填，
            // 否则要等下一次启动才有值，中间这段时间`applyDisplayScale`直接return、比例停在旧的那一份。
            backfillDefaultBalloonSize()
            applyDisplayScale()
            displays.refresh()
            // `pointsPerMeter`到这里已经是新值。两个陈旧持有者都在这一步之后同步（决策184归1、归2）：
            // 路由器的点→米换算系数只在启动时设过一次，不跟着更新会导致命中判定与拖拽增益按旧比例算；
            // 追踪线程的米制帧历史（`previousFrames`）若不清空，同一个窗口的中心点被两种比例换算出
            // 不同的米坐标，差分出的「速度」是比例跳变造出来的假象，足以把气球一巴掌打飞。
            syncRouterScale()
            tracker.resetVelocityHistory()
            layers.rebuild(displays: displays)
            lock.lock()
            latestObstacles.displays = displays.regions
            // 比例换了＝窗口矩形的米坐标整体跳变，插值器的「上一帧呈现位置」作废（见该字段注释）
            pendingObstacleDiscontinuity = true
            resetObstaclesAfterTrackingTime = ProcessInfo.processInfo.systemUptime
            lock.unlock()
            // 轨八：这条路径同样会改`pointsPerMeter`（改「默认气球大小」就会），允许区域的米数
            // 跟着变。不在这里同步的话，下一次屏幕重配会拿一份过时的「旧主屏区域」去算相对位置，
            // 把气球映射到错的地方。
            lastMainRegion = DisplayManager.mainRegion(of: displays.regions)
            // 「关掉『仅在主显示器上运行』后气球全消失」就发生在这一步之后，无条件落盘一份（决策137的后续）
            writeDisplayState(reason: "显示相关设置变更（mainDisplayOnly=\(s.mainDisplayOnly) 模式=\(s.multiDisplayMode.rawValue)）")
        }
        // 追踪线程：模式或频率变了要重启
        if previous?.trackingMode != s.trackingMode || previous?.captureHz != s.captureHz {
            tracker.stop()
            tracker.captureHz = Double(s.captureHz)
            tracker.boundsInsetPoints = CGFloat(s.windowBoundsInset)
            tracker.filter = s.windowObstacleFilter
            tracker.start(mode: trackerMode())
        } else if previous?.windowObstacleFilter != s.windowObstacleFilter {
            tracker.filter = s.windowObstacleFilter
        }
        if previous?.windowBoundsInset != s.windowBoundsInset {
            tracker.boundsInsetPoints = CGFloat(s.windowBoundsInset)
        }
        // 「不提交相同帧」的回归修复（决策184排期批二）：设置里影响画面的字段很多——光照增益、
        // 镜面高光、材质与图案相关的渲染器uniforms——都不在`LayerManager.render(_:displays:)`
        // 比较的三个输入里，且大多落在`BalloonRenderer`（不在本批文件归属内，没法逐个加`didSet`）。
        // 与其在这里枚举"这次到底改了哪个会影响画面的字段"，不如老实认了：任何一次设置变更之后
        // 都强制重绘一帧——世界静止时这本来就是稀有事件（用户在动设置界面），多画一帧的代价
        // 可以忽略，换来的是不会有"改了设置但气球画面没跟上"这类回归。
        layers.invalidateFrameCache()

        // 批三：热压力策略的参数（§4新增待办二）现在来自设置，不再是`ThermalPressureMonitor()`
        // 默认构造的写死值——每次设置变更都重新回填，用户改「温度阈值」（2026-09-18变更）、
        // 「读不到温度时的起始档」或「持续多久」都会落到这里。
        // 只换策略、不重置计时：新阈值在下一次`checkThermalPressure()`（最多`thermalPollIntervalSeconds`
        // 之后）参与判定，正在累积的那段持续时间**故意**保留——用户微调阈值不该让已经烫了两分钟的
        // 机器从零重新计时。`temperatureSource`是构造时注入的，这里不动。
        thermalMonitor.policy = settingsStore.powerPolicy
        // 节能模式「降低速率」的三个可配速率数字（§5）变了时，若此刻已经处于`reduced`/`idle`，
        // 要当场生效——`applyRateSpecificActions`按"档位是否变了"去抖，不知道"同一档位下的
        // 目标值变了"，这里把去抖状态重置一下，逼它在下面的`reevaluatePower()`里重新走一遍。
        lock.lock(); let appliedBeforeSettingsChange = currentPowerLevel; lock.unlock()
        if appliedBeforeSettingsChange == .idle || appliedBeforeSettingsChange == .reduced {
            appliedLevel = .full
        }
        // §6/§5新增的一批开关（逐项开关、节能模式三个触发、四个行为）都可能让仲裁结果当场变化，
        // 不能只等下一次通知/帧回调才生效。
        reevaluatePower()
    }

    /// 当前世界快照（IPC与设置界面用）。
    func currentSnapshot() -> WorldSnapshot? {
        lock.lock(); defer { lock.unlock() }
        return latestSnapshot
    }

    /// Resolve command targets from accepted R141 state before its next render.
    func currentCommandTargetSnapshot() -> WorldSnapshot? {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        return r141OwnedRuntime?.currentCommandMetadata()
        #else
        return currentSnapshot()
        #endif
    }

    /// Inspect our own status item without screenshots, accessibility or performance sampling.
    func currentStatusBarDiagnostics() -> [String: IPCValue] {
        precondition(Thread.isMainThread)
        func rect(_ frame: NSRect?) -> IPCValue {
            guard let frame else { return .null }
            return .object(["x": .number(frame.minX), "y": .number(frame.minY),
                            "width": .number(frame.width), "height": .number(frame.height)])
        }
        let button = statusItem?.button
        let image = button?.image
        let window = button?.window
        let screen = window?.screen ?? NSScreen.main
        return ["expectedVisible": .bool(settingsStore.settings.showMenuBarIcon),
                "itemExists": .bool(statusItem != nil), "itemVisible": .bool(statusItem?.isVisible ?? false),
                "buttonExists": .bool(button != nil), "buttonFrame": rect(button?.frame),
                "imageExists": .bool(image != nil), "imageValid": .bool(image?.isValid ?? false),
                "imageTemplate": .bool(image?.isTemplate ?? false),
                "imageName": image?.name().map { .string($0) } ?? .null,
                "imageWidth": image.map { .number($0.size.width) } ?? .null,
                "imageHeight": image.map { .number($0.size.height) } ?? .null,
                "windowExists": .bool(window != nil), "windowVisible": .bool(window?.isVisible ?? false),
                "windowNumber": window.map { .number(Double($0.windowNumber)) } ?? .null,
                "windowFrame": rect(window?.frame), "screenFrame": rect(screen?.frame),
                "menuBarLeftArea": rect(screen?.auxiliaryTopLeftArea),
                "menuBarRightArea": rect(screen?.auxiliaryTopRightArea),
                "activationPolicy": .number(Double(NSApp.activationPolicy().rawValue))]
    }

    /// Read-only native Dock geometry and AX status, using the running app's permission identity.
    func currentDockBackgroundDiagnostics() throws -> IPCValue {
        let data = try JSONSerialization.data(withJSONObject: tracker.currentDockDiagnostics)
        return try JSONDecoder().decode(IPCValue.self, from: data)
    }

    // Invoke on main like currentPowerPingFields; the physics meter uses its own lock.
    func currentFrameCadenceDiagnostics() -> FrameCadenceDiagnosticsSnapshot {
        let now = CACurrentMediaTime()
        return FrameCadenceDiagnosticsSnapshot(enabled: FrameCadenceDiagnostics.enabled, sampledHostTime: now,
            environmentVariable: FrameCadenceDiagnostics.environmentVariable,
            surfaces: FrameCadenceDiagnostics.enabled ? layers.presentationCadenceDiagnostics(now: now) : [],
            physics: physicsPublicationMetrics?.snapshot(now: now))
    }

    /// Read-only power sample for `balloonctl ping`. Does not change the governor decision.
    func currentPowerPingFields() -> (level: String, explanation: String, displayLinkPaused: Bool,
                                      slowDownFactor: Int, frameStatistics: String?) {
        lock.lock()
        let level = currentPowerLevel.description
        let explanation = currentPowerExplanation
        lock.unlock()
        return (level, explanation, displayLink?.isPaused ?? false, slowDownFactor,
                statusMetricsItem?.title ?? appMetricsItem?.title)
    }

    func world2DiagnosticState() -> (authority: String, isolatedPreview: Bool, failure: String?, islandParallelism: Int?, cohortAssemblyParallelism: Bool?, sparseBaseValuesBuffered: Bool?) {
        lock.lock()
        let published = latestWorld2Archive != nil
        let stalled = world2AuthorityStalled
        let failure = world2FailureReason
        let islandParallelism = world2ConfiguredIslandParallelism
        let cohortAssemblyParallelism = world2ConfiguredCohortAssemblyParallelism
        let sparseBaseValuesBuffered = world2ConfiguredSparseBaseValuesBuffered
        lock.unlock()
        let requested = world2AuthorityRequested
        let state = !requested ? "not-requested" : stalled ? "stalled" : published ? "published" : "not-published"
        return (state, world2IsolatedPreview, failure, islandParallelism, cohortAssemblyParallelism, sparseBaseValuesBuffered)
    }

    var performanceCPUPercent: Double { performance.cpuPercent }
    var performanceGPUPercent: Double { performance.gpuPercent }

    /// 保存世界状态（退出、中止与每60秒；架构4.3）。
    private func saveWorldState() {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if let runtime = r141OwnedRuntime {
            do { try runtime.saveCheckpoint(); r141SaveError = nil }
            catch { r141SaveError = error; FileHandle.standardError.write(Data(("R141 save failed; live state retained: \(error)\n").utf8)) }
            return
        }
        #endif
        guard !world2IsolatedPreview else { return }
        lock.lock()
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        // Keep selection and synchronous commit atomic with command enqueue/publication.
        defer { lock.unlock() }
        guard ordinaryCheckpointFailure == nil else {
            NSLog("NC7 automatic save withheld after lifecycle checkpoint failure; live state retained")
            return
        }
        #endif
        let snapshot = latestSnapshot
        let world2Archive = latestWorld2Archive
        let windows = latestObstacles.windows
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        let ordinaryAdmitted = ordinaryRestoreAdmission.canCommit && !startupTransfer.isDeferred
            && !startupTransfer.isScheduled && pendingCommands.isEmpty && !scopedConnectionCommands.hasPending
            && pendingConnectionRestoration == nil
        #else
        lock.unlock()
        #endif
        guard let snapshot else { return }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard ordinaryAdmitted else { NSLog("NC7 save withheld: world restoration/commands incomplete; current retained"); return }
        #endif
        // A failed or pending 2.x restoration must never overwrite the input archive with a blank or legacy state.
        guard !world2AuthorityRequested || world2Archive != nil else { return }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard ordinaryStorageEligible, let archive = latestOrdinaryArchive else { return }
        if case let .failed(incoming) = worldPersistence.saveOrdinary(archive,
            settings: settingsStore.settings, epoch: snapshot.ordinaryWorldEpoch,
            publication: snapshot.ordinaryPublication) {
            let failure = ordinaryCheckpointHold.latch(incoming)
            ordinaryRestoreAdmission.invalidate()
            running = false
            physicsWakeSignal.signal()
            DispatchQueue.main.async { [weak self] in self?.enterOrdinaryCheckpointQuarantine(failure) }
        }
        #else
        do {
            if var world2Archive {
                world2Archive.customAssetReferences = try CustomShapeWorldReferences.capture(
                    shapeIDs: world2Archive.balloons.map { $0.shape }, loaded: customShapeWorldAssetReferences)
                worldPersistence.save(world2Archive)
            } else {
                let archive = try WorldPersistence.savedForCustomCapture(from: snapshot, windows: windows,
                    references: customShapeWorldAssetReferences)
                worldPersistence.save(archive)
            }
        } catch {
            // Retain the previous disk archive; never serialize custom UUID without its content reference.
            NSLog("BalloonSpace custom save refused: %@", String(describing: error))
        }
        #endif
    }

    #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
    private static let worldFileType = UTType(exportedAs: "dev.kion.balloonspace.world-save", conformingTo: .json)
    private struct DocumentOpen {
        let url: URL
        let sequence: Int
        let isPortableDraft: Bool
        var worldOnly = false
        var waitingWorldData: Data? = nil
        var confirmedWorld = false
        var waitingCurve: MaterialCurveLibrary? = nil
    }

    private var documentOpens: [DocumentOpen] = []
    private var readyForDocumentOpen = false
    private var handlingDocumentOpen = false
    private var handlingCurveDocumentOpen = false

    @MainActor
    func application(_ application: NSApplication, open urls: [URL]) {
        enqueueDocumentOpen(urls)
    }

    @MainActor
    private func enqueueDocumentOpen(_ urls: [URL]) {
        guard !LiquidReleaseBootstrap.isHeadless else { return }
        if !urls.isEmpty {
            // A single Finder open action can contain several selected files.
            let files = urls.map { (url: $0, isDraft: BalloonSpaceOpenDocument.hasPortableDraftSuffix($0)) }
            let sequence = portableOpenSelection.receive(isPortableDraft: files.contains { $0.isDraft })
            documentOpens.append(contentsOf: files.map {
                DocumentOpen(url: $0.url, sequence: sequence, isPortableDraft: $0.isDraft)
            })
        }
        drainDocumentOpens()
    }

    private func nextDocumentOpenIndex() -> Int? {
        documentOpens.indices.first { index in
            let request = documentOpens[index]
            if request.waitingWorldData != nil {
                return index == 0 && !handlingCurveDocumentOpen && documentOpenWorld != nil
            }
            return request.waitingCurve == nil || !handlingCurveDocumentOpen
        }
    }

    private func drainDocumentOpens() {
        guard readyForDocumentOpen, !handlingDocumentOpen, nextDocumentOpenIndex() != nil else { return }
        handlingDocumentOpen = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.handlingDocumentOpen = false }
            while let index = self.nextDocumentOpenIndex() {
                let request = self.documentOpens[index]
                let url = request.url
                if request.isPortableDraft && !self.portableOpenSelection.isCurrent(request.sequence) {
                    self.documentOpens.remove(at: index)
                    continue
                }
                do {
                    let document: BalloonSpaceOpenDocument
                    if let data = request.waitingWorldData {
                        document = .world(data)
                    } else if let library = request.waitingCurve {
                        document = .materialCurves(library)
                    } else {
                        let worldOnly = request.worldOnly
                        document = try await Task.detached(priority: .userInitiated) {
                            try BalloonSpaceOpenDocument.read(url, worldOnly: worldOnly)
                        }.value
                    }
                    switch document {
                    case .world(let data):
                        // Park only world replacements: curves and drafts do not
                        // need rendering. Older world requests still go first.
                        guard index == 0, !self.handlingCurveDocumentOpen, self.documentOpenWorld != nil else {
                            self.documentOpens[index].waitingWorldData = data
                            continue
                        }
                        if !request.confirmedWorld {
                            guard self.confirmWorldReplacement(url) else {
                                self.documentOpens.remove(at: index)
                                continue
                            }
                            self.documentOpens[index].confirmedWorld = true
                        }
                        guard let runtime = self.documentOpenWorld else {
                            self.documentOpens[index].waitingWorldData = data
                            continue
                        }
                        try self.applyWorldFile(data, to: runtime)
                    case .materialCurves(let library):
                        // Confirmation belongs to the curve library, not the shape editor.
                        // Later curve imports keep their FIFO place without owning a second prompt.
                        guard !self.handlingCurveDocumentOpen else {
                            self.documentOpens[index].waitingCurve = library
                            continue
                        }
                        self.openSettings()
                        guard let model = self.settingsWindow?.model else { throw CocoaError(.fileReadUnknown) }
                        model.showsMaterialCurveLibrary = true
                        self.handlingCurveDocumentOpen = true
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            defer {
                                self.handlingCurveDocumentOpen = false
                                self.drainDocumentOpens()
                            }
                            await model.materialCurveLibrarySession.waitForExternalImportDecision(library)
                        }
                    case .shapeDraft(let draft):
                        if self.portableOpenSelection.isCurrent(request.sequence) {
                            try await self.customShapeDraftLibrary().openPortableDraft(draft, request: request.sequence)
                        }
                    }
                } catch {
                    if !request.isPortableDraft || self.portableOpenSelection.isCurrent(request.sequence) {
                        self.showWorldFileError(error,
                            title: request.worldOnly ? L("无法打开世界存档") : url.lastPathComponent)
                    }
                }
                self.documentOpens.remove(at: index)
            }
        }
    }

    private var documentOpenWorld: R141OwnedAppRuntime? {
        guard !worldReleased, let runtime = r141OwnedRuntime,
              runtime.currentCommandMetadata() != nil else { return nil }
        return runtime
    }

    @objc private func saveWorldCopy() {
        guard let runtime = r141OwnedRuntime else { return }
        let generation = runtime.worldFileCaptureGeneration()
        let panel = NSSavePanel()
        panel.title = L("另存世界副本…")
        panel.allowedContentTypes = [Self.worldFileType]
        panel.nameFieldStringValue = "BalloonSpace." + R141WorldFile.fileExtension
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard r141OwnedRuntime === runtime else {
            showWorldFileError(IPCError(L("当前世界已切换，请重新执行另存。")), title: L("无法保存世界副本"))
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try runtime.captureWorldFile(generation: generation)
            try R141WorldFile.write(data, to: url, protecting: LiquidReleaseBootstrap.dataRoot)
        } catch { showWorldFileError(error, title: L("无法保存世界副本")) }
    }

    @MainActor @objc private func openWorldFile() {
        guard canChooseWorldFile else { return }
        let panel = NSOpenPanel()
        panel.title = L("打开世界存档…")
        panel.allowedContentTypes = [Self.worldFileType, .json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let sequence = portableOpenSelection.receive(isPortableDraft: false)
        documentOpens.append(.init(url: url, sequence: sequence, isPortableDraft: false, worldOnly: true))
        drainDocumentOpens()
    }

    private func confirmWorldReplacement(_ url: URL) -> Bool {
        let confirmation = NSAlert()
        confirmation.messageText = L("打开此世界存档？")
        confirmation.informativeText = url.path + "\n\n" + L("运行中的世界将切换为所选存档。之后会按正常设置自动保存。")
        confirmation.addButton(withTitle: L("取消"))
        confirmation.addButton(withTitle: L("打开世界"))
        return confirmation.runModal() == .alertSecondButtonReturn
    }

    private func applyWorldFile(_ data: Data, to runtime: R141OwnedAppRuntime) throws {
        do {
            try runtime.openWorldFile(data)
        } catch CustomShapeWorldRestoreError.needsOriginalDrafts(let references) {
            let panel = NSOpenPanel()
            panel.title = L("查找原始形状…")
            panel.message = L("选择原形状草稿、生成结果文件夹或备份的 candidates 文件夹。确认精确网格后会重试打开世界。")
            panel.prompt = L("找回并打开世界")
            panel.allowedContentTypes = [CustomShapeDraftWizardModel.shapeDraftType, .json, .folder]
            panel.allowsMultipleSelection = references.count > 1
            panel.canChooseDirectories = true
            guard panel.runModal() == .OK, r141OwnedRuntime === runtime else { return }
            let access = panel.urls.filter { $0.startAccessingSecurityScopedResource() }
            defer { for url in access { url.stopAccessingSecurityScopedResource() } }
            var drafts: [CustomShapeDraftFile] = []
            var backupFolders: [URL] = []
            for url in panel.urls {
                let target = try BalloonSpaceDocumentLocation.resolvingFinderAlias(url).resolvingSymlinksInPath()
                if try target.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                    backupFolders.append(target)
                } else {
                    drafts.append(try CustomShapeDraftFile.read(from: target))
                }
            }
            let root = customShapeStorageRoot
            let candidates = CustomShapeCandidateStore(root: root.deletingLastPathComponent()
                .appendingPathComponent("custom-shape-authoring/candidates", isDirectory: true))
            let snapshots = try R141OwnedSession.originalShapeSnapshots(drafts: drafts, backupFolders: backupFolders,
                references: references, candidates: candidates)
            let catalog = try CustomShapeStartupAssetCollection.load(baseAssets: [],
                snapshots: snapshots, registerAsset: { _ in })
            let recoveredNames = R141OwnedSession.recoveredShapeDisplayNames(snapshots, drafts: drafts, backupFolders: backupFolders)
            try runtime.openWorldFile(data, recovering: catalog) {
                if !backupFolders.isEmpty {
                    for snapshot in snapshots { try candidates.retainWorldBackup(snapshot) }
                }
                try CustomShapeSelectedAssetsStore(root: root).select(snapshots, recoveredNames: recoveredNames)
            }
            for asset in catalog.assets { layers.register(asset: asset) }
            loadedAssets += catalog.assets
            customShapeWorldAssetReferences.merge(catalog.references) { _, recovered in recovered }
            registeredShapes = loadedAssets.compactMap { BalloonShape(rawValue: $0.shape) }
            registeredCustomShapeNames = customShapeSettingsNames()
            settingsWindow?.model.availableShapes = registeredShapes
            settingsWindow?.model.customShapeNames = registeredCustomShapeNames
            settingsWindow?.model.meshAssets = meshAssetsByShape
        }
        resetRestoredWorldInput()
        rebuildStatusMenu()
    }

    private func showWorldFileError(_ error: Error, title: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        switch error as? OwnedRuntimeFailure {
        case .some(.unsupportedTransition("checkpoint_file_binding")):
            alert.informativeText = L("存档中的帧、气球状态或形状资源未通过核对。未切换世界，原文件未修改。")
        case .some(.unsupportedTransition("checkpoint_file_settings")):
            alert.informativeText = L("存档中记录的设置与保存的世界状态不一致。未切换世界，原文件未修改。")
        default:
            alert.informativeText = (error as? IPCError)?.message ?? CustomShapeDraftWizardModel.message(for: error)
        }
        alert.runModal()
    }

    private var canChooseWorldFile: Bool { r141OwnedRuntime != nil || worldReleased }

    private func worldFileMenuItems() -> [NSMenuItem] {
        guard canChooseWorldFile else { return [] }
        var items: [NSMenuItem] = []
        if r141OwnedRuntime != nil {
            items.append(menuItem(L("另存世界副本…"), #selector(saveWorldCopy), ""))
        }
        items.append(menuItem(L("打开世界存档…"), #selector(openWorldFile), ""))
        return items
    }
    #endif

    // MARK: 菜单与指标

    private func configureMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem(title: "BalloonSpace", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        let metricsItem = NSMenuItem(title: L("正在读取性能数据…"), action: nil, keyEquivalent: "")
        metricsItem.isEnabled = false
        appMetricsItem = metricsItem
        appMenu.addItem(metricsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem(L("新增气球"), #selector(addBalloon), "n"))
        appMenu.addItem(menuItem(L("全部充气一次"), #selector(inflateAll), "i"))
        appMenu.addItem(menuItem(L("全部换成氦气"), #selector(heliumAll), "h"))
        appMenu.addItem(menuItem(L("重置气球"), #selector(resetBalloons), "r"))
        #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
        for item in worldFileMenuItems() { appMenu.addItem(item) }
        #endif
        appMenu.addItem(menuItem(L("设置…"), #selector(openSettings), ","))
        appMenu.addItem(menuItem(L("请求辅助功能权限（事件模式追踪）"), #selector(requestAccessibility), ""))
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem(L("退出 BalloonSpace"), #selector(quit), "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editTitle = L("编辑")
        let editMenu = NSMenu(title: editTitle)
        // Leave targets unset so AppKit routes editing commands to the active field editor.
        editMenu.addItem(withTitle: L("剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editMenuItem = NSMenuItem(title: editTitle, action: nil, keyEquivalent: "")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApplication.shared.mainMenu = mainMenu
    }

    private func menuItem(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    /// 菜单栏图标（需求方2026-09-17需求5）。宽度用`squareLength`（＝菜单栏厚度）而不是固定26 pt：
    /// 那是能放下一个图标的最小方形，再窄图标就会被裁。图标另按16 pt画，左右不再多留空白。
    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.isVisible = true
        statusItem.button?.image = AppDelegate.statusBarIcon()
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.toolTip = "BalloonSpace"
        let menu = NSMenu()
        // 启用状态只认菜单项自己的`isEnabled`（`MenuStructure`给的条件），与右键菜单同一口径。
        // 自动启用会按「目标响应动作」把它覆盖掉：释放期间的暂停项、「释放所有资源」都会变回可点。
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        rebuildStatusMenu()
    }

    /// 菜单栏图标。16 pt见方是能放进`squareLength`（约22 pt）而不被裁的最大尺寸（决策158）。
    ///
    /// **不要再试图在这里做垂直微调**（决策166）：2026-09-17试过把符号画进同尺寸画布再下移1 pt，
    /// 结果是画布下沿把图标切掉一条，需求方看到的是「气球被压扁」。
    /// 画布外的部分会被裁掉，要下移就得同时把画布加高，而画布一加高`squareLength`又会把它缩回去，
    /// 等于什么也没动。需求方2026-09-17的结论是**回退，等做应用图标时用rabbit-cookie的轮廓整个换掉**。
    ///
    /// 需求方2026-09-18：菜单栏图标换成 rabbit-cookie 标准态的**剪影**。资产由图标那条轨产出
    /// （`Resources/MenuBar/MenuBarIcon.png` 与 `@2x`），`scripts/build_app.sh` 已经把它们按
    /// `MenuBarIcon`、`MenuBarIcon@2x` 的标准倍率命名拷进 bundle 的 `Resources/`——
    /// 这一行就是那条轨留下的、要落到本文件的接线（本轨持有 `AppDelegate`，顺手落掉）。
    ///
    /// **`isTemplate = true` 不能省**：模板图只用 alpha，由系统按浅色/深色菜单栏自己上色；
    /// 不置位的话深色菜单栏上会是一块黑影。资产不在 bundle 里时（`swift run` 直接跑、
    /// 没走打包脚本）退回原来的 SF Symbol，行为与改前逐位相同。
    static func statusBarIcon() -> NSImage? {
        // **必须走`NSImage(named:)`**，不是`NSImage(contentsOf:)`：前者认`@2x`的倍率命名规则，
        // 直接按URL读只会拿到18 px那一张，Retina上就糊了。资产是18 pt（18／36 px）。
        if let image = NSImage(named: "MenuBarIcon") {
            image.isTemplate = true
            image.size = NSSize(width: 18, height: 18)
            return image
        }
        guard let symbol = NSImage(systemSymbolName: "balloon.fill", accessibilityDescription: "BalloonSpace") else {
            return nil
        }
        symbol.isTemplate = true
        symbol.size = NSSize(width: 16, height: 16)
        return symbol
    }

    /// 是否显示调试信息（需求方2026-09-17需求5：「默认移除debug信息，仅在提供启动参数时、
    /// 或option+左键点击菜单时才显示」）。option的状态要在菜单**即将弹出**时读，所以放在`menuWillOpen`里。
    private var showsDebugInfo: Bool {
        CommandLine.arguments.contains("--debug-menu") || NSEvent.modifierFlags.contains(.option)
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === statusItem?.menu else { return }
        rebuildStatusMenu()
    }

    /// 重建菜单栏左键菜单（需求方2026-09-17需求5的三级结构；2026-09-18菜单变更第4项加了一级）。
    ///
    /// **推翻决策158 的「顶层只留两个子菜单加设置加退出」**（需求方2026-09-18原话）：
    /// 「暂停」「释放所有资源」「启动渲染」三项提到一级。理由是这三项都是「现在就要用一下」的
    /// 开关，埋在二级里每次要多走一层；「重启渲染」不同——它是出问题时才用的修复动作，留在
    /// 「系统操作」里。顶层因此是：两个子菜单 / 暂停 / 释放所有资源 / 启动渲染 / 设置 / 退出。
    private func rebuildStatusMenu() {
        guard let menu = statusItem?.menu else { return }
        menu.removeAllItems()
        if showsDebugInfo {
            let metricsItem = NSMenuItem(title: statusMetricsItem?.title ?? L("正在读取性能数据…"),
                                         action: nil, keyEquivalent: "")
            metricsItem.isEnabled = false
            statusMetricsItem = metricsItem
            menu.addItem(metricsItem)
            menu.addItem(.separator())
        }
        menu.addItem(submenu(L("气球操作"), items: balloonActionItems()))
        menu.addItem(submenu(L("系统操作"), items: systemActionItems()))
        menu.addItem(.separator())
        for item in topLevelRuntimeItems() { menu.addItem(item) }
        menu.addItem(.separator())
        menu.addItem(menuItem(L("设置…"), #selector(openSettings), ""))
        menu.addItem(menuItem(L("退出 BalloonSpace"), #selector(quit), ""))
    }

    /// 顶层的三项运行时开关（需求方2026-09-18菜单变更第4项）。结构与启用条件都在
    /// `MenuStructure`里，这里只把三个动作接上——单元测试核对的是那一份，不需要造一个`AppDelegate`。
    private func topLevelRuntimeItems() -> [NSMenuItem] {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        let paused = r141OwnedRuntime?.productMenuState().paused ?? false
        #else
        lock.lock(); let paused = latestSnapshot?.isPaused ?? false; lock.unlock()
        #endif
        return MenuStructure.topLevelRuntimeItems(
            paused: paused, released: worldReleased,
            togglePause: { [weak self] in self?.togglePause() },
            release: { [weak self] in self?.releaseAllResources() },
            startRendering: { [weak self] in self?.startRenderingFromRelease() })
    }

    /// 菜单栏一级「释放所有资源」（需求方2026-09-18菜单变更第4项）：把节能模式的`released`档
    /// （决策200）从「由触发条件仲裁出来」改成也能由用户直接要求。真正干活的仍然是
    /// `reevaluatePower()`里那对`teardownWorldForRelease()`/`reconfigureWorldAfterRelease()`——
    /// 这里只置一个标志再求值一次，不绕过仲裁自己拆世界，否则锁屏、电池那些理由就会被架空。
    @objc private func releaseAllResources() {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        manualReleaseRequested = true
        reevaluatePower()
        return
        #endif
        manualReleaseRequested = true
        reevaluatePower()
    }

    /// 菜单栏一级「启动渲染」：撤掉上面那个标志。与「重启渲染」是两件事——那一条重建的是
    /// 覆盖表面与Metal资源（`restartRendering()`），这一条退出的是`released`档。
    @objc private func startRenderingFromRelease() {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        // Clear only this source. Application, battery and system reasons survive.
        manualReleaseRequested = false
        reevaluatePower()
        return
        #endif
        manualReleaseRequested = false
        reevaluatePower()
    }

    private func submenu(_ title: String, items: [NSMenuItem]) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: title)
        sub.autoenablesItems = false
        for item in items { sub.addItem(item) }
        parent.submenu = sub
        return parent
    }

    /// 把一个快捷键动作包成菜单项（复用`runHotkey`，不另写一套命令）。
    private func hotkeyItem(_ title: String, _ action: HotkeyAction, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(runHotkeyFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action.rawValue
        item.isEnabled = enabled
        return item
    }

    @objc private func runHotkeyFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = HotkeyAction(rawValue: raw) else { return }
        runHotkey(action)
    }

    /// 勾选项：读一份设置、点了就取反并存回。
    private func checkItem(_ title: String, isOn: Bool, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
        return item
    }

    private func balloonActionItems() -> [NSMenuItem] {
        let s = settingsStore.settings
        var items: [NSMenuItem] = [
            menuItem(L("全部充气一次"), #selector(inflateAll), ""),
            hotkeyItem(L("全部极限充气"), .inflateAllToMax, enabled: s.allowOverInflation),
            menuItem(L("全部放气一次"), #selector(deflateAllOnce), ""),
            menuItem(L("全部完全放气"), #selector(deflateAllToEmpty), ""),
            hotkeyItem(L("解除全部连接"), .disconnectAll),
            hotkeyItem(L("全部解开气嘴"), .openAllNozzles),
            submenu(L("全部更换气体"), items: gasItems(#selector(setGasAll(_:)))),
            submenu(L("全部更换充气气体"), items: gasItems(#selector(setNextGasAll(_:)), nextContents: true)),
            hotkeyItem(L("全部启用自动充气"), .autoInflateAll),
            menuItem(L("全部禁用自动充气"), #selector(disableAutoInflateAll), ""),
            // 「新增气球」父项回到原生（需求方2026-09-18第12条，弃用自绘父项），
            // 「随机气球」放二级菜单第一位（`addBalloonItems()`），与右键菜单同一个`MenuStructure.submenuParent`
            MenuStructure.submenuParent(L("新增气球"), submenu: menu(of: addBalloonItems()), enabled: true),
            menuItem(L("移除全部气球"), #selector(removeAllBalloons), ""),
            // 图案批次6、Q49第一档的姊妹入口：菜单栏不知道选中哪只气球，做不了逐气球的「更换图案」
            // （那是右键菜单的事），只给一条「打开设置页并跳到图案页签」的快捷方式。
            menuItem(L("图案配置…"), #selector(openPatternSettings), ""),
            .separator(),
            // 「移动到所有窗口前面／后面」两级，作用于全部气球（需求方2026-09-18菜单变更第3项）。
            // 结构与右键菜单共用`MenuStructure.layerMoveItem`：父项回到原生，二级第一项「仅移动一次」，
            // 二级第二项「保持在前／后方」＝显式锁定（第12条改回原生父项）。
            layerMoveAllItem(.behind),
            layerMoveAllItem(.front),
            .separator(),
            checkItem(L("启用过充"), isOn: s.allowOverInflation, #selector(toggleOverInflation)),
            checkItem(L("启用过充恢复"), isOn: s.overInflationRecoveryEnabled, #selector(toggleOverInflationRecovery)),
        ]
        items.removeAll { $0.title.isEmpty && !$0.isSeparatorItem }
        return items
    }

    /// 把一组菜单项装进一个`NSMenu`（`submenu(_:items:)`要的是菜单项，`MenuStructure.submenuParent`要的是菜单）。
    private func menu(of items: [NSMenuItem]) -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        for item in items { m.addItem(item) }
        return m
    }

    /// 菜单栏的「全部移动到所有窗口前面／后面」（需求方2026-09-18菜单变更第3项）。
    /// 全部气球都被明确保持在该层才勾选，与右键菜单多选时同一口径。
    ///
    /// 「全部气球都没有窗口盖着」时父项置灰（需求方2026-09-18定案），判据与右键那一侧同一个
    /// `MenuStructure.canMoveOnce`，也就是世界侧`observeManualMoveRelease`的那一份。
    /// 快照与窗口表在**同一把锁的同一段临界区**里取：分两次取会读到两个时刻的世界，
    /// 极端情形下「气球在这儿、窗口表是上一帧的」，置灰就会与实际差一帧。
    private func layerMoveAllItem(_ layer: BalloonLayer) -> NSMenuItem {
        let (balloons, windows) = { () -> ([BalloonSnapshot], [WindowObstacle]) in
            #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
            if let runtime = r141OwnedRuntime { return runtime.productLayerMoveAllState() }
            #endif
            lock.lock(); defer { lock.unlock() }
            return (latestSnapshot?.balloons ?? [], latestObstacles.windows)
        }()
        let hasBalloons = !balloons.isEmpty
        let allThere = hasBalloons && balloons.allSatisfy { $0.layer == layer && $0.layerIsExplicit }
        return MenuStructure.layerMoveItem(
            layer: layer, all: true, enabled: hasBalloons, isCurrentLayer: allThere,
            canMoveOnce: MenuStructure.canMoveOnce(balloons: balloons, windows: windows),
            once: { [weak self] in self?.moveAllBalloons(to: layer, sticky: false) },
            keep: { [weak self] target in self?.moveAllBalloons(to: target, sticky: true) })
    }

    private func moveAllBalloons(to layer: BalloonLayer, sticky: Bool) {
        let ids = allBalloonIDs()
        guard !ids.isEmpty else { return }
        enqueue([.setLayer(ids: ids, layer: layer, sticky: sticky)])
    }

    private func systemActionItems() -> [NSMenuItem] {
        let s = settingsStore.settings
        // 「暂停」已按需求方2026-09-18菜单变更第4项提到顶层（`topLevelRuntimeItems()`），这里不再重复。
        var items = [
            checkItem(L("全局快捷键"), isOn: s.globalHotkeys, #selector(toggleGlobalHotkeys)),
            // 全局「禁用退避」（需求方2026-09-18菜单变更第3项）。按决策158 的口径**直接镜像设置本身**，
            // 不做只在菜单里生效的override——设置里的「退避总开关」就是下面这两个「允许…退避」，
            // 两个都关＝谁也退不了，所以勾选状态就是「两个都关」，点一下把两个一起翻过去。
            // 与右键菜单那个逐球的`setRetreatDisabled`是**两个轴**（见`WorldCommand`的文档），
            // 这里不额外给每只球发逐球命令，否则取消勾选时无从还原用户逐球勾过的那些。
            checkItem(MenuStructure.retreatDisabledTitle,
                      isOn: !s.retreatBehindEnabled && !s.retreatFrontEnabled, #selector(toggleRetreatDisabledAll)),
            checkItem(L("允许向窗口后方退避"), isOn: s.retreatBehindEnabled, #selector(toggleRetreatBehind)),
            checkItem(L("允许向窗口前方退避"), isOn: s.retreatFrontEnabled, #selector(toggleRetreatFront)),
            // 节能模式的菜单栏两项（`docs/power-saving-design.md`§6理由4，需求方指定）：
            // 「节能模式」镜像「立即启用」，「使用电池时启用节能模式」镜像同名勾选——两者都
            // 直接镜像设置本身（决策158口径：菜单栏勾选不做只在菜单里生效的override）。
            checkItem(L("节能模式"), isOn: s.energySavingModeManualEnabled, #selector(toggleEnergySavingManual)),
            checkItem(L("使用电池时启用节能模式"), isOn: s.energySavingModeOnBatteryEnabled, #selector(toggleEnergySavingOnBattery)),
            menuItem(L("重启渲染"), #selector(restartRendering), ""),
        ]
        #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
        items += worldFileMenuItems()
        #endif
        return items
    }

    @objc private func toggleEnergySavingManual() { mutateSettings { $0.energySavingModeManualEnabled.toggle() } }
    @objc private func toggleEnergySavingOnBattery() { mutateSettings { $0.energySavingModeOnBatteryEnabled.toggle() } }

    func gasMenuSpecies(_ raw: String) -> GasSpecies? {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        if let species = r141OwnedRuntime?.productCustomGasSpecies(raw) { return species }
        #endif
        return GasSpecies(rawValue: raw)
    }

    private func gasMenuEntries(nextContents: Bool) -> [(species: GasSpecies, title: String)] {
        var entries = MenuStructure.gasMenuEntries(nextContents: nextContents)
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        if let runtime = r141OwnedRuntime {
            entries += runtime.productCustomGasMenuEntries()
        }
        #endif
        return entries
    }

    private func gasItems(_ selector: Selector, nextContents: Bool = false) -> [NSMenuItem] {
        gasMenuEntries(nextContents: nextContents).map { entry in
            let item = NSMenuItem(title: entry.title, action: selector, keyEquivalent: "")
            item.target = self
            item.representedObject = entry.species.rawValue
            return item
        }
    }

    /// 「新增气球」：一个「随机气球」叶子项 + 形状一层、颜色一层、**花纹一层**（决策167）。
    /// 布局与气球右键菜单一致——需求方2026-09-17要求两处统一；父项回到原生（需求方2026-09-18
    /// 第12条），「随机气球」「随机颜色」各自固定放所在二级菜单第一位，取代原来的父项可点。
    private func addBalloonItems() -> [NSMenuItem] {
        let colors = settingsStore.balloonColors
        var items: [NSMenuItem] = [randomBalloonMenuItem()]
        items.append(contentsOf: registeredShapes.map { shape in
            var colorItems: [NSMenuItem] = [randomColorMenuItem(shape: shape)]
            colorItems.append(contentsOf: colors.map { color -> NSMenuItem in
                let item = NSMenuItem(title: color.key, action: nil, keyEquivalent: "")
                var patternItems: [NSMenuItem] = []
                // 第一项沿用该颜色配置里存着的花纹，其余是当场指定
                let asConfigured = NSMenuItem(title: L("按颜色配置"), action: #selector(addBalloonFromMenu(_:)), keyEquivalent: "")
                asConfigured.target = self
                asConfigured.representedObject = [shape.rawValue, color.key, ""]
                patternItems.append(asConfigured)
                patternItems.append(.separator())
                for (key, name) in ContextMenuController.patternChoices {
                    let pi = NSMenuItem(title: name, action: #selector(addBalloonFromMenu(_:)), keyEquivalent: "")
                    pi.target = self
                    pi.representedObject = [shape.rawValue, color.key, key]
                    patternItems.append(pi)
                }
                item.submenu = NSMenu()
                for p in patternItems { item.submenu?.addItem(p) }
                item.submenu?.autoenablesItems = false
                return item
            })
            return MenuStructure.submenuParent(placementShapeName(shape), submenu: menu(of: colorItems), enabled: true)
        })
        return items
    }

    /// 「新增气球」二级第一项：随机类型随机颜色（需求方2026-09-18第12条，取代原来的父项可点）。
    private func randomBalloonMenuItem() -> NSMenuItem {
        MenuStructure.actionItem(L("随机气球"), enabled: true) { [weak self] in
            guard let self else { return }
            self.enqueue([self.randomBalloonCommand()])
        }
    }

    /// 「新增气球→形状」二级第一项：该类型、随机颜色，图案按该类型配置解析
    /// （需求方2026-09-18菜单变更第1项；第12条起改放二级第一位，取代原来的形状行可点）。
    private func randomColorMenuItem(shape: BalloonShape) -> NSMenuItem {
        MenuStructure.actionItem(L("随机颜色"), enabled: true) { [weak self] in
            guard let self else { return }
            self.enqueue([self.randomColorBalloonCommand(shape: shape)])
        }
    }

    private func updateFrameStatistics() {
        frameCount += 1
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - fpsSampleStart
        guard elapsed >= 1 else { return }
        lock.lock()
        let metrics = trackingMetrics
        let durations = physicsStepDurations
        let count = latestSnapshot?.balloons.count ?? 0
        let l3 = world?.l3ActiveLayers ?? []
        lock.unlock()
        let fps = Int((Double(frameCount) / elapsed).rounded())
        let sorted = durations.sorted()
        let median = sorted.isEmpty ? 0 : sorted[sorted.count / 2] * 1000
        let text = String(format: "%@ · %@ · %d只 · 渲染回调%d fps · 物理中位%.2f ms · 追踪%@ %.0f Hz %.1f ms · %@%@",
                          appVersion, buildRevision,
                          count, fps, median, metrics.effectiveMode.rawValue, metrics.sampleRateHz, metrics.queryDurationMilliseconds,
                          metrics.accessibilityTrusted ? "辅助功能已授权" : "未授权（轮询）", l3.isEmpty ? "" : " · L3")
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        let visibleText = ordinaryCheckpointFailure == nil ? text : "保存受阻 · 状态仅在内存 · 已冻结"
        #else
        let visibleText = text
        #endif
        statusMetricsItem?.title = visibleText
        appMetricsItem?.title = visibleText
        frameCount = 0
        fpsSampleStart = now
    }

    // MARK: Q31实测：追踪线程CPU占用

    private func runTrackingMeasurement(mode: WindowTracker.Mode, seconds: Double) {
        displays.refresh()
        tracker.pointsToMeters = { [displays] rect in displays.toWorld(rect) }
        tracker.displayRegions = { [displays] in displays.regions }
        tracker.screenProbes = { [weak self] in self?.cachedScreenProbes ?? [] }
        var samples = 0
        var lastMetrics: WindowTrackingMetrics?
        tracker.onUpdate = { [weak self] _, metrics in
            guard let self else { return }
            self.lock.lock()
            samples += 1
            lastMetrics = metrics
            self.lock.unlock()
        }
        tracker.start(mode: mode)
        let start = ProcessInfo.processInfo.systemUptime
        var csv = "second,cpuSeconds,samples,effectiveMode,queryMs\n"
        var second = 0
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self else { return }
            second += 1
            self.lock.lock()
            let m = lastMetrics
            let s = samples
            self.lock.unlock()
            csv += "\(second),\(String(format: "%.4f", m?.cpuSeconds ?? 0)),\(s),\(m?.effectiveMode.rawValue ?? "-"),\(String(format: "%.3f", m?.queryDurationMilliseconds ?? 0))\n"
            if ProcessInfo.processInfo.systemUptime - start >= seconds {
                timer.invalidate()
                let cpu = m?.cpuSeconds ?? 0
                let summary = String(format: "mode=%@ effective=%@ trusted=%@ seconds=%.0f samples=%d cpuSeconds=%.3f cpuPercent=%.2f queryMs=%.3f",
                                     mode.rawValue, m?.effectiveMode.rawValue ?? "-", WindowTracker.isAccessibilityTrusted ? "yes" : "no",
                                     seconds, s, cpu, cpu / seconds * 100, m?.queryDurationMilliseconds ?? 0)
                print(summary)
                let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("data/perf")
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
                let file = dir.appendingPathComponent("tracking-\(mode.rawValue)-\(df.string(from: Date())).csv")
                try? (csv + "# " + summary + "\n").write(to: file, atomically: true, encoding: .utf8)
                print("wrote \(file.path)")
                self.tracker.stop()
                exit(0)
            }
        }
    }
}

#if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE && BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
extension AppDelegate {
    struct LifecycleSummary {
        let worldIdentity: ObjectIdentifier?
        let epoch: UUID?
        let snapshot: WorldSnapshot?
        let archive: WorldPersistence.SavedWorld?
        let appliedSettings: AppSettings?
        let startupPhase: String
        let generation: Int
        let startupPending: Bool
        let selectedPending: Bool
        let storageEligible: Bool
        let admissionCanCommit: Bool
        let joined: Bool
        let released: Bool
        let quarantined: Bool
        let pendingCommandCount: Int
        let pendingGasCommands: Int
        let configurationOwnership: (released: Int, deferred: Int, scheduled: Bool)
        let paths: [String]
        let rendererAbsent: Bool
    }
    func lifecycleSummary() -> LifecycleSummary {
        lock.lock(); defer { lock.unlock() }
        return LifecycleSummary(worldIdentity: world.map(ObjectIdentifier.init), epoch: world?.ordinaryWorldEpoch,
            snapshot: latestSnapshot, archive: latestOrdinaryArchive, appliedSettings: ordinarySubmittedSettings,
            startupPhase: String(describing: startupTransfer.phase), generation: startupTransfer.generation,
            startupPending: startupTransfer.hasPending, selectedPending: selectedDryPendingRestore != nil,
            storageEligible: ordinaryStorageEligible, admissionCanCommit: ordinaryRestoreAdmission.canCommit,
            joined: !running && physicsThread == nil && physicsThreadDone == nil, released: worldReleased,
            quarantined: ordinaryCheckpointFailure != nil, pendingCommandCount: pendingCommands.count,
            pendingGasCommands: pendingCommands.filter { if case .setNextGas = $0 { return true }; return false }.count,
            configurationOwnership: startupTransfer.lifecycleConfigurationOwnership,
            paths: lifecyclePaths, rendererAbsent: layers.renderer == nil)
    }
    func lifecycleConfigureStartup() throws {
        precondition(Thread.isMainThread && !presentationEnabled)
        try configureWorldState()
    }
    func lifecycleReleaseStartup(expectedGeneration: Int? = nil) {
        releaseStartupBalloonsIfReady(gotWindowSnapshot: true, expectedGeneration: expectedGeneration)
    }
    func lifecycleStartProducer(observe: @escaping (WorldSnapshot) -> Void) {
        precondition(Thread.isMainThread && !presentationEnabled)
        lock.lock(); lifecyclePublicationObserver = observe; lock.unlock()
        powerState.screenLocked = false
        reevaluatePower()
    }
    func lifecycleFreezeProducer() {
        precondition(Thread.isMainThread && !presentationEnabled)
        powerState.screenLocked = true
        reevaluatePower()
    }
    func lifecycleRequestRelease() -> Bool {
        precondition(Thread.isMainThread && !presentationEnabled)
        manualReleaseRequested = true
        reevaluatePower()
        return lifecycleSummary().released
    }
    func lifecycleResume() {
        precondition(Thread.isMainThread && !presentationEnabled)
        manualReleaseRequested = false
        powerState.screenLocked = false
        reevaluatePower()
    }
    func lifecyclePrepareQuit() -> NSApplication.TerminateReply { prepareApplicationTermination() }
    func lifecycleCompleteQuit() {
        applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification, object: nil))
    }
    func lifecycleScheduleDeferredConfiguration() { scheduleOrdinaryDeferredStartupConfiguration() }
    func lifecycleSubmit(_ commands: [WorldCommand], sourceGeneration: Int) -> StartupCommandTransfer.SubmissionResult {
        enqueue(commands, startupGeneration: nil, sourceGeneration: sourceGeneration)
    }
    func lifecycleInjectPendingCommand() {
        lock.lock(); defer { lock.unlock() }
        pendingCommands.append(.connect(idA: 10000, idB: 10001))
        recordLifecyclePath("INJECTED:pending-command-context")
    }
    func lifecycleCancelStartupGeneration() {
        lock.lock(); defer { lock.unlock() }
        startupTransfer.cancelForWorldReplacement(pendingCommands: &pendingCommands)
        recordLifecyclePath("INJECTED:generation-replacement")
    }
    func lifecycleInjectExpectedContext(_ variant: String) {
        lock.lock(); defer { lock.unlock() }
        guard let p = selectedDryPendingRestore else { preconditionFailure("No staged context") }
        var identity = p.worldIdentity, epoch = p.epoch, publication = p.publication, settings = p.settings
        switch variant {
        case "identity": identity = ObjectIdentifier(settingsStore)
        case "epoch": epoch = UUID()
        case "publication": publication += 1
        case "settings": settings.gravity += 1
        default: preconditionFailure("Unknown explicit context fault")
        }
        selectedDryPendingRestore = SelectedDryPendingRestore(archive: p.archive, settings: settings,
            worldIdentity: identity, epoch: epoch, publication: publication, generation: p.generation)
        recordLifecyclePath("INJECTED:expected-context-" + variant)
    }
    func lifecycleStopAndDetach() {
        stopPhysicsThreadForPowerSaving()
        lock.lock(); lifecyclePublicationObserver = nil; lock.unlock()
        NotificationCenter.default.removeObserver(self)
    }
}
#endif

#if BALLOONSPACE_SVG_FUTURE
// A gated adapter for the same Wizard/model/provider and actual use-candidate callback.
// It creates no window, supplies no synthetic mesh and never rewrites saved references.
extension AppDelegate {
    @MainActor
    private func revisionAuthoringStatus() throws -> [String: IPCValue] {
        var row: [String: IPCValue] = ["busy": .bool(revisionAuthoringBusy), "stage": .string(revisionAuthoringStage),
            "error": revisionAuthoringError.map(IPCValue.string) ?? .null,
            "noWindow": .bool(true), "root": .string(customShapeStorageRoot.path)]
        if let m = revisionAuthoringModel {
            row["id"] = .string(m.id.rawValue)
            row["draftRevision"] = m.expectedRevision.map { .string($0.uuidString) } ?? .null
            row["resultIsCurrent"] = .bool(m.resultIsCurrent)
            row["canUseCandidate"] = .bool(m.canUseCandidate)
            row["providerStatus"] = .string(String(describing: m.authoringStatus))
            row["modelError"] = m.errorMessage.map(IPCValue.string) ?? .null
            row["previewUsesRuntimeBody"] = .bool(m.generatedPreview?.usesRuntimeBody == true)
            if let s = m.generationResult {
                row["candidateRevision"] = .string(s.revision.uuidString)
                row["sourceDraftRevision"] = .string(s.sourceDraftRevision.uuidString)
                row["assetSHA256"] = .string(s.bundle.manifest.assetSHA256)
                row["sourceSHA256"] = .string(s.bundle.manifest.sourceSHA256)
            }
        }
        row["selected"] = .array(try CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).loadSelected().map {
            .object(["id": .string($0.bundle.manifest.id.rawValue), "revision": .string($0.revision.uuidString),
                     "assetSHA256": .string($0.bundle.manifest.assetSHA256), "sourceSHA256": .string($0.bundle.manifest.sourceSHA256)])
        })
        return row
    }
    @MainActor
    private func revisionAuthoringIPC(_ command: String, _ args: [String: IPCValue]) throws -> [String: IPCValue] {
        #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
        let authoringEnabled = LiquidReleaseBootstrap.isHeadless
        #else
        let authoringEnabled = ProcessInfo.processInfo.environment["BALLOON_SVG_REVISION_AUTHORING"] == "1"
        #endif
        guard authoringEnabled,
              CustomShapeAuthoringProvider.availableInProfile else { throw IPCError("Authoring adapter disabled") }
        if command == "authoring.status" { return try revisionAuthoringStatus() }
        guard ["authoring.open", "authoring.edit", "authoring.generate", "authoring.select"].contains(command),
              !revisionAuthoringBusy else { throw IPCError("Unknown or busy authoring action") }
        if command == "authoring.open" {
            guard let value = args["id"]?.stringValue, let id = CustomShapeID(rawValue: value) else { throw IPCError("Exact custom identity required") }
            revisionAuthoringModel?.closeEditorSession()
            let model = CustomShapeDraftWizardModel(store: CustomShapeStore(root: customShapeStorageRoot))
            model.onUseCandidate = { [weak self] snapshot in
                guard let self else { throw IPCError("App unavailable") }
                try self.useCustomShapeCandidate(snapshot)
            }
            model.prepareRestore(id: id); revisionAuthoringModel = model
            revisionAuthoringBusy = true; revisionAuthoringStage = "opening"; revisionAuthoringError = nil
            Task { @MainActor in
                await model.restore(id: id, expectedRevision: nil)
                if model.errorMessage == nil { await model.setAuthoringEnabled(true) }
                self.revisionAuthoringError = model.errorMessage
                self.revisionAuthoringStage = model.canGenerate ? "ready" : "refused"
                self.revisionAuthoringBusy = false
            }
            return ["queued": .bool(true)]
        }
        guard let model = revisionAuthoringModel else { throw IPCError("Open actual draft first") }
        if command == "authoring.edit" {
            guard let old = model.options, let name = args["displayName"]?.stringValue,
                  let length = args["neckLengthMultiplier"]?.doubleValue else { throw IPCError("Name and real neck multiplier required") }
            let options = try CustomShapeImportOptions(neckSelection: old.neckSelection, neckLengthMultiplier: length,
                previewFrame: old.previewFrame, standardNeckConnection: old.standardNeckConnection)
            model.displayName = name; model.options = options
            guard model.canSave else { throw IPCError("No valid draft edit") }
            revisionAuthoringBusy = true; revisionAuthoringStage = "savingDraft"; revisionAuthoringError = nil
            Task { @MainActor in
                let saved = await model.save()
                self.revisionAuthoringError = model.errorMessage
                self.revisionAuthoringStage = saved == nil ? "refused" : "draftSaved"
                self.revisionAuthoringBusy = false
            }
            return ["queued": .bool(true)]
        }
        if command == "authoring.generate" {
            guard model.canGenerate else { throw IPCError("Actual saved draft/provider not ready") }
            revisionAuthoringBusy = true; revisionAuthoringStage = "generating"; revisionAuthoringError = nil
            model.startGeneration()
            Task { @MainActor in
                await model.waitForGeneration()
                self.revisionAuthoringError = model.errorMessage
                self.revisionAuthoringStage = model.resultIsCurrent && model.generatedPreview?.usesRuntimeBody == true ? "generated" : "refused"
                self.revisionAuthoringBusy = false
            }
            return ["queued": .bool(true)]
        }
        guard model.canUseCandidate, let snapshot = model.generationResult else { throw IPCError("No current generated preview") }
        model.useCandidate()
        guard model.errorMessage == nil else { throw IPCError(model.errorMessage!) }
        let selected = try CustomShapeSelectedAssetsStore(root: customShapeStorageRoot).loadSelected()
        guard selected.contains(where: { $0.bundle.manifest.id == snapshot.bundle.manifest.id && $0.revision == snapshot.revision }) else {
            throw IPCError("Actual use-candidate selection was not saved")
        }
        revisionAuthoringStage = "selectedByProductCallback"
        return try revisionAuthoringStatus()
    }
}
#endif
