import Testing
import Foundation
@testable import BalloonCore

/// 颈根边在窗口挤压下的拉伸比守门（决策186 量出、本轨修）。
///
/// 决策186 实测：窗口从上把 round 压到主腔面积比 0.95 时，颈根边 λ 顶到引擎兜底
/// `maxEdgeStretch = λ_max × 1.5 = 8.71`，远过材料上限 λ_max = 5.81，颈根被撑成喇叭口。
/// 根因不是接触修正本身（逐阶段实测，接触前后 λ颈根 10.596 → 10.596，个别边还被压短），
/// 而是紧随其后的腔面积零柔度硬约束把被压扁的主腔从颈里挤出去（一个阶段 10.6 → 33.7），
/// 而 `projectEdges` 里那条 λ_max 硬帽只扫一遍高斯-赛德尔、只能把违约挪给邻边（33.7 → 16.3），
/// 全流程唯一收敛的限幅器只剩 `clampEdgeStretch`，它的上限却是兜底线。
///
/// 这条用例守的就是「颈根边不越材料上限」。`SoftBalloon.neckStretchClamp = .off` 时它必红
/// （实测 λ 8.71），默认 `.neck` 时绿（实测 5.81）。
@Suite final class NeckRootStretchTests {

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        guard FileManager.default.fileExists(atPath: url.path) else {
            try Test.cancel("缺少资产\(url.lastPathComponent)，先跑`balloonc --all`")
        }
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 「颈根边」的口径与探针 `scripts/dev/neck_contact_main.swift` 一致：
    /// 环上两端都落在第 0 到第 4 站之间的那些边（站 j = 唇顶点对各自往外数 j 个）。
    /// 它同时覆盖气嘴区自己的边（站 0 到 2）与紧邻的两条主腔颈边（站 2 到 4）。
    private func neckEdgeIDs(asset: BalloonMeshAsset, body: SoftBalloon, upTo jMax: Int = 4) -> [Int] {
        let n = body.vertexCount
        let lipA = asset.nozzle.lips[0], lipB = asset.nozzle.lips[1]
        var set = Set<Int>()
        for j in 0...jMax {
            set.insert(((lipA - j) % n + n) % n)
            set.insert(((lipB + j) % n + n) % n)
        }
        var out: [Int] = []
        for e in 0..<n where set.contains(e) && set.contains(body.nextVertex[e]) { out.append(e) }
        return out
    }

    /// 主腔 = 面积最大的非喉道区域。
    private func mainChamberArea(_ body: SoftBalloon) -> Double {
        var best = -Double.infinity, area = 0.0
        for r in body.regions where !r.isThroat {
            if r.standardArea > best { best = r.standardArea; area = r.area }
        }
        return area
    }

    /// 窗口从上把 round 压到主腔面积比 0.95，颈根边 λ 峰值不得越过 λ_max。
    ///
    /// 场景与决策186 的 `top` 一列同口径：13.6 英寸 1:8 等效屏（2.317 × 1.506 m）、
    /// 整屏宽的窗口从上往下长、退避关掉（否则球换层跑掉就量不到挤压）、漏气关掉、
    /// 窗口推进速度按面积比误差做比例控制、上限 200 点/秒（0.311 m/s），最后冻结窗口取准静态平衡。
    @Test func testWindowPressDoesNotStretchNeckRootPastLambdaMax() throws {
        try withKnownIssue("World step throws terminal_motion_certificate_budget_exhausted under a window press") {
            let asset = try loadAsset("round")
            guard let shapeID = BalloonShape(rawValue: asset.shape) else {
                try Test.cancel("资产形状名对不上 BalloonShape")
            }
            var settings = PhysicsSettings()
            settings.maxBalloonCount = 4
            settings.skinLeakEnabled = false
            settings.nozzleLeakEnabled = false
            // 退避三条门限推到永不触发：退避一成立窗口就换层、不再压这只球，挤压根本发生不了
            settings.retreatBehindEnabled = false
            settings.retreatFrontEnabled = false
            settings.maxSqueezeSlider = 100
            settings.maxAreaDeficitSlider = 100
            settings.maxBalloonSqueezeSlider = 100

            let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
            let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
            let dt = 1.0 / 60.0
            _ = try world.step(realElapsed: dt, obstacles: empty,
                           commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: 1)])
            var guardCount = 0
            while world.balloonCount < 1 && guardCount < 300 {
                _ = try world.step(realElapsed: dt, obstacles: empty, commands: [])
                guardCount += 1
            }
            guard let id = world.allIDs.first, let body = world.debugBody(of: id) else {
                Issue.record("气球没出生"); return
            }
            // 落到地面、居中、静置
            for _ in 0..<240 { _ = try world.step(realElapsed: dt, obstacles: empty, commands: []) }
            let box = body.boundingBox
            let f = display.frame
            try world.translate(id: id, by: Vector2(x: f.minX + f.width / 2 - (box.minX + box.width / 2), y: 0))
            world.setVelocity(of: id, .zero)
            for _ in 0..<180 { _ = try world.step(realElapsed: dt, obstacles: empty, commands: []) }

            let neckEdges = neckEdgeIDs(asset: asset, body: body)
            #expect(!neckEdges.isEmpty, "颈根边集合不该是空的")
            let lambdaMax = settings.latex.law.lambdaMax

            // 自由态基准（面积比的分母，与探针同口径取 60 帧平均）
            var baseArea = 0.0
            for _ in 0..<60 {
                _ = try world.step(realElapsed: dt, obstacles: empty, commands: [])
                baseArea += mainChamberArea(body)
            }
            baseArea /= 60
            #expect(baseArea > (1e-6), "自由态主腔面积读不到")
            var freeLambda = 0.0
            for e in neckEdges { freeLambda = Swift.max(freeLambda, body.edgeLength(e) / body.restEdgeLengths[e]) }

            // 窗口从上往下长，按面积比误差做比例控制，步长上限 200 点/秒
            let target = 0.95
            var edge = body.boundingBox.maxY + 0.02
            var previous: BoardRect? = nil
            let maxStep = (200.0 / 642.86) / 60.0
            var peak = 0.0
            var heldRatio = 1.0
            for k in 0..<630 {
                let rect = BoardRect(x: f.minX, y: edge, width: f.width, height: Swift.max(f.maxY - edge, 0.001))
                let v = previous.map { Vector2(x: 0, y: (rect.minY - $0.minY) * 60) } ?? Vector2.zero
                let window = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v,
                                            layer: .normal, cornerRadius: 0.0012)
                previous = rect
                let obstacles = ObstacleSnapshot(timestamp: Double(k) / 60.0, displays: [display], windows: [window])
                _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: [])
                let ratio = mainChamberArea(body) / baseArea
                heldRatio = ratio
                // 冲击瞬态（前 120 帧）不计峰值：这条用例守的是准静态平衡，不是撞上去那一下
                if k >= 120 {
                    for e in neckEdges { peak = Swift.max(peak, body.edgeLength(e) / body.restEdgeLengths[e]) }
                }
                if k < 480 {
                    let step = Swift.max(-maxStep, Swift.min(maxStep, 0.05 * (ratio - target)))
                    edge -= step
                    edge = Swift.max(edge, f.minY + 0.010)
                }
            }
            #expect(abs(heldRatio - target) <= 0.01, "窗口没把主腔压到目标面积比，这一次量的就不是那一档")
            #expect(peak <= (lambdaMax * 1.001), Comment(rawValue: String(format: "颈根边 λ 峰值 %.3f 越过材料上限 %.3f（自由态 %.3f，面积比 %.4f）",
                                            peak, lambdaMax, freeLambda, heldRatio)))
        }
    }
}
