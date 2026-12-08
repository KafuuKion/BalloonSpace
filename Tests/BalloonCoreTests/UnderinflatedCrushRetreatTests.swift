import Testing
import Foundation
@testable import BalloonCore

/// Underinflated crush retreat guard (`SoftBalloon.standardAreaDeficit`):
///
/// An underinflated body's equilibrium area (`targetArea`) is already smaller than `standardArea`.
/// Comparing `area` against `standardArea` reported a >45% "deficit" even without compression,
/// causing an underinflated balloon resting against a stationary window to falsely trigger crush
/// retreat after `crushRetreatDelay` (3 s). Measuring against `max(deflatedArea, min(standardArea, targetArea))`
/// prevents false crush retreat when uncompressed, while preserving genuine crush retreat when
/// a standard-inflated body is compressed past `areaDeficitThreshold`.
@Suite(.serialized) final class UnderinflatedCrushRetreatTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    private let dt = 1.0 / 60.0

    @Test func underinflatedBodyUnderStationaryWindowDoesNotTriggerCrushRetreat() throws {
        var s = PhysicsSettings()
        s.gravity = PhysicsConstants.standardGravity
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        let p = try ProductionWorld(s, seed: 20260918, display: Self.display)
        let id = try p.spawn(.round, at: Vector2(x: 1.2, y: 0.45))
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<30 { try p.step() }

        // Deflate to empty, then give 2 small air puffs (well below standard inflation).
        try p.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
        for _ in 0..<90 { try p.step() }
        for _ in 0..<2 {
            try p.step([.setNextGas(species: .air), .inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<60 { try p.step() }
        }
        for _ in 0..<60 { try p.step() }

        let bodyBefore = try p.body(id)
        let snapBefore = try #require(try p.step().balloons.first { $0.id == id })
        try #require(snapBefore.fillRatio < 0.5, "expected underinflated round, got fillRatio \(snapBefore.fillRatio)")
        let box = bodyBefore.solverBoundingBox

        // Stationary window touching the top of the underinflated body without compressing it:
        // overlaps ~22% of the expanded bounding box (below newWindowRetreatMinOverlap 0.30)
        // and >25% of the rest release box (so crushRetreatHold would hold if deficit exceeded threshold).
        let window = WindowObstacle(
            id: 501,
            frame: BoardRect(x: box.minX - 0.15, y: box.maxY - 0.015, width: box.width + 0.30, height: 0.25),
            previousFrame: nil,
            velocity: .zero,
            layer: .normal,
            cornerRadius: 0
        )
        var interp = WindowFrameInterpolator()
        for frame in 0..<240 {
            let t = Double(frame + 1) * dt
            var w = window
            if frame > 0 { w.previousFrame = window.frame }
            let obs = interp.step(raw: p.obstacles([w], timestamp: t), dt: dt)
            let snap = try p.step([], obs)
            let b = try #require(snap.balloons.first { $0.id == id })
            #expect(b.layer == .normal, "underinflated uncompressed balloon retreated at frame \(frame)")
        }
        let bodyAfter = try p.body(id)
        #expect(bodyAfter.standardAreaDeficit() < s.areaDeficitThreshold,
                "uncompressed underinflated deficit \(bodyAfter.standardAreaDeficit()) exceeded threshold")
        #expect(p.world.retreatState(of: id)?.isRetreated == false)
    }

    @Test func standardInflatedBodyCompressedPastThresholdStillTriggersCrushRetreat() throws {
        // Test 1 already exercises `crushRetreatNeedsWindowHold = 2`; disable the overlap-hold gate here
        // so Test 2 isolates `standardAreaDeficit()` compression + `crushRetreatDelay` (3 s) on a flat press.
        let savedHold = PhysicsWorld.crushRetreatNeedsWindowHold
        PhysicsWorld.crushRetreatNeedsWindowHold = 0
        defer { PhysicsWorld.crushRetreatNeedsWindowHold = savedHold }
        var s = PhysicsSettings()
        s.gravity = PhysicsConstants.standardGravity
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        // Disable squeeze/pinch paths so only genuine crush retreat can trigger.
        s.maxSqueezeSlider = 100
        let p = try ProductionWorld(s, seed: 20260918, display: Self.display)
        let id = try p.spawn(.round, at: Vector2(x: 1.2, y: 0.45))
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<120 { try p.step() }

        let box = try p.body(id).solverBoundingBox
        let winW = Self.display.frame.width
        let winH = box.height * 0.65
        let winX = Self.display.frame.minX
        func topWindowRect(_ bottomY: Double) -> BoardRect {
            BoardRect(x: winX, y: bottomY, width: winW, height: winH)
        }

        // Start clear above the floor-resting balloon, lower slowly to compress against the floor,
        // then hold > 3 s (crushRetreatDelay).
        let yStart = box.maxY + 0.02
        let yEnd = Self.display.frame.minY + 0.065
        let closeFrames = 140
        var ys: [Double] = Array(repeating: yStart, count: 10)
        for k in 1...closeFrames {
            ys.append(yStart + (yEnd - yStart) * Double(k) / Double(closeFrames))
        }
        ys += Array(repeating: yEnd, count: 240)

        var interp = WindowFrameInterpolator()
        var retreatedByCrush = false
        var peakDeficit = 0.0
        for (k, y) in ys.enumerated() {
            let t = Double(k + 1) * dt
            let cur = topWindowRect(y)
            let prev = k > 0 ? topWindowRect(ys[k - 1]) : nil
            let raw = WindowObstacle(
                id: 600,
                frame: cur,
                previousFrame: prev,
                velocity: prev.map { (cur.center - $0.center) * (1.0 / dt) } ?? .zero,
                layer: .normal,
                cornerRadius: 0
            )
            let obs = interp.step(raw: p.obstacles([raw], timestamp: t), dt: dt)
            let snap: WorldSnapshot
            do {
                snap = try p.step([], obs)
            } catch {
                let r = p.world.recoverRefusedFrame(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
                snap = try #require(r.frame?.metadata)
            }
            if let body = p.world.body(of: id) {
                peakDeficit = max(peakDeficit, body.standardAreaDeficit())
            }
            if let state = p.world.retreatState(of: id), state.isRetreated {
                if state.isCrushed {
                    retreatedByCrush = true
                    #expect(snap.balloons.first { $0.id == id }?.layer != .normal)
                    break
                } else {
                    Issue.record("retreated early at frame \(k): covered=\(state.isCovered) crowded=\(state.isCrowded) layer=\(String(describing: snap.balloons.first { $0.id == id }?.layer)) deficit=\(bodyDeficitInfo(p, id))")
                    break
                }
            }
        }
        func bodyDeficitInfo(_ world: ProductionWorld, _ id: BalloonID) -> String {
            guard let b = world.world.body(of: id) else { return "nil" }
            return String(format: "%.3f", b.standardAreaDeficit())
        }
        #expect(peakDeficit >= s.areaDeficitThreshold, "expected compression past threshold, peak deficit \(peakDeficit)")
        #expect(retreatedByCrush, "standard-inflated body compressed past threshold should trigger crush retreat (peakDeficit=\(peakDeficit), finalState=\(String(describing: p.world.retreatState(of: id))))")
    }
}
