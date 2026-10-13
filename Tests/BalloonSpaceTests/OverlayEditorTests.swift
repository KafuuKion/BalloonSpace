import XCTest
import AppKit
import Metal
import SwiftUI
import BalloonCore
@testable import BalloonSpace

/// 图案批次5的单测：设置界面背后不依赖`NSWindow`的部分（方案`docs/pattern-overlay-design.md`§8
/// 「坐标链条往返」是唯一明确要求的一项），加上批次5把批次1到4的运行时接线补上之后新增的判据与调用点。
///
/// **画布视觉排版本身今晚验不了**（锁屏、拿不到窗口服务器）：`OverlayCanvasNSView`的绘制/拖拽手感
/// 只能编译，不能截图确认。本文件只测试可以在无屏环境下钉住的部分——恰好是方案里唯一要求单测的部分。
final class OverlayEditorTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Localization.current = .zh
    }

    // MARK: - 画布坐标往返（方案§3.3/§8：画布像素→世界→uv→世界→画布像素，误差≤0.5pt）

    private func loadAsset(_ shape: BalloonShape) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/meshes/\(shape.rawValue).balloonmesh")
        let data = try Data(contentsOf: url)
        return try BalloonMeshAsset.load(data)
    }

    /// `standardPoint(atUV:)`是`uv(atStandardPoint:)`的反函数（本批次新写，`BalloonCore`没有）：
    /// 对每个资产的一批顶点，用它自己的uv查回去应当等于它自己的标准态位置，误差≤1e-6
    /// （与方案§3.3「往返测试」对`uv(atStandardPoint:)`本身的判据同一口径）。
    func testStandardPointAtUVRecoversVertexPositions() throws {
        for shape in BalloonShape.allCases {
            let asset = try loadAsset(shape)
            var checked = 0
            for i in stride(from: 0, to: min(asset.vertexCount, 300), by: 7) {
                guard i < asset.interior.uv.count, let expected = asset.standardPosition(ofVertex: i) else { continue }
                let uv = asset.interior.uv[i]
                guard let got = asset.standardPoint(atUV: uv) else {
                    XCTFail("\(shape.rawValue)顶点\(i)：uv查不回世界坐标")
                    continue
                }
                XCTAssertEqual(got.x, expected.x, accuracy: 1e-6, "\(shape.rawValue)顶点\(i)")
                XCTAssertEqual(got.y, expected.y, accuracy: 1e-6, "\(shape.rawValue)顶点\(i)")
                checked += 1
            }
            XCTAssertGreaterThan(checked, 0, "\(shape.rawValue)：一个顶点都没验到")
        }
    }

    /// 完整链条往返：画布像素→世界→uv（`OverlayCanvasNSView.mouseUp`那条链）→世界→画布像素
    /// （`OverlayCanvasNSView.drawHandles`那条链），误差≤0.5点，七个形状各验若干点。
    func testCanvasPixelRoundTripForAllShapes() throws {
        let viewSize = CGSize(width: 400, height: 400)
        for shape in BalloonShape.allCases {
            let asset = try loadAsset(shape)
            guard let geo = OverlayCanvasGeometry(asset: asset, viewSize: viewSize) else {
                XCTFail("\(shape.rawValue)：算不出画布几何")
                continue
            }
            let stride = Swift.max(asset.interior.triangles.count / 12, 1)
            var checked = 0
            for (i, tri) in asset.interior.triangles.enumerated() where i % stride == 0 && tri.count >= 3 {
                guard let a = asset.standardPosition(ofVertex: tri[0]),
                      let b = asset.standardPosition(ofVertex: tri[1]),
                      let c = asset.standardPosition(ofVertex: tri[2]) else { continue }
                // 三角形重心：对任意非退化三角形都严格落在其内部,不需要额外判定就能保证uv查询命中
                let centroid = Vector2(x: (a.x + b.x + c.x) / 3, y: (a.y + b.y + c.y) / 3)
                let pixel = geo.pixel(fromWorld: centroid)
                guard pixel.x >= 0, pixel.x <= viewSize.width, pixel.y >= 0, pixel.y <= viewSize.height else { continue }

                let world = geo.worldPoint(fromPixel: pixel)
                guard let (uv, _) = asset.uv(atStandardPoint: world) else {
                    XCTFail("\(shape.rawValue)：三角形\(i)的重心查不出uv")
                    continue
                }
                guard let worldBack = asset.standardPoint(atUV: uv) else {
                    XCTFail("\(shape.rawValue)：三角形\(i)的uv查不回世界坐标")
                    continue
                }
                let pixelBack = geo.pixel(fromWorld: worldBack)
                let error = Double(hypot(pixelBack.x - pixel.x, pixelBack.y - pixel.y))
                XCTAssertLessThan(error, 0.5, "\(shape.rawValue)三角形\(i)：往返误差\(error)pt超过0.5pt")
                checked += 1
            }
            XCTAssertGreaterThan(checked, 0, "\(shape.rawValue)：一个三角形都没验到")
        }
    }

    // MARK: - OverlaySlotEditor（图像库/叠加位列表的增删改，不依赖NSWindow）

    func testAddSlotAppendsWithGivenImageAndName() {
        var config = ShapeOverlayConfig()
        let imageID = UUID()
        OverlaySlotEditor.addSlot(&config, imageID: imageID, name: "胸前")
        XCTAssertEqual(config.slots.count, 1)
        XCTAssertEqual(config.slots[0].imageID, imageID)
        XCTAssertEqual(config.slots[0].name, "胸前")
    }

    /// 「指定」模式引用的id若被删掉的叠加位覆盖，要一并摘掉，否则留着一个死引用
    /// （`OverlayResolver.resolve`的`.fixed`分支会静默过滤掉它，但配置里留死引用不如干净地删）。
    func testRemoveSlotAlsoCleansFixedSelection() {
        let a = OverlaySlot(name: "a", imageID: UUID())
        let b = OverlaySlot(name: "b", imageID: UUID())
        var config = ShapeOverlayConfig(enabled: true, slots: [a, b], selection: .fixed([a.id, b.id]))
        OverlaySlotEditor.removeSlot(&config, id: a.id)
        XCTAssertEqual(config.slots.map { $0.id }, [b.id])
        guard case let .fixed(ids) = config.selection else { return XCTFail("selection应仍是.fixed") }
        XCTAssertEqual(ids, [b.id])
    }

    func testMoveUpAndDownRespectBoundaries() {
        let a = OverlaySlot(name: "a", imageID: UUID())
        let b = OverlaySlot(name: "b", imageID: UUID())
        let c = OverlaySlot(name: "c", imageID: UUID())
        var config = ShapeOverlayConfig(slots: [a, b, c])
        OverlaySlotEditor.moveUp(&config, id: a.id)
        XCTAssertEqual(config.slots.map { $0.name }, ["a", "b", "c"], "已经在最前，上移不动")
        OverlaySlotEditor.moveUp(&config, id: c.id)
        XCTAssertEqual(config.slots.map { $0.name }, ["a", "c", "b"])
        OverlaySlotEditor.moveDown(&config, id: c.id)
        XCTAssertEqual(config.slots.map { $0.name }, ["a", "b", "c"])
        OverlaySlotEditor.moveDown(&config, id: c.id)
        XCTAssertEqual(config.slots.map { $0.name }, ["a", "b", "c"], "已经在最后，下移不动")
    }

    func testMoveToFrontAndBack() {
        let a = OverlaySlot(name: "a", imageID: UUID())
        let b = OverlaySlot(name: "b", imageID: UUID())
        let c = OverlaySlot(name: "c", imageID: UUID())
        var config = ShapeOverlayConfig(slots: [a, b, c])
        OverlaySlotEditor.moveToFront(&config, id: a.id)
        XCTAssertEqual(config.slots.map { $0.name }, ["b", "c", "a"])
        OverlaySlotEditor.moveToBack(&config, id: a.id)
        XCTAssertEqual(config.slots.map { $0.name }, ["a", "b", "c"])
    }

    // MARK: - PatternLibraryEditor

    func testShapesReferencingFindsAllTypesUsingAnImage() {
        let imageID = UUID()
        let overlays: [String: ShapeOverlayConfig] = [
            "round": ShapeOverlayConfig(slots: [OverlaySlot(name: "a", imageID: imageID)]),
            "heart": ShapeOverlayConfig(slots: [OverlaySlot(name: "b", imageID: UUID())]),
            "bunny": ShapeOverlayConfig(slots: [OverlaySlot(name: "c", imageID: imageID)])
        ]
        XCTAssertEqual(PatternLibraryEditor.shapesReferencing(imageID, in: overlays), ["bunny", "round"])
    }

    func testRemoveImageAlsoRemovesReferencingSlotsOnly() {
        let imageID = UUID()
        var images = [PatternImage(id: imageID, name: "x", pixelWidth: 10, pixelHeight: 10,
                                   sha256: "s", isMonochrome: true, hasAlpha: true)]
        var overlays: [String: ShapeOverlayConfig] = [
            "round": ShapeOverlayConfig(slots: [OverlaySlot(name: "a", imageID: imageID)]),
            "heart": ShapeOverlayConfig(slots: [OverlaySlot(name: "b", imageID: UUID())])
        ]
        PatternLibraryEditor.remove(imageID: imageID, images: &images, overlays: &overlays)
        XCTAssertTrue(images.isEmpty)
        XCTAssertEqual(overlays["round"]?.slots.count, 0)
        XCTAssertEqual(overlays["heart"]?.slots.count, 1, "没引用这张图的类型不受影响")
    }

    func testRenameTruncatesTo100Characters() {
        let imageID = UUID()
        var images = [PatternImage(id: imageID, name: "x", pixelWidth: 1, pixelHeight: 1,
                                   sha256: "s", isMonochrome: true, hasAlpha: true)]
        PatternLibraryEditor.rename(&images, id: imageID, to: String(repeating: "a", count: 150))
        XCTAssertEqual(images[0].name.count, 100)
    }

    // MARK: - OverlaySettingsSync（`settingsChanged`接线：哪些字段变化触发哪一步重建）

    func testOverlaySettingsSyncRebuildsBothOnFirstLaunch() {
        let d = OverlaySettingsSync.decide(previous: nil, current: AppSettings())
        XCTAssertTrue(d.rebuildTextures)
        XCTAssertTrue(d.rebuildPrepared)
    }

    func testOverlaySettingsSyncSkipsWhenNothingRelevantChanged() {
        var s = AppSettings()
        s.maxRenderFPS = 30
        let d = OverlaySettingsSync.decide(previous: AppSettings(), current: s)
        XCTAssertFalse(d.rebuildTextures)
        XCTAssertFalse(d.rebuildPrepared)
    }

    func testOverlaySettingsSyncRebuildsTexturesAndPreparedWhenImagesChange() {
        var s = AppSettings()
        s.patternImages = [PatternImage(name: "x", pixelWidth: 1, pixelHeight: 1,
                                        sha256: "s", isMonochrome: true, hasAlpha: true)]
        let d = OverlaySettingsSync.decide(previous: AppSettings(), current: s)
        XCTAssertTrue(d.rebuildTextures)
        XCTAssertTrue(d.rebuildPrepared, "图像库变了，预解析里的片索引跟着重建的映射也要重建")
    }

    func testOverlaySettingsSyncRebuildsPreparedOnlyWhenShapeOverlaysOrColorsChange() {
        var s = AppSettings()
        s.shapeOverlays = ["round": ShapeOverlayConfig(enabled: true)]
        let d = OverlaySettingsSync.decide(previous: AppSettings(), current: s)
        XCTAssertFalse(d.rebuildTextures)
        XCTAssertTrue(d.rebuildPrepared)
    }

    // MARK: - 出生解析接到「颜色配置」页签「增加1个此颜色的气球」（`AddOneBalloonButton`）

    func testAddOneBalloonButtonUsesResolvedDecor() {
        let expectedDecor = BalloonDecor(slots: [0], tints: [0], seed: 7)
        AddOneBalloonButton.shapes = { [.round] }
        var sent: [WorldCommand] = []
        AddOneBalloonButton.send = { sent.append(contentsOf: $0) }
        AddOneBalloonButton.resolveDecor = { _ in expectedDecor }
        defer {
            AddOneBalloonButton.shapes = { [] }
            AddOneBalloonButton.send = { _ in }
            AddOneBalloonButton.resolveDecor = { _ in .none }
        }
        let preset = ColorPreset(name: "测试色", red: 1, green: 1, blue: 1)
        let view = AddOneBalloonButton.ClickView(preset: preset)
        let event = try! XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [],
                                                       timestamp: 0, windowNumber: 0, context: nil,
                                                       eventNumber: 0, clickCount: 1, pressure: 1))
        view.mouseDown(with: event)
        guard case let .addBalloon(_, _, decor, _)? = sent.first else { return XCTFail("没发出addBalloon") }
        XCTAssertEqual(decor, expectedDecor)
    }

    // MARK: - `BalloonRenderer`确实收到了`setPatternImages`／`setShapeOverlays`（批次5最关键的那条接线）

    /// 造一张最小的真实PNG，写到图像库目录（与`AppDelegate.applyOverlaySettings`调用
    /// `setPatternImages`时读的是同一个位置），用完在调用方的`defer`里精确删除这一个文件，
    /// 不碰目录里其他内容——这个目录是用户真实的图像库落盘位置，不能留测试垃圾，也不能清空别人的。
    private func writeMinimalRedPNG(id: UUID) throws {
        let side = 8
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw XCTSkip("建不出CGContext")
        }
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        guard let cgImage = ctx.makeImage() else { throw XCTSkip("出不了图") }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw XCTSkip("编不出PNG") }
        try FileManager.default.createDirectory(at: PatternImageLibrary.directory, withIntermediateDirectories: true)
        try data.write(to: PatternImageLibrary.fileURL(for: id))
    }

    func testSetPatternImagesBuildsTextureArrayAndSliceMap() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let id = UUID()
        try writeMinimalRedPNG(id: id)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }

        let image = PatternImage(id: id, name: "测试图", pixelWidth: 8, pixelHeight: 8,
                                 sha256: "test", isMonochrome: true, hasAlpha: true)
        renderer.setPatternImages([image])
        // 第0片留给占位（决策178：Metal对未绑定纹理的采样是未定义行为，层循环是运行时条件，
        // 编译器不保证不取纹理，库为空也必须有东西可绑），真实图像从第1片起。
        XCTAssertEqual(renderer.inkSliceOf[id], 1)
        XCTAssertEqual(renderer.inkTextures?.arrayLength, 2, "1张图+1张占位")
    }

    /// 端到端：`setShapeOverlays`配好的叠加位，经出生解析产生的`decor`，真的会在离屏渲染里画出来
    /// ——同一只球，配了图案 vs `decor == .none`，画面平均颜色应当明显不同。
    /// 这条比对着`preparedOverlays`（`private`，测试摸不到）断言更直接，也更贴近`--overlay-preview`
    /// 本来就在验证的那件事，只是换成了单元测试的形式。
    func testSetShapeOverlaysMakesConfiguredPatternVisibleInRender() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/meshes/round.balloonmesh")
        let asset = try BalloonMeshAsset.load(try Data(contentsOf: url))
        renderer.register(asset: asset)

        let id = UUID()
        try writeMinimalRedPNG(id: id)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }
        let image = PatternImage(id: id, name: "测试图", pixelWidth: 8, pixelHeight: 8,
                                 sha256: "test", isMonochrome: true, hasAlpha: true)
        renderer.setPatternImages([image])
        let slot = OverlaySlot(name: "满铺", imageID: id, halfWidth: 0.6)
        renderer.setShapeOverlays(["round": ShapeOverlayConfig(enabled: true, slots: [slot], selection: .all)],
                                  images: [image], colorPresets: [])

        func settle(decor: BalloonDecor) throws -> BalloonSnapshot? {
            var settings = PhysicsSettings()
            settings.gravity = 0
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
            let obstacles = ObstacleSnapshot(timestamp: 0,
                displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))], windows: [])
            let dt = 1.0 / 60.0
            var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: .round, color: .ice, decor: decor, count: 1)])
            for _ in 0..<240 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
            return snap.balloons.first
        }

        guard let withPattern = try settle(decor: BalloonDecor(slots: [0], tints: [0], seed: 1)),
              let without = try settle(decor: .none) else { return XCTFail("结不出气球") }

        func averageColor(_ balloon: BalloonSnapshot) -> (r: Float, g: Float, b: Float)? {
            let side = 96
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for v in balloon.vertices {
                minX = Swift.min(minX, Double(v.x)); maxX = Swift.max(maxX, Double(v.x))
                minY = Swift.min(minY, Double(v.y)); maxY = Swift.max(maxY, Double(v.y))
            }
            let span = Swift.max(maxX - minX, maxY - minY) * 1.15
            let origin = Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2)
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .shared
            guard let texture = renderer.device.makeTexture(descriptor: d) else { return nil }
            guard renderer.render(texture: texture, balloons: [balloon], windows: [],
                                  origin: origin, sizeMeters: Vector2(x: span, y: span)) else { return nil }
            var raw = [UInt8](repeating: 0, count: side * side * 4)
            raw.withUnsafeMutableBytes { buf in
                texture.getBytes(buf.baseAddress!, bytesPerRow: side * 4,
                                 from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            var sumR: Float = 0, sumG: Float = 0, sumB: Float = 0
            for i in 0..<(side * side) {
                // bgra8Unorm：index 0=B,1=G,2=R,3=A
                sumB += Float(raw[4 * i]); sumG += Float(raw[4 * i + 1]); sumR += Float(raw[4 * i + 2])
            }
            let n = Float(side * side)
            return (sumR / n, sumG / n, sumB / n)
        }

        guard let withColor = averageColor(withPattern), let withoutColor = averageColor(without) else {
            return XCTFail("出不了图")
        }
        let diff = abs(withColor.r - withoutColor.r) + abs(withColor.g - withoutColor.g) + abs(withColor.b - withoutColor.b)
        XCTAssertGreaterThan(diff, 2.0,
            "配了图案（红色满铺贴片）的球，平均画面颜色应当与没有图案的对照明显不同（实测差值\(diff)/255，按通道求和）")
    }

    // MARK: - 第1条：画布`aspectFit`（轮廓不许被拉成面板的比例）

    /// 画布不是正方形时，横纵两个方向的「每米多少点」必须相等。
    /// 改前`span`直接取`(w + 2·pad, h + 2·pad)`并各自铺满画布，这两个数不相等，
    /// 需求方看到的就是donut竖向拉长成椭圆环、round变长条。
    func testCanvasGeometryUsesUniformScaleOnNonSquareCanvas() throws {
        let sizes = [CGSize(width: 420, height: 260), CGSize(width: 260, height: 420),
                     CGSize(width: 600, height: 180), CGSize(width: 300, height: 300)]
        for shape in BalloonShape.allCases {
            let asset = try loadAsset(shape)
            for size in sizes {
                let geo = try XCTUnwrap(OverlayCanvasGeometry(asset: asset, viewSize: size),
                                        "\(shape.rawValue) \(size)：算不出画布几何")
                XCTAssertEqual(geo.pixelsPerMeter, geo.pixelsPerMeterVertical, accuracy: 1e-9,
                    "\(shape.rawValue) \(size)：横纵比例不一致，轮廓会被拉成面板的比例")
            }
        }
    }

    /// `aspectFit`的另一半：轮廓要**整个落在画布里**并居中，四周还留得出手柄的半径。
    func testCanvasGeometryFitsOutlineInsideViewAndCentres() throws {
        for shape in BalloonShape.allCases {
            let asset = try loadAsset(shape)
            let box = try XCTUnwrap(asset.standardBoundingBox)
            for size in [CGSize(width: 420, height: 260), CGSize(width: 260, height: 420)] {
                let geo = try XCTUnwrap(OverlayCanvasGeometry(asset: asset, viewSize: size))
                let a = geo.pixel(fromWorld: Vector2(x: box.min.x, y: box.min.y))
                let b = geo.pixel(fromWorld: Vector2(x: box.max.x, y: box.max.y))
                let left = Swift.min(a.x, b.x), right = Swift.max(a.x, b.x)
                let top = Swift.min(a.y, b.y), bottom = Swift.max(a.y, b.y)
                XCTAssertGreaterThan(left, 0, "\(shape.rawValue) \(size)：左侧出界")
                XCTAssertLessThan(right, size.width, "\(shape.rawValue) \(size)：右侧出界")
                XCTAssertGreaterThan(top, 0, "\(shape.rawValue) \(size)：上方出界")
                XCTAssertLessThan(bottom, size.height, "\(shape.rawValue) \(size)：下方出界")
                // 居中：两侧留白相等（容差0.5点，浮点与取整）
                XCTAssertEqual(left, size.width - right, accuracy: 0.5, "\(shape.rawValue) \(size)：横向没居中")
                XCTAssertEqual(top, size.height - bottom, accuracy: 0.5, "\(shape.rawValue) \(size)：纵向没居中")
                // 轮廓在画布上的宽高比必须等于它在世界里的宽高比——这就是「没有被拉扁」本身
                let worldAspect = (box.max.x - box.min.x) / (box.max.y - box.min.y)
                let pixelAspect = Double(right - left) / Double(bottom - top)
                XCTAssertEqual(pixelAspect, worldAspect, accuracy: 1e-6,
                    "\(shape.rawValue) \(size)：画布上的宽高比\(pixelAspect)与世界里的\(worldAspect)对不上")
            }
        }
    }

    /// 往返误差在非正方形画布上同样成立（原来的往返测试只用了400×400，正好掩盖了第1条）。
    func testCanvasPixelRoundTripOnNonSquareCanvas() throws {
        let viewSize = CGSize(width: 420, height: 260)
        for shape in BalloonShape.allCases {
            let asset = try loadAsset(shape)
            let geo = try XCTUnwrap(OverlayCanvasGeometry(asset: asset, viewSize: viewSize))
            let stride = Swift.max(asset.interior.triangles.count / 12, 1)
            var checked = 0
            for (i, tri) in asset.interior.triangles.enumerated() where i % stride == 0 && tri.count >= 3 {
                guard let a = asset.standardPosition(ofVertex: tri[0]),
                      let b = asset.standardPosition(ofVertex: tri[1]),
                      let c = asset.standardPosition(ofVertex: tri[2]) else { continue }
                let centroid = Vector2(x: (a.x + b.x + c.x) / 3, y: (a.y + b.y + c.y) / 3)
                let pixel = geo.pixel(fromWorld: centroid)
                guard pixel.x >= 0, pixel.x <= viewSize.width, pixel.y >= 0, pixel.y <= viewSize.height else { continue }
                let world = geo.worldPoint(fromPixel: pixel)
                guard let (uv, _) = asset.uv(atStandardPoint: world),
                      let worldBack = asset.standardPoint(atUV: uv) else {
                    XCTFail("\(shape.rawValue)：三角形\(i)查不回去")
                    continue
                }
                let pixelBack = geo.pixel(fromWorld: worldBack)
                let error = Double(hypot(pixelBack.x - pixel.x, pixelBack.y - pixel.y))
                XCTAssertLessThan(error, 0.5, "\(shape.rawValue)三角形\(i)：往返误差\(error)pt")
                checked += 1
            }
            XCTAssertGreaterThan(checked, 0, "\(shape.rawValue)：一个三角形都没验到")
        }
    }

    // MARK: - 第4条：贴图预览的几何（与着色器同一口径）

    /// 贴片在画布上的宽高比必须等于图像自身的宽高比——`aspectFit`之后横纵同一个比例，
    /// 所以「世界里不变形」等价于「画布上不变形」。
    func testPatchGeometryPreservesImageAspect() throws {
        let asset = try loadAsset(.round)
        let geo = try XCTUnwrap(OverlayCanvasGeometry(asset: asset, viewSize: CGSize(width: 420, height: 260)))
        for aspect in [0.5, 1.0, 1.6, 3.0] {
            let slot = OverlaySlot(name: "x", imageID: UUID(), halfWidth: 0.2)
            let patch = try XCTUnwrap(OverlayPatternPreview.patchGeometry(slot: slot, imageAspect: aspect,
                                                                          asset: asset, geo: geo))
            XCTAssertEqual(Double(patch.halfWidth / patch.halfHeight), aspect, accuracy: 1e-6,
                           "图像宽高比\(aspect)：贴片被拉变形了")
        }
    }

    /// 半宽的口径与着色器一致：`halfWidth`是「参考包围盒**高度**的比例」
    /// （着色器先`d.x *= bboxAspect`再与`halfU`比）。两处各算一遍就会错两遍。
    func testPatchGeometryHalfWidthMatchesShaderConvention() throws {
        let asset = try loadAsset(.round)
        let box = try XCTUnwrap(asset.standardBoundingBox)
        let geo = try XCTUnwrap(OverlayCanvasGeometry(asset: asset, viewSize: CGSize(width: 400, height: 300)))
        let slot = OverlaySlot(name: "x", imageID: UUID(), halfWidth: 0.25)
        let patch = try XCTUnwrap(OverlayPatternPreview.patchGeometry(slot: slot, imageAspect: 1,
                                                                      asset: asset, geo: geo))
        let expected = 0.25 * (box.max.y - box.min.y) * geo.pixelsPerMeter
        XCTAssertEqual(Double(patch.halfWidth), expected, accuracy: 1e-6)
    }

    /// 旋转在画布坐标系里反号：世界y向上、画布y向下。
    func testPatchGeometryRotationIsFlippedForCanvas() throws {
        let asset = try loadAsset(.round)
        let geo = try XCTUnwrap(OverlayCanvasGeometry(asset: asset, viewSize: CGSize(width: 300, height: 300)))
        let slot = OverlaySlot(name: "x", imageID: UUID(), rotationDegrees: 30)
        let patch = try XCTUnwrap(OverlayPatternPreview.patchGeometry(slot: slot, imageAspect: 1,
                                                                      asset: asset, geo: geo))
        XCTAssertEqual(Double(patch.rotation), -30 * Double.pi / 180, accuracy: 1e-9)
    }

    /// 预览的着色取色：固定色用自己、随机列表取第一个候选（预设按名字查）、取气球色按掺白比例调。
    func testPreviewTintColourResolution() {
        let preset = ColorPreset(name: "暖黄", red: 1, green: 0.8, blue: 0.2)
        let fixed = OverlayPatternPreview.tintColor(.fixed(OverlayRGBA(red: 0.1, green: 0.2, blue: 0.3)),
                                                    presets: [preset])
        XCTAssertEqual(fixed.red, 0.1, accuracy: 1e-9)
        let list = OverlayPatternPreview.tintColor(.randomList([.preset("暖黄"), .literal(.white)]), presets: [preset])
        XCTAssertEqual(list.green, 0.8, accuracy: 1e-9)
        let unknown = OverlayPatternPreview.tintColor(.randomList([.preset("查无此名")]), presets: [preset])
        XCTAssertEqual(unknown.red, 1, accuracy: 1e-9, "查不到的预设名退回白色，与渲染侧同一口径")
        let follow = OverlayPatternPreview.tintColor(.followBalloon(lighten: 0.5), presets: [preset])
        XCTAssertEqual(follow.blue, 0.2 + 0.8 * 0.5, accuracy: 1e-9)
    }

    // MARK: - 第5条：删除叠加位不许在写回之后再读按下标的元素绑定

    /// SwiftUI绑定集合版`ForEach($config.slots)`那条元素绑定的**复刻**：`get`按下标读数组。
    ///
    /// 真实实现在越界时直接trap（进程signal 5，正是需求方看到的「立即崩溃」）。
    /// 这里把越界记下来而不是trap，测试才有机会断言而不是把整个测试进程带走。
    /// 被测的是生产代码`OverlaySlotRowAction`本身，不是这份复刻。
    private final class IndexedSlotBindingProbe {
        var config: ShapeOverlayConfig
        let index: Int
        private(set) var outOfRangeReads = 0

        init(config: ShapeOverlayConfig, index: Int) {
            self.config = config
            self.index = index
        }

        /// `ForEach($array)`给出的那条`Binding<OverlaySlot>`。
        var elementBinding: Binding<OverlaySlot> {
            Binding(
                get: {
                    guard self.index < self.config.slots.count else {
                        self.outOfRangeReads += 1
                        // 真实实现是`self.config.slots[self.index]`——数组越界，当场崩
                        return OverlaySlot(name: "", imageID: UUID())
                    }
                    return self.config.slots[self.index]
                },
                set: { newValue in
                    guard self.index < self.config.slots.count else {
                        self.outOfRangeReads += 1
                        return
                    }
                    self.config.slots[self.index] = newValue
                })
        }

        var configBinding: Binding<ShapeOverlayConfig> {
            Binding(get: { self.config }, set: { self.config = $0 })
        }
    }

    /// **第5条的复现与回归**：只有一个叠加位时点「删除」。
    /// 改前的写法（`config.wrappedValue = c`之后再读`slot.wrappedValue.id`）在这一步读`slots[0]`，
    /// 而数组已经空了——越界。改后`OverlaySlotRowAction.delete`先取id，一次越界读都不该有。
    func testDeletingTheOnlySlotNeverReadsElementBindingAfterMutation() {
        let only = OverlaySlot(name: "胸前", imageID: UUID())
        let probe = IndexedSlotBindingProbe(config: ShapeOverlayConfig(enabled: true, slots: [only]), index: 0)
        var selected: UUID? = only.id
        let selectionBinding = Binding(get: { selected }, set: { selected = $0 })

        OverlaySlotRowAction.delete(config: probe.configBinding, slot: probe.elementBinding,
                                    selection: selectionBinding)

        XCTAssertEqual(probe.outOfRangeReads, 0,
            "删除路径在写回之后又读了按下标的元素绑定——真实SwiftUI在这里直接崩（需求方2026-09-18第5条）")
        XCTAssertTrue(probe.config.slots.isEmpty)
        XCTAssertNil(selected, "删掉的正是当前选中位，选中项要跟着清掉")
    }

    /// 删中间一位：不越界，但改前的写法会读到**被顶上来的那一位**，
    /// 于是「删的是A、清掉的选中项是B」。同一条路径一并守住。
    func testDeletingMiddleSlotClearsTheRightSelection() {
        let a = OverlaySlot(name: "a", imageID: UUID())
        let b = OverlaySlot(name: "b", imageID: UUID())
        let c = OverlaySlot(name: "c", imageID: UUID())
        let probe = IndexedSlotBindingProbe(config: ShapeOverlayConfig(slots: [a, b, c]), index: 1)
        var selected: UUID? = c.id
        OverlaySlotRowAction.delete(config: probe.configBinding, slot: probe.elementBinding,
                                    selection: Binding(get: { selected }, set: { selected = $0 }))
        XCTAssertEqual(probe.config.slots.map { $0.name }, ["a", "c"])
        XCTAssertEqual(selected, c.id, "删的是b，选中的c不该被清掉")
        XCTAssertEqual(probe.outOfRangeReads, 0)
    }

    /// 上移同理：改前在`swapAt`之后再读元素绑定，拿到的是换上来的那一位。
    func testMoveUsesIdCapturedBeforeMutation() {
        let a = OverlaySlot(name: "a", imageID: UUID())
        let b = OverlaySlot(name: "b", imageID: UUID())
        let c = OverlaySlot(name: "c", imageID: UUID())
        let probe = IndexedSlotBindingProbe(config: ShapeOverlayConfig(slots: [a, b, c]), index: 2)
        OverlaySlotRowAction.move(config: probe.configBinding, slot: probe.elementBinding, up: true)
        XCTAssertEqual(probe.config.slots.map { $0.name }, ["a", "c", "b"])
        OverlaySlotRowAction.move(config: probe.configBinding, slot: probe.elementBinding, up: false)
        XCTAssertEqual(probe.config.slots.map { $0.name }, ["a", "c", "b"],
                       "此时下标2上的是b、已在末尾，下移不动")
        XCTAssertEqual(probe.outOfRangeReads, 0)
    }

    /// 画布右键菜单那条删除路径（`onDelete`）与列表按钮走同一份`removeSlot`，
    /// 删完`.fixed`选择里的死引用也一并清掉。
    func testCanvasDeleteAndListDeleteAgreeOnFixedSelection() {
        let a = OverlaySlot(name: "a", imageID: UUID())
        let b = OverlaySlot(name: "b", imageID: UUID())
        var viaList = ShapeOverlayConfig(enabled: true, slots: [a, b], selection: .fixed([a.id, b.id]))
        var viaCanvas = viaList
        OverlaySlotEditor.removeSlot(&viaList, id: a.id)
        OverlaySlotEditor.removeSlot(&viaCanvas, id: a.id)
        XCTAssertEqual(viaList, viaCanvas)
        guard case let .fixed(ids) = viaList.selection else { return XCTFail("selection应仍是.fixed") }
        XCTAssertEqual(ids, [b.id])
    }

    // MARK: - 第6条：移除图像与删除叠加位是同一条删除路径

    /// 移除图像时，被摘掉的叠加位也要把`.fixed`里的id清干净（改前只做`slots.removeAll`，
    /// `.fixed(ids)`里留下死引用，与「删叠加位」按钮行为不一致）。
    func testRemoveImageCleansFixedSelectionAndReportsRemovedSlots() {
        let imageID = UUID()
        let other = UUID()
        let hit = OverlaySlot(name: "要删的", imageID: imageID)
        let keep = OverlaySlot(name: "留下的", imageID: other)
        var images = [PatternImage(id: imageID, name: "x", pixelWidth: 4, pixelHeight: 4,
                                   sha256: "s", isMonochrome: true, hasAlpha: true),
                      PatternImage(id: other, name: "y", pixelWidth: 4, pixelHeight: 4,
                                   sha256: "t", isMonochrome: false, hasAlpha: true)]
        var overlays: [String: ShapeOverlayConfig] = [
            "round": ShapeOverlayConfig(enabled: true, slots: [hit, keep], selection: .fixed([hit.id, keep.id]))
        ]
        let removed = PatternLibraryEditor.remove(imageID: imageID, images: &images, overlays: &overlays)
        XCTAssertEqual(removed, [hit.id], "要报出被摘掉的叠加位id，调用方据此清当前选中项")
        XCTAssertEqual(overlays["round"]?.slots.map { $0.id }, [keep.id])
        guard case let .fixed(ids) = overlays["round"]?.selection else { return XCTFail("selection应仍是.fixed") }
        XCTAssertEqual(ids, [keep.id], "「指定」里对已删叠加位的引用要一并清掉")
        XCTAssertEqual(images.map { $0.id }, [other])
    }

    /// 已出生气球的`decor`在「移除图像」之后同样要被修正
    /// （`AppDelegate.fixupOverlayIndices`用的就是这一对纯函数，与删叠加位共用）。
    func testRemoveImageRemapsDecorOfBornBalloons() {
        let imageID = UUID()
        let other = UUID()
        let s0 = OverlaySlot(name: "0", imageID: other)
        let s1 = OverlaySlot(name: "1", imageID: imageID)   // 这一位会被「移除图像」摘掉
        let s2 = OverlaySlot(name: "2", imageID: other)
        var images = [PatternImage(id: imageID, name: "x", pixelWidth: 4, pixelHeight: 4,
                                   sha256: "s", isMonochrome: true, hasAlpha: true)]
        var overlays: [String: ShapeOverlayConfig] = [
            "round": ShapeOverlayConfig(enabled: true, slots: [s0, s1, s2], selection: .all)
        ]
        let before = overlays["round"]?.slots ?? []
        PatternLibraryEditor.remove(imageID: imageID, images: &images, overlays: &overlays)
        let after = overlays["round"]?.slots ?? []
        let map = OverlaySlotEditor.indexRemap(before: before, after: after)

        // 一只三层都叠上的球：中间那一层没了，第三层的下标要从2挪到1
        let decor = BalloonDecor(slots: [0, 1, 2], tints: [3, 4, 5], seed: 9)
        let fixed = OverlaySlotEditor.remapDecor(decor, using: map)
        XCTAssertEqual(fixed.slots, [0, 1])
        XCTAssertEqual(fixed.tints, [3, 5], "被摘掉那一位的tint要跟着走，不能错位")
        XCTAssertEqual(fixed.seed, 9, "种子不参与重排")

        // 只叠了被删那一层的球：修正后没有图案
        let onlyRemoved = OverlaySlotEditor.remapDecor(BalloonDecor(slots: [1], tints: [0], seed: 1), using: map)
        XCTAssertTrue(onlyRemoved.slots.isEmpty)
    }
}
