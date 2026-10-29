import Foundation

enum PressureBehaviorKind: Equatable { case click, generic, accelerator, deepClick, deepDrag, unavailable }
struct PressureProfile: Equatable {
    // App-owned calibration context, NOT NSEvent.deviceID (which is a tablet API).
    let scope: UInt64
    let behavior: PressureBehaviorKind
    var selectedStage = 1
}
struct PressureEventValue: Equatable {
    let sequence: UInt64
    let scope: UInt64
    let timestamp: Double
    let pressure: Double
    let stage: Int
    let stageTransition: Double
    let behavior: PressureBehaviorKind
}
struct RelativeBaselineCandidate {
    let scope: UInt64
    let behavior: PressureBehaviorKind
    let stage: Int
    let pressure: Double
    let timestamp: Double
    // Observation only: neither installed baseline nor physical safe force.
}
enum PressureBridgeError: Error { case invalidProfile, calibrationBindingRequired }

// Value-type serial state machine. The AppKit owner must confine it to the main actor.
struct PressureEventBridge {
    private var mapper: PressureInput
    private(set) var profile: PressureProfile?
    private var sequence: UInt64?
    private var scope: UInt64?
    private var sequenceStart = 0.0
    private var capable = false
    private var dragging = false
    private var latest: PressureEventValue?
    private var latestTimestamp: Double?
    private var lastObserved: PressureEventValue?
    private var terminalTimestamp: Double?
    private var modifierTimestamp: Double?
    private var lastNow: Double?
    private var shift = false
    private var command = false
    private(set) var stageTransition = 0.0 // Diagnostic/animation metadata only.
    // Original accepted pressure event time; ticks/modifiers never refresh it.
    var pressureSampleTimestamp: Double? { latest?.timestamp }
    var output: PressureOutput { mapper.output }
    var configuration: PressureConfiguration { mapper.configuration }
    init(_ config: PressureConfiguration = PressureConfiguration()) throws {
        mapper = try PressureInput(config)
    }
    mutating func installProfile(_ value: PressureProfile?) throws {
        if let value {
            guard value.behavior != .unavailable, (1...2).contains(value.selectedStage),
                  value.selectedStage != 2 || value.behavior == .deepClick || value.behavior == .deepDrag else {
                throw PressureBridgeError.invalidProfile
            }
        }
        if profile != value {
            cancel(); profile = value
            var unbound = mapper.configuration
            unbound.enabled = false; unbound.ranges = [:]
            _ = try mapper.configure(unbound)
        }
    }
    mutating func begin(sequence id: UInt64, scope: UInt64, hasPressureEvents: Bool,
                        timestamp: Double, now: Double, shift: Bool, command: Bool) {
        // Caller invokes only after ordinary left-grab/Command routing accepted the gesture.
        if sequence == id && self.scope == scope { return }
        cancel()
        guard now.isFinite, timestamp.isFinite, timestamp >= 0, now >= timestamp else { return }
        sequence = id; self.scope = scope; sequenceStart = timestamp
        capable = hasPressureEvents; lastNow = now
        self.shift = shift; self.command = command; modifierTimestamp = timestamp
        mapper.begin(id)
    }
    mutating func cancel() {
        mapper.end(); sequence = nil; scope = nil; latest = nil; latestTimestamp = nil
        capable = false; dragging = false; lastNow = nil; stageTransition = 0
        shift = false; command = false
        lastObserved = nil; terminalTimestamp = nil; modifierTimestamp = nil
    }
    private mutating func clearPressure() {
        latest = nil; stageTransition = 0
        mapper.end()
        if let sequence { mapper.begin(sequence) }
    }
    mutating func drag(now: Double, eventTimestamp: Double? = nil, shift: Bool, command: Bool) -> PressureOutput {
        dragging = true
        if profile?.behavior == .deepClick && latest?.stage == 2 { clearPressure() }
        return modifiers(now: now, eventTimestamp: eventTimestamp, shift: shift, command: command)
    }
    mutating func modifiers(now: Double, eventTimestamp: Double? = nil,
                            shift: Bool, command: Bool) -> PressureOutput {
        let timestamp = eventTimestamp ?? now
        if timestamp.isFinite, now.isFinite, timestamp >= sequenceStart,
           timestamp <= now, timestamp >= (modifierTimestamp ?? sequenceStart) {
            self.shift = shift; self.command = command; modifierTimestamp = timestamp
        }
        return tick(now: now)
    }
    mutating func receive(_ event: PressureEventValue, now: Double,
                          shift: Bool, command: Bool) -> PressureOutput {
        guard event.sequence == sequence, event.scope == scope else { return tick(now: now) }
        guard event.timestamp.isFinite, event.timestamp >= sequenceStart,
              now.isFinite, event.timestamp <= now else {
            clearPressure(); return tick(now: now)
        }
        // Late/duplicate events never refresh pressure freshness or reapply a step.
        if let stamp = latestTimestamp, event.timestamp < stamp { return tick(now: now) }
        if let terminal = terminalTimestamp, event.timestamp <= terminal { return tick(now: now) }
        if event == lastObserved { return tick(now: now) }
        latestTimestamp = event.timestamp
        lastObserved = event
        // Terminal stage wins ties; retain this watermark across all signal clears.
        if event.stage == 0 {
            terminalTimestamp = event.timestamp
            clearPressure(); return tick(now: now)
        }
        guard capable, let p = profile, p.scope == scope,
              event.behavior == p.behavior, event.behavior != .unavailable,
              event.pressure.isFinite, (0...1).contains(event.pressure),
              event.stageTransition.isFinite, (-1...1).contains(event.stageTransition),
              event.stage == p.selectedStage,
              !(dragging && p.behavior == .deepClick && event.stage == 2) else {
            clearPressure(); return tick(now: now)
        }
        // Only NEW incoming signals are subject to transport age. An accepted
        // pressure-change value remains the gesture state until changed/ended.
        guard now-event.timestamp <= mapper.configuration.maxSampleAge else { return tick(now:now) }
        // Pressure and modifier streams have independent time ordering.
        // Explicit modifier callbacks win equal-time ties. Rejected input never updates flags.
        if event.timestamp > (modifierTimestamp ?? sequenceStart) {
            self.shift = shift; self.command = command; modifierTimestamp = event.timestamp
        }
        latest = event; stageTransition = event.stageTransition
        return tick(now: now)
    }
    mutating func tick(now: Double) -> PressureOutput {
        guard now.isFinite, now >= 0 else { cancel(); return output }
        let dt = lastNow.map { now - $0 } ?? 0
        guard dt >= 0 else { cancel(); return output }
        lastNow = now
        guard let event = latest, let id = sequence,
              now >= event.timestamp else {
            clearPressure(); return output
        }
        return mapper.update(PressureSample(relativePressure: event.pressure, stage: event.stage,
                         age: now - event.timestamp, supported: capable, gestureID: id),
                         dt: min(dt,0.1), shift: shift, command: command)
    }
    mutating func configure(_ config: PressureConfiguration, forProfile binding: PressureProfile? = nil,
                            now: Double) throws -> PressureOutput {
        try config.validate() // Reject atomically before advancing existing state.
        let needsBinding = config.ranges != mapper.configuration.ranges ||
                           (config.enabled && !mapper.configuration.enabled)
        if needsBinding || binding != nil {
            guard let binding, binding == profile else { throw PressureBridgeError.calibrationBindingRequired }
        }
        _ = tick(now: now) // Advance accepted state; never invent a newer source timestamp.
        return try mapper.configure(config)
    }
    func captureBaseline(now: Double, explicitlyRequested: Bool) -> RelativeBaselineCandidate? {
        // Deliberate observation only. Must be reviewed, repeated/calibrated and installed separately.
        guard explicitlyRequested, capable, let p = profile, let e = latest,
              e.stage == p.selectedStage, e.scope == p.scope, now.isFinite,
              now >= e.timestamp, !dragging else { return nil }
        return RelativeBaselineCandidate(scope:e.scope,behavior:e.behavior,stage:e.stage,
                                         pressure:e.pressure,timestamp:e.timestamp)
    }
}
