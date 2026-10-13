import Foundation

#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Explicitly frozen legacy geometric/pressure surrogate. This is not a local
/// material calibration and does not assert pressure/material virtual-work closure.
struct LocalNeckThermodynamicReference: Equatable {
    let perimeter0: Double
    let deflatedArea: Double
    let volumeCoefficient: Double
    let volumeModel: RegionVolumeModel
    let lambdaStd: Double
    let thicknessScale: Double
    let standardMembraneLength: Double
    init(_ region: Region) {
        perimeter0 = region.perimeter0; deflatedArea = region.deflatedArea
        volumeCoefficient = region.volumeCoefficient; volumeModel = region.volumeModel
        lambdaStd = region.lambdaStd; thicknessScale = region.thicknessScale
        standardMembraneLength = region.standardMembraneLength
    }
}
#endif
