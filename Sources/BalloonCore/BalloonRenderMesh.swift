import Foundation

/// 渲染阶段的轮廓细分（指引4.1决策65、72；资产审核通过的前提）：外环按Catmull-Rom插入点，
/// 掩盖96顶点的点距、扇区边界的微小折点与未充气形态颈根带末端的折角。
///
/// 拓扑做法：Catmull-Rom是插值样条，原顶点仍在曲线上，因此只需把每条边界边所属的那一个三角形按插入点数拆开
/// （1个插入点拆成2个三角形，3个插入点拆成4个），不产生重叠也不留缝；内部三角形完全不动。
/// 用「细分后的环另起一圈、与原环之间补裙边」的做法会在凹处自重叠，半透明填充会出现双重混合。
public struct BalloonRenderMesh: Sendable {
    /// 颈部链认证用round标准态外接框面积0.13263122460256524 m²的1e-5倍。
    /// 相同颈管移植到较高的形状时，其退化门不能因整个球身变高而放宽。
    private static let flipAreaCeiling = 1.3263122460256524e-6

    /// 一个插入点的来源：Catmull-Rom的四个控制点（均为边界顶点编号）与参数t。
    public struct InsertedPoint: Equatable, Sendable {
        public var p0: Int
        public var p1: Int
        public var p2: Int
        public var p3: Int
        public var t: Float
        /// 极少数「两条边同时被细分、三个顶点都挨着被细分边」的耳三角形，三种扇心怎么选都会
        /// 留下一个贴着原始直边的薄片（1.1.0描边与轮廓渲染轨，需求方1.1.0反馈第9条排查）。这类点退化成**直线插值**
        /// （`p1`与`p2`的线性插值，不再跟随Catmull-Rom曲线）：直线插值后该点严格落在原边`p1-p2`
        /// 上，扇形三角形的符号只取决于原始三角形本身（构建期已知合法、逆时针），不可能再翻转。
        /// 只有个别点会被标记（七个形状实测最多3个／每形状），曲线细分的视觉效果几乎不受影响。
        public var useLinearFallback: Bool = false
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
    /// 构建期按有效阈值仍被记为退化的子三角形数；供资产回归门定位异常日志。
    let residualFlipCount: Int

    public var vertexCount: Int { boundaryCount + interiorCount + inserted.count }

    /// 由资产构建（每个资产一次）。`level`超出0到2时截断。
    public static func build(asset: BalloonMeshAsset, level: Int = 1) -> BalloonRenderMesh {
        let lv = asset.usesNC7OrdinaryExactBoundary ? 0 : Swift.max(0, Swift.min(2, level))
        let n = asset.vertexCount
        let interior = asset.interior.interiorPoints.count
        let base = BalloonMeshBuffers.indexBuffer(for: asset)
        if lv == 0 {
            return BalloonRenderMesh(level: 0, boundaryCount: n, interiorCount: interior, inserted: [], indices: base,
                                     loops: asset.loops.isEmpty ? [LoopInfo(kind: .outer, start: 0, count: n)] : asset.loops,
                                     residualFlipCount: 0)
        }
        let perEdge = lv == 1 ? 1 : 3
        // 「翻转」的判定门限先按这个资产的包围盒面积相对定，再以已认证的round绝对门封顶。
        // 颈部链在各形状的前48行逐点相同；只因球身较高而放大门限会把rabbit-cookie颈管的薄片误报为翻转。
        // 资产坐标单位固定为m。实测发现极少数三角形（两条边同时被细分、
        // 扇心无论选哪个顶点都落在某条被细分边自己身上，例如round、notes、rabbit-cookie各一到
        // 几个）三种扇心加线性回退之后，面积仍在1e-8到1e-6 m²量级徘徊——这已经小于1到2个渲染
        // 像素（900px图覆盖约0.3到0.6m时，一像素约2.5到5e-7 m²），是浮点噪声级别的「退化」
        // 而不是肉眼可见的「翻转」，不需要也不可能靠换扇心消灭（数字见调查README）。
        var bboxMinX = Double.infinity, bboxMinY = Double.infinity, bboxMaxX = -Double.infinity, bboxMaxY = -Double.infinity
        for p in asset.keyframes.standard {
            bboxMinX = Swift.min(bboxMinX, p.x); bboxMaxX = Swift.max(bboxMaxX, p.x)
            bboxMinY = Swift.min(bboxMinY, p.y); bboxMaxY = Swift.max(bboxMaxY, p.y)
        }
        let bboxArea = Swift.max(bboxMaxX - bboxMinX, 1e-6) * Swift.max(bboxMaxY - bboxMinY, 1e-6)
        let flipEpsilon = Swift.min(bboxArea * 1e-5, Self.flipAreaCeiling)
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
        // 每条边界边的插入点编号，以及它在**参考形态**（`asset.keyframes.standard`）下的实际位置——
        // 后面选扇心要用真实几何验证，不能只靠拓扑猜。
        var pointsOfEdge: [Int64: [Int]] = [:]
        var insertedRefPosition: [Int: Vector2] = [:]
        func referencePosition(_ idx: Int) -> Vector2 {
            idx < n ? asset.keyframes.standard[idx] : asset.interior.interiorPoints[idx - n]
        }
        func catmullRomPoint(_ p0: Vector2, _ p1: Vector2, _ p2: Vector2, _ p3: Vector2, _ t: Double) -> Vector2 {
            let t2 = t * t, t3 = t2 * t
            let c0 = p1 * 2, c1 = p2 - p0
            let c2 = p0 * 2 - p1 * 5 + p2 * 4 - p3
            let c3 = p1 * 3 - p0 - p2 * 3 + p3
            return (c0 + c1 * t + c2 * t2 + c3 * t3) * 0.5
        }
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
                    let id = n + interior + inserted.count
                    ids.append(id)
                    inserted.append(InsertedPoint(p0: p0, p1: i, p2: j, p3: p3, t: t))
                    insertedRefPosition[id] = catmullRomPoint(referencePosition(p0), referencePosition(i),
                                                              referencePosition(j), referencePosition(p3), Double(t))
                }
                pointsOfEdge[key(i, j)] = ids
            }
        }
        // 逐三角形重建：把它每条边上的插入点按序插进多边形，再扇形三角化。
        // 一个三角形可能有两条甚至三条边界边（耳三角形），逐边替换会漏掉其中一条。
        //
        // 扇心选取（1.1.0描边与轮廓渲染轨，需求方1.1.0反馈第9条排查发现）：原来一律从`tri[0]`扇出去，
        // 但`tri[0]`完全可能就是**被细分边**自己的端点——这时从端点到曲线上邻近插入点的那几个
        // 扇形三角形本来就贴着同一条边，面积趋近于零，Catmull-Rom细分的插入点稍微朝反方向鼓
        // 一点（哪怕只是浮点误差量级的曲率），有向面积就会变号，成为一个肉眼可见的翻转薄片。
        // 实测：round标准态（完全没有自交、没有形变）level2下level0本来0翻转，单是把索引换成
        // subdivision就冒出28个翻转三角形，全部集中在这一类扇心落在被细分边端点上的三角形；
        // 受影响面从round的3.3%到treble的20.3%不等（细节见
        // `data/investigations/outline-and-silhouette-aliasing/README.md`）。
        // 修法：三条边各试一遍当扇心起点，用上面按**参考形态**算出的真实位置数出每种选法会翻转
        // 几个子三角形，挑翻转数最少的那种（同样最少时优先选「扇心不在唯一被细分边上」这个更直觉
        // 的默认，即`(subdividedEdge + 2) % 3`）——这是构建期一次性的选择，不影响运行时性能，
        // 但比单纯的拓扑启发式更可靠：两条边同时被细分（每个顶点都至少挨着一条被细分边、
        // 没有绝对安全的扇心）这类更少见的耳三角形也能挑到局部最优。
        var indices: [UInt32] = []
        indices.reserveCapacity(base.count + inserted.count * 3)
        var residualFlips = 0
        for t in 0..<(base.count / 3) {
            let tri = [Int(base[3 * t]), Int(base[3 * t + 1]), Int(base[3 * t + 2])]
            var subdividedEdge = -1
            var subdividedCount = 0
            for e in 0..<3 where pointsOfEdge[key(tri[e], tri[(e + 1) % 3])] != nil {
                subdividedEdge = e
                subdividedCount += 1
            }
            guard subdividedCount > 0 else {
                indices.append(contentsOf: tri.map { UInt32($0) })
                continue
            }
            func polygon(startingAt startEdge: Int) -> [Int] {
                var poly: [Int] = []
                for offset in 0..<3 {
                    let e = (startEdge + offset) % 3
                    poly.append(tri[e])
                    if let ids = pointsOfEdge[key(tri[e], tri[(e + 1) % 3])] { poly.append(contentsOf: ids) }
                }
                return poly
            }
            func position(_ idx: Int) -> Vector2 { idx < n + interior ? referencePosition(idx) : insertedRefPosition[idx]! }
            func countBadTriangles(_ poly: [Int]) -> Int {
                guard poly.count > 3 else { return 0 }
                var bad = 0
                for s in 1..<(poly.count - 1) {
                    let a = position(poly[0]), b = position(poly[s]), c = position(poly[s + 1])
                    if (b - a).cross(c - a) <= flipEpsilon { bad += 1 }
                }
                return bad
            }
            let preferredStart = subdividedCount == 1 ? (subdividedEdge + 2) % 3 : 0
            var bestStart = preferredStart
            var bestBad = countBadTriangles(polygon(startingAt: preferredStart))
            if bestBad > 0 {
                for candidate in [0, 1, 2] where candidate != preferredStart {
                    let bad = countBadTriangles(polygon(startingAt: candidate))
                    if bad < bestBad { bestBad = bad; bestStart = candidate }
                    if bestBad == 0 { break }
                }
            }
            let poly = polygon(startingAt: bestStart)
            // 三种扇心都留有薄片：把该处涉及的插入点退化成直线插值（`InsertedPoint.useLinearFallback`）。
            // 落在原边`p1-p2`上的点不可能让「构建期已验证合法」的原始三角形反号，等于是把这一小段
            // 曲线细分让位给「不翻转」这个更基本的要求——只有极少数点会被标记，见类型顶注。
            if bestBad > 0 {
                for s in 1..<(poly.count - 1) {
                    let a = position(poly[0]), b = position(poly[s]), c = position(poly[s + 1])
                    guard (b - a).cross(c - a) <= flipEpsilon else { continue }
                    for idx in [poly[s], poly[s + 1]] where idx >= n + interior {
                        let arrIdx = idx - n - interior
                        guard !inserted[arrIdx].useLinearFallback else { continue }
                        inserted[arrIdx].useLinearFallback = true
                        let ip = inserted[arrIdx]
                        insertedRefPosition[idx] = referencePosition(ip.p1)
                            + (referencePosition(ip.p2) - referencePosition(ip.p1)) * Double(ip.t)
                    }
                }
                bestBad = countBadTriangles(poly)
            }
            residualFlips += bestBad
            if poly.count == 3 {
                indices.append(contentsOf: poly.map { UInt32($0) })
                continue
            }
            for s in 1..<(poly.count - 1) {
                indices.append(UInt32(poly[0]))
                indices.append(UInt32(poly[s]))
                indices.append(UInt32(poly[s + 1]))
            }
        }
        // 三条起点和线性回退后仍低于退化门的三角形极少见（新颈部链rabbit-cookie为3个结口薄片）。
        // 记录残留数，便于分辨新资产的阈值误报和真正的负面积翻转。
        if residualFlips > 0 {
            NSLog("BalloonRenderMesh: %d个三角形三种扇心都无法避免翻转（形状顶点数%d，细分级%d）", residualFlips, n, lv)
        }
        return BalloonRenderMesh(level: lv, boundaryCount: n, interiorCount: interior, inserted: inserted,
                                 indices: indices, loops: loops, residualFlipCount: residualFlips)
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
            let t = ip.t
            let v1 = vertices[base + ip.p1], v2 = vertices[base + ip.p2]
            let pos: SIMD2<Float>
            if ip.useLinearFallback {
                pos = v1.position + (v2.position - v1.position) * t
            } else {
                let a = vertices[base + ip.p0].position, b = v1.position
                let c = v2.position, d = vertices[base + ip.p3].position
                let t2 = t * t, t3 = t2 * t
                let c0: SIMD2<Float> = b * 2
                let c1: SIMD2<Float> = c - a
                let c2: SIMD2<Float> = a * 2 - b * 5 + c * 4 - d
                let c3: SIMD2<Float> = b * 3 - a - c * 3 + d
                pos = (c0 + c1 * t + c2 * t2 + c3 * t3) * 0.5
            }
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
