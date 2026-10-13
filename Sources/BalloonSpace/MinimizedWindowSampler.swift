import AppKit
import ApplicationServices

/// Both public CG bounds and AX position/size use points from the main screen's top left.
struct TrackedWindowIdentity {
    let id: Int
    let pid: pid_t
    let title: String?
    let frame: CGRect
}

struct AXWindowState {
    let title: String?
    let frame: CGRect?
    let minimized: Bool?
}

/// Evidence is accepted only when the identity is unique in both complete window lists.
enum MinimizedWindowIdentity {
    static func confirmed(known: Set<Int>, visible: Set<Int>,
                          fullWindows: [TrackedWindowIdentity],
                          states: [pid_t: [AXWindowState]]) -> Set<Int> {
        func matches(_ cg: TrackedWindowIdentity, _ ax: AXWindowState) -> Bool {
            guard let title = cg.title, !title.isEmpty, title == ax.title,
                  let frame = ax.frame, frame.width > 0, frame.height > 0 else { return false }
            let differences = [cg.frame.minX - frame.minX, cg.frame.minY - frame.minY,
                               cg.frame.width - frame.width, cg.frame.height - frame.height]
            return differences.allSatisfy { $0.isFinite && abs($0) <= 1 }
        }
        var result = Set<Int>()
        for cg in fullWindows where known.contains(cg.id) && !visible.contains(cg.id) {
            guard let windows = states[cg.pid], windows.allSatisfy({
                guard let title = $0.title, !title.isEmpty, let frame = $0.frame else { return false }
                return frame.minX.isFinite && frame.minY.isFinite && frame.width.isFinite
                    && frame.height.isFinite && frame.width > 0 && frame.height > 0
            }) else { continue } // An unreadable sibling can make the identity ambiguous.
            let matching = windows.filter { matches(cg, $0) }
            guard matching.count == 1, matching[0].minimized == true else { continue }
            let cgMatches = fullWindows.filter {
                guard $0.pid == cg.pid else { return false }
                if $0.title == nil || $0.title == "" {
                    return matches(TrackedWindowIdentity(id: $0.id, pid: $0.pid,
                        title: matching[0].title, frame: $0.frame), matching[0])
                }
                return matches($0, matching[0])
            }
            if cgMatches.count == 1 { result.insert(cg.id) }
        }
        return result
    }
}

/// AX IPC stays off the tracker thread, is capped per request, and expires from request time.
final class MinimizedWindowSampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "BalloonSpace.MinimizedWindows", qos: .utility)
    private let lock = NSLock()
    private let readWindows: (pid_t) -> [AXWindowState]?
    private let trusted: () -> Bool
    private var pending = false
    private var requestedAt: Double = -.infinity
    private var sampledAt: Double = -.infinity
    private var sampledPIDs = Set<pid_t>()
    private var cached: [pid_t: [AXWindowState]] = [:]
    private var generation: UInt64 = 0

    init(readWindows: @escaping (pid_t) -> [AXWindowState]? = MinimizedWindowSampler.listWindows,
         trusted: @escaping () -> Bool = AXIsProcessTrusted) {
        self.readWindows = readWindows
        self.trusted = trusted
    }

    func invalidate() {
        lock.lock(); defer { lock.unlock() }
        generation &+= 1
        sampledAt = -.infinity
        cached.removeAll()
        sampledPIDs.removeAll()
    }

    func snapshot(pids: Set<pid_t>, now: Double,
                  onSample: @escaping () -> Void = {}) -> [pid_t: [AXWindowState]] {
        lock.lock()
        let fresh = pids == sampledPIDs && now - sampledAt >= 0 && now - sampledAt <= 0.25
        let result = fresh ? cached : [:]
        let request = !pending && !pids.isEmpty && pids.count <= 8 && now - requestedAt >= 0.5
        let token = generation
        if request { pending = true; requestedAt = now }
        lock.unlock()
        if request {
            queue.async { [self] in
                var next: [pid_t: [AXWindowState]] = [:]
                if trusted() {
                    for pid in pids.sorted() {
                        if let windows = readWindows(pid) { next[pid] = windows }
                    }
                }
                lock.lock()
                let current = generation == token
                if current { cached = next; sampledPIDs = pids; sampledAt = now }
                pending = false
                lock.unlock()
                if current { onSample() }
            }
        }
        return result
    }

    static func listWindows(pid: pid_t) -> [AXWindowState]? {
        func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }
        let app = AXUIElementCreateApplication(pid)
        guard AXUIElementSetMessagingTimeout(app, 0.02) == .success,
              let raw = attribute(app, kAXWindowsAttribute) as? [AXUIElement], raw.count <= 32 else { return nil }
        return raw.map { window in
            guard AXUIElementSetMessagingTimeout(window, 0.02) == .success else {
                return AXWindowState(title: nil, frame: nil, minimized: nil)
            }
            let title = attribute(window, kAXTitleAttribute) as? String
            let rawMinimized = attribute(window, kAXMinimizedAttribute)
            let minimized: Bool? = rawMinimized.flatMap {
                CFGetTypeID($0) == CFBooleanGetTypeID() ? ($0 as? Bool) : nil
            }
            var frame: CGRect?
            if let position = attribute(window, kAXPositionAttribute),
               let size = attribute(window, kAXSizeAttribute),
               CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() {
                var point = CGPoint.zero, dimensions = CGSize.zero
                if AXValueGetValue(position as! AXValue, .cgPoint, &point),
                   AXValueGetValue(size as! AXValue, .cgSize, &dimensions) {
                    frame = CGRect(origin: point, size: dimensions)
                }
            }
            return AXWindowState(title: title, frame: frame, minimized: minimized)
        }
    }
}
