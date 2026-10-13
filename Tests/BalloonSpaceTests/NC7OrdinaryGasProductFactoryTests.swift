import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

#if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Authenticated local fixtures, no user storage or App. Authored, not executed
/// by this task; execution must use the eventual exact native product profile.
final class NC7OrdinaryGasProductFactoryTests: XCTestCase {
    private func selection() throws -> NC7OrdinaryWorldConstruction.Selection {
        let root = URL(fileURLWithPath: try XCTUnwrap(
            ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"]))
        return try NC7OrdinaryWorldConstruction.prepareDaily(resources: root)
    }
    func testFiveAuthenticatedFamiliesMustBeCompleteAndUnique() throws {
        // A requested but incomplete profile must fail before fixture reads.
        try NC7OrdinaryGasProductFactory.validateCompilation()
        let accepted = try selection()
        try NC7OrdinaryGasProductFactory.validateSelection(accepted)
        var missing = accepted; missing.familyAssets.removeLast()
        XCTAssertThrowsError(try NC7OrdinaryGasProductFactory.validateSelection(missing))
        var duplicate = accepted; duplicate.familyAssets.append(accepted.familyAssets[0])
        XCTAssertThrowsError(try NC7OrdinaryGasProductFactory.validateSelection(duplicate))
        var ordinary = accepted; ordinary.policies[.round] = .ordinary
        XCTAssertThrowsError(try NC7OrdinaryGasProductFactory.validateSelection(ordinary))
        var missingPolicy = accepted; missingPolicy.policies.removeValue(forKey: .notes)
        XCTAssertThrowsError(try NC7OrdinaryGasProductFactory.validateSelection(missingPolicy))
    }
    func testHoleAndLegacyCommandsRefuseInEnabledProfile() throws {
        guard NC7OrdinaryGasProductFactory.compiled else { return }
        let accepted = try selection()
        for shape in [BalloonShape.donut, .treble] {
            XCTAssertThrowsError(try NC7OrdinaryGasProductFactory.validateCommands([
                .setNextGas(species: .helium), .addBalloon(shape: shape, color: .ice, count: 1)
            ], selection: accepted))
        }
        XCTAssertThrowsError(try NC7OrdinaryGasProductFactory.validateCommands([
            .restoreBalloon(shape: .round, color: .ice, position: .zero, fill: 0,
                species: .air, tied: false, autoInflating: false, layer: .normal)
        ], selection: accepted))
        for asset in accepted.familyAssets {
            let shape = try XCTUnwrap(BalloonShape(rawValue: asset.shape))
            XCTAssertNoThrow(try NC7OrdinaryGasProductFactory.validateCommands([
                .registerMesh(asset), .addBalloon(shape: shape, color: .ice, count: 1)
            ], selection: accepted))
        }
    }
    func testNoExistingProfileEnablesProductWorldFactory() throws {
        guard !NC7OrdinaryGasProductFactory.requested else { return }
        XCTAssertFalse(NC7OrdinaryGasProductFactory.compiled)
        let accepted = try selection()
        let settings = NC7AppliedSettings(settings: NC7StableValidation.defaults()).physics
        XCTAssertThrowsError(try NC7OrdinaryGasProductFactory.makeFresh(settings: settings,
            rng: RandomSource(seed: 7), selection: accepted))
    }
}
#endif
