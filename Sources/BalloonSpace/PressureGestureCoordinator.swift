import Foundation

// Isolated, default-off lifecycle seam around the unchanged r4 bridge.
// Reference ownership prevents accidental state-machine forks. MainActor serializes access.
// Tokens are app-owned process-local identities, never device authentication.
@MainActor
final class PressureGestureCoordinator<Target: Equatable> {
    struct Attachment: Equatable {
        fileprivate let identity: UUID
        let owner: UUID
        let surface: UUID
        fileprivate init(owner: UUID, surface: UUID) {
            identity = UUID(); self.owner = owner; self.surface = surface
        }
    }
    struct Calibration: Equatable {
        fileprivate let attachment: Attachment
        fileprivate let profile: PressureProfile
        fileprivate init(attachment: Attachment, profile: PressureProfile) {
            self.attachment = attachment; self.profile = profile
        }
    }
    struct Lease: Equatable {
        fileprivate let attachment: Attachment
        fileprivate let calibration: Calibration
        fileprivate let sequence: UInt64
        // Ordinary generation is diagnostic only: InputRouter deliberately wraps it.
        let ordinaryGeneration: UInt64
        let target: Target
        fileprivate init(attachment: Attachment, calibration: Calibration,
                         sequence: UInt64, ordinaryGeneration: UInt64, target: Target) {
            self.attachment = attachment; self.calibration = calibration
            self.sequence = sequence; self.ordinaryGeneration = ordinaryGeneration
            self.target = target
        }
    }
    enum Route { case grab, surfaceForce, rejected, menu, marquee, connection }
    enum LifecycleError: Error { case noAttachment, exhaustedIdentity, staleCalibration }
    private var bridge: PressureEventBridge
    private var lastIdentity: UInt64 = 0
    private var callbackNow: Double?
    private var enabledSince: Double?
    private let identityLimit: UInt64
    private(set) var attachment: Attachment?
    private(set) var calibration: Calibration?
    private(set) var activeLease: Lease?
    var pressureSampleTimestamp: Double? { bridge.pressureSampleTimestamp }
    var output: PressureOutput { bridge.output }
    var configuration: PressureConfiguration { bridge.configuration }

    // A smaller limit is useful for bounded exhaustion tests. Never wraps or reuses IDs.
    init(identityLimit: UInt64 = .max) throws {
        self.identityLimit = identityLimit
        bridge = try PressureEventBridge() // Always disabled, without invented ranges.
    }
    private func mintIdentity() throws -> UInt64 {
        guard lastIdentity < identityLimit else {
            clearGesture(); throw LifecycleError.exhaustedIdentity
        }
        lastIdentity += 1
        return lastIdentity
    }
    private func clearGesture() {
        activeLease = nil; callbackNow = nil
        bridge.cancel()
    }
    // Attach/re-attach is a new trust epoch even if caller identities compare equal.
    // Publish output immediately after this and every lifecycle/settings operation.
    @discardableResult
    func attach(owner: UUID, surface: UUID) throws -> Attachment {
        clearGesture()
        try bridge.installProfile(nil)
        calibration = nil
        let value = Attachment(owner: owner, surface: surface)
        attachment = value
        return value
    }
    // Focus loss, surface removal, owner replacement and shutdown invalidate this epoch.
    // A late teardown from an old surface cannot cancel its replacement.
    @discardableResult
    func invalidateAttachment(_ expected: Attachment) throws -> PressureOutput {
        guard expected == attachment else { return output }
        clearGesture(); attachment = nil; calibration = nil
        try bridge.installProfile(nil)
        return output
    }
    // Device/system-setting uncertainty: revoke calibration, requiring explicit reinstall
    // and matching configure before the next accepted ordinary gesture can bind.
    @discardableResult
    func invalidateCalibration(_ expected: Calibration) throws -> PressureOutput {
        guard expected == calibration else { return output }
        clearGesture(); calibration = nil
        try bridge.installProfile(nil)
        return output
    }
    func installCalibration(on expected: Attachment, behavior: PressureBehaviorKind,
                                     stage: Int = 1) throws -> Calibration {
        guard expected == attachment else { throw LifecycleError.noAttachment }
        // Validate before changing a working epoch.
        guard behavior != .unavailable, (1...2).contains(stage),
              stage != 2 || behavior == .deepClick || behavior == .deepDrag else {
            throw PressureBridgeError.invalidProfile
        }
        let id = try mintIdentity()
        clearGesture()
        let profile = PressureProfile(scope: id, behavior: behavior, selectedStage: stage)
        try bridge.installProfile(profile)
        let value = Calibration(attachment: expected, profile: profile)
        calibration = value
        return value
    }
    // Read-only calibration binding for the explicit settings/calibration draft.
    // Does not expose token construction or enable a gesture.
    func calibrationProfile(for expected: Calibration) throws -> PressureProfile {
        guard expected == calibration, expected.attachment == attachment else {
            throw LifecycleError.staleCalibration
        }
        return expected.profile
    }
    @discardableResult
    func configure(_ config: PressureConfiguration, for expected: Calibration,
                            now: Double) throws -> PressureOutput {
        guard expected == calibration, expected.attachment == attachment else {
            throw LifecycleError.staleCalibration
        }
        let wasEnabled=configuration.enabled
        let value = try bridge.configure(config, forProfile: expected.profile, now: now)
        if config.enabled && !wasEnabled {enabledSince=now}
        if !config.enabled {enabledSince=nil}
        if !config.enabled { clearGesture(); return output }
        if let lease = activeLease, !validClock(now, lease: lease) { return output }
        return value
    }
    // Called only from the synchronous, accepted InputRouter lifecycle observation
    // during an ordinary leftMouseDown dispatch. This function sends no commands.
    // Generation may repeat/wrap: a newly minted pressure sequence is authoritative.
    @discardableResult
    func accept(on expected: Attachment, ordinaryGeneration: UInt64,
                         target: Target?, route: Route, isLeftMouseDown: Bool,
                         hasPressureEvents: Bool, timestamp: Double, now: Double,
                         shift: Bool = false, command: Bool = false) throws -> Lease? {
        guard expected == attachment else { return nil }
        clearGesture()
        guard route == .grab || route == .surfaceForce, isLeftMouseDown,
              let target, let calibration, calibration.attachment == expected,
              configuration.enabled, hasPressureEvents,
              now.isFinite, timestamp.isFinite, timestamp >= 0, now >= timestamp else { return nil }
        let sequence = try mintIdentity()
        let lease = Lease(attachment: expected, calibration: calibration, sequence: sequence,
                          ordinaryGeneration: ordinaryGeneration, target: target)
        bridge.begin(sequence: sequence, scope: calibration.profile.scope,
                     hasPressureEvents: hasPressureEvents, timestamp: timestamp, now: now,
                     shift: shift, command: command)
        activeLease = lease; callbackNow = now
        return lease
    }
    // A fresh pressure-only lifetime for an existing, synchronously checked
    // ordinary hold. This never dispatches or pretends to be mouseDown.
    func resume(on expected: Attachment, hold: PressureRouterHold<Target>,
        timestamp:Double, pressure:Double, stage:Int, transition:Double,
        behavior:PressureBehaviorKind, now:Double, shift:Bool, command:Bool) throws -> Lease? {
        guard activeLease == nil, expected == attachment,
              let calibration, calibration.attachment == expected, configuration.enabled,
              now.isFinite,timestamp.isFinite,timestamp>=0,now>=timestamp,
              now-timestamp<=configuration.maxSampleAge,
              let enabledSince,timestamp>=enabledSince,
              pressure.isFinite,pressure>=0,configuration.ranges[stage] != nil,
              behavior == calibration.profile.behavior else {return nil}
        let sequence=try mintIdentity()
        let lease=Lease(attachment:expected,calibration:calibration,sequence:sequence,
            ordinaryGeneration:hold.generation,target:hold.target)
        bridge.begin(sequence:sequence,scope:calibration.profile.scope,hasPressureEvents:true,
            timestamp:timestamp,now:now,shift:shift,command:command)
        activeLease=lease;callbackNow=now
        _ = self.pressure(lease,timestamp:timestamp,pressure:pressure,stage:stage,
            transition:transition,behavior:behavior,now:now,shift:shift,command:command)
        guard pressureSampleTimestamp == timestamp else { _ = end(lease);return nil }
        return lease
    }
    private func owns(_ lease: Lease) -> Bool {
        lease == activeLease && lease.attachment == attachment && lease.calibration == calibration
    }
    @discardableResult
    func end(_ lease: Lease) -> PressureOutput {
        guard owns(lease) else { return output }
        clearGesture(); return output
    }
    // Rejected down, menu/marquee/connection begin, or synchronous router end.
    @discardableResult
    func clearGesture(on expected: Attachment) -> PressureOutput {
        guard expected == attachment else { return output }
        clearGesture(); return output
    }
    private func validClock(_ now: Double, lease: Lease) -> Bool {
        guard owns(lease) else { return false }
        if !now.isFinite || now < 0 || now < (callbackNow ?? now) {
            clearGesture(); return false
        }
        callbackNow = now
        return true
    }
    // Every callback carries the captured lease; never substitute activeLease at delivery.
    // Stale callbacks return current output WITHOUT ticking or updating modifier clocks.
    @discardableResult
    func pressure(_ lease: Lease, timestamp: Double, pressure: Double, stage: Int,
                           transition: Double = 0, behavior: PressureBehaviorKind,
                           now: Double, shift: Bool = false, command: Bool = false) -> PressureOutput {
        guard validClock(now, lease: lease) else { return output }
        return bridge.receive(PressureEventValue(sequence: lease.sequence,
            scope: lease.calibration.profile.scope, timestamp: timestamp, pressure: pressure,
            stage: stage, stageTransition: transition, behavior: behavior),
            now: now, shift: shift, command: command)
    }
    @discardableResult
    func modifiers(_ lease: Lease, timestamp: Double, now: Double,
                            shift: Bool, command: Bool) -> PressureOutput {
        guard validClock(now, lease: lease) else { return output }
        return bridge.modifiers(now: now, eventTimestamp: timestamp, shift: shift, command: command)
    }
    @discardableResult
    func drag(_ lease: Lease, timestamp: Double, now: Double,
                       shift: Bool, command: Bool) -> PressureOutput {
        guard validClock(now, lease: lease) else { return output }
        return bridge.drag(now: now, eventTimestamp: timestamp, shift: shift, command: command)
    }
    @discardableResult
    func tick(_ lease: Lease, now: Double) -> PressureOutput {
        guard validClock(now, lease: lease) else { return output }
        return bridge.tick(now: now)
    }
}
