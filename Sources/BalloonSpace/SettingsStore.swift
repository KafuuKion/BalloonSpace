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
            save()
            NotificationCenter.default.post(name: SettingsStore.didChange, object: self,
                                            userInfo: ["previous": oldValue])
        }
    }

    private let fileURL: URL
    private let queue = DispatchQueue(label: "dev.kion.balloonspace.settings")

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("BalloonSpace", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("settings.json")
        settings = SettingsStore.load(from: fileURL)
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
    private static func migrate(_ loaded: AppSettings) -> AppSettings {
        var s = loaded
        if s.schemaVersion < 2 {
            // 默认气球尺寸整体缩小30%（需求方2026-09-16）：置0让启动时按新公式重新回填
            s.defaultBalloonSizePercent = 0
        }
        s.schemaVersion = AppSettings.currentSchemaVersion
        return s
    }

    private func save() {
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
    }

    /// 改设置的唯一入口：闭包里改完自动夹范围、写盘并广播。
    func update(_ body: (inout AppSettings) -> Void) {
        var s = settings
        body(&s)
        settings = s.clamped()
    }

    /// 恢复全部默认值。
    func resetToDefaults() { settings = AppSettings() }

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
        p.overInflationRecoverySlider = SettingsStore.recoverySlider(seconds: s.overInflationRecoverySeconds)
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
        p.retreatCoverageThreshold = s.retreatCoverage / 100.0
        p.retreatBehindEnabled = s.retreatBehindEnabled
        p.retreatBehindProbability = s.retreatBehindProbability
        p.retreatFrontEnabled = s.retreatFrontEnabled
        p.retreatFrontProbability = s.retreatFrontProbability
        p.maxBalloonCount = s.maxBalloonCount
        p.boundaryMode = s.multiDisplayMode
        p.balloonFrictionSlider = s.balloonFriction
        p.windowFrictionSlider = s.windowFriction
        p.autoTieOnInflate = s.autoTieOnInflate
        p.shapeSizeScale = s.shapeSizeScale
        p.surfaceForceNewtons = s.surfaceForceNewtons
        p.surfaceForceBoostMultiplier = s.surfaceForceBoostMultiplier
        p.surfaceForcePatchWidth = s.surfaceForcePatchWidthMM * 1e-3
        p.surfaceForceRampSeconds = s.surfaceForceRampSeconds
        p.surfaceForceMaxDepthFraction = s.surfaceForceMaxDepthFraction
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

    /// 可用颜色（世界与菜单用）。
    var balloonColors: [BalloonColor] { settings.colors.map { $0.balloonColor } }

    /// 启用的气球类型；资产缺失的类型由调用方再过滤一次。
    var enabledShapes: [BalloonShape] { settings.enabledShapes }

    // MARK: - 默认气球大小

    /// 默认气球尺寸占屏幕宽度的百分比。基准是1:8显示比例（12英寸气球在屏幕上1.5英寸），
    /// 再按需求方2026-09-16的意见整体缩小30%（窗口占屏幕面积大时原尺寸太容易被挤住）。
    /// 需要屏幕物理尺寸才能算，因此由`DisplayManager`在首次刷新后回填。
    static let defaultSizeShrink = 0.7

    static func defaultBalloonSizePercent(screenWidthPoints: Double, screenWidthMillimeters: Double) -> Double {
        guard screenWidthPoints > 0, screenWidthMillimeters > 0 else { return 4.0 * defaultSizeShrink }
        let balloonDiameterMM = 12.0 * 25.4 / 8.0 * defaultSizeShrink
        return min(max(balloonDiameterMM / screenWidthMillimeters * 100.0, 0.1), 100)
    }

    // MARK: - 登录项

    /// 开机启动（需求4.1.4.1）。用`SMAppService`，失败时把设置改回去并返回错误说明。
    @discardableResult
    func applyLaunchAtLogin(_ on: Bool) -> String? {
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
    }
}
