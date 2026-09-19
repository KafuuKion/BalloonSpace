import Foundation
import Metal
import XCTest
import BalloonCore
@testable import BalloonSpace

/// 1.2.1build15用户验收登记的两项水渲染问题的行为证据（`data/investigations/1.2.1-field-test/`）：
/// 一是水的深蓝色遮盖原球皮颜色，二是混合气液旋转或形变时的随机高速闪烁。
/// 两项都在生产离屏渲染入口上量，不另造渲染路径。
final class LiquidSurfaceFieldTestRenderTests: XCTestCase {
    private struct FrozenSnapshot: Decodable {
        struct Nozzle: Decodable { var base: [Double]; var axis: [Double]; var isTied: Bool; var lipWidth: Double }
        var vertices: [[Double]]; var loopSizes: [Int]; var lambdaPerVertex: [Double]; var regionShape: [Double]
        var nozzle: Nozzle; var fillRatio: Double; var pressureDeltaPa: Double; var totalMoles: Double; var centroid: [Double]
    }

    private static let side = 480

    /// 现场截图里的鲜绿球皮：色相明确，蓝色替换一眼可见。
    private static let grass = BalloonColor(key: "grass", red: 0.42, green: 0.93, blue: 0.52)

    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    private func snapshot(_ shape: String, color: BalloonColor) throws -> BalloonSnapshot {
        let url = root.appendingPathComponent("data/investigations/deflated-render-smoothing/baseline/\(shape)-runtime-snapshot.json")
        let s = try JSONDecoder().decode(FrozenSnapshot.self, from: Data(contentsOf: url))
        return BalloonSnapshot(id: 1, shape: try XCTUnwrap(BalloonShape(rawValue: shape)), color: color, layer: .normal,
                               vertices: s.vertices.map { SIMD2(Float($0[0]), Float($0[1])) }, loopSizes: s.loopSizes,
                               lambdaPerVertex: s.lambdaPerVertex.map(Float.init), regionShape: s.regionShape.map(Float.init),
                               nozzle: NozzleSnapshot(base: SIMD2(Float(s.nozzle.base[0]), Float(s.nozzle.base[1])), axis: SIMD2(Float(s.nozzle.axis[0]), Float(s.nozzle.axis[1])), isTied: s.nozzle.isTied, lipWidth: Float(s.nozzle.lipWidth)),
                               contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false, isAutoInflating: false,
                               pressureDeltaPa: s.pressureDeltaPa, totalMoles: s.totalMoles, fillRatio: s.fillRatio,
                               dominantSpecies: .liquidWater, centroid: SIMD2(Float(s.centroid[0]), Float(s.centroid[1])))
    }

    /// 视野固定给静止姿态算，旋转序列各帧共用，否则帧间差里混进取景变化。
    private func frame(_ balloon: BalloonSnapshot) -> (Vector2, Vector2) {
        let xs = balloon.vertices.map { Double($0.x) }, ys = balloon.vertices.map { Double($0.y) }
        let span = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!) * 1.45
        return (Vector2(x: (xs.min()! + xs.max()!) / 2 - span / 2, y: (ys.min()! + ys.max()!) / 2 - span / 2), Vector2(x: span, y: span))
    }

    private func makeRenderer() throws -> BalloonRenderer {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有Metal设备") }
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        return renderer
    }

    private func render(_ balloon: BalloonSnapshot, view: (Vector2, Vector2), with renderer: BalloonRenderer) throws -> [UInt8] {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("没有Metal设备") }
        let side = Self.side
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]; descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        XCTAssertTrue(renderer.render(texture: texture, balloons: [balloon], windows: [], origin: view.0, sizeMeters: view.1))
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0) }
        return pixels
    }

    private func pixel(_ image: [UInt8], at point: SIMD2<Float>, view: (Vector2, Vector2)) -> (r: Double, g: Double, b: Double, a: Double) {
        let side = Self.side
        let x = min(side - 1, max(0, Int((Double(point.x) - view.0.x) / view.1.x * Double(side))))
        let bottomY = min(side - 1, max(0, Int((Double(point.y) - view.0.y) / view.1.y * Double(side))))
        let i = ((side - 1 - bottomY) * side + x) * 4
        // bgra8Unorm，预乘alpha：比色前除回去，否则比的是「颜色乘不透明度」。
        let a = Double(image[i + 3]) / 255.0
        let k = a > 0.004 ? 1.0 / a : 0.0
        return (Double(image[i + 2]) / 255.0 * k, Double(image[i + 1]) / 255.0 * k, Double(image[i]) / 255.0 * k, a)
    }

    // MARK: - 问题1：水的深蓝色遮盖原球皮颜色

    /// 满水的绿球在水下必须仍然是绿的。现在水下最强通道是蓝，球皮色被整片换掉。
    func testSubmergedSkinKeepsItsOwnHue() throws {
        let renderer = try makeRenderer()
        let dry = try snapshot("round", color: Self.grass)
        let view = frame(dry)
        let top = dry.vertices.map(\.y).max()! + 0.05
        var wet = dry
        wet.liquidSurfaces = [LiquidSurfaceSnapshot(region: 0, origin: SIMD2(dry.centroid.x, top), normal: SIMD2(0, 1),
                                                    waveAmplitude: 0, waveLength: 0.1, fillFraction: 1)]
        let dryImage = try render(dry, view: view, with: renderer)
        let wetImage = try render(wet, view: view, with: renderer)
        // 探针放在球心下方一点：远离轮廓光与水线，读的是纯粹的水下体色。
        let probe = SIMD2(dry.centroid.x, dry.centroid.y - 0.01)
        let d = pixel(dryImage, at: probe, view: view), w = pixel(wetImage, at: probe, view: view)
        XCTAssertGreaterThan(d.a, 0.2, "探针必须落在球皮上")
        XCTAssertGreaterThan(w.a, 0.2, "探针必须落在球皮上")
        XCTAssertGreaterThan(d.g, max(d.r, d.b), "干球探针本来就该是绿的")
        XCTAssertGreaterThan(w.g, max(w.r, w.b),
                             "水下球皮仍须以原色相为主：现在读到r=\(w.r) g=\(w.g) b=\(w.b)，蓝色把绿球皮整片换掉了")
    }

    /// 上一条不能靠「干脆不画水」通过：水下与水上必须仍然分得出来。
    func testSubmergedSkinStaysDistinguishableFromDrySkin() throws {
        let renderer = try makeRenderer()
        let dry = try snapshot("round", color: Self.grass)
        let view = frame(dry)
        let top = dry.vertices.map(\.y).max()! + 0.05
        var wet = dry
        wet.liquidSurfaces = [LiquidSurfaceSnapshot(region: 0, origin: SIMD2(dry.centroid.x, top), normal: SIMD2(0, 1),
                                                    waveAmplitude: 0, waveLength: 0.1, fillFraction: 1)]
        let dryImage = try render(dry, view: view, with: renderer)
        let wetImage = try render(wet, view: view, with: renderer)
        let probe = SIMD2(dry.centroid.x, dry.centroid.y - 0.01)
        let d = pixel(dryImage, at: probe, view: view), w = pixel(wetImage, at: probe, view: view)
        let distance = ((d.r - w.r) * (d.r - w.r) + (d.g - w.g) * (d.g - w.g) + (d.b - w.b) * (d.b - w.b)).squareRoot()
        XCTAssertGreaterThan(distance, 0.05, "混合气液必须看得出哪里有水，当前色距\(distance)")
    }

    // MARK: - 问题2：旋转与形变时的随机高速闪烁

    /// Core在腔满时的真实输出：`liquidSurface`对满腔返回level = hMax，`liquidSurfaceWidth`在该高度
    /// 找不到跨越交点而返回0，`PhysicsWorld.liquidSurfaces`于是发出`waveLength = max(0, 1e-3) = 1e-3`，
    /// 而`surfaceWave`的上限是0.25×液深。下面按这组真实数值造输入，不是假想的极端值。
    private func fullChamberSurface(_ balloon: BalloonSnapshot, tilt: Float) -> LiquidSurfaceSnapshot {
        let ys = balloon.vertices.map(\.y)
        let depth = ys.max()! - ys.min()!
        let normal = SIMD2(-sin(tilt), cos(tilt))
        return LiquidSurfaceSnapshot(region: 0, origin: SIMD2(balloon.centroid.x, ys.max()!),
                                     normal: normal, waveAmplitude: 0.25 * depth, waveLength: 1e-3, fillFraction: 1)
    }

    /// 单像素尖点计数：某像素与左右两个邻居的差同号且都超过阈值，就是一个孤立尖点。
    /// 平滑着色与正常水线都不会产生它，逐像素来回穿越的水线会产生一大片。
    private func isolatedSpikes(_ image: [UInt8]) -> Int {
        let side = Self.side
        var count = 0
        for y in 0..<side {
            for x in 1..<(side - 1) {
                let i = (y * side + x) * 4, l = (y * side + x - 1) * 4, r = (y * side + x + 1) * 4
                if image[i + 3] < 32 { continue }
                var spike = false
                for c in 0..<3 {
                    let dl = Int(image[i + c]) - Int(image[l + c]), dr = Int(image[i + c]) - Int(image[r + c])
                    if dl > 24 && dr > 24 { spike = true }
                    if dl < -24 && dr < -24 { spike = true }
                }
                if spike { count += 1 }
            }
        }
        return count
    }

    private func rotated(_ balloon: BalloonSnapshot, by angle: Float) -> BalloonSnapshot {
        var out = balloon
        let c = balloon.centroid, cs = cos(angle), sn = sin(angle)
        out.vertices = balloon.vertices.map { p in
            let d = p - c
            return SIMD2(c.x + d.x * cs - d.y * sn, c.y + d.x * sn + d.y * cs)
        }
        return out
    }

    /// 满腔输入下水线在一个像素里来回穿越几十次，出图是一片逐像素花点。
    func testFullChamberSurfaceDoesNotDitherAcrossPixels() throws {
        let renderer = try makeRenderer()
        let dry = try snapshot("round", color: Self.grass)
        let view = frame(dry)
        let dryImage = try render(dry, view: view, with: renderer)
        var wet = dry
        wet.liquidSurfaces = [fullChamberSurface(dry, tilt: 0.25)]
        let wetImage = try render(wet, view: view, with: renderer)
        let baseline = isolatedSpikes(dryImage), measured = isolatedSpikes(wetImage)
        XCTAssertLessThan(measured, baseline + 60,
                          "满腔液面不得把球皮打成逐像素花点：干球\(baseline)个尖点，带水\(measured)个")
    }

    /// 相邻帧大幅变色的像素数。
    private func churn(_ frames: [[UInt8]]) -> Int {
        var worst = 0
        for k in 1..<frames.count {
            var changed = 0
            let a = frames[k - 1], b = frames[k]
            for i in stride(from: 0, to: b.count, by: 4) where b[i + 3] >= 32 {
                for c in 0..<3 where abs(Int(b[i + c]) - Int(a[i + c])) > 40 { changed += 1; break }
            }
            worst = max(worst, changed)
        }
        return worst
    }

    /// 旋转序列：姿态每帧只动0.4°。与「同样转、但没有水」的基线相比，
    /// 多出来的翻新像素就是液面自己造成的闪烁；转动本身带来的轮廓位移不算在内。
    func testFullChamberSurfaceIsStableUnderSmallRotation() throws {
        let renderer = try makeRenderer()
        let dry = try snapshot("round", color: Self.grass)
        let view = frame(dry)
        var dryFrames: [[UInt8]] = [], wetFrames: [[UInt8]] = []
        for step in 0..<6 {
            let angle = Float(step) * 0.4 * .pi / 180
            let posed = rotated(dry, by: angle)
            dryFrames.append(try render(posed, view: view, with: renderer))
            var wet = posed
            // 液面在世界里是水平的：球转，水不转。倾角按Core的晃荡上限量级给一个固定值。
            wet.liquidSurfaces = [fullChamberSurface(wet, tilt: 0.25)]
            wetFrames.append(try render(wet, view: view, with: renderer))
        }
        let dryChurn = churn(dryFrames), wetChurn = churn(wetFrames)
        XCTAssertLessThan(wetChurn, dryChurn + 400,
                          "每帧只转0.4°：不带水翻新\(dryChurn)个像素，带水翻新\(wetChurn)个，画面在自己翻新")
    }

    /// 形变序列：姿态完全不动，只有晃荡振幅在变（球被捏一下，振子跟着动）。
    /// 姿态不动，所以基线就是0：任何翻新的像素都是液面造成的。
    func testFullChamberSurfaceIsStableUnderAmplitudeChange() throws {
        let renderer = try makeRenderer()
        let dry = try snapshot("round", color: Self.grass)
        let view = frame(dry)
        let ys = dry.vertices.map(\.y)
        let depth = ys.max()! - ys.min()!
        var frames: [[UInt8]] = []
        // Core的晃荡振子在退化波长下ω₂·dt远大于2，振幅每帧在±0.25×液深之间来回railing。
        for amplitude in [0.25, -0.25, 0.24, -0.23, 0.25, -0.25].map({ Float($0) * depth }) {
            var wet = dry
            wet.liquidSurfaces = [LiquidSurfaceSnapshot(region: 0, origin: SIMD2(dry.centroid.x, ys.max()!),
                                                        normal: SIMD2(0, 1), waveAmplitude: amplitude,
                                                        waveLength: 1e-3, fillFraction: 1)]
            frames.append(try render(wet, view: view, with: renderer))
        }
        let measured = churn(frames)
        XCTAssertLessThan(measured, 200, "姿态不动、只有晃荡振幅变，相邻帧大幅变色的像素仍有\(measured)个")
    }

    /// 出图供人工审阅：干球、满腔液面、半水位三种输入各出一张。
    /// 只有显式环境变量才落到调查目录，默认写临时目录。
    func testFieldTestCasesOffscreenReview() throws {
        let output = ProcessInfo.processInfo.environment["BALLOON_WATER_FIX_OUTPUT_DIR"]
            .map(URL.init(fileURLWithPath:))
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("balloon-water-fix-\(ProcessInfo.processInfo.processIdentifier)")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("没有Metal设备") }
        let renderer = try makeRenderer()
        let side = Self.side
        for shape in ["round", "donut", "bunny"] {
            let dry = try snapshot(shape, color: Self.grass)
            let view = frame(dry)
            let ys = dry.vertices.map(\.y)
            let chambers = RenderPreview.loadAssets().first { $0.shape == shape }?.chambers.count ?? 1
            var half = dry
            half.liquidSurfaces = (0..<chambers).map {
                LiquidSurfaceSnapshot(region: $0, origin: SIMD2(dry.centroid.x, dry.centroid.y),
                                      normal: SIMD2(-sin(0.18), cos(0.18)), waveAmplitude: 0.004,
                                      waveLength: 0.09, fillFraction: 0.5)
            }
            var full = dry
            full.liquidSurfaces = (0..<chambers).map { _ in fullChamberSurface(dry, tilt: 0.25) }
                .enumerated().map { LiquidSurfaceSnapshot(region: $0.offset, origin: $0.element.origin, normal: $0.element.normal,
                                                          waveAmplitude: $0.element.waveAmplitude, waveLength: $0.element.waveLength,
                                                          fillFraction: 1) }
            _ = ys
            for (label, balloon) in [("dry", dry), ("half", half), ("full-chamber", full)] {
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
                descriptor.usage = [.renderTarget, .shaderRead]; descriptor.storageMode = .shared
                let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
                XCTAssertTrue(renderer.render(texture: texture, balloons: [balloon], windows: [], origin: view.0, sizeMeters: view.1))
                RenderPreview.write(texture: texture, width: side, height: side,
                                    to: output.appendingPathComponent("\(shape)-\(label).png"))
            }
        }
    }
}
