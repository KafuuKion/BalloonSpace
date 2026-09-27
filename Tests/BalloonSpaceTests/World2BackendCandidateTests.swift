import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

final class World2BackendCandidateTests: XCTestCase {
    private func roundAsset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    func testCandidateConsumesFrameCommandsAndAdmitsSafeDisplay() throws {
        let round = try roundAsset()
        let candidate = World2BackendCandidate(assets: [round], settings: PhysicsSettings())
        let born = candidate.step(realElapsed: 0, maxSubsteps: 4,
                                  commands: [.registerMesh(round), .addBalloon(shape: .round, color: .ice, count: 1)],
                                  obstacles: .empty, discontinuity: false)
        guard case let .frame(first) = born else { return XCTFail("candidate did not accept N1 birth") }
        XCTAssertEqual(first.bodies.map(\.id), [1])
        let window = WindowObstacle(id: 73, frame: BoardRect(x: 2, y: 2, width: 0.2, height: 0.2))
        let changed = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                     commands: [.setSizeMultiplier(id: 1, value: 2), .selectionChanged(ids: [1])],
                                     obstacles: ObstacleSnapshot(windows: [window]), discontinuity: true)
        guard case let .frame(second) = changed else { return XCTFail("candidate did not accept Q73/N2 frame") }
        XCTAssertEqual(second.bodies[0].sizeMultiplier, 2)
        XCTAssertTrue(second.bodies[0].isSelected)
        XCTAssertTrue(second.bodies[0].areaResidual.isFinite)
        XCTAssertEqual(second.windows.map(\.id), [73])
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let displayed = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4, commands: [],
                                       obstacles: ObstacleSnapshot(displays: [display]), discontinuity: false)
        guard case let .frame(third) = displayed else { return XCTFail("safe display must advance the candidate") }
        XCTAssertEqual(third.bodies.map(\.id), [1])
        XCTAssertEqual(third.worldTime, second.worldTime + 1.0 / 240.0, accuracy: 1e-12)
    }

    func testCandidateStopsOnlyWhenCrowdedBirthNeedsRecovery() throws {
        let round = try roundAsset()
        let candidate = World2BackendCandidate(assets: [round], settings: PhysicsSettings())
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let window = WindowObstacle(id: 9, frame: display.frame)
        let blocked = candidate.step(realElapsed: 0, maxSubsteps: nil,
                                     commands: [.addBalloon(shape: .round, color: .ice, count: 1)],
                                     obstacles: ObstacleSnapshot(displays: [display], windows: [window]), discontinuity: false)
        guard case let .fellBack(reason) = blocked else { return XCTFail("crowded birth needs the missing recovery path") }
        XCTAssertTrue(reason.contains("self-intersection"))
        if case .inactive = candidate.step(realElapsed: 0, maxSubsteps: nil, commands: [],
                                           obstacles: .empty, discontinuity: false) {} else {
            XCTFail("candidate must stay inactive after fallback")
        }
    }

    func testCandidateRejectsUnsupportedConnectionWithoutSkippingIt() throws {
        let candidate = World2BackendCandidate(assets: [try roundAsset()], settings: PhysicsSettings())
        let result = candidate.step(realElapsed: 0, maxSubsteps: nil,
                                    commands: [.connect(idA: 1, idB: 2)],
                                    obstacles: .empty, discontinuity: false)
        guard case .fellBack = result else { return XCTFail("connection must stop candidate") }
        XCTAssertNotNil(candidate.fallbackReason)
    }

    func testCandidateBirthGrabDisplayAndTruthfulArchive() throws {
        let round = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let candidate = World2BackendCandidate(assets: [round], settings: settings)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let obstacles = ObstacleSnapshot(displays: [display])
        let birth = candidate.step(realElapsed: 0, maxSubsteps: 4,
                                   commands: [.addBalloon(shape: .round, color: .ice, count: 1)],
                                   obstacles: obstacles, discontinuity: false)
        guard case let .frame(born) = birth, let point = born.bodies.first?.boundaryPositions.first else {
            return XCTFail("candidate must accept a safe display birth")
        }
        let grabbed = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                     commands: [.grabBegin(id: 1, worldPoint: point),
                                                .grabMove(worldPoint: Vector2(x: point.x + 0.002, y: point.y))],
                                     obstacles: obstacles, discontinuity: false)
        guard case let .frame(held) = grabbed else { return XCTFail("candidate must accept normal-layer grab") }
        XCTAssertTrue(held.bodies[0].isGrabbed)
        XCTAssertEqual(held.bodies[0].id, 1)
        let release = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [.grabEnd],
                                     obstacles: obstacles, discontinuity: false)
        guard case let .frame(free) = release else { return XCTFail("candidate must release the grab") }
        XCTAssertFalse(free.bodies[0].isGrabbed)
        let saved = try candidate.archive()
        XCTAssertEqual(saved.version, 2)
        let decoded = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: JSONEncoder().encode(saved))
        let restored = try WorldPersistence.restoredWorld2Scene(from: decoded, assets: [round],
                                                                settings: settings, obstacles: obstacles)
        XCTAssertEqual(restored.snapshot().bodies[0].id, 1)
        XCTAssertEqual(restored.snapshot().bodies[0].totalMoles, free.bodies[0].totalMoles, accuracy: 1e-10)
        XCTAssertEqual(restored.snapshot().bodies[0].gasComposition.map(\.speciesID), ["air"])
        let continued = try restored.step(realElapsed: 1.0 / 240.0, obstacles: obstacles)
        XCTAssertEqual(continued.bodies[0].id, 1)
        XCTAssertGreaterThan(continued.worldTime, 0)
    }
}
