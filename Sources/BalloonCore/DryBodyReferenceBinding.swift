#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Distinct dry reference identity; the nested schema2 descriptor identifies only
/// preserved mechanical material. It does not reinterpret a legacy fluid archive.
/// Persisting this requires a new enclosing archive path; no existing codec changes.
struct DryBodyReferenceDescriptor: Equatable, Codable, Sendable {
    let schemaVersion: Int
    let referenceVersion: String
    let terminalPressureVersion: String
    let terminalGeometryVersion: String
    let demandDomainVersion: String
    let mechanicalMaterialArchive: OrdinaryMaterialArchive?
    let holeMaterialIdentity: SelectedHoleMaterialIdentity?
    let sizeScale: Double

    init(mechanicalMaterialArchive: OrdinaryMaterialArchive, sizeScale: Double) throws {
        guard sizeScale.isFinite, (0.0625...16).contains(sizeScale),
              (mechanicalMaterialArchive.schemaVersion == 2 || mechanicalMaterialArchive.preservesRegisteredAssetMaterial),
              LatexLaw.materialIdentity(mechanicalMaterialArchive.constitutiveLawIdentity) != nil else {
            throw DryBodyReferenceBindingFailure.invalidDescriptor
        }
        self.schemaVersion = 1
        self.referenceVersion = BodyGasReference.version
        self.terminalPressureVersion = ShortTerminalPressureReference.version
        self.terminalGeometryVersion = ShortTerminalGeometryReference.version
        self.demandDomainVersion = BodyGasReference.bulkDemandVersion
        self.mechanicalMaterialArchive = mechanicalMaterialArchive
        self.holeMaterialIdentity = nil
        self.sizeScale = sizeScale
    }

    init(holeMaterialIdentity:SelectedHoleMaterialIdentity) throws {
        let scale = Double(bitPattern: holeMaterialIdentity.sizeScaleBits)
        guard !holeMaterialIdentity.persistable, scale.isFinite, (0.0625...16).contains(scale) else {throw DryBodyReferenceBindingFailure.invalidDescriptor}
        schemaVersion=2;referenceVersion=BodyGasReference.version
        terminalPressureVersion=ShortTerminalPressureReference.version;terminalGeometryVersion=ShortTerminalGeometryReference.version
        demandDomainVersion=BodyGasReference.bulkDemandVersion;mechanicalMaterialArchive=nil
        self.holeMaterialIdentity=holeMaterialIdentity;sizeScale=scale
    }
    var semanticIdentity: String {
        let lawSuffix = mechanicalMaterialArchive.flatMap { $0.constitutiveLawIdentity == "calibrated" ? nil : "|" + $0.constitutiveLawIdentity } ?? ""
        let referenceSuffix=mechanicalMaterialArchive?.referenceLambdaStd.map{"|normal:"+String($0.bitPattern,radix:16)} ?? ""
        let suffix=referenceSuffix + lawSuffix + (mechanicalMaterialArchive?.latexMass.map{"|mass:"+String($0.bitPattern,radix:16)} ?? "")
        return [referenceVersion,terminalPressureVersion,terminalGeometryVersion,demandDomainVersion,
         (mechanicalMaterialArchive?.recipeIdentity ?? holeMaterialIdentity?.recipeIdentity ?? "missing"),"scale:\(sizeScale)"].joined(separator:"|") + suffix
    }

    /// Decoded descriptors are data, not authorization. The owner supplies the
    /// freshly authenticated expected descriptor before any installation/restore.
    func validate(expected: DryBodyReferenceDescriptor) throws {
        guard ((schemaVersion == 1 && mechanicalMaterialArchive != nil && holeMaterialIdentity == nil) || (schemaVersion == 2 && mechanicalMaterialArchive == nil && holeMaterialIdentity != nil)), referenceVersion == BodyGasReference.version,
              terminalPressureVersion == ShortTerminalPressureReference.version,
              terminalGeometryVersion == ShortTerminalGeometryReference.version,
              demandDomainVersion == BodyGasReference.bulkDemandVersion,
              sizeScale.isFinite, self == expected else {
            throw DryBodyReferenceBindingFailure.invalidDescriptor
        }
    }
}

enum DryBodyReferenceBindingFailure: Error {
    case invalidDescriptor, invalidInstallation, alreadyInstalled
}

/// Owner constructs evaluator from its authenticated keyframes/rests/exact mask.
/// This initializer does not authenticate arbitrary helper inputs or persisted data.
struct DryBodyReferenceBinding: Sendable {
    let descriptor: DryBodyReferenceDescriptor
    let evaluator: BodyGasReference
    var shapeDomainMinimumArea: BodyInterval { evaluator.deflatedArea }
}

/// Nonoptional selection prevents "selected dry but missing reference" fallback.
enum RegionFluidReference {
    case legacyFrozen
    case dryBody(DryBodyReferenceBinding)
}
#endif
#else
import Foundation

#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Distinct dry reference identity; the nested schema2 descriptor identifies only
/// preserved mechanical material. It does not reinterpret a legacy fluid archive.
/// Persisting this requires a new enclosing archive path; no existing codec changes.
struct DryBodyReferenceDescriptor: Equatable, Codable, Sendable {
    let schemaVersion: Int
    let referenceVersion: String
    let terminalPressureVersion: String
    let terminalGeometryVersion: String
    let demandDomainVersion: String
    let mechanicalMaterialArchive: OrdinaryMaterialArchive
    let sizeScale: Double

    init(mechanicalMaterialArchive: OrdinaryMaterialArchive, sizeScale: Double) throws {
        guard sizeScale.isFinite, (0.0625...16).contains(sizeScale),
              (mechanicalMaterialArchive.schemaVersion == 2 || mechanicalMaterialArchive.preservesRegisteredAssetMaterial),
              LatexLaw.materialIdentity(mechanicalMaterialArchive.constitutiveLawIdentity) != nil else {
            throw DryBodyReferenceBindingFailure.invalidDescriptor
        }
        self.schemaVersion = 1
        self.referenceVersion = BodyGasReference.version
        self.terminalPressureVersion = ShortTerminalPressureReference.version
        self.terminalGeometryVersion = ShortTerminalGeometryReference.version
        self.demandDomainVersion = BodyGasReference.bulkDemandVersion
        self.mechanicalMaterialArchive = mechanicalMaterialArchive
        self.sizeScale = sizeScale
    }

    var semanticIdentity: String {
        let lawSuffix = mechanicalMaterialArchive.flatMap { $0.constitutiveLawIdentity == "calibrated" ? nil : "|" + $0.constitutiveLawIdentity } ?? ""
        let referenceSuffix=mechanicalMaterialArchive?.referenceLambdaStd.map{"|normal:"+String($0.bitPattern,radix:16)} ?? ""
        let suffix=referenceSuffix + lawSuffix + (mechanicalMaterialArchive?.latexMass.map{"|mass:"+String($0.bitPattern,radix:16)} ?? "")
        return [referenceVersion,terminalPressureVersion,terminalGeometryVersion,demandDomainVersion,
         mechanicalMaterialArchive.recipeIdentity,"scale:\(sizeScale)"].joined(separator:"|") + suffix
    }

    /// Decoded descriptors are data, not authorization. The owner supplies the
    /// freshly authenticated expected descriptor before any installation/restore.
    func validate(expected: DryBodyReferenceDescriptor) throws {
        guard schemaVersion == 1, referenceVersion == BodyGasReference.version,
              terminalPressureVersion == ShortTerminalPressureReference.version,
              terminalGeometryVersion == ShortTerminalGeometryReference.version,
              demandDomainVersion == BodyGasReference.bulkDemandVersion,
              sizeScale.isFinite, self == expected else {
            throw DryBodyReferenceBindingFailure.invalidDescriptor
        }
    }
}

enum DryBodyReferenceBindingFailure: Error {
    case invalidDescriptor, invalidInstallation, alreadyInstalled
}

/// Owner constructs evaluator from its authenticated keyframes/rests/exact mask.
/// This initializer does not authenticate arbitrary helper inputs or persisted data.
struct DryBodyReferenceBinding: Sendable {
    let descriptor: DryBodyReferenceDescriptor
    let evaluator: BodyGasReference
    var shapeDomainMinimumArea: BodyInterval { evaluator.deflatedArea }
}

/// Nonoptional selection prevents "selected dry but missing reference" fallback.
enum RegionFluidReference {
    case legacyFrozen
    case dryBody(DryBodyReferenceBinding)
}
#endif
#endif
