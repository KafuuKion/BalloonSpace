import Foundation

/// Runtime-only authority. No archive, command, or owner-provenance token contains it.
public struct OrdinaryFluidStartupCapability: Sendable {
    let world: UUID
    let nonce: UUID
    init(world: UUID) { self.world = world; self.nonce = UUID() }
}

public enum OrdinaryFluidStartupControl: Sendable {
    case begin(capability: OrdinaryFluidStartupCapability, batch: Ordinary1xBirthBatch, expectedConnectionCount: Int)
    case connections(capability: OrdinaryFluidStartupCapability, revision: UInt64)
    case complete(capability: OrdinaryFluidStartupCapability, birthRevision: UInt64,
                  orderedBirthIDs: [BalloonID], connectionRevision: UInt64?)
}

public enum OrdinaryFluidStartupState: String, Equatable, Sendable {
    case notSelected, setup, restoring, awaitingConnections, awaitingCompletion, completed, failed
}

/// A pre-command refusal leaves the World untouched and does not poison its frame ledger.
public struct OrdinaryFluidStartupFailure: Error, Equatable, Sendable {
    public let reason: String
    public init(reason: String) { self.reason = reason }
}

public struct OrdinaryFluidCaptureFailure: Equatable, Sendable {
    public let bodyID: BalloonID
    public let reason: String
    public init(bodyID: BalloonID, reason: String) { self.bodyID = bodyID; self.reason = reason }
}
