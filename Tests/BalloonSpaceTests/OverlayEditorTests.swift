import XCTest
import AppKit
import Metal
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

        func settle(decor: BalloonDecor) -> BalloonSnapshot? {
            var settings = PhysicsSettings()
            settings.gravity = 0
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
            let obstacles = ObstacleSnapshot(timestamp: 0,
                displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))], windows: [])
            let dt = 1.0 / 60.0
            var snap = world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: .round, color: .ice, decor: decor, count: 1)])
            for _ in 0..<240 { snap = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
            return snap.balloons.first
        }

        guard let withPattern = settle(decor: BalloonDecor(slots: [0], tints: [0], seed: 1)),
              let without = settle(decor: .none) else { return XCTFail("结不出气球") }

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
}
