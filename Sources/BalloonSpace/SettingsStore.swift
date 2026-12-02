import AppKit
import BalloonCore
import ServiceManagement

/// 设置的持久化、校验与广播（架构3.2）。设置每次变更即写盘（架构4.3）。
/// 文件位置：`~/Library/Application Support/BalloonSpace/settings.json`。
/// 写盘用「先写临时文件再原子替换」，避免写到一半崩溃后配置损坏；读到损坏文件时退回默认值并把损坏文件改名保留。
final class SettingsStore {
    static let shared = SettingsStore()

    /// 设置变更通知。`userInfo["previous"]`为变更前的值。
    static let didChange = Notification.Name("BalloonSpaceSettingsDidChange")

    private(set) var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            syncGasRegistry()
            if curvePrecommitted { curvePrecommitted = false } else { save() }
            NotificationCenter.default.post(name: SettingsStore.didChange, object: self,
                                            userInfo: ["previous": oldValue])
        }
    }

    private var curvePrecommitted = false
    private let fileURL: URL
    private let queue = DispatchQueue(label: "dev.kion.balloonspace.settings")
    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    private var stablePrecommitted = false
    var ordinaryUpdateAdmission: ((AppSettings) throws -> Void)?
    #if BALLOONSPACE_SVG_FUTURE
    /// The current owned product commits on its actual world queue; legacy keeps its existing publication path.
    var ownedSettingsCommit: ((AppSettings) throws -> Void)?
    #endif
    #endif

    init(directory: URL? = nil) {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard directory == nil else { NC7StableCheckpoint.failClosed("A daily store cannot redirect its root") }
        fileURL = NC7StableCheckpoint.rootURL.appendingPathComponent("settings.json")
        do { settings = try NC7StableCheckpoint.readSettings() }
        catch { NC7StableCheckpoint.failClosed(error) }
        #else
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent(NC7OrdinaryAppCandidate.applicationSupportName, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("settings.json")
        settings = SettingsStore.load(from: fileURL)
        if NC7OrdinaryAppCandidate.selected || NC7OrdinaryAppCandidate.svgFutureSelected { settings.launchAtLogin = false }
        syncGasRegistry()
        #endif
    }

    /// 自定义气体同步进核心注册表（IF-5）。
    ///
    /// 走这一条而不是只靠`applySettings`命令：右键菜单、菜单栏与设置页都从`GasSpecies`注册表取选项，
    /// 世界还没起来（或这次启动根本没有气球）时它们也得列得出用户自己加的气体。
    /// 核心那边`PhysicsWorld.updateSettings`另有一次同步，两次给的是同一份数据，幂等。
    private func syncGasRegistry() {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do { try NC7StableCheckpoint.registry(); try NC7StableValidation.settings(settings) }
        catch { NC7StableCheckpoint.failClosed(error) }
        #else
        GasSpecies.registerCustomGases(settings.customGases.map { $0.definition })
        #endif
    }

    private static func load(from url: URL) -> AppSettings {
        guard let data = try? Data(contentsOf: url) else { return AppSettings() }
        do {
            return migrate(try JSONDecoder().decode(AppSettings.self, from: data)).clamped()
        } catch {
            // 损坏的配置不静默丢弃：改名保留，方便事后排查
            let backup = url.deletingPathExtension().appendingPathExtension("corrupt.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: url, to: backup)
            NSLog("BalloonSpace: 设置文件无法解析（%@），已保留为%@并回到默认值", String(describing: error), backup.lastPathComponent)
            return AppSettings()
        }
    }

    /// 旧版本配置的迁移。只改结构体里的默认值对已经存过盘的用户不生效，需要在这里显式改写。
    /// 测试入口。
    static func migrateForTests(_ loaded: AppSettings) -> AppSettings { migrate(loaded) }

    private static func migrate(_ loaded: AppSettings) -> AppSettings {
        var s = loaded
        if s.schemaVersion < 2 {
            // 默认气球尺寸整体缩小30%（需求方2026-09-16）：置0让启动时按新公式重新回填
            s.defaultBalloonSizePercent = 0
        }
        if s.schemaVersion < 3 {
            // 预设颜色提高饱和度与明度（需求方2026-09-16）。只替换「还是旧出厂色」的那一份，
            // 用户自己调过的不动。不做这一步的话，装过旧版本的用户永远看不到新颜色
            // （需求方就是先用旧包启动过一次，旧默认色被写进配置，新包读到的仍是旧色）。
            if ColorPreset.matchesLegacyDefaults(s.colors) { s.colors = ColorPreset.defaults }
        }
        if s.schemaVersion < 4 {
            // 渐进阻力的深度口径由0.45收到0.20（决策144）。只替换「还是旧出厂值」的那一份，
            // 用户自己调过的不动。不做这一步的话，已有配置的用户仍然是0.45、看不到改善
            // （颜色那次就是栽在这里，见决策108）。
            if abs(s.surfaceForceMaxDepthFraction - 0.45) < 1e-9 {
                s.surfaceForceMaxDepthFraction = 0.20
            }
        }
        if s.schemaVersion < 5 {
            // 球皮手势默认改为「拉扯光标处的点」（决策152）。**不需要改写任何值**：
            // 老配置里没有这个键，Codable缺字段就回退到新默认，所以已有用户开箱就是新行为——
            // 这正是需求方要的（「新默认」）。反过来把老用户钉在旧行为上才是错的：
            // 需求方自己就有一份存过盘的配置，那样他永远看不到这次改动（决策108踩过同一个坑）。
            // 这一版号只为留档，不做值改写。
        }
        if s.schemaVersion < 6 {
            // 出厂预设由三色扩到七色（决策153）。只在「颜色表还是原样的三色」时替换，
            // 用户增删改过的一律不动。不做这一步的话，已有配置的用户永远看不到新增的四色
            // （决策108、144都栽在同一处）。
            if ColorPreset.matchesThreeColourDefaults(s.colors) { s.colors = ColorPreset.defaults }
        }
        if s.schemaVersion < 7 {
            // 过充恢复由「恢复时间为0表示不恢复」拆成独立开关（决策157）。
            // 老配置里存着0的，语义是「关掉恢复」，迁移成开关关闭并把时长还原成默认值，
            // 否则新界面会显示一个被夹到0.01秒的时长、看起来像坏了。
            if s.overInflationRecoverySeconds <= 0 {
                s.overInflationRecoveryEnabled = false
                s.overInflationRecoverySeconds = AppSettings().overInflationRecoverySeconds
            }
        }
        if s.schemaVersion < 8 {
            // 「默认气球大小」被钉在下限0.1%的配置，放回哨兵值让启动重新回填（决策183）。
            // 上面`schemaVersion < 2`那一步只对还没迁移过的配置有效；2到7之间启动过的用户，
            // 0.1%已经被写进文件，`<2`再也不会跑，非得单独修一次不可。
            // 只认**恰好等于下限**的那一份，与决策108、144、153「只替换还是旧出厂值的那一份」同口径：
            // 用户自己把它调到0.1%的情形罕见，而0.1%在屏幕上只有1.5点宽、本来也用不了。
            if abs(s.defaultBalloonSizePercent - 0.1) < 1e-9 { s.defaultBalloonSizePercent = 0 }
        }
        // 第9版没有可安全迁移的既存值：旧文件中的.pause可能是用户明确选择。
        // 新默认仅用于新配置和缺字段配置；已有选择继续保留。
        s.schemaVersion = AppSettings.currentSchemaVersion
        return s
    }

    private func save() {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        if stablePrecommitted { stablePrecommitted = false; return }
        do { try NC7StableCheckpoint.saveSettings(settings) }
        catch { NC7StableCheckpoint.failClosed(error) }
        #else
        let snapshot = settings
        let url = fileURL
        queue.async {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(snapshot) else { return }
            let tmp = url.appendingPathExtension("tmp")
            do {
                try data.write(to: tmp, options: .atomic)
                _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
            } catch {
                try? data.write(to: url, options: .atomic)
            }
        }
        #endif
    }

    /// 改设置的唯一入口：闭包里改完自动夹范围、写盘并广播。
    func update(_ body: (inout AppSettings) -> Void) {
        do { try updateAdmitted(body) }
        catch { NSLog("NC7 settings rejected: %@", String(describing: error)) }
    }
    /// Result-bearing route for callers that must acknowledge the durable update.
    func updateAdmitted(_ body: (inout AppSettings) -> Void) throws {
        var s = settings; body(&s)
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard s != settings else { return }
        try NC7StableValidation.settings(s)
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        let restoreLoginItem = try updateExplicitLoginItem(from: settings.launchAtLogin, to: s.launchAtLogin)
        #endif
        do {
            #if BALLOONSPACE_SVG_FUTURE
            if let ownedSettingsCommit { try ownedSettingsCommit(s) }
            else {
                try ordinaryUpdateAdmission?(s)
                try NC7StableCheckpoint.saveSettings(s)
            }
            #else
            try ordinaryUpdateAdmission?(s)
            try NC7StableCheckpoint.saveSettings(s)
            #endif
        } catch {
            #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
            do { try restoreLoginItem?() }
            catch { NSLog("BalloonSpace: 登录项恢复失败：%@", String(describing: error)) }
            #endif
            throw error
        }
        stablePrecommitted = true; settings = s
        #else
        if NC7OrdinaryAppCandidate.selected || NC7OrdinaryAppCandidate.svgFutureSelected { s.launchAtLogin = false }
        settings = s.clamped()
        #endif
    }

    /// Durable library-only write. Daily builds retain the owned queue/admission route.
    func commitMaterialCurves(_ library: MaterialCurveLibrary) throws {
        _ = try library.savedData()
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        try updateAdmitted { $0.materialCurves = library }
        #else
        var next = settings
        next.materialCurves = library
        guard next != settings else { return }
        let data = try JSONEncoder().encode(next)
        try queue.sync { try data.write(to: fileURL, options: .atomic) }
        curvePrecommitted = true
        settings = next
        #endif
    }

    /// 恢复全部默认值，复用设置更新的校验、owned提交、写盘与广播。
    func resetToDefaults() {
        do { try resetToDefaultsAdmitted() }
        catch { NSLog("NC7 reset not confirmed; in-memory settings unchanged; disk may already be committed; inspect storage error: %@", String(describing:error)) }
    }
    /// Result-bearing reset using the existing profile-specific update policy.
    /// DAILY/owned commits synchronously; other profiles retain asynchronous saving.
    func resetToDefaultsAdmitted() throws {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        let replacement = NC7StableValidation.defaults()
        #else
        let replacement = AppSettings()
        #endif
        try updateAdmitted { $0 = replacement }
    }

    // MARK: - 换算到物理层

    /// 设置项到`PhysicsSettings`的映射（架构第5节表）。单位一律换成SI。
    var physicsSettings: PhysicsSettings {
        let s = settings
        var p = PhysicsSettings()
        p.ambientPressure = s.ambientPressure
        p.ambientMedium = s.ambientMedium
        p.gravity = s.gravity
        p.softness = s.softness
        p.timeScale = s.timeScalePercent / 100.0
        p.majorChangeTransitionDuration = s.majorChangeTransitionSeconds
        p.singlePuffSmoothingDuration = s.singlePuffSmoothingSeconds
        p.allowOverInflation = s.allowOverInflation
        // 关掉恢复时映射成0（世界那边的口径就是「0表示不恢复」），需求方2026-09-17需求3之三
        p.overInflationRecoverySlider = s.overInflationRecoveryEnabled
            ? SettingsStore.recoverySlider(seconds: s.overInflationRecoverySeconds) : 0
        p.overInflationRecoveryLocation = s.overInflationRecoveryLocation
        p.singleInflateVolume = s.singleInflateVolumeML * 1e-6
        p.singleDeflateVolume = s.singleDeflateVolumeML * 1e-6
        p.inflatePlacement = s.inflatePlacement
        p.deflatePlacement = s.deflatePlacement
        p.skinLeakEnabled = s.skinLeakEnabled
        p.skinLeakRate = s.skinLeakRateML * 1e-6
        p.nozzleLeakEnabled = s.nozzleLeakEnabled
        p.nozzleLeakRate = s.nozzleLeakRateML * 1e-6
        p.autoInflatePlacement = s.autoInflatePlacement
        p.autoInflateRate = s.autoInflateRateML * 1e-6
        p.maxSqueezeSlider = s.maxSqueeze
        p.maxAreaDeficitSlider = s.maxAreaDeficit
        p.maxBalloonSqueezeSlider = s.maxBalloonSqueeze
        p.retreatCoverageThreshold = s.retreatCoverage / 100.0
        p.maxFrameDisplacement = s.maxFrameDisplacementMM * 1e-3
        p.retreatBehindEnabled = s.retreatBehindEnabled
        p.retreatBehindProbability = s.retreatBehindProbability
        p.retreatFrontEnabled = s.retreatFrontEnabled
        p.retreatFrontProbability = s.retreatFrontProbability
        p.maxBalloonCount = s.maxBalloonCount
        p.boundaryMode = s.multiDisplayMode
        p.balloonFrictionSlider = s.balloonFriction
        p.windowFrictionSlider = s.windowFriction
        p.handRotationOptions = HandRotationOptions(allowRotationWhileMoving: s.allowRotationWhileMoving,
                                                    allowSpinWhileGrabbed: s.allowSpinWhileGrabbed)
        p.balloonSleepOptions = BalloonSleepOptions(enabled: s.balloonSleepEnabled,
                                                    stillSeconds: s.balloonSleepAfterSeconds)
        p.reduceSolverIterationsWhenOverloaded = s.reduceSolverIterationsWhenOverloaded
        p.autoTieOnInflate = s.autoTieOnInflate
        p.shapeSizeScale = s.shapeSizeScale
        p.shapeNeckSoftnessDefault = s.shapeNeckSoftnessDefault
        p.globalSizeScale = s.globalSizeScale
        p.latex = s.latex
        // 覆盖表只认内置五种（IF-5）：自定义气体的摩尔质量在`customGases`里，
        // 两边都写会让改过名的旧条目反过来盖住新定义
        let builtInIDs = Set(GasSpecies.builtInDefinitions.map { $0.id })
        p.gasMolarMass = s.gasMolarMassGramsPerMole
            .filter { builtInIDs.contains($0.key) }
            .compactMapValues { $0.isFinite && $0 > 0 ? $0 * 1e-3 : nil }
        p.customGases = s.customGases.map { $0.definition }
        p.surfaceForceNewtons = s.surfaceForceNewtons
        p.surfaceForceBoostMultiplier = s.surfaceForceBoostMultiplier
        p.surfaceForcePatchWidth = s.surfaceForcePatchWidthMM * 1e-3
        p.surfaceForceRampSeconds = s.surfaceForceRampSeconds
        p.surfaceForceMaxDepthFraction = s.surfaceForceMaxDepthFraction
        p.surfaceGestureStyle = s.surfaceGestureStyle
        return p
    }

    /// 「从极限回到标准所需秒数」到内核滑块值的换算（Q40）：滑块100对应0.2 s，线性映射，0秒输入表示不恢复。
    static func recoverySlider(seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        return min(100.0 * 0.2 / seconds, 100)
    }

    /// 反向换算，设置界面回填用。
    static func recoverySeconds(slider: Double) -> Double {
        slider <= 0 ? 0 : 100.0 * 0.2 / slider
    }

    /// 热压力策略（`docs/power-saving-design.md`§4新增待办二，批三把原来写死在`PowerPolicy`里的
    /// 参数换成从这里读——`PowerGovernor`/`ThermalPressureMonitor`因此不需要认识`AppSettings`。
    /// 需求方2026-09-18变更后多一个`thermalThresholdCelsius`（主判据），
    /// `thermalStartLevel`留作读不到温度时的回退档。
    var powerPolicy: PowerPolicy {
        let s = settings
        return PowerPolicy(thermalMitigationEnabled: s.powerSavingThermalEnabled,
                           thermalThresholdCelsius: s.powerSavingThermalThresholdCelsius,
                           thermalStartLevel: s.powerSavingThermalStartLevel.processInfoValue,
                           thermalPersistenceSeconds: s.powerSavingThermalPersistenceSeconds,
                           thermalReleaseHysteresisCelsius: s.thermalReleaseHysteresisCelsius)
    }

    /// 可用颜色（世界与菜单用）。
    var balloonColors: [BalloonColor] { settings.colors.map { $0.balloonColor } }

    /// 启用的气球类型；资产缺失的类型由调用方再过滤一次。
    var enabledShapes: [BalloonShape] { settings.enabledShapes }

    // MARK: - 默认气球大小

    /// 默认气球尺寸占屏幕宽度的百分比。基准是1:8显示比例（12英寸气球在屏幕上1.5英寸），
    /// 再按需求方2026-09-16的意见整体缩小30%（窗口占屏幕面积大时原尺寸太容易被挤住）。
    /// 需要屏幕物理尺寸才能算，因此由`DisplayManager`在首次刷新后回填。
    static let defaultSizeShrink = 0.7

    /// 1:8显示比例对应的百分比（**不含**缩小）。它是「显示比例1:8」这个基准点，
    /// `AppDelegate.applyDisplayScale`拿用户设定的百分比除以它得到相对基准的倍率。
    static func baselineBalloonSizePercent(screenWidthPoints: Double, screenWidthMillimeters: Double) -> Double {
        guard screenWidthPoints > 0, screenWidthMillimeters > 0 else { return 4.0 }
        return min(max(12.0 * 25.4 / 8.0 / screenWidthMillimeters * 100.0, 0.1), 100)
    }

    /// 出厂默认的百分比：基准再乘缩小系数。
    /// **基准与默认值必须分开**：早先两者都乘了0.7，`applyDisplayScale`里一除就抵消，缩小根本没生效。
    static func defaultBalloonSizePercent(screenWidthPoints: Double, screenWidthMillimeters: Double) -> Double {
        let baseline = baselineBalloonSizePercent(screenWidthPoints: screenWidthPoints,
                                                  screenWidthMillimeters: screenWidthMillimeters)
        return min(max(baseline * defaultSizeShrink, 0.1), 100)
    }

    // MARK: - 登录项

    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    private static var usesActualLoginItems: Bool {
        !LiquidReleaseBootstrap.isHeadless && !LiquidReleaseBootstrap.capturesConsumedInput
            && LiquidReleaseBootstrap.storageLocation == "application-support"
            && !CommandLine.arguments.contains("--debug-menu")
            && !CommandLine.arguments.contains("--frame-cadence-diagnostics")
    }

    var loginItemNeedsAttention: Bool {
        Self.usesActualLoginItems && settings.launchAtLogin && SMAppService.mainApp.status != .enabled
    }

    private func updateExplicitLoginItem(from old: Bool, to on: Bool) throws -> (() throws -> Void)? {
        guard old != on, Self.usesActualLoginItems else { return nil }
        let service = SMAppService.mainApp
        let status = service.status
        let registered = status == .enabled || status == .requiresApproval
        guard registered != on else { return nil }
        if on {
            try service.register()
            return { try service.unregister() }
        }
        try service.unregister()
        return { try service.register() }
    }
    #endif

    /// 开机启动（需求4.1.4.1）。用`SMAppService`，失败时把设置改回去并返回错误说明。
    @discardableResult
    func applyLaunchAtLogin(_ on: Bool) -> String? {
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        // Startup and change notifications never replay a stale opt-in.
        return nil
        #else
        if NC7OrdinaryAppCandidate.selected || NC7OrdinaryAppCandidate.svgFutureSelected { return nil }
        let service = SMAppService.mainApp
        do {
            if on {
                if service.status != .enabled { try service.register() }
            } else {
                if service.status == .enabled { try service.unregister() }
            }
            return nil
        } catch {
            update { $0.launchAtLogin = !on }
            return String(describing: error)
        }
        #endif
    }
}
