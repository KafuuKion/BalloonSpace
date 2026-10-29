#if BALLOON_DONUT_PRODUCT_PREPARATION
/// One incomplete ordinary-target proposal family. Values only: caller binds
/// the real owner/witness and reserves the existing pass/plane/export ledgers.
enum OwnedNormalClearanceConstruction {
    typealias I=SoftBalloon.RestorationInterval
    typealias P=SoftBalloon.HardContactPlane
    typealias Envelope=SelectedHoleVirtualPartitionAdmissibility.EndpointEnvelope
    typealias Triangle=SelectedHoleVirtualPartitionAdmissibility.Triangle
    struct Failure:Error,CustomStringConvertible {let reason:String;var description:String {reason}}
    struct V {let x:I,y:I}
    struct Output {let points:[Vector2];let vertex:Int;let scalar:Double;let direction:Vector2;let displacement:Double}
    struct Phase {
        let fixed:[Vector2],variableBase:V,direction:V,envelope:Envelope,error:Vector2
    }
    struct Choice {let vertex:Int,scalar:Double;let range:ScalarRange;let target:Phase,half:Phase;let triples:[Triangle]}
    struct ScalarRange {
        private(set) var lower:Double=0
        private(set) var upper:Double
        init(upper:Double) throws {
            guard upper.isFinite,upper>0 else {throw Failure(reason:"finite_range")};self.upper=upper
        }
        mutating func intersect(lower:Double,upper:Double) throws {
            guard lower.isFinite,upper.isFinite else {throw Failure(reason:"nonfinite_interval")}
            self.lower=Swift.max(self.lower,lower);self.upper=Swift.min(self.upper,upper)
            guard self.lower<self.upper else {throw Failure(reason:"empty_interval")}
        }
        /// Sufficient LOWER affine bound for s>=0. Strict boundary selection is
        /// separate; no interval straddling zero is divided.
        mutating func cut(base:I,gain:I,margin:Double) throws {
            guard margin.isFinite else {throw Failure(reason:"nonfinite_margin")}
            if gain.isExactZero {
                guard base.lo>margin else {throw Failure(reason:"constant_cut")};return
            }
            guard gain.lo>0 || gain.hi<0 else {throw Failure(reason:"uncertain_gain")}
            let root=try (I(margin)-I(base.lo))/I(gain.lo)
            if gain.lo>0 {try intersect(lower:root.hi,upper:upper)}
            else {try intersect(lower:lower,upper:root.lo)}
        }
        func select() throws -> Double {
            let s=lower.nextUp
            guard s.isFinite,s>0,s>lower,s<upper else {throw Failure(reason:"no_representable_interior")}
            return s
        }
    }
    static func bits(_ points:[Vector2])->[[String]] {points.map{[String($0.x.bitPattern,radix:16),String($0.y.bitPattern,radix:16)]}}
    static func row(_ i:I)->[Double] {[i.lo,i.hi]}
    static func fail(_ reason:String)throws->Never {throw Failure(reason:reason)}
    static func witnessIDs(_ conflict:OwnedRuntimeGeometry.PhysicalEndpointConflict,base:[Vector2],successors:[Int],predecessors:[Int]) throws -> [Int] {
        guard !conflict.collectionComplete,conflict.matches(base),base.count==successors.count,base.count==predecessors.count,
              case let .adjacent(a,b,c)=conflict.conflict,Set([a,b,c]).count==3,
              [a,b,c].allSatisfy({base.indices.contains($0)}),successors[a]==b,successors[b]==c,
              predecessors[b]==a,predecessors[c]==b,conflict.supportVertexIDs==[a,b,c] else {try fail("unsupported_or_stale_first_adjacent_witness")}
        return [a,b,c]
    }
    static func commonPlane(ids:[Int],planes:[Int:[P]]) throws -> P {
        guard ids.count==3,Set(ids).count==3,let first=planes[ids[0]],first.count==1 else {try fail("single_common_plane_required")}
        let plane=first[0]
        for id in ids {
            guard let list=planes[id],list.count==1,
                  list[0].normal.x.bitPattern==plane.normal.x.bitPattern,
                  list[0].normal.y.bitPattern==plane.normal.y.bitPattern,
                  list[0].offset.bitPattern==plane.offset.bitPattern else {try fail("single_common_plane_required")}
        }
        return plane
    }
    static func v(_ p:Vector2)throws->V {try V(x:I(p.x),y:I(p.y))}
    static func add(_ a:V,_ b:V)throws->V {try V(x:a.x+b.x,y:a.y+b.y)}
    static func sub(_ a:V,_ b:V)throws->V {try V(x:a.x-b.x,y:a.y-b.y)}
    static func mul(_ a:V,_ b:I)throws->V {try V(x:a.x*b,y:a.y*b)}
    static func cross(_ a:V,_ b:V)throws->I {try a.x*b.y-a.y*b.x}
    static func dot(_ a:V,_ b:V)throws->I {try a.x*b.x+a.y*b.y}
    static func mag(_ a:I)->Double {Swift.max(abs(a.lo),abs(a.hi))}
    static func upAdd(_ a:Double,_ b:Double)throws->Double {try (I(a)+I(b)).hi}
    static func upMul(_ a:Double,_ b:Double)throws->Double {try (I(a)*I(b)).hi}
    static func spacing(_ a:I)throws->Double {
        let m=mag(a),e=m.nextUp-m
        guard m.isFinite,m.nextUp.isFinite,e.isFinite,e>0 else {try fail("rounding_envelope")};return e
    }
    static func expand(_ a:I,_ e:Double)throws->I {try I((a-I(e)).lo,(a+I(e)).hi)}
    static func norm(_ a:V)throws->I {try dot(a,a).squareRoot()}
    static func errorNorm(_ e:Vector2)throws->Double {
        // Upper L1 norm safely bounds the Euclidean reconstruction error.
        try upAdd(e.x,e.y)
    }
    static func halfPoint(epoch:Vector2,target:Vector2)->Vector2 {epoch+(target-epoch)*0.5}
    static func direction(_ plane:P)throws->Vector2 {
        try DirectDrawableNumerics.requireArithmetic()
        let n=try v(plane.normal),certified=try norm(n),length=plane.normal.length
        guard certified.lo>0,length.isFinite,length>0,plane.offset.isFinite else {try fail("normal_unresolved")}
        let d=Vector2(x:SoftBalloon.restorationRoundedDivide(plane.normal.x,length),
                      y:SoftBalloon.restorationRoundedDivide(plane.normal.y,length))
        guard HoleGeometryKernel.finite(d),try dot(v(d),v(d)).lo>0,try dot(n,v(d)).lo>0 else {try fail("normal_unresolved")}
        return d
    }
    /// Cap disk roots are inward enclosures. No tolerant discriminant or closed
    /// endpoint rescue. Reconstruction radius was already subtracted by caller.
    static func disk(base:V,direction:V,center:Vector2,radius:Double,range:inout ScalarRange) throws -> (I,I) {
        guard radius.isFinite,radius>0 else {try fail("cap_radius")}
        let a=try sub(base,v(center)),aa=try dot(direction,direction),b=try dot(a,direction)
        guard aa.lo>0 else {try fail("disk_direction")}
        let c=try dot(a,a)-I(radius)*I(radius)
        let discriminant=try b*b-aa*c
        guard discriminant.lo>0 else {try fail("disk_discriminant")}
        let root=try discriminant.squareRoot()
        let lower=try (-b-root)/aa,upper=try (-b+root)/aa
        try range.intersect(lower:lower.hi,upper:upper.lo)
        return (lower,upper)
    }
    /// Exact declared operation graph enclosed with full spacing at each RN64.
    static func variableBoxes(base:Vector2,epoch:Vector2,direction:Vector2,upper:Double) throws -> (Envelope.Box,Vector2,Envelope.Box,Vector2) {
        func coordinate(_ p:Double,_ e:Double,_ d:Double)throws->(I,Double,I,Double) {
            let product=try I(0,upper)*I(d),ep=try spacing(product)
            let sum=try I(p)+expand(product,ep),es=try spacing(sum)
            let q=try expand(sum,es),eq=try upAdd(ep,es)
            let difference=try q-I(e),ed=try spacing(difference)
            let halfProduct=try expand(difference,ed)*I(0.5),eh=try spacing(halfProduct)
            let halfSum=try I(e)+expand(halfProduct,eh),ea=try spacing(halfSum)
            let h=try expand(halfSum,ea)
            let error=try upAdd(upAdd(upMul(0.5,eq),upMul(0.5,ed)),upAdd(eh,ea))
            return(q,eq,h,error)
        }
        let x=try coordinate(base.x,epoch.x,direction.x),y=try coordinate(base.y,epoch.y,direction.y)
        return(Envelope.Box(x:x.0,y:y.0),Vector2(x:x.1,y:y.1),Envelope.Box(x:x.2,y:y.2),Vector2(x:x.3,y:y.3))
    }
    static func phases(vertex:Int,base:[Vector2],epoch:[Vector2],half:[Vector2],direction:Vector2,upper:Double) throws -> (Phase,Phase) {
        let boxes=try variableBoxes(base:base[vertex],epoch:epoch[vertex],direction:direction,upper:upper)
        var targetBoxes=try base.map{try Envelope.Box(x:I($0.x),y:I($0.y))}
        var halfBoxes=try half.map{try Envelope.Box(x:I($0.x),y:I($0.y))}
        targetBoxes[vertex]=boxes.0;halfBoxes[vertex]=boxes.2
        let targetEnvelope=try Envelope(boxes:targetBoxes),halfEnvelope=try Envelope(boxes:halfBoxes)
        let halfBase=try add(v(epoch[vertex]),mul(sub(v(base[vertex]),v(epoch[vertex])),I(0.5)))
        return(Phase(fixed:base,variableBase:try v(base[vertex]),direction:try v(direction),envelope:targetEnvelope,error:boxes.1),
               Phase(fixed:half,variableBase:halfBase,direction:try mul(v(direction),I(0.5)),envelope:halfEnvelope,error:boxes.3))
    }
    static func affine(_ t:Triangle,vertex:Int,phase:Phase)throws->(I,I) {
        func point(_ i:Int)throws->V {i==vertex ? phase.variableBase : try v(phase.fixed[i])}
        let a=try point(t.a),b=try point(t.b),c=try point(t.p)
        let base=try cross(sub(b,a),sub(c,a))*I(Double(t.sign))
        let derivative:I
        if vertex==t.a {derivative=try cross(phase.direction,sub(b,c))}
        else if vertex==t.b {derivative=try cross(phase.direction,sub(c,a))}
        else if vertex==t.p {derivative=try cross(sub(b,a),phase.direction)}
        else {try fail("incidence_closure")}
        return(base,try derivative*I(Double(t.sign)))
    }
    static func reconstructionDeterminantError(_ t:Triangle,vertex:Int,phase:Phase)throws->Double {
        let boxes=phase.envelope.boxes
        func relative(_ i:Int)throws->Vector2 {try Vector2(x:mag(boxes[i].x-boxes[t.a].x),y:mag(boxes[i].y-boxes[t.a].y))}
        func err(_ i:Int)->Vector2 {i==vertex ? phase.error : .zero}
        let u=try relative(t.b),w=try relative(t.p),ea=err(t.a),eb=err(t.b),ec=err(t.p)
        let du=try Vector2(x:upAdd(ea.x,eb.x),y:upAdd(ea.y,eb.y))
        let dw=try Vector2(x:upAdd(ea.x,ec.x),y:upAdd(ea.y,ec.y))
        let terms=try [upMul(u.x,dw.y),upMul(u.y,dw.x),upMul(w.y,du.x),upMul(w.x,du.y),upMul(du.x,dw.y),upMul(du.y,dw.x)]
        return try terms.reduce(0){try upAdd($0,$1)}
    }
    static func branch(_ ids:[Int],epoch:[Vector2])throws->(Triangle,I) {
        guard ids.count==3,Set(ids).count==3,ids.allSatisfy({epoch.indices.contains($0)}) else {try fail("branch_input")}
        let o=try cross(sub(v(epoch[ids[1]]),v(epoch[ids[0]])),sub(v(epoch[ids[2]]),v(epoch[ids[0]])))
        guard o.lo>0 || o.hi<0 else {try fail("epoch_branch_unresolved")}
        return (Triangle(a:ids[0],b:ids[1],p:ids[2],sign:o.lo>0 ? 1 : -1),o)
    }
    static func strictLocal(_ points:[Vector2],triples:[Triangle])throws {
        let tolerance=PreparedApprovedHoleGeometry.lengthTolerance
        for t in triples {
            for ids in [[t.a,t.b,t.p],[t.b,t.p,t.a]] {
                let edge=points[ids[1]]-points[ids[0]],relative=points[ids[2]]-points[ids[0]]
                let length=edge.length,determinant=Double(t.sign)*edge.cross(relative),threshold=tolerance*length
                guard length.isFinite,length>tolerance,determinant.isFinite,threshold.isFinite,determinant>threshold else {try fail("selected_adjacent_postcheck")}
            }
        }
    }
    static func selectedProgress(base:[Vector2],epoch:[Vector2],candidate:[Vector2],vertex:Int)throws->Double {
        guard base.count==candidate.count,epoch.count==candidate.count,base.indices.contains(vertex),
              candidate.allSatisfy(HoleGeometryKernel.finite) else {try fail("selected_input")}
        let movement=(candidate[vertex]-base[vertex]).length
        guard movement.isFinite,movement>0,candidate[vertex] != base[vertex],candidate != epoch else {try fail("selected_no_progress")}
        return movement
    }
    static func construct(base:[Vector2],epoch:[Vector2],entry:[Vector2],anchor:[Vector2],
        successors:[Int],predecessors:[Int],witness:[Int],planes:[Int:[P]],
        caps:[Int:SoftBalloon.RestorationCapCheck],correctionLimit:Double,readout:inout [String:Any]) throws -> Output {
        let n=base.count
        guard (3...256).contains(n),epoch.count==n,entry.count==n,anchor.count==n,successors.count==n,predecessors.count==n,
              witness.count==3,Set(witness).count==3,witness.allSatisfy({base.indices.contains($0)}),
              !correctionLimit.isNaN,correctionLimit>0,planes.count<=n else {try fail("input")}
        // One bounded metadata visit per vertex, rather than five array passes.
        for i in base.indices {
            guard HoleGeometryKernel.finite(base[i]),HoleGeometryKernel.finite(epoch[i]),
                  HoleGeometryKernel.finite(entry[i]),HoleGeometryKernel.finite(anchor[i]),
                  base.indices.contains(successors[i]),base.indices.contains(predecessors[i]),
                  predecessors[successors[i]]==i,successors[predecessors[i]]==i else {try fail("input")}
        }
        let plane=try commonPlane(ids:witness,planes:planes),d=try direction(plane),di=try v(d),dn=try norm(di)
        readout["directionBits"]=bits([d])[0]
        var half=[Vector2](),halfBits=[[String]]()
        half.reserveCapacity(n);halfBits.reserveCapacity(n)
        for i in base.indices {
            let h=halfPoint(epoch:epoch[i],target:base[i])
            guard HoleGeometryKernel.finite(h) else {try fail("half_base_nonfinite")}
            half.append(h);halfBits.append(bits([h])[0])
        }
        readout["halfBaseBits"]=halfBits
        guard planes.values.allSatisfy({!$0.isEmpty}) else {try fail("empty_plane_entry")}
        let entries=planes.flatMap{i,ps in ps.map{(vertex:i,plane:$0)}}
        guard entries.count<=512,entries.allSatisfy({base.indices.contains($0.vertex)}) else {try fail("plane_scope")}
        // Four finite-dot/contains calls per entry. Cached unchanged vertices
        // are checked in every option; no unsupported plane is omitted.
        let fixed=entries.map{item -> (Bool,Bool) in
            let p=item.plane,i=item.vertex
            return(base[i].dot(p.normal).isFinite && p.contains(base[i]),half[i].dot(p.normal).isFinite && p.contains(half[i]))
        }
        var choices=[Choice](),options=[[String:Any]]()
        var optionAttempts=0,epochBranchAttempts=0,phaseOrientationAttempts=0,predicateBoundAttempts=0,diskAttempts=0
        defer {
            readout["options"]=options;readout["optionAttempts"]=optionAttempts
            readout["epochBranchAttempts"]=epochBranchAttempts;readout["phaseOrientationAttempts"]=phaseOrientationAttempts
            readout["predicateBoundAttempts"]=predicateBoundAttempts;readout["diskAttempts"]=diskAttempts
        }
        for vertex in witness {
            optionAttempts += 1
            var option:[String:Any]=["vertex":vertex,"accepted":false],cuts=[[String:Any]]()
            do {
                let incident=[predecessors[vertex],vertex]
                guard incident.allSatisfy({base.indices.contains($0)}),successors[predecessors[vertex]]==vertex else {try fail("incidence")}
                var upper=Double.greatestFiniteMagnitude
                for edge in incident {
                    guard let cap=caps[edge],cap.valid,cap.isPrimary,cap.edge==edge,cap.successor==successors[edge] else {try fail("cap_provenance")}
                    let neighbor=edge==vertex ? successors[vertex] : edge
                    let delta=try sub(v(base[vertex]),v(base[neighbor]))
                    let distance:Double
                    if delta.x.isExactZero && delta.y.isExactZero {distance=0}
                    else {distance=try norm(delta).hi}
                    upper=Swift.min(upper,try ((I(distance)+I(cap.sourceCap))/I(dn.lo)).hi)
                }
                var range=try ScalarRange(upper:upper)
                option["provisionalUpper"]=upper
                let pair=try phases(vertex:vertex,base:base,epoch:epoch,half:half,direction:d,upper:upper)
                let target=pair.0,h=pair.1,error=try errorNorm(target.error)
                option["phaseEnclosures"]=[target,h].map{phase in
                    ["variableBase":[row(phase.variableBase.x),row(phase.variableBase.y)],
                     "variableBox":[row(phase.envelope.boxes[vertex].x),row(phase.envelope.boxes[vertex].y)],
                     "centerBox":[row(phase.envelope.center.x),row(phase.envelope.center.y)],
                     "direction":[row(phase.direction.x),row(phase.direction.y)]]}
                var disks=[[String:Any]]()
                option["targetReconstructionError"]=[target.error.x,target.error.y]
                option["halfReconstructionError"]=[h.error.x,h.error.y]
                for edge in incident {
                    let cap=caps[edge]!,neighbor=edge==vertex ? successors[vertex] : edge
                    let radius=try (I(cap.sourceCap)-I(error)).lo
                    diskAttempts += 1
                    let roots=try disk(base:v(base[vertex]),direction:di,center:base[neighbor],radius:radius,range:&range)
                    disks.append(["kind":"incident_cap","edge":edge,"neighbor":neighbor,"radius":radius,"lowerRoot":row(roots.0),"upperRoot":row(roots.1)])
                }
                if correctionLimit.isFinite {
                    let radius=try (I(correctionLimit)-I(error)).lo
                    diskAttempts += 1
                    let entryRoots=try disk(base:v(base[vertex]),direction:di,center:entry[vertex],radius:radius,range:&range)
                    disks.append(["kind":"entry_correction","radius":radius,"lowerRoot":row(entryRoots.0),"upperRoot":row(entryRoots.1)])
                    diskAttempts += 1
                    let anchorRoots=try disk(base:v(base[vertex]),direction:di,center:anchor[vertex],radius:radius,range:&range)
                    disks.append(["kind":"anchor_correction","radius":radius,"lowerRoot":row(anchorRoots.0),"upperRoot":row(anchorRoots.1)])
                }
                option["diskCuts"]=disks
                for (index,item) in entries.enumerated() where item.vertex != vertex {
                    guard fixed[index].0 && fixed[index].1 else {try fail("fixed_actual_plane")}
                }
                var planeCuts=[[String:Any]]()
                for (phaseIndex,phase) in [target,h].enumerated() {
                    let normal=try v(plane.normal)
                    let baseGap=try dot(normal,phase.variableBase)-I(plane.offset)
                    let gain=try dot(normal,phase.direction)
                    let reconstruction=try upAdd(upMul(abs(plane.normal.x),phase.error.x),upMul(abs(plane.normal.y),phase.error.y))
                    planeCuts.append(["phase":phaseIndex,"base":row(baseGap),"gain":row(gain),"reconstructionSupport":reconstruction])
                    try range.cut(base:baseGap,gain:gain,margin:reconstruction)
                }
                option["planeCuts"]=planeCuts
                var triples=[Triangle](),branchRows=[[String:Any]]()
                for center in [predecessors[vertex],vertex,successors[vertex]] {
                    guard base.indices.contains(center),base.indices.contains(predecessors[center]),base.indices.contains(successors[center]) else {try fail("incidence")}
                    epochBranchAttempts += 1
                    let selectedBranch=try branch([predecessors[center],center,successors[center]],epoch:epoch),t=selectedBranch.0
                    if !triples.contains(t) {triples.append(t);branchRows.append(["vertices":t.vertices,"sign":t.sign,"epochOrientation":row(selectedBranch.1)])}
                }
                option["triples"]=branchRows
                for (phaseIndex,phase) in [target,h].enumerated() {
                    for t in triples {
                        phaseOrientationAttempts += 1
                        let coefficients=try affine(t,vertex:vertex,phase:phase)
                        if t.vertices==witness {guard coefficients.1.lo>0 else {try fail("witness_gain_not_positive")}}
                        let second=Triangle(a:t.b,b:t.p,p:t.a,sign:t.sign)
                        predicateBoundAttempts += 1
                        let firstBound=try phase.envelope.bound(t)
                        predicateBoundAttempts += 1
                        let secondBound=try phase.envelope.bound(second)
                        let reconstruction=try reconstructionDeterminantError(t,vertex:vertex,phase:phase)
                        let margin=try upAdd(Swift.max(firstBound.strictTarget,secondBound.strictTarget),reconstruction).nextUp
                        guard margin.isFinite else {try fail("predicate_envelope")}
                        cuts.append(["phase":phaseIndex,"vertices":t.vertices,"sign":t.sign,
                            "base":row(coefficients.0),"gain":row(coefficients.1),"margin":margin,"reconstructionDeterminantError":reconstruction,
                            "firstLiteralThreshold":firstBound.literalThreshold,"firstFloatThreshold":firstBound.floatThreshold,
                            "secondLiteralThreshold":secondBound.literalThreshold,"secondFloatThreshold":secondBound.floatThreshold,
                            "predicateBounds":[firstBound,secondBound].map{["representation":$0.representation,
                                "literalArithmetic":$0.literalArithmetic,"floatArithmetic":$0.floatArithmetic,
                                "literalThreshold":$0.literalThreshold,"floatThreshold":$0.floatThreshold,"strictTarget":$0.strictTarget]}])
                        try range.cut(base:coefficients.0,gain:coefficients.1,margin:margin)
                    }
                }
                let scalar=try range.select()
                option["lower"]=range.lower;option["upper"]=range.upper;option["scalarBits"]=String(scalar.bitPattern,radix:16)
                option["accepted"]=true
                choices.append(Choice(vertex:vertex,scalar:scalar,range:range,target:target,half:h,triples:triples))
            } catch {option["reason"]=String(describing:error)}
            option["cuts"]=cuts;options.append(option)
        }
        guard let chosen=choices.min(by:{$0.scalar == $1.scalar ? $0.vertex<$1.vertex : $0.scalar<$1.scalar}) else {try fail("no_supported_scalar_option")}
        readout["selectedVertex"]=chosen.vertex;readout["selectedScalarBits"]=String(chosen.scalar.bitPattern,radix:16)
        var q=base;q[chosen.vertex]=base[chosen.vertex]+d*chosen.scalar
        // One selected traversal builds the actual half-step, retains exact
        // bits, and applies the same finite/box/progress predicates together.
        var h=[Vector2](),qBits=[[String]](),hBits=[[String]](),differentFromEpoch=false,reconstructionValid=true
        h.reserveCapacity(n);qBits.reserveCapacity(n);hBits.reserveCapacity(n)
        for i in q.indices {
            let hp=halfPoint(epoch:epoch[i],target:q[i])
            let qb=chosen.target.envelope.boxes[i],hb=chosen.half.envelope.boxes[i]
            if !(HoleGeometryKernel.finite(q[i]) && HoleGeometryKernel.finite(hp)
                 && q[i].x>=qb.x.lo && q[i].x<=qb.x.hi && q[i].y>=qb.y.lo && q[i].y<=qb.y.hi
                 && hp.x>=hb.x.lo && hp.x<=hb.x.hi && hp.y>=hb.y.lo && hp.y<=hb.y.hi) {reconstructionValid=false}
            if q[i] != epoch[i] {differentFromEpoch=true}
            h.append(hp);qBits.append(bits([q[i]])[0]);hBits.append(bits([hp])[0])
        }
        readout["constructedTargetBits"]=qBits;readout["constructedHalfBits"]=hBits
        readout["selectedReconstructionBoxesValidated"]=reconstructionValid
        guard reconstructionValid else {try fail("selected_reconstruction_box")}
        let movement=(q[chosen.vertex]-base[chosen.vertex]).length
        guard movement.isFinite,movement>0,q[chosen.vertex] != base[chosen.vertex],differentFromEpoch else {try fail("selected_no_progress")}
        for item in entries {
            guard q[item.vertex].dot(item.plane.normal).isFinite,item.plane.contains(q[item.vertex]),
                  h[item.vertex].dot(item.plane.normal).isFinite,item.plane.contains(h[item.vertex]) else {try fail("selected_actual_plane")}
        }
        for edge in [predecessors[chosen.vertex],chosen.vertex] {
            let cap=caps[edge]!,next=successors[edge]
            for pose in [q,h] {
                let length=pose[edge].distance(to:pose[next])
                guard length.isFinite,length<=cap.sourceCap else {try fail("selected_primary_cap")}
            }
        }
        if correctionLimit.isFinite {
            guard q[chosen.vertex].distance(to:entry[chosen.vertex])<=correctionLimit,
                  q[chosen.vertex].distance(to:anchor[chosen.vertex])<=correctionLimit else {try fail("selected_correction")}
        }
        // Exactly TWO selected full conversions; zero per-option conversions or
        // full validators. The unchanged candidate path supplies global checks.
        readout["selectedCenteredConversions"]=1
        let qf=try SelectedHoleVirtualPartitionAdmissibility.centeredFloat(q)
        readout["selectedCenteredConversions"]=2
        let hf=try SelectedHoleVirtualPartitionAdmissibility.centeredFloat(h)
        var localPostcheckAttempts=0
        defer {readout["selectedLocalPostcheckAttempts"]=localPostcheckAttempts}
        for pose in [q,qf,h,hf] {localPostcheckAttempts += 1;try strictLocal(pose,triples:chosen.triples)}
        readout["selectedLocalPostchecks"]=true;readout["adjustmentDisplacement"]=movement
        return Output(points:q,vertex:chosen.vertex,scalar:chosen.scalar,direction:d,displacement:movement)
    }
}
#endif
