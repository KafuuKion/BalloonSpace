import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class Q71World2NeckSoftnessTests: XCTestCase {
    private struct Supplement: Decodable { let maxNeckDisplacement: [Vector2] }

    private func notesFixture() throws -> (BalloonMeshAsset, P3LocalFillMap) {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let assets = root.appendingPathComponent("data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets")
        let data = try Data(contentsOf: assets.appendingPathComponent("notes.balloonmesh"))
        let asset = try BalloonMeshAsset.load(data)
        let sidecar = try JSONDecoder().decode(P3LFAssetAdapter.Sidecar.self,
            from: Data(contentsOf: assets.appendingPathComponent("notes.ssf.json")))
        let displacement = try JSONDecoder().decode(Supplement.self, from: data).maxNeckDisplacement
        let mesh = try P3LFAssetAdapter.make(asset: asset, sidecar: sidecar, maxNeckDisplacement: displacement)
        var variant = P3LFVariant()
        variant.q82ConservativeTransport = true
        return (asset, try P3LocalFillMap(partition: P3LFPartition.make(mesh: mesh),
                                          setting: P3LFSetting(.kappa), variant: variant))
    }

    private func world(asset: BalloonMeshAsset) throws -> World {
        let kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        var world = try World(bodies: [kernel], configuration: configuration)
        var settings = WorldGasSettings()
        settings.singlePuffSmoothingDuration = 0
        settings.singleInflateVolume = 1e-6
        settings.overInflationRecoverySlider = 0
        world.setGasSettings(settings)
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        world.registerGas(body: 0, registration: try WorldGasRegistration.make(file: file), tied: true, molePath: true)
        return world
    }

    func testNotesLocalFillQ71TimingAndValidation() throws {
        let (asset, map) = try notesFixture()
        var world = try world(asset: asset)
        try world.enableLocalFill(map, body: 0)
        world.gasInflateOnce(body: 0)
        guard case .committed = world.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("notes local-fill segment did not commit")
        }

        let before = try XCTUnwrap(world.localFills[0])
        let history = before.state
        let oldNeckScale = before.map.laws[map.partition.neckRegions[0]].scale
        let expectedMultiplier = before.baseNeckMultiplier * P3NeckSoftness.timingMultiplier(slider: 40, globalSoftness: 50)
        try world.setLocalFillNeckSoftness(40, body: 0)
        let changed = try XCTUnwrap(world.localFills[0])
        XCTAssertEqual(changed.state, history, "changing Q71 must preserve the committed regional fill history")
        XCTAssertEqual(changed.map.setting.neckMultiplier, expectedMultiplier, accuracy: 1e-12)
        XCTAssertNotEqual(changed.map.laws[map.partition.neckRegions[0]].scale, oldNeckScale)

        var frozen = try self.world(asset: asset)
        frozen.setSoftness(0, body: 0)
        for segment in 0..<120 {
            guard case .committed = frozen.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
                return XCTFail("global softness zero ramp failed at segment \(segment)")
            }
        }
        try frozen.enableLocalFill(map, body: 0)
        let frozenBase = try XCTUnwrap(frozen.localFills[0]).baseNeckMultiplier
        try frozen.setLocalFillNeckSoftness(40, body: 0)
        XCTAssertEqual(try XCTUnwrap(frozen.localFills[0]).map.setting.neckMultiplier, frozenBase, accuracy: 1e-12,
                       "global softness zero must bypass the per-balloon Q71 multiplier")

        let beforeInvalid = try XCTUnwrap(world.localFills[0])
        XCTAssertThrowsError(try world.setLocalFillNeckSoftness(.nan, body: 0))
        XCTAssertThrowsError(try world.setLocalFillNeckSoftness(-1, body: 0))
        XCTAssertEqual(try XCTUnwrap(world.localFills[0]).state, beforeInvalid.state)
        XCTAssertEqual(try XCTUnwrap(world.localFills[0]).map.setting.neckMultiplier,
                       beforeInvalid.map.setting.neckMultiplier)
        XCTAssertEqual(try XCTUnwrap(world.localFills[0]).appliedNeckSlider, beforeInvalid.appliedNeckSlider)
    }
}
