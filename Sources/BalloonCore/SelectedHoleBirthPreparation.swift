#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
#if (BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
import CryptoKit

/// Authenticated, nonpersistable birth preparation. Live owner remains fail-closed.
struct SelectedHoleBirthPreparation {
    static let policyVersion="selected-hole/common-ordinary-material/net-blob-volume/1"
    enum Failure:Error {case unsupportedFamily,identity,actualGeometry,liveOwnerPending(String)}
    let geometry:PreparedApprovedHoleGeometry
    let bodyDomain:RegionBoundaryDomain
    let terminalDomain:RegionBoundaryDomain
    let material:HoleMaterialRecipe.Result
    let reference:BodyGasReference
    let terminalPressure:ShortTerminalPressureReference
    let identity:String
    let persistable=false
    static func prepare(indexData:Data,resourceData:Data,family:String) throws -> Self {
        guard let family=PreparedApprovedHoleGeometry.Family(rawValue:family) else {throw Failure.unsupportedFamily}
        let geometry=try PreparedApprovedHoleGeometry.prepare(indexData:indexData,resourceData:resourceData,family:family)
        return try prepare(geometry: geometry)
    }
    static func prepare(geometry: PreparedApprovedHoleGeometry) throws -> Self {
        let family = geometry.content.family
        let c=geometry.content,n=c.frames.standard.count
        let body=try RegionBoundaryDomain(cycles:[c.bodyOuter,c.bodyHole],membraneEdges:c.bodyMembrane.map{.init(start:$0.a,end:$0.b)},vertexCount:n)
        let terminal=try RegionBoundaryDomain(cycles:[c.nozzleMembers],membraneEdges:c.nozzleMembrane.map{.init(start:$0.a,end:$0.b)},vertexCount:n)
        let poses=[c.frames.deflated,c.frames.standard,c.frames.max].map{$0.map{BodyGasReference.Point(x:$0.x,y:$0.y)}}
        let material=try HoleMaterialRecipe.prepare(family:family.rawValue,outerCount:family.descriptor.outerCount,poses:poses, sizeScale: geometry.sizeScale)
        guard material.edges.map({$0.start})==c.bodyMembrane.map({$0.a}),material.edges.map({$0.end})==c.bodyMembrane.map({$0.b}) else {throw Failure.identity}
        let normalArea=body.signedArea(in:c.frames.standard)
        let normalVolume=4/(3*Double.pi.squareRoot())*pow(normalArea,1.5)
        let t0=0.0028/930/(2*(Double.pi/4*0.075*0.070+(0.135-0.075)*0.024))
        let law=try BodyGasReference.Law(c1:180000,c2:18000,t0:t0,limit:16*0.0254/0.070)
        let environment=try BodyGasReference.Environment(pressure:101325,rt:8.314462618*293.15)
        #if BALLOON_DONUT_PRODUCT_PREPARATION
        let stablePoseArea = geometry.sizeScale != 1
        #else
        let stablePoseArea = false
        #endif
        let reference=try BodyGasReference(poses:poses,areaCycles:body.cycles,edges:material.edges,normalVolume:normalVolume,law:law,canonicalEnvironment:environment,stablePoseArea:stablePoseArea)
        let pN=try reference.canonical(endpoint:.normal).state.pressure.midpoint,pM=try reference.canonical(endpoint:.maximum).state.pressure.midpoint
        // Existing terminal geometry constructor requires exact scalar-area operation order.
        func terminalAnchor(_ frame:[Vector2])->Double {
            ShortTerminalGeometryReference.area(c.nozzleMembers.map{.init(x:frame[$0].x,y:frame[$0].y)})
        }
        let tp=try ShortTerminalPressureReference(identity:policyVersion+"/"+geometry.referenceIdentity,
            deflated:.init(area:terminalAnchor(c.frames.deflated),pressure:0),
            normal:.init(area:terminalAnchor(c.frames.standard),pressure:pN),
            maximum:.init(area:terminalAnchor(c.frames.max),pressure:pM),referenceTerminalThickness:1)
        // Bind exact bits of every proposed installed body rest/cap/mask and normalization.
        var parts=[policyVersion,geometry.referenceIdentity,BodyGasReference.version,BodyGasReference.holeTopologyVersion,
                   BodyGasReference.bulkDemandVersion,HoleMaterialRecipe.version,ShortTerminalPressureReference.version,
                   ShortTerminalGeometryReference.version,geometry.sizeScale == 1 ? "scale1/softness50/bodyThickness1/terminalMechanicalPending" : "uniform-scale/canonicalReferenceSoftness50/bodyThickness1/terminalMechanicalPending"]
        if geometry.sizeScale != 1 { parts.append("uniform-scale/1/\(geometry.sizeScale.bitPattern)") }
        for value in [normalVolume,law.c1,law.c2,law.t0,law.limit,environment.pressure,environment.rt,0.0028] {parts.append(String(value.bitPattern,radix:16))}
        for e in material.edges {parts.append("\(e.start):\(e.end):\(e.rest.bitPattern):\(e.cap.bitPattern):\(e.isBody)")}
        let digest=SHA256.hash(data:Data(parts.joined(separator:"|").utf8)).map{String(format:"%02x",$0)}.joined()
        return Self(geometry:geometry,bodyDomain:body,terminalDomain:terminal,material:material,reference:reference,terminalPressure:tp,identity:digest)
    }
    func validateActualFinalBoundary(_ positions:[Vector2]) throws -> PreparedApprovedHoleGeometry.GeometryReceipt {
        switch geometry.validateFinalBoundary(positions) {case .geometry(let receipt):return receipt;case .refused:throw Failure.actualGeometry}
    }
    func refuseLiveOwner() throws -> Never {
        throw Failure.liveOwnerPending("terminal finalized mechanics; coupled multi-loop constraint/force dispatch; transactional final-boundary validation; archive/owner identity seals")
    }
}
#endif
#endif
