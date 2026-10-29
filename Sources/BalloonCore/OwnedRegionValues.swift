#if BALLOON_DONUT_PRODUCT_PREPARATION && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
import Foundation

// SOURCE-ONLY. Integration is intentionally separate from the shared source.
// All externally reachable members are values. No Region, selected binding,
// evaluator, owner, closure, or mutable numerical-cache object escapes here.

public struct OwnedRegionThermodynamicReference {
    public let perimeter0: Double
    public let deflatedArea: Double
    public let volumeCoefficient: Double
    public let volumeModel: RegionVolumeModel
    public let lambdaStd: Double
    public let thicknessScale: Double
    public let standardMembraneLength: Double
    init(_ value: LocalNeckThermodynamicReference) {
        perimeter0=value.perimeter0; deflatedArea=value.deflatedArea
        volumeCoefficient=value.volumeCoefficient; volumeModel=value.volumeModel
        lambdaStd=value.lambdaStd; thicknessScale=value.thicknessScale
        standardMembraneLength=value.standardMembraneLength
    }
}

public struct OwnedRegionConstruction {
    public let name: String
    public let kind: RegionKind
    public let volumeModel: RegionVolumeModel
    public let maxLambdaFraction: Double
    public let thicknessScale: Double
    public let derivesLambdaStdFromThickness: Bool
    public let edgeThicknessFactors: [Int: Double]
    public let lambdaCap: Double
    public let lambdaCapRatio: Double?
    public let branchLambda: Double?
    public let derivesThicknessFromChamberPressure: Bool
    /// Legacy spatial construction only; absent for retained numerical scalars.
    public let boundaryDomain: RegionBoundaryDomain?
    public let gasGeometrySemantics: String
    public let numericalAreaCycles: [[Int]]
    public let vertexIDs: [Int]
    public let edgeIDs: [Int]
    public let clusterIDs: [Int]
    public let deflatedArea: Double
    public let standardArea: Double
    public let standardVolume: Double
    public let volumeCoefficient: Double
    public let lambdaStd: Double
    public let perimeter0: Double
    public let shapeMatchingStiffnessScale: Double
    public let targetGrowthLimitPerSubstep: Double
    public let mechanicalPerimeter0: Double?
    public let thermodynamicReference: OwnedRegionThermodynamicReference?
    public let hasSelectedDryGasReference: Bool
    public let selectedReferenceVersion: String?
    public let selectedDemandVersion: String?
    init(capturing region: Region, gasGeometryPolicy:OwnedGasGeometryPolicy = .legacyEmbeddedPartitions) {
        name = region.name
        kind = region.kind
        volumeModel = region.volumeModel
        maxLambdaFraction = region.maxLambdaFraction
        thicknessScale = region.thicknessScale
        derivesLambdaStdFromThickness = region.derivesLambdaStdFromThickness
        edgeThicknessFactors = region.edgeThicknessFactors
        lambdaCap = region.lambdaCap
        lambdaCapRatio = region.lambdaCapRatio
        branchLambda = region.branchLambda
        derivesThicknessFromChamberPressure = region.derivesThicknessFromChamberPressure
        boundaryDomain = gasGeometryPolicy == .legacyEmbeddedPartitions ? region.boundaryDomain : nil
        gasGeometrySemantics = gasGeometryPolicy.rawValue
        numericalAreaCycles = region.boundaryDomain?.cycles ?? [region.vertexIDs]
        vertexIDs = region.vertexIDs
        edgeIDs = region.edgeIDs
        clusterIDs = region.clusterIDs
        deflatedArea = region.deflatedArea
        standardArea = region.standardArea
        standardVolume = region.standardVolume
        volumeCoefficient = region.volumeCoefficient
        lambdaStd = region.lambdaStd
        perimeter0 = region.perimeter0
        shapeMatchingStiffnessScale = region.shapeMatchingStiffnessScale
        targetGrowthLimitPerSubstep = region.targetGrowthLimitPerSubstep
        mechanicalPerimeter0 = region.mechanicalPerimeter0
        thermodynamicReference = region.localMaterialReference.map(OwnedRegionThermodynamicReference.init)
        hasSelectedDryGasReference = region.hasSelectedDryGasReference
        selectedReferenceVersion = region.selectedDryBinding?.descriptor.referenceVersion
        selectedDemandVersion = region.selectedDryBinding?.descriptor.demandDomainVersion
    }
}

public struct OwnedRegionState {
    public let moles: Double
    public let meanMolarMass: Double
    public let liquidVolume: Double
    public let area: Double
    public let perimeter: Double
    public let lambdaMean: Double
    public let virialPressure: Double
    public let imposedPressure: Double
    public let targetArea: Double?
    public let frozenArea: Double?
    public let targetPressureReference: Double?
    public let tipLambdaScale: [Int: Double]
    public let surfaceTilt: Double
    public let surfaceTiltRate: Double
    public let surfaceWave: Double
    public let surfaceWaveRate: Double
    public let lastChamberVelocity: Vector2
    public let hasChamberVelocity: Bool

    init(capturing region: Region) {
        moles = region.moles
        meanMolarMass = region.meanMolarMass
        liquidVolume = region.liquidVolume
        area = region.area
        perimeter = region.perimeter
        lambdaMean = region.lambdaMean
        virialPressure = region.virialPressure
        imposedPressure = region.imposedPressure
        targetArea = region.targetArea
        frozenArea = region.frozenArea
        targetPressureReference = region.targetPressureReference
        tipLambdaScale = region.tipLambdaScale
        surfaceTilt = region.surfaceTilt
        surfaceTiltRate = region.surfaceTiltRate
        surfaceWave = region.surfaceWave
        surfaceWaveRate = region.surfaceWaveRate
        lastChamberVelocity = region.lastChamberVelocity
        hasChamberVelocity = region.hasChamberVelocity

    }
}

public struct OwnedRegionTargetObservation {
    public let area: Double
    public let pressure: Double
    public let bodyLambda: Double
    public let shapeCoordinate: Double
    public let bracketLower: Double
    public let bracketUpper: Double
    public let bracketIterations: Int
    public let shapeAreaError: Double
    init(_ target: SelectedDryTarget) {
        area=target.area; pressure=target.pressure; bodyLambda=target.bodyLambda
        shapeCoordinate=target.shapeCoordinate; bracketLower=target.bracket.lower
        bracketUpper=target.bracket.upper; bracketIterations=target.bracket.iterations
        shapeAreaError=target.shapeAreaError
    }
}

public struct OwnedRegionSnapshot {
    public let construction: OwnedRegionConstruction
    public let state: OwnedRegionState
    public let selectedTarget: OwnedRegionTargetObservation?
    public let lastValidatedDryDisplayShapeCoordinate: Double?
    init(capturing region: Region) { self.init(capturing:region,gasGeometryPolicy:.legacyEmbeddedPartitions) }
    init(capturing region: Region, gasGeometryPolicy:OwnedGasGeometryPolicy) {
        construction=OwnedRegionConstruction(capturing:region,gasGeometryPolicy:gasGeometryPolicy)
        state=OwnedRegionState(capturing:region)
        selectedTarget=region.selectedDryTarget.map(OwnedRegionTargetObservation.init)
        lastValidatedDryDisplayShapeCoordinate=region.lastValidatedDryDisplayShapeCoordinate
    }
}

// Lightweight network input captured once per existing phase boundary. Avoid
// rebuilding the full public snapshot and material dictionaries per scalar read.
struct OwnedSolverRegionInput {
    let index: Int
    let name: String
    let kind: RegionKind
    let boundaryDomain: RegionBoundaryDomain?
    // Selected construction captures can precede optical-cache initialization.
    // NaN marks that unavailable readout; numerical/display consumers must reject
    // it until the owner publishes the first validated display coordinate.
    let shapeParameter: Double
    let isThroat: Bool
    let hasSelectedDryGasReference: Bool
    let vertexIDs: [Int]
    let standardArea: Double
    let standardVolume: Double
    let deflatedArea: Double
    let area: Double
    let perimeter: Double
    let moles: Double
    let liquidVolume: Double
    let imposedPressure: Double
    let volume: Double
    let depth: Double
    let meanDepth: Double
    let standardTargetVolume: Double
    let maximumTargetVolume: Double
    init(index: Int, region: Region, law: LatexLaw) {
        self.index=index; name=region.name; isThroat=region.isThroat
        kind=region.kind; boundaryDomain=region.boundaryDomain
        shapeParameter=region.hasSelectedDryGasReference
            ? (region.lastValidatedDryDisplayShapeCoordinate ?? .nan)
            : region.shapeParameter(law:law)
        hasSelectedDryGasReference=region.hasSelectedDryGasReference
        vertexIDs=region.vertexIDs; standardArea=region.standardArea
        standardVolume=region.standardVolume; deflatedArea=region.deflatedArea
        area=region.area; perimeter=region.perimeter; moles=region.moles
        liquidVolume=region.liquidVolume; imposedPressure=region.imposedPressure
        volume=region.volume(); depth=region.depth(); meanDepth=region.meanDepth()
        // Exact existing GasNetwork.targetVolume operation order (727-746).
        if let binding=region.selectedDryBinding {
            let reference=binding.evaluator
            standardTargetVolume=reference.normalVolume
            maximumTargetVolume=reference.normalVolume * pow(
                (reference.maximumArea.midpoint-reference.deflatedArea.midpoint)
                / (reference.normalArea.midpoint-reference.deflatedArea.midpoint),1.5)
        } else {
            let standard=region.lambdaStd
            let maximum=region.maxLambdaFraction * law.lambdaMax
            standardTargetVolume=region.unpressedVolume(area:region.deflatedArea * standard * standard)
            maximumTargetVolume=region.unpressedVolume(area:region.deflatedArea * maximum * maximum)
        }
    }
}

struct OwnedRegionGasState {
    let index: Int
    let moles: Double
    let meanMolarMass: Double
    let liquidVolume: Double
    init(index: Int, mixture: GasMixture) {
        self.index=index; moles=mixture.totalMoles
        meanMolarMass=mixture.meanMolarMass; liquidVolume=mixture.liquidVolume
    }
}

enum OwnedRegionGeometryRefresh {
    case areaOnly
    case areaAndPerimeter
    // Matches GasNetwork.prepareSelectedDryGeometry: do not also refresh area
    // and perimeter at this point, which would change inherited cache timing.
    case selectedDryTrial(provisional: Bool)
}

enum OwnedRegionTargetMutation {
    case imposedPressure(Double)
    // Mechanical target cache updates are private mechanics operations. This
    // case does not grant permission to fabricate a selected body EOS target.
    case mechanicalCache(area: Double?, pressureReference: Double?, tipLambdaScale: [Int: Double])
}

enum OwnedRegionOperationFailure: Error {
    case invalidBatch, invalidIndex, nonfiniteInput, unsupportedMaterialReplacement
    case unsupportedZeroExitClone
}
#endif
