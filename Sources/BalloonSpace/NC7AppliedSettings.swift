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

    static func physics(_ s: AppSettings, over project: PhysicsSettings = PhysicsSettings(),
                        replacing previous: PhysicsSettings? = nil) -> PhysicsSettings {
        var p = project
        func set<Value: Equatable>(_ key: WritableKeyPath<PhysicsSettings, Value>, _ value: Value) {
            if let previous, previous[keyPath: key] == value { return }
            p[keyPath: key] = value
        }
        func setEntries(_ key: WritableKeyPath<PhysicsSettings, [String: Double]>, _ values: [String: Double]) {
            guard let previous else { p[keyPath: key] = values; return }
            let original = previous[keyPath: key]
            for id in Set(original.keys).union(values.keys) where original[id] != values[id] {
                p[keyPath: key][id] = values[id]
            }
        }
        set(\.ambientPressure, s.ambientPressure)
        set(\.ambientMedium, s.ambientMedium)
        set(\.gravity, s.gravity)
        set(\.softness, s.softness)
        set(\.timeScale, s.timeScalePercent / 100.0)
        set(\.majorChangeTransitionDuration, s.majorChangeTransitionSeconds)
        set(\.singlePuffSmoothingDuration, s.singlePuffSmoothingSeconds)
        set(\.allowOverInflation, s.allowOverInflation)
        // 关掉恢复时映射成0（世界那边的口径就是「0表示不恢复」），需求方2026-09-17需求3之三
        set(\.overInflationRecoverySlider, s.overInflationRecoveryEnabled
            ? recoverySlider(seconds: s.overInflationRecoverySeconds) : 0)
        set(\.overInflationRecoveryLocation, s.overInflationRecoveryLocation)
        set(\.singleInflateVolume, s.singleInflateVolumeML * 1e-6)
        set(\.singleDeflateVolume, s.singleDeflateVolumeML * 1e-6)
        set(\.inflatePlacement, s.inflatePlacement)
        set(\.deflatePlacement, s.deflatePlacement)
        set(\.skinLeakEnabled, s.skinLeakEnabled)
        set(\.skinLeakRate, s.skinLeakRateML * 1e-6)
        set(\.nozzleLeakEnabled, s.nozzleLeakEnabled)
        set(\.nozzleLeakRate, s.nozzleLeakRateML * 1e-6)
        set(\.autoInflatePlacement, s.autoInflatePlacement)
        set(\.autoInflateRate, s.autoInflateRateML * 1e-6)
        set(\.continuousInflationMaxMultiplier, s.continuousInflationMaxMultiplier)
        set(\.autoInflateToMax, s.autoInflateToMax)
        set(\.maxSqueezeSlider, s.maxSqueeze)
        set(\.maxAreaDeficitSlider, s.maxAreaDeficit)
        set(\.maxBalloonSqueezeSlider, s.maxBalloonSqueeze)
        set(\.retreatCoverageThreshold, s.retreatCoverage / 100.0)
        set(\.maxFrameDisplacement, s.maxFrameDisplacementMM * 1e-3)
        set(\.retreatBehindEnabled, s.retreatBehindEnabled)
        set(\.retreatBehindProbability, s.retreatBehindProbability)
        set(\.retreatFrontEnabled, s.retreatFrontEnabled)
        set(\.retreatFrontProbability, s.retreatFrontProbability)
        set(\.maxBalloonCount, s.maxBalloonCount)
        set(\.boundaryMode, s.mainDisplayOnly ? .hard : s.multiDisplayMode)
        set(\.balloonFrictionSlider, s.balloonFriction)
        set(\.windowFrictionSlider, s.windowFriction)
        var rotation = p.effectiveHandRotationOptions
        let previousRotation = previous?.effectiveHandRotationOptions
        if previousRotation?.allowRotationWhileMoving != s.allowRotationWhileMoving {
            rotation.allowRotationWhileMoving = s.allowRotationWhileMoving
            p.handRotationOptions = rotation
        }
        if previousRotation?.allowSpinWhileGrabbed != s.allowSpinWhileGrabbed {
            rotation.allowSpinWhileGrabbed = s.allowSpinWhileGrabbed
            p.handRotationOptions = rotation
        }
        var sleep = p.effectiveBalloonSleepOptions
        let previousSleep = previous?.effectiveBalloonSleepOptions
        if previousSleep?.enabled != s.balloonSleepEnabled {
            sleep.enabled = s.balloonSleepEnabled
            p.balloonSleepOptions = sleep
        }
        if previousSleep?.stillSeconds != s.balloonSleepAfterSeconds {
            sleep.stillSeconds = s.balloonSleepAfterSeconds
            p.balloonSleepOptions = sleep
        }
        set(\.autoTieOnInflate, s.autoTieOnInflate)
        setEntries(\.shapeSizeScale, s.shapeSizeScale)
        setEntries(\.shapeNeckSoftnessDefault, s.shapeNeckSoftnessDefault)
        set(\.globalSizeScale, s.globalSizeScale)
        set(\.latex.flatBodyWidth, s.latex.flatBodyWidth)
        set(\.latex.flatBodyLength, s.latex.flatBodyLength)
        set(\.latex.flatTotalLength, s.latex.flatTotalLength)
        set(\.latex.flatNeckWidth, s.latex.flatNeckWidth)
        set(\.latex.standardBodyWidth, s.latex.standardBodyWidth)
        set(\.latex.maxBodyWidth, s.latex.maxBodyWidth)
        set(\.latex.latexDensity, s.latex.latexDensity)
        set(\.latex.latexMass, s.latex.latexMass)
        set(\.latex.c1, s.latex.c1)
        set(\.latex.c2, s.latex.c2)
        set(\.latex.hardenExponent, s.latex.hardenExponent)
        let selectedCurve = s.materialCurves.selectedID.flatMap { id in
            s.materialCurves.configurations.first { $0.id == id }
        }
        set(\.latex.customCurve, selectedCurve)
        // 覆盖表只认内置五种（IF-5）：自定义气体的摩尔质量在`customGases`里，
        // 两边都写会让改过名的旧条目反过来盖住新定义
        let builtInIDs = Set(GasSpecies.builtInDefinitions.map { $0.id })
        setEntries(\.gasMolarMass, s.gasMolarMassGramsPerMole
            .filter { builtInIDs.contains($0.key) }
            .compactMapValues { $0.isFinite && $0 > 0 ? $0 * 1e-3 : nil })
        p.customGases = s.customGases.map { $0.definition }
        set(\.surfaceForceNewtons, s.surfaceForceNewtons)
        set(\.surfaceForceBoostMultiplier, s.surfaceForceBoostMultiplier)
        set(\.surfaceForcePatchWidth, s.surfaceForcePatchWidthMM * 1e-3)
        set(\.surfaceForceRampSeconds, s.surfaceForceRampSeconds)
        set(\.surfaceForceMaxDepthFraction, s.surfaceForceMaxDepthFraction)
        set(\.surfaceGestureStyle, s.surfaceGestureStyle)
        return p
    }

    private static func recoverySlider(seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        return min(100.0 * 0.2 / seconds, 100)
    }
}
