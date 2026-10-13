import Foundation

/// One App submission, completed by a Core receipt rather than a balloon count.
public struct Ordinary1xBirthBatch: Codable, Equatable, Sendable {
    public enum Purpose: String, Codable, Sendable { case birth, reset, archive }
    public var revision: UInt64
    public var purpose: Purpose
    public var requestedCount: Int
    public var replaceAll: Bool
    public init(revision: UInt64, purpose: Purpose, requestedCount: Int, replaceAll: Bool) {
        self.revision = revision; self.purpose = purpose
        self.requestedCount = requestedCount; self.replaceAll = replaceAll
    }
}
public struct Ordinary1xBirthResult: Codable, Equatable, Sendable {
    public var ordinal: Int
    public var id: BalloonID
    public init(ordinal: Int, id: BalloonID) { self.ordinal = ordinal; self.id = id }
}
public struct Ordinary1xBirthProgress: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable {
        case acceptedWaitingForRetirement, spawning, succeeded, rejectedCapacity, rejectedBusy, rejectedInvalidRequest, failedBirth
        public var terminal: Bool {
            switch self {
            case .succeeded, .rejectedCapacity, .rejectedBusy, .rejectedInvalidRequest, .failedBirth: return true
            default: return false
            }
        }
    }
    public var batch: Ordinary1xBirthBatch
    public var phase: Phase
    public var retiredIDs: [BalloonID]
    public var results: [Ordinary1xBirthResult]
    public var appliedPublication: UInt64
    public var completedPublication: UInt64?
    public init(batch: Ordinary1xBirthBatch, phase: Phase, retiredIDs: [BalloonID] = [], results: [Ordinary1xBirthResult] = [], appliedPublication: UInt64 = 0, completedPublication: UInt64? = nil) {
        self.batch = batch; self.phase = phase; self.retiredIDs = retiredIDs; self.results = results
        self.appliedPublication = appliedPublication; self.completedPublication = completedPublication
    }
}

/// Actual outcomes from one fenced archive connection replay. A nil result is a failed request.
public struct Ordinary1xConnectionResult: Equatable, Sendable {
    public var ordinal: Int
    public var connectionID: Int?
    public var sharedMembers: [BalloonID]?
    public init(ordinal: Int, connectionID: Int? = nil, sharedMembers: [BalloonID]? = nil) {
        self.ordinal = ordinal; self.connectionID = connectionID; self.sharedMembers = sharedMembers
    }
}
public struct Ordinary1xConnectionReceipt: Equatable, Sendable {
    public var revision: UInt64
    public var requestedCount: Int
    public var completedPublication: UInt64
    public var results: [Ordinary1xConnectionResult]
    public init(revision: UInt64, requestedCount: Int, completedPublication: UInt64 = 0, results: [Ordinary1xConnectionResult] = []) {
        self.revision = revision; self.requestedCount = requestedCount
        self.completedPublication = completedPublication; self.results = results
    }
}
