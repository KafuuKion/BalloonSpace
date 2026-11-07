"""Prepare isolated R35 from exact product preimages, never mutate production."""
from pathlib import Path
import datetime,difflib,hashlib,json
H=Path(__file__).resolve().parent
reservation=json.loads((H/'RESERVATION.json').read_text())
def one(s,a,b):
    assert s.count(a)==1,(a[:100],s.count(a));return s.replace(a,b,1)
w=(H/'preimage/PhysicsWorld.swift').read_text();c=(H/'preimage/ContactSolver.swift').read_text();s=(H/'preimage/SoftBalloon.swift').read_text()
helper='''    /// Admit automatic pair transport at the accepted substep time level.
    /// Physical prediction/history and final contact receive this SAME origin.
    /// No provisional pose shift or post-contact achieved-distance inference.
    private func acceptedPairTransport() throws -> (translations:[Vector2],handled:Set<Int>) {
        let bodies=balloons.map{$0.body},count=balloons.count
        var shifts=Array(repeating:Vector2.zero,count:count),handled=Set<Int>()
        guard runtimeBackend == .ownedProduction,ContactSolver.materialRunResponseEnabled,!isRigid,environment.softness.to>0 else {return(shifts,handled)}
        var wanted=deepPairs
        if ContactSolver.earFixMode == "c" || ContactSolver.earFixMode == "ac" {wanted += contactSolver.wrappedPairs}
        guard !wanted.isEmpty else {return(shifts,handled)}
        let positions=bodies.map{$0.solverPositions}
        let centers=positions.map{$0.isEmpty ? Vector2.zero:$0.reduce(Vector2.zero,+)*(1.0/Double($0.count))}
        let contexts=balloons.map{makeExternalHardGateContext($0)}
        let mobile=balloons.enumerated().map { i,b in
            pins[b.id] == nil && drag?.id != b.id && !contexts[i].contactFalloff &&
                !contexts[i].rigid && !contexts[i].windows.contains{$0.movement.x != 0 || $0.movement.y != 0 || $0.obstacle.velocity.x != 0 || $0.obstacle.velocity.y != 0}
        }
        var seen=Set<Int>()
        for (a,b) in wanted {
            guard a>=0,b>=0,a<count,b<count,a != b else {continue}
            let i=min(a,b),j=max(a,b),key=i*count+j
            guard seen.insert(key).inserted,!balloons[i].isRemoving,!balloons[j].isRemoving,
                  balloons[i].layer == balloons[j].layer,!l3ActiveLayers.contains(balloons[i].layer),
                  [i,j].allSatisfy({bodies[$0].runtimeBackend == .reference && !bodies[$0].hasRigidMaterialState &&
                    (bodies[$0].useCurrentNumericalEndpoint || bodies[$0].numericalConstraintResponseEnabled)}) else {continue}
            handled.insert(key)
            let wi=mobile[i] ? 1/bodies[i].solverTotalMass:0,wj=mobile[j] ? 1/bodies[j].solverTotalMass:0
            guard wi.isFinite,wj.isFinite,wi+wj>0 else {continue}
            var direction=centers[j]-centers[i]
            let distance=direction.length
            direction=distance<1e-9 ? Vector2(x:cos(Double(i*7+j)),y:sin(Double(i*7+j))):direction*(1/distance)
            var step=PhysicsWorld.deepOverlapStep
            if deepPairMatrix.indices.contains(key),deepPairMatrix[key] {
                let radii=[i,j].map { k in
                    (bodies[k].worldRegionInputs.filter{!$0.isThroat}.reduce(0.0){$0+max($1.area,0)}/Double.pi).squareRoot()
                }
                step=min(step,max(0,PhysicsWorld.deepOverlapRatio*(radii[0]+radii[1])-distance))
            }
            shifts[i] -= direction*(step*wi/(wi+wj));shifts[j] += direction*(step*wj/(wi+wj))
        }
        for i in shifts.indices {
            let length=shifts[i].length
            if length>PhysicsWorld.deepOverlapTotalStep {shifts[i] *= PhysicsWorld.deepOverlapTotalStep/length}
        }
        guard shifts.contains(where:{$0.x != 0 || $0.y != 0}) else {return(shifts,handled)}
        var pairs:[(Int,Int)]=[]
        for i in bodies.indices where !balloons[i].isRemoving {
            for j in bodies.indices where j>i && !balloons[j].isRemoving && balloons[i].layer == balloons[j].layer {pairs.append((i,j))}
        }
        var sides=ContactSolver.StaticWindowSides(vertexCounts:bodies.map{$0.vertexCount})
        for (i,context) in contexts.enumerated() {
            for wall in context.walls {
                let plane=sides.addPlane(bodyIndex:i,normal:wall.normal,offset:wall.offset)
                for v in positions[i].indices {sides.add(vertex:v,plane:plane)}
            }
            for gate in context.windows where gate.ramp>=1 {
                for (v,p) in positions[i].enumerated() {
                    let sample=gate.sdf.evaluate(p)
                    // A supporting plane retains an already exterior point;
                    // an existing interior point may only improve its current side.
                    let offset=p.dot(sample.normal)-max(0,sample.distance)
                    let plane=sides.addPlane(bodyIndex:i,normal:sample.normal,offset:offset)
                    sides.add(vertex:v,plane:plane)
                }
            }
        }
        shifts=try contactSolver.admitRecoveryTranslations(positions:positions,translations:shifts,balloons:bodies,
            externalClosurePairs:pairs,closureExcludedVertices:sharedNodes.isEmpty ? nil:excludedVertexSets,staticWindowSides:sides)
        try checkProvenanceBodyFailures(phase:"accepted_pair_transport")
        return(shifts,handled)
    }

'''
# Work only inside the active product backend; historical backend text stays exact.
start=w.index('    private func substep(dt: Double) throws {',w.index('private let r141StageCostEnabled'))
w=w[:start]+helper+w[start:]
start=w.index('    private func substep(dt: Double) throws {',w.index('private let r141StageCostEnabled'))
end=w.index('    private func projectWindowsRigid',start);part=w[start:end]
part=one(part,'        let rigidBoundaryPending=isRigid', '''        let acceptedRecovery=try acceptedPairTransport()
        let acceptedTranslations=Dictionary(uniqueKeysWithValues:balloons.enumerated().map{($0.element.id,acceptedRecovery.translations[$0.offset])})
        let acceptedOrigins=Dictionary(uniqueKeysWithValues:balloons.enumerated().map { i,b -> (BalloonID,[Vector2]) in
            let q=b.body.solverPositions,t=acceptedRecovery.translations[i]
            return(b.id,(t.x==0 && t.y==0) ? q:q.map{$0+t})
        })
        let rigidBoundaryPending=isRigid''')
part=one(part,'.map { ($0.id, $0.body.solverPositions) }) : [:]','.map { ($0.id, acceptedOrigins[$0.id]!) }) : [:]')
assert part.count('preparedWetField:preparedWetFields[b.id])')==2
part=part.replace('preparedWetField:preparedWetFields[b.id])','preparedWetField:preparedWetFields[b.id],acceptedTransport:acceptedTranslations[b.id] ?? .zero)')
part=one(part,'r141CaptureContactPhase("prediction-out")','r141CaptureContactPhase("prediction-out",sharedOrigins:preparedPoseOrigins)')
part=one(part,'                if !seen.insert(key).inserted { continue }','                if !seen.insert(key).inserted || acceptedRecovery.handled.contains(key) { continue }')
part=one(part,'            for (i, j) in deepPairs {','            for (i, j) in deepPairs where !acceptedRecovery.handled.contains(min(i,j)*bodies.count+max(i,j)) {')
w=w[:start]+part+w[end:]
w=one(w,'    private func r141CaptureContactPhase(_ phase:String,pass:Int=0) {','    private func r141CaptureContactPhase(_ phase:String,pass:Int=0,sharedOrigins:[BalloonID:[Vector2]]?=nil) {')
w=one(w,'             "positions":positions.map{[$0.x,$0.y]},','             "positions":positions.map{[$0.x,$0.y]},\n             "sharedOrigin":(sharedOrigins?[b.id] ?? []).map{[$0.x,$0.y]},')
# Pure admission wrapper reuses the existing complete external event check.
admit='''    /// One constant translation per body, certified before prediction.
    /// This path writes no body and never substitutes QP coefficients for motion.
    mutating func admitRecoveryTranslations(positions:[[Vector2]],translations:[Vector2],balloons:[SoftBalloon],
        externalClosurePairs:[(Int,Int)],closureExcludedVertices:[Set<Int>]?=nil,
        staticWindowSides:StaticWindowSides=[]) throws -> [Vector2] {
        guard positions.count==balloons.count,translations.count==balloons.count,
              positions.enumerated().allSatisfy({$0.element.count==balloons[$0.offset].vertexCount}),
              translations.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {
            throw ContactLifecycleFailure(reason:"accepted_transport_shape")
        }
        let prepared=PreparedMaterialPose(positions:positions,balloons:balloons)
        var rows:[NumericalSample]=[]
        for (i,j) in externalClosurePairs {
            for (a,b) in [(i,j),(j,i)] {
                let host=balloons[b],domain=prepared.currentDomain(b,next:host.nextVertex)
                for (v,p) in positions[a].enumerated() where domain.contains(p) {
                    guard let near=domain.nearestBoundary(to:p,within:.infinity) else {continue}
                    let edge=positions[b][host.nextVertex[near.edge]]-positions[b][near.edge]
                    let outward=Vector2(x:edge.y,y:-edge.x).normalized(or:Vector2(x:1,y:0))
                    rows.append(.init(a:a,b:b,vertex:v,edge:near.edge,fraction:near.fraction,
                        normal:(near.point-p).normalized(or:outward),distance:near.distance,
                        velocityEnabled:false,frictionCoefficient:0))
                }
            }
        }
        var delta=zip(positions,translations).map{Array(repeating:$0.1,count:$0.0.count)}
        _ = limitMaterialDirection(rows,balloons:balloons,positions:positions,delta:&delta,currentLegalContacts:[],
            externalClosurePairs:externalClosurePairs,closureExcludedVertices:closureExcludedVertices,materialLayers:true,
            staticWindowSides:staticWindowSides,preparedPose:prepared,externalOnly:true,linearTranslations:true)
        return delta.enumerated().map { i,row in row.first ?? translations[i] }
    }

'''
c=one(c,'    private mutating func limitMaterialDirection(',admit+'    private mutating func limitMaterialDirection(')
c=one(c,'        externalOnly:Bool=false,preserveTranslation:Bool=false,','        externalOnly:Bool=false,preserveTranslation:Bool=false,linearTranslations:Bool=false,')
c=one(c,'        do {\n            for bi in balloons.indices where balloons[bi].hasRigidMaterialState {','        do {\n            for bi in balloons.indices where balloons[bi].hasRigidMaterialState && !linearTranslations {')
# Reference prediction owns a single translated q/history origin. Default zero
# leaves all old callers and other backend implementations unchanged.
start=s.index('    public func beginSubstep(dt: Double, env: GasEnvironment, options: SolverOptions) throws {',s.index('    private let regionBendingStageEnabled='))
end=s.index('    ///',s.index('        restartSelfCCDReference()',start)+1)
# Bound the splice with the next public geometry method, not a line number.
part=s[start:end]
part=one(part,'                      preparedWetField: PreparedWetPhysicalField?) throws {','                      preparedWetField: PreparedWetPhysicalField?,acceptedTransport:Vector2 = .zero) throws {')
part=one(part,'        authoredMouthMaterialModeApplied=false','''        guard acceptedTransport.x.isFinite,acceptedTransport.y.isFinite,
              (acceptedTransport.x==0 && acceptedTransport.y==0) || (runtimeBackend == .reference && !hasRigidMaterialState) else {
            throw ContactLifecycleFailure(reason:"accepted_transport_reference_scope")
        }
        authoredMouthMaterialModeApplied=false''')
part=one(part,'        try provenanceBeginEpoch()','''        try provenanceBeginEpoch()
        if acceptedTransport.x != 0 || acceptedTransport.y != 0 {
            workingPositions=workingPositions.map{$0+acceptedTransport}
            updateRegionGeometry()
        }''')
part=one(part,'            referencePredictionAccounting=["inherited":referenceFieldSummary(workingVelocities),','''            referencePredictionAccounting=["acceptedTransport":[acceptedTransport.x,acceptedTransport.y],
                "acceptedOriginPositions":workingPositions.map{[$0.x,$0.y]},
                "acceptedOriginHistory":workingPreviousPositions.map{[$0.x,$0.y]},
                "inherited":referenceFieldSummary(workingVelocities),''')
s=s[:start]+part+s[end:]
post={};patch=''
for name,text in [('PhysicsWorld.swift',w),('ContactSolver.swift',c),('SoftBalloon.swift',s)]:
    p=H/'candidate'/name;assert not p.exists();p.write_text(text)
    before=(H/'preimage'/name).read_text();patch+=''.join(difflib.unified_diff(before.splitlines(True),text.splitlines(True),fromfile='a/Sources/BalloonCore/'+name,tofile='b/Sources/BalloonCore/'+name))
    post[name]=hashlib.sha256(p.read_bytes()).hexdigest()
(H/'R35.patch').write_text(patch)
(H/'CANDIDATE.json').write_text(json.dumps({'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'status':'ISOLATED_NOT_ADOPTED','prePins':reservation['prePins'],'postPins':post,'patchSHA256':hashlib.sha256((H/'R35.patch').read_bytes()).hexdigest(),'patchBytes':len(patch.encode()),'newStoredFields':0,'newPhysicalTolerancesOrIterationBudgets':0,'phase':'geometry-admitted automatic translation -> one translated reference prediction/history and shared origin -> unchanged material/final contact','scope':'current numerical/reference elastic recovery pairs; legacy/L3/rigid-pair paths remain unchanged; third rigid peer checked as a constant translation geometry path','R31GuardPreserved':w.count('b.retreat.isRetreated || b.layerIsExplicit')==1,'AppOrProfileChanges':0,'productionWrites':0},indent=2)+'\n')
print(json.dumps({'postPins':post,'patchBytes':len(patch.encode()),'productionWrites':0}))
