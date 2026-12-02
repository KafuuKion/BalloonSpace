import Foundation

/// 渲染几何层（开发指引10.2）：由`BalloonSnapshot`与其`balloonmesh`资产生成每帧顶点缓冲与固定索引缓冲。
/// 内部顶点由均值坐标从当前边界顶点生成；逐顶点λ做喉道插值（快照已含）与λ_max截断；尚未由物理求解窗口接触几何的快照，按接触法向做
/// legacy窗口矩形外投影（开发指引3.2第12条）。模块开发agent的Metal着色器只消费这里的缓冲。
public struct BalloonMeshBuffers: Equatable, Sendable {
    /// 每顶点数据（边界顶点在前，内部顶点在后，与资产`interior.triangles`的编号一致）。
    public struct Vertex: Equatable, Sendable {
        /// 世界坐标，米。
        public var position: SIMD2<Float>
        public var uv: SIMD2<Float>
        /// 拉伸比（已截断到λ_max）。
        public var lambda: Float
        /// 到边界的归一化距离（边界0）。
        public var boundaryDistance: Float
        /// 所属区域的s_key（内部顶点取权重最大的边界顶点所属区域）。
        public var regionShape: Float
        /// 面内法向：从内部指向最近的边界（= -∇boundaryDistance，已归一化）。渲染的伪法线用它（决策136）。
        /// 逐顶点给、由光栅插值，片元里用`dfdx`现算会逐三角形常量化，表面出现明显的三角面片感。
        public var inPlaneNormal: SIMD2<Float>

        public init(position: SIMD2<Float>, uv: SIMD2<Float>, lambda: Float, boundaryDistance: Float,
                    regionShape: Float, inPlaneNormal: SIMD2<Float> = SIMD2(0, 0)) {
            self.position = position
            self.uv = uv
            self.lambda = lambda
            self.boundaryDistance = boundaryDistance
            self.regionShape = regionShape
            self.inPlaneNormal = inPlaneNormal
        }
    }

    public var vertices: [Vertex]
    /// 固定三角索引（每3个一组，逆时针）。
    public var indices: [UInt32]
    public var balloonID: BalloonID
    public var layer: BalloonLayer

    /// 固定索引缓冲，一个资产只需建一次。
    public static func indexBuffer(for asset: BalloonMeshAsset) -> [UInt32] {
        var out: [UInt32] = []
        out.reserveCapacity(asset.interior.triangles.count * 3)
        for t in asset.interior.triangles { for k in t { out.append(UInt32(k)) } }
        return out
    }

    /// 每帧顶点缓冲。`windows`用于legacy未解几何的接触顶点外投影；`indices`可传入缓存的索引缓冲。
    public static func build(snapshot b: BalloonSnapshot, asset: BalloonMeshAsset, windows: [WindowObstacle],
                             indices: [UInt32]? = nil, buildInPlaneNormals: Bool = true) -> BalloonMeshBuffers {
        precondition(!b.requiresIndependentChartConsumer, "independent chart requires its explicitly admitted consumer")
        precondition(b.selectedHoleRenderPayload == nil, "selected payload requires paired conversion")
        let n = asset.vertexCount
        precondition(b.vertices.count == n, "snapshot vertex count must match the asset")
        var boundary = b.vertices
        // 窗口矩形外投影：把仍在窗口内的接触顶点沿接触法向推到边界之外
        if !asset.usesNC7OrdinaryExactBoundary && !b.windowContactGeometrySolved && !windows.isEmpty {
            var windowByID: [Int: WindowObstacle] = [:]
            for w in windows { windowByID[w.id] = w }
            for c in b.contactNormals {
                guard let wid = c.windowID, let w = windowByID[wid], c.vertex < n else { continue }
                let p = Vector2(x: Double(boundary[c.vertex].x), y: Double(boundary[c.vertex].y))
                let (d, _) = w.sdf.evaluate(p)
                if d < 0 {
                    let nrm = Vector2(x: Double(c.normal.x), y: Double(c.normal.y))
                    let q = p + nrm * (-d + 1e-4)
                    boundary[c.vertex] = SIMD2(Float(q.x), Float(q.y))
                }
            }
        }
        let lambdaMax = Float(asset.lambdaMax)
        var regionOfVertex = [Int](repeating: 0, count: n)
        for (ri, ch) in asset.chambers.enumerated() { for v in ch.vertexIDs { regionOfVertex[v] = ri } }
        for (ti, th) in asset.throats.enumerated() { for v in th.vertexIDs { regionOfVertex[v] = asset.chambers.count + ti } }
        // The same boundary vertex is read by many interior material
        // weights. Clamp its stretch once and accumulate position and stretch
        // together, without changing the order or precision of the weights.
        var materialBoundary: [SIMD4<Float>] = []
        materialBoundary.reserveCapacity(n)
        var verts: [Vertex] = []
        verts.reserveCapacity(n + asset.interior.interiorPoints.count)
        for i in 0..<n {
            let ri = regionOfVertex[i]
            let s = ri < b.regionShape.count ? b.regionShape[ri] : 0
            let p = boundary[i]
            let lambda = min(b.lambdaPerVertex[i], lambdaMax)
            materialBoundary.append(SIMD4(p.x, p.y, lambda, 0))
            verts.append(Vertex(position: p, uv: SIMD2(Float(asset.interior.uv[i].x), Float(asset.interior.uv[i].y)),
                                lambda: lambda, boundaryDistance: Float(asset.interior.boundaryDistance[i]),
                                regionShape: s))
        }
        for (k, w) in asset.interior.meanValueWeights.enumerated() {
            var sample = SIMD4<Float>.zero
            var bestW = -Double.infinity
            var bestRegion = 0
            for (idx, wt) in zip(w.indices, w.weights) {
                sample += materialBoundary[idx] * Float(wt)
                if wt > bestW { bestW = wt; bestRegion = regionOfVertex[idx] }
            }
            let gi = n + k
            let s = bestRegion < b.regionShape.count ? b.regionShape[bestRegion] : 0
            verts.append(Vertex(position: SIMD2(sample.x, sample.y), uv: SIMD2(Float(asset.interior.uv[gi].x), Float(asset.interior.uv[gi].y)),
                                lambda: min(max(sample.z, 1), lambdaMax), boundaryDistance: Float(asset.interior.boundaryDistance[gi]),
                                regionShape: s))
        }
        // 逐顶点面内法向（决策136）：对每个三角形按线性基函数求∇boundaryDistance，按面积加权累加到顶点，
        // 取负号归一化即「从内部指向最近的边界」。孔洞内圈会自然指向质心那一侧，donut才不会看着内陷。
        let tri = asset.interior.triangles
        if buildInPlaneNormals && !tri.isEmpty {
            var grad = [SIMD2<Float>](repeating: .zero, count: verts.count)
            for t in tri {
                guard t.count >= 3 else { continue }
                let i0 = t[0], i1 = t[1], i2 = t[2]
                guard i0 < verts.count, i1 < verts.count, i2 < verts.count else { continue }
                let p0 = verts[i0].position, p1 = verts[i1].position, p2 = verts[i2].position
                let f0 = verts[i0].boundaryDistance, f1 = verts[i1].boundaryDistance, f2 = verts[i2].boundaryDistance
                let e1 = p1 - p0, e2 = p2 - p0
                let det = e1.x * e2.y - e1.y * e2.x
                if abs(det) < 1e-12 { continue }
                let d1 = f1 - f0, d2 = f2 - f0
                // ∇f = ((d1·e2⊥ - d2·e1⊥) / det)，按三角形面积（|det|/2）加权
                let g = SIMD2<Float>((d1 * e2.y - d2 * e1.y) / det, (d2 * e1.x - d1 * e2.x) / det)
                let w = abs(det) * 0.5
                grad[i0] += g * w; grad[i1] += g * w; grad[i2] += g * w
            }
            for i in 0..<verts.count {
                let g = grad[i]
                let len = (g.x * g.x + g.y * g.y).squareRoot()
                verts[i].inPlaneNormal = len > 1e-9 ? SIMD2(-g.x / len, -g.y / len) : SIMD2(0, 0)
            }
        }
        return BalloonMeshBuffers(vertices: verts, indices: indices ?? indexBuffer(for: asset), balloonID: b.id, layer: b.layer)
    }
}
