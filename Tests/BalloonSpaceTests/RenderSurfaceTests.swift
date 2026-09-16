import XCTest
import AppKit
import Metal
import QuartzCore
@testable import BalloonSpace

/// 覆盖层表面的回归防护（决策98）。
/// 背景：`CAMetalLayer`没绑定`device`时`nextDrawable()`一律返回nil，绘制被静默跳过、屏幕上什么都没有；
/// 而离屏纹理路径不走`nextDrawable`，所以离屏预览、GPU基准与全部既有测试都照常通过。
/// 这几条直接对着「层能不能真的给出drawable」断言。
final class RenderSurfaceTests: XCTestCase {

    func testRendererExposesDevice() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        XCTAssertFalse(renderer.device.name.isEmpty, "渲染器要对外给出建表面用的同一个设备")
    }

    /// 工厂建出来的层必须带设备与非零drawableSize，否则一帧都画不出来。
    func testMetalLayerFactoryBindsDevice() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let bounds = NSRect(x: 0, y: 0, width: 400, height: 300)
        let layer = LayerManager.makeMetalLayer(device: renderer.device, bounds: bounds, scale: 2)
        XCTAssertNotNil(layer.device, "没有device时nextDrawable()一律返回nil（决策98）")
        XCTAssertEqual(layer.drawableSize.width, 800, accuracy: 0.5)
        XCTAssertEqual(layer.drawableSize.height, 600, accuracy: 0.5)
        XCTAssertEqual(layer.pixelFormat, .bgra8Unorm)
        XCTAssertFalse(layer.isOpaque, "覆盖层要透明")
    }

    /// 设备为nil时退回系统默认设备，不能留一个没设备的层。
    func testMetalLayerFactoryFallsBackToSystemDevice() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "没有可用的Metal设备")
        let layer = LayerManager.makeMetalLayer(device: nil, bounds: NSRect(x: 0, y: 0, width: 10, height: 10), scale: 1)
        XCTAssertNotNil(layer.device)
    }

    /// 端到端：工厂建出来的层能真的取到drawable（这正是先前失败的那一步）。
    func testLayerProducesDrawable() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let layer = LayerManager.makeMetalLayer(device: renderer.device,
                                                bounds: NSRect(x: 0, y: 0, width: 64, height: 64), scale: 1)
        XCTAssertNotNil(layer.nextDrawable(), "层配置正确时应当能取到drawable")
    }

    /// 没有device的层取不到drawable：把失败模式本身钉住，防止将来有人把绑定删掉还以为没事。
    func testLayerWithoutDeviceHasNoDrawable() {
        let layer = CAMetalLayer()
        layer.pixelFormat = .bgra8Unorm
        layer.drawableSize = CGSize(width: 64, height: 64)
        XCTAssertNil(layer.device)
        XCTAssertNil(layer.nextDrawable(), "没有device时取不到drawable，这正是决策98的失败模式")
    }
}
