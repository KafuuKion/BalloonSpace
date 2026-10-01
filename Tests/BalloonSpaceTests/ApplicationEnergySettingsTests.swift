import XCTest
@testable import BalloonSpace

final class ApplicationEnergySettingsTests: XCTestCase {
    func testMalformedNewKeysFallBackWithoutLosingExistingSettings() throws {
        let data = Data(#"{"energySavingModeOnBatteryEnabled":true,"applicationEnergySavingTargetBundleIdentifiers":42,"applicationEnergySavingBehavior":"unknown","applicationEnergySourceAutoDeactivate":"false","applicationEnergySourceRetained":null}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertTrue(settings.energySavingModeOnBatteryEnabled)
        XCTAssertEqual(settings.applicationEnergySavingTargetBundleIdentifiers, [])
        XCTAssertEqual(settings.applicationEnergySavingBehavior, .reduced)
        XCTAssertTrue(settings.applicationEnergySourceAutoDeactivate)
        XCTAssertFalse(settings.applicationEnergySourceRetained)
    }

    func testClampingNormalizesTargetsAndClearsInvalidRetention() throws {
        var settings = AppSettings()
        settings.applicationEnergySavingTargetBundleIdentifiers = [" com.example.App ", "", "com.example.App"]
        if let own = Bundle.main.bundleIdentifier { settings.applicationEnergySavingTargetBundleIdentifiers.append(own) }
        settings.applicationEnergySourceAutoDeactivate = false
        settings.applicationEnergySourceRetained = true
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded.applicationEnergySavingTargetBundleIdentifiers, ["com.example.App"])
        XCTAssertTrue(decoded.applicationEnergySourceRetained)
        settings.applicationEnergySavingTargetBundleIdentifiers = []
        XCTAssertFalse(settings.clamped().applicationEnergySourceRetained)
        settings.applicationEnergySavingTargetBundleIdentifiers = ["com.example.App"]
        settings.applicationEnergySourceAutoDeactivate = true
        XCTAssertFalse(settings.clamped().applicationEnergySourceRetained)
    }

    func testAllApplicationBehaviorsRoundTripIndependentlyOfSharedBehavior() throws {
        for behavior in [EnergySavingBehavior.reduced, .freeze, .freezeHidden, .release] {
            var settings = AppSettings()
            settings.energySavingBehavior = .freeze
            settings.applicationEnergySavingBehavior = behavior
            let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
            XCTAssertEqual(decoded.applicationEnergySavingBehavior, behavior)
            XCTAssertEqual(decoded.energySavingBehavior, .freeze)
        }
    }

    func testApplicationPickerRejectsNonAppsMissingIdentityAndSelf() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BalloonSpace-D2-picker-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("D2 picker fixture retained at \(directory.path)")
        func app(_ name: String, _ identifier: String?) throws -> URL {
            let url = directory.appendingPathComponent(name + ".app")
            let contents = url.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            var info: [String: Any] = ["CFBundlePackageType": "APPL", "CFBundleName": name]
            if let identifier { info["CFBundleIdentifier"] = identifier }
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
            return url
        }
        XCTAssertEqual(ApplicationEnergyTargets.identifier(forApplicationAt: directory.appendingPathComponent("text.txt"), ownBundleIdentifier: "own"), .failure(.notAnApplication))
        XCTAssertEqual(ApplicationEnergyTargets.identifier(forApplicationAt: try app("Missing", nil), ownBundleIdentifier: "own"), .failure(.missingIdentifier))
        XCTAssertEqual(ApplicationEnergyTargets.identifier(forApplicationAt: try app("Self", "own"), ownBundleIdentifier: "own"), .failure(.ownApplication))
        XCTAssertEqual(ApplicationEnergyTargets.identifier(forApplicationAt: try app("Editor", "com.example.Editor"), ownBundleIdentifier: "own"), .success("com.example.Editor"))
    }

    func testNewApplicationAndConnectionStringsHaveEnglishAndJapaneseTranslations() {
        let keys = ["指定应用", "添加应用…", "指定应用运行时", "最后一个目标应用退出后自动停用", "解除保留的应用节能", "找不到此应用，可保留或移除", "无法识别所选应用：", "不能选择BalloonSpace自身。", "所有降低速率的节能条件共用以下速率设置。", "关闭后，应用退出时继续保持此节能状态，重新启动BalloonSpace也会保留。可手动解除；目标应用仍在运行时会继续生效。", "指定应用运行时，按此处单独选择的行为节能。移除所有应用后停用此来源，不影响其他节能条件。", "连接到最上层窗口", "连接已选2只气球", "气球之间仅支持两两连接", "没有可连接的窗口"]
        for key in keys {
            XCTAssertNotNil(Localization.english[key], key)
            XCTAssertNotNil(Localization.japanese[key], key)
        }
    }
}
