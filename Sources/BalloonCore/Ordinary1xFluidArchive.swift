import Foundation

/// Fluid-only exact binary64 wire scalar. Legacy GasMixture Codable is unchanged.
private struct FluidBinary64Word: Codable {
    let value: Double
    init(_ value: Double) { self.value = value }
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let word = try container.decode(String.self)
        guard word.utf8.count == 16,
              word.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              let bits = UInt64(word, radix: 16) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected 16 lowercase binary64 hex digits")
        }
        value = Double(bitPattern: bits)
        guard value.isFinite else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Nonfinite binary64 word")
        }
    }
    func encode(to encoder: Encoder) throws {
        guard value.isFinite else { throw Ordinary1xFluidArchive.Failure.unsupportedState }
        var container = encoder.singleValueContainer()
        let digits = String(value.bitPattern, radix: 16)
        try container.encode(String(repeating: "0", count: 16 - digits.count) + digits)
    }
}

private struct FluidWireMixture: Codable {
    let moles: [FluidBinary64Word]
    let liquidVolume: FluidBinary64Word
    init(_ value: GasMixture) {
        moles = value.moles.map(FluidBinary64Word.init)
        liquidVolume = FluidBinary64Word(value.liquidVolume)
    }
    var value: GasMixture {
        var mixture = GasMixture()
        mixture.moles = moles.map(\.value)
        mixture.liquidVolume = liquidVolume.value
        return mixture
    }
}

/// Diagnostic inventory continuation only. This value does not activate liquid in a World,
/// install a registry, or archive geometry, owner identity, input holds or solver state.
/// Codable is not a strict archive admission boundary; use the bounded canonical codec
/// followed by validate(), and validateRuntimeRegistry() before installing contents.
public struct Ordinary1xFluidArchive: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let fixedGasSpeciesIDs = ["air", "helium", "hydrogen", "carbonDioxide"]
    public static let fixedLiquidSpeciesID = "liquidWater"
    public static let fixedRegistryIdentity = "ordinary-built-in-four-gases-and-water/1"
    public static let fixedUnitsIdentity = "mol-m3-simulation-second/1"
    public static let fixedNumericEncodingIdentity = "ieee754-binary64-lowercase-hex16/1"
    /// Deliberate persistence refusal limits, not physical operating limits.
    public static let maximumRegions = 4096
    public static let maximumRampsPerBody = 4096
    public static let maximumQuantity: Double = 1e6
    public static let maximumDuration: Double = 1e6

    public struct Ramp: Codable, Equatable, Sendable {
        public let deltaMoles: Double
        public let speciesID: String?
        public let deltaLiquid: Double
        public let duration: Double
        public let elapsed: Double
        public let vented: Bool
        public let drainsLiquidToEmpty: Bool

        public init(deltaMoles: Double, speciesID: String?, deltaLiquid: Double,
                    duration: Double, elapsed: Double, vented: Bool, drainsLiquidToEmpty: Bool) {
            self.deltaMoles = deltaMoles; self.speciesID = speciesID; self.deltaLiquid = deltaLiquid
            self.duration = duration; self.elapsed = elapsed; self.vented = vented
            self.drainsLiquidToEmpty = drainsLiquidToEmpty
        }

        private enum CodingKeys: String, CodingKey {
            case deltaMoles, speciesID, deltaLiquid, duration, elapsed, vented, drainsLiquidToEmpty
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(deltaMoles: try c.decode(FluidBinary64Word.self, forKey: .deltaMoles).value,
                speciesID: try c.decodeIfPresent(String.self, forKey: .speciesID),
                deltaLiquid: try c.decode(FluidBinary64Word.self, forKey: .deltaLiquid).value,
                duration: try c.decode(FluidBinary64Word.self, forKey: .duration).value,
                elapsed: try c.decode(FluidBinary64Word.self, forKey: .elapsed).value,
                vented: try c.decode(Bool.self, forKey: .vented),
                drainsLiquidToEmpty: try c.decode(Bool.self, forKey: .drainsLiquidToEmpty))
            try validate()
        }
        public func encode(to encoder: Encoder) throws {
            try validate()
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(FluidBinary64Word(deltaMoles), forKey: .deltaMoles)
            try c.encodeIfPresent(speciesID, forKey: .speciesID)
            try c.encode(FluidBinary64Word(deltaLiquid), forKey: .deltaLiquid)
            try c.encode(FluidBinary64Word(duration), forKey: .duration)
            try c.encode(FluidBinary64Word(elapsed), forKey: .elapsed)
            try c.encode(vented, forKey: .vented)
            try c.encode(drainsLiquidToEmpty, forKey: .drainsLiquidToEmpty)
        }

        fileprivate func validate() throws {
            guard deltaMoles.isFinite, deltaLiquid.isFinite,
                  abs(deltaMoles) <= Ordinary1xFluidArchive.maximumQuantity,
                  abs(deltaLiquid) <= Ordinary1xFluidArchive.maximumQuantity,
                  duration.isFinite, elapsed.isFinite,
                  (0...Ordinary1xFluidArchive.maximumDuration).contains(duration),
                  (0...duration).contains(elapsed), duration != 0 || elapsed == 0,
                  speciesID.map({ Ordinary1xFluidArchive.fixedGasSpeciesIDs.contains($0) }) ?? true else {
                throw Failure.unsupportedState
            }
            if drainsLiquidToEmpty {
                guard deltaMoles == 0, speciesID == nil, deltaLiquid <= 0 else {
                    throw Failure.unsupportedState
                }
            } else {
                guard deltaMoles == 0 || deltaLiquid == 0,
                      deltaLiquid == 0 || speciesID == nil,
                      deltaMoles <= 0 || speciesID != nil,
                      (deltaMoles <= 0 && deltaLiquid <= 0) || !vented else {
                    throw Failure.unsupportedState
                }
                // A zero/zero non-drain operation is source-producible. Preserve its
                // species, vented flag, timing and ordered place without normalization.
            }
        }
    }

    public let schemaVersion: Int
    public let registryIdentity: String
    public let unitsIdentity: String
    public let numericEncodingIdentity: String
    public let gasSpeciesIDs: [String]
    public let liquidSpeciesID: String
    public let chamberIndices: [Int]
    public let mixtures: [GasMixture]
    public let autoInflateSpeciesID: String
    public let autoInflateEnabled: Bool
    public let pendingByRegion: [[Ramp]]

    public init(schemaVersion: Int = currentSchemaVersion,
                registryIdentity: String = fixedRegistryIdentity,
                unitsIdentity: String = fixedUnitsIdentity,
                numericEncodingIdentity: String = fixedNumericEncodingIdentity,
                gasSpeciesIDs: [String] = fixedGasSpeciesIDs,
                liquidSpeciesID: String = fixedLiquidSpeciesID,
                chamberIndices: [Int], mixtures: [GasMixture],
                autoInflateSpeciesID: String, autoInflateEnabled: Bool,
                pendingByRegion: [[Ramp]]) {
        self.schemaVersion = schemaVersion; self.registryIdentity = registryIdentity
        self.unitsIdentity = unitsIdentity; self.numericEncodingIdentity = numericEncodingIdentity
        self.gasSpeciesIDs = gasSpeciesIDs
        self.liquidSpeciesID = liquidSpeciesID; self.chamberIndices = chamberIndices
        self.mixtures = mixtures; self.autoInflateSpeciesID = autoInflateSpeciesID
        self.autoInflateEnabled = autoInflateEnabled; self.pendingByRegion = pendingByRegion
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, registryIdentity, unitsIdentity, numericEncodingIdentity, gasSpeciesIDs, liquidSpeciesID
        case chamberIndices, mixtures, autoInflateSpeciesID, autoInflateEnabled, pendingByRegion
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let wireMixtures = try c.decode([FluidWireMixture].self, forKey: .mixtures)
        guard (1...Self.maximumRegions).contains(wireMixtures.count),
              wireMixtures.allSatisfy({ $0.moles.count == Self.fixedGasSpeciesIDs.count }) else {
            throw Failure.countLimit
        }
        let pending = try c.decode([[Ramp]].self, forKey: .pendingByRegion)
        guard pending.count == wireMixtures.count else { throw Failure.countLimit }
        var count = 0
        for region in pending {
            guard region.count <= Self.maximumRampsPerBody - count else { throw Failure.countLimit }
            count += region.count
        }
        self.init(schemaVersion: try c.decode(Int.self, forKey: .schemaVersion),
            registryIdentity: try c.decode(String.self, forKey: .registryIdentity),
            unitsIdentity: try c.decode(String.self, forKey: .unitsIdentity),
            numericEncodingIdentity: try c.decode(String.self, forKey: .numericEncodingIdentity),
            gasSpeciesIDs: try c.decode([String].self, forKey: .gasSpeciesIDs),
            liquidSpeciesID: try c.decode(String.self, forKey: .liquidSpeciesID),
            chamberIndices: try c.decode([Int].self, forKey: .chamberIndices),
            mixtures: wireMixtures.map(\.value),
            autoInflateSpeciesID: try c.decode(String.self, forKey: .autoInflateSpeciesID),
            autoInflateEnabled: try c.decode(Bool.self, forKey: .autoInflateEnabled),
            pendingByRegion: pending)
        try validate()
    }
    public func encode(to encoder: Encoder) throws {
        try validate()
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(registryIdentity, forKey: .registryIdentity)
        try c.encode(unitsIdentity, forKey: .unitsIdentity)
        try c.encode(numericEncodingIdentity, forKey: .numericEncodingIdentity)
        try c.encode(gasSpeciesIDs, forKey: .gasSpeciesIDs)
        try c.encode(liquidSpeciesID, forKey: .liquidSpeciesID)
        try c.encode(chamberIndices, forKey: .chamberIndices)
        try c.encode(mixtures.map(FluidWireMixture.init), forKey: .mixtures)
        try c.encode(autoInflateSpeciesID, forKey: .autoInflateSpeciesID)
        try c.encode(autoInflateEnabled, forKey: .autoInflateEnabled)
        try c.encode(pendingByRegion, forKey: .pendingByRegion)
    }

    public enum Failure: Error, Equatable { case unsupportedState, unsupportedRegistry, countLimit, topologyMismatch }

    public func validate(regionCount: Int? = nil, actualChambers: [Int]? = nil) throws {
        guard (1...Self.maximumRegions).contains(mixtures.count),
              pendingByRegion.count == mixtures.count else { throw Failure.countLimit }
        var count = 0
        for pending in pendingByRegion {
            guard pending.count <= Self.maximumRampsPerBody - count else { throw Failure.countLimit }
            count += pending.count
        }
        guard schemaVersion == Self.currentSchemaVersion,
              registryIdentity == Self.fixedRegistryIdentity, unitsIdentity == Self.fixedUnitsIdentity,
              numericEncodingIdentity == Self.fixedNumericEncodingIdentity,
              gasSpeciesIDs == Self.fixedGasSpeciesIDs, liquidSpeciesID == Self.fixedLiquidSpeciesID,
              Self.fixedGasSpeciesIDs.contains(autoInflateSpeciesID) || autoInflateSpeciesID == Self.fixedLiquidSpeciesID else {
            throw Failure.unsupportedState
        }
        guard !chamberIndices.isEmpty, chamberIndices.count <= mixtures.count,
              Set(chamberIndices).count == chamberIndices.count,
              chamberIndices.allSatisfy({ mixtures.indices.contains($0) }),
              regionCount == nil || regionCount == mixtures.count,
              actualChambers == nil || actualChambers == chamberIndices else { throw Failure.topologyMismatch }
        let chambers = Set(chamberIndices)
        for index in mixtures.indices {
            let mixture = mixtures[index]
            guard mixture.moles.count == Self.fixedGasSpeciesIDs.count,
                  mixture.moles.allSatisfy({ $0.isFinite && (0...Self.maximumQuantity).contains($0) }),
                  mixture.liquidVolume.isFinite, (0...Self.maximumQuantity).contains(mixture.liquidVolume),
                  chambers.contains(index) || (pendingByRegion[index].isEmpty &&
                      mixture.moles.allSatisfy({ $0 == 0 }) && mixture.liquidVolume == 0) else {
                throw Failure.unsupportedState
            }
            for ramp in pendingByRegion[index] { try ramp.validate() }
        }
    }

    /// This helper deliberately refuses the current daily four-entry runtime.
    /// It does not change that registry or make a water species resolve as air.
    public static func validateRuntimeRegistry() throws {
        guard GasSpecies.registry == GasSpecies.builtInDefinitions,
              GasSpecies.registry.count == 5,
              GasSpecies.gasSlots.map(\.rawValue) == fixedGasSpeciesIDs,
              GasSpecies.molarMassOverride.isEmpty,
              GasSpecies(rawValue: fixedLiquidSpeciesID)?.isLiquid == true else {
            throw Failure.unsupportedRegistry
        }
    }
}
