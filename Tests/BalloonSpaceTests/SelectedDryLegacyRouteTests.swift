import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

/// Deliberately outside DAILY/material conditionals: these are reader guards.
final class SelectedDryLegacyRouteTests: XCTestCase {
    private func legacy() -> WorldPersistence.SavedWorld {
        let body = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 1, y: 2,
            fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal")
        return .init(version: 1, savedAt: Date(timeIntervalSince1970: 0), balloons: [body], connections: [])
    }
    func testVersionThreeEmptyAndNonemptyAlwaysRefuseLegacyRoute() throws {
        var archive = legacy(); archive.version = 3
        XCTAssertThrowsError(try WorldPersistence.requireLegacyRestoreRoute(archive))
        archive.balloons = []
        XCTAssertThrowsError(try WorldPersistence.requireLegacyRestoreRoute(archive))
    }
    func testSelectedBytesMislabeledOldVersionAlwaysRefuseLegacyRoute() throws {
        for version in [1, 2] {
            var archive = legacy(); archive.version = version
            archive.balloons[0].selectedDryColdPayloadJSON = Data("opaque-selected".utf8)
            XCTAssertThrowsError(try WorldPersistence.requireLegacyRestoreRoute(archive))
        }
    }
    func testValidNonemptyLegacyRouteRemainsAdmitted() throws {
        let archive = legacy()
        XCTAssertNoThrow(try WorldPersistence.requireLegacyRestoreRoute(archive))
        let data = try JSONEncoder().encode(archive)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("selectedDryColdPayloadJSON"))
        #if !BALLOONSPACE_NC7_ORDINARY1X_DAILY
        XCTAssertEqual(WorldPersistence.restoreCommands(from: archive, available: [.round], colors: [.ice], limit: 2).count, 1)
        #endif
    }
}
