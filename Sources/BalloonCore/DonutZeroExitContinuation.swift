#if BALLOON_DONUT_ZERO_EXIT_RESIZE_TRANSFER
import Foundation
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
// Isolated selected-owner continuation. No admission authority is represented.
enum DonutZeroExitFailure: Error {
    case binding, invalidProgress, nonuniqueRigidFrame, invalidHomotopy
    case workLimit(String)
}
final class DonutZeroExitWorkBudget {
    enum Phase { case runtimeSubstep, replacementConstruction }
    let owner: ObjectIdentifier
    let phase: Phase
    let requestLimit: Int
    private(set) var requests = 0
    private(set) var freeRefinements = 0
    private(set) var supportedEOS = 0
    private(set) var shapeInverses = 0
    private(set) var validations = 0
    private(set) var terminalGeometryQueries = 0
    private(set) var inheritedPostFitValidations = 0
    var terminalInverseIterationUpperBound:Int {terminalGeometryQueries*64}
    var bodyStockInverseIterationUpperBound:Int {freeRefinements*80}
    var bodyShapeInverseIterationUpperBound:Int {shapeInverses*80}
    var bodyInverseEvaluationUpperBound:Int {(freeRefinements+shapeInverses)*(2+3*80)}
    private(set) var denied = 0
    convenience init(owner: SoftBalloon, phase: Phase) {
        self.init(ownerIdentity:ObjectIdentifier(owner),phase:phase)
    }
    init(ownerIdentity:ObjectIdentifier,phase:Phase) {
        self.owner=ownerIdentity;self.phase=phase
        requestLimit = phase == .runtimeSubstep ? 5 : 1
    }
    private func charge(_ value: inout Int, limit: Int, name: String) throws {
        guard value < limit else { denied += 1;throw DonutZeroExitFailure.workLimit(name) }
        value += 1
    }
    var report:[String:Int] {[
        "requests":requests,"freeRefinements":freeRefinements,"supportedEOS":supportedEOS,
        "shapeInverseRefinements":shapeInverses,"constructionValidations":validations,
        "inheritedPostFitValidations":inheritedPostFitValidations,
        "terminalGeometryQueries":terminalGeometryQueries,
        "terminalInverseIterationUpperBound":terminalInverseIterationUpperBound,
        "bodyStockInverseIterationUpperBound":bodyStockInverseIterationUpperBound,
        "bodyShapeInverseIterationUpperBound":bodyShapeInverseIterationUpperBound,
        "bodyInverseEvaluationUpperBound":bodyInverseEvaluationUpperBound,"denied":denied]}
    func chargeRequest() throws { try charge(&requests,limit:requestLimit,name:"free_target_requests") }
    func chargeFreeRefinement() throws { try charge(&freeRefinements,limit:phase == .runtimeSubstep ? requestLimit*12 : 0,name:"free_root_refinements") }
    func chargeSupportedEOS() throws { try charge(&supportedEOS,limit:requestLimit,name:"supported_eos") }
    func chargeShapeInverse() throws { try charge(&shapeInverses,limit:phase == .runtimeSubstep ? requestLimit*(12*12+12) : 12,name:"shape_inverse_refinements") }
    func chargeTerminalGeometry() throws { try charge(&terminalGeometryQueries,limit:phase == .runtimeSubstep ? requestLimit*2 : 0,name:"terminal_geometry_queries") }
    func chargeInheritedPostFitValidation() throws { try charge(&inheritedPostFitValidations,limit:1,name:"inherited_post_fit_validation") }
    func chargeValidation() throws { try charge(&validations,limit:phase == .runtimeSubstep ? requestLimit*4 : 1,name:"full_target_validations") }
}
struct DonutZeroExitQueryBinding: Equatable {
    let owner: ObjectIdentifier
    let incarnation: UUID
    let reference: String
    let source: String
    let ownerRevision: UInt64
    let transitionGeneration: UInt64
    let materialIdentity: String
    let poseBits: [UInt64]
    let molesBits: UInt64
    let ambientBits: [UInt64]
    let destinationSoftnessBits: UInt64
    let progressBits: UInt64
}
struct DonutZeroExitSupportedGeometry {
    let binding: DonutZeroExitQueryBinding
    let points: [Vector2]
    let bodyArea: Double
    let throatArea: Double
    let guides: DonutZeroExitAuthoredGuides
    let destinationFilterState: DonutZeroExitDestinationFilterState
    let freeDestinationPressure: Double?
}
struct DonutZeroExitAnchor {
    let source:String
    let captureRoot:ObjectIdentifier
    let captureGeneration:UInt64
    let captureRevision:UInt64
    let incarnation: UUID
    let reference: String
    let generation: UInt64
    let points: [Vector2]
    let masses: [Double]
    let guides: DonutZeroExitAuthoredGuides
    let startTime: Double
    let duration: Double
    let destinationSoftness: Double
    let captureIncarnation:UUID
    let captureReference:String
    let captureTransported:Bool
    init(source:String,captureRoot:ObjectIdentifier,captureGeneration:UInt64,
        captureRevision:UInt64,incarnation:UUID,reference:String,generation:UInt64,
        points:[Vector2],masses:[Double],guides:DonutZeroExitAuthoredGuides,
        startTime:Double,duration:Double,destinationSoftness:Double,
        captureIncarnation:UUID?=nil,captureReference:String?=nil,captureTransported:Bool=false) {
        self.source=source;self.captureRoot=captureRoot;self.captureGeneration=captureGeneration
        self.captureRevision=captureRevision;self.incarnation=incarnation;self.reference=reference
        self.generation=generation;self.points=points;self.masses=masses;self.guides=guides
        self.startTime=startTime;self.duration=duration;self.destinationSoftness=destinationSoftness
        self.captureIncarnation=captureIncarnation ?? incarnation
        self.captureReference=captureReference ?? reference;self.captureTransported=captureTransported
    }
}
#endif
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
struct DonutTerminalFilterInput:Equatable {
    let imposedPressure: Double
    let previousPressureReference: Double?
    let previousArea: Double?
    let dt: Double
    let pressureDeadband: Double
    let followsChamberInflation: Bool
    let deflatedArea: Double
    let branchLambda: Double?
    let chamberInflation: Double
    let smoothing: Double
    let squeezedSelectedNozzle: Bool
    let standardArea: Double
    let growthLimit: Double
}
struct DonutTerminalFilterResult:Equatable {
    let solvePressure: Double
    let proposedPressureReference: Double?
    let rawArea: Double
    let area: Double
}
enum DonutTerminalFilter {
    // One pure factor of the inherited target filter sequence. The caller owns
    // storage/commit. Evaluating hypothetical gas states does not mutate Region.
    static func pressure(_ x:DonutTerminalFilterInput) -> (value:Double,reference:Double?) {
        var solvePressure=x.imposedPressure
        var pressureReference=x.previousPressureReference
        if x.pressureDeadband>0,let ref=x.previousPressureReference,
           abs(solvePressure-ref)<=x.pressureDeadband*Swift.max(abs(ref),1.0) {
            solvePressure=ref
        } else {pressureReference=solvePressure}
        return (solvePressure,pressureReference)
    }
    static func resolve(_ x:DonutTerminalFilterInput,
        rawArea:(Double)throws->Double) throws -> DonutTerminalFilterResult {
        let p=pressure(x)
        let raw=try rawArea(p.value)
        return finish(x,solvePressure:p.value,pressureReference:p.reference,raw:raw)
    }
    // The ordinary caller can commit the pressure proposal before its throwing
    // raw solve, exactly as before, then call this same remaining filter law.
    static func finish(_ x:DonutTerminalFilterInput,solvePressure:Double,
        pressureReference:Double?,raw:Double) -> DonutTerminalFilterResult {
        var target=raw
        if x.followsChamberInflation,x.deflatedArea>1e-12,
           let anchor=x.branchLambda,anchor>2.0 {
            let cap=1.0+(anchor-1.0)*(x.chamberInflation/0.6)
            target=Swift.min(target,x.deflatedArea*cap*cap)
        }
        if x.smoothing>0,x.dt>0,let previous=x.previousArea,previous>0 {
            let k=1.0-Foundation.exp(-x.dt/x.smoothing)
            target=previous+(target-previous)*k
        }
        if x.squeezedSelectedNozzle {target=Swift.min(target,x.standardArea)}
        if x.growthLimit.isFinite,let previous=x.previousArea,previous>0 {
            let limit=x.growthLimit
            target=min(max(target,previous/limit),previous*limit)
        }
        return .init(solvePressure:solvePressure,proposedPressureReference:pressureReference,rawArea:raw,area:target)
    }
}
#endif
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
enum DonutZeroExitMaterialOptions {
    // Shared by enabled ordinary currentOptions and selected owner destination
    // copies. Every unrelated SolverOptions field is preserved bit-for-bit.
    static func applying(softness s:Double,to original:SolverOptions) -> SolverOptions {
        var o=original
        o.localNeckRigidMode=s<=0
        if s<=0 {
            o.shapeMatchingBeta=1.0;o.tensionScale=1.0
        } else if s>=100 {
            o.shapeMatchingBeta=SoftnessMapping.shapeMatchingBeta(100)
            o.tensionScale=0.0
        } else {
            o.shapeMatchingBeta=SoftnessMapping.shapeMatchingBeta(s)
            o.tensionScale=SoftnessMapping.tensionScale(s)
        }
        return o
    }
}
#endif
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
// Draft value state only. No execution/admission authority is represented.
// Production wrapper must supply an authenticated accepted-owner snapshot.
// An immutable prescribed-support value, never owner/execution authority.
// Only authenticated SoftBalloon stores/capture commands propose these records.
struct DonutZeroExitSupportRecord {
    enum Origin { case installedRuntimeTarget, acceptedCommandCapture }
    let origin:Origin
    let transitionGeneration:UInt64
    let points:[Vector2]
    let guides:DonutZeroExitAuthoredGuides
}
struct DonutZeroExitLifecycle {
    enum Mode { case ordinary, supportedExit, refrozen }
    struct Accepted {
        var mode:Mode = .ordinary
        var anchor:DonutZeroExitAnchor?
        var generation:UInt64 = 0
        var progress:Double = 0
        var pressureReference:Double?
        var terminalArea:Double?
        var support:DonutZeroExitSupportRecord?
    }
    struct Working {
        let frame:UInt64
        let acceptedGeneration:UInt64
        var next:Accepted
        var preparedRevision:UInt64?
        var preparedOptions:SolverOptions?
        var pendingPressureReference:Double?
        var pendingTerminalArea:Double?
        var pendingSupport:DonutZeroExitSupportRecord?
    }
    private(set) var accepted=Accepted()
    private(set) var working:Working?

    mutating func begin(frame:UInt64,currentPressureReference:Double?,currentTerminalArea:Double?) throws {
        guard working == nil else {throw DonutZeroExitFailure.binding}
        let filter = try accepted.mode == .ordinary
            ? DonutZeroExitDestinationFilterState(pressureReference:currentPressureReference,authoredTerminalArea:currentTerminalArea)
            : DonutZeroExitDestinationFilterState(pressureReference:accepted.pressureReference,authoredTerminalArea:accepted.terminalArea)
        working=Working(frame:frame,acceptedGeneration:accepted.generation,next:accepted,
            preparedRevision:nil,preparedOptions:nil,pendingPressureReference:filter.pressureReference,pendingTerminalArea:filter.authoredTerminalArea,pendingSupport:accepted.support)
    }
    // Existing command order calls this only when LinearTransition actually
    // retargeted. It records no elapsed progress and grants no runtime permit.
    mutating func retarget(anchor:DonutZeroExitAnchor,wasFrozen:Bool) throws {
        guard var w=working,w.next.generation<UInt64.max else {throw DonutZeroExitFailure.binding}
        guard wasFrozen || w.next.mode != .ordinary else {return}
        guard anchor.generation == w.next.generation+1 else {throw DonutZeroExitFailure.binding}
        w.next.generation=anchor.generation
        w.next.anchor=anchor
        w.next.progress=0
        w.next.mode=anchor.destinationSoftness == 0 ? .refrozen : .supportedExit
        w.pendingSupport=DonutZeroExitSupportRecord(origin:.acceptedCommandCapture,
            transitionGeneration:anchor.generation,points:anchor.points,guides:anchor.guides)
        w.preparedRevision=nil;w.preparedOptions=nil
        working=w
    }
    // Commands that preserve arrays but alter owner revision invalidate entry
    // context. They do not manufacture a replacement epoch or rebuild targets.
    mutating func invalidateEntry() throws {
        guard var w=working else {throw DonutZeroExitFailure.binding}
        w.preparedRevision=nil;w.preparedOptions=nil;working=w
    }
    mutating func prepare(revision:UInt64,options:SolverOptions,elapsed:Double) throws {
        guard var w=working,elapsed.isFinite,elapsed>=0 else {throw DonutZeroExitFailure.binding}
        if w.next.mode == .supportedExit {
            guard let anchor=w.next.anchor,anchor.duration.isFinite,anchor.duration>=0 else {throw DonutZeroExitFailure.binding}
            let progress=anchor.duration>0 ? Swift.min(elapsed/anchor.duration,1.0) : 1.0
            guard progress>=w.next.progress else {throw DonutZeroExitFailure.invalidProgress}
            w.next.progress=progress
            // Endpoint numerical path uses ordinary resolver and same proposed
            // filter state. Mode retirement occurs only in accepted commit.
        }
        w.preparedRevision=revision;w.preparedOptions=options;working=w
    }
    mutating func proposeFilterState(_ filter:DonutZeroExitDestinationFilterState) throws {
        guard var w=working,w.preparedRevision != nil else {throw DonutZeroExitFailure.binding}
        w.pendingPressureReference=filter.pressureReference
        w.pendingTerminalArea=filter.authoredTerminalArea
        working=w
    }
    mutating func proposeFilterState(pressureReference:Double?,terminalArea:Double) throws {
        guard var w=working,w.preparedRevision != nil else {throw DonutZeroExitFailure.binding}
        guard terminalArea.isFinite,terminalArea>0 else {throw DonutZeroExitFailure.binding}
        w.pendingPressureReference=pressureReference;w.pendingTerminalArea=terminalArea;working=w
    }
    // A settings batch can inspect a frozen owner without changing softness.
    // Such a frame never activated B2 and must not overwrite ordinary filters.
    mutating func discardIfUnactivated(frame:UInt64) throws -> Bool {
        guard let w=working else {return false}
        guard w.frame==frame else {throw DonutZeroExitFailure.binding}
        guard accepted.mode == .ordinary,w.next.mode == .ordinary else {return false}
        working=nil
        return true
    }
    // The wrapper stages both goal values before this call. After this succeeds
    // their paired assignment is nonthrowing. Hypothetical queries never call it.
    mutating func proposeSupport(_ record:DonutZeroExitSupportRecord) throws {
        guard var w=working,w.preparedRevision != nil,w.next.mode != .ordinary,
              let anchor=w.next.anchor,record.transitionGeneration==w.next.generation,
              record.points.count==anchor.points.count,
              record.points.allSatisfy({$0.x.isFinite && $0.y.isFinite}),
              record.guides.body.isFinite,record.guides.terminal.isFinite else {
            throw DonutZeroExitFailure.binding
        }
        w.pendingSupport=record;working=w
    }
    // Value staging only. A same-file opaque constructor wrapper must first
    // authenticate/rebind the new sealed owner and preserve actual command order.
    mutating func stageReplacement(frame:UInt64,transferred:Accepted,
        filter:DonutZeroExitDestinationFilterState) throws {
        guard working==nil,accepted.mode == .ordinary,accepted.generation==0,
              accepted.anchor==nil,transferred.mode != .ordinary,transferred.generation>0,
              let anchor=transferred.anchor,let support=transferred.support,
              anchor.generation==transferred.generation,
              support.transitionGeneration==transferred.generation,
              transferred.progress.isFinite,(0...1).contains(transferred.progress),
              transferred.mode != .refrozen || transferred.progress==0,
              anchor.points.count==support.points.count else {throw DonutZeroExitFailure.binding}
        working=Working(frame:frame,acceptedGeneration:accepted.generation,next:transferred,
            preparedRevision:nil,preparedOptions:nil,
            pendingPressureReference:filter.pressureReference,
            pendingTerminalArea:filter.authoredTerminalArea,pendingSupport:support)
    }
    func prepareCommit(frame:UInt64) throws -> Accepted {
        guard let w=working,w.frame==frame,w.acceptedGeneration==accepted.generation else {throw DonutZeroExitFailure.binding}
        var next=w.next
        next.pressureReference=w.pendingPressureReference
        next.terminalArea=w.pendingTerminalArea
        next.support=w.pendingSupport
        if next.mode == .supportedExit,next.progress == 1 {
            next.mode = .ordinary;next.anchor=nil;next.support=nil
        } else if next.mode != .ordinary {
            guard let support=next.support,support.transitionGeneration==next.generation,
                  next.progress==0 || support.origin == .installedRuntimeTarget else {
                throw DonutZeroExitFailure.binding
            }
        }
        return next
    }
    // Caller computes/validates commit value BEFORE registerCurrentPublications.
    // This assignment happens AFTER successful registration and cannot throw.
    mutating func commit(_ prepared:Accepted) {accepted=prepared;working=nil}
    mutating func discard() {working=nil}
}
struct DonutZeroExitPreparedEntry {
    enum Phase { case gasReadout, solver, constraints }
    let owner:ObjectIdentifier
    let incarnation:UUID
    let reference:String
    let source:String
    let acceptedRoot:ObjectIdentifier
    let acceptedGeneration:UInt64
    let entryRevision:UInt64
    let frame:UInt64
    let anchorGeneration:UInt64
    let materialIdentity:String
    let nozzle:NozzleDescriptor
    let isTied:Bool
    let localMaterialBits:[UInt64]
    let options:SolverOptions
    let env:GasEnvironment
    let dt:Double
    let progress:Double
    let previousTerminalArea:Double?
    let previousTerminalPressureReference:Double?
    var phase:Phase = .gasReadout
    var freeGasReadoutPressure:Double?
#if BALLOON_DONUT_ZERO_EXIT_ENDPOINT_HANDOFF
    var endpointGoalsInstalled=false
    var endpointGoalHandoffPending:Bool {progress==1 && !endpointGoalsInstalled}
#endif
}
// Stored members are injected only into the existing SoftBalloon class, under
// the isolated experiment flag. They are not globals or independently issued
// capabilities. Only its authenticated World wrapper creates an entry.
/*
    private var donutExitLifecycle=DonutZeroExitLifecycle()
    private var donutExitPrepared:DonutZeroExitPreparedEntry?
    private var donutExitBudget:DonutZeroExitWorkBudget?
    private var donutExitWorkingAnchor:DonutZeroExitAnchor? {
        donutExitLifecycle.working?.next.anchor
    }
    var donutZeroExitSupportActive:Bool {
        donutExitLifecycle.working?.next.mode == .supportedExit
            && donutExitPrepared.map {$0.progress<1} == true
    }
*/
struct DonutZeroExitAcceptedFrameCapture {
    // Current owner binding, distinct from the original accepted observation.
    let epoch:NC7DonutColdSettlingPermit.Epoch
    let acceptedOrigin:NC7DonutColdSettlingPermit.Epoch
    let transported:Bool
    let points:[Vector2]
    let masses:[Double]
    let guides:DonutZeroExitAuthoredGuides
    init(epoch:NC7DonutColdSettlingPermit.Epoch,points:[Vector2],masses:[Double],
         guides:DonutZeroExitAuthoredGuides) {
        self.epoch=epoch;self.acceptedOrigin=epoch;self.transported=false
        self.points=points;self.masses=masses;self.guides=guides
    }
    // Value-only initializer. The opaque SoftBalloon constructor must validate
    // origin, sequential transport and the real new sealed epoch before use.
    init(reboundEpoch:NC7DonutColdSettlingPermit.Epoch,
         acceptedOrigin:NC7DonutColdSettlingPermit.Epoch,
         transportedPoints:[Vector2],replacementMasses:[Double],
         guides:DonutZeroExitAuthoredGuides) {
        self.epoch=reboundEpoch;self.acceptedOrigin=acceptedOrigin;self.transported=true
        self.points=transportedPoints;self.masses=replacementMasses;self.guides=guides
    }
}
// Additional owner stored member:
// private var donutExitAcceptedFrameCapture:DonutZeroExitAcceptedFrameCapture?
extension DonutZeroExitPreparedEntry {
    // Pure comparison only. Production obtains epoch from the existing ready
    // root validator BEFORE calling this; true is never an admission permit.
    func matchesBegin(owner actualOwner:ObjectIdentifier,epoch:NC7DonutColdSettlingPermit.Epoch,
        source actualSource:String,dt actualDT:Double,env actualEnvironment:GasEnvironment,
        options actualOptions:SolverOptions,material actualMaterial:String?,
        localBits:[UInt64],nozzle actualNozzle:NozzleDescriptor?,tied:Bool) -> Bool {
        phase == .solver && dt.bitPattern==actualDT.bitPattern && env==actualEnvironment
            && options==actualOptions && owner==actualOwner && incarnation==epoch.incarnation
            && reference==epoch.reference && acceptedRoot==epoch.root
            && acceptedGeneration==epoch.generation && entryRevision==epoch.revision
            && source==actualSource && materialIdentity==actualMaterial
            && nozzle==actualNozzle && isTied==tied && localMaterialBits==localBits
    }
}
#endif
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
// Unintegrated value helper proposal. Authored cap/display labels only;
// no geometry/EOS/owner admission is represented by these values.
struct DonutZeroExitAuthoredGuides: Equatable {
    let body: Double
    let terminal: Double
    init(body:Double,terminal:Double) throws {
        guard body.isFinite,terminal.isFinite else {throw DonutZeroExitFailure.binding}
        self.body=body;self.terminal=terminal
    }
    func continuing(to destination:Self,progress:Double) throws -> Self {
        guard progress.isFinite,progress>=0,progress<=1 else {throw DonutZeroExitFailure.invalidProgress}
        if progress==0 {return self}
        if progress==1 {return destination}
        // Same global transition progress as whole-boundary support G.
        // Does not claim either scalar is the inverse area of G.
        return try Self(body:(1-progress)*body+progress*destination.body,
                        terminal:(1-progress)*terminal+progress*destination.terminal)
    }
}
// Unintegrated value contract. This is ordinary authored filter history,
// never the measured post-rewrite D or supported G throat area.
struct DonutZeroExitDestinationFilterState: Equatable {
    let pressureReference: Double?
    let authoredTerminalArea: Double?
    init(pressureReference:Double?,authoredTerminalArea:Double?) throws {
        guard pressureReference.map({$0.isFinite}) ?? true,
              authoredTerminalArea.map({$0.isFinite && $0>0}) ?? true else {
            throw DonutZeroExitFailure.binding
        }
        self.pressureReference=pressureReference
        self.authoredTerminalArea=authoredTerminalArea
    }
}
// A free resolver returns this alongside its already validated geometry.
// Guides precede rigid placement/knot rewrites; history comes from t.area.
// Physical areas are measured separately by the supported G resolver.
struct DonutZeroExitFreeDestination {
    let points: [Vector2]
    let guides: DonutZeroExitAuthoredGuides
    let filterState: DonutZeroExitDestinationFilterState
}
#endif
#else
import Foundation
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
// Isolated selected-owner continuation. No admission authority is represented.
enum DonutZeroExitFailure: Error {
    case binding, invalidProgress, nonuniqueRigidFrame, invalidHomotopy
    case workLimit(String)
}
final class DonutZeroExitWorkBudget {
    enum Phase { case runtimeSubstep }
    let owner: ObjectIdentifier
    let phase: Phase
    let requestLimit: Int
    private(set) var requests = 0
    private(set) var freeRefinements = 0
    private(set) var supportedEOS = 0
    private(set) var shapeInverses = 0
    private(set) var validations = 0
    private(set) var terminalGeometryQueries = 0
    private(set) var inheritedPostFitValidations = 0
    var terminalInverseIterationUpperBound:Int {terminalGeometryQueries*64}
    var bodyStockInverseIterationUpperBound:Int {freeRefinements*80}
    var bodyShapeInverseIterationUpperBound:Int {shapeInverses*80}
    var bodyInverseEvaluationUpperBound:Int {(freeRefinements+shapeInverses)*(2+3*80)}
    private(set) var denied = 0
    convenience init(owner: SoftBalloon, phase: Phase) {
        self.init(ownerIdentity:ObjectIdentifier(owner),phase:phase)
    }
    init(ownerIdentity:ObjectIdentifier,phase:Phase) {
        self.owner=ownerIdentity;self.phase=phase
        requestLimit = 5
    }
    private func charge(_ value: inout Int, limit: Int, name: String) throws {
        guard value < limit else { denied += 1;throw DonutZeroExitFailure.workLimit(name) }
        value += 1
    }
    var report:[String:Int] {[
        "requests":requests,"freeRefinements":freeRefinements,"supportedEOS":supportedEOS,
        "shapeInverseRefinements":shapeInverses,"constructionValidations":validations,
        "inheritedPostFitValidations":inheritedPostFitValidations,
        "terminalGeometryQueries":terminalGeometryQueries,
        "terminalInverseIterationUpperBound":terminalInverseIterationUpperBound,
        "bodyStockInverseIterationUpperBound":bodyStockInverseIterationUpperBound,
        "bodyShapeInverseIterationUpperBound":bodyShapeInverseIterationUpperBound,
        "bodyInverseEvaluationUpperBound":bodyInverseEvaluationUpperBound,"denied":denied]}
    func chargeRequest() throws { try charge(&requests,limit:requestLimit,name:"free_target_requests") }
    func chargeFreeRefinement() throws { try charge(&freeRefinements,limit:requestLimit*12,name:"free_root_refinements") }
    func chargeSupportedEOS() throws { try charge(&supportedEOS,limit:requestLimit,name:"supported_eos") }
    func chargeShapeInverse() throws { try charge(&shapeInverses,limit:requestLimit*(12*12+12),name:"shape_inverse_refinements") }
    func chargeTerminalGeometry() throws { try charge(&terminalGeometryQueries,limit:requestLimit*2,name:"terminal_geometry_queries") }
    func chargeInheritedPostFitValidation() throws { try charge(&inheritedPostFitValidations,limit:1,name:"inherited_post_fit_validation") }
    func chargeValidation() throws { try charge(&validations,limit:requestLimit*4,name:"full_target_validations") }
}
struct DonutZeroExitQueryBinding: Equatable {
    let owner: ObjectIdentifier
    let incarnation: UUID
    let reference: String
    let source: String
    let ownerRevision: UInt64
    let transitionGeneration: UInt64
    let materialIdentity: String
    let poseBits: [UInt64]
    let molesBits: UInt64
    let ambientBits: [UInt64]
    let destinationSoftnessBits: UInt64
    let progressBits: UInt64
}
struct DonutZeroExitSupportedGeometry {
    let binding: DonutZeroExitQueryBinding
    let points: [Vector2]
    let bodyArea: Double
    let throatArea: Double
    let guides: DonutZeroExitAuthoredGuides
    let destinationFilterState: DonutZeroExitDestinationFilterState
    let freeDestinationPressure: Double?
}
struct DonutZeroExitAnchor {
    let source:String
    let captureRoot:ObjectIdentifier
    let captureGeneration:UInt64
    let captureRevision:UInt64
    let incarnation: UUID
    let reference: String
    let generation: UInt64
    let points: [Vector2]
    let masses: [Double]
    let guides: DonutZeroExitAuthoredGuides
    let startTime: Double
    let duration: Double
    let destinationSoftness: Double
}
#endif
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
struct DonutTerminalFilterInput:Equatable {
    let imposedPressure: Double
    let previousPressureReference: Double?
    let previousArea: Double?
    let dt: Double
    let pressureDeadband: Double
    let followsChamberInflation: Bool
    let deflatedArea: Double
    let branchLambda: Double?
    let chamberInflation: Double
    let smoothing: Double
    let squeezedSelectedNozzle: Bool
    let standardArea: Double
    let growthLimit: Double
}
struct DonutTerminalFilterResult:Equatable {
    let solvePressure: Double
    let proposedPressureReference: Double?
    let rawArea: Double
    let area: Double
}
enum DonutTerminalFilter {
    // One pure factor of the inherited target filter sequence. The caller owns
    // storage/commit. Evaluating hypothetical gas states does not mutate Region.
    static func pressure(_ x:DonutTerminalFilterInput) -> (value:Double,reference:Double?) {
        var solvePressure=x.imposedPressure
        var pressureReference=x.previousPressureReference
        if x.pressureDeadband>0,let ref=x.previousPressureReference,
           abs(solvePressure-ref)<=x.pressureDeadband*Swift.max(abs(ref),1.0) {
            solvePressure=ref
        } else {pressureReference=solvePressure}
        return (solvePressure,pressureReference)
    }
    static func resolve(_ x:DonutTerminalFilterInput,
        rawArea:(Double)throws->Double) throws -> DonutTerminalFilterResult {
        let p=pressure(x)
        let raw=try rawArea(p.value)
        return finish(x,solvePressure:p.value,pressureReference:p.reference,raw:raw)
    }
    // The ordinary caller can commit the pressure proposal before its throwing
    // raw solve, exactly as before, then call this same remaining filter law.
    static func finish(_ x:DonutTerminalFilterInput,solvePressure:Double,
        pressureReference:Double?,raw:Double) -> DonutTerminalFilterResult {
        var target=raw
        if x.followsChamberInflation,x.deflatedArea>1e-12,
           let anchor=x.branchLambda,anchor>2.0 {
            let cap=1.0+(anchor-1.0)*(x.chamberInflation/0.6)
            target=Swift.min(target,x.deflatedArea*cap*cap)
        }
        if x.smoothing>0,x.dt>0,let previous=x.previousArea,previous>0 {
            let k=1.0-Foundation.exp(-x.dt/x.smoothing)
            target=previous+(target-previous)*k
        }
        if x.squeezedSelectedNozzle {target=Swift.min(target,x.standardArea)}
        if x.growthLimit.isFinite,let previous=x.previousArea,previous>0 {
            let limit=x.growthLimit
            target=min(max(target,previous/limit),previous*limit)
        }
        return .init(solvePressure:solvePressure,proposedPressureReference:pressureReference,rawArea:raw,area:target)
    }
}
#endif
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
enum DonutZeroExitMaterialOptions {
    // Shared by enabled ordinary currentOptions and selected owner destination
    // copies. Every unrelated SolverOptions field is preserved bit-for-bit.
    static func applying(softness s:Double,to original:SolverOptions) -> SolverOptions {
        var o=original
        o.localNeckRigidMode=s<=0
        if s<=0 {
            o.shapeMatchingBeta=1.0;o.tensionScale=1.0
        } else if s>=100 {
            o.shapeMatchingBeta=SoftnessMapping.shapeMatchingBeta(100)
            o.tensionScale=0.0
        } else {
            o.shapeMatchingBeta=SoftnessMapping.shapeMatchingBeta(s)
            o.tensionScale=SoftnessMapping.tensionScale(s)
        }
        return o
    }
}
#endif
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
// Draft value state only. No execution/admission authority is represented.
// Production wrapper must supply an authenticated accepted-owner snapshot.
struct DonutZeroExitLifecycle {
    enum Mode { case ordinary, supportedExit, refrozen }
    struct Accepted {
        var mode:Mode = .ordinary
        var anchor:DonutZeroExitAnchor?
        var generation:UInt64 = 0
        var progress:Double = 0
        var pressureReference:Double?
        var terminalArea:Double?
    }
    struct Working {
        let frame:UInt64
        let acceptedGeneration:UInt64
        var next:Accepted
        var preparedRevision:UInt64?
        var preparedOptions:SolverOptions?
        var pendingPressureReference:Double?
        var pendingTerminalArea:Double?
    }
    private(set) var accepted=Accepted()
    private(set) var working:Working?

    mutating func begin(frame:UInt64,currentPressureReference:Double?,currentTerminalArea:Double?) throws {
        guard working == nil else {throw DonutZeroExitFailure.binding}
        let filter = try accepted.mode == .ordinary
            ? DonutZeroExitDestinationFilterState(pressureReference:currentPressureReference,authoredTerminalArea:currentTerminalArea)
            : DonutZeroExitDestinationFilterState(pressureReference:accepted.pressureReference,authoredTerminalArea:accepted.terminalArea)
        working=Working(frame:frame,acceptedGeneration:accepted.generation,next:accepted,
            preparedRevision:nil,preparedOptions:nil,pendingPressureReference:filter.pressureReference,pendingTerminalArea:filter.authoredTerminalArea)
    }
    // Existing command order calls this only when LinearTransition actually
    // retargeted. It records no elapsed progress and grants no runtime permit.
    mutating func retarget(anchor:DonutZeroExitAnchor,wasFrozen:Bool) throws {
        guard var w=working,w.next.generation<UInt64.max else {throw DonutZeroExitFailure.binding}
        guard wasFrozen || w.next.mode != .ordinary else {return}
        guard anchor.generation == w.next.generation+1 else {throw DonutZeroExitFailure.binding}
        w.next.generation=anchor.generation
        w.next.anchor=anchor
        w.next.progress=0
        w.next.mode=anchor.destinationSoftness == 0 ? .refrozen : .supportedExit
        w.preparedRevision=nil;w.preparedOptions=nil
        working=w
    }
    // Commands that preserve arrays but alter owner revision invalidate entry
    // context. They do not manufacture a replacement epoch or rebuild targets.
    mutating func invalidateEntry() throws {
        guard var w=working else {throw DonutZeroExitFailure.binding}
        w.preparedRevision=nil;w.preparedOptions=nil;working=w
    }
    mutating func prepare(revision:UInt64,options:SolverOptions,elapsed:Double) throws {
        guard var w=working,elapsed.isFinite,elapsed>=0 else {throw DonutZeroExitFailure.binding}
        if w.next.mode == .supportedExit {
            guard let anchor=w.next.anchor,anchor.duration.isFinite,anchor.duration>=0 else {throw DonutZeroExitFailure.binding}
            let progress=anchor.duration>0 ? Swift.min(elapsed/anchor.duration,1.0) : 1.0
            guard progress>=w.next.progress else {throw DonutZeroExitFailure.invalidProgress}
            w.next.progress=progress
            // Endpoint numerical path uses ordinary resolver and same proposed
            // filter state. Mode retirement occurs only in accepted commit.
        }
        w.preparedRevision=revision;w.preparedOptions=options;working=w
    }
    mutating func proposeFilterState(_ filter:DonutZeroExitDestinationFilterState) throws {
        guard var w=working,w.preparedRevision != nil else {throw DonutZeroExitFailure.binding}
        w.pendingPressureReference=filter.pressureReference
        w.pendingTerminalArea=filter.authoredTerminalArea
        working=w
    }
    mutating func proposeFilterState(pressureReference:Double?,terminalArea:Double) throws {
        guard var w=working,w.preparedRevision != nil else {throw DonutZeroExitFailure.binding}
        guard terminalArea.isFinite,terminalArea>0 else {throw DonutZeroExitFailure.binding}
        w.pendingPressureReference=pressureReference;w.pendingTerminalArea=terminalArea;working=w
    }
    // A settings batch can inspect a frozen owner without changing softness.
    // Such a frame never activated B2 and must not overwrite ordinary filters.
    mutating func discardIfUnactivated(frame:UInt64) throws -> Bool {
        guard let w=working else {return false}
        guard w.frame==frame else {throw DonutZeroExitFailure.binding}
        guard accepted.mode == .ordinary,w.next.mode == .ordinary else {return false}
        working=nil
        return true
    }
    func prepareCommit(frame:UInt64) throws -> Accepted {
        guard let w=working,w.frame==frame,w.acceptedGeneration==accepted.generation else {throw DonutZeroExitFailure.binding}
        var next=w.next
        next.pressureReference=w.pendingPressureReference
        next.terminalArea=w.pendingTerminalArea
        if next.mode == .supportedExit,next.progress == 1 {next.mode = .ordinary;next.anchor=nil}
        return next
    }
    // Caller computes/validates commit value BEFORE registerCurrentPublications.
    // This assignment happens AFTER successful registration and cannot throw.
    mutating func commit(_ prepared:Accepted) {accepted=prepared;working=nil}
    mutating func discard() {working=nil}
}
struct DonutZeroExitPreparedEntry {
    enum Phase { case gasReadout, solver, constraints }
    let owner:ObjectIdentifier
    let incarnation:UUID
    let reference:String
    let source:String
    let acceptedRoot:ObjectIdentifier
    let acceptedGeneration:UInt64
    let entryRevision:UInt64
    let frame:UInt64
    let anchorGeneration:UInt64
    let materialIdentity:String
    let nozzle:NozzleDescriptor
    let isTied:Bool
    let localMaterialBits:[UInt64]
    let options:SolverOptions
    let env:GasEnvironment
    let dt:Double
    let progress:Double
    let previousTerminalArea:Double?
    let previousTerminalPressureReference:Double?
    var phase:Phase = .gasReadout
    var freeGasReadoutPressure:Double?
#if BALLOON_DONUT_ZERO_EXIT_ENDPOINT_HANDOFF
    var endpointGoalsInstalled=false
    var endpointGoalHandoffPending:Bool {progress==1 && !endpointGoalsInstalled}
#endif
}
// Stored members are injected only into the existing SoftBalloon class, under
// the isolated experiment flag. They are not globals or independently issued
// capabilities. Only its authenticated World wrapper creates an entry.
/*
    private var donutExitLifecycle=DonutZeroExitLifecycle()
    private var donutExitPrepared:DonutZeroExitPreparedEntry?
    private var donutExitBudget:DonutZeroExitWorkBudget?
    private var donutExitWorkingAnchor:DonutZeroExitAnchor? {
        donutExitLifecycle.working?.next.anchor
    }
    var donutZeroExitSupportActive:Bool {
        donutExitLifecycle.working?.next.mode == .supportedExit
            && donutExitPrepared.map {$0.progress<1} == true
    }
*/
struct DonutZeroExitAcceptedFrameCapture {
    let epoch:NC7DonutColdSettlingPermit.Epoch
    let points:[Vector2]
    let masses:[Double]
    let guides:DonutZeroExitAuthoredGuides
}
// Additional owner stored member:
// private var donutExitAcceptedFrameCapture:DonutZeroExitAcceptedFrameCapture?
extension DonutZeroExitPreparedEntry {
    // Pure comparison only. Production obtains epoch from the existing ready
    // root validator BEFORE calling this; true is never an admission permit.
    func matchesBegin(owner actualOwner:ObjectIdentifier,epoch:NC7DonutColdSettlingPermit.Epoch,
        source actualSource:String,dt actualDT:Double,env actualEnvironment:GasEnvironment,
        options actualOptions:SolverOptions,material actualMaterial:String?,
        localBits:[UInt64],nozzle actualNozzle:NozzleDescriptor?,tied:Bool) -> Bool {
        phase == .solver && dt.bitPattern==actualDT.bitPattern && env==actualEnvironment
            && options==actualOptions && owner==actualOwner && incarnation==epoch.incarnation
            && reference==epoch.reference && acceptedRoot==epoch.root
            && acceptedGeneration==epoch.generation && entryRevision==epoch.revision
            && source==actualSource && materialIdentity==actualMaterial
            && nozzle==actualNozzle && isTied==tied && localMaterialBits==localBits
    }
}
#endif
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
// Unintegrated value helper proposal. Authored cap/display labels only;
// no geometry/EOS/owner admission is represented by these values.
struct DonutZeroExitAuthoredGuides: Equatable {
    let body: Double
    let terminal: Double
    init(body:Double,terminal:Double) throws {
        guard body.isFinite,terminal.isFinite else {throw DonutZeroExitFailure.binding}
        self.body=body;self.terminal=terminal
    }
    func continuing(to destination:Self,progress:Double) throws -> Self {
        guard progress.isFinite,progress>=0,progress<=1 else {throw DonutZeroExitFailure.invalidProgress}
        if progress==0 {return self}
        if progress==1 {return destination}
        // Same global transition progress as whole-boundary support G.
        // Does not claim either scalar is the inverse area of G.
        return try Self(body:(1-progress)*body+progress*destination.body,
                        terminal:(1-progress)*terminal+progress*destination.terminal)
    }
}
// Unintegrated value contract. This is ordinary authored filter history,
// never the measured post-rewrite D or supported G throat area.
struct DonutZeroExitDestinationFilterState: Equatable {
    let pressureReference: Double?
    let authoredTerminalArea: Double?
    init(pressureReference:Double?,authoredTerminalArea:Double?) throws {
        guard pressureReference.map({$0.isFinite}) ?? true,
              authoredTerminalArea.map({$0.isFinite && $0>0}) ?? true else {
            throw DonutZeroExitFailure.binding
        }
        self.pressureReference=pressureReference
        self.authoredTerminalArea=authoredTerminalArea
    }
}
// A free resolver returns this alongside its already validated geometry.
// Guides precede rigid placement/knot rewrites; history comes from t.area.
// Physical areas are measured separately by the supported G resolver.
struct DonutZeroExitFreeDestination {
    let points: [Vector2]
    let guides: DonutZeroExitAuthoredGuides
    let filterState: DonutZeroExitDestinationFilterState
}
#endif
#endif
