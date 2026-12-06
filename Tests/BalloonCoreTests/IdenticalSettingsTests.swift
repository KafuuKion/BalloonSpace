import Testing
import Foundation
@testable import BalloonCore

/// Saving only a material curve in the settings sends the World an `.applySettings` carrying the values it already
/// has (material gap ⑨ of the 2026-12-05 audit). On the product construction it must change nothing: not the
/// trajectory, not idle sleep (`PhysicsWorld.updateSettings` returns at once for equal settings; the ordinary
/// material admission stores the same value).
@Suite struct IdenticalSettingsTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))

    private struct Run { var vertices: [[SIMD2<Float>]]; var asleep: [Bool]; var firstAllAsleep: Int? }

    /// A Round and a Heart dropped onto the floor; with `sendAt`, the World's own settings are applied again at
    /// that frame.
    private func run(sendAt: Int?, frames: Int) throws -> Run {
        let p = try ProductionWorld(PhysicsSettings(), seed: 7, display: Self.display)
        _ = try p.spawn(.round, at: Vector2(x: 0.8, y: 0.45))
        _ = try p.spawn(.heart, at: Vector2(x: 1.6, y: 0.45))
        var snap = try p.step()
        var firstAllAsleep: Int?
        for k in 0..<frames {
            snap = try p.step(k == sendAt ? [.applySettings(p.world.settings)] : [])
            if firstAllAsleep == nil, !snap.balloons.isEmpty, snap.balloons.allSatisfy(\.isAsleep) { firstAllAsleep = k }
        }
        return Run(vertices: snap.balloons.map(\.vertices), asleep: snap.balloons.map(\.isAsleep),
                   firstAllAsleep: firstAllAsleep)
    }

    @Test func reapplyingTheWorldsOwnSettingsChangesNothing() throws {
        let probe = try run(sendAt: nil, frames: 1800)
        let slept = try #require(probe.firstAllAsleep, "both balloons should fall asleep within 30 s")
        let frames = slept + 150
        let base = try run(sendAt: nil, frames: frames)
        #expect(base.asleep == [true, true])
        // While the balloons settle, and half a second after both fell asleep.
        for frame in [60, slept + 30] {
            let sent = try run(sendAt: frame, frames: frames)
            #expect(sent.vertices == base.vertices, "settings re-sent at frame \(frame) moved a vertex")
            #expect(sent.asleep == base.asleep, "settings re-sent at frame \(frame): asleep \(sent.asleep), base \(base.asleep)")
        }
    }

    /// A real change still wakes every sleeper in the frame it arrives, also when the change touches no
    /// environment value (which would wake them one frame later through the environment check anyway). The wake
    /// rules run after the frame's commands were applied, so they must compare with the settings before them
    /// (9ce7ce02 compared with the already-applied value and so never woke; found by review thread AY).
    @Test func changedSettingsWakeSleepers() throws {
        let probe = try run(sendAt: nil, frames: 1800)
        let slept = try #require(probe.firstAllAsleep, "both balloons should fall asleep within 30 s")
        let p = try ProductionWorld(PhysicsSettings(), seed: 7, display: Self.display)
        _ = try p.spawn(.round, at: Vector2(x: 0.8, y: 0.45))
        _ = try p.spawn(.heart, at: Vector2(x: 1.6, y: 0.45))
        _ = try p.step()
        var snap = try p.step()
        for _ in 1...(slept + 30) { snap = try p.step() }
        #expect(snap.balloons.map(\.isAsleep) == [true, true])
        var changed = p.world.settings
        changed.singleInflateVolume *= 1.1
        #expect(!changed.needsEnvironmentTransition(from: p.world.settings))
        snap = try p.step([.applySettings(changed)])
        #expect(snap.balloons.map(\.isAsleep) == [false, false], "a changed setting left sleepers asleep")
        // Sending the now-current settings again in a later frame wakes nobody new.
        for _ in 0..<1800 where !snap.balloons.allSatisfy(\.isAsleep) { snap = try p.step() }
        #expect(snap.balloons.map(\.isAsleep) == [true, true])
        snap = try p.step([.applySettings(changed)])
        #expect(snap.balloons.map(\.isAsleep) == [true, true], "equal settings woke a sleeper")
    }
}
