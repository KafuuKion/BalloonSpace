import Testing
import Foundation
import simd
import BalloonCore
@testable import BalloonMeshKit
import BalloonSolverV3

@Suite final class PatternUVStabilityTests {
    private static var assetsV2Directory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes-v2", isDirectory: true)
    }

    private func loadRoundLegacyBridge() throws -> BalloonMeshAsset {
        let data = try Data(contentsOf: Self.assetsV2Directory.appendingPathComponent("round.balloonmesh2"))
        return try BalloonMeshAssetV2.load(data).toLegacyAsset()
    }

    @Test func testUVIsWeldedToTheSkinThroughEveryKindOfDeformation() throws {
        let asset = try loadRoundLegacyBridge()
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        let world = SolverV3RuntimeWorld(settings: settings, assetsDirectory: Self.assetsV2Directory)
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3, height: 3))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var snapshot = world.step(dt: dt, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        for _ in 0..<60 { snapshot = world.step(dt: dt, obstacles: obstacles, commands: []) }
        let id = try #require(snapshot.balloons.first?.id)

        var reference: [SIMD2<Float>]?
        var maxVertexTravel: Float = 0

        func run(_ label: String, frames: Int, command: (Int, BalloonSnapshot) -> [WorldCommand]) {
            for k in 0..<frames {
                guard let before = snapshot.balloons.first(where: { $0.id == id }) else { continue }
                snapshot = world.step(dt: dt, obstacles: obstacles, commands: command(k, before))
                guard let b = snapshot.balloons.first(where: { $0.id == id }) else { continue }
                let buffers = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: [], indices: [])
                let uv = buffers.vertices.map(\.uv)
                if let ref = reference {
                    #expect(uv.count == ref.count, "\(label): vertex count changed")
                    for (i, (a, c)) in zip(uv, ref).enumerated() where a != c {
                        Issue.record("\(label) frame \(k): uv[\(i)] drifted from \(c) to \(a)")
                        return
                    }
                } else {
                    reference = uv
                }
                for (i, v) in b.vertices.enumerated() where i < before.vertices.count {
                    maxVertexTravel = max(maxVertexTravel, simd_distance(v, before.vertices[i]))
                }
            }
        }

        run("inflate_max", frames: 90) { k, _ in k == 0 ? [.inflate(id: id, mode: .toMax, cursor: nil)] : [] }
        run("deflate_empty", frames: 90) { k, _ in k == 0 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : [] }
        run("refill_std", frames: 90) { k, _ in k == 0 ? [.inflate(id: id, mode: .fillToStandard, cursor: nil)] : [] }
        for (label, mode, amp) in [("press", SurfaceForceMode.press, -0.045), ("pull", SurfaceForceMode.pull, 0.045)] {
            run(label, frames: 60) { k, b in
                let anchor = b.vertices.max { $0.x < $1.x } ?? b.centroid
                let p = Vector2(x: Double(anchor.x), y: Double(anchor.y))
                if k == 0 { return [.surfaceForceBegin(id: id, worldPoint: p, mode: mode, boosted: false)] }
                if k == 59 { return [.surfaceForceEnd] }
                let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
                let d = p - c
                let len = d.length
                let dir = len > 1e-9 ? d * (1.0 / len) : Vector2(x: 1, y: 0)
                let t = Double(k) / 59.0
                return [.surfaceForceMove(worldPoint: p + dir * (amp * (t < 0.5 ? t * 2 : (1 - t) * 2)))]
            }
        }
        run("grab_fling", frames: 60) { k, b in
            let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
            if k == 0 { return [.grabBegin(id: id, worldPoint: c)] }
            if k == 59 { return [.grabEnd] }
            let t = Double(k) / 59.0
            let s = t < 0.5 ? t * 2 : (1 - t) * 2
            return [.grabMove(worldPoint: c + Vector2(x: 0.09 * s, y: 0.05 * s))]
        }

        #expect(maxVertexTravel > 0.002, "Mesh did not deform meaningfully (maxVertexTravel=\(maxVertexTravel))")
        #expect(reference != nil)
    }

    @Test func testInsertedOutlinePointsCarryInterpolatedUV() throws {
        let asset = try loadRoundLegacyBridge()
        let mesh = BalloonRenderMesh.build(asset: asset, level: 2)
        var settings = PhysicsSettings()
        settings.gravity = 0
        let world = SolverV3RuntimeWorld(settings: settings, assetsDirectory: Self.assetsV2Directory)
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3, height: 3))],
                                         windows: [])
        var snapshot = world.step(dt: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        for _ in 0..<30 { snapshot = world.step(dt: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let b = try #require(snapshot.balloons.first)
        var verts = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: [], indices: []).vertices
        let originalCount = verts.count
        mesh.appendInserted(to: &verts, from: 0)
        #expect(verts.count > originalCount)
        let inserted = verts[originalCount...]
        var distinct = Set<String>()
        for v in inserted {
            #expect(v.uv.x >= -1e-4 && v.uv.x <= 1 + 1e-4)
            #expect(v.uv.y >= -1e-4 && v.uv.y <= 1 + 1e-4)
            distinct.insert("\(v.uv.x),\(v.uv.y)")
        }
        #expect(distinct.count > inserted.count / 2)
    }
}
