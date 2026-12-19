import Testing
import Foundation
@testable import BalloonSpace

@Suite struct PressureAndSparkleSettingsTests {
    @Test func restoredCalibrationRequiresMatchingStage() throws {
        let profile = PressureProfile(scope: 7, behavior: .generic, selectedStage: 1)
        let range = StageRange(baseline: 0.2, saturation: 0.8, hysteresis: 0.03)
        var configuration = PressureConfiguration()
        configuration.enabled = true
        configuration.ranges = [2: range]
        var unmatched = try PressureCalibrationSettings(profile: profile, initialConfiguration: configuration)
        #expect(!unmatched.hasInstalledRange)
        #expect(!unmatched.configuration.enabled)
        #expect(unmatched.ordinary == nil)
        #expect(throws: PressureCalibrationSettings.Failure.self) {
            try unmatched.setEnabled(true) { _ in }
        }

        configuration.ranges[1] = range
        let matched = try PressureCalibrationSettings(profile: profile, initialConfiguration: configuration)
        #expect(matched.hasInstalledRange)
        #expect(matched.configuration.enabled)
        #expect(matched.ordinary == range.baseline)
        #expect(matched.comfortable == range.saturation)
    }
    @Test func persistedPressureCalibrationRoundTrip() throws {
        var settings = AppSettings()
        settings.pressureModePreference = .amplify
        settings.pressureCalibration = PersistedPressureCalibration(
            enabled: true,
            ranges: [
                1: StageRange(baseline: 0.12, saturation: 0.68, hysteresis: 0.028),
                2: StageRange(baseline: 0.25, saturation: 0.85, hysteresis: 0.03)
            ],
            multiplier: 3.5
        )
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded.pressureModePreference == .amplify)
        #expect(decoded.pressureCalibration == settings.pressureCalibration)
        #expect(decoded.pressureCalibration.enabled == true)
        #expect(decoded.pressureCalibration.ranges.count == 2)
        #expect(decoded.pressureCalibration.multiplier == 3.5)
    }

    @Test func invalidRangeStrippingAndMultiplierClamping() {
        var settings = AppSettings()
        settings.pressureCalibration = PersistedPressureCalibration(
            enabled: true,
            ranges: [
                0: StageRange(baseline: 0.1, saturation: 0.5, hysteresis: 0.02),       // stage <= 0
                1: StageRange(baseline: 0.15, saturation: 0.65, hysteresis: 0.025),    // valid
                2: StageRange(baseline: -0.1, saturation: 0.5, hysteresis: 0.02),      // negative baseline
                3: StageRange(baseline: 0.5, saturation: 0.5, hysteresis: 0.01),       // saturation <= baseline
                4: StageRange(baseline: 0.2, saturation: 0.6, hysteresis: 0.0),        // hysteresis <= 0
                5: StageRange(baseline: 0.2, saturation: 0.6, hysteresis: 0.4),        // hysteresis >= saturation - baseline
                6: StageRange(baseline: .nan, saturation: 0.6, hysteresis: 0.02),      // non-finite baseline
                7: StageRange(baseline: 0.2, saturation: .infinity, hysteresis: 0.02)  // non-finite saturation
            ],
            multiplier: 42.0
        )
        let clamped = settings.clamped()
        #expect(clamped.pressureCalibration.ranges == [
            1: StageRange(baseline: 0.15, saturation: 0.65, hysteresis: 0.025)
        ])
        #expect(clamped.pressureCalibration.enabled == true)
        #expect(clamped.pressureCalibration.multiplier == PressureConfiguration.multiplierRange.upperBound)

        var negativeMult = AppSettings()
        negativeMult.pressureCalibration.multiplier = -5.0
        #expect(negativeMult.clamped().pressureCalibration.multiplier == PressureConfiguration.multiplierRange.lowerBound)

        var nanMult = AppSettings()
        nanMult.pressureCalibration.multiplier = .nan
        #expect(nanMult.clamped().pressureCalibration.multiplier == 1.0)
    }

    @Test func emptyRangesForceEnabledFalse() {
        var empty = AppSettings()
        empty.pressureCalibration = PersistedPressureCalibration(enabled: true, ranges: [:], multiplier: 2.0)
        let clampedEmpty = empty.clamped()
        #expect(clampedEmpty.pressureCalibration.enabled == false)
        #expect(clampedEmpty.pressureCalibration.ranges.isEmpty)

        var allInvalid = AppSettings()
        allInvalid.pressureCalibration = PersistedPressureCalibration(
            enabled: true,
            ranges: [1: StageRange(baseline: 0.6, saturation: 0.4, hysteresis: 0.02)],
            multiplier: 1.5
        )
        let clampedInvalid = allInvalid.clamped()
        #expect(clampedInvalid.pressureCalibration.ranges.isEmpty)
        #expect(clampedInvalid.pressureCalibration.enabled == false)
    }

    @Test func legacyJSONDecodeFallsBackSafely() throws {
        let legacyJSON = Data(#"{"schemaVersion":10,"edrHighlightsEnabled":true}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        #expect(decoded.edrHighlightsEnabled == true)
        #expect(decoded.sparkleHighlightsEnabled == false)
        #expect(decoded.pressureCalibration == PersistedPressureCalibration())
        #expect(decoded.pressureCalibration.enabled == false)
        #expect(decoded.pressureCalibration.ranges.isEmpty)
        #expect(decoded.pressureCalibration.multiplier == 1.0)

        let partialCalibrationJSON = Data(#"{"pressureCalibration":{"enabled":true}}"#.utf8)
        let partial = try JSONDecoder().decode(AppSettings.self, from: partialCalibrationJSON)
        #expect(partial.pressureCalibration.ranges.isEmpty)
        #expect(partial.pressureCalibration.enabled == false)
        #expect(partial.pressureCalibration.multiplier == 1.0)
    }

    @Test func sparkleHighlightsPersistence() throws {
        var settings = AppSettings()
        settings.sparkleHighlightsEnabled = true
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        #expect(decoded.sparkleHighlightsEnabled == true)

        settings.sparkleHighlightsEnabled = false
        let encodedOff = try JSONEncoder().encode(settings)
        let decodedOff = try JSONDecoder().decode(AppSettings.self, from: encodedOff)
        #expect(decodedOff.sparkleHighlightsEnabled == false)
    }
}
