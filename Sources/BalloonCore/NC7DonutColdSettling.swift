import Foundation

/// Construction-only one-shot authority. No archive or World can mint it.
final class NC7DonutColdSettlingPermit {
    enum Failure: Error { case binding, reentry, stopped, incomplete, physical, observationHook }
    struct Epoch: Equatable {
        let root: ObjectIdentifier
        let generation: UInt64, revision: UInt64
        let incarnation: UUID
        let reference: String
    }
    private let owner: ObjectIdentifier, incarnation: UUID, reference: String, source: String
    private let thread = Thread.current
    private var armed: Epoch?
    private var consumed = false
    fileprivate init(owner: SoftBalloon, source: String) throws {
        let epoch = try owner.donutColdSettlingEpoch()
        guard source == NC7DonutProductPreparationCapabilities.sourceIdentity else { throw Failure.binding }
        self.owner = ObjectIdentifier(owner); incarnation = epoch.incarnation
        reference = epoch.reference; self.source = source
    }
    func validate(owner: SoftBalloon, epoch: Epoch) throws {
        guard thread === Thread.current, self.owner == ObjectIdentifier(owner),
              incarnation == epoch.incarnation, reference == epoch.reference,
              source == NC7DonutProductPreparationCapabilities.sourceIdentity else { throw Failure.binding }
    }
    fileprivate func arm(owner: SoftBalloon, epoch: Epoch, dt: Double) throws {
        try validate(owner: owner, epoch: epoch)
        guard armed == nil else { throw Failure.reentry }
        guard dt.isFinite, dt.bitPattern == PhysicsWorld.substepDuration.bitPattern else { throw Failure.binding }
        armed = epoch; consumed = false
    }
    func consume(owner: SoftBalloon, epoch: Epoch, dt: Double) throws {
        try validate(owner: owner, epoch: epoch)
        guard armed == epoch, !consumed, dt.bitPattern == PhysicsWorld.substepDuration.bitPattern else { throw Failure.binding }
        consumed = true
    }
    fileprivate func close() { armed = nil; consumed = false }
}

/// Owns all tentative state until four existing quiet cold-settling steps succeed.
/// Refused preflight cannot mutate stock/epoch; solver failure permanently closes
/// the session and never returns its possibly changed unpublished pair.
