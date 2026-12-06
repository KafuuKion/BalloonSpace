import Testing
import Foundation
@testable import BalloonCore

/// Diagnostic (not committed): the reference-backend full water deflate of
/// LiquidCommandTests.testWaterPuffAfterFullDeflateStillWorks and
/// testFullDeflateEmptiesChamberThatReceivesTransferredWater under nearby perturbations.
@Suite(.serialized) final class WaterfixRefDeflateDiagTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    private static let frame = 1.0 / 60.0
    let savedFloor = SoftBalloon.freeWallGapFloor
    deinit { SoftBalloon.freeWallGapFloor = savedFloor }

    private func assets() throws -> [BalloonMeshAsset] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        return try names.filter { $0.hasSuffix(".balloonmesh") }.map {
            try BalloonMeshAsset.load(try Data(contentsOf: root.appendingPathComponent($0)))
        }
    }

    private func makeWorld(shape: BalloonShape, gravity: Bool, settle: Int, seed: UInt64) throws -> (PhysicsWorld, BalloonID, ObstacleSnapshot) {
        var settings = PhysicsSettings()
        settings.gravity = gravity ? PhysicsConstants.standardGravity : 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: seed))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [Self.display], windows: [])
        for asset in try assets() {
            _ = try world.step(realElapsed: Self.frame, obstacles: obstacles, commands: [.registerMesh(asset)])
        }
        var snapshot = try world.step(realElapsed: Self.frame, obstacles: obstacles,
                                      commands: [.addBalloon(shape: shape, color: .ice, count: 1)])
        while snapshot.balloons.isEmpty {
            snapshot = try world.step(realElapsed: Self.frame, obstacles: obstacles, commands: [])
        }
        let id = try #require(snapshot.balloons.last?.id)
        _ = try world.step(realElapsed: Self.frame, obstacles: obstacles, commands: [.tieNozzle(id: id)])
        for _ in 0..<settle { _ = try world.step(realElapsed: Self.frame, obstacles: obstacles, commands: []) }
        return (world, id, obstacles)
    }

    /// Returns nil on success, else "frame N: error".
    private func run(_ world: PhysicsWorld, _ obstacles: ObstacleSnapshot, frames: Int, commands: [WorldCommand] = [],
                     elapsed: Double = WaterfixRefDeflateDiagTests.frame, from start: inout Int) -> String? {
        var pending = commands
        for k in 0..<frames {
            do { _ = try world.step(realElapsed: elapsed, obstacles: obstacles, commands: pending) }
            catch { return "frame \(start + k): \(error)" }
            pending = []
        }
        start += frames
        return nil
    }

    private func waterAfterDeflate(settle: Int, seed: UInt64, floor: Double, elapsed: Double) throws -> String {
        SoftBalloon.freeWallGapFloor = floor
        let (world, id, obstacles) = try makeWorld(shape: .round, gravity: false, settle: settle, seed: seed)
        let gas = try #require(world.gasNetwork(of: id))
        var f = 0
        if let e = run(world, obstacles, frames: 120, commands: [.setGas(id: id, species: .liquidWater),
                                                               .inflate(id: id, mode: .toEmpty, cursor: nil)], elapsed: elapsed, from: &f) {
            return "deflate THROWS \(e)"
        }
        let puff = world.settings.singleInflateVolume
        if let e = run(world, obstacles, frames: 60, commands: [.setNextGas(species: .liquidWater),
                                                              .inflate(id: id, mode: .once, cursor: nil)], elapsed: elapsed, from: &f) {
            return "puff THROWS \(e)"
        }
        return "ok liquid \(gas.totalLiquidVolume) of \(puff)"
    }

    private func transferredWater(settle: Int, seed: UInt64, floor: Double, elapsed: Double) throws -> String {
        SoftBalloon.freeWallGapFloor = floor
        let (world, id, obstacles) = try makeWorld(shape: .donut, gravity: true, settle: settle, seed: seed)
        let gas = try #require(world.gasNetwork(of: id))
        var f = 0
        if let e = run(world, obstacles, frames: 60, commands: [.setGas(id: id, species: .liquidWater)], elapsed: elapsed, from: &f) {
            return "fill THROWS \(e)"
        }
        for (k, ci) in gas.chamberIndices.enumerated() where k % 2 == 1 {
            var mix = gas.mixtures[ci]
            mix.liquidVolume = 0
            gas.setMixture(mix, chamber: ci)
        }
        if let e = run(world, obstacles, frames: 240, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)], elapsed: elapsed, from: &f) {
            return "deflate THROWS \(e)"
        }
        return "ok liquid \(gas.totalLiquidVolume)"
    }

    @Test func perturbations() throws {
        let cases: [(String, Int, UInt64, Double, Double)] = [
            ("as test", 60, 20260919, 0.0025, 1.0 / 60),
            ("wall gap off", 60, 20260919, 0, 1.0 / 60),
            ("settle 50", 50, 20260919, 0.0025, 1.0 / 60),
            ("settle 59", 59, 20260919, 0.0025, 1.0 / 60),
            ("settle 61", 61, 20260919, 0.0025, 1.0 / 60),
            ("settle 70", 70, 20260919, 0.0025, 1.0 / 60),
            ("seed +1", 60, 20260920, 0.0025, 1.0 / 60),
            ("seed +2", 60, 20260921, 0.0025, 1.0 / 60),
            ("frame 1/59", 60, 20260919, 0.0025, 1.0 / 59),
            ("frame 1/61", 60, 20260919, 0.0025, 1.0 / 61),
            ("wall gap 2 mm", 60, 20260919, 0.002, 1.0 / 60),
            ("wall gap 3 mm", 60, 20260919, 0.003, 1.0 / 60),
        ]
        for (name, settle, seed, floor, elapsed) in cases {
            let a = (try? waterAfterDeflate(settle: settle, seed: seed, floor: floor, elapsed: elapsed)) ?? "setup threw"
            print("[refdeflate] waterAfterDeflate \(name): \(a)")
            let b = (try? transferredWater(settle: settle, seed: seed, floor: floor, elapsed: elapsed)) ?? "setup threw"
            print("[refdeflate] transferredWater \(name): \(b)")
        }
    }

    /// The Round pure-water deflate frame by frame (frames 1/60 and 1/61): water, speed, outline area.
    @Test func roundDeflateTrace() throws {
        for elapsed in [1.0 / 60, 1.0 / 61] {
            SoftBalloon.freeWallGapFloor = savedFloor
            let (world, id, obstacles) = try makeWorld(shape: .round, gravity: false, settle: 60, seed: 20260919)
            let gas = try #require(world.gasNetwork(of: id))
            _ = try world.step(realElapsed: elapsed, obstacles: obstacles, commands: [.setGas(id: id, species: .liquidWater)])
            var pending: [WorldCommand] = [.inflate(id: id, mode: .toEmpty, cursor: nil)]
            let water0 = gas.totalLiquidVolume
            var a0 = 0.0
            for k in 0..<60 {
                do { _ = try world.step(realElapsed: elapsed, obstacles: obstacles, commands: pending) }
                catch { print("[reftrace] dt \(elapsed) frame \(k) THROWS \(error)"); break }
                pending = []
                let b = try #require(world.body(of: id))
                let l = b.loopRanges[0]
                let area = abs(PolygonMath.signedArea(of: b.positions, indices: Array(l.start..<(l.start + l.count))))
                if k == 0 { a0 = area }
                let vmax = b.velocities.map(\.length).max() ?? 0
                if k % 5 == 0 || k >= 30 {
                    print(String(format: "[reftrace] dt %.5f frame %d water %.4f area %.4f vmax %.3f m/s", elapsed, k,
                                 gas.totalLiquidVolume / max(water0, 1e-18), area / a0, vmax))
                }
            }
        }
    }
}
