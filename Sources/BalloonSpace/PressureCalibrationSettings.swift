import Foundation

/// Portable settings/view-model state; the caller owns serialized delivery.
/// `apply` is the existing host.configure(configuration, for: capturedCalibration)
/// closure, not another force sink. Nothing installs/enables itself at startup.
struct PressureCalibrationSettings {
    private(set) var configuration = PressureConfiguration()
    private(set) var draft: PressureCalibrationDraft
    private(set) var hasInstalledRange = false
    private var restoredRange: StageRange?
    var ordinary: Double? { draft.ordinary ?? restoredRange?.baseline }
    var comfortable: Double? { draft.comfortable ?? restoredRange?.saturation }
    enum Failure: Error { case calibrationRequired }

    init(profile: PressureProfile, preferredMode: PressureMode = .depthPress,
         initialConfiguration: PressureConfiguration? = nil) throws {
        draft = try PressureCalibrationDraft(profile: profile)
        if let initial = initialConfiguration {
            try initial.validate()
            var next = initial
            if let range = initial.ranges[profile.selectedStage] ?? initial.ranges.values.first {
                hasInstalledRange = true
                restoredRange = range
                let baseEvent = PressureEventValue(sequence: 0, scope: profile.scope, timestamp: 0,
                                                   pressure: range.baseline, stage: profile.selectedStage,
                                                   stageTransition: 0, behavior: profile.behavior)
                let firmEvent = PressureEventValue(sequence: 1, scope: profile.scope, timestamp: 0.001,
                                                   pressure: range.saturation, stage: profile.selectedStage,
                                                   stageTransition: 0, behavior: profile.behavior)
                try? draft.mark(.ordinaryClick, sample: baseEvent, now: 0.002, maximumAge: next.maxSampleAge, acceptedHeldState: true)
                try? draft.mark(.comfortablePress, sample: firmEvent, now: 0.002, maximumAge: next.maxSampleAge, acceptedHeldState: true)
            } else {
                next.enabled = false
            }
            configuration = next
        } else {
            configuration.mode = preferredMode
        }
    }
    mutating func mark(_ kind: PressureCalibrationDraft.Mark, sample: PressureEventValue,
                       now: Double, acceptedHeldState: Bool = false) throws {
        // Editing a draft does not change the currently installed mapping.
        try draft.mark(kind, sample: sample, now: now, maximumAge: configuration.maxSampleAge, acceptedHeldState: acceptedHeldState)
    }
    mutating func install(hysteresis: Double,
                          apply: (PressureConfiguration) throws -> Void) throws {
        let candidate = try draft.configuration(from: configuration, hysteresis: hysteresis)
        try apply(candidate)
        configuration = candidate
        hasInstalledRange = true
    }
    mutating func selectMode(_ mode: PressureMode,
                            apply: (PressureConfiguration) throws -> Void) throws {
        var candidate = configuration; candidate.mode = mode
        try apply(candidate)
        configuration = candidate
    }
    mutating func setMultiplier(_ multiplier: Double,
                                apply: (PressureConfiguration) throws -> Void) throws {
        var candidate = configuration
        candidate.multiplier = multiplier
        try apply(candidate)
        configuration = candidate
    }

    mutating func setEnabled(_ enabled: Bool,
                            apply: (PressureConfiguration) throws -> Void) throws {
        if enabled && !hasInstalledRange { throw Failure.calibrationRequired }
        var candidate = configuration; candidate.enabled = enabled
        try apply(candidate)
        configuration = candidate
    }
    /// After real host/profile invalidation, discard this model and construct a
    /// new one from a new validated profile. Persisting a mode preference must
    /// never persist a process-local calibration or enabled authority.
}
