"""Isolate a generic prepared-endpoint pair-transport repair; live product remains R33/R31."""
from pathlib import Path
import json,hashlib,shutil,datetime,difflib
H=Path(__file__).resolve().parent;ROOT=next(p for p in H.parents if (p/'Package.swift').exists());src=ROOT/'Sources/BalloonCore/PhysicsWorld.swift';sha=lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest()
assert sha(src)=='e8353fff96c26f623a6989bd9d10fc983f4b130e3c780c4c86ff1db62ec09cb6';assert not (H/'CANDIDATE.json').exists()
(H/'preimage').mkdir();shutil.copy2(src,H/'preimage/PhysicsWorld.swift');s=src.read_text()
needle='        numericalWindowRecoveryOrigins = preparedPoseOrigins'
assert s.count(needle)==1;s=s.replace(needle,'        var deferredPairTransport: [BalloonID: Vector2] = [:]\n'+needle,1)
helper='''        // A prepared endpoint is selected again after internal mechanics.
        // Keep automatic pair transport in that desired endpoint, not in a
        // temporary pose/history that the shared solve may later replace.
        func applyPairRecovery(_ shifts: [Vector2]) throws {
            for (k, body) in bodies.enumerated() {
                var s = shifts[k]
                let len = s.length
                if len <= 0 { continue }
                if len > PhysicsWorld.deepOverlapTotalStep { s = s * (PhysicsWorld.deepOverlapTotalStep / len) }
                let id = balloons[k].id
                if preparedPoseOrigins[id] != nil && !body.hasRigidMaterialState {
                    deferredPairTransport[id, default: .zero] += s
                    continue
                }
                for vi in 0..<body.vertexCount { body.shiftPrevious(vertex: vi, by: s); try checkProvenanceBodyFailures(phase: "history_transport") }
                body.translate(by: s)
                try checkProvenanceBodyFailures(phase: "shared_transport")
            }
        }
'''
needle='        func currentExternalClosurePairs()->[(Int,Int)] {';assert s.count(needle)==1;s=s.replace(needle,helper+needle,1)
start=s.index('        func applyPairRecovery(');end=s.index('        // 5. 腔面积',start);part=s[start:end]
old='''            for (k, body) in bodies.enumerated() {
                var s = shift[k]
                let len = s.length
                if len <= 0 { continue }
                if len > PhysicsWorld.deepOverlapTotalStep { s = s * (PhysicsWorld.deepOverlapTotalStep / len) }
                for vi in 0..<body.vertexCount { body.shiftPrevious(vertex: vi, by: s); try checkProvenanceBodyFailures(phase: "history_transport") }
                body.translate(by: s)
                try checkProvenanceBodyFailures(phase: "shared_transport")
            }'''
assert part.count(old)==2;part=part.replace(old,'            try applyPairRecovery(shift)');s=s[:start]+part+s[end:]
old='''                    guard let exit=numericalWindowRecoverySides[instance.id]?.values.first else {return target}
                    // Add one rigid recovery component to the prepared material
                    // target, not to the live pose before gas/area preparation.
                    // Outer boundary and holes receive exactly the same delta.
                    let amount=min(target.reduce(0.0){max($0,exit.offset-$1.dot(exit.normal))},
                                   numericalWindowRecoveryBudget(for:instance))
                    let delta=exit.normal*amount
                    if amount>0,!target.isEmpty {
                        recoveryTransport[instance.id]=(exit.normal,amount,
                            target.reduce(Vector2.zero,+)*(1.0/Double(target.count)))
                    }'''
new='''                    let pair=deferredPairTransport[instance.id]
                    let exit=numericalWindowRecoverySides[instance.id]?.values.first
                    guard pair != nil || exit != nil else {return target}
                    // Automatic window/pair transport shares the same desired
                    // endpoint and admission. History receives only its achieved
                    // coherent component after that admission below.
                    let windowAmount=exit.map { side in
                        min(target.reduce(0.0){max($0,side.offset-$1.dot(side.normal))},
                            numericalWindowRecoveryBudget(for:instance))
                    } ?? 0
                    let windowDelta=exit.map{$0.normal*windowAmount} ?? .zero
                    let delta=pair.map{$0+windowDelta} ?? windowDelta
                    let amount=pair == nil ? windowAmount:delta.length
                    let normal=pair == nil ? (exit?.normal ?? .zero):(amount>0 ? delta*(1/amount):.zero)
                    if amount>0,!target.isEmpty {
                        recoveryTransport[instance.id]=(normal,amount,
                            target.reduce(Vector2.zero,+)*(1.0/Double(target.count)))
                    }'''
assert s.count(old)==1;s=s.replace(old,new,1)
s=s.replace('''            // is automatic window recovery. Transport its history by that same amount''','''            // is automatic window/pair recovery. Transport history by that same amount''',1)
assert s.count('b.retreat.isRetreated || b.layerIsExplicit')==1
(H/'candidate').mkdir();dst=H/'candidate/PhysicsWorld.swift';dst.write_text(s)
patch=''.join(difflib.unified_diff(src.read_text().splitlines(True),s.splitlines(True),fromfile='a/Sources/BalloonCore/PhysicsWorld.swift',tofile='b/Sources/BalloonCore/PhysicsWorld.swift'));(H/'R34.patch').write_text(patch)
j={'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'status':'ISOLATED_CANDIDATE_NOT_ADOPTED','source':'Sources/BalloonCore/PhysicsWorld.swift','preSHA256':sha(src),'postSHA256':sha(dst),'scope':'existing wrapped/deep pair translation requests deferred only for elastic bodies with accepted shared origin; legacy/rigid paths unchanged; same existing step caps, shared contact/event acceptance and achieved-only history transport','R31GuardPreserved':True,'R33AppProfileUnchanged':True,'otherCoreSourceChanges':0,'newStoredFields':0,'CoreBuildsRequiredForDecision':1,'AppBuildsPlannedBeforeCoreDecision':0,'C40MergeState':'incomingC40 kept separate; this delta must be reconciled with its exact World target before any product adoption'};(H/'CANDIDATE.json').write_text(json.dumps(j,indent=2)+'\n');print(json.dumps({'post':j['postSHA256'],'patchBytes':len(patch.encode()),'productionModified':False}))
