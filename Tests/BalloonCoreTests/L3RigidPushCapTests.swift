import Testing
import Foundation
@testable import BalloonCore

/// `PhysicsWorld.l3RigidPushCap` on the App's World (`ProductionWorld`), R15 「退避恢复不把球突然弹开」 (audit BH, gap A).
///
/// In L3 (a layer whose standard area fills over `l3FillFraction` of the display) walls and windows push a balloon out
/// as one disc (`pushOutRigid`). Off, the push translates the body by the whole disc penetration in one substep: a
/// window that appears over the ball's area centroid pushes it by its equivalent radius plus the depth at once. With
/// the option each push is at most max(`maxFrameDisplacement` / substeps, the window's own travel this substep), and
/// the rest follows in later substeps.
///
/// The scenario lowers this world's L3 fill fraction (`l3FillFractionForTesting`) so a single Round is in L3, with no
/// gravity and retreat off, and then a 6 cm static window appears inside its outline, 2 cm right of its area centroid
/// (so the disc's nearest window side is the left one). The measure is `l3RigidPushLargest`, the largest single disc push of each frame.
@Suite(.serialized) final class L3RigidPushCapTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    private let dt = 1.0 / 60.0

    private struct Outcome {
        /// Per accepted frame with the window: the largest single disc push (m).
        var pushes: [Double] = []
        /// Accepted frames with the window in which the normal layer was in L3.
        var l3Frames = 0
        var refused = 0
    }

    private func run(cap: Bool, frames: Int = 30) throws -> Outcome {
        let saved = PhysicsWorld.l3RigidPushCap
        PhysicsWorld.l3RigidPushCap = cap
        defer { PhysicsWorld.l3RigidPushCap = saved }
        var s = PhysicsSettings()
        s.gravity = 0
        s.retreatBehindEnabled = false
        s.retreatFrontEnabled = false
        let p = try ProductionWorld(s, seed: 1, display: Self.display)
        p.world.l3FillFractionForTesting = 0.001
        var t = 0.0
        func obstacles(_ ws: [WindowObstacle]) -> ObstacleSnapshot {
            ObstacleSnapshot(timestamp: t, displays: [Self.display], windows: ws)
        }
        t += dt
        var f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]),
                                      commands: [p.birth(.round, at: Vector2(x: 1.2, y: 0.8))],
                                      substepsPerFrame: p.substeps)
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
        let b0 = try #require(f.metadata.balloons.first { $0.id == id })
        let c = Vector2(x: Double(b0.areaCentroid.x), y: Double(b0.areaCentroid.y))
        let window = WindowObstacle(id: 20, frame: BoardRect(x: c.x - 0.02, y: c.y - 0.03, width: 0.06, height: 0.06),
                                    previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0)
        var out = Outcome()
        for k in 0..<frames {
            t += dt
            var w = window
            if k > 0 { w.previousFrame = window.frame }
            let obs = obstacles([w])
            do {
                f = try p.world.stepOwned(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
            } catch {
                out.refused += 1
                let r = p.world.recoverRefusedFrame(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
                guard let fr = r.frame else { continue }
                f = fr
            }
            out.pushes.append(p.world.l3RigidPushLargest)
            if p.world.l3ActiveLayers.contains(.normal) { out.l3Frames += 1 }
        }
        return out
    }

    /// With the option no single disc push is longer than maxFrameDisplacement / substeps (the window is static, so its
    /// travel adds nothing): 10 mm at the default 40 mm per frame and four substeps.
    @Test func l3WindowPushIsCappedPerSubstep() throws {
        let r = try run(cap: true)
        let cap = PhysicsSettings().maxFrameDisplacement / 4
        #expect(r.l3Frames > 0, "the normal layer never was in L3")
        #expect(!r.pushes.isEmpty)
        let largest = r.pushes.max() ?? 0
        #expect(largest <= cap * (1 + 1e-9), "largest disc push \(largest * 1000) mm, cap \(cap * 1000) mm")
        // The rest of the penetration (equivalent radius plus 2 cm) is carried over the following substeps.
        #expect(r.pushes.filter { $0 > cap * 0.5 }.count >= 2, "pushes \(r.pushes.map { $0 * 1000 }) mm")
    }

    /// The contrast: off, the first frame of the window pushes the whole disc penetration in one substep.
    @Test func l3WindowPushJumpsWithoutTheCap() throws {
        let r = try run(cap: false, frames: 5)
        let cap = PhysicsSettings().maxFrameDisplacement / 4
        #expect(r.l3Frames > 0, "the normal layer never was in L3")
        let largest = r.pushes.max() ?? 0
        #expect(largest > 5 * cap, "largest disc push \(largest * 1000) mm")
    }
}
