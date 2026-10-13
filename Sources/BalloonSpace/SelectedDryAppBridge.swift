#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import BalloonCore

/// Selected gas v3 is explicit and disjoint from the existing gas/fluid routes.
/// This adapter is pure: it does not open a store, select a backend or swap a World.
enum SelectedDryAppBridge {
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    static let compiled = true
    #else
    static let compiled = false
    #endif
    static let version = 3

    static func hasSelectedState(_ snapshot: WorldSnapshot) -> Bool {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if snapshot.selectedDryColdPublication != nil || snapshot.selectedDryColdCaptureFailure != nil { return true }
        #endif
        return snapshot.balloons.contains { $0.nonpersistablePhysicalReferenceIdentity != nil }
    }
    static func settingsMatch(_ snapshot: WorldSnapshot, physics: PhysicsSettings) -> Bool {
        guard hasSelectedState(snapshot) else { return true }
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        guard let publication = snapshot.selectedDryColdPublication,
              snapshot.selectedDryColdCaptureFailure == nil, publication.matches(snapshot) else { return false }
        return publication.settings == physics
        #else
        return false
        #endif
    }
    static func capture(_ snapshot: WorldSnapshot, windows: [WindowObstacle]) throws -> WorldPersistence.SavedWorld {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        guard let publication = snapshot.selectedDryColdPublication,
              snapshot.selectedDryColdCaptureFailure == nil, publication.matches(snapshot),
              snapshot.ordinaryFluidStartupState == .notSelected,
              snapshot.ordinaryFluidCaptureFailure == nil,
              snapshot.balloons.allSatisfy({ $0.nonpersistablePhysicalReferenceIdentity != nil
                  && $0.ordinaryGasArchive == nil && $0.ordinaryFluidArchive == nil
                  && $0.ordinaryMaterialArchive == nil }) else {
            throw NC7StorageFailure(operation: "selected-capture", reason: "No exact accepted selected publication; no legacy fallback")
        }
        let ids = Set(snapshot.balloons.map(\.id))
        guard ids.count == snapshot.balloons.count,
              snapshot.sharedNozzleNodes.allSatisfy({ node in
                  node.members.count >= 2 && Set(node.members).count == node.members.count
                      && Set(node.members).isSubset(of: ids)
              }), snapshot.connections.allSatisfy({ link in
                  ids.contains(link.balloonA) && (link.kind != .rubberBandBalloon
                      || link.balloonB.map { ids.contains($0) && $0 != link.balloonA } == true)
              }) else {
            throw NC7StorageFailure(operation: "selected-capture", reason: "Dangling or duplicated connection members")
        }
        // Reuse the established metadata/ordinal envelope conversion only after
        // selected authority is admitted. The selected bytes replace no metadata.
        var archive = WorldPersistence.saved(from: snapshot, windows: windows)
        guard archive.balloons.count == snapshot.balloons.count,
              archive.connections.count == snapshot.connections.count + snapshot.sharedNozzleNodes.count else {
            throw NC7StorageFailure(operation: "selected-capture", reason: "Incomplete body/connection envelope")
        }
        archive.version = version
        for (index, body) in snapshot.balloons.enumerated() {
            guard let payload = publication.inventoriesByBalloonID[body.id] else {
                throw NC7StorageFailure(operation: "selected-capture", reason: "Missing selected body payload")
            }
            let data = payload.encoded()
            let metadata = try metadata(data)
            archive.balloons[index].selectedDryColdPayloadJSON = data
            archive.balloons[index].ordinaryGasArchive = nil
            archive.balloons[index].ordinaryMaterialArchive = nil
            archive.balloons[index].ordinaryFluidArchive = nil
            archive.balloons[index].autoInflateSpeciesID = metadata.inlet
        }
        try NC7StableValidation.world(archive)
        return archive
        #else
        throw NC7StorageFailure(operation: "selected-capture", reason: "Selected backend is not compiled")
        #endif
    }

    struct Metadata {
        let shape: String
        let selectedIdentity: String
        let scale: Double
        let multiplier: Double
        let neckDefault: Double
        let neckOverride: Double?
        let tied: Bool
        let inlet: String
        let autoInflating: Bool
    }
    /// The Core byte decoder is the admission boundary. The App reads only the
    /// outer-envelope consistency fields after that full strict validation.
    static func metadata(_ data: Data) throws -> Metadata {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let payload = try SelectedDryColdPayload.decode(data)
        try NC7StableValidation.demand(payload.encoded() == data, "Noncanonical selected payload bytes")
        let raw = try CandidateJSONCodec.decode(data)
        guard let inventory = raw["inventory"], let descriptor = inventory["descriptor"],
              let material = descriptor["mechanicalMaterialArchive"] else {
            throw CandidateFailure("missing selected descriptor")
        }
        func string(_ value: CandidateJSON?) throws -> String {
            guard case let .string(s) = value else { throw CandidateFailure("selected string") }; return s.string
        }
        func boolean(_ value: CandidateJSON?) throws -> Bool {
            guard case let .bool(v) = value else { throw CandidateFailure("selected boolean") }; return v
        }
        func number(_ value: CandidateJSON?) throws -> Double {
            switch value {
            case let .integer(v): return Double(v)
            case let .float64(v): return v
            default: throw CandidateFailure("selected number")
            }
        }
        func bits(_ value: CandidateJSON?) throws -> Double {
            let text = try string(value)
            guard text.count == 16, let raw = UInt64(text, radix: 16), Double(bitPattern: raw).isFinite else {
                throw CandidateFailure("selected scalar")
            }
            return Double(bitPattern: raw)
        }
        let override: Double?
        if inventory["neckOverride"] == .null { override = nil }
        else { override = try bits(inventory["neckOverride"]) }
        return Metadata(shape: try string(material["family"]),
            selectedIdentity: try string(inventory["selectedIdentity"]),
            scale: try number(descriptor["sizeScale"]), multiplier: try bits(inventory["sizeMultiplier"]),
            neckDefault: try bits(inventory["neckDefault"]), neckOverride: override,
            tied: try boolean(inventory["tied"]), inlet: try string(inventory["autoInflateSpeciesID"]),
            autoInflating: try boolean(inventory["autoInflateEnabled"]))
        #else
        throw NC7StorageFailure(operation: "selected-decode", reason: "Selected backend is not compiled")
        #endif
    }
    static func validate(_ body: WorldPersistence.SavedBalloon) throws {
        guard compiled, let data = body.selectedDryColdPayloadJSON,
              body.ordinaryGasArchive == nil, body.ordinaryFluidArchive == nil,
              body.ordinaryMaterialArchive == nil else {
            throw NC7StorageFailure(operation: "selected-inventory", reason: "Missing selected coverage or mixed archive routes")
        }
        let m = try metadata(data)
        try NC7StableValidation.demand(body.shape == m.shape
            && body.sizeScale?.bitPattern == m.scale.bitPattern
            && body.sizeMultiplier?.bitPattern == m.multiplier.bitPattern
            && body.neckSoftnessDefault?.bitPattern == m.neckDefault.bitPattern
            && body.neckSoftnessOverride?.bitPattern == m.neckOverride?.bitPattern
            && body.tied == m.tied && body.autoInflating == m.autoInflating
            && body.autoInflateSpeciesID == m.inlet,
            "Selected payload/envelope metadata mismatch")
    }
}
#endif
