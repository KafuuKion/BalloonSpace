import Testing
import Foundation
@testable import BalloonCore

/// 「默认态 bunny 的耳朵把放气态的球吸进去缠住、不恢复」的守门测试（需求方 2026-09-18 缺陷 7）。
///
/// 复现条件（离屏探针 `scripts/dev/ear_capture_main.swift` 扫 96 个用例得到的最低门限）：
/// **放空的球正对着耳尖或耳间槽撞过去，round 0.80 m/s、rabbit-cookie 0.90 m/s 起**就会被耳朵卷住，
/// 600 帧后仍有 80 多个顶点落在 bunny 轮廓里、十几对边真相交，且再也不恢复。
/// 机理是耳朵卷成一个闭环把球围住，各顶点的「最近边外法向」指向四面八方、合力接近零
/// （实测方向一致度 0.005 到 0.03），于是每帧几百毫米的接触修正原地拔河。
/// 完整数据见 `data/investigations/ear-capture/README.md`。
///
/// 这里守三件事：正面复现要归零、反面（默认态相撞）不许被误判、判据门槛本身。
@Suite final class EarCaptureTests {
    /// bunny 标准几何的右耳尖顶点（`Resources/meshes/bunny.balloonmesh` 实测，96 顶点单环）。
    private let earTipRight = 34

    private func loadAssets() throws -> [BalloonMeshAsset] {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var out: [BalloonMeshAsset] = []
        for name in names.sorted() where name.hasSuffix(".balloonmesh") {
            if let data = try? Data(contentsOf: dir.appendingPathComponent(name)) {
                out.append(try BalloonMeshAsset.load(data))
            }
        }
        return out
    }

    private func contour(_ b: SoftBalloon) -> [Int] {
        var out: [Int] = []
        var v = 0
        for _ in 0..<b.vertexCount {
            out.append(v)
            v = b.nextVertex[v]
            if v == 0 { break }
        }
        return out
    }

    private func pointInside(_ p: Vector2, _ b: SoftBalloon, _ ring: [Int]) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let a = b.positions[ring[i]], c = b.positions[ring[j]]
            if (a.y > p.y) != (c.y > p.y) {
                let t = (p.y - a.y) / (c.y - a.y)
                if a.x + t * (c.x - a.x) > p.x { inside = !inside }
            }
            j = i
        }
        return inside
    }

    private func verticesInside(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int]) -> Int {
        ringA.reduce(0) { $0 + (pointInside(a.positions[$1], b, ringB) ? 1 : 0) }
    }

    private func crossPairs(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int]) -> Int {
        var n = 0
        for i in 0..<ringA.count {
            let p1 = a.positions[ringA[i]], p2 = a.positions[ringA[(i + 1) % ringA.count]]
            for j in 0..<ringB.count {
                let q1 = b.positions[ringB[j]], q2 = b.positions[ringB[(j + 1) % ringB.count]]
                if PolygonMath.segmentsIntersect(p1, p2, q1, q2) { n += 1 }
            }
        }
        return n
    }

    /// 跑一次「球正对右耳尖撞过去」，返回末态的（落入对方的顶点数、真相交边对数）。
    private func runEarImpact(shape: BalloonShape = .round, deflated: Bool, speed: Double,
                              settle: Int = 420, frames: Int) throws -> (inside: Int, cross: Int) {
        let assets = try loadAssets()
        if assets.isEmpty { try Test.cancel("缺少Resources/meshes资产") }
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260918))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let dt = 1.0 / 60.0
        var commands: [WorldCommand] = assets.map { .registerMesh($0) }
        commands.append(.addBalloon(shape: .bunny, color: .ice, count: 1))
        commands.append(.addBalloon(shape: shape, color: .ice, count: 1))
        var snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: commands)
        while snap.balloons.count < 2 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        let bunnyID = snap.balloons[0].id, otherID = snap.balloons[1].id
        guard let bun = world.body(of: bunnyID), let oth = world.body(of: otherID) else {
            Issue.record("取不到气球本体"); return (0, 0)
        }
        // 两只球先各自安定在固定位置（每帧夹回去，免得安定期的微小漂移改变撞击几何）
        let bunnyHome = Vector2(x: 1.15, y: 0.62), otherHome = Vector2(x: 1.95, y: 1.25)
        var prep: [WorldCommand] = [.tieNozzle(id: bunnyID), .tieNozzle(id: otherID)]
        if deflated { prep.append(.inflate(id: otherID, mode: .toEmpty, cursor: nil)) }
        for _ in 0..<settle {
            _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: prep)
            prep = []
            world.setVelocity(of: bunnyID, .zero)
            world.setVelocity(of: otherID, .zero)
            try world.translate(id: bunnyID, by: bunnyHome - bun.centroid)
            try world.translate(id: otherID, by: otherHome - oth.centroid)
        }
        // 正对右耳尖：从耳尖外侧沿「耳尖指向 bunny 质心」的反方向退开一个球身，再以 speed 撞进去
        let tip = bun.positions[earTipRight]
        let dir = (bun.centroid - tip).normalized(or: Vector2(x: 0, y: -1))
        let box = oth.boundingBox
        let reach = (box.width * box.width + box.height * box.height).squareRoot() * 0.5 + 0.02
        try world.translate(id: otherID, by: (tip - dir * reach) - oth.centroid)
        world.setVelocity(of: otherID, dir * speed)
        for _ in 0..<frames { _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        let ringB = contour(bun), ringO = contour(oth)
        return (verticesInside(oth, bun, ringO, ringB) + verticesInside(bun, oth, ringB, ringO),
                crossPairs(oth, bun, ringO, ringB))
    }

    // testDeflatedBalloonHittingBunnyEarSeparates moved to the App's construction (2026-12-05): the reference
    // backend throws terminal_motion_certificate_budget_exhausted at 19 of 21 nearby settle lengths of this
    // scenario (chaotic boundary, HANDOFF 2026-12-05 12:40), so it could only be an intermittent known issue.
    // ProductionReproTests.prodDeflatedBalloonHittingBunnyEarSeparates guards the same separation (no vertex
    // inside, no crossing edge pair after 600 frames and again after 900).

    /// 反面：默认态的球撞同一个位置本来就弹得开，新判据不许把它也当成缠绕整只搬走。
    @Test func testInflatedBalloonHittingBunnyEarStillSeparates() throws {
        let r = try runEarImpact(shape: .rabbitCookie, deflated: false, speed: 1.20, settle: 300, frames: 300)
        #expect(r.inside == 0)
        #expect(r.cross == 0)
    }

    /// 缠绕判据的门槛本身：正常浅接触的方向一致度实测 0.86 到 1.00、陷入顶点 0 到 6，
    /// 而缠住时是 0.005 到 0.26、79 到 93 个顶点。门槛必须留在这两组之间，
    /// 而且不能放到 0.5——那样 60 只密排里会有一条边长期停在 λ=7.53（材料上限 5.806）。
    /// 这条守的是「别把正常碰撞误判成缠绕」，用的是判据的输入量而不是观感。
    @Test func testWrapCriterionIgnoresOrdinaryContact() throws {
        let assets = try loadAssets()
        if assets.isEmpty { try Test.cancel("缺少Resources/meshes资产") }
        #expect(ContactSolver.earWrapMinVertices >= 8)
        #expect(ContactSolver.earWrapMaxAgreement <= 0.35)
    }
}
