#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
#if (BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

extension SelectedHoleBirthPreparation {
    /// Unpublished region construction only. No SoftBalloon, GasNetwork or provenance seal.
    func makeUnpublishedRegions() throws -> [Region] {
        let c=geometry.content
        _ = try validateActualFinalBoundary(c.frames.standard)
        let body=Region(name:"body",kind:.chamber,vertexIDs:c.bodyMembers,
            deflatedArea:bodyDomain.signedArea(in:c.frames.deflated),
            standardArea:bodyDomain.signedArea(in:c.frames.standard),lambdaStd:BalloonCalibration.lambdaStd,
            boundaryDomain:bodyDomain)
        body.volumeModel = .blob
        body.thicknessScale=1
        body.derivesLambdaStdFromThickness=false
        let terminal=Region(name:"nozzle",kind:.throat,vertexIDs:c.nozzleMembers,
            deflatedArea:terminalPressure.deflated.area,
            standardArea:terminalPressure.normal.area,lambdaStd:PhysicsWorld.nozzleLambdaStd)
        terminal.branchLambda=PhysicsWorld.nozzleLambdaStd
        terminal.thicknessScale=1
        terminal.derivesLambdaStdFromThickness=true
        terminal.lambdaCapRatio=MeshInstantiation.nozzleMaxStretchRatio
        let tip=MeshInstantiation.nozzleTipThickeningDefault,v=c.nozzleMembers
        if tip.count>=2 {terminal.edgeThicknessFactors=[v[1]:tip[0],v[3]:tip[0],v[2]:tip[1]]}
        return [body,terminal]
    }
    /// Outer-loop attachment only; no n-based roots or cross-hole edge guesses.
    func makeUnpublishedNozzle() throws -> NozzleDescriptor {
        let c=geometry.content,p=c.frames.standard,v=c.nozzleMembers
        guard v.count==6,c.nozzle.knot.count==2,c.nozzle.lips.count==2 else {throw Failure.identity}
        var nozzle=NozzleDescriptor(regionIndex:1,chamberIndex:0,knotA:c.nozzle.knot[0],knotB:c.nozzle.knot[1],lipA:c.nozzle.lips[0],lipB:c.nozzle.lips[1])
        nozzle.rootA=v[0];nozzle.rootB=v[5]
        let root=p[v[0]].distance(to:p[v[5]])
        guard root.isFinite,root>1e-9 else {throw Failure.identity}
        nozzle.transitionLength=root*MeshInstantiation.nozzleTransitionLengthRatio
        nozzle.knotWidthRatio=p[nozzle.knotA].distance(to:p[nozzle.knotB])/root*MeshInstantiation.knotWidthRatio
        nozzle.tipWidthRatio=p[nozzle.lipA].distance(to:p[nozzle.lipB])/root*MeshInstantiation.knotTipRatio
        nozzle.referenceRootWidth=root
        return nozzle
    }
}
#endif
#endif
