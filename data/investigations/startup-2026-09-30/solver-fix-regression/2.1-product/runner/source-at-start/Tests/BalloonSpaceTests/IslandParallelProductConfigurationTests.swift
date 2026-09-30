import Foundation
import XCTest
import BalloonCore
import BalloonWorld2
@testable import BalloonSpace

final class IslandParallelProductConfigurationTests: XCTestCase {
    private let h = 1.0 / 240.0

    private func asset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    private func requireDeterministicBackend() throws {
        guard ProcessInfo.processInfo.environment["VECLIB_MAXIMUM_THREADS"] == "1" else {
            throw XCTSkip("set VECLIB_MAXIMUM_THREADS=1 before process startup")
        }
    }

    // Complete public values, with IEEE-754 bits for every Double. Only observation timing may differ.
    private func exact(_ value: Any) -> String {
        if let number = value as? Double { return "d\(number.bitPattern)" }
        let mirror = Mirror(reflecting: value)
        if mirror.children.isEmpty { return String(reflecting: value) }
        return String(reflecting: type(of: value)) + "[" + mirror.children.compactMap { child in
            if ["stepDuration", "cpuSeconds", "ledgerCPUSeconds"].contains(child.label ?? "") { return nil }
            return (child.label ?? "_") + ":" + exact(child.value)
        }.joined(separator: ",") + "]"
    }

    private func settings() -> PhysicsSettings {
        var result = PhysicsSettings()
        result.gravity = 1
        result.inflatePlacement = .nozzle
        result.deflatePlacement = .nozzleRemove
        result.autoInflatePlacement = .nozzle
        return result
    }

    private var placements: [World2ProductSmoke.Placement] {
        (0..<4).map { .init(id: $0 + 1, shape: .round, offset: Vector2(x: Double($0) * 0.8, y: 0), layer: .normal) }
    }

    func testProductDefaultCapMatchesAvailableProcessorsAndStaysBounded() {
        let expected = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))
        XCTAssertEqual(World2BackendCandidate.defaultIslandParallelism, expected)
        XCTAssertTrue((1...4).contains(World2BackendCandidate.defaultIslandParallelism))
    }

    func testProductMakeSceneAutomaticDefaultMatchesSerialCompleteRealMeshFrames() throws {
        try requireDeterministicBackend()
        let mesh = try asset()
        let serial = try World2ProductSmoke.makeScene(assets: [mesh], settings: settings(), placements: placements, islandParallelism: 1)
        let automatic = try World2ProductSmoke.makeScene(assets: [mesh], settings: settings(), placements: placements)
        for tick in 0..<24 {
            let reference = try serial.step(realElapsed: h, maxSubsteps: 1)
            let result = try automatic.step(realElapsed: h, maxSubsteps: 1)
            XCTAssertEqual(exact(result), exact(reference), "makeScene frame \(tick)")
            XCTAssertEqual(result.worldTime, Double(tick + 1) * h, accuracy: 1e-12)
            XCTAssertEqual(result.bodies.count, 4)
            XCTAssertGreaterThan(result.committedSegments, 0)
            XCTAssertGreaterThan(result.islandSolveCount, 0)
            XCTAssertEqual(result.maximumFinalAwakeIslandCount, 4)
            XCTAssertEqual(result.maximumSolvedIslandBodyCount, 1)
            XCTAssertTrue(result.bodies.flatMap(\.boundaryVelocities).contains { $0.x != 0 || $0.y != 0 })
        }

        // Smoke's existing scene has no connection tuning. Use the actual product Candidate/archive entry point,
        // without adding a test-only tuning API to Smoke or Facade.
        let serialArchive = try WorldPersistence.saved(from: serial)
        let automaticArchive = try WorldPersistence.saved(from: automatic)
        let tuning = World2BackendCandidate.defaultConnectionTuning
        let jointSerial = World2BackendCandidate(assets: [mesh], settings: settings(), connectionTuning: tuning,
                                               initialArchive: serialArchive, islandParallelism: 1)
        let jointAutomatic = World2BackendCandidate(assets: [mesh], settings: settings(), connectionTuning: tuning,
                                                  initialArchive: automaticArchive)
        let links: [WorldCommand] = [.connect(idA: 1, idB: 2), .connect(idA: 2, idB: 3), .connect(idA: 3, idB: 4)]
        let serialRestore = WorldPersistence.restoreCommands(from: serialArchive, available: [.round], colors: [.ice], limit: 4)
        let automaticRestore = WorldPersistence.restoreCommands(from: automaticArchive, available: [.round], colors: [.ice], limit: 4)
        let serialSetup = jointSerial.step(realElapsed: 0, maxSubsteps: 1, commands: serialRestore + links,
                                          obstacles: .empty, discontinuity: false)
        let automaticSetup = jointAutomatic.step(realElapsed: 0, maxSubsteps: 1, commands: automaticRestore + links,
                                                obstacles: .empty, discontinuity: false)
        guard case let .frame(serialReady, serialSnapshot) = serialSetup,
              case let .frame(automaticReady, automaticSnapshot) = automaticSetup else {
            return XCTFail("connected archive setup: serial=\(jointSerial.fallbackReason ?? "no frame") automatic=\(jointAutomatic.fallbackReason ?? "no frame")")
        }
        XCTAssertEqual(exact(automaticReady), exact(serialReady))
        XCTAssertEqual(exact(automaticSnapshot), exact(serialSnapshot))
        XCTAssertEqual(automaticSnapshot.connections.count, 3)
        for tick in 0..<12 {
            let left = jointSerial.step(realElapsed: h, maxSubsteps: 1, commands: [], obstacles: .empty, discontinuity: false)
            let right = jointAutomatic.step(realElapsed: h, maxSubsteps: 1, commands: [], obstacles: .empty, discontinuity: false)
            guard case let .frame(reference, referenceSnapshot) = left,
                  case let .frame(result, snapshot) = right else {
                return XCTFail("connected frame \(tick): serial=\(jointSerial.fallbackReason ?? "no frame") automatic=\(jointAutomatic.fallbackReason ?? "no frame")")
            }
            XCTAssertEqual(exact(result), exact(reference), "connected complete frame \(tick)")
            XCTAssertEqual(exact(snapshot), exact(referenceSnapshot), "connected complete snapshot excluding timing")
            XCTAssertEqual(result.worldTime, Double(tick + 1) * h, accuracy: 1e-12)
            XCTAssertEqual(result.bodies.count, 4)
            XCTAssertGreaterThan(result.committedSegments, 0)
            XCTAssertGreaterThan(result.islandSolveCount, 0)
            XCTAssertEqual(result.maximumFinalAwakeIslandCount, 1)
            XCTAssertEqual(result.maximumSolvedIslandBodyCount, 4)
            XCTAssertEqual(snapshot.connections.count, 3)
        }
    }

    func testCandidateAutomaticArchiveRestorationAndReconstructionMatchSerialCompleteFrames() throws {
        try requireDeterministicBackend()
        let mesh = try asset()
        let initial = try World2ProductSmoke.makeScene(assets: [mesh], settings: settings(), placements: placements, islandParallelism: 1)
        var archive = try WorldPersistence.saved(from: initial)
        // The second cycle models the same Candidate/archive seam used by released reconstruction;
        // App lock, cache and power lifecycle itself still require the packaged smoke test.
        for cycle in 0..<2 {
            let serial = World2BackendCandidate(assets: [mesh], settings: settings(), initialArchive: archive, islandParallelism: 1)
            let automatic = World2BackendCandidate(assets: [mesh], settings: settings(), initialArchive: archive)
            XCTAssertEqual(automatic.configuredIslandParallelism, World2BackendCandidate.defaultIslandParallelism)
            XCTAssertEqual(serial.configuredIslandParallelism, 1)
            let restore = WorldPersistence.restoreCommands(from: archive, available: [.round], colors: [.ice], limit: 4)
            XCTAssertEqual(restore.count, 4)
            for tick in 0..<12 {
                let commands: [WorldCommand] = tick == 0 ? restore : []
                let left = serial.step(realElapsed: h, maxSubsteps: 1, commands: commands, obstacles: .empty, discontinuity: false)
                let right = automatic.step(realElapsed: h, maxSubsteps: 1, commands: commands, obstacles: .empty, discontinuity: false)
                guard case let .frame(reference, referenceSnapshot) = left,
                      case let .frame(result, snapshot) = right else {
                    return XCTFail("restore cycle \(cycle) frame \(tick): serial=\(serial.fallbackReason ?? "no frame") automatic=\(automatic.fallbackReason ?? "no frame")")
                }
                XCTAssertEqual(exact(result), exact(reference), "restore complete frame")
                XCTAssertEqual(exact(snapshot), exact(referenceSnapshot), "restore complete snapshot excluding timing")
                XCTAssertEqual(result.worldTime, Double(tick + 1) * h, accuracy: 1e-12)
                XCTAssertEqual(result.bodies.count, 4)
                XCTAssertGreaterThan(result.committedSegments, 0)
                XCTAssertGreaterThan(result.islandSolveCount, 0)
                XCTAssertEqual(result.maximumFinalAwakeIslandCount, 4)
                XCTAssertEqual(result.maximumSolvedIslandBodyCount, 1)
            }
            archive = try serial.archive()
            XCTAssertEqual(try automatic.archive().balloons.count, 4)
        }
    }
}
