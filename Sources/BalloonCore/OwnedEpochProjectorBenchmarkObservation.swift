#if BALLOON_OWNED_EPOCH_PROJECTOR_CONSTRUCTION
import Foundation
import CryptoKit
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Diagnostic only. Disabled by default; no closure supplied by a client, owner
/// invocation, physics mutation, thrown observer error, or reset of a work ledger.
enum OwnedEpochProjectorBenchmarkObservation {
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
    struct EarlyProbe:Codable {
        let schema:String,order:String
        let originalHistoryCount:Int,lateHistoryCount:Int,constructionHistoryCount:Int
        let passBefore:Int,passAfter:Int,motionBefore:Int,motionAfter:Int,constructorPass:Int,metadataVisits:Int
        let originalHistorySHA256:String,lateHistorySHA256:String,constructionHistorySHA256:String,epochSHA256:String
        let initialSeedCount:Int,initialSeedSHA256:String,retainedPrimarySHA256:String
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
        var originalSeedCount:Int?=nil,lateSeedCount:Int?=nil
#endif
        var finalSeedCount:Int?=nil,finalSeedSHA256:String?=nil,finalPrimarySHA256:String?=nil
    }
#endif
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION
    struct SafePrefixSelection:Codable {
        let alphaBits:String,vertexCount:Int,sweep:Int,checkpointPassed:Bool
        let metricBits:String?,maximumDisplacementBits:String?
        let meaning:String
    }
#endif
    struct Record:Codable {
        let success:Bool,inputSHA256:String,buildLabel:String,binding:[String:String]
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION
        var safePrefixSelection:SafePrefixSelection?=nil
#endif
        let cpuSeconds:Double?,wallSeconds:Double?,selectedCheckpoint:Int?
        let diagnosticFailure:String?,failureReason:String?,ordinal:Int
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
        var earlyProbeConfiguration:String?=nil,earlyProbeSHA256:String?=nil
        var earlyProbe:EarlyProbe?=nil
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
        var preparationConfiguration:String?=nil,preparationMode:String?=nil,sampledGuidanceExecution:String?=nil
#endif
        let counters:[String:Int],stageCPU:[String:Double],stageWall:[String:Double]
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
        var sampledGuidanceConfiguration:String?=nil,guidanceInputSHA256:String?=nil
        var sampledGuidanceSummary:[String:Int]?=nil
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
        var scalarSeparatorConfiguration:String?=nil
#endif
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
        var cacheConfiguration:String?=nil,configurationSHA256:String?=nil
#endif
    }
    struct Stamp {let cpu:Double?,wall:Double}
    private static let lock=NSLock()
    private static var requested=false,thread:ObjectIdentifier?,records=[Record](),ordinal=0,active=0,overflow=false
    private static var lastFrame="",frameEntries=0
    static var enabled:Bool {
        get {lock.lock();defer{lock.unlock()};return requested}
        set {
            lock.lock();defer{lock.unlock()}
            let current=ObjectIdentifier(Thread.current)
            if let thread,thread != current {overflow=true;return}
            if active != 0 {overflow=true;return}
            thread=current;requested=newValue
        }
    }
    static var didOverflow:Bool {lock.lock();defer{lock.unlock()};return overflow}
    static func drain()->[Record] {
        lock.lock();defer{lock.unlock()}
        guard thread==ObjectIdentifier(Thread.current),active==0 else {overflow=true;return []}
        let result=records;records=[];return result
    }
    static func stamp()->Stamp {
        var t=timespec()
        let ok=clock_gettime(CLOCK_PROCESS_CPUTIME_ID,&t)==0
        let cpu=ok ? Double(t.tv_sec)+Double(t.tv_nsec)*1e-9:nil
        return Stamp(cpu:cpu,wall:ProcessInfo.processInfo.systemUptime)
    }
    static func begin()->Ticket? {
        lock.lock();defer{lock.unlock()}
        guard requested else {return nil}
        guard thread==ObjectIdentifier(Thread.current),active==0,records.count<8,ordinal<Int.max else {overflow=true;return nil}
        ordinal+=1;active+=1
        return Ticket(ordinal:ordinal,start:stamp())
    }
    final class Ticket {
        private let ordinal:Int,start:Stamp
        private var binding=[String:String]()
        private var digest="",diagnostic:String?,success=false,selected:Int?,failure:String?,finished=false,publish=true
        private var stageCPU=[String:Double](),stageWall=[String:Double](),open=[String:Stamp]()
        private var counters=[String:Int]()
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION
        private var safePrefixSelection:SafePrefixSelection?
        func recordSafePrefix(alpha:Double,vertexCount:Int,checkpoint:OwnedEpochProjector.Checkpoint) {
            guard !finished,safePrefixSelection==nil,alpha.isFinite,alpha>0,alpha<1,
                  (3...256).contains(vertexCount),checkpoint.sweep==32,
                  checkpoint.metric.map({$0.isFinite && $0>=0}) ?? true,
                  checkpoint.maximumDisplacement.map({$0.isFinite && $0>=0}) ?? true else {
                diagnostic="safe_prefix_observation_shape";return
            }
            // Existing attempt input digest/binding carries provenance. This is
            // value evidence only and never modifies a physics or owner outcome.
            safePrefixSelection=SafePrefixSelection(alphaBits:String(alpha.bitPattern,radix:16),
                vertexCount:vertexCount,sweep:checkpoint.sweep,checkpointPassed:checkpoint.passed,
                metricBits:checkpoint.metric.map{String($0.bitPattern,radix:16)},
                maximumDisplacementBits:checkpoint.maximumDisplacement.map{String($0.bitPattern,radix:16)},
                meaning:"constructor checkpoint value only; outer fraction and owner result separate")
        }
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_ADMISSION_OBSERVATION
        private var admissionDiagnosticVisits=0
        func recordAdmissionVisits(_ visits:Int) {admissionDiagnosticVisits=visits}
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
        private let earlyProbeConfiguration="epoch-projector-early-probe/2;order=before_constructor;originalSeeds=8;late=1;history=128;unionSeeds=9;metadata=16384;sharedHistory=1"
        private let directConfiguration="epoch-projector-sparse-direct/1;genuineEarly=1;support=N256;components=diagnostic;originalSeeds=8;late=1;unionSeeds=9;history=128;passes=27;sampled=notExecuted;ordinary=258850944"
        private var isDirectPreparation=false,directOriginalSeeds=0,directLateSeeds=0
        func bindDirectSeedProvenance(originalCount:Int,lateCount:Int) {
            guard !isDirectPreparation,(1...8).contains(originalCount),(0...1).contains(lateCount) else {
                diagnostic="direct_seed_provenance_shape";return
            }
            isDirectPreparation=true;directOriginalSeeds=originalCount;directLateSeeds=lateCount
        }
#else
        private let earlyProbeConfiguration="epoch-projector-early-probe/1;order=before_constructor;late=1;history=128;seeds=8;metadata=16384;sharedHistory=1"
#endif
        private var earlyProbe:EarlyProbe?,earlyProbeDigest=""
        private func earlyWords(_ values:[UInt64])->String {
            var data=Data();data.reserveCapacity(values.count*8)
            for word in values {var x=word.littleEndian;withUnsafeBytes(of:&x){data.append(contentsOf:$0)}}
            return SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
        }
        private func refreshEarlyProbeDigest() {
            guard let earlyProbe else {return}
            let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
            guard let data=try? encoder.encode(earlyProbe),data.count<=2048 else {diagnostic="early_probe_metadata_capacity";return}
            earlyProbeDigest=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
        }
        func bindEarlyProbe(original:[SoftBalloon.RestorationPair],late:[SoftBalloon.RestorationPair],
            combined:[SoftBalloon.RestorationPair],epoch:[Vector2],seeds:[(Int,Int)],primary:Set<Int>,
            passBefore:Int,passAfter:Int,motionBefore:Int,motionAfter:Int,constructorPass:Int) {
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            guard earlyProbe==nil,original.count<=128,late.count<=1,combined.count==original.count+late.count,
                  combined.count<=128,epoch.count<=256,seeds.count<=9,
                  isDirectPreparation,seeds.count<=directOriginalSeeds+directLateSeeds,primary.count<=256,
                  passBefore>=0,passBefore<=9,passAfter==passBefore+1,constructorPass==passAfter+1,
                  motionBefore>=0,motionAfter>=motionBefore,motionAfter-motionBefore<=3 else {
                diagnostic="early_probe_metadata_shape";return
            }
#else
            guard earlyProbe==nil,original.count<=128,late.count<=1,combined.count==original.count+late.count,
                  combined.count<=128,epoch.count<=256,seeds.count<=8,primary.count<=256,
                  passBefore>=0,passBefore<=9,passAfter==passBefore+1,constructorPass==passAfter+1,
                  motionBefore>=0,motionAfter>=motionBefore,motionAfter-motionBefore<=3 else {
                diagnostic="early_probe_metadata_shape";return
            }
#endif
            func rows(_ values:[SoftBalloon.RestorationPair])->String {
                earlyWords(values.flatMap{[UInt64($0.i),UInt64($0.j),UInt64($0.edge),UInt64($0.a),UInt64($0.b),$0.sign.bitPattern]})
            }
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            earlyProbe = .init(schema:"owned-epoch-projector-early-probe/2",order:"before_constructor",
                originalHistoryCount:original.count,lateHistoryCount:late.count,constructionHistoryCount:combined.count,
                passBefore:passBefore,passAfter:passAfter,motionBefore:motionBefore,motionAfter:motionAfter,
                constructorPass:constructorPass,metadataVisits:16384,originalHistorySHA256:rows(original),
                lateHistorySHA256:rows(late),constructionHistorySHA256:rows(combined),
                epochSHA256:earlyWords(epoch.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}),initialSeedCount:seeds.count,
                initialSeedSHA256:earlyWords(seeds.flatMap{[UInt64($0.0),UInt64($0.1)]}),
                retainedPrimarySHA256:earlyWords((0..<256).filter{primary.contains($0)}.map{UInt64($0)}))
            earlyProbe?.originalSeedCount=directOriginalSeeds;earlyProbe?.lateSeedCount=directLateSeeds
#else
            earlyProbe = .init(schema:"owned-epoch-projector-early-probe/1",order:"before_constructor",
                originalHistoryCount:original.count,lateHistoryCount:late.count,constructionHistoryCount:combined.count,
                passBefore:passBefore,passAfter:passAfter,motionBefore:motionBefore,motionAfter:motionAfter,
                constructorPass:constructorPass,metadataVisits:16384,originalHistorySHA256:rows(original),
                lateHistorySHA256:rows(late),constructionHistorySHA256:rows(combined),
                epochSHA256:earlyWords(epoch.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}),initialSeedCount:seeds.count,
                initialSeedSHA256:earlyWords(seeds.flatMap{[UInt64($0.0),UInt64($0.1)]}),
                retainedPrimarySHA256:earlyWords((0..<256).filter{primary.contains($0)}.map{UInt64($0)}))
#endif
            refreshEarlyProbeDigest()
        }
        func completeEarlyProbe(seeds:[(Int,Int)],primary:Set<Int>) {
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            guard earlyProbe != nil,earlyProbe?.finalSeedCount==nil,seeds.count<=9,seeds.count<=directOriginalSeeds+directLateSeeds,primary.count<=256 else {
                diagnostic="early_probe_final_metadata_shape";return
            }
#else
            guard earlyProbe != nil,earlyProbe?.finalSeedCount==nil,seeds.count<=8,primary.count<=256 else {
                diagnostic="early_probe_final_metadata_shape";return
            }
#endif
            earlyProbe?.finalSeedCount=seeds.count
            earlyProbe?.finalSeedSHA256=earlyWords(seeds.flatMap{[UInt64($0.0),UInt64($0.1)]})
            earlyProbe?.finalPrimarySHA256=earlyWords((0..<256).filter{primary.contains($0)}.map{UInt64($0)})
            refreshEarlyProbeDigest()
        }
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
        private let guidanceConfiguration="epoch-projector-sampled-guidance/1;samples=16;seeds=8;support=24;components=2;preliminaryStorage=4096;resourcePairs=2097;copies=147456"
        private var guidanceInputDigest="",guidanceResultWords=[UInt64](),guidanceSummary=[String:Int]()
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
        private let scalarConfiguration="epoch-projector-scalar-separator/2;setup=128;attempt=96;attemptsPerPair=64;administrativeBase=256;administrativePerAttempt=24;administrativeLimit=6291712;typedNotEvaluated=1"
#endif
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
        private var cacheConfiguration="epoch-projector-cache/1;unreconciled",configurationDigest=""
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
        private var diagnosticRawAlias=false
        var diagnosticIdentity:OwnedEpochProjectorDiagnosticObservation.Identity {
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
            .init(digest:digest,binding:binding,rawTargetAliasesAnchor:diagnosticRawAlias,ordinal:ordinal,
                earlyProbe:earlyProbe,earlyProbeSHA256:earlyProbeDigest.isEmpty ? nil:earlyProbeDigest)
#else
            .init(digest:digest,binding:binding,rawTargetAliasesAnchor:diagnosticRawAlias,ordinal:ordinal)
#endif
        }
#endif
        fileprivate init(ordinal:Int,start:Stamp) {self.ordinal=ordinal;self.start=start}
        func bindLive(_ values:[String:String]) {
            guard binding.isEmpty,values.count<=8,!values.contains(where:{$0.key.utf8.count>64 || $0.value.utf8.count>4096}) else {
                diagnostic="binding_metadata_limit";return
            }
            binding=values
            guard let incarnation=values["incarnation"],let frame=values["frame"] else {diagnostic="binding_frame_missing";return}
            let key=incarnation+"/"+frame
            OwnedEpochProjectorBenchmarkObservation.lock.lock();defer{OwnedEpochProjectorBenchmarkObservation.lock.unlock()}
            if OwnedEpochProjectorBenchmarkObservation.lastFrame != key {
                OwnedEpochProjectorBenchmarkObservation.lastFrame=key;OwnedEpochProjectorBenchmarkObservation.frameEntries=0
            }
            guard OwnedEpochProjectorBenchmarkObservation.frameEntries<8 else {
                OwnedEpochProjectorBenchmarkObservation.overflow=true;diagnostic="frame_record_capacity";publish=false;return
            }
            OwnedEpochProjectorBenchmarkObservation.frameEntries+=1
        }
        func beginStage(_ name:String) {
            guard !finished,open.count+stageWall.count<16,name.utf8.count<=32,open[name]==nil,stageWall[name]==nil else {
                diagnostic="stage_shape";return
            }
            open[name]=OwnedEpochProjectorBenchmarkObservation.stamp()
        }
        func endStage(_ name:String) {
            guard let begin=open.removeValue(forKey:name) else {diagnostic="stage_missing";return}
            duration(name,begin,OwnedEpochProjectorBenchmarkObservation.stamp())
        }
        private func duration(_ name:String,_ a:Stamp,_ b:Stamp) {
            let wall=b.wall-a.wall
            guard wall.isFinite,wall>=0,let x=a.cpu,let y=b.cpu,y>=x,(y-x).isFinite else {diagnostic="invalid_clock";return}
            stageWall[name]=wall;stageCPU[name]=y-x
        }
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
        // Pre-cap input identity remains meaningful if guidance refuses before
        // final Input exists. No final digest or complete engine pose is invented.
        func bindGuidance(_ x:OwnedEpochProjector.GuidanceInput,rawTarget:[Vector2],masses:[Double],initialSupport:[Int],
            originalPrimary:[Int],seeds:[(Int,Int)],rest:[Double],lambdaMax:Double,context:OwnedEpochProjector.GuidanceContext) {
            guard !finished,guidanceInputDigest.isEmpty else {diagnostic="guidance_binding_order";return}
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            let pointWords=5+2*(x.epoch.count+x.entry.count+x.anchor.count+rawTarget.count+x.target.count)
            let listWords=6+x.next.count+x.previous.count+initialSupport.count+originalPrimary.count+masses.count+rest.count
            let totalWords=1+pointWords+listWords+2+1+2*seeds.count+1+7*x.history.count+10+1
            guard totalWords<=8192 else {diagnostic="guidance_serialization_limit";return}
#endif
            var data=Data();data.reserveCapacity(65536);var bad=false
            func word(_ v:UInt64) {
                guard !bad,data.count<=65536-8 else {bad=true;return}
                var little=v.littleEndian;withUnsafeBytes(of:&little){data.append(contentsOf:$0)}
            }
            func count(_ v:Int) {if v<0 {bad=true}else{word(UInt64(v))}}
            func points(_ values:[Vector2]) {count(values.count);for p in values {word(p.x.bitPattern);word(p.y.bitPattern)}}
            func ints(_ values:[Int]) {count(values.count);for v in values {count(v)}}
            func doubles(_ values:[Double]) {count(values.count);for v in values {word(v.bitPattern)}}
            word(1);points(x.epoch);points(x.entry);points(x.anchor);points(rawTarget);points(x.target)
            ints(x.next);ints(x.previous);ints(initialSupport);ints(originalPrimary);doubles(masses);doubles(rest)
            word(lambdaMax.bitPattern);word(x.correctionLimit.bitPattern)
            count(seeds.count);for (i,j) in seeds {count(i);count(j)}
            count(x.history.count);for h in x.history {ints([h.i,h.j,h.edge,h.a,h.b]);word(h.sign.bitPattern)}
            ints([context.originalSeedCount,context.historyPasses,context.haloCoreCount,16,8,24,2,4096,2097])
            word(PreparedApprovedHoleGeometry.lengthTolerance.bitPattern)
            guard !bad else {diagnostic="guidance_serialization_limit";return}
            guidanceInputDigest=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
        }
        func bindGuidanceResult(initialSupport:[Int],originalSeeds:[(Int,Int)],newSeeds:[(Int,Int)],support:[Int]) {
            guard !finished,guidanceResultWords.isEmpty,initialSupport.count<=24,support.count<=24,
                  originalSeeds.count<=8,newSeeds.count<=8 else {diagnostic="guidance_result_shape";return}
            var words=[UInt64]();words.reserveCapacity(128)
            func ints(_ values:[Int]) {
                words.append(UInt64(values.count));for v in values {if v<0 {diagnostic="guidance_result_index";return};words.append(UInt64(v))}
            }
            ints(initialSupport);ints(originalSeeds.flatMap{[$0.0,$0.1]});ints(newSeeds.flatMap{[$0.0,$0.1]});ints(support)
            guard words.count<=128 else {diagnostic="guidance_result_capacity";return};guidanceResultWords=words
        }
#endif
        func bind(_ input:OwnedEpochProjector.Input,rawTarget:[Vector2],originalPrimary:[Int],primary:[Int],rest:[Double],lambdaMax:Double,
            seeds:[(Int,Int)],terminalIDs:[Int],domainCycles:[[Int]],domainRoles:[Int],domainCycleCounts:[Int],bindingIDs:[Int],
            regionNumbers:[Double],minimumRing:Int,identities:[String:String]) {
            guard digest.isEmpty,!finished else {diagnostic="duplicate_input_binding";return}
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
            if OwnedEpochProjectorDiagnosticObservation.awaitingFirstRefusal {
                diagnosticRawAlias=rawTarget.count==input.anchor.count && rawTarget.indices.allSatisfy {i in
                    rawTarget[i].x.bitPattern==input.anchor[i].x.bitPattern && rawTarget[i].y.bitPattern==input.anchor[i].y.bitPattern
                }
            }
#endif
            // Bounded raw bytes are destroyed after hashing. No full input is retained/exported.
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            let names=["policy","material","physicalReference","assetSource","referenceVersion","demandVersion","terminalReference","buildLabel"]
            let nameBytes=names.reduce(0){$0+$1.utf8.count+(identities[$1] ?? "").utf8.count}
            guard names.allSatisfy({(identities[$0] ?? "").utf8.count<=4096}),input.epoch.count<=256,
                  input.support.count<=256,input.support.allSatisfy({(0..<input.epoch.count).contains($0)}) else {
                diagnostic="input_serialization_shape";return
            }
            let pointWords=5+2*(input.epoch.count+input.entry.count+input.anchor.count+rawTarget.count+input.target.count)
            let firstLists=6+input.masses.count+input.next.count+input.previous.count+input.support.count+originalPrimary.count+primary.count
            let laterLists=2+rest.count+regionNumbers.count
            let domainWords=5+terminalIDs.count+bindingIDs.count+domainCycleCounts.count+domainRoles.count+domainCycles.count+domainCycles.reduce(0){$0+$1.count}
            let bodyWords=1+pointWords+firstLists+1+input.masses.count+laterLists+3+8*input.caps.count+1+7*input.history.count+1+2*seeds.count+domainWords+4+12+16
            let modeWords=isDirectPreparation ? 4:3+guidanceResultWords.count
            let modeBytes=isDirectPreparation ? directConfiguration.utf8.count+earlyProbeDigest.utf8.count:guidanceConfiguration.utf8.count+guidanceInputDigest.utf8.count
            let totalBytes=8*(bodyWords+modeWords)+modeBytes+nameBytes
            guard totalBytes<=65536 else {diagnostic="input_serialization_limit";return}
            var supportWords:(UInt64,UInt64,UInt64,UInt64)=(0,0,0,0)
            for id in input.support {
                let bit=UInt64(1)<<UInt64(id & 63)
                switch id>>6 {case 0:supportWords.0 |= bit;case 1:supportWords.1 |= bit;case 2:supportWords.2 |= bit;default:supportWords.3 |= bit}
            }
            func supported(_ id:Int)->Bool {
                let bit=UInt64(1)<<UInt64(id & 63)
                switch id>>6 {case 0:return supportWords.0 & bit != 0;case 1:return supportWords.1 & bit != 0
                case 2:return supportWords.2 & bit != 0;default:return supportWords.3 & bit != 0}
            }
#endif
            var data=Data();data.reserveCapacity(65536);var invalid=false
            func word(_ value:UInt64) {
                guard !invalid,data.count<=65536-8 else {invalid=true;return}
                var little=value.littleEndian
                withUnsafeBytes(of:&little) {data.append(contentsOf:$0)}
            }
            func count(_ n:Int) {if n<0 {invalid=true}else{word(UInt64(n))}}
            func ints(_ xs:[Int]) {count(xs.count);for x in xs {count(x)}}
            func doubles(_ xs:[Double]) {count(xs.count);for x in xs {word(x.bitPattern)}}
            func points(_ xs:[Vector2]) {count(xs.count);for p in xs {word(p.x.bitPattern);word(p.y.bitPattern)}}
            func string(_ value:String) {
                guard value.utf8.count<=4096 else {invalid=true;return};count(value.utf8.count)
                guard !invalid,value.utf8.count<=65536-data.count else {invalid=true;return}
                data.append(contentsOf:value.utf8)
            }
            word(1);points(input.epoch);points(input.entry);points(input.anchor);points(rawTarget);points(input.target)
            doubles(input.masses);ints(input.next);ints(input.previous);ints(input.support);ints(originalPrimary);ints(primary)
            // Repair weights derive exactly from support and actual masses; serialize their actual bits too.
            count(input.masses.count)
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            for i in input.masses.indices {word((supported(i) ? 1/input.masses[i]:0).bitPattern)}
#else
            for i in input.masses.indices {word((input.support.contains(i) ? 1/input.masses[i]:0).bitPattern)}
#endif
            doubles(rest);doubles(regionNumbers);count(minimumRing);word(lambdaMax.bitPattern);count(input.caps.count)
            for c in input.caps {
                count(c.edge);count(c.successor);word(c.isPrimary ? 1:0)
                for x in [c.sourceCap,c.entryLength,c.anchorLength,c.candidateLength,c.bound] {word(x.bitPattern)}
            }
            count(input.history.count)
            for h in input.history {ints([h.i,h.j,h.edge,h.a,h.b]);word(h.sign.bitPattern)}
            count(seeds.count);for (i,j) in seeds {count(i);count(j)}
            ints(terminalIDs);ints(bindingIDs);ints(domainCycleCounts);ints(domainRoles);count(domainCycles.count);for cycle in domainCycles {ints(cycle)}
            word(input.correctionLimit.bitPattern);word(min(0.01,input.correctionLimit).bitPattern)
            word(PreparedApprovedHoleGeometry.lengthTolerance.bitPattern);word(PreparedApprovedHoleGeometry.areaTolerance.bitPattern)
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            ints([16,16,0,8,16,24,32,4096,isDirectPreparation ? 256:24,input.planeMapEntries,input.hardFeatureCount])
#else
            ints([16,16,0,8,16,24,32,4096,24,input.planeMapEntries,input.hardFeatureCount])
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            if isDirectPreparation {
                string(directConfiguration);string(earlyProbeDigest);count(directOriginalSeeds);count(directLateSeeds)
            } else {
                string(guidanceConfiguration);string(guidanceInputDigest)
                count(guidanceResultWords.count);for v in guidanceResultWords {word(v)}
            }
#else
            string(guidanceConfiguration);string(guidanceInputDigest)
            count(guidanceResultWords.count);for v in guidanceResultWords {word(v)}
#endif
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            for name in names {string(name);string(identities[name] ?? "")}
            guard data.count==totalBytes else {diagnostic="input_serialization_count";return}
#else
            let names=["policy","material","physicalReference","assetSource","referenceVersion","demandVersion","terminalReference","buildLabel"]
            for name in names {string(name);string(identities[name] ?? "")}
#endif
            guard !invalid else {diagnostic="input_serialization_limit";return}
            digest=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
        }
        func constructed(_ output:OwnedEpochProjector.Output) {success=true;selected=output.selectedSweep}
        func refused(_ error:Error) {
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
            OwnedEpochProjectorDiagnosticObservation.captureUnavailable(error,ticket:self,reason:"diagnostic_phase_or_fatal_arithmetic_unavailable")
#endif
            let text=String(describing:error)
            failure=String(text.prefix(256));if text.count>256 {diagnostic="failure_reason_limit"}
        }
        func reconcile(_ w:OwnedEpochProjectorWork) {
            counters=["authorityCalls":w.authorityCalls,"authorityVisits":w.authorityVisits,"massVisits":w.massVisits,
                "snapshotVisits":w.snapshotVisits,"ordinaryExpressions":w.ordinary,"intervalExpressions":w.intervals,
                "intervalSingletons":w.singletons,"activeSweep":w.activeSweep,"phase":w.phase.rawValue,
                "checkpointOrdinal":w.checkpointOrdinal,"activePairI":w.activePairI,"activePairJ":w.activePairJ,
                "activeRowEdge":w.activeRowEdge,"activeRowVertex":w.activeRowVertex]
            for k in OwnedEpochProjectorWork.K.allCases {counters[String(describing:k)]=w.used[k.rawValue]}
#if BALLOON_OWNED_EPOCH_PROJECTOR_ADMISSION_OBSERVATION
            counters["admissionDiagnosticVisits"]=admissionDiagnosticVisits
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
            counters["sampledCopies"]=w.sampledCopies;counters["sampledState"]=w.sampledState
            counters["sampledPreliminaryPairs"]=w.sampledPreliminaryCount;counters["sampledAdmittedOrdinary"]=w.sampledAdmittedOrdinary
            counters["sampledPriorOrdinary"]=w.sampledPriorOrdinary
            counters["sampledSetupIntervals"]=w.sampledSetupIntervals;counters["sampledSetupSingletons"]=w.sampledSetupSingletons
            for k in OwnedEpochProjectorWork.SampleKernel.allCases {counters["sample_\(k)"]=w.sampledCounts.indices.contains(k.rawValue) ? w.sampledCounts[k.rawValue]:0}
            guidanceSummary=w.sampledSummary
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
            counters["earlyProbeMetadataVisits"]=w.earlyProbeMetadataVisits
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            counters["directPreparationState"]=w.directPreparationState.rawValue
            counters["directAdmittedOrdinary"]=w.directAdmittedOrdinary;counters["directPriorOrdinary"]=w.directPriorOrdinary
#endif
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
            counters["scalarSetupOrdinary"]=w.scalarSetupOrdinary;counters["scalarFilterOrdinary"]=w.scalarFilterOrdinary
            counters["scalarAttempts"]=w.scalarAttempts;counters["scalarAttemptLimit"]=w.scalarAttemptLimit
            counters["scalarState"]=w.scalarState;counters["combinedOrdinaryExpressions"]=w.ordinary+w.scalarSetupOrdinary+w.scalarFilterOrdinary
            counters["scalarAdministrativeExpressions"]=w.scalarAdministrativeExpressions
            counters["scalarAdministrativePairCount"]=w.scalarAdministrativePairCount
            counters["scalarAdministrativePrepared"]=w.scalarAdministrativePrepared ? 1:0
#endif
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
            counters["cacheManagement"]=w.cacheManagementUsed;counters["cacheEnabled"]=w.cacheEnabled ? 1:0
            cacheConfiguration="epoch-projector-cache/1;enabled=\(w.cacheEnabled ? 1:0);copies=\(w.cacheEnabled ? 33792:32768);management=10485760"
            // Numerical input SHA remains directly comparable; this separate
            // digest binds it to the compiled cache configuration. Canonical
            // source/Core producer identity is bound externally by the harness.
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            configurationDigest=SHA256.hash(data:Data((cacheConfiguration+"|"+(isDirectPreparation ? directConfiguration:guidanceConfiguration)+"|"+scalarConfiguration+"|"+earlyProbeConfiguration+"|"+earlyProbeDigest+"|"+digest).utf8)).map{String(format:"%02x",$0)}.joined()
#else
            configurationDigest=SHA256.hash(data:Data((cacheConfiguration+"|"+guidanceConfiguration+"|"+scalarConfiguration+"|"+earlyProbeConfiguration+"|"+earlyProbeDigest+"|"+digest).utf8)).map{String(format:"%02x",$0)}.joined()
#endif
#else
            configurationDigest=SHA256.hash(data:Data((cacheConfiguration+"|"+guidanceConfiguration+"|"+scalarConfiguration+"|"+digest).utf8)).map{String(format:"%02x",$0)}.joined()
#endif
#else
            configurationDigest=SHA256.hash(data:Data((cacheConfiguration+"|"+guidanceConfiguration+"|"+digest).utf8)).map{String(format:"%02x",$0)}.joined()
#endif
#else
            configurationDigest=SHA256.hash(data:Data((cacheConfiguration+"|"+digest).utf8)).map{String(format:"%02x",$0)}.joined()
#endif
#endif
        }
        func finish() {
            guard !finished else {return};finished=true
            // Numerical work and wrapper reconciliation precede this stamp.
            // Observer-only Record allocation/publication below is outside it.
            let end=OwnedEpochProjectorBenchmarkObservation.stamp()
            for (name,begin) in open {duration(name,begin,end)};open.removeAll()
            let wall=end.wall-start.wall,cpu:Double?
            if let a=start.cpu,let b=end.cpu,b>=a,(b-a).isFinite {cpu=b-a}else{cpu=nil;diagnostic="invalid_clock"}
            if !wall.isFinite || wall<0 {diagnostic="invalid_clock"}
            if success && digest.count != 64 {diagnostic="missing_input_digest"}
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
            var record=Record(success:success,inputSHA256:digest,
                buildLabel:NC7DonutProductPreparationCapabilities.sourceIdentity,binding:binding,
                cpuSeconds:cpu,wallSeconds:wall.isFinite && wall>=0 ? wall:nil,selectedCheckpoint:selected,
                diagnosticFailure:diagnostic,failureReason:failure,ordinal:ordinal,counters:counters,stageCPU:stageCPU,stageWall:stageWall)
            record.cacheConfiguration=cacheConfiguration;record.configurationSHA256=configurationDigest
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION
            record.safePrefixSelection=safePrefixSelection
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
            record.sampledGuidanceConfiguration=guidanceConfiguration
            record.guidanceInputSHA256=guidanceInputDigest.isEmpty ? nil:guidanceInputDigest
            record.sampledGuidanceSummary=guidanceSummary
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
            record.preparationMode=isDirectPreparation ? "genuine_early_direct":"sampled"
            record.preparationConfiguration=isDirectPreparation ? directConfiguration:guidanceConfiguration
            record.sampledGuidanceExecution=isDirectPreparation ? "notExecuted":"executed"
            if isDirectPreparation {
                record.sampledGuidanceConfiguration=nil;record.guidanceInputSHA256=nil;record.sampledGuidanceSummary=nil
            }
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
            record.scalarSeparatorConfiguration=scalarConfiguration
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
            record.earlyProbeConfiguration=earlyProbeConfiguration
            record.earlyProbeSHA256=earlyProbeDigest.isEmpty ? nil:earlyProbeDigest;record.earlyProbe=earlyProbe
#endif
#endif
#endif
#else
            let record=Record(success:success,inputSHA256:digest,
                buildLabel:NC7DonutProductPreparationCapabilities.sourceIdentity,binding:binding,
                cpuSeconds:cpu,wallSeconds:wall.isFinite && wall>=0 ? wall:nil,selectedCheckpoint:selected,
                diagnosticFailure:diagnostic,failureReason:failure,ordinal:ordinal,counters:counters,stageCPU:stageCPU,stageWall:stageWall)
#endif
            OwnedEpochProjectorBenchmarkObservation.lock.lock();defer{OwnedEpochProjectorBenchmarkObservation.lock.unlock()}
            guard OwnedEpochProjectorBenchmarkObservation.thread==ObjectIdentifier(Thread.current),
                  OwnedEpochProjectorBenchmarkObservation.active==1,OwnedEpochProjectorBenchmarkObservation.records.count<8 else {
                OwnedEpochProjectorBenchmarkObservation.overflow=true;return
            }
            OwnedEpochProjectorBenchmarkObservation.active-=1
            if publish {OwnedEpochProjectorBenchmarkObservation.records.append(record)}
        }
    }
}
#endif
