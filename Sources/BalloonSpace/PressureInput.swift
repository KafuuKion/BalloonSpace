import Foundation

// Pure relative-signal proposal. No AppKit, mouse event synthesis or physical units.
enum PressureMode: String, Codable { case depthPress, amplify }
struct StageRange: Equatable, Codable {
    let baseline: Double
    let saturation: Double
    let hysteresis: Double
}
struct PressureConfiguration: Equatable {
    static let multiplierRange: ClosedRange<Double> = 0...16
    var enabled = false // Current project default: OFF; only explicit opt-in enables.
    var mode: PressureMode = .depthPress
    var ranges: [Int: StageRange] = [:] // No invented device calibration.
    var multiplier: Double = 1
    var outputCeiling: Double = 1 // Relative application envelope, NOT hardware safety.
    var slewPerSecond: Double = 4
    var maxSampleAge: Double = 0.15
    func validate() throws {
        guard multiplier.isFinite, Self.multiplierRange.contains(multiplier),
              outputCeiling.isFinite, (0...16).contains(outputCeiling),
              slewPerSecond.isFinite, (0.01...100).contains(slewPerSecond),
              maxSampleAge.isFinite, (0.01...1).contains(maxSampleAge),
              ranges.allSatisfy({ stage, r in
                  stage > 0 && r.baseline.isFinite && r.saturation.isFinite &&
                  r.hysteresis.isFinite && r.baseline >= 0 &&
                  r.saturation > r.baseline && r.hysteresis > 0 &&
                  r.hysteresis < r.saturation - r.baseline
              }) else { throw PressureError.invalidConfiguration }
    }
}
enum PressureError: Error { case invalidConfiguration }
struct PressureSample {
    let relativePressure: Double
    let stage: Int
    let age: Double
    let supported: Bool
    let gestureID: UInt64 // Adapter binds to the existing mouse sequence.
}
struct PressureOutput {
    var depth = 0.0 // Positive into screen; negative out. Not a Newton value.
    var grabMultiplier = 1.0
    var commandPullMultiplier = 1.0
    var armed = false
    var requestedMode: PressureMode = .depthPress
    var appliedMode: PressureMode = .depthPress
}
struct PressureInput {
    private(set) var configuration: PressureConfiguration
    private var gestureID: UInt64?
    private var stage: Int?
    private var armed = false
    private var depth = 0.0
    private var boost = 0.0
    private var appliedMode: PressureMode
    private var lastSample: PressureSample?
    private var lastCommand = false
    var output: PressureOutput {
        PressureOutput(depth: depth, grabMultiplier: 1 + boost,
                       commandPullMultiplier: lastCommand ? 1 + boost : 1,
                       armed: armed, requestedMode: configuration.mode, appliedMode: appliedMode)
    }
    init(_ configuration: PressureConfiguration) throws {
        try configuration.validate(); self.configuration = configuration
        appliedMode = configuration.mode
    }
    // Return current clamped demand immediately, even without another pressure event.
    // Mapping edits are targets; outputCeiling is the hard bound. Failed edits are atomic.
    @discardableResult
    mutating func configure(_ value: PressureConfiguration) throws -> PressureOutput {
        try value.validate()
        if value == configuration { return output }
        let rangesChanged = value.ranges != configuration.ranges
        configuration = value
        if !value.enabled { clearSignal(); return output }
        depth = min(value.outputCeiling, max(-value.outputCeiling, depth))
        boost = min(value.outputCeiling, boost)
        if rangesChanged { armed = false }
        if let sample = lastSample {
            // This is an already admitted held state, not a new transport sample.
            // Bridge admission still enforces maxSampleAge for incoming signals.
            guard let range = value.ranges[sample.stage],
                  sample.relativePressure > range.baseline else {
                clearSignal(); return output
            }
            if sample.relativePressure >= range.baseline + range.hysteresis { armed = true }
        }
        return output
    }
    mutating func begin(_ id: UInt64) {
        if gestureID != id { end(); gestureID = id }
    }
    mutating func end() {
        gestureID = nil; clearSignal()
    }
    private mutating func clearSignal() {
        stage = nil; armed = false; depth = 0; boost = 0
        appliedMode = configuration.mode; lastSample = nil; lastCommand = false
    }
    // Mapping of an already admitted gesture state. Arrival age belongs to the
    // bridge; an unchanged held state does not require device heartbeat events.
    mutating func update(_ sample: PressureSample, dt: Double,
                         shift: Bool, command: Bool) -> PressureOutput {
        let c = configuration
        guard c.enabled, gestureID == sample.gestureID, gestureID != nil,
              sample.supported, sample.relativePressure.isFinite,
              sample.relativePressure >= 0, sample.age.isFinite,
              sample.age >= 0, dt.isFinite,
              (0...0.1).contains(dt), let r = c.ranges[sample.stage] else {
            clearSignal(); return output
        }
        lastSample = sample; lastCommand = command
        // Never concatenate stage + pressure: each stage needs its own measured range.
        if stage != sample.stage { stage = sample.stage; armed = false }
        let p = sample.relativePressure
        if p <= r.baseline {
            clearSignal(); return output
        }
        if p >= r.baseline + r.hysteresis { armed = true }
        let x = min(1, max(0, (p - r.baseline) / (r.saturation - r.baseline)))
        let envelope = min(c.outputCeiling, c.multiplier * x * x * (3 - 2*x))
        let amount = armed ? envelope : 0
        let step = c.slewPerSecond * dt
        func approach(_ current: Double, _ target: Double) -> Double {
            current + min(step, max(-step, target - current))
        }
        if appliedMode != c.mode {
            // Zero bridge: only the outgoing mode can act while it decays.
            // Repeated toggles keep only the latest request; no queue or crossfade.
            depth = approach(depth, 0)
            boost = approach(boost, 0)
            if depth == 0 && boost == 0 { appliedMode = c.mode }
        } else if appliedMode == .depthPress {
            depth = approach(depth, shift ? -amount : amount)
            boost = 0
        } else {
            depth = 0
            boost = approach(boost, amount)
        }
        // Explicit safety priority: the hard application ceiling is instantaneous.
        // Ordinary response-range/gain edits change targets and may decay within it.
        depth = min(c.outputCeiling, max(-c.outputCeiling, depth))
        boost = min(c.outputCeiling, max(0, boost))
        return output
    }
}
