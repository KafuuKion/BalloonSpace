import Foundation
import XCTest
@testable import BalloonCore

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
final class OrdinaryLocalMaterialBirthTests: XCTestCase {
    func recipe() throws -> LocalNeckMaterialRecipe {
        let root = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_MATERIAL_RESOURCES"]))
        return try LocalNeckMaterialRecipe.prepare(indexData: Data(contentsOf: root.appendingPathComponent("NC7/accepted-index.json")),
            resourceData: Data(contentsOf: root.appendingPathComponent("NC7/assets/round.nc7geometry.json")),
            family: "round", policy: .current1xSingleBodyV1)
    }
    func settings() -> PhysicsSettings {
        var s = PhysicsSettings(); s.gravity = 0; s.softness = 50
        s.skinLeakEnabled = false; s.nozzleLeakEnabled = false; s.overInflationRecoverySlider = 0
        s.shapeSizeScale = [:]; s.globalSizeScale = 1; return s
    }
    var obstacles: ObstacleSnapshot { ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1,
        frame: BoardRect(x: 0, y: 0, width: 4, height: 4))], windows: []) }
    func commands(_ asset: BalloonMeshAsset, size: Double = 1) -> [WorldCommand] {
        [.registerMesh(asset), .setNextGas(species: .air),
         .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 1, replaceAll: false)),
         .positionedBirth(shape: .round, color: .ice, placement: .init(position: .init(x: 2, y: 2),
            layer: .normal, neckSoftnessDefault: 50, sizeScale: size)), .ordinaryCommandFence(revision: 1)]
    }
    func assertNoPublication(_ world: PhysicsWorld, commands: [WorldCommand], reason: String,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        var captured: WorldStepFailure?
        do { _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands); XCTFail("Unexpected accepted frame", file: file, line: line) }
        catch let failure as WorldStepFailure { captured = failure }
        let failure = try XCTUnwrap(captured, file: file, line: line)
        XCTAssertTrue(failure.reason.contains(reason), failure.reason, file: file, line: line)
        XCTAssertTrue(failure.diagnosticSnapshot.balloons.isEmpty, file: file, line: line)
        XCTAssertEqual(world.balloonCount, 0, file: file, line: line)
        XCTAssertEqual(failure.publishedTime, 0, file: file, line: line)
        XCTAssertNotNil(world.firstProvenanceFrameFailure, file: file, line: line)
        XCTAssertThrowsError(try world.step(realElapsed: 0, obstacles: obstacles, commands: [])) {
            XCTAssertEqual(($0 as? WorldStepFailure)?.reason, failure.reason, file: file, line: line)
        }
    }
    func testRealBirthInstallsBeforeSealAndKeepsFourPrewarms() throws {
        let r = try recipe(), asset = r.sourceBoundAsset
        let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        let (ordinary, ordinaryGas) = try MeshInstantiation.makeBalloon(asset: asset)
        let expected = try r.prepareForInstallation(ordinary)
        XCTAssertEqual(expected.rest, try FrozenLocalNeckRecipeOracle(r).prepareForInstallation(ordinary).rest)
        var phases: [String] = []; var fresh: SoftBalloon?; var freshGas: GasNetwork?
        world.materialBirthConstructionObserver = { phase, body, gas in
            phases.append(phase); fresh = body; freshGas = gas
            XCTAssertTrue(gas.balloon === body)
            XCTAssertEqual(body.provenanceCommittedGeneration, 0)
            if phase == "installed_before_seal" {
                XCTAssertEqual(body.localNeckMaterialIdentity, r.identity)
                XCTAssertEqual(body.restEdgeLengths, expected.rest)
                XCTAssertEqual(body.localNeckRestLengths.keys.sorted(), expected.localEdges.sorted())
                for edge in expected.localEdges {
                    XCTAssertEqual(body.localNeckStandardStrain[edge], expected.standardLengths[edge] / expected.rest[edge])
                }
                for edge in 0..<body.vertexCount where !expected.localEdges.contains(edge) {
                    XCTAssertEqual(body.restEdgeLengths[edge], ordinary.restEdgeLengths[edge])
                }
                XCTAssertEqual(body.regions[0].localMaterialReference, LocalNeckThermodynamicReference(ordinary.regions[0]))
                XCTAssertEqual(body.regions[0].mechanicalPerimeter0, body.regions[0].edgeIDs.reduce(0) { $0 + expected.rest[$1] })
                XCTAssertEqual(gas.standardMolesPerChamber, ordinaryGas.standardMolesPerChamber)
                XCTAssertEqual(gas.mixtures, ordinaryGas.mixtures)
            }
        }
        world.provenanceFailureInjector = { _, _ in nil }
        let result = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands(asset))
        XCTAssertEqual(phases, ["before_preparation", "before_installation", "installed_before_seal"])
        XCTAssertEqual(world.provenancePhaseEvents.filter { $0.hasPrefix("spawn_prewarm_") },
                       ["spawn_prewarm_0", "spawn_prewarm_1", "spawn_prewarm_2", "spawn_prewarm_3"])
        let id = try XCTUnwrap(result.balloons.first?.id), body = try XCTUnwrap(world.body(of: id))
        XCTAssertTrue(body === fresh); XCTAssertTrue(world.gasNetwork(of: id) === freshGas)
        XCTAssertEqual(body.restEdgeLengths, expected.rest)
        XCTAssertEqual(body.latexMass, PhysicsConstants.latexMass)
        XCTAssertEqual(body.latexMassPerVertex.reduce(0, +), PhysicsConstants.latexMass, accuracy: 1e-14)
        XCTAssertTrue(body.masses.allSatisfy { $0.isFinite && $0 > 0 })
        XCTAssertGreaterThan(body.provenanceCommittedGeneration, 0); XCTAssertNil(body.provenanceFailureReason)
        XCTAssertEqual(result.simTime, 0)
        // Supported zero-elapsed metadata command preserves installed identity/material/stock.
        _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.setColor(id: id, color: .ice)])
        XCTAssertEqual(body.restEdgeLengths, expected.rest)
        // An actual unpublished replacement failure retains the previous complete body.
        world.materialBirthConstructionObserver = { _, _, _ in throw LocalNeckMaterialRecipe.Failure.invalidReference }
        XCTAssertThrowsError(try world.step(realElapsed: 0, obstacles: obstacles, commands: [.setSizeMultiplier(id: id, value: 2)])) {
            XCTAssertTrue(($0 as? WorldStepFailure)?.reason.contains("invalidReference") == true)
        }
        XCTAssertTrue(world.body(of: id) === body); XCTAssertTrue(world.gasNetwork(of: id) === freshGas)
        XCTAssertEqual(body.restEdgeLengths, expected.rest)
    }
    func testBirthWithNilObserversAndActualPrewarmRefusal() throws {
        let r = try recipe()
        let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        let result = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands(r.sourceBoundAsset))
        XCTAssertEqual(result.balloons.count, 1); XCTAssertTrue(world.provenancePhaseEvents.isEmpty)
        let failed = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        failed.provenanceFailureInjector = { phase, _ in phase == "spawn_prewarm_0" ? "material_prewarm_refusal" : nil }
        try assertNoPublication(failed, commands: commands(r.sourceBoundAsset), reason: "material_prewarm_refusal")
    }
    func testRealPreparationAndInstallationFailuresDoNotPublish() throws {
        let r = try recipe()
        for phase in ["before_preparation", "before_installation"] {
            let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
            var fresh: SoftBalloon?
            world.materialBirthConstructionObserver = { observed, body, _ in
                fresh = body
                if observed == phase {
                    if phase == "before_preparation" { try body.setKeyframeSet(nil) }
                    else { try body.resetLambdaStd(regionIndex: 0, lambda: 2).get() }
                }
            }
            try assertNoPublication(world, commands: commands(r.sourceBoundAsset), reason: "ownerMismatch")
            XCTAssertNil(fresh?.localNeckMaterialIdentity)
            XCTAssertEqual(fresh?.provenanceCommittedGeneration, 0)
        }
    }
    func testFrozenRegionReadersAndCheckedInvalidReferenceTargets() throws {
        let recipe = try recipe(); let (body, _) = try recipe.makeBalloon()
        let region = body.regions[0], ref = try XCTUnwrap(region.localMaterialReference)
        let generation = body.provenanceCommittedGeneration, positions = body.positions
        XCTAssertEqual(ref.perimeter0, region.perimeter0)
        XCTAssertEqual(ref.deflatedArea, region.deflatedArea)
        XCTAssertEqual(ref.volumeCoefficient, region.volumeCoefficient)
        XCTAssertEqual(ref.volumeModel, region.volumeModel)
        XCTAssertEqual(ref.lambdaStd, region.lambdaStd)
        XCTAssertEqual(ref.thicknessScale, region.thicknessScale)
        XCTAssertEqual(ref.standardMembraneLength, max(ref.perimeter0 * ref.lambdaStd, 1e-9))
        XCTAssertEqual(region.standardMembraneLength, ref.standardMembraneLength)
        func readers() -> [Double] {
            [region.volume(area: region.standardArea), region.area(forVolume: region.standardVolume),
             region.liquidOnlyArea, region.depth(area: region.standardArea),
             region.area(atLambda: 1.5, perimeterNow: region.perimeter, areaNow: region.area),
             region.equilibriumArea(perimeterNow: region.perimeter, areaNow: region.area, env: .standardAir, law: .calibrated, tensionScale: 1),
             region.liquidMembranePressure(env: .standardAir, law: .calibrated, tensionScale: 1),
             region.molesForEquilibrium(atLambda: 1.5, env: .standardAir, law: .calibrated),
             region.membranePressure(atLambda: 1.5, law: .calibrated), region.shapeParameter(law: .calibrated)]
        }
        let expected = readers()
        let mutations: [(String, () -> Void, () -> Void)] = [
            ("perimeter", { region.perimeter0 *= 1.1 }, { region.perimeter0 = ref.perimeter0 }),
            ("deflated", { region.deflatedArea *= 1.1 }, { region.deflatedArea = ref.deflatedArea }),
            ("coefficient", { region.volumeCoefficient *= 1.1 }, { region.volumeCoefficient = ref.volumeCoefficient }),
            ("model", { region.volumeModel = .tube }, { region.volumeModel = ref.volumeModel }),
            ("lambda", { region.lambdaStd *= 1.1 }, { region.lambdaStd = ref.lambdaStd }),
            ("thickness", { region.thicknessScale *= 1.1 }, { region.thicknessScale = ref.thicknessScale })]
        for (name, mutate, restore) in mutations {
            mutate(); XCTAssertEqual(readers(), expected, name)
            XCTAssertThrowsError(try body.beginSubstep(dt: PhysicsWorld.substepDuration, env: .standardAir, options: SolverOptions())) {
                XCTAssertTrue($0 is LocalNeckMaterialRecipe.Failure, name)
            }
            restore(); XCTAssertEqual(body.positions, positions); XCTAssertEqual(body.provenanceCommittedGeneration, generation)
        }
        let target = region.targetArea; region.targetArea = .nan
        XCTAssertThrowsError(try body.beginSubstep(dt: PhysicsWorld.substepDuration, env: .standardAir, options: SolverOptions())) {
            XCTAssertTrue($0 is LocalNeckMaterialRecipe.Failure)
        }
        region.targetArea = target
        XCTAssertEqual(body.positions, positions); XCTAssertEqual(body.provenanceCommittedGeneration, generation)
    }
    func testInitialOrdinaryGlobalSoftnessAdmitted() throws {
        let r = try recipe(); var s = settings(); s.softness = 60
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        let frame = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands(r.sourceBoundAsset))
        XCTAssertEqual(frame.balloons.count, 1); XCTAssertEqual(world.materialGlobalOptions.softness, 60)
    }
    func testTransitioningGlobalSoftnessAdmitsCurrentOptions() throws {
        let r = try recipe(); var initial = settings(); initial.softness = 70
        let world = PhysicsWorld(settings: initial, rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        let requested = settings()
        world.provenanceFailureInjector = { _, _ in nil }
        let frame = try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.applySettings(requested)] + commands(r.sourceBoundAsset))
        XCTAssertEqual(frame.balloons.count, 1); XCTAssertEqual(world.settings, requested)
        XCTAssertEqual(world.materialGlobalOptions.softness, 70)
        XCTAssertEqual(world.materialGlobalOptions.tensionScale, SoftnessMapping.tensionScale(70))
        XCTAssertEqual(world.provenancePhaseEvents.filter { $0.hasPrefix("spawn_prewarm_") },
            ["spawn_prewarm_0", "spawn_prewarm_1", "spawn_prewarm_2", "spawn_prewarm_3"])
    }
    func testInitialNonAdmittedLawRefusesBeforePublication() throws {
        let r = try recipe(); var s = settings(); s.latex.c1 *= 1.1
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        XCTAssertThrowsError(try world.step(realElapsed: 0, obstacles: obstacles, commands: commands(r.sourceBoundAsset))) {
            XCTAssertTrue($0 is OrdinaryMaterialCommandFailure)
        }
        XCTAssertEqual(world.balloonCount, 0); XCTAssertNil(world.firstProvenanceFrameFailure)
        XCTAssertEqual(world.settings, s)
        let recovered = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.applySettings(settings())] + commands(r.sourceBoundAsset))
        XCTAssertEqual(recovered.balloons.count, 1)
    }
    func testCorruptHashAndWrongFamilyAuthenticationRefuse() throws {
        let root = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_MATERIAL_RESOURCES"]))
        let index = try Data(contentsOf: root.appendingPathComponent("NC7/accepted-index.json"))
        var bytes = try Data(contentsOf: root.appendingPathComponent("NC7/assets/round.nc7geometry.json"))
        XCTAssertThrowsError(try LocalNeckMaterialRecipe.prepare(indexData: index, resourceData: bytes, family: "heart", policy: .current1xSingleBodyV1))
        bytes[0] ^= 1
        XCTAssertThrowsError(try LocalNeckMaterialRecipe.prepare(indexData: index, resourceData: bytes, family: "round", policy: .current1xSingleBodyV1))
    }
    func testWrongIdentityScaleLawAndRepeatedInstallationRefuse() throws {
        let r = try recipe(); var wrong = r.sourceBoundAsset; wrong.sourceSHA256 = "wrong"
        let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        try assertNoPublication(world, commands: commands(wrong), reason: "unsupportedIdentity")
        XCTAssertThrowsError(try MeshInstantiation.makeBalloon(asset: r.sourceBoundAsset, sizeScale: 17,
            materialPolicy: .authenticatedLocalNeck(r)))
        var law = LatexLaw.calibrated; law.c1 *= 1.1
        XCTAssertThrowsError(try MeshInstantiation.makeBalloon(asset: r.sourceBoundAsset, law: law, materialPolicy: .authenticatedLocalNeck(r)))
        let (body, _) = try r.makeBalloon(); let rest = body.restEdgeLengths
        let prepared = try r.prepareForInstallation(body)
        XCTAssertThrowsError(try body.installLocalNeckMaterial(prepared))
        XCTAssertEqual(body.restEdgeLengths, rest)
        var other = r.sourceBoundAsset; other.shape = "heart"
        XCTAssertThrowsError(try MeshInstantiation.makeBalloon(asset: other, materialPolicy: .authenticatedLocalNeck(r)))
    }
    func testFrozenArithmeticCacheInvalidationAndTypedMutationRefusal() throws {
        let r = try recipe(); let (original, _) = try MeshInstantiation.makeBalloon(asset: r.sourceBoundAsset)
        let expected = try FrozenLocalNeckRecipeOracle(r).prepareForInstallation(original)
        let prepared = try r.prepareForInstallation(original)
        XCTAssertEqual(prepared.rest, expected.rest); XCTAssertEqual(prepared.localEdges, expected.localEdges)
        let (body, _) = try r.makeBalloon(); let rest = body.restEdgeLengths
        let region = body.regions[0], reference = region.localMaterialReference
        let edge = try XCTUnwrap(body.localNeckRestLengths.keys.sorted().first)
        let first = try XCTUnwrap(body.localNeckTargetLength(edge: edge))
        region.targetArea = region.standardArea * 0.9
        let changed = try XCTUnwrap(body.localNeckTargetLength(edge: edge)); XCTAssertNotEqual(first, changed)
        XCTAssertEqual(body.localMaterialTargetCache.area, region.targetArea)
        body.abortOpenSubstep(cause: "test cache invalidation without open owner")
        XCTAssertNil(body.localMaterialTargetCache.area); XCTAssertTrue(body.localMaterialTargetCache.lengths.isEmpty)
        XCTAssertEqual(body.localNeckTargetLength(edge: edge), changed)
        XCTAssertThrowsError(try body.setKeyframeSet(nil)) { XCTAssertTrue($0 is LocalNeckMaterialRecipe.Failure) }
        XCTAssertEqual(body.restEdgeLengths, rest); XCTAssertEqual(region.localMaterialReference, reference)
        let cache = body.localMaterialTargetCache
        XCTAssertThrowsError(try body.resetLambdaStd(regionIndex: 0, lambda: 2).get()) { XCTAssertTrue($0 is LocalNeckMaterialRecipe.Failure) }
        XCTAssertEqual(body.localMaterialTargetCache.area, cache.area); XCTAssertEqual(body.localMaterialTargetCache.lengths, cache.lengths)
        XCTAssertThrowsError(try body.beginSubstep(dt: PhysicsWorld.substepDuration, env: .standardAir, options: SolverOptions())) {
            XCTAssertTrue($0 is LocalNeckMaterialRecipe.Failure)
        }
        XCTAssertEqual(body.restEdgeLengths, rest); XCTAssertEqual(region.localMaterialReference, reference)
        let (nozzleBody, _) = try r.makeBalloon()
        XCTAssertThrowsError(try nozzleBody.applyNozzleTransition(length: 0.1).get()) { XCTAssertTrue($0 is LocalNeckMaterialRecipe.Failure) }
    }
}
#endif

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
extension OrdinaryLocalMaterialBirthTests {
    func testWrongOwnerAndPostSealInstallationRefuse() throws {
        let r = try recipe(), asset = r.sourceBoundAsset
        let (old, _) = try MeshInstantiation.makeBalloon(asset: asset)
        let foreign = try r.prepareForInstallation(old)
        let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        world.materialBirthConstructionObserver = { phase, body, _ in
            if phase == "before_installation" { try body.installLocalNeckMaterial(foreign) }
        }
        try assertNoPublication(world, commands: commands(asset), reason: "ownerMismatch")
        try old.beginExplicitRebuild(reason: "test cannot reopen first material birth window")
        XCTAssertThrowsError(try old.installLocalNeckMaterial(foreign))
        XCTAssertNil(old.localNeckMaterialIdentity)
        // Even an explicit rebuild after an early seal attempt cannot reopen installation.
        for invalidSeal in [false, true] {
            let sealed = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
            var unpublished: SoftBalloon?
            sealed.materialBirthConstructionObserver = { phase, body, _ in
                if phase == "before_installation" {
                    unpublished = body
                    if invalidSeal { XCTAssertThrowsError(try body.sealColdProvenance(reason: "")) }
                    else { try body.sealColdProvenance(reason: "test premature first seal") }
                    try body.beginExplicitRebuild(reason: "test cannot reopen attempted seal")
                }
            }
            try assertNoPublication(sealed, commands: commands(asset), reason: "ownerMismatch")
            XCTAssertNil(unpublished?.localNeckMaterialIdentity)
            XCTAssertFalse(sealed.provenancePhaseEvents.contains { $0.hasPrefix("spawn_prewarm_") })
        }
    }
    func testMidSubstepMaterialFailureCannotCommit() throws {
        let r = try recipe(); let (body, _) = try r.makeBalloon()
        let generation = body.provenanceCommittedGeneration
        var options = SolverOptions(); options.gravityEnabled = false; options.buoyancyEnabled = false
        try body.beginSubstep(dt: PhysicsWorld.substepDuration, env: .standardAir, options: options)
        // Direct diagnostic API mutation after epoch entrance must refuse before same-epoch commit.
        let rest = body.restEdgeLengths
        XCTAssertThrowsError(try body.resetLambdaStd(regionIndex: 0, lambda: 2).get())
        XCTAssertThrowsError(try body.endSubstep(dt: PhysicsWorld.substepDuration, options: options)) {
            XCTAssertTrue($0 is LocalNeckMaterialRecipe.Failure)
        }
        XCTAssertEqual(body.provenanceCommittedGeneration, generation)
        XCTAssertEqual(body.restEdgeLengths, rest)
        XCTAssertNotNil(body.provenanceFailureReason)
    }
    func testLiveSoftnessRefusalAndFutureDefaultSemantics() throws {
        let r = try recipe()
        let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        let born = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands(r.sourceBoundAsset))
        let id = try XCTUnwrap(born.balloons.first?.id), body = try XCTUnwrap(world.body(of: id))
        var nextSettings = settings(); nextSettings.shapeNeckSoftnessDefault["round"] = 70
        _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.applySettings(nextSettings), .setNeckSoftnessOverride(id: id, value: 50), .setNeckSoftnessOverride(id: id, value: nil)])
        // Existing body's default remains the original50; future births read new70.
        XCTAssertTrue(world.body(of: id) === body)
        let prior = world.settings; nextSettings.softness = .nan
        XCTAssertThrowsError(try world.step(realElapsed: 0, obstacles: obstacles, commands: [.applySettings(nextSettings)])) {
            XCTAssertTrue(($0 as? OrdinaryMaterialCommandFailure)?.reason.contains("global softness") == true)
        }
        XCTAssertEqual(world.settings, prior); XCTAssertTrue(world.body(of: id) === body)
    }
}
#endif

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
extension OrdinaryLocalMaterialBirthTests {
    private func verifyRemainingFamilyBirth(shape: BalloonShape,
        policy: NC7LegacyGeometryAdapter.CompatibilityPolicy, sourceSHA256: String,
        vertexCount: Int, rightJoin: Int, leftJoin: Int, localEdgeCount: Int) throws {
        let root = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_MATERIAL_RESOURCES"]))
        let r = try LocalNeckMaterialRecipe.prepare(
            indexData: Data(contentsOf: root.appendingPathComponent("NC7/accepted-index.json")),
            resourceData: Data(contentsOf: root.appendingPathComponent("NC7/assets/\(shape.rawValue).nc7geometry.json")),
            family: shape.rawValue, policy: policy)
        XCTAssertTrue(r.identity.hasSuffix("/" + shape.rawValue + "/" + sourceSHA256))
        let asset = r.sourceBoundAsset
        XCTAssertEqual(asset.shape, shape.rawValue); XCTAssertEqual(asset.vertexCount, vertexCount)
        let (ordinary, ordinaryGas) = try MeshInstantiation.makeBalloon(asset: asset)
        let expected = try r.prepareForInstallation(ordinary)
        let oracle = try FrozenLocalNeckRecipeOracle(r).prepareForInstallation(ordinary)
        let edges = Array(2..<rightJoin) + Array((vertexCount - 1 - leftJoin)..<(vertexCount - 3))
        XCTAssertEqual(expected.localEdges, edges); XCTAssertEqual(edges.count, localEdgeCount)
        XCTAssertEqual(expected.rest, oracle.rest); XCTAssertEqual(expected.localEdges, oracle.localEdges)
        let totalRest = expected.rest.reduce(0, +)
        let expectedMass = (0..<vertexCount).map {
            PhysicsConstants.latexMass * (expected.rest[ordinary.prevVertex[$0]] + expected.rest[$0]) / (2 * totalRest)
        }
        let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7),
                                 birthMaterialPolicies: [shape: .authenticatedLocalNeck(r)])
        var phases: [String] = []; var fresh: SoftBalloon?; var freshGas: GasNetwork?
        world.materialBirthConstructionObserver = { phase, body, gas in
            phases.append(phase); fresh = body; freshGas = gas
            XCTAssertTrue(gas.balloon === body); XCTAssertEqual(world.balloonCount, 0)
            XCTAssertEqual(body.provenanceCommittedGeneration, 0)
            if phase == "installed_before_seal" {
                XCTAssertEqual(body.localNeckMaterialIdentity, r.identity)
                XCTAssertEqual(body.restEdgeLengths, expected.rest)
                XCTAssertEqual(body.localNeckRestLengths.keys.sorted(), edges.sorted())
                for edge in edges {
                    XCTAssertEqual(body.localNeckStandardStrain[edge], expected.standardLengths[edge] / expected.rest[edge])
                }
                for edge in 0..<vertexCount where !edges.contains(edge) {
                    XCTAssertEqual(body.restEdgeLengths[edge], ordinary.restEdgeLengths[edge])
                }
                XCTAssertEqual(body.regions[0].localMaterialReference, LocalNeckThermodynamicReference(ordinary.regions[0]))
                XCTAssertEqual(body.regions[0].mechanicalPerimeter0, body.regions[0].edgeIDs.reduce(0) { $0 + expected.rest[$1] })
                XCTAssertEqual(body.latexMassPerVertex, expectedMass)
                XCTAssertEqual(body.latexMass, PhysicsConstants.latexMass)
                XCTAssertEqual(gas.standardMolesPerChamber, ordinaryGas.standardMolesPerChamber)
                XCTAssertEqual(gas.mixtures, ordinaryGas.mixtures)
            }
        }
        world.provenanceFailureInjector = { _, _ in nil }
        let commands: [WorldCommand] = [.registerMesh(asset), .setNextGas(species: .air),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 1, replaceAll: false)),
            .positionedBirth(shape: shape, color: .ice, placement: .init(position: .init(x: 2, y: 2),
                layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)), .ordinaryCommandFence(revision: 1)]
        let result = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        XCTAssertEqual(phases, ["before_preparation", "before_installation", "installed_before_seal"])
        XCTAssertEqual(world.provenancePhaseEvents.filter { $0.hasPrefix("spawn_prewarm_") },
                       ["spawn_prewarm_0", "spawn_prewarm_1", "spawn_prewarm_2", "spawn_prewarm_3"])
        XCTAssertEqual(result.balloons.count, 1)
        let id = try XCTUnwrap(result.balloons.first?.id), body = try XCTUnwrap(world.body(of: id))
        XCTAssertTrue(body === fresh); XCTAssertTrue(world.gasNetwork(of: id) === freshGas)
        XCTAssertEqual(body.localNeckMaterialIdentity, r.identity); XCTAssertEqual(body.restEdgeLengths, expected.rest)
        XCTAssertEqual(body.latexMassPerVertex, expectedMass)
        XCTAssertEqual(body.latexMassPerVertex.reduce(0, +), PhysicsConstants.latexMass, accuracy: 1e-14)
        XCTAssertTrue(body.masses.allSatisfy { $0.isFinite && $0 > 0 })
        XCTAssertEqual(world.gasNetwork(of: id)?.mixtures, ordinaryGas.mixtures)
        XCTAssertGreaterThan(body.provenanceCommittedGeneration, 0); XCTAssertNil(body.provenanceFailureReason)
        XCTAssertEqual(result.simTime, 0)
    }
    func testHeartAdmittedMaterialBirth() throws {
        try verifyRemainingFamilyBirth(shape: .heart, policy: .heartCurrent1xSingleBodyV1,
            sourceSHA256: "c467ebaf67a953dadc01f687af2de31f95a018abc662f67eabeca3f94143c91e",
            vertexCount: 199, rightJoin: 57, leftJoin: 57, localEdgeCount: 110)
    }
    func testBunnyAdmittedMaterialBirth() throws {
        try verifyRemainingFamilyBirth(shape: .bunny, policy: .bunnyCurrent1xSingleBodyV1,
            sourceSHA256: "ac6a2171e82c0a877444a38ee387a3f94d353ed09adeb4dec648203605d15fec",
            vertexCount: 235, rightJoin: 60, leftJoin: 60, localEdgeCount: 116)
    }
    func testRabbitCookieAdmittedMaterialBirth() throws {
        try verifyRemainingFamilyBirth(shape: .rabbitCookie, policy: .rabbitCookieCurrent1xSingleBodyV1,
            sourceSHA256: "c9498f8bc0fe63a66592627da6b3a059940b766ddd0ac96cc1d1280dedc2f447",
            vertexCount: 226, rightJoin: 59, leftJoin: 57, localEdgeCount: 112)
    }
    func testNotesAdmittedMaterialBirth() throws {
        try verifyRemainingFamilyBirth(shape: .notes, policy: .notesCurrent1xSingleBodyV1,
            sourceSHA256: "84bbf6696a93f645a4f11b499f70c4799494920f27f799fbcb4d7dd1c331781d",
            vertexCount: 267, rightJoin: 61, leftJoin: 65, localEdgeCount: 122)
    }
}
#endif

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
extension OrdinaryLocalMaterialBirthTests {
    private func assertCoverageError<T>(_ expected: CoverageFailure,
        _ expression: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try expression(), file: file, line: line) { error in
            XCTAssertTrue(error is CoverageFailure, file: file, line: line)
            XCTAssertEqual(String(describing: error), String(describing: expected), file: file, line: line)
        }
    }
    private func capacitySummary(_ kind: String, _ values: [String: Int]) throws {
        let data = try JSONSerialization.data(withJSONObject: ["schema": "capacity-control/1", "kind": kind, "values": values], options: [.sortedKeys])
        print("CAPACITY_SUMMARY " + String(decoding: data, as: UTF8.self))
    }
    func testCoverageDerivedCapacityAndAtomicReset() throws {
        try capacitySummary("registry", ["pairCeiling": SparseContactCoverage.maximumPairCount,
            "pairStride": MemoryLayout<CoveragePair>.stride, "episodeStride": MemoryLayout<CoverageEpisode>.stride,
            "notesPairs": 33_153, "legacyCeiling": 32_640])
        XCTAssertEqual(SparseContactCoverage.maximumPairCount, 267 * 266 / 2)
        // Generic valid tuples on a larger sparse pose: no new267-vertex restriction.
        let pose = (0..<269).map { CoveragePoint(Double($0), 0) }
        var pairs: [CoveragePair] = []
        for i in 2..<268 { for j in (i + 1)..<269 { pairs.append(.init(0, 1, i, j)) } }
        XCTAssertEqual(pairs.count, SparseContactCoverage.maximumPairCount)
        let owner = try SparseContactCoverage(pose: pose, pairs: pairs, topologyVersion: 0, eligibilityPolicy: [1])
        var visits = 0
        let stage = try owner.propose(pose) { input in
            XCTAssertEqual(input.binding.key, pairs[visits]); visits += 1
            return .init(state: .unoriented, binding: input.binding, weakCertified: true, weakNodes: 1, orderedNodes: 0)
        }
        XCTAssertEqual(visits, pairs.count); XCTAssertEqual(stage.target.episodes.count, pairs.count)
        print("CAPACITY_LAYOUT pairStride=\(MemoryLayout<CoveragePair>.stride) episodeStride=\(MemoryLayout<CoverageEpisode>.stride) pairArrayCapacity=\(pairs.capacity) episodeArrayCapacity=\(stage.target.episodes.capacity) count=\(pairs.count)")
        let root = try owner.commit(stage, target: pose, otherGates: true)
        let oversized = pairs + [CoveragePair(0, 2, 1, 3)]
        assertCoverageError(.overflow, try SparseContactCoverage(pose: pose, pairs: oversized, topologyVersion: 0, eligibilityPolicy: [1]))
        assertCoverageError(.overflow, try owner.reset(pose: pose, pairs: oversized, topologyVersion: 1, eligibilityPolicy: [2]))
        XCTAssertTrue(owner.committed === root); XCTAssertEqual(owner.pose, pose)
        XCTAssertTrue(try owner.begin(epoch: pose) === root)
        assertCoverageError(.overflow, try SparseContactCoverage(pose: pose, pairs: pairs, topologyVersion: 0,
            eligibilityPolicy: [1], recordLimit: SparseContactCoverage.maximumPairCount + 1))
        assertCoverageError(.invalidTopology, try SparseContactCoverage(pose: pose, pairs: [pairs[0], pairs[0]], topologyVersion: 0, eligibilityPolicy: [1]))
        assertCoverageError(.invalidTopology, try SparseContactCoverage(pose: pose, pairs: [.init(0, 1, 2, 269)], topologyVersion: 0, eligibilityPolicy: [1]))
        // Exact source-bound Notes topology, before any geometric certificate.
        var notesPairs: [CoveragePair] = []
        for i in 3...263 { for j in (i + 1)...264 where j <= 263 && min(j - i, 267 - (j - i)) > 3 {
            notesPairs.append(.init(i, i + 1, j, j + 1))
        } }
        XCTAssertEqual(notesPairs.count, 33_153)
        let notesPose = (0..<267).map { CoveragePoint(Double($0), 0) }
        let notes = try SparseContactCoverage(pose: notesPose, pairs: notesPairs, topologyVersion: 0, eligibilityPolicy: [1])
        var notesVisits = 0
        let notesStage = try notes.propose(notesPose) { input in
            XCTAssertEqual(input.binding.key, notesPairs[notesVisits]); notesVisits += 1
            return .init(state: .free, binding: input.binding, weakCertified: true, weakNodes: 1, orderedNodes: 0)
        }
        XCTAssertEqual(notesVisits, 33_153); notes.discard(notesStage)
    }
    func testCoverageRetainsSmallAndLargeSparseCases() throws {
        try capacitySummary("sparse", ["smallVertices": 4, "customVertices": 300, "customEligiblePairs": 0])
        let small = [CoveragePoint(0, 0), .init(1, 0), .init(0, 1), .init(1, 1)]
        let pair = CoveragePair(0, 1, 2, 3)
        let owner = try SparseContactCoverage(pose: small, pairs: [pair], topologyVersion: 0, eligibilityPolicy: [1])
        let stage = try owner.propose(small) { input in
            XCTAssertEqual(input.binding.key, pair)
            return .init(state: .free, binding: input.binding, weakCertified: true, weakNodes: 1, orderedNodes: 0)
        }
        let root = try owner.commit(stage, target: small, otherGates: true)
        XCTAssertEqual(root.pairs, [pair]); XCTAssertTrue(root.episodes.isEmpty)
        assertCoverageError(.staleBinding, try owner.commit(stage, target: small, otherGates: true))
        let foreign = try SparseContactCoverage(pose: small, pairs: [pair], topologyVersion: 0, eligibilityPolicy: [1])
        let foreignStage = try foreign.propose(small) { input in
            .init(state: .free, binding: input.binding, weakCertified: true, weakNodes: 1, orderedNodes: 0)
        }
        assertCoverageError(.staleBinding, try owner.commit(foreignStage, target: small, otherGates: true))
        XCTAssertTrue(owner.committed === root); foreign.discard(foreignStage)
        let points = ShapeBuilders.circle(vertexCount: 300, radius: 1)
        let nozzle = Region(name: "nozzle", kind: .throat, vertexIDs: Array(0..<300),
                            standardArea: abs(PolygonMath.signedArea(points)), lambdaStd: 1.1)
        let sparse = SoftBalloon(positions: points, regions: [nozzle])
        XCTAssertNil(sparse.provenanceFailureReason); XCTAssertGreaterThan(sparse.provenanceCommittedGeneration, 0)
        XCTAssertEqual(sparse.vertexCount, 300)
    }
    func testCoverageWorkBoundsRemainFinite() throws {
        try capacitySummary("work", ["nodes": 100_000, "perPair": 1_024, "depth": 36, "attempts": 14])
        let pose = (0..<5).map { CoveragePoint(Double($0), 0) }
        let pairs = [CoveragePair(0, 1, 2, 3), CoveragePair(0, 1, 2, 4)]
        for records in [0, 1] {
            let owner = try SparseContactCoverage(pose: pose, pairs: pairs, topologyVersion: 0, eligibilityPolicy: [1], recordLimit: records)
            assertCoverageError(.overflow, try owner.propose(pose) { input in
                .init(state: .unoriented, binding: input.binding, weakCertified: true, weakNodes: 1, orderedNodes: 0)
            }); XCTAssertNil(owner.committed)
        }
        let bounded = try SparseContactCoverage(pose: pose, pairs: pairs, topologyVersion: 0, eligibilityPolicy: [1], totalNodeLimit: 1)
        assertCoverageError(.certificateBudget, try bounded.propose(pose) { input in
            .init(state: .free, binding: input.binding, weakCertified: true, weakNodes: 1, orderedNodes: 0)
        }); XCTAssertNil(bounded.committed)
        assertCoverageError(.overflow, try SparseContactCoverage(pose: pose, pairs: pairs, topologyVersion: 0, eligibilityPolicy: [1], totalNodeLimit: 100_001))
        let fullPose = (0..<18).map { CoveragePoint(Double($0), 0) }
        var fullPairs: [CoveragePair] = []
        for i in 2..<17 { for j in (i + 1)..<18 { fullPairs.append(.init(0, 1, i, j)) } }
        let fullBudget = try SparseContactCoverage(pose: fullPose, pairs: fullPairs, topologyVersion: 0, eligibilityPolicy: [1])
        var charged = 0, visits = 0
        assertCoverageError(.certificateBudget, try fullBudget.propose(fullPose) { input in
            charged += input.binding.maxNodes; visits += 1
            return .init(state: .free, binding: input.binding, weakCertified: true,
                         weakNodes: input.binding.maxNodes, orderedNodes: 0)
        })
        try capacitySummary("actual-node-exhaustion", ["chargedNodes": charged, "visits": visits])
        XCTAssertEqual(charged, 100_000); XCTAssertEqual(visits, 98); XCTAssertNil(fullBudget.committed)
        let attempts = try SparseContactCoverage(pose: pose, pairs: [pairs[0]], topologyVersion: 0, eligibilityPolicy: [1])
        for _ in 0..<14 {
            let stage = try attempts.propose(pose) { input in
                XCTAssertEqual(input.binding.maxNodes, 1_024); XCTAssertEqual(input.binding.maxDepth, 36)
                return .init(state: .free, binding: input.binding, weakCertified: true, weakNodes: 1, orderedNodes: 0)
            }; attempts.discard(stage)
        }
        assertCoverageError(.certificateBudget, try attempts.propose(pose) { _ in XCTFail("Attempt budget was bypassed"); return .init(state: nil, binding: nil, weakCertified: false, weakNodes: 0, orderedNodes: 0) })
    }
    func testOverCapacityColdSealQuarantines() throws {
        try capacitySummary("cold-seal", ["vertices": 280, "eligiblePairs": 38_220, "pairCeiling": SparseContactCoverage.maximumPairCount])
        let points = ShapeBuilders.circle(vertexCount: 280, radius: 1)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<280),
                            standardArea: abs(PolygonMath.signedArea(points)), lambdaStd: BalloonCalibration.lambdaStd)
        let body = SoftBalloon(positions: points, regions: [region])
        XCTAssertEqual(body.provenanceFailureReason, "contact_provenance_initialization_overflow")
        XCTAssertEqual(body.provenanceFirstFailureWitness?["phase"] as? String, "quarantined")
        XCTAssertEqual(body.provenanceCommittedGeneration, 0); XCTAssertNil(body.localNeckMaterialIdentity)
        XCTAssertThrowsError(try body.prepareProvenanceFrame(frameID: 1))
        try body.beginExplicitRebuild(reason: "over-cap topology must never become an empty owner")
        XCTAssertThrowsError(try body.sealColdProvenance(reason: "retry exact over-cap topology"))
        XCTAssertEqual(body.provenanceFailureReason, "contact_provenance_initialization_overflow")
        XCTAssertEqual(body.provenanceFirstFailureWitness?["phase"] as? String, "quarantined")
        XCTAssertEqual(body.provenanceCommittedGeneration, 0)
    }
}
#endif

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
extension OrdinaryLocalMaterialBirthTests {
    func testPureMaterialAdmissionDescriptorRefusals() throws {
        let r = try recipe()
        typealias C = LocalNeckMaterialRecipe.ConstructionAdmission
        typealias W = LocalNeckMaterialRecipe.WorldBirthAdmission
        let admitted = C(registeredAsset: r.sourceBoundAsset, sizeScale: 1, law: .calibrated)
        func world(_ construction: C, archive: Bool = false, effective: Double = 50,
                   configured: Double = 50, current: Double = 50, law: LatexLaw = .calibrated) -> W {
            W(construction: construction, archiveOrigin: archive, effectiveSoftness: effective,
              configuredSoftness: configured, currentSoftness: current, configuredLaw: law)
        }
        func refuses(_ expected: LocalNeckMaterialRecipe.Failure, _ action: () throws -> Void) {
            XCTAssertThrowsError(try action()) { XCTAssertEqual($0 as? LocalNeckMaterialRecipe.Failure, expected) }
        }
        let observerWorld = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        var observed = 0
        observerWorld.materialBirthConstructionObserver = { _, _, _ in observed += 1 }
        try r.validateConstruction(admitted); try r.validateWorldBirth(world(admitted))
        var other = r.sourceBoundAsset; other.shape = "heart"
        var law = LatexLaw.calibrated; law.c1 *= 1.01
        let constructionCases: [(C, LocalNeckMaterialRecipe.Failure)] = [
            (.init(registeredAsset: nil, sizeScale: 1, law: .calibrated), .unsupportedIdentity),
            (.init(registeredAsset: other, sizeScale: 1, law: .calibrated), .unsupportedIdentity),
            (.init(registeredAsset: r.sourceBoundAsset, sizeScale: 17, law: .calibrated),
             .unsupportedControl("local material requires admitted scale/calibrated fresh construction")),
            (.init(registeredAsset: r.sourceBoundAsset, sizeScale: 1, law: law),
             .unsupportedControl("local material requires admitted scale/calibrated fresh construction"))]
        for (input, failure) in constructionCases {
            refuses(failure) { try r.validateConstruction(input) }
            refuses(failure) { try r.validateWorldBirth(world(input)) }
        }
        refuses(.unsupportedIdentity) {
            try r.validateWorldBirth(world(constructionCases[0].0, archive: true, effective: 70, law: law))
        }
        for input in [world(admitted, configured: 0, current: 100), world(admitted, configured: 70, current: 49)] {
            try r.validateWorldBirth(input)
        }
        refuses(.unsupportedControl("local neck softness")) { try r.validateWorldBirth(world(admitted, effective: 70)) }
        for input in [world(admitted, configured: .nan), world(admitted, current: 101)] {
            refuses(.unsupportedControl("global softness outside ordinary range")) { try r.validateWorldBirth(input) }
        }
        refuses(.unsupportedControl("local neck softness")) { try r.validateWorldBirth(world(constructionCases[0].0, effective: 70, law: law)) }
        refuses(.unsupportedControl("initial local material law")) { try r.validateWorldBirth(world(constructionCases[0].0, law: law)) }
        XCTAssertEqual(observed, 0); XCTAssertEqual(observerWorld.balloonCount, 0)
    }

    private struct PreflightOwnerSnapshot: Equatable {
        let body: ObjectIdentifier
        let gas: ObjectIdentifier
        let generation: UInt64
        let materialIdentity: String?
        let materialArchive: OrdinaryMaterialArchive?
        let words: [UInt64]
        let optionalWords: [UInt64?]
        let localRest: [Int: Double]
        let strain: [Int: Double]
        let references: [LocalNeckThermodynamicReference?]
        let archive: Ordinary1xGasArchive
    }
    private func preflightOwnerSnapshot(_ body: SoftBalloon, _ gas: GasNetwork) -> PreflightOwnerSnapshot {
        var values = body.positions.flatMap { [$0.x, $0.y] } + body.velocities.flatMap { [$0.x, $0.y] }
        values += body.masses + body.latexMassPerVertex + body.restEdgeLengths + [body.latexMass]
        values += gas.standardMolesPerChamber
        for mixture in gas.mixtures { values += mixture.moles + [mixture.liquidVolume] }
        for region in body.regions {
            values += [region.deflatedArea, region.standardArea, region.standardVolume, region.volumeCoefficient,
                       region.lambdaStd, region.thicknessScale, region.perimeter0,
                       region.moles, region.liquidVolume, region.area, region.perimeter]
        }
        return .init(body: ObjectIdentifier(body), gas: ObjectIdentifier(gas), generation: body.provenanceCommittedGeneration,
            materialIdentity: body.localNeckMaterialIdentity, materialArchive: body.ordinaryMaterialArchive, words: values.map(\.bitPattern),
            optionalWords: body.regions.flatMap { [$0.mechanicalPerimeter0?.bitPattern, $0.targetArea?.bitPattern] },
            localRest: body.localNeckRestLengths, strain: body.localNeckStandardStrain,
            references: body.regions.map(\.localMaterialReference), archive: gas.ordinaryArchive)
    }
    private func assertMaterialReplacementPreflightPreservesOwners(archiveReplacement: Bool) throws {
        let r = try recipe()
        let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        func placed(_ x: Double, _ y: Double, softness: Double = 50) -> WorldCommand {
            .positionedBirth(shape: .round, color: .ice, placement: .init(position: .init(x: x, y: y),
                layer: .normal, neckSoftnessDefault: softness, sizeScale: 1))
        }
        let initial = try world.step(realElapsed: 0, obstacles: obstacles, commands: [
            .registerMesh(r.sourceBoundAsset), .setNextGas(species: .air),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 3, replaceAll: false)),
            placed(1, 2), placed(3, 2), placed(2, 3), .ordinaryCommandFence(revision: 1)])
        let ids = initial.balloons.map(\.id)
        XCTAssertEqual(ids.count, 2); XCTAssertEqual(world.balloonCount, 2)
        let state = world.materialPreflightState
        XCTAssertEqual(state.pending.count, 1); XCTAssertEqual(state.pending.first?.state?.ordinaryRequestOrdinal, 2)
        XCTAssertEqual(state.activeProgress?.results.count, 2)
        XCTAssertTrue(state.removals.allSatisfy { !$0.isRemoving })
        let owners = try ids.map { id -> (SoftBalloon, GasNetwork) in
            (try XCTUnwrap(world.body(of: id)), try XCTUnwrap(world.gasNetwork(of: id)))
        }
        for (body, _) in owners {
            let edge = try XCTUnwrap(body.localNeckRestLengths.keys.sorted().first)
            XCTAssertNotNil(body.localNeckTargetLength(edge: edge)); XCTAssertFalse(body.localMaterialTargetCache.lengths.isEmpty)
        }
        let before = owners.map { preflightOwnerSnapshot($0.0, $0.1) }
        var constructions = 0
        world.materialBirthConstructionObserver = { _, _, _ in constructions += 1 }
        world.provenanceFailureInjector = { _, _ in nil }
        var replacement: [WorldCommand]
        let reason: String
        if archiveReplacement {
            let archive = owners[0].1.ordinaryArchive
            try archive.validate(regionCount: owners[0].1.mixtures.count, actualChambers: owners[0].1.chamberIndices)
            func restored(_ x: Double, corrupt: Bool) -> WorldCommand {
                var descriptor = r.archiveIdentity
                if corrupt { descriptor.schemaVersion = 99 }
                return .restoreBalloon(shape: .round, color: .ice, position: .init(x: x, y: 1), fill: 1,
                    species: .air, tied: false, autoInflating: false, layer: .normal,
                    neckSoftnessDefault: 50, sizeScale: 1, sizeMultiplier: 1, ordinaryGasArchive: archive, ordinaryMaterialArchive: descriptor)
            }
            replacement = [.ordinaryBeginBirthBatch(.init(revision: 2, purpose: .archive, requestedCount: 2, replaceAll: true)),
                           restored(1, corrupt: false), restored(3, corrupt: true), .ordinaryCommandFence(revision: 2)]
            reason = "unsupportedIdentity"
        } else {
            replacement = [.ordinaryBeginBirthBatch(.init(revision: 2, purpose: .birth, requestedCount: 2, replaceAll: true)),
                           placed(1, 1), placed(3, 1, softness: 70), .ordinaryCommandFence(revision: 2)]
            reason = "local neck softness"
        }
        if !archiveReplacement {
            XCTAssertThrowsError(try world.step(realElapsed: 0, obstacles: obstacles, commands: replacement)) {
                XCTAssertTrue(($0 as? OrdinaryMaterialCommandFailure)?.reason.contains("local neck softness") == true)
            }
            XCTAssertEqual(world.materialPreflightState, state); XCTAssertEqual(constructions, 0)
            XCTAssertNil(world.firstProvenanceFrameFailure)
            for (index, id) in ids.enumerated() {
                XCTAssertEqual(preflightOwnerSnapshot(try XCTUnwrap(world.body(of: id)), try XCTUnwrap(world.gasNetwork(of: id))), before[index])
                XCTAssertFalse(try XCTUnwrap(world.body(of: id)).localMaterialTargetCache.lengths.isEmpty)
            }
            let recovered=try world.step(realElapsed: 0, obstacles: obstacles, commands: [.setColor(id: ids[0], color: .ice)])
            XCTAssertTrue(recovered.balloons.contains { $0.id == ids[0] }); return
        }
        var observed: WorldStepFailure?
        do { _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: replacement); XCTFail("replacement unexpectedly accepted") }
        catch let failure as WorldStepFailure { observed = failure }
        let failure = try XCTUnwrap(observed)
        XCTAssertEqual(failure.phase, "birth_preflight_material")
        XCTAssertTrue(failure.reason.contains(archiveReplacement ? "unsupportedIdentity" : "unsupportedControl")); XCTAssertTrue(failure.reason.contains(reason), failure.reason)
        XCTAssertEqual(failure.completedGlobalSubsteps, 0); XCTAssertEqual(failure.publishedTime, initial.simTime)
        XCTAssertEqual(failure.diagnosticSnapshot.balloons.map(\.id), ids)
        XCTAssertEqual(world.materialPreflightState, state); XCTAssertEqual(constructions, 0)
        XCTAssertFalse(world.provenancePhaseEvents.contains { $0.hasPrefix("spawn_prewarm_") })
        for (index, id) in ids.enumerated() {
            let body = try XCTUnwrap(world.body(of: id)), gas = try XCTUnwrap(world.gasNetwork(of: id))
            XCTAssertEqual(preflightOwnerSnapshot(body, gas), before[index])
            // Existing fail-stop cleanup deliberately invalidates derived material targets.
            XCTAssertNil(body.localMaterialTargetCache.area); XCTAssertTrue(body.localMaterialTargetCache.lengths.isEmpty)
        }
        XCTAssertThrowsError(try world.step(realElapsed: 0, obstacles: obstacles, commands: [])) {
            XCTAssertEqual(($0 as? WorldStepFailure)?.reason, failure.reason)
        }
        XCTAssertEqual(world.materialPreflightState, state)
    }
    func testMixedSoftnessReplacementRefusesBeforeRetirement() throws {
        try assertMaterialReplacementPreflightPreservesOwners(archiveReplacement: false)
    }
    func testMaterialArchiveReplacementRefusesBeforeRetirement() throws {
        try assertMaterialReplacementPreflightPreservesOwners(archiveReplacement: true)
    }
}
#endif

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
extension OrdinaryLocalMaterialBirthTests {
    func testScaleAwareReserveArithmeticAllFamilies() throws {
        let root = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_MATERIAL_RESOURCES"]))
        let cases: [(String, NC7LegacyGeometryAdapter.CompatibilityPolicy, Int, Int)] = [
            ("round", .current1xSingleBodyV1, 62, 62), ("heart", .heartCurrent1xSingleBodyV1, 57, 57),
            ("bunny", .bunnyCurrent1xSingleBodyV1, 60, 60), ("rabbit-cookie", .rabbitCookieCurrent1xSingleBodyV1, 59, 57),
            ("notes", .notesCurrent1xSingleBodyV1, 61, 65)]
        let scales: [Double] = [0.0625, 0.0625.nextUp, 0.1, 0.25, 0.3, 0.5, 0.75,
            1.0.nextDown, 1, 1.0.nextUp, Double(Float(1).nextUp), Double.pi, 4, 8, 15.9, 16.0.nextDown, 16]
        var checked = 0
        for (family, policy, rightJoin, leftJoin) in cases {
            let r = try LocalNeckMaterialRecipe.prepare(indexData: Data(contentsOf: root.appendingPathComponent("NC7/accepted-index.json")),
                resourceData: Data(contentsOf: root.appendingPathComponent("NC7/assets/\(family).nc7geometry.json")), family: family, policy: policy)
            let a = r.sourceBoundAsset, n = a.vertexCount
            let edges = Array(2..<rightJoin) + Array((n - 1 - leftJoin)..<(n - 3))
            for s in scales {
                let reserve = try LocalNeckMaterialRecipe.reserve(sizeScale: s)
                XCTAssertEqual(reserve.bitPattern, (0.00005 * s).bitPattern)
                XCTAssertLessThan(s * 0x1p-23, reserve)
                try r.validateConstruction(.init(registeredAsset: a, sizeScale: s, law: .calibrated))
                let d = a.keyframes.deflated.map { $0 * s }, standard = a.keyframes.standard.map { $0 * s }, x = a.keyframes.max.map { $0 * s }
                for edge in edges {
                    let next = (edge + 1) % n
                    let dl = d[edge].distance(to: d[next]), nl = standard[edge].distance(to: standard[next]), xl = x[edge].distance(to: x[next])
                    let old = nl / BalloonCalibration.lambdaStd
                    let right = edge < rightJoin, row = right ? Double(edge) + 0.5 : Double(n) - 1.5 - Double(edge)
                    let join = Double(right ? rightJoin : leftJoin), t = min(max((row - 22) / (join - 22), 0), 1)
                    let smooth = t * t * (3 - 2 * t), seed = min(dl * (1 - smooth) + old * smooth, nl)
                    func floatLength(_ f: [Vector2]) -> Double {
                        Vector2(x: Double(Float(f[edge].x)), y: Double(Float(f[edge].y))).distance(to:
                            Vector2(x: Double(Float(f[next].x)), y: Double(Float(f[next].y))))
                    }
                    let endpoint = max(max(dl, max(nl, xl)), max(floatLength(d), max(floatLength(standard), floatLength(x))))
                    let capLambda = 0.999 * LatexLaw.calibrated.lambdaMax
                    let rest = max(seed, max(endpoint / (0.95 * capLambda), (endpoint + reserve) / capLambda) * (1 + 1e-12))
                    let cap = capLambda * rest
                    XCTAssertGreaterThan(rest, 0); XCTAssertLessThanOrEqual(rest, nl)
                    XCTAssertLessThanOrEqual(rest, 1.30 * max(dl, old))
                    XCTAssertGreaterThanOrEqual(cap - endpoint, max(reserve, 0.05 * cap)); checked += 1
                }
            }
        }
        XCTAssertEqual(checked, 580 * scales.count)
        for invalid in [Double(0.0625).nextDown, Double(16.0).nextUp, 0, -1, Double.nan, Double.infinity] {
            XCTAssertThrowsError(try LocalNeckMaterialRecipe.reserve(sizeScale: invalid))
        }
        print("SCALE_ARITHMETIC samples=\(checked) families=5 no_owner_or_physics=true")
    }

    private var scaleObstacles: ObstacleSnapshot {
        ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1,
            frame: BoardRect(x: 0, y: 0, width: 64, height: 64))], windows: [])
    }
    private func scaleBirthCommands(_ asset: BalloonMeshAsset, base: Double) -> [WorldCommand] {
        [.registerMesh(asset), .setNextGas(species: .air),
         .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 1, replaceAll: false)),
         .positionedBirth(shape: .round, color: .ice, placement: .init(position: .init(x: 32, y: 32),
            layer: .normal, neckSoftnessDefault: 50, sizeScale: base)), .ordinaryCommandFence(revision: 1)]
    }
    func testFreshFactoryScaleEndpointsPreserveReferenceAndMass() throws {
        let r = try recipe()
        for scale in [0.0625, 16.0] {
            let (ordinary, ordinaryGas) = try MeshInstantiation.makeBalloon(asset: r.sourceBoundAsset, sizeScale: scale)
            let expected = try r.prepareForInstallation(ordinary, sizeScale: scale)
            var phases: [String] = []
            let (body, gas) = try MeshInstantiation.makeBalloon(asset: r.sourceBoundAsset, law: .calibrated,
                conductanceScale: 1, initialSpecies: .air, sizeScale: scale, materialPolicy: .authenticatedLocalNeck(r),
                constructionObserver: { phase, fresh, freshGas in
                    phases.append(phase); XCTAssertEqual(fresh.provenanceCommittedGeneration, 0)
                    if phase == "installed_before_seal" {
                        XCTAssertEqual(fresh.restEdgeLengths, expected.rest)
                        XCTAssertEqual(fresh.regions[0].localMaterialReference, LocalNeckThermodynamicReference(ordinary.regions[0]))
                        XCTAssertEqual(freshGas.standardMolesPerChamber, ordinaryGas.standardMolesPerChamber)
                        XCTAssertEqual(freshGas.mixtures, ordinaryGas.mixtures)
                    }
                })
            XCTAssertEqual(phases, ["before_preparation", "before_installation", "installed_before_seal"])
            XCTAssertEqual(body.localNeckMaterialSizeScale, scale)
            XCTAssertEqual(body.localNeckReservePolicy, LocalNeckMaterialRecipe.scalePolicyIdentity)
            XCTAssertEqual(body.keyframeSet, ordinary.keyframeSet)
            XCTAssertEqual(body.latexMass, PhysicsConstants.latexMass)
            XCTAssertEqual(body.latexMassPerVertex.reduce(0,+), PhysicsConstants.latexMass, accuracy: 1e-14)
            XCTAssertTrue(body.masses.allSatisfy { $0.isFinite && $0 > 0 })
            XCTAssertTrue(gas.balloon === body); XCTAssertGreaterThan(body.provenanceCommittedGeneration, 0)
            for edge in 0..<body.vertexCount where !expected.localEdges.contains(edge) {
                XCTAssertEqual(body.restEdgeLengths[edge], ordinary.restEdgeLengths[edge])
            }
        }
    }
    func testAuthenticSizeRangeResizeStocksAndOwners() throws {
        let r = try recipe()
        for (base, multipliers) in [(0.25, [0.25, 4.0, 1.0]), (4.0, [4.0, 0.25, 1.0])] {
            let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
            world.provenanceFailureInjector = { _, _ in nil }
            let born = try world.step(realElapsed: 0, obstacles: scaleObstacles, commands: scaleBirthCommands(r.sourceBoundAsset, base: base))
            let id = try XCTUnwrap(born.balloons.first?.id)
            XCTAssertEqual(world.provenancePhaseEvents.filter { $0.hasPrefix("spawn_prewarm_") },
                ["spawn_prewarm_0", "spawn_prewarm_1", "spawn_prewarm_2", "spawn_prewarm_3"])
            let originalGas = try XCTUnwrap(world.gasNetwork(of: id)), ci = try XCTUnwrap(originalGas.chamberIndices.first)
            // Test-owned stock fixture. This is resize accounting, not a water-admission/load claim.
            var mixture = originalGas.mixtures[ci]
            mixture.moles = mixture.moles.map { $0 * 1.1 }
            mixture.liquidVolume = 0.1 * originalGas.targetVolume(chamber: ci, target: .standard)
            originalGas.setMixture(mixture, chamber: ci)
            originalGas.rampTotal(to: .standard, species: .air, duration: 1, env: world.currentEnvironment)
            XCTAssertLessThan(originalGas.pendingMoles, 0); XCTAssertLessThan(originalGas.pendingLiquidVolume, 0)
            originalGas.autoInflateEnabled = true; originalGas.autoInflateSpecies = .helium
            var previousScale = base
            for multiplier in multipliers {
                let oldBody = try XCTUnwrap(world.body(of: id)), oldGas = try XCTUnwrap(world.gasNetwork(of: id))
                let oldMix = oldGas.mixtures, oldPendingMoles = oldGas.pendingMoles, oldPendingLiquid = oldGas.pendingLiquidVolume
                let oldMoles = oldGas.standardMolesPerChamber[ci], oldVolume = oldGas.targetVolume(chamber: ci, target: .standard)
                let positions = oldBody.positions, velocities = oldBody.velocities, center = oldBody.centroid
                let scale = base * multiplier, factor = scale / previousScale
                let frame = try world.step(realElapsed: 0, obstacles: scaleObstacles, commands: [.setSizeMultiplier(id: id, value: multiplier)])
                let body = try XCTUnwrap(world.body(of: id)), gas = try XCTUnwrap(world.gasNetwork(of: id))
                XCTAssertFalse(body === oldBody); XCTAssertFalse(gas === oldGas); XCTAssertTrue(gas.balloon === body)
                XCTAssertEqual(frame.balloons.map(\.id), [id]); XCTAssertEqual(body.localNeckMaterialSizeScale, scale)
                XCTAssertEqual(body.localNeckReservePolicy, LocalNeckMaterialRecipe.scalePolicyIdentity)
                XCTAssertEqual(body.positions, positions.map { center + ($0 - center) * factor }); XCTAssertEqual(body.velocities, velocities)
                let moleFactor = gas.standardMolesPerChamber[ci] / oldMoles
                let volumeFactor = gas.targetVolume(chamber: ci, target: .standard) / oldVolume
                XCTAssertEqual(gas.mixtures[ci].moles, oldMix[ci].moles.map { $0 * moleFactor })
                XCTAssertEqual(gas.mixtures[ci].liquidVolume, oldMix[ci].liquidVolume * volumeFactor)
                XCTAssertEqual(gas.pendingMoles, oldPendingMoles * moleFactor, accuracy: abs(oldPendingMoles * moleFactor) * 1e-12)
                XCTAssertEqual(gas.pendingLiquidVolume, oldPendingLiquid * volumeFactor, accuracy: abs(oldPendingLiquid * volumeFactor) * 1e-12)
                XCTAssertTrue(gas.autoInflateEnabled); XCTAssertEqual(gas.autoInflateSpecies, .helium)
                XCTAssertEqual(body.latexMass, PhysicsConstants.latexMass)
                XCTAssertEqual(body.latexMassPerVertex.reduce(0,+), PhysicsConstants.latexMass, accuracy: 1e-14)
                XCTAssertTrue(body.masses.allSatisfy { $0.isFinite && $0 > 0 })
                XCTAssertGreaterThan(body.provenanceCommittedGeneration, 0); XCTAssertNil(body.provenanceFailureReason)
                previousScale = scale
            }
            XCTAssertEqual(previousScale, base)
            print("SCALE_RESIZE base=\(base) sizes=\(multipliers.map { base * $0 }) fixed_latex_mass=true exact_stock_ratios=true")
        }
    }
    func testGlobalSoftnessEndpointsRetainOrdinaryModes() throws {
        let r = try recipe()
        for softness in [0.0, 100.0] {
            var s = settings(); s.softness = softness
            let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
            world.provenanceFailureInjector = { _, _ in nil }
            let frame = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands(r.sourceBoundAsset))
            XCTAssertEqual(frame.balloons.count, 1)
            let state = world.materialGlobalOptions
            XCTAssertEqual(state.softness, softness); XCTAssertEqual(state.isRigid, softness == 0)
            XCTAssertEqual(state.tensionScale, softness == 0 ? 1 : 0)
            XCTAssertEqual(state.beta, softness == 0 ? 1 : SoftnessMapping.shapeMatchingBeta(100))
            XCTAssertEqual(world.provenancePhaseEvents.filter { $0.hasPrefix("spawn_prewarm_") },
                ["spawn_prewarm_0", "spawn_prewarm_1", "spawn_prewarm_2", "spawn_prewarm_3"])
            let body = try XCTUnwrap(world.body(of: try XCTUnwrap(frame.balloons.first?.id)))
            XCTAssertEqual(body.latexMass, PhysicsConstants.latexMass); XCTAssertNil(body.provenanceFailureReason)
            // Live settings retain the original transition rather than an instantaneous mode rewrite.
            var next = s; next.softness = 50
            _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.applySettings(next)])
            XCTAssertEqual(world.settings.softness, 50); XCTAssertEqual(world.materialGlobalOptions.softness, softness)
            if softness == 100 {
                let id = try XCTUnwrap(frame.balloons.first?.id), gas = try XCTUnwrap(world.gasNetwork(of: id))
                let before = preflightOwnerSnapshot(body, gas), queued = world.materialPreflightState
                var invalid = next; invalid.softness = 101
                XCTAssertThrowsError(try world.step(realElapsed: 0, obstacles: obstacles, commands: [.applySettings(invalid)])) {
                    XCTAssertTrue(($0 as? OrdinaryMaterialCommandFailure)?.reason.contains("unsupportedControl") == true)
                    XCTAssertTrue(($0 as? OrdinaryMaterialCommandFailure)?.reason.contains("global softness outside ordinary range") == true)
                }
                XCTAssertEqual(world.settings, next); XCTAssertEqual(world.materialPreflightState, queued)
                XCTAssertTrue(world.body(of: id) === body); XCTAssertTrue(world.gasNetwork(of: id) === gas)
                XCTAssertEqual(preflightOwnerSnapshot(body, gas), before)
                XCTAssertEqual(body.localNeckMaterialSizeScale, 1)
                XCTAssertEqual(body.localNeckReservePolicy, LocalNeckMaterialRecipe.scalePolicyIdentity)
            }
        }
    }
}
#endif

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
extension OrdinaryLocalMaterialBirthTests {
    func archiveRequest(_ b: BalloonSnapshot, descriptor: OrdinaryMaterialArchive?) throws -> WorldCommand {
        .restoreBalloon(shape: b.shape, color: b.color, position: .init(x: Double(b.centroid.x), y: Double(b.centroid.y)),
            fill: b.fillRatio, species: b.dominantSpecies, tied: b.nozzle.isTied,
            autoInflating: b.isAutoInflating, layer: b.layer, decor: b.decor,
            layerIsExplicit: b.layerIsExplicit, retreatDisabled: b.retreatDisabled,
            neckSoftnessOverride: b.neckSoftnessOverride, neckSoftnessDefault: b.neckSoftnessDefault,
            sizeScale: b.sizeScale, sizeMultiplier: b.sizeMultiplier,
            ordinaryGasArchive: try XCTUnwrap(b.ordinaryGasArchive), ordinaryMaterialArchive: descriptor)
    }
    func archiveBatch(_ asset: BalloonMeshAsset, _ request: WorldCommand) -> [WorldCommand] {
        [.registerMesh(asset), .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .archive,
            requestedCount: 1, replaceAll: false)), request, .ordinaryCommandFence(revision: 1)]
    }
    func testVersionedMaterialArchiveIdentityControls() throws {
        let r = try recipe(), good = r.archiveIdentity
        try good.validate(shape: .round, sizeScale: 1, sizeMultiplier: 1, effectiveNeckSoftness: 50)
        let bytes = try JSONEncoder().encode(good)
        XCTAssertEqual(try JSONDecoder().decode(OrdinaryMaterialArchive.self, from: bytes), good)
        var bad: [OrdinaryMaterialArchive] = []
        var x = good; x.schemaVersion = 2; bad.append(x)
        x = good; x.recipeIdentity += "/other"; bad.append(x)
        x = good; x.family = "heart"; bad.append(x)
        x = good; x.resourceSHA256 = String(repeating: "0", count: 64); bad.append(x)
        x = good; x.scalePolicyIdentity += "/other"; bad.append(x)
        x = good; x.constitutiveLawIdentity = "neoHookean"; bad.append(x)
        for value in bad {
            XCTAssertThrowsError(try value.validate(shape: .round, sizeScale: 1, sizeMultiplier: 1, effectiveNeckSoftness: 50)) {
                XCTAssertEqual($0 as? OrdinaryMaterialArchive.Failure, .unsupportedIdentity)
            }
        }
        XCTAssertThrowsError(try good.validate(shape: .round, sizeScale: 17, sizeMultiplier: 1, effectiveNeckSoftness: 50))
        XCTAssertThrowsError(try good.validate(shape: .round, sizeScale: 1, sizeMultiplier: 1, effectiveNeckSoftness: 49))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        object.removeValue(forKey: "resourceSHA256")
        XCTAssertThrowsError(try JSONDecoder().decode(OrdinaryMaterialArchive.self,
            from: JSONSerialization.data(withJSONObject: object)))
    }
    func testMaterialArchiveFreshOwnedRestoreAndResize() throws {
        let r = try recipe(), policy: [BalloonShape: OrdinaryBirthMaterialPolicy] = [.round: .authenticatedLocalNeck(r)]
        let origin = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: policy)
        let first = try origin.step(realElapsed: 0, obstacles: obstacles, commands: commands(r.sourceBoundAsset, size: 0.5))
        let oldID = try XCTUnwrap(first.balloons.first?.id), oldBody = try XCTUnwrap(origin.body(of: oldID))
        let oldGas = try XCTUnwrap(origin.gasNetwork(of: oldID))
        XCTAssertEqual(oldGas.pendingLiquidVolume, 0); XCTAssertEqual(oldGas.pendingMoles, 0)
        // Fixture creates no puff command; existing instantaneous gas inventory only.
        let ci = try XCTUnwrap(oldGas.chamberIndices.first)
        var mixture = oldGas.mixtures[ci]; let total = mixture.totalMoles
        mixture.moles = [0.8 * total, 0.2 * total, 0, 0]; oldGas.setMixture(mixture, chamber: ci)
        oldGas.autoInflateSpecies = .helium; oldGas.autoInflateEnabled = true
        let captured = try origin.step(realElapsed: 0, obstacles: obstacles, commands: [])
        let saved = try XCTUnwrap(captured.balloons.first)
        XCTAssertEqual(saved.ordinaryMaterialArchive, r.archiveIdentity)
        let archived = try JSONDecoder().decode(OrdinaryMaterialArchive.self,
            from: JSONEncoder().encode(try XCTUnwrap(saved.ordinaryMaterialArchive)))
        let restored = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7), birthMaterialPolicies: policy)
        var installed = 0
        restored.materialBirthConstructionObserver = { phase, body, _ in
            if phase == "installed_before_seal" {
                installed += 1; XCTAssertEqual(body.provenanceCommittedGeneration, 0)
                XCTAssertEqual(body.ordinaryMaterialArchive, archived)
            }
        }
        restored.provenanceFailureInjector = { _, _ in nil }
        let result = try restored.step(realElapsed: 0, obstacles: obstacles,
            commands: archiveBatch(r.sourceBoundAsset, try archiveRequest(saved, descriptor: archived)))
        XCTAssertEqual(installed, 2) // Unpublished topology owner plus actual new owner.
        XCTAssertEqual(restored.provenancePhaseEvents.filter { $0.hasPrefix("spawn_prewarm_") },
            ["spawn_prewarm_0", "spawn_prewarm_1", "spawn_prewarm_2", "spawn_prewarm_3"])
        let id = try XCTUnwrap(result.balloons.first?.id), body = try XCTUnwrap(restored.body(of: id))
        let gas = try XCTUnwrap(restored.gasNetwork(of: id))
        XCTAssertFalse(body === oldBody); XCTAssertFalse(gas === oldGas)
        XCTAssertEqual(body.ordinaryMaterialArchive, archived); XCTAssertEqual(body.restEdgeLengths, oldBody.restEdgeLengths)
        XCTAssertEqual(body.regions.map(\.localMaterialReference), oldBody.regions.map(\.localMaterialReference))
        XCTAssertEqual(gas.ordinaryArchive, oldGas.ordinaryArchive)
        XCTAssertEqual(body.latexMass, PhysicsConstants.latexMass)
        XCTAssertEqual(body.latexMassPerVertex.reduce(0,+), PhysicsConstants.latexMass, accuracy: 1e-14)
        XCTAssertNil(body.provenanceFailureReason); XCTAssertGreaterThan(body.provenanceCommittedGeneration, 0)
        let previousStandard = gas.standardMolesPerChamber, previous = gas.mixtures
        _ = try restored.step(realElapsed: 0, obstacles: obstacles, commands: [.setSizeMultiplier(id: id, value: 2)])
        let resized = try XCTUnwrap(restored.body(of: id)), resizedGas = try XCTUnwrap(restored.gasNetwork(of: id))
        XCTAssertFalse(resized === body); XCTAssertEqual(resized.ordinaryMaterialArchive, archived)
        XCTAssertEqual(resized.latexMass, PhysicsConstants.latexMass)
        for i in gas.chamberIndices {
            let ratio = resizedGas.standardMolesPerChamber[i] / previousStandard[i]
            XCTAssertEqual(resizedGas.mixtures[i].moles, previous[i].moles.map { $0 * ratio })
        }
    }
    func testLegacyArchiveRemainsOrdinaryThroughMaterialDefaultResize() throws {
        let r = try recipe(), origin = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7))
        let first = try origin.step(realElapsed: 0, obstacles: obstacles, commands: commands(r.sourceBoundAsset))
        let saved = try XCTUnwrap(first.balloons.first); XCTAssertNil(saved.ordinaryMaterialArchive)
        let restored = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        var materialConstructions = 0
        restored.materialBirthConstructionObserver = { _, _, _ in materialConstructions += 1 }
        let result = try restored.step(realElapsed: 0, obstacles: obstacles,
            commands: archiveBatch(r.sourceBoundAsset, try archiveRequest(saved, descriptor: nil)))
        let id = try XCTUnwrap(result.balloons.first?.id), body = try XCTUnwrap(restored.body(of: id))
        XCTAssertNil(body.localNeckMaterialIdentity); XCTAssertNil(body.ordinaryMaterialArchive)
        XCTAssertEqual(try XCTUnwrap(restored.gasNetwork(of: id)).ordinaryArchive, try XCTUnwrap(saved.ordinaryGasArchive))
        _ = try restored.step(realElapsed: 0, obstacles: obstacles, commands: [.setSizeMultiplier(id: id, value: 2)])
        let resized = try XCTUnwrap(restored.body(of: id))
        XCTAssertFalse(resized === body); XCTAssertNil(resized.localNeckMaterialIdentity)
        XCTAssertNil(resized.ordinaryMaterialArchive); XCTAssertEqual(materialConstructions, 0)
    }
    func testMaterialArchiveWithoutRegisteredRecipeRefusesBeforeConstruction() throws {
        let r = try recipe(), world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 7))
        let (_, gas) = try MeshInstantiation.makeBalloon(asset: r.sourceBoundAsset)
        let request = WorldCommand.restoreBalloon(shape: .round, color: .ice, position: .init(x: 2,y: 2), fill: 1,
            species: .air, tied: true, autoInflating: false, layer: .normal,
            neckSoftnessDefault: 50, sizeScale: 1, sizeMultiplier: 1,
            ordinaryGasArchive: gas.ordinaryArchive, ordinaryMaterialArchive: r.archiveIdentity)
        try assertNoPublication(world, commands: archiveBatch(r.sourceBoundAsset, request), reason: "unsupportedIdentity")
    }
    func testGasOnlyArchiveRejectsCurrentLiquidAndOmitsPendingOperations() throws {
        let r = try recipe(), (_, gas) = try r.makeBalloon()
        var inventory = gas.ordinaryArchive
        inventory.mixtures[0].liquidVolume = 1e-6
        XCTAssertThrowsError(try inventory.validate())
        XCTAssertEqual(inventory.mixtures[0].liquidVolume, 1e-6)
        let ci = try XCTUnwrap(gas.chamberIndices.first)
        var excess = gas.mixtures[ci]; excess.moles = excess.moles.map { $0 * 1.1 }
        gas.setMixture(excess, chamber: ci)
        let before = gas.ordinaryArchive
        gas.rampTotal(to: .standard, species: .air, duration: 1, env: .standardAir)
        XCTAssertLessThan(gas.pendingMoles, 0)
        XCTAssertEqual(gas.ordinaryArchive, before) // Future ramp deliberately absent, not persisted.
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(before)) as? [String: Any])
        XCTAssertNil(json["ramps"]); XCTAssertNil(json["pendingLiquidVolume"])
    }
}
#endif
