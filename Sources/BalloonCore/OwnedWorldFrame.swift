import Foundation

// Minimal value reads used by World mechanics. This deliberately does not build
// full material dictionaries or gas target-volume calculations on each read.
struct OwnedWorldRegionInput {
    let name:String,kind:RegionKind,isThroat:Bool
    let boundaryDomain:RegionBoundaryDomain?
    let vertexIDs:[Int]
    let area:Double,standardArea:Double,depth:Double,shapeParameter:Double
    init(_ region:Region,law:LatexLaw) {
        name=region.name;kind=region.kind;isThroat=region.isThroat
        boundaryDomain=region.boundaryDomain;vertexIDs=region.vertexIDs
        area=region.area;standardArea=region.standardArea;depth=region.depth()
        shapeParameter=region.hasSelectedDryGasReference
            ? (region.lastValidatedDryDisplayShapeCoordinate ?? .nan)
            : region.shapeParameter(law:law)
    }
}


/// Immutable published frame: World metadata plus each body's published
/// physical outline, indexed like `metadata.balloons`. Every body is drawn by
/// the reference render path from its snapshot and asset mesh.
public struct OwnedWorldFrame: @unchecked Sendable {
    public let metadata: WorldSnapshot
    private let physicalBoundaries: [[Vector2]]
    init(metadata:WorldSnapshot,physicalBoundaries:[[Vector2]]) {
        self.metadata=metadata;self.physicalBoundaries=physicalBoundaries
    }
    public func physicalBoundary(_ index:Int)->[Vector2] { physicalBoundaries[index] }
}
