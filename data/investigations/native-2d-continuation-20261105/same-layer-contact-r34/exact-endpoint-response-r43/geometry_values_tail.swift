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
