import Foundation

/// 渲染阶段的轮廓细分（指引4.1决策65、72；资产审核通过的前提）：外环按Catmull-Rom插入点，
/// 掩盖96顶点的点距、扇区边界的微小折点与未充气形态颈根带末端的折角。
///
/// 拓扑做法：Catmull-Rom是插值样条，原顶点仍在曲线上，因此只需把每条边界边所属的那一个三角形按插入点数拆开
/// （1个插入点拆成2个三角形，3个插入点拆成4个），不产生重叠也不留缝；内部三角形完全不动。
/// 用「细分后的环另起一圈、与原环之间补裙边」的做法会在凹处自重叠，半透明填充会出现双重混合。
public struct BalloonRenderMesh: Sendable {
    /// 一个插入点的来源：Catmull-Rom的四个控制点（均为边界顶点编号）与参数t。
    public struct InsertedPoint: Equatable, Sendable {
        public var p0: Int
        public var p1: Int
        public var p2: Int
        public var p3: Int
        public var t: Float
    }

    /// 细分级别：0为不细分，1为每边插1点，2为每边插3点。
    public let level: Int
    /// 边界顶点数（与资产一致）。
    public let boundaryCount: Int
    /// 内部顶点数。
    public let interiorCount: Int
    /// 插入点（编号从`boundaryCount + interiorCount`起，与`BalloonMeshBuffers.vertices`拼接后即为完整顶点表）。
    public let inserted: [InsertedPoint]
    /// 拆分后的三角索引（逆时针）。
    public let indices: [UInt32]
    /// 各环在边界顶点里的起止（平滑要按环做）。
    public let loops: [LoopInfo]

    public var vertexCount: Int { boundaryCount + interiorCount + inserted.count }

    /// 由资产构建（每个资产一次）。`level`超出0到2时截断。
    public static func build(asset: BalloonMeshAsset, level: Int = 1) -> BalloonRenderMesh {
        let lv = Swift.max(0, Swift.min(2, level))
        let n = asset.vertexCount
        let interior = asset.interior.interiorPoints.count
        let base = BalloonMeshBuffers.indexBuffer(for: asset)
        if lv == 0 {
            return BalloonRenderMesh(level: 0, boundaryCount: n, interiorCount: interior, inserted: [], indices: base,
                                     loops: asset.loops.isEmpty ? [LoopInfo(kind: .outer, start: 0, count: n)] : asset.loops)
        }
        let perEdge = lv == 1 ? 1 : 3
        // 有向边到三角形的映射（边界边只会出现在一个三角形里，且方向与环一致）
        var triangleOfEdge: [Int64: Int] = [:]
        triangleOfEdge.reserveCapacity(base.count)
        for t in 0..<(base.count / 3) {
            let a = Int(base[3 * t]), b = Int(base[3 * t + 1]), c = Int(base[3 * t + 2])
            triangleOfEdge[key(a, b)] = t
            triangleOfEdge[key(b, c)] = t
            triangleOfEdge[key(c, a)] = t
        }
        let loops = asset.loops.isEmpty
            ? [LoopInfo(kind: .outer, start: 0, count: n)]
            : asset.loops
        var inserted: [InsertedPoint] = []
        inserted.reserveCapacity(n * perEdge)
        // 每条边界边的插入点编号
        var pointsOfEdge: [Int64: [Int]] = [:]
        for loop in loops where loop.count >= 3 {
            for k in 0..<loop.count {
                let i = loop.start + k
                let j = loop.start + (k + 1) % loop.count
                guard triangleOfEdge[key(i, j)] != nil else { continue }
                let p0 = loop.start + (k - 1 + loop.count) % loop.count
                let p3 = loop.start + (k + 2) % loop.count
                var ids: [Int] = []
                for s in 1...perEdge {
                    let t = Float(s) / Float(perEdge + 1)
                    ids.append(n + interior + inserted.count)
                    inserted.append(InsertedPoint(p0: p0, p1: i, p2: j, p3: p3, t: t))
                }
                pointsOfEdge[key(i, j)] = ids
            }
        }
        // 逐三角形重建：把它每条边上的插入点按序插进多边形，再从第一个顶点扇形三角化。
        // 一个三角形可能有两条甚至三条边界边（耳三角形），逐边替换会漏掉其中一条。
        var indices: [UInt32] = []
        indices.reserveCapacity(base.count + inserted.count * 3)
        for t in 0..<(base.count / 3) {
            let tri = [Int(base[3 * t]), Int(base[3 * t + 1]), Int(base[3 * t + 2])]
            var polygon: [Int] = []
            for e in 0..<3 {
                polygon.append(tri[e])
                if let ids = pointsOfEdge[key(tri[e], tri[(e + 1) % 3])] { polygon.append(contentsOf: ids) }
            }
            if polygon.count == 3 {
                indices.append(contentsOf: polygon.map { UInt32($0) })
                continue
            }
            for s in 1..<(polygon.count - 1) {
                indices.append(UInt32(polygon[0]))
                indices.append(UInt32(polygon[s]))
                indices.append(UInt32(polygon[s + 1]))
            }
        }
        return BalloonRenderMesh(level: lv, boundaryCount: n, interiorCount: interior, inserted: inserted,
                                 indices: indices, loops: loops)
    }

    @inline(__always)
    private static func key(_ a: Int, _ b: Int) -> Int64 { Int64(a) << 32 | Int64(UInt32(bitPattern: Int32(b))) }

    /// 轮廓预平滑（决策72）：Catmull-Rom是插值样条、会穿过折角顶点，单靠细分去不掉「颈根带末端的宽度折角」。
    /// 先对边界顶点做一遍轻微的拉普拉斯平滑（p ← p + w·(前 + 后 - 2p)/2），折角被削平、光滑处几乎不动
    /// （平滑量正比于该处的矢高，圆弧上只有零点几毫米）。只作用于渲染用的副本，物理位置不受影响。
    /// `skipping`里的边界顶点不参与平滑（决策154）：这道平滑本来只为削掉「颈根带末端的宽度折角」，
    /// 但它对气嘴那几个顶点同样有效——实测2遍0.35会把round的唇宽由9.96 mm压到3.06 mm（-69%），
    /// 打结后本就只剩1 mm高的小三角被磨没，观感就是「结口收敛成一个点」。颈根仍然要平滑，所以只跳气嘴。
    public func smoothBoundary(_ vertices: inout [BalloonMeshBuffers.Vertex], from base: Int = 0,
                               passes: Int, weight: Float, skipping: Set<Int> = []) {
        guard passes > 0, weight > 0, vertices.count >= base + boundaryCount else { return }
        var buffer = [SIMD2<Float>](repeating: .zero, count: boundaryCount)
        for _ in 0..<passes {
            for loop in loops where loop.count >= 3 {
                for k in 0..<loop.count {
                    let i = loop.start + k
                    if skipping.contains(i) { buffer[i] = vertices[base + i].position; continue }
                    let p = loop.start + (k - 1 + loop.count) % loop.count
                    let q = loop.start + (k + 1) % loop.count
                    let mid = (vertices[base + p].position + vertices[base + q].position) * 0.5
                    buffer[i] = vertices[base + i].position + (mid - vertices[base + i].position) * weight
                }
            }
            for loop in loops where loop.count >= 3 {
                for k in 0..<loop.count { vertices[base + loop.start + k].position = buffer[loop.start + k] }
            }
        }
    }

    /// 把插入点追加到每帧顶点表后面：位置按Catmull-Rom，其余属性（uv、λ、到边界距离、s_key）按t线性插值。
    /// 透明度在着色器里由λ算出（t = t0/λ²），因此这里插值λ即可（决策65要求「按弧长插值λ与透明度」）。
    public func appendInserted(to vertices: inout [BalloonMeshBuffers.Vertex], from base: Int = 0) {
        guard !inserted.isEmpty else { return }
        vertices.reserveCapacity(vertices.count + inserted.count)
        for ip in inserted {
            let a = vertices[base + ip.p0].position, b = vertices[base + ip.p1].position
            let c = vertices[base + ip.p2].position, d = vertices[base + ip.p3].position
            let t = ip.t
            let t2 = t * t, t3 = t2 * t
            let c0: SIMD2<Float> = b * 2
            let c1: SIMD2<Float> = c - a
            let c2: SIMD2<Float> = a * 2 - b * 5 + c * 4 - d
            let c3: SIMD2<Float> = b * 3 - a - c * 3 + d
            let pos: SIMD2<Float> = (c0 + c1 * t + c2 * t2 + c3 * t3) * 0.5
            let v1 = vertices[base + ip.p1], v2 = vertices[base + ip.p2]
            vertices.append(BalloonMeshBuffers.Vertex(
                position: pos,
                uv: v1.uv + (v2.uv - v1.uv) * t,
                lambda: v1.lambda + (v2.lambda - v1.lambda) * t,
                boundaryDistance: 0,
                regionShape: v1.regionShape + (v2.regionShape - v1.regionShape) * t,
                inPlaneNormal: v1.inPlaneNormal + (v2.inPlaneNormal - v1.inPlaneNormal) * t))
        }
    }
}
