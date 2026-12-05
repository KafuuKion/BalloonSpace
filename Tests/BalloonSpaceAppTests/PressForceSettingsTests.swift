import Testing
import Foundation
import BalloonCore
@testable import BalloonSpace

/// Press force default and range (user 2026-12-06: "需要调整默认设置，以及设置允许的范围到你推荐的值").
/// 5 N barely dented the App's balloons; the new default is 30 N within 0 to 50 N, the range in which the
/// App's World keeps the knot free of folds (docs/requirements/confirmed-current.md, 2026-12-06).
@Suite struct PressForceSettingsTests {
    @Test func newDefaultAndRange() {
        let d = AppSettings()
        #expect(d.surfaceForceNewtons == 30)
        #expect(d.clamped().surfaceForceNewtons == 30)
        var high = d; high.surfaceForceNewtons = 270
        #expect(high.clamped().surfaceForceNewtons == 50)
        var low = d; low.surfaceForceNewtons = -1
        #expect(low.clamped().surfaceForceNewtons == 0)
        #expect(NC7AppliedSettings(settings: d).physics.surfaceForceNewtons == 30)
        #expect(PhysicsSettings().surfaceForceNewtons == d.surfaceForceNewtons)
    }

    /// A saved file still holding the old factory 5 N moves to the new default; anything the user set stays.
    @Test func migrationReplacesOnlyTheOldFactoryValue() {
        var old = AppSettings()
        old.schemaVersion = 9
        old.surfaceForceNewtons = 5
        let migrated = SettingsStore.migrateForTests(old)
        #expect(migrated.surfaceForceNewtons == 30)
        #expect(migrated.schemaVersion == AppSettings.currentSchemaVersion)

        var custom = old
        custom.surfaceForceNewtons = 12
        #expect(SettingsStore.migrateForTests(custom).surfaceForceNewtons == 12)

        // Version 10 files already carry the new meaning: 5 N there is the user's own choice.
        var current = AppSettings()
        current.surfaceForceNewtons = 5
        #expect(SettingsStore.migrateForTests(current).surfaceForceNewtons == 5)
    }

    /// The stored JSON path: an old file without later keys, decoded, migrated and clamped as the App admits it.
    @Test func oldFileThroughDecodeMigrateAndClamp() throws {
        let json = Data(#"{"schemaVersion":9,"surfaceForceNewtons":5.0}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: json)
        let admitted = SettingsStore.migrateForTests(decoded).clamped()
        #expect(admitted.surfaceForceNewtons == 30)
        let custom = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"schemaVersion":9,"surfaceForceNewtons":20.0}"#.utf8))
        #expect(SettingsStore.migrateForTests(custom).clamped().surfaceForceNewtons == 20)
    }
}
