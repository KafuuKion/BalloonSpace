#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
import Dispatch
#endif

#if BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
#error("The frozen detailed growth observer encodes the prior omission policy.")
#endif
// Shared by selection and exact material ingress. This ceiling is usable only after disk admission.
enum DirectDrawableRepairLimits {
 // Independent existing simplification and ring/patch constraints. Do not derive
 // omissions from a face cap: disk Euler admission proves the implication below.
 static let maximumOmitted=4096,maximumRing=4096,maximumCavities=4096,maximumGrowth=4096
 static let maximumAggregateRing=4096
 // Every admitted disk has S=R-2+2I. Before scratch allocation, allow the
 // entire finite envelope of those unchanged constraints, not one witness size.
 static let maximumDiskFaces=4096 // indexed input-face ceiling; actual selections remain subsets of the current mesh
 static let maximumFaces=4096 // source triangle arrays are range-checked and capped at 4096
 static let maximumRawCorners=3*maximumDiskFaces
 // A batch is already bounded by maximumFaces and S=R-2k+2I. This is a
 // generous derived ceiling for the builder; the stricter per-disk 256 remains.
 static let maximumBatchOmitted=4096
 static let maximumLinkSlots=6*maximumDiskFaces
 // Scan budgets follow the explicit per-disk face capacity; geometry and patch-count caps remain unchanged.
}

struct DirectDrawableRepairWork {
 var batchRingValidationAttempts=0
 var compactRelabelVertices=0
 var componentGraphFaceVisits=0
 var diagonalRepresentationChecks=0
 var diskAdmissionBoundaryVisits=0
 var diskAdmissionCornerVisits=0
 var diskAdmissionEdgeVisits=0
 var diskAdmissionFaceAdjacencyVisits=0
 var diskAdmissionFaceQueuePushes=0
 var diskAdmissionFaceVisits=0
 var diskAdmissionLinkArcVisits=0
 var diskAdmissionLinkNodeVisits=0
 var diskAdmissionLinkQueuePushes=0
 var diskAdmissionStarFaceVisits=0
 var diskAdmissionVertexVisits=0
 var dpCandidates=0
 var enclosedEdgeChecks=0
 var enclosedPendingPushes=0
 var enclosedSeedScans=0
 var failureClassificationVertices=0
 var frontierMetadataVertices=0
 var ringExtractionFaceVisits=0
 var witnessPairTestsReserved=0
 var witnessPredicateChecksActual=0
 var witnessStarFaceVisits=0
 var witnessStarVertexVisits=0
 static func spend(_ count:inout Int,_ amount:Int,_ limit:Int)throws {
  // Work fields are observations, not admission ceilings. Only reject malformed
  // increments or an actual Int overflow; input arrays and visited sets bound work.
  guard amount>=0,count>=0 else {throw DirectDrawableRepairTopology.Refusal.workBudget}
  let (next,overflow)=count.addingReportingOverflow(amount)
  guard !overflow else {throw DirectDrawableRepairTopology.Refusal.workBudget}
  count=next
 }
}
struct DirectDrawableRepairTimings {
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
 var selectedFaces=0,totalRingVertices=0,omittedVertices=0,patches=0,growthPasses=0
#endif
 var active=false,totalStart:UInt64=0,selectionNanoseconds:UInt64=0,topologyNanoseconds:UInt64=0
 var triangulationNanoseconds:UInt64=0,materialNanoseconds:UInt64=0,finalValidationNanoseconds:UInt64=0
 func start()->UInt64 {
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
  return active ? DispatchTime.now().uptimeNanoseconds:0
#else
  return 0
#endif
 }
 func elapsed(_ start:UInt64)->UInt64 {
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
  return active ? DispatchTime.now().uptimeNanoseconds-start:0
#else
  return 0
#endif
 }
}
enum DirectDrawableRepairTopology {
 struct Edge:Hashable {let a:Int,b:Int;var reversed:Self{Self(a:b,b:a)};var undirected:Self{a<b ? self:reversed}}
 struct Disk {let faces:Set<Int>,ring:[Int],interior:[Int];let vertexCount:Int,edgeCount:Int}
 struct Selection {let selected:Set<Int>,disks:[Disk],growthPasses:Int}
 enum Refusal:String,Error,Equatable {
  case workBudget,sourceIngress,faceBudget,ringBudget,cavityBudget,growthBudget,semanticCap
  case ringNonmanifold,ringNotDisk,ringCycle,ringClosure,foreignAdjacency,queueBudget
  case capacity_cumulative_omission_bound
  case disjointOwnership,batchSelectedUnion,batchDiskIdentity,noRemovableInternalFrontier,internalEdgeIncidence,componentNoProgress,globalNoProgress,conflictWorkBound
  case capacity_boundary_link_path
  case capacity_complete_omitted_star
  case capacity_connected_faces
  case capacity_derived_omission_bound
  case capacity_disconnected_link
  case capacity_disk_euler_identity
  case capacity_edge_degree
  case capacity_empty_link
  case capacity_face_queue
  case capacity_foreign_face_neighbor
  case capacity_interior_link_cycle
  case capacity_link_degree
  case capacity_link_degree_or_duplicate
  case capacity_link_foreign_neighbor
  case capacity_link_missing_node
  case capacity_link_node_inventory
  case capacity_link_queue
  case capacity_link_raw_slots
  case capacity_omitted_id
  case capacity_one_boundary_cycle
  case capacity_opposite_incidence
  case capacity_raw_inventory
  case capacity_raw_ring
  case capacity_raw_shape
  case capacity_triangle_ids
  case capacity_triangle_shape
 }
 private static func require(_ value:Bool,_ reason:Refusal)throws {if !value {throw reason}}
 static func edges(_ r:[Int])->[Edge] {r.indices.map{Edge(a:r[$0],b:r[($0+1)%r.count])}}
 static func admitDisk(faces:Set<Int>,ring:[Int],triangles ts:[[Int]],boundaryCount n:Int,vertexCount N:Int,
    originalStars:[Set<Int>],work:inout DirectDrawableRepairWork)throws->Disk {
    try require(n>=0 && n<=N && N<=4096 && ts.count<=4096 && originalStars.count==N,.sourceIngress)
    try require(!faces.isEmpty && faces.count<=DirectDrawableRepairLimits.maximumDiskFaces && (3...N).contains(ring.count),.capacity_raw_shape)
    try require(Set(ring).count==ring.count && ring.allSatisfy{(0..<N).contains($0)},.capacity_raw_ring)
    // The admitted raw face count bounds scratch by 3S corners and 6S link arcs.
    // The existing191 omission limit is proved only after full disk validation.
    var incidence=[Edge:[(face:Int,edge:Edge)]](),vertices=Set<Int>(),uniqueTriangles=Set<[Int]>()
    var links=[Int:[Int:[Int]]](),faceAdjacent=[Int:[Int]]()
    for f in faces.sorted() {
        try DirectDrawableRepairWork.spend(&work.diskAdmissionFaceVisits,1,9*DirectDrawableRepairLimits.maximumDiskFaces)
        try require(ts.indices.contains(f) && ts[f].count==3,.capacity_triangle_shape)
        let t=ts[f]
        try require(Set(t).count==3 && t.allSatisfy{(0..<N).contains($0)} && uniqueTriangles.insert(t.sorted()).inserted,.capacity_triangle_ids)
        for j in 0..<3 {
            try DirectDrawableRepairWork.spend(&work.diskAdmissionCornerVisits,1,9*3*DirectDrawableRepairLimits.maximumDiskFaces)
            let v=t[j],a=t[(j+1)%3],b=t[(j+2)%3],e=Edge(a:v,b:a)
            vertices.insert(v)
            var es=incidence[e.undirected,default:[]]
            try require(es.count<2,.capacity_edge_degree)
            es.append((face:f,edge:e));incidence[e.undirected]=es
            var graph=links[v,default:[:]]
            for (u,w) in [(a,b),(b,a)] {
                var neighbors=graph[u,default:[]]
                try require(neighbors.count<2 && !neighbors.contains(w),.capacity_link_degree_or_duplicate)
                neighbors.append(w);graph[u]=neighbors
            }
            links[v]=graph
        }
    }
    try require(vertices.count<=DirectDrawableRepairLimits.maximumRawCorners && incidence.count<=DirectDrawableRepairLimits.maximumRawCorners && links.count<=DirectDrawableRepairLimits.maximumRawCorners,.capacity_raw_inventory)
    var exposed=Set<Edge>()
    for es in incidence.values {
        try DirectDrawableRepairWork.spend(&work.diskAdmissionEdgeVisits,1,9*3*DirectDrawableRepairLimits.maximumDiskFaces)
        if es.count==1 {exposed.insert(es[0].edge)}
        else {
            try require(es.count==2 && es[0].edge==es[1].edge.reversed,.capacity_opposite_incidence)
            faceAdjacent[es[0].face,default:[]].append(es[1].face)
            faceAdjacent[es[1].face,default:[]].append(es[0].face)
        }
    }
    let ringSet=Set(ring);var boundaryNeighbors=[Int:Set<Int>](),expectedBoundary=Set<Edge>()
    for e in edges(ring) {
        try DirectDrawableRepairWork.spend(&work.diskAdmissionBoundaryVisits,1,9*3*DirectDrawableRepairLimits.maximumDiskFaces)
        expectedBoundary.insert(e);boundaryNeighbors[e.a,default:[]].insert(e.b);boundaryNeighbors[e.b,default:[]].insert(e.a)
    }
    try require(exposed==expectedBoundary && ringSet.isSubset(of:vertices),.capacity_one_boundary_cycle)
    // Enqueue once, then debit each actual adjacency visit. No duplicate pending fanout.
    let first=faces.min()!;var faceQueue=[first],seenFaces:Set<Int>=[first],head=0
    try DirectDrawableRepairWork.spend(&work.diskAdmissionFaceQueuePushes,1,9*DirectDrawableRepairLimits.maximumDiskFaces)
    while head<faceQueue.count {
        let f=faceQueue[head];head += 1
        for neighbor in faceAdjacent[f,default:[]] {
            try DirectDrawableRepairWork.spend(&work.diskAdmissionFaceAdjacencyVisits,1,9*3*DirectDrawableRepairLimits.maximumDiskFaces)
            try require(faces.contains(neighbor),.capacity_foreign_face_neighbor)
            if seenFaces.insert(neighbor).inserted {
                try DirectDrawableRepairWork.spend(&work.diskAdmissionFaceQueuePushes,1,9*DirectDrawableRepairLimits.maximumDiskFaces)
                try require(faceQueue.count<DirectDrawableRepairLimits.maximumDiskFaces,.capacity_face_queue)
                faceQueue.append(neighbor)
            }
        }
    }
    try require(seenFaces==faces,.capacity_connected_faces)
    var maximumLinkNodes=0,linkNodeSlots=0,linkArcSlots=0
    for v in vertices.sorted() {
        try DirectDrawableRepairWork.spend(&work.diskAdmissionVertexVisits,1,9*3*DirectDrawableRepairLimits.maximumDiskFaces)
        guard let graph=links[v],let seed=graph.keys.min() else {throw Refusal.capacity_empty_link}
        try require(graph.count<=3*faces.count,.capacity_link_node_inventory)
        maximumLinkNodes=max(maximumLinkNodes,graph.count);linkNodeSlots += graph.count
        var ends=Set<Int>()
        for (node,neighbors) in graph {
            try DirectDrawableRepairWork.spend(&work.diskAdmissionLinkNodeVisits,1,9*6*DirectDrawableRepairLimits.maximumDiskFaces)
            try require(neighbors.count==1 || neighbors.count==2,.capacity_link_degree)
            if neighbors.count==1 {ends.insert(node)}
            linkArcSlots += neighbors.count
        }
        try require(linkNodeSlots<=DirectDrawableRepairLimits.maximumLinkSlots && linkArcSlots<=DirectDrawableRepairLimits.maximumLinkSlots,.capacity_link_raw_slots)
        if ringSet.contains(v) {try require(ends.count==2 && ends==(boundaryNeighbors[v] ?? []),.capacity_boundary_link_path)}
        else {try require(ends.isEmpty && v>=n,.capacity_interior_link_cycle)}
        var queue=[seed],seen:Set<Int>=[seed],cursor=0
        try DirectDrawableRepairWork.spend(&work.diskAdmissionLinkQueuePushes,1,9*6*DirectDrawableRepairLimits.maximumDiskFaces)
        while cursor<queue.count {
            let u=queue[cursor];cursor += 1
            guard let neighbors=graph[u] else {throw Refusal.capacity_link_missing_node}
            for neighbor in neighbors {
                try DirectDrawableRepairWork.spend(&work.diskAdmissionLinkArcVisits,1,9*6*DirectDrawableRepairLimits.maximumDiskFaces)
                try require(graph[neighbor] != nil,.capacity_link_foreign_neighbor)
                if seen.insert(neighbor).inserted {
                    try DirectDrawableRepairWork.spend(&work.diskAdmissionLinkQueuePushes,1,9*6*DirectDrawableRepairLimits.maximumDiskFaces)
                    try require(queue.count<3*faces.count,.capacity_link_queue)
                    queue.append(neighbor)
                }
            }
        }
        try require(seen.count==graph.count,.capacity_disconnected_link)
    }
    let interior=vertices.subtracting(ringSet).sorted(),S=faces.count,R=ring.count,I=vertices.count-ring.count
    try require(vertices.count-incidence.count+S==1 && S==R-2+2*I,.capacity_disk_euler_identity)
    // Only now use the disk-derived omission ceiling. Full original-star ownership follows.
    try require(I>=0,.capacity_derived_omission_bound)
    for v in interior {
        try require(v>=n && v<originalStars.count,.capacity_omitted_id)
        try require(originalStars[v].count<=ts.count,.capacity_complete_omitted_star)
        for f in originalStars[v] {
            try DirectDrawableRepairWork.spend(&work.diskAdmissionStarFaceVisits,1,9*3*ts.count)
            try require(faces.contains(f),.capacity_complete_omitted_star)
        }
    }
    return Disk(faces:faces,ring:ring,interior:interior,vertexCount:vertices.count,edgeCount:incidence.count)
}
 static func admitBatch(_ disks:[Disk],selected:Set<Int>,boundaryCount n:Int,vertexCount N:Int)throws->[Int] {
  try require(n>=0 && n<=N && N<=4096,.sourceIngress)
  try require(selected.count<=DirectDrawableRepairLimits.maximumFaces,.faceBudget)
  try require(disks.count<=selected.count,.cavityBudget)
  var faces=Set<Int>(),omitted=Set<Int>(),rings=Set<Int>(),S=0,R=0
  for d in disks {
   try require(!d.faces.isEmpty && d.faces.count<=DirectDrawableRepairLimits.maximumDiskFaces && (3...N).contains(d.ring.count),.capacity_raw_shape)
   try require(d.interior.count<=DirectDrawableRepairLimits.maximumRawCorners && (0...DirectDrawableRepairLimits.maximumRawCorners).contains(d.vertexCount) && (0...DirectDrawableRepairLimits.maximumRawCorners).contains(d.edgeCount),.capacity_raw_inventory)
   try require(d.faces.isDisjoint(with:faces) && omitted.isDisjoint(with:d.interior) && omitted.isDisjoint(with:d.ring) && rings.isDisjoint(with:d.interior),.disjointOwnership)
   try require(d.interior.allSatisfy{$0>=n && $0<N} && Set(d.interior).count==d.interior.count,.capacity_omitted_id)
   try require(d.faces.count==d.ring.count-2+2*d.interior.count && d.vertexCount-d.edgeCount+d.faces.count==1,.capacity_disk_euler_identity)
   try require(d.faces.isSubset(of:selected),.batchSelectedUnion)
   try require(d.interior.count<=DirectDrawableRepairLimits.maximumRawCorners && S<=DirectDrawableRepairLimits.maximumFaces-d.faces.count,.faceBudget)
   try require(R<=DirectDrawableRepairLimits.maximumAggregateRing-d.ring.count,.cavityBudget)
   faces.formUnion(d.faces);omitted.formUnion(d.interior);rings.formUnion(d.ring);S += d.faces.count;R += d.ring.count
  }
  try require(faces==selected,.batchSelectedUnion)
  try require(S==R-2*disks.count+2*omitted.count && (disks.isEmpty ? omitted.isEmpty:omitted.count<=(S-disks.count)/2),.batchDiskIdentity)
  // Per-disk omission limits and the admitted Euler identities already bound this batch.
  // A second cumulative omission cap rejected valid multi-patch repairs whose face
  // count remained within maximumFaces.
  return omitted.sorted()
 }
 static func frontierProposal(marked:Set<Edge>,physicalKeys:Set<Edge>,originalIncidence:[Edge:[Int]],
    originalStars:[Set<Int>],boundaryCount n:Int,faceCount F:Int,selected:Set<Int>,protectedSeam:Edge?,
    work:inout DirectDrawableRepairWork)throws->Set<Int> {
  let N=originalStars.count
  try require(n>=0 && n<=N && N<=4096 && F>=0 && F<=4096,.sourceIngress)
  try require(selected.count<=DirectDrawableRepairLimits.maximumFaces && selected.allSatisfy{(0..<F).contains($0)},.faceBudget)
  try require(!marked.isEmpty && marked.count<=3*F,.noRemovableInternalFrontier)
  var local=Set<Int>()
  for edge in marked {
   let e=edge.undirected
   try require(e==edge && !physicalKeys.contains(e) && e.a>=0 && e.b<N,.internalEdgeIncidence)
   guard let incident=originalIncidence[e] else {throw Refusal.internalEdgeIncidence}
   try require(incident.count==2 && incident[0] != incident[1] && incident.allSatisfy{(0..<F).contains($0)},.internalEdgeIncidence)
   try DirectDrawableRepairWork.spend(&work.witnessStarFaceVisits,incident.count,DirectDrawableRepairLimits.maximumGrowth*3*F)
   local.formUnion(Set(incident).subtracting(selected))
  }
  let vertices=Set(marked.flatMap{[$0.a,$0.b]}).filter{$0>=n}
  try DirectDrawableRepairWork.spend(&work.witnessStarVertexVisits,vertices.count,DirectDrawableRepairLimits.maximumGrowth*(N-n))
  for v in vertices.sorted() {
   try require(v<N && originalStars[v].count<=F && originalStars[v].allSatisfy{(0..<F).contains($0)},.sourceIngress)
   try DirectDrawableRepairWork.spend(&work.witnessStarFaceVisits,originalStars[v].count,DirectDrawableRepairLimits.maximumGrowth*3*F)
   local.formUnion(originalStars[v])
  }
  if let cap=protectedSeam {
   try require(Set(originalIncidence[cap.undirected] ?? []).intersection(selected.union(local)).count<=1,.semanticCap)
  }
  try require(!local.subtracting(selected).isEmpty,.componentNoProgress)
  return local
 }
 static func completeEnclosed(selected:Set<Int>,triangles ts:[[Int]],boundaryCount n:Int,vertexCount N:Int,
    physicalKeys:Set<Edge>,originalIncidence:[Edge:[Int]],protectedSeam:Edge?,
    work:inout DirectDrawableRepairWork)throws->Set<Int> {
  let F=ts.count
  try require(n>=0 && n<=N && N<=4096 && F<=4096,.sourceIngress)
  try require(selected.count<=DirectDrawableRepairLimits.maximumFaces && selected.allSatisfy{(0..<F).contains($0)},.faceBudget)
  var queued=Array(repeating:false,count:F),filled=Set<Int>()
  for i in selected {queued[i]=true}
  for seed in 0..<F {
   try DirectDrawableRepairWork.spend(&work.enclosedSeedScans,1,DirectDrawableRepairLimits.maximumGrowth*F)
   if queued[seed] {continue}
   try DirectDrawableRepairWork.spend(&work.enclosedPendingPushes,1,DirectDrawableRepairLimits.maximumGrowth*F)
   queued[seed]=true;var pending=[seed],component=[Int](),protected=false
   while let i=pending.popLast() {
    try require(ts[i].count==3 && ts[i].allSatisfy{(0..<N).contains($0)},.sourceIngress)
    component.append(i)
    if ts[i].contains(where:{$0<n}) {protected=true}
    for edge in edges(ts[i]) {
     try DirectDrawableRepairWork.spend(&work.enclosedEdgeChecks,1,DirectDrawableRepairLimits.maximumGrowth*3*F)
     let key=edge.undirected,incident=originalIncidence[key] ?? []
     try require((1...2).contains(incident.count) && incident.allSatisfy{(0..<F).contains($0)},.sourceIngress)
     if physicalKeys.contains(key) || incident.count==1 || protectedSeam?.undirected==key {protected=true}
     for neighbor in incident where !queued[neighbor] {
      try DirectDrawableRepairWork.spend(&work.enclosedPendingPushes,1,DirectDrawableRepairLimits.maximumGrowth*F)
      try require(pending.count<F,.queueBudget)
      queued[neighbor]=true;pending.append(neighbor)
     }
    }
   }
   if !protected {filled.formUnion(component)}
  }
  let result=selected.union(filled)
  try require(result.count<=DirectDrawableRepairLimits.maximumFaces,.faceBudget)
  if let cap=protectedSeam {try require(Set(originalIncidence[cap.undirected] ?? []).intersection(result).count<=1,.semanticCap)}
  return result
 }
 private static func regions(_ selected:Set<Int>,_ adjacent:[Set<Int>],_ work:inout DirectDrawableRepairWork)throws->[Set<Int>] {
  var remaining=selected,out=[Set<Int>]()
  while let first=remaining.min() {
   var pending=[first],seen:Set<Int>=[first]
   while let i=pending.popLast() {
    try DirectDrawableRepairWork.spend(&work.componentGraphFaceVisits,1,9*DirectDrawableRepairLimits.maximumFaces)
    try require(adjacent.indices.contains(i) && adjacent[i].count<=3,.foreignAdjacency)
    for j in adjacent[i].intersection(selected).sorted(by:>) where seen.insert(j).inserted {
     try require(pending.count<DirectDrawableRepairLimits.maximumFaces,.queueBudget);pending.append(j)
    }
   }
   remaining.subtract(seen);out.append(seen)
   try require(out.count<=selected.count,.cavityBudget)
  }
  return out
 }
 private static func expandAcrossDrawableFrontier(_ faces:Set<Int>,_ ts:[[Int]],_ physicalKeys:Set<Edge>,_ originalIncidence:[Edge:[Int]],_ protectedSeam:Edge?)->Set<Int> {
  var expanded=faces
  for i in faces {
   guard ts.indices.contains(i),ts[i].count==3 else {continue}
   for e in edges(ts[i]) {
    let key=e.undirected
    guard !physicalKeys.contains(key),protectedSeam?.undirected != key else {continue}
    for neighbor in originalIncidence[key] ?? [] {expanded.insert(neighbor)}
   }
  }
  return expanded
 }
 private static func ring(_ faces:Set<Int>,_ ts:[[Int]],_ N:Int,_ work:inout DirectDrawableRepairWork)throws->[Int] {
  try require(faces.count<=DirectDrawableRepairLimits.maximumDiskFaces,.faceBudget)
  var es=Set<Edge>()
  for i in faces.sorted() {
   try DirectDrawableRepairWork.spend(&work.ringExtractionFaceVisits,1,9*DirectDrawableRepairLimits.maximumFaces)
   try require(ts.indices.contains(i) && ts[i].count==3 && ts[i].allSatisfy{(0..<N).contains($0)},.capacity_triangle_shape)
   for e in edges(ts[i]) {
    if es.remove(e.reversed) != nil {continue}
    try require(es.insert(e).inserted,.ringNonmanifold)
   }
  }
  try require(!es.isEmpty && Set(es.map{$0.a}).count==es.count,.ringNotDisk)
  try require(es.count<=N,.ringBudget)
  let next=Dictionary(uniqueKeysWithValues:es.map{($0.a,$0.b)})
  var r=[next.keys.min()!]
  while r.count<es.count {
   guard let v=next[r.last!],!r.contains(v) else {throw Refusal.ringCycle};r.append(v)
  }
  try require(next[r.last!]==r[0],.ringClosure);return r
 }
 static func select(initialSelected:Set<Int>,triangles ts:[[Int]],boundaryCount n:Int,vertexCount N:Int,
    originalStars:[Set<Int>],originalIncidence:[Edge:[Int]],originalAdjacent:[Set<Int>],
    physicalKeys:Set<Edge>,protectedSeam:Edge?,representations:[[Vector2]],
    work:inout DirectDrawableRepairWork,timings:inout DirectDrawableRepairTimings)throws->Selection {
  let F=ts.count
  try require(n>=0 && n<=N && N<=4096 && F<=4096 && originalStars.count==N && originalAdjacent.count==F,.sourceIngress)
  try require(representations.count==4 && representations.allSatisfy{$0.count==N && $0.allSatisfy(HoleGeometryKernel.finite)},.sourceIngress)
  try require(initialSelected.count<=DirectDrawableRepairLimits.maximumFaces && initialSelected.allSatisfy{(0..<F).contains($0)},.faceBudget)
  var selected=initialSelected
  growthPass: for growth in 0...F {
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
   timings.selectedFaces=selected.count;timings.growthPasses=growth
   timings.totalRingVertices=0;timings.omittedVertices=0;timings.patches=0
#endif
   try require(selected.count<=DirectDrawableRepairLimits.maximumFaces,.faceBudget)
   if let cap=protectedSeam {try require(Set(originalIncidence[cap.undirected] ?? []).intersection(selected).count<=1,.semanticCap)}
   let components=try regions(selected,originalAdjacent,&work)
   var disks=[Disk](),proposals=Set<Int>(),failed=0
   for faces in components {
    let r:[Int]
    do {r=try ring(faces,ts,N,&work)}
    catch Refusal.ringNotDisk {
     // A branched repair boundary can become a simple drawable patch after one local
     // face-ring expansion. Never cross physical boundary edges or a protected seam.
     let next=expandAcrossDrawableFrontier(faces,ts,physicalKeys,originalIncidence,protectedSeam)
     try require(faces.isSubset(of:next) && next.count>faces.count,.ringNotDisk)
     try require(next.count<=DirectDrawableRepairLimits.maximumFaces,.faceBudget)
     selected.formUnion(next)
     continue growthPass
    }
    catch Refusal.ringCycle {
     // A connected selected face set can still contain an enclosed unselected island.
     // Absorb only enclosed components that do not touch physical boundary edges, then
     // rebuild all local rings. Physical holes and the outer contour remain protected.
     let next=try completeEnclosed(selected:selected,triangles:ts,boundaryCount:n,vertexCount:N,
      physicalKeys:physicalKeys,originalIncidence:originalIncidence,protectedSeam:protectedSeam,work:&work)
     try require(selected.isSubset(of:next) && next.count>selected.count,.ringCycle)
     try require(next.count<=DirectDrawableRepairLimits.maximumFaces,.faceBudget)
     selected=next
     continue growthPass
    }
    try DirectDrawableRepairWork.spend(&work.frontierMetadataVertices,r.count,9*4096*4096)
    try DirectDrawableRepairWork.spend(&work.batchRingValidationAttempts,1,9*4096)
    let disk:Disk
    do {
     let start=timings.start();defer {timings.topologyNanoseconds += timings.elapsed(start)}
     disk=try admitDisk(faces:faces,ring:r,triangles:ts,boundaryCount:n,vertexCount:N,originalStars:originalStars,work:&work)
    }
    disks.append(disk)
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
    timings.totalRingVertices += r.count;timings.omittedVertices += disk.interior.count;timings.patches=disks.count
#endif
    var reasons=[OrientedBoundaryDomain.Failure?]()
    for ps in representations {
     do {
      let domain=try OrientedBoundaryDomain(outer:r)
      try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
      // Preserve the construction's signed measure check; no reporting validation rerun.
      _=try domain.signedMeasure(in:ps).area
      reasons.append(nil)
     } catch let e as OrientedBoundaryDomain.Failure {
      switch e {case .wrongWinding,.nonpositiveArea,.zeroEdge,.crossingOrTouching:reasons.append(e);default:throw e}
     }
    }
    if reasons.allSatisfy({$0==nil}) {continue}
    failed += 1
    let frontier=edges(r),internalFrontier=frontier.filter{!physicalKeys.contains($0.undirected)}
    var marked=Set<Edge>()
    for (index,reason) in reasons.enumerated() {
     guard let reason else {continue}
     try DirectDrawableRepairWork.spend(&work.failureClassificationVertices,r.count,9*4*DirectDrawableRepairLimits.maximumCavities*4096)
     switch reason {
     case .wrongWinding,.nonpositiveArea:marked.formUnion(internalFrontier.map{$0.undirected})
     case .zeroEdge:
      for e in frontier where (representations[index][e.b]-representations[index][e.a]).length<=PreparedApprovedHoleGeometry.lengthTolerance {
       if !physicalKeys.contains(e.undirected) {marked.insert(e.undirected)}
      }
     case .crossingOrTouching:
      try DirectDrawableRepairWork.spend(&work.compactRelabelVertices,r.count,9*4*DirectDrawableRepairLimits.maximumCavities*4096)
      let compact=try OrientedBoundaryDomain(outer:Array(r.indices)),bound=2*r.count+r.count*(r.count-3)/2
      try DirectDrawableRepairWork.spend(&work.witnessPairTestsReserved,bound,DirectDrawableRepairLimits.maximumGrowth*4*4096*(4096-3)/2)
      let result=try compact.constructionFiniteConflicts(in:r.map{representations[index][$0]},lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,maximum:64)
      try require(result.predicateChecks<=bound,.conflictWorkBound)
      try DirectDrawableRepairWork.spend(&work.witnessPredicateChecksActual,result.predicateChecks,work.witnessPairTestsReserved)
      for conflict in result.conflicts {
       let local:[Edge]
       switch conflict {
       case let .adjacent(a,b,d):local=[Edge(a:r[a],b:r[b]),Edge(a:r[b],b:r[d])]
       case let .edges(a,b):local=[Edge(a:r[a.a],b:r[a.b]),Edge(a:r[b.a],b:r[b.b])]
       }
       for e in local where !physicalKeys.contains(e.undirected) {marked.insert(e.undirected)}
      }
     default:throw reason
     }
    }
    if growth<F {
     let local=try frontierProposal(marked:marked,physicalKeys:physicalKeys,originalIncidence:originalIncidence,
      originalStars:originalStars,boundaryCount:n,faceCount:F,selected:selected,protectedSeam:protectedSeam,work:&work)
     proposals.formUnion(local)
    }
   }
   _=try admitBatch(disks,selected:selected,boundaryCount:n,vertexCount:N)
   if failed==0 {return Selection(selected:selected,disks:disks,growthPasses:growth)}
   try require(growth<F,.growthBudget)
   let candidate=selected.union(proposals)
   try require(candidate.count<=DirectDrawableRepairLimits.maximumFaces,.faceBudget)
   let next=try completeEnclosed(selected:candidate,triangles:ts,boundaryCount:n,vertexCount:N,
    physicalKeys:physicalKeys,originalIncidence:originalIncidence,protectedSeam:protectedSeam,work:&work)
   try require(selected.isSubset(of:next) && next.count>selected.count,.globalNoProgress)
   selected=next
  }
  throw Refusal.growthBudget
 }
}
#endif
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY && !BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
#error("Drawable repair summary requires the frontier implementation.")
#endif

#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
/// Bounded values only. This observer supplies no owner or publication capability.
public enum OwnedDrawableRepairObservation {
 public struct Work:Codable,Sendable {
  public let batchRingValidationAttempts:Int
  public let compactRelabelVertices:Int
  public let componentGraphFaceVisits:Int
  public let diagonalRepresentationChecks:Int
  public let diskAdmissionBoundaryVisits:Int
  public let diskAdmissionCornerVisits:Int
  public let diskAdmissionEdgeVisits:Int
  public let diskAdmissionFaceAdjacencyVisits:Int
  public let diskAdmissionFaceQueuePushes:Int
  public let diskAdmissionFaceVisits:Int
  public let diskAdmissionLinkArcVisits:Int
  public let diskAdmissionLinkNodeVisits:Int
  public let diskAdmissionLinkQueuePushes:Int
  public let diskAdmissionStarFaceVisits:Int
  public let diskAdmissionVertexVisits:Int
  public let dpCandidates:Int
  public let enclosedEdgeChecks:Int
  public let enclosedPendingPushes:Int
  public let enclosedSeedScans:Int
  public let failureClassificationVertices:Int
  public let frontierMetadataVertices:Int
  public let ringExtractionFaceVisits:Int
  public let witnessPairTestsReserved:Int
  public let witnessPredicateChecksActual:Int
  public let witnessStarFaceVisits:Int
  public let witnessStarVertexVisits:Int
  fileprivate init(_ value:DirectDrawableRepairWork) {
   batchRingValidationAttempts=value.batchRingValidationAttempts
   compactRelabelVertices=value.compactRelabelVertices
   componentGraphFaceVisits=value.componentGraphFaceVisits
   diagonalRepresentationChecks=value.diagonalRepresentationChecks
   diskAdmissionBoundaryVisits=value.diskAdmissionBoundaryVisits
   diskAdmissionCornerVisits=value.diskAdmissionCornerVisits
   diskAdmissionEdgeVisits=value.diskAdmissionEdgeVisits
   diskAdmissionFaceAdjacencyVisits=value.diskAdmissionFaceAdjacencyVisits
   diskAdmissionFaceQueuePushes=value.diskAdmissionFaceQueuePushes
   diskAdmissionFaceVisits=value.diskAdmissionFaceVisits
   diskAdmissionLinkArcVisits=value.diskAdmissionLinkArcVisits
   diskAdmissionLinkNodeVisits=value.diskAdmissionLinkNodeVisits
   diskAdmissionLinkQueuePushes=value.diskAdmissionLinkQueuePushes
   diskAdmissionStarFaceVisits=value.diskAdmissionStarFaceVisits
   diskAdmissionVertexVisits=value.diskAdmissionVertexVisits
   dpCandidates=value.dpCandidates
   enclosedEdgeChecks=value.enclosedEdgeChecks
   enclosedPendingPushes=value.enclosedPendingPushes
   enclosedSeedScans=value.enclosedSeedScans
   failureClassificationVertices=value.failureClassificationVertices
   frontierMetadataVertices=value.frontierMetadataVertices
   ringExtractionFaceVisits=value.ringExtractionFaceVisits
   witnessPairTestsReserved=value.witnessPairTestsReserved
   witnessPredicateChecksActual=value.witnessPredicateChecksActual
   witnessStarFaceVisits=value.witnessStarFaceVisits
   witnessStarVertexVisits=value.witnessStarVertexVisits
  }
 }
 public struct Record:Codable,Sendable {
  public let completed:Bool
  public let finalTriangles:Int
  public let finalValidationNanoseconds:UInt64
  public let finalVertices:Int
  public let frame:UInt64
  public let frontierEntered:Bool
  public let growthPasses:Int
  public let incarnation:UUID
  public let materialNanoseconds:UInt64
  public let materialRevision:UInt64
  public let omittedVertices:Int
  public let originalBadFaces:Int
  public let patches:Int
  public let selectedFaces:Int
  public let selectionNanoseconds:UInt64
  public let stateRevision:UInt64
  public let topologyNanoseconds:UInt64
  public let totalNanoseconds:UInt64
  public let totalRingVertices:Int
  public let triangulationNanoseconds:UInt64
  public let work:Work
 }
 public struct Drain:Sendable {public let records:[Record],didOverflow:Bool}
 private static let lock=NSLock()
 private static var active=false,overflow=false
 private static var records=[Record]()
 public static var enabled:Bool {
  get {lock.lock();defer{lock.unlock()};return active}
  set {lock.lock();active=newValue;lock.unlock()}
 }
 fileprivate static func append(_ record:Record) {
  lock.lock();defer{lock.unlock()}
  if records.count<64 {records.append(record)} else {overflow=true}
 }
 public static func drain()->Drain {
  lock.lock();defer{lock.unlock()}
  let result=Drain(records:records,didOverflow:overflow);records.removeAll(keepingCapacity:true);return result
 }
}
#endif


/// Value binding supplied by the physical owner only after accepted-state commit.
struct DirectDrawableOwner: Equatable, Sendable {
 let incarnation:UUID
 let stateRevision:UInt64
 let materialRevision:UInt64
 let frame:UInt64
 let gasGeometryPolicy:OwnedGasGeometryPolicy
 let terminalScalarBinding:OwnedTerminalScalarBinding?
 init(incarnation:UUID,stateRevision:UInt64,materialRevision:UInt64,frame:UInt64,
      gasGeometryPolicy:OwnedGasGeometryPolicy = .legacyEmbeddedPartitions,
      terminalScalarBinding:OwnedTerminalScalarBinding? = nil) {
  self.incarnation=incarnation;self.stateRevision=stateRevision
  self.materialRevision=materialRevision;self.frame=frame
  self.gasGeometryPolicy=gasGeometryPolicy;self.terminalScalarBinding=terminalScalarBinding
 }
}
/// Immutable accepted-state copies; no SoftBalloon or mutable owner enters here.
struct DirectDrawableInput {
 let owner:DirectDrawableOwner
 let boundary:[Vector2]
 let boundaryLambda:[Float]
 let boundaryOpticalMembraneStretch:[Float]
 let displayShapes:[Float]
 let lambdaMax:Float
 let materialIdentity:String
 let physicalReference:String
 let gasGeometryPolicy:OwnedGasGeometryPolicy
 init(owner:DirectDrawableOwner,boundary:[Vector2],boundaryLambda:[Float],
      boundaryOpticalMembraneStretch:[Float],displayShapes:[Float],lambdaMax:Float,
      materialIdentity:String,physicalReference:String,
      gasGeometryPolicy:OwnedGasGeometryPolicy = .legacyEmbeddedPartitions) {
  self.owner=owner;self.boundary=boundary;self.boundaryLambda=boundaryLambda
  self.boundaryOpticalMembraneStretch=boundaryOpticalMembraneStretch
  self.displayShapes=displayShapes;self.lambdaMax=lambdaMax
  self.materialIdentity=materialIdentity;self.physicalReference=physicalReference
  self.gasGeometryPolicy=gasGeometryPolicy
 }
}

/// This is a separate direct numerical contract. It cannot be used as an old
/// authenticated chart publication, and carries no forged legacy proof fields.
/// Every reachable payload is an immutable value; the private material source
/// also consists exclusively of value arrays and bounded rational values.
struct DirectValidatedDrawable: @unchecked Sendable {
 static let version="owned-direct-drawable/1-numerical-factorized-material"
 struct ConversionBounds: Sendable {
  /// Coordinate-wise infinity-norm bounds for exact (Float local + Double origin)
  /// minus the emitted Double source. They are conservative upper bounds, not
  /// a claim about a later GPU Float(origin) or projection transform.
  let physical:Double, logical:Double, emitted:Double
 }
 struct RepairSummary: Sendable {
  let originalBadFaces:[Int], patchCount:Int, growthRounds:Int
 }
 enum TriangleOwner {case atlas(face:Int), patch(ordinal:Int,worldFace:Int)}
 let owner:DirectDrawableOwner
 /// Independent semantic binding; the direct material-validation version is unchanged.
 let gasGeometryPolicy:OwnedGasGeometryPolicy
 let directValidationVersion:String
 let materialIdentity:String,physicalReference:String
 let physicalBoundary:[Vector2],loopSizes:[Int]
 let origin:Vector2,worldVertices:[Vector2],localVertices:[SIMD2<Float>]
 let triangles:[[Int]],drawToLogical:[Int]
 let logicalUV:[Vector2],logicalLambda:[Float],logicalShape:[Float],logicalBoundaryDistance:[Float]
 let logicalOpticalMembraneStretch:[Float],opticalMembraneStretchPolicyIdentity:String
 let logicalInPlaneNormals:[SIMD2<Float>]?
 let drawOwners:[TriangleOwner],patches:[DirectDrawableMaterial.Patch]
 let conversionBounds:ConversionBounds,repair:RepairSummary
 let minimumWorldDoubledArea:Double,minimumFloatDoubledArea:Double
 let worldMinimum:Vector2,worldMaximum:Vector2
 fileprivate let materialSource:DirectDrawableMaterial.Source

 /// Required consumer binding check. The expected owner must come from the
 /// current snapshot/physical owner, never be copied out of this drawable.
 func validate(expectedOwner:DirectDrawableOwner,materialIdentity:String,
               physicalReference:String,physicalBoundary:[Vector2])throws {
  guard owner==expectedOwner,gasGeometryPolicy==owner.gasGeometryPolicy,
        gasGeometryPolicy==expectedOwner.gasGeometryPolicy,directValidationVersion==Self.version,
        self.materialIdentity==materialIdentity,self.physicalReference==physicalReference,
        self.physicalBoundary.count==physicalBoundary.count,
        zip(self.physicalBoundary,physicalBoundary).allSatisfy({ a,b in
         a.x.bitPattern==b.x.bitPattern && a.y.bitPattern==b.y.bitPattern
        }) else {throw DirectDrawableBuilder.Failure.identity}
 }
 /// Exact CPU semantic oracle. A patch needs this factorized chart mapping;
 /// drawing its corner UVs with ordinary barycentric interpolation is incorrect.
 /// Input weights must be exact nonnegative rationals summing to one.
 func sampleMaterial(primitive:Int,barycentric:[BoundedRational])throws->DirectDrawableMaterial.LookupResult {
  guard drawOwners.indices.contains(primitive) else {throw DirectDrawableBuilder.Failure.input}
  switch drawOwners[primitive] {
  case .atlas(let face):
   return try DirectDrawableMaterial.atlasSample(face:face,barycentric:barycentric,source:materialSource,
    lambda:logicalLambda,shape:logicalShape,distance:logicalBoundaryDistance,optical:logicalOpticalMembraneStretch)
  case .patch(let ordinal,let worldFace):
   guard patches.indices.contains(ordinal),patches[ordinal].worldCanonical.indices.contains(worldFace) else {throw DirectDrawableBuilder.Failure.input}
   let patch=patches[ordinal]
   let point=try DirectDrawableMaterial.canonicalPoint(barycentric,triangle:patch.worldCanonical[worldFace])
   return try DirectDrawableMaterial.lookup(canonical:point,patch:patch,logicalLambda:logicalLambda,
    logicalShape:logicalShape,logicalDistance:logicalBoundaryDistance,logicalOptical:logicalOpticalMembraneStretch)
  }
  }
 func renderData(balloonID: BalloonID) -> OwnedDrawableRenderData {
  OwnedDrawableRenderData(balloonID: balloonID, drawable: self, originalAtlas: materialSource.atlas)
 }
 func numericRenderData(balloonID: BalloonID) throws -> OwnedDrawableNumericRenderData {
  try OwnedDrawableNumericRenderData(balloonID: balloonID, drawable: self, originalAtlas: materialSource.atlas)
 }
}

/// Derived from the pinned independent-chart numerical path. Mapping order,
/// bounded cavity growth, ring choice and separate world/UV DP are retained.
/// Direct verification replaces serialization/capacity/receipt authentication.
struct DirectDrawableBuilder {
 typealias Q=BoundedRational
 enum Failure:Error {case input,identity,geometry,attributes,arithmetic,nonmanifold,nonDisk,currentContourPreferred,
  faceBudget,ringBudget,insertBudget,cavityBudget,growthBudget,dpBudget,
  semanticCap,physicalInterior,physicalMutation,noGrowth,noSharedTriangulation,
  diskIncidence,diskBoundaryEuler,overlayRepresentation,overlayPartition,batchedGrowthWorkBudget}
 private struct Policy {
#if BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
  let maximumFaces=DirectDrawableRepairLimits.maximumFaces,maximumRing=4096,maximumCavities=4096,maximumGrowth=4096,maximumDP=2*16*4096*4095*4094/6
  let maximumInsertions=DirectDrawableRepairLimits.maximumBatchOmitted
#else
  let maximumFaces=384,maximumRing=4096,maximumInsertions=128,maximumCavities=4096,maximumGrowth=4096,maximumDP=2*16*4096*4095*4094/6
#endif
  let maximumNewVertices=4096,maximumReplacementTriangles=4096
 }
 private struct Completion {let selectedBefore:Int,faceVisits:Int,filledFaces:[Int],selectedAfter:Int}
 private struct Stats {
  var originalBadFaces=[Int](),dpCandidates=0,diagonalRepresentationChecks=0,growthRounds=0
  var selectedFaceCounts=[Int](),batchFailedComponentCounts=[Int](),batchRingValidationAttempts=0
  var witnessPairTests=0,witnessStarVertexVisits=0,witnessStarFaceVisits=0
  var enclosedSeedScans=0,enclosedPendingPushes=0,enclosedEdgeChecks=0
  var enclosedFaceCompletion=[Completion]()
 }
 let materialIdentity:String,physicalReference:String
 private let materialSource:DirectDrawableMaterial.Source
 // Only immutable material weights are retained. Their Float conversion was
 // previously repeated for both current fields at every accepted frame.
 private let materialFloatWeights:[[Float]]
 // Immutable material-field ridge identities; current positions are never cached.
 private let materialRidgeEdges:[[Int]]
 private struct Mesh {
  let w:[Vector2], f:[Vector2], uv:[Vector2]
 }
 private struct Point: Hashable { let x:Q,y:Q }
#if BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
 private typealias Edge=DirectDrawableRepairTopology.Edge
#else
 private struct Edge: Hashable { let a:Int,b:Int; var reversed:Self{Self(a:b,b:a)}; var undirected:Self{a<b ? self:reversed} }
#endif
 private struct Topology { let byVertex:[Set<Int>], byEdge:[Edge:[Int]], adjacent:[Set<Int>] }
 let prepared:PreparedApprovedHoleGeometry
 let gasGeometryPolicy:OwnedGasGeometryPolicy
 let terminalScalarBinding:OwnedTerminalScalarBinding?
 private let policy=Policy()
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
 // Value copy shares every immutable numerical field; only the diagnostic sink differs.
 private var growthObservation: OwnedDrawableGrowthObservation?
 func observing(_ observer: OwnedDrawableGrowthObservation) -> Self {
  var copy = self; copy.growthObservation = observer; return copy
 }
#endif

 private var c:PreparedApprovedHoleGeometry.Content {prepared.content}
 private let physical:OrientedBoundaryDomain, body:OrientedBoundaryDomain, nozzle:OrientedBoundaryDomain
 private let boundaryEdges:Set<HoleGeometryKernel.Edge>
 private let topology:Topology
 // Pure original-atlas proofs, owned by this immutable prepared geometry.
 // These minima confer no current physical or publication authority.
 private let originalUVMinimums:[Double]
 // Coordinate-free theorem only. Exact directed connectivity and counts bind it;
 // aggregate receipt statistics never authorize a hit.
 private struct TopologyValidation {
  let triangles:[[Int]],boundary:Set<HoleGeometryKernel.Edge>,boundaryCount:Int,totalCount:Int
  func matches(_ triangles:[[Int]],boundary:Set<HoleGeometryKernel.Edge>,boundaryCount:Int,totalCount:Int)->Bool {
   self.boundaryCount==boundaryCount && self.totalCount==totalCount && self.triangles==triangles && self.boundary==boundary
  }
 }
 private let originalTopologyValidation:TopologyValidation?
 init(_ p:PreparedApprovedHoleGeometry, materialIdentity:String, physicalReference:String,
      gasGeometryPolicy:OwnedGasGeometryPolicy = .legacyEmbeddedPartitions,
      terminalScalarBinding:OwnedTerminalScalarBinding? = nil)throws {
  self.gasGeometryPolicy=gasGeometryPolicy;self.terminalScalarBinding=terminalScalarBinding
  try DirectDrawableNumerics.requireArithmetic()
  guard !materialIdentity.isEmpty, materialIdentity.utf8.count<=4096,
        !physicalReference.isEmpty, physicalReference.utf8.count<=4096 else {throw Failure.identity}
  self.materialIdentity=materialIdentity;self.physicalReference=physicalReference
  materialSource=try DirectDrawableMaterial.Source(p)
  prepared=p;let c=p.content,loops=c.loops.map{Array($0.start..<($0.start+$0.count))}
  materialFloatWeights=c.mapping.meanValueWeights.map{$0.weights.map(Float.init)}
  materialRidgeEdges=CurrentContourRenderData.sourceMaterialRidges(uv:c.mapping.uv,
   triangles:c.mapping.triangles,distance:materialSource.distance)
  guard loops.count==2 else {throw Failure.input}
  physical=try OrientedBoundaryDomain(outer:loops[0],holes:[loops[1]])
  body=try OrientedBoundaryDomain(outer:Array(2..<(loops[0].count-2)),holes:[loops[1]])
  nozzle=try OrientedBoundaryDomain(outer:c.nozzleMembers)
  if gasGeometryPolicy == .dryZeroStockTerminalScalarV2 {
   guard let terminalScalarBinding,
         terminalScalarBinding.matches(prepared:p,materialIdentity:materialIdentity,
          physicalReference:physicalReference,body:body,terminal:nozzle) else {throw Failure.identity}
  } else if terminalScalarBinding != nil {throw Failure.identity}
  boundaryEdges=Set(loops.flatMap{ids in ids.indices.map{HoleGeometryKernel.Edge(a:ids[$0],b:ids[($0+1)%ids.count])}})
  topology=Self.setup(c.mapping.triangles,c.mapping.uv.count)
  var constructorTopologyValidation:TopologyValidation?=nil
  originalUVMinimums=[
   try Self.validateRepresentation(c.mapping.uv,c.mapping.triangles,uv:true,content:c,policy:Policy(),gasGeometryPolicy:.legacyEmbeddedPartitions,physical:physical,body:body,nozzle:nozzle,boundaryEdges:boundaryEdges,topologyValidation:&constructorTopologyValidation),
   try Self.validateRepresentation(Self.float(c.mapping.uv),c.mapping.triangles,uv:true,content:c,policy:Policy(),gasGeometryPolicy:.legacyEmbeddedPartitions,physical:physical,body:body,nozzle:nozzle,boundaryEdges:boundaryEdges,topologyValidation:&constructorTopologyValidation)
  ]
  originalTopologyValidation=constructorTopologyValidation
 }
 private static func float(_ p:[Vector2])->[Vector2] {p.map{Vector2(x:Double(Float($0.x)),y:Double(Float($0.y)))}}
 private static func det(_ a:Vector2,_ b:Vector2,_ c:Vector2)->Double {(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)}
 private static func edges(_ ring:[Int])->[Edge] {ring.indices.map{Edge(a:ring[$0],b:ring[($0+1)%ring.count])}}
 private static func same(_ a:Vector2,_ b:Vector2)->Bool {a.x.bitPattern==b.x.bitPattern && a.y.bitPattern==b.y.bitPattern}
 private static func setup(_ ts:[[Int]],_ count:Int)->Topology {
  var byVertex=Array(repeating:Set<Int>(),count:count),byEdge=[Edge:[Int]](),adjacent=Array(repeating:Set<Int>(),count:ts.count)
  for (i,t) in ts.enumerated() {for v in t {byVertex[v].insert(i)};for e in edges(t) {byEdge[e.undirected,default:[]].append(i)}}
  for fs in byEdge.values {for i in fs {adjacent[i].formUnion(fs.filter{$0 != i})}}
  return Topology(byVertex:byVertex,byEdge:byEdge,adjacent:adjacent)
 }
 private func validateRepresentation(_ p:[Vector2],_ triangles:[[Int]],uv:Bool,topologyValidation:inout TopologyValidation?,faceProof:SameCallFaceSigns?=nil,representation:Representation?=nil)throws->Double {
  try Self.validateRepresentation(p,triangles,uv:uv,content:c,policy:policy,gasGeometryPolicy:gasGeometryPolicy,terminalScalarBinding:terminalScalarBinding,physical:physical,body:body,nozzle:nozzle,boundaryEdges:boundaryEdges,topologyValidation:&topologyValidation,faceProof:faceProof,representation:representation)
 }
 private static func validateRepresentation(_ p:[Vector2],_ triangles:[[Int]],uv:Bool,content c:PreparedApprovedHoleGeometry.Content,policy:Policy,gasGeometryPolicy:OwnedGasGeometryPolicy,terminalScalarBinding:OwnedTerminalScalarBinding?=nil,physical:OrientedBoundaryDomain,body:OrientedBoundaryDomain,nozzle:OrientedBoundaryDomain,boundaryEdges:Set<HoleGeometryKernel.Edge>,topologyValidation:inout TopologyValidation?,faceProof:SameCallFaceSigns?=nil,representation:Representation?=nil)throws->Double {
  guard p.count>=c.frames.standard.count,p.count<=c.mapping.uv.count+policy.maximumNewVertices,p.allSatisfy(HoleGeometryKernel.finite),triangles.count<=c.mapping.triangles.count+policy.maximumReplacementTriangles else {throw Failure.input}
  if topologyValidation?.matches(triangles,boundary:boundaryEdges,boundaryCount:c.frames.standard.count,totalCount:p.count) != true {
   _=try HoleGeometryKernel.validateTopology(triangles,boundary:boundaryEdges,boundaryCount:c.frames.standard.count,totalCount:p.count)
   topologyValidation=TopologyValidation(triangles:triangles,boundary:boundaryEdges,boundaryCount:c.frames.standard.count,totalCount:p.count)
  }
  try physical.validateReportingConflict(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,
   areaTolerance:PreparedApprovedHoleGeometry.areaTolerance,
   allowBoundaryContact: !uv && gasGeometryPolicy != .legacyEmbeddedPartitions,
   contactTolerance: !uv && gasGeometryPolicy != .legacyEmbeddedPartitions ? OrientedBoundaryDomain.numericalSurfaceContactTolerance:0)
  if !uv {
   if gasGeometryPolicy == .dryZeroStockTerminalScalarV2 {
    guard let terminalScalarBinding else {throw Failure.identity}
    try terminalScalarBinding.validate(in:p)
   } else {for d in [body,nozzle] {
    switch gasGeometryPolicy {
    case .legacyEmbeddedPartitions:
     try d.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
    case .dryRetainedBodyScalarV1:
     try gasGeometryPolicy.validateScalarCycles(d,in:p)
    case .dryZeroStockTerminalScalarV2: throw Failure.identity
    }
   }}
  }
  let reuseSigns = !uv && representation.map { faceProof?.matches(p,triangles,representation:$0,threshold:PreparedApprovedHoleGeometry.areaTolerance) == true } == true
  var minimum=Double.infinity,sum=0.0
  for t in triangles {let a=Self.det(p[t[0]],p[t[1]],p[t[2]]);guard a.isFinite,a>PreparedApprovedHoleGeometry.areaTolerance,try (reuseSigns || DirectDrawableNumerics.sign(p[t[0]],p[t[1]],p[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0) else {throw Failure.geometry};minimum=min(minimum,a);sum += a*0.5}
  let area=try physical.signedMeasure(in:p).area
  guard abs(sum-area)<=PreparedApprovedHoleGeometry.partitionTolerance else {throw Failure.geometry};return minimum
 }
 private enum Representation {case world,localFloat}
 private struct SameCallFaceSigns {
  let world:[Vector2],localFloat:[Vector2],triangles:[[Int]],thresholdBits:UInt64
  private func samePoints(_ a:[Vector2],_ b:[Vector2])->Bool {
   a.count==b.count && zip(a,b).allSatisfy {DirectDrawableBuilder.same($0,$1)}
  }
  func matchingFinalPair(_ world:[Vector2],_ localFloat:[Vector2],_ triangles:[[Int]],threshold:Double=PreparedApprovedHoleGeometry.areaTolerance)->Bool {
   thresholdBits==threshold.bitPattern && self.triangles==triangles && samePoints(self.world,world) && samePoints(self.localFloat,localFloat)
  }
  func matches(_ points:[Vector2],_ triangles:[[Int]],representation:Representation,threshold:Double)->Bool {
   thresholdBits==threshold.bitPattern && self.triangles==triangles && samePoints(representation == .world ? world:localFloat,points)
  }
 }
 private struct OriginalFaceScan {let badFaces:[Int],positiveSigns:SameCallFaceSigns?}
 private func badFaces(_ mesh:Mesh,worldNumericallyPositive:Bool=false)throws->OriginalFaceScan {
  var out=[Int]()
  for (i,t) in c.mapping.triangles.enumerated() {
   var bad=false
   for (representation,ps) in [mesh.w,mesh.f].enumerated() {if !(worldNumericallyPositive && representation==0) && Self.det(ps[t[0]],ps[t[1]],ps[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance {bad=true;break};if try DirectDrawableNumerics.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)<=0 {bad=true;break}}
   if bad {out.append(i)}
  };return OriginalFaceScan(badFaces:out,positiveSigns:out.isEmpty ? SameCallFaceSigns(world:mesh.w,localFloat:mesh.f,triangles:c.mapping.triangles,thresholdBits:PreparedApprovedHoleGeometry.areaTolerance.bitPattern):nil)
 }
 private func regions(_ selected:Set<Int>)->[Set<Int>] {
  var remaining=selected,out=[Set<Int>]()
  while let first=remaining.min() {var pending=[first],seen=Set<Int>()
   while let i=pending.popLast() {if !seen.insert(i).inserted {continue};pending += topology.adjacent[i].intersection(selected).subtracting(seen).sorted(by:>)}
   remaining.subtract(seen);out.append(seen)
  };return out
 }
 private func ring(_ faces:Set<Int>)throws->[Int] {try ring(faces,triangles:c.mapping.triangles)}
 private func ring(_ faces:Set<Int>,triangles:[[Int]])throws->[Int] {
  var es=Set<Edge>()
  for i in faces.sorted() {for e in Self.edges(triangles[i]) {if es.remove(e.reversed) != nil {continue};guard es.insert(e).inserted else {throw Failure.nonmanifold}}}
  guard !es.isEmpty,Set(es.map{$0.a}).count==es.count else {throw Failure.nonDisk}
  let next=Dictionary(uniqueKeysWithValues:es.map{($0.a,$0.b)})
  var r=[next.keys.min()!]
  while r.count<es.count {guard let v=next[r.last!],!r.contains(v) else {throw Failure.nonDisk};r.append(v)}
  guard next[r.last!]==r[0] else {throw Failure.nonDisk};return r
 }
 private func ringDomain(_ r:[Int],_ ps:[Vector2])throws->Double {
  let domain=try OrientedBoundaryDomain(outer:r)
  try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
  return try domain.signedMeasure(in:ps).area
 }
 private static func onSegment(_ p:Vector2,_ a:Vector2,_ b:Vector2)->Bool {
  abs(det(a,b,p))<=1e-12*hypot(b.x-a.x,b.y-a.y) && min(a.x,b.x)-1e-12<=p.x && p.x<=max(a.x,b.x)+1e-12 && min(a.y,b.y)-1e-12<=p.y && p.y<=max(a.y,b.y)+1e-12
 }
 private static func intersects(_ a:Vector2,_ b:Vector2,_ c:Vector2,_ d:Vector2)throws->Bool {
  if max(a.x,b.x)+1e-12<min(c.x,d.x) || max(c.x,d.x)+1e-12<min(a.x,b.x) || max(a.y,b.y)+1e-12<min(c.y,d.y) || max(c.y,d.y)+1e-12<min(a.y,b.y) {return false}
  if onSegment(a,c,d) || onSegment(b,c,d) || onSegment(c,a,b) || onSegment(d,a,b) {return true}
  let s1=try DirectDrawableNumerics.sign(a,b,c),s2=try DirectDrawableNumerics.sign(a,b,d),s3=try DirectDrawableNumerics.sign(c,d,a),s4=try DirectDrawableNumerics.sign(c,d,b)
  return s1*s2<0 && s3*s4<0
 }
 private static func location(_ p:Vector2,_ polygon:[Vector2])->Int {
  var inside=false
  for i in polygon.indices {let a=polygon[i],b=polygon[(i+1)%polygon.count]
   if onSegment(p,a,b) {return 0}
   if (a.y>p.y) != (b.y>p.y),p.x<a.x+(p.y-a.y)/(b.y-a.y)*(b.x-a.x) {inside.toggle()}
  };return inside ? 1:-1
 }
 // Observation only. SharedDP's predicates, search order and original error survive
 private func sharedDP(_ r:[Int],_ arrays:[[Vector2]],_ stats:inout Stats)throws->[[Int]] {
  let k=r.count;guard k>=3,k<=policy.maximumRing else {throw Failure.ringBudget}
  var allowed=Array(repeating:Array(repeating:false,count:k),count:k),dp=[Edge:[[Int]]]()
  for i in 0..<k {for j in (i+1)..<k {
   if j==i+1 || (i==0 && j==k-1) {allowed[i][j]=true;continue}
   var good=true
   for ps in arrays {let a=ps[r[i]],b=ps[r[j]]
#if BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
    guard stats.diagonalRepresentationChecks<4*16*4096*4095/2 else {throw Failure.batchedGrowthWorkBudget}
#endif
    stats.diagonalRepresentationChecks += 1
    if Self.location((a+b)*0.5,r.map{ps[$0]}) != 1 {good=false;break}
    for e in Self.edges(r) {if [r[i],r[j]].contains(e.a) || [r[i],r[j]].contains(e.b) {continue};if try Self.intersects(a,b,ps[e.a],ps[e.b]) {good=false;break}}
    if !good {break}
   };allowed[i][j]=good
  }}
  for i in 0..<(k-1) {dp[Edge(a:i,b:i+1)]=[]}
  for length in 2..<k {for i in 0..<(k-length) {let j=i+length
   for m in (i+1)..<j {
    guard stats.dpCandidates<policy.maximumDP else {throw Failure.dpBudget};stats.dpCandidates += 1
    guard let left=dp[Edge(a:i,b:m)],let right=dp[Edge(a:m,b:j)],allowed[i][m],allowed[m][j],allowed[i][j] else {continue}
    let t=[r[i],r[m],r[j]];var good=true
    for ps in arrays {if Self.det(ps[t[0]],ps[t[1]],ps[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance {good=false;break};if try DirectDrawableNumerics.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)<=0 {good=false;break}}
    if good {dp[Edge(a:i,b:j)]=left+right+[t];break}
   }
  }}
  guard let out=dp[Edge(a:0,b:k-1)] else {throw Failure.noSharedTriangulation};return out
 }
 private func validateDisk(_ r:[Int],_ triangles:[[Int]],_ mesh:Mesh,representations:[[Vector2]]?=nil,onDeterminantFailure:((Int,Int)->Void)?=nil)throws->[Double] {
  let boundary=Set(Self.edges(r));var incidence=[Edge:[Edge]](),used=Set<Int>()
  for t in triangles {used.formUnion(t);for e in Self.edges(t) {incidence[e.undirected,default:[]].append(e)}}
  var exposed=Set<Edge>()
  for es in incidence.values {if es.count==1 {exposed.insert(es[0])}else {guard es.count==2,es[0]==es[1].reversed else {throw Failure.diskIncidence}}}
  guard exposed==boundary,used.count-incidence.count+triangles.count==1 else {throw Failure.diskBoundaryEuler}
  var minimums=[Double]()
  for (representation,ps) in (representations ?? [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)]).enumerated() {
   let area=try ringDomain(r,ps);var minimum=Double.infinity,sum=0.0
   for (ordinal,t) in triangles.enumerated() {let value=Self.det(ps[t[0]],ps[t[1]],ps[t[2]]);guard value>PreparedApprovedHoleGeometry.areaTolerance,try DirectDrawableNumerics.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {onDeterminantFailure?(representation,ordinal);throw Failure.overlayRepresentation};minimum=min(minimum,value);sum += value/2}
   guard abs(sum-area)<=PreparedApprovedHoleGeometry.partitionTolerance else {throw Failure.overlayPartition};minimums.append(minimum)
  };return minimums
 }
 private func permitGrowth(_ error:Error)throws {
  guard let e=error as? OrientedBoundaryDomain.Failure else {throw error}
  switch e {case .wrongWinding,.zeroEdge,.crossingOrTouching,.holeOutsideOuter,.nonpositiveArea:return;default:throw error}
 }
 // One global growth round: collect witnesses from a snapshot of all failed
 // components, then deduplicate the star/enclosed passes. No per-component rounds.
 private func batchWitnessNeighbors(_ rings:[[Int]],failedFaces:Set<Int>,_ mesh:Mesh,_ selected:Set<Int>,_ cap:Edge,_ n:Int,_ stats:inout Stats)throws->Set<Int> {
  let count=c.mapping.triangles.count
  let maximumPairTests=policy.maximumGrowth * 4 * policy.maximumRing * (policy.maximumRing-3) / 2
  let maximumStarFaces=policy.maximumGrowth * 3 * count
  let maximumStarVertices=policy.maximumGrowth * (c.mapping.uv.count-n)
  let maximumEnclosedFaces=policy.maximumGrowth * count,maximumEnclosedEdges=policy.maximumGrowth * 3 * count
  var added=Set<Int>()
  for r in rings {
   guard r.count<=policy.maximumRing else {throw Failure.ringBudget}
   let es=Self.edges(r)
   for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {
    for i in es.indices {let a=es[i]
     for j in (i+1)..<es.count {let b=es[j]
      if a.a==b.b || a.b==b.a {continue}
      guard stats.witnessPairTests<maximumPairTests else {throw Failure.batchedGrowthWorkBudget}
      stats.witnessPairTests += 1
      if try !Self.intersects(ps[a.a],ps[a.b],ps[b.a],ps[b.b]) {continue}
      for edge in [a,b] where !gasGeometryPolicy.protectsArtificialSeam || edge.undirected != cap {
       added.formUnion(Set(topology.byEdge[edge.undirected] ?? []).subtracting(selected))
      }
     }
    }
   }
  }
  added=Set(added.filter{!gasGeometryPolicy.protectsArtificialSeam || !(Self.edges(c.mapping.triangles[$0]).map{$0.undirected}.contains(cap) && !Set(topology.byEdge[cap] ?? []).intersection(selected).isEmpty)})
  let hadWitnesses = !added.isEmpty
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
  growthObservation?.witnesses(added, hadWitnesses:hadWitnesses)
#endif
  // The original empty-witness interior-star fallback is also charged. The
  // aggregate failed face set is used only when no component yielded a witness.
  let seeds=hadWitnesses ? added:failedFaces
  let vertices=Set(seeds.flatMap{c.mapping.triangles[$0]}).filter{$0>=n}
  guard vertices.count<=maximumStarVertices-stats.witnessStarVertexVisits else {throw Failure.batchedGrowthWorkBudget}
  stats.witnessStarVertexVisits += vertices.count
  for v in vertices.sorted() {
   let visits=topology.byVertex[v].count
   guard visits<=maximumStarFaces-stats.witnessStarFaceVisits else {throw Failure.batchedGrowthWorkBudget}
   stats.witnessStarFaceVisits += visits
   added.formUnion(topology.byVertex[v])
  }
  if hadWitnesses {
   guard count<=maximumEnclosedFaces-stats.enclosedSeedScans else {throw Failure.batchedGrowthWorkBudget}
   let candidate=selected.union(added)
   var queued=Array(repeating:false,count:count),filled=Set<Int>(),visits=0
   for i in candidate {queued[i]=true}
   for seed in 0..<count {
    stats.enclosedSeedScans += 1
    if queued[seed] {continue}
    guard stats.enclosedPendingPushes<maximumEnclosedFaces else {throw Failure.batchedGrowthWorkBudget}
    queued[seed]=true;var pending=[seed],component=[Int](),protected=false
    stats.enclosedPendingPushes += 1
    while let i=pending.popLast() {
     component.append(i);visits += 1
     if c.mapping.triangles[i].contains(where:{$0<n}) {protected=true}
     for edge in Self.edges(c.mapping.triangles[i]) {
      guard stats.enclosedEdgeChecks<maximumEnclosedEdges else {throw Failure.batchedGrowthWorkBudget}
      stats.enclosedEdgeChecks += 1
      let key=edge.undirected,incident=topology.byEdge[key] ?? []
      if (gasGeometryPolicy.protectsArtificialSeam && key==cap) || incident.count==1 {protected=true}
      for neighbor in incident where !queued[neighbor] {
       guard stats.enclosedPendingPushes<maximumEnclosedFaces else {throw Failure.batchedGrowthWorkBudget}
       queued[neighbor]=true;pending.append(neighbor);stats.enclosedPendingPushes += 1
      }
     }
    }
    if !protected {filled.formUnion(component)}
   }
   added.formUnion(filled)
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
   growthObservation?.enclosed(filled)
#endif
   stats.enclosedFaceCompletion.append(.init(selectedBefore:selected.count,faceVisits:visits,filledFaces:filled.sorted(),selectedAfter:selected.union(added).count))
  }
  return added
 }

 // Call-local only: the fallback consumes the exact same input/atlas fields.
 // No previous frame, owner or material result can enter this handoff.
 private struct CurrentContourPreparation {
  let attributes:(lambda:[Float],shape:[Float],optical:[Float])
  let world:[Vector2]
 }
 func realize(_ input:DirectDrawableInput)throws->DirectValidatedDrawable {
  let constructionStarted=ProcessInfo.processInfo.systemUptime
  var preparation:CurrentContourPreparation?
  do {return try realizeLocalFrontier(input,preparation:&preparation)}
  catch {
   guard gasGeometryPolicy == .dryZeroStockTerminalScalarV2 else {throw error}
   let fallbackStarted=ProcessInfo.processInfo.systemUptime
   return try realizeCurrentContour(input,constructionReason:String(describing:error),preparation:preparation,
    constructionStarted:constructionStarted,fallbackStarted:fallbackStarted)
  }
 }
 private func realizeLocalFrontier(_ input:DirectDrawableInput,preparation:inout CurrentContourPreparation?)throws->DirectValidatedDrawable {
#if BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
  let observationStart=DispatchTime.now().uptimeNanoseconds
#endif
  var stats=Stats(),repairWork=DirectDrawableRepairWork(),repairTimings=DirectDrawableRepairTimings()
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
  // Exactly one enable/context capture. The final immutable-record/sink tail is outside internal total.
  let observationEnabled=OwnedDrawableRepairObservation.enabled
  let observationContext=(incarnation:input.owner.incarnation,frame:input.owner.frame,
   stateRevision:input.owner.stateRevision,materialRevision:input.owner.materialRevision)
  repairTimings.active=observationEnabled;repairTimings.totalStart=observationStart
  var observationCompleted=false,observationFrontierEntered=false,observationFinalVertices=0,observationFinalTriangles=0
  defer {
   if observationEnabled {
    repairWork.dpCandidates=stats.dpCandidates;repairWork.diagonalRepresentationChecks=stats.diagonalRepresentationChecks
    let observationWork=OwnedDrawableRepairObservation.Work(repairWork)
    let totalNanoseconds=DispatchTime.now().uptimeNanoseconds-observationStart
    OwnedDrawableRepairObservation.append(.init(
     completed:observationCompleted,finalTriangles:observationFinalTriangles,
     finalValidationNanoseconds:repairTimings.finalValidationNanoseconds,finalVertices:observationFinalVertices,
     frame:observationContext.frame,frontierEntered:observationFrontierEntered,growthPasses:repairTimings.growthPasses,
     incarnation:observationContext.incarnation,materialNanoseconds:repairTimings.materialNanoseconds,
     materialRevision:observationContext.materialRevision,omittedVertices:repairTimings.omittedVertices,
     originalBadFaces:stats.originalBadFaces.count,patches:repairTimings.patches,selectedFaces:repairTimings.selectedFaces,
     selectionNanoseconds:repairTimings.selectionNanoseconds,stateRevision:observationContext.stateRevision,
     topologyNanoseconds:repairTimings.topologyNanoseconds,totalNanoseconds:totalNanoseconds,
     totalRingVertices:repairTimings.totalRingVertices,triangulationNanoseconds:repairTimings.triangulationNanoseconds,
     work:observationWork))
   }
  }
#endif
#endif
  try DirectDrawableNumerics.requireArithmetic()
  guard input.gasGeometryPolicy==gasGeometryPolicy,input.owner.gasGeometryPolicy==gasGeometryPolicy,
        input.owner.terminalScalarBinding==terminalScalarBinding,
        input.materialIdentity==materialIdentity,input.physicalReference==physicalReference else {throw Failure.identity}
  let boundary=input.boundary
  guard boundary.count==c.frames.standard.count,!boundary.isEmpty,boundary.count<=4096,
        c.mapping.uv.count<=4096,c.mapping.triangles.count<=8192,
        boundary.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.input}
#if BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
  // Material.Source already admits this bound at builder creation; recheck before derived work formulas.
  guard c.mapping.triangles.count<=4096 else {throw Failure.input}
#endif
  let attributes=try logicalAttributes(input)
  let initial=HoleGeometryKernel.map(boundary,mapping:c.mapping,float:false)
  let n=boundary.count,N=c.mapping.uv.count,F=c.mapping.triangles.count
  guard initial.count==N,initial.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.geometry}
  var worldNumericallyPositive=false
  if gasGeometryPolicy == .dryZeroStockTerminalScalarV2 {
   preparation=CurrentContourPreparation(attributes:attributes,world:initial)
   // A nonpositive world face already forces the current-contour route below.
   // Avoid converting and validating a discarded old atlas first. The same-call
   // attributes/world handoff and the final rebuilt-mesh conversion stay intact.
   let worldBad=c.mapping.triangles.enumerated().compactMap {i,t -> Int? in
    Self.det(initial[t[0]],initial[t[1]],initial[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance ? i:nil
   }
   if !worldBad.isEmpty {
#if BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
    // This early-route observation contains known world failures only; it has
    // not scanned local-Float/exact signs, and is not a full bad-face census.
    stats.originalBadFaces=worldBad
#endif
    throw Failure.currentContourPreferred
   }
   worldNumericallyPositive=true
  }
  // Preserve the old exact RNE midpoint with only two rational conversions.
  let ox=try Q(exactly:boundary.map{$0.x}.min()!).adding(Q(exactly:boundary.map{$0.x}.max()!)).divided(by:Q(2)).toDouble()
  let oy=try Q(exactly:boundary.map{$0.y}.min()!).adding(Q(exactly:boundary.map{$0.y}.max()!)).divided(by:Q(2)).toDouble()
  let origin=Vector2(x:ox,y:oy)
  let converted=try DirectDrawableNumerics.localCoordinates(initial,origin:origin,physicalCount:n)
  let local=converted.points
  for ps in [boundary,Array(local.prefix(n))] {
   // Same actual numerical boundary was accepted by the physical endpoint;
   // rendering must not reinstate the old no-contact proof gate.
   try physical.validateReportingConflict(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,
    areaTolerance:PreparedApprovedHoleGeometry.areaTolerance,
    allowBoundaryContact:gasGeometryPolicy != .legacyEmbeddedPartitions,
    contactTolerance:gasGeometryPolicy != .legacyEmbeddedPartitions ? OrientedBoundaryDomain.numericalSurfaceContactTolerance:0)
   if gasGeometryPolicy == .dryZeroStockTerminalScalarV2 {
    guard let terminalScalarBinding else {throw Failure.identity}
    try terminalScalarBinding.validate(in:ps)
   } else {for domain in [body,nozzle] {
    switch gasGeometryPolicy {
    case .legacyEmbeddedPartitions:
     try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
    case .dryRetainedBodyScalarV1:
     try gasGeometryPolicy.validateScalarCycles(domain,in:ps)
    case .dryZeroStockTerminalScalarV2: throw Failure.identity
    }
   }}
  }
#if !BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
  var stats=Stats()
#endif
  // Scalar mode treats the old cap as a material seam, without introducing a gas domain.
  let mesh=Mesh(w:initial,f:local,uv:c.mapping.uv),cap=Edge(a:c.bodyFluidCap.a,b:c.bodyFluidCap.b).undirected
  let originalFaceScan=try badFaces(mesh,worldNumericallyPositive:worldNumericallyPositive)
  stats.originalBadFaces=originalFaceScan.badFaces
  // Current numerical contours already have a live band renderer. Keep the
  // untouched-atlas fast path, but do not grow/triangulate an exact local patch
  // first: it is discarded on contact and can be costly even when it succeeds.
  if gasGeometryPolicy == .dryZeroStockTerminalScalarV2 && !stats.originalBadFaces.isEmpty {
   throw Failure.currentContourPreferred
  }
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
  growthObservation?.original(stats.originalBadFaces)
#endif
  var selected=Set(stats.originalBadFaces)
  var prepared=[(Set<Int>,[Int],[Int])]()
#if BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
  if !selected.isEmpty {
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
   observationFrontierEntered=true;repairTimings.selectedFaces=selected.count
#endif
   let selectionStart=repairTimings.start();defer {repairTimings.selectionNanoseconds += repairTimings.elapsed(selectionStart)}
   guard selected.count<=policy.maximumFaces else {throw Failure.faceBudget}
   // Same initial star union, deduplicated before traversal. This finite ingress pass visits <=3F original records.
   let initialInterior=Set(selected.flatMap{c.mapping.triangles[$0]}).filter{$0>=n}
   for v in initialInterior.sorted() {
    let addition=topology.byVertex[v].subtracting(selected)
    guard addition.count<=policy.maximumFaces-selected.count else {throw Failure.faceBudget}
    selected.formUnion(addition)
   }
   let physicalKeys=Set(physical.edges.map{Edge(a:$0.a,b:$0.b).undirected})
   let selection=try DirectDrawableRepairTopology.select(initialSelected:selected,triangles:c.mapping.triangles,
    boundaryCount:n,vertexCount:N,originalStars:topology.byVertex,originalIncidence:topology.byEdge,
    originalAdjacent:topology.adjacent,physicalKeys:physicalKeys,
    protectedSeam:gasGeometryPolicy.protectsArtificialSeam ? cap:nil,
    representations:[mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)],work:&repairWork,timings:&repairTimings)
   selected=selection.selected;prepared=selection.disks.map{($0.faces,$0.ring,$0.interior)}
   stats.growthRounds=selection.growthPasses
  }
#else
  if !selected.isEmpty {
   for i in selected.sorted() {for v in c.mapping.triangles[i] where v>=n {selected.formUnion(topology.byVertex[v])}}
   for growth in 0...policy.maximumGrowth {
    stats.growthRounds=growth;guard selected.count<=policy.maximumFaces else {throw Failure.faceBudget}
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
    growthObservation?.beginRound(growth, selected:selected)
#endif
    guard !gasGeometryPolicy.protectsArtificialSeam || Set(topology.byEdge[cap] ?? []).intersection(selected).count<=1 else {throw Failure.semanticCap}
    let rs=regions(selected);guard rs.count<=policy.maximumCavities else {throw Failure.cavityBudget};stats.selectedFaceCounts.append(selected.count);prepared=[];var failed=[Set<Int>](),failedRings=[[Int]]()
    for faces in rs {
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
     growthObservation?.beginComponent()
#endif
     do {
      let r=try ring(faces);guard r.count<=policy.maximumRing else {throw Failure.ringBudget}
      guard stats.batchRingValidationAttempts<(policy.maximumGrowth+1)*policy.maximumCavities else {throw Failure.batchedGrowthWorkBudget}
      stats.batchRingValidationAttempts += 1
      for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {
       _=try ringDomain(r,ps)
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
       growthObservation?.validatedRepresentation()
#endif
      }
      let interior=Set(faces.flatMap{c.mapping.triangles[$0]}).subtracting(r).sorted()
      guard interior.allSatisfy({$0>=n}) else {throw Failure.physicalInterior}
      guard prepared.reduce(0,{$0+$1.2.count})+interior.count<=policy.maximumInsertions else {throw Failure.insertBudget}
      prepared.append((faces,r,interior))
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
      growthObservation?.component(faces:faces,ring:r)
#endif
     } catch {try permitGrowth(error);failed.append(faces);failedRings.append(try ring(faces))
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
      if let diagnosticRing = failedRings.last { growthObservation?.component(faces:faces,ring:diagnosticRing,error:error) }
#endif
     }
    }
    stats.batchFailedComponentCounts.append(failed.count)
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
    growthObservation?.endPreparation(failedCount:failed.count,counters:[
     "dpCandidates":stats.dpCandidates,"diagonalRepresentationChecks":stats.diagonalRepresentationChecks,
     "batchRingValidationAttempts":stats.batchRingValidationAttempts,"witnessPairTests":stats.witnessPairTests,
     "witnessStarVertexVisits":stats.witnessStarVertexVisits,"witnessStarFaceVisits":stats.witnessStarFaceVisits,
     "enclosedSeedScans":stats.enclosedSeedScans,"enclosedPendingPushes":stats.enclosedPendingPushes,
     "enclosedEdgeChecks":stats.enclosedEdgeChecks])
#endif
    if failed.isEmpty {break}
    guard growth<policy.maximumGrowth else {throw Failure.growthBudget}
    let failedFaces=failed.reduce(into:Set<Int>()){$0.formUnion($1)}
    var added=try batchWitnessNeighbors(failedRings,failedFaces:failedFaces,mesh,selected,cap,n,&stats)
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
    var diagnosticMinimumAdjacent: Int?
#endif
    if added.isSubset(of:selected) {
     var neighbors=failedFaces.reduce(into:Set<Int>()){$0.formUnion(topology.adjacent[$1])}.subtracting(selected)
     neighbors=Set(neighbors.filter{!gasGeometryPolicy.protectsArtificialSeam || !(Self.edges(c.mapping.triangles[$0]).map{$0.undirected}.contains(cap) && !Set(topology.byEdge[cap] ?? []).intersection(selected).isEmpty)})
     guard let next=neighbors.min() else {throw Failure.noGrowth};added=[next]
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
     diagnosticMinimumAdjacent = next
#endif
    };selected.formUnion(added)
#if BALLOON_OWNED_DRAWABLE_GROWTH_OBSERVATION
    growthObservation?.growthAdded(added,fallback:diagnosticMinimumAdjacent)
#endif
    // Snapshot components may merge. Original region/ring/cap guards are run
    // again at the start of the next global round before any construction.
   }
  }

#endif

  // Structural ownership is checked once on actual arrays, with fixed geometric
  // limits. There is no proof-debit/capacity issue/admission or serialized ledger.
  guard prepared.count<=policy.maximumCavities,prepared.reduce(0,{$0+$1.1.count})<=416 else {throw Failure.cavityBudget}
  var faceOwner=Array(repeating:-1,count:F),omittedOwner=Array(repeating:-1,count:N)
  var ringOwners=Set<Int>()
  for (j,item) in prepared.enumerated() {
   for f in item.0 {guard (0..<F).contains(f),faceOwner[f] == -1 else {throw Failure.input};faceOwner[f]=j}
   guard Set(item.1).count==item.1.count else {throw Failure.input}
   ringOwners.formUnion(item.1)
  }
  for (j,item) in prepared.enumerated() {for v in item.2 {
   guard v>=n,v<N,omittedOwner[v] == -1,!ringOwners.contains(v),
         topology.byVertex[v].allSatisfy({faceOwner[$0]==j}) else {throw Failure.physicalInterior}
   omittedOwner[v]=j
  }}
  let omitted=(0..<N).filter{omittedOwner[$0]>=0}
  guard omitted.count<=policy.maximumInsertions,Set((0..<F).filter{faceOwner[$0]>=0})==selected else {throw Failure.input}
  let representedUV=Self.float(mesh.uv)
  var world=[[Int]](),patches=[DirectDrawableMaterial.Patch]()
  for (j,item) in prepared.enumerated() {
   let r=item.1,interior=item.2,faces=item.0
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
   let ws:[[Int]],us:[[Int]]
   do {
    let start=repairTimings.start();defer {repairTimings.triangulationNanoseconds += repairTimings.elapsed(start)}
    ws=try sharedDP(r,[mesh.w,mesh.f],&stats)
    us=try sharedDP(r,[mesh.uv,representedUV],&stats)
   guard ws.count==r.count-2,us.count==r.count-2,
         Set(faces.flatMap{c.mapping.triangles[$0]})==Set(r).union(interior),
         try ring(faces)==r,interior==interior.sorted() else {throw Failure.input}
   _=try validateDisk(r,ws,mesh,representations:[mesh.w,mesh.f])
   _=try validateDisk(r,us,mesh,representations:[mesh.uv,representedUV])
   }
#else
   let ws=try sharedDP(r,[mesh.w,mesh.f],&stats)
   let us=try sharedDP(r,[mesh.uv,representedUV],&stats)
   guard ws.count==r.count-2,us.count==r.count-2,
         Set(faces.flatMap{c.mapping.triangles[$0]})==Set(r).union(interior),
         try ring(faces)==r,interior==interior.sorted() else {throw Failure.input}
   _=try validateDisk(r,ws,mesh,representations:[mesh.w,mesh.f])
   _=try validateDisk(r,us,mesh,representations:[mesh.uv,representedUV])
#endif
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
   let patch:DirectDrawableMaterial.Patch
   do {
    let start=repairTimings.start();defer {repairTimings.materialNanoseconds += repairTimings.elapsed(start)}
    patch=try DirectDrawableMaterial.build(ring:r,worldSource:ws,uvSource:us,source:materialSource,
     selectedFaces:(0..<F).filter{faceOwner[$0]==j},omitted:interior)
   }
#else
   let patch=try DirectDrawableMaterial.build(ring:r,worldSource:ws,uvSource:us,source:materialSource,
    selectedFaces:(0..<F).filter{faceOwner[$0]==j},omitted:interior)
#endif
   patches.append(patch);world.append(contentsOf:ws)
  }
  let map=(0..<N).filter{omittedOwner[$0]<0}
  var inverse=Array(repeating:-1,count:N);for (draw,logical) in map.enumerated(){inverse[logical]=draw}
  guard Array(map.prefix(n))==Array(0..<n),(0..<n).allSatisfy({Self.same(initial[$0],boundary[$0])}) else {throw Failure.physicalMutation}
  let outside=c.mapping.triangles.enumerated().filter{!selected.contains($0.offset)}
  let logicalTriangles=outside.map{$0.element}+world
  guard logicalTriangles.allSatisfy({$0.allSatisfy{inverse[$0]>=0}}) else {throw Failure.input}
  let triangles=logicalTriangles.map{$0.map{inverse[$0]}}
  let wd=map.map{initial[$0]},wf=map.map{local[$0]}
  var drawOwners=outside.map{DirectValidatedDrawable.TriangleOwner.atlas(face:$0.offset)}
  for (ordinal,p) in patches.enumerated() {for i in p.worldSource.indices {drawOwners.append(.patch(ordinal:ordinal,worldFace:i))}}
  guard drawOwners.count==triangles.count,triangles.count==F-2*omitted.count,
        world.count==prepared.reduce(0,{$0+$1.1.count-2}),triangles.count<=F+policy.maximumReplacementTriangles else {throw Failure.input}
  var currentTopologyValidation=originalTopologyValidation
  let signs=selected.isEmpty && omitted.isEmpty && patches.isEmpty && originalFaceScan.positiveSigns?.matchingFinalPair(wd,wf,triangles)==true ? originalFaceScan.positiveSigns:nil
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
  let minimumWorld:Double,minimumFloat:Double
  do {
   let start=repairTimings.start();defer {repairTimings.finalValidationNanoseconds += repairTimings.elapsed(start)}
   minimumWorld=try validateRepresentation(wd,triangles,uv:false,topologyValidation:&currentTopologyValidation,faceProof:signs,representation:.world)
   minimumFloat=try validateRepresentation(wf,triangles,uv:false,topologyValidation:&currentTopologyValidation,faceProof:signs,representation:.localFloat)
  }
#else
  let minimumWorld=try validateRepresentation(wd,triangles,uv:false,topologyValidation:&currentTopologyValidation,faceProof:signs,representation:.world)
  let minimumFloat=try validateRepresentation(wf,triangles,uv:false,topologyValidation:&currentTopologyValidation,faceProof:signs,representation:.localFloat)
#endif
  let emittedError=map.map{converted.errors[$0]}.max() ?? 0
  // Actual Float values are already validated. This conversion is bit-exact.
  let floats=wf.map{SIMD2<Float>(Float($0.x),Float($0.y))}
#if BALLOON_OWNED_DRAWABLE_REPAIR_SUMMARY
  observationCompleted=true;observationFinalVertices=map.count;observationFinalTriangles=triangles.count
#endif
  return DirectValidatedDrawable(owner:input.owner,gasGeometryPolicy:gasGeometryPolicy,directValidationVersion:DirectValidatedDrawable.version,
   materialIdentity:materialIdentity,physicalReference:physicalReference,physicalBoundary:boundary,loopSizes:c.loops.map{$0.count},
   origin:origin,worldVertices:wd,localVertices:floats,triangles:triangles,drawToLogical:map,
   logicalUV:c.mapping.uv,logicalLambda:attributes.lambda,logicalShape:attributes.shape,
   logicalBoundaryDistance:materialSource.distance,logicalOpticalMembraneStretch:attributes.optical,
   opticalMembraneStretchPolicyIdentity:OpticalMembraneStretchPolicy.identity,logicalInPlaneNormals:nil,
   drawOwners:drawOwners,patches:patches,
   conversionBounds:.init(physical:converted.physicalBound,logical:converted.logicalBound,emitted:emittedError),
   repair:.init(originalBadFaces:stats.originalBadFaces,patchCount:patches.count,growthRounds:stats.growthRounds),
   minimumWorldDoubledArea:minimumWorld,minimumFloatDoubledArea:minimumFloat,
   worldMinimum:Vector2(x:wd.map{$0.x}.min()!,y:wd.map{$0.y}.min()!),
   worldMaximum:Vector2(x:wd.map{$0.x}.max()!,y:wd.map{$0.y}.max()!),materialSource:materialSource)
 }

 /// Rebuild only drawing geometry after local-frontier construction fails.
 /// Physical boundary and owner binding remain the current accepted values.
 private func realizeCurrentContour(_ input:DirectDrawableInput,constructionReason:String,preparation:CurrentContourPreparation?,
  constructionStarted:Double,fallbackStarted:Double)throws->DirectValidatedDrawable {
  guard input.gasGeometryPolicy==gasGeometryPolicy,input.owner.gasGeometryPolicy==gasGeometryPolicy,
    input.owner.terminalScalarBinding==terminalScalarBinding,input.materialIdentity==materialIdentity,
    input.physicalReference==physicalReference else {throw Failure.identity}
  let boundary=input.boundary,n=boundary.count
  guard n==c.frames.standard.count,boundary.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.input}
  let attributes=try preparation?.attributes ?? logicalAttributes(input)
  let oldWorld=preparation?.world ?? HoleGeometryKernel.map(boundary,mapping:c.mapping,float:false)
  // Keep the same material-distance field, but estimate its optical normal on
  // the stable original atlas, not on the arbitrary current horizontal bands.
  let sourceNormals=CurrentContourRenderData.sourceCoherentNormals(world:oldWorld,
   triangles:c.mapping.triangles,distance:materialSource.distance)
  // Shared midpoint samples on each filled row prevent the entire interior
  // row from inheriting its two zero-distance boundary endpoints. Two columns
  // keep four triangles per strip, replacing the isolated center fan.
  let rebuilt=try CurrentContourRenderData.rebuild(boundary:boundary,loopSizes:c.loops.map{$0.count},
   oldWorld:oldWorld,sourceTriangles:c.mapping.triangles,sourceUV:materialSource.uv,
   sourceLambda:attributes.lambda,sourceShape:attributes.shape,sourceOptical:attributes.optical,
   sourceDistance:materialSource.distance,sourceNormals:sourceNormals,sourceRidgeEdges:materialRidgeEdges,
   horizontalSubdivisions:2)
  let world=rebuilt.worldVertices
  var triangles=rebuilt.triangles
  let uv=rebuilt.logicalUV,lambda=rebuilt.logicalLambda,shape=rebuilt.logicalShape,
      optical=rebuilt.logicalOpticalMembraneStretch,distance=rebuilt.logicalBoundaryDistance
  let omitted=rebuilt.renderOnlyOmittedBoundaryVertices
  let origin=Vector2(x:(boundary.map{$0.x}.min()!+boundary.map{$0.x}.max()!)*0.5,y:(boundary.map{$0.y}.min()!+boundary.map{$0.y}.max()!)*0.5)
  let converted=try DirectDrawableNumerics.localCoordinates(world,origin:origin,physicalCount:n),local=converted.points
  let originalCount=triangles.count
  triangles=triangles.filter {t in
   (world[t[1]]-world[t[0]]).cross(world[t[2]]-world[t[0]])>0 &&
   (local[t[1]]-local[t[0]]).cross(local[t[2]]-local[t[0]])>0
  }
  guard !triangles.isEmpty else {throw Failure.geometry}
  let source=try DirectDrawableMaterial.Source(renderUV:uv,atlas:triangles,distance:distance)
  let drawable=DirectValidatedDrawable(owner:input.owner,gasGeometryPolicy:gasGeometryPolicy,directValidationVersion:DirectValidatedDrawable.version,
   materialIdentity:materialIdentity,physicalReference:physicalReference,physicalBoundary:boundary,loopSizes:c.loops.map{$0.count},
   origin:origin,worldVertices:world,localVertices:local.map{SIMD2<Float>(Float($0.x),Float($0.y))},triangles:triangles,drawToLogical:Array(world.indices),
   logicalUV:uv,logicalLambda:lambda,logicalShape:shape,logicalBoundaryDistance:distance,logicalOpticalMembraneStretch:optical,
   opticalMembraneStretchPolicyIdentity:OpticalMembraneStretchPolicy.identity,
   logicalInPlaneNormals:rebuilt.logicalInPlaneNormals,drawOwners:triangles.indices.map{.atlas(face:$0)},patches:[],
   conversionBounds:.init(physical:converted.physicalBound,logical:converted.logicalBound,emitted:converted.errors.max() ?? 0),
   repair:.init(originalBadFaces:[],patchCount:0,growthRounds:0),
   minimumWorldDoubledArea:triangles.map{(world[$0[1]]-world[$0[0]]).cross(world[$0[2]]-world[$0[0]])}.min()!,
   minimumFloatDoubledArea:triangles.map{(local[$0[1]]-local[$0[0]]).cross(local[$0[2]]-local[$0[0]])}.min()!,
   worldMinimum:Vector2(x:world.map{$0.x}.min()!,y:world.map{$0.y}.min()!),worldMaximum:Vector2(x:world.map{$0.x}.max()!,y:world.map{$0.y}.max()!),materialSource:source)
  let publicationFinished=ProcessInfo.processInfo.systemUptime,times=rebuilt.constructionTimes
  let row:[String:Any]=["event":"r141-current-contour-remesh","reason":constructionReason,"vertices":world.count,
    "triangles":triangles.count,"renderOnlyOmittedBoundaryVertices":omitted,"degenerateFacesOmitted":originalCount-triangles.count,
    "material":"current atlas sampled at rebuilt vertices; ordinary interpolation",
    "renderPath":"owned-current-contour","horizontalSubdivisions":times.horizontalSubdivisions,
    "sourceVertices":oldWorld.count,"sourceTriangles":c.mapping.triangles.count,"materialSamplePoints":world.count-n,
    "constructionTotalMS":(publicationFinished-constructionStarted)*1000,
    "stageMS":["frontierAttempt":(fallbackStarted-constructionStarted)*1000,
     "fallbackPreparation":(times.started-fallbackStarted)*1000,
     "boundaryCleanup":(times.cleanupFinished-times.started)*1000,
     "triangulate":(times.triangulationFinished-times.cleanupFinished)*1000,
     "parentFacePreparation":(times.indexFinished-times.triangulationFinished)*1000,
     "materialSampling":(times.samplingFinished-times.indexFinished)*1000,
     "conversionAndPublication":(publicationFinished-times.samplingFinished)*1000]]
  if let data=try? JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]) {FileHandle.standardError.write(data);FileHandle.standardError.write(Data([10]))}
  return drawable
 }

 private func logicalAttributes(_ input:DirectDrawableInput)throws->(lambda:[Float],shape:[Float],optical:[Float]) {
  let n=c.frames.standard.count,limit=input.lambdaMax
  guard input.boundaryLambda.count==n,input.boundaryOpticalMembraneStretch.count==n,
        input.displayShapes.count==2,limit.isFinite,limit>=1,
        input.displayShapes.allSatisfy({$0.isFinite && $0>=(-1) && $0<=1}) else {throw Failure.attributes}
  guard input.boundaryLambda.allSatisfy({$0.isFinite && $0>=0 && $0<=limit}),
   input.boundaryOpticalMembraneStretch.allSatisfy({$0.isFinite && $0>=0 && $0<=limit})
  else {throw Failure.attributes}
  // Clamp each current boundary field once. Only boundary indices occur in
  // the immutable rows, so appended logical values are never sampled here.
  var lambda=input.boundaryLambda.map{min($0,limit)}
  var optical=input.boundaryOpticalMembraneStretch.map{min($0,limit)}
  lambda.reserveCapacity(c.mapping.uv.count);optical.reserveCapacity(c.mapping.uv.count)
  for (row,weights) in zip(c.mapping.meanValueWeights,materialFloatWeights) {
   var l:Float=0,op:Float=0
   // Each field retains its original Float product/add and row-entry order.
   for (i,w) in zip(row.indices,weights) {l += lambda[i]*w;op += optical[i]*w}
   lambda.append(min(max(l,1),limit));optical.append(min(max(op,1),limit))
  }
  guard lambda.count==c.mapping.uv.count,optical.count==c.mapping.uv.count,
   lambda.allSatisfy({$0.isFinite && $0>=0 && $0<=limit}),
   optical.allSatisfy({$0.isFinite && $0>=0 && $0<=limit}) else {throw Failure.attributes}
  let shape=c.renderRegionByVertex.map{input.displayShapes[$0]}
  guard shape.count==c.mapping.uv.count else {throw Failure.attributes}
  return (lambda,shape,optical)
 }
}

/// Pure current-contour drawing values. No physics owner, gas policy,
/// PreparedApprovedHoleGeometry or legacy proof is constructed for this path.
/// Reuses the same band triangulation and ordered atlas sampler as owned drawing.
public struct CurrentContourRenderData: Sendable {
 public let worldVertices:[Vector2],triangles:[[Int]]
 public let logicalUV:[Vector2]
 public let logicalLambda:[Float],logicalShape:[Float],logicalOpticalMembraneStretch:[Float]
 public let logicalBoundaryDistance:[Float]
 public let logicalInPlaneNormals:[SIMD2<Float>]?
 public let renderOnlyOmittedBoundaryVertices:Int
 // Call-local monotonic boundaries only. No point/face logs or stored pose.
 fileprivate struct ConstructionTimes:Sendable {
  let horizontalSubdivisions:Int
  let started:Double,cleanupFinished:Double,triangulationFinished:Double,indexFinished:Double,samplingFinished:Double
 }
 fileprivate let constructionTimes:ConstructionTimes
 public enum Failure:Error {case input,attributes}
 private struct MaterialSamplingNode {
  var low:Vector2,high:Vector2
  let start:Int,end:Int
  var next:Int
 }

 // A piecewise-linear material ridge is an atlas edge whose scalar field
 // decreases away from the edge on both incident faces. Its identity belongs
 // to the immutable UV/material source, not the deformed drawing mesh.
 private struct MaterialRidgeEdge:Hashable {let a:Int,b:Int}
 fileprivate static func sourceMaterialRidges(uv:[Vector2],triangles:[[Int]],distance:[Float])->[[Int]] {
  var opposite:[MaterialRidgeEdge:[Int]]=[:]
  for t in triangles {for j in 0..<3 {
   let a=t[j],b=t[(j+1)%3],key=MaterialRidgeEdge(a:min(a,b),b:max(a,b))
   opposite[key,default:[]].append(t[(j+2)%3])
  }}
  var result:[MaterialRidgeEdge]=[]
  for (edge,neighbors) in opposite where neighbors.count==2 {
   let a=uv[edge.a],u=uv[edge.b]-a,length2=u.x*u.x+u.y*u.y
   if length2<=0 {continue}
   let da=Double(distance[edge.a]),dd=Double(distance[edge.b])-da
   var ridge=true
   for i in neighbors {
    let p=uv[i]-a,t=(p.x*u.x+p.y*u.y)/length2
    if Double(distance[i])-(da+dd*t)>=0 {ridge=false;break}
   }
   if ridge {result.append(edge)}
  }
  return result.sorted {$0.a==$1.a ? $0.b<$1.b:$0.a<$1.a}.map {[$0.a,$0.b]}
 }

 // Same coherence-amplitude estimator used by the existing owned adapter,
 // evaluated once on this call's original atlas/material distance. Rebuild
 // transports it with UV/optical through the same face and barycentric weights.
 fileprivate static func sourceCoherentNormals(world:[Vector2],triangles:[[Int]],distance:[Float])->[SIMD2<Float>] {
  var sum=Array(repeating:Vector2.zero,count:world.count)
  var magnitude=Array(repeating:0.0,count:world.count)
  for t in triangles {
   let a=t[0],b=t[1],c=t[2],e1=world[b]-world[a],e2=world[c]-world[a],det=e1.cross(e2)
   guard abs(det)>=1e-12 else {continue}
   let d1=Double(distance[b]-distance[a]),d2=Double(distance[c]-distance[a]),weight=abs(det)*0.5
   let contribution=Vector2(x:(d1*e2.y-d2*e1.y)/det*weight,
    y:(d2*e1.x-d1*e2.x)/det*weight)
   for i in t {sum[i] += contribution;magnitude[i] += contribution.length}
  }
  return world.indices.map {i in
   guard magnitude[i]>0,magnitude[i].isFinite,sum[i].x.isFinite,sum[i].y.isFinite else {return .zero}
   return SIMD2(Float(-sum[i].x/magnitude[i]),Float(-sum[i].y/magnitude[i]))
  }
 }

 /// Render-only reconstruction from a recorded physical boundary and its
 /// recorded boundary material fields. Reuses the accepted asset atlas and
 /// current sampler; it neither creates nor restores a physical owner/World.
 public static func rebuildingRecordedBoundary(boundary:[Vector2],asset:BalloonMeshAsset,
     boundaryLambda:[Float],boundaryOptical:[Float],boundaryShape:[Float],
     horizontalSubdivisions:Int) throws -> Self {
  let n=boundary.count,limit=Float(asset.lambdaMax),mapping=asset.interior
  guard n==asset.vertexCount,[boundaryLambda.count,boundaryOptical.count,boundaryShape.count].allSatisfy({$0==n}),
   boundary.allSatisfy(HoleGeometryKernel.finite),limit.isFinite,limit>=1,
   boundaryLambda.allSatisfy({$0.isFinite}),boundaryOptical.allSatisfy({$0.isFinite}),
   boundaryShape.allSatisfy({$0.isFinite}),horizontalSubdivisions==1 || horizontalSubdivisions==2
  else {throw Failure.input}
  var world=boundary,lambda=boundaryLambda.map{min($0,limit)},optical=boundaryOptical.map{min($0,limit)},shape=boundaryShape
  world.reserveCapacity(mapping.uv.count);lambda.reserveCapacity(mapping.uv.count)
  optical.reserveCapacity(mapping.uv.count);shape.reserveCapacity(mapping.uv.count)
  for row in mapping.meanValueWeights {
   guard !row.indices.isEmpty,row.indices.count==row.weights.count,
    row.indices.allSatisfy({boundary.indices.contains($0)}),row.weights.allSatisfy({$0.isFinite})
   else {throw Failure.input}
   var p=Vector2.zero,l:Float=0,op:Float=0,bestWeight = -Double.infinity,bestIndex=row.indices[0]
   for (i,w) in zip(row.indices,row.weights) {
    p += boundary[i]*w
    // Keep the builder's source-ordered Float material products and sums.
    let f=Float(w);l += lambda[i]*f;op += optical[i]*f
    if w>bestWeight {bestWeight=w;bestIndex=i}
   }
   world.append(p);lambda.append(min(max(l,1),limit));optical.append(min(max(op,1),limit))
   shape.append(boundaryShape[bestIndex])
  }
  let distance=mapping.boundaryDistance.map(Float.init)
  let normals=sourceCoherentNormals(world:world,triangles:mapping.triangles,distance:distance)
  let ridges=horizontalSubdivisions==2 ? sourceMaterialRidges(uv:mapping.uv,triangles:mapping.triangles,distance:distance):[]
  return try rebuild(boundary:boundary,loopSizes:asset.loops.map(\.count),oldWorld:world,
   sourceTriangles:mapping.triangles,sourceUV:mapping.uv,sourceLambda:lambda,sourceShape:shape,
   sourceOptical:optical,sourceDistance:distance,sourceNormals:normals,sourceRidgeEdges:ridges,
   horizontalSubdivisions:horizontalSubdivisions)
 }

 /// Reference assets keep their valid original atlas fast path. A folded old
 /// grid is replaced as one current contour, never by deleting its bad faces.
 public static func rebuildingIfNeeded(boundary:[SIMD2<Float>],loopSizes:[Int],
     atlasVertices:[BalloonMeshBuffers.Vertex],atlasTriangles:[[Int]],atlasUV:[Vector2]) throws -> Self? {
  let world=atlasVertices.map{Vector2(x:Double($0.position.x),y:Double($0.position.y))}
  guard !atlasTriangles.isEmpty,atlasTriangles.allSatisfy({t in t.count==3 && t.allSatisfy{world.indices.contains($0)}})
  else {throw Failure.input}
  let needsRebuild=atlasTriangles.contains {t in
   (world[t[1]]-world[t[0]]).cross(world[t[2]]-world[t[0]])<=0
  }
  if !needsRebuild {return nil}
  let stretch=atlasVertices.map(\.lambda)
  return try rebuild(boundary:boundary.map{Vector2(x:Double($0.x),y:Double($0.y))},loopSizes:loopSizes,
   oldWorld:world,sourceTriangles:atlasTriangles,sourceUV:atlasUV,
   sourceLambda:stretch,sourceShape:atlasVertices.map(\.regionShape),sourceOptical:stretch,
   sourceDistance:atlasVertices.map(\.boundaryDistance),sourceNormals:atlasVertices.map(\.inPlaneNormal),
   horizontalSubdivisions:8)
 }

 /// The ordinary reference buffer already contains the optical field. Material
 /// sampling stays ordinary barycentric interpolation on the existing atlas.
 public var renderVertices:[BalloonMeshBuffers.Vertex] {
  worldVertices.indices.map {i in
   .init(position:SIMD2(Float(worldVertices[i].x),Float(worldVertices[i].y)),
    uv:SIMD2(Float(logicalUV[i].x),Float(logicalUV[i].y)),lambda:logicalOpticalMembraneStretch[i],
    boundaryDistance:logicalBoundaryDistance[i],regionShape:logicalShape[i],
    inPlaneNormal:logicalInPlaneNormals?[i] ?? .zero)
  }
 }

 fileprivate static func rebuild(boundary:[Vector2],loopSizes:[Int],oldWorld:[Vector2],
   sourceTriangles:[[Int]],sourceUV:[Vector2],sourceLambda:[Float],sourceShape:[Float],
   sourceOptical:[Float],sourceDistance:[Float],sourceNormals:[SIMD2<Float>]? = nil,
   sourceRidgeEdges:[[Int]] = [],horizontalSubdivisions:Int = 1) throws -> Self {
  let n=boundary.count,N=oldWorld.count
  guard n>=3,loopSizes.allSatisfy({$0>=3}),loopSizes.reduce(0,+)==n,N>=n,
   boundary.allSatisfy(HoleGeometryKernel.finite),oldWorld.allSatisfy(HoleGeometryKernel.finite),
   [sourceUV.count,sourceLambda.count,sourceShape.count,sourceOptical.count,sourceDistance.count].allSatisfy({$0==N}),
   sourceTriangles.allSatisfy({t in t.count==3 && t.allSatisfy{oldWorld.indices.contains($0)}}),
   sourceNormals == nil || sourceNormals?.count == N,
   sourceRidgeEdges.allSatisfy({$0.count==2 && $0.allSatisfy(oldWorld.indices.contains)})
  else {throw Failure.input}
  let constructionStarted=ProcessInfo.processInfo.systemUptime
  var rings:[[Int]]=[],ringStart=0
  for count in loopSizes {rings.append(Array(ringStart..<(ringStart+count)));ringStart += count}
  // Preserve each accepted loop's actual orientation, including separate outer
  // components. No loop is reversed or reclassified by its array ordinal.
  let loopSigns=rings.map{PolygonMath.signedArea(of:boundary,indices:$0)>=0 ? 1.0:-1.0}
  var omitted=0
  let contactTolerance=max(1e-12,OrientedBoundaryDomain.numericalSurfaceContactTolerance)
  // Render-only collapse of unresolved subpixel self-contact slivers. Every
  // removal reduces actual ring size; no search/identity/proof budget is used.
  for ri in rings.indices {
   var changed=true
   while changed && rings[ri].count>3 {
    changed=false;let ring=rings[ri],m=ring.count
    let lower=ring.indices.map {i in
     let a=boundary[ring[i]],b=boundary[ring[(i+1)%m]]
     return Vector2(x:min(a.x,b.x),y:min(a.y,b.y))
    }
    let upper=ring.indices.map {i in
     let a=boundary[ring[i]],b=boundary[ring[(i+1)%m]]
     return Vector2(x:max(a.x,b.x),y:max(a.y,b.y))
    }
    for (i,j) in CurrentContourEdgePairs.ordered(lower:lower,upper:upper,pad:contactTolerance) {
     let a=ring[i],b=ring[(i+1)%m],d=ring[j],e=ring[(j+1)%m]
     if a==d || a==e || b==d || b==e {continue}
     let pa=boundary[a],pb=boundary[b],pd=boundary[d],pe=boundary[e]
     let x=(pb-pa).cross(pd-pa),y=(pb-pa).cross(pe-pa),z=(pe-pd).cross(pa-pd),w=(pe-pd).cross(pb-pd)
     let proper=x*y<0 && z*w<0
     let choices=[(a,pa.distance(to:PolygonMath.closestPoint(on:pd,pe,to:pa))),
      (b,pb.distance(to:PolygonMath.closestPoint(on:pd,pe,to:pb))),
      (d,pd.distance(to:PolygonMath.closestPoint(on:pa,pb,to:pd))),
      (e,pe.distance(to:PolygonMath.closestPoint(on:pa,pb,to:pe)))]
     if let item=choices.min(by:{$0.1<$1.1}),item.1<=OrientedBoundaryDomain.numericalSurfaceContactTolerance && (proper || item.1<=1e-12) {
      var next=ring;next.removeAll{$0==item.0}
      let area=PolygonMath.signedArea(of:boundary,indices:next)
      if area*loopSigns[ri]>0 {rings[ri]=next;omitted += 1;changed=true;break}
     }
    }
   }
  }
  let compactIDs=rings.flatMap{$0},compact=compactIDs.map{boundary[$0]}
  var loops:[LoopInfo]=[],offset=0
  for (i,ring) in rings.enumerated(){loops.append(LoopInfo(kind:loopSigns[i]>0 ? .outer:.hole,start:offset,count:ring.count));offset += ring.count}
  let cleanupFinished=ProcessInfo.processInfo.systemUptime
  let rebuilt=try CurrentContourTriangulator.build(positions:compact,loops:loops,
   horizontalSubdivisions:horizontalSubdivisions,sourceWorld:oldWorld,sourceRidgeEdges:sourceRidgeEdges)
  let triangulationFinished=ProcessInfo.processInfo.systemUptime
  let world=boundary+rebuilt.interiorPoints
  var triangles=rebuilt.triangles.map{$0.map{$0<compact.count ? compactIDs[$0]:n+$0-compact.count}}
  var uv=Array(sourceUV.prefix(n)),lambda=Array(sourceLambda.prefix(n)),
      shape=Array(sourceShape.prefix(n)),optical=Array(sourceOptical.prefix(n)),distance=Array(sourceDistance.prefix(n))
  var normals=sourceNormals.map{Array($0.prefix(n))}
  // Deformed source-face bases are shared by every generated band sample in
  // this frame. Keep the same atlas order and clamped barycentric sampling.
  var coordinateScale=1.0
  for p in world {coordinateScale=max(coordinateScale,max(abs(p.x),abs(p.y)))}
  for p in oldWorld {coordinateScale=max(coordinateScale,max(abs(p.x),abs(p.y)))}
  let parents=sourceTriangles.compactMap {face -> (ids:SIMD3<Int>,a:Vector2,b:Vector2,d:Vector2,u:Vector2,v:Vector2,den:Double,low:Vector2,high:Vector2)? in
   let a=oldWorld[face[0]],b=oldWorld[face[1]],d=oldWorld[face[2]],u=b-a,v=d-a,den=u.cross(v)
   // Cover both clamped projection and the tolerant contains predicate.
   // Near-degenerate/cancellation-heavy faces stay on the original scan path.
   let extent=abs(u.x)+abs(u.y)+abs(v.x)+abs(v.y)
   let crossScale=max(abs(u.x*v.y),abs(u.y*v.x))
   let stable=den.isFinite && den>1e-8*crossScale && extent.isFinite
   let pad:Double = stable ? (64*coordinateScale.ulp + 2e-10*extent +
       128*coordinateScale.ulp*extent*extent/den) : Double.infinity
   let low=Vector2(x:min(a.x,min(b.x,d.x))-pad,y:min(a.y,min(b.y,d.y))-pad)
   let high=Vector2(x:max(a.x,max(b.x,d.x))+pad,y:max(a.y,max(b.y,d.y))+pad)
   return den>1e-24 ? (SIMD3<Int>(face[0],face[1],face[2]),a,b,d,u,v,den,low,high):nil
  }
  // Preorder bounds over contiguous atlas ranges: never reorder faces.
  // Prepare only when a query actually needs the fallback. Parents are immutable
  // for this invocation; no previous frame or cached material can enter here.
  var samplingNodes:[MaterialSamplingNode]=[]
  @discardableResult func buildSamplingNode(_ start:Int,_ end:Int)->Int {
   let index=samplingNodes.count
   var low=Vector2(x:Double.infinity,y:Double.infinity)
   var high=Vector2(x:-Double.infinity,y:-Double.infinity)
   samplingNodes.append(MaterialSamplingNode(low:low,high:high,start:start,end:end,next:0))
   if end-start>8 {
    let mid=start+(end-start)/2
    let left=buildSamplingNode(start,mid),right=buildSamplingNode(mid,end)
    let l=samplingNodes[left],r=samplingNodes[right]
    low=Vector2(x:min(l.low.x,r.low.x),y:min(l.low.y,r.low.y))
    high=Vector2(x:max(l.high.x,r.high.x),y:max(l.high.y,r.high.y))
   } else {
    for i in start..<end {
     low=Vector2(x:min(low.x,parents[i].low.x),y:min(low.y,parents[i].low.y))
     high=Vector2(x:max(high.x,parents[i].high.x),y:max(high.y,parents[i].high.y))
    }
   }
   samplingNodes[index].low=low;samplingNodes[index].high=high
   samplingNodes[index].next=samplingNodes.count
   return index
  }
  // Owned and reference bands both query one immutable current atlas.
  // Candidate bins contain original parent ordinals, never a reordered atlas.
  // No containing candidate (or unstable contains) still uses the full tree.
  var containingBins:[[Int]]=[],unboundedParents:[Int]=[]
  var binSide=0,binMinimum=Vector2.zero,binWidth=0.0,binHeight=0.0
  func binCell(_ x:Double,_ minimum:Double,_ extent:Double)->Int {
   let normalized=min(1,max(0,(x-minimum)/extent))
   return min(binSide-1,max(0,Int(floor(normalized*Double(binSide)))))
  }
  if !parents.isEmpty {
   var low=Vector2(x:Double.infinity,y:Double.infinity)
   var high=Vector2(x:-Double.infinity,y:-Double.infinity)
   for p in oldWorld {
    low=Vector2(x:min(low.x,p.x),y:min(low.y,p.y))
    high=Vector2(x:max(high.x,p.x),y:max(high.y,p.y))
   }
   let width=high.x-low.x,height=high.y-low.y
   if width>0 && height>0 && width.isFinite && height.isFinite {
    binSide=max(1,Int((Double(parents.count)/8).squareRoot().rounded(.up)))
    binMinimum=low;binWidth=width;binHeight=height
    containingBins=Array(repeating:[],count:binSide*binSide)
    for i in parents.indices {
     let p=parents[i]
     guard p.low.x.isFinite && p.low.y.isFinite && p.high.x.isFinite && p.high.y.isFinite else {
      unboundedParents.append(i);continue
     }
     if p.high.x<low.x || p.low.x>high.x || p.high.y<low.y || p.low.y>high.y {continue}
     // Existing padded boxes cover tolerant contains; one neighboring cell also
     // keeps bin-cut rounding conservative. Near-degenerate faces are universal.
     let xa=max(0,binCell(p.low.x,low.x,width)-1),xb=min(binSide-1,binCell(p.high.x,low.x,width)+1)
     let ya=max(0,binCell(p.low.y,low.y,height)-1),yb=min(binSide-1,binCell(p.high.y,low.y,height)+1)
     for y in ya...yb {for x in xa...xb {containingBins[y*binSide+x].append(i)}}
    }
   }
  }
  let indexFinished=ProcessInfo.processInfo.systemUptime
  for point in rebuilt.interiorPoints {
   var best=SIMD3<Int>(repeating:-1),weights=SIMD3<Double>.zero,score=Double.infinity
   var nodeIndex=0,foundContaining=false
   if binSide>0 {
    let cell=binCell(point.y,binMinimum.y,binHeight)*binSide+binCell(point.x,binMinimum.x,binWidth)
    let candidates=containingBins[cell]
    var candidateIndex=0,unboundedIndex=0
    while candidateIndex<candidates.count || unboundedIndex<unboundedParents.count {
     let faceIndex:Int
     if unboundedIndex==unboundedParents.count ||
        (candidateIndex<candidates.count && candidates[candidateIndex]<unboundedParents[unboundedIndex]) {
      faceIndex=candidates[candidateIndex];candidateIndex += 1
     } else {faceIndex=unboundedParents[unboundedIndex];unboundedIndex += 1}
     let face=parents[faceIndex]
     // The same padded bounds already cover tolerant contains. Reject this
     // face before its two barycentric divisions, not after computing them.
     // Infinite conservative bounds cannot reject an unstable source face.
     if point.x<face.low.x-score || point.x>face.high.x+score ||
        point.y<face.low.y-score || point.y>face.high.y+score {continue}
     let delta=point-face.a,w1=delta.cross(face.v)/face.den,w2=face.u.cross(delta)/face.den,w0=1-w1-w2
     let contains=w0>=(-1e-10) && w1>=(-1e-10) && w2>=(-1e-10)
     if contains && (!face.low.x.isFinite || !face.low.y.isFinite || !face.high.x.isFinite || !face.high.y.isFinite) {
      break // Unstable contains keeps the full original scan semantics below.
     }
     let c0=max(w0,0),c1=max(w1,0),c2=max(w2,0),sum=c0+c1+c2
     if sum<=0 {continue}
     let s0=c0/sum,s1=c1/sum,s2=c2/sum
     let first:Vector2=face.a*s0,second:Vector2=face.b*s1,third:Vector2=face.d*s2
     let projected:Vector2=first+second+third
     let error:Double=point.distance(to:projected)
     if error<score {score=error;best=face.ids;weights=SIMD3<Double>(s0,s1,s2)}
     if contains {foundContaining=true;break}
    }
    if !foundContaining {best=SIMD3<Int>(repeating:-1);weights = .zero;score=Double.infinity}
   }
   if !foundContaining {
   if samplingNodes.isEmpty && !parents.isEmpty {
    samplingNodes.reserveCapacity(max(1,parents.count/2))
    buildSamplingNode(0,parents.count)
   }
   while nodeIndex<samplingNodes.count {
    let node=samplingNodes[nodeIndex]
    // Outside the padded box means no tolerant containing face. An axis
    // distance worse than best also excludes every clamped projection here.
    if point.x<node.low.x-score || point.x>node.high.x+score ||
       point.y<node.low.y-score || point.y>node.high.y+score {
     nodeIndex=node.next;continue
    }
    if node.end-node.start>8 {nodeIndex += 1;continue}
    for faceIndex in node.start..<node.end {
     let face=parents[faceIndex]
    // A leaf's union box may contain the query while this face's padded box
    // does not. Use the existing per-face lower bound before barycentrics.
    if point.x<face.low.x-score || point.x>face.high.x+score ||
        point.y<face.low.y-score || point.y>face.high.y+score {continue}
    let delta=point-face.a,w1=delta.cross(face.v)/face.den,w2=face.u.cross(delta)/face.den,w0=1-w1-w2
    let contains=w0>=(-1e-10) && w1>=(-1e-10) && w2>=(-1e-10)
    let c0=max(w0,0),c1=max(w1,0),c2=max(w2,0),sum=c0+c1+c2
    if sum<=0 {continue}
    let s0=c0/sum,s1=c1/sum,s2=c2/sum
    let first:Vector2 = face.a*s0
    let second:Vector2 = face.b*s1
    let third:Vector2 = face.d*s2
    let projected:Vector2 = first+second+third
    let error:Double = point.distance(to:projected)
    if error<score {score=error;best=face.ids;weights=SIMD3<Double>(s0,s1,s2)}
    if contains {foundContaining=true;break}
    }
    if foundContaining {break}
    nodeIndex=node.next
   }
   }
   guard best[0]>=0 else {throw Failure.attributes}
   var coord=Vector2.zero,l=0.0,sh=0.0,op=0.0,di=0.0
   for k in 0..<3 {let i=best[k],w=weights[k];coord += sourceUV[i]*w;l += Double(sourceLambda[i])*w;sh += Double(sourceShape[i])*w;op += Double(sourceOptical[i])*w;di += Double(sourceDistance[i])*w}
   uv.append(coord);lambda.append(Float(l));shape.append(Float(sh));optical.append(Float(op));distance.append(Float(min(max(di,0),1)))
   if let sourceNormals {
    // Preserve the same continuous optical field as the UV/material sampler.
    // Do not estimate gradients on the arbitrary horizontal band subdivision
    // or renormalize away the original gradient-cancellation amplitude.
    var normal=SIMD2<Float>.zero
    for k in 0..<3 {normal += sourceNormals[best[k]]*Float(weights[k])}
    normals?.append(normal)
   }
  }
  let samplingFinished=ProcessInfo.processInfo.systemUptime
  return Self(worldVertices:world,triangles:triangles,logicalUV:uv,logicalLambda:lambda,
   logicalShape:shape,logicalOpticalMembraneStretch:optical,logicalBoundaryDistance:distance,
   logicalInPlaneNormals:normals,renderOnlyOmittedBoundaryVertices:omitted,
   constructionTimes:.init(horizontalSubdivisions:horizontalSubdivisions,started:constructionStarted,
    cleanupFinished:cleanupFinished,triangulationFinished:triangulationFinished,
    indexFinished:indexFinished,samplingFinished:samplingFinished))
 }
}

// Same closed padded-box predicate as the two original all-pair scans.
// Sweep candidates are sorted back into original (i,j) order before geometry
// arithmetic, so first-removal choices and slab intersection arithmetic stay put.
private enum CurrentContourEdgePairs {
 static func ordered(lower:[Vector2],upper:[Vector2],pad:Double)->[(Int,Int)] {
  var pairs:[(Int,Int)]=[]
  @inline(__always) func overlaps(_ i:Int,_ j:Int)->Bool {
   !(upper[i].x+pad<lower[j].x || upper[j].x+pad<lower[i].x ||
     upper[i].y+pad<lower[j].y || upper[j].y+pad<lower[i].y)
  }
  guard pad.isFinite,lower.allSatisfy(HoleGeometryKernel.finite),
        upper.allSatisfy(HoleGeometryKernel.finite) else {
   // Nonfinite bounds/padding retain the old comparison/enumeration semantics.
   for i in lower.indices {for j in (i+1)..<lower.count {
    if overlaps(i,j) {pairs.append((i,j))}
   }}
   return pairs
  }
  let starts=lower.indices.sorted {lower[$0].x==lower[$1].x ? $0<$1:lower[$0].x<lower[$1].x}
  var active:[Int]=[]
  for j in starts {
   active.removeAll {upper[$0].x+pad<lower[j].x}
   for i in active where overlaps(i,j) {pairs.append(i<j ? (i,j):(j,i))}
   active.append(j)
  }
  pairs.sort {$0.0==$1.0 ? $0.1<$1.1:$0.0<$1.0}
  return pairs
 }
}

/// Current drawing only: horizontal material bands handle contact nodes and
/// holes without constrained-edge recovery, a weakly simple bridge, or old mesh IDs.
private enum CurrentContourTriangulator {
 struct Mesh {let triangles:[[Int]],interiorPoints:[Vector2]}
 struct Edge {let a:Int,b:Int}
 struct BandPoint:Hashable {let edge:Int,level:Int}
 struct RowPoint:Hashable {let left:Int,right:Int,column:Int}
 struct ProfilePoint:Hashable {let source:Int,level:Int}
 struct ProfileSpan:Hashable {let a:Int,b:Int,level:Int}
 struct RowBand {let level:Int,ll:Int,lr:Int,ul:Int,ur:Int,firstFace:Int,faceCount:Int}
 static func build(positions:[Vector2],loops:[LoopInfo],horizontalSubdivisions:Int = 1,
   sourceWorld:[Vector2] = [],sourceRidgeEdges:[[Int]] = []) throws -> Mesh {
  var edges:[Edge]=[]
  for loop in loops {for i in 0..<loop.count {edges.append(Edge(a:loop.start+i,b:loop.start+(i+1)%loop.count))}}
  // This snapshot is immutable during the complete band build. Cache its edge
  // intervals once instead of rebuilding them for every pair and scan level.
  let lower=edges.map {e in Vector2(x:min(positions[e.a].x,positions[e.b].x),y:min(positions[e.a].y,positions[e.b].y))}
  let upper=edges.map {e in Vector2(x:max(positions[e.a].x,positions[e.b].x),y:max(positions[e.a].y,positions[e.b].y))}
  var coordinateScale=1.0
  for p in positions {coordinateScale=max(coordinateScale,max(abs(p.x),abs(p.y)))}
  let boxPad=64*coordinateScale.ulp
  var levels=positions.map{$0.y}
  // Intersections already admitted as numerical contact must be slab events,
  // so ordering cannot change inside a drawing band. This is one current scan.
  for (i,j) in CurrentContourEdgePairs.ordered(lower:lower,upper:upper,pad:boxPad) {
   let e=edges[i],f=edges[j]
   if e.a==f.a || e.a==f.b || e.b==f.a || e.b==f.b {continue}
   let a=positions[e.a],b=positions[e.b],c=positions[f.a],d=positions[f.b]
   let u=b-a,v=d-c,den=u.cross(v)
   if den==0 {continue}
   let t=(c-a).cross(v)/den,s=(c-a).cross(u)/den
   if t>0 && t<1 && s>0 && s<1 {levels.append(a.y+t*u.y)}
  }
  levels=Array(Set(levels)).sorted()
  var points=positions,triangles:[[Int]]=[],cache:[BandPoint:Int]=[:]
  let columns=max(1,horizontalSubdivisions)
  // At a hole opening/closing, one interval row meets two interval rows.
  // Both sides must reference every existing node on that same filled row;
  // otherwise their optical fields disagree along a geometric T-junction.
  // Keep the one-column comparison and reference eight-column path unchanged.
  let conformHoleRows=columns==2 && loops.contains(where:{$0.kind == .hole})
  var rowNodes=Array(repeating:Set<Int>(),count:conformHoleRows ? levels.count:0)
  var rowTriangles:[(level:Int,left:Int,right:Int,tip:Int,upper:Bool)]=[]
  var rowBands:[RowBand]=[]
  var profileCuts=Array(repeating:[(x:Double,source:Int)](),count:conformHoleRows ? levels.count:0)
  var profileCache:[ProfilePoint:Int]=[:]
  if conformHoleRows {
   let finiteLevels=levels.allSatisfy{$0.isFinite}
   // This call's sorted levels are immutable. Select the same closed y range,
   // preserving ridge ordinal and ascending level append order.
   func levelBound(_ value:Double,afterEqual:Bool)->Int {
    var first=0,last=levels.count
    while first<last {
     let mid=first+(last-first)/2
     if levels[mid]<value || (afterEqual && levels[mid]==value) {first=mid+1}
     else {last=mid}
    }
    return first
   }
   for (ordinal,edge) in sourceRidgeEdges.enumerated() {
    let a=sourceWorld[edge[0]],b=sourceWorld[edge[1]],dy=b.y-a.y
    if dy==0 {continue}
    let low=min(a.y,b.y),high=max(a.y,b.y)
    let useBounds=finiteLevels && low.isFinite && high.isFinite
    let first=useBounds ? levelBound(low,afterEqual:false):0
    let last=useBounds ? levelBound(high,afterEqual:true):levels.count
    for level in first..<last {
     let y=levels[level]
     // Retain the original comparison for nonfinite full-scan fallback.
     if !(y>=low && y<=high) {continue}
     let t=(y-a.y)/dy,x=a.x+(b.x-a.x)*t
     // Endpoints use the original source vertex identity, never a global
     // coordinate merge between independent material points.
     let source=y==a.y ? edge[0]:(y==b.y ? edge[1]:sourceWorld.count+ordinal)
     profileCuts[level].append((x,source))
    }
   }
  }
  func includeMaterialProfile(_ left:Int,_ right:Int,_ level:Int) {
   guard conformHoleRows,!profileCuts[level].isEmpty else {return}
   let a=points[left].x,b=points[right].x,low=min(a,b),high=max(a,b)
   // Keep each actual source ridge on every filled row it crosses, including
   // a single lobe beside a hole. Requiring peaks on both sides of the interval
   // center drops that same ridge before a split/merge and creates a field seam.
   for cut in profileCuts[level] where cut.x>low && cut.x<high {
    let key=ProfilePoint(source:cut.source,level:level),id:Int
    if let existing=profileCache[key] {id=existing}
    else {
     id=points.count;points.append(Vector2(x:cut.x,y:levels[level]));profileCache[key]=id
    }
    rowNodes[level].insert(id)
   }
  }
  var rowCache:[RowPoint:Int]=[:]
  func rowPoint(_ left:Int,_ right:Int,_ column:Int)->Int {
   if column==0 {return left}
   if column==columns {return right}
   if left==right {return left}
   // Identity is this connected material interval, not coincident coordinates.
   // Adjacent bands with the same row endpoints reuse one sampled vertex.
   let key=RowPoint(left:left,right:right,column:column)
   if let index=rowCache[key] {return index}
   let a=points[left],b=points[right],t=Double(column)/Double(columns),index=points.count
   points.append(Vector2(x:a.x+(b.x-a.x)*t,y:a.y))
   rowCache[key]=index;return index
  }
  func point(_ edge:Int,_ level:Int)->Int {
   let key=BandPoint(edge:edge,level:level)
   if let index=cache[key] {return index}
   let e=edges[edge],a=positions[e.a],b=positions[e.b],y=levels[level]
   if y==a.y {cache[key]=e.a;return e.a}
   if y==b.y {cache[key]=e.b;return e.b}
   let t=(y-a.y)/(b.y-a.y),index=points.count
   points.append(Vector2(x:a.x+t*(b.x-a.x),y:y));cache[key]=index;return index
  }
  func appendTriangle(_ a:Int,_ b:Int,_ c:Int) {
   let area=(points[b]-points[a]).cross(points[c]-points[a])
   if area>0 {triangles.append([a,b,c])}
   else if area<0 {triangles.append([a,c,b])}
  }
  // A monotone sweep only visits edges whose open y interval contains this
  // band. Final x/edge sorting below preserves the original crossing order.
  let starts=edges.indices.sorted {lower[$0].y==lower[$1].y ? $0<$1:lower[$0].y<lower[$1].y}
  var active:[Int]=[],nextStart=0
  if levels.count>1 {for level in 0..<(levels.count-1) {
   let low=levels[level],high=levels[level+1],mid=low+(high-low)*0.5
   if mid<=low || mid>=high {continue}
   while nextStart<starts.count && lower[starts[nextStart]].y<mid {
    active.append(starts[nextStart]);nextStart += 1
   }
   active.removeAll {upper[$0].y<=mid}
   var crossings:[(x:Double,edge:Int,delta:Int)]=[]
   for id in active {
    let e=edges[id],a=positions[e.a],b=positions[e.b]
    if (a.y<mid && b.y>mid) || (b.y<mid && a.y>mid) {
     let x=a.x+(mid-a.y)*(b.x-a.x)/(b.y-a.y)
     crossings.append((x,id,b.y<a.y ? 1:-1))
    }
   }
   crossings.sort{$0.x==$1.x ? $0.edge<$1.edge:$0.x<$1.x}
   var winding=0,left:Int?
   for cross in crossings {
    let old=winding;winding += cross.delta
    if old<=0 && winding>0 {left=cross.edge}
    if old>0 && winding<=0,let l=left {
     let ll=point(l,level),ul=point(l,level+1),lr=point(cross.edge,level),ur=point(cross.edge,level+1)
     if columns==1 {
      let center=(points[ll]+points[lr]+points[ul]+points[ur])*0.25,id=points.count
      points.append(center)
      // Existing owned mesh density and center samples remain unchanged.
      appendTriangle(ll,lr,id);appendTriangle(lr,ur,id)
      appendTriangle(ur,ul,id);appendTriangle(ul,ll,id)
     } else {
      // Reference lighting needs horizontal samples, not one isolated center
      // across an entire thin strip. Shared row nodes carry identical UV,
      // optical and coherence-normal values into both neighboring bands.
      includeMaterialProfile(ll,lr,level);includeMaterialProfile(ul,ur,level+1)
      let firstFace=rowTriangles.count
      for column in 0..<columns {
       let lowerLeft=rowPoint(ll,lr,column),lowerRight=rowPoint(ll,lr,column+1)
       let upperLeft=rowPoint(ul,ur,column),upperRight=rowPoint(ul,ur,column+1)
       if conformHoleRows {
        rowNodes[level].insert(lowerLeft);rowNodes[level].insert(lowerRight)
        rowNodes[level+1].insert(upperLeft);rowNodes[level+1].insert(upperRight)
        rowTriangles.append((level,lowerLeft,lowerRight,upperRight,false))
        rowTriangles.append((level+1,upperLeft,upperRight,lowerLeft,true))
       } else {
        appendTriangle(lowerLeft,lowerRight,upperRight)
        appendTriangle(lowerLeft,upperRight,upperLeft)
       }
      }
      if conformHoleRows {
       rowBands.append(RowBand(level:level,ll:ll,lr:lr,ul:ul,ur:ur,
        firstFace:firstFace,faceCount:rowTriangles.count-firstFace))
      }
     }
     left=nil
    }
   }
  }}
  if conformHoleRows {
   // Refine horizontal edges only. Original diagonals/opposite vertices remain;
   // source-identified profile nodes share this chain without coordinate merges.
   var orderedRows=rowNodes.map {ids in
    ids.sorted {points[$0].x==points[$1].x ? $0<$1:points[$0].x<points[$1].x}
   }
   let originalProfileIDs=Set(profileCache.values)
   var profileIDs=originalProfileIDs
   var refinedIntervals=Set<RowPoint>(),profileMidpoints:[ProfileSpan:Int]=[:]
   func refineProfileRow(_ level:Int,_ left:Int,_ right:Int) {
    guard refinedIntervals.insert(RowPoint(left:left,right:right,column:level)).inserted else {return}
    let low=min(points[left].x,points[right].x),high=max(points[left].x,points[right].x)
    // One level of field sampling inside an existing profiled interval. This
    // immutable pre-refinement row is never fed back for recursive subdivision.
    let interior=orderedRows[level].filter {points[$0].x>low && points[$0].x<high}
    guard interior.count>1,interior.contains(where:originalProfileIDs.contains) else {return}
    for i in 0..<(interior.count-1) {
     let a=interior[i],b=interior[i+1],pa=points[a],pb=points[b]
     guard pa.x.isFinite,pb.x.isFinite,pa.x != pb.x else {continue}
     let key=ProfileSpan(a:min(a,b),b:max(a,b),level:level),id:Int
     if let old=profileMidpoints[key] {id=old}
     else {
      id=points.count;points.append(Vector2(x:pa.x+(pb.x-pa.x)*0.5,y:levels[level]))
      profileMidpoints[key]=id
     }
     rowNodes[level].insert(id);profileIDs.insert(id)
    }
   }
   for band in rowBands {
    refineProfileRow(band.level,band.ll,band.lr)
    refineProfileRow(band.level+1,band.ul,band.ur)
   }
   orderedRows=rowNodes.map {ids in
    ids.sorted {points[$0].x==points[$1].x ? $0<$1:points[$0].x<points[$1].x}
   }
   func rowChain(_ level:Int,_ left:Int,_ right:Int)->[Int] {
    let a=points[left].x,b=points[right].x
    var middle=orderedRows[level].filter {points[$0].x>min(a,b) && points[$0].x<max(a,b)}
    if b<a {middle.reverse()}
    return [left]+middle+[right]
   }
   for band in rowBands {
    let lowerRow=rowChain(band.level,band.ll,band.lr)
    let upperRow=rowChain(band.level+1,band.ul,band.ur)
    if lowerRow.contains(where:profileIDs.contains) || upperRow.contains(where:profileIDs.contains) {
     // Connect corresponding profile lobes across the strip. Splitting each
     // old triangle toward its old low-valued tip isolates a bright ridge at
     // every row even though row-edge fields themselves are C0 continuous.
     let lx=points[band.ll].x,ux=points[band.ul].x
     let lowerSpan=points[band.lr].x-lx,upperSpan=points[band.ur].x-ux
     var li=0,ui=0
     while li+1<lowerRow.count || ui+1<upperRow.count {
      let advanceUpper:Bool
      if li+1==lowerRow.count {advanceUpper=true}
      else if ui+1==upperRow.count {advanceUpper=false}
      else {
       let lt=(points[lowerRow[li+1]].x-lx)/(lowerSpan==0 ? 1:lowerSpan)
       let ut=(points[upperRow[ui+1]].x-ux)/(upperSpan==0 ? 1:upperSpan)
       advanceUpper=ut<=lt
      }
      if advanceUpper {
       appendTriangle(lowerRow[li],upperRow[ui+1],upperRow[ui]);ui += 1
      } else {
       appendTriangle(lowerRow[li],lowerRow[li+1],upperRow[ui]);li += 1
      }
     }
    } else {
     // Preserve the already working two-column/C0 triangulation elsewhere.
     for index in band.firstFace..<(band.firstFace+band.faceCount) {
      let face=rowTriangles[index],whole=face.upper ? upperRow:lowerRow
      let a=points[face.left].x,b=points[face.right].x,low=min(a,b),high=max(a,b)
      let start=points[whole[0]].x,end=points[whole[whole.count-1]].x
      // The full interval already owns this row's ordered material nodes.
      // Reuse it without four new filtered/concatenated arrays per band.
      // Unusual/nonfinite subintervals retain the original rowChain route.
      let reusable=a.isFinite && b.isFinite && start.isFinite && end.isFinite &&
       low>=min(start,end) && high<=max(start,end) &&
       (a==b || (b<a)==(end<start))
      let chain=reusable ? whole:rowChain(face.level,face.left,face.right)
      var previous=face.left
      for vertex in chain where points[vertex].x>low && points[vertex].x<high {
       if face.upper {appendTriangle(face.tip,vertex,previous)}
       else {appendTriangle(previous,vertex,face.tip)}
       previous=vertex
      }
      if face.upper {appendTriangle(face.tip,face.right,previous)}
      else {appendTriangle(previous,face.right,face.tip)}
     }
    }
   }
  }
  return Mesh(triangles:triangles,interiorPoints:Array(points.dropFirst(positions.count)))
 }
}

#endif
