import Testing
import Foundation
@testable import BalloonCore
@testable import BalloonMeshKit

/// 生成的资产在产品路径（`PhysicsWorld`）上的连续性检查：需求方2026-09-15要求确认「实际渲染中是否会出现异常或跳变」。
/// 逐帧比较快照顶点，检查非有限值、单帧位移、拉伸比越界与形态参数跳变；渲染读的就是这份快照。
@Suite final class AssetRuntimeTests {
    static let shapes = ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie"]

    func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        guard FileManager.default.fileExists(atPath: url.path) else {
            try Test.cancel("缺少资产\(url.lastPathComponent)，先跑`balloonc --all`")
        }
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 决策155：极限充气时，被拉伸的附肢（耳、脚这类喉道）应当**长过标准面积**。
    /// 决策118给喉道目标加的封顶原本把「充气程度」截到1.0，于是封顶恒等于标准面积，
    /// 附肢在过充时一点也长不大——rabbit-cookie的极限尺寸因此比资产帧小6.8%。
    @Test func testStretchedThroatsGrowPastStandardAtMaxInflation() throws {
        // 这两个形状的附肢（兔耳、饼干脚）正是被封住的那一类：锚λ在4上下
        for shape in ["bunny", "rabbit-cookie"] {
            let asset = try loadAsset(shape)
            guard let shapeID = BalloonShape(rawValue: asset.shape) else { continue }
            var settings = PhysicsSettings()
            settings.skinLeakEnabled = false
            settings.nozzleLeakEnabled = false
            settings.overInflationRecoverySlider = 0
            settings.gravity = 0
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
            let obstacles = ObstacleSnapshot(timestamp: 0,
                                             displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))],
                                             windows: [])
            let dt = 1.0 / 60.0
            var snapshot = try world.step(realElapsed: dt, obstacles: obstacles,
                                      commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: 1)])
            for _ in 0..<120 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
            guard let id = snapshot.balloons.first?.id else { Issue.record("\(shape) 未出生"); continue }
            _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: [.inflate(id: id, mode: .toMax, cursor: nil)])
            for _ in 0..<900 { _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
            guard let body = world.debugBody(of: id) else { Issue.record("\(shape) 取不到本体"); continue }
            // 被拉伸的附肢：锚λ大于2的喉道（气嘴的锚λ只有1.15，走的是另一条分支）
            let stretched = body.regions.filter { $0.isThroat && ($0.branchLambda ?? 0) > 2.0 }
            #expect(!stretched.isEmpty, "\(shape) 应当有被拉伸的附肢")
            for r in stretched {
                #expect(r.area > (r.standardArea * 1.05), "\(shape) 的\(r.name)极限时应当明显长过标准面积，实测比值\(r.area / r.standardArea)")
            }
        }
    }

    // testInflateDeflateSnapshotsAreContinuous moved to the App's construction (2026-12-05): the reference
    // backend throws terminal_motion_certificate_budget_exhausted during inflate/deflate, a certificate path
    // the App's World (.ownedProduction, HANDOFF 2026-12-05 06:50) does not run. The same four stages and the
    // same per-frame bounds run for all seven App families in
    // ProductionReproTests.prodInflateDeflateSnapshotsAreContinuous (BalloonCoreTests).
}
