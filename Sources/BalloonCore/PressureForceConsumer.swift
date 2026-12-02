import Foundation

// Owner-confined: configure/begin/accept/gains/end must all execute on the
// same World command queue. This is not a cross-thread admission lock.
package struct PressureForceConsumer<Target: Equatable> {
    package struct Lease: Equatable { fileprivate let identity = UUID() }
    private(set) var enabled = false
    private var target: Target?
    private var lease: Lease?
    private var sampleTime: Double?
    private var lastAcceptedTime: Double?
    private var grabGain = 1.0, commandGain = 1.0
    private var maxAge = 0.15, ceiling = 1.0

    // Relative application bounds come from validated pressure configuration;
    // neither these values nor calibration denote a safe physical hand force.
    @discardableResult
    mutating func configure(enabled: Bool, maxSampleAge: Double,
                            maximumMultiplier: Double, preservingLease: Lease? = nil) -> Bool {
        guard maxSampleAge.isFinite, maxSampleAge > 0,
              maximumMultiplier.isFinite, maximumMultiplier >= 1 else { return false }
        let retain = enabled && self.enabled && preservingLease != nil && preservingLease == lease
        self.enabled = enabled; maxAge = maxSampleAge; ceiling = maximumMultiplier
        if retain {
            grabGain = min(grabGain, ceiling); commandGain = min(commandGain, ceiling)
        } else {
            end() // Default/revocation path cannot reuse a prior gesture/sample.
        }
        return true
    }
    @discardableResult
    mutating func begin(target: Target) -> Lease? {
        end()
        guard enabled else { return nil }
        let value = Lease(); self.target = target; lease = value
        return value
    }
    // A mode change transfers only an already admitted ordinary hold. Preserve
    // sample provenance/watermark; retire the prior pressure token and its gains.
    mutating func renewModeLease(_ token: Lease, target: Target) -> Lease? {
        guard enabled, lease == token, self.target == target else { return nil }
        let next = Lease(); lease = next
        grabGain = 1; commandGain = 1
        return next
    }
    func isCurrentLease(_ token: Lease) -> Bool { enabled && lease == token }
    func currentLease(for target: Target) -> Lease? {
        enabled && self.target == target ? lease : nil
    }
    mutating func neutralize(_ token: Lease, target: Target) {
        guard lease == token, self.target == target else { return }
        sampleTime = nil; grabGain = 1; commandGain = 1
    }
    mutating func end() {
        target = nil; lease = nil; sampleTime = nil; lastAcceptedTime = nil
        grabGain = 1; commandGain = 1
    }
    @discardableResult
    mutating func accept(_ token: Lease, target: Target, grab: Double,
                         command: Double, sampledAt: Double, now: Double) -> Bool {
        guard enabled, lease == token, self.target == target,
              sampledAt.isFinite, now.isFinite, sampledAt <= now,
              (sampleTime == sampledAt ||
                ((lastAcceptedTime.map { sampledAt > $0 } ?? true) && now-sampledAt<=maxAge)),
              grab.isFinite, command.isFinite, grab >= 1, command >= 1 else { return false }
        grabGain = min(grab, ceiling); commandGain = min(command, ceiling)
        sampleTime = sampledAt; lastAcceptedTime = sampledAt
        return true
    }
    // Admission transport bound only; accepted state ends with its lease/value.
    var maximumSampleAge: Double { maxAge }
    var hasActiveLease: Bool { lease != nil }
    func sampleIsCurrent(_ token: Lease, target: Target, sampledAt: Double, now: Double) -> Bool {
        enabled && lease == token && self.target == target && sampleTime == sampledAt
            && now.isFinite && now >= sampledAt
    }
    func gains(for target: Target, now: Double) -> (grab: Double, command: Double) {
        guard enabled, self.target == target, lease != nil,
              let sampled = sampleTime, now.isFinite, now >= sampled else { return (1, 1) }
        return (grabGain, commandGain)
    }
}
