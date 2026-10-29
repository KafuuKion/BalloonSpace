#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Serialization of already authenticated immutable publications. This gate
/// does not authenticate a body, mint a publication, or grant World authority.
/// Each World lifetime owns one gate; reset/replacement permanently retires it.
final class NC7DonutPublicationGate: @unchecked Sendable {
    typealias Expected = NC7DonutAuthenticatedChartPublication.Expected
    enum Failure: Error, Equatable {
        case reentry, gpuCompletion, retired, unregistered, mustInvalidate, duplicateOwner
        case invalidBinding, incompleteOwnerSet, stale, stalePolicy, publicationExhausted
    }

    /// A fresh gate-minted frame epoch, distinct from physical owner revision.
    /// No archive/caller initializer; even unchanged chart data gets a new epoch.
    struct WorldPublication: Equatable, Sendable {
        let worldIncarnation: UUID
        let generation: UInt64
        fileprivate init(worldIncarnation: UUID, generation: UInt64) {
            self.worldIncarnation = worldIncarnation; self.generation = generation
        }
    }

    /// Created here, never reconstructed from a saved World or caller UUID.
    let worldIncarnation = UUID()
    private let lock = NSLock()
    private var retired = false
    private var current: [BalloonID: Expected]?
    private var currentPublication: WorldPublication?
    private var publicationGeneration: UInt64 = 0
    private var pendingPublication: WorldPublication?

    private final class HeldOperation {
        var reentryAttempted = false
    }
    // One key across all instances: cross-gate nesting is also prohibited.
    private static let heldKey = "BalloonCore.NC7DonutPublicationGate.held-v1"
    private static let completionKey = "BalloonCore.NC7DonutPublicationGate.gpu-completion-v1"

    /// Future World/main entry points must call this BEFORE acquiring any
    /// producer/main lock. It rejects callbacks made from a final-copy closure.
    /// Arbitrary DispatchQueue.main.sync calls cannot be intercepted here.
    static func requireWorldOrMainEntryAllowed() throws {
        if let held = Thread.current.threadDictionary[heldKey] as? HeldOperation {
            held.reentryAttempted = true
            throw Failure.reentry
        }
        guard Thread.current.threadDictionary[completionKey] == nil else { throw Failure.gpuCompletion }
    }

    /// The future GPU completion entry wraps its resource-release-only work in
    /// this context. It never acquires the gate. All gate/World entry methods
    /// reject before locking if a completion callback attempts to call them.
    static func withGPUCompletionContext(_ completion: () throws -> Void) throws {
        try requireWorldOrMainEntryAllowed()
        Thread.current.threadDictionary[completionKey] = true
        defer { Thread.current.threadDictionary.removeObject(forKey: completionKey) }
        try completion()
    }

    private func serialized(_ action: () throws -> Void) throws {
        try Self.requireWorldOrMainEntryAllowed()
        lock.lock()
        let held = HeldOperation()
        Thread.current.threadDictionary[Self.heldKey] = held
        defer {
            Thread.current.threadDictionary.removeObject(forKey: Self.heldKey)
            lock.unlock()
        }
        try action()
        // Catching a nested-call error inside the callback cannot turn that
        // attempted reentry into an accepted publication.
        guard !held.reentryAttempted else { throw Failure.reentry }
    }

    private static func indexed(_ values: [Expected]) throws -> [BalloonID: Expected] {
        var result = [BalloonID: Expected]()
        var owners = Set<UUID>()
        for value in values {
            let b = value.ownerBinding
            guard b.shape == "donut",
                  b.sourceIdentity == NC7DonutProductPreparationCapabilities.sourceIdentity,
                  !b.committedRoot.isEmpty, !value.physicalReference.isEmpty,
                  !value.transportDigest.isEmpty, value.worldPublication != nil,
                  value.policyToken != nil else { throw Failure.invalidBinding }
            guard result[b.balloonID] == nil, owners.insert(b.incarnation).inserted else {
                throw Failure.duplicateOwner
            }
            result[b.balloonID] = value
        }
        return result
    }

    /// Reserve one epoch while the World producer lock is held, after gate
    /// invalidation and before owner snapshots are attached. It is one-shot;
    /// registration consumes it and invalidation discards any failed attempt.
    func beginWorldPublication() throws -> WorldPublication {
        var result: WorldPublication?
        try serialized {
            guard !retired else { throw Failure.retired }
            guard current == nil, pendingPublication == nil else { throw Failure.mustInvalidate }
            guard publicationGeneration < UInt64.max else { throw Failure.publicationExhausted }
            publicationGeneration += 1
            let epoch = WorldPublication(worldIncarnation: worldIncarnation, generation: publicationGeneration)
            pendingPublication = epoch; result = epoch
        }
        guard let result else { throw Failure.invalidBinding }
        return result
    }

    /// Publisher-only integration seam. Caller holds its World producer lock
    /// and supplies the complete set from actual checked owner publications.
    /// A new registration is allowed only after invalidation, never as an
    /// implicit replacement of potentially in-flight owner expectations.
    func registerCurrentPublications(_ values: [Expected]) throws {
        try serialized {
            guard !retired else { throw Failure.retired }
            guard current == nil else { throw Failure.mustInvalidate }
            guard let pending = pendingPublication else { throw Failure.invalidBinding }
            let indexed = try Self.indexed(values)
            guard values.allSatisfy({ $0.worldPublication == pending }) else { throw Failure.stale }
            if let policy = values.first?.policyToken {
                guard values.allSatisfy({ $0.policyToken == policy }) else { throw Failure.stalePolicy }
                try SoftBalloon.withCurrentDonutPublicationPolicy(policy) { current = indexed }
            } else {
                guard values.isEmpty else { throw Failure.invalidBinding }
                current = indexed
            }
            currentPublication = pending
            pendingPublication = nil
        }
    }

    /// Mandatory renderer gate. The exact current Donut owner set is required;
    /// order is irrelevant, omissions, duplicates and stale fields are errors.
    /// The lock spans validation, final-copy command submission AND synchronous
    /// final-copy completion. Release before submission/completion would reopen
    /// the owner-invalidation race. Completion must run independently, requiring
    /// neither this gate, the global policy lock, nor World/main executors. The closure must never invoke
    /// World/main callbacks, sync-dispatch to them, or enter another gate.
    func withCurrentPublications(expected: [Expected], publish: () throws -> Void) throws {
        try Self.requireWorldOrMainEntryAllowed()
        // The legacy shape may infer a frame only from a nonempty owner set.
        // Empty/last-owner-removal frames must pass the WorldSnapshot token.
        guard let epoch = expected.first?.worldPublication else { throw Failure.invalidBinding }
        try withCurrentPublications(expected: expected, worldPublication: epoch, publish: publish)
    }

    func withCurrentPublications(expected: [Expected], worldPublication: WorldPublication,
        publish: () throws -> Void) throws {
        try serialized {
            guard !retired else { throw Failure.retired }
            guard let current, let currentPublication else { throw Failure.unregistered }
            guard worldPublication == currentPublication else { throw Failure.stale }
            let requested = try Self.indexed(expected)
            guard Set(requested.keys) == Set(current.keys) else { throw Failure.incompleteOwnerSet }
            guard requested == current else { throw Failure.stale }
            if let policy = current.values.first?.policyToken {
                try SoftBalloon.withCurrentDonutPublicationPolicy(policy, publish: publish)
            } else {
                guard current.isEmpty else { throw Failure.invalidBinding }
                try publish()
            }
        }
    }

    /// Called under the World producer lock BEFORE any owner mutation. Holding
    /// the same gate makes mutation wait for an active final copy. Invalidation
    /// survives a thrown mutation; fresh registration is a separate operation.
    /// Mutate directly; do not reenter World/main or another gate from closure.
    func withInvalidatedPublications(mutate: () throws -> Void) throws {
        try serialized {
            guard !retired else { throw Failure.retired }
            current = nil; currentPublication = nil; pendingPublication = nil
            try mutate()
        }
    }

    /// Reset/replacement has no reopening operation. A subsequent World gets a
    /// fresh gate and fresh owner incarnations. Retirement survives errors.
    func retireForResetOrReplacement(reset: () throws -> Void) throws {
        try serialized {
            guard !retired else { throw Failure.retired }
            current = nil; currentPublication = nil; pendingPublication = nil
            retired = true
            try reset()
        }
    }
}
#endif
