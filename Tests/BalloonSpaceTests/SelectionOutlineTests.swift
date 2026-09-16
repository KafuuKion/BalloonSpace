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

    /// 每条边六个顶点（两个三角形），两个环共八条边。
    func testBandCoversEveryEdgeOfEveryLoop() {
        let b = snapshot()
        XCTAssertEqual(BalloonRenderer.selectionBand(b, width: 0.1, side: 1).count, 8 * 6)
        XCTAssertEqual(BalloonRenderer.selectionBand(b, width: 0.1, side: -1).count, 8 * 6)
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

    /// 带宽比原来细：原来单层0.028R骑在轮廓线上、总宽0.056R，现在两层各0.018R、总宽0.036R。
    func testBandIsThinnerThanTheOldSingleStroke() {
        let b = snapshot()
        let r = Double(BalloonRenderer.equivalentRadius(b))
        let w = BalloonRenderer.selectionBandWidth(b, minimum: 0)
        XCTAssertEqual(w, r * 0.018, accuracy: 1e-9)
        XCTAssertLessThan(2 * w, 2 * r * 0.028, "总宽要比原来窄")
        // 下限逐层各自生效：小气球上不该两层一起塌到下限
        XCTAssertEqual(BalloonRenderer.selectionBandWidth(b, minimum: 1.0), 1.0, accuracy: 1e-9)
    }

    /// 不透明度直接就是着色器算出来的alpha：描边用全1材质，不再乘材质的边缘与中心倍率。
    func testAlphaIsUsedVerbatim() {
        XCTAssertEqual(BalloonRenderer.selectionInnerAlpha, 0.80, accuracy: 1e-9)
        XCTAssertEqual(BalloonRenderer.selectionOuterAlpha, 0.80, accuracy: 1e-9)
    }
}
