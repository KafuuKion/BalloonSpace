import Foundation
import Testing
@testable import BalloonCore

@Suite(.serialized) struct WetRestTraceTests {
    @Test func mixedDonutSettlingTrace() throws {
        let savedSurfaces = PhysicsWorld.liquidSurfacesEnabled
        let savedFriction = PhysicsWorld.substepStaticFriction
        let overrideFriction = ProcessInfo.processInfo.environment["WET_REST_TRACE_FRICTION_OFF"] == "1"
        PhysicsWorld.liquidSurfacesEnabled = true
        if overrideFriction { PhysicsWorld.substepStaticFriction = 0 }
        defer {
            PhysicsWorld.liquidSurfacesEnabled = savedSurfaces
            PhysicsWorld.substepStaticFriction = savedFriction
        }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("donut")
        for puff in 1...3 { try WaterPuffReproTests.waterPuff(p, id, label: "mixed Donut puff \(puff)") }
        let gas = try p.gas(id)
        try #require(gas.totalLiquidVolume > 0 && gas.totalMoles > 0)

        let initial = try p.body(id)
        let env = p.world.currentEnvironment
        let down = env.gravity.normalized(or: .zero)
        let sleepOff = ProcessInfo.processInfo.environment["WET_REST_TRACE_SLEEP_OFF"] == "1"
        var firstCommands: [WorldCommand] = []
        if sleepOff {
            var settings = p.settings
            settings.balloonSleepOptions = BalloonSleepOptions(enabled: false)
            firstCommands = [.applySettings(settings)]
        }
        var lastPositions = initial.positions
        var lastCenter = initial.centroid
        var angle = 0.0
        var rows = ["frame,center_x,center_y,angle,center_vx,angular_speed,hydro_energy,water_torque,latex_gravity_energy,stored_ke,motion_ke,asleep"]
        for frame in 0..<900 {
            let snapshot = try #require(try p.step(firstCommands).balloons.first { $0.id == id })
            firstCommands = []
            let body = try p.body(id)
            let center = body.centroid
            let positions = body.positions
            let velocities = body.velocities
            let masses = body.masses
            let latexMasses = body.latexMassPerVertex
            var dot = 0.0, cross = 0.0, storedKE = 0.0, motionKE = 0.0, latexGravityEnergy = 0.0
            for i in positions.indices {
                let a = lastPositions[i] - lastCenter
                let b = positions[i] - center
                dot += a.dot(b)
                cross += a.x * b.y - a.y * b.x
                storedKE += 0.5 * masses[i] * velocities[i].lengthSquared
                let frameVelocity = (positions[i] - lastPositions[i]) / p.dt
                motionKE += 0.5 * masses[i] * frameVelocity.lengthSquared
                latexGravityEnergy -= latexMasses[i] * positions[i].dot(down) * env.gravity.length
            }
            let deltaAngle = atan2(cross, dot)
            angle += deltaAngle
            let cavity = try #require(try body.legacyRegionReferences().compactMap(\.selectedWetCavity).first)
            let hydro = try cavity.evaluate(points: positions, env: env)
            let floor = try #require(positions.min(by: { $0.y < $1.y }))
            var waterTorque = 0.0
            for i in positions.indices {
                let waterForce = Vector2(x: -hydro.waterGradient[i].x, y: -hydro.waterGradient[i].y)
                waterTorque += (positions[i] - floor).cross(waterForce)
            }
            let centerVX = (center.x - lastCenter.x) / p.dt
            let angularSpeed = deltaAngle / p.dt
            rows.append("\(frame + 1),\(center.x),\(center.y),\(angle),\(centerVX),\(angularSpeed),\(hydro.reference.hydrostaticEnergy),\(waterTorque),\(latexGravityEnergy),\(storedKE),\(motionKE),\(snapshot.isAsleep)")
            lastCenter = center
            lastPositions = positions
        }
        if let dir = ProcessInfo.processInfo.environment["WET_REST_TRACE_DIR"] {
            let directory = URL(fileURLWithPath: dir, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let suffix = (sleepOff ? "-sleep-off" : "") + (overrideFriction ? "-friction-off" : "")
            let file = "donut-mixed\(suffix).csv"
            try (rows.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent(file), atomically: true, encoding: .utf8)
        } else {
            for i in stride(from: 30, to: rows.count, by: 30) { print("[wet-rest] \(rows[i])") }
        }
    }
}
