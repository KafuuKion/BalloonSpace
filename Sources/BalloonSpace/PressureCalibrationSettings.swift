import Foundation

/// Portable settings/view-model state; the caller owns serialized delivery.
/// `apply` is the existing host.configure(configuration, for: capturedCalibration)
/// closure, not another force sink. Nothing installs/enables itself at startup.
struct PressureCalibrationSettings {
    private(set) var configuration = PressureConfiguration()
    private(set) var draft: PressureCalibrationDraft
    private(set) var hasInstalledRange = false
    enum Failure: Error { case calibrationRequired }

    init(profile: PressureProfile, preferredMode: PressureMode = .depthPress) throws {
        configuration.mode = preferredMode
        draft = try PressureCalibrationDraft(profile: profile)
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
