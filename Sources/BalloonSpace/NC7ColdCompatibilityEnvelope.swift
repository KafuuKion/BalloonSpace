#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation

/// Read-only post-composition check of the existing envelope. This is neither
/// a new wire format nor a certificate permitting a World or store installation.
enum NC7ColdCompatibilityEnvelope {
    enum Failure: Error, Equatable {
        case envelopeFields, schema, identity, identityDigest, kind, payloadDigest
        case holeOwnerRequired, unknownFamily
    }

    /// Trust identity only when obtained from the exact compiled makeContract.
    /// Never derive the expected identity from the document being admitted.
    static func worldPayload(_ bytes: Data, expectedIdentity: CandidateJSON) throws -> CandidateJSON {
        let raw = try CandidateJSONCodec.decode(bytes)
        guard case let .object(fields) = raw,
              Set(fields.keys) == Set(["schema", "kind", "compatibility", "compatibilitySHA256",
                                      "payload", "payloadSHA256"].map(CandidateText.init)) else {
            throw Failure.envelopeFields
        }
        guard raw["schema"] == .text("ordinary1x-stable-envelope/2") else { throw Failure.schema }
        guard raw["compatibility"] == expectedIdentity else { throw Failure.identity }
        guard raw["compatibilitySHA256"] == .text(try CandidateDigest.canonical(expectedIdentity)) else {
            throw Failure.identityDigest
        }
        guard raw["kind"] == .text("world") else { throw Failure.kind }
        guard let payload = raw["payload"],
              raw["payloadSHA256"] == .text(try CandidateDigest.canonical(payload)) else {
            throw Failure.payloadDigest
        }
        return payload
    }

    /// Current ordinary ownership boundary. Even an authenticated legacy hole
    /// resource in the compatibility catalog cannot authorize a selected owner.
    /// A future hole variant needs its owner's strict decoder and reconstruction
    /// interface; shape renaming or conversion to ordinary inventory is refused.
    static func requireOrdinaryFamilies(_ families: [String]) throws {
        for family in families {
            if family == "donut" || family == "treble" { throw Failure.holeOwnerRequired }
            guard NC7OrdinaryGasRouteState.families.contains(family) else { throw Failure.unknownFamily }
        }
    }
}
#endif
