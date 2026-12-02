import BalloonCore

/// The App publishes both values under its lock. Scope is UI identity, never saved physics metadata.
struct ConnectionInteractionState {
    var snapshot: WorldSnapshot?
    var scope: AnyObject?

    /// Hit the drawn rope, but only if that exact endpoint identity still belongs to this World.
    func presentedHitState(_ drawn: Self) -> Self {
        guard let scope, let drawnScope = drawn.scope, scope === drawnScope,
              let current = snapshot, var visible = drawn.snapshot else {
            return .init(snapshot: nil, scope: nil)
        }
        visible.connections.removeAll { rope in
            !current.connections.contains {
                $0.isActive && $0.id == rope.id && $0.kind == rope.kind
                    && $0.balloonA == rope.balloonA && $0.balloonB == rope.balloonB && $0.windowID == rope.windowID
            }
        }
        return .init(snapshot: visible, scope: scope)
    }
}

/// The owner must hold App.lock while enqueueing, draining or clearing. Filtering runs on the physics thread.
/// Retaining the actual owner prevents an old reference identity from being recycled while a command is pending.
struct ScopedConnectionCommandQueue {
    struct Entry {
        let command: WorldCommand
        let scope: AnyObject
    }
    private var entries: [Entry] = []
    var hasPending: Bool { !entries.isEmpty }

    @discardableResult
    mutating func enqueue(_ command: WorldCommand, scope: AnyObject) -> Bool {
        switch command {
        case .disconnectConnection, .reconnectConnectionToWindowEdge: break
        default: return false
        }
        entries.append(Entry(command: command, scope: scope))
        return true
    }

    mutating func drain() -> [Entry] {
        let batch = entries
        entries.removeAll()
        return batch
    }

    mutating func clear() { entries.removeAll() }

    static func commands(in batch: [Entry], matching currentScope: AnyObject?) -> [WorldCommand] {
        guard let currentScope else { return [] }
        return batch.compactMap { $0.scope === currentScope ? $0.command : nil }
    }
}
