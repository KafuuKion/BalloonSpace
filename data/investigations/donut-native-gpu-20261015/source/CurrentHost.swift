import Foundation
import Metal
import simd
import CryptoKit
import Darwin
struct Vertex {var local:SIMD2<Float>;var canonical:SIMD2<Float>;var uv:SIMD2<Float>;var patch:UInt32;var primitive:UInt32;var ids:SIMD4<UInt32>}
struct Uniform {var scale:SIMD2<Float>;var offset:SIMD2<Float>}
enum Failure:Error {case refused(String)}
func require(_ b:Bool,_ s:String)throws {if !b {throw Failure.refused(s)}}
func hash(_ d:Data)->String {SHA256.hash(data:d).map{String(format:"%02x",$0)}.joined()}
func json(_ u:URL)throws->[String:Any] {try JSONSerialization.jsonObject(with:Data(contentsOf:u)) as! [String:Any]}
func write(_ o:Any,_ u:URL)throws {try JSONSerialization.data(withJSONObject:o,options:[.prettyPrinted,.sortedKeys]).write(to:u,options:.withoutOverwriting)}
func complete(_ c:MTLCommandBuffer)throws {c.commit();c.waitUntilCompleted();try require(c.status == .completed,"GPU command: \(String(describing:c.error))")}
let args=CommandLine.arguments
guard args.count==6 && args[1]=="--enable-current-chart-fixture-metal-v1" else {print("Default off: explicit --enable-current-chart-fixture-metal-v1 PREPARED SHADER NEW_OUTPUT EXPECTED_MANIFEST_SHA256");exit(64)}
let prepared=URL(fileURLWithPath:args[2]),shader=URL(fileURLWithPath:args[3]),output=URL(fileURLWithPath:args[4])
var receipt:[String:Any]=["schema":"current-chart-fixture-metal/1","AppValidated":false,"liveOwnerAuthority":false,"productionActivated":false,"status":"STARTED"]
let started=Date()
do {
 try require(!FileManager.default.fileExists(atPath:output.path),"refuse output overwrite")
 try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
 let free=(try FileManager.default.attributesOfFileSystem(forPath:output.path)[.systemFreeSize] as! NSNumber).uint64Value
 try require(free>5*1024*1024*1024+512*1024*1024,"forecast reserve")
 let manifest=try json(prepared.appendingPathComponent("manifest.json"));receipt["manifestSHA256"]=hash(try Data(contentsOf:prepared.appendingPathComponent("manifest.json")));try require(receipt["manifestSHA256"] as? String == args[5],"command-bound manifest identity");try require(manifest["sourceIdentity"] as? String == "f6edfb9ddf8c76a6910245776c3305987400364a7349777db287f45a163cb59d","source identity")
 try require(manifest["schema"] as? String == "current-chart-fixture-metal/1","transport schema")
 receipt["frame"]=manifest["frame"];receipt["fixtureSourceIdentity"]=manifest["sourceIdentity"]
 receipt["shaderSHA256"]=hash(try Data(contentsOf:shader));receipt["hostExecutableSHA256"]=hash(try Data(contentsOf:URL(fileURLWithPath:args[0])))
 try require(MemoryLayout<Vertex>.stride==48 && MemoryLayout<Uniform>.stride==16,"host ABI")
 guard let device=MTLCreateSystemDefaultDevice(),let queue=device.makeCommandQueue() else {throw Failure.refused("Metal unavailable")}
 receipt["gpu"]=["name":device.name,"registryID":String(device.registryID),"unifiedMemory":device.hasUnifiedMemory,"recommendedWorkingSetBytes":device.recommendedMaxWorkingSetSize]
 receipt["numericSettings"]=["fastMath":false,"MSL":"3.1","attachmentCount":5,"format":"rgba32Float","samples":1,"blend":false,"depth":false,"cull":"none","interpolation":"center_no_perspective","vertexFMA":true,"rawColorConversion":false,"normalPolicy":"not implemented; diagnostic sign/work attachment only"]
 let options=MTLCompileOptions();options.fastMathEnabled=false;options.languageVersion = .version3_1
 let library=try device.makeLibrary(source:String(contentsOf:shader,encoding:.utf8),options:options)
 let descriptor=MTLRenderPipelineDescriptor();descriptor.vertexFunction=library.makeFunction(name:"chartVertex");descriptor.fragmentFunction=library.makeFunction(name:"chartFragment")
 for i in 0..<5 {descriptor.colorAttachments[i].pixelFormat = .rgba32Float;descriptor.colorAttachments[i].isBlendingEnabled=false};descriptor.rasterSampleCount=1
 let pipeline=try device.makeRenderPipelineState(descriptor:descriptor)
 var blobs:[String:Data]=[:]
 for (name,pin) in manifest["files"] as! [String:[String:Any]] {
  try require(!name.contains("/") && !name.contains(".."),"buffer local path")
  let d=try Data(contentsOf:prepared.appendingPathComponent(name));try require(d.count==pin["bytes"] as? Int && hash(d)==pin["sha256"] as? String,"buffer pin: \(name)");blobs[name]=d
 }
 func words(_ n:String)throws->[UInt32] {guard let d=blobs[n] else {throw Failure.refused("missing buffer \(n)")};try require(d.count%4==0,"word alignment");return d.withUnsafeBytes{Array($0.bindMemory(to:UInt32.self))}}
 let vr=try words("vertices.bin"),fr=try words("fields.bin"),ex=try words("exactRows.bin"),hs=try words("headers.bin"),ps=try words("patches.bin"),pairs=try words("pairs.bin"),parents=try words("parents.bin"),bins=try words("bins.bin"),indices=try words("binIndices.bin")
 try require(vr.count%12==0 && vr.count/12==manifest["vertexCount"] as? Int && vr.count%36==0 && fr.count==1418*4 && ex.count%20==0 && hs.count%4==0 && ps.count%4==0 && pairs.count%4==0 && parents.count%4==0 && bins.count%2==0,"buffer dimensions")
 let rows=ex.count/20
 for row in 0..<rows {let k=row*20;try require(ex[k+16]<=7 && ex[k+17...k+19].allSatisfy{$0==0} && ex[k+12...k+15].contains{$0 != 0},"exact row metadata")}
 for n in ["fields.bin","filters.bin","values.bin"] {guard let d=blobs[n] else{throw Failure.refused("missing floats")};try require(d.withUnsafeBytes{$0.bindMemory(to:Float.self).allSatisfy{$0.isFinite}},"finite coefficients/fields");if n != "fields.bin" {try require(d.count==rows*32,"coefficient stride")}}
 for i in 0..<hs.count/4 {let k=i*4;try require(Int(hs[k])+3<=rows && Int(hs[k+1])+2<=rows && Int(hs[k+2])+18<=rows && Int(hs[k+3])*4<=pairs.count,"header ranges")}
 for i in 0..<ps.count/4 {let k=i*4,start=Int(ps[k]),count=Int(ps[k+1]),binBase=Int(ps[k+2]),atlas=Int(ps[k+3]);try require(count>0 && count<=50 && start+count<=hs.count/4 && binBase+64<=bins.count/2 && atlas<=269,"patch bounds")
  for j in 0..<count {let h=4*(start+j),base=Int(hs[h+3]);try require(base+atlas<=pairs.count/4,"pair range");for ai in 0..<atlas {let pair=4*(base+ai);try require(pairs[pair]==UInt32(start+j) && pairs[pair+1]<2593 && Int(pairs[pair+2])<parents.count/4 && Int(pairs[pair+3])+3<=rows,"pair association");let parent=4*Int(pairs[pair+2]);try require(parents[parent...parent+2].allSatisfy{$0<1418},"logical parent range")}}
  for bi in 0..<64 {let b=2*(binBase+bi),off=Int(bins[b]),count=Int(bins[b+1]);try require(count<=32 && off+count<=indices.count,"grid range");var previous:Int = -1;for j in 0..<count {let x=Int(indices[off+j]);try require(x>previous && x<atlas,"grid order");previous=x}}
 }
 for i in 0..<vr.count/12 {let k=12*i;let xy=vr[k...k+5].map{Float(bitPattern:$0)};try require(xy.allSatisfy{$0.isFinite},"finite vertex");try require(vr[k+8...k+10].allSatisfy{$0<1418},"logical triangle");if vr[k+6] != UInt32.max {try require(vr[k+6]<UInt32(ps.count/4) && abs(xy[2])<128 && abs(xy[3])<128,"vertex patch/domain")}else {try require(vr[k+11]<2593,"ordinary atlas")}}
 var buffers:[String:MTLBuffer]=[:];var allocated=0
 for (name,d) in blobs where name.hasSuffix(".bin") {let padded=d.isEmpty ? Data(count:16):d;guard let b=padded.withUnsafeBytes({device.makeBuffer(bytes:$0.baseAddress!,length:padded.count,options:.storageModeShared)}) else {throw Failure.refused("allocation")};buffers[name]=b;allocated+=padded.count}
 receipt["immutableBufferBytes"]=allocated
 let layout=try device.makeComputePipelineState(function:library.makeFunction(name:"layoutInfo")!)
 let lo=device.makeBuffer(length:28,options:.storageModeShared)!,lc=queue.makeCommandBuffer()!,le=lc.makeComputeCommandEncoder()!
 le.setComputePipelineState(layout);le.setBuffer(lo,offset:0,index:0);le.dispatchThreads(MTLSize(width:1,height:1,depth:1),threadsPerThreadgroup:MTLSize(width:1,height:1,depth:1));le.endEncoding();try complete(lc)
 let words=Array(UnsafeBufferPointer(start:lo.contents().bindMemory(to:UInt32.self,capacity:7),count:7));receipt["gpuLayout"]=words;try require(words==[48,16,80,16,80,32,32],"GPU ABI")
 let bindings=[(2,"fields.bin"),(3,"exactRows.bin"),(4,"filters.bin"),(5,"values.bin"),(6,"headers.bin"),(7,"patches.bin"),(8,"pairs.bin"),(9,"parents.bin"),(10,"bins.bin"),(11,"binIndices.bin")]
 // Immutable preparation validates every range/association before allocation. Host pins prohibit stale table substitution.
 let views=try JSONSerialization.jsonObject(with:Data(contentsOf:prepared.appendingPathComponent("views.json"))) as! [[String:Any]]
 try require(views.count==3,"three bounded views")
 var results:[[String:Any]]=[];var rawBytes=0
 for view in views {
  let name=view["name"] as! String,sz=view["size"] as! [Int];try require(sz==[512,512],"viewport envelope")
  let scale=view["scaleFloat"] as! [Double],offset=view["offsetClipFloat"] as! [Double];var uniform=Uniform(scale:SIMD2(Float(scale[0]),Float(scale[1])),offset:SIMD2(Float(offset[0]),Float(offset[1])))
  let td=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba32Float,width:512,height:512,mipmapped:false);td.storageMode = .shared;td.usage = [.renderTarget,.shaderRead]
  let textures=(0..<5).map{_ in device.makeTexture(descriptor:td)!};let pass=MTLRenderPassDescriptor()
  for i in 0..<5 {pass.colorAttachments[i].texture=textures[i];pass.colorAttachments[i].loadAction = .clear;pass.colorAttachments[i].storeAction = .store;pass.colorAttachments[i].clearColor=MTLClearColorMake(0,0,0,0)}
  let c=queue.makeCommandBuffer()!,e=c.makeRenderCommandEncoder(descriptor:pass)!;e.setRenderPipelineState(pipeline);e.setCullMode(.none);e.setViewport(MTLViewport(originX:0,originY:0,width:512,height:512,znear:0,zfar:1));e.setVertexBuffer(buffers["vertices.bin"],offset:0,index:0);e.setVertexBytes(&uniform,length:16,index:1)
  for (i,n) in bindings {e.setFragmentBuffer(buffers[n],offset:0,index:i)}
  e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:manifest["vertexCount"] as! Int);e.endEncoding();try complete(c)
  var attachments:[Data]=[]
  for i in 0..<5 {var d=Data(count:512*512*16);d.withUnsafeMutableBytes{textures[i].getBytes($0.baseAddress!,bytesPerRow:512*16,from:MTLRegionMake2D(0,0,512,512),mipmapLevel:0)};try d.write(to:output.appendingPathComponent("\(name)-\(i).rgba32f"),options:.withoutOverwriting);attachments.append(d);rawBytes+=d.count}
  let status=attachments[3].withUnsafeBytes{Array($0.bindMemory(to:Float.self))};let covered=(0..<512*512).filter{status[4*$0]>0};let errors=covered.filter{status[4*$0+1] != 0};var nonfinite=0
  for d in attachments {nonfinite+=d.withUnsafeBytes{$0.bindMemory(to:Float.self).filter{!$0.isFinite}.count}}
  var witnesses:[[String:Any]]=[]
  for i in errors.prefix(12) {witnesses.append(["pixel":[i%512,i/512],"error":status[4*i+1]])}
  let result:[String:Any]=["view":view,"coveredSamples":covered.count,"refusedSamples":errors.count,"nonfiniteValues":nonfinite,"witnesses":witnesses,"GPUSeconds":c.gpuEndTime-c.gpuStartTime];results.append(result);receipt["views"]=results;receipt["rawReadbackBytes"]=rawBytes
  try require(errors.isEmpty && nonfinite==0,"numeric refusal; stop phase, preserve raw outputs")
 }
 if let q=buffers["probes.bin"],let countValue=manifest["probeCount"] as? Int,countValue>0 {
  try require(q.length==countValue*16,"probe stride");let qw=q.contents().bindMemory(to:UInt32.self,capacity:countValue*4)
  for i in 0..<countValue {try require(Float(bitPattern:qw[4*i]).isFinite && Float(bitPattern:qw[4*i+1]).isFinite && abs(Float(bitPattern:qw[4*i]))<128 && abs(Float(bitPattern:qw[4*i+1]))<128 && qw[4*i+2]<UInt32(ps.count/4) && qw[4*i+3]==0,"probe domain/patch")}
  let cp=try device.makeComputePipelineState(function:library.makeFunction(name:"chartProbes")!),out=device.makeBuffer(length:countValue*80,options:.storageModeShared)!,c=queue.makeCommandBuffer()!,e=c.makeComputeCommandEncoder()!;var count=UInt32(countValue)
  e.setComputePipelineState(cp);e.setBuffer(q,offset:0,index:0);e.setBuffer(out,offset:0,index:1);for (i,n) in bindings {e.setBuffer(buffers[n],offset:0,index:i)};e.setBytes(&count,length:4,index:12);e.dispatchThreads(MTLSize(width:countValue,height:1,depth:1),threadsPerThreadgroup:MTLSize(width:32,height:1,depth:1));e.endEncoding();try complete(c)
  let d=Data(bytes:out.contents(),count:countValue*80);try d.write(to:output.appendingPathComponent("probes-results.bin"),options:.withoutOverwriting);rawBytes+=d.count;let f=d.withUnsafeBytes{Array($0.bindMemory(to:Float.self))};let errors=(0..<countValue).filter{f[20*$0+13] != 0};receipt["probes"]=["count":countValue,"refusals":errors.count,"witnessIndices":Array(errors.prefix(12)),"GPUSeconds":c.gpuEndTime-c.gpuStartTime];receipt["rawReadbackBytes"]=rawBytes;try require(errors.isEmpty && f.allSatisfy{$0.isFinite},"accepted probe numerical refusal")
 }
 receipt["status"]="RASTER_CAPTURED_REQUIRES_ORACLE";receipt["wallSeconds"]=Date().timeIntervalSince(started);try write(receipt,output.appendingPathComponent("GPU-RECEIPT.json"))
 print("Captured three raw views; oracle validation pending")
} catch {receipt["status"]="REFUSED";receipt["failure"]=String(describing:error);receipt["wallSeconds"]=Date().timeIntervalSince(started);try? write(receipt,output.appendingPathComponent("GPU-RECEIPT.json"));fputs("\(error)\n",stderr);exit(1)}
