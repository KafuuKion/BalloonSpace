import XCTest
@testable import BalloonCore

final class LiquidInterfaceTests: XCTestCase {
    /// 使用真实donut的5→0共享界面，压合两端点模拟被夹住的通道。
    /// 只运行液体网络一步，隔离膜回弹；读取实际转移量，不读取截面计算结果。
    private func transferredVolume(interfaceScale: Double) throws -> Double {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/donut.balloonmesh")))
        let (body, originalNetwork) = MeshInstantiation.makeBalloon(asset: asset)
        let link = try XCTUnwrap(originalNetwork.links.first { $0.chamberA == 0 && $0.chamberB == 5 })
        let shared = body.regions[0].vertexIDs.filter { body.regions[5].vertexIDs.contains($0) }
        XCTAssertEqual(shared.count, 2)
        let center = (body.positions[shared[0]] + body.positions[shared[1]]) * 0.5
        for index in shared { body.setVertex(index, position: center + (body.positions[index] - center) * interfaceScale) }
        body.refreshRegionGeometry()
        let gas = GasNetwork(balloon: body, law: .calibrated, links: [link], initialFill: 0)
        var water = GasMixture()
        water.liquidVolume = 0.7 * body.regions[5].volume()
        gas.setMixture(water, chamber: 5)
        let totalBefore = gas.totalLiquidVolume
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        gas.update(dt: 1.0 / 240.0, env: .standardAir, settings: settings, tensionScale: 1, nozzleOpen: false)
        XCTAssertEqual(gas.totalLiquidVolume, totalBefore, accuracy: totalBefore * 1e-12, "腔间转移守恒")
        return gas.mixtures[0].liquidVolume
    }

    func testPinchingActualDonutInterfaceRestrictsAndStopsWaterTransfer() throws {
        let open = try transferredVolume(interfaceScale: 1)
        let narrow = try transferredVolume(interfaceScale: 0.1)
        let closed = try transferredVolume(interfaceScale: 0)
        print("donut-interface transferred m3 open=\(open) narrow=\(narrow) closed=\(closed)")
        XCTAssertGreaterThan(open, 0, "开放共享界面应能输水")
        XCTAssertLessThan(narrow, open, "真实夹窄共享界面应减流")
        XCTAssertEqual(closed, 0, "共享界面已经闭合时不能仍按整腔宽度输水")
    }
}
