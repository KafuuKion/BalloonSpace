import Foundation
import XCTest
@testable import BalloonCore

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
/// SOURCE-ONLY pending independent review and authorized actual-Core compilation.
/// These use real World/recipe/factory, not the detached synthetic codec fixture.
final class SelectedDryColdInventoryTests: XCTestCase {
    private func recipe(_ family:String) throws -> LocalNeckMaterialRecipe {
        let root=try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"])
        let base=URL(fileURLWithPath:root)
        let policy:NC7LegacyGeometryAdapter.CompatibilityPolicy
        switch family {
        case "round": policy = .current1xSingleBodyV1
        case "heart": policy = .heartCurrent1xSingleBodyV1
        case "bunny": policy = .bunnyCurrent1xSingleBodyV1
        case "rabbit-cookie": policy = .rabbitCookieCurrent1xSingleBodyV1
        case "notes": policy = .notesCurrent1xSingleBodyV1
        default: throw SelectedDryColdFailure.refused("unsupported test family")
        }
        return try LocalNeckMaterialRecipe.prepare(
            indexData:Data(contentsOf:base.appendingPathComponent("NC7/accepted-index.json")),
            resourceData:Data(contentsOf:base.appendingPathComponent("NC7/assets/\(family).nc7geometry.json")),
            family:family,policy:policy)
    }
    private struct Fixture {
        let world:PhysicsWorld
        let recipe:LocalNeckMaterialRecipe
        let id:BalloonID
        let obstacles:ObstacleSnapshot
    }
    private func born(_ family:String = "round") throws -> Fixture {
        let recipe=try recipe(family), shape=try XCTUnwrap(BalloonShape(rawValue:family))
        var config=PhysicsSettings();config.gravity=0;config.softness=50
        config.skinLeakEnabled=false;config.nozzleLeakEnabled=false
        config.globalSizeScale=1;config.shapeSizeScale=[:]
        config.overInflationRecoverySlider=0
        let world=PhysicsWorld(settings:config,rng:RandomSource(seed:7),
            birthMaterialPolicies:[shape:.authenticatedLocalNeck(recipe)],
            selectedDryReferenceBirths:true,selectedEmptyExperimentPolicy:.completionInstantaneous,
            selectedPresetInflationExperimentPolicy:.quinticCompensatedFromEmpty)
        let obstacles=ObstacleSnapshot(timestamp:0,displays:[DisplayRegion(id:1,frame:BoardRect(x:0,y:0,width:4,height:4))],windows:[])
        let snapshot=try world.step(realElapsed:0,obstacles:obstacles,commands:[
            .registerMesh(recipe.sourceBoundAsset),.setNextGas(species:.air),
            .ordinaryBeginBirthBatch(.init(revision:1,purpose:.birth,requestedCount:1,replaceAll:false)),
            .positionedBirth(shape:shape,color:.ice,placement:.init(position:.init(x:2,y:2),layer:.normal,neckSoftnessDefault:50,sizeScale:1)),
            .ordinaryCommandFence(revision:1)])
        return Fixture(world:world,recipe:recipe,id:try XCTUnwrap(snapshot.balloons.first?.id),obstacles:obstacles)
    }
    private func restored(_ value:SelectedDryColdInventoryArchive,_ f:Fixture) throws -> (SoftBalloon,GasNetwork) {
        let (env,options)=try f.world.selectedColdConstructionContext()
        return try MeshInstantiation.makeSelectedDryBalloon(asset:f.recipe.sourceBoundAsset,recipe:f.recipe,
            sizeScale:value.descriptor.sizeScale,localNeckSoftness:value.effectiveSoftness,env:env,options:options,
            emptyExperimentPolicy:try XCTUnwrap(.init(rawValue:value.emptyPolicy)),
            presetInflationExperimentPolicy:try XCTUnwrap(.init(rawValue:value.onsetPolicy)),restoringColdInventory:value)
    }
    private func altered(_ value:SelectedDryColdInventoryArchive,_ edit:(inout [String:Any])->Void) throws -> SelectedDryColdInventoryArchive {
        var object=try XCTUnwrap(JSONSerialization.jsonObject(with:value.encoded()) as? [String:Any])
        edit(&object)
        return try .decode(JSONSerialization.data(withJSONObject:object,options:.sortedKeys))
    }
    private func verify(_ value:SelectedDryColdInventoryArchive,_ f:Fixture) throws {
        let decoded=try SelectedDryColdInventoryArchive.decode(value.encoded())
        XCTAssertEqual(decoded,value)
        let (body,gas)=try restored(decoded,f)
        XCTAssertNotEqual(body.provenanceIncarnation,try XCTUnwrap(f.world.body(of:f.id)).provenanceIncarnation)
        let recaptured=try gas.captureSelectedColdInventory(sizeMultiplier:decoded.sizeMultiplier.value,
            neckDefault:decoded.neckDefault.value,neckOverride:decoded.neckOverride?.value,
            emptyPolicy:try XCTUnwrap(.init(rawValue:decoded.emptyPolicy)),
            onsetPolicy:try XCTUnwrap(.init(rawValue:decoded.onsetPolicy)))
        XCTAssertEqual(recaptured,decoded)
        XCTAssertEqual(body.isTied,decoded.tied)
        XCTAssertTrue(body.velocities.allSatisfy { $0 == .zero })
        XCTAssertFalse(gas.hasCompletedCurrentSelectedEmptyCommand)
        XCTAssertEqual(try gas.ordinaryFluidPendingRampCount(),0)
        // Capturing validates the new owner's committed root; the wire value
        // intentionally has no owner token, UUID or contact certificate field.
        _=try body.selectedColdCaptureIdentity()
        let (env,options)=try f.world.selectedColdConstructionContext()
        try gas.updateChecked(dt:PhysicsWorld.substepDuration,env:env,settings:f.world.settings,
            tensionScale:options.tensionScale,nozzleOpen:!body.isTied)
        try body.substep(dt:PhysicsWorld.substepDuration,env:env,options:options)
        _=try body.selectedColdCaptureIdentity()
    }
    func testRoundEmptyNormalMaximumAndIntermediateInventory() throws { try inventoryCases(["round"]) }
    func testFiveFamiliesEmptyNormalMaximumAndIntermediateInventory() throws {
        try inventoryCases(["round","heart","bunny","rabbit-cookie","notes"])
    }
    private func inventoryCases(_ families:[String]) throws {
        for family in families {
            let f=try born(family), original=try f.world.captureSelectedDryColdInventory(f.id)
            let (env,options)=try f.world.selectedColdConstructionContext()
            let (_,gas)=try MeshInstantiation.makeSelectedDryBalloon(asset:f.recipe.sourceBoundAsset,recipe:f.recipe,
                env:env,options:options,emptyExperimentPolicy:.completionInstantaneous,
                presetInflationExperimentPolicy:.quinticCompensatedFromEmpty)
            for fraction in [1.0,0.0,2.0,0.375,1.375,1e-9] {
                let value=try altered(original) { object in
                    object["inventories"]=original.regionNames.indices.map { i -> [String] in
                        let normal=gas.standardMolesPerChamber[i], maximum=gas.maxMolesPerChamber[i]
                        let m=fraction<=1 ? normal*fraction : normal+(maximum-normal)*(fraction-1)
                        return [m*0.25,m*0.5,m*0.125,m*0.125].map { String(format:"%016llx",$0.bitPattern) }
                    }
                }
                do {
                    try verify(value,f)
                    print("COLD_CASE_PASS family=\(family) stockCoordinate=\(fraction)")
                }
                catch {
                    print("COLD_FIRST_FAILURE family=\(family) stockCoordinate=\(fraction) reason=\(error)")
                    print("COLD_FIRST_FAILURE_ARCHIVE="+String(data:try value.encoded(),encoding:.utf8)!)
                    throw error
                }
            }
        }
    }
    func testTieInletAndRawNeckControlPreservation() throws {
        let f=try born(),original=try f.world.captureSelectedDryColdInventory(f.id)
        for tied in [false,true] { for enabled in [false,true] { for inlet in SelectedDryColdInventoryArchive.species {
            let value=try altered(original) { object in
                object["tied"]=tied;object["autoInflateEnabled"]=enabled;object["autoInflateSpeciesID"]=inlet
                // Effective material softness remains 50 while raw override is retained.
                object["neckDefault"]=String(format:"%016llx",Double(25).bitPattern)
                object["neckOverride"]=String(format:"%016llx",Double(50).bitPattern)
            }
            try verify(value,f)
        } } }
    }
    func testPendingRampCancelledWithoutGrantingRemainderOrLosingCurrentStock() throws {
        let f=try born(), value=try f.world.captureSelectedDryColdInventory(f.id)
        let (body,gas)=try restored(value,f)
        gas.rampTotal(to:.maximum,species:.helium,duration:1,env:f.world.currentEnvironment)
        XCTAssertGreaterThan(try gas.ordinaryFluidPendingRampCount(),0)
        let pending=try gas.captureSelectedColdInventory(sizeMultiplier:1,neckDefault:50,neckOverride:nil,
            emptyPolicy:.completionInstantaneous,onsetPolicy:.quinticCompensatedFromEmpty)
        XCTAssertEqual(pending.inventories,value.inventories)
        try verify(pending,f)
        _=body
    }
    func testMalformedVersionUnknownDuplicateNonfiniteAndSpeciesRejected() throws {
        let f=try born(),value=try f.world.captureSelectedDryColdInventory(f.id)
        let edits: [(inout [String:Any])->Void] = [
            { $0["schemaVersion"]=2 }, { $0["owner"]="forged" },
            { $0["sizeMultiplier"]="7ff0000000000000" }, { $0["autoInflateSpeciesID"]="water" },
            { $0["speciesIDs"]=["helium","air","hydrogen","carbonDioxide"] },
            { $0["chamberIndices"]=[-1] }
        ]
        for edit in edits { XCTAssertThrowsError(try altered(value,edit)) }
        let text=String(data:try value.encoded(),encoding:.utf8)!
        XCTAssertThrowsError(try SelectedDryColdInventoryArchive.decode(Data(text.replacingOccurrences(of:"\"schemaVersion\":1",with:"\"schemaVersion\":1.0").utf8)))
        XCTAssertThrowsError(try SelectedDryColdInventoryArchive.decode(Data(("{\"schemaVersion\":1,"+text.dropFirst()).utf8)))
    }
    func testFreshRecipeRejectsForgedSelectedIdentity() throws {
        let f=try born(),value=try f.world.captureSelectedDryColdInventory(f.id)
        let forged=try altered(value) { $0["selectedIdentity"]="forged-selected-identity" }
        XCTAssertThrowsError(try restored(forged,f))
    }
    func testColdSeedRefusesPublishedOwnerBeforeMutation() throws {
        let f=try born(),body=try XCTUnwrap(f.world.body(of:f.id))
        let beforeQ=body.positions,beforePrevious=body.previousPositions,beforeV=body.velocities
        let beforeIncarnation=body.provenanceIncarnation
        let before=try f.world.captureSelectedDryColdInventory(f.id)
        let (env,options)=try f.world.selectedColdConstructionContext()
        XCTAssertThrowsError(try body.prepareSelectedColdInventorySeed(env:env,options:options))
        XCTAssertEqual(body.positions,beforeQ)
        XCTAssertEqual(body.previousPositions,beforePrevious)
        XCTAssertEqual(body.velocities,beforeV)
        XCTAssertEqual(body.provenanceIncarnation,beforeIncarnation)
        XCTAssertEqual(try f.world.captureSelectedDryColdInventory(f.id),before)
    }
    func testHeartPositiveFallbackRetainsPositiveTargetAndStock() throws {
        let f=try born("heart"),original=try f.world.captureSelectedDryColdInventory(f.id)
        let normal=try XCTUnwrap(f.world.gasNetwork(of:f.id)).standardMoles
        let stock=normal*1e-9
        let value=try altered(original) { object in
            object["inventories"]=original.regionNames.indices.map { i -> [String] in
                let amount=original.chamberIndices.contains(i) ? stock:0
                return [amount*0.25,amount*0.5,amount*0.125,amount*0.125].map { String(format:"%016llx",$0.bitPattern) }
            }
        }
        let (body,gas)=try restored(value,f)
        XCTAssertGreaterThan(gas.totalMoles,0)
        XCTAssertNil(body.regions[0].selectedDryEmptyMeasurement)
        let target=try XCTUnwrap(body.regions[0].selectedDryTarget)
        let binding=try XCTUnwrap(body.regions[0].selectedDryBinding)
        XCTAssertGreaterThan(target.area,binding.evaluator.deflatedArea.hi)
        XCTAssertFalse(gas.hasCompletedCurrentSelectedEmptyCommand)
        XCTAssertEqual(try gas.ordinaryFluidPendingRampCount(),0)
        let recaptured=try gas.captureSelectedColdInventory(sizeMultiplier:value.sizeMultiplier.value,
            neckDefault:value.neckDefault.value,neckOverride:value.neckOverride?.value,
            emptyPolicy:.completionInstantaneous,onsetPolicy:.quinticCompensatedFromEmpty)
        XCTAssertEqual(recaptured,value)
    }
}
#endif
