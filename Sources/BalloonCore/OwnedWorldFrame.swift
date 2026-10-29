#if BALLOON_DONUT_PRODUCT_PREPARATION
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


/// Immutable direct-output frame. Metadata remains marked as requiring a chart
/// and cannot independently enter the retired receipt-based renderer path.
/// A consumer must use this frame's direct drawable values and material sampler.
public struct OwnedWorldFrame: @unchecked Sendable {
    public let metadata: WorldSnapshot
    private let payloads: [DirectValidatedDrawable?]
    private let physicalBoundaries: [[Vector2]]?
    init(metadata:WorldSnapshot,payloads:[DirectValidatedDrawable]) {
        self.metadata=metadata;self.payloads=payloads.map(Optional.some);self.physicalBoundaries=nil
    }
    init(metadata:WorldSnapshot,mixedPayloads:[DirectValidatedDrawable?],physicalBoundaries:[[Vector2]]) {
        self.metadata=metadata;self.payloads=mixedPayloads;self.physicalBoundaries=physicalBoundaries
    }
    public func isOwnedDrawable(_ index:Int)->Bool {payloads.indices.contains(index) && payloads[index] != nil}
    public var drawableCount:Int {payloads.count}
    public func drawableVertices(_ index:Int)->[SIMD2<Float>] {payloads[index]!.localVertices}
    public func drawableOrigin(_ index:Int)->Vector2 {payloads[index]!.origin}
    public func drawableWorldVertices(_ index:Int)->[Vector2] {payloads[index]!.worldVertices}
    public func drawableTriangles(_ index:Int)->[[Int]] {payloads[index]!.triangles}
    public func opticalMembraneStretch(_ index:Int)->[Float] {payloads[index]!.logicalOpticalMembraneStretch}
    public func physicalBoundary(_ index:Int)->[Vector2] { physicalBoundaries?[index] ?? payloads[index]!.physicalBoundary }
    /// Detached numeric values exported from this published physical frame.
    public func renderData(at index: Int) throws -> OwnedDrawableRenderData {
        guard payloads.indices.contains(index), payloads[index] != nil, metadata.balloons.count == payloads.count else {
            throw OwnedRenderDataExportFailure.indexOrFrameBinding
        }
        return payloads[index]!.renderData(balloonID: metadata.balloons[index].id)
    }
    public func numericRenderData(at index: Int) throws -> OwnedDrawableNumericRenderData {
        guard payloads.indices.contains(index), payloads[index] != nil, metadata.balloons.count == payloads.count else {
            throw OwnedRenderDataExportFailure.indexOrFrameBinding
        }
        return try payloads[index]!.numericRenderData(balloonID: metadata.balloons[index].id)
    }
    // Internal diagnostic consumer retains the exact factorized material oracle.
    // App/Metal integration is explicitly outside this first executable slice.
    func drawable(_ index:Int)->DirectValidatedDrawable {payloads[index]!}
}
#endif
