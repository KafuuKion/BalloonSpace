import Foundation

/// The instantaneous 1.x region/species inventory and the captured automatic inlet.
/// It does not archive pending puff animations, geometry, velocity or solver caches.
public struct Ordinary1xGasArchive: Codable, Equatable, Sendable {
    public var speciesIDs: [String]
    public var chamberIndices: [Int]
    public var mixtures: [GasMixture]
    public var autoInflateSpeciesID: String
    public var autoInflateEnabled: Bool
    public init(speciesIDs: [String], chamberIndices: [Int], mixtures: [GasMixture],
                autoInflateSpeciesID: String, autoInflateEnabled: Bool) {
        self.speciesIDs = speciesIDs; self.chamberIndices = chamberIndices; self.mixtures = mixtures
        self.autoInflateSpeciesID = autoInflateSpeciesID; self.autoInflateEnabled = autoInflateEnabled
    }
    public enum Failure: Error { case unsupportedState }
    public func validate(regionCount: Int? = nil, actualChambers: [Int]? = nil) throws {
        let fixed = ["air", "helium", "hydrogen", "carbonDioxide"]
        guard speciesIDs == fixed, GasSpecies.gasSlots.map(\.rawValue) == fixed,
              fixed.contains(autoInflateSpeciesID), (1...4096).contains(mixtures.count),
              !chamberIndices.isEmpty, Set(chamberIndices).count == chamberIndices.count,
              chamberIndices.allSatisfy({ mixtures.indices.contains($0) }),
              regionCount == nil || regionCount == mixtures.count,
              actualChambers == nil || actualChambers == chamberIndices,
              mixtures.allSatisfy({ $0.moles.count == fixed.count && $0.liquidVolume == 0
                && $0.moles.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1e6 } }) else {
            throw Failure.unsupportedState
        }
    }
}

public enum Ordinary1xSizeContract {
    public static func admits(scale: Double, multiplier: Double) -> Bool {
        let base = scale / multiplier
        return scale.isFinite && multiplier.isFinite && base.isFinite
            && (0.0625...16).contains(scale) && (0.25...4).contains(multiplier)
            && (0.25...4).contains(base)
    }
}

extension GasNetwork {
    public var ordinaryArchive: Ordinary1xGasArchive {
        precondition(!hasSelectedDryGasReference, "Selected dry reference cannot be captured as legacy archive")
        return Ordinary1xGasArchive(speciesIDs: GasSpecies.gasSlots.map(\.rawValue),
            chamberIndices: chamberIndices, mixtures: mixtures,
            autoInflateSpeciesID: autoInflateSpecies.rawValue, autoInflateEnabled: autoInflateEnabled)
    }
    public func restoreOrdinaryArchive(_ archive: Ordinary1xGasArchive) throws {
        guard !hasSelectedDryGasReference else { throw SelectedDryFailure.persistenceUnsupported }
        try archive.validate(regionCount: mixtures.count, actualChambers: chamberIndices)
        for i in mixtures.indices { setMixture(archive.mixtures[i], chamber: i) }
        guard let species = GasSpecies(rawValue: archive.autoInflateSpeciesID) else {
            throw Ordinary1xGasArchive.Failure.unsupportedState
        }
        autoInflateSpecies = species; autoInflateEnabled = archive.autoInflateEnabled
        syncRegions()
    }
}
