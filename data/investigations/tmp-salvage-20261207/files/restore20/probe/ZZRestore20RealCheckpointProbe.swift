import Testing
import Foundation
import BalloonCore
@testable import BalloonSpace

// TEMPORARY (thread X, not for commit): restores the real on-screen checkpoint named by
// BALLOON_RESTORE20_CHECKPOINT through restoreCheckpoint's resource and Core checks.
@Suite struct ZZRestore20RealCheckpointProbe {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")

    @Test func realOnscreenCheckpointRestoresEveryBody() throws {
        guard let path = ProcessInfo.processInfo.environment["BALLOON_RESTORE20_CHECKPOINT"] else { return }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let saved = try JSONDecoder().decode(R141OwnedSession.self, from: data)
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: Self.resources)
        let r141 = Self.resources.appendingPathComponent("R141Owned")
        let index = try Data(contentsOf: r141.appendingPathComponent("accepted-index.json"))
        func payload(_ family: PreparedApprovedHoleGeometry.Family, _ file: String) throws -> BalloonMeshAsset {
            let prepared = try PreparedApprovedHoleGeometry.prepare(indexData: index,
                resourceData: Data(contentsOf: r141.appendingPathComponent(file)), family: family)
            let raw = try #require(try JSONSerialization.jsonObject(with: prepared.content.rawResource) as? [String: Any])
            return try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: try #require(raw["geometry_payload"])))
        }
        let donut = try payload(.donut, "donut.nc7geometry.json")
        let assets = selection.familyAssets + [donut.singleCavity() ?? donut, try payload(.treble, "treble.nc7geometry.json")]
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let digests = try Dictionary(uniqueKeysWithValues: assets.map { ($0.shape, R141OwnedSession.digest(try encoder.encode($0))) })
        let resourceIdentity = try Dictionary(uniqueKeysWithValues: ["settings.json", "accepted-index.json"].map {
            ($0, R141OwnedSession.digest(try Data(contentsOf: r141.appendingPathComponent($0))))
        })
        print("probe resources match:", saved.resources == resourceIdentity,
              "ordinary match:", (saved.ordinaryResources ?? [:]).filter { digests[$0.key] != $0.value }.keys.sorted())
        #expect(saved.matchesConfiguration(resources: resourceIdentity, settings: saved.settings, reconcileCurrentSettings: true))
        let shapes = try saved.admittedMeshShapes(ordinary: digests, custom: [:])
        let world = PhysicsWorld.makeSharedWetReferenceFuture(settings: saved.settings, rng: RandomSource(seed: 917),
            birthMaterialPolicies: selection.policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        world.transactionalFrames = true
        world.numericalContactMetersPerPixel = 0.00095803864662066113
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3.9394549149041587, height: 2.5464667227177173))
        let obstacles = ObstacleSnapshot(timestamp: saved.simTime, displays: [display], windows: QuitRestoreBalloonCountTests.windows)
        let frame = try world.restoreOwnedCheckpoint(try #require(saved.worldState), obstacles: obstacles, assets: assets)
        let digest = try R141OwnedSession.frameDigest(frame)
        print("probe restored", frame.metadata.balloons.count, "bodies; shapes admitted", shapes.sorted(),
              "exactStateMatch", digest == saved.frameDigest,
              "ids", frame.metadata.balloons.map { "\($0.id):\($0.shape.rawValue):\($0.layer.rawValue)" })
        #expect(frame.metadata.balloons.count == 20)
        #expect(digest == saved.frameDigest)
        var next = frame
        for k in 0..<30 {
            next = try world.stepOwned(realElapsed: 1.0 / 60, obstacles: ObstacleSnapshot(timestamp: saved.simTime + Double(k) / 60,
                displays: [display], windows: QuitRestoreBalloonCountTests.windows), commands: [], substepsPerFrame: 4)
        }
        print("probe after 30 steps:", next.metadata.balloons.count)
        #expect(next.metadata.balloons.count == 20)
    }
}
