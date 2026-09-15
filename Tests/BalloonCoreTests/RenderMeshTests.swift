import XCTest
@testable import BalloonCore

/// 渲染阶段的轮廓细分与预平滑（决策65、72；资产审核通过的前提）。
final class RenderMeshTests: XCTestCase {
    func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("缺少资产\(url.lastPathComponent)，先跑`balloonc --all`")
        }
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 拓扑：每条边界边把它所属的那一个三角形拆成(插入点数 + 1)个，总数与顶点数都对得上；索引不越界。
    func testSubdivisionTopology() throws {
        for shape in ["round", "heart", "donut"] {
            let asset = try loadAsset(shape)
            let base = BalloonMeshBuffers.indexBuffer(for: asset).count / 3
            let boundaryEdges = asset.loops.isEmpty ? asset.vertexCount : asset.loops.reduce(0) { $0 + $1.count }
            for (level, perEdge) in [(1, 1), (2, 3)] {
                let mesh = BalloonRenderMesh.build(asset: asset, level: level)
                // 气嘴结口处的两条边在三角化里是退化的（结顶点对重合），找不到所属三角形时跳过，不细分也不影响观感
                XCTAssertGreaterThanOrEqual(mesh.inserted.count, (boundaryEdges - 2) * perEdge, "\(shape) 级\(level) 插入点数")
                XCTAssertLessThanOrEqual(mesh.inserted.count, boundaryEdges * perEdge, "\(shape) 级\(level) 插入点数")
                // 每个插入点把一个三角形多拆出一个：三角形数 = 原三角形数 + 插入点数
                XCTAssertEqual(mesh.indices.count / 3, base + mesh.inserted.count, "\(shape) 级\(level) 三角形数")
                XCTAssertEqual(mesh.vertexCount, asset.vertexCount + asset.interior.interiorPoints.count + mesh.inserted.count)
                for i in mesh.indices { XCTAssertLessThan(Int(i), mesh.vertexCount, "\(shape) 索引越界") }
            }
        }
    }

    /// 面积：细分只在边界边与其外接曲线之间增减很小一块，总面积变化应在1%以内，且没有自重叠
    /// （用有向面积之和对比多边形面积：若三角形有重叠或翻转，两者会明显不等）。
    func testSubdivisionPreservesArea() throws {
        let asset = try loadAsset("round")
        let mesh = BalloonRenderMesh.build(asset: asset, level: 2)
        var vertices = standardVertices(asset: asset)
        let polygonArea = abs(PolygonMath.signedArea(of: asset.keyframes.standard, indices: Array(0..<asset.vertexCount)))
        mesh.appendInserted(to: &vertices)
        var sum = 0.0
        for t in 0..<(mesh.indices.count / 3) {
            let a = vertices[Int(mesh.indices[3 * t])].position
            let b = vertices[Int(mesh.indices[3 * t + 1])].position
            let c = vertices[Int(mesh.indices[3 * t + 2])].position
            sum += Double((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2
        }
        XCTAssertEqual(abs(sum) / polygonArea, 1.0, accuracy: 0.01, "细分后三角形面积之和偏离多边形面积")
    }

    /// 预平滑把折角削平：对一条带尖角的测试轮廓，平滑后该处的转角明显变小，而光滑处几乎不动。
    func testSmoothingReducesKinks() throws {
        let asset = try loadAsset("donut")
        let mesh = BalloonRenderMesh.build(asset: asset, level: 1)
        var vertices = deflatedVertices(asset: asset)
        let before = maxTurnAngle(vertices, mesh: mesh)
        mesh.smoothBoundary(&vertices, passes: 2, weight: 0.35)
        let after = maxTurnAngle(vertices, mesh: mesh)
        XCTAssertLessThan(after, before * 0.85, "预平滑后最大转角\(after)未明显小于\(before)")
        // 平滑不应把气球缩掉：外接半径变化在1%以内
        let r0 = radius(deflatedVertices(asset: asset), count: asset.vertexCount)
        let r1 = radius(vertices, count: asset.vertexCount)
        XCTAssertEqual(r1 / r0, 1.0, accuracy: 0.01, "预平滑把轮廓缩小了")
    }

    // MARK: - 辅助

    func standardVertices(asset: BalloonMeshAsset) -> [BalloonMeshBuffers.Vertex] {
        make(asset: asset, positions: asset.keyframes.standard)
    }

    func deflatedVertices(asset: BalloonMeshAsset) -> [BalloonMeshBuffers.Vertex] {
        make(asset: asset, positions: asset.keyframes.deflated)
    }

    private func make(asset: BalloonMeshAsset, positions: [Vector2]) -> [BalloonMeshBuffers.Vertex] {
        var out: [BalloonMeshBuffers.Vertex] = []
        for i in 0..<asset.vertexCount {
            out.append(BalloonMeshBuffers.Vertex(position: SIMD2(Float(positions[i].x), Float(positions[i].y)),
                                                 uv: SIMD2(0, 0), lambda: 4.35, boundaryDistance: 0, regionShape: 0))
        }
        for w in asset.interior.meanValueWeights {
            var p = SIMD2<Float>(0, 0)
            for (idx, wt) in zip(w.indices, w.weights) {
                p += SIMD2(Float(positions[idx].x), Float(positions[idx].y)) * Float(wt)
            }
            out.append(BalloonMeshBuffers.Vertex(position: p, uv: SIMD2(0, 0), lambda: 4.35, boundaryDistance: 1, regionShape: 0))
        }
        return out
    }

    private func maxTurnAngle(_ vertices: [BalloonMeshBuffers.Vertex], mesh: BalloonRenderMesh) -> Double {
        var worst = 0.0
        for loop in mesh.loops where loop.count >= 3 {
            for k in 0..<loop.count {
                let i = loop.start + k
                let p = loop.start + (k - 1 + loop.count) % loop.count
                let q = loop.start + (k + 1) % loop.count
                let a = vertices[i].position - vertices[p].position
                let b = vertices[q].position - vertices[i].position
                let la = Double((a.x * a.x + a.y * a.y).squareRoot()), lb = Double((b.x * b.x + b.y * b.y).squareRoot())
                if la < 1e-9 || lb < 1e-9 { continue }
                let cosTheta = Double(a.x * b.x + a.y * b.y) / (la * lb)
                worst = max(worst, acos(min(max(cosTheta, -1), 1)))
            }
        }
        return worst
    }

    private func radius(_ vertices: [BalloonMeshBuffers.Vertex], count: Int) -> Double {
        var c = SIMD2<Float>(0, 0)
        for i in 0..<count { c += vertices[i].position }
        c /= Float(count)
        var r = 0.0
        for i in 0..<count {
            let d = vertices[i].position - c
            r = max(r, Double((d.x * d.x + d.y * d.y).squareRoot()))
        }
        return r
    }
}
