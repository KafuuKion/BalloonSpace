#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
/// NEW explicit ordinary-material policy applied to authenticated approved hole frames.
/// Static prototype. Never consumes donor unstretchedEdgeLength or chamber fields.
enum HoleMaterialRecipe {
    static let version="approved-hole-ordinary-D-taper-net-blob/static-candidate-1"
    enum Failure: Error { case identity, endpointReserve }
    struct Result { let edges:[BodyGasReference.Edge];let local:[Int];let minimumReserveExcess:Double }
    static func prepare(family:String, outerCount:Int, poses:[[BodyGasReference.Point]], sizeScale:Double = 1, lambdaMax:Double = BalloonCalibration.lambdaMax,lambdaStd:Double = BalloonCalibration.lambdaStd) throws -> Result {
        let reserve = try LocalNeckMaterialRecipe.reserve(sizeScale: sizeScale)
        let join:Int,expectedOuter:Int,count:Int
        switch family {case "donut":join=62;expectedOuter=195;count=243
                       case "treble":join=53;expectedOuter=237;count=285
                       default:throw Failure.identity}
        guard outerCount==expectedOuter,poses.count==3,poses.allSatisfy({$0.count==count}) else {throw Failure.identity}
        let local=Array(2..<join)+Array((outerCount-1-join)..<(outerCount-3)),localSet=Set(local)
        let body=Array(2..<(outerCount-3))+Array(outerCount..<count)
        let capLambda=0.999*lambdaMax
        var edges=[BodyGasReference.Edge](),excess=Double.infinity
        for i in body {
            let j=i==count-1 ? outerCount:i+1
            func length(_ p:[BodyGasReference.Point],float:Bool=false)->Double {
                let ax=float ? Double(Float(p[i].x)):p[i].x,ay=float ? Double(Float(p[i].y)):p[i].y
                let bx=float ? Double(Float(p[j].x)):p[j].x,by=float ? Double(Float(p[j].y)):p[j].y
                let dx=bx-ax,dy=by-ay;return (dx*dx+dy*dy).squareRoot()
            }
            let d=length(poses[0]),n=length(poses[1]),m=length(poses[2]),old=n/lambdaStd
            let endpoint=max(max(d,max(n,m)),max(length(poses[0],float:true),max(length(poses[1],float:true),length(poses[2],float:true))))
            var rest=old
            if localSet.contains(i) {
                let row=i<join ? Double(i)+0.5:Double(outerCount)-1.5-Double(i)
                let t=min(max((row-22)/(Double(join)-22),0),1),smooth=t*t*(3-2*t)
                let seed=min(d*(1-smooth)+old*smooth,n)
                let floor=max(endpoint/(0.95*capLambda),(endpoint+reserve)/capLambda)
                rest=max(seed,floor*(1+1e-12))
                let cap=capLambda*rest,margin=cap-endpoint-max(reserve,0.05*cap)
                guard rest.isFinite,rest>0,rest<=1.30*max(d,old),rest<=n,margin>=0 else {throw Failure.endpointReserve}
                excess=min(excess,margin)
            }
            guard endpoint<capLambda*rest else {throw Failure.endpointReserve}
            edges.append(.init(start:i,end:j,rest:rest,cap:capLambda*rest,isBody: !localSet.contains(i)))
        }
        return Result(edges:edges,local:local,minimumReserveExcess:excess)
    }
}
#endif
