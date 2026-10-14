import Foundation
import Metal
import CryptoKit
import Darwin
func sha(_ d:Data)->String{SHA256.hash(data:d).map{String(format:"%02x",$0)}.joined()}
enum Failure:Error{case refused(String)}
func require(_ b:Bool,_ s:String)throws{if !b{throw Failure.refused(s)}}
let args=CommandLine.arguments
guard args.count==6 && args[1]=="--enable-current-chart-barycentric-v2-kernel" else{print("Default off: explicit version2 kernel opt-in required");exit(64)}
let dir=URL(fileURLWithPath:args[2]),shader=URL(fileURLWithPath:args[3]),output=URL(fileURLWithPath:args[4]);var rec:[String:Any]=["version":"current-chart-fixture-metal-barycentric/2","GPUExecuted":false,"AppValidated":false,"liveOwnerAuthority":false]
do{
 try require(!FileManager.default.fileExists(atPath:output.path),"refuse existing output");try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
 let bytes=try Data(contentsOf:dir.appendingPathComponent("job.json"));try require(sha(bytes)==args[5],"command-bound job manifest");let job=try JSONSerialization.jsonObject(with:bytes) as! [String:Any]
 try require(job["version"] as? String == "current-chart-fixture-metal-barycentric/2","version mismatch")
 var dataFiles:[String:Data]=[:];var active=0
 for (name,pin) in job["files"] as! [String:[String:Any]]{try require(!name.contains("/") && !name.contains(".."),"local buffer path");let d=try Data(contentsOf:dir.appendingPathComponent(name));try require(d.count==pin["bytes"] as? Int && sha(d)==pin["sha256"] as? String,"buffer hash/length");dataFiles[name]=d;active+=max(16,d.count)}
 try require(active<=16*1024*1024,"active16MiB fixture inputs")
 if let d=dataFiles["exactRows.bin"]{try require(d.count%80==0,"row stride");let w=d.withUnsafeBytes{Array($0.bindMemory(to:UInt32.self))};for k in stride(from:0,to:w.count,by:20){try require(w[k+16]<=7 && w[k+17...k+19].allSatisfy{$0==0} && w[k+12...k+15].contains{$0 != 0},"row metadata/denominator");for term in 0..<3{if w[k+term*4...k+term*4+3].allSatisfy({$0==0}){try require((w[k+16]&(1<<term))==0,"negative-zero integer coefficient")}}}}
 guard let device=MTLCreateSystemDefaultDevice(),let queue=device.makeCommandQueue() else{throw Failure.refused("Metal unavailable")}
 let opts=MTLCompileOptions();opts.fastMathEnabled=false;opts.languageVersion = .version3_1;if #available(macOS 15.0,*){opts.mathMode = .safe;opts.mathFloatingPointFunctions = .precise}
 let s=try Data(contentsOf:shader);rec["shaderSHA256"]=sha(s);rec["hostSHA256"]=sha(try Data(contentsOf:URL(fileURLWithPath:args[0])));rec["manifestSHA256"]=sha(bytes)
 let start=Date();let library=try device.makeLibrary(source:String(decoding:s,as:UTF8.self),options:opts);guard let fn=library.makeFunction(name:job["kernel"] as! String) else{throw Failure.refused("kernel absent")};let pipe=try device.makeComputePipelineState(function:fn)
 let count=job["count"] as! Int,stride=job["resultStride"] as! Int;try require(count>0 && count*stride<=128*1024*1024,"output bound")
 let out=device.makeBuffer(length:count*stride,options:.storageModeShared)!,c=queue.makeCommandBuffer()!,e=c.makeComputeCommandEncoder()!;e.setComputePipelineState(pipe);e.setBuffer(out,offset:0,index:1);var keep:[MTLBuffer]=[]
 for (key,name) in job["bindings"] as! [String:String]{let d=dataFiles[name]!,p=d.isEmpty ? Data(count:16):d;let b=p.withUnsafeBytes{device.makeBuffer(bytes:$0.baseAddress!,length:p.count,options:.storageModeShared)!};keep.append(b);e.setBuffer(b,offset:0,index:Int(key)!)}
 var n=UInt32(count);e.setBytes(&n,length:4,index:2)
 if let params=job["params"] as? [UInt32]{try require(params.count==4,"params size");params.withUnsafeBytes{e.setBytes($0.baseAddress!,length:16,index:15)}}
 e.dispatchThreads(MTLSize(width:count,height:1,depth:1),threadsPerThreadgroup:MTLSize(width:32,height:1,depth:1));e.endEncoding();c.commit();c.waitUntilCompleted();try require(c.status == .completed,"GPU command failure \(String(describing:c.error))")
 let result=Data(bytes:out.contents(),count:count*stride);try result.write(to:output.appendingPathComponent("results.bin"),options:.withoutOverwriting)
 rec.merge(["status":"CAPTURED_REQUIRES_PREDECLARED_ORACLE","GPUExecuted":true,"kernel":job["kernel"]!,"count":count,"resultStride":stride,"readbackBytes":result.count,"resultSHA256":sha(result),"activeFixtureInputBytes":active,"deviceAllocatedBytes":device.currentAllocatedSize,"GPUSeconds":c.gpuEndTime-c.gpuStartTime,"compileAndRunWallSeconds":Date().timeIntervalSince(start),"gpu":device.name,"registryID":String(device.registryID),"numericSettings":["mathMode":"safe","mathFunctions":"precise","fastMath":false,"contraction":"pragma off, explicit fma only","MSL":"3.1"]],uniquingKeysWith:{$1})
 try JSONSerialization.data(withJSONObject:rec,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("receipt.json"),options:.withoutOverwriting)
}catch{rec["status"]="REFUSED";rec["failure"]=String(describing:error);try? JSONSerialization.data(withJSONObject:rec,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("receipt.json"),options:.withoutOverwriting);fputs("\(error)\n",stderr);exit(1)}
