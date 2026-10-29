#if BALLOON_SELECTED_TERMINAL_RUN_SEPARATOR && BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
import Foundation
enum TerminalRunSeparatorGeometry {
 typealias Q=BoundedRational
 static func require(_ condition:Bool,_ reason:String)throws{if !condition{throw NSError(domain:"terminal_run_"+reason,code:1)}}
 static func words(_ q:[Vector2])->[[String]]{q.map{[String($0.x.bitPattern,radix:16),String($0.y.bitPattern,radix:16)]}}
static func gapInterval(normal:Vector2,v:Int,w:Int,q:[Vector2])throws->SoftBalloon.RestorationInterval{
 typealias I=SoftBalloon.RestorationInterval
 let nx=try I(normal.x),ny=try I(normal.y)
 let dx=try I(q[v].x)-I(q[w].x),dy=try I(q[v].y)-I(q[w].y)
 let x=try nx*dx,y=try ny*dy
 return try x+y
}
static func halo(_ normal:Vector2)throws->Double{
 typealias I=SoftBalloon.RestorationInterval
 let x=try I(normal.x),y=try I(normal.y)
 let xx=try x*x,yy=try y*y,ss=try xx+yy,norm=try ss.squareRoot()
 let twiceTolerance=try I(2)*I(PreparedApprovedHoleGeometry.lengthTolerance)
 let h=try twiceTolerance*norm
 try TerminalRunSeparatorGeometry.require(h.lo>0 && h.hi.isFinite,"degenerateHalo")
 return h.hi
}

// A declared bounded source-operation model; native motion calls keep their own ledger.
final class SourceWork {
 private(set) var used=0
 let limit=400000
 func charge(_ n:Int=1)throws{try TerminalRunSeparatorGeometry.require(n>=0 && n<=limit-used,"separator_source_work_exhausted");used+=n}
 func add(_ a:Q,_ b:Q)throws->Q{try charge();return try a.adding(b)}
 func sub(_ a:Q,_ b:Q)throws->Q{try charge();return try a.subtracting(b)}
 func mul(_ a:Q,_ b:Q)throws->Q{try charge();return try a.multiplied(by:b)}
 func div(_ a:Q,_ b:Q)throws->Q{try charge();return try a.divided(by:b)}
 func cmp(_ a:Q,_ b:Q)throws->Int{try charge();return try a.compared(to:b)}
}
struct ExactPoint {let x:Q,y:Q,source:Int}
static func exactJSON(_ p:ExactPoint)->[String:Any]{["x":String(describing:p.x),"y":String(describing:p.y),"source":p.source]}
static func cross(_ a:ExactPoint,_ b:ExactPoint,_ c:ExactPoint,_ w:SourceWork)throws->Q{
 let x=try w.sub(b.x,a.x),y=try w.sub(b.y,a.y),u=try w.sub(c.x,a.x),v=try w.sub(c.y,a.y)
 return try w.sub(w.mul(x,v),w.mul(y,u))
}
static func dot(_ a:ExactPoint,_ b:ExactPoint,_ w:SourceWork)throws->Q{try w.add(w.mul(a.x,b.x),w.mul(a.y,b.y))}
static func equal(_ a:ExactPoint,_ b:ExactPoint,_ w:SourceWork)throws->Bool{try w.cmp(a.x,b.x)==0 && w.cmp(a.y,b.y)==0}
static func closestHullNormal(_ input:[ExactPoint],_ w:SourceWork)throws->(ExactPoint,[String:Any]){
 try TerminalRunSeparatorGeometry.require(!input.isEmpty && input.count<=450,"difference_count")
 var sorted=[ExactPoint]()
 for p in input {
  var k=sorted.count
  while k>0 {
   let q=sorted[k-1],cx=try w.cmp(p.x,q.x)
   let before:Bool
   if cx != 0{before=cx<0}else{let cy=try w.cmp(p.y,q.y);before=cy<0 || (cy==0 && p.source<q.source)}
   if !before{break};k-=1
  }
  try w.charge(sorted.count-k+1);sorted.insert(p,at:k)
 }
 var unique=[ExactPoint]()
 for p in sorted{if let q=unique.last,try TerminalRunSeparatorGeometry.equal(p,q,w){continue};try w.charge();unique.append(p)}
 var lower=[ExactPoint](),upper=[ExactPoint]()
 for p in unique {
  while lower.count>=2 {if try w.cmp(TerminalRunSeparatorGeometry.cross(lower[lower.count-2],lower[lower.count-1],p,w),Q(0))>0{break};try w.charge();lower.removeLast()}
  try w.charge();lower.append(p)
 }
 for p in unique.reversed(){
  while upper.count>=2{if try w.cmp(TerminalRunSeparatorGeometry.cross(upper[upper.count-2],upper[upper.count-1],p,w),Q(0))>0{break};try w.charge();upper.removeLast()}
  try w.charge();upper.append(p)
 }
 let hull:[ExactPoint]
 if unique.count<=2{hull=unique}else{try w.charge(lower.count+upper.count);hull=Array(lower.dropLast())+Array(upper.dropLast())}
 var best:ExactPoint?=nil,bestDistance:Q?=nil,bestEdge=0,bestT=Q(0)
 let edges=hull.count<=2 ? 1:hull.count
 for i in 0..<edges{
  let a=hull[i],b=hull[hull.count==1 ? i:(i+1)%hull.count]
  var t=Q(0),p=a
  if hull.count>1{
   let e=ExactPoint(x:try w.sub(b.x,a.x),y:try w.sub(b.y,a.y),source:i)
   let den=try TerminalRunSeparatorGeometry.dot(e,e,w);try TerminalRunSeparatorGeometry.require(w.cmp(den,Q(0))>0,"duplicate_hull_edge")
   t=try w.div(w.sub(Q(0),TerminalRunSeparatorGeometry.dot(a,e,w)),den)
   if try w.cmp(t,Q(0))<0{t=Q(0)}else if try w.cmp(t,Q(1))>0{t=Q(1)}
   p=ExactPoint(x:try w.add(a.x,w.mul(t,e.x)),y:try w.add(a.y,w.mul(t,e.y)),source:i)
  }
  let distance=try TerminalRunSeparatorGeometry.dot(p,p,w)
  let better:Bool
  if let previous=bestDistance{better=try w.cmp(distance,previous)<0}else{better=true}
  if better{best=p;bestDistance=distance;bestEdge=i;bestT=t}
 }
 guard let p=best else{throw NSError(domain:"empty_hull",code:1)}
 try TerminalRunSeparatorGeometry.require(w.cmp(bestDistance!,Q(0))>0,"no_strict_separator")
 for d in input{try TerminalRunSeparatorGeometry.require(w.cmp(TerminalRunSeparatorGeometry.dot(p,d,w),Q(0))>0,"no_strict_separator")}
 return(p,["hull":hull.map(TerminalRunSeparatorGeometry.exactJSON),"selectedEdge":bestEdge,"projection":String(describing:bestT),"closest":TerminalRunSeparatorGeometry.exactJSON(p),"squaredDistance":String(describing:bestDistance!)])
}
struct DemandRun {let cycle:Int,edges:[Int],vertices:[Int]}
static func demandRuns(_ demands:[[Int]],cycles:[[Int]],next:[Int])throws->[DemandRun]{
 try TerminalRunSeparatorGeometry.require(demands.count<=14 && demands.allSatisfy{$0.count==2},"demand_bound")
 let selected=Set(demands.flatMap{$0});try TerminalRunSeparatorGeometry.require(selected.count<=28,"demand_edges")
 var result=[DemandRun](),covered=Set<Int>()
 for (ci,ids) in cycles.enumerated(){
  try TerminalRunSeparatorGeometry.require(!ids.isEmpty && Set(ids).count==ids.count,"cycle_binding")
  for k in ids.indices{try TerminalRunSeparatorGeometry.require(next.indices.contains(ids[k]) && next[ids[k]]==ids[(k+1)%ids.count],"cycle_successor")}
  let flags=ids.map{selected.contains($0)}
  if flags.allSatisfy({$0}){result.append(DemandRun(cycle:ci,edges:ids,vertices:ids));covered.formUnion(ids);continue}
  for k in ids.indices where flags[k] && !flags[(k+ids.count-1)%ids.count]{
   var edges=[Int](),t=k
   while flags[t]{edges.append(ids[t]);t=(t+1)%ids.count;try TerminalRunSeparatorGeometry.require(edges.count<=28,"run_bound")}
   result.append(DemandRun(cycle:ci,edges:edges,vertices:edges+[next[edges.last!]]));covered.formUnion(edges)
  }
 }
 try TerminalRunSeparatorGeometry.require(covered==selected,"foreign_demand_edge")
 return result.sorted{a,b in a.cycle==b.cycle ? a.edges.min()!<b.edges.min()!:a.cycle<b.cycle}
}
// Immutable value authority. Initialization performs every source and represented proof check.
final class RunSeparatorProof {
 let normal:Vector2,firstEdges:Set<Int>,secondEdges:Set<Int>,snapshotSHA:String,next:[Int],receipt:[String:Any]
 private let epochWords:[[String]],anchorWords:[[String]]
 init(first:DemandRun,second:DemandRun,epoch:[Vector2],anchor:[Vector2],successors:[Int],binding:String,observe:([String:Any])->Void = {_ in})throws{
  try TerminalRunSeparatorGeometry.require(!epoch.isEmpty && epoch.count<=256 && epoch.count==anchor.count && epoch.count==successors.count && first.vertices.count+second.vertices.count<=30 && first.edges.count+second.edges.count<=28,"proof_dimensions")
  try TerminalRunSeparatorGeometry.require(Set(first.vertices).isDisjoint(with:Set(second.vertices)),"overlapping_runs")
  try TerminalRunSeparatorGeometry.require([first,second].allSatisfy{run in
   !run.edges.isEmpty && Set(run.edges).count==run.edges.count && Set(run.vertices).count==run.vertices.count && run.edges.allSatisfy{successors.indices.contains($0) && successors.indices.contains(successors[$0])} && Set(run.vertices)==Set(run.edges+run.edges.map{successors[$0]})
  },"run_endpoint_binding")
  let w=SourceWork()
  defer{observe(["stage":"finalSourceWork","sourceWork":w.used,"sourceWorkLimit":w.limit])}
  try w.charge(4096);var differences=[ExactPoint](),provenance=[[Int]]()
  for (s,q) in [epoch,anchor].enumerated(){for a in first.vertices{for b in second.vertices{
   try TerminalRunSeparatorGeometry.require(q.indices.contains(a) && q.indices.contains(b),"proof_vertex")
   try w.charge(4)
   let x=try w.sub(Q(exactly:q[b].x),Q(exactly:q[a].x)),y=try w.sub(Q(exactly:q[b].y),Q(exactly:q[a].y))
   differences.append(ExactPoint(x:x,y:y,source:differences.count));provenance.append([s,a,b])
  }}}
  try TerminalRunSeparatorGeometry.require(differences.count<=450,"difference_bound")
  observe(["stage":"differences","firstEdges":first.edges,"secondEdges":second.edges,"differences":differences.map(TerminalRunSeparatorGeometry.exactJSON),"differenceProvenance":provenance,"sourceWork":w.used])
  let (c,hull)=try TerminalRunSeparatorGeometry.closestHullNormal(differences,w)
  observe(["stage":"exactHull","convexProof":hull,"sourceWork":w.used])
  let ax=try w.cmp(c.x,Q(0))<0 ? w.sub(Q(0),c.x):c.x
  let ay=try w.cmp(c.y,Q(0))<0 ? w.sub(Q(0),c.y):c.y
  let scale=try w.cmp(ax,ay)>=0 ? ax:ay
  try TerminalRunSeparatorGeometry.require(w.cmp(scale,Q(0))>0,"zero_normal")
  let nx=try w.div(c.x,scale),ny=try w.div(c.y,scale);try w.charge(2)
  try w.charge(16)
  let n=Vector2(x:try nx.toDouble(),y:try ny.toDouble()),h=try TerminalRunSeparatorGeometry.halo(n)
  var gaps=[[String:Any]](),allGapsPass=true
  for (s,q) in [epoch,anchor].enumerated(){for a in first.vertices{for b in second.vertices{
   try w.charge(12)
   let g=try TerminalRunSeparatorGeometry.gapInterval(normal:n,v:b,w:a,q:q)
   gaps.append(["snapshot":s,"a":a,"b":b,"lower":String(g.lo.bitPattern,radix:16),"upper":String(g.hi.bitPattern,radix:16)])
   if g.lo<=h{allGapsPass=false}
  }}}
  observe(["stage":"representedGaps","normal":TerminalRunSeparatorGeometry.words([n]),"H":String(h.bitPattern,radix:16),"gaps":gaps,"sourceWork":w.used])
  try TerminalRunSeparatorGeometry.require(allGapsPass,"represented_separator_halo_refusal")
  epochWords=TerminalRunSeparatorGeometry.words(epoch);anchorWords=TerminalRunSeparatorGeometry.words(anchor)
  normal=n;firstEdges=Set(first.edges);secondEdges=Set(second.edges);snapshotSHA=binding;next=successors
  receipt=["firstEdges":first.edges,"secondEdges":second.edges,"firstVertices":first.vertices,"secondVertices":second.vertices,"differenceProvenance":provenance,"differences":differences.map(TerminalRunSeparatorGeometry.exactJSON),"convexProof":hull,"exactScaledNormal":[String(describing:nx),String(describing:ny)],"normal":TerminalRunSeparatorGeometry.words([n]),"H":String(h.bitPattern,radix:16),"gaps":gaps,"sourceWork":w.used,"sourceWorkLimit":w.limit,"snapshotSHA":binding]
 }
 func proves(_ i:Int,_ j:Int,epoch:[Vector2],anchor:[Vector2],successors:[Int],binding:String)throws->Bool{
  try TerminalRunSeparatorGeometry.require(binding==snapshotSHA && successors==next && TerminalRunSeparatorGeometry.words(epoch)==epochWords && TerminalRunSeparatorGeometry.words(anchor)==anchorWords,"foreign_proof_binding")
  let a:Int,b:Int
  if firstEdges.contains(i) && secondEdges.contains(j){a=i;b=j}
  else if firstEdges.contains(j) && secondEdges.contains(i){a=j;b=i}
  else{throw NSError(domain:"foreign_pair_membership",code:1)}
  let p=SoftBalloon.RestorationPair(i:i,j:j,edge:a,a:b,b:next[b],sign:1)
  return SoftBalloon.restorationFixedAxisSeparates(p,normal:normal,from:epoch,to:anchor,successors:next)
 }
}

}
#endif
