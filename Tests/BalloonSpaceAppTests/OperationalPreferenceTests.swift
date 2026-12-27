import Foundation
import Testing
import BalloonCore
@testable import BalloonSpace

@Suite struct OperationalPreferenceTests {
    @Test func withdrawingAStationaryPressUsesTheLatestTrackerInterval() throws {
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2, height: 1))
        let dt = 1.0 / 60.0
        let pressed = BoardRect(x: 0.5, y: 0.12, width: 1, height: 0.6)
        let released = BoardRect(x: 0.5, y: 0.60, width: 1, height: 0.6)
        let fixed = WindowObstacle(id: 10, frame: BoardRect(x: 0, y: 0, width: 0.1, height: 0.1))
        let pressing = WindowObstacle(id: 11, frame: pressed, previousFrame: pressed)
        func sample(_ time: Double, _ windows: [WindowObstacle]) -> ObstacleSnapshot {
            ObstacleSnapshot(timestamp: time, displays: [display], windows: windows)
        }
        var interpolation = WindowFrameInterpolator()
        let lastPhysics = sample(2.0, [pressing, fixed])
        _ = interpolation.step(raw: lastPhysics, dt: dt)
        let stationary = sample(2.0 + 10 * dt, [fixed, pressing])
        let unchanged = R141OwnedPowerCadence.prepareWindowWake(from: lastPhysics, to: stationary,
                                                                interpolator: &interpolation)
        #expect(!unchanged)
        var resampled = pressing
        resampled.previousFrame = nil
        #expect(!R141OwnedPowerCadence.windowGeometryChanged([pressing], [resampled]))
        let withdrawn = WindowObstacle(id: 11, frame: released, previousFrame: pressed,
                                       velocity: Vector2(x: 0, y: (released.y - pressed.y) / dt))
        let current = sample(stationary.timestamp + dt, [fixed, withdrawn])
        let woke = R141OwnedPowerCadence.prepareWindowWake(from: stationary, to: current,
                                                           interpolator: &interpolation)
        #expect(woke)
        let first = interpolation.step(raw: current, dt: dt)
        let presented = try #require(first.windows.first { $0.id == 11 })
        #expect(presented.previousFrame == pressed)
        #expect(presented.frame == released)
        #expect(presented.velocity == withdrawn.velocity)
        #expect(R141OwnedPowerCadence.windowGeometryChanged([pressing], []))
    }

    @Test func commandLineBatchIsBoundedBeforeCreatingTheCommands() throws {
        let maximum = 9
        let arguments: [IPCValue?] = [nil, .number(0), .number(4), .number(20), .number(1e100)]
        let counts = try arguments.map {
            try IPCAddCount.resolve($0, maximum: maximum)
        }
        #expect(counts == [1, 0, 4, 9, 9])
        #expect(try IPCAddCount.resolve(nil, maximum: 0) == 0)
        #expect(try IPCAddCount.resolve(.number(3), maximum: 0) == 0)
        let fullWidth = try IPCAddCount.resolve(.string("４"), maximum: maximum)
        #expect(fullWidth == 4)
        for invalid in [IPCValue.number(-1.0), .number(0.25), .number(.infinity), .number(.nan), .bool(true)] {
            #expect(throws: (any Error).self) {
                try IPCAddCount.resolve(invalid, maximum: maximum)
            }
        }
    }

    @Test func ordinaryPreferencesReachRunningAndRestoredWorlds() throws {
        let initial = NC7StableValidation.defaults()
        var edited = initial
        edited.inflatePlacement = .cursor
        edited.deflatePlacement = .nozzleVent
        edited.autoInflatePlacement = .uniform
        edited.maxFrameDisplacementMM = 37
        edited.shapeNeckSoftnessDefault = Dictionary(uniqueKeysWithValues: BalloonShape.allCases.map { ($0.rawValue, 72.0) })
        edited.autoInflateToMax = false
        edited.balloonSleepEnabled = false
        edited.balloonSleepAfterSeconds = 1.5
        edited.allowRotationWhileMoving = false
        let saved = try NC7StableValidation.validatedSettings(NC7StableValidation.json(edited))
        let running = R141OwnedSession.applyingPreferenceEdits(saved, replacing: initial, to: NC7AppliedSettings.physics(initial))
        #expect(running == NC7AppliedSettings.physics(saved))
        #expect(running.inflatePlacement == .cursor)
        #expect(running.deflatePlacement == .nozzleVent)
        #expect(running.autoInflatePlacement == .uniform)
        #expect(!running.autoInflateToMax)
        #expect(abs(running.maxFrameDisplacement - 0.037) < 1e-12)
        #expect(!running.effectiveBalloonSleepOptions.enabled && running.effectiveBalloonSleepOptions.stillSeconds == 1.5)
        #expect(!running.effectiveHandRotationOptions.allowRotationWhileMoving)
        for shape in BalloonShape.allCases {
            #expect(running.neckSoftnessDefault(for: shape.rawValue) == 72)
        }
        let reset = R141OwnedSession.applyingPreferenceEdits(initial, replacing: saved, to: running)
        #expect(reset == NC7AppliedSettings.physics(initial))
    }
}
