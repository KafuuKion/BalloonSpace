#if BALLOON_DONUT_PRODUCT_PREPARATION
/// Bounded immutable initialization values, not a certificate or owner authority.
/// The private dispatch must authenticate the real binding and the SAME ledger.
final class OwnedPreQPCertifiedFractionEligibility {
    typealias State = OwnedInvalidSeedRecoveryEligibility.State
    enum Mode: String { case ordinaryTarget = "ordinary_target", invalidSeed = "invalid_seed" }
    enum Failure: String, Error, CustomStringConvertible {
        case unsupportedMode = "unsupported_mode"
        case input = "input_or_capacity"
        case epoch = "epoch_binding"
        case history = "initialization_history"
        case changed = "initialized_values_changed"
        var description: String { rawValue }
    }
    let mode: Mode
    let binding: OwnedRuntimeBody.InvocationBinding
    let stationaryTarget: Bool
    var exportedHistoricalPairs:[SoftBalloon.RestorationPair] {exportedHistoricalPairs(adding:[])}
    /// Late rows must come from the private controller's bounded real failures.
    /// Ordinary construction rows never become exported historical obligations.
    func exportedHistoricalPairs(adding late:[SoftBalloon.RestorationPair])->[SoftBalloon.RestorationPair] {
        mode == .invalidSeed ? initialized.pairs+late : []
    }
    /// Mode applicability only, never a live owner/budget authorization. The
    /// private caller must first run requireOwnedInitializedTerminalRepair.
    enum NormalAugmentationApplicability: String {
        case notRequested = "not_requested"
        case ordinaryTarget = "ordinary_target_applicable"
        case invalidSeed = "invalid_seed_normal_not_applicable"
        var applicable:Bool {self == .ordinaryTarget}
    }
    static func normalAugmentationApplicability(requested:Bool,preQPEnabled:Bool,projectionEnabled:Bool,
        eligibility:OwnedPreQPCertifiedFractionEligibility?,state:State?) throws -> NormalAugmentationApplicability {
        guard requested else {return .notRequested}
        guard preQPEnabled,let eligibility,let state else {throw Failure.input}
        try eligibility.requireCurrent(state)
        switch eligibility.mode {
        case .ordinaryTarget:
            guard !state.invalidSeedMode,!state.acceptedMotionMode else {throw Failure.unsupportedMode}
            // Keep the old ordinary constructor/guard responsible for its own
            // projection prerequisite, including its unchanged stationary path.
            return .ordinaryTarget
        case .invalidSeed:
            guard projectionEnabled,state.invalidSeedMode,!state.acceptedMotionMode else {throw Failure.unsupportedMode}
            return .invalidSeed
        }
    }
    private let initialized: State
    private let invalidInitialization: OwnedInvalidSeedRecoveryEligibility?

    private static func same(_ a:[Vector2],_ b:[Vector2])->Bool {
        a.count==b.count && a.indices.allSatisfy {
            a[$0].x.bitPattern==b[$0].x.bitPattern && a[$0].y.bitPattern==b[$0].y.bitPattern
        }
    }
    private static func sameOptional(_ a:[Vector2]?,_ b:[Vector2]?)->Bool {
        switch (a,b) {case (nil,nil):return true;case (.some(let a),.some(let b)):return same(a,b);default:return false}
    }
    static func stationaryRequest(epoch:[Vector2],target:[Vector2]) throws -> Bool {
        guard (3...256).contains(epoch.count),target.count==epoch.count,
              epoch.allSatisfy(HoleGeometryKernel.finite),target.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.input}
        // Numeric equality includes signed zero. Exact requested target bits are
        // retained by the caller; a failed moving trial can never enter this mode.
        return target==epoch
    }
    init(state:State,invalidInitialization:OwnedInvalidSeedRecoveryEligibility?) throws {
        let selectedMode:Mode
        switch OwnedInvalidSeedRecoveryEligibility.mode(invalidSeed:state.invalidSeedMode,acceptedMotion:state.acceptedMotionMode) {
        case .ordinary: selectedMode = .ordinaryTarget
        case .invalidSeed: selectedMode = .invalidSeed
        default: throw Failure.unsupportedMode
        }
        let n=state.acceptedEpoch.count
        guard (3...256).contains(n),state.anchor.count==n,state.entry.count==n,
              state.anchor.allSatisfy(HoleGeometryKernel.finite),state.entry.allSatisfy(HoleGeometryKernel.finite),
              state.successors.count==n,state.successors==state.ownerSuccessors,
              state.successors.allSatisfy({state.anchor.indices.contains($0)}),
              state.primaryVertices.count<=256,state.primaryVertices.allSatisfy({state.anchor.indices.contains($0)}),
              state.pairs.count<=128,(state.seedCrossed?.count ?? 129)<=128 else {throw Failure.input}
        guard let epoch=state.targetEpochReference,Self.same(epoch,state.acceptedEpoch),
              Self.same(state.startPositions,epoch),epoch.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.epoch}
        switch selectedMode {
        case .ordinaryTarget:
            guard invalidInitialization==nil,state.invalidSeedReference==nil,state.originalRestorationAnchor==nil,
                  state.seedCrossed?.isEmpty==true,state.pairs.isEmpty else {throw Failure.history}
        case .invalidSeed:
            guard let invalidInitialization else {throw Failure.history}
            try invalidInitialization.requireCurrent(state)
        }
        for p in state.pairs {
            guard [p.i,p.j,p.edge,p.a,p.b].allSatisfy({state.anchor.indices.contains($0)}),p.i<p.j,
                  p.sign==1 || p.sign == -1,
                  (p.edge==p.i && p.a==p.j && p.b==state.successors[p.j]) ||
                    (p.edge==p.j && p.a==p.i && p.b==state.successors[p.i]) else {throw Failure.history}
        }
        stationaryTarget=try Self.stationaryRequest(epoch:epoch,target:state.anchor)
        mode=selectedMode;binding=state.binding;initialized=state;self.invalidInitialization=invalidInitialization
    }
    func requireCurrent(_ state:State) throws {
        guard state.binding==binding,state.invalidSeedMode==initialized.invalidSeedMode,
              state.acceptedMotionMode==initialized.acceptedMotionMode,
              Self.same(state.acceptedEpoch,initialized.acceptedEpoch),Self.same(state.startPositions,initialized.startPositions),
              Self.same(state.anchor,initialized.anchor),Self.same(state.entry,initialized.entry),
              Self.sameOptional(state.invalidSeedReference,initialized.invalidSeedReference),
              Self.sameOptional(state.targetEpochReference,initialized.targetEpochReference),
              Self.sameOptional(state.originalRestorationAnchor,initialized.originalRestorationAnchor),
              state.successors==initialized.successors,state.ownerSuccessors==initialized.ownerSuccessors,
              state.seedCrossed==initialized.seedCrossed,state.primaryVertices==initialized.primaryVertices,
              state.pairs.count==initialized.pairs.count else {throw Failure.changed}
        for i in state.pairs.indices {
            let a=state.pairs[i],b=initialized.pairs[i]
            guard a.i==b.i,a.j==b.j,a.edge==b.edge,a.a==b.a,a.b==b.b,a.sign.bitPattern==b.sign.bitPattern else {throw Failure.changed}
        }
        if let invalidInitialization {try invalidInitialization.requireCurrent(state)}
    }
}
#endif
