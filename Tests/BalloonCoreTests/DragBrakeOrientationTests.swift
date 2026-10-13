import XCTest
@testable import BalloonCore

/// 拖拽的渐进阻力与气球朝向（需求方2026-09-17：「treble 横躺就拖不动，竖立又能拖」）。
///
/// `PhysicsWorld.applyGrabSpring` 把 `deformationBrake` **整体乘在抓取合力上**，
/// 返回0就等于松手。而 `deformationRisk` 沿**固定的世界坐标轴**(1,0)与(0,1)量投影宽度，
/// 分母 `goalWidth` 投影的是 `restPositions`——**参考朝向下**的静息形状。
/// 于是把一只细长的气球整体转90度，分子换了、分母没换，判据就把「纯刚体旋转」读成「被压扁」。
///
/// **刚体旋转的形变量按定义是零**，所以这一组用例是可以写死的：
/// 旋转前后的濒危度必须相等。它同时解释了需求方报的全部四条观察
/// （出生时能拖、稳定横躺后拖不动、其他球撞它仍能推动、拖动中转到横躺就丢手、转回去又抓住）。
final class DragBrakeOrientationTests: XCTestCase {

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 绕质心刚体旋转。顶点位置与子步起点一起转，不注入速度。
    private func rotateFreshFixture(_ body: SoftBalloon, by radians: Double) throws {
        try body.beginExplicitRebuild(reason: "drag_brake_static_orientation_setup")
        var c = Vector2.zero
        for i in 0..<body.vertexCount { c = c + body.positions[i] }
        c = c * (1.0 / Double(body.vertexCount))
        let cs = cos(radians), sn = sin(radians)
        for i in 0..<body.vertexCount {
            let d = body.positions[i] - c
            body.setVertex(i, position: c + Vector2(x: d.x * cs - d.y * sn, y: d.x * sn + d.y * cs))
        }
        try body.sealColdProvenance(reason: "drag_brake_static_orientation_setup")
    }

    /// 真正的判据：刚体旋转不该改变形变濒危度，更不该把拖拽刹车踩到底。
    func testRigidRotationMustNotChangeTheDeformationRisk() throws {
        // 与 `applyGrabSpring` 里一致：limit 取 `surfaceForceMaxDepthFraction` 与 0.05 的较大者
        let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
        var rows: [(String, Double, Double, Double, Double)] = []
        for name in ["round", "heart", "treble", "notes", "donut", "bunny", "rabbit-cookie"] {
            guard let asset = try? loadAsset(name) else { continue }
            let (body, _) = try MeshInstantiation.makeBalloon(asset: asset)
            let risk0 = body.deformationRisk(limit: limit)
            let brake0 = body.deformationBrake(limit: limit)
            try rotateFreshFixture(body, by: .pi / 2)
            let risk90 = body.deformationRisk(limit: limit)
            let brake90 = body.deformationBrake(limit: limit)
            rows.append((name, risk0, risk90, brake0, brake90))
        }
        print("| 形状 | 濒危度(参考朝向) | 濒危度(转90度) | 拖拽刹车(参考朝向) | 拖拽刹车(转90度) |")
        print("|---|---|---|---|---|")
        for r in rows {
            print(String(format: "| %@ | %.3f | %.3f | %.3f | %.3f |", r.0, r.1, r.2, r.3, r.4))
        }
        for r in rows {
            XCTAssertEqual(r.2, r.1, accuracy: 0.02,
                           "\(r.0)：刚体旋转90度把濒危度从\(r.1)改成了\(r.2)，形变判据不是旋转不变的")
            XCTAssertGreaterThan(r.4, 0.5,
                                 "\(r.0)：转90度之后拖拽刹车只剩\(r.4)，抓取合力被乘掉了，用户会感到拖不动")
        }
    }

    /// 逐角度扫一遍，把「转到哪个角度会丢手」画出来。
    /// 需求方报的是「一转到横躺就丢、转回去又抓住」，这一条把那个角度区间量出来。
    func testBrakeAcrossOrientations() throws {
        let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
        for name in ["treble", "rabbit-cookie", "round"] {
            guard let asset = try? loadAsset(name) else { continue }
            var line = "\(name)："
            for deg in stride(from: 0, through: 180, by: 15) {
                let (body, _) = try MeshInstantiation.makeBalloon(asset: asset)
                try rotateFreshFixture(body, by: Double(deg) * .pi / 180)
                line += String(format: " %d度=%.2f", deg, body.deformationBrake(limit: limit))
            }
            print(line)
        }
    }
}
