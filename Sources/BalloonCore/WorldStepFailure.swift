import Foundation

/// Committed per-body progress; this does not imply an accepted World frame.
public struct WorldBodyGeneration {
    public let bodyID: BalloonID
    public let incarnation: UUID
    public let generation: UInt64
}

/// A fail-stopped World has no accepted snapshot for the attempted frame.
/// The last accepted image may be retained by UI alongside an explicit stalled
/// state. diagnosticSnapshot is only for failure capture, never normal output.
public struct WorldStepFailure: Error, CustomStringConvertible {
    public let attemptedFrame: UInt64
    public let requestedDelta: Double
    public let publishedTime: Double
    public let completedGlobalSubsteps: Int
    public let phase: String
    public let bodyID: BalloonID?
    public let bodyIncarnation: UUID?
    public let bodyGeneration: UInt64?
    public let reason: String
    public let before: [WorldBodyGeneration]
    public let after: [WorldBodyGeneration]
    public let diagnosticSnapshot: WorldSnapshot
    /// Captured by the body at its original rejection, never reconstructed by World.
    public let ownerFirstFailureWitness: [String: Any]?

    public func diagnosticData(sourceID: String) throws -> Data {
        func number(_ value: Double) -> Any { value.isFinite ? value as Any : String(describing: value) }
        func records(_ values: [WorldBodyGeneration]) -> [[String: Any]] {
            values.map { ["bodyID": $0.bodyID, "incarnation": $0.incarnation.uuidString,
                          "generation": String($0.generation)] }
        }
        var record: [String: Any] = [
            "schema": "ordinary-owner-failure-v1", "sourceID": sourceID,
            "status": "FAILED_PARTIAL_PROGRESS", "acceptedFrame": false,
            "attemptedFrame": String(attemptedFrame), "requestedDelta": number(requestedDelta),
            "publishedTime": number(publishedTime), "completedGlobalSubsteps": completedGlobalSubsteps,
            "phase": phase, "reason": reason, "before": records(before), "after": records(after),
            "ownerWitnessAvailable": ownerFirstFailureWitness != nil,
            "ownerWitness": ownerFirstFailureWitness.map { $0 as Any } ?? NSNull()
        ]
        if let bodyID { record["bodyID"] = bodyID }
        if let bodyIncarnation { record["bodyIncarnation"] = bodyIncarnation.uuidString }
        if let bodyGeneration { record["bodyGeneration"] = String(bodyGeneration) }
        let limit = 2 * 1024 * 1024
        var data = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        if data.count > limit {
            record["ownerWitness"] = NSNull()
            record["ownerWitnessAvailable"] = false
            record["ownerWitnessOmittedReason"] = "serialized_world_envelope_exceeds_2MiB"
            record["captureComplete"] = false
            data = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
        }
        guard data.count <= limit else {
            throw ContactLifecycleFailure(reason: "world_failure_envelope_exceeds_2MiB")
        }
        return data
    }

    public var description: String {
        "World frame \(attemptedFrame) failed at \(phase), body \(String(describing: bodyID)): \(reason); " +
        "completed global substeps=\(completedGlobalSubsteps), accepted time=\(publishedTime)"
    }
}
