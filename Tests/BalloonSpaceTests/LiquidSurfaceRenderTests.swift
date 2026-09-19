import Foundation
import Metal
import XCTest
import BalloonCore
@testable import BalloonSpace

final class LiquidSurfaceRenderTests: XCTestCase {
    private struct FrozenSnapshot: Decodable {
        struct Nozzle: Decodable { var base: [Double]; var axis: [Double]; var isTied: Bool; var lipWidth: Double }
        var vertices: [[Double]]; var loopSizes: [Int]; var lambdaPerVertex: [Double]; var regionShape: [Double]
        var nozzle: Nozzle; var fillRatio: Double; var pressureDeltaPa: Double; var totalMoles: Double; var centroid: [Double]
    }

    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    private func snapshot(_ shape: String) throws -> BalloonSnapshot {
        let url = root.appendingPathComponent("data/investigations/deflated-render-smoothing/baseline/\(shape)-runtime-snapshot.json")
        let s = try JSONDecoder().decode(FrozenSnapshot.self, from: Data(contentsOf: url))
        return BalloonSnapshot(id: 1, shape: try XCTUnwrap(BalloonShape(rawValue: shape)), color: .ice, layer: .normal,
                               vertices: s.vertices.map { SIMD2(Float($0[0]), Float($0[1])) }, loopSizes: s.loopSizes,
                               lambdaPerVertex: s.lambdaPerVertex.map(Float.init), regionShape: s.regionShape.map(Float.init),
                               nozzle: NozzleSnapshot(base: SIMD2(Float(s.nozzle.base[0]), Float(s.nozzle.base[1])), axis: SIMD2(Float(s.nozzle.axis[0]), Float(s.nozzle.axis[1])), isTied: s.nozzle.isTied, lipWidth: Float(s.nozzle.lipWidth)),
                               contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false, isAutoInflating: false,
                               pressureDeltaPa: s.pressureDeltaPa, totalMoles: s.totalMoles, fillRatio: s.fillRatio,
                               dominantSpecies: .liquidWater, centroid: SIMD2(Float(s.centroid[0]), Float(s.centroid[1])))
    }

    private func frame(_ balloon: BalloonSnapshot) -> (Vector2, Vector2) {
        let xs = balloon.vertices.map { Double($0.x) }, ys = balloon.vertices.map { Double($0.y) }
        let span = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!) * 1.2
        return (Vector2(x: (xs.min()! + xs.max()!) / 2 - span / 2, y: (ys.min()! + ys.max()!) / 2 - span / 2), Vector2(x: span, y: span))
    }

    private func makeRenderer() throws -> BalloonRenderer {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有Metal设备") }
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        return renderer
    }

    private func render(_ balloon: BalloonSnapshot, with renderer: BalloonRenderer) throws -> [UInt8] {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("没有Metal设备") }
        let side = 480
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]; descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let view = frame(balloon)
        XCTAssertTrue(renderer.render(texture: texture, balloons: [balloon], windows: [], origin: view.0, sizeMeters: view.1))
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0) }
        return pixels
    }

    private func liquid(_ snapshot: BalloonSnapshot, normal: SIMD2<Float>, amplitude: Float = 0,
                        origin: SIMD2<Float>? = nil) -> BalloonSnapshot {
        var out = snapshot
        let count = RenderPreview.loadAssets().first { $0.shape == snapshot.shape.rawValue }?.chambers.count ?? 1
        out.liquidSurfaces = (0..<count).map {
            LiquidSurfaceSnapshot(region: $0, origin: origin ?? out.centroid, normal: normal,
                                  waveAmplitude: amplitude, waveLength: 0.1, fillFraction: 0.5)
        }
        return out
    }

    private func pixel(_ image: [UInt8], at point: SIMD2<Float>, in snapshot: BalloonSnapshot) -> [UInt8] {
        let view = frame(snapshot), side = 480
        let x = min(side - 1, max(0, Int((Double(point.x) - view.0.x) / view.1.x * Double(side))))
        let bottomY = min(side - 1, max(0, Int((Double(point.y) - view.0.y) / view.1.y * Double(side))))
        let i = ((side - 1 - bottomY) * side + x) * 4
        return Array(image[i..<(i + 4)])
    }

    func testLiquidSurfaceChangesSubmergedPixelsAtProductionRenderEntry() throws {
        let dry = try snapshot("round")
        var wet = dry
        wet.liquidSurfaces = [LiquidSurfaceSnapshot(region: 0, origin: wet.centroid, normal: SIMD2(0, 1), waveAmplitude: 0, waveLength: 0.1, fillFraction: 0.5)]
        let renderer = try makeRenderer()
        let before = try render(dry, with: renderer), after = try render(wet, with: renderer)
        let changed = zip(before, after).filter { $0 != $1 }.count
        XCTAssertGreaterThan(changed, 400, "IF-10液面必须在生产离屏渲染入口改变水下像素")
        renderer.liquidSurfaceVisible = false
        XCTAssertEqual(try render(wet, with: renderer), before,
                       "关液面后，即使仍传入暂停帧的IF-10快照也不得绘水")
    }

    func testLiquidMaskLeavesDonutHoleAndBunnyThroatUnpainted() throws {
        let renderer = try makeRenderer()
        let donut = try snapshot("donut")
        let holeStart = donut.loopSizes[0]
        let hole = donut.vertices[holeStart...].reduce(SIMD2<Float>.zero, +) / Float(donut.vertices.count - holeStart)
        let wetDonut = liquid(donut, normal: SIMD2(0, 1), origin: SIMD2(donut.centroid.x, donut.vertices.map(\.y).max()! + 0.1))
        XCTAssertLessThan(pixel(try render(wetDonut, with: renderer), at: hole, in: donut)[3], 8,
                          "donut孔洞不是液面承载区，水位不能填孔")

        let bunny = try snapshot("bunny")
        let asset = try XCTUnwrap(RenderPreview.loadAssets().first { $0.shape == "bunny" })
        let throat = try XCTUnwrap(asset.throats.first { $0.name == "t0" })
        let a = bunny.vertices[throat.vertexIDs[throat.vertexIDs.count / 4]]
        let b = bunny.vertices[throat.vertexIDs[throat.vertexIDs.count * 3 / 4]]
        let throatCentre = (a + b) * 0.5
        let fullyWet = liquid(bunny, normal: SIMD2(0, 1), origin: SIMD2(bunny.centroid.x, bunny.vertices.map(\.y).max()! + 0.1))
        let dryPixel = pixel(try render(bunny, with: renderer), at: throatCentre, in: bunny)
        let wetPixel = pixel(try render(fullyWet, with: renderer), at: throatCentre, in: bunny)
        XCTAssertGreaterThan(dryPixel[3], 16, "探针必须落在bunny的实际喉道球皮上")
        XCTAssertEqual(wetPixel, dryPixel, "bunny喉道不属于c1，满水也不能被邻腔染蓝")
    }

    func testEachDonutChamberUsesItsOwnSurface() throws {
        let renderer = try makeRenderer()
        let dry = try snapshot("donut")
        let baseline = try render(dry, with: renderer)
        let top = dry.vertices.map(\.y).max()! + 0.1
        var regionImages: [[UInt8]] = []
        for region in 0..<6 {
            var wet = dry
            wet.liquidSurfaces = [LiquidSurfaceSnapshot(region: region, origin: SIMD2(dry.centroid.x, top),
                                                        normal: SIMD2(0, 1), waveAmplitude: 0, waveLength: 0.1, fillFraction: 1)]
            let image = try render(wet, with: renderer)
            XCTAssertGreaterThan(zip(baseline, image).filter { $0 != $1 }.count, 200,
                                 "donut第\(region)腔必须单独读取自己的液面")
            for other in regionImages {
                XCTAssertTrue(image != other, "不同腔不能错误读取同一个液面槽")
            }
            regionImages.append(image)
        }
    }

    /// 七个产品冻结形状按IF-10的静止、晃荡、翻转输入出图。默认写临时目录，只有显式环境变量才留档。
    func testSevenFrozenShapesLiquidSurfaceOffscreenReview() throws {
        let output = ProcessInfo.processInfo.environment["BALLOON_LIQUID_SURFACE_OUTPUT_DIR"]
            .map(URL.init(fileURLWithPath:))
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("balloon-liquid-surface-render-\(ProcessInfo.processInfo.processIdentifier)")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let renderer = try makeRenderer()
        for shape in ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie"] {
            let dry = try snapshot(shape)
            let variants: [(String, BalloonSnapshot)] = [
                ("static", liquid(dry, normal: SIMD2(0, 1))),
                ("sway", liquid(dry, normal: SIMD2(0.6, 0.8), amplitude: 0.006)),
                ("flipped", liquid(dry, normal: SIMD2(0, -1)))
            ]
            let baseline = try render(dry, with: renderer)
            for (label, wet) in variants {
                let image = try render(wet, with: renderer)
                let changed = zip(baseline, image).filter { $0 != $1 }.count
                XCTAssertGreaterThan(changed, 400, "\(shape) \(label) 的水位输入必须改变球皮内像素")
                // 重渲染一次拿到生产输出纹理供人工审阅，内容与上面的量化入口完全相同。
                guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("没有Metal设备") }
                let side = 480
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
                descriptor.usage = [.renderTarget, .shaderRead]; descriptor.storageMode = .shared
                let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
                let view = frame(wet)
                XCTAssertTrue(renderer.render(texture: texture, balloons: [wet], windows: [], origin: view.0, sizeMeters: view.1))
                RenderPreview.write(texture: texture, width: side, height: side,
                                    to: output.appendingPathComponent("\(shape)-\(label).png"))
            }
        }
    }
}
