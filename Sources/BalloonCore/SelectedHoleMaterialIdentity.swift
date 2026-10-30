#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
import CryptoKit
/// Exact finalized terminal mechanics; control/filter state is intentionally separate.
struct SelectedTerminalMechanicalIdentity: Equatable, Codable, Sendable {
    struct Factor:Equatable,Codable,Sendable {let edge:Int;let bits:UInt64}
    let edgeThicknessFactors:[Factor]
    let lambdaStdBits:UInt64
    let lambdaCapBits:UInt64
    let branchLambdaBits:UInt64?
    let lambdaCapRatioBits:UInt64?
    let perimeter0Bits:UInt64
    let deflatedAreaBits:UInt64
    let thicknessBits:UInt64
    let nozzleGeometryBits:[UInt64]
    static func capture(region:Region,nozzle:NozzleDescriptor)->Self {
        Self(edgeThicknessFactors:region.edgeThicknessFactors.keys.sorted().map{Factor(edge:$0,bits:region.edgeThicknessFactors[$0]!.bitPattern)},lambdaStdBits:region.lambdaStd.bitPattern,lambdaCapBits:region.lambdaCap.bitPattern,branchLambdaBits:region.branchLambda?.bitPattern,lambdaCapRatioBits:region.lambdaCapRatio?.bitPattern,perimeter0Bits:region.perimeter0.bitPattern,deflatedAreaBits:region.deflatedArea.bitPattern,thicknessBits:region.thicknessScale.bitPattern,nozzleGeometryBits:[nozzle.knotWidthRatio,nozzle.tipWidthRatio,nozzle.transitionLength,nozzle.referenceRootWidth].map{$0.bitPattern})
    }
}
/// Distinct selected-hole identity. Never an OrdinaryMaterialArchive or restore authority.
struct SelectedHoleMaterialIdentity: Equatable, Codable, Sendable {
    static let version="selected-hole-installed-common-material/1"
    let terminalMechanics:SelectedTerminalMechanicalIdentity
    let recipeIdentity:String
    let geometryReferenceIdentity:String
    let sourceSHA256:String
    let bodyCycles:[[Int]]
    let bodyEdges:[Int]
    let terminalVertices:[Int]
    let localEdges:[Int]
    let nextVertex:[Int]
    let restBits:[UInt64]
    let capBits:[UInt64]
    let bodyThicknessBits:UInt64
    let terminalThicknessBits:UInt64
    let normalVolumeBits:UInt64
    let softnessBits:UInt64
    let sizeScaleBits:UInt64
    let constitutiveLawBits:[UInt64]
    var latexMassBits:UInt64? = nil
    var referenceLambdaStdBits:UInt64? = nil
    var effectiveReferenceLambdaStd:Double {referenceLambdaStdBits.map{Double(bitPattern:$0)} ?? BalloonCalibration.lambdaStd}
    var effectiveLatexMass:Double {latexMassBits.map{Double(bitPattern:$0)} ?? PhysicsConstants.latexMass}
    let persistable:Bool
    private struct Payload:Codable {
        let terminalMechanics:SelectedTerminalMechanicalIdentity
        let versions:[String];let geometry:String;let source:String
        let bodyCycles:[[Int]];let bodyEdges:[Int];let terminal:[Int];let local:[Int];let next:[Int]
        let rests:[UInt64];let caps:[UInt64];let scalars:[UInt64]
    }
    static func make(terminalMechanics:SelectedTerminalMechanicalIdentity,geometry:String,source:String,policy:String,bodyCycles:[[Int]],bodyEdges:[Int],terminal:[Int],local:[Int],next:[Int],rests:[Double],caps:[Double],bodyThickness:Double,terminalThickness:Double,normalVolume:Double,softness:Double,scale:Double,law:[Double],latexMass:Double = PhysicsConstants.latexMass,referenceLambdaStd:Double = BalloonCalibration.lambdaStd) throws -> Self {
        let scalars=[bodyThickness,terminalThickness,normalVolume,softness,scale]+law+(latexMass == PhysicsConstants.latexMass ? []:[latexMass])+(referenceLambdaStd == BalloonCalibration.lambdaStd ? []:[referenceLambdaStd])
        guard referenceLambdaStd.isFinite,referenceLambdaStd>1,latexMass.isFinite,latexMass>0,!geometry.isEmpty,source.count==64,rests.count==next.count,caps.count==rests.count,
              rests.allSatisfy({$0.isFinite && $0>0}),caps.allSatisfy({$0.isFinite && $0>0}),scalars.allSatisfy({$0.isFinite}) else {throw DryBodyReferenceBindingFailure.invalidDescriptor}
        let rb=rests.map{$0.bitPattern},cb=caps.map{$0.bitPattern}
        let payload=Payload(terminalMechanics:terminalMechanics,versions:[version,policy,BodyGasReference.holeTopologyVersion,BodyGasReference.version,BodyGasReference.bulkDemandVersion],geometry:geometry,source:source,bodyCycles:bodyCycles,bodyEdges:bodyEdges,terminal:terminal,local:local,next:next,rests:rb,caps:cb,scalars:scalars.map{$0.bitPattern})
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let digest=SHA256.hash(data:try encoder.encode(payload)).map{String(format:"%02x",$0)}.joined()
        return Self(terminalMechanics:terminalMechanics,recipeIdentity:version+"/"+digest,geometryReferenceIdentity:geometry,sourceSHA256:source,bodyCycles:bodyCycles,bodyEdges:bodyEdges,terminalVertices:terminal,localEdges:local,nextVertex:next,restBits:rb,capBits:cb,bodyThicknessBits:bodyThickness.bitPattern,terminalThicknessBits:terminalThickness.bitPattern,normalVolumeBits:normalVolume.bitPattern,softnessBits:softness.bitPattern,sizeScaleBits:scale.bitPattern,constitutiveLawBits:law.map{$0.bitPattern},latexMassBits:latexMass == PhysicsConstants.latexMass ? nil:latexMass.bitPattern,referenceLambdaStdBits:referenceLambdaStd == BalloonCalibration.lambdaStd ? nil:referenceLambdaStd.bitPattern,persistable:false)
    }
    func matchesInstalled(terminalMechanics:SelectedTerminalMechanicalIdentity,geometry:String,source:String,bodyCycles:[[Int]],bodyEdges:[Int],terminal:[Int],local:[Int],next:[Int],rests:[Double],caps:[Double],bodyThickness:Double,terminalThickness:Double,normalVolume:Double,softness:Double,scale:Double,law:[Double],latexMass:Double = PhysicsConstants.latexMass,referenceLambdaStd:Double = BalloonCalibration.lambdaStd)->Bool {
        effectiveReferenceLambdaStd == referenceLambdaStd && effectiveLatexMass == latexMass && !persistable && self.terminalMechanics==terminalMechanics && geometry==geometryReferenceIdentity && source==sourceSHA256 && self.bodyCycles==bodyCycles && self.bodyEdges==bodyEdges && terminalVertices==terminal && localEdges==local && nextVertex==next && restBits==rests.map({$0.bitPattern}) && capBits==caps.map({$0.bitPattern}) && bodyThicknessBits==bodyThickness.bitPattern && terminalThicknessBits==terminalThickness.bitPattern && normalVolumeBits==normalVolume.bitPattern && softnessBits==softness.bitPattern && sizeScaleBits==scale.bitPattern && constitutiveLawBits==law.map({$0.bitPattern})
    }

}
#endif
