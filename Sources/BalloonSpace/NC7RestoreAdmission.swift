#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import BalloonCore

/// Owned by AppDelegate's lock; admission and its published snapshot are atomic.
struct NC7RestoreAdmission {
    private var expectedRequestCount: Int?
    private var expectedBatch: Ordinary1xBirthBatch?
    private var worldEpoch: UUID?
    private var requiredRevision: UInt64 = 0
    private var minimumPublication: UInt64 = 0
    private var lastPublication: UInt64 = 0
    private var connectionPublication: UInt64?
    private var connectionRevision: UInt64?
    private var expectedConnections: [WorldCommand] = []
    private var needsConnections = false
    private var waitingArchive = false
    private var batchResolved = false
    private var failure = false
    private(set) var terminalFailure: String?
    private var requiresSuccessfulBirth = false
    private var deletedIDs: Set<BalloonID> = []
    private(set) var admitted = false
    var isRestoring: Bool { !admitted && (waitingArchive || expectedBatch?.purpose == .archive) }
    var hasPendingBirthBatch: Bool { expectedBatch != nil && (!batchResolved || failure) }
    mutating func invalidate() { admitted = false }
    /// End old-world admission ownership before constructing another Core.
    mutating func cancelForWorldReplacement() { self = NC7RestoreAdmission() }
    mutating func begin(count: Int, connections: Bool, archive: Bool = true,
                        epoch: UUID? = nil, publication: UInt64 = 0) {
        requiresSuccessfulBirth = true
        expectedRequestCount = count; expectedBatch = nil; needsConnections = connections
        waitingArchive = archive; worldEpoch = epoch; minimumPublication = publication
        lastPublication = publication; requiredRevision = 0; connectionPublication = nil; connectionRevision = nil
        expectedConnections = []; deletedIDs = []; batchResolved = false; failure = false; terminalFailure = nil; admitted = false
    }
    mutating func submitted(_ prepared: NC7OrdinarySubmission.Prepared, revision: UInt64,
                            epoch: UUID, publication: UInt64) {
        if let batch = prepared.batch {
            let mismatch = expectedBatch == nil && batch.purpose != .reset && expectedRequestCount.map { $0 != batch.requestedCount } == true
            expectedBatch = batch; expectedRequestCount = batch.requestedCount
            minimumPublication = publication; batchResolved = false; failure = mismatch; deletedIDs = []
            if batch.purpose == .reset || batch.purpose == .archive { requiresSuccessfulBirth = true }
            waitingArchive = batch.purpose == .archive
            if batch.purpose == .reset { needsConnections = false; connectionPublication = nil; connectionRevision = nil; expectedConnections = [] }
        } else if worldEpoch != nil && worldEpoch != epoch { failure = true }
        worldEpoch = epoch; requiredRevision = revision; admitted = false
        for command in prepared.commands { if case let .removeBalloon(id) = command { deletedIDs.insert(id) } }
    }
    private func causal(_ snapshot: WorldSnapshot) -> Bool {
        worldEpoch != nil && snapshot.ordinaryWorldEpoch == worldEpoch
            && snapshot.ordinaryAppliedCommandRevision >= requiredRevision
            && snapshot.ordinaryPublication > minimumPublication
            && snapshot.ordinaryPublication >= lastPublication
    }
    mutating func acceptsPublication(_ snapshot: WorldSnapshot) -> Bool {
        guard causal(snapshot), snapshot.ordinaryPublication > lastPublication else { return false }
        lastPublication = snapshot.ordinaryPublication; return true
    }
    private func verifiedIDs(_ snapshot: WorldSnapshot) -> [BalloonID]? {
        guard causal(snapshot), let batch = expectedBatch, let progress = snapshot.ordinaryBirthProgress,
              progress.batch == batch, progress.phase == .succeeded,
              let completed = progress.completedPublication,
              progress.appliedPublication > minimumPublication,
              completed >= progress.appliedPublication, completed <= snapshot.ordinaryPublication,
              progress.results.count == batch.requestedCount,
              Set(progress.results.map(\.ordinal)) == Set(0..<batch.requestedCount),
              Set(progress.results.map(\.id)).count == batch.requestedCount else { return nil }
        let ids = progress.results.sorted { $0.ordinal < $1.ordinal }.map(\.id)
        let alive = Set(snapshot.balloons.map(\.id))
        let wanted = batch.purpose == .archive ? Set(ids) : Set(ids).subtracting(deletedIDs)
        guard wanted.isSubset(of: alive), Set(progress.retiredIDs).isDisjoint(with: alive),
              deletedIDs.isDisjoint(with: alive) else { return nil }
        return ids
    }
    func completedArchiveIDs(_ snapshot: WorldSnapshot) -> [BalloonID]? {
        guard expectedBatch?.purpose == .archive else { return nil }
        return verifiedIDs(snapshot)
    }
    /// Called once before submitting the startup birth ticket, after missing-window filtering.
    mutating func plannedConnections(count: Int) {
        precondition(count >= 0 && expectedBatch == nil)
        needsConnections = count > 0
    }
    mutating func connectionsQueued(after publication: UInt64, revision: UInt64, commands: [WorldCommand]) {
        connectionPublication = publication; connectionRevision = revision; requiredRevision = revision; expectedConnections = commands; admitted = false
    }
    private func connectionsMatch(_ snapshot: WorldSnapshot, windows: [WindowObstacle]) -> Bool {
        guard let revision = connectionRevision, let receipt = snapshot.ordinaryConnectionReceipt,
              receipt.revision == revision, receipt.requestedCount == expectedConnections.count,
              receipt.completedPublication > (connectionPublication ?? 0),
              receipt.completedPublication <= snapshot.ordinaryPublication,
              receipt.results.count == expectedConnections.count,
              Set(receipt.results.map(\.ordinal)) == Set(expectedConnections.indices) else { return false }
        var ropes = snapshot.connections
        var groups = snapshot.sharedNozzleNodes.map { Set($0.members) }
        for (ordinal, command) in expectedConnections.enumerated() {
            guard let result = receipt.results.first(where: { $0.ordinal == ordinal }) else { return false }
            if case let .bindForever(ids) = command {
                guard result.connectionID == nil, result.sharedMembers.map({ Set($0) }) == Set(ids),
                      let index = groups.firstIndex(of: Set(ids)) else { return false }
                groups.remove(at: index); continue
            }
            guard result.sharedMembers == nil, let connectionID = result.connectionID,
                  let index = ropes.firstIndex(where: { $0.id == connectionID }) else { return false }
            let rope = ropes[index]
            let matches: Bool
            switch command {
            case let .connect(a, b): matches = rope.kind == .rubberBandBalloon && rope.balloonA == a && rope.balloonB == b
            case let .connectToWindowEdge(id, window, anchor):
                matches = rope.kind == .rubberBandWindow && rope.balloonA == id && rope.windowID == window && rope.windowEdgeAnchor == anchor
            case let .connectToWindow(id, window, _):
                // Core receipts bind the actual segment/rectangle projection to this command ordinal.
                matches = rope.kind == .rubberBandWindow && rope.balloonA == id && rope.windowID == window && rope.windowEdgeAnchor == nil
            default: matches = false
            }
            guard matches else { return false }; ropes.remove(at: index)
        }
        return ropes.isEmpty && groups.isEmpty
    }
    mutating func observe(_ snapshot: WorldSnapshot, deferred: Bool, births: Bool,
                          queuedCommands: Bool, pendingConnections: Bool, windows: [WindowObstacle] = []) {
        guard causal(snapshot) else { admitted = false; return }
        lastPublication = snapshot.ordinaryPublication
        var complete = expectedRequestCount == nil && expectedBatch == nil
        if let batch = expectedBatch, let progress = snapshot.ordinaryBirthProgress, progress.batch == batch {
            switch progress.phase {
            case .rejectedCapacity, .rejectedBusy:
                batchResolved = true
                complete = !requiresSuccessfulBirth && batch.purpose == .birth && progress.results.isEmpty
                if !complete { failure = true }
            case .rejectedInvalidRequest, .failedBirth: batchResolved = true; failure = true
            case .succeeded: batchResolved = true; complete = verifiedIDs(snapshot) != nil
            default: complete = false
            }
        }
        if needsConnections, let revision = connectionRevision,
           let receipt = snapshot.ordinaryConnectionReceipt, receipt.revision == revision,
           receipt.completedPublication > (connectionPublication ?? 0),
           receipt.completedPublication <= snapshot.ordinaryPublication,
           !connectionsMatch(snapshot, windows: windows) {
            // This receipt is terminal. A failed promised link is not pending work
            // and must not hold dt=0 forever or silently reduce/replay the promise.
            failure = true
            terminalFailure = "Completed startup connection receipt did not satisfy its frozen promise"
        }
        let links = !needsConnections || connectionPublication.map {
            snapshot.ordinaryPublication > $0 && connectionsMatch(snapshot, windows: windows)
        } == true
        admitted = complete && links && !failure && deletedIDs.isDisjoint(with: Set(snapshot.balloons.map(\.id)))
            && !deferred && !births && !queuedCommands && !pendingConnections
        if admitted {
            expectedRequestCount = nil; expectedBatch = nil; waitingArchive = false; requiresSuccessfulBirth = false
            needsConnections = false; connectionPublication = nil; connectionRevision = nil; expectedConnections = []; deletedIDs = []
        }
    }
    var canCommit: Bool { admitted }
}
#endif
