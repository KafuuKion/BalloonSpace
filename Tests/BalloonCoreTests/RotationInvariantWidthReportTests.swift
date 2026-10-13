import XCTest
@testable import BalloonCore

/// 决策180 的A/B数字（只打印，不加判据——判据在`DragBrakeOrientationTests`里，不动它）。
///
/// 三组数：（一）7个形状在0度与90度的濒危度与拖拽刹车，开关开/关各一遍；
/// （二）treble 逐15度扫描的拖拽刹车；（三）纯刚体旋转下`worstSqueezeFraction()`的逐形状最大值
/// （退避判据用的是**原始**挤压量、不除以limit，门限默认0.50，所以这一组要单独出）。
final class RotationInvariantWidthReportTests: XCTestCase {

    private static let shapes = ["round", "heart", "treble", "notes", "donut", "bunny", "rabbit-cookie"]

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 绕质心刚体旋转。位置与子步起点一起转，不注入速度，形变量按定义为零。
    private func rotateFreshFixture(_ body: SoftBalloon, by radians: Double) throws {
        try body.beginExplicitRebuild(reason: "width_report_static_orientation_setup")
        var c = Vector2.zero
        for i in 0..<body.vertexCount { c = c + body.positions[i] }
        c = c * (1.0 / Double(body.vertexCount))
        let cs = cos(radians), sn = sin(radians)
        for i in 0..<body.vertexCount {
            let d = body.positions[i] - c
            body.setVertex(i, position: c + Vector2(x: d.x * cs - d.y * sn, y: d.x * sn + d.y * cs))
        }
        try body.sealColdProvenance(reason: "width_report_static_orientation_setup")
    }

    private func withFlag(_ on: Bool, _ work: () throws -> Void) rethrows {
        let saved = SoftBalloon.rotationInvariantWidthEnabled
        SoftBalloon.rotationInvariantWidthEnabled = on
        defer { SoftBalloon.rotationInvariantWidthEnabled = saved }
        try work()
    }

    /// 决策180 那张表，开关关（改前）与开（改后）各出一遍。
    func testRiskAndBrakeTableBeforeAndAfter() throws {
        let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
        for on in [false, true] {
            try withFlag(on) {
                print("### rotationInvariantWidthEnabled = \(on)（\(on ? "改后" : "改前")），limit = \(limit)")
                print("| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |")
                print("|---|---|---|---|---|")
                for name in RotationInvariantWidthReportTests.shapes {
                    guard let asset = try? loadAsset(name) else { continue }
                    let (body, _) = try MeshInstantiation.makeBalloon(asset: asset)
                    let r0 = body.deformationRisk(limit: limit)
                    let b0 = body.deformationBrake(limit: limit)
                    try rotateFreshFixture(body, by: .pi / 2)
                    let r90 = body.deformationRisk(limit: limit)
                    let b90 = body.deformationBrake(limit: limit)
                    print(String(format: "| %@ | %.3f | %.3f | %.3f | %.3f |", name, r0, r90, b0, b90))
                }
            }
        }
    }

    /// 逐15度扫描的拖拽刹车，开/关对照。改前treble是`1.00 0.00 0.00 …`随角度乱跳。
    func testBrakeSweepBeforeAndAfter() throws {
        let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
        for on in [false, true] {
            try withFlag(on) {
                print("### 刹车逐15度扫描 rotationInvariantWidthEnabled = \(on)")
                for name in RotationInvariantWidthReportTests.shapes {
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
    }

    /// 纯刚体旋转下`worstSqueezeFraction()`的逐形状最大值（0到355度逐5度扫），开/关对照。
    /// 这一项决定退避会不会被旋转误触发：门限默认0.50。
    func testWorstSqueezeUnderRigidRotationBeforeAndAfter() throws {
        let threshold = 0.50
        for on in [false, true] {
            try withFlag(on) {
                print("### 纯刚体旋转下 worstSqueezeFraction() 最大值，rotationInvariantWidthEnabled = \(on)")
                // 两档网格：15度是`PROJECT_STATUS`第七节第1条那组数用的网格（用来核对本测试与那次量法一致），
                // 5度是更密的扫描（会找到更高的峰）。
                print("| 形状 | 最大挤压量(15度网格) | 出现角度 | 最大挤压量(5度网格) | 出现角度 | 是否越过\(threshold)门限 |")
                print("|---|---|---|---|---|---|")
                for name in RotationInvariantWidthReportTests.shapes {
                    guard let asset = try? loadAsset(name) else { continue }
                    var worst5 = 0.0, worst5Deg = 0, worst15 = 0.0, worst15Deg = 0
                    for deg in stride(from: 0, to: 360, by: 5) {
                        let (body, _) = try MeshInstantiation.makeBalloon(asset: asset)
                        try rotateFreshFixture(body, by: Double(deg) * .pi / 180)
                        let q = body.worstSqueezeFraction()
                        if q > worst5 { worst5 = q; worst5Deg = deg }
                        if deg % 15 == 0 && q > worst15 { worst15 = q; worst15Deg = deg }
                    }
                    print(String(format: "| %@ | %.3f | %d度 | %.3f | %d度 | %@ |", name,
                                 worst15, worst15Deg, worst5, worst5Deg, worst5 >= threshold ? "是" : "否"))
                }
            }
        }
    }
}
