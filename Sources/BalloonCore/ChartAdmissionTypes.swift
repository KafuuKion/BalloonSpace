import Foundation
// No production rendering capability is represented by this experimental mode.
enum SelectedHoleChartConsumerCapability: Equatable {
 case diagnosticRawCPU
 #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
 case diagnosticMetalPermittedV2
 #endif
}

#if (BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2) || BALLOON_DONUT_PRODUCT_PREPARATION
enum SelectedHoleChartConsumerFailure:Error {case incompatibleConsumer,unsupportedLegacyGeometry,missingPublication,policy,identity,counts,indices,fields,frame,budget}
enum SelectedHoleAdmittedGeometry {
 case legacy(SelectedHoleMappedMeshV5.Geometry)
 case chart(SelectedHoleIndependentChartRealizer.Geometry)
 var boundary:[Vector2] {switch self{case .legacy(let g):return g.boundary;case .chart(let g):return g.boundary}}
 var reference:String {switch self{case .legacy(let g):return g.reference;case .chart(let g):return g.reference}}
 var policy:String {switch self{case .legacy(let g):return g.policy;case .chart(let g):return g.policy}}
 var digest:String {switch self{case .legacy(let g):return g.digest;case .chart(let g):return g.digest}}
 func requireLegacy()throws->SelectedHoleMappedMeshV5.Geometry {guard case .legacy(let g)=self else{throw SelectedHoleChartConsumerFailure.unsupportedLegacyGeometry};return g}
}
struct SelectedHoleAdmittedAttributes {
 let lambda:[Float],regionShape:[Float],boundaryDistance:[Float],digest:String
 init(_ a:SelectedHoleMappedMeshV5.Attributes){lambda=a.lambda;regionShape=a.regionShape;boundaryDistance=a.boundaryDistance;digest=a.digest}
 init(_ a:SelectedHoleIndependentChartRealizer.LogicalAttributes){lambda=a.lambda;regionShape=a.regionShape;boundaryDistance=a.boundaryDistance;digest=a.digest}
}
#endif
