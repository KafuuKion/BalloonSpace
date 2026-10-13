import Foundation

/// Only a pure, non-writing preparation failure may make the unchanged claim.
/// Once storage is entered, errors are conservatively uncertain, even before rename.
enum OrdinaryPersistenceFailure: Error, Equatable, CustomStringConvertible {
    case precommitRefused(String)
    case storageUncertain(String)

    var description: String {
        switch self {
        case let .precommitRefused(message), let .storageUncertain(message): return message
        }
    }
    var storageExplanation: String {
        switch self {
        case .precommitRefused:
            return "此次检查在写入前被拒绝，未改写已有检查点。当前状态和待处理命令仍保留在内存中。"
        case .storageUncertain:
            return "此次存储操作的完整性或持久性未得到确认，不能断言磁盘仍是原有检查点。"
        }
    }
    var isUncertain: Bool {
        if case .storageUncertain = self { return true }
        return false
    }
}

enum OrdinaryPersistenceOutcome<Value> {
    case success(Value)
    case failed(OrdinaryPersistenceFailure)
}

enum OrdinaryPersistenceBoundary {
    /// Caller holds the App lock. No disk entry, join or UI is allowed here.
    static func recordProducerFailure(_ message: String, hold: inout OrdinaryPersistenceHold,
                                      invalidateAdmission: () -> Void,
                                      markMutationPending: () -> Void,
                                      requestStop: () -> Void) -> OrdinaryPersistenceFailure {
        let failure = hold.latch(.precommitRefused(message))
        invalidateAdmission()
        markMutationPending()
        requestStop()
        return failure
    }

    static func perform<Prepared, Value>(prepare: () throws -> Prepared,
                                        storage: (Prepared) throws -> Value) -> OrdinaryPersistenceOutcome<Value> {
        let prepared: Prepared
        do { prepared = try prepare() }
        catch { return .failed(.precommitRefused(String(describing: error))) }
        do { return .success(try storage(prepared)) }
        catch { return .failed(.storageUncertain(String(describing: error))) }
    }
}

/// App-lock-owned sticky hold; neither a later success nor a retry clears it.
/// All lifecycle/input/autosave routes consult the same hold before doing work.
struct OrdinaryPersistenceHold {
    private(set) var failure: OrdinaryPersistenceFailure?
    private var noticeClaimed = false
    var permitsMutationOrLifecycle: Bool { failure == nil }
    @discardableResult
    mutating func latch(_ incoming: OrdinaryPersistenceFailure) -> OrdinaryPersistenceFailure {
        if failure == nil || (failure?.isUncertain == false && incoming.isUncertain) { failure = incoming }
        return failure!
    }
    mutating func claimNotice() -> Bool {
        guard failure != nil, !noticeClaimed else { return false }
        noticeClaimed = true
        return true
    }
}

/// Main-thread arbitration: synchronous settings notifications request one later pass.
struct OrdinaryPowerArbitrationGate {
    private var evaluating = false
    private var pending = false
    mutating func begin() -> Bool {
        if evaluating { pending = true; return false }
        evaluating = true
        return true
    }
    mutating func finish() -> Bool {
        precondition(evaluating)
        evaluating = false
        let rerun = pending
        pending = false
        return rerun
    }
}

/// Cloud supplies the capability only after strict codec/source-owner preflight.
/// Rendering data such as liquidSurfaces is never a capability witness.
enum OrdinaryRestoreRoutePolicy {
    enum Route { case startup, releasedResume, liveReplacement }
    enum Capability { case unattestedPendingState, legacyGasWithNoPendingOperations, exactFluidAndRamps }
    static func refusal(route: Route, capability: Capability, freshEmptyWorld: Bool,
                        capturedPublicationStillCurrent: Bool) -> String? {
        guard capturedPublicationStillCurrent else { return "Captured publication is stale" }
        guard capability != .unattestedPendingState else { return "Pending operations are not attested" }
        switch route {
        case .startup, .releasedResume:
            return freshEmptyWorld ? nil : "Restore requires a fresh empty World"
        case .liveReplacement:
            return capability == .exactFluidAndRamps ? "Live fluid/ramp replacement is unsupported" : nil
        }
    }
    /// The admission-completing publication also uses dt zero; time resumes next tick.
    static func elapsed(_ proposed: Double, startupReady: Bool, restoring: Bool) -> Double {
        startupReady && !restoring ? proposed : 0
    }
    static func permitsRetirement(startupReady: Bool) -> Bool { startupReady }
}
