#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import BalloonCore

/// No store access or mutable candidate is retained here. AppDelegate holds its
/// publication lock throughout perform and does not expose the prepared World.
enum SelectedDryAppInstallGate {
    // Deliberately absent from the existing package/build flags. A source-only
    // implementation is not permission to enable the selected App profile.
    #if BALLOONSPACE_SELECTED_DRY_APP_COLD_RESTORE && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && !BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
    static let compiled = true
    #else
    static let compiled = false
    #endif

    static func routesSelected(_ archive: WorldPersistence.SavedWorld?, enabled: Bool = compiled) throws -> Bool {
        guard let archive else { return false }
        let selected = archive.version == SelectedDryAppBridge.version
            || archive.balloons.contains { $0.selectedDryColdPayloadJSON != nil }
        guard selected else { return false }
        try NC7StableValidation.demand(enabled && archive.version == SelectedDryAppBridge.version,
            "Selected v3 App route is disabled or mislabeled")
        try NC7StableValidation.world(archive)
        return true
    }

    struct Context: Equatable {
        var worldIdentity: ObjectIdentifier?
        var epoch: UUID?
        var publication: UInt64
        var generation: Int
        var settings: AppSettings
        var obstacles: ObstacleSnapshot
        var producerJoined: Bool
        var blocked: Bool
    }

    static func validate(expected: Context, current: Context) throws {
        try NC7StableValidation.demand(expected.producerJoined && current.producerJoined
            && !expected.blocked && !current.blocked && expected == current,
            "Selected replacement context changed or producer is not joined")
    }

    /// A throw from prepare, context validation or candidate validation never
    /// invokes install. Retain is a synchronous, nonreentrant checkpoint-memory
    /// operation under the same lock; if it throws, install is not called.
    /// After it succeeds, the nonthrowing callback assigns all correlated App state
    /// while the same caller-owned lock is held. There is no asynchronous gap.
    static func perform<Candidate>(expected: Context, current: () -> Context,
        prepare: () throws -> Candidate, validateCandidate: (Candidate) throws -> Void,
        retain: (Candidate) throws -> Bool = { _ in true }, install: (Candidate) -> Void) throws {
        try validate(expected: expected, current: current())
        let candidate = try prepare()
        try validateCandidate(candidate)
        try validate(expected: expected, current: current())
        try NC7StableValidation.demand(try retain(candidate), "Selected initial publication was not retained")
        install(candidate)
    }
}
#endif
