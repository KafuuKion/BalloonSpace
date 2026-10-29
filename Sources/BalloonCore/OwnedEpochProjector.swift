#if BALLOON_OWNED_FORCING_COMPONENT_ADMISSION && !BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
#error("Forcing-component admission requires direct sparse-admission infrastructure")
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_CONSTRUCTION
#if !BALLOON_DONUT_PRODUCT_PREPARATION || !BALLOON_OWNED_AGGREGATE_LOCAL_CONTACT_PROFILE
#error("Epoch projector requires product preparation and aggregate support")
#endif
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION && !BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
#error("Safe-prefix selection requires the direct admission and cache accounting profile")
#endif
import Foundation
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
#if !BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE || !BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
#error("Sparse direct preparation requires genuine early probe and caches")
#endif
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
#if !BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
#error("Early probe requires the reviewed scalar separator successor")
#endif
#if !BALLOON_OWNED_EPOCH_PROJECTOR_TARGET_OBSERVATION
#error("Early probe requires effective target observation refresh")
#endif
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
#if !BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
#error("Scalar separator requires sampled support")
#endif
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
#if !BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
#error("Sampled guidance requires the reviewed cache profile")
#endif
#endif

/// Temporary value construction only. A value token never supplies owner authority.
final class OwnedEpochProjectorWork {
    enum K:Int,CaseIterable {
        case support, membership, seedSort, schedule, envelope, inventory, historyLookup, canonicalSort, compatibility
        case margin, forcing, cap, pair, separator, option, score, projection, update, domain, checkpoint
        case screen, representation, fallback, narrow, expiry, overlap, screenVertices, containment, sortCalls, sortSlots
        case copies, trace, initialCaps
    }
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
    static let limits=Array(repeating:Int.max/4,count:K.allCases.count)
#else
    static let limits=Array(repeating:Int.max/4,count:K.allCases.count)
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
    static let cacheManagementLimit=Int.max/4
    private(set) var cacheManagementUsed=0
    private(set) var cacheEnabled=true
    private var gapCachePrepared=false,marginCachePrepared=false
    struct CacheControlPair:Equatable {
        let i:Int,j:Int,history:[Int],marginBits:[UInt64],compatible:Int
    }
    private(set) var cacheControlPairs:[CacheControlPair]?
    func enableCacheTraceForControls() throws {
        guard budget==nil,!started,cacheControlPairs==nil else {throw OwnedEpochProjector.Failure("cache_trace_control_state",fatal:true)}
        cacheControlPairs=[]
    }
    fileprivate func recordCacheControlPair(i:Int,j:Int,history:[Int],margins:[Double],compatible:Int) {
        guard cacheControlPairs != nil else {return}
        // Value-only fixture payload, never enabled by the authenticated wrapper.
        precondition(budget==nil && cacheControlPairs!.count<4096)
        cacheControlPairs!.append(.init(i:i,j:j,history:history,marginBits:margins.map{$0.bitPattern},compatible:compatible))
    }
    fileprivate func selectReferenceForControls() throws {
        guard budget==nil,(!started || !cacheEnabled),used[K.copies.rawValue]<=Int.max/4 else {throw OwnedEpochProjector.Failure("cache_reference_control_state",fatal:true)}
        cacheEnabled=false
    }
    private func effectiveLimit(_ k:K)->Int {k == .copies && !cacheEnabled ? Int.max/4:Self.limits[k.rawValue]}
    fileprivate func cacheManage(_ n:Int) throws {
        guard n>=0,n<=Self.cacheManagementLimit-cacheManagementUsed,n<=Int.max/4-ordinary else {
            throw OwnedEpochProjector.Failure("work_cache_management",fatal:true)
        }
        cacheManagementUsed+=n;ordinary+=n
    }
    func chargeCacheManagementForControls(count:Int) throws {
        guard budget==nil,count>=0,count<=Self.cacheManagementLimit else {throw OwnedEpochProjector.Failure("cache_management_control_state",fatal:true)}
        try cacheManage(count)
    }
    private func cacheReservation(copies:Int,visits:Int) throws {
        guard copies>=0,visits>=0,copies<=effectiveLimit(.copies)-used[K.copies.rawValue],
              visits<=Self.cacheManagementLimit-cacheManagementUsed,visits<=Int.max/4-ordinary else {
            throw OwnedEpochProjector.Failure("work_cache_reservation",fatal:true)
        }
        used[K.copies.rawValue]+=copies;cacheManagementUsed+=visits;ordinary+=visits
    }
    fileprivate func prepareGapCache() throws {
        guard cacheEnabled,phase == .inventory,!gapCachePrepared else {throw OwnedEpochProjector.Failure("cache_gap_phase",fatal:true)}
        try cacheReservation(copies:8,visits:64);gapCachePrepared=true
    }
    fileprivate func prepareMarginCache(_ n:Int) throws {
        guard cacheEnabled,phase == .inventory,!marginCachePrepared,(3...256).contains(n) else {
            throw OwnedEpochProjector.Failure("cache_margin_phase",fatal:true)
        }
        try cacheReservation(copies:(15*n+1)/2+32,visits:32*n+64);marginCachePrepared=true
    }
    fileprivate func cachedHistorySearch(_ count:Int) throws {
        guard (0...8).contains(count) else {throw OwnedEpochProjector.Failure("cache_history_shape",fatal:true)}
        if count<=Self.limits[K.historyLookup.rawValue]-used[K.historyLookup.rawValue] {
            used[K.historyLookup.rawValue]+=count
        } else {
            for _ in 0..<count {try debit(.historyLookup)}
        }
    }
    fileprivate func cachedScalarExpressions(_ count:Int) throws {
        guard (0...11).contains(count) else {throw OwnedEpochProjector.Failure("cache_expression_shape",fatal:true)}
        if count<=Int.max/4-intervals,2*count<=Int.max/4-singletons {
            intervals+=count;singletons+=2*count
        } else {
            for _ in 0..<count {try expression(intervals:1,singletons:2)}
        }
    }
    fileprivate func cachedDistanceExpression() throws {try expression(intervals:2,singletons:0)}
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
    enum DirectPreparationState:Int {case none,reserved,ready}
    private(set) var directPreparationState=DirectPreparationState.none
    private(set) var directAdmittedOrdinary=0,directPriorOrdinary=0,directVertexCount=0
    private(set) var directOriginalSeedCount=0,directLateSeedCount=0,directHistoryCount=0
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION
    private(set) var safePrefixAdmitted=false
    private var safePrefixAttempted=false
    fileprivate func reserveFinalSafePrefix(_ n:Int,_ h:Int) throws -> Bool {
        guard phase == .sweeps,activeSweep==32,(1...4).contains(checkpointOrdinal),!safePrefixAttempted,
              (3...256).contains(n),(1...128).contains(h) else {
            throw OwnedEpochProjector.Failure("prefix_attempt_state",fatal:true)
        }
        safePrefixAttempted=true
        guard safePrefixAdmitted,directPreparationState == .ready,sampledState==0 else {return false}
        // Atomic optional bundle plus the unchanged final-screen/selected tail.
        // Do not consume mandatory tail credit to make an optional path fit.
        func room(_ k:K,_ count:Int)->Bool {count<=effectiveLimit(k)-used[k.rawValue]}
        guard room(.checkpoint,6*n+2*h+64),room(.domain,n),room(.screen,1),room(.representation,2),
              room(.fallback,2*(n+n*n)),room(.narrow,n*(n-1)),room(.expiry,n*(n-1)),
              room(.overlap,2*(max(256,8*n)*8+1)),room(.screenVertices,48*n),room(.containment,2*n),
              room(.sortCalls,4),room(.sortSlots,2*(n+max(256,8*n))),room(.copies,22*n+18),room(.trace,272),
              1048576+160*n<=Int.max/4-ordinary,
              1048576+160*n<=scalarAdmission-ordinary,
              Int.max/4+5*n+14*h<=Int.max/4-intervals,
              Int.max/4+4*n+12*h<=Int.max/4-singletons else {return false}
        // Counters remain spent if the pure arithmetic selector is unavailable.
        try debit(.copies,2*n,ordinary:1048576,intervals:Int.max/4,singletons:Int.max/4)
        try debit(.trace,64) // bounded typed prefix diagnostic, before allocation
        return true
    }
#endif
#if BALLOON_OWNED_FORCING_COMPONENT_ADMISSION
    private var firstForcingScoutReserved=false
    private var forcingCandidateCapacity=0,forcingBroadDebits=0,forcingNarrowDebits=0
    func reserveFirstForcingScout(vertexCount n:Int,historyCount h:Int) throws -> Bool {
        guard !firstForcingScoutReserved,!started,!completed,phase == .metadata,
              directPreparationState == .none,sampledState==0,(3...256).contains(n),(0...128).contains(h) else {
            throw OwnedEpochProjector.Failure("forcing_scout_state",fatal:true)
        }
        let pairCount=n*(n-1)/2,candidates=18*pairCount
        // N<=256 bounds boxes and contact enumeration to a finite source-sized mesh.
        // Reserve the actual bounded copy graph; broad/narrow checks are measured
        // as counters and are not a hard feature cutoff.
        let scoutCopies=5*n+4*h+256
        guard OwnedScheduledObstructions.copyAdmission(n:n,h:h,used:used[K.copies.rawValue],limit:effectiveLimit(.copies)) else {return false}
        try debit(.copies,scoutCopies,ordinary:32*pairCount+2048*n)
        forcingCandidateCapacity=candidates
        firstForcingScoutReserved=true
        return true

    }
    func chargeForcingScoutCandidate(narrow:Bool) throws {
        guard firstForcingScoutReserved,!started,!completed,phase == .metadata,
              directPreparationState == .reserved,scalarState==1,scalarSetupOrdinary==128,
              scalarAdmission==directAdmittedOrdinary,ordinary<=directAdmittedOrdinary,
              (narrow ? forcingNarrowDebits:forcingBroadDebits)<forcingCandidateCapacity else {
            throw OwnedEpochProjector.Failure("forcing_staged_admission",fatal:true)
        }
        // The loops are bounded by n<=256 and 17 scheduled poses. Keep per-path
        // counts for diagnostics without turning this finite scan into a feature gate.
        if narrow {forcingNarrowDebits+=1}else{forcingBroadDebits+=1}
    }

#endif
    private func reserveDirect(vertexCount n:Int,originalSeedCount:Int,lateSeedCount:Int,historyCount:Int) throws {
        guard !started,!completed,phase == .metadata,directPreparationState == .none,sampledState==0,
              (3...256).contains(n),(1...8).contains(originalSeedCount),(0...1).contains(lateSeedCount),
              (0...128).contains(historyCount) else {throw OwnedEpochProjector.Failure("direct_preparation_order_or_shape",fatal:true)}
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION
        let canAdmitPrefix=ordinary<=Int.max/4-(258850944+1048576)
        let remaining=258850944+(canAdmitPrefix ? 1048576:0)
#else
        let remaining=258850944
#endif
        guard ordinary<=Int.max/4-remaining else {throw OwnedEpochProjector.Failure("direct_ordinary_capacity",fatal:true)}
        let admission=ordinary+remaining
        try reserveScalarSetup(admission)
        directPriorOrdinary=ordinary;directAdmittedOrdinary=admission;directVertexCount=n
        directOriginalSeedCount=originalSeedCount;directLateSeedCount=lateSeedCount;directHistoryCount=historyCount
        directPreparationState = .reserved
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION
        safePrefixAdmitted=canAdmitPrefix
#endif
    }
    func reserveDirectPreparation(vertexCount:Int,originalSeedCount:Int,lateSeedCount:Int,historyCount:Int) throws {
        guard budget != nil,authorityCalls==1,earlyProbeMetadataVisits==16384 else {
            throw OwnedEpochProjector.Failure("direct_live_authority",fatal:true)
        }
        try reserveDirect(vertexCount:vertexCount,originalSeedCount:originalSeedCount,lateSeedCount:lateSeedCount,historyCount:historyCount)
    }
    func reserveDirectPreparationForControls(vertexCount:Int,originalSeedCount:Int,lateSeedCount:Int,historyCount:Int) throws {
        guard budget==nil else {throw OwnedEpochProjector.Failure("direct_control_state",fatal:true)}
        try reserveDirect(vertexCount:vertexCount,originalSeedCount:originalSeedCount,lateSeedCount:lateSeedCount,historyCount:historyCount)
    }
    private func finishDirect(support:[Int],caps:[SoftBalloon.RestorationCapCheck]) throws {
        guard !started,directPreparationState == .reserved,sampledState==0,
              !support.isEmpty,support.count<=directVertexCount,caps.count==directVertexCount,
              ordinary<=directAdmittedOrdinary else {throw OwnedEpochProjector.Failure("direct_readiness_shape",fatal:true)}
        try debit(.support,support.count+caps.count)
        for k in support.indices {
            guard (0..<directVertexCount).contains(support[k]),k==0 || support[k-1]<support[k] else {
                throw OwnedEpochProjector.Failure("direct_readiness_support",fatal:true)
            }
        }
        for i in caps.indices {
            let cap=caps[i]
            guard cap.edge==i,(0..<directVertexCount).contains(cap.successor),cap.valid else {
                throw OwnedEpochProjector.Failure("direct_readiness_cap_shape",fatal:true)
            }
            guard cap.accepted,(!cap.isPrimary || cap.candidateLength<=cap.sourceCap) else {
                throw OwnedEpochProjector.Failure("direct_epoch_cap_\(i)")
            }
        }
        directPreparationState = .ready
    }
    func finishDirectPreparation(support:[Int],caps:[SoftBalloon.RestorationCapCheck]) throws {
        guard budget != nil,authorityCalls==1,earlyProbeMetadataVisits==16384 else {
            throw OwnedEpochProjector.Failure("direct_live_authority",fatal:true)
        }
        try finishDirect(support:support,caps:caps)
    }
    func finishDirectPreparationForControls(support:[Int],caps:[SoftBalloon.RestorationCapCheck]) throws {
        guard budget==nil else {throw OwnedEpochProjector.Failure("direct_control_state",fatal:true)}
        try finishDirect(support:support,caps:caps)
    }
#endif
    // Separate accounting, same fixed global ledger and one private invocation.
    enum SampleKernel:Int,CaseIterable {case initialSetup,finalSetup,center,edgeCache,historyRow,preliminaryPair,outsideDomain,pair}
    static let sampledCopyLimit=Int.max/4
    private(set) var sampledCopies=0,sampledState=0,sampledPreliminaryCount=0,sampledAdmittedOrdinary=0,sampledPriorOrdinary=0
    private(set) var sampledCounts=[Int]()
    private(set) var sampledSetupIntervals=0,sampledSetupSingletons=0
    private(set) var sampledTraceEnabled=false
    private(set) var sampledSummary:[String:Int]=[:]
    func enableSampledTraceForControls() throws {
        guard budget==nil,!started,sampledState==0,!sampledTraceEnabled else {throw OwnedEpochProjector.Failure("sample_trace_state",fatal:true)}
        sampledTraceEnabled=true
    }
    fileprivate func beginSampled(_ n:Int) throws {
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
        guard directPreparationState == .none else {throw OwnedEpochProjector.Failure("direct_sampled_exclusive",fatal:true)}
#endif
        guard !started,!completed,phase == .metadata,sampledState==0,(budget==nil || authorityCalls==1) else {
            throw OwnedEpochProjector.Failure("sampled_order",fatal:true)
        }
        let copies=14*n+256
        guard (3...256).contains(n),copies<=Self.sampledCopyLimit-sampledCopies,
              131072<=Int.max/4-ordinary,Int.max/4<=Int.max/4-intervals,Int.max/4<=Int.max/4-singletons else {
            throw OwnedEpochProjector.Failure("work_sample_initialSetup",fatal:true)
        }
        sampledPriorOrdinary=ordinary;sampledCopies+=copies;ordinary+=131072;intervals+=Int.max/4;singletons+=Int.max/4
        sampledCounts=Array(repeating:0,count:SampleKernel.allCases.count);sampledCounts[0]=1;sampledState=1
    }
    fileprivate func sample(_ k:SampleKernel,copies:Int=0) throws {
        let specification:(Int,Int,Int,Int)
        switch k {
        case .initialSetup,.finalSetup: specification=(1,Int.max/4,Int.max/4,Int.max/4)
        case .center: specification=(32,Int.max/4,0,0)
        case .edgeCache: specification=(Int.max/4,Int.max/4,0,0)
        case .historyRow: specification=(Int.max/4,Int.max/4,Int.max/4,Int.max/4)
        case .preliminaryPair: specification=(Int.max/4,Int.max/4,0,0)
        case .outsideDomain: specification=(Int.max/4,Int.max/4,Int.max/4,Int.max/4)
        case .pair: specification=(Int.max/4,192,0,0)
        }
        let (cap,a,e,t)=specification
        guard sampledState==1,copies>=0,sampledCounts[k.rawValue]<cap,
              copies<=Self.sampledCopyLimit-sampledCopies,a<=Int.max/4-ordinary,
              e<=Int.max/4-intervals,t<=Int.max/4-singletons,
              k != .pair || sampledAdmittedOrdinary>0 else {throw OwnedEpochProjector.Failure("work_sample_\(k)",fatal:true)}
        sampledCounts[k.rawValue]+=1;sampledCopies+=copies;ordinary+=a;intervals+=e;singletons+=t
    }
    fileprivate func sampleCandidateCopy() throws {
        guard sampledState==1,3<=Self.sampledCopyLimit-sampledCopies else {throw OwnedEpochProjector.Failure("work_sample_copies",fatal:true)}
        sampledCopies+=3
    }
    fileprivate func sampleSetupGraph(intervals e:Int,singletons t:Int) throws {
        guard sampledState==1,e>=0,t>=0,e<=Int.max/4-sampledSetupIntervals,t<=Int.max/4-sampledSetupSingletons else {
            throw OwnedEpochProjector.Failure("sample_setup_graph",fatal:true)
        }
        sampledSetupIntervals+=e;sampledSetupSingletons+=t
    }
    fileprivate func admitSampled(_ count:Int) throws {
        guard sampledState==1,sampledAdmittedOrdinary==0,let total=OwnedEpochProjector.sampledOrdinaryAdmission(pairCount:count),
              total<=Int.max/4-sampledPriorOrdinary else {
            throw OwnedEpochProjector.Failure("sample_guidance_ordinary_capacity",fatal:true)
        }
        sampledPreliminaryCount=count;sampledAdmittedOrdinary=total+sampledPriorOrdinary
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
        if budget != nil {try prepareScalarFilterSetup()}
#endif
    }
    fileprivate func sampledClassified(_ summary:[String:Int]) throws {
        guard sampledState==1,sampledAdmittedOrdinary>0,summary.count<=16 else {throw OwnedEpochProjector.Failure("sampled_classification_order",fatal:true)}
        sampledSummary=summary;sampledState=2
    }
    func finishSampledPreparation() throws {
        guard sampledState==2,!started else {throw OwnedEpochProjector.Failure("sampled_finalization_order",fatal:true)}
        sampledState=3
    }
    // Fixed-limit pre-exhaustion only, matching existing value-ledger controls.
    func chargeSampledCopiesForControls(_ count:Int) throws {
        guard budget==nil,!started,sampledState==0,count>=0,count<=Self.sampledCopyLimit-sampledCopies else {
            throw OwnedEpochProjector.Failure("sample_copy_control_state",fatal:true)
        }
        sampledCopies+=count
    }
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
    // Explicit administrative exception: initialization is spent even if admission never succeeds.
    static let scalarAdministrativeLimit=Int.max/4
    private(set) var scalarAdministrativeExpressions=256,scalarAdministrativePairCount=0
    private(set) var scalarAdministrativePrepared=false
    fileprivate func reserveScalarAdministrative(_ pairs:Int) throws {
        guard !scalarAdministrativePrepared,(0...32640).contains(pairs) else {
            throw OwnedEpochProjector.Failure("scalar_administrative_state",fatal:true)
        }
        let total=256+1536*pairs
        guard total<=Self.scalarAdministrativeLimit else {
            throw OwnedEpochProjector.Failure("scalar_administrative_capacity",fatal:true)
        }
        scalarAdministrativeExpressions=total;scalarAdministrativePairCount=pairs;scalarAdministrativePrepared=true
    }
    func prepareScalarAdministrativeForControls(pairCount:Int) throws {
        guard budget==nil,!started else {throw OwnedEpochProjector.Failure("scalar_control_state",fatal:true)}
        try reserveScalarAdministrative(pairCount)
    }
    // Original logical counters remain untouched; these are additional spent reservations.
    private(set) var scalarSetupOrdinary=0,scalarFilterOrdinary=0,scalarAdmission=0
    private(set) var scalarAttempts=0,scalarAttemptLimit=0,scalarState=0
    private(set) var scalarCombinedOrdinary=0
    private var scalarReconciled=false,scalarReconciliationValid=true
    fileprivate private(set) var scalarRunRequested=false
    func requestScalarFiltering() throws {
        guard scalarSetupOrdinary==128,scalarState==1,!scalarRunRequested else {
            throw OwnedEpochProjector.Failure("scalar_setup_required",fatal:true)
        }
        scalarRunRequested=true
    }
    func prepareScalarFilterSetup() throws {
        guard budget != nil,sampledState==1,sampledPriorOrdinary==0 else {
            throw OwnedEpochProjector.Failure("scalar_live_setup_state",fatal:true)
        }
        try reserveScalarSetup(sampledAdmittedOrdinary)
    }
    // Synthetic value accounting only. This cannot supply owner/admission authority.
    func prepareScalarFilterForControls(admittedOrdinary:Int) throws {
        guard budget==nil,!started else {throw OwnedEpochProjector.Failure("scalar_control_state",fatal:true)}
        try reserveScalarSetup(admittedOrdinary)
    }
    private func reserveScalarSetup(_ admission:Int) throws {
        guard scalarState==0,!started,admission>=ordinary,admission>0,admission<=Int.max/4 else {
            throw OwnedEpochProjector.Failure("scalar_setup_capacity",fatal:true)
        }
        scalarSetupOrdinary=128;scalarAdmission=admission;scalarState=1
    }
    fileprivate func selectScalarFilter(_ pairs:Int) throws -> Bool {
        guard scalarState==1,scalarSetupOrdinary==128,(0...32640).contains(pairs) else {
            throw OwnedEpochProjector.Failure("scalar_selection_state",fatal:true)
        }
        scalarState=2
        let attempts=64*pairs,required=96*attempts
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION
        var available=Int.max/4-scalarAdmission-scalarSetupOrdinary
        if safePrefixAdmitted,required>available,required<=available+1048576 {
            // Preserve the old scalar route. Relinquish only unspent optional
            // admission, before prefix work; never refund a spent work counter.
            guard !safePrefixAttempted,directPreparationState == .ready,
                  scalarAdmission==directAdmittedOrdinary,ordinary<=scalarAdmission-1048576 else {
                throw OwnedEpochProjector.Failure("prefix_filter_admission_state",fatal:true)
            }
            safePrefixAdmitted=false
            scalarAdmission-=1048576;directAdmittedOrdinary-=1048576
            available+=1048576
        }
#else
        let available=Int.max/4-scalarAdmission-scalarSetupOrdinary
#endif
        guard pairs>0,required<=available else {return false}
        scalarAttemptLimit=attempts;scalarFilterOrdinary=required;scalarState=3;return true
    }
    fileprivate func scalarAttempt() throws {
        guard scalarState==3,scalarAttempts<scalarAttemptLimit else {
            throw OwnedEpochProjector.Failure("scalar_attempt_capacity",fatal:true)
        }
        scalarAttempts+=1
    }
    func reconcileScalarFilter() -> Bool {
        if scalarReconciled {return scalarReconciliationValid}
        scalarReconciled=true
        let extra=scalarSetupOrdinary+scalarFilterOrdinary,obligation=scalarAdmission+extra
        scalarCombinedOrdinary=ordinary+extra
        scalarReconciliationValid=scalarState==0 || (ordinary<=scalarAdmission
            && scalarCombinedOrdinary<=obligation && obligation<=Int.max/4)
        return scalarReconciliationValid
    }
#endif
    let budget:ObjectIdentifier?
    var observation:OwnedEpochProjectorBenchmarkObservation.Ticket?
    private(set) var used=Array(repeating:0,count:K.allCases.count)
    private(set) var ordinary=0,intervals=0,singletons=0,authorityCalls=0,authorityVisits=0,massVisits=0,snapshotVisits=0
    enum Phase:Int {case metadata,validation,inventory,sweeps,selected}
    private(set) var phase=Phase.metadata,checkpointOrdinal=0,lastCheckpointValue=0
    private(set) var started=false,completed=false
    private(set) var activeSweep=0,activePairI = -1,activePairJ = -1,activeRowEdge = -1,activeRowVertex = -1
    fileprivate func sweep(_ value:Int) throws {
        guard phase == .sweeps,value==activeSweep+1,value<=32 else {throw OwnedEpochProjector.Failure("sweep_order",fatal:true)}
        activeSweep=value
    }
    fileprivate func checkpoint(_ value:Int) throws {
        guard (value==0 && phase == .validation && checkpointOrdinal==0) ||
            (phase == .sweeps && value==activeSweep && value>0 && value<=32 && value%8==0 &&
             value>lastCheckpointValue && checkpointOrdinal<=4) else {
            throw OwnedEpochProjector.Failure("checkpoint_order",fatal:true)
        }
        checkpointOrdinal+=1;lastCheckpointValue=value
    }
    fileprivate func inventory() throws {
        guard phase == .validation,checkpointOrdinal==1 else {throw OwnedEpochProjector.Failure("inventory_order",fatal:true)}
        phase = .inventory
    }
    fileprivate func beginSweeps() throws {
        guard phase == .inventory else {throw OwnedEpochProjector.Failure("sweep_phase",fatal:true)}
        phase = .sweeps
    }
    fileprivate func selected() throws {
        guard phase == .sweeps,checkpointOrdinal>=2 else {throw OwnedEpochProjector.Failure("selected_order",fatal:true)}
        phase = .selected
    }
    func pair(_ i:Int,_ j:Int) {activePairI=i;activePairJ=j}
    func row(_ e:Int,_ v:Int) {activeRowEdge=e;activeRowVertex=v}
    init(valueOnly:Bool=true,budget:ObjectIdentifier?=nil) {self.budget=valueOnly ? nil:budget}
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
    func debit(_ k:K,_ n:Int=1,ordinary a:Int=0,intervals e:Int=0,singletons t:Int=0) throws {
        guard n>=0,a>=0,e>=0,t>=0,n<=effectiveLimit(k)-used[k.rawValue],
              a<=Int.max/4-ordinary,e<=Int.max/4-intervals,t<=Int.max/4-singletons else {
            throw OwnedEpochProjector.Failure("work_\(k)",fatal:true)
        }
        used[k.rawValue]+=n;ordinary+=a;intervals+=e;singletons+=t
    }
#else
    func debit(_ k:K,_ n:Int=1,ordinary a:Int=0,intervals e:Int=0,singletons t:Int=0) throws {
        guard n>=0,a>=0,e>=0,t>=0,n<=Self.limits[k.rawValue]-used[k.rawValue],
              a<=Int.max/4-ordinary,e<=Int.max/4-intervals,t<=Int.max/4-singletons else {
            throw OwnedEpochProjector.Failure("work_\(k)",fatal:true)
        }
        used[k.rawValue]+=n;ordinary+=a;intervals+=e;singletons+=t
    }
#endif
    fileprivate func screenReservation(_ n:Int) throws {
        guard (3...256).contains(n) else {throw OwnedEpochProjector.Failure("screen_shape",fatal:true)}
        let charges:[(K,Int)]=[(.screen,1),(.representation,2),(.fallback,2*(n+n*n)),(.narrow,n*(n-1)),
            (.expiry,n*(n-1)),(.overlap,2*(max(256,8*n)*8+1)),(.screenVertices,48*n),(.containment,2*n),
            (.sortCalls,4),(.sortSlots,2*(n+max(256,8*n))),(.copies,18*n+18)]
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
        guard charges.allSatisfy({$0.1<=effectiveLimit($0.0)-used[$0.0.rawValue]}) else {
            throw OwnedEpochProjector.Failure("work_screen_bundle",fatal:true)
        }
#else
        guard charges.allSatisfy({$0.1<=Self.limits[$0.0.rawValue]-used[$0.0.rawValue]}) else {
            throw OwnedEpochProjector.Failure("work_screen_bundle",fatal:true)
        }
#endif
        for (k,count) in charges {used[k.rawValue]+=count}
    }
    func expression(intervals e:Int,singletons t:Int) throws {
        guard e>=0,t>=0,e<=Int.max/4-intervals,t<=Int.max/4-singletons else {
            throw OwnedEpochProjector.Failure("work_expression",fatal:true)
        }
        intervals+=e;singletons+=t
    }
#if BALLOON_OWNED_EPOCH_PROJECTOR_EARLY_PROBE
    private(set) var earlyProbeMetadataVisits=0
    func adoptEarlyProbeMetadata(from source:ObjectIdentifier)->Bool {
        guard budget==source,earlyProbeMetadataVisits==0,authorityCalls==0,!started,phase == .metadata,
              authorityVisits+massVisits+snapshotVisits<=Int.max/4-16384 else {return false}
        earlyProbeMetadataVisits=16384;authorityVisits+=16384;return true
    }
#endif
    func authority(n:Int,h:Int) throws {
        guard (3...256).contains(n),(0...128).contains(h),authorityCalls<2,
              (authorityCalls==0 && phase == .metadata && !started) ||
                (authorityCalls==1 && phase == .selected && completed) else {
            throw OwnedEpochProjector.Failure("authority_shape",fatal:true)
        }
        let a=64*n+32*h+1024
        guard authorityVisits+massVisits+snapshotVisits<=Int.max/4-a else {
            throw OwnedEpochProjector.Failure("authority_work",fatal:true)
        }
        authorityVisits+=a;authorityCalls+=1
    }
    func wrapper(mass:Int=0,snapshot:Int=0) throws {
        guard mass>=0,snapshot>=0,mass<=2048-massVisits,snapshot<=2048-snapshotVisits,
              authorityVisits+massVisits+snapshotVisits<=Int.max/4-mass-snapshot else {
            throw OwnedEpochProjector.Failure("wrapper_work",fatal:true)
        }
        massVisits+=mass;snapshotVisits+=snapshot
    }
    func begin() throws {
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
        guard (budget==nil && sampledState==0 && directPreparationState == .none)
            || (sampledState==3 && directPreparationState == .none)
            || (sampledState==0 && directPreparationState == .ready) else {
            throw OwnedEpochProjector.Failure("direct_or_sampled_preparation_required",fatal:true)
        }
#else
        guard (budget==nil && sampledState==0) || sampledState==3 else {throw OwnedEpochProjector.Failure("sampled_preparation_required",fatal:true)}
#endif
#endif
        guard !started,!completed else {throw OwnedEpochProjector.Failure("reused_value_engine",fatal:true)}
        started=true;phase = .validation
    }
    func finish() {completed=true}
}

/// The production wrapper supplies authenticated snapshots. This internal seam is
/// also usable by value-only controls; neither inputs nor output are certificates.
enum OwnedEpochProjector {
    /// Builds the construction-only epoch schedule target. The raw target remains
    /// owned by the caller for physical, owner, correction and admission checks.
    /// Reserve scalar setup and per-vertex ordinary work before scale arithmetic,
    /// array mutation, or any per-vertex calculation. Sixteen ordinary units per
    /// vertex follows the existing schedule interpolation debit convention; the
    /// fixed setup reserve covers scale calculation, finite/range checks and loop
    /// control. Existing schedule/copy ceilings remain authoritative.
    static func constructionScheduleTarget(epoch:[Vector2],rawTarget:[Vector2],radius:Double,
        maximumRawDisplacement:Double,work:OwnedEpochProjectorWork) throws -> (target:[Vector2],scale:Double) {
        let n=epoch.count
        guard (3...256).contains(n),rawTarget.count==n,radius.isFinite,radius>0,
              maximumRawDisplacement.isFinite,maximumRawDisplacement>=0 else {
            throw Failure("schedule_target_scale_input",fatal:true)
        }
        guard maximumRawDisplacement>radius else {return (rawTarget,1)}

        let setupOrdinary=32,perVertexOrdinary=16
        // n is bounded above, so this multiplication and addition cannot overflow.
        try work.debit(.schedule,n,ordinary:setupOrdinary+perVertexOrdinary*n)
        try work.debit(.copies,n)

        let scale=(radius/maximumRawDisplacement)*(1-0x1p-20)
        guard scale.isFinite,scale>0,scale<1 else {
            throw Failure("schedule_target_scale_range",fatal:true)
        }
        var target=rawTarget
        for i in 0..<n {
            let point=epoch[i]+(rawTarget[i]-epoch[i])*scale
            guard point.x.isFinite,point.y.isFinite else {
                throw Failure("schedule_target_scale_nonfinite",fatal:true)
            }
            target[i]=point
        }
        return (target,scale)
    }
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
    /// Four fixed words. No component admission and no heap membership table.
    struct FlatSupport {
        let vertexCount:Int
        private(set) var words:(UInt64,UInt64,UInt64,UInt64)=(0,0,0,0)
        private(set) var count=0
        init(vertexCount:Int) throws {
            guard (3...256).contains(vertexCount) else {throw Failure("flat_support_vertex_count",fatal:true)}
            self.vertexCount=vertexCount
        }
        func contains(_ id:Int)->Bool {
            guard (0..<vertexCount).contains(id) else {return false}
            let bit=UInt64(1)<<UInt64(id & 63)
            switch id>>6 {case 0:return words.0 & bit != 0;case 1:return words.1 & bit != 0
            case 2:return words.2 & bit != 0;default:return words.3 & bit != 0}
        }
        mutating func add(_ ids:[Int],onlyIfTouching:Bool,work:OwnedEpochProjectorWork) throws -> Bool {
            // The whole <=4-ID kernel is charged before validation or mutation.
            try work.debit(.membership,64)
            guard (1...4).contains(ids.count) else {throw Failure("flat_support_arity",fatal:true)}
            var a:UInt64=0,b:UInt64=0,c:UInt64=0,d:UInt64=0,touching=false
            for id in ids {
                guard (0..<vertexCount).contains(id) else {throw Failure("flat_support_index",fatal:true)}
                touching = touching || contains(id)
                let bit=UInt64(1)<<UInt64(id & 63)
                switch id>>6 {case 0:a |= bit;case 1:b |= bit;case 2:c |= bit;default:d |= bit}
            }
            if onlyIfTouching && !touching {return false}
            a &= ~words.0;b &= ~words.1;c &= ~words.2;d &= ~words.3
            let added=a.nonzeroBitCount+b.nonzeroBitCount+c.nonzeroBitCount+d.nonzeroBitCount
            guard added<=vertexCount-count else {throw Failure("flat_support_capacity",fatal:true)}
            words.0 |= a;words.1 |= b;words.2 |= c;words.3 |= d;count+=added
            return added != 0
        }
        /// Caller owns one full-N support scan debit before this bounded buffer.
        func values()->[Int] {
            var result=[Int]();result.reserveCapacity(vertexCount)
            for id in 0..<vertexCount where contains(id) {result.append(id)}
            return result
        }
    }
#endif
    typealias I=SoftBalloon.RestorationInterval
    typealias Envelope=SelectedHoleVirtualPartitionAdmissibility.EndpointEnvelope
    struct Failure:Error,CustomStringConvertible {
        let reason:String,fatal:Bool
        init(_ reason:String,fatal:Bool=false) {self.reason=reason;self.fatal=fatal}
        var description:String {reason}
    }
#if BALLOON_OWNED_EPOCH_PROJECTOR_SAMPLED_SUPPORT
    struct GuidanceInput {
        let epoch:[Vector2],entry:[Vector2],anchor:[Vector2],target:[Vector2]
        let next:[Int],previous:[Int],history:[SoftBalloon.RestorationPair]
        let correctionLimit:Double
    }
    /// Value metadata only. The live wrapper supplies its actual counters; this
    /// struct is neither an authenticated owner nor permission to reset Work.
    struct GuidanceContext {let originalSeedCount:Int,historyPasses:Int,haloCoreCount:Int}
    struct GuidancePair:Equatable {
        let i:Int,j:Int
        var doubleMask=0,floatMask=0,historyMask=0
        let historyRange:Int
    }
    struct GuidanceOutput {
        let newSeeds:[SoftBalloon.RestorationPairKey],support:[Int],groups:[[Int]],newHaloCore:[Int]
        let preliminaryPairCount:Int,historyPasses:Int,doublePairCount:Int,floatPairCount:Int,historyPairCount:Int
        let trace:[GuidancePair]?
    }
    static func requireSampledPromotedCap(_ cap:SoftBalloon.RestorationCapCheck,wasPrimary:Bool) throws {
        guard cap.valid else {throw Failure("cap_provenance",fatal:true)}
        if cap.isPrimary && !wasPrimary && cap.candidateLength>cap.sourceCap {throw Failure("sample_promoted_epoch_cap_\(cap.edge)")}
    }
    static func sampledOrdinaryAdmission(pairCount:Int)->Int? {
        guard (0...32640).contains(pairCount) else {return nil}
        let (variable,overflow)=pairCount.multipliedReportingOverflow(by:3072)
        guard !overflow else {return nil}
        let (total,overflow2)=Int(261992576).addingReportingOverflow(variable)
        return !overflow2 ? total:nil
    }
    private struct SampleBox {
        var lx:Double,ux:Double,ly:Double,uy:Double
        init(_ p:Vector2) {lx=p.x;ux=p.x;ly=p.y;uy=p.y}
        init(lx:Double,ux:Double,ly:Double,uy:Double) {self.lx=lx;self.ux=ux;self.ly=ly;self.uy=uy}
        mutating func include(_ p:Vector2) {lx=min(lx,p.x);ux=max(ux,p.x);ly=min(ly,p.y);uy=max(uy,p.y)}
        func separated(_ b:SampleBox)->Bool {ux<b.lx || b.ux<lx || uy<b.ly || b.uy<ly}
        func contains(_ p:Vector2)->Bool {p.x>=lx && p.x<=ux && p.y>=ly && p.y<=uy}
        var valid:Bool {lx.isFinite && ux.isFinite && ly.isFinite && uy.isFinite && lx<=ux && ly<=uy}
    }
    private struct SampleEdge {
        let origin:Vector2,vector:Vector2,length:Double,threshold:Double,box:SampleBox
        init(_ a:Vector2,_ b:Vector2,_ tau:Double) throws {
            origin=a;vector=b-a;length=vector.length;threshold=tau*length
            box=SampleBox(lx:min(a.x,b.x)-tau,ux:max(a.x,b.x)+tau,ly:min(a.y,b.y)-tau,uy:max(a.y,b.y)+tau)
            guard OwnedEpochProjector.finite(vector),length.isFinite,threshold.isFinite,box.valid else {throw Failure("sample_edge_nonfinite",fatal:true)}
        }
        func point(_ p:Vector2,_ tau:Double) throws -> (Double,Bool) {
            let offset=p-origin,z=vector.cross(offset)
            guard OwnedEpochProjector.finite(offset),z.isFinite else {throw Failure("sample_contact_nonfinite",fatal:true)}
            if length==0 {
                let distance=offset.length
                guard distance.isFinite else {throw Failure("sample_contact_nonfinite",fatal:true)}
                return (z,distance<=tau)
            }
            return (z,abs(z)<=threshold && box.contains(p))
        }
    }
    private static func sampleContact(_ i:Int,_ j:Int,_ q:[Vector2],_ next:[Int],_ edges:[SampleEdge],_ tau:Double) throws -> Bool {
        // Exact source onSegment order; proper crossing shares identical cross operands.
        let a=try edges[j].point(q[i],tau),b=try edges[j].point(q[next[i]],tau)
        let c=try edges[i].point(q[j],tau),d=try edges[i].point(q[next[j]],tau)
        return a.1 || b.1 || c.1 || d.1 ||
            (((c.0<0 && d.0>0) || (c.0>0 && d.0<0)) && ((a.0<0 && b.0>0) || (a.0>0 && b.0<0)))
    }
    private static func sampleRange(_ q:[Vector2],_ next:[Int],_ tau:Double)->Bool {
        for i in q.indices {
            let a=q[i],b=q[next[i]],m=max(abs(a.x),abs(a.y),abs(b.x),abs(b.y),tau)
            let dx=abs(b.x-a.x),dy=abs(b.y-a.y)
            if !(m<=1e100 && (m==0 || m>=1e-100) &&
                 (dx==0 || (dx>=1e-100 && dx<=1e100)) && (dy==0 || (dy>=1e-100 && dy<=1e100))) {return false}
        }
        return true
    }
    private static func sampleHullEdges(_ boxes:[SampleBox],_ next:[Int],_ tau:Double) throws -> [SampleBox] {
        var result=[SampleBox]();result.reserveCapacity(boxes.count)
        for i in boxes.indices {
            let a=boxes[i],b=boxes[next[i]]
            let box=SampleBox(lx:(min(a.lx,b.lx)-tau).nextDown,ux:(max(a.ux,b.ux)+tau).nextUp,
                ly:(min(a.ly,b.ly)-tau).nextDown,uy:(max(a.uy,b.uy)+tau).nextUp)
            guard box.valid else {throw Failure("sample_hull_nonfinite",fatal:true)};result.append(box)
        }
        return result
    }
    private struct SampleHistoryRange {let i:Int,j:Int,begin:Int,end:Int;var candidate = -1}
    static func sampledGuidance(input x:GuidanceInput,support:inout SoftBalloon.OwnedLocalContactSupport,
        context:GuidanceContext,work w:OwnedEpochProjectorWork) throws -> GuidanceOutput {
        let n=x.epoch.count,h=x.history.count,tau=PreparedApprovedHoleGeometry.lengthTolerance
        guard (3...256).contains(n),x.entry.count==n,x.anchor.count==n,x.target.count==n,x.next.count==n,x.previous.count==n,
              h<=128,!x.correctionLimit.isNaN,x.correctionLimit>0,support.vertexCount==n,support.aggregate24,
              (1...2).contains(support.groups.count),(1...8).contains(context.originalSeedCount),
              (2...27).contains(context.historyPasses),(1...24).contains(context.haloCoreCount) else {throw Failure("sample_input_shape",fatal:true)}
        try w.beginSampled(n)
        var initial=[Bool](repeating:false,count:n),initialIDs=[Int]();initialIDs.reserveCapacity(24)
        for i in 0..<n {
            guard finite(x.epoch[i]),finite(x.entry[i]),finite(x.anchor[i]),finite(x.target[i]),
                  (0..<n).contains(x.next[i]),(0..<n).contains(x.previous[i]),
                  x.previous[x.next[i]]==i,x.next[x.previous[i]]==i else {throw Failure("sample_input_values",fatal:true)}
            if support.groups.contains(where:{$0.contains(i)}) {initial[i]=true;initialIDs.append(i)}
        }
        guard !initialIDs.isEmpty,initialIDs.count<=24 else {throw Failure("sample_support_shape",fatal:true)}
        for row in x.history {
            guard [row.i,row.j,row.edge,row.a,row.b].allSatisfy({(0..<n).contains($0)}),row.i<row.j,
                  row.sign==1 || row.sign == -1,
                  (row.edge==row.i && row.a==row.j && row.b==x.next[row.j]) ||
                    (row.edge==row.j && row.a==row.i && row.b==x.next[row.i]),
                  row.i != x.next[row.j],row.j != x.next[row.i],x.next[row.i] != x.next[row.j] else {throw Failure("sample_history_shape",fatal:true)}
        }
        let radius=min(0.01,x.correctionLimit)
        try w.sampleSetupGraph(intervals:1,singletons:2)
        let radius2=try (I(radius)*I(radius)).lo
        var universal=[SampleBox]();universal.reserveCapacity(n)
        var rawHull=[SampleBox]();rawHull.reserveCapacity(n)
        var floatHull=[SampleBox]();floatHull.reserveCapacity(n)
        for i in 0..<n {
            let p=x.epoch[i]
            try w.sampleSetupGraph(intervals:4,singletons:8)
            var lx=try (I(p.x)-I(radius)).lo,ux=try (I(p.x)+I(radius)).hi
            var ly=try (I(p.y)-I(radius)).lo,uy=try (I(p.y)+I(radius)).hi
            if x.correctionLimit.isFinite {
                for old in [x.entry[i],x.anchor[i]] {
                    try w.sampleSetupGraph(intervals:4,singletons:8)
                    lx=max(lx,try (I(old.x)-I(x.correctionLimit)).lo);ux=min(ux,try (I(old.x)+I(x.correctionLimit)).hi)
                    ly=max(ly,try (I(old.y)-I(x.correctionLimit)).lo);uy=min(uy,try (I(old.y)+I(x.correctionLimit)).hi)
                }
            }
            let box=SampleBox(lx:lx,ux:ux,ly:ly,uy:uy)
            guard box.valid,max(abs(lx),abs(ux),abs(ly),abs(uy))<=16 else {throw Failure("sample_coordinate_scale")}
            universal.append(box);rawHull.append(SampleBox(p))
        }
        func pose(_ k:Int) throws -> [Vector2] {
            if k==16 {return x.target}
            var q=[Vector2]();q.reserveCapacity(n)
            for i in 0..<n {
                let p=x.epoch[i]+(x.target[i]-x.epoch[i])*(Double(k)/16)
                guard finite(p) else {throw Failure("sample_pose_nonfinite",fatal:true)};q.append(p)
            }
            return q
        }
        var hullUsable=true
        for k in 1...16 {
            try w.sample(.center,copies:8*n+32)
            let q=try pose(k),f=try SelectedHoleVirtualPartitionAdmissibility.centeredFloat(q)
            hullUsable=sampleRange(q,x.next,tau) && sampleRange(f,x.next,tau) && hullUsable
            if k==1 {for p in f {floatHull.append(SampleBox(p))}}
            for i in 0..<n {
                floatHull[i].include(f[i])
                if initial[i] {continue}
                try w.sample(.outsideDomain)
                let dx=try I(q[i].x)-I(x.epoch[i].x),dy=try I(q[i].y)-I(x.epoch[i].y)
                let distance=try dx*dx+dy*dy,a=(q[i]-x.entry[i]).length,b=(q[i]-x.anchor[i]).length
                guard distance.hi<=radius2,a.isFinite,b.isFinite,a<=x.correctionLimit,b<=x.correctionLimit,
                      universal[i].contains(q[i]) else {throw Failure("outside_schedule_domain")}
                rawHull[i].include(q[i])
            }
        }
        try w.sample(.finalSetup,copies:14*n+256)
        let rawEdges=try sampleHullEdges(rawHull,x.next,tau),floatEdges=try sampleHullEdges(floatHull,x.next,tau)
        var historyOrder=[Int]();historyOrder.reserveCapacity(h)
        for index in x.history.indices {
            let r=x.history[index]
            if !initial[r.i] && !initial[x.next[r.i]] && !initial[r.j] && !initial[x.next[r.j]] {historyOrder.append(index)}
        }
        // Stable bounded merge: <=7 passes/896 ordinal writes, no comparator
        // sort implementation assumption or per-candidate historical rescan.
        var historyScratch=Array(repeating:0,count:historyOrder.count),width=1
        while width<historyOrder.count {
            var start=0
            while start<historyOrder.count {
                let middle=min(start+width,historyOrder.count),end=min(start+2*width,historyOrder.count)
                var left=start,right=middle,out=start
                while out<end {
                    let takeLeft:Bool
                    if right==end {takeLeft=true}
                    else if left==middle {takeLeft=false}
                    else {
                        let a=x.history[historyOrder[left]],b=x.history[historyOrder[right]]
                        takeLeft=a.i<b.i || (a.i==b.i && a.j<=b.j)
                    }
                    if takeLeft {historyScratch[out]=historyOrder[left];left+=1}
                    else {historyScratch[out]=historyOrder[right];right+=1}
                    out+=1
                }
                start=end
            }
            swap(&historyOrder,&historyScratch);width*=2
        }
        var ranges=[SampleHistoryRange]();ranges.reserveCapacity(h)
        var begin=0
        while begin<historyOrder.count {
            let r=x.history[historyOrder[begin]];var end=begin+1
            while end<historyOrder.count {
                let b=x.history[historyOrder[end]];if r.i != b.i || r.j != b.j {break};end+=1
            }
            ranges.append(.init(i:r.i,j:r.j,begin:begin,end:end));begin=end
        }
        var candidates=[GuidancePair]();candidates.reserveCapacity(4096);var cursor=0,omitted=0
        for i in 0..<n {for j in (i+1)..<n {
            try w.sample(.preliminaryPair)
            if i==x.next[j] || x.next[i]==j || x.next[i]==x.next[j] ||
                initial[i] || initial[x.next[i]] || initial[j] || initial[x.next[j]] {continue}
            while cursor<ranges.count && (ranges[cursor].i<i || (ranges[cursor].i==i && ranges[cursor].j<j)) {cursor+=1}
            let range=cursor<ranges.count && ranges[cursor].i==i && ranges[cursor].j==j ? cursor:-1
            if hullUsable,range<0,rawEdges[i].separated(rawEdges[j]),floatEdges[i].separated(floatEdges[j]) {omitted+=1;continue}
            guard candidates.count<n*(n-1)/2 else {throw Failure("preliminary_pair_capacity",fatal:true)}
            try w.sampleCandidateCopy()
            if range>=0 {ranges[range].candidate=candidates.count}
            candidates.append(.init(i:i,j:j,historyRange:range))
        }}
        guard ranges.allSatisfy({$0.candidate>=0}) else {throw Failure("sample_history_inventory",fatal:true)}
        try w.admitSampled(candidates.count)
        for k in 1...16 {
            try w.sample(.center,copies:8*n+32)
            let q=try pose(k),f=try SelectedHoleVirtualPartitionAdmissibility.centeredFloat(q)
            var raw=[SampleEdge](),represented=[SampleEdge]();raw.reserveCapacity(n);represented.reserveCapacity(n)
            for i in 0..<n {
                try w.sample(.edgeCache,copies:12)
                raw.append(try SampleEdge(q[i],q[x.next[i]],tau));represented.append(try SampleEdge(f[i],f[x.next[i]],tau))
            }
            for index in candidates.indices {
                try w.sample(.pair)
                let i=candidates[index].i,j=candidates[index].j,bit=1<<(k-1)
                if try sampleContact(i,j,q,x.next,raw,tau) {candidates[index].doubleMask |= bit}
                if try sampleContact(i,j,f,x.next,represented,tau) {candidates[index].floatMask |= bit}
            }
            for range in ranges {
                for p in range.begin..<range.end {
                    let row=x.history[historyOrder[p]]
                    for v in [row.a,row.b] {
                        try w.sample(.historyRow)
                        let a=q[row.edge],b=q[x.next[row.edge]],p=q[v]
                        let ax=try I(a.x),ay=try I(a.y),bx=try I(b.x),by=try I(b.y),px=try I(p.x),py=try I(p.y)
                        let z=try (bx-ax)*(py-ay)-(by-ay)*(px-ax)
                        if row.sign>0 ? z.lo<0:z.hi>0 {candidates[range.candidate].historyMask |= 1<<(k-1)}
                    }
                }
            }
        }
        var failures=0,dc=0,fc=0,hc=0
        for c in candidates {
            if c.doubleMask != 0 {dc+=1};if c.floatMask != 0 {fc+=1};if c.historyMask != 0 {hc+=1}
            if c.doubleMask != 0 || c.floatMask != 0 || c.historyMask != 0 {failures+=1}
        }
        guard context.originalSeedCount+failures<=8 else {throw Failure("sample_seed_capacity",fatal:true)}
        var seeds=[SoftBalloon.RestorationPairKey]();seeds.reserveCapacity(8)
        for c in candidates where c.doubleMask != 0 || c.floatMask != 0 || c.historyMask != 0 {
            seeds.append(.init(i:c.i,j:c.j))
            try w.debit(.support,4);try w.debit(.membership,64)
            _ = try support.add([c.i,x.next[c.i],c.j,x.next[c.j]],onlyIfTouching:false)
        }
        var passes=context.historyPasses
        func close() throws {
            while true {
                guard passes<27 else {throw Failure("history_pass_capacity",fatal:true)};passes+=1;var changed=false
                for row in x.history {
                    try w.debit(.support);try w.debit(.membership,64)
                    if try support.add([row.i,x.next[row.i],row.j,x.next[row.j]],onlyIfTouching:true) {changed=true}
                }
                if !changed {return}
            }
        }
        try close();try w.debit(.support,n)
        var core=[Int]();core.reserveCapacity(24)
        for i in 0..<n where !initial[i] && support.groups.contains(where:{$0.contains(i)}) {core.append(i)}
        guard context.haloCoreCount+core.count<=24 else {throw Failure("sample_halo_core_capacity",fatal:true)}
        for i in core {
            try w.debit(.support,2);try w.debit(.membership,64)
            _ = try support.add([i,x.previous[i],x.next[i]],onlyIfTouching:false)
        }
        try close();try w.debit(.support,n)
        var ids=[Int]();ids.reserveCapacity(24)
        for i in 0..<n where support.groups.contains(where:{$0.contains(i)}) {ids.append(i)}
        var groups=[[Int]]();groups.reserveCapacity(2)
        for group in support.groups {
            var row=[Int]();row.reserveCapacity(24);for i in 0..<n where group.contains(i) {row.append(i)};groups.append(row)
        }
        if groups.count==2,groups[0][0]>groups[1][0] {groups.swapAt(0,1)}
        try w.sampledClassified(["preliminaryPairs":candidates.count,"omittedPairs":omitted,"newSeeds":seeds.count,
            "initialSupport":initialIDs.count,"finalSupport":ids.count,"groups":groups.count,"historyPasses":passes,
            "doublePairs":dc,"floatPairs":fc,"historyPairs":hc,"hullOmissionEnabled":hullUsable ? 1:0])
        return .init(newSeeds:seeds,support:ids,groups:groups,newHaloCore:core,preliminaryPairCount:candidates.count,
            historyPasses:passes,doublePairCount:dc,floatPairCount:fc,historyPairCount:hc,trace:w.sampledTraceEnabled ? candidates:nil)
    }
#endif
    struct Input {
        let epoch:[Vector2],entry:[Vector2],anchor:[Vector2],target:[Vector2],masses:[Double]
        let next:[Int],previous:[Int],support:[Int]
        let history:[SoftBalloon.RestorationPair],caps:[SoftBalloon.RestorationCapCheck]
        let correctionLimit:Double
        let planeMapEntries:Int,hardFeatureCount:Int
    }
    struct Checkpoint {
        let sweep:Int,passed:Bool,reason:String,metric:Double?,maximumDisplacement:Double?
    }
    struct Output {
        let points:[Vector2],selectedSweep:Int,metric:Double,maximumDisplacement:Double
        let checkpoints:[Checkpoint],stoppedReason:String?
        let pairCount:Int,marginRows:Int,originalHistoryRecords:Int,conflictingOptions:Int
    }
    struct Canonical:Equatable {
        let a:Int,b:Int,c:Int,sign:Int,source:Int
    }
    static func canonical(_ a:Int,_ b:Int,_ c:Int,_ sign:Int,source:Int=0) throws -> Canonical {
        guard (0..<256).contains(a),(0..<256).contains(b),(0..<256).contains(c),a != b,a != c,b != c,sign==1 || sign == -1 else {throw Failure("canonical_shape",fatal:true)}
        let parity=((a>b ? 1:0)+(a>c ? 1:0)+(b>c ? 1:0)) % 2 == 0 ? 1 : -1
        return Canonical(a:min(a,min(b,c)),b:a+b+c-min(a,min(b,c))-max(a,max(b,c)),
            c:max(a,max(b,c)),sign:sign*parity,source:source)
    }
    private static func less(_ a:Canonical,_ b:Canonical)->Bool {
        a.a != b.a ? a.a<b.a : (a.b != b.b ? a.b<b.b:a.c<b.c)
    }
    private struct Pair {
        let i:Int,j:Int,history:[Int],margins:[Double],compatible:Int
    }
    private struct Option {let edge:Int,a:Int,b:Int,sign:Double,score:Double}
    private static func finite(_ p:Vector2)->Bool {p.x.isFinite && p.y.isFinite}

    /// Outward nonnegative bound operations. Each operation debits its actual
    /// interval expression and singleton constructions, not a hidden Fraction graph.
    private final class Bounds {
        let w:OwnedEpochProjectorWork
        init(_ w:OwnedEpochProjectorWork) {self.w=w}
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
        private struct VertexMemo {var value=Vector2.zero;var ready=false}
        private struct EdgeMemo {
            var e=Vector2.zero,de=Vector2.zero,ef=Vector2.zero,ed=Vector2.zero,ePlusEd=Vector2.zero
            var u=0.0,ready=false
        }
        private var vertices=[VertexMemo](),edges=[EdgeMemo]()
        func prepareCaches(_ n:Int) throws {
            try w.prepareMarginCache(n)
            vertices=Array(repeating:VertexMemo(),count:n);edges=Array(repeating:EdgeMemo(),count:n)
        }
        func releaseCaches() {
            if !vertices.isEmpty {vertices.removeAll(keepingCapacity:false)}
            if !edges.isEmpty {edges.removeAll(keepingCapacity:false)}
        }
        func cacheReadinessForControls()->(vertices:[Bool],edges:[Bool]) {
            (vertices.map{$0.ready},edges.map{$0.ready})
        }
        private func reconstruction(_ id:Int,_ box:Envelope.Box) throws -> Vector2 {
            if vertices[id].ready {try w.cachedScalarExpressions(4);return vertices[id].value}
            let value=try rho(.init(x:max(abs(box.x.lo),abs(box.x.hi)),y:max(abs(box.y.lo),abs(box.y.hi))))
            vertices[id].value=value;vertices[id].ready=true;return value
        }
#endif
        func add(_ a:Double,_ b:Double) throws -> Double {
            guard a>=0,b>=0 else {throw Failure("bound_sign",fatal:true)}
            try w.expression(intervals:1,singletons:2);return try (I(a)+I(b)).hi
        }
        func mul(_ a:Double,_ b:Double) throws -> Double {
            guard a>=0,b>=0 else {throw Failure("bound_sign",fatal:true)}
            try w.expression(intervals:1,singletons:2);return try (I(a)*I(b)).hi
        }
        func rho(_ x:Double) throws -> Double {try add(mul(0x1p-51,x),Double.leastNonzeroMagnitude*4)}
        func plus(_ a:Vector2,_ b:Vector2) throws -> Vector2 {try .init(x:add(a.x,b.x),y:add(a.y,b.y))}
        func rho(_ a:Vector2) throws -> Vector2 {try .init(x:rho(a.x),y:rho(a.y))}
        func perturb(_ e:Vector2,_ r:Vector2,_ de:Vector2,_ dr:Vector2) throws -> Double {
            var z=try mul(e.x,dr.y)
            z=try add(z,mul(e.y,dr.x));z=try add(z,mul(r.x,de.y));z=try add(z,mul(r.y,de.x))
            z=try add(z,mul(de.x,dr.y));return try add(z,mul(de.y,dr.x))
        }
        func determinant(_ e:Vector2,_ r:Vector2) throws -> Double {
            let de=try rho(e),dr=try rho(r),ee=try plus(e,de),rr=try plus(r,dr)
            let p=try mul(ee.x,rr.y),q=try mul(ee.y,rr.x),dp=try rho(p),dq=try rho(q)
            return try add(add(add(perturb(e,r,de,dr),dp),dq),rho(add(add(add(p,q),dp),dq)))
        }
        func distanceBound(_ a:Envelope.Box,_ b:Envelope.Box) throws -> Vector2 {
            try w.expression(intervals:2,singletons:0)
            let x=try b.x-a.x,y=try b.y-a.y
            return .init(x:max(abs(x.lo),abs(x.hi)),y:max(abs(y.lo),abs(y.hi)))
        }
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
        func margin(edge:Int,vertex:Int,input:Input,envelope:Envelope) throws -> Double {
            if !w.cacheEnabled {return try uncachedMargin(edge:edge,vertex:vertex,input:input,envelope:envelope)}
            try w.debit(.margin,ordinary:512)
            try w.cacheManage(512)
            let f=input.next[edge],a=envelope.boxes[edge],b=envelope.boxes[f],p=envelope.boxes[vertex]
            let ready=edges[edge].ready
            let e:Vector2
            if ready {try w.cachedDistanceExpression();e=edges[edge].e}
            else {e=try distanceBound(a,b);edges[edge].e=e}
            let r=try distanceBound(a,p)
            let de:Vector2
            if ready {try w.cachedScalarExpressions(2);de=edges[edge].de}
            else {de=try plus(envelope.roundingErrors[edge],envelope.roundingErrors[f]);edges[edge].de=de}
            let dr=try plus(envelope.roundingErrors[edge],envelope.roundingErrors[vertex])
            let ef:Vector2
            if ready {try w.cachedScalarExpressions(2);ef=edges[edge].ef}
            else {ef=try plus(e,de);edges[edge].ef=ef}
            let rf=try plus(r,dr),dd=try determinant(e,r),df=try determinant(ef,rf)
            let da=try reconstruction(edge,a),db=try reconstruction(f,b),dp=try reconstruction(vertex,p)
            let ed:Vector2
            if ready {try w.cachedScalarExpressions(2);ed=edges[edge].ed}
            else {ed=try plus(da,db);edges[edge].ed=ed}
            let rd=try plus(da,dp)
            let ePlusEd:Vector2
            if ready {try w.cachedScalarExpressions(2);ePlusEd=edges[edge].ePlusEd}
            else {ePlusEd=try plus(e,ed);edges[edge].ePlusEd=ePlusEd}
            let rec=try perturb(ePlusEd,plus(r,rd),ed,rd)
            let t:Double
            if ready {try w.cachedScalarExpressions(11);t=0}
            else {
                let sx=try add(ef.x,rho(ef.x)),sy=try add(ef.y,rho(ef.y)),s=try add(sx,sy)
                guard s>=PreparedApprovedHoleGeometry.lengthTolerance else {throw Failure("margin_norm_scale")}
                t=try mul(PreparedApprovedHoleGeometry.lengthTolerance,add(s,rho(s)))
            }
            func finalU() throws -> Double {
                if ready {try w.cachedScalarExpressions(3);return edges[edge].u}
                let value=try add(t,rho(t));edges[edge].u=value;return value
            }
            let value=try add(add(add(add(mul(2,dd),perturb(e,r,de,dr)),df),rec),finalU())
            let result=value.nextUp
            guard result.isFinite,result>0 else {throw Failure("margin_nonfinite",fatal:true)}
            edges[edge].ready=true
            return result
        }
        private func uncachedMargin(edge:Int,vertex:Int,input:Input,envelope:Envelope) throws -> Double {
            try w.debit(.margin,ordinary:512)
            let f=input.next[edge],a=envelope.boxes[edge],b=envelope.boxes[f],p=envelope.boxes[vertex]
            let e=try distanceBound(a,b),r=try distanceBound(a,p)
            let de=try plus(envelope.roundingErrors[edge],envelope.roundingErrors[f])
            let dr=try plus(envelope.roundingErrors[edge],envelope.roundingErrors[vertex])
            let ef=try plus(e,de),rf=try plus(r,dr),dd=try determinant(e,r),df=try determinant(ef,rf)
            func reconstruction(_ box:Envelope.Box) throws -> Vector2 {
                try rho(.init(x:max(abs(box.x.lo),abs(box.x.hi)),y:max(abs(box.y.lo),abs(box.y.hi))))
            }
            let da=try reconstruction(a),db=try reconstruction(b),dp=try reconstruction(p)
            let ed=try plus(da,db),rd=try plus(da,dp)
            let rec=try perturb(plus(e,ed),plus(r,rd),ed,rd)
            let sx=try add(ef.x,rho(ef.x)),sy=try add(ef.y,rho(ef.y)),s=try add(sx,sy)
            guard s>=PreparedApprovedHoleGeometry.lengthTolerance else {throw Failure("margin_norm_scale")}
            let t=try mul(PreparedApprovedHoleGeometry.lengthTolerance,add(s,rho(s)))
            let value=try add(add(add(add(mul(2,dd),perturb(e,r,de,dr)),df),rec),add(t,rho(t)))
            let result=value.nextUp
            guard result.isFinite,result>0 else {throw Failure("margin_nonfinite",fatal:true)}
            return result
        }
#else
        func margin(edge:Int,vertex:Int,input:Input,envelope:Envelope) throws -> Double {
            try w.debit(.margin,ordinary:512)
            let f=input.next[edge],a=envelope.boxes[edge],b=envelope.boxes[f],p=envelope.boxes[vertex]
            let e=try distanceBound(a,b),r=try distanceBound(a,p)
            let de=try plus(envelope.roundingErrors[edge],envelope.roundingErrors[f])
            let dr=try plus(envelope.roundingErrors[edge],envelope.roundingErrors[vertex])
            let ef=try plus(e,de),rf=try plus(r,dr),dd=try determinant(e,r),df=try determinant(ef,rf)
            func reconstruction(_ box:Envelope.Box) throws -> Vector2 {
                try rho(.init(x:max(abs(box.x.lo),abs(box.x.hi)),y:max(abs(box.y.lo),abs(box.y.hi))))
            }
            let da=try reconstruction(a),db=try reconstruction(b),dp=try reconstruction(p)
            let ed=try plus(da,db),rd=try plus(da,dp)
            let rec=try perturb(plus(e,ed),plus(r,rd),ed,rd)
            let sx=try add(ef.x,rho(ef.x)),sy=try add(ef.y,rho(ef.y)),s=try add(sx,sy)
            guard s>=PreparedApprovedHoleGeometry.lengthTolerance else {throw Failure("margin_norm_scale")}
            let t=try mul(PreparedApprovedHoleGeometry.lengthTolerance,add(s,rho(s)))
            let value=try add(add(add(add(mul(2,dd),perturb(e,r,de,dr)),df),rec),add(t,rho(t)))
            let result=value.nextUp
            guard result.isFinite,result>0 else {throw Failure("margin_nonfinite",fatal:true)}
            return result
        }
#endif
    }
    private static func orientation(_ a:Vector2,_ b:Vector2,_ p:Vector2,_ w:OwnedEpochProjectorWork) throws -> I {
        try w.expression(intervals:7,singletons:6)
        let ax=try I(a.x),ay=try I(a.y),bx=try I(b.x),by=try I(b.y),px=try I(p.x),py=try I(p.y)
        return try (bx-ax)*(py-ay)-(by-ay)*(px-ax)
    }
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
    struct ScalarSeparatorControlResult {
        let separated:Bool,intervalWasEvaluated:Bool
        let scalarX:Double?,scalarY:Double?,marginA:Double,marginB:Double,sign:Int
        let xlo:Double?,xhi:Double?,ylo:Double?,yhi:Double?
    }
    private static func orientationArithmetic(_ a:Vector2,_ b:Vector2,_ p:Vector2) throws -> I {
        let ax=try I(a.x),ay=try I(a.y),bx=try I(b.x),by=try I(b.y),px=try I(p.x),py=try I(p.y)
        return try (bx-ax)*(py-ay)-(by-ay)*(px-ax)
    }
    private static func scalarRow(_ a:Vector2,_ b:Vector2,_ p:Vector2,_ margin:Double)->(Double,Double)? {
        let ex=SoftBalloon.restorationRoundedSubtract(b.x,a.x),ey=SoftBalloon.restorationRoundedSubtract(b.y,a.y)
        let rx=SoftBalloon.restorationRoundedSubtract(p.x,a.x),ry=SoftBalloon.restorationRoundedSubtract(p.y,a.y)
        let u=SoftBalloon.restorationRoundedMultiply(ex,ry),v=SoftBalloon.restorationRoundedMultiply(ey,rx)
        let z=SoftBalloon.restorationRoundedSubtract(u,v),threshold=SoftBalloon.restorationRoundedMultiply(2,margin)
        guard margin.isFinite,margin>0,z.isFinite,threshold.isFinite,threshold>0 else {return nil}
        return (z,threshold)
    }
    // Scalar graph value seam, including unsupported/nonfinite/overflow input.
    // No claimed represented margin proof or authenticated owner context.
    static func scalarRowForControls(a:Vector2,b:Vector2,p:Vector2,margin:Double)->(z:Double,threshold:Double)? {
        guard let row=scalarRow(a,b,p,margin) else {return nil};return (row.0,row.1)
    }
    private static func ordinarySeparator(_ a:Vector2,_ b:Vector2,_ p:Vector2,_ q:Vector2,
        _ mx:Double,_ my:Double,_ w:OwnedEpochProjectorWork) throws -> ScalarSeparatorControlResult {
        try w.debit(.separator,2)
        let x=try orientation(a,b,p,w),y=try orientation(a,b,q,w)
        return .init(separated:(x.lo>mx && y.lo>my) || (x.hi < -mx && y.hi < -my),intervalWasEvaluated:true,
            scalarX:nil,scalarY:nil,marginA:mx,marginB:my,sign:0,xlo:x.lo,xhi:x.hi,ylo:y.lo,yhi:y.hi)
    }
    private static func filteredSeparator(_ a:Vector2,_ b:Vector2,_ p:Vector2,_ q:Vector2,
        _ mx:Double,_ my:Double,_ w:OwnedEpochProjectorWork) throws -> ScalarSeparatorControlResult {
        try w.debit(.separator,2);try w.scalarAttempt()
        try w.expression(intervals:7,singletons:6)
        let sx=scalarRow(a,b,p,mx)
        try w.expression(intervals:7,singletons:6)
        let sy=scalarRow(a,b,q,my)
        if let x=sx,let y=sy {
            let positive=x.0>x.1 && y.0>y.1,negative=x.0 < -x.1 && y.0 < -y.1
            if positive || negative {
                return .init(separated:true,intervalWasEvaluated:false,scalarX:x.0,scalarY:y.0,marginA:mx,marginB:my,
                    sign:positive ? 1:-1,xlo:nil,xhi:nil,ylo:nil,yhi:nil)
            }
        }
        // Current admitted coordinates are finite inside absolute16: these old
        // interval graphs cannot fail numerically. Their old debits already ran.
        let x=try orientationArithmetic(a,b,p),y=try orientationArithmetic(a,b,q)
        return .init(separated:(x.lo>mx && y.lo>my) || (x.hi < -mx && y.hi < -my),intervalWasEvaluated:true,
            scalarX:nil,scalarY:nil,marginA:mx,marginB:my,sign:0,xlo:x.lo,xhi:x.hi,ylo:y.lo,yhi:y.hi)
    }
    static func scalarSeparatorForControls(a:Vector2,b:Vector2,p:Vector2,q:Vector2,
        marginA:Double,marginB:Double,work w:OwnedEpochProjectorWork) throws -> ScalarSeparatorControlResult {
        guard w.budget==nil,w.scalarSetupOrdinary==128 else {throw Failure("scalar_control_state",fatal:true)}
        // This seam models the admitted finite absolute16 domain only. Unsupported
        // scalar values are inspected through scalarRowForControls, not this ledger seam.
        for v in [a,b,p,q] {
            guard v.x.isFinite,v.y.isFinite,abs(v.x)<=16,abs(v.y)<=16 else {
                throw Failure("scalar_control_domain",fatal:true)
            }
        }
        if !w.scalarAdministrativePrepared {try w.reserveScalarAdministrative(1)}
        if w.scalarState==1 {_ = try w.selectScalarFilter(1)}
        if w.scalarState==3 {return try filteredSeparator(a,b,p,q,marginA,marginB,w)}
        return try ordinarySeparator(a,b,p,q,marginA,marginB,w)
    }
#endif
    private static func sourceHistory(_ h:SoftBalloon.RestorationPair,_ q:[Vector2],_ next:[Int],_ w:OwnedEpochProjectorWork) throws -> Bool {
        for v in [h.a,h.b] {
            let z=try orientation(q[h.edge],q[next[h.edge]],q[v],w)
            if h.sign>0 ? z.lo<0:z.hi>0 {return false}
        }
        return true
    }

#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
    static func runReferenceForControls(_ input:Input,work w:OwnedEpochProjectorWork,
        screen:([Vector2]) throws -> String?) throws -> Output {
        try w.selectReferenceForControls()
        return try run(input,work:w,screen:screen)
    }
    /// Unit-level value seam only: bypasses endpoint screening solely to test the
    /// exact margin graph. The private wrapper never constructs this session.
    final class CacheMarginControlSession {
        private let input:Input,envelope:Envelope,bounds:Bounds,work:OwnedEpochProjectorWork
        fileprivate init(_ input:Input,boxes:[Envelope.Box],work w:OwnedEpochProjectorWork,reference:Bool) throws {
            let n=input.epoch.count
            guard w.budget==nil,!w.started,(3...256).contains(n),boxes.count==n,input.next.count==n,
                  input.next.allSatisfy({(0..<n).contains($0)}) else {throw Failure("cache_margin_control_state",fatal:true)}
            if reference {try w.selectReferenceForControls()}
            try w.begin();try w.checkpoint(0);try w.inventory()
            self.input=input;self.work=w;self.envelope=try Envelope(boxes:boxes);self.bounds=Bounds(w)
            if w.cacheEnabled {try bounds.prepareCaches(n)}
        }
        func margin(edge:Int,vertex:Int) throws -> Double {
            guard !work.completed,(0..<input.epoch.count).contains(edge),(0..<input.epoch.count).contains(vertex) else {
                throw Failure("cache_margin_control_state",fatal:true)
            }
            return try bounds.margin(edge:edge,vertex:vertex,input:input,envelope:envelope)
        }
        func readiness()->(vertices:[Bool],edges:[Bool]) {bounds.cacheReadinessForControls()}
        func finish() {bounds.releaseCaches();work.finish()}
        deinit {bounds.releaseCaches()}
    }
    static func marginSessionForControls(_ input:Input,boxes:[Envelope.Box],work w:OwnedEpochProjectorWork,
        reference:Bool=false) throws -> CacheMarginControlSession {
        try CacheMarginControlSession(input,boxes:boxes,work:w,reference:reference)
    }
    static func cacheExpressionChainForControls(work w:OwnedEpochProjectorWork,count:Int) throws {
        guard w.budget==nil else {throw Failure("cache_live_control",fatal:true)}
        try w.cachedScalarExpressions(count)
    }
    static func cacheHistoryChainForControls(work w:OwnedEpochProjectorWork,count:Int) throws {
        guard w.budget==nil else {throw Failure("cache_live_control",fatal:true)}
        try w.cachedHistorySearch(count)
    }
    static func cacheDistanceChainForControls(work w:OwnedEpochProjectorWork) throws {
        guard w.budget==nil else {throw Failure("cache_live_control",fatal:true)}
        try w.cachedDistanceExpression()
    }
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
    static func runScalarFiltered(_ input:Input,work w:OwnedEpochProjectorWork,
        screen:([Vector2]) throws -> String?) throws -> Output {
        try w.requestScalarFiltering()
        return try run(input,work:w,screen:screen)
    }
#endif
    static func run(_ input:Input,work w:OwnedEpochProjectorWork,
        screen:([Vector2]) throws -> String?) throws -> Output {
        let n=input.epoch.count,h=input.history.count
        guard input.planeMapEntries==0,input.hardFeatureCount==0 else {throw Failure("nonempty_retained_planes",fatal:true)}
#if BALLOON_OWNED_EPOCH_PROJECTOR_SPARSE_ADMISSION
        guard (3...256).contains(n),input.entry.count==n,input.anchor.count==n,input.target.count==n,
              input.masses.count==n,input.next.count==n,input.previous.count==n,input.caps.count==n,
              !input.support.isEmpty,input.support.count<=(w.directPreparationState == .ready ? n:24),h<=128,!input.correctionLimit.isNaN,input.correctionLimit>0 else {
            throw Failure("input_shape",fatal:true)
        }
#else
        guard (3...256).contains(n),input.entry.count==n,input.anchor.count==n,input.target.count==n,
              input.masses.count==n,input.next.count==n,input.previous.count==n,input.caps.count==n,
              !input.support.isEmpty,input.support.count<=24,h<=128,!input.correctionLimit.isNaN,input.correctionLimit>0 else {
            throw Failure("input_shape",fatal:true)
        }
#endif
        try w.begin();defer{w.finish()}
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
        w.observation?.beginStage("engine_preflight")
#endif
        try w.debit(.copies,8*n,ordinary:16*n)
        var movable=Array(repeating:false,count:n),inv=Array(repeating:0.0,count:n)
        for v in input.support {
            guard (0..<n).contains(v),!movable[v] else {throw Failure("support_shape",fatal:true)};movable[v]=true
        }
        for i in 0..<n {
            guard finite(input.epoch[i]),finite(input.entry[i]),finite(input.anchor[i]),finite(input.target[i]),
                  input.masses[i].isFinite,input.masses[i]>0,(0..<n).contains(input.next[i]),(0..<n).contains(input.previous[i]),
                  input.previous[input.next[i]]==i,input.next[input.previous[i]]==i,input.caps[i].edge==i,
                  input.caps[i].successor==input.next[i],input.caps[i].valid else {throw Failure("input_values",fatal:true)}
            inv[i]=movable[i] ? 1/input.masses[i]:0
            guard inv[i].isFinite else {throw Failure("inverse_mass",fatal:true)}
        }
        // Validate historical indices BEFORE epoch history predicates can index q.
        for row in input.history {
            guard [row.i,row.j,row.edge,row.a,row.b].allSatisfy({(0..<n).contains($0)}),row.i<row.j,
                  row.sign==1 || row.sign == -1,
                  (row.edge==row.i && row.a==row.j && row.b==input.next[row.j]) ||
                    (row.edge==row.j && row.a==row.i && row.b==input.next[row.i]),
                  row.i != input.next[row.j],row.j != input.next[row.i],input.next[row.i] != input.next[row.j] else {
                throw Failure("history_shape",fatal:true)
            }
        }
        let localCorrectionLimit=max(input.correctionLimit,0.02),radius=min(0.02,localCorrectionLimit),bounder=Bounds(w)
        try w.expression(intervals:1,singletons:2)
        let radiusSquared=try (I(radius)*I(radius)).lo
        var boxes=[Envelope.Box]();boxes.reserveCapacity(n)
        func domain(_ i:Int,_ p:Vector2,_ box:Envelope.Box?) throws -> Bool {
            try w.debit(.domain,ordinary:64,intervals:5,singletons:4)
            guard finite(p) else {return false}
            if let box,!(p.x>=box.x.lo && p.x<=box.x.hi && p.y>=box.y.lo && p.y<=box.y.hi) {return false}
            let x=try I(p.x)-I(input.epoch[i].x),y=try I(p.y)-I(input.epoch[i].y)
            let d=try x*x+y*y
            guard d.hi<=radiusSquared else {return false}
            let a=(p-input.entry[i]).length,b=(p-input.anchor[i]).length
            return a.isFinite && b.isFinite && a<=localCorrectionLimit && b<=localCorrectionLimit
        }
        for i in 0..<n {
            try w.debit(.envelope,10,ordinary:32)
            var lx=input.epoch[i].x,ux=lx,ly=input.epoch[i].y,uy=ly
            if movable[i] {
                try w.expression(intervals:4,singletons:8)
                lx=try (I(lx)-I(radius)).lo;ux=try (I(ux)+I(radius)).hi
                ly=try (I(ly)-I(radius)).lo;uy=try (I(uy)+I(radius)).hi
                if localCorrectionLimit.isFinite {
                    for old in [input.entry[i],input.anchor[i]] {
                        try w.expression(intervals:4,singletons:8)
                        lx=max(lx,try (I(old.x)-I(localCorrectionLimit)).lo)
                        ux=min(ux,try (I(old.x)+I(localCorrectionLimit)).hi)
                        ly=max(ly,try (I(old.y)-I(localCorrectionLimit)).lo)
                        uy=min(uy,try (I(old.y)+I(localCorrectionLimit)).hi)
                    }
                }
            } else {
                for k in 1...16 {
                    try w.debit(.schedule,ordinary:16)
                    let p=k==16 ? input.target[i]:input.epoch[i]+(input.target[i]-input.epoch[i])*(Double(k)/16)
                    guard try domain(i,p,nil) else {throw Failure("outside_schedule_domain")}
                    lx=min(lx,p.x);ux=max(ux,p.x);ly=min(ly,p.y);uy=max(uy,p.y)
                }
                lx=lx.nextDown;ux=ux.nextUp;ly=ly.nextDown;uy=uy.nextUp
            }
            guard max(abs(lx),abs(ux),abs(ly),abs(uy))<=16 else {throw Failure("margin_coordinate_scale")}
            try w.expression(intervals:0,singletons:2)
            boxes.append(try .init(x:I(lx,ux),y:I(ly,uy)))
        }
        // Existing helper internals are named precharges, not instrumented new expressions.
        try w.debit(.envelope,10*n)
        let envelope=try Envelope(boxes:boxes)
        var checkpoints=[Checkpoint]();checkpoints.reserveCapacity(5)
        var bestMetric=Double.infinity,best:[Vector2]?,bestSweep=0,bestMovement=0.0
        func metric(_ q:[Vector2]) throws -> (Double,Double) {
            var r=0.0,m=0.0
            for i in 0..<n {
                try w.debit(.checkpoint,ordinary:32)
                let dx=SoftBalloon.restorationRoundedSubtract(q[i].x,input.target[i].x)
                let dy=SoftBalloon.restorationRoundedSubtract(q[i].y,input.target[i].y)
                let x2=SoftBalloon.restorationRoundedMultiply(dx,dx),y2=SoftBalloon.restorationRoundedMultiply(dy,dy)
                let term=SoftBalloon.restorationRoundedMultiply(input.masses[i],SoftBalloon.restorationRoundedAdd(x2,y2))
                r=SoftBalloon.restorationRoundedAdd(r,term);let movement=(q[i]-input.epoch[i]).length
                guard r.isFinite,term.isFinite,movement.isFinite else {throw Failure("metric_nonfinite",fatal:true)}
                m=max(m,movement)
            }
            return (r,m)
        }
        func check(_ q:[Vector2],_ sweep:Int) throws -> Checkpoint {
            try w.checkpoint(sweep)
            let stage="screen_\(sweep)"
            w.observation?.beginStage(stage);defer{w.observation?.endStage(stage)}
            try w.debit(.checkpoint,5*n+2*h+64,ordinary:64*n)
            for i in 0..<n {
                guard try domain(i,q[i],boxes[i]) else {return .init(sweep:sweep,passed:false,reason:"domain",metric:nil,maximumDisplacement:nil)}
                let c=input.caps[i]
                let cap=SoftBalloon.restorationCapCheck(edge:i,successor:input.next[i],sourceCap:c.sourceCap,
                    entryLength:c.entryLength,anchorLength:c.anchorLength,candidateLength:q[i].distance(to:q[input.next[i]]),isPrimary:c.isPrimary)
                guard cap.valid,cap.bound.bitPattern==c.bound.bitPattern,cap.accepted else {
                    return .init(sweep:sweep,passed:false,reason:"cap_\(i)",metric:nil,maximumDisplacement:nil)
                }
            }
            for row in input.history {if !(try sourceHistory(row,q,input.next,w)) {
                return .init(sweep:sweep,passed:false,reason:"history_\(row.i)_\(row.j)",metric:nil,maximumDisplacement:nil)
            }}
            // Conservative nil-collector shape reservation. No active collection or owner call.
            try w.screenReservation(n)
            if let reason=try screen(q) {return .init(sweep:sweep,passed:false,reason:reason,metric:nil,maximumDisplacement:nil)}
            let value=try metric(q)
            return .init(sweep:sweep,passed:true,reason:"ready",metric:value.0,maximumDisplacement:value.1)
        }
        // The captured epoch may lie outside candidate correction/domain limits.
        // Keep it as the unchanged starting geometry; do not require the solver
        // to prove objective descent from this possibly invalid seed. Preserve
        // the work ledger's initial checkpoint transition. Every selected pose
        // still passes check(_:), including domain, caps, history and screens,
        // followed by the caller's full owner/geometry/material gates.
        try w.checkpoint(0)
        try w.inventory()
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
        w.observation?.endStage("engine_preflight");w.observation?.beginStage("inventory")
#endif
        // Immutable original canonical records preserve every duplicate/sign provenance.
        var canonicalRows=[Canonical]();canonicalRows.reserveCapacity(2*h)
        for (index,row) in input.history.enumerated() {
            guard [row.i,row.j,row.edge,row.a,row.b].allSatisfy({(0..<n).contains($0)}),row.i<row.j,
                  row.sign==1 || row.sign == -1,
                  (row.edge==row.i && row.a==row.j && row.b==input.next[row.j]) ||
                    (row.edge==row.j && row.a==row.i && row.b==input.next[row.i]) else {throw Failure("history_shape",fatal:true)}
            for v in [row.a,row.b] {
                let row=try canonical(row.edge,input.next[row.edge],v,Int(row.sign),source:index)
                var k=canonicalRows.count
                while k>0 {
                    try w.debit(.canonicalSort)
                    if !less(row,canonicalRows[k-1]) {break};k-=1
                }
                canonicalRows.insert(row,at:k)
            }
        }
        for k in 1..<max(1,canonicalRows.count) {
            let a=canonicalRows[k-1],b=canonicalRows[k]
            if !less(a,b) && !less(b,a) && a.sign != b.sign {throw Failure("original_sign_disagreement",fatal:true)}
        }
        func compatible(_ e:Int,_ a:Int,_ b:Int,_ sign:Int) throws -> Bool {
            for v in [a,b] {
                let key=try canonical(e,input.next[e],v,sign)
                var lo=0,hi=canonicalRows.count
                while lo<hi {
                    try w.debit(.compatibility)
                    let mid=(lo+hi)/2
                    if less(canonicalRows[mid],key) {lo=mid+1}else{hi=mid}
                }
                // Initialization proved all duplicate canonical signs agree.
                if lo<canonicalRows.count,!less(key,canonicalRows[lo]),canonicalRows[lo].sign != key.sign {return false}
            }
            return true
        }
        var edgeBoxes=[Envelope.Box]();edgeBoxes.reserveCapacity(n)
        for i in 0..<n {
            try w.debit(.envelope,4,ordinary:32)
            let j=input.next[i],a=boxes[i],b=boxes[j],ea=envelope.roundingErrors[i],eb=envelope.roundingErrors[j]
            // Also cover the source candidate AABB's rounded +/- tolerance and
            // nextafter in CENTERED coordinates; translating back cancels center.
            let tau=PreparedApprovedHoleGeometry.lengthTolerance
            func expansion(_ error:Double,_ center:I) throws -> Double {
                let representedMagnitude=try bounder.add(bounder.add(16,max(abs(center.lo),abs(center.hi))),error)
                return try bounder.add(bounder.add(error,tau),bounder.rho(bounder.add(representedMagnitude,tau)))
            }
            let ex=try expansion(max(ea.x,eb.x),envelope.center.x)
            let ey=try expansion(max(ea.y,eb.y),envelope.center.y)
            try w.expression(intervals:4,singletons:10)
            edgeBoxes.append(try .init(x:I((I(min(a.x.lo,b.x.lo))-I(ex)).lo,(I(max(a.x.hi,b.x.hi))+I(ex)).hi),
                y:I((I(min(a.y.lo,b.y.lo))-I(ey)).lo,(I(max(a.y.hi,b.y.hi))+I(ey)).hi)))
        }
        // Stable bounded key order; duplicates retain initialized ordinal.
        var historyOrder=[Int]();historyOrder.reserveCapacity(h)
        for k in input.history.indices {
            var at=historyOrder.count
            while at>0 {
                try w.debit(.historyLookup)
                let a=input.history[historyOrder[at-1]],b=input.history[k]
                if a.i<b.i || (a.i==b.i && a.j<=b.j) {break};at-=1
            }
            historyOrder.insert(k,at:at)
        }
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
        if w.cacheEnabled {try w.prepareGapCache()}
        var gapValid=false,gapLower=0,gapDepth=0
#endif
        var pairs=[Pair]();pairs.reserveCapacity(4096)
        for i in 0..<n {for j in (i+1)..<n {
            try w.debit(.inventory,ordinary:32)
            if i==input.next[j] || j==input.next[i] || input.next[i]==input.next[j] {continue}
            var histories=[Int](),lo=0,hi=historyOrder.count
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
            if w.cacheEnabled {
                try w.cacheManage(32)
                let hit:Bool
                if gapValid {
                    if gapLower==h {hit=true}
                    else {
                        let upper=input.history[historyOrder[gapLower]]
                        hit=i<upper.i || (i==upper.i && j<=upper.j)
                    }
                } else {hit=false}
                if hit {try w.cachedHistorySearch(gapDepth);lo=gapLower}
                else {
                    var depth=0
                    while lo<hi {
                        try w.debit(.historyLookup);depth+=1
                        let mid=(lo+hi)/2,row=input.history[historyOrder[mid]]
                        if row.i<i || (row.i==i && row.j<j) {lo=mid+1}else{hi=mid}
                    }
                    gapLower=lo;gapDepth=depth;gapValid=true
                }
            } else {
            while lo<hi {
                try w.debit(.historyLookup)
                let mid=(lo+hi)/2,row=input.history[historyOrder[mid]]
                if row.i<i || (row.i==i && row.j<j) {lo=mid+1}else{hi=mid}
            }
            }
#else
            while lo<hi {
                try w.debit(.historyLookup)
                let mid=(lo+hi)/2,row=input.history[historyOrder[mid]]
                if row.i<i || (row.i==i && row.j<j) {lo=mid+1}else{hi=mid}
            }
#endif
            while lo<h {
                try w.debit(.historyLookup)
                let row=input.history[historyOrder[lo]]
                if row.i != i || row.j != j {break}
                histories.append(historyOrder[lo]);lo+=1
            }
            let a=edgeBoxes[i],b=edgeBoxes[j]
            if histories.isEmpty && (a.x.hi<b.x.lo || b.x.hi<a.x.lo || a.y.hi<b.y.lo || b.y.hi<a.y.lo) {continue}
            guard pairs.count<n*(n-1)/2 else {throw Failure("pair_capacity",fatal:true)}
            pairs.append(.init(i:i,j:j,history:histories,margins:[],compatible:0))
        }}
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
        w.observation?.endStage("inventory");w.observation?.beginStage("margins")
#endif
        // Complete count/refusal precedes EVERY margin and option-mask allocation.
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
        if w.cacheEnabled && !pairs.isEmpty {try bounder.prepareCaches(n)}
        defer{bounder.releaseCaches()}
#endif
        var conflictCount=0
        for k in pairs.indices {
            let pair=pairs[k],i=pair.i,j=pair.j
            var margins=[Double](),mask=0;margins.reserveCapacity(4)
            for (e,a,b) in [(i,j,input.next[j]),(j,i,input.next[i])] {
                margins.append(try bounder.margin(edge:e,vertex:a,input:input,envelope:envelope))
                margins.append(try bounder.margin(edge:e,vertex:b,input:input,envelope:envelope))
                let plus=try compatible(e,a,b,1),minus=try compatible(e,a,b,-1)
                let bit=margins.count-2
                if plus {mask |= 1<<bit};if minus {mask |= 1<<(bit+1)}
                conflictCount += (plus ? 0:1)+(minus ? 0:1)
            }
            pairs[k] = .init(i:i,j:j,history:pair.history,margins:margins,compatible:mask)
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
            w.recordCacheControlPair(i:i,j:j,history:pair.history,margins:margins,compatible:mask)
#endif
        }
        var historyPairIndices=[Int]();historyPairIndices.reserveCapacity(h)
        for k in pairs.indices where !pairs[k].history.isEmpty {
            try w.debit(.copies)
            historyPairIndices.append(k)
        }
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
        w.observation?.endStage("margins");w.observation?.beginStage("sweeps")
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_CACHES
        bounder.releaseCaches()
#endif
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
        // The complete dispatch/result allowance is reserved even on reference/disabled routes.
        try w.reserveScalarAdministrative(pairs.count)
        // One closure is selected for the entire invocation, never per pair.
        // Reference selection performs no filter eligibility/admission probe.
        let separator:(Vector2,Vector2,Vector2,Vector2,Double,Double) throws -> ScalarSeparatorControlResult
        let enabled:Bool
        if w.scalarRunRequested {enabled=try w.selectScalarFilter(pairs.count)} else {enabled=false}
        if enabled {
            separator={a,b,p,q,mx,my in try filteredSeparator(a,b,p,q,mx,my,w)}
        } else {
            separator={a,b,p,q,mx,my in try ordinarySeparator(a,b,p,q,mx,my,w)}
        }
#endif
        try w.beginSweeps()
        var q=input.epoch
        try w.debit(.copies,n,ordinary:16*n)
        let increment=input.target.indices.map{(input.target[$0]-input.epoch[$0])/16}
        func apply(_ changes:[(Int,Vector2)]) throws {
            try w.debit(.update)
            for (v,p) in changes {
                guard try domain(v,p,boxes[v]) else {throw Failure("atomic_domain_\(v)")}
                if !movable[v] && (p.x.bitPattern != q[v].x.bitPattern || p.y.bitPattern != q[v].y.bitPattern) {
                    throw Failure("fixed_vertex_update",fatal:true)
                }
            }
            for (v,p) in changes {q[v]=p}
        }
        func rowMetrics(_ e:Int,_ v:Int,_ sign:Double)->(Double,Vector2,Vector2,Vector2,Double) {
            let f=input.next[e],a=q[e],b=q[f],p=q[v]
            let ge=Vector2(x:b.y-p.y,y:p.x-b.x)*sign,gf=Vector2(x:p.y-a.y,y:a.x-p.x)*sign
            let gv=Vector2(x:a.y-b.y,y:b.x-a.x)*sign
            return (sign*(b-a).cross(p-a),ge,gf,gv,inv[e]*ge.lengthSquared+inv[f]*gf.lengthSquared+inv[v]*gv.lengthSquared)
        }
        func project(_ e:Int,_ v:Int,_ sign:Double,_ target:Double) throws {
            try w.debit(.projection,ordinary:128);w.row(e,v)
            let f=input.next[e],length=(q[f]-q[e]).length
            guard length.isFinite,length>PreparedApprovedHoleGeometry.lengthTolerance else {throw Failure("degenerate_row")}
            let (g,ge,gf,gv,d)=rowMetrics(e,v,sign)
            guard g.isFinite,finite(ge),finite(gf),finite(gv) else {throw Failure("row_nonfinite",fatal:true)}
            if g>=target {return}
            guard d.isFinite,d>0 else {
                // If the constrained row is already non-crossing, retain that valid
                // contact and let the remaining pairs plus epoch gates decide. A
                // non-movable row cannot gain extra clearance from this projection.
                if g>=0 {return}
                throw Failure("uncorrectable_row")
            }
            let lambda=max(0,target-g)/d
            guard lambda.isFinite else {throw Failure("lambda_nonfinite",fatal:true)}
            var changes=[(Int,Vector2)]();changes.reserveCapacity(3)
            for (id,gradient) in [(e,ge),(f,gf),(v,gv)] where movable[id] {changes.append((id,q[id]+gradient*(inv[id]*lambda)))}
            try apply(changes)
        }
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
        let recordDiagnostic=OwnedEpochProjectorDiagnosticObservation.awaitingFirstRefusal
        var diagnosticOptions=[OwnedEpochProjectorDiagnosticObservation.Option]()
        var diagnosticSeparators=[OwnedEpochProjectorDiagnosticObservation.Separator]()
        var diagnosticPairI = -1,diagnosticPairJ = -1,diagnosticUpdate = -1
        func captureDiagnostic(_ failure:Error) {
            w.observation?.beginStage("refusal_snapshot")
            defer {w.observation?.endStage("refusal_snapshot")}
            OwnedEpochProjectorDiagnosticObservation.capture(failure,ticket:w.observation) {out in
                // Versioned little-endian, counted sections; no partial payload export.
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
                for c in [69,80,68,51] {out.u8(c)};out.u16(3);out.u16(1) // EPD3, typed separators and administrative work
#else
                for c in [69,80,68,49] {out.u8(c)};out.u16(1);out.u16(1) // EPD1, version, raw=anchor flag
#endif
                out.section(1,1);out.u16(n);out.u16(h);out.u16(pairs.count);out.u16(input.support.count);out.u8(w.activeSweep)
                for id in [w.activePairI,w.activePairJ,w.activeRowEdge,w.activeRowVertex] {out.u16(id<0 ? 65535:id)}
                out.pose(2,q);out.pose(3,input.epoch);out.pose(4,input.entry);out.pose(5,input.anchor);out.pose(6,input.target)
                out.section(7,n);for v in input.masses {out.real(v)}
                out.section(8,n);for v in inv {out.real(v)}
                out.section(9,n);for i in 0..<n {out.u8(input.next[i]);out.u8(input.previous[i])}
                out.section(10,input.support.count);for i in input.support {out.u8(i)}
                out.section(11,n);for box in boxes {out.real(box.x.lo);out.real(box.x.hi);out.real(box.y.lo);out.real(box.y.hi)}
                out.section(12,n);for error in envelope.roundingErrors {out.point(error)}
                out.section(13,1);out.real(envelope.center.x.lo);out.real(envelope.center.x.hi);out.real(envelope.center.y.lo);out.real(envelope.center.y.hi)
                out.section(14,n);for c in input.caps {
                    out.u8(c.edge);out.u8(c.successor);out.u8(c.isPrimary ? 1:0)
                    for x in [c.sourceCap,c.entryLength,c.anchorLength,c.candidateLength,c.bound] {out.real(x)}
                }
                out.section(15,h);for row in input.history {
                    for id in [row.i,row.j,row.edge,input.next[row.edge],row.a,row.b] {out.u8(id)};out.sign(row.sign)
                }
                out.section(16,pairs.count);for pair in pairs {out.u8(pair.i);out.u8(pair.j);out.u8(pair.compatible)}
                if let pair=pairs.first(where:{$0.i==w.activePairI && $0.j==w.activePairJ}) {
                    out.section(17,1);out.u8(pair.i);out.u8(pair.j);out.u8(pair.compatible);for m in pair.margins {out.real(m)}
                } else {out.section(17,0)}
                let samePair=diagnosticPairI==w.activePairI && diagnosticPairJ==w.activePairJ && diagnosticUpdate==w.used[OwnedEpochProjectorWork.K.update.rawValue]
                out.section(18,samePair ? diagnosticOptions.count:0)
                if samePair {for option in diagnosticOptions {out.option(option)}}
                out.section(19,samePair ? diagnosticSeparators.count:0)
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
                if samePair {for z in diagnosticSeparators {out.separator(z)}}
#else
                if samePair {for z in diagnosticSeparators {out.u8(z.edge);out.real(z.xlo);out.real(z.xhi);out.real(z.ylo);out.real(z.yhi)}}
#endif
                out.section(20,w.used.count+7)
                for count in w.used {out.u32(count)}
                for count in [w.ordinary,w.intervals,w.singletons,w.authorityCalls,w.authorityVisits,w.massVisits,w.snapshotVisits] {out.u32(count)}
                out.section(21,4);out.real(input.correctionLimit);out.real(radius)
                out.real(PreparedApprovedHoleGeometry.lengthTolerance);out.real(PreparedApprovedHoleGeometry.areaTolerance)
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
                out.section(22,6)
                for count in [w.scalarSetupOrdinary,w.scalarFilterOrdinary,w.scalarAttempts,w.scalarAttemptLimit,w.scalarState,
                    w.ordinary+w.scalarSetupOrdinary+w.scalarFilterOrdinary] {out.u32(count)}
                out.section(23,3)
                out.u32(w.scalarAdministrativeExpressions);out.u32(w.scalarAdministrativePairCount)
                out.u32(w.scalarAdministrativePrepared ? 1:0)
#endif
            }
        }
#endif
        var stopped:String?,skippedForcingPoses=0
        do {
            for sweep in 1...32 {
                try w.sweep(sweep)
                if sweep<=16 {
                    try w.debit(.forcing,n,ordinary:16*n);try w.debit(.copies,n)
                    var proposed=q,poseInDomain=true
                    // These are construction-only guidance poses. If one lies
                    // outside the candidate domain, skip it and carry its bounded
                    // schedule fraction to the next pose. No failed pose reaches
                    // owner calls or publication; every used candidate still passes
                    // the same domain, cap, history, screen and downstream gates.
                    let pendingFraction=skippedForcingPoses+1
                    for v in 0..<n {
                        proposed[v]=movable[v] ? q[v]+increment[v]*Double(pendingFraction) :
                            (sweep==16 ? input.target[v]:input.epoch[v]+(input.target[v]-input.epoch[v])*(Double(sweep)/16))
                        if !(try domain(v,proposed[v],boxes[v])) {poseInDomain=false;break}
                    }
                    if !poseInDomain {skippedForcingPoses+=1;continue}
                    skippedForcingPoses=0
                    try w.debit(.update);q=proposed
                }
                for i in 0..<n {
                    try w.debit(.cap,ordinary:64)
                    let j=input.next[i],d=q[j]-q[i],length=d.length,bound=input.caps[i].bound
                    guard length.isFinite else {throw Failure("cap_nonfinite",fatal:true)}
                    if length<=bound {continue}
                    let denom=inv[i]+inv[j]
                    guard length>0,denom.isFinite,denom>0 else {throw Failure("uncorrectable_cap_\(i)")}
                    let dl = -(length-bound)/denom,g=d*(1/length)
                    var changes=[(Int,Vector2)]();changes.reserveCapacity(2)
                    if movable[i] {changes.append((i,q[i]-g*(inv[i]*dl)))}
                    if movable[j] {changes.append((j,q[j]+g*(inv[j]*dl)))}
                    try apply(changes)
                }
                for pair in pairs {
                    try w.debit(.pair);w.pair(pair.i,pair.j)
                    if !pair.history.isEmpty {
                        for k in pair.history {
                            let row=input.history[k],offset=row.edge==pair.i ? 0:2
                            try project(row.edge,row.a,row.sign,pair.margins[offset])
                            try project(row.edge,row.b,row.sign,pair.margins[offset+1])
                        }
                        continue
                    }
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
                    if recordDiagnostic {
                        diagnosticPairI=pair.i;diagnosticPairJ=pair.j;diagnosticUpdate=w.used[OwnedEpochProjectorWork.K.update.rawValue]
                        diagnosticOptions.removeAll(keepingCapacity:true);diagnosticSeparators.removeAll(keepingCapacity:true)
                    }
#endif
                    var separated=false
                    for (ordinal,e,a,b) in [(0,pair.i,pair.j,input.next[pair.j]),(1,pair.j,pair.i,input.next[pair.i])] {
#if BALLOON_OWNED_EPOCH_PROJECTOR_SCALAR_SEPARATOR
                        let mx=pair.margins[2*ordinal],my=pair.margins[2*ordinal+1]
                        let result=try separator(q[e],q[input.next[e]],q[a],q[b],mx,my)
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
                        if recordDiagnostic {diagnosticSeparators.append(.init(edge:e,result:result))}
#endif
                        if result.separated {separated=true;break}
#else
                        try w.debit(.separator,2)
                        let x=try orientation(q[e],q[input.next[e]],q[a],w),y=try orientation(q[e],q[input.next[e]],q[b],w)
                        let mx=pair.margins[2*ordinal],my=pair.margins[2*ordinal+1]
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
                        if recordDiagnostic {diagnosticSeparators.append(.init(edge:e,xlo:x.lo,xhi:x.hi,ylo:y.lo,yhi:y.hi))}
#endif
                        if (x.lo>mx && y.lo>my) || (x.hi < -mx && y.hi < -my) {separated=true;break}
#endif
                    }
                    if separated {continue}
                    var chosen:Option?,chosenOffset=0
                    for ordinal in 0..<4 {
                        try w.debit(.option,ordinary:32)
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
                        var diagnosticOption=OwnedEpochProjectorDiagnosticObservation.Option(ordinal:ordinal,
                            edge:ordinal<2 ? pair.i:pair.j,sign:ordinal%2==0 ? 1:-1,compatible:pair.compatible & (1<<ordinal) != 0)
                        defer {if recordDiagnostic {diagnosticOptions.append(diagnosticOption)}}
#endif
                        if pair.compatible & (1<<ordinal) == 0 {continue}
                        let offset=ordinal<2 ? 0:2,e=ordinal<2 ? pair.i:pair.j,a=ordinal<2 ? pair.j:pair.i
                        let b=input.next[a],sign=ordinal%2==0 ? 1.0:-1.0,length=(q[input.next[e]]-q[e]).length
                        var valid=length.isFinite && length>PreparedApprovedHoleGeometry.lengthTolerance,violated=false,score=0.0
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
                        if recordDiagnostic {diagnosticOption.length=length}
#endif
                        for (k,v) in [a,b].enumerated() {
                            try w.debit(.score,ordinary:128)
                            let (g,ge,gf,gv,d)=rowMetrics(e,v,sign),residual=pair.margins[offset+k]-g
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
                            if recordDiagnostic {
                                let observed=OwnedEpochProjectorDiagnosticObservation.Row(vertex:v,g:g,denominator:d,residual:residual,ge:ge,gf:gf,gv:gv)
                                if k==0 {diagnosticOption.row0=observed}else{diagnosticOption.row1=observed}
                            }
#endif
                            guard g.isFinite,finite(ge),finite(gf),finite(gv),residual.isFinite else {throw Failure("option_nonfinite",fatal:true)}
                            if residual<=0 {continue};violated=true
                            guard d.isFinite,d>0 else {valid=false;continue}
                            score+=residual*residual/d
                        }
                        guard score.isFinite else {throw Failure("score_nonfinite",fatal:true)}
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
                        if recordDiagnostic {
                            diagnosticOption.valid=valid;diagnosticOption.violated=violated
                            diagnosticOption.score=score;diagnosticOption.completed=true
                        }
#endif
                        if valid && violated && (chosen==nil || score<chosen!.score) {
                            chosen=Option(edge:e,a:a,b:b,sign:sign,score:score);chosenOffset=offset
                        }
                    }
                    guard let chosen else {throw Failure("no_compatible_movable_guidance_\(pair.i)_\(pair.j)")}
                    try project(chosen.edge,chosen.a,chosen.sign,pair.margins[chosenOffset])
                    try project(chosen.edge,chosen.b,chosen.sign,pair.margins[chosenOffset+1])
                }
                if sweep%8==0 {
                    // At a checkpoint, replay only historical rows that the preceding
                    // local projections have left outside their signed side constraint.
                    // This is a bounded local correction from the current accepted-seed
                    // pose; the ordinary checkpoint below remains the admission gate.
                    for pairIndex in historyPairIndices {
                        let pair=pairs[pairIndex]
                        try w.debit(.pair);w.pair(pair.i,pair.j)
                        for k in pair.history {
                            let row=input.history[k]
                            if !(try sourceHistory(row,q,input.next,w)) {
                                let offset=row.edge==pair.i ? 0:2
                                try project(row.edge,row.a,row.sign,pair.margins[offset])
                                try project(row.edge,row.b,row.sign,pair.margins[offset+1])
                            }
                        }
                    }
                    // Repair a local boundary fold only when it appears, using
                    // the side configuration of the last published epoch.
                    for _ in 0..<3 {
                        for pair in pairs {
                            let i=pair.i,j=pair.j
                            guard input.next[input.next[i]] == j || input.next[input.next[j]] == i else {continue}
                            try w.debit(.pair,ordinary:8);w.pair(i,j)
                            let ni=input.next[i],nj=input.next[j]
                            let a=q[i],b=q[ni],c=q[j],d=q[nj]
                            let abC=(b-a).cross(c-a),abD=(b-a).cross(d-a)
                            let cdA=(d-c).cross(a-c),cdB=(d-c).cross(b-c)
                            guard [abC,abD,cdA,cdB].allSatisfy(\.isFinite) else {throw Failure("local_fold_nonfinite",fatal:true)}
                            guard (abC < 0) != (abD < 0), (cdA < 0) != (cdB < 0) else {continue}
                            for (edge,v,offset) in [(i,j,0),(i,nj,1),(j,i,2),(j,ni,3)] {
                                let f=input.next[edge],source=(input.epoch[f]-input.epoch[edge]).cross(input.epoch[v]-input.epoch[edge])
                                guard source.isFinite else {throw Failure("local_fold_source_nonfinite",fatal:true)}
                                if abs(source)>1e-14 {try project(edge,v,source>0 ? 1:-1,pair.margins[offset])}
                            }
                        }
                    }
// Contact/history corrections above can re-lengthen an edge after the
                    // sweep's first cap projection. Reapply the same edge-length
                    // authority just before the unchanged full checkpoint.
                    for _ in 0..<4 {
                        var capChanged=false
                        for i in 0..<n {
                            try w.debit(.cap,ordinary:64)
                            let j=input.next[i],d=q[j]-q[i],length=d.length,bound=input.caps[i].bound
                            guard length.isFinite else {throw Failure("cap_nonfinite",fatal:true)}
                            if length<=bound {continue}
                            let denom=inv[i]+inv[j]
                            guard length>0,denom.isFinite,denom>0 else {throw Failure("uncorrectable_cap_\(i)")}
                            let dl = -(length-bound)/denom,g=d*(1/length)
                            var changes=[(Int,Vector2)]();changes.reserveCapacity(2)
                            if movable[i] {changes.append((i,q[i]-g*(inv[i]*dl)))}
                            if movable[j] {changes.append((j,q[j]+g*(inv[j]*dl)))}
                            try apply(changes);capChanged=true
                        }
                        if !capChanged {break}
                    }
#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION
                    var prefixAlpha:Double?=nil
                    if sweep==32,best==nil,h>0,try w.reserveFinalSafePrefix(n,h) {
                        // Only pure interval arithmetic is optional. Reservation,
                        // screen and all owner failures remain outside this catch.
                        if let selection=try? OwnedEpochSafePrefixProposal.choose(epoch:input.epoch,scratch:q,next:input.next,
                            history:input.history,caps:input.caps) {
                            OwnedEpochSafePrefixProposal.materialize(selection,epoch:input.epoch,scratch:&q)
                            prefixAlpha=selection.alpha
                        }
                    }
                    let c=try check(q,sweep)
                    if let a=prefixAlpha {
                        w.observation?.recordSafePrefix(alpha:a,vertexCount:n,checkpoint:c)
                    }
#else
                    let c=try check(q,sweep)
#endif
                    checkpoints.append(c)
                    if c.passed,let metric=c.metric,let movement=c.maximumDisplacement,
                       movement>0,q != input.epoch,metric<bestMetric {
                        try w.debit(.copies,2*n);best=q;bestMetric=metric;bestSweep=sweep;bestMovement=movement
                    }
                }
            }
        } catch let failure as Failure {
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
            if failure.fatal {w.observation?.endStage("sweeps");captureDiagnostic(failure)}
#endif
            if failure.fatal {throw failure};stopped=failure.reason
        } catch {throw Failure("arithmetic_\(error)",fatal:true)}
#if BALLOON_OWNED_EPOCH_PROJECTOR_DIAGNOSTICS
        w.observation?.endStage("sweeps")
        if best==nil {
            let passed=checkpoints.filter{$0.passed}
            let failure:String
            if passed.isEmpty {failure="no_feasible_checkpoint_\(checkpoints.first(where:{ !$0.passed })?.reason ?? "unobserved")"}
            else if passed.allSatisfy({($0.maximumDisplacement ?? 0)<=0}) {failure="no_moving_checkpoint"}
            else {failure="no_selectable_checkpoint"}
            captureDiagnostic(Failure(stopped ?? failure))
        }
#endif
        guard let best else {
            let passed=checkpoints.filter{$0.passed}
            if passed.isEmpty {throw Failure(stopped ?? "no_feasible_checkpoint_\(checkpoints.first(where:{ !$0.passed })?.reason ?? "unobserved")")}
            if passed.allSatisfy({($0.maximumDisplacement ?? 0)<=0}) {throw Failure(stopped ?? "no_moving_checkpoint")}
            throw Failure(stopped ?? "no_selectable_checkpoint")
        }
        try w.selected();try w.debit(.trace,128+16*checkpoints.count)
        return Output(points:best,selectedSweep:bestSweep,metric:bestMetric,maximumDisplacement:bestMovement,
            checkpoints:checkpoints,stoppedReason:stopped,pairCount:pairs.count,marginRows:4*pairs.count,
            originalHistoryRecords:h,conflictingOptions:conflictCount)
    }
}
#endif

#if BALLOON_OWNED_EPOCH_SAFE_PREFIX_SELECTION && BALLOON_OWNED_EPOCH_PROJECTOR_CONSTRUCTION
// SOURCE PROPOSAL ONLY: generic selection-stage value policy. No owner authority.
// Caller must pre-reserve the reviewed O(H+N) work/storage graph and retain all
// existing screen, scalar, motion, currentness and full-dt transaction gates.

enum OwnedEpochSafePrefixProposal {
    typealias V = Vector2
    typealias I = SoftBalloon.RestorationInterval
    typealias H = SoftBalloon.RestorationPair
    struct Selection { let alpha: Double; let historyCount: Int; let halvingCount: Int }
    // One stored rounded axis per row, recomputed deterministically rather than
    // retained in H-sized storage. All four endpoint combinations are scalar loops, with no H-sized storage
    // or per-history endpoint arrays.
    private static func normal(_ h: H, _ epoch: [V], _ next: [Int]) -> V? {
        let edge = epoch[next[h.edge]] - epoch[h.edge]
        let n = V(x: -edge.y * h.sign, y: edge.x * h.sign)
        return n.x.isFinite && n.y.isFinite && n.lengthSquared.isFinite && n.lengthSquared > 0 ? n : nil
    }
    private static func gap(_ n: V, _ a: V, _ b: V) throws -> I {
        let nx = try I(n.x), ny = try I(n.y)
        let dx = try I(b.x) - I(a.x), dy = try I(b.y) - I(a.y)
        return try nx * dx + ny * dy
    }
    private static func reserve(_ h: H, _ axis: V, _ epoch: [V], _ next: [Int]) throws -> Double? {
        var minimum = Double.infinity
        for ai in 0..<2 { for bi in 0..<2 {
            let a = ai == 0 ? h.edge : next[h.edge], b = bi == 0 ? h.a : h.b
            let g = try gap(axis, epoch[a], epoch[b])
            guard g.lo > 0 else { return nil }
            minimum = min(minimum, g.lo)
        }}
        // Upper rounding of half the certified lower bound keeps the chosen
        // threshold explicit; strict positivity and being below min are checked.
        let d = try (I(minimum) * I(0.5)).hi
        return d.isFinite && d > 0 && d < minimum ? d : nil
    }
    private static func point(_ i: Int, _ epoch: [V], _ scratch: [V], _ alpha: Double) -> V {
        let direction = scratch[i] - epoch[i]
        return epoch[i] + direction * alpha
    }
    // Shape and original row identity must already be authenticated by engine
    // input validation. This defensive shape check provides no new authority.
    static func choose(epoch: [V], scratch: [V], next: [Int], history: [H],
                       caps: [SoftBalloon.RestorationCapCheck]) throws -> Selection? {
        let n = epoch.count
        guard (3...256).contains(n), scratch.count == n, next.count == n, caps.count == n,
              (1...128).contains(history.count), next.allSatisfy({(0..<n).contains($0)}) else { return nil }
        for h in history {
            guard (0..<n).contains(h.i), (0..<n).contains(h.j), (0..<n).contains(h.edge),
                  (0..<n).contains(h.a), (0..<n).contains(h.b), h.sign == 1 || h.sign == -1,
                  h.edge == h.i || h.edge == h.j else { return nil }
            let opposite = h.edge == h.i ? h.j : h.i
            guard h.a == opposite, h.b == next[opposite] else { return nil }
        }
        var upper = 1.0
        // Bound the affine prefix by every existing edge cap. The final checkpoint
        // remains authoritative; this avoids submitting a known over-cap pose to it.
        for i in 0..<n {
            let j = next[i], cap = caps[i].bound
            guard caps[i].valid, cap.isFinite, cap > 0 else { return nil }
            func fits(_ alpha: Double) -> Bool {
                let a = point(i, epoch, scratch, alpha), b = point(j, epoch, scratch, alpha)
                let length = a.distance(to: b)
                return length.isFinite && length <= cap
            }
            guard fits(0) else { return nil }
            if !fits(1) {
                var lo = 0.0, hi = 1.0
                for _ in 0..<32 {
                    let mid = lo + (hi - lo) * 0.5
                    if fits(mid) { lo = mid } else { hi = mid }
                }
                upper = min(upper, lo.nextDown)
            }
        }
        for h in history {
            guard let axis = normal(h,epoch,next), let delta = try reserve(h,axis,epoch,next) else { return nil }
            for ai in 0..<2 { for bi in 0..<2 {
                let a = ai == 0 ? h.edge : next[h.edge], b = bi == 0 ? h.a : h.b
                let g0 = try gap(axis,epoch[a],epoch[b]), g1 = try gap(axis,scratch[a],scratch[b])
                if g1.lo < delta {
                    let bound = try ((I(g0.lo)-I(delta))/(I(g0.lo)-I(g1.lo))).lo
                    guard bound.isFinite, bound > 0 else { return nil }
                    upper = min(upper,bound)
                }
            }}
        }
        // If full scratch already satisfies this auxiliary region, preserve it.
        // Exactly the existing finite vocabulary: initial 1 + ten halvings.
        guard upper < 1 else { return nil }
        var alpha = 1.0, halvings = 0
        while alpha > upper && halvings < 52 { alpha *= 0.5; halvings += 1 }
        guard alpha <= upper, alpha > 0, alpha < 1 else { return nil }
        // Certify the actual separately rounded candidate, not only the ideal
        // affine chord. No array is allocated and no second screen is called.
        for h in history {
            guard let axis = normal(h,epoch,next), let delta = try reserve(h,axis,epoch,next) else { return nil }
            for ai in 0..<2 { for bi in 0..<2 {
                let a = ai == 0 ? h.edge : next[h.edge], b = bi == 0 ? h.a : h.b
                let pa = point(a,epoch,scratch,alpha), pb = point(b,epoch,scratch,alpha)
                guard pa.x.isFinite,pa.y.isFinite,pb.x.isFinite,pb.y.isFinite,
                      try gap(axis,pa,pb).lo >= delta else { return nil }
            }}
        }
        return Selection(alpha:alpha,historyCount:history.count,halvingCount:halvings)
    }
    // Only called after complete selection/rounded-gap certification and after
    // the full N copy/mutation reservation. This is intentionally global O(N)
    // endpoint selection, NOT an expansion of support or another global solve.
    static func materialize(_ selection: Selection, epoch: [V], scratch: inout [V]) {
        for i in scratch.indices { scratch[i] = point(i,epoch,scratch,selection.alpha) }
    }
}

#endif

// Construction guidance only. Discrete scheduled poses do not certify motion.
#if BALLOON_OWNED_FORCING_COMPONENT_ADMISSION
import Foundation
struct OwnedScheduledObstructions {
    typealias I=SoftBalloon.RestorationInterval
    struct Discovery {let vertices:[Int],contactWitnesses:Int,capWitnesses:Int,broadCandidates:Int,narrowCandidates:Int}
    enum Refusal:Error {case shape,arithmetic,broadCapacity,narrowCapacity,witnessCapacity}
    static func copyAdmission(n:Int,h:Int,used:Int,limit:Int)->Bool {
        guard (3...256).contains(n),(0...128).contains(h),used>=0,limit>=used else {return false}
        return 123*n+(15*n+1)/2+130 + 5*n+4*h+256 <= limit-used
    }
    static func singleComponent(vertices:[Int],next:[Int],history:[(Int,Int)])throws->Bool {
        let n=next.count
        guard (3...256).contains(n),vertices.count<=24,history.count<=128,
              vertices.allSatisfy({(0..<n).contains($0)}),next.allSatisfy({(0..<n).contains($0)}),
              history.allSatisfy({(0..<n).contains($0.0) && (0..<n).contains($0.1)}) else {throw Refusal.shape}
        guard !vertices.isEmpty else {return true}
        var parent=Array(vertices.indices)
        func root(_ v:Int)->Int {var r=v;while parent[r] != r {r=parent[r]};return r}
        func join(_ a:Int,_ b:Int) {guard let i=vertices.firstIndex(of:a),let j=vertices.firstIndex(of:b) else {return};let x=root(i),y=root(j);if x != y {parent[y]=x}}
        for i in vertices {join(i,next[i])}
        for row in history {
            let a=row.0,b=next[a],c=row.1,d=next[c]
            let f=vertices.contains(a) ? a:vertices.contains(b) ? b:vertices.contains(c) ? c:vertices.contains(d) ? d:-1
            if f>=0 {join(f,a);join(f,b);join(f,c);join(f,d)}
        }
        return vertices.indices.allSatisfy{root($0)==root(0)}
    }
    static func discover(epoch:[Vector2],target:[Vector2],next:[Int],movable:(Int)->Bool,cap:(Int)throws->Double,
                         eligible:(Int,Int)throws->Bool,charge:(Bool)throws->Void = {_ in}) throws -> Discovery {
        let n=epoch.count
        guard (3...256).contains(n),target.count==n,next.count==n,
            next.allSatisfy({(0..<n).contains($0)}),
            epoch.allSatisfy({$0.x.isFinite && $0.y.isFinite}),
            target.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {throw Refusal.shape}
        func point(_ i:Int,_ k:Int)->Vector2 {
            k==0 ? epoch[i]:k==16 ? target[i]:epoch[i]+(target[i]-epoch[i])*(Double(k)/16)
        }
        struct Box {var lx:Double,hx:Double,ly:Double,hy:Double}
        var boxes=[Box]();boxes.reserveCapacity(n)
        for i in 0..<n {
            let j=next[i];var b=Box(lx:epoch[i].x,hx:epoch[i].x,ly:epoch[i].y,hy:epoch[i].y)
            for k in 0...16 {
                let a=point(i,k),c=point(j,k)
                guard a.x.isFinite,a.y.isFinite,c.x.isFinite,c.y.isFinite else {throw Refusal.arithmetic}
                b.lx=min(b.lx,min(a.x,c.x));b.hx=max(b.hx,max(a.x,c.x))
                b.ly=min(b.ly,min(a.y,c.y));b.hy=max(b.hy,max(a.y,c.y))
            }
            boxes.append(b)
        }
        var vertices=[Int]();vertices.reserveCapacity(24)
        var contacts=0,capCount=0,broad=0,narrow=0
        func select(_ i:Int)throws {
            if !vertices.contains(i) {guard vertices.count<24 else {throw Refusal.witnessCapacity};vertices.append(i)}
        }
        // All fixed cap obstructions, not only the first failing edge or step.
        for i in 0..<n {
            let j=next[i];if movable(i) || movable(j) {continue}
            let bound=try cap(i);guard bound.isFinite,bound>0 else {throw Refusal.arithmetic}
            var violates=false
            for k in 0...16 {let length=(point(j,k)-point(i,k)).length;guard length.isFinite else {throw Refusal.arithmetic};if length>bound {violates=true}}
            if violates {capCount+=1;try select(i);try select(j)}
        }
        func orient(_ a:Vector2,_ b:Vector2,_ p:Vector2)throws->I {
            let ax=try I(a.x),ay=try I(a.y),bx=try I(b.x),by=try I(b.y),px=try I(p.x),py=try I(p.y)
            return try (bx-ax)*(py-ay)-(by-ay)*(px-ax)
        }
        func opposite(_ a:I,_ b:I)->Bool {(a.lo>0 && b.hi<0) || (a.hi<0 && b.lo>0)}
        for i in 0..<n {let f=next[i]
            for j in (i+1)..<n {let g=next[j]
                if movable(i) || movable(f) || movable(j) || movable(g) || i==g || j==f || f==g {continue}
                let a=boxes[i],b=boxes[j]
                if a.hx<b.lx || b.hx<a.lx || a.hy<b.ly || b.hy<a.ly {continue}
                guard broad<8*n else {throw Refusal.broadCapacity};try charge(false);broad+=1
                if try !eligible(i,j) {continue}
                var witness=false
                for k in 0...16 {
                    let a=point(i,k),b=point(f,k),p=point(j,k),r=point(g,k)
                    if max(a.x,b.x)<min(p.x,r.x) || max(p.x,r.x)<min(a.x,b.x)
                        || max(a.y,b.y)<min(p.y,r.y) || max(p.y,r.y)<min(a.y,b.y) {continue}
                    guard narrow<8*n else {throw Refusal.narrowCapacity};try charge(true);narrow+=1
                    let x=try orient(a,b,p),y=try orient(a,b,r),z=try orient(p,r,a),t=try orient(p,r,b)
                    if opposite(x,y) && opposite(z,t) {witness=true}
                }
                if witness {contacts+=1;try select(i);try select(f);try select(j);try select(g)}
            }
        }
        return .init(vertices:vertices.sorted(),contactWitnesses:contacts,capWitnesses:capCount,broadCandidates:broad,narrowCandidates:narrow)
    }
}
#endif
