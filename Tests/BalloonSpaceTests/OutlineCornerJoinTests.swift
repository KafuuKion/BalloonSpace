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
    private var savedStyle: BalloonRenderer.CornerJoinStyle = .roundJoin

    override func setUp() {
        super.setUp()
        savedStyle = BalloonRenderer.cornerJoinStyle
    }

    override func tearDown() {
        BalloonRenderer.cornerJoinStyle = savedStyle
        super.tearDown()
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

    /// 锐凹角的外侧偏移边已经相交，不存在需要圆角扇形填补的缺口。继续铺扇形会让半透明选中辉光
    /// 在凹角叠画成三角接缝，这正是treble孔内和notes内凹角的实际现象。
    func testOuterSelectionGlowDoesNotAddRoundFanAtAConcaveCorner() {
        let outer: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(4, 0), SIMD2(4, 4), SIMD2(3, 4),
                                      SIMD2(2, 1), SIMD2(1, 4), SIMD2(0, 4)]
        let b = BalloonSnapshot(
            id: 1, shape: .round, color: .ice, layer: .normal,
            vertices: outer, loopSizes: [outer.count], lambdaPerVertex: Array(repeating: 1, count: outer.count),
            regionShape: [0],
            nozzle: NozzleSnapshot(base: SIMD2(2, 0), axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: true, isGrabbed: false, isPinned: false,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
            dominantSpecies: .air, centroid: SIMD2(2, 2))
        let glow = BalloonRenderer.selectionBand(b, width: 0.2, side: -1, from: 0.05, fadeOutward: true)
        XCTAssertEqual(glow.count, outer.count * 6,
                       "凹角外侧没有缺口，不能额外铺圆角扇形三角并把半透明辉光叠成接缝")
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
