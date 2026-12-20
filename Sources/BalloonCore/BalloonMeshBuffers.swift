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

    /// The per-asset constants of `build`, computed once per asset instead of every frame:
    /// each vertex's region, Float UV and boundary distance, and the interior material
    /// weights in a flat layout, already converted to Float, with each interior vertex's
    /// strongest-weight region. `build` gives the same bits with or without a cached plan.
    public final class Plan: Sendable {
        /// The asset this plan was made from (shares its storage; `matches` is cheap for it).
        public let asset: BalloonMeshAsset
        let vertexCount: Int
        let interiorCount: Int
        let regionOfVertex: [Int]
        let uv: [SIMD2<Float>]
        let boundaryDistance: [Float]
        /// Interior row `k` uses terms `rowStart[k]..<rowStart[k + 1]`, in the asset's order.
        let rowStart: [Int]
        let termIndex: [Int32]
        let termWeight: [Float]
        /// The region of the first strictly largest weight (`build`'s `bestRegion`).
        let rowRegion: [Int]
        /// Interior rows by decreasing term count; `build` accumulates neighbouring rows of
        /// this order together (each row keeps its own summation order).
        let rowOrder: [Int]

        public init(asset: BalloonMeshAsset) {
            self.asset = asset
            let n = asset.vertexCount
            let rows = asset.interior.meanValueWeights
            vertexCount = n
            interiorCount = rows.count
            var regionOfVertex = [Int](repeating: 0, count: n)
            for (ri, ch) in asset.chambers.enumerated() { for v in ch.vertexIDs { regionOfVertex[v] = ri } }
            for (ti, th) in asset.throats.enumerated() { for v in th.vertexIDs { regionOfVertex[v] = asset.chambers.count + ti } }
            self.regionOfVertex = regionOfVertex
            uv = (0..<(n + rows.count)).map { SIMD2(Float(asset.interior.uv[$0].x), Float(asset.interior.uv[$0].y)) }
            boundaryDistance = (0..<(n + rows.count)).map { Float(asset.interior.boundaryDistance[$0]) }
            var rowStart = [0], termIndex: [Int32] = [], termWeight: [Float] = [], rowRegion: [Int] = []
            rowStart.reserveCapacity(rows.count + 1)
            rowRegion.reserveCapacity(rows.count)
            for w in rows {
                var bestW = -Double.infinity
                var bestRegion = 0
                for (idx, wt) in zip(w.indices, w.weights) {
                    precondition(idx >= 0 && idx < n, "material weight index outside the boundary")
                    termIndex.append(Int32(idx))
                    termWeight.append(Float(wt))
                    if wt > bestW { bestW = wt; bestRegion = regionOfVertex[idx] }
                }
                rowStart.append(termIndex.count)
                rowRegion.append(bestRegion)
            }
            self.rowStart = rowStart
            self.termIndex = termIndex
            self.termWeight = termWeight
            self.rowRegion = rowRegion
            rowOrder = (0..<rows.count).sorted {
                let a = rowStart[$0 + 1] - rowStart[$0], b = rowStart[$1 + 1] - rowStart[$1]
                return a != b ? a > b : $0 < $1
            }
        }

        /// True if this plan was made from `asset` (identical storage compares in O(fields)).
        public func matches(_ asset: BalloonMeshAsset) -> Bool { self.asset == asset }
    }

    /// 每帧顶点缓冲。`windows`用于legacy未解几何的接触顶点外投影；`indices`可传入缓存的索引缓冲。
    /// `plan` may carry this asset's cached `Plan` (it must match the asset); without it the plan is built here.
    public static func build(snapshot b: BalloonSnapshot, asset: BalloonMeshAsset, windows: [WindowObstacle],
                             indices: [UInt32]? = nil, buildInPlaneNormals: Bool = true,
                             plan cachedPlan: Plan? = nil) -> BalloonMeshBuffers {
        precondition(b.selectedHoleRenderPayload == nil, "selected payload requires paired conversion")
        let n = asset.vertexCount
        precondition(b.vertices.count == n, "snapshot vertex count must match the asset")
        var boundary = b.vertices
        // 窗口矩形外投影：把仍在窗口内的接触顶点沿接触法向推到边界之外
        if !asset.usesNC7OrdinaryExactBoundary && !b.windowContactGeometrySolved && b.normalLayerEntryRemaining <= 0 && !windows.isEmpty {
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
        let plan = cachedPlan ?? Plan(asset: asset)
        precondition(plan.vertexCount == n && plan.interiorCount == asset.interior.meanValueWeights.count,
                     "mesh plan must match the asset")
        let m = plan.interiorCount
        // The same boundary vertex is read by many interior material
        // weights. Clamp its stretch once and accumulate position and stretch
        // together, without changing the order or precision of the weights.
        var materialBoundary = [SIMD4<Float>](repeating: .zero, count: n)
        var verts = [Vertex](repeating: Vertex(position: .zero, uv: .zero, lambda: 0, boundaryDistance: 0, regionShape: 0),
                             count: n + m)
        let regionShape = b.regionShape
        for i in 0..<n {
            let ri = plan.regionOfVertex[i]
            let s = ri < regionShape.count ? regionShape[ri] : 0
            let p = boundary[i]
            let lambda = min(b.lambdaPerVertex[i], lambdaMax)
            materialBoundary[i] = SIMD4(p.x, p.y, lambda, 0)
            verts[i] = Vertex(position: p, uv: plan.uv[i], lambda: lambda, boundaryDistance: plan.boundaryDistance[i],
                              regionShape: s)
        }
        // Each interior vertex is `sum += materialBoundary[index] * weight` over its terms in
        // the asset's order, from zero. Four rows of similar length are summed side by side
        // (independent accumulators), so every vertex sees exactly the same operations.
        materialBoundary.withUnsafeBufferPointer { mb in
        plan.termIndex.withUnsafeBufferPointer { index in
        plan.termWeight.withUnsafeBufferPointer { weight in
        plan.rowStart.withUnsafeBufferPointer { rowStart in
        plan.rowOrder.withUnsafeBufferPointer { order in
        verts.withUnsafeMutableBufferPointer { out in
            func store(_ row: Int, _ sample: SIMD4<Float>) {
                let gi = n + row
                let region = plan.rowRegion[row]
                let s = region < regionShape.count ? regionShape[region] : 0
                out[gi] = Vertex(position: SIMD2(sample.x, sample.y), uv: plan.uv[gi],
                                 lambda: min(max(sample.z, 1), lambdaMax), boundaryDistance: plan.boundaryDistance[gi],
                                 regionShape: s)
            }
            func finish(_ row: Int, _ sample: SIMD4<Float>, from t: Int) {
                var sample = sample
                for j in (rowStart[row] + t)..<rowStart[row + 1] { sample += mb[Int(index[j])] * weight[j] }
                store(row, sample)
            }
            var g = 0
            while g + 4 <= m {
                let r0 = order[g], r1 = order[g + 1], r2 = order[g + 2], r3 = order[g + 3]
                let s0 = rowStart[r0], s1 = rowStart[r1], s2 = rowStart[r2], s3 = rowStart[r3]
                // Rows are ordered by decreasing length: r3 is the shortest of the four.
                let common = rowStart[r3 + 1] - s3
                var a0 = SIMD4<Float>.zero, a1 = SIMD4<Float>.zero, a2 = SIMD4<Float>.zero, a3 = SIMD4<Float>.zero
                for t in 0..<common {
                    a0 += mb[Int(index[s0 + t])] * weight[s0 + t]
                    a1 += mb[Int(index[s1 + t])] * weight[s1 + t]
                    a2 += mb[Int(index[s2 + t])] * weight[s2 + t]
                    a3 += mb[Int(index[s3 + t])] * weight[s3 + t]
                }
                finish(r0, a0, from: common); finish(r1, a1, from: common)
                finish(r2, a2, from: common); store(r3, a3)
                g += 4
            }
            while g < m { finish(order[g], .zero, from: 0); g += 1 }
        }}}}}}
        // 逐顶点面内法向（决策136）：对每个三角形按线性基函数求∇boundaryDistance，按面积加权累加到顶点，
        // 取负号归一化即「从内部指向最近的边界」。孔洞内圈会自然指向质心那一侧，donut才不会看着内陷。
        let tri = asset.interior.triangles
        if buildInPlaneNormals && !tri.isEmpty {
            var grad = [SIMD2<Float>](repeating: .zero, count: verts.count)
            // At a donut's neck centreline the gradients from the two sides nearly cancel.
            // Normalizing that tiny residual turns numerical noise into alternating full-strength
            // specular normals, visible as thin diagonal highlights along the mesh strips.
            let stabilizeDonutMedialAxis = asset.shape == "donut"
            var absoluteGradient = stabilizeDonutMedialAxis ? [Float](repeating: 0, count: verts.count) : []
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
                if stabilizeDonutMedialAxis {
                    let magnitude = (g.x * g.x + g.y * g.y).squareRoot() * w
                    absoluteGradient[i0] += magnitude; absoluteGradient[i1] += magnitude; absoluteGradient[i2] += magnitude
                }
            }
            for i in 0..<verts.count {
                let g = grad[i]
                let len = (g.x * g.x + g.y * g.y).squareRoot()
                if len > 1e-9 {
                    let coherence = stabilizeDonutMedialAxis ? len / max(absoluteGradient[i], 1e-9) : 1
                    let strength = min(max((coherence - 0.25) / 0.25, 0), 1)
                    verts[i].inPlaneNormal = SIMD2(-g.x / len * strength, -g.y / len * strength)
                } else {
                    verts[i].inPlaneNormal = SIMD2(0, 0)
                }
            }
        }
        return BalloonMeshBuffers(vertices: verts, indices: indices ?? indexBuffer(for: asset), balloonID: b.id, layer: b.layer)
    }
}
