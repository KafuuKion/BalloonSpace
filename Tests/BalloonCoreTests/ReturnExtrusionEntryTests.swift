import Testing
import Foundation
@testable import BalloonCore

/// The normal-layer entry of `PhysicsWorld.retreatReturnExtrusion` must not run out on a longer frame while its speed
/// bound still holds a window correction back, R15 「退避恢复不把球突然弹开」 (audit BH, gap B).
///
/// A frame in which the bound held a correction back extends the entry by one frame of its own length
/// (`recordFrameEndLayer`) and the next `beginFrame` subtracts the next frame's length. A longer next frame (a
/// `timeScale` increase, a cadence switch from 60 to 30 Hz) used to end the entry with the cut still there: the ramp
/// went to 1, the bound to 0, and the whole remaining cut was pushed out in one frame (thread U: 46-181 mm). The bound
/// holding back is now carried into `beginFrame` (`returnExtrusionHeldBack`), which keeps the entry positive.
@Suite(.serialized) final class ReturnExtrusionEntryTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    private let dt = 1.0 / 60.0

    /// The bookkeeping alone, on a Round with no window: the entry state a held-back 60 Hz frame leaves (one frame of
    /// 1/60 s times 1.000001), then one frame of `next` seconds. Returns the entry left after it.
    private func entryAfter(next: Double, heldBack: Bool) throws -> Double {
        var s = PhysicsSettings()
        s.gravity = 0
        let p = try ProductionWorld(s, seed: 1, display: Self.display)
        let id = try p.spawn(.round, at: Vector2(x: 1.2, y: 0.8))
        try p.step()
        p.world.setReturnExtrusionEntryForTesting(id, remaining: dt * 1.000001, heldBack: heldBack)
        _ = try p.world.stepOwned(realElapsed: next, obstacles: p.obstacles(), commands: [], substepsPerFrame: p.substeps)
        return try #require(p.world.returnExtrusionEntry(of: id)).remaining
    }

    /// A held-back entry survives a frame twice as long; at the same frame length it keeps the hair the extension
    /// leaves (as before); not held back, the longer frame ends it (as before).
    @Test func heldBackEntrySurvivesALongerFrame() throws {
        let longer = try entryAfter(next: 2 * dt, heldBack: true)
        #expect(longer > 0, "entry ended on the longer frame")
        #expect(longer < 1e-6, "entry \(longer) s")
        let same = try entryAfter(next: dt, heldBack: true)
        #expect(same > 0 && same < 1e-6, "entry \(same) s")
        let notHeld = try entryAfter(next: 2 * dt, heldBack: false)
        #expect(notHeld == 0, "entry \(notHeld) s")
    }

    /// Two 0.3 m full-height windows close from both sides to a gap of a quarter of the balloon's width, hold 60 frames,
    /// then jump open to half its width (`RetreatReturnTests` "squeezeStop"); the Round retreats and returns with the
    /// windows still cutting it, and the extrusion bound paces the push-out.
    private static func squeezeStop(_ box: BoardRect) -> [[BoardRect]] {
        func r(_ gap: Double) -> [BoardRect] {
            [BoardRect(x: box.center.x - gap / 2 - 0.3, y: box.minY - 0.05, width: 0.3, height: box.height + 0.1),
             BoardRect(x: box.center.x + gap / 2, y: box.minY - 0.05, width: 0.3, height: box.height + 0.1)]
        }
        let g0 = box.width + 0.04, g1 = 0.25 * box.width
        let n = Int(((g0 - g1) / 0.04).rounded(.up))
        var out = Array(repeating: r(g0), count: 10)
        out += (1...n).map { r(g0 + (g1 - g0) * Double($0) / Double(n)) }
        out += Array(repeating: r(g1), count: 60)
        return out + Array(repeating: r(0.5 * box.width), count: 150)
    }

    /// After the return, at the first 60 Hz frame whose bound held a correction back and whose entry would not outlast a
    /// 1/30 s frame, one 1/30 s frame (the 60 -> 30 Hz cadence switch): the entry, and with it the bound, stays on.
    @Test func cappedReturnKeepsTheBoundThroughALongerFrame() throws {
        var s = PhysicsSettings()
        s.gravity = 0
        let p = try ProductionWorld(s, seed: 1, display: Self.display)
        var t = 0.0
        func obstacles(_ ws: [WindowObstacle]) -> ObstacleSnapshot {
            ObstacleSnapshot(timestamp: t, displays: [Self.display], windows: ws)
        }
        func windows(_ rects: [BoardRect], previous: [BoardRect]?, over seconds: Double) -> [WindowObstacle] {
            rects.enumerated().map { j, r -> WindowObstacle in
                let prev = previous.flatMap { j < $0.count ? $0[j] : nil }
                return WindowObstacle(id: 20 + j, frame: r, previousFrame: prev,
                                      velocity: prev.map { (r.center - $0.center) * (1 / seconds) } ?? .zero,
                                      layer: .normal, cornerRadius: 10 / 455.4)
            }
        }
        t += dt
        var f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]),
                                      commands: [p.birth(.round, at: Vector2(x: 1.2, y: 0.8))], substepsPerFrame: p.substeps)
        var guardCount = 0
        while f.metadata.balloons.isEmpty && guardCount < 30 {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
            guardCount += 1
        }
        let id = try #require(f.metadata.balloons.first?.id)
        for _ in 0..<20 {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
        }
        let i0 = try #require(f.metadata.balloons.firstIndex { $0.id == id })
        let settled = f.physicalBoundary(i0)
        let box = BoardRect(x: settled.map(\.x).min()!, y: settled.map(\.y).min()!,
                            width: settled.map(\.x).max()! - settled.map(\.x).min()!,
                            height: settled.map(\.y).max()! - settled.map(\.y).min()!)
        let samples = Self.squeezeStop(box)
        var interp = WindowFrameInterpolator()
        var left = false, returned = false, found: [BoardRect]? = nil
        for (k, rects) in samples.enumerated() {
            t += dt
            let obs = interp.step(raw: obstacles(windows(rects, previous: k > 0 ? samples[k - 1] : nil, over: dt)), dt: dt)
            var accepted = true
            do {
                f = try p.world.stepOwned(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
            } catch {
                let r = p.world.recoverRefusedFrame(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
                if let fr = r.frame { f = fr } else { accepted = false }
            }
            guard accepted, let b = f.metadata.balloons.first(where: { $0.id == id }) else { continue }
            if b.layer != .normal { left = true; returned = false; continue }
            if left { returned = true }
            guard returned, let entry = p.world.returnExtrusionEntry(of: id) else { continue }
            if entry.heldBack && entry.remaining < 2 * dt { found = rects; break }
        }
        let rects = try #require(found, "after the return the bound never held back with the entry under 1/30 s left")
        // The windows stay where they are; the frame is 1/30 s long.
        t += 2 * dt
        let obs = interp.step(raw: obstacles(windows(rects, previous: rects, over: 2 * dt)), dt: 2 * dt)
        f = try p.world.stepOwned(realElapsed: 2 * dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
        let b = try #require(f.metadata.balloons.first { $0.id == id })
        #expect(b.layer == .normal)
        let entry = try #require(p.world.returnExtrusionEntry(of: id))
        #expect(entry.remaining > 0, "the entry ended on the longer frame (held back \(entry.heldBack))")
    }
}
