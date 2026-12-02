import AppKit

/// Click protection uses unfiltered AppKit point bounds, independently of physics geometry.
/// nil regions means unavailable; [] means a successful query found no covering windows.
struct PointerWindowSnapshot {
    let timestamp: Double
    let validUntil: Double
    let regions: [NSRect]?
    let dockRegions: [NSRect]

    init(timestamp: Double, validUntil: Double, regions: [NSRect]?, dockRegions: [NSRect] = []) {
        self.timestamp = timestamp
        self.validUntil = validUntil
        self.regions = regions
        self.dockRegions = dockRegions
    }

    static func unavailable(at timestamp: Double) -> Self {
        Self(timestamp: timestamp, validUntil: timestamp, regions: nil)
    }

    static func sampled(at timestamp: Double, interval: Double, regions: [NSRect],
                        dockRegions: [NSRect] = []) -> Self {
        // Allow two expected polling intervals, with a 250 ms scheduling allowance.
        // This expires input evidence only; it never advances or returns a balloon.
        Self(timestamp: timestamp, validUntil: timestamp + max(0.25, 2 * interval),
             regions: regions, dockRegions: dockRegions)
    }

    func isCurrent(at now: Double = ProcessInfo.processInfo.systemUptime) -> Bool {
        regions != nil && timestamp.isFinite && validUntil.isFinite
            && now >= timestamp && now < validUntil
    }

    /// The rear layer can only be selected where the desktop is exposed.
    func uncoveredMarqueeRects(_ rect: NSRect, now: Double = ProcessInfo.processInfo.systemUptime) -> [NSRect] {
        guard isCurrent(at: now), let regions else { return [] }
        var visible = [rect]
        for cover in (regions + dockRegions) where cover.intersects(rect) || cover.contains(rect) {
            visible = visible.flatMap { part -> [NSRect] in
                let overlap = part.intersection(cover)
                guard !overlap.isNull else { return [part] }
                var outside: [NSRect] = []
                if part.minX < overlap.minX {
                    outside.append(NSRect(x: part.minX, y: part.minY, width: overlap.minX - part.minX, height: part.height))
                }
                if overlap.maxX < part.maxX {
                    outside.append(NSRect(x: overlap.maxX, y: part.minY, width: part.maxX - overlap.maxX, height: part.height))
                }
                if part.minY < overlap.minY {
                    outside.append(NSRect(x: overlap.minX, y: part.minY, width: overlap.width, height: overlap.minY - part.minY))
                }
                if overlap.maxY < part.maxY {
                    outside.append(NSRect(x: overlap.minX, y: overlap.maxY, width: overlap.width, height: part.maxY - overlap.maxY))
                }
                return outside
            }
            if visible.isEmpty { break }
        }
        return visible
    }

}

/// Main-thread state. One outstanding timer releases capture even if rendering/tracking stops.
final class PointerWindowOcclusion {
    private(set) var snapshot = PointerWindowSnapshot.unavailable(at: 0)
    private var timer: Timer?
    private let onExpired: () -> Void

    init(onExpired: @escaping () -> Void) { self.onExpired = onExpired }
    deinit { timer?.invalidate() }

    @discardableResult
    func update(_ value: PointerWindowSnapshot) -> Bool {
        precondition(Thread.isMainThread)
        guard value.timestamp.isFinite, value.timestamp >= snapshot.timestamp else { return false }
        snapshot = value
        if !value.isCurrent() {
            timer?.invalidate(); timer = nil
            onExpired()
        } else if timer == nil {
            scheduleExpiry()
        }
        return true
    }

    private func scheduleExpiry() {
        let delay = max(0, snapshot.validUntil - ProcessInfo.processInfo.systemUptime)
        let next = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.timer = nil
            if self.snapshot.isCurrent() { self.scheduleExpiry() }
            else { self.onExpired() }
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }
}
