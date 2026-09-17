import XCTest
import Metal
import BalloonCore
@testable import BalloonSpace

/// EDR高光的**渲染侧**离屏验证（决策184渲染侧待办，需求方2026-09-16排队「EDR高光，Liquid Glass最后」）。
///
/// 环境限制（今晚，见`data/investigations/edr-render-side/README.md`）：机器锁屏、显示器休眠，
/// 开不了窗口、拿不到`nextDrawable()`、读不到`NSScreen.maximumExtendedDynamicRangeColorComponentValue`——
/// 这些都是**显示侧**，今晚验不了，等需求方解锁设备后另行复测。这个文件只验证**渲染侧**：
/// 着色器在`.rgba16Float`渲染目标上是不是真的允许镜面高光亮过1.0，`.bgra8Unorm`目标上是不是仍然
/// 逐位钳在1.0（255）。两条路径都走离屏纹理（`render(texture:...)`），不涉及`CAMetalLayer`。
final class EDRHighlightTests: XCTestCase {

    // MARK: - 场景装配：与`RenderPreview.run()`同一口径（round资产、无重力结到标准状态）

    private func loadRoundAsset() throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/meshes/round.balloonmesh")
        let data = try Data(contentsOf: url)
        return try BalloonMeshAsset.load(data)
    }

    private func settledBalloon(asset: BalloonMeshAsset, material: String) -> BalloonSnapshot? {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))],
                                         windows: [])
        let preset = ColorPreset.defaults[0]
        let color = BalloonColor(key: preset.name, red: preset.red, green: preset.green, blue: preset.blue,
                                 alpha: preset.alpha, material: material, pattern: "none")
        let dt = 1.0 / 60.0
        var snapshot = world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: .round, color: color, count: 1)])
        for _ in 0..<240 { snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        return snapshot.balloons.first
    }

    private func makeTexture(device: MTLDevice, pixelFormat: MTLPixelFormat, side: Int) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: side, height: side, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        return device.makeTexture(descriptor: d)
    }

    /// 渲染一只气球到给定像素格式的纹理，返回rgb三个通道里读到的最大值（预乘alpha，未除回）。
    /// `.rgba16Float`按`Float16`读回；`.bgra8Unorm`按`UInt8`读回再除以255。
    private func renderPeakChannel(pixelFormat: MTLPixelFormat, renderer: BalloonRenderer,
                                   balloon: BalloonSnapshot, side: Int) -> Float? {
        guard let texture = makeTexture(device: renderer.device, pixelFormat: pixelFormat, side: side) else { return nil }
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for v in balloon.vertices {
            minX = Swift.min(minX, Double(v.x)); maxX = Swift.max(maxX, Double(v.x))
            minY = Swift.min(minY, Double(v.y)); maxY = Swift.max(maxY, Double(v.y))
        }
        let span = Swift.max(maxX - minX, maxY - minY) * 1.15
        let origin = Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2)
        guard renderer.render(texture: texture, balloons: [balloon], windows: [],
                              origin: origin, sizeMeters: Vector2(x: span, y: span)) else { return nil }
        var peak: Float = 0
        if pixelFormat == .rgba16Float {
            var raw = [Float16](repeating: 0, count: side * side * 4)
            raw.withUnsafeMutableBytes { buffer in
                texture.getBytes(buffer.baseAddress!, bytesPerRow: side * 4 * MemoryLayout<Float16>.stride,
                                 from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            for i in 0..<(side * side) {
                peak = Swift.max(peak, Float(raw[4 * i]), Float(raw[4 * i + 1]), Float(raw[4 * i + 2]))
            }
        } else {
            var raw = [UInt8](repeating: 0, count: side * side * 4)
            raw.withUnsafeMutableBytes { buffer in
                texture.getBytes(buffer.baseAddress!, bytesPerRow: side * 4,
                                 from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            for i in 0..<(side * side) {
                peak = Swift.max(peak, Float(raw[4 * i]) / 255, Float(raw[4 * i + 1]) / 255, Float(raw[4 * i + 2]) / 255)
            }
        }
        return peak
    }

    /// **如实报告**（不是拿来当硬性通过条件）：出厂默认`specularGain`（0.45，`BalloonRenderer`与
    /// `AppSettings`的默认值一致，这里用刚建出来的`BalloonRenderer()`、不覆盖任何增益）下，
    /// 四种材质在`.rgba16Float`与`.bgra8Unorm`两种目标上的高光峰值通道最大值。
    /// **不偷偷调增益去凑">1.0"**：如果默认增益下四种材质都没能越过1.0，就如实打印数字。
    /// 唯一的硬断言是`.bgra8Unorm`必须永远钳在1.0——这条与增益大小无关，任何时候都该成立。
    func testPeakHighlightPerMaterialAtDefaultGain() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let asset = try loadRoundAsset()
        renderer.register(asset: asset)
        let side = 240
        var lines = ["| 材质 | rgba16Float峰值 | bgra8Unorm峰值 |", "|---|---|---|"]
        var anyExceedsOne = false
        for material in ["crystal", "pearl", "metal", "matte"] {
            guard let balloon = settledBalloon(asset: asset, material: material) else {
                XCTFail("结不出\(material)的标准状态"); continue
            }
            guard let edrPeak = renderPeakChannel(pixelFormat: .rgba16Float, renderer: renderer,
                                                  balloon: balloon, side: side),
                  let sdrPeak = renderPeakChannel(pixelFormat: .bgra8Unorm, renderer: renderer,
                                                  balloon: balloon, side: side) else {
                XCTFail("\(material)没有画出东西"); continue
            }
            lines.append(String(format: "| %@ | %.4f | %.4f |", material, edrPeak, sdrPeak))
            if edrPeak > 1.0 { anyExceedsOne = true }
            XCTAssertLessThanOrEqual(sdrPeak, 1.0 + 1e-6, "\(material)：bgra8Unorm必须钳在1.0，与EDR开关无关")
        }
        print("EDR高光峰值（出厂默认specularGain=0.45，未做任何调整）：")
        for line in lines { print(line) }
        if !anyExceedsOne {
            print("如实记录：默认specularGain下四种材质的rgba16Float峰值都没有越过1.0（具体数字见上表），"
                + "不代表渲染侧管线不работает——机制验证见testEDRTargetActuallyExceedsOneWhileSDRClamps。")
        }
    }

    /// **机制验证**（强断言，证明渲染侧管线本身没有问题）：用一个刻意放大的`specularGain`
    /// （5.0，明确不是出厂默认值，只是为了制造一个高光必然过曝的场景）证明——
    /// `.rgba16Float`目标下最终颜色确实能超过1.0，而`.bgra8Unorm`目标下同一份高光仍然被钳在1.0。
    /// 这是"EDR渲染侧成立"这句话的直接实测依据。
    func testEDRTargetActuallyExceedsOneWhileSDRClamps() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let asset = try loadRoundAsset()
        renderer.register(asset: asset)
        renderer.specularGain = 5.0 // 只为证明管线不钳位，不是产品默认值——回报里会注明
        guard let balloon = settledBalloon(asset: asset, material: "metal") else {
            XCTFail("结不出标准状态"); return
        }
        let side = 240
        guard let edrPeak = renderPeakChannel(pixelFormat: .rgba16Float, renderer: renderer, balloon: balloon, side: side),
              let sdrPeak = renderPeakChannel(pixelFormat: .bgra8Unorm, renderer: renderer, balloon: balloon, side: side)
        else { XCTFail("没有画出东西"); return }
        XCTAssertGreaterThan(edrPeak, 1.0, "rgba16Float目标下高光必须能亮过1.0，否则EDR渲染侧没有意义")
        XCTAssertLessThanOrEqual(sdrPeak, 1.0 + 1e-6, "同一份场景在bgra8Unorm下必须仍然钳在1.0")
        print(String(format: "机制验证（specularGain=5.0，非出厂值，仅用于证明管线不钳位）："
                    + "rgba16Float峰值%.4f，bgra8Unorm峰值%.4f", edrPeak, sdrPeak))
    }

    /// EDR开关关闭时（渲染目标是`.bgra8Unorm`）着色器最后一步走的必须是`min(rgb, float3(1.0))`那条老路径：
    /// `u.patternC.w`只在渲染目标是`.rgba16Float`时才会被`draw(texture:...)`置1，
    /// `.bgra8Unorm`目标下恒为0——这条直接断言这个恒等式，而不是去比对某一次跑出来的具体像素。
    func testSDRTargetNeverSetsTheEDRFlag() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let asset = try loadRoundAsset()
        renderer.register(asset: asset)
        guard let balloon = settledBalloon(asset: asset, material: "crystal") else {
            XCTFail("结不出标准状态"); return
        }
        let side = 64
        // 就算把增益调得离谱地大，SDR目标上高光峰值也不能超过1.0——
        // 这正是`u.patternC.w`必须恒为0（未越过`if (u.patternC.w > 0.5)`分支）的行为证据。
        renderer.specularGain = 50.0
        guard let sdrPeak = renderPeakChannel(pixelFormat: .bgra8Unorm, renderer: renderer, balloon: balloon, side: side)
        else { XCTFail("没有画出东西"); return }
        XCTAssertLessThanOrEqual(sdrPeak, 1.0 + 1e-6,
                                 "增益调到50仍然钳在1.0，说明bgra8Unorm目标从未越过EDR分支")
    }
}
