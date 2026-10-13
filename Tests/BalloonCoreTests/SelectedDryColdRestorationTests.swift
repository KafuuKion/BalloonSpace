import Foundation
import XCTest
@testable import BalloonCore

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
final class SelectedDryColdRestorationTests: XCTestCase {
    private struct Fixture {
        let world: PhysicsWorld
        let recipe: LocalNeckMaterialRecipe
        let obstacles: ObstacleSnapshot
        let snapshot: WorldSnapshot
    }
    private func fixture(count: Int = 2) throws -> Fixture {
        let base = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"]))
        let recipe = try LocalNeckMaterialRecipe.prepare(
            indexData: Data(contentsOf: base.appendingPathComponent("NC7/accepted-index.json")),
            resourceData: Data(contentsOf: base.appendingPathComponent("NC7/assets/round.nc7geometry.json")),
            family: "round", policy: .current1xSingleBodyV1)
        var settings = PhysicsSettings(); settings.gravity = 0; settings.softness = 50
        settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
        settings.globalSizeScale = 1; settings.shapeSizeScale = [:]; settings.overInflationRecoverySlider = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(recipe)], selectedDryReferenceBirths: true,
            selectedEmptyExperimentPolicy: .completionInstantaneous, selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 6, height: 4))], windows: [])
        var commands: [WorldCommand] = [.registerMesh(recipe.sourceBoundAsset),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: count, replaceAll: false))]
        for i in 0..<count {
            commands.append(.positionedBirth(shape: .round, color: .ice,
                placement: .init(position: .init(x: 1 + Double(i), y: 2), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)))
        }
        commands.append(.ordinaryCommandFence(revision: 1))
        let snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands, captureSelectedDryCold: true)
        return .init(world: world, recipe: recipe, obstacles: obstacles, snapshot: snapshot)
    }
    private func rows(_ snapshot: WorldSnapshot) throws -> [SelectedDryColdRestoreBody] {
        let capture = try XCTUnwrap(snapshot.selectedDryColdPublication)
        return try snapshot.balloons.map { b in
            .init(payload: try XCTUnwrap(capture.inventoriesByBalloonID[b.id]), shape: b.shape, color: b.color, decor: b.decor,
                  position: .init(x: Double(b.centroid.x), y: Double(b.centroid.y)), layer: b.layer,
                  layerIsExplicit: b.layerIsExplicit, retreatDisabled: b.retreatDisabled)
        }
    }
    private func restore(_ f: Fixture, rows: [SelectedDryColdRestoreBody], count: Int = 0,
                         connections: ([BalloonID]) throws -> [WorldCommand] = { _ in [] }) throws -> SelectedDryColdRestoration {
        try PhysicsWorld.makeSelectedDryColdRestoration(settings: f.world.settings, rng: RandomSource(seed: 9),
            assets: [.round: f.recipe.sourceBoundAsset], policies: [.round: .authenticatedLocalNeck(f.recipe)],
            bodies: rows, nextGas: .helium, obstacles: f.obstacles, emptyPolicy: .completionInstantaneous,
            onsetPolicy: .quinticCompensatedFromEmpty, expectedConnectionCount: count, connections: connections)
    }
    func testFreshWorldExactStocksMetadataAndOrderedConnectionReceipts() throws {
        let f = try fixture(), original = try rows(f.snapshot)
        let replacement = try restore(f, rows: original, count: 1) { [.connect(idA: $0[0], idB: $0[1])] }
        XCTAssertFalse(replacement.world === f.world)
        XCTAssertNotEqual(replacement.world.ordinaryWorldEpoch, f.world.ordinaryWorldEpoch)
        XCTAssertEqual(replacement.snapshot.simTime, 0)
        XCTAssertEqual(replacement.snapshot.ordinaryBirthProgress?.phase, .succeeded)
        XCTAssertEqual(replacement.snapshot.ordinaryConnectionReceipt?.results.count, 1)
        XCTAssertEqual(replacement.snapshot.connections.count, 1)
        let capture = try XCTUnwrap(replacement.snapshot.selectedDryColdPublication)
        for (index, id) in replacement.orderedIDs.enumerated() {
            XCTAssertEqual(capture.inventoriesByBalloonID[id], original[index].payload)
            let gas = try XCTUnwrap(replacement.world.gasNetwork(of: id))
            XCTAssertEqual(try gas.ordinaryFluidPendingRampCount(), 0)
            XCTAssertNotEqual(try XCTUnwrap(replacement.world.body(of: id)).provenanceIncarnation,
                              try XCTUnwrap(f.world.body(of: f.snapshot.balloons[index].id)).provenanceIncarnation)
        }
        XCTAssertEqual(replacement.snapshot.ordinaryNextGasSpeciesID, "helium")
        _ = try replacement.world.step(realElapsed: PhysicsWorld.substepDuration, obstacles: f.obstacles,
                                       commands: [], captureSelectedDryCold: true)
    }
    func testMalformedLastConstructionNeverReplacesOrPoisonsOldWorld() throws {
        let f = try fixture(), original = try rows(f.snapshot)
        let oldID = f.snapshot.balloons[0].id
        let old = try XCTUnwrap(f.world.body(of: oldID)), oldPositions = old.positions
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: original[1].payload.encoded()) as? [String: Any])
        var inventory = object["inventory"] as! [String: Any]
        inventory["selectedIdentity"] = "forged-last-body"
        object["inventory"] = inventory
        let forged = try SelectedDryColdPayload.decode(JSONSerialization.data(withJSONObject: object))
        let last = original[1]
        let bad = SelectedDryColdRestoreBody(payload: forged, shape: last.shape, color: last.color, decor: last.decor,
            position: last.position, layer: last.layer, layerIsExplicit: last.layerIsExplicit, retreatDisabled: last.retreatDisabled)
        var callback = false
        XCTAssertThrowsError(try restore(f, rows: [original[0], bad]) { _ in callback = true; return [] })
        XCTAssertFalse(callback)
        XCTAssertEqual(old.positions, oldPositions)
        XCTAssertNil(f.world.firstProvenanceFrameFailure)
        let accepted = try f.world.step(realElapsed: 0, obstacles: f.obstacles, commands: [], captureSelectedDryCold: true)
        XCTAssertNotNil(accepted.selectedDryColdPublication)
    }
    func testInvalidLastLinkRefusesWholeReplacementBeforeReturn() throws {
        let f = try fixture(), originals = try rows(f.snapshot)
        var returned = false
        do {
            _ = try restore(f, rows: originals, count: 2) { ids in
                [.connect(idA: ids[0], idB: ids[1]), .connect(idA: ids[0], idB: ids[1] + 1000)]
            }
            returned = true
        } catch { }
        XCTAssertFalse(returned)
        XCTAssertNil(f.world.firstProvenanceFrameFailure)
        XCTAssertEqual(f.world.balloonCount, 2)
        XCTAssertEqual(f.world.rubberBandCount, 0)
    }
    func testSharedNozzleReplayAndEmptySelectedWorld() throws {
        let f = try fixture()
        let shared = try restore(f, rows: rows(f.snapshot), count: 1) { [.bindForever(ids: $0)] }
        XCTAssertEqual(shared.snapshot.sharedNozzleNodes.count, 1)
        XCTAssertEqual(shared.snapshot.ordinaryConnectionReceipt?.results.first?.sharedMembers, shared.orderedIDs)
        let empty = try restore(f, rows: [])
        XCTAssertTrue(empty.snapshot.balloons.isEmpty)
        XCTAssertEqual(empty.snapshot.ordinaryBirthProgress?.phase, .succeeded)
        XCTAssertNotNil(empty.snapshot.selectedDryColdPublication)
    }
}
#endif
