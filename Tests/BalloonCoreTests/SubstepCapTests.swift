import Testing
import Foundation
@testable import BalloonCore

/// `step(..., maxSubsteps:)`（决策192 留给核心轨的 hunk）。
///
/// 节能档要的是「世界慢下来」，不是「一帧里补算 24 个子步」：`delta` 一大子步数就顶到
/// `PhysicsWorld.maxSubsteps` 的封顶，CPU 反而更高（决策188 量到 idle 档 51%）。
/// 第二批是靠「喂固定小 dt」绕开的，这个参数是更干净的入口。
///
/// 这一组只钉两件事：**默认 nil 逐位不变**，以及**传下去真的生效**。
/// The App's own substep parameter (`stepOwned(substepsPerFrame:)`) is checked by
/// `testFewerOwnedSubstepsChangeTheTrajectory`; `step(maxSubsteps:)` stays covered for its remaining
/// reference-World callers (PowerGovernor's benchmark).
@Suite final class SubstepCapTests {
    private let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)

    /// 跑 `frames` 帧，每帧 `dt` 秒，返回末帧快照。`cap` 直接透给 `step`。
    private func run(dt: Double, frames: Int, cap: Int?) throws -> WorldSnapshot {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 4
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 5))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: board)], windows: [])
        var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)], maxSubsteps: cap)
        for _ in 0..<frames {
            snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: [], maxSubsteps: cap)
        }
        return snap
    }

    /// 默认 nil ＝ 用全局 `PhysicsWorld.maxSubsteps`，与显式传那个值逐位相同。
    /// dt 取 0.5 s：ceil(0.5×240) = 120 个子步，一定会顶到 32 的封顶，这条路径才被走到。
    @Test func testDefaultIsBitIdenticalToTheGlobalCap() throws {
        let a = try run(dt: 0.5, frames: 20, cap: nil)
        let b = try run(dt: 0.5, frames: 20, cap: PhysicsWorld.maxSubsteps)
        #expect(a.balloons == b.balloons, "默认 nil 与显式传全局上限必须逐位相同")
    }

    /// The substep count really reaches the App's World (rewritten 2026-12-05, known-issue review,
    /// docs/reviews/known-issues-20261205.md). The old variant fed 0.5 s frames to the reference World
    /// with `maxSubsteps: 2` (0.25 s substeps), which the reference certificate path cannot finish
    /// (terminal_motion_certificate_budget_exhausted at frame 3). The App never runs that: it launches
    /// R141OwnedAppRuntime and steps `.ownedProduction` through `stepOwned(substepsPerFrame:)` (4 by
    /// default, 1, 2 or 4 accepted); the AppDelegate `step(maxSubsteps:)` loop is unreachable after that
    /// launch returns, and power tiers change the frame interval, not a substep cap. The guard "the
    /// parameter is wired through, and the default is deterministic" moves to that parameter.
    @Test func testFewerOwnedSubstepsChangeTheTrajectory() throws {
        func run(substeps: Int) throws -> [BalloonSnapshot] {
            var settings = PhysicsSettings()
            settings.maxBalloonCount = 4
            let display = DisplayRegion(id: 1, frame: board)
            let p = try ProductionWorld(settings, seed: 5, display: display)
            _ = try p.spawn(.round, at: Vector2(x: 1.1, y: 0.8))
            var snap: WorldSnapshot?
            for _ in 0..<20 {
                snap = try p.world.stepOwned(realElapsed: 1.0 / 60.0, obstacles: p.obstacles(), commands: [],
                                             substepsPerFrame: substeps).metadata
            }
            return try #require(snap).balloons
        }
        let four = try run(substeps: 4)
        #expect(four == (try run(substeps: 4)), "same seed and substeps: bit-identical")
        #expect(four != (try run(substeps: 2)), "2 substeps per frame left the trajectory unchanged; the parameter is not wired")
        #expect(four != (try run(substeps: 1)), "1 substep per frame left the trajectory unchanged; the parameter is not wired")
        let p = try ProductionWorld(PhysicsSettings(), seed: 5, display: DisplayRegion(id: 1, frame: board))
        #expect(throws: (any Error).self, "only 1, 2 or 4 substeps per frame are accepted") {
            _ = try p.world.stepOwned(realElapsed: 1.0 / 60.0, obstacles: p.obstacles(), commands: [], substepsPerFrame: 3)
        }
    }

    /// 上限不该把子步数压到 0（`max(1, ...)`）：传 0 或负数也要能跑完一帧。
    @Test func testZeroCapStillRunsOneSubstep() throws {
        let a = try run(dt: 1.0 / 60.0, frames: 5, cap: 0)
        #expect(a.balloons.count == 1)
        #expect(a.balloons.allSatisfy { $0.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
    }
}
