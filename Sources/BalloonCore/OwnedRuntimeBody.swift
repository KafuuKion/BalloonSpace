#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// An isolated production owner, not an adapter that disables reference checks.
/// Integration must never use its provisional arrays as published body state.
final class OwnedRuntimeBody {
    enum Failure: Error { case invalidInput, staleOwner, invalidPhase, overflow, poisoned, unsupportedMaterialReplacement }
    struct Material {
        let identity: String
        let physicalReference: String
        let restEdgeLengths: [Double]
        let latexMassPerVertex: [Double]
        let lambdaMax: Double
    }
    struct State {
        let positions: [Vector2]
        let velocities: [Vector2]
        let previousPositions: [Vector2]
        let masses: [Double]
    }
    /// Immutable, internal candidate. It carries actual state, not a certificate
    /// for a caller-owned mutable array. Only this owner can create or consume it.
    final class Proposal {
        fileprivate let owner: ObjectIdentifier
        fileprivate let scope: UInt64
        fileprivate let revision: UInt64
        fileprivate let materialRevision: UInt64
        fileprivate let state: State
        fileprivate let motion: OwnedRuntimeGeometry.Motion
        fileprivate init(owner: ObjectIdentifier,scope: UInt64,revision: UInt64,
                         materialRevision: UInt64,state: State,motion: OwnedRuntimeGeometry.Motion) {
            self.owner=owner;self.scope=scope;self.revision=revision
            self.materialRevision=materialRevision;self.state=state;self.motion=motion
        }
    }
    /// Invocation binding only, never a physical-motion certificate. No public
    /// initializer or public proof graph. Revision at use is checked separately.
    struct StepIdentity: Equatable {
        fileprivate let owner: ObjectIdentifier
        fileprivate let incarnation: UUID
        fileprivate let frame: UInt64
        fileprivate let scope: UInt64
        fileprivate let acceptedRevision: UInt64
        fileprivate let materialRevision: UInt64
        fileprivate let materialIdentity: String
        fileprivate let physicalReference: String
    }
    let incarnation = UUID()
    let geometry: OwnedRuntimeGeometry
    let material: Material
    let materialRevision: UInt64 = 0
    private(set) var revision: UInt64 = 0
    private(set) var accepted: State
    private(set) var failure: String?
    private(set) var firstFailureCallStack: [String]?
    private var episodes: [OwnedRuntimeGeometry.Pair:CoveragePairState]
    private var frame: UInt64?
    /// Detached diagnostic identity only; cannot authorize access or publication.
    var terminalObservationIdentity: [String:String] {
        ["incarnation":incarnation.uuidString,"frame":frame.map(String.init) ?? "none",
         "substepScope":String(scope),"revision":String(revision),
         "materialRevision":String(materialRevision),"materialIdentity":material.identity]
    }
    private var scope: UInt64 = 0
    private var acceptedRevision: UInt64 = 0
    private var emptyFilterConsumedScope: UInt64?
    private var provisional: State?
    private var checking = false
    private var validated: Proposal?
    private var thread: Thread?
    private let executorIsCurrent: () -> Bool

    init(geometry: OwnedRuntimeGeometry,material: Material,state: State,
         executorIsCurrent: @escaping () -> Bool,
         validateConstitutive: (State,Material) throws -> Void) throws {
        try Self.validateState(state,count:geometry.successors.count)
        try Self.validateMaterial(material,count:geometry.successors.count)
        try validateConstitutive(state,material)
        let motion = try geometry.validateMotion(from:state.positions,to:state.positions,episodes:nil)
        self.geometry=geometry;self.material=material;accepted=state;episodes=motion.episodes
        self.executorIsCurrent=executorIsCurrent
    }
    private static func validateState(_ state: State,count: Int) throws {
        guard state.positions.count==count,state.velocities.count==count,
              state.previousPositions.count==count,state.masses.count==count,
              [state.positions,state.velocities,state.previousPositions].allSatisfy({$0.allSatisfy(HoleGeometryKernel.finite)}),
              state.masses.allSatisfy({$0.isFinite && $0>0}) else {throw Failure.invalidInput}
    }
    private static func validateMaterial(_ material: Material,count: Int) throws {
        guard !material.identity.isEmpty,!material.physicalReference.isEmpty,
              material.restEdgeLengths.count==count,material.latexMassPerVertex.count==count,
              material.restEdgeLengths.allSatisfy({$0.isFinite && $0>0}),
              material.latexMassPerVertex.allSatisfy({$0.isFinite && $0>0}),
              material.lambdaMax.isFinite,material.lambdaMax>0 else {throw Failure.invalidInput}
    }
    private func requireOwner() throws {
        guard failure==nil else {throw Failure.poisoned}
        guard executorIsCurrent(),thread == nil || thread === Thread.current else {
            poison("foreign_world_executor");throw Failure.staleOwner
        }
        guard !checking else {poison("reentrant_owned_mutation");throw Failure.invalidPhase}
    }
    private func nextRevision() throws {
        guard revision<UInt64.max else {throw Failure.overflow};revision+=1
    }
    func beginFrame(_ number: UInt64) throws {
        try requireOwner()
        guard frame==nil,provisional==nil else {throw Failure.invalidPhase}
        frame=number;thread=Thread.current
    }
    /// Indexed body operations share the existing serial frame scope. This is
    /// a phase/reentry check, not repeated structural authentication.
    func requireActiveAccess() throws {
        try requireOwner()
        guard frame != nil else {throw Failure.invalidPhase}
    }
    /// Interaction query only. Never queries provisional solver coordinates or
    /// turns a numerical scalar construction into an occupied fluid domain.
    func acceptedPhysicalContains(_ point: Vector2) throws -> Bool {
        try requireActiveAccess()
        return try geometry.physical.containsInterior(point,in:accepted.positions)
    }
    /// Gas/metadata/force input changes invalidate any candidate before writes.
    func beginExternalMutation() throws {
        try requireActiveAccess()
        try nextRevision();validated=nil
    }
    /// Invocation-local authority minted from actual owner state, never diagnostics.
    /// Immutable geometry/material references are bound by this owner's identity.
    struct InvocationBinding: Equatable {
        fileprivate let owner: ObjectIdentifier
        fileprivate let incarnation: UUID
        fileprivate let frame: UInt64
        fileprivate let scope: UInt64
        fileprivate let revision: UInt64
        fileprivate let materialIdentity: String
        fileprivate let materialRevision: UInt64
    }
    func captureInvocationBinding() throws -> InvocationBinding {
        try requireActiveAccess()
        guard let frame else { throw Failure.invalidPhase }
        return InvocationBinding(owner: ObjectIdentifier(self), incarnation: incarnation,
            frame: frame, scope: scope, revision: revision,
            materialIdentity: material.identity, materialRevision: materialRevision)
    }
    func requireInvocationBinding(_ expected: InvocationBinding) throws {
        guard try captureInvocationBinding() == expected else { throw Failure.staleOwner }
    }
    /// Refresh a same-step revision only when the actual owner, frame, scope,
    /// material identity and immutable accepted physical epoch are unchanged.
    private(set) var lastSameStepEpochDiagnostic:[String:Any]?
    func requireSameStepEpoch(_ expected:InvocationBinding,acceptedPositions:[Vector2]) throws {
        let current:InvocationBinding
        do { current=try captureInvocationBinding() }
        catch {
            lastSameStepEpochDiagnostic=[
                "captureError":String(describing:error),
                "executorCurrent":executorIsCurrent(),
                "threadMatches":thread == nil || thread === Thread.current,
                "frame":frame.map(String.init) ?? "none",
                "scope":String(scope),"revision":String(revision),
                "materialIdentity":material.identity,
                "materialRevision":String(materialRevision),
                "acceptedCount":accepted.positions.count,
                "expectedAcceptedCount":acceptedPositions.count,
                "acceptedPoseMatches":accepted.positions==acceptedPositions,
                "provisionalPresent":provisional != nil]
            throw error
        }
        let acceptedEqual=accepted.positions==acceptedPositions
        let sameOwner=current.owner==expected.owner
        let sameIncarnation=current.incarnation==expected.incarnation
        let sameFrame=current.frame==expected.frame
        let sameScope=current.scope==expected.scope
        let sameMaterial=current.materialIdentity==expected.materialIdentity
        let sameMaterialRevision=current.materialRevision==expected.materialRevision
        let hasProvisional=provisional != nil
        let admitted=sameOwner && sameIncarnation && sameFrame && sameScope && sameMaterial
            && sameMaterialRevision && acceptedEqual && hasProvisional
        if !admitted {
            let firstPoseMismatch:Int? = accepted.positions.count==acceptedPositions.count
                ? accepted.positions.indices.first(where: {i in
                    accepted.positions[i].x.bitPattern != acceptedPositions[i].x.bitPattern
                        || accepted.positions[i].y.bitPattern != acceptedPositions[i].y.bitPattern
                }) : nil
            lastSameStepEpochDiagnostic=[
                "ownerMatches":sameOwner,
                "incarnationMatches":sameIncarnation,
                "expectedIncarnation":expected.incarnation.uuidString,
                "currentIncarnation":current.incarnation.uuidString,
                "frameMatches":sameFrame,"expectedFrame":String(expected.frame),"currentFrame":String(current.frame),
                "scopeMatches":sameScope,"expectedScope":String(expected.scope),"currentScope":String(current.scope),
                "revisionMatchesInformationalOnly":current.revision==expected.revision,
                "expectedRevision":String(expected.revision),"currentRevision":String(current.revision),
                "materialIdentityMatches":sameMaterial,
                "expectedMaterialIdentity":expected.materialIdentity,"currentMaterialIdentity":current.materialIdentity,
                "materialRevisionMatches":sameMaterialRevision,
                "expectedMaterialRevision":String(expected.materialRevision),
                "currentMaterialRevision":String(current.materialRevision),
                "acceptedPoseMatches":acceptedEqual,
                "acceptedCount":accepted.positions.count,"expectedAcceptedCount":acceptedPositions.count,
                "firstAcceptedPoseBitMismatch":firstPoseMismatch.map(String.init) ?? "none",
                "provisionalPresent":hasProvisional,
                "executorCurrent":true,"threadMatches":true]
            throw Failure.staleOwner
        }
        lastSameStepEpochDiagnostic=nil
    }
    /// Read-only field snapshot for an existing terminal refusal. This does not
    /// authorize or mutate anything; requireSameStepEpoch remains the admission gate.
    func sameStepEpochReadout(_ expected:InvocationBinding,acceptedPositions:[Vector2])->[String:Any] {
        do {
            let current=try captureInvocationBinding()
            let acceptedEqual=accepted.positions.count==acceptedPositions.count && accepted.positions.indices.allSatisfy {
                accepted.positions[$0].x.bitPattern==acceptedPositions[$0].x.bitPattern &&
                accepted.positions[$0].y.bitPattern==acceptedPositions[$0].y.bitPattern
            }
            return ["ownerMatches":current.owner==expected.owner,
                "ownerFailure":failure as Any? ?? NSNull(),"ownerFailureCallStack":firstFailureCallStack as Any? ?? NSNull(),
                "incarnationMatches":current.incarnation==expected.incarnation,
                "expectedIncarnation":expected.incarnation.uuidString,"currentIncarnation":current.incarnation.uuidString,
                "frameMatches":current.frame==expected.frame,"expectedFrame":String(expected.frame),"currentFrame":String(current.frame),
                "scopeMatches":current.scope==expected.scope,"expectedScope":String(expected.scope),"currentScope":String(current.scope),
                "revisionMatchesInformationalOnly":current.revision==expected.revision,
                "expectedRevision":String(expected.revision),"currentRevision":String(current.revision),
                "materialIdentityMatches":current.materialIdentity==expected.materialIdentity,
                "expectedMaterialIdentity":expected.materialIdentity,"currentMaterialIdentity":current.materialIdentity,
                "materialRevisionMatches":current.materialRevision==expected.materialRevision,
                "expectedMaterialRevision":String(expected.materialRevision),"currentMaterialRevision":String(current.materialRevision),
                "acceptedPoseMatches":acceptedEqual,"acceptedCount":accepted.positions.count,
                "expectedAcceptedCount":acceptedPositions.count,
                "provisionalPresent":provisional != nil,"executorCurrent":true,"threadMatches":true]
        } catch {
            return ["captureError":String(describing:error),"executorCurrent":executorIsCurrent(),
                "ownerFailure":failure as Any? ?? NSNull(),"ownerFailureCallStack":firstFailureCallStack as Any? ?? NSNull(),
                "threadMatches":thread == nil || thread === Thread.current,"frame":frame.map(String.init) ?? "none",
                "scope":String(scope),"revision":String(revision),"materialIdentity":material.identity,
                "materialRevision":String(materialRevision),"acceptedCount":accepted.positions.count,
                "expectedAcceptedCount":acceptedPositions.count,"provisionalPresent":provisional != nil]
        }
    }
#if BALLOON_OWNED_MATERIAL_GRID_FAILURE_OBSERVER
    /// Diagnostic identity only. Existing publicationState has already performed
    /// executor authorization. These reads never call executorIsCurrent, poison,
    /// mutate, or confer permission to access or publish a physical state.
    struct MaterialGridDiagnosticBinding: Equatable {
        fileprivate let invocation: InvocationBinding
        fileprivate let acceptedRevision: UInt64
        fileprivate let physicalReference: String
        fileprivate let thread: ObjectIdentifier
        var acceptedStateRevision: UInt64 { acceptedRevision }
    }
    func materialGridDiagnosticBinding(afterPublicationFrame number: UInt64) -> MaterialGridDiagnosticBinding? {
        guard failure == nil, !checking, provisional == nil, validated == nil,
              let frame, frame == number, let thread, thread === Thread.current else { return nil }
        let invocation = InvocationBinding(owner: ObjectIdentifier(self), incarnation: incarnation,
            frame: frame, scope: scope, revision: revision,
            materialIdentity: material.identity, materialRevision: materialRevision)
        return MaterialGridDiagnosticBinding(invocation: invocation, acceptedRevision: acceptedRevision,
            physicalReference: material.physicalReference, thread: ObjectIdentifier(thread))
    }
    func materialGridDiagnosticMatches(_ expected: MaterialGridDiagnosticBinding,
        publicationFrame: UInt64, publishedPositions: [Vector2]) -> Bool {
        guard materialGridDiagnosticBinding(afterPublicationFrame: publicationFrame) == expected,
              (1...4096).contains(accepted.positions.count),
              publishedPositions.count == accepted.positions.count else { return false }
        // Revision binds the immutable accepted state; exact bit equality also
        // binds the actual publicationState value passed to this drawable call.
        return accepted.positions.indices.allSatisfy {
            accepted.positions[$0].x.bitPattern == publishedPositions[$0].x.bitPattern &&
            accepted.positions[$0].y.bitPattern == publishedPositions[$0].y.bitPattern
        }
    }
#endif
    func requireRevision(_ expected: UInt64) throws {
        try requireActiveAccess()
        guard revision==expected else {throw Failure.staleOwner}
    }
    func observe<T>(_ action: () -> T) throws -> T {
        try requireActiveAccess()
        checking=true;defer{checking=false}
        let result=action()
        guard failure==nil else {throw Failure.poisoned}
        return result
    }
    /// Numerical scratch may ask about many endpoints; none is committed here.
    /// All physical chords begin at the actual accepted epoch, never transported
    /// velocity history or a convenient scratch seed.
    func validatePhysicalCandidate(from: [Vector2], to: [Vector2]) throws -> OwnedRuntimeGeometry.Motion {
        try requireActiveAccess()
        guard from==accepted.positions else {throw Failure.staleOwner}
        return try geometry.validateMotion(from:accepted.positions,to:to,episodes:episodes)
    }
    func beginStep() throws {
        try requireOwner()
        guard frame != nil,provisional==nil,scope<UInt64.max else {throw Failure.invalidPhase}
        scope+=1;provisional=accepted;validated=nil
    }
    func activeStepIdentity() throws -> StepIdentity {
        try requireActiveAccess()
        guard let frame, provisional != nil else { throw Failure.invalidPhase }
        return StepIdentity(owner:ObjectIdentifier(self),incarnation:incarnation,frame:frame,
            scope:scope,acceptedRevision:acceptedRevision,materialRevision:materialRevision,
            materialIdentity:material.identity,physicalReference:material.physicalReference)
    }
    /// Called immediately at filter use. Normal internal mechanics writes may
    /// have advanced revision since entry; the accepted epoch and step may not.
    /// Observe rejects reentry and mutation; honest scene ineligibility is false.
    func emptyFilterApplicable(_ identity: StepIdentity, terminal: [Vector2],
        revalidate: ([Vector2],[Vector2]) -> Bool) throws -> Bool {
        guard try activeStepIdentity()==identity else { throw Failure.staleOwner }
        guard emptyFilterConsumedScope != scope else {throw Failure.invalidPhase}
        guard terminal.count == accepted.positions.count,
              terminal.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.invalidInput}
        emptyFilterConsumedScope=scope
        let before=revision
        let allowed=try observe { revalidate(accepted.positions,terminal) }
        try requireRevision(before)
        guard try activeStepIdentity()==identity else { throw Failure.staleOwner }
        return allowed
    }
    /// Mechanics owns no alias to accepted storage; each replacement invalidates
    /// same-proposal validation even when the caller reuses its array allocation.
    func replaceProvisional(_ state: State) throws {
        try requireOwner()
        guard provisional != nil else {throw Failure.invalidPhase}
        try Self.validateState(state,count:geometry.successors.count)
        try nextRevision();provisional=state;validated=nil
    }
    func validateProvisional(currentStepEndpoint: [Vector2]? = nil, validateConstitutive: (State,Material) throws -> Void,
                             validateTerminal: (State) throws -> Void) throws -> Proposal {
        try requireOwner()
        guard let state=provisional else {throw Failure.invalidPhase}
        // Recheck callbacks on each explicit validation request; only commit reuses
        // the exact immutable result. Different gate closures cannot inherit it.
        checking=true;defer{checking=false}
        try validateConstitutive(state,material)
        let motion:OwnedRuntimeGeometry.Motion
        if let endpoint = currentStepEndpoint {
            // The current-step route already checked this exact physical endpoint.
            // Bind the actual immutable coordinates after velocity reconstruction;
            // do not rebuild the retired continuous sweep proof for the same move.
            guard endpoint == state.positions else { throw Failure.staleOwner }
            motion=OwnedRuntimeGeometry.Motion(episodes:episodes)
        } else if state.positions == accepted.positions {
            // Metadata/velocity publication cannot change physical geometry.
            motion=OwnedRuntimeGeometry.Motion(episodes:episodes)
        } else {
            do {
                motion=try geometry.validateMotion(from:accepted.positions,to:state.positions,episodes:episodes)
            } catch let failure as OwnedRuntimeGeometry.Failure {
                let smallStep=zip(state.positions,accepted.positions).map{($0-$1).length}.max() ?? .infinity
                guard case .motion = failure, smallStep.isFinite, smallStep<=0.02 else { throw failure }
                // If the continuous sweep is indeterminate for a genuinely small
                // publication step, retain endpoint geometry/crossing and constitutive
                // checks rather than blocking the entire World step.
                try geometry.validateEndpoint(state.positions)
                guard try geometry.endpointCrossings(state.positions).isEmpty else { throw failure }
                motion=OwnedRuntimeGeometry.Motion(episodes:episodes ?? [:])
            }
        }
        try validateTerminal(state)
        guard failure==nil else {throw Failure.poisoned}
        let result=Proposal(owner:ObjectIdentifier(self),scope:scope,revision:revision,
                            materialRevision:materialRevision,state:state,motion:motion)
        validated=result;return result
    }
    func commit(_ proposal: Proposal) throws {
        try requireOwner()
        guard proposal.owner==ObjectIdentifier(self),proposal === validated,
              proposal.scope==scope,proposal.revision==revision,
              proposal.materialRevision==materialRevision,provisional != nil else {throw Failure.staleOwner}
        try nextRevision()
        accepted=proposal.state;episodes=proposal.motion.episodes;acceptedRevision=revision
        provisional=nil;validated=nil
    }
    /// Cold state installs numerical values into this newly constructed owner.
    /// No prior runtime identity, history certificate or motion is restored.
    func restoreCheckpointState(_ state: State) throws {
        try requireActiveAccess()
        guard provisional == nil else { throw Failure.invalidPhase }
        try Self.validateState(state,count:geometry.successors.count)
        try geometry.validateEndpoint(state.positions)
        guard try geometry.endpointCrossings(state.positions).isEmpty else { throw Failure.invalidInput }
        try nextRevision()
        accepted=state;acceptedRevision=revision;episodes=[:];validated=nil
    }
    /// Called after all end-frame transforms/commands, before any drawable build.
    /// The World must publish only when every body succeeds; peers may already
    /// have committed, so failure poisons that World until an explicit rebuild.
    func publicationState(_ number: UInt64) throws -> State {
        try requireOwner()
        guard frame==number,provisional==nil else {throw Failure.invalidPhase}
        return accepted
    }
    /// Retire only after the World has built and checked every immutable output.
    func finishFrame(_ number: UInt64) throws {
        try requireOwner()
        guard frame==number,provisional==nil else {throw Failure.invalidPhase}
        frame=nil;thread=nil
    }
    /// Construction material is frozen for this bounded slice. A real material
    /// command is rejected before state changes; rebuild support is not claimed.
    func replaceMaterial(_ replacement: Material) throws {
        try requireOwner()
        throw Failure.unsupportedMaterialReplacement
    }
    func poison(_ reason: String) {
        if failure==nil {failure=reason;firstFailureCallStack=Array(Thread.callStackSymbols.prefix(12))}
        provisional=nil;validated=nil
    }
    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_revision=revision;let tx_accepted=accepted;let tx_failure=failure;let tx_firstFailureCallStack=firstFailureCallStack;let tx_episodes=episodes;let tx_frame=frame
        let tx_scope=scope;let tx_acceptedRevision=acceptedRevision;let tx_emptyFilterConsumedScope=emptyFilterConsumedScope;let tx_provisional=provisional;let tx_checking=checking;let tx_validated=validated
        let tx_thread=thread;let tx_lastSameStepEpochDiagnostic=lastSameStepEpochDiagnostic
        func transactionalRestore() {
            revision=tx_revision;accepted=tx_accepted;failure=tx_failure;firstFailureCallStack=tx_firstFailureCallStack;episodes=tx_episodes;frame=tx_frame
            scope=tx_scope;acceptedRevision=tx_acceptedRevision;emptyFilterConsumedScope=tx_emptyFilterConsumedScope;provisional=tx_provisional;checking=tx_checking;validated=tx_validated
            thread=tx_thread;lastSameStepEpochDiagnostic=tx_lastSameStepEpochDiagnostic
        }
        return transactionalRestore
    }
    // END transactional capture
}
#endif
