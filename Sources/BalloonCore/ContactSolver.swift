import Foundation

/// 膜边引用（气球在数组中的下标 + 边起点顶点编号）。
public struct EdgeRef: Equatable, Hashable, Sendable {
    public var balloon: Int
    public var edge: Int
}

/// 均匀网格空间散列（每帧重建，格长约膜边长度）。
public struct SpatialHash {
    public let cellSize: Double
    private var cells: [Int64: [EdgeRef]] = [:]

    public init(cellSize: Double) {
        self.cellSize = cellSize
    }

    @inline(__always)
    private func key(_ ix: Int, _ iy: Int) -> Int64 {
        (Int64(ix) << 32) ^ (Int64(iy) & 0xFFFF_FFFF)
    }

    @inline(__always)
    private func cellIndex(_ v: Double) -> Int {
        Int((v / cellSize).rounded(.down))
    }

    public mutating func insert(_ ref: EdgeRef, minX: Double, minY: Double, maxX: Double, maxY: Double) {
        // 保护：非有限或跨越超过64×64格（>1.3 m）的边视为已发散，跳过而不是遍历海量格子
        guard minX.isFinite, minY.isFinite, maxX.isFinite, maxY.isFinite else { return }
        let x0 = cellIndex(minX), x1 = cellIndex(maxX)
        let y0 = cellIndex(minY), y1 = cellIndex(maxY)
        if x1 - x0 > 64 || y1 - y0 > 64 { return }
        for ix in x0...x1 {
            for iy in y0...y1 {
                cells[key(ix, iy), default: []].append(ref)
            }
        }
    }

    /// 查询点周围（半径`radius`覆盖的格）内的边。
    public func query(_ p: Vector2, radius: Double, into out: inout [EdgeRef]) {
        guard p.x.isFinite, p.y.isFinite, radius.isFinite, radius < 64 * cellSize else { return }
        let x0 = cellIndex(p.x - radius), x1 = cellIndex(p.x + radius)
        let y0 = cellIndex(p.y - radius), y1 = cellIndex(p.y + radius)
        for ix in x0...x1 {
            for iy in y0...y1 {
                if let list = cells[key(ix, iy)] { out.append(contentsOf: list) }
            }
        }
    }

    public var cellCount: Int { cells.count }
}

/// 顶点对胶囊接触候选（帧内生成，子步内复用）：一个顶点对另一只（或同一只）气球的所有近邻边分为一组，
/// 子步内取最近的边（多边形符号距离的最近特征）决定内外与法向，避免细长特征（气嘴、喉道）两侧的半平面互相误判。
public struct ContactCandidate: Equatable, Sendable {
    public var vertexBalloon: Int
    public var vertex: Int
    public var edgeBalloon: Int
    /// 候选边（起点顶点编号），按最近者投影。
    public var edges: [Int]
}

/// 气球间与自碰撞求解（算法设计5.6）：按层级分组建网格，顶点对胶囊（半径3 mm世界尺度），排除同气球±3邻边与共享气嘴邻域，
/// 法向修正加库仑摩擦，质量加权（两球正碰时动量守恒）。
/// 候选生成用稠密计数网格（CSR）、时间戳去重与排序分组，不用字典与集合：60只以上密排时哈希开销曾占每帧95%。
public struct ContactSolver {
    /// 胶囊半径，m。
    public var capsuleRadius: Double = 0.003
    /// 候选生成的额外余量，m（覆盖一帧内的相对位移）。
    public var margin: Double = 0.015
    /// 网格格长，m。
    public var cellSize: Double = 0.02
    /// 是否做自碰撞。
    public var selfCollision: Bool = true
    /// 自碰撞的**诊断用**全局覆盖：nil时按实例的`selfCollision`。
    /// 世界每帧只覆写一批接触参数、不覆写`selfCollision`（它的持有者`PhysicsWorld.contactSolver`是私有的），
    /// 所以离屏诊断工具没有别的入口去做「自碰撞开／关」的A/B。产品路径永远是nil，逐位不变。
    public static var diagnosticSelfCollision: Bool? = nil
    /// 本次求解实际是否做自碰撞。
    var selfCollisionEffective: Bool { ContactSolver.diagnosticSelfCollision ?? selfCollision }
    /// 候选余量与单子步最大修正的**诊断用**全局覆盖（同上，世界不覆写这两项，外部无入口）。
    /// 用来回答「候选带宽够不够覆盖一帧内的接触位移」这个A/B。产品路径永远是nil，逐位不变。
    public static var diagnosticMargin: Double? = nil
    public static var diagnosticMaxCorrection: Double? = nil
    /// **诊断计数**（默认不累计，`diagnosticCounters`为true时才动）：
    /// 自碰撞候选数、解缠实际命中数、被最小环距挡掉的自碰撞候选数。
    /// 用来回答「解缠到底有没有在干活」——`notes`卡死时它一次都不触发，这条就是靠它量出来的。
    public static var diagnosticCounters = false
    public static var diagnosticSelfCandidates = 0
    public static var diagnosticUntangleHits = 0
    public static var diagnosticRingBlocked = 0
    public static var diagnosticSelfPenetrating = 0
    /// **球间诊断计数**（同一个`diagnosticCounters`开关）：球间候选数、球间接触实际施加的修正总量（m，
    /// 三个顶点的位移模之和）、球间最大穿透深度（m）。
    /// 用来回答「顶点陷得比候选带宽还深之后，候选还在不在、修正还剩多少」——耳朵吸入那条轨的核心判据。
    public static var diagnosticPairCandidates = 0
    public static var diagnosticPairCorrection = 0.0
    public static var diagnosticPairMaxPenetration = 0.0
    /// 「默认态 bunny 的耳朵把放气态的球吸进去缠住、不恢复」的修法开关（需求方 2026-09-18 缺陷 7）。
    ///
    /// **根因**：一只球陷进对方的**细长附肢**（兔耳）以后，耳朵会卷成一个闭环把它围住。
    /// 这时逐顶点接触仍在工作——实测每帧 444 个候选、785 mm 修正——可是每个顶点各自按
    /// 「自己最近那堵墙的外法向」推，而围成一圈的墙法向指向四面八方，**合力接近零**
    /// （方向一致度 |Σn·d|/Σd 实测 0.018 到 0.174，正常浅接触是 0.86 到 1.00）：
    /// 球被两侧的墙对着拔河，600 帧一位不动。`PhysicsWorld` 的深重叠兜底也救不了，
    /// 因为它的判据是「质心距 < 0.85 ×（等面积圆半径之和）」，而耳朵伸出质心远超等效半径
    /// （卡住时质心距 183 mm、门限只有 138 mm，从来判不成深重叠对）。
    ///
    /// 取值：
    /// - `"a"`（**采用**，默认）：认定缠绕的那一对，陷进去的顶点**统一往同一侧推**（见 `collectIntrusions`），
    ///   不再各推各的最近墙。门槛之外的一切接触逐位不变。
    /// - `"off"`：改前行为，只为 A/B 保留。
    /// - `"b"`：连续碰撞回推（见 `entryBacktrack`），实测只把门限挪了一档（96 例里 8 例仍被吸住）。
    /// - `"c"`／`"ac"`：缠绕对再走一次整体分离（在 `PhysicsWorld` 里），实测 96 例里 2 例仍被吸住，
    ///   且**两次把气球推进「不可恢复状态」触发复位**，所以没采用。
    ///   乙与丙的这几个数是在门槛 8／0.5 下量的（见 `earWrapMinVertices`），没有按定案门槛重跑。
    public static var earFixMode = "a"
    var marginEffective: Double { ContactSolver.diagnosticMargin ?? margin }
    var maxCorrectionEffective: Double { ContactSolver.diagnosticMaxCorrection ?? maxCorrection }
    /// 自碰撞专用的胶囊半径，m（决策122）。<=0表示沿用`capsuleRadius`。
    /// 球皮折到自己身上时两层膜之间还隔着空气，缓冲本该比球与球之间厚；而球间半径是按标定定的，不能一起动
    /// （实测把公共半径加到16 mm，20只密排的动能由8.0e-3升到1.9e-2、面积比由0.999掉到0.985）。
    public var selfCapsuleRadius: Double = 0
    /// 自碰撞半径按环距过渡的起止（决策122）：环距到`near`为止用球间口径，到`far`达到`selfCapsuleRadius`。
    public var selfRadiusNearRing: Double = 12
    public var selfRadiusFarRing: Double = 26
    /// 自碰撞是否做解缠（决策122）。参考试验保持false，产品路径开启。
    public var selfCollisionUntangle: Bool = false
    /// 接触的法向阻尼（决策141）：把正在分离的相对法向速度吃掉这个比例。0为关闭，参考试验保持0。
    public var contactNormalDamping: Double = 0
    /// 解缠每子步只走这个比例：一次推到位会让顶点途中穿过别的边、制造新交叉（实测bunny总自交0→7）。
    public var untangleRelaxation: Double = 0.25
    /// 解缠的最小环距（决策122）：低于它的交叉当作正常折叠，不解缠。
    public var untangleMinRing: Int = 12
    /// 解缠修正的**刚体动量补偿**（2026-09-17）。关掉即回到2026-09-17之前的行为，只为A/B保留。
    /// 解缠是单边推（只推`c.vertex`、不给目标边反作用），既不守恒线动量也不守恒角动量。
    /// 平时看不出来，因为交叉会被解开、修正随之停止；可是**解不开的交叉会让它永远推下去**：
    /// notes出生时被窗口压出「左杆穿过右头」这种「线穿过环」的拓扑，局部法向修正原理上解不开它，
    /// 解缠于是每帧命中约16次、连续15秒不停，两处命中点又分居质心两侧——单边推就成了一台棘轮，
    /// 持续往气球里灌角动量（需求方多次报的「notes交错之后气球开始自行旋转滚动」）。
    /// 这里不改推法本身，只在帧末把解缠注入的**净动量与净角动量**用一个刚体位移场抵掉：
    /// 刚体场不改变任何两点间的相对位置，所以解缠的收敛行为、腔形态、自交、穿透都不受影响，
    /// 被抵掉的只有整体平动与自转。决策170 留过同一类错误的档（约束注入角动量，且只扣净力不扣净力矩）。
    public static var untangleRigidCompensation = true
    /// 推测式接触（决策110）：按这一子步的接近速度预判接触，避免高速时直接穿过3 mm的胶囊带。
    /// 速度余量上限，m：一帧内相对位移超过它的接触可能漏检（穿越），但避免高速或发散状态把每条边插进上千个格子。
    public var maxSpeedMargin: Double = 0.05
    /// 单个接触单子步的最大法向修正，m：深度重叠分多个子步推开，而不是一次搬几厘米。
    public var maxCorrection: Double = 0.01
    /// 网格最大格数；场景外接矩形太大时自动放大格长。
    public var maxCells: Int = 262_144

    // 复用的临时缓冲
    private var cellCounts: [Int32] = []
    private var cellStart: [Int32] = []
    private var cellEdges: [Int32] = []
    private var stamps: [Int32] = []
    private var stamp: Int32 = 0
    private var hits: [(balloon: Int, edge: Int)] = []

    public init() {}

    /// 生成候选。`layers[i]`为第i只气球的层级；`excluded(i, j)`为true时两球不碰（不同层级已自动排除）；
    /// `excludedVertices[i]`为第i只气球不参与碰撞的顶点集合（共享气嘴邻域，Q11）。
    public mutating func buildCandidates(balloons: [SoftBalloon], layers: [BalloonLayer],
                                         excluded: (Int, Int) -> Bool = { _, _ in false },
                                         excludedVertices: [Set<Int>]? = nil,
                                         skipLayers: Set<BalloonLayer> = [],
                                         frameDt: Double) -> [ContactCandidate] {
        var out: [ContactCandidate] = []
        // 全局边编号
        var offsets = [Int](repeating: 0, count: balloons.count + 1)
        for (i, b) in balloons.enumerated() { offsets[i + 1] = offsets[i] + b.vertexCount }
        let totalEdges = offsets[balloons.count]
        if stamps.count < totalEdges { stamps = [Int32](repeating: 0, count: totalEdges) }
        var speedMargin = [Double](repeating: 0, count: balloons.count)
        var skipped = [Bool](repeating: false, count: balloons.count)
        for (bi, b) in balloons.enumerated() {
            let vMax = b.maxSpeed()
            if !vMax.isFinite || vMax > 100 {
                skipped[bi] = true
                continue
            }
            speedMargin[bi] = min(vMax * frameDt, maxSpeedMargin)
        }
        for layer in BalloonLayer.allCases where !skipLayers.contains(layer) {
            let members = balloons.indices.filter { layers[$0] == layer && !skipped[$0] }
            if members.isEmpty { continue }
            if members.count == 1 && !selfCollisionEffective { continue }
            // 1. 场景外接矩形与格长
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for bi in members {
                let bb = balloons[bi].boundingBox
                if !bb.x.isFinite || !bb.y.isFinite || !bb.width.isFinite || !bb.height.isFinite { continue }
                minX = min(minX, bb.minX); maxX = max(maxX, bb.maxX)
                minY = min(minY, bb.minY); maxY = max(maxY, bb.maxY)
            }
            if !minX.isFinite { continue }
            let pad = Swift.max(capsuleRadius, selfCapsuleRadius) + marginEffective + maxSpeedMargin
            minX -= pad; minY -= pad; maxX += pad; maxY += pad
            var cell = cellSize
            var nx = max(Int((maxX - minX) / cell) + 1, 1)
            var ny = max(Int((maxY - minY) / cell) + 1, 1)
            while nx * ny > maxCells {
                cell *= 2
                nx = max(Int((maxX - minX) / cell) + 1, 1)
                ny = max(Int((maxY - minY) / cell) + 1, 1)
            }
            let invCell = 1.0 / cell
            @inline(__always) func cx(_ x: Double) -> Int { min(max(Int((x - minX) * invCell), 0), nx - 1) }
            @inline(__always) func cy(_ y: Double) -> Int { min(max(Int((y - minY) * invCell), 0), ny - 1) }
            // 2. 计数 → 前缀和 → 填充（CSR）
            let cellCount = nx * ny
            if cellCounts.count < cellCount + 1 {
                cellCounts = [Int32](repeating: 0, count: cellCount + 1)
                cellStart = [Int32](repeating: 0, count: cellCount + 1)
            } else {
                for i in 0...cellCount { cellCounts[i] = 0 }
            }
            var insertions = 0
            for bi in members {
                let b = balloons[bi]
                let r = capsuleRadius + marginEffective + speedMargin[bi]
                let n = b.vertexCount
                let pos = b.positions
                let nxt = b.nextVertex
                for e in 0..<n {
                    let p = pos[e], q = pos[nxt[e]]
                    let x0 = cx(min(p.x, q.x) - r), x1 = cx(max(p.x, q.x) + r)
                    let y0 = cy(min(p.y, q.y) - r), y1 = cy(max(p.y, q.y) + r)
                    for ix in x0...x1 { for iy in y0...y1 { cellCounts[iy * nx + ix] += 1; insertions += 1 } }
                }
            }
            cellStart[0] = 0
            for i in 0..<cellCount { cellStart[i + 1] = cellStart[i] + cellCounts[i] }
            if cellEdges.count < insertions { cellEdges = [Int32](repeating: 0, count: insertions) }
            for i in 0..<cellCount { cellCounts[i] = cellStart[i] }  // 复用为写指针
            for bi in members {
                let b = balloons[bi]
                let r = capsuleRadius + marginEffective + speedMargin[bi]
                let n = b.vertexCount
                let base = offsets[bi]
                let pos = b.positions
                let nxt = b.nextVertex
                for e in 0..<n {
                    let p = pos[e], q = pos[nxt[e]]
                    let x0 = cx(min(p.x, q.x) - r), x1 = cx(max(p.x, q.x) + r)
                    let y0 = cy(min(p.y, q.y) - r), y1 = cy(max(p.y, q.y) + r)
                    let g = Int32(base + e)
                    for ix in x0...x1 {
                        for iy in y0...y1 {
                            let c = iy * nx + ix
                            cellEdges[Int(cellCounts[c])] = g
                            cellCounts[c] += 1
                        }
                    }
                }
            }
            // 3. 逐顶点查询（各气球位置数组先取到局部，避免每个元素访问都做类属性的动态独占检查）
            let positionsOf = balloons.map { $0.positions }
            let counts = balloons.map { $0.vertexCount }
            for bi in members {
                let n = counts[bi]
                let qr = capsuleRadius + speedMargin[bi]
                let myPos = positionsOf[bi]
                for v in 0..<n {
                    if let ex = excludedVertices, ex[bi].contains(v) { continue }
                    let p = myPos[v]
                    stamp &+= 1
                    if stamp == Int32.max { stamp = 1; for i in 0..<totalEdges { stamps[i] = 0 } }
                    hits.removeAll(keepingCapacity: true)
                    let x0 = cx(p.x - qr), x1 = cx(p.x + qr)
                    let y0 = cy(p.y - qr), y1 = cy(p.y + qr)
                    for ix in x0...x1 {
                        for iy in y0...y1 {
                            let c = iy * nx + ix
                            let s = Int(cellStart[c]), e = Int(cellStart[c + 1])
                            if s == e { continue }
                            for k in s..<e {
                                let g = Int(cellEdges[k])
                                if stamps[g] == stamp { continue }
                                stamps[g] = stamp
                                // 全局边号 → 气球与边
                                var ob = bi
                                if g < offsets[bi] || g >= offsets[bi + 1] {
                                    // 二分找所属气球
                                    var lo = 0, hi = balloons.count - 1
                                    while lo < hi {
                                        let mid = (lo + hi + 1) / 2
                                        if offsets[mid] <= g { lo = mid } else { hi = mid - 1 }
                                    }
                                    ob = lo
                                }
                                let edge = g - offsets[ob]
                                let otherCount = counts[ob]
                                let other = balloons[ob]
                                if ob == bi {
                                    if !selfCollisionEffective { continue }
                                    let dist = other.ringDistance(v, edge)
                                    if dist <= 3 { continue }
                                } else {
                                    if excluded(bi, ob) { continue }
                                    if let ex = excludedVertices {
                                        if ex[ob].contains(edge) || ex[ob].contains(other.nextVertex[edge]) { continue }
                                    }
                                }
                                _ = otherCount
                                let otherPos = positionsOf[ob]
                                let a = otherPos[edge], cpt = otherPos[other.nextVertex[edge]]
                                let q = PolygonMath.closestPoint(on: a, cpt, to: p)
                                let d = q.distance(to: p)
                                let rBand = (ob == bi ? Swift.max(capsuleRadius, selfCapsuleRadius) : capsuleRadius)
                                if d <= rBand + marginEffective + speedMargin[bi] + speedMargin[ob] {
                                    hits.append((ob, edge))
                                }
                            }
                        }
                    }
                    if hits.isEmpty { continue }
                    hits.sort { $0.balloon != $1.balloon ? $0.balloon < $1.balloon : $0.edge < $1.edge }
                    var runStart = 0
                    for k in 1...hits.count {
                        if k == hits.count || hits[k].balloon != hits[runStart].balloon {
                            out.append(ContactCandidate(vertexBalloon: bi, vertex: v, edgeBalloon: hits[runStart].balloon,
                                                        edges: hits[runStart..<k].map { $0.edge }))
                            runStart = k
                        }
                    }
                }
            }
        }
        return out
    }

    private var accum: [Vector2] = []
    private var accumShift: [Vector2] = []
    /// 上一子步 / 本子步的球间穿透深度（决策172）：对比给出「新增穿透」，只有新增的才当搬运。
    /// 按`accumOffsets`索引，与`accum`同一套编号。
    private var lastPairPenetration: [Double] = []
    private var pairPenetrationNow: [Double] = []
    private var accumOffsets: [Int] = []
    /// 本子步解缠注入的净动量与净角动量（角动量对**原点**取矩，施加前再换算到质心），逐球。
    private var untangleNetP: [Vector2] = []
    private var untangleNetL: [Double] = []
    private var untangleNetHit: [Bool] = []

    // MARK: - 耳朵吸入（需求方 2026-09-18 缺陷 7）

    /// 一只球陷进另一只球里的统计（有序对：`vertexBalloon` 陷进 `edgeBalloon`）。
    /// 每子步由 `collectIntrusions` 重算，只在 `earFixMode != "off"` 时才算。
    struct PairIntrusion {
        var vertexBalloon: Int
        var edgeBalloon: Int
        /// 判在对方**内侧**（`side < 0`）的顶点数。
        var count: Int
        /// 这些顶点的穿透深度之和，m。
        var sumDepth: Double
        /// 穿透深度加权的「最近边外法向」之和：模长除以 `sumDepth` 就是**方向一致度**。
        var sumNormal: Vector2
        /// 被认定为「缠绕」（各顶点往不同侧推、合力抵消）时的统一推开方向。
        var escape: Vector2
        var wrapped: Bool
    }

    /// 认定「缠绕」的两条门槛：陷进去的顶点数，与方向一致度的上限。
    /// 一致度 = |Σ n_i·depth_i| / Σ depth_i：1 是所有顶点都往同一侧推（正常的浅接触），
    /// 0 是互相完全抵消（耳朵把球围成一圈，每帧几百毫米修正、合力却是零）。
    /// 实测：缠住时一致度 0.005 到 0.26、陷入顶点 79 到 93；
    /// 正常两球相撞（放气球撞 bunny 身体、默认态相撞）一致度 0.86 到 1.00、陷入顶点 0 到 6。
    ///
    /// **两条门槛是扫出来的**，两组场景一起看（耳朵 96 例扫描 ／ 60 只密排 900 帧
    /// `press_main --densepack 60 --assets`）：
    ///
    /// | 顶点数／一致度 | 耳朵吸住 | 密排末态最大边 λ | 「不可恢复状态」复位 |
    /// |---|---|---|---|
    /// | 改前 | 9/96 | 4.676 | 0 |
    /// | 8 / 0.50 | 1/96 | **7.526** | 0 |
    /// | **8 / 0.35（采用）** | **1/96** | **4.674** | 0 |
    /// | 16 / 0.35 | 2/96 | 4.676 | 1 |
    /// | 24 / 0.25 | 6/96 | 4.680 | 1 |
    /// | 32 / 0.20 | 10/96 | 4.675 | 0 |
    ///
    /// 一致度放到 0.5 时，密排里会有一只球的一条边**长期停在 λ=7.53**（材料上限 λ_max 5.806，
    /// 正是决策191 治的那类「永久过拉」）——统一方向推得太频繁，把膜拉住了；收到 0.35 就回到改前。
    /// 再往紧收（顶点数 16 以上）耳朵这边直接退步，32/0.20 时比改前还差。
    public static var earWrapMinVertices = 8
    public static var earWrapMaxAgreement = 0.35

    /// 本子步认定为缠绕的有序对（`PhysicsWorld` 的深重叠兜底要读它，候选丙）。
    public private(set) var wrappedPairs: [(a: Int, b: Int)] = []
    private var intrusions: [PairIntrusion] = []

    /// 预扫一遍球间候选，统计「谁陷进了谁、陷得多深、各顶点想往哪推」。
    /// 这一遍只在候选修法开启时跑；关闭时 `project` 的算术与改前逐位相同。
    private mutating func collectIntrusions(_ candidates: [ContactCandidate], balloons: [SoftBalloon]) {
        intrusions.removeAll(keepingCapacity: true)
        wrappedPairs.removeAll(keepingCapacity: true)
        let rPair = capsuleRadius
        for c in candidates where c.vertexBalloon != c.edgeBalloon {
            let a = balloons[c.vertexBalloon]
            let b = balloons[c.edgeBalloon]
            let p = a.positions[c.vertex]
            guard let f = ContactSolver.nearestFeature(point: p, on: b, edges: c.edges) else { continue }
            if f.side >= 0 { continue }
            let depth = f.distance + rPair
            var k = -1
            for (i, s) in intrusions.enumerated()
            where s.vertexBalloon == c.vertexBalloon && s.edgeBalloon == c.edgeBalloon { k = i; break }
            if k < 0 {
                intrusions.append(PairIntrusion(vertexBalloon: c.vertexBalloon, edgeBalloon: c.edgeBalloon,
                                                count: 0, sumDepth: 0, sumNormal: .zero, escape: .zero, wrapped: false))
                k = intrusions.count - 1
            }
            intrusions[k].count += 1
            intrusions[k].sumDepth += depth
            intrusions[k].sumNormal += f.normal * depth
        }
        for i in intrusions.indices {
            let s = intrusions[i]
            guard s.count >= ContactSolver.earWrapMinVertices, s.sumDepth > 1e-12 else { continue }
            let agreement = s.sumNormal.length / s.sumDepth
            guard agreement < ContactSolver.earWrapMaxAgreement else { continue }
            // 统一推开方向取「对方质心指向自己质心」：耳朵卷成一圈围住球时，逐顶点的最近边法向
            // 指向四面八方、合力为零，只有这一条方向对整只球是一致的，也是离开对方本体最短的一路。
            let a = balloons[s.vertexBalloon], b = balloons[s.edgeBalloon]
            let u = (a.centroid - b.centroid).normalized(or: s.sumNormal.normalized(or: Vector2(x: 0, y: 1)))
            intrusions[i].escape = u
            intrusions[i].wrapped = true
            wrappedPairs.append((s.vertexBalloon, s.edgeBalloon))
        }
    }

    /// 已认定缠绕的有序对的统一推开方向；不是缠绕对时返回 nil。
    private func wrappedEscape(_ vertexBalloon: Int, _ edgeBalloon: Int) -> Vector2? {
        for s in intrusions where s.wrapped && s.vertexBalloon == vertexBalloon && s.edgeBalloon == edgeBalloon {
            return s.escape
        }
        return nil
    }

    /// 顶点对一组候选边的最近特征（与 `project` 里第 1、2 步同一套算法，供预扫复用）。
    static func nearestFeature(point p: Vector2, on b: SoftBalloon, edges: [Int])
        -> (edge: Int, t: Double, distance: Double, normal: Vector2, side: Double)? {
        var bestEdge = -1
        var bestT = 0.0
        var bestQ = Vector2.zero
        var bestDist = Double.infinity
        for e in edges {
            let pa = b.positions[e], pb = b.positions[b.nextVertex[e]]
            let ab = pb - pa
            let l2 = ab.lengthSquared
            if l2 < 1e-24 { continue }
            var t = (p - pa).dot(ab) / l2
            t = Swift.min(Swift.max(t, 0.0), 1.0)
            let q = pa + ab * t
            let d = q.distance(to: p)
            if d < bestDist { bestDist = d; bestEdge = e; bestT = t; bestQ = q }
        }
        if bestEdge < 0 { return nil }
        let e0 = bestEdge, e1 = b.nextVertex[bestEdge]
        let pa = b.positions[e0], pb = b.positions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let outward = Vector2(x: ab.y / len, y: -ab.x / len)
        var featureNormal = outward
        if bestT <= 0 || bestT >= 1 {
            let k = bestT <= 0 ? e0 : e1
            let prev = b.positions[b.prevVertex[k]], next = b.positions[b.nextVertex[k]]
            let e = next - prev
            featureNormal = Vector2(x: e.y, y: -e.x).normalized(or: outward)
        }
        let side = (p - bestQ).dot(featureNormal)
        return (bestEdge, bestT, bestDist, featureNormal, side)
    }

    /// 候选乙（连续碰撞回推）：顶点从上一子步位置走到当前位置的那一段，如果真的穿过了候选里的某条边，
    /// 就回推到**进入点**外侧，而不是按「当前最近边的外法向」推——后者在薄特征（耳朵）里会把顶点
    /// 推到对面那堵墙上去，方向恰好是继续往里钻。返回的是要加到该顶点上的位移。
    static func entryBacktrack(balloonA a: SoftBalloon, vertex v: Int, balloonB b: SoftBalloon,
                               edges: [Int], radius: Double) -> Vector2? {
        let p = a.positions[v]
        let q = a.previousPositions[v]
        if q.distance(to: p) < 1e-9 { return nil }
        var best: (point: Vector2, normal: Vector2, t: Double)?
        for e in edges {
            let pa = b.positions[e], pb = b.positions[b.nextVertex[e]]
            guard PolygonMath.segmentsIntersect(q, p, pa, pb) else { continue }
            let ab = pb - pa
            let len = ab.length
            if len < 1e-12 { continue }
            let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
            // 交点参数：沿 q→p 的比例，取**最早**穿过的那条边
            let denom = (p - q).dot(nrm)
            if Swift.abs(denom) < 1e-15 { continue }
            let t = (pa - q).dot(nrm) / denom
            if t < 0 || t > 1 { continue }
            if best == nil || t < best!.t {
                best = (q + (p - q) * t, (p - q).dot(nrm) > 0 ? nrm * -1.0 : nrm, t)
            }
        }
        guard let hit = best else { return nil }
        return hit.point + hit.normal * radius - p
    }

    /// 投影全部候选一轮（Jacobi累加）：每组取最近的边作为接触特征，法向与摩擦修正先累加到每个顶点，
    /// 再按`maxCorrection`限幅一次施加。多个邻球同时压同一顶点或同一条边时，逐个顺序施加会把该顶点在一个子步内搬走几厘米并撕开膜面。
    /// 速度处理：顶点沿修正方向的接近速度所对应的位移进入速度回算，其余当作搬运（非弹性接触，不注入速度）。
    /// 逐球记录「来自别的气球」的接触法向（决策133）。退避判据要用它区分「被窗口夹」与「被别的气球夹」。
    public private(set) var balloonContactNormals: [[Vector2]] = []

    public mutating func project(_ candidates: [ContactCandidate], balloons: [SoftBalloon], friction: Double, dt: Double) {
        if balloonContactNormals.count != balloons.count {
            balloonContactNormals = Array(repeating: [], count: balloons.count)
        } else {
            for i in balloonContactNormals.indices { balloonContactNormals[i].removeAll(keepingCapacity: true) }
        }
        let rPair = capsuleRadius
        let rSelf = selfCapsuleRadius > 0 ? selfCapsuleRadius : capsuleRadius
        if accumOffsets.count != balloons.count + 1 {
            accumOffsets = [Int](repeating: 0, count: balloons.count + 1)
        }
        for (i, b) in balloons.enumerated() { accumOffsets[i + 1] = accumOffsets[i] + b.vertexCount }
        let total = accumOffsets[balloons.count]
        if accum.count < total {
            accum = [Vector2](repeating: .zero, count: total)
            accumShift = [Vector2](repeating: .zero, count: total)
            lastPairPenetration = [Double](repeating: 0, count: total)
            pairPenetrationNow = [Double](repeating: 0, count: total)
        }
        if untangleNetP.count < balloons.count {
            untangleNetP = [Vector2](repeating: .zero, count: balloons.count)
            untangleNetL = [Double](repeating: 0, count: balloons.count)
            untangleNetHit = [Bool](repeating: false, count: balloons.count)
        }
        for i in 0..<balloons.count { untangleNetP[i] = .zero; untangleNetL[i] = 0; untangleNetHit[i] = false }
        for i in 0..<total { accum[i] = .zero; accumShift[i] = .zero; pairPenetrationNow[i] = 0 }
        // 缠绕认定的预扫（耳朵吸入）：只在候选修法开启时跑，关闭时下面的算术与改前逐位相同。
        // 模式在进循环前解成两个布尔：`earFixMode` 是字符串，逐候选比字符串会进热路径。
        let fixConsistentSide = ContactSolver.earFixMode == "a" || ContactSolver.earFixMode == "ac"
        let fixBacktrack = ContactSolver.earFixMode == "b"
        if ContactSolver.earFixMode != "off" {
            collectIntrusions(candidates, balloons: balloons)
        } else if !wrappedPairs.isEmpty {
            wrappedPairs.removeAll(keepingCapacity: true)
        }
        var touched = false
        for c in candidates {
            let a = balloons[c.vertexBalloon]
            let b = balloons[c.edgeBalloon]
            let isSelf = c.vertexBalloon == c.edgeBalloon
            let p = a.positions[c.vertex]
            let nB = b.vertexCount
            _ = nB
            // 1. 最近特征
            var bestEdge = -1
            var bestT = 0.0
            var bestQ = Vector2.zero
            var bestDist = Double.infinity
            for e in c.edges {
                let pa = b.positions[e], pb = b.positions[b.nextVertex[e]]
                let ab = pb - pa
                let l2 = ab.lengthSquared
                if l2 < 1e-24 { continue }
                var t = (p - pa).dot(ab) / l2
                t = min(max(t, 0.0), 1.0)
                let q = pa + ab * t
                let d = q.distance(to: p)
                if d < bestDist {
                    bestDist = d
                    bestEdge = e
                    bestT = t
                    bestQ = q
                }
            }
            if bestEdge < 0 { continue }
            let e0 = bestEdge, e1 = b.nextVertex[bestEdge]
            // 自碰撞半径随环距增长（决策122）：按压凹坑的两侧在环上是**相邻**的，缓冲厚了坑就压不深
            // （实测自碰撞半径一律16 mm时，5 N按压内陷由19.89 mm掉到13.45 mm）；而缠绕发生在环上相距
            // 很远的两段之间（notes实测环距17到37），那里才需要厚缓冲。近处用球间口径，远处线性过渡到厚口径。
            var r = rPair
            if isSelf, rSelf > rPair {
                let ring = Double(a.ringDistance(c.vertex, e0))
                let k = Swift.min(Swift.max((ring - selfRadiusNearRing) / Swift.max(selfRadiusFarRing - selfRadiusNearRing, 1), 0), 1)
                r = rPair + (rSelf - rPair) * k
            }
            let pa = b.positions[e0], pb = b.positions[e1]
            let ab = pb - pa
            let len = ab.length
            let outward = Vector2(x: ab.y / len, y: -ab.x / len)
            let dvec = p - bestQ
            // 2. 内外判定：垂足在边内用边法向；在端点用端点伪法向（相邻两边外法向平均）
            var featureNormal = outward
            if bestT <= 0 || bestT >= 1 {
                let k = bestT <= 0 ? e0 : e1
                let prev = b.positions[b.prevVertex[k]], next = b.positions[b.nextVertex[k]]
                let e = next - prev
                featureNormal = Vector2(x: e.y, y: -e.x).normalized(or: outward)
            }
            let t0 = bestT
            let side = dvec.dot(featureNormal)
            var n: Vector2
            var dist: Double
            // 自碰撞原本没有内外判定（P1起就是如此，无注释说明），只取正距离、按「当前分开的方向」排斥。
            // 那只是个近距排斥：轮廓一旦穿过去超过胶囊半径，dist为正、pen = dist - r ≥ 0，直接continue，
            // 一点修正都不做；而在3 mm带子里时，「当前分开的方向」在穿过之后恰恰是继续往里穿。
            // 于是notes受外力一穿就永远交错（需求方多次反馈），加大胶囊半径反而更糟（更用力地推错方向）。
            //
            // 不能改用球间接触那套外法向半平面判据：闭合凸轮廓上，环上远处的顶点**天然**都在任一条边
            // 外法向的内侧，判据在这里没有意义，会凭空造出接触（实测round自交0→1、bunny 0→5）。
            // 改用拓扑判据（决策122）：直接看该顶点的相邻轮廓边是否真的与目标边相交。相交了就解缠——
            // 两个端点必然分居目标边所在直线的两侧，把**越过去较浅**的那个推回另一侧，位移最小且必然收敛。
            // 注意要在候选的**全部**边里找交叉，不能只看最近的那条：真正穿过去的边往往不是最近的
            // （实测notes只看最近边时腔间自交2→3，遍历全部边后降到0）。
            // 解缠只管环上相距较远的两段（决策122）：按压凹坑的两壁在环上是相邻的，它们贴合时出现的浅交叉
            // 是正常折叠，被当成缠绕往「另一侧」推只会把坑越推越深——实测不设门槛时5 N按压内陷由19.89 mm
            // 涨到38.57 mm（球变软一倍）。真正的缠绕发生在环距十几到几十之间（notes实测17到37）。
            var crossHit: (normal: Vector2, depth: Double)?
            if ContactSolver.diagnosticCounters, !isSelf { ContactSolver.diagnosticPairCandidates += 1 }
            if ContactSolver.diagnosticCounters, isSelf {
                ContactSolver.diagnosticSelfCandidates += 1
                if a.ringDistance(c.vertex, e0) < untangleMinRing { ContactSolver.diagnosticRingBlocked += 1 }
            }
            if isSelf, selfCollisionUntangle, a.ringDistance(c.vertex, e0) >= untangleMinRing {
                for e in c.edges where a.ringDistance(c.vertex, e) >= untangleMinRing {
                    if let hit = ContactSolver.untangleTarget(balloon: a, vertex: c.vertex,
                                                             edge0: e, edge1: a.nextVertex[e]) {
                        crossHit = hit
                        break
                    }
                }
            }
            if let cross = crossHit {
                // 直接累加解缠修正，帧末与其余修正一起施加。
                // 走通用的质量加权路径反而更差（maxCorrection夹在pen上、再被摩擦项拖住，实测treble 14→19）；
                // 自己立即位移则让解变成顺序相关、多处交叉互相打架（bunny 0→7、treble 15→20）。
                var d = cross.normal * ((cross.depth + r) * untangleRelaxation)
                let l = d.length
                if l > maxCorrectionEffective { d = d * (maxCorrectionEffective / l) }
                accum[accumOffsets[c.vertexBalloon] + c.vertex] += d
                if ContactSolver.diagnosticCounters { ContactSolver.diagnosticUntangleHits += 1 }
                if ContactSolver.untangleRigidCompensation {
                    // 记下这份单边位移注入的动量与角动量，帧末（2.5步）用刚体场抵掉。见`untangleRigidCompensation`。
                    let m = a.masses[c.vertex]
                    let pv = a.positions[c.vertex]
                    untangleNetHit[c.vertexBalloon] = true
                    untangleNetP[c.vertexBalloon] += d * m
                    untangleNetL[c.vertexBalloon] += m * (pv.x * d.y - pv.y * d.x)
                }
                touched = true
                continue
            }
            if isSelf {
                dist = bestDist
                if dist > 1e-12 { n = dvec * (1.0 / dist) } else { n = featureNormal }
            } else if side >= 0 {
                dist = bestDist
                n = dist > 1e-12 ? dvec * (1.0 / dist) : featureNormal
            } else {
                dist = -bestDist
                n = featureNormal
                // 耳朵吸入的两个候选（默认 `"off"`，走上面那行改前行为）：
                // 甲＝这一对已被认定缠绕时，整只球按同一个方向推，不再各推各的最近墙；
                // 乙＝顶点这一子步真的穿过了某条边时，回推到进入点，而不是按当前最近墙的外法向推。
                if fixConsistentSide {
                    if let u = wrappedEscape(c.vertexBalloon, c.edgeBalloon) { n = u }
                } else if fixBacktrack {
                    if let back = ContactSolver.entryBacktrack(balloonA: a, vertex: c.vertex, balloonB: b,
                                                               edges: c.edges, radius: r) {
                        var d = back
                        let l = d.length
                        if l > maxCorrectionEffective { d = d * (maxCorrectionEffective / l) }
                        accum[accumOffsets[c.vertexBalloon] + c.vertex] += d
                        if ContactSolver.diagnosticCounters {
                            ContactSolver.diagnosticPairCorrection += d.length
                            ContactSolver.diagnosticPairMaxPenetration =
                                Swift.max(ContactSolver.diagnosticPairMaxPenetration, bestDist + r)
                        }
                        touched = true
                        continue
                    }
                }
            }
            var pen = dist - r
            if pen >= 0 { continue }
            if -pen > maxCorrectionEffective { pen = -maxCorrectionEffective }
            // 候选丙（2026-09-17，默认关）：球间接触也按「该顶点所在边的当前λ」衰减，
            // 与`SoftBalloon.resolveContact`同一套系数，免得只有窗口那一路被衰减、`pair`场景对不上。
            if SoftBalloon.contactLambdaFalloff {
                let f = Swift.min(SoftBalloon.contactFalloff(a, vertex: c.vertex),
                                  Swift.min(SoftBalloon.contactFalloff(b, vertex: e0),
                                            SoftBalloon.contactFalloff(b, vertex: e1)))
                pen *= f
                if pen >= 0 { continue }
            }
            let t = bestT
            let wP = 1.0 / a.masses[c.vertex]
            let wA = (1.0 - t) * (1.0 - t) / b.masses[e0]
            let wB = t * t / b.masses[e1]
            let wsum = wP + wA + wB
            if wsum <= 0 { continue }
            let lambda = -pen / wsum
            var dP = n * (lambda * wP)
            var dA = n * (-lambda * (1.0 - t) / b.masses[e0])
            var dB = n * (-lambda * t / b.masses[e1])
            // 库仑摩擦：切向相对位移限制在μ·|穿透|内
            if friction > 0 {
                let tan = Vector2(x: -n.y, y: n.x)
                let vEdge0 = b.velocities[e0] * (1.0 - t) + b.velocities[e1] * t
                let relT = (a.velocities[c.vertex] - vEdge0).dot(tan)
                let slide = relT * dt
                let maxSlide = friction * abs(pen)
                let corr: Double
                if friction.isInfinite || abs(slide) <= maxSlide {
                    corr = -slide
                } else {
                    corr = slide > 0 ? -maxSlide : maxSlide
                }
                let lamT = corr / wsum
                dP += tan * (lamT * wP)
                dA += tan * (-lamT * (1.0 - t) / b.masses[e0])
                dB += tan * (-lamT * t / b.masses[e1])
            }
            accum[accumOffsets[c.vertexBalloon] + c.vertex] += dP
            accum[accumOffsets[c.edgeBalloon] + e0] += dA
            accum[accumOffsets[c.edgeBalloon] + e1] += dB
            if ContactSolver.diagnosticCounters, !isSelf {
                ContactSolver.diagnosticPairCorrection += dP.length + dA.length + dB.length
                ContactSolver.diagnosticPairMaxPenetration = Swift.max(ContactSolver.diagnosticPairMaxPenetration, -pen)
            }
            if !isSelf {
                // 每只球最多留8个方向，够退避判据找「方向相反的两处」了
                if balloonContactNormals[c.vertexBalloon].count < 8 {
                    balloonContactNormals[c.vertexBalloon].append(n)
                }
                if balloonContactNormals[c.edgeBalloon].count < 8 {
                    balloonContactNormals[c.edgeBalloon].append(n * -1.0)
                }
            }
            // 深穿透：抵消相对接近速度所需的部分进入速度回算，其余当作搬运；三个顶点用同一比例，动量守恒不受影响。
            //
            // **只搬「本子步新增」的那份穿透**（决策172，与`SoftBalloon.resolveContact`同一口径）。
            // 原来搬的是当前穿透里超出接近速度所需的全部，而两只球贴在一起时**驻留穿透每个子步都满足它**，
            // 于是每子步搬走一份固定的δ，速度回算读到一个 -δ/dt 的直流假速度，
            // 表现为「持续接触时持续抖动、不收敛到相对静止」（需求方2026-09-17，Q48）。
            // 能量审计实测那份速度读数有83%到95%是假的：顶点10秒只真的动了0.101 mm。
            let vEdge = b.velocities[e0] * (1.0 - t) + b.velocities[e1] * t
            let approach = max(0.0, -(a.velocities[c.vertex] - vEdge).dot(n))
            let allowed = approach * dt
            let depth = -pen
            let key = accumOffsets[c.vertexBalloon] + c.vertex
            let previousDepth = SoftBalloon.transportOnlyNewPenetration ? lastPairPenetration[key] : 0
            let newlyAdded = Swift.max(0, depth - previousDepth)
            pairPenetrationNow[key] = Swift.max(pairPenetrationNow[key], depth)
            if newlyAdded > allowed, depth > 1e-12 {
                let f = (newlyAdded - allowed) / depth
                accumShift[accumOffsets[c.vertexBalloon] + c.vertex] += dP * f
                accumShift[accumOffsets[c.edgeBalloon] + e0] += dA * f
                accumShift[accumOffsets[c.edgeBalloon] + e1] += dB * f
            }
            // 法向阻尼（决策141）：接触本身没有任何耗散，两只球贴上之后相对法向速度会在±0.02 m/s
            // 之间来回摆、间距在6.6到8.0 mm之间震荡着收敛——观感就是「一接触就互相小幅弹开」
            // （需求方2026-09-16）。这里把**正在分离**的那部分相对法向速度按比例吃掉，
            // 让接触接近完全非弹性；靠近的那部分不动，免得干扰上面的穿透处理。
            // PBD的速度是由位置差回算的，所以要改的是子步起点而不是velocities。
            if contactNormalDamping > 0 {
                // 不分方向都吃：只吃「正在分离」的那部分实测完全无效（持续接触时这个条件几乎不成立），
                // 而堆在一起的球会一直抖——6只球实测最大顶点速度稳定在0.20 m/s、9秒不衰减，
                // 柔软程度75时升到0.40（需求方2026-09-16「反复持续抖动」）。接触本身没有任何耗散，
                // 这里给它一点粘性：相对法向速度按比例扣掉，接触就能安定下来。
                let vRel = (a.velocities[c.vertex] - vEdge).dot(n)
                if abs(vRel) > 1e-9 {
                    let kill = n * (vRel * Swift.min(contactNormalDamping, 1.0) * dt)
                    let wP2 = 1.0 / a.masses[c.vertex]
                    let wA2 = (1.0 - t) / b.masses[e0]
                    let wB2 = t / b.masses[e1]
                    let sum = wP2 + wA2 + wB2
                    if sum > 0 {
                        accumShift[accumOffsets[c.vertexBalloon] + c.vertex] += kill * (wP2 / sum)
                        accumShift[accumOffsets[c.edgeBalloon] + e0] -= kill * (wA2 / sum)
                        accumShift[accumOffsets[c.edgeBalloon] + e1] -= kill * (wB2 / sum)
                    }
                }
            }
            touched = true
        }
        if !touched { return }
        // 2.5 解缠的刚体动量补偿（见`untangleRigidCompensation`）：
        // 位移场 dv - ω×r 满足 Σ m_i·d_i = -P 且 Σ m_i(r_i×d_i) = -L，
        // 是**刚体**运动，因此不改变任何相对位置，只抵消被灌进去的整体平动与自转。
        if ContactSolver.untangleRigidCompensation {
            for (bi, b) in balloons.enumerated() where untangleNetHit[bi] {
                let n = b.vertexCount
                var mass = 0.0
                var com = Vector2.zero
                for v in 0..<n { let m = b.masses[v]; mass += m; com += b.positions[v] * m }
                if mass <= 0 { continue }
                com = com * (1.0 / mass)
                var inertia = 0.0
                for v in 0..<n {
                    let rv = b.positions[v] - com
                    inertia += b.masses[v] * rv.lengthSquared
                }
                let netP = untangleNetP[bi]
                // 对质心取矩 = 对原点取矩 - com × P
                let netL = untangleNetL[bi] - (com.x * netP.y - com.y * netP.x)
                let dv = netP * (-1.0 / mass)
                let omega = inertia > 1e-18 ? netL / inertia : 0.0
                let base = accumOffsets[bi]
                for v in 0..<n {
                    let rv = b.positions[v] - com
                    accum[base + v] += dv + Vector2(x: omega * rv.y, y: -omega * rv.x)
                }
            }
        }
        // 3. 限幅施加（位移与搬运部分按同一比例缩放）
        for (bi, b) in balloons.enumerated() {
            let base = accumOffsets[bi]
            for v in 0..<b.vertexCount {
                let d = accum[base + v]
                let len = d.length
                if len <= 0 { continue }
                let scale = len > maxCorrectionEffective ? maxCorrectionEffective / len : 1.0
                b.displace(vertex: v, by: d * scale)
                let s = accumShift[base + v]
                if s.lengthSquared > 0 { b.shiftPrevious(vertex: v, by: s * scale) }
            }
        }
        // 滚动球间穿透记录（决策172）：没接触到的顶点自然归零，接触解除后不留陈值
        if lastPairPenetration.count >= total {
            for i in 0..<total { lastPairPenetration[i] = pairPenetrationNow[i] }
        }
    }

    /// 解缠判据（决策122）：顶点`v`的相邻轮廓边若与边(e0,e1)真的相交，给出把`v`推回正确一侧的方向与深度。
    /// 相交时v与其相邻端点必然分居(e0,e1)所在直线两侧，正确的一侧就是相邻端点那一侧；
    /// 只在v是「越过去较浅」的那个时才报，深的那个由它自己的候选处理，位移最小。nil表示没交叉。
    static func untangleTarget(balloon b: SoftBalloon, vertex v: Int, edge0 e0: Int, edge1 e1: Int)
        -> (normal: Vector2, depth: Double)? {
        if v == e0 || v == e1 { return nil }
        let pa = b.positions[e0], pb = b.positions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let pv = b.positions[v]
        let sv = (pv - pa).dot(nrm)
        for w in [b.nextVertex[v], b.prevVertex[v]] {
            if w == e0 || w == e1 { continue }
            let pw = b.positions[w]
            if !PolygonMath.segmentsIntersect(pv, pw, pa, pb) { continue }
            let sw = (pw - pa).dot(nrm)
            if sv * sw >= 0 { continue }
            if Swift.abs(sv) > Swift.abs(sw) { continue }
            return (sw > 0 ? nrm : nrm * -1.0, Swift.abs(sv))
        }
        return nil
    }
}
