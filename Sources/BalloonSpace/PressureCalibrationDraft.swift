import Foundation

/// Explicit calibration measurements only. Never produces force, enables a
/// gesture, guesses Newtons, or reads/modifies the system click setting.
/// A future UI labels ordinaryClick and comfortablePress separately, and lets
/// the user inspect the resulting relative range before installing it.
struct PressureCalibrationDraft {
    enum Mark { case ordinaryClick, comfortablePress }
    enum Failure: Error { case invalidProfile, invalidSample, staleSample, wrongContext, missingMarks, overlappingRange }
    let profile: PressureProfile
    private(set) var ordinary: Double?
    private(set) var comfortable: Double?
    private var latestTimestamp: Double?

    init(profile: PressureProfile) throws {
        guard profile.behavior != .unavailable, (1...2).contains(profile.selectedStage),
              profile.selectedStage != 2 || profile.behavior == .deepClick || profile.behavior == .deepDrag else {
            throw Failure.invalidProfile
        }
        self.profile = profile
    }

    /// Called only when the user explicitly marks the currently displayed
    /// sample. Replacement marks are allowed; no hidden averaging or guessed
    /// threshold. Context changes require a new draft, not stage concatenation.
    mutating func mark(_ kind: Mark, sample: PressureEventValue, now: Double,
                       maximumAge: Double, acceptedHeldState: Bool = false) throws {
        guard sample.scope == profile.scope, sample.behavior == profile.behavior,
              sample.stage == profile.selectedStage else { throw Failure.wrongContext }
        guard sample.pressure.isFinite, (0...1).contains(sample.pressure),
              sample.timestamp.isFinite, sample.timestamp >= 0,
              sample.stageTransition.isFinite, (-1...1).contains(sample.stageTransition),
              now.isFinite, maximumAge.isFinite, maximumAge > 0 else { throw Failure.invalidSample }
        guard now >= sample.timestamp, acceptedHeldState || now - sample.timestamp <= maximumAge,
              latestTimestamp.map({ sample.timestamp > $0 }) ?? true else { throw Failure.staleSample }
        switch kind {
        case .ordinaryClick: ordinary = sample.pressure
        case .comfortablePress: comfortable = sample.pressure
        }
        latestTimestamp = sample.timestamp
    }

    /// Hysteresis is an explicit relative application choice, not a physical
    /// safety limit. Reuse the existing mapper's validation; do not invent a
    /// second set of numerical limits. The returned configuration stays OFF.
    func configuration(from settings: PressureConfiguration, hysteresis: Double) throws -> PressureConfiguration {
        guard let ordinary, let comfortable else { throw Failure.missingMarks }
        guard comfortable > ordinary else { throw Failure.overlappingRange }
        var result = settings
        result.enabled = false
        // Old ranges belong to a prior calibration, possibly another device.
        result.ranges = [profile.selectedStage: StageRange(baseline: ordinary,
                          saturation: comfortable, hysteresis: hysteresis)]
        try result.validate()
        return result
    }
}
