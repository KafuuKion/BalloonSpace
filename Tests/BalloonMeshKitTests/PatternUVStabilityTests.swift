import XCTest
import simd
import BalloonCore
@testable import BalloonMeshKit

/// 花纹在形变中的稳定性（决策162，需求方2026-09-17要求：
/// 「测试一下花纹／图案是否会存在跳变和不合逻辑的拉伸／错位」「也需要测试受到外力形变时是否存在跳变」）。
///
/// 这是**结构性**的证明，不是看图：花纹在着色器里只由顶点的`uv`决定，而`uv`来自资产的参考三角化、
/// 逐顶点固定不变。只要能证明送进GPU的`uv`在整段形变里逐位不变，
/// 花纹就不可能相对球皮滑移、错位或跳变——它是**画在橡胶上**的。
///
/// 另有一条端到端的离屏实测（`BalloonSpace --pattern-stability`），带「关掉花纹」的对照组，
/// 结论记在决策162：放空阶段两组都会跳，是球皮皱缩自叠导致的采样跳变，与花纹无关。
final class PatternUVStabilityTests: XCTestCase {

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("缺少资产\(url.lastPathComponent)，先跑`balloonc --all`")
        }
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 充气、放空、按压、拉扯、抓住甩动全过程里，每个顶点的`uv`都必须**逐位**不变。
    func testUVIsWeldedToTheSkinThroughEveryKindOfDeformation() throws {
        let asset = try loadAsset("round")
        let shape = try XCTUnwrap(BalloonShape(rawValue: asset.shape))
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 5))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3, height: 3))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var snapshot = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset), .addBalloon(shape: shape, color: .ice, count: 1)])
        for _ in 0..<120 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        let id = try XCTUnwrap(snapshot.balloons.first?.id)

        var reference: [SIMD2<Float>]?
        var maxVertexTravel: Float = 0
        var sawLargeDeformation = false

        /// 跑一段，逐帧建**渲染实际消费的那份**顶点缓冲，比对uv。
        func run(_ label: String, frames: Int, command: @escaping (Int, BalloonSnapshot) -> [WorldCommand]) throws {
            for k in 0..<frames {
                let before = try XCTUnwrap(snapshot.balloons.first { $0.id == id })
                snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: command(k, before))
                let b = try XCTUnwrap(snapshot.balloons.first { $0.id == id })
                let buffers = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: [], indices: [])
                let uv = buffers.vertices.map { $0.uv }
                if let ref = reference {
                    XCTAssertEqual(uv.count, ref.count, "\(label)：顶点数变了，uv就没法逐位比")
                    for (i, (a, c)) in zip(uv, ref).enumerated() where a != c {
                        XCTFail("\(label)第\(k)帧：顶点\(i)的uv从\(c)变成了\(a)。"
                                + "uv一动，花纹就会相对球皮滑移")
                        return
                    }
                } else {
                    reference = uv
                }
                // 顺带记录这一段到底把球变形到什么程度，免得「uv不变」是因为压根没动
                for (i, v) in b.vertices.enumerated() where i < before.vertices.count {
                    maxVertexTravel = Swift.max(maxVertexTravel, simd_distance(v, before.vertices[i]))
                }
            }
        }

        try run("充到极限", frames: 240) { k, _ in k == 0 ? [.inflate(id: id, mode: .toMax, cursor: nil)] : [] }
        try run("放空", frames: 240) { k, _ in k == 0 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : [] }
        try run("重新充到标准", frames: 240) { k, _ in k == 0 ? [.inflate(id: id, mode: .toStandard, cursor: nil)] : [] }
        // 外力：按压与拉扯球皮，各往复一次
        for (label, mode, amp) in [("按压球皮", SurfaceForceMode.press, -0.045),
                                   ("拉扯球皮", SurfaceForceMode.pull, 0.045)] {
            try run(label, frames: 150) { k, b in
                let anchor = b.vertices.max { $0.x < $1.x } ?? b.centroid
                let p = Vector2(x: Double(anchor.x), y: Double(anchor.y))
                if k == 0 { return [.surfaceForceBegin(id: id, worldPoint: p, mode: mode, boosted: false)] }
                if k == 149 { return [.surfaceForceEnd] }
                let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
                let d = p - c
                let len = d.length
                let dir = len > 1e-9 ? d * (1.0 / len) : Vector2(x: 1, y: 0)
                let t = Double(k) / 149.0
                return [.surfaceForceMove(worldPoint: p + dir * (amp * (t < 0.5 ? t * 2 : (1 - t) * 2)))]
            }
        }
        try run("抓住并甩动", frames: 150) { k, b in
            let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
            if k == 0 { return [.grabBegin(id: id, worldPoint: c)] }
            if k == 149 { return [.grabEnd] }
            let t = Double(k) / 149.0
            let s = t < 0.5 ? t * 2 : (1 - t) * 2
            return [.grabMove(worldPoint: c + Vector2(x: 0.09 * s, y: 0.05 * s))]
        }

        sawLargeDeformation = maxVertexTravel > 0.002
        XCTAssertTrue(sawLargeDeformation,
                      "这一段必须真的把球变形过，否则「uv不变」什么也证明不了（实测单帧最大顶点位移\(maxVertexTravel) m）")
        XCTAssertNotNil(reference)
    }

    /// 轮廓细分插进去的点也要有连续的`uv`：它们按t线性插值，
    /// 若漏掉这一项，花纹会在轮廓一圈突然断开。
    func testInsertedOutlinePointsCarryInterpolatedUV() throws {
        let asset = try loadAsset("round")
        let mesh = BalloonRenderMesh.build(asset: asset, level: 2)
        let shape = try XCTUnwrap(BalloonShape(rawValue: asset.shape))
        var settings = PhysicsSettings()
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 5))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3, height: 3))],
                                         windows: [])
        var snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                  commands: [.registerMesh(asset), .addBalloon(shape: shape, color: .ice, count: 1)])
        for _ in 0..<60 { snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let b = try XCTUnwrap(snapshot.balloons.first)
        var verts = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: [], indices: []).vertices
        let originalCount = verts.count
        mesh.appendInserted(to: &verts, from: 0)
        XCTAssertGreaterThan(verts.count, originalCount, "应当插入了细分点")
        // 插入点的uv必须落在[0,1]内且不是默认的(0,0)堆叠
        let inserted = verts[originalCount...]
        var distinct = Set<String>()
        for v in inserted {
            XCTAssertTrue(v.uv.x >= -1e-4 && v.uv.x <= 1 + 1e-4, "插入点uv.x越界：\(v.uv.x)")
            XCTAssertTrue(v.uv.y >= -1e-4 && v.uv.y <= 1 + 1e-4, "插入点uv.y越界：\(v.uv.y)")
            distinct.insert("\(v.uv.x),\(v.uv.y)")
        }
        XCTAssertGreaterThan(distinct.count, inserted.count / 2,
                             "插入点的uv大量重复，说明没有按t插值，花纹会在轮廓处断开")
    }
}
