import Foundation

// Distinct process-local identities; ordinary wrapping generation is never authority.
struct PressureRouterGestureID: Equatable {
    private let value = UUID()
}
struct PressureRouterHold<Target: Equatable>: Equatable {
    let identity: PressureRouterGestureID
    let target: Target
    let generation: UInt64 // diagnostic view of the existing router generation
    let usesSurfaceForce: Bool

    init(identity: PressureRouterGestureID, target: Target, generation: UInt64, usesSurfaceForce: Bool = false) {
        self.identity = identity
        self.target = target
        self.generation = generation
        self.usesSurfaceForce = usesSurfaceForce
    }
}
struct PressureRouterDispatchID: Equatable {
    private let value: UUID
    fileprivate init() { value = UUID() }
}
enum PressureRouterObservation<Target: Equatable> {
    case began(identity: PressureRouterGestureID, replacing: PressureRouterGestureID?,
               dispatch: PressureRouterDispatchID?, generation: UInt64, target: Target?)
    case ended(PressureRouterGestureID)
}

// MainActor serializes execution; explicit dispatch/gesture provenance handles reentrancy.
@MainActor
final class PressureRouterObservationGate<Target: Equatable> {
    typealias Coordinator = PressureGestureCoordinator<Target>
    typealias Attachment = Coordinator.Attachment
    typealias Lease = Coordinator.Lease
    struct Accepted {
        let generation: UInt64
        let target: Target
        let identity: PressureRouterGestureID
        fileprivate let attachment: Attachment
    }
    private final class Pending {
        let attachment: Attachment
        let dispatch = PressureRouterDispatchID()
        var accepted: Accepted?
        init(_ attachment: Attachment) { self.attachment = attachment }
    }
    private struct Bound {
        let accepted: Accepted
        let lease: Lease
    }
    private var pending: Pending?
    // Persistent across temporary windows and sink delivery. Every dispatch, including
    // interception/rejection without a router identity change, supersedes its predecessor.
    private var latestDispatch: PressureRouterDispatchID?
    private var bound: Bound?
    private var depth = 0
    private var retiring: [Lease] = []
    // Always a captured lease, never clearGesture(on: currentAttachment).
    var ended: (Lease) -> Void = { _ in }

    func identity(for lease: Lease) -> PressureRouterGestureID? {
        bound?.lease == lease ? bound?.accepted.identity : nil
    }
    func bind(_ accepted: Accepted, to lease: Lease) {
        precondition(lease.target == accepted.target)
        bound = Bound(accepted: accepted, lease: lease)
    }
    // Called only after the host rechecks the live router snapshot and admits
    // a fresh pressure event. Reuse the existing bound slot, not another receipt.
    func bindCurrent(_ hold: PressureRouterHold<Target>, on attachment: Attachment, to lease: Lease) {
        bind(Accepted(generation:hold.generation,target:hold.target,
            identity:hold.identity,attachment:attachment),to:lease)
    }
    private func retire(identity: PressureRouterGestureID, on attachment: Attachment) {
        guard let current = bound, current.accepted.identity == identity,
              current.accepted.attachment == attachment else { return }
        // Clear ownership BEFORE calling the sink; nested work may establish a new bound.
        bound = nil
        retiring.append(current.lease)
        flushIfSettled()
    }
    private func flushIfSettled() {
        guard depth == 0 else { return }
        let ready = retiring
        retiring.removeAll()
        for lease in ready { ended(lease) }
    }
    func observe(_ event: PressureRouterObservation<Target>, on attachment: Attachment) {
        switch event {
        case let .ended(identity):
            if pending?.attachment == attachment, pending?.accepted?.identity == identity {
                pending?.accepted = nil
            }
            retire(identity: identity, on: attachment)
        case let .began(identity, previous, dispatch, generation, target):
            if let previous { retire(identity: previous, on: attachment) }
            guard let pending, pending.attachment == attachment,
                  dispatch == pending.dispatch else { return }
            pending.accepted = target.map {
                Accepted(generation: generation, target: $0, identity: identity, attachment: attachment)
            }
        }
    }
    // Wrap EVERY ordinary mouseDown source, including right/rejected input, once.
    // The token must be passed as a value argument to that exact router invocation.
    // currentGesture reads the router's final opaque identity, not its generation.
    func dispatch(on attachment: Attachment, currentGesture: () -> PressureRouterGestureID?,
                  ordinary: (PressureRouterDispatchID) -> Void) -> Accepted? {
        let transaction = Pending(attachment)
        pending = transaction
        latestDispatch = transaction.dispatch
        depth += 1
        // A new press retires only the previously captured pressure lease.
        if let old = bound, old.accepted.attachment == attachment {
            retire(identity: old.accepted.identity, on: attachment)
        }
        ordinary(transaction.dispatch) // exactly once; no extra ordinary calls from pressure
        depth -= 1
        let stillOwnsWindow = pending === transaction
        if stillOwnsWindow { pending = nil }
        // Defer sink callbacks until ordinary routing completes; callback reentrancy can
        // replace the router state, so inspect current identity AFTER flushing.
        flushIfSettled()
        guard latestDispatch == transaction.dispatch, stillOwnsWindow,
              let accepted = transaction.accepted,
              currentGesture() == accepted.identity else { return nil }
        return accepted
    }
}
