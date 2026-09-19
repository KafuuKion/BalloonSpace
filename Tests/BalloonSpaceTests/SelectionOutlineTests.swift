import XCTest
import AppKit
import simd
import BalloonCore
@testable import BalloonSpace

/// 多选描边改两层（决策148）：内层白色沿轮廓向球内、外层取气球本色向球外。
/// 方向不靠判绕向：资产约定外环逆时针、孔环顺时针，而`(-dy, dx)`对两者一律是材料侧法向。
final class SelectionOutlineTests: XCTestCase {
    /// 逆时针单位正方形外环加一个顺时针方孔。
    private func snapshot() -> BalloonSnapshot {
        let outer: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)]
        let hole: [SIMD2<Float>] = [SIMD2(0.4, 0.4), SIMD2(0.4, 0.6), SIMD2(0.6, 0.6), SIMD2(0.6, 0.4)]
        let v = outer + hole
        return BalloonSnapshot(
            id: 1, shape: .round, color: .ice, layer: .normal,
            vertices: v, loopSizes: [4, 4], lambdaPerVertex: Array(repeating: 1, count: v.count),
            regionShape: [0],
            nozzle: NozzleSnapshot(base: SIMD2(0.5, 0), axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: true, isGrabbed: false, isPinned: false,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
            dominantSpecies: .air, centroid: SIMD2(0.5, 0.5))
    }

    /// 内层白带沿全部实际轮廓走；外侧实带和辉光只允许在外环外侧，不能填进孔。
    func testInnerBandCoversEveryLoopButOuterBandLeavesTheHoleEmpty() {
        let b = snapshot()
        XCTAssertEqual(BalloonRenderer.selectionBand(b, width: 0.1, side: 1).count, 8 * 6)
        XCTAssertEqual(BalloonRenderer.selectionBand(b, width: 0.1, side: -1).count, 4 * 6)
    }

    /// 内层铺向球内、外层铺向球外，两层共用轮廓线这条边。
    /// 正方形拐角处miter把偏移拉长到√2倍，于是角点正好落在(0.1, 0.1)与(-0.1, -0.1)。
    func testInnerGoesInwardAndOuterGoesOutward() {
        let b = snapshot()
        let w = 0.1
        // 每条边发出的六个顶点是[a0, a1, b0, b0, a1, b1]，下标1就是起点的偏移点
        func offsetPoints(_ side: Double) -> [SIMD2<Float>] {
            let band = BalloonRenderer.selectionBand(b, width: w, side: side)
            return stride(from: 0, to: band.count, by: 6).map { band[$0 + 1].position }
        }
        let inner = offsetPoints(1), outer = offsetPoints(-1)
        XCTAssertEqual(inner.count, 8)
        // 外环前四条边：起点(0,0)、(1,0)、(1,1)、(0,1)
        func near(_ p: SIMD2<Float>, _ x: Float, _ y: Float, _ label: String) {
            XCTAssertEqual(p.x, x, accuracy: 1e-5, label)
            XCTAssertEqual(p.y, y, accuracy: 1e-5, label)
        }
        near(inner[0], 0.1, 0.1, "外环(0,0)的内层角点应当向球内缩")
        near(inner[1], 0.9, 0.1, "外环(1,0)")
        near(inner[2], 0.9, 0.9, "外环(1,1)")
        near(inner[3], 0.1, 0.9, "外环(0,1)")
        near(outer[0], -0.1, -0.1, "外环(0,0)的外层角点应当向球外扩")
        near(outer[2], 1.1, 1.1, "外环(1,1)")
        // 孔环是顺时针，材料侧在孔的**外面**：内层角点应当离开孔心(0.5,0.5)
        for k in 4..<8 {
            let d = simd_distance(inner[k], SIMD2<Float>(0.5, 0.5))
            let d0 = simd_distance(b.vertices[k], SIMD2<Float>(0.5, 0.5))
            XCTAssertGreaterThan(d, d0, "孔环的内层（材料侧）应当远离孔心")
        }
    }

    /// 带宽：原来单层0.028R骑在轮廓线上、总宽0.056R。决策148改成两层各0.018R、总宽0.036R，
    /// 决策160按需求方2026-09-17实机验收把**内层白带**单独加宽到0.032R，总宽0.050R，仍比原来窄。
    func testInnerBandIsWiderThanOuterButTotalStaysUnderTheOldStroke() {
        let b = snapshot()
        let r = Double(BalloonRenderer.equivalentRadius(b))
        let inner = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionInnerBandFraction, minimum: 0)
        let outer = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionOuterBandFraction, minimum: 0)
        XCTAssertEqual(inner, r * 0.032, accuracy: 1e-9)
        XCTAssertEqual(outer, r * 0.018, accuracy: 1e-9)
        XCTAssertGreaterThan(inner, outer, "白色描边要比外层本色带宽（需求方2026-09-17）")
        XCTAssertLessThan(inner + outer, 2 * r * 0.028, "总宽仍要比决策148之前的单层0.028R骑线窄")
        // 旧签名仍取外层实带，下限逐层各自生效：小气球上不该几层一起塌到下限
        XCTAssertEqual(BalloonRenderer.selectionBandWidth(b, minimum: 0), outer, accuracy: 1e-9)
        XCTAssertEqual(BalloonRenderer.selectionBandWidth(b, minimum: 1.0), 1.0, accuracy: 1e-9)
    }

    /// 外发光（决策160）：整条都在外层实带**之外**，所以实带的不透明度仍精确等于`selectionOuterAlpha`；
    /// 靠轮廓那侧`uv.x`为0、外侧为1，着色器里既有的`mix(color, colorB, uv.x)`于是变成一条淡出。
    func testGlowSitsOutsideTheSolidBandAndFadesOutward() {
        let b = snapshot()
        let solid = 0.1, glow = 0.3
        let band = BalloonRenderer.selectionBand(b, width: glow, side: -1, from: solid, fadeOutward: true)
        XCTAssertEqual(band.count, 4 * 6, "外发光只在外环外侧，不得填孔")
        // 每条边六个顶点[a0, a1, b0, b0, a1, b1]：下标0是靠轮廓那侧、下标1是外侧
        for k in stride(from: 0, to: band.count, by: 6) {
            XCTAssertEqual(band[k].uv.x, 0, accuracy: 1e-6, "靠轮廓那侧取0")
            XCTAssertEqual(band[k + 1].uv.x, 1, accuracy: 1e-6, "外侧取1")
        }
        // 外环第一条边起点(0,0)，miter把偏移拉长到√2倍：内缘落在(-0.1,-0.1)、外缘落在(-0.4,-0.4)
        XCTAssertEqual(band[0].position.x, -0.1, accuracy: 1e-5)
        XCTAssertEqual(band[0].position.y, -0.1, accuracy: 1e-5)
        XCTAssertEqual(band[1].position.x, -0.4, accuracy: 1e-5)
        XCTAssertEqual(band[1].position.y, -0.4, accuracy: 1e-5)
        // 不加`fadeOutward`时uv恒为0，`mix`恒等，旧行为逐位不变
        let plain = BalloonRenderer.selectionBand(b, width: 0.1, side: -1)
        for v in plain { XCTAssertEqual(v.uv.x, 0, accuracy: 1e-9) }
    }

    /// 不透明度直接就是着色器算出来的alpha：描边用全1材质，不再乘材质的边缘与中心倍率。
    func testAlphaIsUsedVerbatim() {
        XCTAssertEqual(BalloonRenderer.selectionInnerAlpha, 0.80, accuracy: 1e-9)
        XCTAssertEqual(BalloonRenderer.selectionOuterAlpha, 0.80, accuracy: 1e-9)
        XCTAssertEqual(BalloonRenderer.selectionGlowAlpha, 0.65, accuracy: 1e-9)
    }
}
