import Foundation
import Testing
@testable import BalloonSpace
import BalloonCore
import BalloonSolverV3

@Suite("Phase 3 Coordinator Integration")
struct Phase3CoordinatorIntegrationTests {
    private static var assetsDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes-v2", isDirectory: true)
    }

    private func allShapes() -> [BalloonShape] {
        [.round, .heart, .bunny, .notes, .rabbitCookie, .donut, .treble]
    }

    @Test("BalloonSimulationCoordinator steps all 7 shapes and full WorldCommand contract")
    func simulationCoordinatorFullContract() {
        var settings = AppSettings()
        settings.physicsHz = 60
        let coordinator = BalloonSimulationCoordinator(settings: settings, assetsDirectory: Self.assetsDirectory)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.0, height: 1.3))
        let dock = WindowObstacle(
            id: 999,
            frame: BoardRect(x: 0, y: 0, width: 2.0, height: 0.14),
            layer: .normal,
            blocksAllBalloonLayers: true
        )
        let obstacles = ObstacleSnapshot(displays: [display], windows: [dock])

        var cmds: [WorldCommand] = []
        for shape in allShapes() {
            cmds.append(.addBalloon(shape: shape, color: .ice, decor: .none, count: 1))
        }
        var snap = coordinator.stepOnceForTesting(obstacles: obstacles, commands: cmds)
        #expect(snap.balloons.count == 7)
        for b in snap.balloons {
            #expect(b.loopSizes.count == (b.shape == .donut || b.shape == .treble ? 2 : 1))
            #expect(b.centroid.y >= 0.10, "Dock blocksAllBalloonLayers keeps all balloons above Dock")
        }

        let first = snap.balloons[0]
        let second = snap.balloons[1]
        let target = Vector2(x: Double(first.centroid.x) + 0.12, y: Double(first.centroid.y) + 0.08)
        snap = coordinator.stepOnceForTesting(obstacles: obstacles, commands: [
            .inflate(id: first.id, mode: .once, cursor: nil),
            .connect(idA: first.id, idB: second.id),
            .setLayer(ids: [first.id], layer: .front, sticky: true),
            .grabBegin(id: first.id, worldPoint: Vector2(x: Double(first.centroid.x), y: Double(first.centroid.y))),
            .grabMove(worldPoint: target),
            .grabEnd,
        ])
        #expect(snap.connections.contains(where: { $0.kind == .rubberBandBalloon }))
        #expect(snap.balloons.first(where: { $0.id == first.id })?.layer == .front)

        snap = coordinator.stepOnceForTesting(obstacles: obstacles, commands: [.pause])
        #expect(snap.isPaused)
        snap = coordinator.stepOnceForTesting(obstacles: obstacles, commands: [.resume])
        #expect(!snap.isPaused)
    }

    @Test("BalloonPersistenceCoordinator saves, loads, and generates restore commands")
    func persistenceArchiveRoundtrip() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("balloon-v3-persist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let settings = AppSettings()
        let coordinator = BalloonSimulationCoordinator(settings: settings, assetsDirectory: Self.assetsDirectory)
        let obstacles = ObstacleSnapshot(displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.0, height: 1.3))], windows: [])
        let snap = coordinator.stepOnceForTesting(obstacles: obstacles, commands: [
            .addBalloon(shape: .round, color: .rose, decor: .none, count: 1),
            .addBalloon(shape: .donut, color: .ice, decor: .none, count: 1),
        ])

        let persistence = BalloonPersistenceCoordinator(directory: tmp)
        persistence.saveNow(snapshot: snap, windows: obstacles.windows)

        let loaded = persistence.loadArchive()
        #expect(loaded?.version == 3)
        #expect(loaded?.balloons.count == 2)
        if let loaded {
            let restore = BalloonPersistenceCoordinator.restoreCommands(from: loaded, limit: 10)
            let hasRound = restore.contains {
                if case .restoreBalloon(shape: .round, color: _, position: _, fill: _, species: _, tied: _,
                                          autoInflating: _, layer: _, decor: _, layerIsExplicit: _,
                                          retreatDisabled: _, neckSoftnessOverride: _, neckSoftnessDefault: _,
                                          sizeScale: _, sizeMultiplier: _, ordinaryGasArchive: _,
                                          ordinaryMaterialArchive: _, ordinaryFluidArchive: _) = $0 { return true }
                return false
            }
            let hasDonut = restore.contains {
                if case .restoreBalloon(shape: .donut, color: _, position: _, fill: _, species: _, tied: _,
                                          autoInflating: _, layer: _, decor: _, layerIsExplicit: _,
                                          retreatDisabled: _, neckSoftnessOverride: _, neckSoftnessDefault: _,
                                          sizeScale: _, sizeMultiplier: _, ordinaryGasArchive: _,
                                          ordinaryMaterialArchive: _, ordinaryFluidArchive: _) = $0 { return true }
                return false
            }
            #expect(hasRound && hasDonut)
        }
    }

    @Test("BalloonPersistenceCoordinator incremental preference diffing updates changed physics fields")
    func incrementalPreferenceDiff() {
        var initial = AppSettings()
        initial.softness = 50
        initial.gravity = 9.81

        var edited = initial
        edited.softness = 75

        let base = NC7AppliedSettings.physics(initial)
        let updated = BalloonPersistenceCoordinator.applyingPreferenceEdits(edited, replacing: initial, to: base)
        #expect(updated.softness == 75)
        #expect(updated.gravity == 9.81)
    }
}
