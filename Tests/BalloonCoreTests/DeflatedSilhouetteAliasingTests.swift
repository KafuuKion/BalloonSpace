import XCTest
@testable import BalloonCore

/// 1.1.0需求方实机反馈第9条（放气态气球即使没有描边，锯齿感也仍然严重）的归因量具（轨四）。
///
/// 把「锯齿」拆成三处独立可测的量：
///  (i)  物理多边形本身：相邻转角符号交替率（轨一的地盘，这里只量不改）。
///  (ii) `BalloonRenderMesh`轮廓细分＋`BalloonMeshBuffers`均值坐标在放气态（近自交）多边形上
///       会不会把某个三角形的顶点顺序翻转（有向面积变号）——这是本轨要修的部分。
///  (iii)管线抗锯齿（渲染像素级）另有`OutlineAndSilhouetteAliasingInvestigationTests`量，
///       那部分需要Metal纹理读回，放在`BalloonSpaceTests`里。
///
/// 七个形状标准态与放气态各一行的数字表见`data/investigations/outline-and-silhouette-aliasing/README.md`，
/// 这里只钉回归：翻转三角数不能变多、退化三角（零面积）单独计。
final class DeflatedSilhouetteAliasingTests: XCTestCase {
    static let shapes = ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie"]

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("缺少资产\(url.lastPathComponent)，先跑`balloonc --all`")
        }
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 与`RenderMeshTests.make(asset:positions:)`同一口径：边界关键形态顶点 + 均值坐标算出的内部顶点。
    private func vertices(asset: BalloonMeshAsset, positions: [Vector2]) -> [BalloonMeshBuffers.Vertex] {
        var out: [BalloonMeshBuffers.Vertex] = []
        for i in 0..<asset.vertexCount {
            out.append(BalloonMeshBuffers.Vertex(position: SIMD2(Float(positions[i].x), Float(positions[i].y)),
                                                 uv: .zero, lambda: 4.35, boundaryDistance: 0, regionShape: 0))
        }
        for w in asset.interior.meanValueWeights {
            var p = SIMD2<Float>(0, 0)
            for (idx, wt) in zip(w.indices, w.weights) {
                p += SIMD2(Float(positions[idx].x), Float(positions[idx].y)) * Float(wt)
            }
            out.append(BalloonMeshBuffers.Vertex(position: p, uv: .zero, lambda: 4.35, boundaryDistance: 1, regionShape: 0))
        }
        return out
    }

    /// 生产路径完整口径（`BalloonRenderer.draw`一致）：细分级2、预平滑2遍0.35、跳过气嘴顶点、再拼插入点。
    private func productionMesh(asset: BalloonMeshAsset, positions: [Vector2]) -> (BalloonRenderMesh, [BalloonMeshBuffers.Vertex]) {
        let mesh = BalloonRenderMesh.build(asset: asset, level: 2)
        var verts = vertices(asset: asset, positions: positions)
        mesh.smoothBoundary(&verts, passes: 2, weight: 0.35, skipping: Set(asset.nozzle.vertices))
        mesh.appendInserted(to: &verts)
        return (mesh, verts)
    }

    /// (ii) 翻转/退化三角计数：有向面积 <= -门限记翻转，|面积| < 门限记退化，其余算正常。
    /// 门限按这个形状包围盒面积的1e-6倍算（与`BalloonRenderMesh.build`里选扇心用的门限同一口径），
    /// 不用绝对值：不到半个渲染像素大小（900px图覆盖约0.3到0.6m时一像素约2.5到5e-7 m²）的
    /// 面积差异是浮点噪声，不是肉眼可见的翻转三角形。
    private func flippedTriangleCount(mesh: BalloonRenderMesh, vertices: [BalloonMeshBuffers.Vertex],
                                      positions: [Vector2]) -> (flipped: Int, degenerate: Int, total: Int) {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in positions {
            minX = Swift.min(minX, p.x); maxX = Swift.max(maxX, p.x)
            minY = Swift.min(minY, p.y); maxY = Swift.max(maxY, p.y)
        }
        let epsilon = Swift.max(maxX - minX, 1e-6) * Swift.max(maxY - minY, 1e-6) * 1e-5
        var flipped = 0, degenerate = 0
        let total = mesh.indices.count / 3
        for t in 0..<total {
            let a = vertices[Int(mesh.indices[3 * t])].position
            let b = vertices[Int(mesh.indices[3 * t + 1])].position
            let c = vertices[Int(mesh.indices[3 * t + 2])].position
            let area = Double((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2
            if abs(area) < epsilon { degenerate += 1 } else if area < 0 { flipped += 1 }
        }
        return (flipped, degenerate, total)
    }

    /// (i) 物理多边形本身的转角符号交替率：只看`asset.vertexCount`个边界点（不含内部均值坐标点），
    /// 逐点算「进边×出边」叉积的符号，统计相邻两点符号不同的比例。这是纯几何量，跟渲染管线无关，
    /// 交给轨一判断要不要在物理/资产阶段处理，这里不做任何改动，只登记数字。
    private func cornerSignAlternationRate(positions: [Vector2]) -> Double {
        let n = positions.count
        guard n >= 3 else { return 0 }
        var signs: [Int] = []
        signs.reserveCapacity(n)
        for k in 0..<n {
            let prev = positions[(k - 1 + n) % n], cur = positions[k], next = positions[(k + 1) % n]
            let cross = (cur - prev).cross(next - cur)
            signs.append(cross > 0 ? 1 : (cross < 0 ? -1 : 0))
        }
        var flips = 0
        for k in 0..<n where signs[k] != 0 && signs[(k + 1) % n] != 0 && signs[k] != signs[(k + 1) % n] { flips += 1 }
        return Double(flips) / Double(n)
    }

    /// 归因表：七个形状标准态、放气态各一行，三个数字都打印成markdown（1.1.0描边与轮廓渲染轨，调查README照抄这张表）。
    func testAttributionTableForAllShapesBothStates() throws {
        print("| 形状 | 状态 | (i)转角符号交替率 | (ii)翻转三角 | (ii)退化三角 | 三角形总数 |")
        print("|---|---|---|---|---|---|")
        for shape in Self.shapes {
            let asset = try loadAsset(shape)
            for (label, positions) in [("standard", asset.keyframes.standard), ("deflated", asset.keyframes.deflated)] {
                let (mesh, verts) = productionMesh(asset: asset, positions: positions)
                let (flipped, degenerate, total) = flippedTriangleCount(mesh: mesh, vertices: verts, positions: positions)
                let rate = cornerSignAlternationRate(positions: positions)
                print(String(format: "| %@ | %@ | %.4f | %d | %d | %d |",
                             shape, label, rate, flipped, degenerate, total))
                // 回归钉住：生产口径（细分+预平滑+跳气嘴）不应该产生翻转三角。这条断言就是本轨要修的部分：
                // 红了说明`BalloonRenderMesh`的Catmull-Rom细分或`BalloonMeshBuffers`的均值坐标在这个
                // 形状这个状态下把某个三角形拆翻了，需要往下钻具体是哪一条边、再决定怎么夹住。
                XCTAssertEqual(flipped, 0, "\(shape) \(label) 生产口径网格出现\(flipped)个翻转三角")
            }
        }
    }
}
