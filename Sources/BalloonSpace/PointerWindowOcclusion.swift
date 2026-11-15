import AppKit

/// Click protection uses unfiltered AppKit point bounds, independently of physics geometry.
/// nil regions means unavailable; [] means a successful query found no covering windows.
struct PointerWindowSnapshot {
    let timestamp: Double
    let validUntil: Double
    let regions: [NSRect]?

    static func unavailable(at timestamp: Double) -> Self {
        Self(timestamp: timestamp, validUntil: timestamp, regions: nil)
    }

    static func sampled(at timestamp: Double, interval: Double, regions: [NSRect]) -> Self {
        // Allow two expected polling intervals, with a 250 ms scheduling allowance.
        // This expires input evidence only; it never advances or returns a balloon.
        Self(timestamp: timestamp, validUntil: timestamp + max(0.25, 2 * interval), regions: regions)
    }

    func isCurrent(at now: Double = ProcessInfo.processInfo.systemUptime) -> Bool {
        regions != nil && timestamp.isFinite && validUntil.isFinite
            && now >= timestamp && now < validUntil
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
