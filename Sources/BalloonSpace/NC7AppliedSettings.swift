import Foundation
import BalloonCore

/// Immutable source for one settings command. This proves command application,
/// not that independently sampled timing, display, or rendering inputs match.
/// The producer must also compare the stepped world's actual settings to physics.
struct NC7AppliedSettings {
    let settings: AppSettings
    let physics: PhysicsSettings

    init(settings: AppSettings) {
        self.settings = settings
        self.physics = Self.physics(settings)
    }

    /// Never reconstruct provenance from a later live SettingsStore read.
    /// An unrecognized final settings command invalidates the previous stamp.
    static func lastAcceptedSettings(commands: [WorldCommand], envelope: NC7AppliedSettings?,
                                     previous: AppSettings?) -> AppSettings? {
        for command in commands.reversed() {
            if case let .applySettings(actual) = command {
                guard let envelope, actual == envelope.physics else { return nil }
                return envelope.settings
            }
        }
        return previous
    }

    static func physics(_ s: AppSettings) -> PhysicsSettings {
        var p = PhysicsSettings()
        p.ambientPressure = s.ambientPressure
        p.ambientMedium = s.ambientMedium
        p.gravity = s.gravity
        p.softness = s.softness
        p.timeScale = s.timeScalePercent / 100.0
        p.majorChangeTransitionDuration = s.majorChangeTransitionSeconds
        p.singlePuffSmoothingDuration = s.singlePuffSmoothingSeconds
        p.allowOverInflation = s.allowOverInflation
        // 关掉恢复时映射成0（世界那边的口径就是「0表示不恢复」），需求方2026-09-17需求3之三
        p.overInflationRecoverySlider = s.overInflationRecoveryEnabled
            ? recoverySlider(seconds: s.overInflationRecoverySeconds) : 0
        p.overInflationRecoveryLocation = s.overInflationRecoveryLocation
        p.singleInflateVolume = s.singleInflateVolumeML * 1e-6
        p.singleDeflateVolume = s.singleDeflateVolumeML * 1e-6
        p.inflatePlacement = s.inflatePlacement
        p.deflatePlacement = s.deflatePlacement
        p.skinLeakEnabled = s.skinLeakEnabled
        p.skinLeakRate = s.skinLeakRateML * 1e-6
        p.nozzleLeakEnabled = s.nozzleLeakEnabled
        p.nozzleLeakRate = s.nozzleLeakRateML * 1e-6
        p.autoInflatePlacement = s.autoInflatePlacement
        p.autoInflateRate = s.autoInflateRateML * 1e-6
        p.maxSqueezeSlider = s.maxSqueeze
        p.maxAreaDeficitSlider = s.maxAreaDeficit
        p.maxBalloonSqueezeSlider = s.maxBalloonSqueeze
        p.retreatCoverageThreshold = s.retreatCoverage / 100.0
        p.maxFrameDisplacement = s.maxFrameDisplacementMM * 1e-3
        p.retreatBehindEnabled = s.retreatBehindEnabled
        p.retreatBehindProbability = s.retreatBehindProbability
        p.retreatFrontEnabled = s.retreatFrontEnabled
        p.retreatFrontProbability = s.retreatFrontProbability
        p.maxBalloonCount = s.maxBalloonCount
        p.boundaryMode = s.mainDisplayOnly ? .hard : s.multiDisplayMode
        p.balloonFrictionSlider = s.balloonFriction
        p.windowFrictionSlider = s.windowFriction
        p.handRotationOptions = HandRotationOptions(allowRotationWhileMoving: s.allowRotationWhileMoving,
                                                    allowSpinWhileGrabbed: s.allowSpinWhileGrabbed)
        p.balloonSleepOptions = BalloonSleepOptions(enabled: s.balloonSleepEnabled,
                                                    stillSeconds: s.balloonSleepAfterSeconds)
        p.reduceSolverIterationsWhenOverloaded = s.reduceSolverIterationsWhenOverloaded
        p.autoTieOnInflate = s.autoTieOnInflate
        p.shapeSizeScale = s.shapeSizeScale
        p.shapeNeckSoftnessDefault = s.shapeNeckSoftnessDefault
        p.globalSizeScale = s.globalSizeScale
        p.latex = s.latex
        // 覆盖表只认内置五种（IF-5）：自定义气体的摩尔质量在`customGases`里，
        // 两边都写会让改过名的旧条目反过来盖住新定义
        let builtInIDs = Set(GasSpecies.builtInDefinitions.map { $0.id })
        p.gasMolarMass = s.gasMolarMassGramsPerMole
            .filter { builtInIDs.contains($0.key) }
            .compactMapValues { $0.isFinite && $0 > 0 ? $0 * 1e-3 : nil }
        p.customGases = s.customGases.map { $0.definition }
        p.surfaceForceNewtons = s.surfaceForceNewtons
        p.surfaceForceBoostMultiplier = s.surfaceForceBoostMultiplier
        p.surfaceForcePatchWidth = s.surfaceForcePatchWidthMM * 1e-3
        p.surfaceForceRampSeconds = s.surfaceForceRampSeconds
        p.surfaceForceMaxDepthFraction = s.surfaceForceMaxDepthFraction
        p.surfaceGestureStyle = s.surfaceGestureStyle
        return p
    }

    private static func recoverySlider(seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        return min(100.0 * 0.2 / seconds, 100)
    }
}
