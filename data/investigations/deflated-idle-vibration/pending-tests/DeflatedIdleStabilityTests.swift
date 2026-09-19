import XCTest
@testable import BalloonCore

/// 放气态静置颤动门禁：固定seed7，标准240帧，toEmpty480帧，再静置600帧。
/// 只断言去刚体形变速度与形变位移二阶差，不钉面积或λ。
final class DeflatedIdleStabilityTests: XCTestCase {
    private let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    private let dt = 1.0 / 60.0

    private func assets() throws -> [BalloonMeshAsset] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        return try names.filter { $0.hasSuffix(".balloonmesh") }.map {
            try BalloonMeshAsset.load(try Data(contentsOf: root.appendingPathComponent($0)))
        }
    }

    private func makeWorld() throws -> (PhysicsWorld, ObstacleSnapshot) {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        for asset in try assets() {
            _ = world.step(realElapsed: dt, obstacles: obstacles, commands: [.registerMesh(asset)])
        }
        return (world, obstacles)
    }

    private func spawn(_ world: PhysicsWorld, _ obstacles: ObstacleSnapshot, shape: BalloonShape) -> BalloonID {
        let snap = world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.addBalloon(shape: shape, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        let body = world.body(of: id)!
        world.translate(id: id, by: Vector2(x: 1.15, y: 0.75) - body.centroid)
        world.setVelocity(of: id, .zero)
        return id
    }

    private func deformationVelocityRMS(_ body: SoftBalloon) -> Double {
        let (_, centerVelocity, omega) = body.rigidVelocity()
        let totalMass = body.masses.reduce(0, +)
        guard totalMass > 1e-12 else { return 0 }
        var sum = 0.0
        for i in body.positions.indices {
            let r = body.positions[i] - body.centroid
            let rigid = centerVelocity + Vector2(x: -omega * r.y, y: omega * r.x)
            let residual = body.velocities[i] - rigid
            sum += body.masses[i] * residual.dot(residual)
        }
        return (sum / totalMass).squareRoot()
    }

    private func alignedDisplacement(_ positions: [Vector2], reference: [Vector2], masses: [Double]) -> [Vector2] {
        let totalMass = masses.reduce(0, +)
        guard positions.count == reference.count, positions.count == masses.count, totalMass > 1e-12 else { return [] }
        var currentCenter = Vector2.zero, referenceCenter = Vector2.zero
        for i in positions.indices {
            currentCenter += positions[i] * masses[i]
            referenceCenter += reference[i] * masses[i]
        }
        currentCenter *= 1.0 / totalMass
        referenceCenter *= 1.0 / totalMass
        var cross = 0.0, dot = 0.0
        for i in positions.indices {
            let p = positions[i] - currentCenter
            let q = reference[i] - referenceCenter
            cross += masses[i] * (q.x * p.y - q.y * p.x)
            dot += masses[i] * q.dot(p)
        }
        let angle = atan2(cross, dot)
        let c = cos(angle), s = sin(angle)
        var displacement = Array(repeating: Vector2.zero, count: positions.count)
        var mean = Vector2.zero
        for i in positions.indices {
            let p = positions[i] - currentCenter
            let aligned = referenceCenter + Vector2(x: c * p.x + s * p.y, y: -s * p.x + c * p.y)
            displacement[i] = aligned - reference[i]
            mean += displacement[i] * masses[i]
        }
        mean *= 1.0 / totalMass
        return displacement.map { $0 - mean }
    }

    private func weightedRMS(_ values: [Vector2], masses: [Double]) -> Double {
        let totalMass = masses.reduce(0, +)
        guard totalMass > 1e-12 else { return 0 }
        return (zip(values, masses).reduce(0) { $0 + $1.1 * $1.0.dot($1.0) } / totalMass).squareRoot()
    }

    private func measure(_ shape: BalloonShape) throws -> (velocity: Double, secondDifference: Double) {
        let (world, obstacles) = try makeWorld()
        let id = spawn(world, obstacles, shape: shape)
        for frame in 1...240 {
            _ = world.step(realElapsed: dt, obstacles: obstacles, commands: frame == 1 ? [.tieNozzle(id: id)] : [])
        }
        for frame in 1...480 {
            _ = world.step(realElapsed: dt, obstacles: obstacles,
                           commands: frame == 1 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : [])
        }
        let body = try XCTUnwrap(world.body(of: id), "(shape.rawValue) 放气后气球必须仍存在")
        var reference: [Vector2]?
        var previous: [Vector2]?
        var previousPrevious: [Vector2]?
        var maxVelocity = 0.0
        var maxSecondDifference = 0.0
        for _ in 1...600 {
            _ = world.step(realElapsed: dt, obstacles: obstacles, commands: [])
            maxVelocity = max(maxVelocity, deformationVelocityRMS(body))
            if reference == nil { reference = body.positions }
            let displacement = alignedDisplacement(body.positions, reference: reference!, masses: body.masses)
            if let previous, let previousPrevious {
                let second = zip(displacement, zip(previous, previousPrevious)).map { $0.0 - $0.1.0 * 2 + $0.1.1 }
                maxSecondDifference = max(maxSecondDifference, weightedRMS(second, masses: body.masses))
            }
            previousPrevious = previous
            previous = displacement
        }
        return (maxVelocity, maxSecondDifference)
    }

    func testDeflatedIdleStability() throws {
        for shape in [BalloonShape.treble, .notes] {
            let result = try measure(shape)
            XCTAssertLessThan(result.velocity, 0.002,
                              "\(shape.rawValue) hold去刚体形变速度RMS峰值 \(result.velocity)m/s")
            XCTAssertLessThan(result.secondDifference, 0.0001,
                              "\(shape.rawValue) hold形变位移二阶差RMS峰值 \(result.secondDifference)m")
        }
    }
}
