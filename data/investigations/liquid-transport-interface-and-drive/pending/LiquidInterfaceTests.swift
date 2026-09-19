import XCTest
@testable import BalloonCore

/// 直接相邻link的共享界面几何（A2）。通道尺寸必须来自实际shared edge：
/// 界面压合到零就停流，夹窄就减流，上游液面没漫过开口下沿也不能输水。
/// 喉道link走自己的路径，两者不互相借用，见`testThroatAndDirectLinkInventoriesStaySeparate`。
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

    /// 上游液面没有漫过共享边下沿时不能输水。开口下沿与喉道link的堰同一口径。
    /// 这条失败说明直接link仍然没有开口高度概念，会把低于开口的水也搬过去。
    ///
    /// 重力方向取「共享边中点指向上游腔质心」，这样共享边就在上游腔的顶上，
    /// 部分充水的液面必然低于开口。不改几何，只改这一次调用的重力方向。
    func testWaterBelowTheSharedEdgeDoesNotCross() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/donut.balloonmesh")))
        let (body, originalNetwork) = MeshInstantiation.makeBalloon(asset: asset)
        let link = try XCTUnwrap(originalNetwork.links.first { $0.chamberA == 0 && $0.chamberB == 5 })
        let shared = body.regions[0].vertexIDs.filter { body.regions[5].vertexIDs.contains($0) }
        XCTAssertEqual(shared.count, 2)
        let gas = GasNetwork(balloon: body, law: .calibrated, links: [link], initialFill: 0)
        var water = GasMixture()
        water.liquidVolume = 0.2 * body.regions[5].volume()
        gas.setMixture(water, chamber: 5)

        let sharedMid = (body.positions[shared[0]] + body.positions[shared[1]]) * 0.5
        let ids5 = body.regions[5].vertexIDs
        var centroid5 = Vector2.zero
        for i in ids5 { centroid5 += body.positions[i] }
        centroid5 = centroid5 * (1.0 / Double(ids5.count))
        let down = (centroid5 - sharedMid).normalized(or: Vector2(x: 0, y: -1))
        var env = GasEnvironment.standardAir
        env.gravity = down * PhysicsConstants.standardGravity

        let sill = shared.map { -body.positions[$0].dot(down) }.min()!
        let level = try XCTUnwrap(body.liquidSurface(region: body.regions[5], down: down)).level
        // 前置条件自检：这个输入必须真的把液面放在开口下沿以下，否则本用例是空过
        XCTAssertLessThan(level, sill, "输入应当让上游液面低于共享边下沿")
        let totalBefore = gas.totalLiquidVolume
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        gas.update(dt: 1.0 / 240.0, env: env, settings: settings, tensionScale: 1, nozzleOpen: false)
        XCTAssertEqual(gas.mixtures[0].liquidVolume, 0, accuracy: 0, "液面在开口下沿以下时不能输水")
        XCTAssertEqual(gas.totalLiquidVolume, totalBefore, accuracy: totalBefore * 1e-12, "总液量守恒")
    }

    /// 七形状的link构成：直接相邻与喉道分别记录，确认本次改动只接了直接link，
    /// 也确认没有把喉道link误当成共享边。失败说明两条路径被错接。
    func testThroatAndDirectLinkInventoriesStaySeparate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        var lines: [String] = []
        for name in ["bunny", "donut", "heart", "notes", "rabbit-cookie", "round", "treble"] {
            let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(name).balloonmesh")))
            let (body, gas) = MeshInstantiation.makeBalloon(asset: asset)
            let direct = gas.links.filter { $0.throat == nil }
            let throat = gas.links.filter { $0.throat != nil }
            for link in direct {
                let shared = body.regions[link.chamberA].vertexIDs.filter { body.regions[link.chamberB].vertexIDs.contains($0) }
                XCTAssertGreaterThanOrEqual(shared.count, 2, "\(name)的直接link必须有实际共享边")
            }
            for link in throat {
                let ti = try XCTUnwrap(link.throat)
                XCTAssertTrue(body.regions[ti].isThroat, "\(name)的喉道link必须指向喉道区")
            }
            lines.append("\(name): 腔\(gas.chamberIndices.count) 直接link\(direct.count) 喉道link\(throat.count)")
        }
        print("link-inventory " + lines.joined(separator: " | "))
    }
}
