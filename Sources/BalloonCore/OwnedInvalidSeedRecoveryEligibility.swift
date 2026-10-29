#if BALLOON_DONUT_PRODUCT_PREPARATION
/// Invocation-local value checks for the existing physical recovery generator.
/// The caller must authenticate `binding` with the live owner at every use.
/// This object neither classifies geometry nor authorizes publication.
final class OwnedInvalidSeedRecoveryEligibility {
    enum Mode: Equatable { case ordinary, invalidSeed, acceptedMotion, ambiguous }
    enum Failure: String, Error, CustomStringConvertible {
        case unsupportedMode = "unsupported_mode"
        case missingEpochReference = "missing_epoch_reference"
        case epochReferenceMismatch = "epoch_reference_mismatch"
        case topologyMismatch = "topology_mismatch"
        case inputMismatch = "input_mismatch"
        case historyInitializationIncomplete = "history_initialization_incomplete"
        case historyChanged = "history_changed"
        case ownerBindingMismatch = "owner_binding_mismatch"
        case staleContext = "stale_context"
        var description: String { rawValue }
    }
    /// Mutable values make focused negative controls possible without any owner
    /// mutator. The opaque binding can only be minted by the real owner.
    struct State {
        var binding: OwnedRuntimeBody.InvocationBinding
        var invalidSeedMode: Bool
        var acceptedMotionMode: Bool
        var acceptedEpoch: [Vector2]
        var invalidSeedReference: [Vector2]?
        var targetEpochReference: [Vector2]?
        var startPositions: [Vector2]
        var anchor: [Vector2]
        var entry: [Vector2]
        var originalRestorationAnchor: [Vector2]?
        var successors: [Int]
        var ownerSuccessors: [Int]
        var seedCrossed: Set<SoftBalloon.RestorationPairKey>?
        var pairs: [SoftBalloon.RestorationPair]
        var primaryVertices: Set<Int>
    }
    let binding: OwnedRuntimeBody.InvocationBinding
    let initializedPairCount: Int
    private let initialized: State

    static func mode(invalidSeed: Bool, acceptedMotion: Bool) -> Mode {
        if invalidSeed { return acceptedMotion ? .ambiguous : .invalidSeed }
        return acceptedMotion ? .acceptedMotion : .ordinary
    }
    private static func sameBits(_ a: [Vector2], _ b: [Vector2]) -> Bool {
        a.count == b.count && a.indices.allSatisfy {
            a[$0].x.bitPattern == b[$0].x.bitPattern && a[$0].y.bitPattern == b[$0].y.bitPattern
        }
    }
    private static func sameOptionalBits(_ a: [Vector2]?, _ b: [Vector2]?) -> Bool {
        switch (a,b) {
        case (nil,nil): return true
        case (.some(let a),.some(let b)): return sameBits(a,b)
        default: return false
        }
    }
    private static func requireInputs(_ state: State) throws {
        guard mode(invalidSeed:state.invalidSeedMode,acceptedMotion:state.acceptedMotionMode) == .invalidSeed else {
            throw Failure.unsupportedMode
        }
        let n=state.acceptedEpoch.count
        guard n >= 3, state.successors.count == n,
              state.successors == state.ownerSuccessors,
              state.successors.allSatisfy({ state.acceptedEpoch.indices.contains($0) }) else {
            throw Failure.topologyMismatch
        }
        guard let reference=state.invalidSeedReference, let target=state.targetEpochReference else {
            throw Failure.missingEpochReference
        }
        guard state.acceptedEpoch.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              sameBits(reference,state.acceptedEpoch), sameBits(target,state.acceptedEpoch),
              sameBits(state.startPositions,state.acceptedEpoch) else {
            throw Failure.epochReferenceMismatch
        }
        guard state.anchor.count == n, state.entry.count == n,
              state.anchor.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              state.entry.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              state.originalRestorationAnchor.map({ $0.count == n && $0.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) }) ?? true else {
            throw Failure.inputMismatch
        }
    }
    init(state: State, entryCrossed: Set<SoftBalloon.RestorationPairKey>?,
         requiredKeys: [SoftBalloon.RestorationPairKey]?) throws {
        try Self.requireInputs(state)
        guard let seed=state.seedCrossed, !seed.isEmpty,
              let entry=entryCrossed, let required=requiredKeys,
              required.count == state.pairs.count,
              Set(required).count == required.count,
              Set(required) == seed.union(entry) else {
            throw Failure.historyInitializationIncomplete
        }
        for k in required.indices {
            let key=required[k], pair=state.pairs[k]
            guard key.i < key.j, state.successors.indices.contains(key.i),
                  state.successors.indices.contains(key.j),
                  k == 0 || required[k-1].i < key.i || (required[k-1].i == key.i && required[k-1].j < key.j),
                  pair.i == key.i, pair.j == key.j, pair.sign == 1 || pair.sign == -1,
                  (pair.edge == key.i && pair.a == key.j && pair.b == state.successors[key.j]) ||
                    (pair.edge == key.j && pair.a == key.i && pair.b == state.successors[key.i]),
                  Set([key.i,state.successors[key.i],key.j,state.successors[key.j]]).isSubset(of:state.primaryVertices) else {
                throw Failure.historyInitializationIncomplete
            }
        }
        binding=state.binding
        initializedPairCount=required.count
        initialized=state
    }
    func requireCurrent(_ state: State) throws {
        guard state.binding == binding else { throw Failure.ownerBindingMismatch }
        try Self.requireInputs(state)
        guard state.successors == initialized.successors else { throw Failure.topologyMismatch }
        guard Self.sameBits(state.acceptedEpoch,initialized.acceptedEpoch) else {
            throw Failure.epochReferenceMismatch
        }
        guard Self.sameBits(state.anchor,initialized.anchor), Self.sameBits(state.entry,initialized.entry),
              Self.sameOptionalBits(state.originalRestorationAnchor,initialized.originalRestorationAnchor) else {
            throw Failure.inputMismatch
        }
        guard state.seedCrossed == initialized.seedCrossed,
              state.pairs.count >= initializedPairCount,
              initialized.primaryVertices.isSubset(of:state.primaryVertices) else {
            throw Failure.historyChanged
        }
        // Later rows/support may be added by the existing controller; the full
        // original deterministic union and its actual selected signs stay intact.
        for k in 0..<initializedPairCount {
            let a=initialized.pairs[k], b=state.pairs[k]
            guard a.i == b.i, a.j == b.j, a.edge == b.edge, a.a == b.a, a.b == b.b,
                  a.sign.bitPattern == b.sign.bitPattern else { throw Failure.historyChanged }
        }
    }
}
#endif
