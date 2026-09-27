import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class WorldLocalFillIntegrationTests: XCTestCase {
    private struct Supplement: Decodable { let maxNeckDisplacement: [Vector2] }

    func testBundledDonutUsesOneWorldGasCell() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/donut.balloonmesh")))
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        XCTAssertEqual(registration.chamberLoops?.count, 2)
        XCTAssertEqual(registration.regions.filter { !$0.isThroat }.count, 6)
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings)
        XCTAssertEqual(scene.snapshot().bodies.count, 1)
        XCTAssertEqual(try scene.step(realElapsed: 1.0 / 240.0).bodies.count, 1)
    }

    private func fixture(directory: URL? = nil, shape: String = "notes") throws -> (BalloonMeshAsset, P3LocalFillMap) {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = directory ?? root.appendingPathComponent("data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets")
        let data = try Data(contentsOf: directory.appendingPathComponent("\(shape).balloonmesh"))
        let asset = try BalloonMeshAsset.load(data)
        let sidecar = try JSONDecoder().decode(P3LFAssetAdapter.Sidecar.self,
            from: Data(contentsOf: directory.appendingPathComponent("\(shape).ssf.json")))
        let displacement = try JSONDecoder().decode(Supplement.self, from: data).maxNeckDisplacement
        let mesh = try P3LFAssetAdapter.make(asset: asset, sidecar: sidecar, maxNeckDisplacement: displacement)
        var variant = P3LFVariant()
        variant.q82ConservativeTransport = true
        let map = try P3LocalFillMap(partition: P3LFPartition.make(mesh: mesh),
                                     setting: P3LFSetting(.kappa), variant: variant)
        return (asset, map)
    }

    func testExternalNeckChainAssetsOptInWhenProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_NECK_ASSETS to the seven-shape neck-chain asset directory")
        }
        let root = URL(fileURLWithPath: path)
        for shape in ["round", "heart", "bunny", "rabbit-cookie", "donut", "notes", "treble"] {
            do {
                let folder = shape == "round" ? "round-final" : shape
                let (asset, map) = try fixture(directory: root.appendingPathComponent(folder), shape: shape)
                XCTAssertGreaterThan(map.partition.waistRegions.count, 0, "\(shape) waist partition")
                var world = try world(asset: asset)
                if shape == "donut" {
                    let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
                        from: JSONEncoder().encode(asset)))
                    XCTAssertEqual(registration.chamberLoops?.count, 2)
                    XCTAssertEqual(registration.regions.filter { !$0.isThroat }.count, 6)
                    for fill in [0.0, 0.5, 1.0] {
                        XCTAssertEqual(registration.response.targetArea.area(at: fill), map.totalArea.area(at: fill),
                                       accuracy: 1e-10)
                    }
                    var settings = PhysicsSettings()
                    settings.gravity = 0
                    let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings)
                    XCTAssertEqual(scene.snapshot().bodies.count, 1)
                    XCTAssertEqual(try scene.step(realElapsed: 1.0 / 240.0).bodies.count, 1)
                    XCTAssertEqual(try scene.renderSnapshotBalloons().count, 1)
                }
                try world.enableLocalFill(map, body: 0)
                world.gasInflateOnce(body: 0)
                guard case .committed = world.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
                    XCTFail("\(shape) neck-chain World segment did not commit")
                    continue
                }
                XCTAssertNotNil(world.localFills[0])
            } catch {
                XCTFail("\(shape): \(error)")
            }
        }
    }

    private func world(asset: BalloonMeshAsset) throws -> World {
        let kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        var world = try World(bodies: [kernel], configuration: configuration)
        var gas = WorldGasSettings()
        gas.singlePuffSmoothingDuration = 0
        gas.singleInflateVolume = 1e-6
        gas.overInflationRecoverySlider = 0
        world.setGasSettings(gas)
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        world.registerGas(body: 0, registration: try WorldGasRegistration.make(file: file),
                          tied: true, molePath: true)
        return world
    }

    func testOptInNotesLocalFillCommitsWithGasAndKeepsDefaultOff() throws {
        let (asset, map) = try fixture()
        var ordinary = try world(asset: asset)
        var regional = ordinary
        try regional.enableLocalFill(map, body: 0)
        XCTAssertNil(ordinary.localFills[0])
        let old = try XCTUnwrap(regional.localFills[0]).state
        ordinary.gasInflateOnce(body: 0)
        regional.gasInflateOnce(body: 0)
        guard case .committed = ordinary.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("ordinary gas baseline did not commit")
        }
        guard case .committed = regional.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("Q82 regional candidate did not commit")
        }
        XCTAssertGreaterThan(regional.gas.cell(0)!.moles, 0)
        XCTAssertNotEqual(try XCTUnwrap(regional.localFills[0]).state, old)
        XCTAssertEqual(regional.gas.cell(0)!.moles, ordinary.gas.cell(0)!.moles, accuracy: 1e-12)
        XCTAssertTrue(regional.bodies[0].kernel.areaGoal.isFinite)
        guard case .committed = regional.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("Q82 regional history did not survive the next segment")
        }
        let persisted = try XCTUnwrap(regional.localFills[0]).state
        XCTAssertEqual(persisted.fill.count, map.regionCount)
        XCTAssertTrue(persisted.fill.allSatisfy(\.isFinite))
    }

    func testRegionalFailureRollsBackWholeWorldSegment() throws {
        let (asset, map) = try fixture()
        var world = try world(asset: asset)
        try world.enableLocalFill(map, body: 0)
        world.localFills[0]!.state.fill = [] // Fault injection: allocator must reject this input before the physical trial commits.
        let before = world.bodies[0].kernel.state
        let beforeMoles = world.gas.cell(0)!.moles
        world.gasInflateOnce(body: 0)
        guard case .failed(let record) = world.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("invalid Q82 state unexpectedly committed")
        }
        XCTAssertEqual(record.reason, .localFillFailed)
        XCTAssertEqual(world.bodies[0].kernel.state.positions, before.positions)
        XCTAssertEqual(world.bodies[0].kernel.state.velocities, before.velocities)
        XCTAssertEqual(world.bodies[0].kernel.state.previousPositions, before.previousPositions)
        XCTAssertEqual(world.gas.cell(0)!.moles, beforeMoles)
        XCTAssertEqual(world.time, 0)
    }
}
