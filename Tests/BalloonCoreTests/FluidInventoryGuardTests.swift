#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import XCTest
@testable import BalloonCore

extension FluidStartupTests {
    func collapsed() throws -> BalloonInstance {
        let recipe = try recipe()
        let (body, gas) = try MeshInstantiation.makeBalloon(asset: recipe.sourceBoundAsset, sizeScale: 0.75)
        try body.beginExplicitRebuild(reason: "inventory_guard_finite_collapse_fixture")
        let center = body.centroid
        body.setPositions(body.positions.map { center + ($0 - center) * 0.05 }, resetVelocity: true)
        try body.sealColdProvenance(reason: "inventory_guard_finite_collapse_fixture")
        XCTAssertTrue(body.isUnrecoverable)
        XCTAssertTrue(body.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        XCTAssertNil(body.provenanceFailureReason)
        return BalloonInstance(id: 1, shape: .round, color: .ice, body: body, gas: gas)
    }

    #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
    func testNonChamberStocksRefuseBeforeAssignment() throws {
        let b = try collapsed(), gas = b.gas
        let original = try gas.captureOrdinaryFluidArchive()
        let throat = try XCTUnwrap(gas.mixtures.indices.first { !gas.chamberIndices.contains($0) })
        let originalBytes = try bytes(original)
        for slot in 0...4 {
            var mixtures = original.mixtures
            if slot < 4 { mixtures[throat].moles[slot] = Double.leastNonzeroMagnitude }
            else { mixtures[throat].liquidVolume = Double.leastNonzeroMagnitude }
            let malformed = Ordinary1xFluidArchive(chamberIndices: original.chamberIndices, mixtures: mixtures,
                autoInflateSpeciesID: "helium", autoInflateEnabled: true, pendingByRegion: original.pendingByRegion)
            XCTAssertThrowsError(try malformed.validate())
            XCTAssertThrowsError(try gas.restoreOrdinaryFluidArchive(malformed)) {
                XCTAssertEqual($0 as? Ordinary1xFluidArchive.Failure, .unsupportedState)
            }
            XCTAssertEqual(try bytes(gas.captureOrdinaryFluidArchive()), originalBytes)
            // Wire corruption cannot bypass the value validator through Codable.
            var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(originalBytes.utf8)) as? [String: Any])
            var stocks = try XCTUnwrap(wire["mixtures"] as? [[String: Any]])
            if slot < 4 {
                var words = try XCTUnwrap(stocks[throat]["moles"] as? [String]); words[slot] = "0000000000000001"
                stocks[throat]["moles"] = words
            } else { stocks[throat]["liquidVolume"] = "0000000000000001" }
            wire["mixtures"] = stocks
            XCTAssertThrowsError(try JSONDecoder().decode(Ordinary1xFluidArchive.self,
                from: JSONSerialization.data(withJSONObject: wire)))
            try record("non_chamber_stock_refusal", ["slot": slot, "actual": originalBytes,
                "expected": try bytes(gas.captureOrdinaryFluidArchive()), "reason": "unsupportedState"])
        }
        var zero = original.mixtures[throat]
        zero.moles = Array(repeating: -0.0, count: 4); zero.liquidVolume = -0.0
        gas.setMixture(zero, chamber: throat)
        let signed = try gas.captureOrdinaryFluidArchive()
        try gas.restoreOrdinaryFluidArchive(signed)
        XCTAssertEqual(try bytes(signed), try bytes(gas.captureOrdinaryFluidArchive()))
        XCTAssertEqual(gas.mixtures[throat].liquidVolume.bitPattern, (-0.0).bitPattern)
        try record("non_chamber_signed_zero", ["actual": bytes(gas.captureOrdinaryFluidArchive()),
            "expected": bytes(signed)])
    }

    func testDiagnosticRecoveryEntryPreservesInventoryAndOwner() throws {
        for mode in ["live_water", "pending_water", "pending_drain", "selected_gas_ramps"] {
            let b = try collapsed(), gas = b.gas
            let world = PhysicsWorld(settings: settings(), rng: .init(seed: 7))
            let chamber = try XCTUnwrap(gas.chamberIndices.first)
            if mode == "live_water" {
                var mix = gas.mixtures[chamber]; mix.liquidVolume = 32.13e-6; gas.setMixture(mix, chamber: chamber)
            } else if mode == "pending_water" {
                gas.addPuff(volume: 32.13e-6, species: .liquidWater, placement: .nozzle,
                    cursorChamber: nil, env: .standardAir, smoothing: 0.5, allowOverInflation: true)
                XCTAssertEqual(gas.totalLiquidVolume, 0)
            } else if mode == "pending_drain" {
                let old = try gas.captureOrdinaryFluidArchive()
                var queues = old.pendingByRegion
                queues[chamber] = [.init(deltaMoles: 0, speciesID: nil, deltaLiquid: 0,
                    duration: 0.5, elapsed: 0.125, vented: true, drainsLiquidToEmpty: true)]
                try gas.restoreOrdinaryFluidArchive(.init(chamberIndices: old.chamberIndices, mixtures: old.mixtures,
                    autoInflateSpeciesID: old.autoInflateSpeciesID, autoInflateEnabled: false, pendingByRegion: queues))
                XCTAssertEqual(gas.totalLiquidVolume, 0)
            } else {
                _ = try world.makeOrdinaryFluidStartupCapability()
                gas.addPuff(volume: 1e-6, species: .helium, placement: .nozzle,
                    cursorChamber: nil, env: .standardAir, smoothing: 0.5, allowOverInflation: true)
                XCTAssertFalse(gas.ordinaryFluidRecoveryRequiresPreservation)
            }
            let stock = try bytes(gas.captureOrdinaryFluidArchive())
            let owner = b.body.provenanceIncarnation, generation = b.body.provenanceCommittedGeneration
            let pose = b.body.positions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
            XCTAssertThrowsError(try world.recoverCollapsedBalloon(b)) {
                XCTAssertEqual(($0 as? ContactLifecycleFailure)?.reason, "ordinary_fluid_collapsed_recovery_unsupported")
            }
            XCTAssertEqual(stock, try bytes(gas.captureOrdinaryFluidArchive()))
            XCTAssertEqual(owner, b.body.provenanceIncarnation)
            XCTAssertEqual(generation, b.body.provenanceCommittedGeneration)
            XCTAssertEqual(pose, b.body.positions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] })
            XCTAssertNil(b.body.provenanceFailureReason)
            try record("recovery_entry_" + mode, ["actual": bytes(gas.captureOrdinaryFluidArchive()),
                "expected": stock, "ownerUnchanged": owner == b.body.provenanceIncarnation,
                "generation": generation, "finiteCollapsed": b.body.isUnrecoverable,
                "reason": "ordinary_fluid_collapsed_recovery_unsupported",
                "scope": "actual recovery entry; no claim of end-to-end World collapse trajectory"])
        }
    }
    #endif

    func testUnselectedDryRecoveryRetainsLegacyPath() throws {
        let b = try collapsed()
        let world = PhysicsWorld(settings: settings(), rng: .init(seed: 7))
        let total = b.gas.totalMoles, owner = b.body.provenanceIncarnation
        XCTAssertFalse(b.gas.ordinaryFluidRecoveryRequiresPreservation)
        try world.recoverCollapsedBalloon(b)
        XCTAssertEqual(b.gas.totalMoles, total)
        XCTAssertNotEqual(b.body.provenanceIncarnation, owner)
        XCTAssertNil(b.body.provenanceFailureReason)
        XCTAssertFalse(b.body.isUnrecoverable)
        try record("dry_legacy_recovery", ["molesBefore": String(total.bitPattern, radix: 16),
            "molesAfter": String(b.gas.totalMoles.bitPattern, radix: 16), "ownerRebuilt": owner != b.body.provenanceIncarnation])
    }
}

#endif
