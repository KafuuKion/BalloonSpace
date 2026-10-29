#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
#if !BALLOON_OWNED_EPOCH_PROJECTOR_CONSTRUCTION
#error("Projector diagnostics require the reviewed projector constructor")
#endif
import Foundation
#if BALLOON_OWNED_EPOCH_PROJECTOR_ADMISSION_OBSERVATION
import CryptoKit
#if !BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
#error("Admission observation requires sparse direct preparation")
#endif
#endif

/// One explicit same-thread diagnostic session. No production work/owner reset.
/// The journal can consume only the first construction refusal and cannot restart.
enum OwnedEpochProjectorDiagnosticObservation {
    struct Snapshot:Codable {
        let schema:String,complete:Bool,failureReason:String,diagnosticFailure:String?
        let inputSHA256:String,buildLabel:String,binding:[String:String]
        let byteCount:Int,payloadBase64:String
        let observationOrdinal:Int?
#if BALLOON_OWNED_EPOCH_PROJECTOR_ADMISSION_OBSERVATION
        var payloadKind:String?=nil,admissionPayloadSHA256:String?=nil
        var supportComplete:Bool?=nil,geometryComplete:Bool?=nil
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
        var preparationPolicy:String?=nil
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
        var earlyProbe:OwnedEpochProjectorBenchmarkObservation.EarlyProbe?=nil
        var earlyProbeSHA256:String?=nil
#endif
    }
    struct Identity {
        let digest:String,binding:[String:String],rawTargetAliasesAnchor:Bool,ordinal:Int
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
        let earlyProbe:OwnedEpochProjectorBenchmarkObservation.EarlyProbe?,earlyProbeSHA256:String?
#endif
    }
#if BALLOON_OWNED_EPOCH_PROJECTOR_ADMISSION_OBSERVATION
    /// Non-authoritative borrowed input references and bounded accepted-event masks.
    final class Admission {
        enum Stage:Int {case originalSeed=1,lateSeed,initialHistory,initialHalo,reclosure,closureGuard,shape,epochCap,ready}
        static let visitLimit=32768
        let next:[Int],previous:[Int],history:[SoftBalloon.RestorationPair],seeds:[SoftBalloon.RestorationPairKey]
        let originalHistoryCount:Int,originalSeedCount:Int,lateSeedCount:Int
        private(set) var visits=0,failure:String?,supportComplete=false
        private var acceptedSeeds:UInt16=0,acceptedHistory:(UInt64,UInt64)=(0,0),acceptedHalo:(UInt64,UInt64,UInt64,UInt64)=(0,0,0,0)
        private var stage=Stage.shape,ordinal=0,passes=0,attempt=[Int](),onlyIfTouching=false,requestedSupport=0
        private var prior:OwnedEpochProjector.FlatSupport,actual:OwnedEpochProjector.FlatSupport
        init?(next:[Int],previous:[Int],history:[SoftBalloon.RestorationPair],seeds:[SoftBalloon.RestorationPairKey],
              originalHistoryCount:Int,originalSeedCount:Int,lateSeedCount:Int) {
            guard (3...256).contains(next.count),previous.count==next.count,history.count<=128,seeds.count<=9,
                  (0...history.count).contains(originalHistoryCount),(1...8).contains(originalSeedCount),
                  (0...1).contains(lateSeedCount),let empty=try? OwnedEpochProjector.FlatSupport(vertexCount:next.count) else {return nil}
            self.next=next;self.previous=previous;self.history=history;self.seeds=seeds
            self.originalHistoryCount=originalHistoryCount;self.originalSeedCount=originalSeedCount;self.lateSeedCount=lateSeedCount
            prior=empty;actual=empty
        }
        @discardableResult private func spend(_ n:Int)->Bool {
            guard failure==nil,n>=0,n<=Self.visitLimit-visits else {failure="admission_observer_work";return false}
            visits+=n;return true
        }
        /// Cached accepted bits only on success; copy union/attempt only at failure.
        func committed(stage:Stage,ordinal:Int,ids:[Int],onlyIfTouching:Bool,union:OwnedEpochProjector.FlatSupport) {
            guard spend(4) else {return}
            guard !onlyIfTouching || ids.contains(where:{union.contains($0)}) else {return}
            switch stage {
            case .originalSeed,.lateSeed:
                if (0..<9).contains(ordinal) {acceptedSeeds |= UInt16(1)<<UInt16(ordinal)}
            case .initialHistory,.reclosure:
                if (0..<128).contains(ordinal) {
                    if ordinal<64 {acceptedHistory.0 |= UInt64(1)<<UInt64(ordinal)}else{acceptedHistory.1 |= UInt64(1)<<UInt64(ordinal-64)}
                }
            case .initialHalo:
                if (0..<256).contains(ordinal) {
                    let bit=UInt64(1)<<UInt64(ordinal & 63)
                    switch ordinal>>6 {case 0:acceptedHalo.0 |= bit;case 1:acceptedHalo.1 |= bit;case 2:acceptedHalo.2 |= bit;default:acceptedHalo.3 |= bit}
                }
            default:break
            }
        }
        func failed(stage:Stage,ordinal:Int,passes:Int,ids:[Int],onlyIfTouching:Bool,union:OwnedEpochProjector.FlatSupport,requestedSupport:Int) {
            self.stage=stage;self.ordinal=ordinal;self.passes=passes;self.attempt=ids
            self.onlyIfTouching=onlyIfTouching;prior=union;actual=union;self.requestedSupport=requestedSupport
        }
        func boundary(_ stage:Stage,ordinal:Int=0,passes:Int,union:OwnedEpochProjector.FlatSupport,supportComplete:Bool=false,requestedSupport:Int=0) {
            // A fixed <=512 refusal/header allowance owns non-event boundaries.
            self.stage=stage;self.ordinal=ordinal;self.passes=passes;attempt=[];prior=union;actual=union
            self.supportComplete=supportComplete;self.requestedSupport=requestedSupport;onlyIfTouching=false
        }
        fileprivate func encode(_ out:Encoder,error:Error,work:OwnedEpochProjectorWork) {
            guard failure==nil else {out.failure=failure;return}
            let n=next.count,h=history.count,k=seeds.count
            let expected=128+2*n+2*k+7*h+96+attempt.count+50
            // Debit all once-only reconstruction and serialization before allocating its arrays.
            let extra=8*(4*k+4*h+3*n)+4*(3*k+3*h+2*n)+2*n+expected+512
            guard expected<=2048,attempt.count<=4,spend(extra) else {out.failure=failure ?? "admission_payload_capacity";return}
            var parents=Array(0..<n),sizes=Array(repeating:1,count:n)
            var components=actual.count
            func root(_ value:Int)->Int {
                var i=value,depth=0
                while parents[i] != i {
                    guard depth<8 else {out.failure="admission_component_depth";return i}
                    i=parents[i];depth+=1
                }
                return i
            }
            func joinRoots(_ x:Int,_ y:Int)->Int {
                var a=x,b=y;if a==b {return a}
                if sizes[a]<sizes[b] {swap(&a,&b)}
                parents[b]=a;sizes[a]+=sizes[b];components-=1;return a
            }
            func edge(_ ids:[Int]) {
                guard let first=ids.first,ids.allSatisfy({actual.contains($0)}) else {out.failure="admission_event_union";return}
                var anchor=root(first)
                for id in ids.dropFirst() {anchor=joinRoots(anchor,root(id))}
            }
            for ordinal in seeds.indices where acceptedSeeds & (UInt16(1)<<UInt16(ordinal)) != 0 {
                let key=seeds[ordinal];edge([key.i,next[key.i],key.j,next[key.j]])
            }
            for ordinal in history.indices {
                let selected=ordinal<64 ? acceptedHistory.0 & (UInt64(1)<<UInt64(ordinal)) != 0:acceptedHistory.1 & (UInt64(1)<<UInt64(ordinal-64)) != 0
                if selected {let row=history[ordinal];edge([row.i,next[row.i],row.j,next[row.j]])}
            }
            for i in 0..<n {
                let bit=UInt64(1)<<UInt64(i & 63),selected:Bool
                switch i>>6 {case 0:selected=acceptedHalo.0 & bit != 0;case 1:selected=acceptedHalo.1 & bit != 0
                case 2:selected=acceptedHalo.2 & bit != 0;default:selected=acceptedHalo.3 & bit != 0}
                if selected {edge([i,previous[i],next[i]])}
            }
            let actualComponents=components
            var prospective=actual.words,prospectiveCount=actual.count
            if !onlyIfTouching || attempt.contains(where:{actual.contains($0)}) {
                for id in attempt {
                    let bit=UInt64(1)<<UInt64(id & 63),new:Bool
                    switch id>>6 {case 0:new=(prospective.0 & bit)==0;prospective.0 |= bit
                    case 1:new=(prospective.1 & bit)==0;prospective.1 |= bit
                    case 2:new=(prospective.2 & bit)==0;prospective.2 |= bit
                    default:new=(prospective.3 & bit)==0;prospective.3 |= bit}
                    if new {prospectiveCount+=1;components+=1}
                }
                if let first=attempt.first {var anchor=root(first);for id in attempt.dropFirst() {anchor=joinRoots(anchor,root(id))}}
            }
            guard out.failure==nil else {return}
            let reason=(error as? OwnedEpochProjector.Failure)?.reason ?? String(describing:error)
            let code:Int,limit:Int,used:Int,requested:Int
            switch reason {
            case "work_membership":code=1;limit=262144;used=work.used[OwnedEpochProjectorWork.K.membership.rawValue];requested=64
            case "work_support":code=2;limit=8192;used=work.used[OwnedEpochProjectorWork.K.support.rawValue];requested=requestedSupport
            case "history_pass_capacity":code=3;limit=27;used=passes;requested=1
            case "flat_support_capacity":code=4;limit=n;used=prior.count;requested=prospectiveCount-prior.count
            case "seed_domain":code=5;limit=0;used=0;requested=0
            case "history_shape","flat_support_index","flat_support_arity":code=6;limit=n;used=attempt.count;requested=0
            default:code=7;limit=0;used=0;requested=0
            }
            for byte in [69,80,65,49] {out.u8(byte)};out.u16(1);out.u16(128)
            out.u16(n);out.u16(h);out.u16(originalHistoryCount);out.u8(k);out.u8(originalSeedCount);out.u8(lateSeedCount)
            out.u8(stage.rawValue);out.u16(ordinal);out.u8(passes);out.u8(attempt.count)
            out.u16(prior.count);out.u16(actual.count);out.u16(prospectiveCount)
            out.u16(actualComponents);out.u16(actualComponents);out.u16(components)
            out.u8(code);out.u32(limit);out.u32(used);out.u16(requested)
            for value in [work.used[OwnedEpochProjectorWork.K.support.rawValue],work.used[OwnedEpochProjectorWork.K.membership.rawValue],work.used[OwnedEpochProjectorWork.K.seedSort.rawValue],work.ordinary,work.authorityVisits,work.massVisits,work.snapshotVisits,visits] {out.u32(value)}
            out.u8(work.authorityCalls);out.u8(supportComplete ? 1:0);out.u8(0);out.u8(onlyIfTouching ? 1:0)
            while out.bytes.count<128 {out.u8(0)}
            func vertex(_ value:Int) {
                guard (0..<n).contains(value) else {out.failure="admission_vertex_range";return};out.u8(value)
            }
            for i in 0..<n {vertex(next[i]);vertex(previous[i])}
            for key in seeds {vertex(key.i);vertex(key.j)}
            for row in history {
                guard (0..<n).contains(row.edge) else {out.failure="admission_history_edge";return}
                vertex(row.i);vertex(row.j);vertex(row.edge);vertex(next[row.edge]);vertex(row.a);vertex(row.b);out.sign(row.sign)
            }
            for words in [prior.words,actual.words,prospective] {for word in [words.0,words.1,words.2,words.3] {out.word(word)}}
            for id in attempt {vertex(id)}
            out.u16(Int(acceptedSeeds));out.word(acceptedHistory.0);out.word(acceptedHistory.1)
            for word in [acceptedHalo.0,acceptedHalo.1,acceptedHalo.2,acceptedHalo.3] {out.word(word)}
            if out.bytes.count != expected {out.failure="admission_payload_size"}
        }
    }
#endif
    struct Row {
        let vertex:Int,g:Double,denominator:Double,residual:Double,ge:Vector2,gf:Vector2,gv:Vector2
    }
    struct Option {
        let ordinal:Int,edge:Int,sign:Double,compatible:Bool
        var length:Double?,row0:Row?,row1:Row?,valid:Bool?,violated:Bool?,score:Double?,completed=false
    }
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
    enum SeparatorPayload {
        case evaluated(Double,Double,Double,Double)
        case notEvaluated(Double,Double,Double,Double,Int)
    }
    struct Separator {
        let edge:Int,payload:SeparatorPayload
        init(edge:Int,result r:OwnedEpochProjector.ScalarSeparatorControlResult) {
            self.edge=edge
            if r.intervalWasEvaluated {
                payload = .evaluated(r.xlo!,r.xhi!,r.ylo!,r.yhi!)
            } else {
                payload = .notEvaluated(r.scalarX!,r.scalarY!,r.marginA,r.marginB,r.sign)
            }
        }
    }
#else
    struct Separator {let edge:Int,xlo:Double,xhi:Double,ylo:Double,yhi:Double}
#endif
    private static let lock=NSLock()
    private static var thread:ObjectIdentifier?,started=false,enabled=false,claimed=false,capturing=false,overflow=false
    private static var result:Snapshot?
    static var didOverflow:Bool {lock.lock();defer{lock.unlock()};return overflow}
    static func beginSession()->Bool {
        lock.lock();defer{lock.unlock()}
        guard !started,!capturing else {overflow=true;return false}
        thread=ObjectIdentifier(Thread.current);started=true;enabled=true;claimed=false;result=nil
        return true
    }
    static func endSession()->Bool {
        lock.lock();defer{lock.unlock()}
        guard started,thread==ObjectIdentifier(Thread.current),!capturing else {overflow=true;return false}
        enabled=false;return true
    }
    static var awaitingFirstRefusal:Bool {
        lock.lock();defer{lock.unlock()}
        guard enabled else {return false}
        guard thread==ObjectIdentifier(Thread.current) else {overflow=true;return false}
        return !claimed && !capturing
    }
    static func drainFirstRefusal()->Snapshot? {
        lock.lock();defer{lock.unlock()}
        guard started,thread==ObjectIdentifier(Thread.current),!capturing else {overflow=true;return nil}
        let value=result;result=nil;return value // claimed remains true, including after draining.
    }
    final class Encoder {
#if BALLOON_OWNED_EPOCH_PROJECTOR_ADMISSION_OBSERVATION
        fileprivate var bytes=Data(),failure:String?
        private let limit:Int
        fileprivate init(limit:Int=65536) {self.limit=limit;bytes.reserveCapacity(limit)}
        func word(_ x:UInt64) {if reserve(8) {var v=x.littleEndian;withUnsafeBytes(of:&v){bytes.append(contentsOf:$0)}}}
#else
        fileprivate var bytes=Data(),failure:String?
        fileprivate init() {bytes.reserveCapacity(65536)}
#endif
        private func reserve(_ n:Int)->Bool {
            guard failure==nil else {return false}
#if BALLOON_OWNED_EPOCH_PROJECTOR_ADMISSION_OBSERVATION
            guard n>=0,n<=limit-bytes.count else {failure="diagnostic_binary_capacity";return false};return true
#else
            guard n>=0,n<=65536-bytes.count else {failure="diagnostic_binary_capacity";return false};return true
#endif
        }
        func u8(_ x:Int) {
            guard (0...255).contains(x) else {failure="diagnostic_u8_range";return}
            if reserve(1) {bytes.append(UInt8(x))}
        }
        func u16(_ x:Int) {
            guard (0...65535).contains(x) else {failure="diagnostic_u16_range";return}
            if reserve(2) {var v=UInt16(x).littleEndian;withUnsafeBytes(of:&v){bytes.append(contentsOf:$0)}}
        }
        func u32(_ x:Int) {
            guard x>=0,UInt64(x)<=UInt64(UInt32.max) else {failure="diagnostic_u32_range";return}
            if reserve(4) {var v=UInt32(x).littleEndian;withUnsafeBytes(of:&v){bytes.append(contentsOf:$0)}}
        }
        func real(_ x:Double) {
            if reserve(8) {var v=x.bitPattern.littleEndian;withUnsafeBytes(of:&v){bytes.append(contentsOf:$0)}}
        }
        func point(_ p:Vector2) {real(p.x);real(p.y)}
        func section(_ tag:Int,_ count:Int) {u16(tag);u16(count)}
        func pose(_ tag:Int,_ points:[Vector2]) {section(tag,points.count);for p in points {point(p)}}
        func sign(_ x:Double) {
            if x==1 {u8(1)}else if x == -1 {u8(255)}else{failure="diagnostic_sign"}
        }
        func optionalFlag(_ value:Bool?) {u8(value.map{$0 ? 1:0} ?? 2)}
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
        func separator(_ value:Separator) {
            u8(value.edge)
            switch value.payload {
            case .evaluated(let xl,let xh,let yl,let yh):
                u8(0);u8(0);real(xl);real(xh);real(yl);real(yh)
            case .notEvaluated(let x,let y,let mx,let my,let sign):
                guard sign==1 || sign == -1 else {failure="diagnostic_separator_state";return}
                // tag1 = intervals notEvaluated, reason sufficientScalarSeparator.
                u8(1);u8(sign==1 ? 1:255);real(x);real(y);real(mx);real(my)
            }
        }
#endif
        func option(_ o:Option) {
            u8(o.ordinal);u8(o.edge);sign(o.sign);u8(o.compatible ? 1:0)
            u8((o.length == nil ? 0:1) | (o.row0 == nil ? 0:2) | (o.row1 == nil ? 0:4))
            real(o.length ?? 0);real(o.score ?? 0);optionalFlag(o.valid);optionalFlag(o.violated);u8(o.completed ? 1:0)
            for row in [o.row0,o.row1] {if let row {
                u8(row.vertex);real(row.g);real(row.denominator);real(row.residual)
                point(row.ge);point(row.gf);point(row.gv)
            }}
        }
    }
#if BALLOON_OWNED_EPOCH_PROJECTOR_ADMISSION_OBSERVATION
    static func captureAdmission(_ error:Error,ticket:OwnedEpochProjectorBenchmarkObservation.Ticket,
                                 admission:Admission,work:OwnedEpochProjectorWork) {
        lock.lock()
        guard enabled,!claimed else {lock.unlock();return}
        guard thread==ObjectIdentifier(Thread.current),!capturing else {overflow=true;lock.unlock();return}
        claimed=true;capturing=true;lock.unlock()
        let identity=ticket.diagnosticIdentity,raw=String(describing:error),reason=String(raw.prefix(256))
        let build=NC7DonutProductPreparationCapabilities.sourceIdentity
        let metadataBytes=identity.binding.reduce(0){$0+$1.key.utf8.count+$1.value.utf8.count}+reason.utf8.count+build.utf8.count+2112+64+"epoch-projector-sparse-direct/1".utf8.count+"supportAdmission".utf8.count
        var diagnostic:String?=nil,data=Data()
        let safe=metadataBytes<=4096 && identity.binding.count<=8
        if !safe {diagnostic="admission_metadata_capacity"}
        if raw.count>256 {diagnostic="admission_reason_capacity"}
        let liveKeys=["incarnation","frame","substepScope","revision","materialRevision","materialIdentity"]
        if !liveKeys.allSatisfy({!(identity.binding[$0] ?? "").isEmpty}) || !identity.digest.isEmpty
            || identity.earlyProbe?.schema != "owned-epoch-projector-early-probe/2"
            || identity.earlyProbeSHA256?.count != 64 || work.budget==nil || work.authorityCalls != 1
            || work.earlyProbeMetadataVisits != 16384 {diagnostic="admission_live_binding_unavailable"}
        if diagnostic==nil {
            let writer=Encoder(limit:2048);admission.encode(writer,error:error,work:work)
            diagnostic=writer.failure;if diagnostic==nil {data=writer.bytes}
        }
        ticket.recordAdmissionVisits(admission.visits)
        var snapshot=Snapshot(schema:"owned-epoch-projector-first-refusal/admission1",complete:diagnostic==nil,
            failureReason:reason,diagnosticFailure:diagnostic,inputSHA256:"",buildLabel:safe ? build:"",
            binding:safe ? identity.binding:[:],byteCount:data.count,payloadBase64:data.base64EncodedString(),observationOrdinal:identity.ordinal)
        snapshot.earlyProbe=safe ? identity.earlyProbe:nil;snapshot.earlyProbeSHA256=safe ? identity.earlyProbeSHA256:nil
        snapshot.preparationPolicy="epoch-projector-sparse-direct/1";snapshot.payloadKind="supportAdmission"
        snapshot.admissionPayloadSHA256=diagnostic==nil ? SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined():nil
        snapshot.supportComplete=admission.supportComplete;snapshot.geometryComplete=false
        lock.lock();defer{lock.unlock()}
        guard thread==ObjectIdentifier(Thread.current),capturing,result==nil else {overflow=true;capturing=false;return}
        result=snapshot;capturing=false
    }
#endif
    static func captureUnavailable(_ error:Error,ticket:OwnedEpochProjectorBenchmarkObservation.Ticket?,reason:String) {
        capture(error,ticket:ticket,unavailable:reason) {_ in } // Non-escaping; unavailable path never encodes.
    }
    /// Trusted, synchronous non-escaping serialization closure only; never supplied by a harness.
    /// No snapshot data are retained or constructed unless this first-refusal claim wins.
    static func capture(_ error:Error,ticket:OwnedEpochProjectorBenchmarkObservation.Ticket?,
                        unavailable:String?=nil,_ encode:(Encoder)->Void) {
        lock.lock()
        guard enabled,!claimed else {lock.unlock();return}
        guard thread==ObjectIdentifier(Thread.current),!capturing else {overflow=true;lock.unlock();return}
        claimed=true;capturing=true;lock.unlock()
        let raw=String(describing:error),reason=String(raw.prefix(256)),identity=ticket?.diagnosticIdentity
        var diagnostic=unavailable
        if raw.count>256 || reason.utf8.count>4096 {diagnostic="diagnostic_reason_capacity"}
        let binding=identity?.binding ?? [:],digest=identity?.digest ?? ""
        let build=NC7DonutProductPreparationCapabilities.sourceIdentity
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
        let provenanceBytes=identity?.earlyProbe == nil ? 0:2112
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
        let policyBytes=identity?.earlyProbe?.schema == "owned-epoch-projector-early-probe/2" ? "epoch-projector-sparse-direct/1".utf8.count:0
        let metadataBytes=binding.reduce(0){$0+$1.key.utf8.count+$1.value.utf8.count}+reason.utf8.count+digest.utf8.count+build.utf8.count+provenanceBytes+policyBytes
#else
        let metadataBytes=binding.reduce(0){$0+$1.key.utf8.count+$1.value.utf8.count}+reason.utf8.count+digest.utf8.count+build.utf8.count+provenanceBytes
#endif
#else
        let metadataBytes=binding.reduce(0){$0+$1.key.utf8.count+$1.value.utf8.count}+reason.utf8.count+digest.utf8.count+build.utf8.count
#endif
        if metadataBytes>4096 || binding.count>8 {diagnostic="diagnostic_metadata_capacity"}
        if digest.count != 64 || identity?.rawTargetAliasesAnchor != true {diagnostic="diagnostic_input_binding_unavailable"}
        var data=Data()
        if diagnostic==nil {let writer=Encoder();encode(writer);diagnostic=writer.failure;if diagnostic==nil {data=writer.bytes}}
        let safeMetadata=metadataBytes<=4096 && binding.count<=8
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
        var snapshot=Snapshot(schema:"owned-epoch-projector-first-refusal/3",complete:diagnostic==nil,
            failureReason:reason.utf8.count<=4096 ? reason:"",diagnosticFailure:diagnostic,inputSHA256:safeMetadata ? digest:"",buildLabel:safeMetadata ? build:"",
            binding:safeMetadata ? binding:[:],byteCount:data.count,payloadBase64:data.base64EncodedString(),observationOrdinal:identity?.ordinal)
        snapshot.earlyProbe=safeMetadata ? identity?.earlyProbe:nil
        snapshot.earlyProbeSHA256=safeMetadata ? identity?.earlyProbeSHA256:nil
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
        snapshot.preparationPolicy=identity?.earlyProbe?.schema == "owned-epoch-projector-early-probe/2" ? "epoch-projector-sparse-direct/1":nil
#endif
#else
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
        let snapshot=Snapshot(schema:"owned-epoch-projector-first-refusal/3",complete:diagnostic==nil,
            failureReason:reason.utf8.count<=4096 ? reason:"",diagnosticFailure:diagnostic,inputSHA256:safeMetadata ? digest:"",buildLabel:safeMetadata ? build:"",
            binding:safeMetadata ? binding:[:],byteCount:data.count,payloadBase64:data.base64EncodedString(),observationOrdinal:identity?.ordinal)
#else
        let snapshot=Snapshot(schema:"owned-epoch-projector-first-refusal/1",complete:diagnostic==nil,
            failureReason:reason.utf8.count<=4096 ? reason:"",diagnosticFailure:diagnostic,inputSHA256:safeMetadata ? digest:"",buildLabel:safeMetadata ? build:"",
            binding:safeMetadata ? binding:[:],byteCount:data.count,payloadBase64:data.base64EncodedString(),observationOrdinal:identity?.ordinal)
#endif
#endif
        lock.lock();defer{lock.unlock()}
        guard thread==ObjectIdentifier(Thread.current),capturing,result==nil else {overflow=true;capturing=false;return}
        result=snapshot;capturing=false
    }
}
#endif
