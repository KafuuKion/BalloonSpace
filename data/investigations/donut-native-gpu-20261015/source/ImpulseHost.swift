import Foundation
import Metal
import CryptoKit
import Darwin
func sha(_ d:Data)->String{SHA256.hash(data:d).map{String(format:"%02x",$0)}.joined()}
func load(_ p:String)throws->[String:Any]{try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:p))) as! [String:Any]}
enum E:Error{case refused(String)}
func require(_ b:Bool,_ s:String)throws{if !b{throw E.refused(s)}}
let a=CommandLine.arguments
guard a.count==5 && a[1]=="--enable-omitted-impulse-v1" else {print("Default off");exit(64)}
let root=a[2],frame=a[3],output=a[4]
do {
 let fm=FileManager.default;try require(!fm.fileExists(atPath:output),"existing output");try fm.createDirectory(atPath:output,withIntermediateDirectories:true)
 let prep=root+"/prepared/current-v1-final/frame-"+frame,imp=root+"/prepared/impulses/frame-"+frame
 let m=try load(prep+"/manifest.json"),im=try load(imp+"/manifest.json")
 let queries=try Data(contentsOf:URL(fileURLWithPath:imp+"/impulses.bin"));try require(queries.count%16==0,"queries stride");let count=queries.count/16
 let q=queries.withUnsafeBytes{Array($0.bindMemory(to:UInt32.self))};for i in 0..<count{try require(Float(bitPattern:q[i*4]).isFinite && Float(bitPattern:q[i*4+1]).isFinite && abs(Float(bitPattern:q[i*4]))<128 && abs(Float(bitPattern:q[i*4+1]))<128 && q[i*4+2]<UInt32(m["patchCount"] as! Int) && q[i*4+3]<1418,"query domain")}
 var rec:[String:Any]=["schema":"current-chart-omitted-impulse/1","frame":frame,"count":count,"manifest":im,"querySHA256":sha(queries),"liveOwnerAuthority":false]
 if count>0{
 guard let d=MTLCreateSystemDefaultDevice(),let queue=d.makeCommandQueue() else{throw E.refused("Metal unavailable")}
 let options=MTLCompileOptions();options.fastMathEnabled=false;options.languageVersion = .version3_1
 let shader=try Data(contentsOf:URL(fileURLWithPath:root+"/source/ImpulseConsumer.metal"));rec["shaderSHA256"]=sha(shader)
 let lib=try d.makeLibrary(source:String(decoding:shader,as:UTF8.self),options:options),pipe=try d.makeComputePipelineState(function:lib.makeFunction(name:"chartProbes")!)
 let qb=queries.withUnsafeBytes{d.makeBuffer(bytes:$0.baseAddress!,length:queries.count,options:.storageModeShared)!},out=d.makeBuffer(length:count*80,options:.storageModeShared)!
 let c=queue.makeCommandBuffer()!,e=c.makeComputeCommandEncoder()!;e.setComputePipelineState(pipe);e.setBuffer(qb,offset:0,index:0);e.setBuffer(out,offset:0,index:1)
 let bindings=[(2,"fields.bin"),(3,"exactRows.bin"),(4,"filters.bin"),(5,"values.bin"),(6,"headers.bin"),(7,"patches.bin"),(8,"pairs.bin"),(9,"parents.bin"),(10,"bins.bin"),(11,"binIndices.bin")];var retained:[MTLBuffer]=[]
 for(i,n) in bindings{let data=try Data(contentsOf:URL(fileURLWithPath:prep+"/"+n));let pin=(m["files"] as! [String:[String:Any]])[n]!;try require(sha(data)==pin["sha256"] as? String && data.count==pin["bytes"] as? Int,"buffer pin");let b=data.withUnsafeBytes{d.makeBuffer(bytes:$0.baseAddress!,length:data.count,options:.storageModeShared)!};retained.append(b);e.setBuffer(b,offset:0,index:i)}
 var ct=UInt32(count);e.setBytes(&ct,length:4,index:12);e.dispatchThreads(MTLSize(width:count,height:1,depth:1),threadsPerThreadgroup:MTLSize(width:32,height:1,depth:1));e.endEncoding();c.commit();c.waitUntilCompleted();try require(c.status == .completed,"GPU command")
 let data=Data(bytes:out.contents(),count:count*80);try data.write(to:URL(fileURLWithPath:output+"/impulse-results.bin"),options:.withoutOverwriting);let f=data.withUnsafeBytes{Array($0.bindMemory(to:Float.self))};let errors=(0..<count).filter{f[20*$0+13] != 0};rec["refusals"]=errors.count;rec["nonfinite"]=f.filter{!$0.isFinite}.count;rec["GPUSeconds"]=c.gpuEndTime-c.gpuStartTime;rec["resultSHA256"]=sha(data);rec["status"]=errors.isEmpty ? "CAPTURED_REQUIRES_ORACLE":"REFUSED"
 }
 try JSONSerialization.data(withJSONObject:rec,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:output+"/receipt.json"),options:.withoutOverwriting)
} catch {fputs("\(error)\n",stderr);exit(1)}
