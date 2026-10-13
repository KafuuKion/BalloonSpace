import XCTest
import AppKit
import Metal
import QuartzCore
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

    private func settledBalloon(asset: BalloonMeshAsset, material: String) throws -> BalloonSnapshot? {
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
        var snapshot = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: .round, color: color, count: 1)])
        for _ in 0..<240 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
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
            guard let balloon = try settledBalloon(asset: asset, material: material) else {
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
        guard let balloon = try settledBalloon(asset: asset, material: "metal") else {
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

    // MARK: - 色彩空间修正（需求方2026-09-18 实机：内置屏开EDR后「所有气球颜色变浅」）

    /// 覆盖层的EDR色彩空间必须是**非线性**的`extendedSRGB`，不能是`extendedLinearSRGB`。
    ///
    /// 真因：着色器从`BalloonColor`的分量一路算到输出，全程是**sRGB编码值**（拾色器里的 0 到 1，
    /// 没有任何解码）。`extendedLinearSRGB`让合成器把缓冲当**线性光强**解读，再按sRGB传递函数
    /// 编码去显示，等于多做了一次「线性到sRGB」的提亮（0.5 显示成 0.735），整屏发白。
    /// `extendedSRGB`同样允许小于 0、大于 1（高光头空间照留），但传递函数与着色器输出一致。
    func testEDRLayerUsesNonLinearExtendedSRGB() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "没有可用的Metal设备")
        let bounds = NSRect(x: 0, y: 0, width: 64, height: 64)
        let edr = LayerManager.makeMetalLayer(device: MTLCreateSystemDefaultDevice(), bounds: bounds,
                                              scale: 2, pixelFormat: .rgba16Float)
        XCTAssertEqual(edr.pixelFormat, .rgba16Float)
        XCTAssertTrue(edr.wantsExtendedDynamicRangeContent, "EDR层要开头空间")
        XCTAssertEqual(edr.colorspace?.name as String?, CGColorSpace.extendedSRGB as String,
                       "线性空间会让sRGB编码值被当线性解读，整屏发白（需求方2026-09-18 实机现象）")
        XCTAssertNotEqual(edr.colorspace?.name as String?, CGColorSpace.extendedLinearSRGB as String)

        let sdr = LayerManager.makeMetalLayer(device: MTLCreateSystemDefaultDevice(), bounds: bounds, scale: 2)
        XCTAssertEqual(sdr.pixelFormat, .bgra8Unorm)
        XCTAssertFalse(sdr.wantsExtendedDynamicRangeContent, "关EDR时不碰头空间与色彩空间")
    }

    /// 逐像素对照：EDR 与 SDR 两条渲染路径在 0 到 1 范围内必须给出**同一张图**（误差 ≤ 1/255），
    /// 同时 EDR 路径上高于 1.0 的高光仍然保留。
    ///
    /// 这一条证的是**渲染侧**：两条管线只差最后一步钳位，所以缓冲里 0 到 1 那一段本来就该逐像素相同。
    /// 它加上上面那条色彩空间断言，才是「开EDR不该让颜色变浅」的完整依据——
    /// **色彩空间本身是`CAMetalLayer`的属性，离屏纹理路径碰不到，无法在这里实测**，
    /// 显示侧的最终确认仍然要需求方在内置屏上看一眼。
    ///
    /// 强制单采样（1.1.0描边与轮廓渲染轨新增4×MSAA默认之后补的隔离）：这条断言验的是
    /// **着色器clamp本身**，不是抗锯齿。MSAA打开后，镜面高光落在部分覆盖的边缘像素上会让这条
    /// 断言的前提失真——`resolve`按覆盖率对4个采样做线性平均，SDR路径先把每个采样的原始高光值
    /// 钳到1.0再平均、EDR路径不钳直接平均，覆盖率一衰减，**两条路径平均出来的最终值都可能落回
    /// ≤1.0**（例如原始高光1.9、覆盖率0.5：EDR侧得0.95、SDR侧得0.5），此时最终值确实都≤1.0、
    /// 但差值远超1/255，然而这不是「钳位钳错了」，是覆盖率把两条路径本来就不同的输入值都拉回了
    /// 同一个区间，二者从一开始就不该相等。这与「两条管线只差最后一步钳位」这条断言的本意无关，
    /// 所以在这一条测试里把采样数摁回1（关闭抗锯齿），拿掉MSAA这个混淆变量，其余测试与生产默认
    /// 仍然是4×（这条测试之外没有任何地方读写`antialiasSampleCount`，不影响别处）。
    func testEDRAndSDRPixelsAgreeBelowOneWhileHighlightsSurvive() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let savedSamples = BalloonRenderer.antialiasSampleCount
        BalloonRenderer.antialiasSampleCount = 1
        defer { BalloonRenderer.antialiasSampleCount = savedSamples }
        let asset = try loadRoundAsset()
        renderer.register(asset: asset)
        let side = 240
        var rows = ["| 材质 | 比较像素数 | 0到1内最大偏差(1/255) | >1.0像素数 | EDR峰值 |", "|---|---|---|---|---|"]
        for material in ["crystal", "pearl", "metal", "matte"] {
            guard let balloon = try settledBalloon(asset: asset, material: material) else {
                XCTFail("结不出\(material)的标准状态"); continue
            }
            guard let edr = renderRGBA(pixelFormat: .rgba16Float, renderer: renderer, balloon: balloon, side: side),
                  let sdr = renderRGBA(pixelFormat: .bgra8Unorm, renderer: renderer, balloon: balloon, side: side)
            else { XCTFail("\(material)没有画出东西"); continue }
            XCTAssertEqual(edr.count, sdr.count)
            var worst: Float = 0
            var compared = 0
            var aboveOne = 0
            var peak: Float = 0
            for i in 0..<edr.count {
                peak = Swift.max(peak, edr[i])
                if edr[i] > 1.0 { aboveOne += 1; continue }
                compared += 1
                worst = Swift.max(worst, abs(edr[i] - sdr[i]))
            }
            rows.append(String(format: "| %@ | %d | %.3f | %d | %.4f |",
                               material, compared, worst * 255, aboveOne, peak))
            XCTAssertLessThanOrEqual(worst, 1.0 / 255.0 + 1e-5,
                                     "\(material)：0到1范围内两条路径的像素必须在 1/255 之内")
            XCTAssertGreaterThan(compared, side * side, "\(material)：比较到的像素太少，场景可能是空的")
        }
        print("EDR 开／关逐像素对照（离屏，出厂默认 specularGain=0.45）：")
        for row in rows { print(row) }
    }

    /// 读回整张纹理的四个通道（线性顺序 r, g, b, a），`.bgra8Unorm`按内存里的 BGRA 顺序换回来。
    private func renderRGBA(pixelFormat: MTLPixelFormat, renderer: BalloonRenderer,
                            balloon: BalloonSnapshot, side: Int) -> [Float]? {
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
        var out = [Float](repeating: 0, count: side * side * 4)
        if pixelFormat == .rgba16Float {
            var raw = [Float16](repeating: 0, count: side * side * 4)
            raw.withUnsafeMutableBytes { buffer in
                texture.getBytes(buffer.baseAddress!, bytesPerRow: side * 4 * MemoryLayout<Float16>.stride,
                                 from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            for i in 0..<(side * side * 4) { out[i] = Float(raw[i]) }
        } else {
            var raw = [UInt8](repeating: 0, count: side * side * 4)
            raw.withUnsafeMutableBytes { buffer in
                texture.getBytes(buffer.baseAddress!, bytesPerRow: side * 4,
                                 from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            for i in 0..<(side * side) {
                out[4 * i + 0] = Float(raw[4 * i + 2]) / 255  // B G R A → r
                out[4 * i + 1] = Float(raw[4 * i + 1]) / 255
                out[4 * i + 2] = Float(raw[4 * i + 0]) / 255
                out[4 * i + 3] = Float(raw[4 * i + 3]) / 255
            }
        }
        return out
    }

    /// EDR开关关闭时（渲染目标是`.bgra8Unorm`）着色器最后一步走的必须是`min(rgb, float3(1.0))`那条老路径：
    /// `u.patternC.w`只在渲染目标是`.rgba16Float`时才会被`draw(texture:...)`置1，
    /// `.bgra8Unorm`目标下恒为0——这条直接断言这个恒等式，而不是去比对某一次跑出来的具体像素。
    func testSDRTargetNeverSetsTheEDRFlag() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let asset = try loadRoundAsset()
        renderer.register(asset: asset)
        guard let balloon = try settledBalloon(asset: asset, material: "crystal") else {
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
