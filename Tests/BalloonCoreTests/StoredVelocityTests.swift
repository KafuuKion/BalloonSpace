import Testing
import Foundation
@testable import BalloonCore

/// `PhysicsWorld.storedVelocityExcludesTransport` on the App's World (ProductionWorld through
/// `WaterPuffReproTests.grabRouteWorld`): a resting body's stored velocity reads its real displacement rate, and
/// the motion is bit-identical to the option off (the option only keeps the history transport apart from the
/// stored velocity; see `SoftBalloon.velocityCarry`).
@Suite(.serialized) final class StoredVelocityTests {
    let savedSleep = PhysicsWorld.sleepMaxSpeed
    let savedStored = PhysicsWorld.storedVelocityExcludesTransport   // default on since 2026-12-06
    deinit { PhysicsWorld.storedVelocityExcludesTransport = savedStored; PhysicsWorld.sleepMaxSpeed = savedSleep }

    /// Mass-weighted mean square of a velocity field.
    static func meanSquare(_ v: [Vector2], _ m: [Double]) -> Double {
        var s = 0.0, w = 0.0
        for i in v.indices { s += m[i] * v[i].lengthSquared; w += m[i] }
        return w > 0 ? s / w : 0
    }

    /// A tied body on the floor (dry, or after three water puffs), awake (sleep off), 150 frames, then 30 frames
    /// recorded: poses and stored velocities. Measured: Round still rolls (real 34.8 mm/s, stored 35.1 with
    /// the option, 35.5 without), Treble rests (3.6, 3.5, 14.7), Heart with water (6.3, 6.2, 46.1).
    static func restingRun(_ family: String, water: Bool, option: Bool) throws -> (poses: [[Vector2]], velocities: [[Vector2]], masses: [Double]) {
        let saved = PhysicsWorld.storedVelocityExcludesTransport
        PhysicsWorld.storedVelocityExcludesTransport = option
        defer { PhysicsWorld.storedVelocityExcludesTransport = saved }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        if water { for k in 0..<3 { try WaterPuffReproTests.waterPuff(p, id, label: "\(family) puff \(k + 1)") } }
        for _ in 0..<150 { try p.step() }
        var poses: [[Vector2]] = [], velocities: [[Vector2]] = []
        for _ in 0...30 { try p.step(); poses.append(try p.body(id).positions); velocities.append(try p.body(id).velocities) }
        return (poses, velocities, try p.body(id).masses)
    }

    @Test(arguments: [("round", false), ("treble", false), ("heart", true)])
    func restingBodyStoresItsRealMotion(family: String, water: Bool) throws {
        PhysicsWorld.sleepMaxSpeed = 0
        defer { PhysicsWorld.sleepMaxSpeed = savedSleep }
        let off = try Self.restingRun(family, water: water, option: false)
        let on = try Self.restingRun(family, water: water, option: true)
        #expect(off.poses == on.poses, "\(family): the option changed the motion")
        var real = 0.0, stored = 0.0, solver = 0.0
        for k in 1..<on.poses.count {
            real += Self.meanSquare(zip(on.poses[k], on.poses[k - 1]).map { ($0 - $1) * 60 }, on.masses)
            stored += Self.meanSquare(on.velocities[k], on.masses)
            solver += Self.meanSquare(off.velocities[k], off.masses)
        }
        let n = Double(on.poses.count - 1)
        let realRMS = (real / n).squareRoot(), storedRMS = (stored / n).squareRoot(), solverRMS = (solver / n).squareRoot()
        print(String(format: "[stored velocity] %@%@: real %.3f mm/s, stored with the option %.3f mm/s, without %.3f mm/s",
                     family, water ? " (water)" : "", realRMS * 1e3, storedRMS * 1e3, solverRMS * 1e3))
        // Frame-scale real motion against the last substep's: within a fifth, plus 0.05 mm/s for substep jitter.
        #expect(abs(storedRMS - realRMS) <= 0.2 * realRMS + 5e-5,
                "\(family): stored \(storedRMS * 1e3) mm/s against real \(realRMS * 1e3) mm/s")
    }

    /// A sleeping body keeps the velocity of its last awake substep: with the option that is motion the sleep rule
    /// counted as still, so no vertex reads faster than `sleepMaxSpeed`.
    @Test func sleepingBodyKeepsOnlyItsLastRealMotion() throws {
        let saved = PhysicsWorld.storedVelocityExcludesTransport
        PhysicsWorld.storedVelocityExcludesTransport = true
        defer { PhysicsWorld.storedVelocityExcludesTransport = saved }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("treble")
        var asleep = false
        for _ in 0..<900 where !asleep { try p.step(); asleep = p.world.sleepingBalloonIDs.contains(id) }
        try #require(asleep, "treble did not fall asleep within 900 frames")
        for _ in 0..<60 { try p.step() }
        let fastest = try p.body(id).velocities.map(\.length).max() ?? 0
        #expect(fastest <= PhysicsWorld.sleepMaxSpeed, "sleeping treble stores \(fastest * 1e3) mm/s")
    }
}
