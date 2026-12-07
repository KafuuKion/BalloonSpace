import Testing
import Foundation
@testable import BalloonCore

/// Backlog item 9 (thread R's leftover, 2026-12-06 07:50 entry ⑦): `substepStaticFriction` mode 3 (default since the
/// user's 2026-12-06 decision) holds a resting dry body by the idle-sleep stillness count (`sleepQuietSeconds` > 0).
/// With the App's "静止气球休眠" switched off that count does not run, so mode 3 acts as mode 1 and a slack dry body
/// (two air puffs after a full deflate, or six single deflates) creeps along the floor; with idle sleep on it falls
/// asleep and stays put. `PhysicsWorld.quietCountWithoutSleep` (off by default) keeps the count running with idle
/// sleep off: every frame up to the first sleep of the idle-sleep-on run is the same, and the body then stays put.
@Suite(.serialized) struct SlackCreepSleepOffTests {
    static let board13 = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

    struct Run { var drift = 0.0; var asleep = 0; var refused = 0; var firstAsleep: Int?; var hashes: [UInt64] = [] }

    /// Born at (0.7, 0.4) under gravity, tied; three air puffs; then a full deflate and two puffs ("refill") or six
    /// single deflates ("deflates"); then 600 frames. Drift: the mass centre over the last 360 of them (6 s).
    static func run(_ family: String, route: String, sleep: Bool, quietCount: Bool) throws -> Run {
        let saved = PhysicsWorld.quietCountWithoutSleep
        PhysicsWorld.quietCountWithoutSleep = quietCount
        defer { PhysicsWorld.quietCountWithoutSleep = saved }
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.balloonSleepOptions = BalloonSleepOptions(enabled: sleep)
        let p = try ProductionWorld(settings, seed: 20260918, display: board13)
        let id = try p.spawn(BalloonShape(rawValue: family)!, at: Vector2(x: 0.7, y: 0.4))
        var r = Run()
        func step(_ commands: [WorldCommand] = []) throws {
            do { _ = try p.step(commands) } catch {
                r.refused += 1
                _ = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: p.obstacles(), commands: commands,
                                                substepsPerFrame: p.substeps)
            }
            var h: UInt64 = 0xcbf29ce484222325
            for q in try p.body(id).positions { for v in [q.x, q.y] { h = (h ^ v.bitPattern) &* 0x100000001b3 } }
            r.hashes.append(h)
            if r.firstAsleep == nil && p.world.sleepingBalloonIDs.contains(id) { r.firstAsleep = r.hashes.count - 1 }
        }
        try step([.tieNozzle(id: id)]); for _ in 0..<59 { try step() }
        func puff() throws { try step([.setNextGas(species: .air), .inflate(id: id, mode: .once, cursor: nil)]); for _ in 0..<59 { try step() } }
        for _ in 0..<3 { try puff() }
        if route == "refill" {
            try step([.inflate(id: id, mode: .toEmpty, cursor: nil)]); for _ in 0..<239 { try step() }
            for _ in 0..<2 { try puff() }
        } else {
            for _ in 0..<6 { try step([.inflate(id: id, mode: .deflateOnce, cursor: nil)]); for _ in 0..<59 { try step() } }
        }
        func centre() throws -> Vector2 {
            let b = try p.body(id)
            var c = Vector2.zero, m = 0.0
            for i in b.positions.indices { c = c + b.positions[i] * b.masses[i]; m += b.masses[i] }
            return c * (1 / m)
        }
        var start = Vector2.zero
        for k in 0..<600 {
            try step()
            if k == 239 { start = try centre() }
            if p.world.sleepingBalloonIDs.contains(id) { r.asleep += 1 }
        }
        r.drift = (try centre() - start).length * 1000
        return r
    }

    @Test(arguments: ["round", "heart", "donut", "bunny"], ["refill", "deflates"])
    func slackBodyStaysPutWithIdleSleepOff(family: String, route: String) throws {
        let on = try Self.run(family, route: route, sleep: true, quietCount: false)
        let off = try Self.run(family, route: route, sleep: false, quietCount: false)
        let count = try Self.run(family, route: route, sleep: false, quietCount: true)
        print(String(format: "SLACKCREEP %@ %@ | sleep on: drift %.2f mm, asleep %d, first asleep f%d | sleep off: %.2f mm (%.2f mm/s) | sleep off + quietCountWithoutSleep: %.2f mm (%.2f mm/s), asleep %d | refused %d/%d/%d",
                     family, route, on.drift, on.asleep, on.firstAsleep ?? -1, off.drift, off.drift / 6, count.drift, count.drift / 6,
                     count.asleep, on.refused, off.refused, count.refused))
        let first = try #require(on.firstAsleep, "\(family) \(route) never fell asleep with idle sleep on")
        // Up to the first sleep, idle sleep off with the count is the same run as idle sleep on.
        #expect(Array(count.hashes.prefix(first)) == Array(on.hashes.prefix(first)), "\(family) \(route): differs before f\(first)")
        #expect(count.asleep == 0 && off.asleep == 0)
        #expect(count.drift < 0.2, "\(family) \(route): still creeps \(count.drift) mm with the count")
        #expect(on.refused == 0 && off.refused == 0 && count.refused == 0)
    }
}
