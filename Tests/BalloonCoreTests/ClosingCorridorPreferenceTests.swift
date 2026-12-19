import Foundation
import Testing
@testable import BalloonCore

/// Unlike a short pressing window, these full-height windows rule out both exits.
@Suite(.serialized) struct ClosingCorridorPreferenceTests {
    private struct Outcome {
        var changedLayer = false
        var stayedThroughBriefPress = true
        var squeezedOnNormalLayer = false
        var crossedOldFixedPerimeterBound = false
    }

    private func exercise(threshold: Double, closeFully: Bool = false) throws -> Outcome {
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.maxSqueezeSlider = threshold
        settings.maxAreaDeficitSlider = 100   // isolate the user's independent width setting
        let p = try ProductionWorld(settings, seed: 1, display: display)
        let id = try p.spawn(.round, at: display.frame.center)
        for _ in 0..<20 { try p.step() }
        let body = try p.body(id)
        let free = body.solverBoundingBox
        let target = body.regions.filter { !$0.isThroat }.reduce(0.0) { $0 + ($1.targetArea ?? $1.area) }
        var previous: [BoardRect] = []
        var interpolation = WindowFrameInterpolator()
        var outcome = Outcome()
        var time = 0.0
        func step(gap: Double, brief: Bool) throws {
            let rects = [BoardRect(x: free.center.x - gap / 2 - 0.3, y: 0, width: 0.3, height: 1.6),
                         BoardRect(x: free.center.x + gap / 2, y: 0, width: 0.3, height: 1.6)]
            let windows = rects.indices.map { i -> WindowObstacle in
                let old = previous.isEmpty ? nil : previous[i]
                let vx = (rects[i].x - (old?.x ?? rects[i].x)) / p.dt
                return WindowObstacle(id: 20 + i, frame: rects[i], previousFrame: old, velocity: Vector2(x: vx, y: 0))
            }
            previous = rects
            time += p.dt
            let sample = interpolation.step(raw: p.obstacles(windows, timestamp: time), dt: p.dt)
            // Confirm that this fixture actually reaches a squeeze the former
            // fixed-perimeter assumption would have called impossible.
            let outline = body.positions
            let perimeter = outline.indices.reduce(0.0) { $0 + outline[$1].distance(to: outline[body.nextVertex[$1]]) }
            let width = min(gap, perimeter / .pi)
            let capacity = width * (perimeter * 0.5 - .pi * width * 0.25)
            let snap = try p.step([], sample)
            let ball = try #require(snap.balloons.first)
            if ball.layer != .normal {
                outcome.changedLayer = true
                if brief { outcome.stayedThroughBriefPress = false }
            } else if gap < free.width * 0.5 && body.solverBoundingBox.width < free.width * 0.6 {
                outcome.squeezedOnNormalLayer = true
                if capacity < target { outcome.crossedOldFixedPerimeterBound = true }
            }
        }
        let open = free.width + 0.04
        for _ in 0..<10 { try step(gap: open, brief: true) }
        let end = free.width * 0.38
        for i in 1...9 { try step(gap: open + (end - open) * Double(i) / 9, brief: true) }
        if closeFully {
            try step(gap: 0, brief: false)
        } else {
            for _ in 0..<18 { try step(gap: end, brief: false) }
        }
        return outcome
    }

    @Test func pressureCanLengthenTheMembraneWithoutForcingAnEarlyRetreat() throws {
        let allowed = try exercise(threshold: 90)
        #expect(allowed.squeezedOnNormalLayer)
        #expect(allowed.crossedOldFixedPerimeterBound)
        #expect(!allowed.changedLayer)
        let normal = try exercise(threshold: 50)
        #expect(normal.stayedThroughBriefPress)
        #expect(normal.changedLayer)
    }

    @Test func anAlreadyPinchedBalloonStillEscapesAnAbruptlyClosedSlit() throws {
        let result = try exercise(threshold: 90, closeFully: true)
        #expect(result.stayedThroughBriefPress)
        #expect(result.changedLayer)
    }
}
