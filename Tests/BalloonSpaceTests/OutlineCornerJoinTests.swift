import Foundation
import Metal
import XCTest
import simd
import BalloonCore
@testable import BalloonSpace

/// 1.1.0需求方实机反馈第7条（描边锯齿感严重，图07：拐角处甩出长刺、尖角处像星星）的回归钉子。
///
/// `selectionBand`／`polylineBand`原来的miter一律按`1/cosHalf`伸长、封顶3倍带宽（决策148/150）；
/// 锐角处即使封顶，顶点仍会沿角平分线冲出去多达3倍带宽，多个连续锐角叠加就是实机看到的「刺」与「星」。
/// 默认改成`roundJoin`（1.1.0描边与轮廓渲染轨）：超过`roundJoinTriggerScale`（1.5倍带宽，也是90度直角miter伸长量
/// √2≈1.414的一点点余量）后改铺圆角扇形，扇形上每个点都精确落在目标半径处，不会再有单点甩出去的情况。
///
/// 数字量具「带子顶点离中心线的最大偏移／目标半径」，改前改后与两个候选的完整对照表见
/// `data/investigations/outline-and-silhouette-aliasing/README.md`；这里只钉住会让实机再现刺/星的回归。
final class OutlineCornerJoinTests: XCTestCase {
    private struct FrozenSnapshot: Decodable {
        struct Nozzle: Decodable { var base: [Double]; var axis: [Double]; var isTied: Bool; var lipWidth: Double }
        var vertices: [[Double]]; var loopSizes: [Int]; var lambdaPerVertex: [Double]; var regionShape: [Double]
        var nozzle: Nozzle; var fillRatio: Double; var pressureDeltaPa: Double; var totalMoles: Double; var centroid: [Double]
    }

    private var savedStyle: BalloonRenderer.CornerJoinStyle = .roundJoin

    override func setUp() {
        super.setUp()
        savedStyle = BalloonRenderer.cornerJoinStyle
    }

    override func tearDown() {
        BalloonRenderer.cornerJoinStyle = savedStyle
        super.tearDown()
    }

    private func frozenSnapshot(_ shape: String) throws -> BalloonSnapshot {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("data/investigations/deflated-render-smoothing/baseline/\(shape)-runtime-snapshot.json")
        let frozen = try JSONDecoder().decode(FrozenSnapshot.self, from: Data(contentsOf: url))
        return BalloonSnapshot(id: 1, shape: try XCTUnwrap(BalloonShape(rawValue: shape)), color: .ice, layer: .normal,
                               vertices: frozen.vertices.map { SIMD2(Float($0[0]), Float($0[1])) }, loopSizes: frozen.loopSizes,
                               lambdaPerVertex: frozen.lambdaPerVertex.map(Float.init), regionShape: frozen.regionShape.map(Float.init),
                               nozzle: NozzleSnapshot(base: SIMD2(Float(frozen.nozzle.base[0]), Float(frozen.nozzle.base[1])), axis: SIMD2(Float(frozen.nozzle.axis[0]), Float(frozen.nozzle.axis[1])), isTied: frozen.nozzle.isTied, lipWidth: Float(frozen.nozzle.lipWidth)),
                               contactNormals: [], isSelected: true, isGrabbed: false, isPinned: false, isAutoInflating: false,
                               pressureDeltaPa: frozen.pressureDeltaPa, totalMoles: frozen.totalMoles, fillRatio: frozen.fillRatio,
                               dominantSpecies: .air, centroid: SIMD2(Float(frozen.centroid[0]), Float(frozen.centroid[1])))
    }

    private func texture(_ device: MTLDevice, side: Int) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        return try XCTUnwrap(device.makeTexture(descriptor: descriptor))
    }

    private func pixels(_ texture: MTLTexture, side: Int) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: side * side * 4)
        result.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: side * 4,
                                                          from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0) }
        return result
    }

    private func frozenFrame(_ snapshot: BalloonSnapshot) -> (origin: Vector2, span: Double) {
        let xs = snapshot.vertices.map { Double($0.x) }, ys = snapshot.vertices.map { Double($0.y) }
        let span = Swift.max((xs.max()! - xs.min()!) * 1.2, (ys.max()! - ys.min()!) * 1.2, 1e-3)
        return (Vector2(x: (xs.min()! + xs.max()! - span) * 0.5, y: (ys.min()! + ys.max()! - span) * 0.5), span)
    }

    // MARK: - 直接测`cornerOffsets`：拐角算法本身的核心断言，不经过整张带子的间接测量

    /// 一个很尖的拐角（两条边法向之间转角约167度，miter理论伸长量约12.7倍），
    /// 用来验证各候选在「真正尖」的角上到底做了什么。
    private let sharpNPrev = Vector2(x: 1, y: 0)
    private let sharpNNext = Vector2(x: cos(2.79), y: sin(2.79))  // 转角约159.9度

    /// 旧行为（基线，仅用于对照，不是默认）：miter伸长量理论值远超3，应当被封顶在3.0。
    func testMiterCapped3xBaselineHitsTheCap() {
        let offsets = BalloonRenderer.cornerOffsets(nPrev: sharpNPrev, nNext: sharpNNext, style: .miterCapped3x)
        XCTAssertEqual(offsets.count, 1, "miterCapped3x永远只有一个方向（单点miter）")
        XCTAssertEqual(offsets[0].scale, 3.0, accuracy: 1e-6, "尖角应当被封顶在3倍带宽，这就是实机甩出长刺的那个3")
    }

    /// 候选一：上限降到1.5倍，同一个尖角应当摸到1.5这个新上限（比3.0好，但仍是「单点甩出去」的做法）。
    func testMiterCapped1_5xCandidateCapsAt1_5() {
        let offsets = BalloonRenderer.cornerOffsets(nPrev: sharpNPrev, nNext: sharpNNext, style: .miterCapped1_5x)
        XCTAssertEqual(offsets.count, 1)
        XCTAssertEqual(offsets[0].scale, 1.5, accuracy: 1e-6, "候选一应当把同一个尖角封顶在1.5倍带宽")
    }

    /// 候选二（默认）：同一个尖角应当触发圆角扇形（方向数>1），且**每个方向的scale都精确等于1**——
    /// 这正是「不会甩刺」的数学保证：不管转角多尖，扇形上的点永远精确落在目标半径处，不会被拉长。
    func testRoundJoinDefaultProducesAFanWhereEveryDirectionSitsExactlyOnTheRadius() {
        XCTAssertEqual(BalloonRenderer.cornerJoinStyle, .roundJoin, "默认应为roundJoin（1.1.0决策）")
        let offsets = BalloonRenderer.cornerOffsets(nPrev: sharpNPrev, nNext: sharpNNext, style: .roundJoin)
        XCTAssertGreaterThan(offsets.count, 1, "转角约160度已远超roundJoinTriggerScale（1.5倍对应约96度），应当触发圆角扇形")
        for o in offsets {
            XCTAssertEqual(o.scale, 1.0, accuracy: 1e-9, "圆角扇形每个方向都不伸长，精确落在半径上")
        }
        // 扇形方向应当从nPrev平滑过渡到nNext（首尾对应，中间单调插值），而不是随便乱插
        XCTAssertEqual(offsets.first!.dir.x, sharpNPrev.x, accuracy: 1e-6)
        XCTAssertEqual(offsets.first!.dir.y, sharpNPrev.y, accuracy: 1e-6)
        XCTAssertEqual(offsets.last!.dir.x, sharpNNext.x, accuracy: 1e-6)
        XCTAssertEqual(offsets.last!.dir.y, sharpNNext.y, accuracy: 1e-6)
    }

    /// 90度直角（miter伸长量√2≈1.414）低于roundJoin的触发门限（1.5），应当仍走单点miter——
    /// 这保证了`SelectionOutlineTests`那批用90度矩形写死断言的既有测试在新默认下逐位不变。
    func testRightAngleStaysBelowTheRoundJoinTrigger() {
        let nPrev = Vector2(x: 0, y: -1), nNext = Vector2(x: 1, y: 0)  // 90度转角
        let offsets = BalloonRenderer.cornerOffsets(nPrev: nPrev, nNext: nNext, style: .roundJoin)
        XCTAssertEqual(offsets.count, 1, "90度直角不该触发圆角扇形")
        XCTAssertEqual(offsets[0].scale, 2.0.squareRoot(), accuracy: 1e-6)
    }

    // MARK: - 整张带子的间接验证：量「离最近centerline线段的距离」而不是离某个固定点的距离

    /// 一个带尖角的多边形：在(0,0)处两条边的转角很大（模拟气嘴尖、两球相交折痕这类真实尖角），
    /// 逆时针，材料侧法向朝外，跟`SelectionOutlineTests`同一套定义。
    private func sharpCornerSnapshot() -> BalloonSnapshot {
        let apex = SIMD2<Float>(0, 0)
        let a = SIMD2<Float>(-1, 3)
        let b = SIMD2<Float>(1, 3)
        let base0 = SIMD2<Float>(2, 6)
        let base1 = SIMD2<Float>(-2, 6)
        let outer = [apex, b, base0, base1, a]
        return BalloonSnapshot(
            id: 1, shape: .round, color: .ice, layer: .normal,
            vertices: outer, loopSizes: [outer.count], lambdaPerVertex: Array(repeating: 1, count: outer.count),
            regionShape: [0],
            nozzle: NozzleSnapshot(base: SIMD2(0, 3), axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: true, isGrabbed: false, isPinned: false,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
            dominantSpecies: .air, centroid: SIMD2(0, 3.6))
    }

    /// 带子任意顶点离**它最近的那条中心线线段**的距离，除以目标半径`width`。
    /// 不能只量「离某个固定点的距离」：带子铺在整条轮廓上，远离尖角的那些顶点自然离尖角很远，
    /// 但离它们自己那段中心线仍然很近——真正要抓的是「铺出来的点跑到中心线以外多远」。
    private func maxOffsetFromCenterline(_ band: [BalloonMeshBuffers.Vertex], centerline: [SIMD2<Float>], targetRadius: Double) -> Double {
        guard targetRadius > 0, centerline.count >= 2 else { return 0 }
        var worst = 0.0
        for v in band {
            var best = Double.infinity
            for k in 0..<centerline.count {
                let a = Vector2(x: Double(centerline[k].x), y: Double(centerline[k].y))
                let b = Vector2(x: Double(centerline[(k + 1) % centerline.count].x), y: Double(centerline[(k + 1) % centerline.count].y))
                let p = Vector2(x: Double(v.position.x), y: Double(v.position.y))
                let closest = PolygonMath.closestPoint(on: a, b, to: p)
                best = Swift.min(best, closest.distance(to: p))
            }
            worst = Swift.max(worst, best)
        }
        return worst / targetRadius
    }

    /// 旧`miterCapped3x`基线：尖角处的单点miter会明显跑出中心线以外（远超1倍目标半径）。
    func testMiterCapped3xBaselineOnRealPolygonOvershootsTheCenterline() {
        BalloonRenderer.cornerJoinStyle = .miterCapped3x
        let b = sharpCornerSnapshot()
        let width = 0.2
        let band = BalloonRenderer.selectionBand(b, width: width, side: -1)
        let ratio = maxOffsetFromCenterline(band, centerline: b.vertices, targetRadius: width)
        XCTAssertGreaterThan(ratio, 1.5, "旧miter基线在尖角处应当明显跑出中心线以外，实测\(ratio)")
    }

    /// 默认`roundJoin`：同一个多边形，带子任意顶点离中心线的偏移都应当收在目标半径的一点点余量内
    /// （圆角扇形的每个点精确在半径上，理论比值应为1.0，只留浮点与折线几何本身的误差）。
    func testRoundJoinDefaultOnRealPolygonStaysCloseToTheCenterline() {
        XCTAssertEqual(BalloonRenderer.cornerJoinStyle, .roundJoin, "默认应为roundJoin（1.1.0决策）")
        let b = sharpCornerSnapshot()
        let width = 0.2
        let band = BalloonRenderer.selectionBand(b, width: width, side: -1)
        let ratio = maxOffsetFromCenterline(band, centerline: b.vertices, targetRadius: width)
        XCTAssertLessThan(ratio, 1.1, "roundJoin不应该在尖角处甩出明显超过目标半径的顶点，实测\(ratio)")
    }

    /// 候选三：铺带前先做一轮Chaikin角切细分，尖角变钝，之后即使仍按`miterCapped3x`铺带，
    /// 偏移量也应当明显小于完全不做任何平滑处理的旧基线（不要求量化到具体倍数，只要求「比不细分时好」）。
    func testChaikinPreSmoothCandidateReducesOvershootVersusBaseline() {
        let b = sharpCornerSnapshot()
        let width = 0.2
        BalloonRenderer.cornerJoinStyle = .miterCapped3x
        let baseline = maxOffsetFromCenterline(BalloonRenderer.selectionBand(b, width: width, side: -1),
                                               centerline: b.vertices, targetRadius: width)
        BalloonRenderer.cornerJoinStyle = .chaikinPreSmooth
        let smoothed = maxOffsetFromCenterline(BalloonRenderer.selectionBand(b, width: width, side: -1),
                                               centerline: b.vertices, targetRadius: width)
        XCTAssertLessThan(smoothed, baseline, "Chaikin预平滑候选应当比不做任何平滑的旧基线甩刺更轻，基线\(baseline)对\(smoothed)")
    }

    /// 90度直角（`SelectionOutlineTests`用的那类矩形）不该触发圆角扇形：默认样式下三角形数应当
    /// 与旧`miterCapped3x`逐位相同（都是单个miter点，4条边×6顶点）。
    func testRightAngleCornersStillUsePlainMiterUnderDefaultStyle() {
        let outer: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)]
        let b = BalloonSnapshot(
            id: 1, shape: .round, color: .ice, layer: .normal,
            vertices: outer, loopSizes: [4], lambdaPerVertex: Array(repeating: 1, count: 4),
            regionShape: [0],
            nozzle: NozzleSnapshot(base: SIMD2(0.5, 0), axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: true, isGrabbed: false, isPinned: false,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
            dominantSpecies: .air, centroid: SIMD2(0.5, 0.5))
        XCTAssertEqual(BalloonRenderer.cornerJoinStyle, .roundJoin)
        let band = BalloonRenderer.selectionBand(b, width: 0.1, side: 1)
        XCTAssertEqual(band.count, 4 * 6, "90度直角不该触发圆角扇形，顶点数应与旧miter逐位相同")
    }

    /// treble、notes和donut的冻结放气态走生产`prepareGeometry`后，外发光仍须覆盖每个环。
    /// 它们的狭窄气嘴会产生几何重叠，最终是否重复混合由后面的离屏像素回归验证。
    func testFrozenSelectedContoursKeepGlowContinuous() throws {
        let renderer = try XCTUnwrap(BalloonRenderer())
        let assets = Dictionary(uniqueKeysWithValues: RenderPreview.loadAssets().map { ($0.shape, $0) })
        for asset in assets.values { renderer.register(asset: asset) }
        let savedIterations = DeflatedRenderSmoothing.additionalIterations
        defer { DeflatedRenderSmoothing.additionalIterations = savedIterations }
        DeflatedRenderSmoothing.additionalIterations = 6
        for name in ["treble", "notes", "donut"] {
            let snapshot = try frozenSnapshot(name)
            let asset = try XCTUnwrap(assets[name])
            let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
            let geometry = renderer.prepareGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: [])
            var outline = snapshot
            outline.vertices = geometry.outlineVertices
            outline.loopSizes = geometry.outlineLoopSizes
            let solid = BalloonRenderer.selectionBandWidth(snapshot, fraction: BalloonRenderer.selectionOuterBandFraction,
                                                           minimum: 0)
            let glow = BalloonRenderer.selectionBand(outline,
                                                      width: BalloonRenderer.selectionBandWidth(snapshot, fraction: BalloonRenderer.selectionGlowFraction, minimum: 0),
                                                      side: -1, from: solid, fadeOutward: true)
            XCTAssertGreaterThanOrEqual(glow.count, outline.vertices.count * 6,
                                        "\(name)的外发光必须沿平滑后的每条实际轮廓边连续绘制")
        }
    }

    /// 同一冻结平滑几何的实际离屏入口。三个采样点都是父提交中的重复source-over灰蓝三角中心；
    /// coverage mask后它们恢复为单层描边的亮度，同时孔环仍由上面的连续性断言覆盖。
    func testFrozenSelectedContoursDoNotDarkenAtKnownSeams() throws {
        let renderer = try XCTUnwrap(BalloonRenderer())
        let assets = Dictionary(uniqueKeysWithValues: RenderPreview.loadAssets().map { ($0.shape, $0) })
        for asset in assets.values { renderer.register(asset: asset) }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let side = 900
        let savedIterations = DeflatedRenderSmoothing.additionalIterations
        defer { DeflatedRenderSmoothing.additionalIterations = savedIterations }
        DeflatedRenderSmoothing.additionalIterations = 6
        for (name, x, y, minimumRed) in [("treble", 539, 602, UInt8(195)), ("notes", 804, 422, UInt8(195)), ("donut", 654, 795, UInt8(215))] {
            let snapshot = try frozenSnapshot(name)
            let frame = frozenFrame(snapshot)
            let texture = try texture(device, side: side)
            XCTAssertTrue(renderer.render(texture: texture, balloons: [snapshot], windows: [], origin: frame.origin,
                                          sizeMeters: Vector2(x: frame.span, y: frame.span)))
            let rendered = pixels(texture, side: side)
            // RenderPreview.write按Metal读回的行序直接写PNG：两者都是左下原点的预乘BGRA；这里只
            // 做同一套白底合成，不再翻Y，故留档PNG的(x,y)直接对应纹理行y。
            let i = (y * side + x) * 4
            let redOnWhite = UInt8(Swift.min(255, Int(rendered[i + 2]) + 255 - Int(rendered[i + 3])))
            XCTAssertGreaterThan(rendered[i + 3], 12, "\(name)的取样点必须落在实际合成结果内，空白背景不能通过亮度断言")
            XCTAssertGreaterThanOrEqual(redOnWhite, minimumRed,
                                        "\(name)的已知接缝像素不能被同球重复辉光压暗")
        }
    }

    /// 同一冻结treble的产品渲染入口：选中带的边缘覆盖由4×mask resolve产生，不能退化成nearest的1×硬边。
    func testSelectionMaskPreserves4xCoverageTransition() throws {
        let renderer = try XCTUnwrap(BalloonRenderer())
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let snapshot = try frozenSnapshot("treble")
        let frame = frozenFrame(snapshot)
        let side = 900
        let savedIterations = DeflatedRenderSmoothing.additionalIterations
        let savedSamples = BalloonRenderer.antialiasSampleCount
        defer {
            DeflatedRenderSmoothing.additionalIterations = savedIterations
            BalloonRenderer.antialiasSampleCount = savedSamples
        }
        DeflatedRenderSmoothing.additionalIterations = 6
        func selectionDelta(samples: Int) throws -> Int {
            BalloonRenderer.antialiasSampleCount = samples
            let selected = try texture(device, side: side)
            XCTAssertTrue(renderer.render(texture: selected, balloons: [snapshot], windows: [], origin: frame.origin,
                                          sizeMeters: Vector2(x: frame.span, y: frame.span)))
            var plain = snapshot
            plain.isSelected = false
            let unselected = try texture(device, side: side)
            XCTAssertTrue(renderer.render(texture: unselected, balloons: [plain], windows: [], origin: frame.origin,
                                          sizeMeters: Vector2(x: frame.span, y: frame.span)))
            let a = pixels(selected, side: side), b = pixels(unselected, side: side)
            return stride(from: 0, to: a.count, by: 4).reduce(into: 0) { count, i in
                let delta = Swift.max(abs(Int(a[i]) - Int(b[i])), abs(Int(a[i + 1]) - Int(b[i + 1])), abs(Int(a[i + 2]) - Int(b[i + 2])))
                if delta >= 3 && delta <= 252 { count += 1 }
            }
        }
        let oneXPartial = try selectionDelta(samples: 1)
        let fourXPartial = try selectionDelta(samples: 4)
        XCTAssertGreaterThan(oneXPartial, 0, "1×对照必须画出可见选中带")
        XCTAssertGreaterThan(fourXPartial, oneXPartial,
                             "4×选中带边缘应有更多实际覆盖过渡像素，不能把1×mask nearest放大到主目标")
    }

    /// 覆盖图按球单独合成，因此两个重叠的选中球仍按输入顺序source-over。此处只验证两种本色
    /// 都保留可识别区域，防止同球去重意外把不同球的轮廓并成一层。
    func testOverlappingSelectedBalloonsRetainBothColors() throws {
        let renderer = try XCTUnwrap(BalloonRenderer())
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        var red = try frozenSnapshot("round")
        red.color = BalloonColor(key: "b17-red", red: 0.92, green: 0.12, blue: 0.12)
        var blue = red
        blue.id = 2
        blue.color = BalloonColor(key: "b17-blue", red: 0.12, green: 0.22, blue: 0.92)
        let offset = SIMD2<Float>(0.18, 0)
        blue.vertices = blue.vertices.map { $0 + offset }
        blue.centroid += offset
        let all = red.vertices + blue.vertices
        let xs = all.map { Double($0.x) }, ys = all.map { Double($0.y) }
        let span = Swift.max((xs.max()! - xs.min()!) * 1.2, (ys.max()! - ys.min()!) * 1.2)
        let origin = Vector2(x: (xs.max()! + xs.min()! - span) * 0.5, y: (ys.max()! + ys.min()! - span) * 0.5)
        let side = 900
        let target = try texture(device, side: side)
        XCTAssertTrue(renderer.render(texture: target, balloons: [red, blue], windows: [], origin: origin,
                                      sizeMeters: Vector2(x: span, y: span)))
        let rendered = pixels(target, side: side)
        var redPixels = 0, bluePixels = 0
        for i in stride(from: 0, to: rendered.count, by: 4) where rendered[i + 3] > 32 {
            if Int(rendered[i + 2]) > Int(rendered[i]) + 30 { redPixels += 1 }
            if Int(rendered[i]) > Int(rendered[i + 2]) + 30 { bluePixels += 1 }
        }
        XCTAssertGreaterThan(redPixels, 400, "重叠前方仍需留下可识别红色区域")
        XCTAssertGreaterThan(bluePixels, 400, "重叠后方仍需留下可识别蓝色区域")
    }

    /// 只在发布构建的B17留档运行：12只冻结选中球的实际GPU命令缓冲时间，用来记录覆盖图的单主题开销。
    func testSelectionMaskReleaseGPUProbe() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BALLOON_B17_GPU_PROBE"] == "1")
        let renderer = try XCTUnwrap(BalloonRenderer())
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let names = ["bunny", "rabbit-cookie", "heart", "round", "donut", "notes", "treble"]
        var balloons: [BalloonSnapshot] = []
        for i in 0..<12 {
            var balloon = try frozenSnapshot(names[i % names.count])
            balloon.id = i + 1
            let offset = SIMD2<Float>(Float(i % 4) * 0.78, Float(i / 4) * 0.62)
            balloon.vertices = balloon.vertices.map { $0 + offset }
            balloon.centroid += offset
            balloons.append(balloon)
        }
        let target = try texture(device, side: 1800)
        var samples: [Double] = []
        for frame in 0..<36 {
            XCTAssertTrue(renderer.render(texture: target, balloons: balloons, windows: [], origin: Vector2(x: -0.4, y: -0.4),
                                          sizeMeters: Vector2(x: 3.6, y: 2.5)))
            if frame >= 6 { samples.append(renderer.lastGPUSeconds * 1000) }
        }
        samples.sort()
        let median = samples[samples.count / 2]
        let p95 = samples[Int(Double(samples.count - 1) * 0.95)]
        let text = "# B17选中覆盖图GPU探针\n\n- 构建：`swift test -c release`。\n- 场景：1800×1800离屏，12只冻结选中球，4×MSAA；前6帧预热，记录30帧`MTLCommandBuffer`GPU时间。\n- 中位数：\(String(format: "%.3f", median))ms。95分位：\(String(format: "%.3f", p95))ms。\n"
        if let path = ProcessInfo.processInfo.environment["BALLOON_B17_GPU_OUTPUT"], !path.isEmpty {
            try text.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        }
        print(text)
    }

    /// `polylineBand`（连接线／橡皮筋，决策150）同样的尖角回归：默认roundJoin不应该甩出
    /// 明显超过中心线`halfWidth`范围的顶点。
    func testPolylineBandRoundJoinAlsoBoundsOffsetAtASharpCorner() {
        XCTAssertEqual(BalloonRenderer.cornerJoinStyle, .roundJoin)
        // 一条在中点处几乎折返的开口折线，halfWidth给0.05
        let pts = [Vector2(x: -2, y: 0), Vector2(x: 0, y: 0), Vector2(x: -1.9, y: 0.35)]
        let halfWidth = 0.05
        let band = BalloonRenderer.polylineBand(pts, halfWidth: halfWidth)
        var worst = 0.0
        for v in band {
            var best = Double.infinity
            let p = Vector2(x: Double(v.position.x), y: Double(v.position.y))
            for k in 0..<(pts.count - 1) {
                best = Swift.min(best, PolygonMath.closestPoint(on: pts[k], pts[k + 1], to: p).distance(to: p))
            }
            worst = Swift.max(worst, best)
        }
        XCTAssertLessThan(worst / halfWidth, 1.1, "polylineBand的roundJoin同样不该甩出明显超过半带宽的顶点，实测\(worst / halfWidth)")
    }
}
