import Foundation

/// Pure lifecycle bookkeeping. A binding is App intent, never a Core owner,
/// payload certificate or permission to commit storage. Caller owns App lock.
struct NC7OrdinaryGasRouteState: Equatable {
    static let families: Set<String> = ["round", "heart", "bunny", "rabbit-cookie", "notes"]
    enum Failure: Error, Equatable {
        case legacyOrUnknownArchive, holeOwnerPending, unknownFamily, staleBinding
    }
    enum Startup: Equatable { case unchanged, freshSelected, restoreSelected }

    // Off preserves the existing explicitly admitted legacy/selected routes.
    // On accepts no archive or exact selected-v3 only; it never upgrades v1/v2.
    static func startup(enabled: Bool, archiveVersion: Int?, selectedVersion: Int,
                        archiveFamilies: [String]) throws -> Startup {
        guard enabled else { return .unchanged }
        guard let archiveVersion else {
            guard archiveFamilies.isEmpty else { throw Failure.legacyOrUnknownArchive }
            return .freshSelected
        }
        guard archiveVersion == selectedVersion else { throw Failure.legacyOrUnknownArchive }
        for family in archiveFamilies { try admitFamily(family) }
        return .restoreSelected
    }
    static func admitFamily(_ family: String) throws {
        if family == "donut" || family == "treble" { throw Failure.holeOwnerPending }
        guard families.contains(family) else { throw Failure.unknownFamily }
    }

    struct Binding: Equatable {
        let epoch: UUID
        let generation: Int
    }
    private(set) var binding: Binding?
    var captureSelectedDryCold: Bool { binding != nil }
    static func installed(epoch: UUID, generation: Int) -> Self {
        Self(binding: Binding(epoch: epoch, generation: generation))
    }
    func require(epoch: UUID, generation: Int) throws {
        guard binding == Binding(epoch: epoch, generation: generation) else { throw Failure.staleBinding }
    }
    /// Preflight require() before mutating the transfer. Its existing reset
    /// monotonically advances generation; this nonthrowing update shares its lock.
    mutating func advanceAfterReset(to generation: Int) {
        guard let previous = binding else { preconditionFailure("Unbound selected reset") }
        precondition(generation > previous.generation)
        binding = Binding(epoch: previous.epoch, generation: generation)
    }
    mutating func release() { binding = nil }
    func shouldRetain(admitted: Bool) -> Bool { !captureSelectedDryCold || admitted }
}
