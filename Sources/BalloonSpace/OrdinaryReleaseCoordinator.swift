#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation

/// The caller owns the App lock and joins its producer before entering this
/// synchronous transaction. Only the durable commit branch can destroy live state.
enum OrdinaryReleaseCoordinator {
    struct Publication {
        let epoch: UUID
        let publication: UInt64
        // Checkpoint compatibility and the source of applied PhysicsSettings.
        // Not a claim that every UI/timing/render scalar ran under this value.
        let settings: AppSettings
    }
    struct JoinedContext {
        let epoch: UUID
        let publication: UInt64
        let producerJoined: Bool
    }
    enum BlockReason: Error, Equatable {
        case persistenceHeld(String)
        case producerNotJoined
        case noAcceptedPublication
        case stalePublication
        case settingsChanged
        case commitFailed(String)
    }
    enum Outcome {
        case released(WorldPersistence.SavedWorld)
        case alreadyReleased
        case blocked(BlockReason)
        var permitsReplacement: Bool {
            if case .released = self { return true }
            return false
        }
    }
    enum TerminationState { case unprepared, prepared, cleaned }
    static func prepareTermination(context: JoinedContext?, alreadyReleased: Bool, settings: AppSettings,
                                   state: inout TerminationState,
                                   heldFailure: OrdinaryPersistenceFailure? = nil,
                                   commit: (JoinedContext, AppSettings) throws -> WorldPersistence.SavedWorld) -> Outcome {
        // A late partial frame hold outranks prepared/already-released shortcuts.
        if let heldFailure { return .blocked(.persistenceHeld(heldFailure.description)) }
        guard case .unprepared = state else { return .alreadyReleased }
        // App-owned alreadyReleased means this same coordinator durably committed
        // before replacement. Its new empty world must not overwrite that archive.
        if alreadyReleased { state = .prepared; return .alreadyReleased }
        guard let context else { return .blocked(.noAcceptedPublication) }
        let outcome = perform(context: context, alreadyReleased: false, settings: settings,
                              heldFailure: heldFailure,
                              commit: commit, teardown: { _ in })
        if outcome.permitsReplacement { state = .prepared }
        return outcome
    }
    @discardableResult
    static func completeTermination(state: inout TerminationState, cleanup: () -> Void) -> Bool {
        guard case .prepared = state else { return false }
        state = .cleaned
        cleanup()
        return true
    }
    static func perform(context: JoinedContext, alreadyReleased: Bool, settings: AppSettings,
                        heldFailure: OrdinaryPersistenceFailure? = nil,
                        commit: (JoinedContext, AppSettings) throws -> WorldPersistence.SavedWorld,
                        teardown: (WorldPersistence.SavedWorld) -> Void) -> Outcome {
        if let heldFailure { return .blocked(.persistenceHeld(heldFailure.description)) }
        guard !alreadyReleased else { return .alreadyReleased }
        guard context.producerJoined else { return .blocked(.producerNotJoined) }
        do {
            let archive = try commit(context, settings)
            teardown(archive)
            return .released(archive)
        } catch let reason as BlockReason {
            return .blocked(reason)
        } catch {
            return .blocked(.commitFailed(String(describing: error)))
        }
    }
}
#endif
