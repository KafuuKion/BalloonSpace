import Foundation

/// Preparation is deliberately independent from live World and renderer authority.
public enum NC7DonutProductPreparationCapabilities {
    public static let profileIdentifier = "donut-gas-product-preparation-v1"
    public static let sourceIdentity = NC7DonutProductPreparationBuildIdentity.sourceIdentity
    #if BALLOON_DONUT_PRODUCT_PREPARATION
    public static let compiled = true
    #else
    public static let compiled = false
    #endif
    public static let liveHoleOwners = compiled
    public static let coldRestoration = compiled
    public static let normalChartRendering = false
}

#if BALLOON_DONUT_PRODUCT_PREPARATION
#if !(BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_NC7_ORDINARY_FAMILY_EXTENSION && BALLOON_NC7_ORDINARY_APP_CANDIDATE && BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT && BALLOONSPACE_LEGACY_RELEASE)
#error("Donut preparation requires the complete ordinary material profile")
#endif
#if DEBUG || BALLOON_ORDINARY_LIQUID_DIAGNOSTIC || BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE || BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE || BALLOON_DONUT_RUNTIME_CANDIDATE || BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT || BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT || BALLOON_SELECTED_HOLE_UNPUBLISHED_DYNAMICS_PROBE || BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC || BALLOON_SELECTED_HOLE_RENDER_TRANSPORT_TESTS || BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT || BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS || BALLOON_SELECTED_HOLE_GENERATED_SLOT_PROJECTION_EXPERIMENT || BALLOON_SELECTED_HOLE_SIGNED_PREDICTOR || SELECTED_OWNER_REFINER_75M_EXPERIMENT || SELECTED_OWNER_REFINER_150M_EXPERIMENT || BALLOON_HOLE_V5_LEAF_EXPERIMENT || BALLOON_DONUT_RUNTIME_ROW_PARITY || WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT || BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK || BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK || BALLOON_HOLE_COUPLED_INPUT_CAPTURE || BALLOON_NC7_STABLE_ADAPTER_FIXTURE || HOLE_ADMISSION_LEAF || HOLE_CONTACT_LEAF || HOLE_V2_LEAF || HOLE_V5_LEAF || BALLOON_PRODUCT_LOCAL_FILL || BALLOON_SELECTED_HOLE_CHART_TRANSPORT_V1 || BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2 || BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1 || BALLOON_GAS_PRODUCT_PROFILE || BALLOON_SELECTED_AGGREGATE_DIRECTION_EXPERIMENT || BALLOON_SELECTED_AGGREGATE_SWEEP_EXPERIMENT || BALLOON_SELECTED_CONTACT_MATERIAL_STEP_EXPERIMENT || BALLOON_SELECTED_HOLE_BATCHED_CAVITY_GROWTH_EXPERIMENT || BALLOON_SELECTED_HOLE_C1_POLICY_FIXTURE || BALLOON_SELECTED_HOLE_CERTIFIED_RAW_FIRST_EXPERIMENT || BALLOON_SELECTED_HOLE_OPTIONAL_GEOMETRY_RAW_FALLBACK || BALLOON_SELECTED_TERMINAL_RUN_SEPARATOR || BALLOON_SELECTED_TOPOLOGY_PREDICTOR_EXPERIMENT
#error("Donut product preparation refuses diagnostic, fixture, partial-product and Debug profiles")
#endif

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
    func makeInstalledUnpublishedPair(initialSpecies: GasSpecies, conductanceScale: Double = 1, runtimeBackend:RuntimeBackend = .reference, gasGeometryPolicy:OwnedGasGeometryPolicy = .legacyEmbeddedPartitions, dryCyclePolicy:OwnedDryCyclePolicy = .positiveStockOnly, birthInventory:OwnedDryBirthInventory = .standard) throws -> (SoftBalloon, GasNetwork) {
        guard ["air", "helium", "hydrogen", "carbonDioxide"].contains(initialSpecies.rawValue),
              !initialSpecies.isLiquid else { throw Failure.unsupportedGas }
        let pair = try preparation.makeInstalledUnpublishedBirth(initialSpecies: initialSpecies, conductanceScale: conductanceScale, law:parameters.law, runtimeBackend:runtimeBackend,gasGeometryPolicy:gasGeometryPolicy, dryCyclePolicy:dryCyclePolicy, birthInventory:birthInventory)
        try pair.0.configureDonutBuildingNeckSoftness(parameters.neckOverride ?? parameters.neckDefault)
        try pair.0.installSelectedEmptyExperimentPolicy(.completionInstantaneous)
        try pair.0.installSelectedPresetInflationExperimentPolicy(.quinticCompensatedFromEmpty)
        return pair
    }
}
#endif

#if BALLOON_DONUT_PRODUCT_PREPARATION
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
#endif

#if BALLOON_DONUT_PRODUCT_PREPARATION
extension NC7DonutProductBirthRecipe {
    func makeChartInstalledUnpublishedPair(initialSpecies: GasSpecies, conductanceScale: Double = 1) throws -> (SoftBalloon, GasNetwork) {
        let pair = try makeInstalledUnpublishedPair(initialSpecies: initialSpecies, conductanceScale: conductanceScale)
        try pair.0.installDonutProductChart(prepared: geometry)
        return pair
    }
}
#endif
