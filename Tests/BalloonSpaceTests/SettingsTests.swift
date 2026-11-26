import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// P5设置层：输入校验、色值解析、到物理参数的映射、持久化。
final class SettingsTests: XCTestCase {
    /// 本机系统语言可能不是中文，命名与界面字串会被本地化；测试固定成中文口径。
    override func setUp() {
        super.setUp()
        Localization.current = .zh
    }

    // MARK: 输入校验（需求4.1.4「全角转半角；小数或异常字符串丢弃并还原」）

    private let englishNumbers = Locale(identifier: "en_US")

    func testIntegerInputAcceptsFullWidthDigits() {
        XCTAssertEqual(SettingsInput.integer("６０", in: 1...1000), 60)
        XCTAssertEqual(SettingsInput.integer(" 120 ", in: 1...1000), 120)
        XCTAssertEqual(SettingsInput.integer("1,200", in: 1...2000, locale: englishNumbers), 1200, "千分位逗号应被忽略")
    }

    func testIntegerInputRejectsInvalid() {
        XCTAssertNil(SettingsInput.integer("60.5", in: 1...1000, locale: englishNumbers), "小数应被丢弃")
        XCTAssertNil(SettingsInput.integer("1,2", in: 1...1000, locale: englishNumbers), "异常千分位应被丢弃")
        XCTAssertNil(SettingsInput.integer("abc", in: 1...1000))
        XCTAssertNil(SettingsInput.integer("", in: 1...1000))
        XCTAssertNil(SettingsInput.integer("0", in: 1...1000), "范围外应被丢弃")
        XCTAssertNil(SettingsInput.integer("1001", in: 1...1000))
    }

    func testNumberInputHandlesFullWidthPunctuation() {
        XCTAssertEqual(SettingsInput.number("１２．５", in: 0...100, locale: englishNumbers) ?? 0, 12.5, accuracy: 1e-9)
        XCTAssertEqual(SettingsInput.number("－3", in: -10...10) ?? 0, -3, accuracy: 1e-9)
        XCTAssertEqual(SettingsInput.number("１２，５", in: 0...100, locale: Locale(identifier: "de_DE")), 12.5)
        XCTAssertNil(SettingsInput.number("12x", in: 0...100))
        XCTAssertNil(SettingsInput.number("1e9", in: 0...100), "超范围应被丢弃")
    }

    // MARK: 色值（需求4.1.4.2）

    func testColorValueParsesHex() throws {
        let rgb = try XCTUnwrap(ColorValueParser.parse("BBDDE3"))
        XCTAssertEqual(rgb.red, 0xBB / 255.0, accuracy: 1e-6)
        XCTAssertEqual(rgb.alpha, 1.0, accuracy: 1e-6)
        let withHash = try XCTUnwrap(ColorValueParser.parse("#bbdde3"))
        XCTAssertEqual(withHash.blue, 0xE3 / 255.0, accuracy: 1e-6)
        // 8位按ARGB
        let argb = try XCTUnwrap(ColorValueParser.parse("#80BBDDE3"))
        XCTAssertEqual(argb.alpha, 128.0 / 255.0, accuracy: 1e-6)
        XCTAssertEqual(argb.red, 0xBB / 255.0, accuracy: 1e-6)
    }

    func testColorValueParsesFunctions() throws {
        let rgb = try XCTUnwrap(ColorValueParser.parse("rgb(187, 221, 227)"))
        XCTAssertEqual(rgb.green, 221.0 / 255.0, accuracy: 1e-6)
        let rgba = try XCTUnwrap(ColorValueParser.parse("rgba(187,221,227,0.5)"))
        XCTAssertEqual(rgba.alpha, 0.5, accuracy: 1e-6)
        let argb = try XCTUnwrap(ColorValueParser.parse("argb(0.25, 187, 221, 227)"))
        XCTAssertEqual(argb.alpha, 0.25, accuracy: 1e-6)
        XCTAssertEqual(argb.blue, 227.0 / 255.0, accuracy: 1e-6)
        XCTAssertNil(ColorValueParser.parse("hsl(1,2,3)"))
    }

    func testColorValueRoundTrip() throws {
        var preset = ColorPreset(name: "测试", red: 0.1, green: 0.5, blue: 0.9, alpha: 0.4)
        let text = ColorValueParser.format(preset)
        let parsed = try XCTUnwrap(ColorValueParser.parse(text))
        XCTAssertEqual(parsed.red, preset.red)
        XCTAssertEqual(parsed.green, preset.green)
        XCTAssertEqual(parsed.blue, preset.blue)
        XCTAssertEqual(parsed.alpha, preset.alpha)
        preset.red = 32.0 / 255.0
        preset.green = 96.0 / 255.0
        preset.blue = 159.0 / 255.0
        preset.alpha = 1
        XCTAssertEqual(ColorValueParser.format(preset), "#20609F", "能精确表示的不透明颜色写6位HEX")
    }

    func testColorValueRoundTripWithDecimalComma() throws {
        let locale = Locale(identifier: "de_DE")
        let parsed = try XCTUnwrap(ColorValueParser.parse("rgba(0,125 0,375 0,625 / 0,9992)", locale: locale))
        XCTAssertEqual([parsed.red, parsed.green, parsed.blue, parsed.alpha], [0.125, 0.375, 0.625, 0.9992])

        let preset = ColorPreset(name: "测试", red: parsed.red, green: parsed.green,
                                 blue: parsed.blue, alpha: parsed.alpha)
        let echoed = ColorValueParser.format(preset)
        let readBack = try XCTUnwrap(ColorValueParser.parse(echoed, locale: locale))
        XCTAssertEqual([readBack.red, readBack.green, readBack.blue, readBack.alpha],
                       [parsed.red, parsed.green, parsed.blue, parsed.alpha])
    }

    func testColorNaming() {
        XCTAssertEqual(ColorNaming.name(hue: 200.0 / 360.0, brightness: 0.9), "浅蓝色")
        XCTAssertEqual(ColorNaming.name(hue: 100.0 / 360.0, brightness: 0.2), "深绿色")
    }

    // MARK: 夹范围与前后方退避的联动

    func testClampingAndRetreatCoupling() {
        var s = AppSettings()
        s.maxRenderFPS = 5000
        s.physicsHz = 0
        s.maxBalloonCount = 999
        s.softness = -20
        s.retreatBehindEnabled = true
        s.retreatFrontEnabled = true
        s.retreatBehindProbability = 70
        s.retreatFrontProbability = 3
        let c = s.clamped()
        XCTAssertEqual(c.maxRenderFPS, 1000)
        XCTAssertEqual(c.physicsHz, 1)
        XCTAssertEqual(c.maxBalloonCount, 200)
        XCTAssertEqual(c.softness, 0)
        XCTAssertEqual(c.retreatFrontProbability, 30, "两者都启用时前方 = 100 - 后方（需求4.1.4.3）")
    }

    /// 多显示器默认只用主屏（需求方2026-09-16追加），其余显示器要在设置里显式启用。
    func testMainDisplayOnlyIsDefault() {
        XCTAssertTrue(AppSettings().mainDisplayOnly)
        let manager = DisplayManager()
        manager.mainOnly = true
        manager.refresh()
        XCTAssertLessThanOrEqual(manager.displays.count, 1, "只用主屏时最多一个显示器参与")
        manager.mainOnly = false
        manager.mode = .hard
        manager.refresh()
        XCTAssertEqual(manager.displays.count, NSScreen.screens.count, "关掉之后全部显示器参与")
    }

    func testEmptyListsFallBackToDefaults() {
        var s = AppSettings()
        s.colors = []
        s.enabledShapes = []
        let c = s.clamped()
        XCTAssertEqual(c.colors.count, ColorPreset.defaults.count)
        XCTAssertEqual(c.enabledShapes.count, BalloonShape.allCases.count)
    }

    // MARK: 到物理参数的映射（架构第5节表）

    func testPhysicsMapping() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: dir)
        store.update {
            $0.ambientPressure = 90_000
            $0.gravity = -9.8
            $0.softness = 70
            $0.timeScalePercent = 250
            $0.singleInflateVolumeML = 500
            $0.autoInflateRateML = 300
            $0.surfaceForcePatchWidthMM = 80
            $0.overInflationRecoverySeconds = 60
            $0.maxBalloonCount = 42
            $0.multiDisplayMode = .connected
        }
        let p = store.physicsSettings
        XCTAssertEqual(p.ambientPressure, 90_000)
        XCTAssertEqual(p.gravity, -9.8)
        XCTAssertEqual(p.softness, 70)
        XCTAssertEqual(p.timeScale, 2.5, accuracy: 1e-9)
        XCTAssertEqual(p.singleInflateVolume, 500e-6, accuracy: 1e-12)
        XCTAssertEqual(p.autoInflateRate, 300e-6, accuracy: 1e-12)
        XCTAssertEqual(p.surfaceForcePatchWidth, 0.08, accuracy: 1e-12)
        XCTAssertEqual(p.maxBalloonCount, 42)
        XCTAssertEqual(p.boundaryMode, .connected)
        // Q40：秒数输入到滑块值，100对应0.2 s
        XCTAssertEqual(p.overInflationRecoverySlider, 100 * 0.2 / 60, accuracy: 1e-9)
        XCTAssertEqual(SettingsStore.recoverySlider(seconds: 0), 0, "0秒表示不恢复")
        XCTAssertEqual(SettingsStore.recoverySeconds(slider: 100), 0.2, accuracy: 1e-9)
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: 持久化

    func testSettingsSurviveReload() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: dir)
        store.update {
            $0.softness = 33
            $0.colors = [ColorPreset(name: "自定", red: 1, green: 0, blue: 0, alpha: 0.5, material: .metal)]
            $0.hotkeys["addRandomBalloon"] = HotkeyBinding(keyCode: 45, modifiers: 1_048_576)
        }
        // 写盘是异步的，等落地
        let deadline = Date().addingTimeInterval(5)
        let file = dir.appendingPathComponent("settings.json")
        while !FileManager.default.fileExists(atPath: file.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let reloaded = SettingsStore(directory: dir)
        XCTAssertEqual(reloaded.settings.softness, 33)
        XCTAssertEqual(reloaded.settings.colors.first?.name, "自定")
        XCTAssertEqual(reloaded.settings.colors.first?.material, .metal)
        XCTAssertEqual(reloaded.settings.hotkeys["addRandomBalloon"]?.keyCode, 45)
        try? FileManager.default.removeItem(at: dir)
    }

    func testQ62RotationChoicesDefaultAndPersistIndependently() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"schemaVersion":9,"softness":42}"#.utf8))
        XCTAssertTrue(old.allowRotationWhileMoving)
        XCTAssertTrue(old.allowSpinWhileGrabbed)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir)
        store.update {
            $0.allowRotationWhileMoving = false
            $0.allowSpinWhileGrabbed = true
        }
        let file = dir.appendingPathComponent("settings.json")
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: file.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let stored = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: file))
        XCTAssertFalse(stored.allowRotationWhileMoving)
        XCTAssertTrue(stored.allowSpinWhileGrabbed)
        let reloaded = SettingsStore(directory: dir)
        XCTAssertFalse(reloaded.settings.allowRotationWhileMoving)
        XCTAssertTrue(reloaded.settings.allowSpinWhileGrabbed)
        let mapped = reloaded.physicsSettings.effectiveHandRotationOptions
        XCTAssertFalse(mapped.allowRotationWhileMoving)
        XCTAssertTrue(mapped.allowSpinWhileGrabbed)

        // Old WorldCommand.applySettings payloads have no handRotationOptions key. Optional storage keeps decoding
        // compatible, while the effective default remains the Q62 "both allowed" choice.
        let legacyPayload = try JSONEncoder().encode(PhysicsSettings())
        let legacyObject = try XCTUnwrap(JSONSerialization.jsonObject(with: legacyPayload) as? [String: Any])
        XCTAssertNil(legacyObject["handRotationOptions"])
        let legacyPhysics = try JSONDecoder().decode(PhysicsSettings.self, from: legacyPayload)
        XCTAssertTrue(legacyPhysics.effectiveHandRotationOptions.allowRotationWhileMoving)
        XCTAssertTrue(legacyPhysics.effectiveHandRotationOptions.allowSpinWhileGrabbed)
    }

    func testQ65PreferencesPersistAndLegacyPhysicsPayloadDecodes() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"schemaVersion":9}"#.utf8))
        XCTAssertTrue(old.balloonSleepEnabled)
        XCTAssertEqual(old.balloonSleepAfterSeconds, 3)
        XCTAssertFalse(old.reduceSolverIterationsWhenOverloaded)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir)
        store.update {
            $0.balloonSleepEnabled = false
            $0.balloonSleepAfterSeconds = 12.5
            $0.reduceSolverIterationsWhenOverloaded = true
        }
        let file = dir.appendingPathComponent("settings.json")
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: file.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let saved = try JSONDecoder().decode(AppSettings.self, from: Data(contentsOf: file))
        XCTAssertFalse(saved.balloonSleepEnabled)
        XCTAssertEqual(saved.balloonSleepAfterSeconds, 12.5)
        XCTAssertTrue(saved.reduceSolverIterationsWhenOverloaded)
        let mapped = SettingsStore(directory: dir).physicsSettings
        XCTAssertFalse(mapped.effectiveBalloonSleepOptions.enabled)
        XCTAssertEqual(mapped.effectiveBalloonSleepOptions.stillSeconds, 12.5)
        XCTAssertTrue(mapped.effectiveReduceSolverIterationsWhenOverloaded)

        let legacy = try JSONDecoder().decode(PhysicsSettings.self, from: JSONEncoder().encode(PhysicsSettings()))
        XCTAssertTrue(legacy.effectiveBalloonSleepOptions.enabled)
        XCTAssertEqual(legacy.effectiveBalloonSleepOptions.stillSeconds, 3)
        XCTAssertFalse(legacy.effectiveReduceSolverIterationsWhenOverloaded)
        XCTAssertEqual(try JSONDecoder().decode(WorldCommand.self, from: JSONEncoder().encode(WorldCommand.setOverloaded(true))),
                       .setOverloaded(true))
        var invalid = AppSettings()
        invalid.balloonSleepAfterSeconds = 70
        XCTAssertEqual(invalid.clamped().balloonSleepAfterSeconds, 60)
        invalid.balloonSleepAfterSeconds = .nan
        XCTAssertEqual(invalid.clamped().balloonSleepAfterSeconds, 3)
    }

    func testLiquidSurfaceVisibilityDefaultsOnAndSurvivesReload() throws {
        XCTAssertTrue(AppSettings().liquidSurfaceVisible)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: dir)
        store.update { $0.liquidSurfaceVisible = false }
        let file = dir.appendingPathComponent("settings.json")
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: file.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertFalse(SettingsStore(directory: dir).settings.liquidSurfaceVisible)
        try? FileManager.default.removeItem(at: dir)
    }

    /// 旧配置的迁移（需求方2026-09-16改默认尺寸时踩到）：只改结构体默认值对已存盘的用户不生效。
    func testOldSettingsAreMigrated() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // 首发时存下的配置：没有schemaVersion，且默认尺寸是旧公式的值
        let old = #"{"defaultBalloonSizePercent": 12.657807308970098, "softness": 33}"#
        try Data(old.utf8).write(to: dir.appendingPathComponent("settings.json"))
        let store = SettingsStore(directory: dir)
        XCTAssertEqual(store.settings.schemaVersion, AppSettings.currentSchemaVersion)
        // 决策183：这里原来断言的是0.1，还在注释里把「clamped的下限是0.1」当成正常行为写下来——
        // 那正是0.10.0「一只气球都看不到」的真因。哨兵值0必须原样活到启动回填那一步。
        XCTAssertEqual(store.settings.defaultBalloonSizePercent, 0, accuracy: 1e-12,
                       "旧尺寸应被清零并**保持**为0，交给启动时按新公式回填；被clamped抬到0.1就再也不会回填了")
        XCTAssertEqual(store.settings.softness, 33, "其余字段不动")
        try? FileManager.default.removeItem(at: dir)
    }

    func testDecodingToleratesMissingFields() throws {
        let json = Data(#"{"softness": 12}"#.utf8)
        let s = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(s.softness, 12)
        XCTAssertEqual(s.maxRenderFPS, 60, "缺字段回退默认值")
        XCTAssertEqual(s.colors.count, ColorPreset.defaults.count)
    }

    /// 默认尺寸：1:8显示比例再按需求方2026-09-16的意见整体缩小30%。
    /// **基准与默认值必须分开**：早先两者都乘了0.7，`applyDisplayScale`里一除就抵消，缩小根本没生效。
    func testDefaultBalloonSizePercent() {
        let baseline = SettingsStore.baselineBalloonSizePercent(screenWidthPoints: 1512, screenWidthMillimeters: 301)
        XCTAssertEqual(baseline, 12.0 * 25.4 / 8.0 / 301 * 100, accuracy: 1e-6, "基准不含缩小")
        let percent = SettingsStore.defaultBalloonSizePercent(screenWidthPoints: 1512, screenWidthMillimeters: 301)
        XCTAssertEqual(percent, baseline * SettingsStore.defaultSizeShrink, accuracy: 1e-9)
        XCTAssertEqual(percent / baseline, 0.7, accuracy: 1e-9, "出厂值相对基准应当正好是0.7，缩小才会真的生效")
    }

    /// 颜色迁移（需求方2026-09-16）：装过旧版本的用户配置里存着旧出厂色，只改结构体默认值对他们不生效。
    func testLegacyColorsAreMigrated() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var legacy = AppSettings()
        legacy.schemaVersion = 2
        legacy.colors = ColorPreset.legacyDefaults.enumerated().map {
            ColorPreset(name: "旧\($0.offset)", red: $0.element.0, green: $0.element.1, blue: $0.element.2)
        }
        try JSONEncoder().encode(legacy).write(to: dir.appendingPathComponent("settings.json"))
        let store = SettingsStore(directory: dir)
        XCTAssertEqual(store.settings.schemaVersion, AppSettings.currentSchemaVersion)
        XCTAssertEqual(store.settings.colors.map { $0.name }, ColorPreset.defaults.map { $0.name },
                       "还是旧出厂色的应当被换成新出厂色")
        try? FileManager.default.removeItem(at: dir)
    }

    /// 用户自己调过的颜色不能被迁移覆盖。
    func testCustomColorsSurviveMigration() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var custom = AppSettings()
        custom.schemaVersion = 2
        custom.colors = [ColorPreset(name: "我的颜色", red: 0.2, green: 0.4, blue: 0.6)]
        try JSONEncoder().encode(custom).write(to: dir.appendingPathComponent("settings.json"))
        let store = SettingsStore(directory: dir)
        XCTAssertEqual(store.settings.colors.map { $0.name }, ["我的颜色"], "自定义颜色不该被覆盖")
        try? FileManager.default.removeItem(at: dir)
    }

    /// 配置版本4：渐进阻力深度口径由0.45收到0.20（决策144），只替换还是旧出厂值的那一份。
    func testSchema4MigratesDepthFraction() throws {
        var old = AppSettings()
        old.schemaVersion = 3
        old.surfaceForceMaxDepthFraction = 0.45
        let migrated = SettingsStore.migrateForTests(old)
        XCTAssertEqual(migrated.surfaceForceMaxDepthFraction, 0.20, accuracy: 1e-9)
        XCTAssertEqual(migrated.schemaVersion, AppSettings.currentSchemaVersion)
    }

    /// 用户自己调过的值不该被迁移覆盖。
    func testSchema4KeepsUserTunedDepthFraction() throws {
        var old = AppSettings()
        old.schemaVersion = 3
        old.surfaceForceMaxDepthFraction = 0.6
        let migrated = SettingsStore.migrateForTests(old)
        XCTAssertEqual(migrated.surfaceForceMaxDepthFraction, 0.6, accuracy: 1e-9)
    }

    /// 配置版本5：球皮手势默认改为「拉扯光标处的点」（决策152）。
    /// 老配置里没有这个键，解码就回退到新默认，所以已有用户开箱即是新行为——
    /// 这正是需求方要的「新默认」。反过来把老用户钉在旧行为上才是错的（决策108踩过同一个坑）。
    func testSchema5GivesEveryoneTheNewGestureDefault() throws {
        let json = Data(#"{"schemaVersion":4,"surfaceForceNewtons":5.0}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(decoded.surfaceGestureStyle, .cursorPull, "缺字段应当回退到新默认")
        let migrated = SettingsStore.migrateForTests(decoded)
        XCTAssertEqual(migrated.surfaceGestureStyle, .cursorPull, "迁移不该把老用户钉回旧行为")
        XCTAssertEqual(migrated.schemaVersion, AppSettings.currentSchemaVersion)
    }

    /// 配置版本6：出厂预设由三色扩到七色（决策153），只在颜色表还是原样三色时替换。
    func testSchema6ExtendsTheFactoryPalette() throws {
        var old = AppSettings()
        old.schemaVersion = 5
        old.colors = Array(ColorPreset.defaults.prefix(3))
        let migrated = SettingsStore.migrateForTests(old)
        XCTAssertEqual(migrated.colors.count, 7)
        XCTAssertEqual(migrated.colors.map { $0.name }.suffix(4), ["蓝色", "紫色", "红色", "青绿"])
    }

    /// 用户增删改过颜色表就不动它。
    func testSchema6KeepsAUserEditedPalette() throws {
        var old = AppSettings()
        old.schemaVersion = 5
        old.colors = [ColorPreset(name: "我的颜色", red: 0.1, green: 0.2, blue: 0.3)]
        let migrated = SettingsStore.migrateForTests(old)
        XCTAssertEqual(migrated.colors.map { $0.name }, ["我的颜色"])
    }

    /// 决策153：自动命名的颜色改完色值就重算名字，用户自己命名过的不动。
    func testAutomaticColourNameFollowsTheValue() {
        var auto = ColorPreset(name: "浅蓝色", red: 0.44, green: 0.62, blue: 0.98, nameIsCustom: false)
        auto.red = 0.98; auto.green = 0.44; auto.blue = 0.44
        auto.refreshNameIfAutomatic()
        XCTAssertEqual(auto.name, "浅红色", "自动命名应当跟着色值走")

        var named = ColorPreset(name: "我的蓝", red: 0.44, green: 0.62, blue: 0.98)
        named.red = 0.98; named.green = 0.44; named.blue = 0.44
        named.refreshNameIfAutomatic()
        XCTAssertEqual(named.name, "我的蓝", "用户命名过的不该被覆盖")
    }

    /// 老配置里没有`nameIsCustom`，不能因此整份解不出来（那会把用户的颜色配置全丢掉）。
    func testColorPresetDecodesWithoutTheCustomNameFlag() throws {
        let json = Data(#"{"name":"旧色","red":0.1,"green":0.2,"blue":0.3}"#.utf8)
        let decoded = try JSONDecoder().decode(ColorPreset.self, from: json)
        XCTAssertEqual(decoded.name, "旧色")
        XCTAssertEqual(decoded.alpha, 1.0, accuracy: 1e-9)
        XCTAssertTrue(decoded.nameIsCustom, "老配置里的名称一律当作用户命名")
    }

    /// 决策157之三：过充恢复由「时间为0表示不恢复」拆成独立开关，老配置里的0要迁移成「开关关闭」。
    func testSchema7SplitsOverInflationRecoveryToggle() throws {
        var old = AppSettings()
        old.schemaVersion = 6
        old.overInflationRecoverySeconds = 0
        let migrated = SettingsStore.migrateForTests(old)
        XCTAssertFalse(migrated.overInflationRecoveryEnabled, "存着0的老配置语义是「关掉恢复」")
        XCTAssertEqual(migrated.overInflationRecoverySeconds, AppSettings().overInflationRecoverySeconds,
                       accuracy: 1e-9, "时长要还原成默认值，不能留着被夹到0.01的数")
    }

    /// 设过非零恢复时间的用户不受影响。
    func testSchema7KeepsANonZeroRecoveryTime() throws {
        var old = AppSettings()
        old.schemaVersion = 6
        old.overInflationRecoverySeconds = 120
        let migrated = SettingsStore.migrateForTests(old)
        XCTAssertTrue(migrated.overInflationRecoveryEnabled)
        XCTAssertEqual(migrated.overInflationRecoverySeconds, 120, accuracy: 1e-9)
    }

    /// 决策157之一：`WindowObstacleFilter`加了`dock`字段，老配置缺这个键时**不能**整份解不出来，
    /// 否则用户自己调过的过滤开关会被`try?`悄悄换成全套默认（`ColorPreset`踩过同一个坑）。
    func testObstacleFilterDecodesWithoutTheDockKey() throws {
        let json = Data(#"{"normalWindows":false,"floatingWindows":false,"desktopWidgets":true,"fullScreenWindows":true,"systemUI":true}"#.utf8)
        let decoded = try JSONDecoder().decode(WindowObstacleFilter.self, from: json)
        XCTAssertFalse(decoded.normalWindows, "用户调过的值要保住")
        XCTAssertTrue(decoded.desktopWidgets)
        XCTAssertTrue(decoded.dock, "缺这个键时按新默认（开），需求方要的就是Dock能与气球交互")
    }

    /// 决策157之二：全局尺寸倍率乘在逐形状倍率之上，合成后仍夹在0.25到4。
    func testGlobalSizeScaleMultipliesPerShape() {
        var p = PhysicsSettings()
        p.shapeSizeScale = ["round": 2.0]
        p.globalSizeScale = 1.5
        XCTAssertEqual(p.sizeScale(for: "round"), 3.0, accuracy: 1e-9)
        XCTAssertEqual(p.sizeScale(for: "heart"), 1.5, accuracy: 1e-9, "没有逐形状倍率时就是全局倍率")
        p.globalSizeScale = 4.0
        XCTAssertEqual(p.sizeScale(for: "round"), 4.0, accuracy: 1e-9, "两个都拉满也要夹回4倍")
    }

    /// 明确选了旧行为的用户，迁移不能把他改回去。
    func testSchema5KeepsAnExplicitLegacyChoice() throws {
        var old = AppSettings()
        old.schemaVersion = 4
        old.surfaceGestureStyle = .normalPress
        let migrated = SettingsStore.migrateForTests(old)
        XCTAssertEqual(migrated.surfaceGestureStyle, .normalPress)
    }

    // MARK: 图案叠加系统的配置数据结构（需求1下半，图案批次4）

    /// 与`ColorPreset`／`PatternImage`同款坑（方案§5.2第1条）：合成的`Codable`要求每个键都在，
    /// 属性默认值救不了解码；不写容缺`init(from:)`的话，下次加一个字段就会让老配置里的
    /// `shapeOverlays`整份解不出来。
    func testOverlaySlotDecodesWithMissingKeys() throws {
        let id = UUID()
        let json = Data(#"{"imageID":"\#(id.uuidString)"}"#.utf8)
        let slot = try JSONDecoder().decode(OverlaySlot.self, from: json)
        XCTAssertEqual(slot.imageID, id)
        XCTAssertEqual(slot.name, "图案")
        XCTAssertEqual(slot.anchorU, 0.5, accuracy: 1e-9)
        XCTAssertEqual(slot.anchorV, 0.5, accuracy: 1e-9)
        XCTAssertEqual(slot.boundaryDistance, 1, accuracy: 1e-9, "默认在重心处，k=1")
        XCTAssertEqual(slot.halfWidth, 0.12, accuracy: 1e-9)
        XCTAssertEqual(slot.tintMode, .original)
        XCTAssertEqual(slot.tint, .fixed(OverlayRGBA.white))
        XCTAssertTrue(slot.enabled)
        // 完全空的对象也不该抛（`imageID`缺失时给一个随机UUID兜底，不崩但也不会误指到别的图）
        XCTAssertNoThrow(try JSONDecoder().decode(OverlaySlot.self, from: Data("{}".utf8)))
    }

    /// 去掉整个`shapeOverlays`键时其余设置不受影响——决策153那个坑在`AppSettings`这一层的版本。
    func testShapeOverlayConfigDecodesWithMissingKeys() throws {
        let config = try JSONDecoder().decode(ShapeOverlayConfig.self, from: Data("{}".utf8))
        XCTAssertFalse(config.enabled)
        XCTAssertEqual(config.slots, [])
        XCTAssertEqual(config.selection, .all)
    }

    /// 手写的扁平`Codable`（方案§5.2第4条）：`balloonctl settings`查询与人工改配置要能看懂这个格式，
    /// 不是合成实现那种嵌套单键对象。
    func testOverlaySelectionIsFlatJSONAndFallsBackToAll() throws {
        let subset = OverlaySelection.randomSubset(lower: 1, upper: 3)
        let data = try JSONEncoder().encode(subset)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(text.contains(#""mode":"randomSubset""#), text)
        XCTAssertTrue(text.contains(#""lower":1"#), text)
        let back = try JSONDecoder().decode(OverlaySelection.self, from: data)
        XCTAssertEqual(back, subset)

        XCTAssertEqual(try JSONDecoder().decode(OverlaySelection.self, from: Data(#"{"mode":"randomOne"}"#.utf8)),
                      .randomOne)
        let fixedIDs = [UUID(), UUID()]
        let fixedData = try JSONEncoder().encode(OverlaySelection.fixed(fixedIDs))
        XCTAssertEqual(try JSONDecoder().decode(OverlaySelection.self, from: fixedData), .fixed(fixedIDs))
        // 不认识的mode（未来版本新增、或手改坏了）退回`.all`，不抛
        XCTAssertEqual(try JSONDecoder().decode(OverlaySelection.self, from: Data(#"{"mode":"future"}"#.utf8)), .all)
        XCTAssertEqual(try JSONDecoder().decode(OverlaySelection.self, from: Data("{}".utf8)), .all)
    }

    /// 同上，`OverlayTintSource`／`OverlayTintCandidate`：扁平格式、容缺回退。
    func testOverlayTintSourceIsFlatJSONAndFallsBackToFixed() throws {
        let list = OverlayTintSource.randomList([
            .literal(OverlayRGBA(red: 0.1, green: 0.2, blue: 0.3)),
            .preset("暖黄")
        ])
        let data = try JSONEncoder().encode(list)
        let back = try JSONDecoder().decode(OverlayTintSource.self, from: data)
        XCTAssertEqual(back, list)

        let follow = OverlayTintSource.followBalloon(lighten: 0.4)
        let followData = try JSONEncoder().encode(follow)
        XCTAssertEqual(try JSONDecoder().decode(OverlayTintSource.self, from: followData), follow)

        // 不认识的kind、或完全空的对象，都退回固定白色，不抛
        XCTAssertEqual(try JSONDecoder().decode(OverlayTintSource.self, from: Data("{}".utf8)),
                      .fixed(.white))

        // 候选项：预设名称（跟着`ColorPreset`改）与写死的色值
        let presetData = try JSONEncoder().encode(OverlayTintCandidate.preset("暖黄"))
        let presetText = try XCTUnwrap(String(data: presetData, encoding: .utf8))
        XCTAssertTrue(presetText.contains(#""kind":"preset""#), presetText)
        XCTAssertEqual(try JSONDecoder().decode(OverlayTintCandidate.self, from: presetData),
                      .preset("暖黄"))
    }

    /// 批次1遗留的接入缺口：批次4把`patternImages`挂上`AppSettings`。去掉这个键（老配置，
    /// 或者是批次4之前存的文件）时，其余设置一切照常——这是决策153那个坑的又一处钉子。
    func testAppSettingsDecodesWithoutPatternFields() throws {
        let json = Data(#"{"schemaVersion":8,"softness":77}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(decoded.softness, 77, accuracy: 1e-9)
        XCTAssertEqual(decoded.patternImages, [])
        XCTAssertTrue(decoded.shapeOverlays.isEmpty)
    }

    /// 图案批次4的核心配置整体过一遍JSON往返：图像库与逐类型叠加位都要能原样收回来。
    func testAppSettingsShapeOverlaysRoundTripThroughJSON() throws {
        let image = PatternImage(name: "兔子", pixelWidth: 256, pixelHeight: 256, sha256: "abc",
                                 isMonochrome: true, hasAlpha: true)
        var settings = AppSettings()
        settings.patternImages = [image]
        settings.shapeOverlays = [
            BalloonShape.round.rawValue: ShapeOverlayConfig(enabled: true, slots: [
                OverlaySlot(name: "胸前", imageID: image.id, tint: .randomList([
                    .preset("暖黄"), .literal(OverlayRGBA(red: 1, green: 1, blue: 1))
                ]))
            ], selection: .randomSubset(lower: 1, upper: 1))
        ]
        let data = try JSONEncoder().encode(settings)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(back.patternImages, settings.patternImages)
        XCTAssertEqual(back.shapeOverlays, settings.shapeOverlays)
    }

    // MARK: 节能设置（决策184排期批三，`docs/power-saving-design.md`§5/§6）

    /// 老配置（批三之前存的，没有任何节能字段）解出来应当拿到"逐位不变"的默认值：
    /// 总开关与六个子开关默认true（批一二行为不变），节能模式三个触发默认false，
    /// 热压力默认关，三项降级默认关——与决策188/192的"全部默认开启/默认关"定案一致。
    /// **schemaVersion不升**：不需要迁移，缺字段回退到默认值即可。
    func testPowerSavingFieldsDecodeWithDefaultsWhenMissing() throws {
        let json = Data(#"{"schemaVersion":8,"softness":42}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(decoded.schemaVersion, 8, "本批不升schemaVersion")
        XCTAssertTrue(decoded.idlePowerSavingEnabled)
        XCTAssertTrue(decoded.powerSavingNoBalloonsEnabled)
        XCTAssertTrue(decoded.powerSavingScreenLockEnabled)
        XCTAssertTrue(decoded.powerSavingFullscreenEnabled)
        XCTAssertTrue(decoded.powerSavingQuietMotionEnabled)
        XCTAssertTrue(decoded.powerSavingSpaceHiddenEnabled)
        XCTAssertFalse(decoded.powerSavingThermalEnabled)
        // 需求方2026-09-18变更新增的字段：老配置里当然没有，缺了要退回默认85而不是0
        // （0落在`clamped()`的下限之下，真解成0又忘了夹，等于"室温就一直在降速"）。
        XCTAssertEqual(decoded.powerSavingThermalThresholdCelsius, 85, accuracy: 1e-9,
                       "缺`powerSavingThermalThresholdCelsius`时应退回默认85")
        XCTAssertEqual(decoded.powerSavingThermalStartLevel, .serious)
        XCTAssertEqual(decoded.powerSavingThermalPersistenceSeconds, 30, accuracy: 1e-9)
        XCTAssertEqual(decoded.quietMotionPersistenceSeconds, 2.0, accuracy: 1e-9)
        XCTAssertFalse(decoded.energySavingModeManualEnabled)
        XCTAssertFalse(decoded.energySavingModeOnBatteryEnabled)
        XCTAssertFalse(decoded.energySavingModeLowPowerEnabled)
        XCTAssertEqual(decoded.energySavingBehavior, .reduced)
        XCTAssertEqual(decoded.energySavingReducedRenderFPS, 15)
        XCTAssertEqual(decoded.energySavingReducedPhysicsHz, 20)
        XCTAssertEqual(decoded.energySavingReducedCaptureHz, 10)
        XCTAssertFalse(decoded.energySavingReducedDisableLighting)
        XCTAssertFalse(decoded.energySavingReducedLowerSubdivision)
        XCTAssertFalse(decoded.energySavingReducedFixedSweep)
    }

    /// 全部节能字段过一遍JSON往返，确认没有漏挂任何键（合成`Codable`的通病：漏一个键，
    /// 那个字段解出来会退回默认值而不是报错，容易悄悄丢用户设置）。
    func testPowerSavingFieldsRoundTripThroughJSON() throws {
        var s = AppSettings()
        s.idlePowerSavingEnabled = false
        s.powerSavingNoBalloonsEnabled = false
        s.powerSavingScreenLockEnabled = false
        s.powerSavingFullscreenEnabled = false
        s.powerSavingQuietMotionEnabled = false
        s.powerSavingSpaceHiddenEnabled = false
        s.powerSavingThermalEnabled = true
        s.powerSavingThermalThresholdCelsius = 92.5
        s.powerSavingThermalStartLevel = .critical
        s.powerSavingThermalPersistenceSeconds = 45
        s.quietMotionPersistenceSeconds = 3.5
        s.energySavingModeManualEnabled = true
        s.energySavingModeOnBatteryEnabled = true
        s.energySavingModeLowPowerEnabled = true
        s.energySavingBehavior = .release
        s.energySavingReducedRenderFPS = 24
        s.energySavingReducedPhysicsHz = 30
        s.energySavingReducedCaptureHz = 12
        s.energySavingReducedDisableLighting = true
        s.energySavingReducedLowerSubdivision = true
        s.energySavingReducedFixedSweep = true
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(back, s.clamped())
        // 上面的整体相等已经覆盖了，这里再单点一次：温度阈值是2026-09-18新加的键，
        // 合成`Codable`漏键时它会静默退回85而不是报错，单独断言让失败信息直接指到这个字段。
        XCTAssertEqual(back.powerSavingThermalThresholdCelsius, 92.5, accuracy: 1e-9)
    }

    /// `clamped()`夹范围：持续时间不能为负，Hz落在1到1000，温度阈值落在40到110。
    func testPowerSavingFieldsAreClamped() {
        var s = AppSettings()
        s.powerSavingThermalPersistenceSeconds = -5
        s.quietMotionPersistenceSeconds = 0
        s.energySavingReducedRenderFPS = 0
        s.energySavingReducedPhysicsHz = 5000
        let c = s.clamped()
        XCTAssertEqual(c.powerSavingThermalPersistenceSeconds, 0)
        XCTAssertEqual(c.quietMotionPersistenceSeconds, 0.1, accuracy: 1e-9)
        XCTAssertEqual(c.energySavingReducedRenderFPS, 1)
        XCTAssertEqual(c.energySavingReducedPhysicsHz, 1000)
    }

    /// 温度阈值的夹范围（需求方2026-09-18变更）：40到110。
    ///
    /// 为什么要夹而不是只在界面上限范围：`AppSettings`可以从磁盘上的JSON来
    /// （用户手改、旧版本写的、文件损坏），界面的`ValidatedDoubleField(range:)`拦不住这条路。
    /// 下限40——低于它在室温下就长期成立，等于把「发热时降速」变成常开；
    /// 上限110——已经越过常见的硬件保护温度，设了也不可能先于系统降频生效。
    func testThermalThresholdIsClampedToUsableRange() {
        var low = AppSettings()
        low.powerSavingThermalThresholdCelsius = -300   // 绝对零度以下这种脏值也不能让它过去
        XCTAssertEqual(low.clamped().powerSavingThermalThresholdCelsius, 40, accuracy: 1e-9)

        var high = AppSettings()
        high.powerSavingThermalThresholdCelsius = 999
        XCTAssertEqual(high.clamped().powerSavingThermalThresholdCelsius, 110, accuracy: 1e-9)

        // 区间内的值原样保留，包括带小数的（界面显示一位小数，但存的是Double）。
        var inside = AppSettings()
        inside.powerSavingThermalThresholdCelsius = 77.5
        XCTAssertEqual(inside.clamped().powerSavingThermalThresholdCelsius, 77.5, accuracy: 1e-9)

        // 默认值本身必须是夹范围内的不动点，否则每存一次设置就会被改一次。
        XCTAssertEqual(AppSettings().clamped().powerSavingThermalThresholdCelsius,
                       AppSettings().powerSavingThermalThresholdCelsius, accuracy: 1e-9)
        XCTAssertEqual(AppSettings().powerSavingThermalThresholdCelsius, 85, accuracy: 1e-9,
                       "需求方定案的默认温度阈值")
    }

    /// 释放迟滞默认2°C，磁盘或IPC输入统一夹到0到10°C。
    func testThermalReleaseHysteresisDefaultAndClamping() {
        XCTAssertEqual(AppSettings().thermalReleaseHysteresisCelsius, 2, accuracy: 1e-9)
        var settings = AppSettings()
        settings.thermalReleaseHysteresisCelsius = -1
        XCTAssertEqual(settings.clamped().thermalReleaseHysteresisCelsius, 0, accuracy: 1e-9)
        settings.thermalReleaseHysteresisCelsius = 11
        XCTAssertEqual(settings.clamped().thermalReleaseHysteresisCelsius, 10, accuracy: 1e-9)
        settings.thermalReleaseHysteresisCelsius = 4.5
        XCTAssertEqual(settings.clamped().thermalReleaseHysteresisCelsius, 4.5, accuracy: 1e-9)
    }

    /// 老配置缺键时取新默认2°C，不升schema版本。
    func testThermalReleaseHysteresisDefaultsWhenMissing() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"softness": 12}"#.utf8))
        XCTAssertEqual(settings.thermalReleaseHysteresisCelsius, 2, accuracy: 1e-9)
    }

    /// `EnergySavingBehavior`到`PowerGovernor.PowerLevel`的映射（§5，`PowerGovernor.swift`
    /// 不需要认识`AppSettings`，靠这个映射解耦）。
    func testEnergySavingBehaviorMapsToPowerLevel() {
        XCTAssertEqual(EnergySavingBehavior.reduced.powerLevel, .reduced)
        XCTAssertEqual(EnergySavingBehavior.freeze.powerLevel, .frozen)
        XCTAssertEqual(EnergySavingBehavior.freezeHidden.powerLevel, .frozenHidden)
        XCTAssertEqual(EnergySavingBehavior.release.powerLevel, .released)
    }

    /// `ThermalStartLevel`到`ProcessInfo.ThermalState`的映射（新增待办二：只能配"从哪一档开始"）。
    func testThermalStartLevelMapsToProcessInfoThermalState() {
        XCTAssertEqual(ThermalStartLevel.serious.processInfoValue, .serious)
        XCTAssertEqual(ThermalStartLevel.critical.processInfoValue, .critical)
    }

    /// `SettingsStore.powerPolicy`：批三把`PowerPolicy`的参数从写死值换成从设置读，
    /// 这里核对换算没有接错（尤其是`thermalStartLevel`要经过`ThermalStartLevel.processInfoValue`）。
    /// 2026-09-18变更后多一个`thermalThresholdCelsius`（主判据），一并核对。
    func testSettingsStorePowerPolicyReflectsSettings() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SettingsStore(directory: dir)
        store.update {
            $0.powerSavingThermalEnabled = true
            $0.powerSavingThermalThresholdCelsius = 78
            $0.thermalReleaseHysteresisCelsius = 7.5
            $0.powerSavingThermalStartLevel = .critical
            $0.powerSavingThermalPersistenceSeconds = 12
        }
        let policy = store.powerPolicy
        XCTAssertTrue(policy.thermalMitigationEnabled)
        XCTAssertEqual(policy.thermalThresholdCelsius, 78, accuracy: 1e-9)
        XCTAssertEqual(policy.thermalReleaseHysteresisCelsius, 7.5, accuracy: 1e-9)
        XCTAssertEqual(policy.thermalStartLevel, .critical)
        XCTAssertEqual(policy.thermalPersistenceSeconds, 12, accuracy: 1e-9)
        try? FileManager.default.removeItem(at: dir)
    }

    /// 设置存盘再读回来，温度阈值不丢（`SettingsStore`走的是自己那套读写，不是裸`JSONDecoder`）。
    /// 与上面的JSON往返分开测：那条验的是`Codable`挂没挂上键，这条验的是落盘这条路。
    func testThermalThresholdSurvivesStoreReload() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = SettingsStore(directory: dir)
        store.update {
            $0.powerSavingThermalEnabled = true
            $0.powerSavingThermalThresholdCelsius = 66.5
            $0.thermalReleaseHysteresisCelsius = 3.5
        }
        // 写盘是异步的（与`testSettingsSurviveReload`同样的等待口径）：先等文件出现，
        // 再重读到拿到新值为止——只等"文件存在"会读到刚创建还没写完的半截文件。
        let deadline = Date().addingTimeInterval(5)
        var reloaded = SettingsStore(directory: dir)
        while reloaded.settings.powerSavingThermalThresholdCelsius != 66.5 && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            reloaded = SettingsStore(directory: dir)
        }
        XCTAssertTrue(reloaded.settings.powerSavingThermalEnabled)
        XCTAssertEqual(reloaded.settings.powerSavingThermalThresholdCelsius, 66.5, accuracy: 1e-9)
        XCTAssertEqual(reloaded.settings.thermalReleaseHysteresisCelsius, 3.5, accuracy: 1e-9)
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: 第三十批第13条：窗口光源倍率

    /// 默认值与范围：需求方要求「浅色窗口旁边肉眼可辨」，`data/investigations/window-lighting-visibility/`
    /// README有实测表格；范围0.5到6，超界要被夹住。
    func testWindowLightingMultiplierDefaultAndClamping() {
        XCTAssertEqual(AppSettings().windowLightingMultiplier, 5.0, accuracy: 1e-9)
        var s = AppSettings()
        s.windowLightingMultiplier = 0.1
        XCTAssertEqual(s.clamped().windowLightingMultiplier, 0.5, accuracy: 1e-9, "下限0.5")
        s.windowLightingMultiplier = 99
        XCTAssertEqual(s.clamped().windowLightingMultiplier, 6.0, accuracy: 1e-9, "上限6")
        s.windowLightingMultiplier = 2.5
        XCTAssertEqual(s.clamped().windowLightingMultiplier, 2.5, accuracy: 1e-9, "范围内不动")
    }

    /// 旧存档没有这个字段：新增字段用有默认值的可选解码（`get(.windowLightingMultiplier, ...)`），
    /// 不升schema版本，缺字段的老配置解出来就是新默认值，不会变成0或者解码失败。
    func testWindowLightingMultiplierDecodesWithDefaultWhenMissing() throws {
        let json = Data(#"{"softness": 12}"#.utf8)
        let s = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(s.windowLightingMultiplier, 5.0, accuracy: 1e-9)
    }

    // MARK: 第三十批第19条：性能警报后行为「无」

    /// 新case本身：`PerformanceAction`是`String`背书的`Codable`枚举，`.none`是纯新增，
    /// 不影响已有的`pause`/`slowDown`/`suspendRender`/`quit`四个rawValue。
    func testPerformanceActionNoneRoundTripsThroughJSON() throws {
        var s = AppSettings()
        s.performanceAction = .none
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(back.performanceAction, .none)
    }

    /// Q65：新配置和缺字段配置默认「减速」，旧文件里明确保存的动作仍照原值解码。
    func testPerformanceActionDecodesToSlowDownWhenMissing() throws {
        let json = Data(#"{"softness": 12}"#.utf8)
        let s = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(s.performanceAction, .slowDown)
        var old = AppSettings()
        old.schemaVersion = 8
        old.performanceAction = .pause
        XCTAssertEqual(SettingsStore.migrateForTests(old).performanceAction, .pause)
    }

    func testPerformanceActionOldValueStillDecodes() throws {
        let json = Data(#"{"performanceAction": "quit"}"#.utf8)
        let s = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(s.performanceAction, .quit, "老配置里已经存在的取值不受新增case影响")
    }

    func testShapeNeckSoftnessDefaultsSaveAndClamp() throws {
        var settings = AppSettings()
        settings.shapeNeckSoftnessDefault = ["round": 27, "notes": 140]
        let restored = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).clamped()
        XCTAssertEqual(restored.shapeNeckSoftnessDefault["round"], 27)
        XCTAssertEqual(restored.shapeNeckSoftnessDefault["notes"], 100)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: Data(#"{"softness": 50}"#.utf8))
            .shapeNeckSoftnessDefault, [:], "旧设置缺键时各形状默认50")
        XCTAssertEqual(PhysicsSettings().neckSoftnessDefault(for: "round"), 50)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = SettingsStore(directory: dir)
        store.update { $0.shapeNeckSoftnessDefault["round"] = 27 }
        XCTAssertEqual(store.physicsSettings.neckSoftnessDefault(for: "round"), 27)
    }
}
