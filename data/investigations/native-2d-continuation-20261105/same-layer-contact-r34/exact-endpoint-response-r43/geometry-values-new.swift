import Foundation
import Darwin
@testable import BalloonCore
final class RepairValues {
 let selfCCDStartPositions:[Vector2]
 let nextVertex:[Int]
 let prevVertex:[Int]
 let loopOfVertex:[Int]
 let currentNumericalEndpointWallPlanes:[(normal:Vector2,offset:Double)]=[]
 let mainCrossLoopContactEnabled=false
 var currentEndpointConflictScans=0
 var vertexCount:Int {nextVertex.count}
 var referenceEndpointContactTolerance:Double {OrientedBoundaryDomain.numericalSurfaceContactTolerance}
 var usesExactReferenceEndpointContacts:Bool {true}
 init(epoch:[Vector2],next:[Int]) {
  selfCCDStartPositions=epoch;nextVertex=next
  var previous=next;for i in next.indices {previous[next[i]]=i};prevVertex=previous
  loopOfVertex=Array(repeating:0,count:next.count)
 }
    private func referenceEndpointPairs(_ q:[Vector2]) throws -> [(Int,Int)] {
        currentEndpointConflictScans += 1
        if usesExactReferenceEndpointContacts {
            var pairs:[(Int,Int)]=[]
            for i in q.indices {
                let ni=nextVertex[i],a=q[i],b=q[ni]
                for j in (i+1)..<q.count {
                    let nj=nextVertex[j]
                    if ni==j || nj==i || ni==nj {continue}
                    let c=q[j],d=q[nj]
                    if max(a.x,b.x)<min(c.x,d.x) || max(c.x,d.x)<min(a.x,b.x)
                        || max(a.y,b.y)<min(c.y,d.y) || max(c.y,d.y)<min(a.y,b.y) {continue}
                    let ac=try HoleV2Dyadic.sign(a,b,c),ad=try HoleV2Dyadic.sign(a,b,d)
                    if ac*ad>=0 {continue}
                    let ca=try HoleV2Dyadic.sign(c,d,a),cb=try HoleV2Dyadic.sign(c,d,b)
                    if ca*cb<0 {pairs.append((i,j))}
                }
            }
            return pairs
        }
        func on(_ p:Vector2,_ a:Vector2,_ b:Vector2)->Bool {
            let ab=b-a
            return abs(ab.cross(p-a))<=1e-12*ab.length
                && p.x>=min(a.x,b.x)-1e-12 && p.x<=max(a.x,b.x)+1e-12
                && p.y>=min(a.y,b.y)-1e-12 && p.y<=max(a.y,b.y)+1e-12
        }
        var pairs:[(Int,Int)]=[]
        for i in q.indices {
            let ni=nextVertex[i],a=q[i],b=q[ni]
            for j in (i+1)..<q.count {
                let nj=nextVertex[j]
                if ni==j || nj==i || ni==nj {continue}
                let c=q[j],d=q[nj]
                if max(a.x,b.x)+1e-12<min(c.x,d.x) || max(c.x,d.x)+1e-12<min(a.x,b.x)
                    || max(a.y,b.y)+1e-12<min(c.y,d.y) || max(c.y,d.y)+1e-12<min(a.y,b.y) {continue}
                let proper=PolygonMath.segmentsIntersect(a,b,c,d)
                if proper || on(a,c,d) || on(b,c,d) || on(c,a,b) || on(d,a,b) {
                    // Match the actual numerical endpoint: legal touch and
                    // same-loop subpixel folding are not repair/search targets.
                    if !proper {continue}
                    if loopOfVertex[i]==loopOfVertex[j] {
                        if !PolygonMath.hasResolvedSegmentPenetration(a,b,c,d,
                            contactTolerance:referenceEndpointContactTolerance) {continue}
                    }
                    pairs.append((i,j))
                }
            }
        }
        return pairs
    }
    private func projectReferenceEndpointCrossings(_ input:[Vector2],
        domain:OrientedBoundaryDomain,repairs:inout [[String:Any]]) throws -> [Vector2] {
        var q=input
        do {
            try domain.validateReportingConflict(in:q,allowBoundaryContact:true,contactTolerance:referenceEndpointContactTolerance)
            if !usesExactReferenceEndpointContacts {return q}
        } catch let conflict as OrientedBoundaryDomain.ValidationConflict {guard case .edges=conflict else {throw conflict}}
        func basics(_ p:[Vector2])->Bool {
            guard p.allSatisfy({$0.x.isFinite && $0.y.isFinite}),
                  currentNumericalEndpointWallPlanes.allSatisfy({plane in p.allSatisfy{$0.dot(plane.normal)-plane.offset>=0}}) else {return false}
            // The artificial root chord is not a physical material edge.
            // Full boundary and wall checks below judge candidate geometry.
            // Candidate repair uses the same contact semantics as final admission.
            // A legal flattened mouth/wall touch must not veto an unrelated
            // local repair that removes a visible crossing.
            do {try domain.validateReportingConflict(in:p,allowBoundaryContact:true,
                contactTolerance:referenceEndpointContactTolerance)}
            catch let conflict as OrientedBoundaryDomain.ValidationConflict {guard case .edges=conflict else {return false}}
            catch {return false}
            return true
        }
        var pairs=try referenceEndpointPairs(q)
        while !pairs.isEmpty {
            var best:([Vector2],Double,[(Int,Int)],[String:Any])?
            func consider(_ trial:[Vector2],amount:Double,observation:[String:Any]) throws {
                guard best==nil || amount<best!.1,basics(trial) else {return}
                let remaining=try referenceEndpointPairs(trial)
                guard remaining.count<pairs.count else {return}
                var record=observation;record["conflictsBefore"]=pairs.count;record["conflictsAfter"]=remaining.count
                best=(trial,amount,remaining,record)
            }
            for (i,j) in pairs {
                if mainCrossLoopContactEnabled && loopOfVertex[i] != loopOfVertex[j] {continue}
                let ni=nextVertex[i],nj=nextVertex[j]
                for (vertex,other,a,b) in [(i,ni,j,nj),(ni,i,j,nj),(j,nj,i,ni),(nj,j,i,ni)] {
                    let edge=q[b]-q[a],length=edge.length;guard length>1e-12 else {continue}
                    let normal=Vector2(x:-edge.y/length,y:edge.x/length),distance=(q[vertex]-q[a]).dot(normal)
                    let gap=max(1e-12,min(0.00005,0.01*length));var sides:[(Double,String)]=[]
                    let oldEdge=selfCCDStartPositions[b]-selfCCDStartPositions[a],oldLength=oldEdge.length
                    if oldLength>1e-12 {
                        let oldSide=oldEdge.cross(selfCCDStartPositions[vertex]-selfCCDStartPositions[a])/oldLength
                        if abs(oldSide)>1e-12 {sides.append((oldSide>0 ? 1:-1,"accepted-substep"))}
                    }
                    let otherSide=(q[other]-q[a]).dot(normal)
                    if abs(otherSide)>1e-12 {sides.append((otherSide>0 ? 1:-1,"other-current-endpoint"))}
                    var tried:Set<Int>=[]
                    for (side,label) in sides {
                        guard tried.insert(side>0 ? 1:-1).inserted,side*distance<gap else {continue}
                        let movement=side*gap-distance;var trial=q;trial[vertex]+=normal*movement
                        try consider(trial,amount:abs(movement),observation:["kind":"point-edge","pair":[i,j],
                            "vertex":vertex,"oppositeEdge":[a,b],"sideSource":label,"movementM":abs(movement)])
                    }
                }
            }
            if best==nil {
                for (i,j) in pairs {
                    if mainCrossLoopContactEnabled && loopOfVertex[i] != loopOfVertex[j] {continue}
                    for (v,other,a,b) in [(i,nextVertex[i],j,nextVertex[j]),(j,nextVertex[j],i,nextVertex[i])] {
                        let edge=q[b]-q[a],length=edge.length;guard length>1e-12 else {continue}
                        let normal=Vector2(x:-edge.y/length,y:edge.x/length),gap=max(1e-12,min(0.00005,0.01*length))
                        let distances=[v,other].map{(q[$0]-q[a]).dot(normal)}
                        for side in [-1.0,1.0] {
                            let movement=side*max(0,distances.map{gap-side*$0}.max()!);guard movement != 0 else {continue}
                            var trial=q;trial[v]+=normal*movement;trial[other]+=normal*movement
                            try consider(trial,amount:abs(movement),observation:["kind":"point-edge-with-support-neighbor",
                                "pair":[i,j],"vertices":[v,other],"movementM":abs(movement)])
                        }
                    }
                }
            }
            if best==nil {
                var components:[Set<Int>]=[]
                for (i,j) in pairs where loopOfVertex[i]==loopOfVertex[j] {
                    func path(_ start:Int,_ end:Int)->[Int] {
                        var result=[start],k=start
                        while k != end && result.count<=vertexCount {k=nextVertex[k];result.append(k)}
                        return result
                    }
                    let a=path(i,nextVertex[j]),b=path(j,nextVertex[i]),arc=a.count<=b.count ? a:b
                    var support=Set(arc);support.insert(prevVertex[arc.first!]);support.insert(nextVertex[arc.last!])
                    var k=0
                    while k<components.count {
                        if !components[k].isDisjoint(with:support) {support.formUnion(components.remove(at:k));k=0}
                        else {k+=1}
                    }
                    components.append(support)
                }
                for initialSupport in components {
                    var support=initialSupport
                    // A repaired arc may transfer its crossing across a fixed
                    // endpoint. Close over actual incident conflicts instead of
                    // treating the first arbitrary support boundary as final.
                    // Same accepted curve/current endpoint construction, with
                    // all original wall, domain and conflict-decrease checks.
                    while support.count<vertexCount {
                        guard let first=support.first(where:{!support.contains(prevVertex[$0])}),
                              let last=support.first(where:{!support.contains(nextVertex[$0])}) else {break}
                        var ids=[first],k=first
                        while k != last && ids.count<=support.count {k=nextVertex[k];ids.append(k)}
                        guard ids.count==support.count else {break}
                        let old=selfCCDStartPositions[last]-selfCCDStartPositions[first],target=q[last]-q[first],den=old.lengthSquared
                        guard den>1e-24,target.lengthSquared>1e-24 else {break}
                        let real=old.dot(target)/den,imag=old.cross(target)/den;var trial=q
                        for id in ids.dropFirst().dropLast() {
                            let d=selfCCDStartPositions[id]-selfCCDStartPositions[first]
                            trial[id]=q[first]+Vector2(x:real*d.x-imag*d.y,y:imag*d.x+real*d.y)
                        }
                        let amount=ids.map{trial[$0].distance(to:q[$0])}.max() ?? 0
                        try consider(trial,amount:amount,observation:["kind":"conflict-local-curve","vertices":ids,
                            "fixedEndpoints":[first,last],"reference":"accepted-local-curve/current-endpoints",
                            "maximumMovementM":amount,"scale":hypot(real,imag),
                            "initialSupportCount":initialSupport.count])
                        if best != nil {break}
                        var expanded=support
                        for (i,j) in try referenceEndpointPairs(trial) {
                            let incident=[i,nextVertex[i],j,nextVertex[j]]
                            guard incident.contains(where:{support.contains($0)}),
                                  incident.allSatisfy({loopOfVertex[$0]==loopOfVertex[first]}) else {continue}
                            expanded.formUnion(incident)
                        }
                        guard expanded.count>support.count else {break}
                        support=expanded
                    }
                }
            }
            guard let chosen=best else {throw ContactLifecycleFailure(reason:"current_endpoint_local_conflicts_unresolved")}
            q=chosen.0;pairs=chosen.2;repairs.append(chosen.3)
        }
        try domain.validateReportingConflict(in:q,allowBoundaryContact:true,contactTolerance:referenceEndpointContactTolerance)
        return q
    }

    /// Thin or flattened six-point material is legal surface contact, wherever
    /// the shared solve transported it. No wall-distance or root-axis proxy is
    /// needed. Full boundary and hard-contact checks still follow unchanged.
 func run(_ q:[Vector2],domain:OrientedBoundaryDomain,repairs:inout [[String:Any]])throws->[Vector2] {
   try projectReferenceEndpointCrossings(q,domain:domain,repairs:&repairs)
 }
}
func output(_ value:[String:Any])throws {
 print(String(data:try JSONSerialization.data(withJSONObject:value,options:[.sortedKeys]),encoding:.utf8)!)
}
do {
 let env=ProcessInfo.processInfo.environment
 let fixture=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:env["GEOMETRY_WITNESS"]!))) as! [String:Any]
 let parse:([[Double]])->[Vector2]={$0.map{Vector2(x:$0[0],y:$0[1])}}
 let q=parse(fixture["positions"] as! [[Double]]),epoch=parse(fixture["epoch"] as! [[Double]])
 let successors=fixture["successors"] as! [Int],loops=fixture["loops"] as! [[Int]]
 let domain=try OrientedBoundaryDomain(outer:loops[0],holes:Array(loops.dropFirst()))
 let probe=RepairValues(epoch:epoch,next:successors)
 var repairs:[[String:Any]]=[]
 let repaired=try probe.run(q,domain:domain,repairs:&repairs)
 try output(["kind":"result","variant":env["GEOMETRY_VARIANT"]!,
   "input":q.map{[$0.x,$0.y]},"output":repaired.map{[$0.x,$0.y]},"repairs":repairs,
   "maximumMovementM":zip(q,repaired).map{$0.distance(to:$1)}.max() ?? 0,
   "Worlds":0,"physicalFrames":0,"conflictScans":probe.currentEndpointConflictScans])
} catch {try? output(["kind":"failure","error":String(describing:error)]);exit(1)}
