import Foundation

/// Preparation is deliberately independent from live World and renderer authority.
public enum NC7DonutProductPreparationCapabilities {
    public static let profileIdentifier = "donut-gas-product-preparation-v1"
    public static let sourceIdentity = NC7DonutProductPreparationBuildIdentity.sourceIdentity
    public static let compiled = true
    public static let liveHoleOwners = compiled
    public static let coldRestoration = compiled
    public static let normalChartRendering = false
}


/// Exact existing resource/material preparation, without owner or restore powers.
/// No public initializer and no Codable conformance. Saved bytes cannot mint a recipe.
public struct NC7DonutProductBirthRecipe {
    public enum Failure: Error { case unsupportedSize, unsupportedSoftness, invalidControl, unsupportedGas }
    public struct Parameters: Equatable, Sendable {
        public let sizeScale: Double, sizeMultiplier: Double, neckDefault: Double
        public let neckOverride: Double?
        public let law: LatexLaw
        public let latexMass:Double
        public let referenceLambdaStd:Double
        public init(sizeScale: Double = 1, sizeMultiplier: Double = 1,
                    neckDefault: Double = 50, neckOverride: Double? = nil, law: LatexLaw = .calibrated, latexMass:Double = PhysicsConstants.latexMass,referenceLambdaStd:Double = BalloonCalibration.lambdaStd) throws {
            guard referenceLambdaStd.isFinite,referenceLambdaStd>1,latexMass.isFinite,latexMass>0,law.admittedMaterialParameters, sizeScale.isFinite, sizeMultiplier.isFinite, neckDefault.isFinite,
                  (0...100).contains(neckDefault),
                  neckOverride.map({ $0.isFinite && (0...100).contains($0) }) ?? true else { throw Failure.invalidControl }
            guard Ordinary1xSizeContract.admits(scale: sizeScale, multiplier: sizeMultiplier) else { throw Failure.unsupportedSize }
            self.sizeScale = sizeScale; self.sizeMultiplier = sizeMultiplier
            self.referenceLambdaStd=referenceLambdaStd; self.latexMass=latexMass; self.law=law; self.neckDefault = neckDefault; self.neckOverride = neckOverride
        }
    }
    let preparation: SelectedHoleBirthPreparation
    private let canonicalPreparation: SelectedHoleBirthPreparation
    public let sourceIdentity: String
    public let parameters: Parameters
    public var geometry: PreparedApprovedHoleGeometry { preparation.geometry }
    public var preparationIdentity: String { preparation.identity }
    public var resourceSHA256: String { geometry.preparationReceipt.resourceSHA256 }
    public var family: String { geometry.content.family.rawValue }
    private init(preparation: SelectedHoleBirthPreparation, parameters: Parameters, canonical: SelectedHoleBirthPreparation? = nil) {
        canonicalPreparation = canonical ?? preparation
        self.preparation = preparation
        self.parameters = parameters
        sourceIdentity = NC7DonutProductPreparationCapabilities.sourceIdentity
    }
    public static func prepare(indexData: Data, resourceData: Data, parameters: Parameters? = nil) throws -> Self {
        let prepared = try SelectedHoleBirthPreparation.prepare(indexData: indexData,
            resourceData: resourceData, family: "donut")
        // Reuse all original geometry and material checks. No donor mesh, scale
        // conversion, geometry target, stock or live owner is synthesized here.
        return try Self(preparation: prepared, parameters: Parameters()).withSupportedParameters(parameters ?? Parameters())
    }
    /// Staged installation only. World birth must still install its real lifetime
    /// authority and chart consumer before publication. No diagnostic permit here.
    func makeInstalledUnpublishedPair(initialSpecies: GasSpecies, conductanceScale: Double = 1) throws -> (SoftBalloon, GasNetwork) {
        guard ["air", "helium", "hydrogen", "carbonDioxide"].contains(initialSpecies.rawValue),
              !initialSpecies.isLiquid else { throw Failure.unsupportedGas }
        let pair = try preparation.makeInstalledUnpublishedBirth(initialSpecies: initialSpecies, conductanceScale: conductanceScale, law:parameters.law)
        try pair.0.configureDonutBuildingNeckSoftness(parameters.neckOverride ?? parameters.neckDefault)
        try pair.0.installSelectedEmptyExperimentPolicy(.completionInstantaneous)
        try pair.0.installSelectedPresetInflationExperimentPolicy(.quinticCompensatedFromEmpty)
        return pair
    }
}

extension NC7DonutProductBirthRecipe {
    func withSupportedParameters(_ value: Parameters) throws -> Self {
        let geometry = try canonicalPreparation.geometry.scaled(to: value.sizeScale)
        let prepared = value.sizeScale == 1 && value.law == .calibrated && value.latexMass == PhysicsConstants.latexMass && value.referenceLambdaStd == BalloonCalibration.lambdaStd ? canonicalPreparation : try SelectedHoleBirthPreparation.prepare(geometry: geometry, materialLaw:value.law,latexMass:value.latexMass,referenceLambdaStd:value.referenceLambdaStd)
        return Self(preparation: prepared, parameters: value, canonical: canonicalPreparation)
    }
    /// Fresh staged reconstruction only. No World, settling pass, live permit,
    /// snapshot or App install is returned. Caller must discard the pair on failure.
    func makeColdSeededUnpublishedPair(_ archive: NC7DonutColdInventoryDraft,
        environment: GasEnvironment, options: SolverOptions, installChart: Bool = false,
        conductanceScale: Double = 1) throws -> (SoftBalloon, GasNetwork) {
        let requested = try Parameters(sizeScale: archive.descriptor.sizeScale,
            sizeMultiplier: archive.sizeMultiplier, neckDefault: archive.neckDefault,
            neckOverride: archive.neckOverride, law:archive.materialLaw,latexMass:archive.materialMass,referenceLambdaStd:archive.materialReferenceLambdaStd)
        guard requested == parameters else { throw Failure.invalidControl }
        let pair = try makeInstalledUnpublishedPair(initialSpecies: .air, conductanceScale: conductanceScale)
        if installChart { try pair.0.installDonutProductChart(prepared: geometry) }
        try pair.1.installDonutColdInventory(archive)
        // Tie changes precede final geometry proof, never stale a sealed receipt.
        pair.0.isTied = archive.tied
        try pair.0.prepareSelectedColdInventorySeed(env: environment, options: options)
        return pair
    }
}

extension NC7DonutProductBirthRecipe {
    func makeChartInstalledUnpublishedPair(initialSpecies: GasSpecies, conductanceScale: Double = 1) throws -> (SoftBalloon, GasNetwork) {
        let pair = try makeInstalledUnpublishedPair(initialSpecies: initialSpecies, conductanceScale: conductanceScale)
        try pair.0.installDonutProductChart(prepared: geometry)
        return pair
    }
}
