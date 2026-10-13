import Foundation
import XCTest
@testable import BalloonCore

final class OrdinaryMaterialDefaultRegressionTests: XCTestCase {
    func testNonNC7DefaultWorldBirthFingerprint() throws {
        var settings = PhysicsSettings(); settings.gravity = 0; settings.softness = 50
        settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false; settings.overInflationRecoverySlider = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1,
            frame: BoardRect(x: 0, y: 0, width: 4, height: 4))], windows: [])
        let snapshot = try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = try XCTUnwrap(snapshot.balloons.first?.id)
        let body = try XCTUnwrap(world.body(of: id)), gas = try XCTUnwrap(world.gasNetwork(of: id))
        func bits(_ x: [Double]) -> [String] { x.map { String($0.bitPattern, radix: 16) } }
        let evidence: [String: Any] = [
            "positions": bits(body.positions.flatMap { [$0.x, $0.y] }),
            "velocities": bits(body.velocities.flatMap { [$0.x, $0.y] }),
            "rest": bits(body.restEdgeLengths), "latexMass": bits(body.latexMassPerVertex), "mass": bits(body.masses),
            "region": bits(body.regions.flatMap { [$0.standardArea, $0.deflatedArea, $0.perimeter0, $0.area, $0.perimeter, $0.targetArea ?? -1, $0.moles] }),
            "gas": try JSONSerialization.jsonObject(with: JSONEncoder().encode(gas.mixtures)),
            "standardMoles": bits(gas.standardMolesPerChamber), "generation": String(body.provenanceCommittedGeneration),
            "simTime": String(snapshot.simTime.bitPattern), "count": snapshot.balloons.count]
        let data = try JSONSerialization.data(withJSONObject: evidence, options: [.sortedKeys])
        if let path = ProcessInfo.processInfo.environment["ORDINARY_DEFAULT_FINGERPRINT"] { try data.write(to: URL(fileURLWithPath: path), options: .atomic) }
        XCTAssertEqual(snapshot.balloons.count, 1); XCTAssertNil(world.firstProvenanceFrameFailure)
    }
}

#if !BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
extension OrdinaryMaterialDefaultRegressionTests {
    func testFlagOffMaterialArchiveRefusesTypedBeforeConstruction() throws {
        let hash = try XCTUnwrap(OrdinaryMaterialArchive.resources["round"])
        let descriptor = OrdinaryMaterialArchive(schemaVersion: 1,
            recipeIdentity: OrdinaryMaterialArchive.rule + "/round/" + hash, family: "round",
            resourceSHA256: hash, scalePolicyIdentity: OrdinaryMaterialArchive.scalePolicy,
            constitutiveLawIdentity: "calibrated")
        try descriptor.validate(shape: .round,sizeScale: 1,sizeMultiplier: 1,effectiveNeckSoftness: 50)
        let world = PhysicsWorld(settings: PhysicsSettings(),rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0,displays: [.init(id: 1,
            frame: .init(x: 0,y: 0,width: 4,height: 4))],windows: [])
        let request = WorldCommand.restoreBalloon(shape: .round,color: .ice,position: .init(x: 2,y: 2),fill: 1,
            species: .air,tied: true,autoInflating: false,layer: .normal,neckSoftnessDefault: 50,
            sizeScale: 1,sizeMultiplier: 1,ordinaryMaterialArchive: descriptor)
        XCTAssertThrowsError(try world.step(realElapsed: 0,obstacles: obstacles,commands: [request])) {
            guard let failure = $0 as? WorldStepFailure else { return XCTFail("typed WorldStepFailure required") }
            XCTAssertTrue(failure.reason.contains("unsupportedBackend"),failure.reason)
            XCTAssertEqual(failure.completedGlobalSubsteps,0)
            XCTAssertTrue(failure.diagnosticSnapshot.balloons.isEmpty)
        }
        XCTAssertEqual(world.balloonCount,0)
    }
}
#endif
