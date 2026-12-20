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
    /// True interior of another current numerical body, rather than its skin.
    public var materialInterior: Bool = false
}

/// 共享气嘴的帧级接触豁免。数组与候选生成的气球顺序一致，未绑定成员的组号为-1。
/// 邻域顶点只对同一共享节点的两个成员生效，不影响它们与第三球或自身的接触。
public struct SharedNozzleContactExclusions: Sendable {
    public var groupIDs: [Int]
    public var vertices: [Set<Int>]

    public init(groupIDs: [Int], vertices: [Set<Int>]) {
        self.groupIDs = groupIDs
        self.vertices = vertices
    }

    @inline(__always)
    func sharesNode(_ i: Int, _ j: Int) -> Bool {
        groupIDs[i] >= 0 && groupIDs[i] == groupIDs[j]
    }
}

/// 气球间与自碰撞求解（算法设计5.6）：按层级分组建网格，顶点对胶囊（半径3 mm世界尺度），排除同气球±3邻边与共享气嘴邻域，
/// 法向修正加库仑摩擦，质量加权（两球正碰时动量守恒）。
/// 候选生成用稠密计数网格（CSR）、时间戳去重与排序分组，不用字典与集合：60只以上密排时哈希开销曾占每帧95%。
public struct ContactSolver {
    // Feature support is supplied by an actual limiting finite-layer event,
    // not a larger contact skin. Revalidate accepted finite geometry on each use.
    private struct MaterialEventSupport:Hashable {
        let body:ObjectIdentifier,vertex:Int,edge:Int,next:Int,count:Int
    }
    private var materialEventSupports=Set<MaterialEventSupport>()
    private struct MaterialEventSupportState {
        let separationLimit:Double,feature:Int
        // Same event support, not a parallel lifecycle. nil keeps finite-layer
        // semantics; +/-1 preserves the accepted side of a zero-gap crossing.
        var crossingSide:Double? = nil
    }
    private var materialEventSupportStates:[MaterialEventSupport:MaterialEventSupportState]=[:]
    // World owns the nonconvex side choice; Contact owns its joint response.
    // A side's legal half-space is dot(position,normal) >= offset.
    struct StaticWindowSide {
        let bodyIndex:Int,vertex:Int
        let normal:Vector2
        let offset:Double
        // Optional identity of a real common response plane. Each vertex's
        // offset remains its exact constraint/RHS; only field support is grouped.
        var responsePlaneOffset:Double?=nil
    }
    /// Immutable plane data is shared by its vertex responsibilities. Row
    /// indices retain first-insertion order, including after a stronger plane
    /// replaces a vertex's side. Raw planes still own all geometric checks.
    struct StaticWindowSides:RandomAccessCollection,ExpressibleByArrayLiteral {
        struct Plane {
            let bodyIndex:Int,normal:Vector2,offset:Double,responsePlaneOffset:Double?
            let length:Double,unitNormal:Vector2,unitOffset:Double,unitResponseOffset:Double
            fileprivate let slot:Int
            init(bodyIndex:Int,normal:Vector2,offset:Double,responsePlaneOffset:Double?,slot:Int) {
                self.bodyIndex=bodyIndex;self.normal=normal;self.offset=offset
                self.responsePlaneOffset=responsePlaneOffset;self.slot=slot
                length=normal.length
                unitNormal=normal*(1/length);unitOffset=offset/length
                unitResponseOffset=(responsePlaneOffset ?? offset)/length
            }
        }
        private struct NormalKey:Hashable {let body:Int,x:UInt64,y:UInt64}
        private var planes:[Plane]=[],planeIndices:[Int]=[],vertices:[Int]=[]
        private var normalSlots:[NormalKey:Int]=[:],vertexRows:[[Int]]=[]
        private var vertexCounts:[Int]=[]
        init(vertexCounts:[Int]) {self.vertexCounts=vertexCounts}
        init(arrayLiteral rows:StaticWindowSide...) {
            for row in rows {
                planeIndices.append(planes.count);vertices.append(row.vertex)
                planes.append(Plane(bodyIndex:row.bodyIndex,normal:row.normal,offset:row.offset,
                    responsePlaneOffset:row.responsePlaneOffset,slot:-1))
            }
        }
        mutating func addPlane(bodyIndex:Int,normal:Vector2,offset:Double,responsePlaneOffset:Double?=nil)->Int {
            let key=NormalKey(body:bodyIndex,x:(normal.x==0 ? 0:normal.x).bitPattern,
                y:(normal.y==0 ? 0:normal.y).bitPattern)
            let slot:Int
            if let existing=normalSlots[key] {slot=existing}
            else {
                slot=vertexRows.count;normalSlots[key]=slot
                vertexRows.append(Array(repeating:-1,count:vertexCounts[bodyIndex]))
            }
            let index=planes.count
            planes.append(Plane(bodyIndex:bodyIndex,normal:normal,offset:offset,
                responsePlaneOffset:responsePlaneOffset,slot:slot))
            return index
        }
        mutating func add(vertex:Int,plane:Int) {
            let slot=planes[plane].slot,index=vertexRows[slot][vertex]
            if index>=0 {
                // Strictly stronger wins; equal offsets keep the first raw
                // normal and response-plane identity, exactly as SideKey did.
                if planes[plane].offset>planes[planeIndices[index]].offset {planeIndices[index]=plane}
            } else {
                vertexRows[slot][vertex]=vertices.count
                planeIndices.append(plane);vertices.append(vertex)
            }
        }
        mutating func finish() {
            normalSlots.removeAll();vertexRows.removeAll();vertexCounts.removeAll()
        }
        var startIndex:Int {0}
        var endIndex:Int {vertices.count}
        func index(after i:Int)->Int {i+1}
        func index(before i:Int)->Int {i-1}
        func plane(at row:Int)->Plane {planes[planeIndices[row]]}
        func vertex(at row:Int)->Int {vertices[row]}
        subscript(row:Int)->StaticWindowSide {
            let p=plane(at:row)
            return StaticWindowSide(bodyIndex:p.bodyIndex,vertex:vertices[row],normal:p.normal,
                offset:p.offset,responsePlaneOffset:p.responsePlaneOffset)
        }
    }
    // Optional bounded causality capture: retain existing Swift value arrays,
    // serialize only once if the owning App's current advance actually fails.
    private static let captureFrozenSystem = ProcessInfo.processInfo.environment["BALLOON_R141_CAPTURE_CONTACT_SYSTEM"] == "1"
    // The validated material response is the product owner, not a launch-only
    // experiment. Explicit 0 retains the legacy path for deliberate debugging.
    static let materialRunResponseEnabled: Bool =
        ProcessInfo.processInfo.environment["BALLOON_R141_CONTACT_RUN_RESPONSE"] == "1"
    private static let measureContactStages = ProcessInfo.processInfo.environment["BALLOON_R141_STAGE_COST"] == "1"
    private static var capturedFrozenSystems: [[String:Any]] = []
    private static var capturedMaterialDirections: [[String:Any]] = []
    // One process-wide worst solve survives per-advance recent-capture clears.
    // The same existing capture flag gates it; storage never grows with frames.
    private static var worstCapturedFrozenSystem:[String:Any]?=nil
    private static var worstCapturedFaceAttempts=0
    private static var contactCaptureSequence:UInt64=0
    public static func clearCapturedNumericalContactSystem() {
        capturedFrozenSystems.removeAll(keepingCapacity:true)
        capturedMaterialDirections.removeAll(keepingCapacity:true)
    }
    public static func emitCapturedNumericalContactSystem() {
        var observations=capturedFrozenSystems+capturedMaterialDirections
        capturedMaterialDirections.removeAll(keepingCapacity:true)
        if let worst=worstCapturedFrozenSystem,
           let sequence=worst["contactCaptureSequence"] as? UInt64,
           !observations.contains(where:{($0["contactCaptureSequence"] as? UInt64)==sequence}) {
            observations.append(worst)
        }
        capturedFrozenSystems.removeAll(keepingCapacity:true)
        for observation in observations {
            if let data = try? JSONSerialization.data(withJSONObject: observation, options: [.sortedKeys]) {
                FileHandle.standardError.write(data); FileHandle.standardError.write(Data([10]))
            }
        }
    }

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
    /// Diagnostics (default nil): each regular contact row of `project` after its correction:
    /// vertex body and vertex, edge body and edge (e0, e1, t), signed penetration (m, < 0),
    /// normal, requested tangential slide and the friction correction (m), and the pass kind
    /// (0 velocity/early pass, 1 position-only pass). Seam closure rows are not reported.
    public static var diagnosticPairRowHook: ((SoftBalloon, Int, SoftBalloon, Int, Int, Double, Double, Vector2, Double, Double, Int) -> Void)?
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
    /// Late peer closure (`currentInteriors` seam rows): the pair's shared separation line runs
    /// between the two bodies' area centroids (true, default) instead of their vertex means
    /// (false, old). The vertex mean of an NC7 outline sits by its densely sampled knot (Round:
    /// ~106 mm below its area centroid), so the old line tilted with wherever the knots pointed;
    /// a push along it by the nearest-boundary distance left points inside, and with the gas
    /// mass where the gas is (gasmass=5) the Donut 0.6 side press kept 65 pt² against 2 on the
    /// area-centroid line (with `closureCancelsApproach` and 8 passes).
    public static var seamSeparationAreaCentroid = true
    /// Per-vertex limit of one late peer closure pass, m (0: the solver's `maxCorrection`).
    public static var closureMaxCorrection = 0.0
    /// Late peer closure rows are inelastic like the regular contact rows (default on): the part
    /// of a correction that undoes the pair's relative approach along the push in this substep
    /// is not transported into the history, so the reconstructed velocity loses that approach.
    /// Off (old): the whole correction was transport, the velocity the internal passes gave the
    /// seam into the peer survived, and every substep's prediction carried the seam back inside
    /// (side press, Round+Donut 0.6: 0 -> 43 mm with current masses, 24 -> 70 mm with gasmass=5,
    /// then 76-103 mm after the area pass for the closure to remove again). A hidden fight the
    /// closure only won while its budget lasted (4 passes x 10 mm per vertex).
    public static var closureCancelsApproach = true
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
    /// Decision 141's contact viscosity acts on the relative normal velocity each contact row
    /// leaves at the end of the substep (`applyContactNormalDamping`, after the last contact
    /// pass), not on the velocity the substep started from. Taking a share of the
    /// start-of-substep velocity out through the history is a one-substep-late feedback: at a
    /// resting contact, whose position projection has already removed that approach, it reverses
    /// the next velocity instead of reducing it (v' = v_geometric - c * v_old), and the
    /// simultaneous rows of a mutual pair could remove more than the whole relative velocity. A
    /// settled 20-balloon pile kept a period-2-substep limit cycle that way (two Notes knots on
    /// their neighbours at 12-20 mm/s, so the pile never slept; damping 1 made every balloon buzz
    /// at 80-500 mm/s). Applied to the velocity the substep leaves, one row after the other, the
    /// same share only ever removes relative normal motion.
    /// false: the history shift with the start-of-substep velocity (as before).
    public static var contactNormalDampingOnLeftVelocity = true
    /// Rows of the last early (velocity) pass for `applyContactNormalDamping`; per substep.
    private var normalDampingRows: [(a: Int, v: Int, b: Int, e0: Int, e1: Int, t: Double, n: Vector2)] = []
    /// Inter-balloon friction as a Jacobi average (default 0, off). The early contact pass sums
    /// every row's correction on a vertex. Each friction row cancels its whole predicted relative
    /// slide (up to the Coulomb bound), so a vertex that is the point of one row and an edge end
    /// of the neighbouring points' rows gets several full cancellations at once. In a settled pile
    /// that overshoot reverses the vertex's tangential velocity every substep: a period-2-substep
    /// limit cycle that only the Coulomb bound holds (Notes and Rabbit-Cookie contact corners at
    /// +-250 mm/s and +-2.8 mm per substep, about 0.5 mm per frame left after the even substep
    /// count; 20-balloon piles never sleep). With averaging, the friction parts are collected and
    /// divided by how many rows share the vertex (row share: 1 for the point, 1-t and t for the
    /// edge ends), as in averaged Jacobi constraint projection. Normal corrections are unchanged.
    /// 1: per vertex; 2: per row by its most shared participant (zero net momentum per row).
    /// Both leak static friction (a share s < 1 of the slide per substep creeps at about
    /// (1-s)/s * a * dt under a steady tangential load a). 3: sequential (Gauss-Seidel) friction:
    /// the rows keep their order, inputs and Coulomb bound, but each row's relative slide is read
    /// from velocities that already carry the friction corrections of the rows before it, so a
    /// shared vertex is not cancelled twice and an unshared row is unchanged.
    /// 9: mode 3 for rows between balloons at rest, the default friction while either balloon of
    /// the row moves (`contactFrictionJacobiBodySpeed`). The default's overshoot is a period-2
    /// tangential dither of up to mu x depth per substep: in a settled pile it is the buzz that
    /// keeps piles awake (rows about 1 mm deep, |slide| 1.4 mm per substep, 68% reverse sign
    /// every substep; mode 3: 0.23 mm, 0%), but in the side press it is what keeps the seam
    /// smooth. The Heart pair, carried by the window and then pressed into the wall, dithers
    /// 1.3 mm per substep on every row while carried and about 8 mm on 9 mm deep rows while
    /// pressed; without it the Heart outline buckles into teeth on the Round (every other Heart
    /// vertex on the Round, the ones between 5-8 mm back; gap 0.6 seam jag 2.7 -> 4.5 mm).
    /// Measured at Heart gap 0.6: exact friction (mode 3, several symmetric projected
    /// Gauss-Seidel sweeps, per-pair patch friction), any mu up to infinite, an over-relaxed
    /// mode 3 (gain 1.5-3) and a row criterion by closing speed or depth all leave the teeth
    /// (seam jag 3-5.4 mm); the default's own gain sets it (Jacobi gain 0.5: 5.0, 1: 2.7, 1.5:
    /// 1.5 mm). The buzz needs no body motion (zero net momentum), so balloons at rest switch it
    /// off and moving ones keep the default.
    public static var contactFrictionAveraging = 0
    /// Mode 9 of `contactFrictionAveraging`: a row keeps the default (Jacobi) friction while
    /// either balloon's mass-weighted mean velocity at the substep start exceeds this (m/s).
    public static var contactFrictionJacobiBodySpeed = 0.05
    private var bodyMeanSpeed: [Double] = []
    private var frictionVelocity: [Vector2] = []
    private var frictionRows: [(p: Int, a: Int, b: Int, t: Double, dP: Vector2, dA: Vector2, dB: Vector2, shift: Double)] = []
    private var frictionShare: [Double] = []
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
    /// 自碰撞的**连续碰撞检测**（2026-09-18，候选甲）：见`project`里 1.5 步的长注释。
    /// 关掉即回到 2026-09-18 之前的行为，只为 A/B 保留。
    private static var donutStoredSelfCCDEnabled = true
    public static var selfCCDEnabled: Bool {
        get { SoftBalloon.withDonutPublicationPolicyLock { donutStoredSelfCCDEnabled } }
        set { SoftBalloon.mutateDonutPublicationPolicy(advancesPhysicalProvenance: true) { donutStoredSelfCCDEnabled = newValue } }
    }
    /// 连续碰撞检测的最小环距。与`untangleMinRing`同一个口径、同一个默认值：
    /// 环上相邻的两段贴合是正常折叠（按压凹坑的两壁），拦住它会把球压不动。
    public static var selfCCDMinRing = 8
    /// 连续碰撞检测夹回去之后至少留出的间隙，m。夹回「子步起点的间距」时那个间距可能本来就接近0，
    /// 留一点余量免得下一子步又从零开始判。
    public static var selfCCDMinSkin = 0.0005
    /// **除两层乳胶厚度下限外，自碰撞的接触间距不得超过目标形状自身在该处的间距**
    /// （C2 放气态静置颤动的修法，2026-09-19）。
    ///
    /// 真因是**目标冲突**，不是某个阶段注入了能量：自碰撞屏障要求同一只球的两段膜之间至少留 `r`
    /// （决策122 的环距过渡，环距 >= 26 时 16 mm），而放气态的形状目标（关键形态插值 +
    /// 零柔度腔面积约束）在薄部要求两层膜相距远小于 `r`（放空的乳胶气球两层几乎贴着）。
    /// 两个目标在同一组顶点上同时成立不了，于是每个子步：接触把顶点推开（实测单顶点峰值 9.7 mm，
    /// 约等于 `maxCorrection` 10 mm），面积、逐边、形状匹配再把它压回去，下一子步重来，
    /// 形成不衰减的极限环。振幅随 `r` 单调（16 mm 0.10、3 mm 0.033、0.5 mm 0.0001 m/s，
    /// 见 data/investigations/deflated-idle-vibration/corrected/）。
    ///
    /// 16 mm 这层厚壳在过去保护的是**时间分辨率**：决策122 时屏障只在子步末采样、没有内外判定，
    /// 厚壳是用空间余量补时间维的缺失（notes 贴墙掰折一个子步合拢 14.3 mm）。
    /// 决策204 之后「防新跨越」由 CCD（`sweptSelfContact`／`freshCrossTarget`／
    /// `SoftBalloon.clampFreshSelfCrossings`）承担，那是时间维判据、与壳厚无关。
    /// 屏障剩下的职责只有「接触间距」这一项，而正是它与放气几何冲突。
    ///
    /// 修法用一个一致的几何定义替换冲突的口径：**自碰撞的接触间距由目标形状与乳胶厚度决定，
    /// 不由球间接触的标定值决定**。对每个自碰撞候选（顶点 v 对同球边 e0e1），
    /// 在目标形状上量出 `g` = goal[v] 到线段 goal[e0]goal[e1] 的距离，取
    /// `rSpacing = min(r_环距(近端 = r_floor), max(g × selfGoalGapFraction, r_floor))`，
    /// 份额默认 1.0（接触要的间距就是形状目标要的间距，见 `selfGoalGapFraction`）。
    ///
    /// **两个半径必须分开算（2026-09-19 第二轮的修正，第一轮的设计错误在这里）**。
    /// `project()` 里同一个 `r` 过去同时当四件事用，而这四件事只有一件与放气几何冲突：
    ///
    /// - `rSpacing`（本节这个量）只给**接触间距**用：屏障的 `pen = dist - r`，
    ///   以及候选乙判「还剩多少间距」的 `gap = bestDist - r`。这两处要的就是「两段膜该离多远」，
    ///   放气态该离得很近，所以必须跟着目标形状走。
    /// - `rGuard`（决策122 的原样环距过渡：近端 `capsuleRadius` 3 mm、远端 `selfCapsuleRadius`
    ///   16 mm、过渡 `[12, 26]`，与 2026-09-19 之前逐位相同）给**防新跨越**与**旧交叉恢复**用：
    ///   CCD 的 `skin`（`sweptSelfContact`／`freshCrossTarget`）与解缠推量 `(depth + r)`。
    ///   这两件事要的是「夹得住／推得开」的量纲，与目标间距无关。
    ///
    /// 第一轮把 `rSpacing` 也灌给了 CCD 与解缠，等于在放气态把防穿越与恢复的强度一起砍掉。
    /// 分开算之后可以逐项量到它值多少：
    /// `df --kink` 放气态 treble 的自交边对 7 → 0（第一轮 7 → 2）、符号交替率 0.756 → 0.156；
    /// `ear --sweep` 96 例未分离 2 → 1（回到改前）；
    /// `df --pair` notes/empty × bunny/empty 的峰质心速 1941.1 → 595.7 mm/s（逐位回到改前）、
    /// 陷入对 37 → 19、最低一致度 0.054 → 0.212。
    ///
    /// **但分开算并没有修掉第一轮那条阻断发布的回归**（实测，这一点推翻了立项时的机理推测）：
    /// 「放气静置 → `toStandard` 再充气 → 静置 600 帧」这条轨迹上 notes 仍然落到同样的 2 处永久真自交，
    /// 交叉的边对、环距、面积比、形变速度都与第一轮一致。真正的成因在 `selfGoalGapFraction`：
    /// 第一轮把接触间距定在目标间距的**一半**，那份额外松弛允许放气态锯齿的齿咬进对面。
    /// 份额取回 1.0 之后七形状 × 六条轨迹全部 0 真自交，见那里的注释。
    ///
    /// 没有关键形态集（程序化几何、参考试验 A 到 E）时 `g` 不存在，`rSpacing` 恒等于 `rGuard`，
    /// 全部算术与改前逐位相同；球间接触（`isSelf == false`）完全不参与。
    ///
    /// **`rSpacing` 的近端是无条件替换，标准态与极限态同样生效**：环距 <= `selfRadiusNearRing`（12）
    /// 时插值系数 `k = 0`，于是 `rSpacing = r_floor`，而封顶那一步 `max(g × 分数, r_floor) >= r_floor`
    /// 在近端一次都起不了作用（b3 逐对复算：七形状三个充气档下环距 4 到 11 的每一对都落到下限，
    /// 「g 封顶起作用对数」全为 0，见 `raw/b3-reff.txt`）。也就是说近端 3 mm → 0.5412 mm
    /// 是一次与 `g` 无关、与充气档无关的替换。决策122 的近端取的是 `capsuleRadius`（球间口径 3 mm），
    /// 那是按**两只球**的接触标定的，对同一只球的两段膜没有物理含义；
    /// 而只封顶、不动近端时屏障出力的候选全部落在环距 4 到 7、`r` 恒为 3 mm，
    /// 那里的 `g` 是**沿轮廓的弧长**（环上只差 4 到 5 步的两段不是「两层膜」，是一个弯），
    /// 所以封顶封不住它：notes 的 hold 段形变速度 RMS 只从 0.04568 降到 0.00344 m/s，
    /// 仍在 0.002 m/s 门禁之上；近端改用乳胶厚度之后降到 3.685e-6（份额 1.0，即当前默认）。
    /// **treble 同样靠近端这一步**：份额 1.0 下只封顶、近端仍 3 mm 时 treble 是 0.1309 m/s，
    /// 比改前的 0.1016 还高（2026-09-19 第三轮实测，见 `selfContactGapFloor`）。
    ///
    /// **环距 4 到 7 这一段只有屏障，没有 CCD、没有解缠、没有带符号内外判定**：
    /// CCD 与解缠都从 `selfCCDMinRing`／`untangleMinRing`（默认 8）起步（决策122、204 的门槛，
    /// 拦住相邻两段贴合会把按压凹坑封死）。所以在环距 4 到 7 上，接触间距从 3 mm 降到 0.5412 mm
    /// 之后剩下的是一条无符号近距屏障，单子步抗穿透闭合速度按 `r / dt_substep` 估从 0.72 m/s
    /// 降到 0.13 m/s。以上是原有覆盖缺口；普通 heart 实测出现环距 4 的真自交后，
    /// guardsSelfCrossing 只给既有真自交判据计入的主体边对补上时间／交叉保护，
    /// 保留这里的接触间距与原有长环距保护，不把排除的局部折叠或气嘴边对纳入。
    ///
    /// 产品默认 `PhysicsWorld.selfCapsuleRadius` 16 mm、`diagnosticsCapsuleRadius` 3 mm
    /// 与环距过渡区间 `[12, 26]` 都没有改，球间接触的标定值也没有动。
    /// 按压标定不受影响：`press_main --quasi --grab 5` 在关与开两档下逐字段相同
    /// （内陷 20.09 mm、`max_lambda` 5.957、面积比 0.9962）。
    ///
    /// 默认开。关掉即回到 2026-09-19 之前的行为，只为 A/B 与红绿对照保留。
    public static var selfGoalGapBound = true
    /// 接触间距在目标间距 `g` 里占的份额。**默认 1.0：屏障的平衡间距就是目标形状自己的间距**。
    ///
    /// 第一轮取的是 0.5，理由写成「两层膜各占一半、加起来正好是 `g`」。**那条理由不成立**：
    /// `pen = dist - r` 里的 `dist` 就是两段膜之间的**全**间距，反向候选（另一段的顶点对这一段的边）
    /// 量的也是同一个全间距，两条约束在 `dist = g/2` 处就同时满足了，并不会叠成 `g`。
    /// 也就是说 0.5 给了一份**没有依据的额外松弛**：允许两段膜靠到目标形状要求的一半。
    ///
    /// 取 1.0 是这条定义本身给出的值：接触要的间距与形状目标要的间距是同一个量，取齐了就没有冲突，
    /// C2 那条极限环消失（实测 hold 段形变速度 RMS：treble 0.101622 → 3.4e-07、
    /// notes 0.0456809 → 3.685e-06 m/s，都比 0.5 那一档还低一个量级）；
    /// 而屏障仍然拦着两段膜靠得比目标形状更近，放气态锯齿的齿就咬不进对面。
    ///
    /// 那份额外松弛的代价是实测出来的、可复现的：0.5 时 notes 在
    /// 「放气静置 → toStandard 再充气 → 静置」这条轨迹上落到 2 处**永久**真自交
    /// （环距 27 的边(9,10)对边(36,37)、环距 18 的边(13,14)对边(31,32)，都在 c0 区），
    /// 面积比 0.9936、形变速度 RMS 恒在 0.778 m/s；放气静置帧数取 240/270/300/330/360/420
    /// 六条轨迹逐条复现、数字逐位相同，不是偶发。取 1.0 时七形状 × 这六条轨迹全部 0 真自交、
    /// 面积比 1.0000、形变速度与改前同量级。原始输出 `raw/a4-pen-f-hold.txt`、`raw/a4-pen-f7-*.txt`。
    ///
    /// **这个份额不是可以随手调的旋钮**：0.9 一档同样落进那 2 处永久真自交（`raw/a4-pen-fracscan.txt`），
    /// 说明 0.5 到 1.0 之间不是单调的门限，而是两个吸引盆的边界。留成 static 只为 A/B 对照，
    /// 要改动必须重跑 `raw/a4-pen-f-hold.txt` 那一组。
    public static var selfGoalGapFraction = 1.0
    /// `rSpacing` 的下限，m。两档语义：`<= 0` 用球间胶囊半径 `capsuleRadius`（3 mm），
    /// `> 0` 用给定的那个值。下限同时也是近端起步值（环距 <= `selfRadiusNearRing` 时 `k = 0`）。
    ///
    /// **默认这一档：两层未拉伸乳胶的厚度 `2 × BalloonCalibration.unstretchedThickness`，
    /// 实算 541.18 µm**（写成 `0.00054117715158862284` 即同一个 Double，可用它显式取回本档）。
    /// 理由：决策122 的近端取的是 `capsuleRadius`（3 mm），那是按**两只球**的接触标定的，
    /// 对同一只球的两段膜没有物理含义；两层乳胶之间的最小间距就是两层的厚度。
    /// 目标形状在完全摊平处的 `g` 可以趋近 0，而真实膜不会薄过自身，所以下限不取 0。
    /// 取乳胶厚度而不是直接复用 `selfCCDMinSkin`（500 µm，CCD 夹回去之后留的余量）：
    /// 那个值是「夹回去别从零开始判」的数值余量，与「两层膜能贴多近」不是同一个量，只是碰巧同量级。
    /// 第二轮起 CCD 的 `skin` 用的是 `rGuard` 而不是这个量，两者不再有倒挂关系。
    ///
    /// **另一档（下限取 `rPair`，即 `selfContactGapFloor <= 0`）实测被否**。它的设想是
    /// 「屏障从不要求比目标形状更大的间距，也从不比改前更薄，环距 <= 12 与改前逐位相同，不开新的穿透面」，
    /// 形式上是 `rSpacing = min(rGuard, max(g × 份额, rPair))`。副作用确实没有了，
    /// 但**它根本不修 C2**：C2 静置七形状（同一条探针、同一个 seed）在这一档下
    /// treble 的 hold 段形变速度 RMS 是 **0.1309 m/s**（改前 0.1016、本档默认 3.4e-07），
    /// 二阶差 0.002323 m（门禁 0.0001）、hold 段自交峰 6、最大顶点速 1.267 m/s，
    /// 比改前还差，`0.002 m/s` 的门禁差两个数量级；notes 是 0.003436 m/s，同样不过。
    /// 原因是冲突候选集中在近端：`r > g` 那一类的环距均值中位数是 4.76（见 `selfGoalGapBound`），
    /// 而近端 `k = 0` 时 `max(g × 1.0, 3 mm)` 只有在 `g < 3 mm` 时才咬得住，
    /// 于是这一档在真正出问题的那一段上等于什么都没做。
    /// 数据：`raw/a5-seven-Y.raw.txt` 对 `raw/a4-seven-before.raw.txt`、`raw/a4-seven-v1f10.raw.txt`。
    ///
    /// **默认这一档的代价也是实测的、已知的**：它把环距 <= 12 的接触间距从 3 mm 一律降到 0.54 mm，
    /// 而环距 4 到 7 那一段只有一条无符号近距屏障，没有 CCD、没有解缠、没有带符号内外判定
    /// （CCD 与解缠都从 `selfCCDMinRing`／`untangleMinRing` = 8 起步），
    /// 新开出来的那 2.46 mm 里没有任何时间维判据。已量到的副作用：
    /// notes 重力落地静置多 1 处环距 4 的**永久**真自交（改前 0，四个 seed 全部）、
    /// 窗口挤压与地板拖动末态各多 1 处；放气过渡段（`toEmpty` 的 480 帧）自交瞬态累计上升
    /// round 4→14、donut 30→62、bunny 53→109、rabbit-cookie 2→76、notes 4→29（treble 4980→892）；
    /// `df --pair` round×bunny 峰质心速 596→2415 mm/s；`df --grab` pair/donut 跟随率 0.919→0.834。
    /// 需求方 2026-09-19 已把 notes 列为可选目标，其余各项落在既有混沌场景或放气过渡瞬态里
    /// （七形状的 hold 段与末态自交全部为 0），所以这一档仍是两者中唯一能修 C2 的那个。
    public static var selfContactGapFloor = 2.0 * BalloonCalibration.unstretchedThickness
    /// **屏障诊断口**（默认 nil，热路径上只多一次静态读与 nil 判，不累计任何东西）。
    /// 自碰撞屏障真的出力（`pen < 0`）时调用一次，参数依次是：
    /// 环距、本候选实际用的半径 `r_eff`、带符号距离 `dist`、目标形状间距 `g`（无关键形态时 -1）、
    /// 顶点号，以及被它顶回去的那条边的两个端点（修正是三点质量加权的，端点同样在动）。
    /// 用来回答「出力的候选是不是几乎全都 `r > g`」这一个问题，不是常设计数器。
    public static var diagnosticSelfBarrierHook: ((Int, Double, Double, Double, Int, Int, Int) -> Void)? = nil
    /// 候选乙：抓取／球皮外力的合力在「本子步就要压出自穿透」时按预测衰减。
    /// 真正的乘法在`SoftBalloon.deformationBrake`里（那是`applyGrabSpring`唯一的打折口），
    /// 这里只放开关与每只球的当前系数，由`project`写、`SoftBalloon`读。
    public static var grabPenetrationFade = true
    /// 候选乙的衰减底线：预测到穿透时合力最多衰减到这个比例，不至于让抓取彻底失灵。
    public static var grabPenetrationFadeFloor = 0.0
    /// **衰减的触发口径**（2026-09-18 夜，需求方反馈第 6、17 条的真因所在）。
    ///
    /// 决策204 乙原来的判据是「本子步的靠近量 > 到**胶囊面**还剩的间距」。
    /// 问题出在「到胶囊面还剩多少」这一句上：**持续贴合**的两层膜被接触屏障顶在胶囊面上，
    /// `bestDist ≈ r`，于是 `gap = max(bestDist - r, 0) ≈ 0`，任何一点点靠近都满足判据，
    /// 衰减系数掉到 `gap/closing ≈ 0`。可是那里离真的穿透还差整整一个胶囊半径
    /// （环距大处 15.1 mm，240 Hz 下相当于 3.6 m/s 的靠近速度），根本没有穿透危险。
    /// 后果有两条，都被实机报了回来：
    /// 一是**放气态／贴着东西的球抓不动**（球皮到处自贴合，衰减常驻 0，抓取合力恒为 0）；
    /// 二是**被拖处的膜高频抽动**：贴合面每个子步「接触推开 → 抓取压回」循环一次，
    /// 判据跟着在成立与不成立之间跳，合力在 0 与满额之间来回切（heart 实测衰减翻转占 71% 的帧、
    /// 合力极差满量程 2.0 N、抓点邻域位移二阶差 6.74 mm）。
    ///
    /// 取值：
    /// - `"barrier"`（**采用**，默认）：只有在本子步**屏障真的被冲过**时才衰减，
    ///   也就是连续碰撞检测或解缠在这只球上命中过。实测持续贴合的那些场景
    ///   CCD 与解缠命中都是每帧 0.00，而 notes 贴墙掰折那一路 CCD 每帧都在命中。
    /// - `"skin"`：判据里的剩余间距改用到**膜本身**的距离 `bestDist`，不再减去胶囊半径。
    /// - `"always"`：决策204 乙的原样。
    ///
    /// **实测结论**：`"barrier"` 与 `"skin"` 都**守不住** notes 贴墙掰折那道门
    /// （30 格贴墙扫描交错 22 格与 8 格，`"always"` 是 0 格），因为屏障被冲过时再减力已经晚了一个子步。
    /// 所以触发口径保持 `"always"`，抓不动与抽动改由**方向化**（`grabFadeDirectional`）解决。
    public static var grabFadeGate = "always"
    /// **衰减只作用在闭合方向上**（2026-09-18 夜，采用）。
    ///
    /// 决策204 乙把系数乘在抓取**合力**上，于是「两层膜正贴着、合力却是沿着膜面拖」这种情形
    /// 也被整体清零：球拖不动（第 6 条），而且贴合面每子步「推开→压回」一次、判据跟着跳，
    /// 合力在 0 与满额之间来回切，被拖处的膜高频抽动（第 17 条）。
    /// 改成只缩**合力沿闭合方向的那一个分量**：压紧两层膜的那一份照样被按 `gap/closing` 减掉
    /// （notes 贴墙掰折那一路的力几乎全在闭合方向上，逐格扫描仍是 0 交错），
    /// 而沿膜面的那一份原样保留，拖动照旧、也不再随判据跳。
    /// 关掉即回到乘在合力上的原样，只为 A/B 保留。
    public static var grabFadeDirectional = false
    /// **判据的死区**（2026-09-18 夜，采用）：剩余间距不小于这个值才开始算「快要穿过去」，m。
    ///
    /// 决策204 乙的 `gap = max(bestDist - r, 0)` 在**持续贴合**时恒为 0（接触屏障就是把两层膜
    /// 顶在胶囊面上的），于是任何一点点靠近都让系数掉到 0。加一个死区之后，
    /// 判据变成「本子步的靠近量要大过这个死区才算危险」：
    /// 常规拖动一子步只靠近零点几毫米（0.3 m/s 在 240 Hz 下是 1.25 mm），够不着死区，衰减不触发；
    /// 而 notes 贴墙掰折那一路一个子步合拢 14.3 mm（决策204 实测），远在死区之上，照样被减力。
    /// 取值由 notes 贴墙 30 格扫描定：0／0.0005／0.001 三档交错都是 0 格，0.002 起涨到 13 格，
    /// 所以取能守住门的最大值 0.001 m（240 Hz 下相当于 0.24 m/s 的闭合速度阈）。
    public static var grabFadeGapFloor = 0.001
    /// 兜底夹持的最大趟数与每趟往回夹的比例。0.5 的六趟把位移夹到原来的 1.6%，
    /// 等价于「夹回子步起点」，而前几趟通常就够了（实测多数子步 1 到 2 趟即无新交叉）。
    public static var selfCCDPasses = 6
    public static var selfCCDClampStep = 0.5
    /// 诊断计数：连续碰撞检测本子步拦下多少次穿越、兜底夹持跑了多少趟。
    public static var diagnosticCCDHits = 0
    public static var diagnosticCCDClamps = 0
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
    /// `sharedNozzleExclusions`仅排除同一共享节点成员对的气嘴邻域（Q11）。
    public mutating func buildCandidates(balloons: [SoftBalloon], layers: [BalloonLayer],
                                         excluded: (Int, Int) -> Bool = { _, _ in false },
                                         sharedNozzleExclusions: SharedNozzleContactExclusions? = nil,
                                         skipLayers: Set<BalloonLayer> = [],
                                         frameDt: Double, materialInteriors: Bool = false,
                                         includeSelf: Bool = true) -> [ContactCandidate] {
        var out: [ContactCandidate] = []
        // The reused scratch buffers are worked on as locals and stored back at
        // the end; stores through `self` re-checked uniqueness on every write.
        var stamps = self.stamps, stamp = self.stamp, hits = self.hits
        var cellCounts = self.cellCounts, cellStart = self.cellStart, cellEdges = self.cellEdges
        self.stamps = []; self.hits = []; self.cellCounts = []; self.cellStart = []; self.cellEdges = []
        defer {
            self.stamps = stamps; self.stamp = stamp; self.hits = hits
            self.cellCounts = cellCounts; self.cellStart = cellStart; self.cellEdges = cellEdges
        }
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
        // Only these bodies can take their own edges as candidates (see the
        // self branch below); for every other body the hash query skips its own
        // run of each cell instead of visiting and then discarding it.
        let selfRows = balloons.map { b in
            includeSelf && selfCollisionEffective && !b.useCurrentNumericalEndpoint
                && (Self.materialRunResponseEnabled || b.runtimeBackend != .ownedProduction)
        }
        let positionsOf = balloons.map { $0.solverPositions }
        let nextOf = balloons.map { $0.nextVertex }
        let counts = balloons.map { $0.vertexCount }
        // A peer's holes are enclosed by its material, so another balloon can
        // only meet its outer loop (as in the material-interior rows below).
        // A hole edge in a near-band row became the nearest feature once a
        // compressed ring brought the hole within the band: the peer point was
        // pushed toward the hole and the hole edge back, vertex by vertex (the
        // jagged hole edge of a deeply pressed Donut, and the peer sinking into
        // its ring). Loop index per vertex, only for bodies that have holes.
        let peerLoopOf: [[Int]?] = balloons.map { $0.loopRanges.count > 1 ? $0.loopOfVertex : nil }
        // excluded(i, j) per body pair, asked once: 0 unknown, 1 excluded, 2 not.
        var excludedPair = [UInt8](repeating: 0, count: balloons.count * balloons.count)
        // The material-interior upgrade below replaces every near-edge list
        // for overlapping numerical point/body pairs with the full boundary.
        // For those pairs only, one exact near-edge hit proves row membership;
        // later hits cannot change the returned row. Keep ordinary/self rows intact.
        let bodyCount = balloons.count
        var completeBoundaryPairs = [Bool](repeating: false, count: materialInteriors ? bodyCount * bodyCount : 0)
        var completeBoundaryStamps = [Int32](repeating: 0, count: materialInteriors ? bodyCount : 0)
        // One immutable pose per candidate build. Reuse these host bounds in
        // the interior upgrade rather than querying them for every body pair.
        let materialBoxes = materialInteriors ? balloons.map { $0.solverBoundingBox } : []
        if materialInteriors {
            for bi in balloons.indices {
                for bj in balloons.indices where bj != bi {
                    if !balloons[bi].useCurrentNumericalEndpoint && !balloons[bj].useCurrentNumericalEndpoint { continue }
                    let a = materialBoxes[bi], b = materialBoxes[bj]
                    completeBoundaryPairs[bi * bodyCount + bj] = !(a.maxX < b.minX || a.minX > b.maxX || a.maxY < b.minY || a.minY > b.maxY)
                }
            }
        }
        for layer in BalloonLayer.allCases where !skipLayers.contains(layer) {
            let members = balloons.indices.filter { layers[$0] == layer && !skipped[$0] }
            if members.isEmpty { continue }
            if members.count == 1 && !selfRows[members[0]] { continue }
            // 1. 场景外接矩形与格长
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for bi in members {
                let bb = balloons[bi].solverBoundingBox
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
                cellCounts.withUnsafeMutableBufferPointer { counts in for i in 0...cellCount { counts[i] = 0 } }
            }
            // Each member edge's cell range, in member and edge order, computed once for both
            // passes. The counts, prefix sums and entries are written through buffers (as array
            // subscripts every store re-checked uniqueness and bounds); every index is in range by
            // construction: cells from the clamped cx/cy, entries from the prefix sums.
            var ranges: [(x0: Int32, x1: Int32, y0: Int32, y1: Int32)] = []
            ranges.reserveCapacity(members.reduce(0) { $0 + counts[$1] })
            var insertions = 0
            for bi in members {
                let b = balloons[bi]
                let r = capsuleRadius + marginEffective + speedMargin[bi]
                let n = b.vertexCount
                let pos = b.solverPositions
                let nxt = b.nextVertex
                for e in 0..<n {
                    let p = pos[e], q = pos[nxt[e]]
                    let x0 = cx(min(p.x, q.x) - r), x1 = cx(max(p.x, q.x) + r)
                    let y0 = cy(min(p.y, q.y) - r), y1 = cy(max(p.y, q.y) + r)
                    precondition(x0 <= x1 && y0 <= y1)
                    ranges.append((Int32(x0), Int32(x1), Int32(y0), Int32(y1)))
                    insertions += (x1 - x0 + 1) * (y1 - y0 + 1)
                }
            }
            cellCounts.withUnsafeMutableBufferPointer { cellCounts in
                for range in ranges {
                    for ix in Int(range.x0)...Int(range.x1) {
                        for iy in Int(range.y0)...Int(range.y1) { cellCounts[iy * nx + ix] += 1 }
                    }
                }
            }
            if cellEdges.count < insertions { cellEdges = [Int32](repeating: 0, count: insertions) }
            cellStart.withUnsafeMutableBufferPointer { cellStart in
            cellCounts.withUnsafeMutableBufferPointer { cellCounts in
            cellEdges.withUnsafeMutableBufferPointer { cellEdges in
                cellStart[0] = 0
                for i in 0..<cellCount { cellStart[i + 1] = cellStart[i] + cellCounts[i] }
                for i in 0..<cellCount { cellCounts[i] = cellStart[i] }  // 复用为写指针
                var k = 0
                for bi in members {
                    let base = offsets[bi]
                    for e in 0..<counts[bi] {
                        let range = ranges[k]; k += 1
                        let g = Int32(base + e)
                        for ix in Int(range.x0)...Int(range.x1) {
                            for iy in Int(range.y0)...Int(range.y1) {
                                let c = iy * nx + ix
                                cellEdges[Int(cellCounts[c])] = g
                                cellCounts[c] += 1
                            }
                        }
                    }
                }
            }}}
            // 3. 逐顶点查询（各气球位置数组先取到局部，避免每个元素访问都做类属性的动态独占检查）
            // The per-edge reads and stamp stores go through buffer pointers: as
            // array subscripts each compiled to out-of-line uniqueness/bounds
            // calls. Every index is in range by construction: cells come from the
            // clamped cx/cy, cell entries from the CSR prefix sums of `insertions`,
            // and entries are global edge numbers below totalEdges.
            precondition(stamps.count >= totalEdges && cellStart.count > cellCount && cellEdges.count >= insertions)
            let capsuleRadius = self.capsuleRadius, selfCapsuleRadius = self.selfCapsuleRadius
            let marginEffective = self.marginEffective
            /// The rows of the querying body `bi`, in vertex order. `stamps`, `completeBoundaryStamps`,
            /// `stamp` and `hits` are the caller's scratch; each pair's exclusion is asked once and
            /// kept in `excludedPair`.
            func queryRows(_ bi: Int, _ stamps: UnsafeMutableBufferPointer<Int32>,
                           _ completeBoundaryStamps: UnsafeMutableBufferPointer<Int32>, _ stamp: inout Int32,
                           _ hits: inout [(balloon: Int, edge: Int)], _ excludedPair: UnsafeMutableBufferPointer<UInt8>,
                           _ cellStart: UnsafeBufferPointer<Int32>, _ cellEdges: UnsafeBufferPointer<Int32>,
                           _ offsets: UnsafeBufferPointer<Int>, _ out: inout [ContactCandidate]) {
                let n = counts[bi]
                let qr = capsuleRadius + speedMargin[bi]
                let myPos = positionsOf[bi]
                for v in 0..<n {
                    let p = myPos[v]
                    stamp &+= 1
                    if stamp == Int32.max {
                        stamp = 1
                        for i in 0..<totalEdges { stamps[i] = 0 }
                        for i in completeBoundaryStamps.indices { completeBoundaryStamps[i] = 0 }
                    }
                    hits.removeAll(keepingCapacity: true)
                    let x0 = cx(p.x - qr), x1 = cx(p.x + qr)
                    let y0 = cy(p.y - qr), y1 = cy(p.y + qr)
                    for ix in x0...x1 {
                        for iy in y0...y1 {
                            let c = iy * nx + ix
                            let s = Int(cellStart[c]), e = Int(cellStart[c + 1])
                            if s == e { continue }
                            // CSR insertion traverses bodies and their edges in
                            // ascending global edge order, so every cell is sorted.
                            // Locate the querying body's contiguous run once and
                            // skip it without visiting each of its entries. All
                            // other entries retain exactly their original order.
                            var skipStart=e,skipEnd=e
                            if !selfRows[bi] && Int(cellEdges[s]) < offsets[bi + 1] && Int(cellEdges[e-1]) >= offsets[bi] {
                                var lo=s,hi=e
                                while lo<hi {
                                    let mid=lo+(hi-lo)/2
                                    if Int(cellEdges[mid]) < offsets[bi] {lo=mid+1} else {hi=mid}
                                }
                                skipStart=lo;hi=e
                                while lo<hi {
                                    let mid=lo+(hi-lo)/2
                                    if Int(cellEdges[mid]) < offsets[bi+1] {lo=mid+1} else {hi=mid}
                                }
                                skipEnd=lo
                            }
                            var k=s
                            while k<e {
                                if k==skipStart {k=skipEnd; if k==e {break}}
                                let g = Int(cellEdges[k]);k += 1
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
                                let completeBoundary = materialInteriors && completeBoundaryPairs[bi * bodyCount + ob]
                                if completeBoundary && completeBoundaryStamps[ob] == stamp { continue }
                                let edge = g - offsets[ob]
                                if ob == bi {
                                    // Reached only when selfRows[bi]: the numerical
                                    // endpoint route checks the real loop and repairs
                                    // actual crossings, so it does not inflate nearby,
                                    // valid folded arcs by the legacy swept/skin shell.
                                    let body = balloons[bi]
                                    // The common cross-loop solve owns this pair,
                                    // including owned bodies whose bridge flag is false.
                                    if body.mainCrossLoopContactEnabled,
                                       body.loopOfVertex[v] != body.loopOfVertex[edge] {continue}
                                    let dist = body.ringDistance(v, edge)
                                    if dist <= 3 { continue }
                                } else {
                                    let pair = bi * bodyCount + ob
                                    if excludedPair[pair] == 0 { excludedPair[pair] = excluded(bi, ob) ? 1 : 2 }
                                    if excludedPair[pair] == 1 { continue }
                                    if let loops = peerLoopOf[ob], loops[edge] != 0 { continue }
                                    if let ex = sharedNozzleExclusions, ex.sharesNode(bi, ob) {
                                        if ex.vertices[bi].contains(v) || ex.vertices[ob].contains(edge)
                                            || ex.vertices[ob].contains(nextOf[ob][edge]) { continue }
                                    }
                                }
                                let otherPos = positionsOf[ob]
                                let a = otherPos[edge], cpt = otherPos[nextOf[ob][edge]]
                                let q = PolygonMath.closestPoint(on: a, cpt, to: p)
                                let d = q.distance(to: p)
                                let rBand = (ob == bi ? Swift.max(capsuleRadius, selfCapsuleRadius) : capsuleRadius)
                                if d <= rBand + marginEffective + speedMargin[bi] + speedMargin[ob] {
                                    hits.append((ob, edge))
                                    if completeBoundary { completeBoundaryStamps[ob] = stamp }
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
            // Each querying body's rows depend only on the grid, the poses and the pair exclusions,
            // so with many bodies (`PhysicsWorld.parallelBodyStages`) every body is queried by a
            // worker with its own scratch, and the rows are joined in member order as before. The
            // exclusion of every member pair is asked first (the closures only read), so workers only
            // read that table. Self rows keep the serial query.
            if PhysicsWorld.parallelBodyStages && members.count >= Self.parallelCandidateQueryMinBodies
                && !members.contains(where: { selfRows[$0] }) {
                for bi in members {
                    for ob in members where ob != bi {
                        let pair = bi * bodyCount + ob
                        if excludedPair[pair] == 0 { excludedPair[pair] = excluded(bi, ob) ? 1 : 2 }
                    }
                }
                var rows = [[ContactCandidate]](repeating: [], count: members.count)
                let completeCount = completeBoundaryStamps.count
                rows.withUnsafeMutableBufferPointer { rowsBuffer in
                excludedPair.withUnsafeMutableBufferPointer { excludedBuffer in
                cellStart.withUnsafeBufferPointer { cellStart in
                cellEdges.withUnsafeBufferPointer { cellEdges in
                offsets.withUnsafeBufferPointer { offsets in
                    let rowsOut = rowsBuffer, excludedTable = excludedBuffer
                    DispatchQueue.concurrentPerform(iterations: members.count) { m in
                        var localStamps = [Int32](repeating: 0, count: totalEdges)
                        var localComplete = [Int32](repeating: 0, count: completeCount)
                        var localStamp: Int32 = 0
                        var localHits: [(balloon: Int, edge: Int)] = []
                        var bodyRows: [ContactCandidate] = []
                        localStamps.withUnsafeMutableBufferPointer { s in
                            localComplete.withUnsafeMutableBufferPointer { c in
                                queryRows(members[m], s, c, &localStamp, &localHits, excludedTable,
                                          cellStart, cellEdges, offsets, &bodyRows)
                            }
                        }
                        rowsOut[m] = bodyRows
                    }
                }}}}}
                for bodyRows in rows { out += bodyRows }
            } else {
                stamps.withUnsafeMutableBufferPointer { stamps in
                completeBoundaryStamps.withUnsafeMutableBufferPointer { completeBoundaryStamps in
                excludedPair.withUnsafeMutableBufferPointer { excludedPair in
                cellStart.withUnsafeBufferPointer { cellStart in
                cellEdges.withUnsafeBufferPointer { cellEdges in
                offsets.withUnsafeBufferPointer { offsets in
                    for bi in members {
                        queryRows(bi, stamps, completeBoundaryStamps, &stamp, &hits, excludedPair,
                                  cellStart, cellEdges, offsets, &out)
                    }
                }}}}}}
            }
        }
        if materialInteriors {
            // A current point already inside material may be arbitrarily far
            // from the near-surface hash band. Inspect overlapping body domains,
            // including clockwise holes, once; upgrade/add one point-body row.
            var domains:[Int:MaterialDomainIndex]=[:]
            // Exclusion membership and edge order depend only on the host, not
            // on which overlapping body is querying it during this build.
            var hostAllEdges:[Int:[Int]]=[:]
            var hostSharedEdges:[Int:[Int]]=[:]
            var index:[Int:Int]=[:]
            for (k,row) in out.enumerated() {
                index[(offsets[row.vertexBalloon]+row.vertex)*balloons.count+row.edgeBalloon]=k
            }
            for bi in balloons.indices where !skipped[bi] && !skipLayers.contains(layers[bi]) {
                let a=balloons[bi],positions=a.solverPositions
                for bj in balloons.indices where bj != bi && !skipped[bj] && layers[bi]==layers[bj] {
                    let pair = bi * bodyCount + bj
                    if excludedPair[pair] == 0 { excludedPair[pair] = excluded(bi, bj) ? 1 : 2 }
                    if excludedPair[pair] == 1 { continue }
                    let b=balloons[bj]
                    if !a.useCurrentNumericalEndpoint && !b.useCurrentNumericalEndpoint {continue}
                    let host=b.solverPositions,box=materialBoxes[bj]
                    if !completeBoundaryPairs[bi*bodyCount+bj] {continue}
                    // A peer's holes are enclosed by its material, so another balloon
                    // can only reach one by passing through it. Balloon contact uses
                    // the peer's outer loop: a point that tunnelled into a hole is
                    // pushed back out instead of being kept there.
                    let outer=b.loopRanges.first.map{$0.start..<($0.start+$0.count)} ?? 0..<b.vertexCount
                    let sharesNode = sharedNozzleExclusions?.sharesNode(bi, bj) == true
                    let edges:[Int]
                    if sharesNode {
                        if let cached=hostSharedEdges[bj] {edges=cached}
                        else {
                            edges=outer.filter {e in
                                guard let ex = sharedNozzleExclusions else { return true }
                                return !ex.vertices[bj].contains(e) && !ex.vertices[bj].contains(b.nextVertex[e])
                            }
                            hostSharedEdges[bj]=edges
                        }
                    } else {
                        if let cached=hostAllEdges[bj] {edges=cached}
                        else {
                            edges=Array(outer)
                            hostAllEdges[bj]=edges
                        }
                    }
                    if edges.isEmpty {continue}
                    if domains[bj]==nil {
                        let next=outer.count==b.vertexCount ? b.nextVertex
                            : b.nextVertex.indices.map{outer.contains($0) ? b.nextVertex[$0]:$0}
                        domains[bj]=MaterialDomainIndex(positions:host,next:next)
                    }
                    let domain=domains[bj]!
                    for v in 0..<a.vertexCount {
                        if sharesNode && sharedNozzleExclusions?.vertices[bi].contains(v)==true {continue}
                        let p=positions[v]
                        let key=(offsets[bi]+v)*balloons.count+bj
                        // A row initially outside may enter after another contact
                        // moves its host. Keep complete boundary data for all rows
                        // in this final numerical pass, not only initial interiors.
                        if let k=index[key] {out[k].edges=edges}
                        if p.x<box.minX || p.x>box.maxX || p.y<box.minY || p.y>box.maxY {continue}
                        if !domain.contains(p) {continue}
                        if let k=index[key] {out[k].edges=edges;out[k].materialInterior=true}
                        else {index[key]=out.count;out.append(ContactCandidate(vertexBalloon:bi,vertex:v,edgeBalloon:bj,edges:edges,materialInterior:true))}
                    }
                }
            }
        }
        return out
    }

    /// Invocation-local scanline organization of one immutable material pose.
    /// Buckets only exclude edges whose y interval cannot cross the query ray;
    /// the original oriented winding and boundary comparisons are unchanged.
    private struct MaterialDomainIndex {
        let positions:[Vector2],next:[Int]
        let low:Double,high:Double,scale:Double
        let buckets:[[Int]]
        let contactBuckets:[[Int]]?
        init(positions:[Vector2],next:[Int],includeContactSearch:Bool=false) {
            self.positions=positions;self.next=next
            var lo=Double.infinity,hi = -Double.infinity,finite=true
            for p in positions {
                finite = finite && p.x.isFinite && p.y.isFinite
                lo=min(lo,p.y);hi=max(hi,p.y)
            }
            let count=max(1,Int(Double(positions.count).squareRoot()))
            let step=Double(count)/(hi-lo)
            if !finite || !step.isFinite || step<=0 {
                // Preserve the original scan for a degenerate/nonfinite pose;
                // the existing final geometry checks still own its rejection.
                low=0;high=0;scale=0;buckets=[Array(positions.indices)]
                contactBuckets=nil
                return
            }
            low=lo;high=hi;scale=step
            var lists=Array(repeating:[Int](),count:count)
            var horizontal:[Int]=[]
            for i in positions.indices {
                let a=positions[i].y,b=positions[next[i]].y
                if a==b {
                    if includeContactSearch {horizontal.append(i)}
                    continue // Horizontal edges never change winding.
                }
                let first=max(0,min(count-1,Int((min(a,b)-lo)*step)))
                let last=max(0,min(count-1,Int((max(a,b)-lo)*step)))
                for bucket in first...last {lists[bucket].append(i)}
            }
            buckets=lists
            if includeContactSearch {
                // Winding keeps its existing horizontal-free lists. Contact
                // clearance needs horizontal edges too, particularly at floors.
                var changed=Array(repeating:false,count:count)
                for i in horizontal {
                    let bucket=max(0,min(count-1,Int((positions[i].y-lo)*step)))
                    lists[bucket].append(i);changed[bucket]=true
                }
                for bucket in lists.indices where changed[bucket] {lists[bucket].sort()}
                contactBuckets=lists
            } else {contactBuckets=nil}
        }
        func contains(_ p:Vector2)->Bool {windingNumber(p) != 0}
        func windingNumber(_ p:Vector2,edgeRange:Range<Int>?=nil)->Int {
            let edges:[Int]
            if scale>0 && p.y.isFinite {
                if p.y<low || p.y>high {return 0}
                let bucket=max(0,min(buckets.count-1,Int((p.y-low)*scale)))
                edges=buckets[bucket]
            } else {edges=Array(positions.indices)}
            var winding=0
            for i in edges {
                if let edgeRange,!edgeRange.contains(i) {continue}
                let a=positions[i],b=positions[next[i]],side=(b-a).cross(p-a)
                if a.y<=p.y {if b.y>p.y && side>0 {winding += 1}}
                else if b.y<=p.y && side<0 {winding -= 1}
            }
            return winding
        }
        /// Legal loop points only need a boundary hit inside the existing
        /// contact gap. Illegal points still request the complete nearest edge.
        /// The index is local to this frozen pose; no inter-round cache exists.
        func nearestBoundary(to p:Vector2,within radius:Double,excluding vertices:Set<Int>?=nil,
                             eligible:((Int)->Bool)?=nil)->(edge:Int,fraction:Double,point:Vector2,distance:Double)? {
            let edges:[Int]
            if radius.isFinite,scale>0,let contactBuckets {
                let lower=(p.y-radius).nextDown,upper=(p.y+radius).nextUp
                if upper<low || lower>high {return nil}
                let first=max(0,min(contactBuckets.count-1,Int((max(low,lower)-low)*scale)))
                let last=max(0,min(contactBuckets.count-1,Int((min(high,upper)-low)*scale)))
                if first==last {edges=contactBuckets[first]}
                else {
                    // A boundary edge may span several bins. Preserve original
                    // loop order, including exact-distance tie selection.
                    var unique=Set<Int>()
                    for bucket in first...last {unique.formUnion(contactBuckets[bucket])}
                    edges=unique.sorted()
                }
            } else {edges=Array(positions.indices)}
            var bestEdge = -1,bestFraction=0.0,bestPoint=Vector2.zero,bestDistance=radius
            for edge in edges {
                let a=positions[edge],b=positions[next[edge]]
                if radius.isFinite {
                    let dx=max(0,max(min(a.x,b.x).nextDown-p.x,p.x-max(a.x,b.x).nextUp))
                    if dx>radius {continue}
                }
                // Cheap geometric rejection precedes the read-only authored
                // pair qualification; candidate order and exact ties stay intact.
                if let eligible, !eligible(edge) {continue}
                if let vertices, vertices.contains(edge) || vertices.contains(next[edge]) {continue}
                let ab=b-a,l2=ab.lengthSquared
                if l2<1e-24 {continue}
                let t=min(max((p-a).dot(ab)/l2,0),1),q=a+ab*t,d=p.distance(to:q)
                if d<bestDistance {bestEdge=edge;bestFraction=t;bestPoint=q;bestDistance=d}
            }
            guard bestEdge>=0,bestDistance.isFinite else{return nil}
            return (bestEdge,bestFraction,bestPoint,bestDistance)
        }
    }

    /// Continuous material components, not a fixed number of tessellation
    /// edges, set the flexibility wavelength. Build once per contact stage.
    private struct MaterialContactSupport {
        var offset:[Double],length:[Double]
        var closed:[Bool]
    }
    private static func materialContactSupport(_ body:SoftBalloon)->MaterialContactSupport {
        let count=body.vertexCount,next=body.nextVertex,prev=body.prevVertex
        var result=MaterialContactSupport(offset:Array(repeating:0,count:count),
            length:Array(repeating:0,count:count),closed:Array(repeating:false,count:count))
        var visited=Array(repeating:false,count:count)
        for seed in 0..<count where !visited[seed] {
            let owner=body.edgeOwner[seed],loop=body.loopOfVertex[seed]
            var start=seed
            while body.edgeOwner[prev[start]]==owner && body.loopOfVertex[prev[start]]==loop {
                start=prev[start]
                if start==seed {break}
            }
            var edges:[Int]=[],length=0.0,e=start
            repeat {
                visited[e]=true;edges.append(e);result.offset[e]=length
                length += body.restEdgeLengths[e];e=next[e]
            } while e != start && body.edgeOwner[e]==owner && body.loopOfVertex[e]==loop
            for edge in edges {result.length[edge]=length;result.closed[edge]=(e==start)}
        }
        return result
    }

    /// C1 material support remains within one connected owner/loop component.
    /// Open component ends taper to the common bulk field rather than abruptly
    /// cutting a nonzero flex value at a shoulder, neck or mouth junction.
    private static func materialContactKernel(_ body:SoftBalloon,edge:Int,fraction:Double,support:MaterialContactSupport,masses:[Double],totalMass:Double)->NumericalKernel? {
        guard totalMass>0 else{return nil}
        let next=body.nextVertex,prev=body.prevVertex,rest=body.restEdgeLengths
        let e1=next[edge],length=rest[edge],owner=body.edgeOwner[edge]
        let componentLength=support.length[edge],closed=support.closed[edge]
        let radius=componentLength/(closed ? 2*Double.pi:2)
        guard radius>0,length>0 else {return NumericalKernel(values:[:],mean:0,inverseMass:1/totalMass)}
        var distances:[Int:Double]=[:],vertices:[Int]=[]
        func walk(_ first:Int,_ start:Double,_ forward:Bool) {
            var v=first,d=start,visited=Set<Int>()
            while d<radius && visited.insert(v).inserted {
                if distances[v]==nil {vertices.append(v)}
                distances[v]=min(distances[v] ?? Double.infinity,d)
                let travelEdge=forward ? v:prev[v]
                guard body.edgeOwner[travelEdge]==owner else {break}
                let w=forward ? next[v]:prev[v]
                guard body.loopOfVertex[w]==body.loopOfVertex[edge] else {break}
                d += rest[travelEdge];v=w
            }
        }
        walk(edge,fraction*length,false);walk(e1,(1-fraction)*length,true)
        var values:[Int:Double]=[:],peak=0.0
        for v in vertices {
            let d=distances[v]!
            let u=max(0,min(d/radius,1))
            let coordinate=body.edgeOwner[v]==owner ? support.offset[v]:componentLength
            let phase=max(0,min(coordinate/componentLength,1))
            let envelope=4*phase*(1-phase)
            let endTaper=closed ? 1:envelope*envelope
            let w=(1-u)*(1-u)*(1+2*u)*endTaper
            // Previous impulse normalization and the following mass division
            // cancel exactly: the displacement profile is simply w/peak.
            values[v]=w;peak=max(peak,w)
        }
        guard peak>0 else {return NumericalKernel(values:[:],mean:0,inverseMass:1/totalMass)}
        var mean=0.0
        // Stable material traversal, not per-process Dictionary enumeration.
        for v in vertices {
            let k=values[v]!/peak
            values[v]=k;mean += masses[v]*k/totalMass
        }
        return NumericalKernel(values:values,mean:mean,inverseMass:1/totalMass)
    }

    /// One external-contact invocation owns this scratch. Each kernel clears
    /// only its touched vertices; returned kernels own their sparse values.
    /// Two walk bits replace the two independent per-kernel visited Sets.
    private struct MaterialKernelScratch {
        var distances:[Double]=[],weights:[Double]=[]
        var walks:[UInt8]=[]
        var vertices:[Int]=[]
        mutating func prepare(_ count:Int) {
            for v in vertices {walks[v]=0}
            vertices.removeAll(keepingCapacity:true)
            if walks.count<count {
                let extra=count-walks.count
                distances.append(contentsOf:repeatElement(0.0,count:extra))
                weights.append(contentsOf:repeatElement(0.0,count:extra))
                walks.append(contentsOf:repeatElement(UInt8(0),count:extra))
            }
        }
    }

    // External bodypairs use dense temporary storage, with the same walk and
    // mass-mean order as the original constructor above. Both external and
    // same-body branches construct their profiles through this scratch path.
    private static func materialContactKernel(_ body:SoftBalloon,edge:Int,fraction:Double,
        support:MaterialContactSupport,masses:[Double],totalMass:Double,
        scratch:inout MaterialKernelScratch)->NumericalKernel? {
        guard totalMass>0 else{return nil}
        let next=body.nextVertex,prev=body.prevVertex,rest=body.restEdgeLengths
        let e1=next[edge],length=rest[edge],owner=body.edgeOwner[edge]
        let componentLength=support.length[edge],closed=support.closed[edge]
        let radius=componentLength/(closed ? 2*Double.pi:2)
        guard radius>0,length>0 else {return NumericalKernel(values:[:],mean:0,inverseMass:1/totalMass)}
        scratch.prepare(body.vertexCount)
        func walk(_ first:Int,_ start:Double,_ forward:Bool) {
            var v=first,d=start
            let bit:UInt8=forward ? 2:1
            while d<radius && scratch.walks[v]&bit==0 {
                let seen=scratch.walks[v]
                if seen==0 {
                    scratch.vertices.append(v)
                    scratch.distances[v]=min(Double.infinity,d)
                } else {scratch.distances[v]=min(scratch.distances[v],d)}
                scratch.walks[v]=seen|bit
                let travelEdge=forward ? v:prev[v]
                guard body.edgeOwner[travelEdge]==owner else {break}
                let w=forward ? next[v]:prev[v]
                guard body.loopOfVertex[w]==body.loopOfVertex[edge] else {break}
                d += rest[travelEdge];v=w
            }
        }
        walk(edge,fraction*length,false);walk(e1,(1-fraction)*length,true)
        var peak=0.0
        for v in scratch.vertices {
            let d=scratch.distances[v]
            let u=max(0,min(d/radius,1))
            let coordinate=body.edgeOwner[v]==owner ? support.offset[v]:componentLength
            let phase=max(0,min(coordinate/componentLength,1))
            let envelope=4*phase*(1-phase)
            let endTaper=closed ? 1:envelope*envelope
            let w=(1-u)*(1-u)*(1+2*u)*endTaper
            scratch.weights[v]=w;peak=max(peak,w)
        }
        guard peak>0 else {return NumericalKernel(values:[:],mean:0,inverseMass:1/totalMass)}
        var values:[Int:Double]=[:],mean=0.0
        values.reserveCapacity(scratch.vertices.count)
        for v in scratch.vertices {
            let k=scratch.weights[v]/peak
            values[v]=k;mean += masses[v]*k/totalMass
        }
        return NumericalKernel(values:values,mean:mean,inverseMass:1/totalMass)
    }

    // Refreshed by World at the existing early and final contact stages.
    // Global supports constrain translation; joint fields also honor the actual
    // static wall planes at each supported material vertex.
    var numericalTranslationEnabled:[Bool]=[]
    var numericalSupportNormals:[[Vector2]]=[]
    private struct NumericalKernel {
        let values:[Int:Double]
        let mean:Double
        let inverseMass:Double
        var wallSupportArc:Double=0
    }
    private struct NumericalMode {
        let base:Vector2
        let local:Vector2
        let kernel:[Int:Double]
        let physicalMobility:Double,effectiveMobility:Double
        let generalizedSample:Double
        // Optional explicit field for a jointly constructed response.
        var field:[Vector2]?=nil
        func at(_ v:Int)->Vector2 {
            if let field {return field[v]}
            return base+local*(kernel[v] ?? 0)
        }
    }
    private struct NumericalSample {
        let a:Int,b:Int,vertex:Int,edge:Int,fraction:Double
        let normal:Vector2,distance:Double
        let velocityEnabled:Bool,frictionCoefficient:Double
        var fieldOnly:Bool=false
        var invertedSelfRecovery:Bool=false
        var separationGap:Double?=nil
        // Same validated positive-layer event witness owns both its exact
        // unilateral row and the existing local response-field support.
        var positiveMaterialEventSupport:Bool=false
    }
    private struct NumericalFeature {
        let body:Int,edge:Int,fraction:Double
    }
    private struct NumericalBranch {
        let a:NumericalFeature,b:NumericalFeature,normal:Vector2,depth:Double
        let velocityEnabled:Bool,frictionCoefficient:Double
        let ka:NumericalKernel,kb:NumericalKernel,inverseMass:Double
        var fieldA:[Vector2],fieldB:[Vector2]
        var searchAmplitude:Double=0
        var unrestricted:Bool=false
    }
    // One mass-weighted separating coordinate for an existing finite surface
    // witness. This is a basis column, never an extra position/velocity write.
    private static func surfaceContactResponse(masses:[Double],vertex:Int,edge:Int,next:Int,
        fraction:Double,normal:Vector2)->(field:[Vector2],inverseMass:Double)? {
        guard masses.indices.contains(vertex),masses.indices.contains(edge),masses.indices.contains(next),
              vertex != edge,vertex != next,edge != next,
              fraction.isFinite,fraction>=0,fraction<=1,
              normal.x.isFinite,normal.y.isFinite,normal.lengthSquared>0 else{return nil}
        let mp=masses[vertex],ma=masses[edge],mb=masses[next]
        guard mp>0,ma>0,mb>0,mp.isFinite,ma.isFinite,mb.isFinite else{return nil}
        let wa=1-fraction,wb=fraction
        let inverseMass=normal.lengthSquared*(1/mp+wa*wa/ma+wb*wb/mb)
        guard inverseMass>0,inverseMass.isFinite else{return nil}
        var field=Array(repeating:Vector2.zero,count:masses.count)
        field[vertex]=normal*(1/(mp*inverseMass))
        field[edge]=normal*(-wa/(ma*inverseMass))
        field[next]=normal*(-wb/(mb*inverseMass))
        return (field,inverseMass)
    }

    private func numericalMode(_ k:NumericalKernel,body:Int,direction n:Vector2,sample:Double)->NumericalMode {
        // Candidate visual compliance, not a material law or user requirement.
        // Free-body translation carries the bulk response; flex has zero mass mean.
        let flex=0.25
        let canTranslate = !(body<numericalTranslationEnabled.count && !numericalTranslationEnabled[body])
        var g=canTranslate ? n:Vector2.zero
        if canTranslate && body<numericalSupportNormals.count {
            let supports=numericalSupportNormals[body]
            if !supports.allSatisfy({n.dot($0)>=0}) {
                // Exact projection onto the 2D unilateral support cone. If n
                // is outside, the closest feasible point is on a boundary ray
                // or at zero. No iterative clipping or reversed support force.
                g = .zero
                var bestDistance=n.lengthSquared
                for normal in supports {
                    var tangent=Vector2(x:-normal.y,y:normal.x)
                    let norm=tangent.lengthSquared
                    if norm==0 {continue}
                    var along=n.dot(tangent)
                    if along<0 {tangent = tangent * -1;along = -along}
                    if along==0 || !supports.allSatisfy({tangent.dot($0)>=0}) {continue}
                    let candidate=tangent*(along/norm)
                    let distance=(candidate-n).lengthSquared
                    if distance<bestDistance {g=candidate;bestDistance=distance}
                }
            }
        }
        // A local deformation is a generalized mode. Its contact force is
        // weighted by that SAME mode evaluated at the point/edge contact.
        // This gives flex mobility flex*h(contact)^2/mass, never a signed
        // h(contact) which could cancel another body's positive mobility.
        let mean=canTranslate ? k.mean:0
        let generalizedForce=sample-mean
        let local=n*(flex*generalizedForce*k.inverseMass)
        // Finite contact compliance is part of this main response, not a
        // displacement cap. A contact near a mode node must not demand an
        // unbounded generalized displacement to eliminate all depth at once.
        // 0.01 is an implementation candidate; ordinary free contact remains
        // almost rigid while constrained residuals relax over existing rounds.
        let compliance=0.01
        let physicalMobility=(max(0,g.dot(n))+flex*generalizedForce*generalizedForce*n.lengthSquared)*k.inverseMass
        let mobility=physicalMobility+compliance*k.inverseMass
        return NumericalMode(base:g*k.inverseMass-local*mean,
            local:local,kernel:k.values,physicalMobility:physicalMobility,effectiveMobility:mobility,generalizedSample:generalizedForce)
    }
    /// The tessellation samples geometry, not independent full-strength springs.
    /// Coalesce connected material contact runs before constructing wide fields.
    private mutating func commitNumericalSamples(_ samples:[NumericalSample],balloons:[SoftBalloon],
        positions:[[Vector2]],previous:[[Vector2]]?,masses:[[Double]],totals:[Double],
        supports:[MaterialContactSupport],externalClosurePairs:[(Int,Int)]=[],
        closureExcludedVertices:SharedNozzleContactExclusions?=nil,staticWindowSides:StaticWindowSides=[],
        currentLegalContacts:[NumericalSample]=[],desiredPositions:[[Vector2]]?=nil,
        inputPreparationMS:Double=0,preparedPose:PreparedMaterialPose?=nil) {
        let measureStages=Self.measureContactStages && desiredPositions != nil
        var stageTime=measureStages ? ProcessInfo.processInfo.systemUptime:0
        var stageCostMS:[String:Double]=measureStages ? ["inputPreparation":inputPreparationMS]:[:]
        func finishStage(_ name:String) {
            if !measureStages {return}
            let now=ProcessInfo.processInfo.systemUptime
            stageCostMS[name,default:0] += (now-stageTime)*1000
            stageTime=now
        }
        guard !samples.isEmpty || !staticWindowSides.isEmpty || desiredPositions != nil else{return}
        // The accepted pose owns feasibility. Prepared material/integration is
        // an absolute target, never a second already-committed displacement.
        let desiredDelta:[[Vector2]]?=desiredPositions.map { desired in
            positions.indices.map { bi in positions[bi].indices.map { v in desired[bi][v]-positions[bi][v] } }
        }
        struct Site {
            let a:NumericalFeature,b:NumericalFeature,n:Vector2,depth:Double,weight:Double
            let velocity:Bool,friction:Double
            var fieldOnly:Bool=false
        }
        struct Observation {
            let a:NumericalFeature,b:NumericalFeature,n:Vector2,depth:Double,weight:Double
            let velocity:Bool
            var hardGap:Bool=false
            var staticBoundary:Bool=false
        }
        var observations:[Observation]=[]
        let edgeDomainObservationCount=0
        struct Key:Hashable {let a:Int,b:Int,loopA:Int,loopB:Int,ownerA:Int,ownerB:Int}
        var buckets:[Key:[Site]]=[:],order:[Key]=[]
        let fieldSamples=samples
        for r in fieldSamples {
            var a=NumericalFeature(body:r.a,edge:r.vertex,fraction:0)
            var b=NumericalFeature(body:r.b,edge:r.edge,fraction:r.fraction),n=r.normal
            if a.body>b.body || (a.body==b.body && balloons[a.body].loopOfVertex[a.edge]>balloons[b.body].loopOfVertex[b.edge]) {
                swap(&a,&b);n=n * -1
            }
            let body=balloons[r.a]
            let arc=0.5*(body.restEdgeLengths[body.prevVertex[r.vertex]]+body.restEdgeLengths[r.vertex])
            let weight=arc*max(0,r.distance)
            guard weight>0,weight.isFinite else{continue}
            let key=Key(a:a.body,b:b.body,loopA:balloons[a.body].loopOfVertex[a.edge],
                loopB:balloons[b.body].loopOfVertex[b.edge],ownerA:balloons[a.body].edgeOwner[a.edge],
                ownerB:balloons[b.body].edgeOwner[b.edge])
            if buckets[key]==nil {order.append(key)}
            buckets[key,default:[]].append(Site(a:a,b:b,n:n,depth:r.distance,weight:weight,
                velocity:r.velocityEnabled,friction:r.frictionCoefficient,fieldOnly:r.fieldOnly))
        }
        let gap=min(capsuleRadius,0.00005)
        let wallNormals=balloons.indices.map { bi in positions[bi].map { point in
            balloons[bi].currentNumericalEndpointWallPlanes.compactMap { plane -> Vector2? in
                let length=plane.normal.length
                return length>0 && point.dot(plane.normal)-plane.offset<=gap*length ? plane.normal:nil
            }
        }}
        func sample(_ values:[Vector2],_ f:NumericalFeature)->Vector2 {
            values[f.edge]*(1-f.fraction)+values[balloons[f.body].nextVertex[f.edge]]*f.fraction
        }
        func kernelSample(_ k:NumericalKernel,_ f:NumericalFeature)->Double {
            (k.values[f.edge] ?? 0)*(1-f.fraction)+(k.values[balloons[f.body].nextVertex[f.edge]] ?? 0)*f.fraction
        }
        // Weighted centers move continuously along the author material, including
        // a closed-loop seam. They are not the changing deepest sample identity.
        func center(_ sites:[Site],_ ids:[Int],_ firstSide:Bool)->NumericalFeature {
            let seed=firstSide ? sites[ids[0]].a:sites[ids[0]].b
            let body=balloons[seed.body],support=supports[seed.body]
            let length=support.length[seed.edge],closed=support.closed[seed.edge]
            var sum=0.0,linear=0.0,sine=0.0,cosine=0.0
            for i in ids {
                let site=sites[i],f=firstSide ? site.a:site.b
                let coordinate=support.offset[f.edge]+f.fraction*body.restEdgeLengths[f.edge]
                sum += site.weight;linear += site.weight*coordinate
                if closed && length>0 {
                    let phase=2*Double.pi*coordinate/length
                    sine += site.weight*sin(phase);cosine += site.weight*cos(phase)
                }
            }
            var coordinate=linear/sum
            if closed && length>0 {
                var phase=atan2(sine,cosine)
                if phase<0 {phase += 2*Double.pi}
                coordinate=phase*length/(2*Double.pi)
            }
            var e=seed.edge
            // materialContactSupport assigns exact offset 0 to the first edge
            // of each owner component, including one seed of a closed loop.
            // Following prev within that component therefore reaches 0 before
            // crossing an owner boundary or completing a second circuit.
            while support.offset[e]>0 {e=body.prevVertex[e]}
            let start=e
            while support.offset[e]+body.restEdgeLengths[e]<coordinate {
                let next=body.nextVertex[e]
                if next==start || body.edgeOwner[next] != body.edgeOwner[seed.edge] {break}
                e=next
            }
            let rest=body.restEdgeLengths[e]
            return NumericalFeature(body:seed.body,edge:e,
                fraction:rest>0 ? min(1,max(0,(coordinate-support.offset[e])/rest)):0)
        }
        // Every field is feasible at its actually supported vertices. Positive
        // joint amplitudes never reverse a support projection. Self contact uses
        // the combined zero-mean profile, not two body translations.
        func fields(_ a:NumericalFeature,_ b:NumericalFeature,_ n:Vector2,
                    _ ka:NumericalKernel,_ kb:NumericalKernel)->([Vector2],[Vector2]) {
            let inverseMass=ka.inverseMass+(a.body==b.body ? 0:kb.inverseMass)
            if a.body==b.body {
                let mean=ka.mean-kb.mean
                let field=positions[a.body].indices.map { v in
                    let h=(ka.values[v] ?? 0)-(kb.values[v] ?? 0)-mean
                    return Self.projectContactDirection(n*h,onto:wallNormals[a.body][v])
                }
                let force=(sample(field,a)-sample(field,b)).dot(n)
                // No separating virtual work means this branch contributes no
                // own field; its constraint can still be served by other fields.
                let scale=0.25*max(0,force)
                return (field.map{$0*scale},[])
            }
            let ma=numericalMode(ka,body:a.body,direction:n,sample:kernelSample(ka,a))
            let mb=numericalMode(kb,body:b.body,direction:n * -1,sample:kernelSample(kb,b))
            let fa=positions[a.body].indices.map {
                Self.projectContactDirection(ma.at($0),onto:wallNormals[a.body][$0])*(1/inverseMass)
            }
            let fb=positions[b.body].indices.map {
                Self.projectContactDirection(mb.at($0),onto:wallNormals[b.body][$0])*(1/inverseMass)
            }
            return (fa,fb)
        }
        // Late overlap needs local shape freedom, not one amplitude for a whole
        // contact run. Early impact/friction retains the existing coarse basis.
        let rawMaterialFields = !samples.contains(where:{$0.velocityEnabled})
        // Isolated late-response trial. Early impact/friction retains its old path.
        let runResponse = rawMaterialFields && Self.materialRunResponseEnabled
        // A run is connected on BOTH material sides. Use sampling-cell
        // intervals, not edge-number equality: the coarser side sets the
        // normalized cell width, so unequal tessellations may skip fine edges.
        // Current compressed geometry and penetration depth must not bridge
        // distant material arcs into a single whole-loop translation plateau.
        var materialCoordinate=positions.map{Array(repeating:0.0,count:$0.count)}
        var materialCellWidth=materialCoordinate
        if runResponse {
            for (bi,body) in balloons.enumerated() {
                for loop in body.loopRanges {
                    let ids=loop.start..<(loop.start+loop.count)
                    let length=ids.reduce(0.0){$0+body.restEdgeLengths[$1]}
                    guard length>0 else{continue}
                    var offset=0.0
                    for v in ids {
                        materialCoordinate[bi][v]=offset/length
                        materialCellWidth[bi][v]=body.restEdgeLengths[v]/length
                        offset += body.restEdgeLengths[v]
                    }
                }
            }
        }
        func pairedMaterialNeighbors(_ x:Site,_ y:Site)->Bool {
            if !runResponse {
                let body=balloons[x.a.body],e=x.a.edge
                return y.a.edge==e || y.a.edge==body.prevVertex[e] || y.a.edge==body.nextVertex[e]
            }
            let rx=max(materialCellWidth[x.a.body][x.a.edge],materialCellWidth[x.b.body][x.b.edge])
            let ry=max(materialCellWidth[y.a.body][y.a.edge],materialCellWidth[y.b.body][y.b.edge])
            for (a,b) in [(x.a,y.a),(x.b,y.b)] {
                guard a.body==b.body,
                    balloons[a.body].loopOfVertex[a.edge]==balloons[b.body].loopOfVertex[b.edge] else{return false}
                let u=materialCoordinate[a.body][a.edge]+a.fraction*materialCellWidth[a.body][a.edge]
                let v=materialCoordinate[b.body][b.edge]+b.fraction*materialCellWidth[b.body][b.edge]
                let distance=abs(u-v)
                if min(distance,1-distance)>rx+ry {return false}
            }
            return true
        }
        // A support is exact at its touching vertices, but its effect on a
        // material field must not jump at the next non-touching vertex. Build
        // cyclic rest-arc distances once, shared by all late run fields.
        var wallSupportDistance=positions.map{Array(repeating:Double.infinity,count:$0.count)}
        var wallLoopNormals=balloons.map{body in body.loopRanges.map{_ in [Vector2]()}}
        if runResponse {
            for bi in balloons.indices {
                let body=balloons[bi]
                for (li,loop) in body.loopRanges.enumerated() {
                    let ids=Array(loop.start..<(loop.start+loop.count))
                    guard !ids.isEmpty else{continue}
                    for v in ids where !wallNormals[bi][v].isEmpty {
                        wallSupportDistance[bi][v]=0
                        for normal in wallNormals[bi][v] where !wallLoopNormals[bi][li].contains(normal) {
                            wallLoopNormals[bi][li].append(normal)
                        }
                    }
                    guard !wallLoopNormals[bi][li].isEmpty else{continue}
                    // Two cyclic sweeps carry the nearest support across the seam.
                    for _ in 0..<2 {
                        for j in ids.indices {
                            let v=ids[j],p=ids[(j+ids.count-1)%ids.count]
                            wallSupportDistance[bi][v]=min(wallSupportDistance[bi][v],wallSupportDistance[bi][p]+body.restEdgeLengths[p])
                        }
                        for j in ids.indices.reversed() {
                            let v=ids[j],q=ids[(j+1)%ids.count]
                            wallSupportDistance[bi][v]=min(wallSupportDistance[bi][v],wallSupportDistance[bi][q]+body.restEdgeLengths[v])
                        }
                    }
                }
            }
        }
        // A plateau over the actual contact arc, with a C1 skirt along the same
        // real loop. No owner-length lobe or global negative mean compensation.
        func runKernel(_ sites:[Site],_ members:[Int],_ firstSide:Bool)->NumericalKernel? {
            let seed=firstSide ? sites[members[0]].a:sites[members[0]].b
            let body=balloons[seed.body],loop=body.loopRanges[body.loopOfVertex[seed.edge]]
            guard totals[seed.body]>0 else{return nil}
            let ids=Array(loop.start..<(loop.start+loop.count))
            var offset=[Double](repeating:0,count:body.vertexCount),length=0.0
            for v in ids {offset[v]=length;length += body.restEdgeLengths[v]}
            guard length>0 else{return nil}
            let origin=offset[seed.edge]+seed.fraction*body.restEdgeLengths[seed.edge]
            func relative(_ x:Double)->Double {
                var d=x-origin
                if d>length*0.5 {d -= length}
                if d < -length*0.5 {d += length}
                return d
            }
            var low=0.0,high=0.0,depth=0.0
            for i in members {
                let f=firstSide ? sites[i].a:sites[i].b
                let d=relative(offset[f.edge]+f.fraction*body.restEdgeLengths[f.edge])
                // An interpolated edge contact needs both endpoint weights at
                // one, even when its clearance is much shorter than that edge.
                let first=d-f.fraction*body.restEdgeLengths[f.edge]
                let last=f.fraction>0 ? d+(1-f.fraction)*body.restEdgeLengths[f.edge]:d
                low=min(low,first);high=max(high,last);depth=max(depth,sites[i].depth)
            }
            let radius=length/(2*Double.pi)
            let skirt=min(radius,max(0.5*(high-low),(radius*depth).squareRoot()))
            guard skirt>0 else{return nil}
            var values:[Int:Double]=[:]
            for v in ids {
                let x=relative(offset[v])
                // Compare periodic copies too when the skirt crosses the loop seam.
                var distance=Double.infinity
                for d in [x-length,x,x+length] {distance=min(distance,max(0,max(low-d,d-high)))}
                if distance>=skirt {continue}
                let t=distance/skirt
                values[v]=(1-t)*(1-t)*(1+2*t)
            }
            return NumericalKernel(values:values,mean:0,inverseMass:1/totals[seed.body],wallSupportArc:skirt)
        }
        func wallSupported(_ d:Vector2,_ bi:Int,_ v:Int,_ skirt:Double)->Vector2 {
            let normals=wallLoopNormals[bi][balloons[bi].loopOfVertex[v]]
            if normals.isEmpty {return d}
            let t=min(1,wallSupportDistance[bi][v]/skirt)
            if t>=1 {return d}
            let supported=Self.projectContactDirection(d,onto:normals)
            let release=t*t*(3-2*t)
            return supported+(d-supported)*release
        }
        func wallTangentSupported(_ d:Vector2,_ bi:Int,_ v:Int,_ skirt:Double)->Vector2 {
            let normals=wallLoopNormals[bi][balloons[bi].loopOfVertex[v]]
            if normals.isEmpty {return d}
            let t=min(1,wallSupportDistance[bi][v]/skirt)
            if t>=1 {return d}
            // A signed coordinate must be wall-admissible in BOTH directions.
            // Project onto the common wall tangent, not a unilateral cone.
            let first=normals[0],norm=first.lengthSquared
            var tangent=d-first*(d.dot(first)/norm)
            for other in normals.dropFirst() {
                let cross=first.x*other.y-first.y*other.x
                if cross*cross>64*Double.ulpOfOne*norm*other.lengthSquared {tangent = .zero;break}
            }
            let release=t*t*(3-2*t)
            return tangent+(d-tangent)*release
        }
        var branches:[NumericalBranch]=[],scratch=MaterialKernelScratch()
        if rawMaterialFields {branches.reserveCapacity(samples.count)}
        for key in order {
            let sites=buckets[key]!
            var parent=Array(sites.indices)
            func root(_ i:Int)->Int {var j=i;while parent[j] != j {j=parent[j]};return j}
            // Opposite normals never join across a thin compressed fold.
            for i in sites.indices {
                for j in 0..<i where sites[i].n.dot(sites[j].n)>0 && pairedMaterialNeighbors(sites[i],sites[j]) {
                    let x=root(i),y=root(j)
                    if x != y {parent[max(x,y)]=min(x,y)}
                }
            }
            var components:[Int:[Int]]=[:]
            for i in sites.indices {components[root(i),default:[]].append(i)}
            for id in components.keys.sorted() {
                let members=components[id]!
                let firstField=branches.count
                // Each real late sample supplies its own continuous material
                // field; fields still act jointly on both bodies and every row.
                // Reuse the one kernel scratch and existing wall projections.
                for fieldIndex in 0..<((rawMaterialFields && !runResponse) ? members.count:1) {
                let site=sites[members[fieldIndex]]
                let a=(rawMaterialFields && !runResponse) ? site.a:center(sites,members,true)
                let b=(rawMaterialFields && !runResponse) ? site.b:center(sites,members,false)
                var n=site.n,depth=site.depth,velocity=site.velocity,friction=site.friction
                if !rawMaterialFields || runResponse {
                    var sum=Vector2.zero
                    depth=0;velocity=false;friction=0
                    for i in members {
                        sum += sites[i].n*sites[i].weight;depth=max(depth,sites[i].depth)
                        velocity = velocity || sites[i].velocity;friction=max(friction,sites[i].friction)
                    }
                    n=sum.normalized(or:sites[members[0]].n)
                }
                let ka:NumericalKernel,kb:NumericalKernel
                if runResponse {
                    guard let x=runKernel(sites,members,true),let y=runKernel(sites,members,false) else{continue}
                    ka=x;kb=y
                } else {
                    guard let x=Self.materialContactKernel(balloons[a.body],edge:a.edge,fraction:a.fraction,
                        support:supports[a.body],masses:masses[a.body],totalMass:totals[a.body],scratch:&scratch),
                          let y=Self.materialContactKernel(balloons[b.body],edge:b.edge,fraction:b.fraction,
                        support:supports[b.body],masses:masses[b.body],totalMass:totals[b.body],scratch:&scratch) else{continue}
                    ka=x;kb=y
                }
                let inverseMass=ka.inverseMass+(a.body==b.body ? 0:kb.inverseMass)
                guard inverseMass>0,inverseMass.isFinite else{continue}
                if runResponse {
                    let localA=ka,localB=kb
                    // One separating response for each side of the continuous
                    // run, not independent +/- Cartesian motion of tiny patches.
                    // Reuse the established translation/flex balance. The local
                    // run kernels have zero stored mean: no remote reverse lobe.
                    for side in 0..<2 {
                        let bi=side==0 ? a.body:b.body,kernel=side==0 ? localA:localB
                        let direction=side==0 ? n:n * -1
                        let feature=side==0 ? a:b
                        let mode=numericalMode(kernel,body:bi,direction:direction,sample:kernelSample(kernel,feature))
                        let field=positions[bi].indices.map {v in
                            let d=a.body==b.body ? mode.local*(kernel.values[v] ?? 0):mode.at(v)
                            return wallSupported(d,bi,v,kernel.wallSupportArc)
                        }
                        if field.allSatisfy({$0 == .zero}) {continue}
                        let fa=(side==0 || a.body==b.body) ? field:positions[a.body].map{_ in Vector2.zero}
                        let fb=a.body==b.body ? []:(side==1 ? field:positions[b.body].map{_ in Vector2.zero})
                        let own=(sample(fa,a)-(a.body==b.body ? sample(fa,b):sample(fb,b))).dot(n)
                        if !(own>0) {continue}
                        branches.append(NumericalBranch(a:a,b:b,normal:n,depth:depth,velocityEnabled:false,
                            frictionCoefficient:0,ka:localA,kb:localB,inverseMass:inverseMass,fieldA:fa,fieldB:fb))
                    }
                    continue
                }
                let (fa,fb)=fields(a,b,n,ka,kb)
                branches.append(NumericalBranch(a:a,b:b,normal:n,depth:depth,velocityEnabled:velocity,
                    frictionCoefficient:friction,ka:ka,kb:kb,inverseMass:inverseMass,fieldA:fa,fieldB:fb))
                }
                guard branches.count>firstField else{continue}
                // Keep original run-level rest-arc weights: adding field columns
                // must not multiply a contact patch's force by its sample count.
                let arcTotal=members.reduce(0.0){$0+sites[$1].weight/sites[$1].depth}
                for i in members {
                    let site=sites[i]
                    if site.fieldOnly {continue}
                    observations.append(Observation(a:site.a,b:site.b,n:site.n,depth:site.depth,
                        weight:(site.weight/site.depth)/arcTotal,velocity:site.velocity))
                }
            }
        }
        if runResponse && desiredPositions == nil {
            // Prepared-target mode replaces these fields below; do not build
            // local supplements that cannot reach its observations or solve.
            // Keep the existing separating/translation fields. Supply only the
            // missing LOCAL 2D freedom on each actual continuous contact run.
            // Merge owner seams for this supplement, never one field per sample.
            var localBuckets:[Key:[Site]]=[:],localOrder:[Key]=[]
            for key in order {
                let merged=Key(a:key.a,b:key.b,loopA:key.loopA,loopB:key.loopB,ownerA:0,ownerB:0)
                if localBuckets[merged]==nil {localOrder.append(merged)}
                localBuckets[merged,default:[]].append(contentsOf:buckets[key]!)
            }
            for key in localOrder {
                let sites=localBuckets[key]!
                var parent=Array(sites.indices)
                func root(_ i:Int)->Int {
                    var q=i
                    while parent[q] != q {q=parent[q]}
                    return q
                }
                for i in sites.indices {
                    for j in 0..<i where sites[i].n.dot(sites[j].n)>0 && pairedMaterialNeighbors(sites[i],sites[j]) {
                        let x=root(i),y=root(j)
                        if x != y {parent[max(x,y)]=min(x,y)}
                    }
                }
                var groups:[Int:[Int]]=[:]
                for i in sites.indices {groups[root(i),default:[]].append(i)}
                for id in groups.keys.sorted() {
                    let members=groups[id]!,a=center(sites,members,true),b=center(sites,members,false)
                    guard let ka=runKernel(sites,members,true),let kb=runKernel(sites,members,false) else{continue}
                    var normal=Vector2.zero,depth=0.0
                    for i in members {normal += sites[i].n*sites[i].weight;depth=max(depth,sites[i].depth)}
                    normal=normal.normalized(or:sites[members[0]].n)
                    let inverseMass=ka.inverseMass+(a.body==b.body ? 0:kb.inverseMass)
                    for side in 0..<2 {
                        let bi=side==0 ? a.body:b.body,kernel=side==0 ? ka:kb
                        let scale=0.25*kernel.inverseMass
                        for direction in [Vector2(x:1,y:0),Vector2(x:0,y:1)] {
                            let field=positions[bi].indices.map {v in
                                wallTangentSupported(direction*(scale*(kernel.values[v] ?? 0)),bi,v,kernel.wallSupportArc)
                            }
                            if field.allSatisfy({$0 == .zero}) {continue}
                            let fa=(side==0 || a.body==b.body) ? field:positions[a.body].map{_ in Vector2.zero}
                            let fb=a.body==b.body ? []:(side==1 ? field:positions[b.body].map{_ in Vector2.zero})
                            // The supplement can be tangent/reverse at its seed;
                            // every actual observation still constrains it jointly.
                            branches.append(NumericalBranch(a:a,b:b,normal:normal,depth:depth,velocityEnabled:false,
                                frictionCoefficient:0,ka:ka,kb:kb,inverseMass:inverseMass,fieldA:fa,fieldB:fb,
                                searchAmplitude:depth/scale,unrestricted:true))
                        }
                    }
                }
            }
        }
        var preparedStaticResponses:[NumericalBranch]=[]
        var deferredStaticSides:[Int]=[]
        if runResponse && !staticWindowSides.isEmpty {
            // Already legal sides are bounds only. Actual intrusions supply
            // finite continuous run fields, even without any balloon contact.
            struct WindowKey:Hashable {
                let body:Int,loop:Int,nx:Double,ny:Double,offset:Double
            }
            var groups:[WindowKey:[Site]]=[:],windowOrder:[WindowKey]=[]
            var groupedVertices:[WindowKey:Set<Int>]=[:]
            for rowIndex in staticWindowSides.indices {
                let plane=staticWindowSides.plane(at:rowIndex)
                let bi=plane.bodyIndex,v=staticWindowSides.vertex(at:rowIndex),body=balloons[bi]
                if !(plane.length>0) {continue}
                let n=plane.unitNormal,offset=plane.unitOffset
                let demand=offset-positions[bi][v].dot(n)
                let desiredDemand=desiredPositions.map{offset-$0[bi][v].dot(n)} ?? demand
                // The response solve owns actual and intended near contact.
                // A plane safely outside both poses need not carry a Newton
                // slack/dual: the same final direction event owns first arrival.
                if desiredPositions != nil && demand < -capsuleRadius && desiredDemand < -capsuleRadius {
                    deferredStaticSides.append(rowIndex)
                    continue
                }
                let a=NumericalFeature(body:bi,edge:v,fraction:0)
                // Positive recovery stays the same soft primary responsibility;
                // its companion hard row prevents further intrusion from x=0.
                observations.append(Observation(a:a,b:a,n:n,depth:min(0,demand),
                    weight:0,velocity:false,hardGap:true,staticBoundary:true))
                if desiredPositions != nil {
                    if demand>0 {
                        observations.append(Observation(a:a,b:a,n:n,depth:demand,
                            weight:1,velocity:false,staticBoundary:true))
                    }
                }
                let seedDepth=max(demand,desiredDemand)
                if seedDepth<=0 {continue}
                let arc=0.5*(body.restEdgeLengths[body.prevVertex[v]]+body.restEdgeLengths[v])
                let responseOffset=desiredPositions != nil ? plane.unitResponseOffset:plane.unitOffset
                let key=WindowKey(body:bi,loop:body.loopOfVertex[v],nx:n.x,ny:n.y,offset:responseOffset)
                if !groupedVertices[key,default:[]].insert(v).inserted {continue}
                if groups[key]==nil {windowOrder.append(key)}
                groups[key,default:[]].append(Site(a:a,b:a,n:n,depth:seedDepth,
                    weight:arc*seedDepth,velocity:false,friction:0))
            }
            for key in windowOrder {
                let sites=groups[key]!,body=balloons[key.body]
                let byVertex=Dictionary(uniqueKeysWithValues:sites.indices.map{(sites[$0].a.edge,$0)})
                var remaining=Set(sites.indices)
                for seed in sites.indices where remaining.contains(seed) {
                    var members=[seed],cursor=0
                    remaining.remove(seed)
                    while cursor<members.count {
                        let v=sites[members[cursor]].a.edge;cursor += 1
                        for near in [body.prevVertex[v],body.nextVertex[v]] {
                            if let j=byVertex[near],remaining.remove(j) != nil {members.append(j)}
                        }
                    }
                    guard let kernel=runKernel(sites,members,true) else{continue}
                    let a=sites[seed].a,n=sites[seed].n
                    let demand=members.map{sites[$0].depth}.max() ?? 0
                    if desiredPositions != nil {
                        // Prepared motion may require local retreat from a wall
                        // while the remote contour is already against another.
                        // Keep one continuous normal response for this real arc;
                        // static walls do not require a rigid contact platform.
                        let field=positions[key.body].indices.map {n*(kernel.values[$0] ?? 0)}
                        preparedStaticResponses.append(NumericalBranch(a:a,b:a,normal:n,depth:demand,
                            velocityEnabled:false,frictionCoefficient:0,ka:kernel,kb:kernel,
                            inverseMass:kernel.inverseMass,fieldA:field,fieldB:[],unrestricted:true))
                        continue
                    }
                    let scale=0.25*kernel.inverseMass
                    let mode=numericalMode(kernel,body:key.body,direction:n,sample:kernelSample(kernel,a))
                    let outward=positions[key.body].indices.map{v in
                        wallSupported(mode.at(v),key.body,v,kernel.wallSupportArc)
                    }
                    // Keep a one-sided outward mode: signed wall tangents alone
                    // cannot detach from a real display-wall support.
                    if !outward.allSatisfy({$0 == .zero}) {
                        branches.append(NumericalBranch(a:a,b:a,normal:n,depth:demand,velocityEnabled:false,
                            frictionCoefficient:0,ka:kernel,kb:kernel,inverseMass:kernel.inverseMass,
                            fieldA:outward,fieldB:[],searchAmplitude:demand/scale))
                    }
                    for direction in [Vector2(x:1,y:0),Vector2(x:0,y:1)] {
                        let field=positions[key.body].indices.map{v in
                            wallTangentSupported(direction*(scale*(kernel.values[v] ?? 0)),key.body,v,kernel.wallSupportArc)
                        }
                        if field.allSatisfy({$0 == .zero}) {continue}
                        branches.append(NumericalBranch(a:a,b:a,normal:n,depth:demand,velocityEnabled:false,
                            frictionCoefficient:0,ka:kernel,kb:kernel,inverseMass:kernel.inverseMass,
                            fieldA:field,fieldB:[],searchAmplitude:demand/scale,unrestricted:true))
                    }
                    let arcTotal=members.reduce(0.0){$0+sites[$1].weight/sites[$1].depth}
                    for i in members {
                        let site=sites[i]
                        let actualDepth=key.offset-positions[key.body][site.a.edge].dot(site.n)
                        if actualDepth<=0 {continue}
                        observations.append(Observation(a:site.a,b:site.a,n:site.n,depth:actualDepth,
                            weight:(site.weight/site.depth)/arcTotal,velocity:false,staticBoundary:true))
                    }
                }
            }
        }
        guard !branches.isEmpty || desiredDelta != nil else{return}
        var materialResponseFilteredBodies:[Int]=[],materialResponseFailures:[String]=[]
        if runResponse && desiredPositions == nil {
            // Contact uses the SAME closed-ring material response as shape
            // preparation. Filter the basis before ANY contact/area Gram or C
            // assembly, not the solved pose after its wall/gap constraints.
            // Reuse each body's existing factor for the batch of live fields.
            for (bi,body) in balloons.enumerated() {
                var columns:[Int]=[],inputs:[[Vector2]]=[]
                for i in branches.indices {
                    let branch=branches[i]
                    let field:[Vector2]
                    if branch.a.body==bi {field=branch.fieldA}
                    else if branch.b.body==bi {field=branch.fieldB}
                    else {continue}
                    if field.allSatisfy({$0 == .zero}) {continue}
                    columns.append(i);inputs.append(field)
                }
                if inputs.isEmpty {continue}
                let response=body.materialContactResponses(inputs)
                if let fields=response.fields {
                    for (j,i) in columns.enumerated() {
                        if branches[i].a.body==bi {branches[i].fieldA=fields[j]}
                        else {branches[i].fieldB=fields[j]}
                    }
                    materialResponseFilteredBodies.append(bi)
                } else {
                    // Preserve the existing path if no matching material
                    // factor exists; captures must not report that as filtered.
                    materialResponseFailures.append("body \(bi): \(response.failure ?? "unavailable")")
                }
            }
        }
        var contactPlatformRuns:[[Int]]=[],contactPlatformBodies:[Int]=[]
        var materialComplements:[(body:Int,weights:[Double],target:[Vector2])]=[]
        if let desiredDelta {
            // A bounded current contact patch translates coherently. Every
            // column, including the prepared-motion columns, is constant on
            // that core. Host edges therefore do not rotate during a sliding
            // contact step; no pointwise sticking equation is required.
            struct Platform {let body:Int,vertices:[Int],weights:[Double]}
            var cores=positions.map{_ in Set<Int>()},platforms:[Platform]=[]
            var targetContactCores=positions.map{_ in Set<Int>()}
            for row in currentLegalContacts where
                (row.positiveMaterialEventSupport && row.a==row.b && (row.separationGap ?? 0)>0)
                    || row.distance<=(row.separationGap ?? gap)+gap*Double.ulpOfOne.squareRoot() {
                let body=balloons[row.b],e=row.edge,q=body.nextVertex[e]
                cores[row.b].formUnion([body.prevVertex[e],e,q,body.nextVertex[q]])
                if row.distance<=(row.separationGap ?? gap)+gap*Double.ulpOfOne.squareRoot() {
                    targetContactCores[row.b].formUnion([body.prevVertex[e],e,q,body.nextVertex[q]])
                }
            }
            for row in samples where row.distance>0 && !row.invertedSelfRecovery {
                let body=balloons[row.b],e=row.edge,q=body.nextVertex[e]
                cores[row.b].formUnion([body.prevVertex[e],e,q,body.nextVertex[q]])
                targetContactCores[row.b].formUnion([body.prevVertex[e],e,q,body.nextVertex[q]])
            }
            for (bi,body) in balloons.enumerated() {
                for loop in body.loopRanges {
                    let ids=Array(loop.start..<(loop.start+loop.count))
                    let selected=cores[bi].intersection(Set(ids))
                    // A plateau needs a free material boundary for its C1
                    // skirt. Never turn an entirely contacted ring into one
                    // rigid patch; its prepared shape remains available.
                    guard !selected.isEmpty,let first=ids.first(where:{!selected.contains($0)}) else{continue}
                    var runs:[[Int]]=[],run:[Int]=[],v=body.nextVertex[first]
                    for _ in 0..<(loop.count-1) {
                        if selected.contains(v) {run.append(v)}
                        else if !run.isEmpty {runs.append(run);run=[]}
                        v=body.nextVertex[v]
                    }
                    if !run.isEmpty {runs.append(run)}
                    var offset=Array(repeating:0.0,count:positions[bi].count),length=0.0
                    for v in ids {offset[v]=length;length += body.restEdgeLengths[v]}
                    if !(length>0) {continue}
                    for core in runs {
                        let first=core[0],last=core[core.count-1]
                        let coreLength=core.dropLast().reduce(0.0){$0+body.restEdgeLengths[$1]}
                        let radius=length/(2*Double.pi)
                        let demand=core.reduce(0.0){max($0,desiredDelta[bi][$1].length)}
                        let skirt=min(radius,max(0.5*coreLength,(radius*demand).squareRoot()))
                        var left=body.prevVertex[first],leftGap=body.restEdgeLengths[left]
                        while !selected.contains(left) {
                            left=body.prevVertex[left];leftGap += body.restEdgeLengths[left]
                        }
                        var right=body.nextVertex[last],rightGap=body.restEdgeLengths[last]
                        while !selected.contains(right) {
                            rightGap += body.restEdgeLengths[right];right=body.nextVertex[right]
                        }
                        let leftSkirt=min(skirt,0.5*leftGap),rightSkirt=min(skirt,0.5*rightGap)
                        var weights=Array(repeating:0.0,count:positions[bi].count)
                        for v in core {weights[v]=1}
                        for v in ids where !selected.contains(v) {
                            var x=offset[v]-offset[first]
                            if x<0 {x += length}
                            let dl=length-x,dr=x-coreLength
                            let tl=leftSkirt>0 ? dl/leftSkirt:Double.infinity
                            let tr=rightSkirt>0 ? dr/rightSkirt:Double.infinity
                            let t=min(tl,tr)
                            if t>=0 && t<1 {weights[v]=(1-t)*(1-t)*(1+2*t)}
                        }
                        platforms.append(Platform(body:bi,vertices:core,weights:weights))
                        contactPlatformRuns.append(core);contactPlatformBodies.append(bi)
                    }
                }
            }
            // Replace the old general field library, not another supplement.
            // The material solver already prepared desired; filtering these
            // columns again would destroy their common contact-frame property.
            branches.removeAll(keepingCapacity:true)
            for bi in balloons.indices {
                var target=desiredDelta[bi]
                for platform in platforms where platform.body==bi {
                    // Witness retention keeps its exact unilateral row and local
                    // response modes; only current contact activates coherence.
                    if !platform.vertices.contains(where:{targetContactCores[bi].contains($0)}) {continue}
                    var mean=Vector2.zero,total=0.0
                    for v in platform.vertices {mean += desiredDelta[bi][v]*masses[bi][v];total += masses[bi][v]}
                    if !(total>0) {continue}
                    mean = mean*(1/total)
                    for v in target.indices where platform.weights[v]>0 {
                        let w=platform.weights[v]
                        // Exact identical core values also avoid manufacturing
                        // a rounded tiny edge rotation by subtracting D from D.
                        if w==1 {target[v]=mean}
                        else {target[v] += (mean-desiredDelta[bi][v])*w}
                    }
                }
                // The original contact-frame columns remain unchanged. A
                // smooth complement can express material descent between the
                // same plateaus without rotating their host edges. Products
                // preserve C1 joins even if skirts meet; max weights would not.
                if !cores[bi].isEmpty {
                    var free=Array(repeating:1.0,count:target.count)
                    for platform in platforms where platform.body==bi {
                        for v in free.indices {free[v] *= 1-platform.weights[v]}
                    }
                    // Entire contacted rings have no skirt/free boundary.
                    // Partial-ring core values are already exactly zero above.
                    for v in cores[bi] {free[v]=0}
                    if free.contains(where:{$0>0}) {
                        materialComplements.append((bi,free,desiredDelta[bi]))
                    }
                }
                let feature=NumericalFeature(body:bi,edge:0,fraction:0)
                let kernel=NumericalKernel(values:[:],mean:0,inverseMass:1/max(totals[bi],Double.leastNormalMagnitude))
                func append(_ field:[Vector2]) {
                    if field.allSatisfy({$0 == .zero}) {return}
                    branches.append(NumericalBranch(a:feature,b:feature,normal:Vector2(x:1,y:0),depth:0,
                        velocityEnabled:false,frictionCoefficient:0,ka:kernel,kb:kernel,inverseMass:kernel.inverseMass,
                        fieldA:field,fieldB:[],unrestricted:true))
                }
                append(target.map{_ in Vector2(x:1,y:0)})
                append(target.map{_ in Vector2(x:0,y:1)})
                // Screen-axis components let an allowed shortening proceed
                // even when the orthogonal desired widening is wall-blocked.
                // A hole's prepared recovery must not be scaled down with an
                // outer contour whose orthogonal motion is blocked by a wall.
                for loop in balloons[bi].loopRanges {
                    var x=Array(repeating:Vector2.zero,count:target.count),y=x
                    for v in loop.start..<(loop.start+loop.count) {
                        x[v]=Vector2(x:target[v].x,y:0);y[v]=Vector2(x:0,y:target[v].y)
                    }
                    append(x);append(y)
                }
                for platform in platforms where platform.body==bi {
                    append(platform.weights.map{Vector2(x:$0,y:0)})
                    append(platform.weights.map{Vector2(x:0,y:$0)})
                }
                for response in preparedStaticResponses where response.a.body==bi {
                    let original=response.fieldA
                    var field=original
                    // All columns share the existing moving-contact frame.
                    // This is basis construction, not a post-solve point repair.
                    for platform in platforms where platform.body==bi {
                        var mean=Vector2.zero,total=0.0
                        for v in platform.vertices {mean += original[v]*masses[bi][v];total += masses[bi][v]}
                        if !(total>0) {continue}
                        mean = mean*(1/total)
                        for v in field.indices where platform.weights[v]>0 {
                            let w=platform.weights[v]
                            if w==1 {field[v]=mean}
                            else {field[v] += (mean-original[v])*w}
                        }
                    }
                    append(field)
                }
            }
        }
        if desiredDelta != nil {
            // Prepared target X/Y alone cannot yield locally when two real
            // surface contacts constrain those global shape coordinates. Reuse
            // the same retained witness identity and the same final hard rows.
            var appendedSurfaceResponses=Set<MaterialEventSupport>()
            for row in currentLegalContacts where row.a==row.b && row.separationGap==0 {
                let bi=row.a,body=balloons[bi],next=body.nextVertex[row.edge]
                let witness=MaterialEventSupport(body:ObjectIdentifier(body),vertex:row.vertex,
                    edge:row.edge,next:next,count:body.vertexCount)
                guard materialEventSupportStates[witness]?.crossingSide != nil,
                      appendedSurfaceResponses.insert(witness).inserted,
                      let response=Self.surfaceContactResponse(masses:masses[bi],vertex:row.vertex,
                        edge:row.edge,next:next,fraction:row.fraction,normal:row.normal) else{continue}
                let a=NumericalFeature(body:bi,edge:row.vertex,fraction:0)
                let b=NumericalFeature(body:bi,edge:row.edge,fraction:row.fraction)
                let kernel=NumericalKernel(values:[:],mean:0,inverseMass:response.inverseMass)
                branches.append(NumericalBranch(a:a,b:b,normal:row.normal,depth:0,
                    velocityEnabled:false,frictionCoefficient:0,ka:kernel,kb:kernel,
                    inverseMass:response.inverseMass,fieldA:response.field,fieldB:[],unrestricted:true))
            }
        }
        guard !branches.isEmpty else{return}
        if runResponse {
            // Independent body translation and low-order compression/shear are
            // needed when a window and a folded contact bound a local patch.
            // They act coherently on outer contour AND holes, not per-loop.
            var lowOrder:[NumericalBranch]=[]
            for (bi,body) in balloons.enumerated() {
                guard let template=branches.first(where:{$0.a.body==bi || $0.b.body==bi}),!positions[bi].isEmpty else{continue}
                let pose=positions[bi]
                let center=pose.reduce(Vector2.zero){$0+$1}*(1/Double(pose.count))
                let feature=NumericalFeature(body:bi,edge:0,fraction:0)
                for mode in 0..<(desiredPositions == nil ? 6:0) {
                    let field=pose.map { point -> Vector2 in
                        let p=point-center
                        switch mode {
                        case 0:return Vector2(x:1,y:0)
                        case 1:return Vector2(x:0,y:1)
                        case 2:return Vector2(x:p.x,y:0)
                        case 3:return Vector2(x:p.y,y:0)
                        case 4:return Vector2(x:0,y:p.x)
                        default:return Vector2(x:0,y:p.y)
                        }
                    }
                    lowOrder.append(NumericalBranch(a:feature,b:feature,normal:Vector2(x:1,y:0),depth:0,
                        velocityEnabled:false,frictionCoefficient:0,ka:template.ka,kb:template.ka,
                        inverseMass:1/max(totals[bi],Double.leastNormalMagnitude),fieldA:field,fieldB:[],unrestricted:true))
                }
                _=body
            }
            // Canonicalize PHYSICAL signed motion once, rather than leaving
            // redundant coefficients for a hard-face solver to exchange forever.
            // Rigid/affine modes lead; smooth local fields keep their independent
            // part. A one-sided mode covered by signed motion adds no freedom.
            let source=lowOrder+branches
            // These actual fields contain only one body's vertex vector. Other
            // bodies are structural zeros, not small values to drop. Preserve
            // all columns and original per-body two-pass/rank arithmetic; real
            // cross-body fields retain the original global construction.
            let bodyLocalBasis=source.allSatisfy { branch in
                branch.a.body==branch.b.body && branch.fieldB.isEmpty &&
                    positions.indices.contains(branch.a.body) &&
                    branch.fieldA.count==positions[branch.a.body].count
            }
            var offsets=[0]
            for pose in positions {offsets.append(offsets.last!+pose.count)}
            let length=offsets.last!
            func dense(_ branch:NumericalBranch)->[Vector2] {
                if bodyLocalBasis {return branch.fieldA}
                var out=Array(repeating:Vector2.zero,count:length)
                for v in branch.fieldA.indices {out[offsets[branch.a.body]+v]=branch.fieldA[v]}
                if branch.a.body != branch.b.body {
                    for v in branch.fieldB.indices {out[offsets[branch.b.body]+v]=branch.fieldB[v]}
                }
                return out
            }
            func dot(_ a:[Vector2],_ b:[Vector2])->Double {
                var value=0.0
                for i in a.indices {value += a[i].dot(b[i])}
                return value
            }
            func rebuilt(_ source:NumericalBranch,_ field:[Vector2])->NumericalBranch {
                var result=source
                if bodyLocalBasis {result.fieldA=field;result.fieldB=[];return result}
                result.fieldA=Array(field[offsets[source.a.body]..<offsets[source.a.body+1]])
                result.fieldB=source.a.body==source.b.body ? []:Array(field[offsets[source.b.body]..<offsets[source.b.body+1]])
                return result
            }
            var basis:[[Vector2]]=[],basisBodies:[Int]=[],canonical:[NumericalBranch]=[]
            func residual(_ input:[Vector2],body:Int)->[Vector2] {
                var out=input
                // Reorthogonalization is the same single basis construction,
                // not another physical response or a geometry retry.
                for _ in 0..<2 {for (index,q) in basis.enumerated() {
                    if bodyLocalBasis && basisBodies[index] != body {continue}
                    let coefficient=dot(q,out)
                    for i in out.indices {out[i] -= q[i]*coefficient}
                }}
                return out
            }
            for branch in source where branch.unrestricted {
                let input=dense(branch),original=dot(input,input)
                if !(original>0) {continue}
                var field=residual(input,body:branch.a.body)
                let norm=dot(field,field)
                if norm<=Double.ulpOfOne*original {continue}
                let inverse=1/norm.squareRoot()
                for i in field.indices {field[i] = field[i]*inverse}
                basis.append(field);basisBodies.append(branch.a.body);canonical.append(rebuilt(branch,field))
            }
            // Add at most two independent material-complement columns per
            // body, after the complete original unrestricted span. Projection
            // and acceptance use the same two-pass/relative-rank rules above;
            // no repeated per-point response library or physical row is added.
            for complement in materialComplements {
                guard let template=source.first(where:{$0.a.body==complement.body && $0.b.body==complement.body && $0.unrestricted}) else{continue}
                var seed=template
                seed.fieldA=complement.target;seed.fieldB=[]
                let input=dense(seed),original=dot(input,input)
                if !(original>0) {continue}
                let remainder=residual(input,body:complement.body)
                if dot(remainder,remainder)<=Double.ulpOfOne*original {continue}
                for axis in 0..<2 {
                    var masked=Array(repeating:Vector2.zero,count:input.count)
                    for v in complement.weights.indices {
                        let i=bodyLocalBasis ? v:offsets[complement.body]+v,w=complement.weights[v]
                        masked[i]=axis==0 ? Vector2(x:remainder[i].x*w,y:0):Vector2(x:0,y:remainder[i].y*w)
                    }
                    let maskedNorm=dot(masked,masked)
                    if !(maskedNorm>0) {continue}
                    var field=residual(masked,body:complement.body)
                    let norm=dot(field,field)
                    if norm<=Double.ulpOfOne*maskedNorm {continue}
                    let inverse=1/norm.squareRoot()
                    for i in field.indices {field[i]=field[i]*inverse}
                    basis.append(field);basisBodies.append(complement.body);canonical.append(rebuilt(template,field))
                }
            }
            for branch in source where !branch.unrestricted {
                let input=dense(branch),original=dot(input,input)
                if !(original>0) {continue}
                var field=residual(input,body:branch.a.body)
                let norm=dot(field,field)
                if norm<=Double.ulpOfOne*original {continue}
                let inverse=1/norm.squareRoot()
                for i in field.indices {field[i] = field[i]*inverse}
                canonical.append(rebuilt(branch,field))
            }
            branches=canonical
        }
        finishStage("fieldsAndObservations")
        let count=branches.count
        guard count>0 else{return}
        func fieldSample(_ branch:NumericalBranch,_ feature:NumericalFeature)->Vector2 {
            if feature.body==branch.a.body {return sample(branch.fieldA,feature)}
            if feature.body==branch.b.body {return sample(branch.fieldB,feature)}
            return .zero
        }
        // Few field columns, all original geometric observations. The field
        // center remains useful for material support and friction, not coverage.
        let compliance=0.01
        // Charge actual mass-weighted motion, not an arbitrary field amplitude.
        // Wall-constrained flex fields can be much smaller than free translation;
        // an identity ridge otherwise suppresses their same physical response.
        // This frozen Gram matrix is shared by position, velocity and closure.
        let runTotalMass=runResponse ? totals.reduce(0,+):0
        let massFractions=masses.indices.map { bi -> [Double] in
            guard totals[bi]>0 else{return []}
            let normalization=runResponse ? runTotalMass:totals[bi]
            return masses[bi].map{$0/normalization}
        }
        var motionMetric=Array(repeating:0.0,count:count*count)
        var motionTarget=Array(repeating:0.0,count:count),bulkTarget=motionTarget
        func bodyField(_ branch:NumericalBranch,_ bi:Int)->[Vector2]? {
            if bi==branch.a.body {return branch.fieldA}
            if bi==branch.b.body {return branch.fieldB}
            return nil
        }
        // Late contact must pay for the local contour deformation it makes,
        // not only a whole-body average displacement and one net-area scalar.
        // Rest-radius-scaled material differences give long-wave motion the
        // existing motion units, while resolving a sharp local fold costs more.
        // No cross-loop edges, new field, target-restoration drive or tuning gain.
        var materialDifferenceWeights=masses.map{Array(repeating:0.0,count:$0.count)}
        if runResponse {
            for (bi,body) in balloons.enumerated() where totals[bi]>0 {
                for loop in body.loopRanges {
                    let ids=loop.start..<(loop.start+loop.count)
                    let radius=ids.reduce(0.0){$0+body.restEdgeLengths[$1]}/(2*Double.pi)
                    for v in ids {
                        let edge=body.restEdgeLengths[v]
                        if edge<=0 {continue}
                        let q=body.nextVertex[v],scale=radius/edge
                        materialDifferenceWeights[bi][v]=0.5*(massFractions[bi][v]+massFractions[bi][q])*scale*scale
                    }
                }
            }
        }
        // Freeze each response's ring differences once for this solve.  All
        // columns and rows are retained; there is no cross-step cache.
        let fieldsByBody: [[[Vector2]?]] = balloons.indices.map { bi in
            branches.map { bodyField($0,bi) }
        }
        let differencesByBody: [[[Vector2]?]] = balloons.indices.map { bi in
            fieldsByBody[bi].map { field in
                guard runResponse, let field else { return nil }
                return field.indices.map { field[balloons[bi].nextVertex[$0]] - field[$0] }
            }
        }
        let desiredDifferences: [[Vector2]]? = desiredDelta.map { desired in
            desired.indices.map { bi in
                runResponse ? desired[bi].indices.map { desired[bi][balloons[bi].nextVertex[$0]] - desired[bi][$0] } : []
            }
        }
        for i in 0..<count {for j in 0...i {
            var energy=0.0
            for bi in balloons.indices where totals[bi]>0 {
                guard let fi=fieldsByBody[bi][i],let fj=fieldsByBody[bi][j] else{continue}
                // Bind one pair of immutable columns before the vertex scan.
                // Keep the original mass-then-edge summation order per vertex.
                let mass=massFractions[bi]
                if runResponse {
                    let di=differencesByBody[bi][i]!,dj=differencesByBody[bi][j]!
                    let weights=materialDifferenceWeights[bi]
                    for v in fi.indices {
                        energy += mass[v]*fi[v].dot(fj[v])
                        energy += weights[v]*di[v].dot(dj[v])
                    }
                } else {
                    for v in fi.indices {energy += mass[v]*fi[v].dot(fj[v])}
                }
            }
            motionMetric[i*count+j]=energy;motionMetric[j*count+i]=energy
        }}
        if let desiredDelta {
            for i in branches.indices {for bi in balloons.indices where totals[bi]>0 {
                guard let field=fieldsByBody[bi][i] else{continue}
                let mass=massFractions[bi],desired=desiredDelta[bi]
                if runResponse {
                    let difference=differencesByBody[bi][i]!,desiredDifference=desiredDifferences![bi]
                    let weights=materialDifferenceWeights[bi]
                    for v in field.indices {
                        motionTarget[i] += mass[v]*field[v].dot(desired[v])
                        motionTarget[i] += weights[v]*difference[v].dot(desiredDifference[v])
                    }
                } else {
                    for v in field.indices {motionTarget[i] += mass[v]*field[v].dot(desired[v])}
                }
            }}
        }
        // One compliant bulk coordinate per body, in the SAME objective.
        // Resist the area CHANGE made by this contact response. Gas/material
        // preparation already owns restoration toward its target; reapplying
        // that historical target error here competes with actual separation.
        // The prepared target still sets radial metre units. Finite resistance
        // permits squeeze, with no incompressibility or post-contact repair.
        var bulkMetric=Array(repeating:0.0,count:count*count)
        // In desired tracking, gas/area restoration belongs to Soft's
        // already prepared shape. Another bulk objective can reverse its local
        // shortening into free vertical elongation between horizontal walls.
        if runResponse && desiredPositions == nil {
            for (bi,body) in balloons.enumerated() {
                let pose=positions[bi],goal=body.currentNumericalContactBulkTargetArea
                if !goal.isFinite || !(goal>0) {continue}
                var gradient=Array(repeating:Vector2.zero,count:pose.count)
                for v in pose.indices {
                    let chord=pose[body.nextVertex[v]]-pose[body.prevVertex[v]]
                    gradient[v]=Vector2(x:0.5*chord.y,y:-0.5*chord.x)
                }
                let perimeter=2*(Double.pi*goal).squareRoot()
                var response=Array(repeating:0.0,count:count)
                for j in branches.indices {
                    guard let field=bodyField(branches[j],bi) else{continue}
                    for v in field.indices {response[j] += gradient[v].dot(field[v])/perimeter}
                }
                if let desiredDelta {
                    var desiredArea=0.0
                    for v in pose.indices {desiredArea += gradient[v].dot(desiredDelta[bi][v])/perimeter}
                    for i in 0..<count {bulkTarget[i] += response[i]*desiredArea}
                }
                for i in 0..<count {
                    for j in 0..<count {bulkMetric[i*count+j] += response[i]*response[j]}
                }
            }
        }
        // Redundant fields can describe identical motion. A roundoff-scale ridge
        // only makes that coordinate nullspace factorable; it is not compliance.
        let metricScale=(0..<count).map{motionMetric[$0*count+$0]}.max() ?? 0
        guard metricScale>0,metricScale.isFinite else{return}
        let metricRoundoff=64*Double.ulpOfOne*metricScale
        // Real overlap recovery has priority over material preference. Express
        // the secondary motion/bulk cost at the existing contact-skin scale,
        // rather than trading millimeters of true penetration for lower strain.
        // No extra solve or material target force: this only normalizes the
        // same secondary quadratic, and leaves every hard boundary unchanged.
        let recoveryDepth=observations.filter{!$0.hardGap}.map{$0.depth}.max() ?? 0
        let materialPreferenceScale:Double
        if desiredPositions == nil && runResponse && recoveryDepth>gap {
            let ratio=gap/recoveryDepth
            materialPreferenceScale=ratio*ratio
        } else {materialPreferenceScale=1}
        // Track this step's prepared motion in the SAME mass/strain/bulk
        // metric. No historical gas target RHS and no millionfold material
        // suppression are needed when the starting pose is accepted/legal.
        let trackingRHS=(0..<count).map{materialPreferenceScale*(compliance*motionTarget[$0]+bulkTarget[$0])}
        finishStage("materialMetric")
        var c:[Double]=[],cColumns:[Double]=[],weightedCColumns:[Double]=[]
        var h:[Double]=[],depth:[Double]=[],closing:[Double]=[]
        var penaltyRows:[Int]=[]
        var initialStep=Array(repeating:Vector2.zero,count:count)
        for i in branches.indices {
            let r=branches[i]
            if r.velocityEnabled,let previous {
                initialStep[i] = (sample(positions[r.a.body],r.a)-sample(previous[r.a.body],r.a)
                    - (sample(positions[r.b.body],r.b)-sample(previous[r.b.body],r.b)))
            }
        }
        func assemble() {
            let observationCount=observations.count
            // Hard gaps have no quadratic penalty. Do not scan their known
            // zero weights in every small-H entry and objective RHS.
            penaltyRows=observations.indices.filter{!observations[$0].hardGap && observations[$0].weight != 0}
            c=Array(repeating:0,count:observations.count*count)
            // Keep row-major C for its existing consumers; cache columns for
            // the repeated k-ordered Gram products and right-hand sides.
            cColumns=Array(repeating:0,count:observationCount*count)
            weightedCColumns=Array(repeating:0,count:observationCount*count)
            h=Array(repeating:0,count:count*count)
            depth=observations.map{$0.depth};closing=Array(repeating:0,count:observations.count)
            for k in observations.indices {
                let r=observations[k]
                if r.velocity,let previous {
                    let stepA=sample(positions[r.a.body],r.a)-sample(previous[r.a.body],r.a)
                    let stepB=sample(positions[r.b.body],r.b)-sample(previous[r.b.body],r.b)
                    closing[k]=max(0,-(stepA-stepB).dot(r.n))
                }
                for j in branches.indices {
                    c[k*count+j]=(fieldSample(branches[j],r.a)-(r.staticBoundary ? .zero:fieldSample(branches[j],r.b))).dot(r.n)
                    let columnIndex=j*observationCount+k
                    cColumns[columnIndex]=c[k*count+j]
                    // Hard legal gaps are constraints only. Their hinge penalty
                    // is identically zero on the feasible set, so no soft copy.
                    weightedCColumns[columnIndex]=(r.hardGap ? 0:r.weight)*c[k*count+j]
                }
            }
            for i in 0..<count {for j in 0...i {
                var value=materialPreferenceScale*(compliance*motionMetric[i*count+j]+bulkMetric[i*count+j])+(i==j ? metricRoundoff:0)
                let iColumn=i*observationCount,jColumn=j*observationCount
                for k in penaltyRows {value += weightedCColumns[iColumn+k]*cColumns[jColumn+k]}
                h[i*count+j]=value;h[j*count+i]=value
            }}
        }
        if !runResponse {assemble()}
        // Solve only nonnegative field amplitudes. Directly clipping a signed
        // least-squares solution can destroy its cancellations and increase
        // penetration even in the frozen small system. Instead remove negative
        // columns and solve the remaining principal system. Each pass strictly
        // shrinks the set: at most `count` solves, no re-entry or convergence loop.
        // This is a restricted feasible approximation, not a full NNLS search.
        func factor(_ active:[Int])->[Double]? {
            let size=active.count
            var lower=Array(repeating:0.0,count:size*size)
            for i in 0..<size {for j in 0...i {
                var value=h[active[i]*count+active[j]]
                for k in 0..<j {value -= lower[i*size+k]*lower[j*size+k]}
                if i==j {
                    guard value>0,value.isFinite else{return nil}
                    lower[i*size+j]=value.squareRoot()
                } else {lower[i*size+j]=value/lower[j*size+j]}
            }}
            return lower
        }
        let all=Array(0..<count)
        var firstFactor:[Double]=[]
        if !rawMaterialFields {
            guard let initialFactor=factor(all) else{return}
            firstFactor=initialFactor
        }
        var coordinateSweeps=0,coordinateResidual=0.0
        var passiveFactorPrefixHits=0,passiveFactorFullHits=0
        var passiveFactorReusedRows=0,passiveFactorBuiltRows=0
        var coordinateConverged=true,physicalResponseStalled=false
        var originalHardRows=0,solverHardRows=0
        func solve(_ target:[Double])->(values:[Double],solves:Int,refactors:Int) {
            let zero=Array(repeating:0.0,count:count)
            if target.allSatisfy({$0==0}) && trackingRHS.allSatisfy({$0==0}) {return (zero,0,0)}
            var rhs=trackingRHS
            for i in 0..<count {
                let column=i*observations.count
                for k in penaltyRows {rhs[i] += weightedCColumns[column+k]*target[k]}
            }
            if runResponse {
                // All gap boundaries participate together. No independent-face
                // multiplier sign test, row admission, or zero-step re-entry.
                // Deficit variables have a diagonal block and are eliminated;
                // each Newton factor remains only fieldCount square.
                let softRows:[Int]=observations.indices.filter{!observations[$0].hardGap && observations[$0].weight>0}
                // Exact halfspace reduction within this one frozen system.
                // Do not merge nearly parallel rows or change geometric limits.
                var hardGapRows:[Int]=[]
                var identicalRows:[[Double]:Int]=[:]
                for row in observations.indices where observations[row].hardGap {
                    originalHardRows += 1
                    let values=Array(c[(row*count)..<((row+1)*count)])
                    if values.allSatisfy({$0==0}) && target[row]<=0 {continue}
                    if let index=identicalRows[values] {
                        if target[row]>target[hardGapRows[index]] {hardGapRows[index]=row}
                    } else {
                        identicalRows[values]=hardGapRows.count;hardGapRows.append(row)
                    }
                }
                solverHardRows=hardGapRows.count
                let nn:[Int]=branches.indices.filter{!branches[$0].unrestricted}
                let m=softRows.count,nh=hardGapRows.count,nx=nn.count
                let scales:[Double]=(0..<count).map{h[$0*count+$0].squareRoot()}
                var r=Array(repeating:0.0,count:count*count)
                for i in 0..<count {for j in 0..<count {
                    r[i*count+j]=(materialPreferenceScale*(compliance*motionMetric[i*count+j]+bulkMetric[i*count+j])+(i==j ? metricRoundoff:0))/(scales[i]*scales[j])
                }}
                var ah=Array(repeating:0.0,count:nh*count),bh=Array(repeating:0.0,count:nh)
                for (k,row) in hardGapRows.enumerated() {
                    var length=0.0
                    for i in 0..<count {let value=c[row*count+i]/scales[i];ah[k*count+i]=value;length += value*value}
                    let scale=max(1,length.squareRoot())
                    for i in 0..<count {ah[k*count+i] /= scale}
                    bh[k]=target[row]/scale
                }
                var cs=Array(repeating:0.0,count:m*count),g=Array(repeating:0.0,count:m),bs=g
                for (k,row) in softRows.enumerated() {
                    var length=1/observations[row].weight
                    for i in 0..<count {let value=c[row*count+i]/scales[i];cs[k*count+i]=value;length += value*value}
                    let scale=length.squareRoot()
                    for i in 0..<count {cs[k*count+i] /= scale}
                    g[k]=1/(observations[row].weight.squareRoot()*scale);bs[k]=target[row]/scale
                }
                func product(_ matrix:[Double],_ rows:Int,_ vector:[Double])->[Double] {
                    var result=Array(repeating:0.0,count:rows)
                    for k in 0..<rows {for i in 0..<count {result[k] += matrix[k*count+i]*vector[i]}}
                    return result
                }
                func sparseProduct(_ matrix:[Double],_ live:[[Int]],_ vector:[Double])->[Double] {
                    var result=Array(repeating:0.0,count:live.count)
                    for k in live.indices {
                        let offset=k*count
                        for i in live[k] {result[k] += matrix[offset+i]*vector[i]}
                    }
                    return result
                }
                func addTranspose(_ matrix:[Double],_ live:[[Int]],_ vector:[Double],_ result:inout [Double],_ sign:Double) {
                    for k in live.indices {
                        let value=sign*vector[k],offset=k*count
                        for i in live[k] {result[i] += matrix[offset+i]*value}
                    }
                }
                func maxAbs(_ values:[Double])->Double {values.reduce(0){max($0,abs($1))}}
                func stepLimit(_ value:[Double],_ direction:[Double])->Double {
                    var limit=1.0
                    for i in value.indices where direction[i]<0 {limit=min(limit,-value[i]/direction[i])}
                    return limit
                }
                let observationLive=observations.indices.map { row in
                    (0..<count).filter{c[row*count+$0] != 0}
                }
                let hardLive=hardGapRows.map{observationLive[$0]}
                let softLive=softRows.map{observationLive[$0]}
                // The frozen row coefficients do not change during Newton.
                // Prepare each sparse lower-triangle outer product once; only
                // its scalar dual/slack weight changes between iterations.
                struct NewtonGramTerm {
                    let row:Int
                    let index:Int
                    let value:Double
                }
                func gramTerms(_ matrix:[Double],_ live:[[Int]])->[NewtonGramTerm] {
                    var terms:[NewtonGramTerm]=[]
                    let size=live.reduce(0){$0+$1.count*($1.count+1)/2}
                    terms.reserveCapacity(size)
                    for k in live.indices {
                        let ids=live[k],offset=k*count
                        for (ii,i) in ids.enumerated() {
                            let left=matrix[offset+i]
                            for jj in 0...ii {
                                let j=ids[jj]
                                terms.append(NewtonGramTerm(row:k,index:i*count+j,value:left*matrix[offset+j]))
                            }
                        }
                    }
                    return terms
                }
                let hardGram=gramTerms(ah,hardLive),softGram=gramTerms(cs,softLive)
                var x:[Double]=zero
                var z:[Double]=softRows.map{max(0,target[$0])*observations[$0].weight.squareRoot()+0.001}
                var slack:[[Double]]=[bh.map{max(-$0,0.001)},(0..<m).map{max(g[$0]*z[$0]-bs[$0],0.001)},z,Array(repeating:0.001,count:nx)]
                var dual:[[Double]]=[Array(repeating:0.001,count:nh),Array(repeating:0.001,count:m),Array(repeating:0.001,count:m),Array(repeating:0.001,count:nx)]
                let scalarCount=nh+2*m+nx,precision=Double.ulpOfOne.squareRoot()
                var best=zero,bestEnergy=softRows.reduce(0.0){$0+0.5*observations[$1].weight*max(0,target[$1])*max(0,target[$1])}
                var iterations=0,converged=false,failure="",residualMeasure=1.0
                var currentFeasible=hardGapRows.allSatisfy{target[$0]<=0}
                var previousNewtonFeasible=false
                let originEnergy=bestEnergy
                // Optimize the visible material response, not sub-ulp field
                // amplitudes. This is one eighth of the existing material
                // contact scale, NOT a relaxed gap or a maximum movement.
                let responseResolution=capsuleRadius/8
                func resolvedPhysicalCorrection(_ scaledDirection:[Double])->Bool {
                    let limitSquared=responseResolution*responseResolution
                    for bi in balloons.indices {
                        var change=Array(repeating:Vector2.zero,count:positions[bi].count)
                        for i in branches.indices {
                            let coefficient=scaledDirection[i]/scales[i]
                            if coefficient==0 {continue}
                            guard let field=bodyField(branches[i],bi) else{continue}
                            for v in field.indices {change[v] += field[v]*coefficient}
                        }
                        if change.contains(where:{!$0.lengthSquared.isFinite || $0.lengthSquared>limitSquared}) {return false}
                    }
                    return true
                }
                for iteration in 0..<40 {
                    iterations=iteration+1
                    let ax=sparseProduct(ah,hardLive,x),cx=sparseProduct(cs,softLive,x)
                    let primalH:[Double]=(0..<nh).map { k in ax[k]-slack[0][k]-bh[k] }
                    let primalSoft:[Double]=(0..<m).map { k in
                        let combined:Double=cx[k]+g[k]*z[k]
                        return combined-slack[1][k]-bs[k]
                    }
                    let primalZ:[Double]=(0..<m).map { k in z[k]-slack[2][k] }
                    let primalX:[Double]=(0..<nx).map { k in x[nn[k]]-slack[3][k] }
                    let primal:[[Double]]=[primalH,primalSoft,primalZ,primalX]
                    var rx=product(r,count,x)
                    for i in 0..<count {rx[i] -= trackingRHS[i]/scales[i]}
                    addTranspose(ah,hardLive,dual[0],&rx,-1);addTranspose(cs,softLive,dual[1],&rx,-1)
                    for k in 0..<nx {rx[nn[k]] -= dual[3][k]}
                    let rz=(0..<m).map{z[$0]-g[$0]*dual[1][$0]-dual[2][$0]}
                    var mu=0.0
                    for group in 0..<4 {for k in slack[group].indices {mu += slack[group][k]*dual[group][k]}}
                    mu /= Double(max(1,scalarCount))
                    let primalError=primal.map{maxAbs($0)}.max() ?? 0
                    let dualError=max(maxAbs(rx),maxAbs(rz))
                    residualMeasure=max(primalError,dualError)
                    // These residuals describe the current iterate, whose best
                    // feasible progress was already retained in the prior step.
                    // Do not factor/advance once more just to inspect them later.
                    // An unchanged origin may not end a prepared-target solve:
                    // these absolute tolerances can exceed the whole tracking
                    // objective, so the origin would discard a useful target.
                    let originDiscardsTarget=desiredPositions != nil && !(bestEnergy<originEnergy) && trackingRHS.contains{$0 != 0}
                    if currentFeasible,primalError<=precision,dualError<=precision,mu<=0.5*gap*gap,!originDiscardsTarget {
                        iterations=iteration;converged=true;break
                    }
                    let dh=(0..<nh).map{dual[0][$0]/slack[0][$0]}
                    let df=(0..<m).map{dual[1][$0]/slack[1][$0]}
                    let dz=(0..<m).map{dual[2][$0]/slack[2][$0]}
                    let dxp=(0..<nx).map{dual[3][$0]/slack[3][$0]}
                    let kz:[Double]=(0..<m).map { k in
                        let product:Double=df[k]*g[k]*g[k]
                        return 1.0+product+dz[k]
                    }
                    var matrix=r
                    for term in hardGram {matrix[term.index] += term.value*dh[term.row]}
                    let softWeight=(0..<m).map{df[$0]*(1.0+dz[$0])/kz[$0]}
                    for term in softGram {matrix[term.index] += term.value*softWeight[term.row]}
                    for i in 0..<count {for j in 0..<i {matrix[j*count+i]=matrix[i*count+j]}}
                    for k in 0..<nx {matrix[nn[k]*count+nn[k]] += dxp[k]}
                    var lower=Array(repeating:0.0,count:count*count),factorOK=true
                    for i in 0..<count {for j in 0...i {
                        var value=matrix[i*count+j]
                        for k in 0..<j {value -= lower[i*count+k]*lower[j*count+k]}
                        if i==j {
                            if !(value>0) || !value.isFinite {factorOK=false;break}
                            lower[i*count+j]=value.squareRoot()
                        } else {lower[i*count+j]=value/lower[j*count+j]}
                    };if !factorOK {break}}
                    if !factorOK {failure="material_newton_factor";break}
                    func direction(_ complement:[[Double]])->(x:[Double],z:[Double],s:[[Double]],l:[[Double]]) {
                        var v=complement
                        for group in 0..<4 {for k in v[group].indices {
                            v[group][k]=(complement[group][k]+dual[group][k]*primal[group][k])/slack[group][k]
                        }}
                        var rhs=rx.map{-$0}
                        addTranspose(ah,hardLive,v[0],&rhs,-1);addTranspose(cs,softLive,v[1],&rhs,-1)
                        for k in 0..<nx {rhs[nn[k]] -= v[3][k]}
                        let rhsZ=(0..<m).map{-rz[$0]-g[$0]*v[1][$0]-v[2][$0]}
                        let correction:[Double]=(0..<m).map { k in
                            let product:Double=df[k]*g[k]*rhsZ[k]
                            return product/kz[k]
                        }
                        addTranspose(cs,softLive,correction,&rhs,-1)
                        var dx=rhs
                        for i in 0..<count {
                            for j in 0..<i {dx[i] -= lower[i*count+j]*dx[j]}
                            dx[i] /= lower[i*count+i]
                        }
                        for i in stride(from:count-1,through:0,by:-1) {
                            for j in (i+1)..<count {dx[i] -= lower[j*count+i]*dx[j]}
                            dx[i] /= lower[i*count+i]
                        }
                        let cx=sparseProduct(cs,softLive,dx),ax=sparseProduct(ah,hardLive,dx)
                        let zz:[Double]=(0..<m).map { k in
                            let product:Double=df[k]*g[k]*cx[k]
                            return (rhsZ[k]-product)/kz[k]
                        }
                        let dsH:[Double]=(0..<nh).map { k in ax[k]+primal[0][k] }
                        let dsSoft:[Double]=(0..<m).map { k in
                            let combined:Double=cx[k]+g[k]*zz[k]
                            return combined+primal[1][k]
                        }
                        let dsZ:[Double]=(0..<m).map { k in zz[k]+primal[2][k] }
                        let dsX:[Double]=(0..<nx).map { k in dx[nn[k]]+primal[3][k] }
                        let ds:[[Double]]=[dsH,dsSoft,dsZ,dsX]
                        var dl=ds
                        for group in 0..<4 {for k in dl[group].indices {
                            let product:Double=dual[group][k]*ds[group][k]
                            let numerator:Double = -complement[group][k]-product
                            dl[group][k]=numerator/slack[group][k]
                        }}
                        return (dx,zz,ds,dl)
                    }
                    var complement=slack
                    for group in 0..<4 {for k in complement[group].indices {complement[group][k] *= dual[group][k]}}
                    let affine=direction(complement)
                    var ap=1.0,ad=1.0
                    for group in 0..<4 {ap=min(ap,stepLimit(slack[group],affine.s[group]));ad=min(ad,stepLimit(dual[group],affine.l[group]))}
                    var affineMu=0.0
                    for group in 0..<4 {for k in slack[group].indices {
                        affineMu += (slack[group][k]+ap*affine.s[group][k])*(dual[group][k]+ad*affine.l[group][k])
                    }}
                    affineMu /= Double(max(1,scalarCount))
                    let ratio=scalarCount>0 ? affineMu/mu:0,sigma=ratio*ratio*ratio
                    for group in 0..<4 {for k in complement[group].indices {
                        complement[group][k] += affine.s[group][k]*affine.l[group][k]-sigma*mu
                    }}
                    let step=direction(complement)
                    if !step.x.allSatisfy({$0.isFinite}) || !step.z.allSatisfy({$0.isFinite}) {failure="material_newton_direction";break}
                    ap=1;ad=1
                    for group in 0..<4 {ap=min(ap,stepLimit(slack[group],step.s[group]));ad=min(ad,stepLimit(dual[group],step.l[group]))}
                    ap *= 0.995;ad *= 0.995
                    for i in 0..<count {x[i] += ap*step.x[i]}
                    for k in 0..<m {z[k] += ap*step.z[k]}
                    for group in 0..<4 {for k in slack[group].indices {
                        slack[group][k] += ap*step.s[group][k];dual[group][k] += ad*step.l[group][k]
                    }}
                    var candidate=(0..<count).map{x[$0]/scales[$0]}
                    for i in nn {candidate[i]=max(0,candidate[i])}
                    var hardError=0.0,energy=0.0
                    for row in observations.indices {
                        var response=0.0
                        for i in observationLive[row] {response += c[row*count+i]*candidate[i]}
                        if observations[row].hardGap {hardError=max(hardError,target[row]-response)}
                        else {let deficit=max(0,target[row]-response);energy += 0.5*observations[row].weight*deficit*deficit}
                    }
                    for i in 0..<count {for j in 0..<count {
                        energy += 0.5*candidate[i]*candidate[j]*(materialPreferenceScale*(compliance*motionMetric[i*count+j]+bulkMetric[i*count+j])+(i==j ? metricRoundoff:0))
                    }}
                    for i in 0..<count {energy -= trackingRHS[i]*candidate[i]}
                    // Only a feasible iterate can replace the origin fallback.
                    // No old active-set retry, extra response, or geometry push.
                    let feasible=hardError<=gap*precision
                    currentFeasible=feasible
                    if feasible,energy<bestEnergy {best=candidate;bestEnergy=energy}
                    // Only after a complete joint direction and hard-domain
                    // evaluation. Use the UNLIMITED Newton correction: a tiny
                    // positivity step must not masquerade as physical stability.
                    // The first feasible iterate alone cannot end the solve,
                    // nor can an unchanged origin discard a small useful target.
                    if desiredPositions != nil && feasible && previousNewtonFeasible && bestEnergy<originEnergy && resolvedPhysicalCorrection(step.x) {
                        physicalResponseStalled=true
                        failure="material_physical_resolution_best_feasible"
                        break
                    }
                    previousNewtonFeasible=feasible
                }
                if !converged && failure.isEmpty {failure="material_newton_limit_best_feasible"}
                coordinateSweeps += iterations;coordinateResidual=max(coordinateResidual,residualMeasure)
                coordinateConverged = coordinateConverged && converged
                if Self.captureFrozenSystem {
                    Self.contactCaptureSequence &+= 1
                    if Self.capturedFrozenSystems.count==3 {Self.capturedFrozenSystems.removeFirst()}
                    let surplus=softRows.map { row -> Double in
                        var value = -target[row]
                        for i in observationLive[row] {value += c[row*count+i]*best[i]}
                        return max(0,value)
                    }
                    let snapshot:[String:Any] = ["event":"r141-contact-frozen-system","source":"late-material-position",
                        "solver":"primal-dual-material","contactCaptureSequence":Self.contactCaptureSequence,
                        "contactTangentRows":[[Double]](),"contactTangentRank":0,
                        "contactPlatformBodies":contactPlatformBodies,"contactPlatformRuns":contactPlatformRuns,
                        "preparedTargetMaterialBasis":desiredPositions != nil,
                        "deferredStaticSides":deferredStaticSides.map { index -> [String:Any] in
                            let row=staticWindowSides[index]
                            return ["body":row.bodyIndex,"vertex":row.vertex,
                             "normal":[row.normal.x,row.normal.y],"offset":row.offset]
                        },
                        "invertedSelfRecoverySamples":samples.filter{$0.invertedSelfRecovery}.map{r in
                            ["body":r.a,"vertex":r.vertex,"edge":r.edge,"depth":r.distance] as [String:Any]
                        },
                        "activeFaceAttempts":iterations,"newtonIterations":iterations,"newtonFailure":failure,
                        "passiveFactorFullHits":0,"passiveFactorBuiltRows":iterations*count,
                        "positions":positions.map{$0.map{[$0.x,$0.y]}},
                        "fields":branches.map{r -> [String:Any] in
                            ["bodyAIndex":r.a.body,"bodyBIndex":r.b.body,"unrestricted":r.unrestricted,
                             "fieldA":r.fieldA.map{[$0.x,$0.y]},"fieldB":r.fieldB.map{[$0.x,$0.y]}]},
                        "unrestrictedFields":branches.indices.filter{branches[$0].unrestricted},
                        "materialPreferenceScale":materialPreferenceScale,
                        "trackingRHS":trackingRHS,"tracksPreparedDesired":desiredPositions != nil,
                        "preparedDesiredPositions":desiredPositions?.map{$0.map{[$0.x,$0.y]}} ?? [],
                        "materialResponseFilteredBodies":materialResponseFilteredBodies,"materialResponseFailures":materialResponseFailures,
                        "edgeDomainObservations":edgeDomainObservationCount,"softRows":softRows,"hardGapRows":hardGapRows,
                        "activeGapRows":[Int](),"gapMultipliers":[Double](),"dimension":count,"observations":observations.count,
                        "h":h,"rhs":rhs,"c":c,"target":target,"weights":observations.map{$0.hardGap ? 0:$0.weight},
                        "coefficients":best,"separationSlack":surplus,"objective":"unilateral","coordinateSweeps":iterations,
                        "coordinateMaxRelativeKKT":residualMeasure,"coordinateConverged":converged,"physicalResponseStalled":physicalResponseStalled]
                    Self.capturedFrozenSystems.append(snapshot)
                    if iterations>Self.worstCapturedFaceAttempts {Self.worstCapturedFaceAttempts=iterations;Self.worstCapturedFrozenSystem=snapshot}
                }
                return (best,iterations,iterations)
            }
            if rawMaterialFields {
                // Unilateral contact: surplus separation is free, not a target
                // error. Nonnegative slack s gives C*x-s=depth. Slack has no
                // physical field; eliminate it in each coupled passive solve.
                let fieldCount=branches.count
                let softRows=observations.indices.filter{!observations[$0].hardGap}
                let count=fieldCount+softRows.count
                let unrestricted=(0..<count).map{$0<fieldCount && branches[$0].unrestricted}
                let unilateralRHS=rhs+softRows.map{-observations[$0].weight*target[$0]}
                let zero=Array(repeating:0.0,count:count)
                func entry(_ i:Int,_ j:Int)->Double {
                    if i<fieldCount,j<fieldCount {return h[i*fieldCount+j]}
                    if i<fieldCount {return -weightedCColumns[i*observations.count+softRows[j-fieldCount]]}
                    if j<fieldCount {return -weightedCColumns[j*observations.count+softRows[i-fieldCount]]}
                    return i==j ? observations[softRows[i-fieldCount]].weight:0
                }
                func diagonalEntry(_ i:Int)->Double {
                    if i<fieldCount {return h[i*fieldCount+i]}
                    return observations[softRows[i-fieldCount]].weight
                }
                // The slack-slack block is diagonal. Apply columns without
                // visiting its structural zeros. Columns still accumulate in
                // original ascending order at every row; no Gram regrouping.
                func subtractColumn(_ column:Int,_ amount:Double,_ output:inout [Double]) {
                    if !amount.isFinite {
                        for row in 0..<count {output[row] -= entry(row,column)*amount}
                        return
                    }
                    if column<fieldCount {
                        for row in 0..<fieldCount {
                            output[row] -= h[row*fieldCount+column]*amount
                        }
                        let offset=column*observations.count
                        for (slot,k) in softRows.enumerated() {
                            output[fieldCount+slot] -= -weightedCColumns[offset+k]*amount
                        }
                    } else {
                        let k=softRows[column-fieldCount]
                        for row in 0..<fieldCount {
                            output[row] -= -weightedCColumns[row*observations.count+k]*amount
                        }
                        output[column] -= observations[k].weight*amount
                    }
                }
                func addColumn(_ column:Int,_ amount:Double,_ output:inout [Double]) {
                    if !amount.isFinite {
                        for row in 0..<count {output[row] += entry(row,column)*amount}
                        return
                    }
                    if column<fieldCount {
                        for row in 0..<fieldCount {
                            output[row] += h[row*fieldCount+column]*amount
                        }
                        let offset=column*observations.count
                        for (slot,k) in softRows.enumerated() {
                            output[fieldCount+slot] += -weightedCColumns[offset+k]*amount
                        }
                    } else {
                        let k=softRows[column-fieldCount]
                        for row in 0..<fieldCount {
                            output[row] += -weightedCColumns[row*observations.count+k]*amount
                        }
                        output[column] += observations[k].weight*amount
                    }
                }
                // Only the preceding successful factor in this frozen solve.
                // Identical constrained rows and an identical ordered field
                // prefix have the same leading principal Cholesky factor.
                var previousFields:[Int]=[],previousRows:[Int]=[],previousLower:[Double]=[]
                // Already-legal cross-loop gaps are feasible geometric bounds,
                // not soft errors that may be traded for another penetration.
                let hardGapRows=observations.indices.filter{observations[$0].hardGap}
                var boundGaps:[Int]=[],gapMultipliers:[Double]=[]
                // Slack admission only adds/removes one frozen row outer product.
                // Keep that reduced contact Gram instead of rescanning all rows
                // for every field pair on every active face. Geometry, weights,
                // field freedom and the factor/face rules stay unchanged.
                var reducedRows=Array(repeating:false,count:observations.count)
                var contactGram=Array(repeating:0.0,count:fieldCount*fieldCount)
                var contactGramError=contactGram
                var contactRHS=Array(repeating:0.0,count:fieldCount)
                var contactRHSError=contactRHS
                func updateReducedRows(_ passive:[Bool]) {
                    for (slot,k) in softRows.enumerated() {
                        let included = !passive[fieldCount+slot]
                        if included==reducedRows[k] {continue}
                        reducedRows[k]=included
                        let sign=included ? 1.0:-1.0
                        for u in 0..<fieldCount {
                            let weighted=sign*weightedCColumns[u*observations.count+k]
                            // Compensate repeated add/remove cancellation; do not
                            // subtract row sums from the small material metric.
                            let dy=weighted*target[k]-contactRHSError[u]
                            let total=contactRHS[u]+dy
                            contactRHSError[u]=(total-contactRHS[u])-dy
                            contactRHS[u]=total
                            for v in 0...u {
                                let index=u*fieldCount+v
                                let y=weighted*cColumns[v*observations.count+k]-contactGramError[index]
                                let value=contactGram[index]+y
                                contactGramError[index]=(value-contactGram[index])-y
                                contactGram[index]=value
                            }
                        }
                    }
                }
                func passiveSolution(_ active:[Int],_ passive:[Bool])->[Double]? {
                    let fields=active.filter{$0<fieldCount},size=fields.count
                    let constrainedRows=softRows.indices.filter{!passive[fieldCount+$0]}.map{softRows[$0]}
                    updateReducedRows(passive)
                    var prefix=0
                    if constrainedRows==previousRows {
                        while prefix<min(size,previousFields.count),fields[prefix]==previousFields[prefix] {prefix += 1}
                    }
                    var lower=Array(repeating:0.0,count:size*size)
                    if prefix>0 {
                        passiveFactorPrefixHits += 1
                        if prefix==size {passiveFactorFullHits += 1}
                        passiveFactorReusedRows += prefix
                        let previousSize=previousFields.count
                        for i in 0..<prefix {for j in 0...i {
                            lower[i*size+j]=previousLower[i*previousSize+j]
                        }}
                    }
                    var fitted=Array(repeating:0.0,count:fieldCount)
                    var reducedRHS=Array(repeating:0.0,count:size)
                    // Schur elimination of active diagonal slack: only rows
                    // without free separation slack constrain the field solve.
                    for i in 0..<size {
                        let u=fields[i]
                        reducedRHS[i]=contactRHS[u]
                        if i<prefix {continue}
                        for j in 0...i {
                            let v=fields[j]
                            var value=materialPreferenceScale*(compliance*motionMetric[u*fieldCount+v]+bulkMetric[u*fieldCount+v])+(u==v ? metricRoundoff:0)
                            value += contactGram[max(u,v)*fieldCount+min(u,v)]
                            for k in 0..<j {value -= lower[i*size+k]*lower[j*size+k]}
                            if i==j {
                                guard value>0,value.isFinite else{return nil}
                                lower[i*size+j]=value.squareRoot()
                            } else {lower[i*size+j]=value/lower[j*size+j]}
                        }
                        passiveFactorBuiltRows += 1
                    }
                    previousFields=fields;previousRows=constrainedRows;previousLower=lower
                    for i in 0..<size {
                        for j in 0..<i {reducedRHS[i] -= lower[i*size+j]*reducedRHS[j]}
                        reducedRHS[i] /= lower[i*size+i]
                    }
                    if size>0 {for i in stride(from:size-1,through:0,by:-1) {
                        for j in (i+1)..<size {reducedRHS[i] -= lower[j*size+i]*reducedRHS[j]}
                        reducedRHS[i] /= lower[i*size+i]
                        fitted[fields[i]]=reducedRHS[i]
                    }}
                    // Reuse the field Cholesky for the active gap equalities.
                    // The Schur block is at most the independent field rank;
                    // slack coordinates never enlarge this factor.
                    var kept:[Int]=[],inverseRows:[[Double]]=[]
                    var gapLower:[[Double]]=[],gapRHS:[Double]=[],rowScales:[Double]=[]
                    for k in boundGaps {
                        let row=fields.map{c[k*fieldCount+$0]}
                        let norm=row.reduce(0.0){$0+$1*$1}.squareRoot()
                        let fullNorm=(0..<fieldCount).reduce(0.0){sum,j in
                            let value=c[k*fieldCount+j];return sum+value*value
                        }.squareRoot()
                        // A row can lose its rank when its supporting fields
                        // leave the face. Do not magnify its roundoff tail into
                        // a unit equality with an enormous multiplier.
                        if norm<=64*Double.ulpOfOne*fullNorm {continue}
                        let a=row.map{$0/norm}
                        var z=a
                        for i in 0..<size {
                            for j in 0..<i {z[i] -= lower[i*size+j]*z[j]}
                            z[i] /= lower[i*size+i]
                        }
                        if size>0 {for i in stride(from:size-1,through:0,by:-1) {
                            for j in (i+1)..<size {z[i] -= lower[j*size+i]*z[j]}
                            z[i] /= lower[i*size+i]
                        }}
                        let diagonal=zip(a,z).reduce(0.0){$0+$1.0*$1.1}
                        var l:[Double]=[]
                        for j in kept.indices {
                            var value=zip(a,inverseRows[j]).reduce(0.0){$0+$1.0*$1.1}
                            for q in 0..<j {value -= l[q]*gapLower[j][q]}
                            l.append(value/gapLower[j][j])
                        }
                        let pivot=diagonal-l.reduce(0.0){$0+$1*$1}
                        // A dependent active equality adds no geometric freedom.
                        // Keep a canonical independent face, not a singular KKT.
                        if pivot<=64*Double.ulpOfOne*diagonal {continue}
                        l.append(pivot.squareRoot())
                        kept.append(k);inverseRows.append(z);gapLower.append(l);rowScales.append(norm)
                        gapRHS.append(target[k]/norm-zip(a,reducedRHS).reduce(0.0){$0+$1.0*$1.1})
                    }
                    // Geometric activity is not the rank of the Schur basis.
                    // A dependent row was reached and remains a real boundary.
                    // Keep it active so roundoff cannot re-admit the same zero-
                    // travel bound forever. Re-evaluate its rank on every face,
                    // since another field may enter or a basis row may leave.
                    for i in kept.indices {
                        for j in 0..<i {gapRHS[i] -= gapLower[i][j]*gapRHS[j]}
                        gapRHS[i] /= gapLower[i][i]
                    }
                    if !kept.isEmpty {for i in stride(from:kept.count-1,through:0,by:-1) {
                        for j in (i+1)..<kept.count {gapRHS[i] -= gapLower[j][i]*gapRHS[j]}
                        gapRHS[i] /= gapLower[i][i]
                    }}
                    var independentMultipliers:[Int:Double]=[:]
                    for i in kept.indices {independentMultipliers[kept[i]]=gapRHS[i]/rowScales[i]}
                    // Dependent geometric rows carry no separate multiplier;
                    // only the independent subset enters the factor and force.
                    gapMultipliers=boundGaps.map{independentMultipliers[$0] ?? 0}
                    for i in fields.indices {
                        var value=reducedRHS[i]
                        for j in kept.indices {value += inverseRows[j][i]*gapRHS[j]}
                        fitted[fields[i]]=value
                    }
                    return active.map {v in
                        if v<fieldCount {return fitted[v]}
                        let k=softRows[v-fieldCount]
                        var slack = -target[k]
                        for j in fields {slack += c[k*fieldCount+j]*fitted[j]}
                        return slack
                    }
                }
                var result=zero,residual=unilateralRHS
                // Diagonal coordinate scaling makes the stopping residual
                // independent of each field's arbitrary amplitude/units.
                let coordinateScale=(0..<count).map{max(diagonalEntry($0),Double.leastNormalMagnitude).squareRoot()}
                let scale=(0..<count).map{abs(unilateralRHS[$0])/coordinateScale[$0]}.max() ?? 0
                if scale==0 {return (Array(result.prefix(fieldCount)),0,0)}
                let tolerance=Double.ulpOfOne.squareRoot()*scale
                let sweeps=0
                var kkt=scale
                // This frozen solve starts from zero, not a previous solution.
                // A column-order CD sweep densely seeds weak/correlated fields
                // that then require expensive blocking-face exits. Start at the
                // feasible origin and let the same normalized KKT rule admit
                // only useful fields/slacks. Bound exits and re-entry below keep
                // every feasible objective decrease; no failure resets progress.
                // Local 2D coordinates are free signed variables, not a pair
                // of opposing nonnegative columns fighting at the origin.
                var passive=unrestricted
                // At zero physical motion, a legal gap already has its exact
                // slack -target. Admit those algebraic coordinates together,
                // not one active-set transition per known open gap. Physical
                // field coefficients remain zero, with an empty field face.
                // passiveSolution Schur-eliminates these diagonal slacks; they
                // do not enlarge its field-only factorization.
                for (slot,k) in softRows.enumerated() where target[k]<0 {
                    let v=fieldCount+slot
                    result[v] = -target[k];passive[v]=true
                    subtractColumn(v,result[v],&residual)
                }
                kkt=0
                for i in 0..<count {
                    let projected=(unrestricted[i] || result[i]>0) ? abs(residual[i]):max(0,residual[i])
                    kkt=max(kkt,projected/coordinateScale[i])
                }
                var directFactors=0
                var previousAdmissionMotion:[[Vector2]]?=nil
                var previousAdmissionEnergy=0.0
                func physicalMotion()->[[Vector2]] {
                    var motion=positions.map{Array(repeating:Vector2.zero,count:$0.count)}
                    for j in 0..<fieldCount where result[j] != 0 {
                        let field=branches[j],amount=result[j]
                        for v in field.fieldA.indices {motion[field.a.body][v] += field.fieldA[v]*amount}
                        if field.a.body != field.b.body {
                            for v in field.fieldB.indices {motion[field.b.body][v] += field.fieldB[v]*amount}
                        }
                    }
                    return motion
                }
                func physicalEnergy()->Double {
                    var energy=0.0
                    for i in 0..<fieldCount {for j in 0..<fieldCount {
                        let metric=materialPreferenceScale*(compliance*motionMetric[i*fieldCount+j]+bulkMetric[i*fieldCount+j])+(i==j ? metricRoundoff:0)
                        energy += 0.5*result[i]*metric*result[j]
                    }}
                    for k in softRows {
                        var remaining=target[k]
                        for j in 0..<fieldCount {remaining -= c[k*fieldCount+j]*result[j]}
                        if remaining>0 {energy += 0.5*observations[k].weight*remaining*remaining}
                    }
                    return energy
                }
                // A numerical/cycling work guard, not World iterations. A guard
                // exit or failed factor keeps the current feasible progress.
                // Keep the previous work guard; fewer algebraic variables is
                // not an excuse to terminate a useful physical direction early.
                let transitionBudget=max(1,3*(fieldCount+observations.count-edgeDomainObservationCount))
                for _ in 0..<transitionBudget {
                    if kkt<=tolerance {break}
                    var active=(0..<count).filter{passive[$0]}
                    if active.isEmpty {
                        for i in 0..<count where !passive[i] {
                            if residual[i]/coordinateScale[i]>tolerance {passive[i]=true}
                        }
                        active=(0..<count).filter{passive[$0]}
                        if active.isEmpty {break}
                    }
                    directFactors += 1
                    guard let coupled=passiveSolution(active,passive) else{break}
                    let size=active.count
                    guard coupled.allSatisfy({$0.isFinite}) else{break}
                    var direction=zero,limit=1.0,blocking:Int?=nil
                    for i in 0..<size {
                        let v=active[i],d=coupled[i]-result[v]
                        direction[v]=d
                        if !unrestricted[v],coupled[i]<=0,d<0 {
                            let boundary=result[v]/(-d)
                            if boundary<=limit {limit=boundary;blocking=v}
                        }
                    }
                    var blockingGap:Int?=nil
                    for k in hardGapRows where !boundGaps.contains(k) {
                        var margin = -target[k],rate=0.0
                        for j in 0..<fieldCount {
                            margin += c[k*fieldCount+j]*result[j]
                            rate += c[k*fieldCount+j]*direction[j]
                        }
                        if rate<0 {
                            let boundary=max(0,margin)/(-rate)
                            if boundary<=limit {limit=boundary;blockingGap=k;blocking=nil}
                        }
                    }
                    var hd=zero
                    for j in active {addColumn(j,direction[j],&hd)}
                    var slope=0.0,curvature=0.0
                    for i in active {
                        slope += residual[i]*direction[i]
                        curvature += direction[i]*hd[i]
                    }
                    var reachedGap=false,reachedCoordinate=false
                    if limit==0,let gap=blockingGap {
                        boundGaps.append(gap);reachedGap=true
                    } else if limit==0,let blocking {
                        // A newly admitted coordinate may immediately hit zero.
                        // Drop that bound, never discard the remaining iterate.
                        result[blocking]=0;passive[blocking]=false;reachedCoordinate=true
                    } else if slope>0,curvature>0,slope.isFinite,curvature.isFinite {
                        let alpha=min(limit,slope/curvature)
                        for i in active {
                            let value=result[i]+alpha*direction[i]
                            result[i]=unrestricted[i] ? value:max(0,value)
                        }
                        if alpha==limit {
                            if let gap=blockingGap {
                                boundGaps.append(gap);reachedGap=true
                            } else if let blocking {
                                result[blocking]=0;passive[blocking]=false;reachedCoordinate=true
                            }
                        }
                    } else {
                        // Already stationary on this face (up to roundoff).
                        // The KKT check below can still admit an excluded field.
                    }
                    // Recompute rather than accumulating cancellation across
                    // face changes in nearly dependent material fields.
                    residual=unilateralRHS
                    for j in 0..<count {subtractColumn(j,result[j],&residual)}
                    if reachedGap || reachedCoordinate {kkt=scale;continue}
                    // Negative multipliers release an obsolete gap face. This
                    // is a normal QP active-set exit, not another geometry solve.
                    // Use the SAME scaled force precision as field KKT.
                    // A negative multiplier below that precision must not drop
                    // a touching gap only to bind it again at zero travel.
                    // This changes no geometric boundary or gap tolerance.
                    var releaseGap:Int?=nil,releaseViolation=tolerance
                    for index in gapMultipliers.indices where gapMultipliers[index]<0 {
                        let k=boundGaps[index]
                        var violation=0.0
                        for j in 0..<fieldCount {
                            violation=max(violation,abs(c[k*fieldCount+j]*gapMultipliers[index])/coordinateScale[j])
                        }
                        if violation>releaseViolation {releaseViolation=violation;releaseGap=index}
                    }
                    if let exit=releaseGap {
                        boundGaps.remove(at:exit);gapMultipliers.remove(at:exit)
                        kkt=scale;continue
                    }
                    for (index,k) in boundGaps.enumerated() {
                        for j in 0..<fieldCount {residual[j] += c[k*fieldCount+j]*gapMultipliers[index]}
                    }
                    kkt=0
                    for i in 0..<count {
                        let projected=(unrestricted[i] || result[i]>0) ? abs(residual[i]):max(0,residual[i])
                        kkt=max(kkt,projected/coordinateScale[i])
                    }
                    // Compare only at the next admission boundary: the last
                    // improving block has undergone the complete joint solve,
                    // hard-gap line search and all zero-bound exits. Never stop
                    // merely because one newly admitted coordinate hit zero.
                    // Reuse the existing contact skin (<=50 micrometres) as the
                    // invisible motion scale, and its unit-weight spring energy.
                    // Keep this feasible response, not a coefficient-KKT polish
                    // through thousands of physically indistinguishable faces.
                    let admissionMotion=physicalMotion(),admissionEnergy=physicalEnergy()
                    if let previous=previousAdmissionMotion {
                        var change=0.0,motion=0.0
                        for bi in positions.indices {for v in positions[bi].indices {
                            change=max(change,(admissionMotion[bi][v]-previous[bi][v]).lengthSquared)
                            motion=max(motion,admissionMotion[bi][v].lengthSquared)
                        }}
                        if motion>0,change<=gap*gap,
                           abs(previousAdmissionEnergy-admissionEnergy)<=0.5*gap*gap {
                            physicalResponseStalled=true
                            break
                        }
                    }
                    previousAdmissionMotion=admissionMotion
                    previousAdmissionEnergy=admissionEnergy
                    // Coupled hard gaps can require two inactive coordinates
                    // to move together. Greedily admitting only the largest
                    // gradient repeatedly chooses a field whose solo feasible
                    // direction is zero, starving its necessary partner.
                    // Admit the improving block at the SAME KKT precision;
                    // the existing joint solve and boundary exits still own
                    // feasibility. This is not a dense nonzero warm start.
                    if reachedCoordinate {continue}
                    var entered=false
                    for i in 0..<count where !passive[i] {
                        if residual[i]/coordinateScale[i]>tolerance {
                            passive[i]=true;entered=true
                        }
                    }
                    if !entered {break}
                }
                coordinateSweeps += sweeps
                coordinateResidual=max(coordinateResidual,kkt/scale)
                coordinateConverged = coordinateConverged && kkt<=tolerance
                if Self.captureFrozenSystem {
                    Self.contactCaptureSequence &+= 1
                    // World currently performs three late material rounds.
                    // Keep those latest rounds even if the App never clears.
                    if Self.capturedFrozenSystems.count==3 {Self.capturedFrozenSystems.removeFirst()}
                    let snapshot:[String:Any] = ["event":"r141-contact-frozen-system", "source":"late-material-position",
                        "contactCaptureSequence":Self.contactCaptureSequence,
                        "activeFaceAttempts":directFactors,
                        "passiveFactorFullHits":passiveFactorFullHits,
                        "passiveFactorBuiltRows":passiveFactorBuiltRows,
                        "positions":positions.map{$0.map{[$0.x,$0.y]}},
                        "fields":branches.map{r -> [String:Any] in
                            ["bodyAIndex":r.a.body,"bodyBIndex":r.b.body,"unrestricted":r.unrestricted,
                             "fieldA":r.fieldA.map{[$0.x,$0.y]},"fieldB":r.fieldB.map{[$0.x,$0.y]}]
                        },
                        "unrestrictedFields":branches.indices.filter{branches[$0].unrestricted},
                        "materialPreferenceScale":materialPreferenceScale,
                        "trackingRHS":trackingRHS,"tracksPreparedDesired":desiredPositions != nil,
                        "preparedDesiredPositions":desiredPositions?.map{$0.map{[$0.x,$0.y]}} ?? [],
                        "materialResponseFilteredBodies":materialResponseFilteredBodies,
                        "materialResponseFailures":materialResponseFailures,
                        "edgeDomainObservations":edgeDomainObservationCount,
                        "softRows":softRows,"hardGapRows":hardGapRows,"activeGapRows":boundGaps,"gapMultipliers":gapMultipliers,
                        "dimension":fieldCount, "observations":observations.count, "h":h, "rhs":Array(unilateralRHS.prefix(fieldCount)),
                        "c":c, "target":target, "weights":observations.map{$0.hardGap ? 0:$0.weight},
                        "coefficients":Array(result.prefix(fieldCount)), "separationSlack":Array(result.dropFirst(fieldCount)), "objective":"unilateral", "coordinateSweeps":sweeps,
                        "coordinateMaxRelativeKKT":kkt/scale, "coordinateConverged":kkt<=tolerance,
                        "physicalResponseStalled":physicalResponseStalled]
                    Self.capturedFrozenSystems.append(snapshot)
                    if directFactors>Self.worstCapturedFaceAttempts {
                        Self.worstCapturedFaceAttempts=directFactors
                        Self.worstCapturedFrozenSystem=snapshot
                    }
                }
                return (Array(result.prefix(fieldCount)),sweeps,directFactors)
            }
            // Position and velocity start with the same factorization but own
            // separate active sets. A separating velocity must not inherit a
            // column decision made for the position target (or vice versa).
            var active=all,lower=firstFactor,solves=0,refactors=0
            while !active.isEmpty {
                let size=active.count
                var x=Array(repeating:0.0,count:size)
                for i in 0..<size {
                    x[i]=rhs[active[i]]
                    for j in 0..<i {x[i] -= lower[i*size+j]*x[j]}
                    x[i] /= lower[i*size+i]
                }
                for i in stride(from:size-1,through:0,by:-1) {
                    for j in (i+1)..<size {x[i] -= lower[j*size+i]*x[j]}
                    x[i] /= lower[i*size+i]
                }
                solves += 1
                guard x.allSatisfy({$0.isFinite}) else{return (zero,solves,refactors)}
                let kept=x.indices.filter{x[$0]>=0}
                if kept.count==size {
                    var result=zero
                    for i in x.indices {result[active[i]]=x[i]}
                    // The exact minimum on this retained subspace is feasible;
                    // zero belongs to the same subspace, so its ridge objective
                    // cannot exceed zero response (up to floating-point error).
                    return (result,solves,refactors)
                }
                active=kept.map{active[$0]}
                if active.isEmpty {return (zero,solves,refactors)}
                guard let reduced=factor(active) else{return (zero,solves,refactors)}
                lower=reduced;refactors += 1
            }
            return (zero,solves,refactors)
        }
        var positionResult=runResponse ? (values:Array(repeating:0.0,count:count),solves:0,refactors:0):solve(depth)
        // Current approach/friction use the original raw contacts, not a new
        // zero-speed condition on still-open gaps selected by position alone.
        let velocityResult = desiredPositions == nil ? solve(closing):(values:Array(repeating:0.0,count:count),solves:0,refactors:0)
        let probeSolves=positionResult.solves,probeRefactors=positionResult.refactors
        let primaryObservationCount=observations.count
        var closureObservationCount=0
        if !runResponse {
        // One algebraic proposal, never written to the bodies. Use its known
        // displacement envelope to find currently legal cross-loop gaps that
        // this same field would close. No swept geometry or World retry.
        var proposal=positions.map{Array(repeating:Vector2.zero,count:$0.count)}
        for j in branches.indices where positionResult.values[j]>0 {
            let r=branches[j],amount=positionResult.values[j]
            for v in r.fieldA.indices {proposal[r.a.body][v] += r.fieldA[v]*amount}
            if r.a.body != r.b.body {
                for v in r.fieldB.indices {proposal[r.b.body][v] += r.fieldB[v]*amount}
            }
        }
        // A direct, finite local estimate from each run's own separating
        // demand. This is not a joint solve and does not enumerate all possible
        // amplitudes. Actual terminal geometry still owns unexpected new contact.
        var localReach=positions.map{Array(repeating:0.0,count:$0.count)}
        if runResponse {
            for r in branches {
                let own=(fieldSample(r,r.a)-fieldSample(r,r.b)).dot(r.normal)
                if r.searchAmplitude==0 && own<=0 {continue}
                let amplitude=r.searchAmplitude>0 ? r.searchAmplitude:r.depth/own
                for v in r.fieldA.indices {localReach[r.a.body][v] += r.fieldA[v].length*amplitude}
                if r.a.body != r.b.body {
                    for v in r.fieldB.indices {localReach[r.b.body][v] += r.fieldB[v].length*amplitude}
                }
            }
        }
        let bodyReach=localReach.map{$0.max() ?? 0}
        func canClose(_ a:NumericalFeature,_ b:NumericalFeature,_ n:Vector2)->Bool {
            branches.contains {branch in
                let change=(fieldSample(branch,a)-fieldSample(branch,b)).dot(n)
                return branch.unrestricted ? change != 0:change<0
            }
        }
        struct SelfSite:Hashable {let body:Int,vertex:Int,hostLoop:Int}
        let existingSelf=Set(samples.filter{$0.a==$0.b}.map{
            SelfSite(body:$0.a,vertex:$0.vertex,hostLoop:balloons[$0.b].loopOfVertex[$0.edge])
        })
        struct LoopPair:Hashable {let body:Int,low:Int,high:Int}
        var closureGroups:[LoopPair:[Observation]]=[:],closureOrder:[LoopPair]=[]
        for (bi,body) in balloons.enumerated() where body.mainCrossLoopContactEnabled {
            let pose=positions[bi],loops=body.loopRanges
            if runResponse ? bodyReach[bi]==0:proposal[bi].allSatisfy({$0 == .zero}) {continue}
            let ids=loops.map{Array($0.start..<($0.start+$0.count))}
            let domains=ids.map { vertices -> MaterialDomainIndex in
                MaterialDomainIndex(positions:vertices.map{pose[$0]},
                    next:vertices.indices.map{($0+1)%vertices.count},includeContactSearch:true)
            }
            let reach=ids.map{vertices in vertices.map{runResponse ? localReach[bi][$0]:proposal[bi][$0].length}.max() ?? 0}
            for ai in loops.indices {for bj in loops.indices where ai != bj {
                let key=LoopPair(body:bi,low:min(ai,bj),high:max(ai,bj))
                for v in ids[ai] {
                    if existingSelf.contains(SelfSite(body:bi,vertex:v,hostLoop:bj)) {continue}
                    let p=pose[v]
                    if domains[bj].contains(p) != (bj==0) {continue}
                    let radius=(runResponse ? localReach[bi][v]:proposal[bi][v].length)+reach[bj]+gap
                    guard let near=domains[bj].nearestBoundary(to:p,within:radius) else{continue}
                    let edge=ids[bj][near.edge],ab=pose[body.nextVertex[edge]]-pose[edge]
                    let n=(p-near.point).normalized(or:Vector2(x:-ab.y,y:ab.x).normalized(or:Vector2(x:0,y:1)))
                    let a=NumericalFeature(body:bi,edge:v,fraction:0)
                    let b=NumericalFeature(body:bi,edge:edge,fraction:near.fraction)
                    let remaining=min(0,gap-near.distance)
                    if runResponse {
                        if !canClose(a,b,n) {continue}
                    } else if (sample(proposal[bi],a)-sample(proposal[bi],b)).dot(n)>=remaining {continue}
                    let arc=0.5*(body.restEdgeLengths[body.prevVertex[v]]+body.restEdgeLengths[v])
                    if arc<=0 {continue}
                    if closureGroups[key]==nil {closureOrder.append(key)}
                    closureGroups[key,default:[]].append(Observation(a:a,b:b,n:n,depth:remaining,
                        weight:arc,velocity:false))
                }
            }}
        }
        for key in closureOrder {
            let group=closureGroups[key]!,total=group.reduce(0.0){$0+$1.weight}
            for r in group {
                observations.append(Observation(a:r.a,b:r.b,n:r.n,depth:r.depth,
                    weight:r.weight/total,velocity:false,hardGap:runResponse))
            }
        }
        // The same provisional field can close a currently legal gap to a
        // DIFFERENT body, not just the hole of its own body. Observe all eligible
        // nearby body pairs, including pairs absent from the initial penetration
        // rows. World supplies collision policy; the probe supplies spatial reach.
        // Reuse the one existing augmented solve, never write/retry a proposal.
        if rawMaterialFields && !externalClosurePairs.isEmpty {
            let reach=runResponse ? bodyReach:proposal.map { $0.map{$0.length}.max() ?? 0 }
            let boxes=balloons.map{$0.solverBoundingBox}
            var domains:[Int:MaterialDomainIndex]=[:]
            for (lo,hi) in externalClosurePairs {
                let radius=reach[lo]+reach[hi]+gap
                if reach[lo]==0 && reach[hi]==0 {continue}
                let aBox=boxes[lo],bBox=boxes[hi]
                if aBox.maxX+radius<bBox.minX || bBox.maxX+radius<aBox.minX ||
                    aBox.maxY+radius<bBox.minY || bBox.maxY+radius<aBox.minY {continue}
                var group:[Observation]=[],total=0.0
                for (bi,bj) in [(lo,hi),(hi,lo)] {
                    if domains[bj]==nil {
                        domains[bj]=MaterialDomainIndex(positions:positions[bj],
                            next:balloons[bj].nextVertex,includeContactSearch:true)
                    }
                    let domain=domains[bj]!,body=balloons[bi]
                    let sharesNode = closureExcludedVertices?.sharesNode(bi, bj) == true
                    for v in positions[bi].indices {
                        if sharesNode && closureExcludedVertices?.vertices[bi].contains(v)==true {continue}
                        let p=positions[bi][v],searchReach=(runResponse ? localReach[bi][v]:proposal[bi][v].length)+reach[bj]+gap
                        guard let near=domain.nearestBoundary(to:p,within:searchReach,
                            excluding:sharesNode ? closureExcludedVertices?.vertices[bj]:nil) else{continue}
                        // Existing penetrating points already own positive rows.
                        // Only preserve a free gap here, never invent repulsion.
                        if domain.contains(p) {continue}
                        let e=near.edge,ab=positions[bj][balloons[bj].nextVertex[e]]-positions[bj][e]
                        let n=(p-near.point).normalized(or:Vector2(x:ab.y,y:-ab.x).normalized(or:Vector2(x:1,y:0)))
                        let a=NumericalFeature(body:bi,edge:v,fraction:0)
                        let b=NumericalFeature(body:bj,edge:e,fraction:near.fraction)
                        let remaining=min(0,gap-near.distance)
                        if runResponse {
                            if !canClose(a,b,n) {continue}
                        } else if (sample(proposal[bi],a)-sample(proposal[bj],b)).dot(n)>=remaining {continue}
                        let arc=0.5*(body.restEdgeLengths[body.prevVertex[v]]+body.restEdgeLengths[v])
                        if !(arc>0) {continue}
                        group.append(Observation(a:a,b:b,n:n,depth:remaining,weight:arc,velocity:false))
                        total += arc
                    }
                }
                if total>0 {
                    for row in group {
                        observations.append(Observation(a:row.a,b:row.b,n:row.n,depth:row.depth,
                            weight:row.weight/total,velocity:false,hardGap:runResponse))
                    }
                }
            }
        }
        closureObservationCount=observations.count-primaryObservationCount
        } else {
            // Existing penetration remains a recovery objective, but its own
            // frozen normal may not be driven deeper. New legal topology is
            // handled by one geometric event step, not predicted gap rows.
            // Current capsule contacts constrain the direction before solving.
            // Reuse built candidates, not a field-reach prediction scan. This
            // includes reference bodies moved by the joint static response.
            for row in currentLegalContacts {
                observations.append(Observation(
                    a:NumericalFeature(body:row.a,edge:row.vertex,fraction:0),
                    b:NumericalFeature(body:row.b,edge:row.edge,fraction:row.fraction),
                    n:row.normal,depth:min(0,(row.separationGap ?? gap)-row.distance),weight:0,
                    velocity:false,hardGap:true))
            }
            let penetrating=observations.filter{!$0.hardGap && !$0.staticBoundary && $0.depth>0}
            for row in penetrating {
                observations.append(Observation(a:row.a,b:row.b,n:row.n,depth:0,
                    weight:0,velocity:false,hardGap:true))
            }
        }
        if closureObservationCount>0 || runResponse {
            // Negative targets retain the original free gap. They do not demand
            // separation from an already legal pose. One frozen-system update,
            // same fields and bounded nonnegative solve; no candidate writeback.
            assemble()
            if !rawMaterialFields {
                guard let lower=factor(all) else{return}
                firstFactor=lower
            }
            finishStage("constraintAssembly")
            positionResult=solve(depth)
            finishStage("positionSolve")
        }
        var displacement=positionResult.values
        let impulse=velocityResult.values
        var delta=positions.map{Array(repeating:Vector2.zero,count:$0.count)},velocity=delta
        func add(_ field:[Vector2],_ body:Int,_ position:Double,_ speed:Double) {
            if position==0 && speed==0 {return}
            for v in field.indices {delta[body][v] += field[v]*position;velocity[body][v] += field[v]*speed}
        }
        if runResponse && desiredPositions == nil {
            // Match the solver's sqrt-epsilon precision in physical space.
            // A numerically zero FIELD must not add a picometre relative drift
            // to a translating contact patch and globally stop the event step.
            // Keep all finite material motion; this is not a physical move cap.
            let peaks=branches.indices.map { i -> Double in
                let r=branches[i]
                let peakA=r.fieldA.reduce(0.0){max($0,$1.lengthSquared)}
                let peakB=r.fieldB.reduce(0.0){max($0,$1.lengthSquared)}
                return abs(displacement[i])*max(peakA,peakB).squareRoot()
            }
            let numericalZero=Double.ulpOfOne.squareRoot()*max(capsuleRadius,peaks.max() ?? 0)
            for i in displacement.indices where peaks[i]<=numericalZero {displacement[i]=0}
        }
        for i in branches.indices {
            let r=branches[i]
            add(r.fieldA,r.a.body,displacement[i],impulse[i])
            if r.a.body != r.b.body {add(r.fieldB,r.b.body,displacement[i],impulse[i])}
        }
        var geometricStepFraction=1.0,geometricEventPairs=0
        var geometricEventCause:[String:Any]=[:]
        if runResponse {
            let event=limitMaterialDirection(samples,balloons:balloons,positions:positions,delta:&delta,
                currentLegalContacts:currentLegalContacts,externalClosurePairs:externalClosurePairs,
                closureExcludedVertices:closureExcludedVertices,materialLayers:desiredPositions != nil,
                deferredStaticSides:deferredStaticSides,staticWindowSides:staticWindowSides,preparedPose:preparedPose)
            geometricStepFraction=event.fraction;geometricEventPairs=event.pairs
            geometricEventCause=event.cause
            if Self.captureFrozenSystem,let index=Self.capturedFrozenSystems.indices.last {
                Self.capturedFrozenSystems[index]["geometricStepFraction"]=geometricStepFraction
                Self.capturedFrozenSystems[index]["geometricEventCause"]=geometricEventCause
                Self.capturedFrozenSystems[index]["appliedCoefficients"]=displacement.map{$0*geometricStepFraction}
                if let sequence=Self.worstCapturedFrozenSystem?["contactCaptureSequence"] as? UInt64,
                   sequence==Self.contactCaptureSequence {
                    Self.worstCapturedFrozenSystem=Self.capturedFrozenSystems[index]
                }
            }
        }
        let normalVelocity=velocity
        for i in branches.indices where impulse[i]>0 {
            let r=branches[i]
            if !r.velocityEnabled || r.frictionCoefficient<=0 || r.a.body==r.b.body {continue}
            let tangent=Vector2(x:-r.normal.y,y:r.normal.x)
            let slide=(initialStep[i]+sample(normalVelocity[r.a.body],r.a)-sample(normalVelocity[r.b.body],r.b)).dot(tangent)
            if slide==0 {continue}
            let direction=slide>0 ? tangent * -1:tangent
            let (fa,fb)=fields(r.a,r.b,direction,r.ka,r.kb)
            let mobility=(sample(fa,r.a)-sample(fb,r.b)).dot(direction)
            guard mobility>0 else{continue}
            let amount=min(abs(slide)/(mobility+compliance),r.frictionCoefficient*impulse[i])
            add(fa,r.a.body,0,amount);add(fb,r.b.body,0,amount)
        }
        var maxD=0.0,maxH=0.0,maxNet=0.0
        for (bi,body) in balloons.enumerated() {for v in positions[bi].indices {
            let d=delta[bi][v],history=d-velocity[bi][v]
            maxD=max(maxD,d.lengthSquared);maxH=max(maxH,history.lengthSquared);maxNet=max(maxNet,velocity[bi][v].lengthSquared)
            if d != .zero {body.displace(vertex:v,by:d)}
            if desiredPositions == nil && history != .zero {body.shiftPrevious(vertex:v,by:history)}
            if body.provenanceFailureReason != nil {return}
        }}
        finishStage("eventAndWrite")
        if Self.measureContactStages {
            var residual=0.0
            for i in observations.indices {
                var delivered=0.0
                for j in 0..<count {delivered += c[i*count+j]*displacement[j]*geometricStepFraction}
                residual=max(residual,depth[i]-delivered)
            }
            let observation:[String:Any]=["event":"r141-contact-response-scalars",
                "stageCostMS":stageCostMS,"directPreparedTarget":false,
                "originalHardRows":originalHardRows,"solverHardRows":solverHardRows,
                "deferredStaticRows":deferredStaticSides.count,
                "rows":samples.count,"primaryRows":samples.count,"branches":count,"aggregation":runResponse ? "separating-run-incremental-bulk-once":(rawMaterialFields ? "raw-material-fields-raw-observations":"material-branch-raw-observations"),
                "observations":primaryObservationCount,"closureObservations":closureObservationCount,
                "edgeDomainObservations":edgeDomainObservationCount,
                "materialPreferenceScale":materialPreferenceScale,
                        "trackingRHS":trackingRHS,"tracksPreparedDesired":desiredPositions != nil,
                        "materialResponseFilteredBodies":materialResponseFilteredBodies,
                        "materialResponseFailures":materialResponseFailures,
                "geometricStepFraction":geometricStepFraction,"geometricEventPairs":geometricEventPairs,
                "geometricEventCause":geometricEventCause,
                "currentLegalContactRows":runResponse ? currentLegalContacts.count:0,
                "positionSolves":positionResult.solves+(closureObservationCount>0 ? probeSolves:0),
                "velocitySolves":velocityResult.solves,
                "factorizations":rawMaterialFields ? positionResult.refactors+velocityResult.refactors+(closureObservationCount>0 ? probeRefactors:0):1+positionResult.refactors+velocityResult.refactors+(closureObservationCount>0 ? 1+probeRefactors:0),
                "coefficientSolver":rawMaterialFields ? "unilateral-feasible-active-set":"legacy-reduced-columns",
                "passiveFactorPrefixHits":passiveFactorPrefixHits,"passiveFactorFullHits":passiveFactorFullHits,
                "passiveFactorReusedRows":passiveFactorReusedRows,"passiveFactorBuiltRows":passiveFactorBuiltRows,
                "coordinateSweeps":coordinateSweeps,"coordinateMaxRelativeKKT":coordinateResidual,
                "coordinateConverged":coordinateConverged,"physicalResponseStalled":physicalResponseStalled,
                "source":samples.contains(where:{$0.velocityEnabled}) ? "early-impact":"late-material",
                "contactCaptureSequence":Self.captureFrozenSystem ? Self.contactCaptureSequence:0,
                "maximumDepthM":depth.max() ?? 0,"maximumBranchResidualM":residual,
                "maximumSampleResidualM":residual,
                "maxPositionDeltaM":maxD.squareRoot(),"maxPreviousDeltaM":maxH.squareRoot(),"maxNetPositionHistoryDeltaM":maxNet.squareRoot()]
            if let data=try? JSONSerialization.data(withJSONObject:observation,options:[.sortedKeys]) {
                FileHandle.standardError.write(data);FileHandle.standardError.write(Data([10]))
            }
        }
    }

    /// Euclidean projection onto a 2D unilateral support cone. Positive
    /// scaling preserves feasibility, so apply the generalized force afterwards.
    private static func projectContactDirection(_ direction:Vector2,onto normals:[Vector2])->Vector2 {
        if normals.allSatisfy({direction.dot($0)>=0}) {return direction}
        var best=Vector2.zero,bestDistance=direction.lengthSquared
        for normal in normals {
            var tangent=Vector2(x:-normal.y,y:normal.x)
            let norm=tangent.lengthSquared
            if norm==0 {continue}
            var along=direction.dot(tangent)
            if along<0 {tangent=tangent * -1;along = -along}
            if along==0 || !normals.allSatisfy({tangent.dot($0)>=0}) {continue}
            let candidate=tangent*(along/norm),distance=(candidate-direction).lengthSquared
            if distance<bestDistance {best=candidate;bestDistance=distance}
        }
        return best
    }

    /// First crossing of `b`'s listed edges along unit `d` from `p`: distance,
    /// crossed edge and the crossing's fraction along it.
    static func rayExit(from p: Vector2, along d: Vector2, edges: [Int], on b: SoftBalloon)
        -> (distance: Double, edge: Int, fraction: Double)? {
        let q = b.solverPositions, next = b.nextVertex
        var best = (distance: Double.infinity, edge: -1, fraction: 0.0)
        for e in edges {
            let a0 = q[e], s = q[next[e]] - a0, w = a0 - p
            let denom = d.x * s.y - d.y * s.x
            if abs(denom) < 1e-18 { continue }
            let t = (w.x * s.y - w.y * s.x) / denom
            let u = (w.x * d.y - w.y * d.x) / denom
            if t > 0 && u >= 0 && u <= 1 && t < best.distance { best = (t, e, u) }
        }
        return best.distance.isFinite ? best : nil
    }

    /// Flat part of the window face actually used by the late normal solve.
    /// Its finite tangential span leaves rounded entries and exits independent.
    struct LateWindowSupport {
        let normal: Vector2
        let offset: Double
        let tangentMin: Double
        let tangentMax: Double

        init?(surface: RoundedRectSDF, normal: Vector2) {
            let frame = surface.rect, r = surface.cornerRadius
            if normal.x == 0 && abs(normal.y) == 1 {
                offset = normal.y > 0 ? frame.maxY : -frame.minY
                tangentMin = frame.minX + r; tangentMax = frame.maxX - r
            } else if normal.y == 0 && abs(normal.x) == 1 {
                offset = normal.x > 0 ? frame.maxX : -frame.minX
                tangentMin = frame.minY + r; tangentMax = frame.maxY - r
            } else { return nil }
            self.normal = normal
        }

        func retainingTangentialPart(_ displacement: Vector2, from p: Vector2) -> Vector2 {
            let normalTravel = displacement.dot(normal)
            let freeGap = max(0, p.dot(normal) - offset)
            guard normalTravel < -freeGap else { return displacement }
            let crossing = p + displacement * (freeGap / -normalTravel)
            let tangent = normal.x == 0 ? crossing.x : crossing.y
            guard tangent > tangentMin && tangent < tangentMax else { return displacement }
            // Clip only the inward part past the face. An existing inward gap
            // isn't projected out here, and the peer doesn't absorb this share.
            return displacement + normal * (-freeGap - normalTravel)
        }
    }

    /// Contact between different material loops of one body has no bulk
    /// translation freedom. Use one combined mode, including its cross terms,
    /// rather than summing the diagonal mobilities of two independent bodies.
    private func materialLayerGap(_ body:SoftBalloon,vertex:Int,edge:Int)->Double {
        let rest=body.restPositions
        let q=PolygonMath.closestPoint(on:rest[edge],rest[body.nextVertex[edge]],to:rest[vertex])
        return min(capsuleRadius,rest[vertex].distance(to:q))
    }

    /// Shared only while one project/commit/event invocation reads its frozen
    /// accepted pose. Desired endpoints and swept deltas have separate geometry.
    /// No ContactSolver storage or cross-round lifetime is introduced.
    private final class PreparedMaterialPose {
        struct LayerPointKey:Hashable {let body:Int,vertex:Int,edge:Int}
        let positions:[[Vector2]],restPositions:[[Vector2]]
        var currentDomains:[Int:MaterialDomainIndex]=[:]
        var restDomains:[Int:MaterialDomainIndex]=[:]
        var layerGaps:[LayerPointKey:Double]=[:]
        var layerGapHits=0
        init(positions:[[Vector2]],balloons:[SoftBalloon]) {
            self.positions=positions
            restPositions=balloons.map{$0.restPositions}
        }
        func currentDomain(_ body:Int,next:[Int])->MaterialDomainIndex {
            if let domain=currentDomains[body] {return domain}
            let domain=MaterialDomainIndex(positions:positions[body],next:next,includeContactSearch:true)
            currentDomains[body]=domain
            return domain
        }
        func restDomain(_ body:Int,next:[Int])->MaterialDomainIndex {
            if let domain=restDomains[body] {return domain}
            let domain=MaterialDomainIndex(positions:restPositions[body],next:next)
            restDomains[body]=domain
            return domain
        }
    }

    // A distant part of the SAME ring can bound a real strip of material
    // (ear/stem/neck), not an air gap. Use the authored visible material chord
    // rather than a shape name or vertex table to identify that responsibility.
    private func sameLoopMaterialLayerGap(_ body:SoftBalloon,vertex:Int,edge:Int,
        bodyIndex:Int,preparedPose:PreparedMaterialPose)->Double {
        let key=PreparedMaterialPose.LayerPointKey(body:bodyIndex,vertex:vertex,edge:edge)
        if let value=preparedPose.layerGaps[key] {
            preparedPose.layerGapHits += 1
            return value
        }
        func compute()->Double {
            let pose=preparedPose.positions[bodyIndex]
            guard body.loopOfVertex[vertex]==body.loopOfVertex[edge] else {return 0}
            let domain=preparedPose.currentDomain(bodyIndex,next:body.nextVertex)
            let next=body.nextVertex[edge]
            let q=PolygonMath.closestPoint(on:pose[edge],pose[next],to:pose[vertex])
            guard domain.windingNumber((pose[vertex]+q)*0.5)>0 else {return 0}
            let rest=preparedPose.restPositions[bodyIndex],p=rest[vertex]
            let r=PolygonMath.closestPoint(on:rest[edge],rest[next],to:p)
            let restDomain=preparedPose.restDomain(bodyIndex,next:body.nextVertex)
            guard restDomain.windingNumber((p+r)*0.5)>0 else {return 0}
            let chord=r-p
            let minX=min(p.x,r.x),maxX=max(p.x,r.x),minY=min(p.y,r.y),maxY=max(p.y,r.y)
            // The rest chord must not pass through another boundary/air pocket.
            for e in rest.indices {
                let e1=body.nextVertex[e]
                if e==edge || e==vertex || e1==vertex {continue}
                let a=rest[e],b=rest[e1]
                if max(a.x,b.x)<minX || min(a.x,b.x)>maxX || max(a.y,b.y)<minY || min(a.y,b.y)>maxY {continue}
                let ab=b-a
                if chord.cross(a-p)*chord.cross(b-p)<0 && ab.cross(p-a)*ab.cross(r-a)<0 {return 0}
            }
            return min(capsuleRadius,chord.length)
        }
        let value=compute()
        preparedPose.layerGaps[key]=value
        return value
    }

    private func appendCrossLoopRows(balloons:[SoftBalloon],positions:[[Vector2]],
        desiredPositions:[[Vector2]]?,rows:inout [NumericalSample],legal:inout [NumericalSample]) {
        for (bi,body) in balloons.enumerated() where body.mainCrossLoopContactEnabled {
            let pose=positions[bi],loops=body.loopRanges
            let ids=loops.map{Array($0.start..<($0.start+$0.count))}
            let domains=ids.map { vertices -> MaterialDomainIndex in
                let points=vertices.map{pose[$0]},count=vertices.count
                return MaterialDomainIndex(positions:points,next:(0..<count).map{($0+1)%count},includeContactSearch:true)
            }
            let gap=min(capsuleRadius,0.00005)
            let layerEnabled=desiredPositions != nil && Self.materialRunResponseEnabled
            let desiredDomains=layerEnabled ? ids.map { vertices -> MaterialDomainIndex in
                let points=vertices.map{desiredPositions![bi][$0]},count=vertices.count
                return MaterialDomainIndex(positions:points,next:(0..<count).map{($0+1)%count},includeContactSearch:true)
            }:[]
            var included=Set<Int>()
            for ai in loops.indices {for bj in loops.indices where ai != bj {
                let expectedInside=bj==0
                for v in ids[ai] {
                    let p=pose[v],inside=domains[bj].contains(p),valid=inside==expectedInside
                    if let near=domains[bj].nearestBoundary(to:p,within:valid ? (layerEnabled ? capsuleRadius+gap*Double.ulpOfOne.squareRoot():gap):Double.infinity) {
                        let edge=ids[bj][near.edge],t=near.fraction,q=near.point,distance=near.distance
                        let separation=layerEnabled ? materialLayerGap(body,vertex:v,edge:edge):gap
                        let ab=pose[body.nextVertex[edge]]-pose[edge]
                        let fallback=Vector2(x:-ab.y,y:ab.x).normalized(or:Vector2(x:0,y:1))
                        let normal=(valid ? p-q:q-p).normalized(or:fallback)
                        let depth=separation-(valid ? distance:-distance)
                        if depth>0 {
                            rows.append(NumericalSample(a:bi,b:bi,vertex:v,edge:edge,fraction:t,
                                normal:normal,distance:depth,velocityEnabled:false,frictionCoefficient:0))
                        }
                        if layerEnabled {
                            legal.append(NumericalSample(a:bi,b:bi,vertex:v,edge:edge,fraction:t,
                                normal:normal,distance:valid ? distance:-distance,
                                velocityEnabled:false,frictionCoefficient:0,separationGap:separation))
                            included.insert(v*pose.count+edge)
                        }
                    }
                    // Only an actual prepared endpoint entering the finite layer
                    // adds a pair. No field-reach shell or all-pairs closure.
                    if layerEnabled,let targetNear=desiredDomains[bj].nearestBoundary(
                        to:desiredPositions![bi][v],within:capsuleRadius) {
                        let edge=ids[bj][targetNear.edge]
                        let separation=materialLayerGap(body,vertex:v,edge:edge)
                        if targetNear.distance>=separation || included.contains(v*pose.count+edge) {continue}
                        let t=targetNear.fraction,q=pose[edge]*(1-t)+pose[body.nextVertex[edge]]*t
                        let ab=pose[body.nextVertex[edge]]-pose[edge]
                        let fallback=Vector2(x:-ab.y,y:ab.x).normalized(or:Vector2(x:0,y:1))
                        let normal=(valid ? p-q:q-p).normalized(or:fallback)
                        legal.append(NumericalSample(a:bi,b:bi,vertex:v,edge:edge,fraction:t,
                            normal:normal,distance:valid ? p.distance(to:q):-p.distance(to:q),
                            velocityEnabled:false,frictionCoefficient:0,separationGap:separation))
                        included.insert(v*pose.count+edge)
                    }
                }
            }}
        }
    }

    // Fixed authored sampling: nearby pieces of the same material arc bend
    // together; they are not two independent collision surfaces. Reuse the
    // shared numerical untangle neighborhood for late near response and events.
    // Measure the distance between edge intervals, not just their start IDs.
    // Different physical loops (including holes) retain the full pair domain.
    private func isLateMaterialPair(_ body:SoftBalloon,_ i:Int,_ j:Int)->Bool {
        body.isMaterialRemoteSelfIntersectionPair(i,j,localRing:SoftBalloon.numericalSelfContactLocalRing)
    }

    // A point/host near row represents both incident edge pairs. An old
    // crossing excludes its own pair, not a different, still-uncrossed pair
    // whose finite material layer is also guarded by limitMaterialDirection.
    private static func hasUncrossedEligibleIncident(previous:Vector2,point:Vector2,next:Vector2,
        a:Vector2,b:Vector2,previousEligible:Bool,nextEligible:Bool)->Bool {
        func crossesHost(_ p:Vector2,_ q:Vector2)->Bool {
            (q-p).cross(a-p)*(q-p).cross(b-p)<0
                && (b-a).cross(p-a)*(b-a).cross(q-a)<0
        }
        return (previousEligible && !crossesHost(previous,point))
            || (nextEligible && !crossesHost(point,next))
    }

    // Near discovery still uses the authored material neighborhood above.
    // Only actual segment-entry events use this nonadjacent surface domain.
    private func isSurfaceCrossingPair(_ body:SoftBalloon,_ i:Int,_ j:Int)->Bool {
        guard body.loopOfVertex[i]==body.loopOfVertex[j] else {return false}
        let ni=body.nextVertex[i],nj=body.nextVertex[j]
        return i != j && i != nj && ni != j && ni != nj
    }

    // Classify a finite surface feature using the same coordinate-roundoff
    // distance as the geometric event owner. Snap both sides of a numerically
    // identical endpoint; genuinely out-of-segment line roots remain rejected.
    // This is not a contact skin or a positional/force correction.
    private static func finiteSurfaceFraction(point:Vector2,a:Vector2,b:Vector2,
        roundoffDistance:Double)->Double? {
        let edge=b-a,lengthSquared=edge.lengthSquared
        guard lengthSquared>0,lengthSquared.isFinite,roundoffDistance.isFinite,
              roundoffDistance>=0 else {return nil}
        let fraction=(point-a).dot(edge)/lengthSquared
        guard fraction.isFinite else {return nil}
        let length=lengthSquared.squareRoot()
        if abs(fraction)*length<=roundoffDistance {return 0}
        if abs(fraction-1)*length<=roundoffDistance {return 1}
        return fraction>=0 && fraction<=1 ? fraction:nil
    }

    // Called only at an actual entry interval root. Finite endpoint membership
    // and retained-event feature classification share coordinate-roundoff rules.
    private static func surfaceEntryWitness(point:Vector2,motion:Vector2,
        a:Vector2,da:Vector2,b:Vector2,db:Vector2,time:Double,roots:[Double],roundoffDistance:Double)
        -> (fraction:Double,side:Double)? {
        let timeRoundoff=64*Double.ulpOfOne*max(1,abs(time))
        guard roots.contains(where:{abs($0-time)<=timeRoundoff}) else{return nil}
        let e=b-a,de=db-da,q=point-a,dq=motion-da
        let edge=e+de*time,relative=q+dq*time,lengthSquared=edge.lengthSquared
        guard lengthSquared>0,lengthSquared.isFinite else{return nil}
        guard let fraction=finiteSurfaceFraction(point:relative,a:.zero,b:edge,
            roundoffDistance:roundoffDistance) else{return nil}
        let derivative=2*de.cross(dq)*time+de.cross(q)+e.cross(dq)
        guard derivative.isFinite,derivative != 0 else{return nil}
        // With outward=(ey,-ex), the just-before-root side has this sign.
        return (fraction,derivative>0 ? 1:-1)
    }

    // One geometric write-direction owner for both prepared free motion and
    // constrained response. No second event pass or trial pose is introduced.
    private mutating func limitMaterialDirection(_ samples:[NumericalSample],balloons:[SoftBalloon],
        positions:[[Vector2]],delta:inout [[Vector2]],currentLegalContacts:[NumericalSample],
        externalClosurePairs:[(Int,Int)],closureExcludedVertices:SharedNozzleContactExclusions?,materialLayers:Bool,
        deferredStaticSides:[Int]=[],staticWindowSides:StaticWindowSides=[],preparedPose:PreparedMaterialPose?=nil)->(fraction:Double,pairs:Int,cause:[String:Any]) {
        let gap=min(capsuleRadius,0.00005)
        var geometricStepFraction=1.0,geometricEventPairs=0
        let describeEvent=Self.measureContactStages || Self.captureFrozenSystem
        // Exact incoming direction, not an accepted-pose chord. This shares the
        // existing bounded failure capture and never changes event decisions.
        let replayDelta=Self.captureFrozenSystem ? delta:[]
        var replayOldCrossings=0,replayExitExemptions=0,replayTransferExemptions=0
        var eventCause:[String:Any]=[:]
        var limitingLayerSupports:[MaterialEventSupport]=[]
        var limitingCrossingSides:[MaterialEventSupport:Double]=[:]
        // Only the far planes omitted from this QP enter here. Near-contact
        // planes retain the existing feasible-QP roundoff semantics, so a
        // resting contact cannot become a spurious zero-step event.
        for index in deferredStaticSides {
            let row=staticWindowSides[index]
            let bi=row.bodyIndex,v=row.vertex
            let clearance=positions[bi][v].dot(row.normal)-row.offset
            let approach=delta[bi][v].dot(row.normal)
            if approach<0 && clearance+approach<0 {
                let fraction=max(0,clearance / -approach)
                if fraction<geometricStepFraction {
                    geometricStepFraction=fraction
                    if describeEvent {eventCause=["kind":"deferred-static-plane","body":bi,"vertex":v,
                        "normal":[row.normal.x,row.normal.y],"offset":row.offset,
                        "clearanceM":clearance,"approachM":approach,"fractionBeforeRoundoff":fraction]}
                }
            }
        }
        // Invocation-local: positions, rest geometry, delta and capsuleRadius
        // are immutable until the final write. Neighboring incident edge pairs
        // request the identical directed vertex/host-edge calculation twice.
        typealias LayerPointKey=PreparedMaterialPose.LayerPointKey
        struct LayerRootKey:Hashable {let point:LayerPointKey,thicknessBits:UInt64}
        let preparedPose=preparedPose ?? PreparedMaterialPose(positions:positions,balloons:balloons)
        let initialLayerGapHits=preparedPose.layerGapHits,initialLayerGapCount=preparedPose.layerGaps.count
        var layerRootMemo:[LayerRootKey:[Double]]=[:]
        var layerRootHits=0
        struct SweptEdge {
            let body:Int,first:Int,last:Int
            let a:Vector2,b:Vector2,da:Vector2,db:Vector2
            let minX:Double,maxX:Double,minY:Double,maxY:Double
        }
        func cross(_ a:Vector2,_ b:Vector2)->Double {a.x*b.y-a.y*b.x}
        func proper(_ a:Vector2,_ b:Vector2,_ c:Vector2,_ d:Vector2)->Bool {
            cross(b-a,c-a)*cross(b-a,d-a)<0 && cross(d-c,a-c)*cross(d-c,b-c)<0
        }
        func eventRoots(_ p:Vector2,_ dp:Vector2,_ a:Vector2,_ da:Vector2,
                        _ b:Vector2,_ db:Vector2)->[Double] {
            let e=b-a,de=db-da,q=p-a,dq=dp-da
            let aa=cross(de,dq),bb=cross(de,q)+cross(e,dq),cc=cross(e,q)
            if aa==0 {return bb==0 ? []:[-cc/bb]}
            let discriminant=bb*bb-4*aa*cc
            if discriminant<0 {return []}
            let root=discriminant.squareRoot()
            let stable = -0.5*(bb+(bb>=0 ? root:-root))
            return stable==0 ? [0]:[stable/aa,cc/stable]
        }
        var edges:[SweptEdge]=[],coordinateScale=0.0,motionScale=0.0
        for (bi,body) in balloons.enumerated() {
            for i in positions[bi].indices {
                let j=body.nextVertex[i],a=positions[bi][i],b=positions[bi][j]
                let da=delta[bi][i],db=delta[bi][j],aa=a+da,bb=b+db
                coordinateScale=max(coordinateScale,max(max(abs(a.x),abs(a.y)),max(abs(b.x),abs(b.y))))
                motionScale=max(motionScale,max(da.length,db.length))
                edges.append(SweptEdge(body:bi,first:i,last:j,a:a,b:b,da:da,db:db,
                    minX:min(min(a.x,b.x),min(aa.x,bb.x)),maxX:max(max(a.x,b.x),max(aa.x,bb.x)),
                    minY:min(min(a.y,b.y),min(aa.y,bb.y)),maxY:max(max(a.y,b.y),max(aa.y,bb.y))))
            }
        }
        edges.sort{$0.minX<$1.minX}
        let externalPairs=Set(externalClosurePairs.map{min($0.0,$0.1)*balloons.count+max($0.0,$0.1)})
        var edgeIndex=positions.map{Array(repeating:0,count:$0.count)}
        for (i,e) in edges.enumerated() {edgeIndex[e.body][e.first]=i}
        func eligible(_ a:SweptEdge,_ b:SweptEdge)->Bool {
            if a.body==b.body {
                return isLateMaterialPair(balloons[a.body],a.first,b.first)
                    || (materialLayers && isSurfaceCrossingPair(balloons[a.body],a.first,b.first))
            }
            if !externalPairs.contains(min(a.body,b.body)*balloons.count+max(a.body,b.body)) {return false}
            if let ex = closureExcludedVertices, ex.sharesNode(a.body, b.body) {
                return !ex.vertices[a.body].contains(a.first)
                    && !ex.vertices[a.body].contains(a.last)
                    && !ex.vertices[b.body].contains(b.first)
                    && !ex.vertices[b.body].contains(b.last)
            }
            return true
        }
        func crossingAt(_ a:SweptEdge,_ b:SweptEdge,_ t:Double)->Bool {
            proper(a.a+a.da*t,a.b+a.db*t,b.a+b.da*t,b.b+b.db*t)
        }
        func pairRoots(_ a:SweptEdge,_ b:SweptEdge)->[Double] {
            eventRoots(b.a,b.da,a.a,a.da,a.b,a.db)
                + eventRoots(b.b,b.db,a.a,a.da,a.b,a.db)
                + eventRoots(a.a,a.da,b.a,b.da,b.b,b.db)
                + eventRoots(a.b,a.db,b.a,b.da,b.b,b.db)
        }
        struct RecoverySideKey:Hashable {
            let body:Int,vertex:Int,host:Int,hostLoop:Int
            // Only true zero-gap event witnesses have finite-edge responsibility.
            // nil retains the existing penetration/layer loop-exit semantics.
            var edge:Int? = nil
        }
        var recoverySide:[RecoverySideKey:Double]=[:]
        // The same near-contact separating side used by the QP also
        // owns boundary exits. Otherwise a rounded-inside self contact
        // moving OUTWARD is misclassified as an unknown new crossing.
        let sidedContacts=samples.filter({$0.distance>0})+currentLegalContacts.filter({$0.distance<=gap})
        for row in sidedContacts {
            let host=balloons[row.b],edge=positions[row.b][host.nextVertex[row.edge]]-positions[row.b][row.edge]
            // Every oriented material boundary has material on its left,
            // including clockwise holes. Reuse the actual penetration
            // sample's desired side instead of assuming all loops are outer.
            let outward=Vector2(x:edge.y,y:-edge.x)
            let desiredLeft=outward.dot(row.normal)>=0 ? -1.0:1.0
            let witness=MaterialEventSupport(body:ObjectIdentifier(host),vertex:row.vertex,
                edge:row.edge,next:host.nextVertex[row.edge],count:host.vertexCount)
            let finiteEvent=row.a==row.b && materialEventSupportStates[witness]?.crossingSide != nil
            recoverySide[RecoverySideKey(body:row.a,vertex:row.vertex,host:row.b,
                hostLoop:host.loopOfVertex[row.edge],edge:finiteEvent ? row.edge:nil)]=desiredLeft
        }
        func exitsExistingPenetration(_ a:SweptEdge,_ b:SweptEdge,_ t:Double)->Bool {
            let timeRoundoff=64*Double.ulpOfOne*max(1,abs(t))
            var exits=false,enters=false
            let endpoints=[(a.a,a.da,a.body,a.first,b),(a.b,a.db,a.body,a.last,b),
                (b.a,b.da,b.body,b.first,a),(b.b,b.db,b.body,b.last,a)]
            for (p,dp,body,vertex,host) in endpoints {
                let roots=eventRoots(p,dp,host.a,host.da,host.b,host.db)
                if !roots.contains(where:{abs($0-t)<=timeRoundoff}) {continue}
                let e=host.b-host.a,de=host.db-host.da,q=p-host.a,dq=dp-host.da
                let edge=e+de*t,relative=q+dq*t,lengthSquared=edge.lengthSquared
                if !(lengthSquared>0) {continue}
                let fraction=relative.dot(edge)/lengthSquared
                if fraction<0 || fraction>1 {continue}
                let derivative=2*cross(de,dq)*t+cross(de,q)+cross(e,dq)
                if derivative==0 {continue}
                let key=RecoverySideKey(body:body,vertex:vertex,host:host.body,
                    hostLoop:balloons[host.body].loopOfVertex[host.first])
                var finiteKey=key;finiteKey.edge=host.first
                if let desired=recoverySide[finiteKey] ?? recoverySide[key] {
                    if derivative*desired>0 {exits=true} else {enters=true}
                } else if body==host.body || derivative>0 {
                    // Unknown same-body transfers remain guarded. Across
                    // bodies, increasing left-side distance is new entry.
                    enters=true
                }
            }
            // Exiting an old overlap can split it into smaller patches and
            // increase edge-pair intersection count. That is recovery, not
            // new material entry. Never exempt a simultaneous entering event.
            return exits && !enters
        }
        func transfersExistingCrossing(_ a:SweptEdge,_ b:SweptEdge,_ t:Double)->Bool {
            // At a shared endpoint an old intersection may leave one edge
            // and enter its incident neighbor. That is the same recovering
            // crossing, not a newly created overlap. Count both sides of
            // the SAME local event; mere adjacency is not an exemption.
            let ap=edges[edgeIndex[a.body][balloons[a.body].prevVertex[a.first]]]
            let an=edges[edgeIndex[a.body][a.last]]
            let bp=edges[edgeIndex[b.body][balloons[b.body].prevVertex[b.first]]]
            let bn=edges[edgeIndex[b.body][b.last]]
            let neighborhood=[(a,b),(ap,b),(an,b),(a,bp),(a,bn)].filter{eligible($0.0,$0.1)}
            var cuts=[0.0,1.0]
            for pair in neighborhood {cuts += pairRoots(pair.0,pair.1)}
            let roundoff=64*Double.ulpOfOne*max(1,abs(t))
            let left=cuts.filter{$0.isFinite && $0>=0 && $0<t-roundoff}.max() ?? 0
            let right=cuts.filter{$0.isFinite && $0<=1 && $0>t+roundoff}.min() ?? 1
            let before=0.5*(left+t),after=0.5*(t+right)
            var oldCount=0,newCount=0,exits=0
            for (i,pair) in neighborhood.enumerated() {
                let was=crossingAt(pair.0,pair.1,before),now=crossingAt(pair.0,pair.1,after)
                if was {oldCount += 1};if now {newCount += 1}
                if i>0 && was && !now {exits += 1}
            }
            return exits>0 && oldCount>0 && newCount<=oldCount
        }
        // Moving point-to-edge distance reaches a finite layer at roots of
        // cross(edge,point)^2 - thickness^2*edge.lengthSquared. Isolate this
        // degree-at-most-four polynomial on the one existing [0,1] direction.
        // This is event location, not another response solve or trial write.
        func layerRoots(_ values:[Double])->[Double] {
            var c=values
            while c.count>1 && c.last==0 {c.removeLast()}
            if c.count<=1 {return []}
            if c.count==2 {
                let t = -c[0]/c[1]
                return t.isFinite && t>=0 && t<=1 ? [t]:[]
            }
            if c.count==3 {
                let a=c[2],b=c[1],d=b*b-4*a*c[0]
                if d<0 {return []}
                let q = -0.5*(b+(b>=0 ? d.squareRoot():-d.squareRoot()))
                let roots=q==0 ? [0]:[q/a,c[0]/q]
                return roots.filter{$0.isFinite && $0>=0 && $0<=1}.sorted()
            }
            let derivative=(1..<c.count).map{Double($0)*c[$0]}
            let knots=([0.0]+layerRoots(derivative)+[1.0]).sorted()
            func value(_ t:Double)->Double {c.reversed().reduce(0){$0*t+$1}}
            var result:[Double]=[]
            for t in knots where value(t)==0 {result.append(t)}
            for k in 0..<(knots.count-1) {
                var lo=knots[k],hi=knots[k+1],flo=value(lo)
                if !(flo*value(hi)<0) {continue}
                for _ in 0..<40 {
                    let mid=0.5*(lo+hi),fm=value(mid)
                    if fm==0 {lo=mid;hi=mid;break}
                    if (flo<0)==(fm<0) {lo=mid;flo=fm} else {hi=mid}
                }
                result.append(0.5*(lo+hi))
            }
            return result.sorted()
        }
        func pointLayerRoots(_ p:Vector2,_ dp:Vector2,_ a:Vector2,_ da:Vector2,
                             _ b:Vector2,_ db:Vector2,_ thickness:Double)->[Double] {
            let e=b-a,de=db-da,q=p-a,dq=dp-da
            let c0=e.cross(q),c1=de.cross(q)+e.cross(dq),c2=de.cross(dq)
            let r2=thickness*thickness
            var roots=layerRoots([c0*c0-r2*e.lengthSquared,
                2*c0*c1-2*r2*e.dot(de),c1*c1+2*c0*c2-r2*de.lengthSquared,2*c1*c2,c2*c2])
            for (v,dv) in [(q,dq),(p-b,dp-db)] {
                roots += layerRoots([v.lengthSquared-r2,2*v.dot(dv),dv.lengthSquared])
            }
            return roots
        }
        func cachedPointLayerRoots(_ source:SweptEdge,last:Bool,_ host:SweptEdge,_ thickness:Double)->[Double] {
            let key=LayerRootKey(point:LayerPointKey(body:source.body,
                vertex:last ? source.last:source.first,edge:host.first),thicknessBits:thickness.bitPattern)
            if let roots=layerRootMemo[key] {if describeEvent {layerRootHits += 1};return roots}
            let roots=pointLayerRoots(last ? source.b:source.a,last ? source.db:source.da,
                host.a,host.da,host.b,host.db,thickness)
            layerRootMemo[key]=roots
            return roots
        }
        let eventRoundoff=motionScale>0 ? 64*Double.ulpOfOne*(coordinateScale+motionScale)/motionScale:0
        func layerEntry(_ a:SweptEdge,_ b:SweptEdge,_ thickness:[Double])->(fraction:Double,witnesses:[Int]) {
            let roundoff=gap*Double.ulpOfOne.squareRoot()
            let limits=thickness.map { max(0,$0-roundoff)*max(0,$0-roundoff) }
            func insideLayer(_ t:Double)->Bool {
                let aa=a.a+a.da*t,ab=a.b+a.db*t,ba=b.a+b.da*t,bb=b.b+b.db*t
                // Surface crossing has its own exact event and zero-gap witness.
                // A finite-layer event must own an actual positive-gap endpoint.
                let q0=PolygonMath.closestPoint(on:ba,bb,to:aa),q1=PolygonMath.closestPoint(on:ba,bb,to:ab)
                let q2=PolygonMath.closestPoint(on:aa,ab,to:ba),q3=PolygonMath.closestPoint(on:aa,ab,to:bb)
                return (aa-q0).lengthSquared<limits[0] || (ab-q1).lengthSquared<limits[1]
                    || (ba-q2).lengthSquared<limits[2] || (bb-q3).lengthSquared<limits[3]
            }
            // An already compressed layer must be allowed to recover; the
            // existing recovery/no-deepening rows own its direction.
            if proper(a.a,a.b,b.a,b.b) || insideLayer(0) {return (1,[])}
            var times=[0.0,1.0]
            times += cachedPointLayerRoots(a,last:false,b,thickness[0])
            times += cachedPointLayerRoots(a,last:true,b,thickness[1])
            times += cachedPointLayerRoots(b,last:false,a,thickness[2])
            times += cachedPointLayerRoots(b,last:true,a,thickness[3])
            times.sort()
            for k in 0..<(times.count-1) where times[k]<=geometricStepFraction+eventRoundoff {
                if times[k+1]>times[k] && insideLayer(0.5*(times[k]+times[k+1])) {
                    let t=0.5*(times[k]+times[k+1])
                    let aa=a.a+a.da*t,ab=a.b+a.db*t,ba=b.a+b.da*t,bb=b.b+b.db*t
                    let points=[aa,ab,ba,bb]
                    let closest=[PolygonMath.closestPoint(on:ba,bb,to:aa),PolygonMath.closestPoint(on:ba,bb,to:ab),
                                 PolygonMath.closestPoint(on:aa,ab,to:ba),PolygonMath.closestPoint(on:aa,ab,to:bb)]
                    // Only finite-layer endpoints actually entering this root
                    // interval own feedback; the other ends of the edge pair do not.
                    let witnesses=points.indices.filter{thickness[$0]>0 && (points[$0]-closest[$0]).lengthSquared<limits[$0]}
                    return (times[k],witnesses)
                }
            }
            return (1,[])
        }
        let maximumLayerPadding = materialLayers ? (capsuleRadius.isNaN ? Double.infinity : max(capsuleRadius, 0)) : 0
        materialEventPairs: for i in edges.indices {
            let a=edges[i]
            for j in (i+1)..<edges.count {
                // A later event cannot make an already-zero accepted direction
                // more restrictive. Reuse the exact final coordinate roundoff,
                // not a physical tolerance or a new solver stopping criterion.
                if !materialLayers && motionScale>0 && geometricStepFraction<1 && geometricStepFraction<=eventRoundoff {break materialEventPairs}
                let b=edges[j]
                if b.minX>a.maxX+(materialLayers ? capsuleRadius:0) {break}
                // Conservative Y rejection before body/loop classification.
                // Any later per-pair padding is at most this value; retained
                // pairs still run the existing exact-padding and eligibility checks.
                if materialLayers && (b.minY > a.maxY + maximumLayerPadding || a.minY > b.maxY + maximumLayerPadding) { continue }
                let sameBody=materialLayers && a.body==b.body
                let sameLoop=sameBody && balloons[a.body].loopOfVertex[a.first]==balloons[a.body].loopOfVertex[b.first]
                let crossLayer=sameBody && !sameLoop && balloons[a.body].mainCrossLoopContactEnabled
                let padding=(sameLoop || crossLayer) ? capsuleRadius:0
                if b.minX>a.maxX+padding || b.minY>a.maxY+padding || a.minY>b.maxY+padding {continue}
                if !eligible(a,b) {continue}
                // The local surface domain must not inherit a finite skin.
                if (sameLoop && isLateMaterialPair(balloons[a.body],a.first,b.first)) || crossLayer {
                    let body=balloons[a.body]
                    var thickness:[Double]
                    if sameLoop {
                        thickness=[(a.first,b.first),(a.last,b.first),(b.first,a.first),(b.last,a.first)].map { pair in
                            sameLoopMaterialLayerGap(body,vertex:pair.0,edge:pair.1,
                                bodyIndex:a.body,preparedPose:preparedPose)
                        }
                    } else {
                        thickness=[materialLayerGap(body,vertex:a.first,edge:b.first),
                                   materialLayerGap(body,vertex:a.last,edge:b.first),
                                   materialLayerGap(body,vertex:b.first,edge:a.first),
                                   materialLayerGap(body,vertex:b.last,edge:a.first)]
                    }
                    if thickness.contains(where:{$0>0}) {
                        let entry=layerEntry(a,b,thickness),fraction=entry.fraction
                        if fraction<1 && fraction<=geometricStepFraction+eventRoundoff {
                            if fraction<geometricStepFraction-eventRoundoff {
                                limitingLayerSupports=[];limitingCrossingSides=[:]
                            }
                            geometricStepFraction=min(geometricStepFraction,fraction)
                            if sameLoop {
                                let pairs=[(a.first,b.first),(a.last,b.first),(b.first,a.first),(b.last,a.first)]
                                for k in entry.witnesses {
                                    let pair=pairs[k]
                                    limitingLayerSupports.append(MaterialEventSupport(body:ObjectIdentifier(body),
                                        vertex:pair.0,edge:pair.1,next:body.nextVertex[pair.1],count:body.vertexCount))
                                }
                            }
                            if describeEvent {eventCause=["kind":"material-layer","bodyA":a.body,"edgeA":a.first,
                                "bodyB":b.body,"edgeB":b.first,"thicknessM":thickness,
                                "fractionBeforeRoundoff":fraction]}
                        }
                    }
                }
                // Old crossings must remain free to recover, not freeze at t=0.
                if proper(a.a,a.b,b.a,b.b) {
                    if Self.captureFrozenSystem && a.body != b.body {replayOldCrossings += 1}
                    continue
                }
                geometricEventPairs += 1
                // Layer proximity used padded swept boxes above. Actual segment
                // crossings still require overlap of the unpadded swept boxes;
                // retain the layer result and pair count before this rejection.
                if b.minX>a.maxX || b.minY>a.maxY || a.minY>b.maxY {continue}
                var times=[0.0,1.0]+pairRoots(a,b)
                times=times.filter{$0.isFinite && $0>=0 && $0<=1}.sorted()
                // Orientation signs are constant between successive roots.
                // Testing that interval selects actual segment entry, not a
                // harmless crossing of the infinite supporting line.
                var wasCrossing=false
                for k in 0..<(times.count-1) {
                    if times[k]>geometricStepFraction+eventRoundoff {break}
                    if times[k+1]<=times[k] {continue}
                    let crossing=crossingAt(a,b,0.5*(times[k]+times[k+1]))
                    if crossing && !wasCrossing {
                        if exitsExistingPenetration(a,b,times[k]) {
                            if Self.captureFrozenSystem && a.body != b.body {replayExitExemptions += 1}
                        } else if transfersExistingCrossing(a,b,times[k]) {
                            if Self.captureFrozenSystem && a.body != b.body {replayTransferExemptions += 1}
                        } else {
                        if times[k]<geometricStepFraction-eventRoundoff {
                            limitingLayerSupports=[];limitingCrossingSides=[:]
                        }
                        geometricStepFraction=min(geometricStepFraction,times[k])
                        if materialLayers,a.body==b.body,
                           isSurfaceCrossingPair(balloons[a.body],a.first,b.first) {
                            let body=balloons[a.body]
                            for (point,motion,vertex,host) in [(a.a,a.da,a.first,b),(a.b,a.db,a.last,b),
                                (b.a,b.da,b.first,a),(b.b,b.db,b.last,a)] {
                                let roots=eventRoots(point,motion,host.a,host.da,host.b,host.db)
                                guard let witness=Self.surfaceEntryWitness(point:point,motion:motion,
                                    a:host.a,da:host.da,b:host.b,db:host.db,time:times[k],roots:roots,
                                    roundoffDistance:64*Double.ulpOfOne*(coordinateScale+motionScale)) else {continue}
                                let support=MaterialEventSupport(body:ObjectIdentifier(body),vertex:vertex,
                                    edge:host.first,next:host.last,count:body.vertexCount)
                                limitingLayerSupports.append(support);limitingCrossingSides[support]=witness.side
                            }
                        }
                        if describeEvent {eventCause=["kind":"segment-crossing","bodyA":a.body,"edgeA":a.first,
                            "bodyB":b.body,"edgeB":b.first,"fractionBeforeRoundoff":times[k]]}
                        break
                        }
                    }
                    wasCrossing=crossing
                }
            }
        }
        if geometricStepFraction<1 && motionScale>0 {
            // Only coordinate-roundoff distance before the exact event;
            // not a physical skin, arbitrary motion cap, or retry budget.
            let roundoff=eventRoundoff
            if describeEvent {
                eventCause["roundoffFraction"]=roundoff
                eventCause["unlimitedMaxMotionM"]=motionScale
            }
            geometricStepFraction=max(0,geometricStepFraction-roundoff)
            for bi in delta.indices {for v in delta[bi].indices {
                delta[bi][v] = delta[bi][v]*geometricStepFraction
            }}
        }
        if describeEvent {
            eventCause["layerGapMemoHits"]=preparedPose.layerGapHits-initialLayerGapHits
            eventCause["layerGapMemoMisses"]=preparedPose.layerGaps.count-initialLayerGapCount
            eventCause["layerRootMemoHits"]=layerRootHits
            eventCause["layerRootMemoMisses"]=layerRootMemo.count
        }
        if materialLayers && geometricStepFraction<1 {
            for support in limitingLayerSupports {
                guard let bi=balloons.firstIndex(where:{ObjectIdentifier($0)==support.body}) else {continue}
                let v=support.vertex,e=support.edge,en=support.next
                // delta has already received the FINAL common event fraction.
                // Use the same accepted pose for the point and both host ends.
                let point=positions[bi][v]+delta[bi][v]
                let a=positions[bi][e]+delta[bi][e],b=positions[bi][en]+delta[bi][en],ab=b-a
                guard ab.lengthSquared>0 else {continue}
                let t:Double
                if limitingCrossingSides[support] != nil {
                    guard let finite=Self.finiteSurfaceFraction(point:point,a:a,b:b,
                        roundoffDistance:64*Double.ulpOfOne*(coordinateScale+motionScale)) else {continue}
                    t=finite
                } else {t=min(1,max(0,(point-a).dot(ab)/ab.lengthSquared))}
                let distance=(point-(a+ab*t)).length
                // Two finite-distance evaluations: the existing coordinate
                // roundoff bound propagated through the point/segment distance.
                // Diagnostic accepted-state bound only, never a release test,
                // physical gap or row RHS.
                let roundoffDistance=2*64*Double.ulpOfOne*(coordinateScale+motionScale)
                var crossingSide=limitingCrossingSides[support]
                if crossingSide != nil {
                    let outward=Vector2(x:ab.y,y:-ab.x)*(1/ab.length)
                    let signed=(point-a).dot(outward)
                    // Use the actually accepted pre-entry pose. At its coordinate
                    // roundoff boundary, the entry derivative supplies that same side.
                    if abs(signed)>roundoffDistance {crossingSide=signed>0 ? 1:-1}
                }
                materialEventSupports.insert(support)
                materialEventSupportStates[support]=MaterialEventSupportState(
                    separationLimit:distance+roundoffDistance,feature:t<=0 ? -1:(t>=1 ? 1:0),
                    crossingSide:crossingSide)
            }
        }
        if Self.captureFrozenSystem {
            if Self.capturedMaterialDirections.count==3 {Self.capturedMaterialDirections.removeFirst()}
            Self.capturedMaterialDirections.append([
                "event":"r141-contact-material-direction", "contactCaptureSequence":Self.contactCaptureSequence,
                "positions":positions.map{$0.map{[$0.x,$0.y]}},
                "unlimitedDelta":replayDelta.map{$0.map{[$0.x,$0.y]}},
                "successors":balloons.map{$0.nextVertex},
                "restPositions":balloons.map{$0.restPositions.map{[$0.x,$0.y]}},
                "capsuleRadius":capsuleRadius,
                "materialEventSupportsAfterEvent":balloons.enumerated().flatMap { bi,body in
                    materialEventSupports.filter{$0.body==ObjectIdentifier(body)}
                        .map{[bi,$0.vertex,$0.edge,$0.next,$0.count]}.sorted{$0.lexicographicallyPrecedes($1)}
                },
                "materialEventSupportStatesAfterEvent":balloons.enumerated().flatMap { bi,body in
                    materialEventSupports.filter{$0.body==ObjectIdentifier(body)}.compactMap { support -> [Double]? in
                        guard let state=materialEventSupportStates[support] else {return nil}
                        return [Double(bi),Double(support.vertex),Double(support.edge),state.separationLimit,Double(state.feature)]
                    }.sorted{$0.lexicographicallyPrecedes($1)}
                },
                "externalClosurePairs":externalClosurePairs.map{[$0.0,$0.1]},
                "closureExcludedVertices":closureExcludedVertices?.vertices.map{$0.sorted()} ?? [],
                "recoverySides":recoverySide.map{key,value in
                    ["body":key.body,"vertex":key.vertex,"host":key.host,"hostLoop":key.hostLoop,
                     "hostEdge":key.edge ?? -1,"desiredLeft":value] as [String:Any]},
                "loopOfVertex":balloons.map{$0.loopOfVertex},
                "oldExternalCrossings":replayOldCrossings,"externalExitExemptions":replayExitExemptions,
                "externalTransferExemptions":replayTransferExemptions,
                "geometricStepFraction":geometricStepFraction,"geometricEventCause":eventCause])
        }
        return (geometricStepFraction,geometricEventPairs,eventCause)
    }

    /// Actual-overlap closure uses the SAME low-frequency/flexibility response
    /// as ordinary early impact contact. No skin shell or history substitution.
    var materialRecoveryResolution:Double {max(min(capsuleRadius,0.00005),capsuleRadius/8)}

    // World already classified these current point/body rows. Only distinguish
    // visible recovery from sub-resolution material overlap; do not rebuild
    // winding, contacts or a second response here.
    func hasMaterialRecoveryPending(_ candidates:[ContactCandidate],balloons:[SoftBalloon])->Bool {
        if !Self.materialRunResponseEnabled {return candidates.contains{$0.materialInterior}}
        let limitSquared=materialRecoveryResolution*materialRecoveryResolution
        for row in candidates where row.materialInterior {
            let a=balloons[row.vertexBalloon],b=balloons[row.edgeBalloon]
            if !a.useCurrentNumericalEndpoint && !b.useCurrentNumericalEndpoint {return true}
            let point=a.solverPositions[row.vertex],host=b.solverPositions
            var nearBoundary=false
            for edge in row.edges {
                let q=PolygonMath.closestPoint(on:host[edge],host[b.nextVertex[edge]],to:point)
                if (point-q).lengthSquared<=limitSquared {nearBoundary=true;break}
            }
            if !nearBoundary {return true}
        }
        return false
    }

    @discardableResult
    mutating func projectMaterialInteriors(_ candidates:[ContactCandidate],balloons:[SoftBalloon],
                                           classifiedAtCurrentPositions:Bool=false,includeCrossLoops:Bool=false,
                                           externalClosurePairs:[(Int,Int)]=[],closureExcludedVertices:SharedNozzleContactExclusions?=nil,
                                           staticWindowSides:StaticWindowSides=[],desiredPositions:[[Vector2]]?=nil)->Bool {
        let inputStart=Self.measureContactStages && desiredPositions != nil ? ProcessInfo.processInfo.systemUptime:0
        // World opts in only immediately after material candidate construction.
        // Other callers may have changed positions and retain the winding test.
        if desiredPositions == nil && staticWindowSides.isEmpty && !includeCrossLoops && classifiedAtCurrentPositions && !candidates.contains(where:{$0.materialInterior}) {return false}
        // A late material contact may be the first contact after restore; the
        // early projection path need not have initialized this per-body cache.
        // Preserve normals already collected by an early pass of this frame.
        if balloonContactNormals.count != balloons.count {
            balloonContactNormals=Array(repeating:[],count:balloons.count)
        }
        let positions=balloons.map{$0.solverPositions}
        var rows:[NumericalSample]=[]
        let preparedPose=PreparedMaterialPose(positions:positions,balloons:balloons)
        var currentLegalContacts:[NumericalSample]=[]
        for row in candidates where row.vertexBalloon != row.edgeBalloon {
            let a=balloons[row.vertexBalloon],b=balloons[row.edgeBalloon]
            let p=positions[row.vertexBalloon][row.vertex],host=positions[row.edgeBalloon]
            let inside:Bool
            if classifiedAtCurrentPositions {inside=row.materialInterior}
            else {
                inside=preparedPose.currentDomain(row.edgeBalloon,next:b.nextVertex).contains(p)
            }
            // Current material distance is the common positional objective.
            // Historical inside/entry changes must not select a remote edge.
            var edge = -1,t=0.0,q=Vector2.zero,bestDistance=Double.infinity
            for e in row.edges {
                let e1=b.nextVertex[e],pa=host[e],pb=host[e1],ab=pb-pa,l2=ab.lengthSquared
                if l2<1e-24 {continue}
                let u=min(max((p-pa).dot(ab)/l2,0),1),near=pa+ab*u,dist=p.distance(to:near)
                if dist<bestDistance {bestDistance=dist;edge=e;t=u;q=near}
            }
            if edge<0 || !bestDistance.isFinite {continue}
            let e1=b.nextVertex[edge],ab=host[e1]-host[edge]
            let outward=Vector2(x:ab.y,y:-ab.x).normalized(or:Vector2(x:1,y:0))
            let onContactBoundary=bestDistance<=min(capsuleRadius,0.00005)
            // Contact membership must not disappear when a touching point is
            // rounded to zero distance or classified a few ulps inside. Within
            // the existing skin, both classifications use the oriented material
            // boundary normal (outer and hole loops already carry that order).
            // Deeper penetration retains the existing recovery responsibility.
            if (!inside || onContactBoundary) && bestDistance<=capsuleRadius {
                let contactNormal=onContactBoundary ? outward:(p-q)*(1/bestDistance)
                currentLegalContacts.append(NumericalSample(a:row.vertexBalloon,b:row.edgeBalloon,
                    vertex:row.vertex,edge:edge,fraction:t,normal:contactNormal,
                    distance:bestDistance,velocityEnabled:false,frictionCoefficient:0))
            }
            if !inside {continue}
            if !a.useCurrentNumericalEndpoint && !b.useCurrentNumericalEndpoint {continue}
            let normal=onContactBoundary ? outward:(q-p).normalized(or:outward)
            rows.append(NumericalSample(a:row.vertexBalloon,b:row.edgeBalloon,
                vertex:row.vertex,edge:edge,fraction:t,normal:normal,
                distance:bestDistance+min(capsuleRadius,0.00005),velocityEnabled:false,frictionCoefficient:0))
            if balloonContactNormals[row.vertexBalloon].count<8 {balloonContactNormals[row.vertexBalloon].append(normal)}
            if balloonContactNormals[row.edgeBalloon].count<8 {balloonContactNormals[row.edgeBalloon].append(normal * -1)}
        }
        let externalCount=rows.count
        if includeCrossLoops {
            appendCrossLoopRows(balloons:balloons,positions:positions,desiredPositions:desiredPositions,rows:&rows,legal:&currentLegalContacts)
        }
        let crossLoopPending=rows.count>externalCount
        if includeCrossLoops {
            // The event step guards these same material edge pairs. Give their
            // CURRENT near contacts a direction in the joint solve as well;
            // early legacy self response is not their final-position owner.
            // One indexed nearest query per vertex, no swept/field-reach shell.
            var retainedEventSupports=Set<MaterialEventSupport>()
            for (bi,body) in balloons.enumerated() {
                let pose=positions[bi]
                let domain=preparedPose.currentDomain(bi,next:body.nextVertex)
                let rest=preparedPose.restPositions[bi]
                let loopOrientation=body.loopRanges.map { loop -> Double in
                    var area=0.0
                    for v in loop.start..<(loop.start+loop.count) {
                        area += rest[v].cross(rest[body.nextVertex[v]])
                    }
                    return area>=0 ? 1:-1
                }
                var eventFeatures:[Int:[(edge:Int,fraction:Double,point:Vector2,distance:Double)]]=[:]
                if desiredPositions != nil {
                    let coordinateScale=pose.reduce(0.0){max($0,max(abs($1.x),abs($1.y)))}
                    let endpointRoundoff=64*Double.ulpOfOne*coordinateScale
                    for support in materialEventSupports where support.body==ObjectIdentifier(body) {
                        let v=support.vertex,e=support.edge
                        guard support.count==pose.count,pose.indices.contains(v),pose.indices.contains(e),
                              body.nextVertex[e]==support.next,
                              let state=materialEventSupportStates[support] else {continue}
                        let crossing=state.crossingSide != nil
                        guard crossing
                            ? (isSurfaceCrossingPair(body,v,e) || isSurfaceCrossingPair(body,body.prevVertex[v],e))
                            : (isLateMaterialPair(body,v,e) || isLateMaterialPair(body,body.prevVertex[v],e)) else {continue}
                        let ab=pose[body.nextVertex[e]]-pose[e],l2=ab.lengthSquared
                        guard l2>0 else {continue}
                        let t:Double
                        if crossing {
                            guard let finite=Self.finiteSurfaceFraction(point:pose[v],a:pose[e],
                                b:pose[body.nextVertex[e]],roundoffDistance:endpointRoundoff) else {continue}
                            t=finite
                        } else {t=min(1,max(0,(pose[v]-pose[e]).dot(ab)/l2))}
                        let q=pose[e]+ab*t
                        let distance=(pose[v]-q).length
                        guard distance.isFinite,(crossing || distance>0) else {continue}
                        if !crossing {
                            let layer=sameLoopMaterialLayerGap(body,vertex:v,edge:e,bodyIndex:bi,preparedPose:preparedPose)
                            guard layer>0 else {continue}
                        }
                        // Independent finite features can be simultaneously active
                        // (e.g. the two sides of a concave host corner). Nearest
                        // uniqueness is not their physical responsibility domain.
                        guard (t<=0 ? -1:(t>=1 ? 1:0))==state.feature else {continue}
                        // Separation alone is not loss of finite responsibility:
                        // the exact negative-gap RHS already permits it, and a
                        // later coupled material solve can close the gap again.
                        // Retire on finite-feature/topology/eligibility change or
                        // loss of positive material; a later event can rediscover it.
                        // The accepted separation bound remains diagnostic only.
                        eventFeatures[v,default:[]].append((e,t,q,distance))
                        retainedEventSupports.insert(support)
                    }
                }
                for v in pose.indices {
                    // The event stops just outside a material layer. Include
                    // that coordinate-roundoff boundary in the response query,
                    // as appendCrossLoopRows already does. The physical gap and
                    // exact row demand remain unchanged; no wider contact skin.
                    let queryRadius=capsuleRadius+(desiredPositions != nil ? min(capsuleRadius,0.00005)*Double.ulpOfOne.squareRoot():0)
                    let nearest=domain.nearestBoundary(to:pose[v],within:queryRadius,eligible:{ e in
                        if v==e || v==body.nextVertex[e] {return false}
                        return body.isTrueSelfIntersectionPair(v,e)
                            || body.isTrueSelfIntersectionPair(body.prevVertex[v],e)
                    })
                    var features=eventFeatures[v] ?? []
                    if let nearest {
                        features.removeAll{$0.edge==nearest.edge}
                        features.append(nearest)
                    }
                    // Stable feature order makes active-event additions independent
                    // of Set iteration order; the ordinary nearest query is unchanged.
                    features.sort{$0.edge<$1.edge}
                    for near in features {
                    // Ordinary discovery stays one-nearest. Validated actual event
                    // witnesses additionally supply every simultaneous finite feature.
                    let eventKey=MaterialEventSupport(body:ObjectIdentifier(body),vertex:v,edge:near.edge,
                        next:body.nextVertex[near.edge],count:body.vertexCount)
                    if retainedEventSupports.contains(eventKey),
                       let side=materialEventSupportStates[eventKey]?.crossingSide {
                        let edge=near.edge,ab=pose[body.nextVertex[edge]]-pose[edge]
                        guard ab.lengthSquared>0 else {continue}
                        let normal=Vector2(x:ab.y,y:-ab.x)*(side/ab.length)
                        let clearance=(pose[v]-pose[edge]).dot(normal)
                        guard clearance.isFinite else {continue}
                        // A slight wrong-side residual uses existing recovery,
                        // never an unsigned near-distance contact platform.
                        if clearance<0 {rows.append(NumericalSample(a:bi,b:bi,vertex:v,edge:edge,
                            fraction:near.fraction,normal:normal,distance:-clearance,
                            velocityEnabled:false,frictionCoefficient:0,invertedSelfRecovery:true))}
                        currentLegalContacts.append(NumericalSample(a:bi,b:bi,vertex:v,edge:edge,
                            fraction:near.fraction,normal:normal,distance:clearance,
                            velocityEnabled:false,frictionCoefficient:0,separationGap:0))
                        continue
                    }
                    guard isLateMaterialPair(body,v,near.edge)
                        || isLateMaterialPair(body,body.prevVertex[v],near.edge) else {continue}
                    let edge=near.edge,ab=pose[body.nextVertex[edge]]-pose[edge]
                    let outward=Vector2(x:ab.y,y:-ab.x).normalized(or:Vector2(x:1,y:0))
                    let loopID=body.loopOfVertex[v]
                    if loopID==body.loopOfVertex[edge] && near.distance>0 {
                        let loop=body.loopRanges[loopID]
                        let midpoint=(pose[v]+near.point)*0.5
                        let winding=domain.windingNumber(midpoint,edgeRange:loop.start..<(loop.start+loop.count))
                        if Double(winding)*loopOrientation[loopID]<0 {
                            // A reversed lobe is already crossed material, not
                            // a legal gap on whichever side the point landed.
                            // Recover toward its host edge; the same sample owns
                            // soft recovery, no-deepening and the event exit side.
                            // Do not turn the wrong folded geometry into a rigid
                            // contact platform that prevents its prepared recovery.
                            let recovery=(near.point-pose[v])*(1/near.distance)
                            rows.append(NumericalSample(a:bi,b:bi,vertex:v,edge:edge,
                                fraction:near.fraction,normal:recovery,distance:near.distance,
                                velocityEnabled:false,frictionCoefficient:0,invertedSelfRecovery:true))
                            continue
                        }
                    }
                    // Existing crossings retain their recovery responsibility.
                    // Exclude a near row only if none of its eligible incident
                    // pairs is still uncrossed. Otherwise the event owner guards
                    // that finite layer and must have the same response row.
                    if loopID==body.loopOfVertex[edge] {
                        let previous=body.prevVertex[v]
                        guard Self.hasUncrossedEligibleIncident(previous:pose[previous],point:pose[v],
                            next:pose[body.nextVertex[v]],a:pose[edge],b:pose[body.nextVertex[edge]],
                            previousEligible:isLateMaterialPair(body,previous,edge),
                            nextEligible:isLateMaterialPair(body,v,edge)) else {continue}
                    }
                    // Same-loop folds separate to the exterior; across outer/
                    // hole loops the intervening material is on the left.
                    let materialGap=desiredPositions != nil ? sameLoopMaterialLayerGap(body,vertex:v,edge:edge,
                        bodyIndex:bi,preparedPose:preparedPose):0
                    let boundaryNormal=(materialGap>0 || body.loopOfVertex[v] != body.loopOfVertex[edge]) ? outward * -1:outward
                    let normal=near.distance<=min(capsuleRadius,0.00005) ? boundaryNormal
                        :(pose[v]-near.point)*(1/near.distance)
                    if materialGap>near.distance {
                        rows.append(NumericalSample(a:bi,b:bi,vertex:v,edge:edge,
                            fraction:near.fraction,normal:normal,distance:materialGap-near.distance,
                            velocityEnabled:false,frictionCoefficient:0))
                    }
                    currentLegalContacts.append(NumericalSample(a:bi,b:bi,vertex:v,edge:edge,
                        fraction:near.fraction,normal:normal,distance:near.distance,
                        velocityEnabled:false,frictionCoefficient:0,separationGap:materialGap>0 ? materialGap:nil,
                        positiveMaterialEventSupport:materialGap>0 && (eventFeatures[v]?.contains(where:{$0.edge==edge}) ?? false)))
                    }
                }
            }
            if desiredPositions != nil {
                materialEventSupports=retainedEventSupports
                materialEventSupportStates=materialEventSupportStates.filter{retainedEventSupports.contains($0.key)}
            }
        }
        // Prepared motion is a tracking target, not penetration debt. A legal
        // constrained step may leave part of it for the next physical substep.
        // Only actual recovery, not the existing contact skin, requests another
        // shared response. World still owns its material/local/window checks.
        let recoveryGap=materialRecoveryResolution
        // Match the existing direct-target and feasible-QP output precision.
        // Coordinate roundoff is not new material penetration to solve again.
        let recoveryRoundoff=recoveryGap*Double.ulpOfOne.squareRoot()
        let recoveryPending=rows.contains { !$0.fieldOnly && $0.distance-recoveryGap>recoveryRoundoff }
        if let desired=desiredPositions,
           Self.materialRunResponseEnabled {
            let gap=min(capsuleRadius,0.00005),roundoff=gap*Double.ulpOfOne.squareRoot()
            var directDelta=positions.indices.map { bi in
                positions[bi].indices.map {v in desired[bi][v]-positions[bi][v]}
            }
            func delivered(_ row:NumericalSample)->Double {
                let next=balloons[row.b].nextVertex[row.edge]
                let host=directDelta[row.b][row.edge]*(1-row.fraction)+directDelta[row.b][next]*row.fraction
                return (directDelta[row.a][row.vertex]-host).dot(row.normal)
            }
            // Existing static planes and collected contact rows are the only
            // admission test. Recovery uses the existing contact gap, not a
            // new demand for numerically exact soft residuals.
            let staticAdmissible=staticWindowSides.allSatisfy {row in
                desired[row.bodyIndex][row.vertex].dot(row.normal)>=row.offset
            }
            let recoveryAdmissible=staticAdmissible && rows.allSatisfy {row in
                row.fieldOnly || delivered(row)>=max(0,row.distance-gap)-roundoff
            }
            let contactAdmissible=recoveryAdmissible && currentLegalContacts.allSatisfy {row in
                delivered(row)>=min(0,(row.separationGap ?? gap)-row.distance)-roundoff
            }
            if contactAdmissible {
                let preparedDelta=Self.captureFrozenSystem ? directDelta:[]
                let inputMS=inputStart>0 ? (ProcessInfo.processInfo.systemUptime-inputStart)*1000:0
                let writeStart=Self.measureContactStages ? ProcessInfo.processInfo.systemUptime:0
                let event=limitMaterialDirection(rows,balloons:balloons,positions:positions,delta:&directDelta,
                    currentLegalContacts:currentLegalContacts,externalClosurePairs:externalClosurePairs,
                    closureExcludedVertices:closureExcludedVertices,materialLayers:true,preparedPose:preparedPose)
                var maximum=0.0
                for (bi,body) in balloons.enumerated() {for v in positions[bi].indices {
                    let d=directDelta[bi][v]
                    maximum=max(maximum,d.length)
                    if d != .zero {body.displace(vertex:v,by:d)}
                    if body.provenanceFailureReason != nil {return true}
                    // Prepared previous positions retain the existing velocity
                    // ownership; this target motion is not contact transport.
                }}
                if Self.captureFrozenSystem {
                    Self.contactCaptureSequence &+= 1
                    if Self.capturedFrozenSystems.count==3 {Self.capturedFrozenSystems.removeFirst()}
                    Self.capturedFrozenSystems.append([
                        "event":"r141-contact-direct-target","source":"late-direct-prepared-target",
                        "solver":"direct-prepared-target","contactCaptureSequence":Self.contactCaptureSequence,
                        "positions":positions.map{$0.map{[$0.x,$0.y]}},
                        "preparedDesiredPositions":desired.map{$0.map{[$0.x,$0.y]}},
                        "preparedDelta":preparedDelta.map{$0.map{[$0.x,$0.y]}},
                        "appliedDelta":directDelta.map{$0.map{[$0.x,$0.y]}},
                        "geometricStepFraction":event.fraction,"geometricEventPairs":event.pairs,
                        "geometricEventCause":event.cause])
                }
                if Self.measureContactStages {
                    let costs:[String:Double]=["inputPreparation":inputMS,"fieldsAndObservations":0,
                        "materialMetric":0,"constraintAssembly":0,"positionSolve":0,
                        "eventAndWrite":(ProcessInfo.processInfo.systemUptime-writeStart)*1000]
                    let record:[String:Any]=["event":"r141-contact-response-scalars","source":"late-material",
                        "tracksPreparedDesired":true,"directPreparedTarget":true,"stageCostMS":costs,
                        "rows":rows.count,"primaryRows":rows.count,"branches":0,"observations":0,
                        "closureObservations":0,"currentLegalContactRows":currentLegalContacts.count,
                        "coefficientSolver":"direct-prepared-target","coordinateSweeps":0,
                        "coordinateConverged":true,"coordinateMaxRelativeKKT":0,"physicalResponseStalled":false,
                        "positionSolves":0,"velocitySolves":0,"factorizations":0,
                        "geometricStepFraction":event.fraction,"geometricEventPairs":event.pairs,
                        "geometricEventCause":event.cause,
                        "maxPositionDeltaM":maximum,"contactCaptureSequence":Self.contactCaptureSequence]
                    if let data=try? JSONSerialization.data(withJSONObject:record,options:[.sortedKeys]) {
                        FileHandle.standardError.write(data);FileHandle.standardError.write(Data([10]))
                    }
                }
                return recoveryPending
            }
        }
        let masses=balloons.map{$0.solverMasses},totals=masses.map{$0.reduce(0,+)}
        let supports=balloons.map{Self.materialContactSupport($0)}
        commitNumericalSamples(rows,balloons:balloons,positions:positions,previous:nil,
            masses:masses,totals:totals,supports:supports,
            externalClosurePairs:externalClosurePairs,closureExcludedVertices:closureExcludedVertices,
            staticWindowSides:staticWindowSides,currentLegalContacts:currentLegalContacts,desiredPositions:desiredPositions,
            inputPreparationMS:inputStart>0 ? (ProcessInfo.processInfo.systemUptime-inputStart)*1000:0,
            preparedPose:preparedPose)
        // The prepared-motion caller already checks committed static sides and
        // local geometry in World, using their established geometric tolerance.
        // Do not duplicate that test against the old input pose or require the
        // constrained target to be reached again inside this same substep.
        if desiredPositions != nil {return recoveryPending}
        let staticWindowPending=staticWindowSides.contains { row in
            positions[row.bodyIndex][row.vertex].dot(row.normal)<row.offset
        }
        return crossLoopPending || staticWindowPending
    }

    private var accum: [Vector2] = []
    private var accumShift: [Vector2] = []
    /// 上一子步 / 本子步的球间穿透深度（决策172）：对比给出「新增穿透」，只有新增的才当搬运。
    /// 按`accumOffsets`索引，与`accum`同一套编号。
    private var lastPairPenetration: [Double] = []
    private var pairPenetrationNow: [Double] = []
    private var accumOffsets: [Int] = []
    /// Idle sleep (PhysicsWorld): `lastPairPenetration` is laid out in the order of the bodies of
    /// the last solve. When a sleeping group leaves or rejoins that list, the memory must follow
    /// its bodies; shifted onto other bodies it reads as new penetration and kicks them.
    func pairPenetrationSlices(_ bodies: [(id: ObjectIdentifier, count: Int)]) -> [ObjectIdentifier: [Double]] {
        var slices: [ObjectIdentifier: [Double]] = [:], offset = 0
        for b in bodies {
            if offset + b.count <= lastPairPenetration.count { slices[b.id] = Array(lastPairPenetration[offset..<(offset + b.count)]) }
            offset += b.count
        }
        return slices
    }
    mutating func setPairPenetration(_ slices: [ObjectIdentifier: [Double]], bodies: [(id: ObjectIdentifier, count: Int)]) {
        let total = bodies.reduce(0) { $0 + $1.count }
        if accum.count < total {
            accum = [Vector2](repeating: .zero, count: total)
            accumShift = [Vector2](repeating: .zero, count: total)
            pairPenetrationNow = [Double](repeating: 0, count: total)
        }
        var next = [Double](repeating: 0, count: Swift.max(total, accum.count)), offset = 0
        for b in bodies {
            if let s = slices[b.id], s.count == b.count { next.replaceSubrange(offset..<(offset + b.count), with: s) }
            offset += b.count
        }
        lastPairPenetration = next
    }
    /// 本子步解缠注入的净动量与净角动量（角动量对**原点**取矩，施加前再换算到质心），逐球。
    private var untangleNetP: [Vector2] = []
    private var untangleNetL: [Double] = []
    private var untangleNetHit: [Bool] = []
    /// 候选乙：本子步每只球的「自穿透预测」衰减系数，帧末写回`SoftBalloon.selfPenetrationFade`。
    private var penFade: [Double] = []
    /// 与`penFade`配套的**分离方向**（方向化衰减用），取产生最小系数的那一对的分离方向。
    private var penFadeDir: [Vector2] = []
    /// `grabFadeGate == "barrier"` 用：本子步这只球的自碰撞屏障有没有真的被冲过
    /// （连续碰撞检测或解缠命中）。没冲过就不写回衰减，见`grabFadeGate`的长注释。
    private var barrierOverrun: [Bool] = []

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
    /// 第三条门槛：**陷进去的顶点占自己顶点总数的比例**（2026-09-18 夜加）。
    ///
    /// 前两条门槛是在「放气球被兔耳围住」这一个场景上扫出来的，那里被围的球**整只**在对方里面
    /// （实测陷入顶点 79 到 93，占 96 个顶点的 82% 到 97%）。可是「两只放气态的球碰在一起」
    /// 同样满足前两条：皱成一团的轮廓互相插进去十几个顶点，最近边法向指向四面八方，
    /// 一致度实测 0.038 到 0.186，正落在门槛里面。于是统一侧推开在两只放气球之间被误触发，
    /// 而质心连线对「只碰到一角的两团皱皮」根本不是分离方向，两只球被互相推着乱跑：
    /// 实测 600 帧里质心路程 913→2259 mm（heart）、771→1898 mm（notes），峰值质心速度冲到 5.6 m/s
    /// （需求方反馈第 8 条「两只以上放气态气球放一起有非常激烈的异常移动」，且「比先前更严重」）。
    ///
    /// **实测不成立，默认 0（关）**：两只放气球互相插进去的占比实测 0.688 到 0.771，与被围住那一族
    /// （0.82 到 0.97）挨得太近；门槛取 0.5 时 96 例耳朵扫描的「未分离」由 2 涨到 10（9 例退步、1 例改善）。
    /// 分开两族的是下面那条（围人的球自己得撑着），留旗子备查。
    public static var earWrapMinEnclosedFraction = 0.0
    /// 第四条门槛：**围人的那只球自己必须是撑起来的**（2026-09-18 夜加）。
    ///
    /// 决策209 自己记的必要条件里就有「目标球放气态」这一句：会围人的是**默认态**球的细长附肢
    /// （兔耳），它要有内压才卷得成闭环。两只都放气的球是两团皱皮，谁也围不住谁，
    /// 统一侧推开在它们之间只会乱推。判据取**两只球里较撑的那一只**的球皮松弛度
    /// （`SoftBalloon.membraneSlack()`，0 为放空、1 为标准及以上）：只要有一只撑着，缠绕就可能成立，
    /// 两只都松弛就一定不成立。只看被撞那一只（`edgeBalloon`）会把「bunny 的顶点陷进放气球」
    /// 这个方向也关掉，96 例扫描的未分离由 2 涨到 4。
    public static var earWrapMinHostSlack = 0.5
    /// 诊断：被认定缠绕的那些对里，陷入顶点占比的最大值与最小值。
    public static var diagnosticWrapMaxFraction = 0.0
    public static var diagnosticWrapMinFraction = 1.0
    /// 诊断计数（挂在`diagnosticCounters`下）：认定为缠绕的有序对出现了多少次、
    /// 所有「陷入对」里最小的方向一致度、陷入对总数。用来回答「放气态两只球是不是被当成缠绕对了」。
    public static var diagnosticWrapHits = 0
    public static var diagnosticIntrusionPairs = 0
    public static var diagnosticMinAgreement = 1.0

    /// 本子步认定为缠绕的有序对（`PhysicsWorld` 的深重叠兜底要读它，候选丙）。
    public private(set) var wrappedPairs: [(a: Int, b: Int)] = []
    private var intrusions: [PairIntrusion] = []

    /// 预扫一遍球间候选，统计「谁陷进了谁、陷得多深、各顶点想往哪推」。
    /// 这一遍只在候选修法开启时跑；关闭时 `project` 的算术与改前逐位相同。
    private mutating func collectIntrusions(_ candidates: [ContactCandidate], balloons: [SoftBalloon]) -> [NearestEdge] {
        intrusions.removeAll(keepingCapacity: true)
        wrappedPairs.removeAll(keepingCapacity: true)
        // Indexed by the unchanged candidate order. Only inter-body entries
        // are filled; both passes read the same pose before Jacobi writeback.
        var nearest: [NearestEdge] = []
        let rPair = capsuleRadius
        // Each body's arrays are read once for the whole scan (the pose is fixed until the
        // Jacobi writeback), not through the body on every candidate and edge.
        let positionsOf = balloons.map { $0.solverPositions }
        let nextOf = balloons.map { $0.nextVertex }, prevOf = balloons.map { $0.prevVertex }
        for index in candidates.indices {
            let vb = candidates[index].vertexBalloon, eb = candidates[index].edgeBalloon
            if vb == eb { continue }
            let p = positionsOf[vb][candidates[index].vertex]
            if nearest.isEmpty { nearest = Array(repeating: NearestEdge(), count: candidates.count) }
            var raw = Self.nearestEdge(point: p, positions: positionsOf[eb], next: nextOf[eb], edges: candidates[index].edges)
            guard let f = Self.nearestFeature(point: p, positions: positionsOf[eb], next: nextOf[eb], prev: prevOf[eb],
                                              nearest: raw) else { nearest[index] = raw; continue }
            // The feature goes with the row: `project` reads it instead of recomputing it.
            raw.hasFeature = true; raw.normal = f.normal; raw.side = f.side
            nearest[index] = raw
            if f.side >= 0 { continue }
            let depth = f.distance + rPair
            var k = -1
            for (i, s) in intrusions.enumerated()
            where s.vertexBalloon == vb && s.edgeBalloon == eb { k = i; break }
            if k < 0 {
                intrusions.append(PairIntrusion(vertexBalloon: vb, edgeBalloon: eb,
                                                count: 0, sumDepth: 0, sumNormal: .zero, escape: .zero, wrapped: false))
                k = intrusions.count - 1
            }
            intrusions[k].count += 1
            intrusions[k].sumDepth += depth
            intrusions[k].sumNormal += f.normal * depth
        }
        for i in intrusions.indices {
            let s = intrusions[i]
            if ContactSolver.diagnosticCounters {
                ContactSolver.diagnosticIntrusionPairs += 1
                if s.sumDepth > 1e-12 {
                    ContactSolver.diagnosticMinAgreement =
                        Swift.min(ContactSolver.diagnosticMinAgreement, s.sumNormal.length / s.sumDepth)
                }
            }
            guard s.count >= ContactSolver.earWrapMinVertices, s.sumDepth > 1e-12 else { continue }
            let agreement = s.sumNormal.length / s.sumDepth
            guard agreement < ContactSolver.earWrapMaxAgreement else { continue }
            // 第三条门槛：整只球陷进去的才算缠绕，碰一角的不算（见`earWrapMinEnclosedFraction`）
            let total = Swift.max(balloons[s.vertexBalloon].vertexCount, 1)
            let enclosed = Double(s.count) / Double(total)
            if ContactSolver.diagnosticCounters {
                ContactSolver.diagnosticWrapMaxFraction = Swift.max(ContactSolver.diagnosticWrapMaxFraction, enclosed)
                ContactSolver.diagnosticWrapMinFraction = Swift.min(ContactSolver.diagnosticWrapMinFraction, enclosed)
            }
            guard enclosed >= ContactSolver.earWrapMinEnclosedFraction else { continue }
            // 第四条：两只球里至少有一只是撑起来的（见`earWrapMinHostSlack`）
            let hostSlack = Swift.max(balloons[s.edgeBalloon].membraneSlack(),
                                      balloons[s.vertexBalloon].membraneSlack())
            guard hostSlack >= ContactSolver.earWrapMinHostSlack else { continue }
            if ContactSolver.diagnosticCounters { ContactSolver.diagnosticWrapHits += 1 }
            // 统一推开方向取「对方质心指向自己质心」：耳朵卷成一圈围住球时，逐顶点的最近边法向
            // 指向四面八方、合力为零，只有这一条方向对整只球是一致的，也是离开对方本体最短的一路。
            let a = balloons[s.vertexBalloon], b = balloons[s.edgeBalloon]
            let u = (a.solverCentroid - b.solverCentroid).normalized(or: s.sumNormal.normalized(or: Vector2(x: 0, y: 1)))
            intrusions[i].escape = u
            intrusions[i].wrapped = true
            wrappedPairs.append((s.vertexBalloon, s.edgeBalloon))
        }
        return nearest
    }

    /// 已认定缠绕的有序对的统一推开方向；不是缠绕对时返回 nil。
    private func wrappedEscape(_ vertexBalloon: Int, _ edgeBalloon: Int) -> Vector2? {
        for s in intrusions where s.wrapped && s.vertexBalloon == vertexBalloon && s.edgeBalloon == edgeBalloon {
            return s.escape
        }
        return nil
    }

    private struct NearestEdge {
        var edge = -1
        var t = 0.0
        var q = Vector2.zero
        var distance = Double.infinity
        /// Set by `collectIntrusions` when `nearestFeature` found the feature: its normal and side.
        var hasFeature = false
        var normal = Vector2.zero
        var side = 0.0
    }

    /// Fewest bodies in one layer for which `buildCandidates` queries the bodies in parallel.
    static var parallelCandidateQueryMinBodies = 6

    // Keep the original edge order and strict comparison, including ties and
    // an invalid result. The intrusion-only normal guard must not discard a
    // raw feature that the main projection previously retained.
    @inline(__always)
    private static func nearestEdge(point p: Vector2, on b: SoftBalloon, edges: [Int]) -> NearestEdge {
        // Read the body's arrays once, not through the class on every edge.
        nearestEdge(point: p, positions: b.solverPositions, next: b.nextVertex, edges: edges)
    }

    @inline(__always)
    private static func nearestEdge(point p: Vector2, positions: [Vector2], next: [Int], edges: [Int]) -> NearestEdge {
        var bestEdge = -1
        var bestT = 0.0
        var bestQ = Vector2.zero
        var bestDist = Double.infinity
        for e in edges {
            let pa = positions[e], pb = positions[next[e]]
            let ab = pb - pa
            let l2 = ab.lengthSquared
            if l2 < 1e-24 { continue }
            var t = (p - pa).dot(ab) / l2
            t = Swift.min(Swift.max(t, 0.0), 1.0)
            let q = pa + ab * t
            let d = q.distance(to: p)
            if d < bestDist { bestDist = d; bestEdge = e; bestT = t; bestQ = q }
        }
        return NearestEdge(edge: bestEdge, t: bestT, q: bestQ, distance: bestDist)
    }

    /// Inter-balloon point rows in a peer's concave corner get a second row (default off). A
    /// row pushes a point out along its single nearest edge. Outside a peer, inside the contact
    /// band of both walls of a concave corner (a Heart's tip in another Heart's top notch), the
    /// nearest wall changes from substep to substep, so the push alternates between two
    /// directions about 80 degrees apart and the point never comes to rest (a strict
    /// 2-frame cycle of 0.2-0.3 mm per frame; with the other pile options on, the last thing
    /// keeping 20-balloon piles awake). With this option the early pass adds a row against the
    /// adjacent wall when the point lies outside the peer within the band of both walls and its
    /// nearest point on each is inside the edge (at a convex corner both clamp to the shared
    /// vertex, so convex corners get no second row), and the walls differ by more than 20 degrees.
    public static var contactConcaveCornerRows = false

    private func concaveCornerRows(_ candidates: [ContactCandidate], balloons: [SoftBalloon]) -> [ContactCandidate] {
        var extra: [ContactCandidate] = []
        let r = capsuleRadius, corner = Foundation.cos(20.0 * Double.pi / 180)
        for c in candidates where c.vertexBalloon != c.edgeBalloon && c.edges.count > 1 && !c.materialInterior {
            let a = balloons[c.vertexBalloon], b = balloons[c.edgeBalloon]
            let p = a.solverPositions[c.vertex]
            let raw = Self.nearestEdge(point: p, on: b, edges: c.edges)
            guard raw.edge >= 0, raw.distance < r, raw.t > 0, raw.t < 1 else { continue }
            let x = b.solverPositions, next = b.nextVertex, prev = b.prevVertex
            func outward(_ e: Int) -> Vector2? {
                let ab = x[next[e]] - x[e], len = ab.length
                return len > 1e-12 ? Vector2(x: ab.y / len, y: -ab.x / len) : nil
            }
            guard let n0 = outward(raw.edge), (p - raw.q).dot(n0) > 0 else { continue }
            for g in [prev[raw.edge], next[raw.edge]] where g >= 0 && g != raw.edge && c.edges.contains(g) {
                let pa = x[g], ab = x[next[g]] - pa, l2 = ab.lengthSquared
                if l2 < 1e-24 { continue }
                let t = (p - pa).dot(ab) / l2
                if t <= 0 || t >= 1 { continue }
                let q = pa + ab * t
                guard q.distance(to: p) < r, let ng = outward(g), (p - q).dot(ng) > 0, ng.dot(n0) < corner else { continue }
                extra.append(ContactCandidate(vertexBalloon: c.vertexBalloon, vertex: c.vertex, edgeBalloon: c.edgeBalloon, edges: [g]))
            }
        }
        return extra
    }

    /// 顶点对一组候选边的最近特征（与 `project` 里第 1、2 步同一套算法，供预扫复用）。
    static func nearestFeature(point p: Vector2, on b: SoftBalloon, edges: [Int])
        -> (edge: Int, t: Double, distance: Double, normal: Vector2, side: Double)? {
        nearestFeature(point: p, on: b, nearest: nearestEdge(point: p, on: b, edges: edges))
    }

    private static func nearestFeature(point p: Vector2, on b: SoftBalloon, nearest: NearestEdge)
        -> (edge: Int, t: Double, distance: Double, normal: Vector2, side: Double)? {
        nearestFeature(point: p, positions: b.solverPositions, next: b.nextVertex, prev: b.prevVertex, nearest: nearest)
    }

    @inline(__always)
    private static func nearestFeature(point p: Vector2, positions: [Vector2], next: [Int], prev: [Int], nearest: NearestEdge)
        -> (edge: Int, t: Double, distance: Double, normal: Vector2, side: Double)? {
        guard nearest.edge >= 0 else { return nil }
        let bestEdge = nearest.edge, bestT = nearest.t, bestQ = nearest.q, bestDist = nearest.distance
        let e0 = bestEdge, e1 = next[bestEdge]
        let pa = positions[e0], pb = positions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let outward = Vector2(x: ab.y / len, y: -ab.x / len)
        var featureNormal = outward
        if bestT <= 0 || bestT >= 1 {
            let k = bestT <= 0 ? e0 : e1
            let before = positions[prev[k]], after = positions[next[k]]
            let e = after - before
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
        let p = a.solverPositions[v]
        let q = a.solverPreviousPositions[v]
        if q.distance(to: p) < 1e-9 { return nil }
        var best: (point: Vector2, normal: Vector2, t: Double)?
        let positions = b.solverPositions, next = b.nextVertex
        for e in edges {
            let pa = positions[e], pb = positions[next[e]]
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
        project(candidates,balloons:balloons,friction:friction,dt:dt,normalPositionOnly:false)
    }
    /// The late reference pass removes penetration without another skin,
    /// friction impulse or reconstructed velocity change.
    mutating func project(_ candidates:[ContactCandidate],balloons:[SoftBalloon],friction:Double,
                          dt:Double,normalPositionOnly:Bool,
                          windowSupports:[[Int:[LateWindowSupport]]]?=nil,
                          currentInteriors:Bool=false) {
        // Rows rebuilt from the current pose with every winding-inside point
        // marked `materialInterior` (the late peer closure). See the seam notes
        // at the two uses below.
        let seamRows = currentInteriors && normalPositionOnly
        // Closure-pass limits and separation centres (see `closureMaxCorrection`,
        // `seamSeparationAreaCentroid`); both reduce to the old values when off.
        let clamp = seamRows && ContactSolver.closureMaxCorrection > 0 ? ContactSolver.closureMaxCorrection : maxCorrectionEffective
        var seamCentres = [Vector2?](repeating: nil, count: seamRows && ContactSolver.seamSeparationAreaCentroid ? balloons.count : 0)
        func separationCentre(_ k: Int) -> Vector2 {
            guard k < seamCentres.count else { return balloons[k].solverCentroid }
            if let c = seamCentres[k] { return c }
            let c = PhysicsWorld.areaCentroid(of: balloons[k]); seamCentres[k] = c
            return c
        }

        guard balloons.allSatisfy({ $0.provenanceFailureReason == nil }) else { return }
        // Second rows for points in a peer's concave corner (`contactConcaveCornerRows`).
        var candidates = candidates
        if ContactSolver.contactConcaveCornerRows && !normalPositionOnly && !Self.materialRunResponseEnabled {
            let extra = concaveCornerRows(candidates, balloons: balloons)
            if !extra.isEmpty { candidates += extra }
        }
        if !normalPositionOnly { normalDampingRows.removeAll(keepingCapacity: true) }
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
            penFade = [Double](repeating: 1, count: balloons.count)
            barrierOverrun = [Bool](repeating: false, count: balloons.count)
            penFadeDir = [Vector2](repeating: .zero, count: balloons.count)
        }
        if barrierOverrun.count < balloons.count {
            barrierOverrun = [Bool](repeating: false, count: balloons.count)
        }
        if penFadeDir.count < balloons.count {
            penFadeDir = [Vector2](repeating: .zero, count: balloons.count)
        }
        for i in 0..<balloons.count {
            untangleNetP[i] = .zero; untangleNetL[i] = 0; untangleNetHit[i] = false
            penFade[i] = 1; barrierOverrun[i] = false; penFadeDir[i] = .zero
        }
        // Through buffers: element stores through `self` re-checked uniqueness on every write.
        accum.withUnsafeMutableBufferPointer { for i in 0..<total { $0[i] = .zero } }
        accumShift.withUnsafeMutableBufferPointer { for i in 0..<total { $0[i] = .zero } }
        pairPenetrationNow.withUnsafeMutableBufferPointer { for i in 0..<total { $0[i] = 0 } }
        let frictionMode = !normalPositionOnly && friction > 0 ? ContactSolver.contactFrictionAveraging : 0
        let averageFriction = frictionMode == 1 || frictionMode == 2
        let sequentialFriction = frictionMode == 3 || frictionMode == 9
        let movingJacobi = frictionMode == 9
        if movingJacobi {
            // Mode 9: each balloon's mass-weighted mean velocity at the substep start.
            if bodyMeanSpeed.count < balloons.count { bodyMeanSpeed = [Double](repeating: 0, count: balloons.count) }
            for (bi, b) in balloons.enumerated() {
                let v = b.solverVelocities, m = b.solverMasses
                var p = Vector2.zero, mt = 0.0
                for i in 0..<b.vertexCount { p += v[i] * m[i]; mt += m[i] }
                bodyMeanSpeed[bi] = mt > 0 ? (p * (1.0 / mt)).length : 0
            }
        }
        if sequentialFriction {
            if frictionVelocity.count < total { frictionVelocity = [Vector2](repeating: .zero, count: total) }
            for (bi, b) in balloons.enumerated() {
                let base = accumOffsets[bi], v = b.solverVelocities
                for i in 0..<b.vertexCount { frictionVelocity[base + i] = v[i] }
            }
        }
        if averageFriction {
            frictionRows.removeAll(keepingCapacity: true)
            if frictionShare.count < total { frictionShare = [Double](repeating: 0, count: total) }
            for i in 0..<total { frictionShare[i] = 0 }
        }
        // 缠绕认定的预扫（耳朵吸入）：只在候选修法开启时跑，关闭时下面的算术与改前逐位相同。
        // 模式在进循环前解成两个布尔：`earFixMode` 是字符串，逐候选比字符串会进热路径。
        let fixConsistentSide = ContactSolver.earFixMode == "a" || ContactSolver.earFixMode == "ac"
        let fixBacktrack = ContactSolver.earFixMode == "b"
        let pairNearest: [NearestEdge]
        if ContactSolver.earFixMode != "off" {
            pairNearest = collectIntrusions(candidates, balloons: balloons)
        } else {
            pairNearest = []
            if !wrappedPairs.isEmpty { wrappedPairs.removeAll(keepingCapacity: true) }
        }
        let useMaterialResponse = Self.materialRunResponseEnabled
        let numericalPositions = useMaterialResponse ? balloons.map { $0.solverPositions } : []
        let numericalPrevious = useMaterialResponse ? balloons.map { $0.solverPreviousPositions } : []
        let numericalMasses = useMaterialResponse ? balloons.map { $0.solverMasses } : []
        let numericalTotals = useMaterialResponse ? numericalMasses.map { $0.reduce(0, +) } : []
        let numericalSupports = useMaterialResponse ? balloons.map { Self.materialContactSupport($0) } : []
        var numericalRows:[NumericalSample]=[]
        var numericalDomains:[Int:MaterialDomainIndex]=[:]
        var touched = false
        // A pair row whose feature `collectIntrusions` found (same pose, same arithmetic as steps
        // 1 and 2 below) and that leaves no penetration is skipped before either body is read:
        // the full path below reaches `pen >= 0` for it without any other effect. Not for the
        // material response, the entry backtrack (which acts before that test), counters, or a
        // closure row that is inside its peer (its distance comes from the separation line).
        let rejectPairRows = !pairNearest.isEmpty && !useMaterialResponse && !fixBacktrack
            && !ContactSolver.diagnosticCounters
        for candidateIndex in candidates.indices {
            if rejectPairRows && candidates[candidateIndex].vertexBalloon != candidates[candidateIndex].edgeBalloon {
                let f = pairNearest[candidateIndex]
                if f.hasFeature && !(normalPositionOnly && candidates[candidateIndex].materialInterior) {
                    let dist = f.side >= 0 ? f.distance : -f.distance
                    let pen = normalPositionOnly ? dist : dist - rPair
                    if pen >= 0 { continue }
                }
            }
            let c = candidates[candidateIndex]
            let a = balloons[c.vertexBalloon]
            let b = balloons[c.edgeBalloon]
            let isSelf = c.vertexBalloon == c.edgeBalloon
            let numericalPair = useMaterialResponse && !isSelf && (a.useCurrentNumericalEndpoint || b.useCurrentNumericalEndpoint)
            if isSelf && a.useCurrentNumericalEndpoint {continue}
            // Also handle externally supplied/stale mixed self candidates: do
            // not pick a cross-loop nearest feature and merely skip that row,
            // which would incorrectly discard its remaining same-loop contacts.
            let legacyEdges = isSelf && a.mainCrossLoopContactEnabled
                ? c.edges.filter{a.loopOfVertex[$0] == a.loopOfVertex[c.vertex]} : c.edges
            if legacyEdges.isEmpty {continue}
            // Every point inside its peer is already a materialInterior row, so
            // any other peer row is a point outside the peer. Its nearest-feature
            // side test can still read "inside" next to a concave corner of the
            // peer (a notch between two seam teeth), and pushing it there deepens
            // the notch: one source of the zigzag seam. Outside points need no push.
            if seamRows && !isSelf && !c.materialInterior { continue }
            let p = a.solverPositions[c.vertex]
            let nB = b.vertexCount
            _ = nB
            // 1. 最近特征
            let nearest = !isSelf && !pairNearest.isEmpty ? pairNearest[candidateIndex]
                : Self.nearestEdge(point: p, on: b, edges: legacyEdges)
            let bestEdge = nearest.edge, bestT = nearest.t, bestQ = nearest.q, bestDist = nearest.distance
            if bestEdge < 0 { continue }
            let e0 = bestEdge, e1 = b.nextVertex[bestEdge]
            // 自碰撞半径随环距增长（决策122）：按压凹坑的两侧在环上是**相邻**的，缓冲厚了坑就压不深
            // （实测自碰撞半径一律16 mm时，5 N按压内陷由19.89 mm掉到13.45 mm）；而缠绕发生在环上相距
            // 很远的两段之间（notes实测环距17到37），那里才需要厚缓冲。近处用球间口径，远处线性过渡到厚口径。
            //
            // **两个半径，分开算**（见`selfGoalGapBound`的长注释）：
            // `rGuard`＝决策122 的原样环距过渡，给「防新跨越」（CCD 的 skin）与「旧交叉恢复」
            // （解缠推量）用，与 2026-09-19 之前逐位相同；
            // `rSpacing`＝接触间距，给屏障`pen = dist - r`与候选乙的`gap`用，跟着目标形状走。
            var rGuard = rPair
            if isSelf, rSelf > rPair {
                let ring = Double(a.ringDistance(c.vertex, e0))
                let k = Swift.min(Swift.max((ring - selfRadiusNearRing) / Swift.max(selfRadiusFarRing - selfRadiusNearRing, 1), 0), 1)
                rGuard = rPair + (rSelf - rPair) * k
            }
            // 目标形状自身在该处的间距给接触间距定值（见`selfGoalGapBound`）。
            // `goalGap < 0` 表示这只球没有关键形态集（程序化几何、参考试验A到E），此时一切照旧。
            var goalGap = -1.0
            if isSelf, let goal = a.selfContactGoal, goal.count == a.vertexCount {
                let gv = goal[c.vertex]
                goalGap = gv.distance(to: PolygonMath.closestPoint(on: goal[e0], goal[e1], to: gv))
            }
            let useGoalBound = isSelf && goalGap >= 0 && ContactSolver.selfGoalGapBound
            var rSpacing = rGuard
            if useGoalBound {
                // 接触间距那条壳的近端起步值兼下限（见`selfContactGapFloor`的两档语义）：
                // `> 0`取给定值（默认这一档，两层乳胶厚度0.5412 mm），
                // `<= 0`取球间胶囊半径`rPair`（实测不修C2，只作A/B）。远端两档都仍按决策122 过渡到`rSelf`。
                // 近端 `k = 0`，所以环距 <= 12 时`rSpacing`就是这个下限，与`goalGap`无关。
                let rNear = ContactSolver.selfContactGapFloor > 0 ? ContactSolver.selfContactGapFloor : rPair
                if rSelf > rNear {
                    let ring = Double(a.ringDistance(c.vertex, e0))
                    let k = Swift.min(Swift.max((ring - selfRadiusNearRing) / Swift.max(selfRadiusFarRing - selfRadiusNearRing, 1), 0), 1)
                    rSpacing = rNear + (rSelf - rNear) * k
                } else {
                    rSpacing = rNear
                }
                rSpacing = Swift.min(rSpacing, Swift.max(goalGap * ContactSolver.selfGoalGapFraction, rNear))
            }
            let pa = b.solverPositions[e0], pb = b.solverPositions[e1]
            let ab = pb - pa
            let len = ab.length
            let outward = Vector2(x: ab.y / len, y: -ab.x / len)
            let dvec = p - bestQ
            // 2. 内外判定：垂足在边内用边法向；在端点用端点伪法向（相邻两边外法向平均）
            var featureNormal = outward
            if bestT <= 0 || bestT >= 1 {
                let k = bestT <= 0 ? e0 : e1
                let prev = b.solverPositions[b.prevVertex[k]], next = b.solverPositions[b.nextVertex[k]]
                let e = next - prev
                featureNormal = Vector2(x: e.y, y: -e.x).normalized(or: outward)
            }
            let t0 = bestT
            let side = dvec.dot(featureNormal)
            var n: Vector2
            var dist: Double
            var pushE0 = e0, pushT = bestT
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
                if !a.guardsSelfCrossing(vertex: c.vertex, edge: e0, minimumRing: untangleMinRing) {
                    ContactSolver.diagnosticRingBlocked += 1
                }
            }
            // 1.4 候选乙（2026-09-18）：自穿透**预测**对外力合力的衰减。
            //
            // 判据是「本子步这一对之间靠近了多少」比「还剩多少间距」：靠近量大于剩余间距，
            // 就说明照这个劲头再走一个子步一定穿过去，于是把抓取／球皮外力按 剩余/靠近 打折。
            // 为什么不能用现成的`deformationBrake`：它读的是**整体**形变（投影宽度比），
            // 而「一瓣折到另一瓣上」在两个主轴上的投影宽度几乎不变——实测首次交错那一帧
            // 刹车读数一路是 1.000（隔离快照，见 data/investigations/notes-drag-intersection）。
            // 系数写在球上、由`SoftBalloon.deformationBrake`乘出去，见那里的注释。
            // 环距门槛与 CCD 一致：正常按压折叠不该被减力。
            if isSelf, ContactSolver.grabPenetrationFade,
               a.ringDistance(c.vertex, e0) >= ContactSolver.selfCCDMinRing {
                // `"skin"` 口径：剩余间距量到**膜本身**而不是胶囊面，持续贴合时不再恒为 0。
                // 死区 `grabFadeGapFloor`：贴合时 `bestDist - r` 恒为 0，不给死区就任何靠近都触发。
                // 「还剩多少间距」量到的是接触面，所以用`rSpacing`（b3 实测换成`rSpacing`之后
                // 决策204 那道门没有重开：贴墙 30 格仍 0 交错）。
                let gap = ContactSolver.grabFadeGate == "skin"
                    ? Swift.max(bestDist, ContactSolver.grabFadeGapFloor)
                    : Swift.max(bestDist - rSpacing, ContactSolver.grabFadeGapFloor)
                let dv = a.solverPositions[c.vertex] - a.solverPreviousPositions[c.vertex]
                let de = (b.solverPositions[e0] - b.solverPreviousPositions[e0]) * (1.0 - bestT)
                    + (b.solverPositions[e1] - b.solverPreviousPositions[e1]) * bestT
                let sepDir = bestDist > 1e-12 ? dvec * (1.0 / bestDist) : featureNormal
                let closing = -(dv - de).dot(sepDir)
                if closing > 1e-9, closing > gap {
                    let f = Swift.max(ContactSolver.grabPenetrationFadeFloor, Swift.min(gap / closing, 1.0))
                    if f < penFade[c.vertexBalloon] {
                        penFade[c.vertexBalloon] = f
                        // 记下这一对的**分离方向**：方向化衰减只缩合力在它反向上的分量。
                        penFadeDir[c.vertexBalloon] = sepDir
                    }
                }
            }
            // 1.5 自碰撞的**连续碰撞检测**（候选甲，2026-09-18）。
            //
            // 上面那段注释交代了自碰撞没有内外判定、只有一个「按当前间距排斥」的近距屏障。
            // 需求方报的「贴着屏幕边缘把一瓣往另一瓣掰」实测就卡在这条屏障的时间分辨率上：
            // 贴墙时墙吃掉平移，抓取弹簧的跟随误差一路涨到力上限（`grabMaxForce` 2 N 满额），
            // 于是**一个子步里**两瓣之间的间距从 14.3 mm 直接合到 0（隔离快照实测，
            // `SoftBalloon.diagnosticStageHook` 逐阶段读数，见 data/investigations/notes-drag-intersection）。
            // 屏障半径在环距25 处才 15.1 mm，而屏障只在**子步末位置**上采样一次：
            // 子步开始时 pen 只有 -0.75 mm（几乎不修正），子步结束时已经穿过去了——
            // 屏障从来没有机会在「正在靠近」的那一刻看见它。加大半径或加大 maxCorrection 都不解决
            // 时间分辨率问题（状态文件第十节已经扫过参数），要补的是**时间维**上的判定。
            //
            // 这里补的正是这一维：顶点在本子步内从边的一侧走到了另一侧，就把它夹回起始那一侧的
            // 胶囊面上。判定用「边的子步起点位置」对起点、「边的当前位置」对终点，所以边自己在动
            // （另一瓣被甩过来撞上静止的顶点）也一样判得出。
            // 响应走**与普通接触完全相同的三点质量加权**，而不是解缠那种单边推：
            // 单边推既不守恒线动量也不守恒角动量，决策190 已经为此付过一次代价。
            // 作用范围与解缠一致（环距 >= `selfCCDMinRing`）：环上相邻的两段贴合是正常折叠，
            // 拦住它等于把按压凹坑封死（决策122 记过，5 N 按压内陷会从 19.89 mm 掉下去）。
            if isSelf, ContactSolver.selfCCDEnabled {
                var best: (normal: Vector2, separation: Double, t: Double, edge: Int)?
                // Each edge has its own eligibility; the nearest feature cannot
                // veto another, eligible crossing edge in this candidate group.
                for e in legacyEdges where a.guardsSelfCrossing(vertex: c.vertex, edge: e,
                                                            minimumRing: ContactSolver.selfCCDMinRing) {
                    // 两条判据合起来才盖得全「本子步内新出现的穿越」：
                    // `sweptSelfContact`盖的是「顶点换了边的一侧」（正面扎进去）；
                    // `freshCrossTarget`盖的是「顶点没换侧、但轮廓边横着滑进来把边跨住了」
                    // （从边的端点外面滑进展布之内，两个端点自始至终各在一侧）。
                    // 只做前一条时实测首交错只是从第12帧推到第20帧、并没有拦住（隔离快照 A/B）。
                    // skin 用`rGuard`（决策122 原样），不用接触间距：这里要的是「夹得稳」的量纲，
                    // 跟着放气目标缩到 0.54 mm 会夹不住（第一轮的回归，见`selfGoalGapBound`）。
                    var hit = ContactSolver.sweptSelfContact(balloon: a, vertex: c.vertex,
                                                             edge0: e, edge1: a.nextVertex[e], skin: rGuard)
                    if hit == nil {
                        hit = ContactSolver.freshCrossTarget(balloon: a, vertex: c.vertex,
                                                             edge0: e, edge1: a.nextVertex[e], skin: rGuard)
                    }
                    guard let h = hit else { continue }
                    // 同时穿过好几条边时取需要推回最远的那条（最深的那次穿越）
                    if best == nil || Swift.abs(h.separation) > Swift.abs(best!.separation) {
                        best = (h.normal, h.separation, h.t, e)
                    }
                }
                if let hit = best {
                    let g0 = hit.edge, g1 = a.nextVertex[hit.edge]
                    let tc = hit.t
                    var sep = hit.separation
                    if Swift.abs(sep) > maxCorrectionEffective {
                        sep = sep > 0 ? maxCorrectionEffective : -maxCorrectionEffective
                    }
                    let wPc = 1.0 / a.solverMasses[c.vertex]
                    let wAc = (1.0 - tc) * (1.0 - tc) / a.solverMasses[g0]
                    let wBc = tc * tc / a.solverMasses[g1]
                    let wsumc = wPc + wAc + wBc
                    if wsumc > 0 {
                        let lam = sep / wsumc
                        let base = accumOffsets[c.vertexBalloon]
                        accum[base + c.vertex] += hit.normal * (lam * wPc)
                        accum[base + g0] += hit.normal * (-lam * (1.0 - tc) / a.solverMasses[g0])
                        accum[base + g1] += hit.normal * (-lam * tc / a.solverMasses[g1])
                        // 不进搬运：拦下来的这段位移本来就不该留在速度里（非弹性接触）。
                        // 留在速度里的话下一子步会以同样的速度再撞一次，屏障变成一台弹簧。
                        if ContactSolver.diagnosticCounters { ContactSolver.diagnosticCCDHits += 1 }
                        barrierOverrun[c.vertexBalloon] = true
                        touched = true
                        continue
                    }
                }
            }
            if isSelf, selfCollisionUntangle {
                for e in legacyEdges where a.guardsSelfCrossing(vertex: c.vertex, edge: e,
                                                            minimumRing: untangleMinRing) {
                    if let hit = ContactSolver.untangleTarget(balloon: a, vertex: c.vertex,
                                                             edge0: e, edge1: a.nextVertex[e],
                                                             minimumRing: untangleMinRing) {
                        crossHit = hit
                        break
                    }
                }
            }
            if let cross = crossHit {
                // 直接累加解缠修正，帧末与其余修正一起施加。
                // 走通用的质量加权路径反而更差（maxCorrection夹在pen上、再被摩擦项拖住，实测treble 14→19）；
                // 自己立即位移则让解变成顺序相关、多处交叉互相打架（bunny 0→7、treble 15→20）。
                // 推量用`rGuard`（决策122 原样），不用接触间距：要的是「推得开」的量纲，
                // 跟着放气目标缩到 0.54 mm 时每子步只推 (depth + 0.54 mm)×0.10，交叉永远拆不掉。
                var d = cross.normal * ((cross.depth + rGuard) * untangleRelaxation)
                let l = d.length
                if l > maxCorrectionEffective { d = d * (maxCorrectionEffective / l) }
                accum[accumOffsets[c.vertexBalloon] + c.vertex] += d
                if ContactSolver.diagnosticCounters { ContactSolver.diagnosticUntangleHits += 1 }
                barrierOverrun[c.vertexBalloon] = true
                if ContactSolver.untangleRigidCompensation {
                    // 记下这份单边位移注入的动量与角动量，帧末（2.5步）用刚体场抵掉。见`untangleRigidCompensation`。
                    let m = a.solverMasses[c.vertex]
                    let pv = a.solverPositions[c.vertex]
                    untangleNetHit[c.vertexBalloon] = true
                    untangleNetP[c.vertexBalloon] += d * m
                    untangleNetL[c.vertexBalloon] += m * (pv.x * d.y - pv.y * d.x)
                }
                touched = true
                continue
            }
            if isSelf {
                // **自碰撞的内外判定来自时间方向**（候选甲的主体，2026-09-18）。
                //
                // 上面那段注释说清了这条屏障一直缺内外判定：只取正距离、按「当前分开的方向」排斥，
                // 于是轮廓一旦被推过去，`dvec`就翻向，屏障**反过来把它往里推**——成了一台棘轮。
                // 实测（隔离快照逐阶段读数）：交错形成之后两瓣之间的间距被这台棘轮压到 0.03 mm，
                // 而屏障半径在那个环距上是 15 mm，等于完全失效；解缠每子步只走 10%，推不过它。
                // 闭合凸轮廓上没法用外法向半平面判内外（决策122 已经判过，会凭空造接触），
                // 但**时间方向上有**：子步起点的构型是不交叉的（这一点由子步末端的兜底夹持保证），
                // 所以「子步起点时顶点在边的哪一侧」就是正确的一侧。
                // 把法向按那一侧定向、距离取**带符号**的，屏障就有了方向：穿过去时距离为负、
                // 穿透量 = dist - r 更负，修正把它往回推，而不是往里推。
                var signedNormal: Vector2? = nil
                if ContactSolver.selfCCDEnabled, a.ringDistance(c.vertex, e0) >= ContactSolver.selfCCDMinRing,
                   let sgn = ContactSolver.signedSelfSide(balloon: a, vertex: c.vertex, edge0: e0, edge1: e1) {
                    signedNormal = outward * sgn
                }
                if let sn = signedNormal {
                    n = sn
                    dist = (p - pa).dot(sn)
                } else {
                    dist = bestDist
                    if dist > 1e-12 { n = dvec * (1.0 / dist) } else { n = featureNormal }
                }
            } else if numericalPair {
                // Same signed nearest-material distance as the late pass:
                // oriented outer/hole winding chooses the sign, while the
                // closest-point gradient chooses the response direction.
                if numericalDomains[c.edgeBalloon]==nil {
                    numericalDomains[c.edgeBalloon]=MaterialDomainIndex(
                        positions:numericalPositions[c.edgeBalloon],next:b.nextVertex)
                }
                let inside=numericalDomains[c.edgeBalloon]!.contains(p)
                dist=inside ? -bestDist:bestDist
                n=bestDist>0 ? dvec*((inside ? -1.0:1.0)/bestDist):featureNormal
            } else if normalPositionOnly && !isSelf && c.materialInterior {
                // Winding already placed this point inside the peer's material
                // (buildCandidates materialInteriors). Where two outlines interlock
                // like a zipper, nearest-edge pushes point in inconsistent
                // directions and never settle; push every such point along the
                // pair's shared separation direction instead. The step is the
                // smaller of the way out along that line and the nearest-boundary
                // distance, so it never moves a point further than the nearest-edge
                // push would; the closure passes repeat it. Nearest boundary point
                // as fallback when that line does not leave the peer.
                let separation = (separationCentre(c.vertexBalloon) - separationCentre(c.edgeBalloon)).normalized(or: .zero)
                if separation != .zero, let exit = Self.rayExit(from: p, along: separation, edges: legacyEdges, on: b) {
                    dist = -min(exit.distance, bestDist)
                    n = separation
                    if seamRows { pushE0 = exit.edge; pushT = exit.fraction }
                } else {
                    dist = -bestDist
                    n = bestDist > 1e-12 ? dvec * (-1.0 / bestDist) : featureNormal
                }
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
                } else if fixBacktrack && !a.useCurrentNumericalEndpoint && !b.useCurrentNumericalEndpoint {
                    if let back = ContactSolver.entryBacktrack(balloonA: a, vertex: c.vertex, balloonB: b,
                                                               edges: legacyEdges, radius: rGuard) {
                        var d = back
                        let l = d.length
                        if l > maxCorrectionEffective { d = d * (maxCorrectionEffective / l) }
                        accum[accumOffsets[c.vertexBalloon] + c.vertex] += d
                        if ContactSolver.diagnosticCounters {
                            ContactSolver.diagnosticPairCorrection += d.length
                            ContactSolver.diagnosticPairMaxPenetration =
                                Swift.max(ContactSolver.diagnosticPairMaxPenetration, bestDist + rGuard)
                        }
                        touched = true
                        continue
                    }
                }
            }
            var pen = normalPositionOnly ? dist : dist - rSpacing
            if isSelf, pen < 0, let hook = ContactSolver.diagnosticSelfBarrierHook {
                SoftBalloon.withProvenanceObservation {
                    hook(a.ringDistance(c.vertex, e0), rSpacing, dist, goalGap, c.vertex, e0, e1)
                }
                guard balloons.allSatisfy({ $0.provenanceFailureReason == nil }) else { return }
            }
            if pen >= 0 { continue }
            if -pen > clamp { pen = -clamp }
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
            if useMaterialResponse && !isSelf && (a.useCurrentNumericalEndpoint || b.useCurrentNumericalEndpoint) {
                let depth = -pen
                let key=accumOffsets[c.vertexBalloon]+c.vertex
                pairPenetrationNow[key]=max(pairPenetrationNow[key],depth)
                numericalRows.append(NumericalSample(a:c.vertexBalloon,b:c.edgeBalloon,
                    vertex:c.vertex,edge:e0,fraction:t,normal:n,distance:depth,
                    velocityEnabled:!normalPositionOnly,frictionCoefficient:friction))
                if balloonContactNormals[c.vertexBalloon].count<8 {balloonContactNormals[c.vertexBalloon].append(n)}
                if balloonContactNormals[c.edgeBalloon].count<8 {balloonContactNormals[c.edgeBalloon].append(n * -1)}
                if ContactSolver.diagnosticCounters {
                    ContactSolver.diagnosticPairMaxPenetration=max(ContactSolver.diagnosticPairMaxPenetration,depth)
                }
                touched=true
                continue
            }
            if seamRows && !isSelf {
                // The point moves along the separation line and the peer edge that
                // line actually crosses moves back along it, so both outlines close
                // the gap along one line. Pushing the nearest edge instead moved
                // an edge that may lie to the side of that line (another tooth).
                let f0 = pushE0, f1 = b.nextVertex[pushE0], tt = pushT
                let base = accumOffsets[c.vertexBalloon], bbase = accumOffsets[c.edgeBalloon]
                let wPv = 1.0 / a.solverMasses[c.vertex]
                let wa = (1 - tt) * (1 - tt) / b.solverMasses[f0], wb = tt * tt / b.solverMasses[f1]
                let ws = wPv + wa + wb
                if ws <= 0 { continue }
                let lam = -pen / ws
                let dP = n * (lam * wPv), dA = n * (-lam * (1 - tt) / b.solverMasses[f0]), dB = n * (-lam * tt / b.solverMasses[f1])
                accum[base + c.vertex] += dP
                accum[bbase + f0] += dA
                accum[bbase + f1] += dB
                if ContactSolver.closureCancelsApproach {
                    // Inelastic like the regular rows: the part of the correction that undoes
                    // this substep's relative approach along n stays out of the history (the
                    // reconstructed velocity loses that approach); only the rest is transport.
                    let pa0 = a.solverPreviousPositions, pb0 = b.solverPreviousPositions
                    let moveA = a.solverPositions[c.vertex] - pa0[c.vertex]
                    let moveB = (b.solverPositions[f0] - pb0[f0]) * (1 - tt) + (b.solverPositions[f1] - pb0[f1]) * tt
                    let approach = Swift.max(0, -(moveA - moveB).dot(n))
                    let depth = -pen
                    let f = depth > 1e-12 ? Swift.max(0, depth - approach) / depth : 0
                    accumShift[base + c.vertex] += dP * f
                    accumShift[bbase + f0] += dA * f
                    accumShift[bbase + f1] += dB * f
                }
                if balloonContactNormals[c.vertexBalloon].count < 8 { balloonContactNormals[c.vertexBalloon].append(n) }
                if balloonContactNormals[c.edgeBalloon].count < 8 { balloonContactNormals[c.edgeBalloon].append(n * -1.0) }
                touched = true
                continue
            }
            let wP = 1.0 / a.solverMasses[c.vertex]
            let wA = (1.0 - t) * (1.0 - t) / b.solverMasses[e0]
            let wB = t * t / b.solverMasses[e1]
            let wsum = wP + wA + wB
            if wsum <= 0 { continue }
            let lambda = -pen / wsum
            var dP = n * (lambda * wP)
            var dA = n * (-lambda * (1.0 - t) / b.solverMasses[e0])
            var dB = n * (-lambda * t / b.solverMasses[e1])
            var diagSlide = 0.0, diagCorr = 0.0
            var frictionRowParts: (Vector2, Vector2, Vector2)? = nil
            // 库仑摩擦：切向相对位移限制在μ·|穿透|内
            if !normalPositionOnly && friction > 0 {
                let tan = Vector2(x: -n.y, y: n.x)
                var sequential = sequentialFriction && !isSelf
                if sequential && movingJacobi
                    && Swift.max(bodyMeanSpeed[c.vertexBalloon], bodyMeanSpeed[c.edgeBalloon]) > ContactSolver.contactFrictionJacobiBodySpeed {
                    sequential = false
                }
                let kP = accumOffsets[c.vertexBalloon] + c.vertex, kA = accumOffsets[c.edgeBalloon] + e0, kB = accumOffsets[c.edgeBalloon] + e1
                let vEdge0 = sequential ? frictionVelocity[kA] * (1.0 - t) + frictionVelocity[kB] * t
                    : b.solverVelocities[e0] * (1.0 - t) + b.solverVelocities[e1] * t
                let relT = ((sequential ? frictionVelocity[kP] : a.solverVelocities[c.vertex]) - vEdge0).dot(tan)
                let slide = relT * dt
                let maxSlide = friction * abs(pen)
                let corr: Double
                if friction.isInfinite || abs(slide) <= maxSlide {
                    corr = -slide
                } else {
                    corr = slide > 0 ? -maxSlide : maxSlide
                }
                let lamT = corr / wsum
                if averageFriction && !isSelf {
                    frictionRowParts = (tan * (lamT * wP), tan * (-lamT * (1.0 - t) / b.solverMasses[e0]),
                                        tan * (-lamT * t / b.solverMasses[e1]))
                } else if sequential {
                    // The rows after this one see the slide this row's correction leaves.
                    let tP = tan * (lamT * wP), tA = tan * (-lamT * (1.0 - t) / b.solverMasses[e0]), tB = tan * (-lamT * t / b.solverMasses[e1])
                    dP += tP; dA += tA; dB += tB
                    let invDt = 1.0 / dt
                    frictionVelocity[kP] += tP * invDt; frictionVelocity[kA] += tA * invDt; frictionVelocity[kB] += tB * invDt
                } else {
                dP += tan * (lamT * wP)
                dA += tan * (-lamT * (1.0 - t) / b.solverMasses[e0])
                dB += tan * (-lamT * t / b.solverMasses[e1])
                }
                diagSlide = slide; diagCorr = corr
            }
            accum[accumOffsets[c.vertexBalloon] + c.vertex] += dP
            accum[accumOffsets[c.edgeBalloon] + e0] += dA
            accum[accumOffsets[c.edgeBalloon] + e1] += dB
            if let hook = ContactSolver.diagnosticPairRowHook {
                hook(a, c.vertex, b, e0, e1, t, pen, n, diagSlide, diagCorr, normalPositionOnly ? 1 : 0)
            }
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
            let vEdge = b.solverVelocities[e0] * (1.0 - t) + b.solverVelocities[e1] * t
            let approach = max(0.0, -(a.solverVelocities[c.vertex] - vEdge).dot(n))
            let allowed = approach * dt
            let depth = -pen
            let key = accumOffsets[c.vertexBalloon] + c.vertex
            let previousDepth = SoftBalloon.transportOnlyNewPenetration ? lastPairPenetration[key] : 0
            let newlyAdded = Swift.max(0, depth - previousDepth)
            pairPenetrationNow[key] = Swift.max(pairPenetrationNow[key], depth)
            var transportShare = 0.0
            if newlyAdded > allowed, depth > 1e-12 {
                let f = (newlyAdded - allowed) / depth
                transportShare = f
                accumShift[accumOffsets[c.vertexBalloon] + c.vertex] += dP * f
                accumShift[accumOffsets[c.edgeBalloon] + e0] += dA * f
                accumShift[accumOffsets[c.edgeBalloon] + e1] += dB * f
            }
            if let parts = frictionRowParts {
                // Friction of this row, applied after the loop scaled by how many rows share
                // its vertices (`contactFrictionAveraging`); same transport share as the row.
                frictionRowParts = nil
                let kA = accumOffsets[c.edgeBalloon] + e0, kB = accumOffsets[c.edgeBalloon] + e1
                frictionRows.append((key, kA, kB, t, parts.0, parts.1, parts.2, transportShare))
                frictionShare[key] += 1; frictionShare[kA] += 1 - t; frictionShare[kB] += t
            }
            // 法向阻尼（决策141）：接触本身没有任何耗散，两只球贴上之后相对法向速度会在±0.02 m/s
            // 之间来回摆、间距在6.6到8.0 mm之间震荡着收敛——观感就是「一接触就互相小幅弹开」
            // （需求方2026-09-16）。这里把**正在分离**的那部分相对法向速度按比例吃掉，
            // 让接触接近完全非弹性；靠近的那部分不动，免得干扰上面的穿透处理。
            // PBD的速度是由位置差回算的，所以要改的是子步起点而不是velocities。
            if !normalPositionOnly && contactNormalDamping > 0 && ContactSolver.contactNormalDampingOnLeftVelocity {
                // Applied to the velocity this substep leaves, see `contactNormalDampingOnLeftVelocity`.
                normalDampingRows.append((c.vertexBalloon, c.vertex, c.edgeBalloon, e0, e1, t, n))
            } else if !normalPositionOnly && contactNormalDamping > 0 {
                // 不分方向都吃：只吃「正在分离」的那部分实测完全无效（持续接触时这个条件几乎不成立），
                // 而堆在一起的球会一直抖——6只球实测最大顶点速度稳定在0.20 m/s、9秒不衰减，
                // 柔软程度75时升到0.40（需求方2026-09-16「反复持续抖动」）。接触本身没有任何耗散，
                // 这里给它一点粘性：相对法向速度按比例扣掉，接触就能安定下来。
                let vRel = (a.solverVelocities[c.vertex] - vEdge).dot(n)
                if abs(vRel) > 1e-9 {
                    let kill = n * (vRel * Swift.min(contactNormalDamping, 1.0) * dt)
                    let wP2 = 1.0 / a.solverMasses[c.vertex]
                    let wA2 = (1.0 - t) / b.solverMasses[e0]
                    let wB2 = t / b.solverMasses[e1]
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
        if averageFriction && !frictionRows.isEmpty {
            // See `contactFrictionAveraging`. Mode 1: each vertex's friction sum divided by its
            // row share; mode 2: each row scaled by the share of its most shared participant
            // (the vertex, or the nearer edge end), so every row keeps zero net momentum.
            let perRow = ContactSolver.contactFrictionAveraging == 2
            for r in frictionRows {
                if perRow {
                    let s = 1.0 / Swift.max(1.0, frictionShare[r.p], r.t < 0.5 ? frictionShare[r.a] : frictionShare[r.b])
                    accum[r.p] += r.dP * s; accum[r.a] += r.dA * s; accum[r.b] += r.dB * s
                    if r.shift > 0 { accumShift[r.p] += r.dP * (s * r.shift); accumShift[r.a] += r.dA * (s * r.shift); accumShift[r.b] += r.dB * (s * r.shift) }
                } else {
                    let sp = 1.0 / Swift.max(1.0, frictionShare[r.p]), sa = 1.0 / Swift.max(1.0, frictionShare[r.a]), sb = 1.0 / Swift.max(1.0, frictionShare[r.b])
                    accum[r.p] += r.dP * sp; accum[r.a] += r.dA * sa; accum[r.b] += r.dB * sb
                    if r.shift > 0 { accumShift[r.p] += r.dP * (sp * r.shift); accumShift[r.a] += r.dA * (sa * r.shift); accumShift[r.b] += r.dB * (sb * r.shift) }
                }
            }
        }
        // 候选甲的第三条：把「环距够远的自碰撞候选对」交给`SoftBalloon.endSubstep`末端的兜底夹持。
        // 为什么不在这里夹：自碰撞求解跑在子步的**接触**位（第4步），而腔面积、逐边、形状匹配
        // 跑在它**之后**（第5步）——实测接触后已经解干净（0对、间距1.14 mm）的子步，
        // 被`projectGasArea`重新压出2对（隔离快照逐阶段读数）。夹持必须放在子步真正的末尾，
        // 而那里（`endSubstep`）看不到候选表，所以候选对由这里递过去。
        if ContactSolver.selfCCDEnabled {
            let minRing = ContactSolver.selfCCDMinRing
            for c in candidates where c.vertexBalloon == c.edgeBalloon {
                let a = balloons[c.vertexBalloon]
                if a.useCurrentNumericalEndpoint {continue}
                for e in c.edges where (!a.mainCrossLoopContactEnabled
                    || a.loopOfVertex[c.vertex] == a.loopOfVertex[e])
                    && a.guardsSelfCrossing(vertex: c.vertex, edge: e, minimumRing: minRing) {
                    a.selfCCDWatch.append((Int32(c.vertex), Int32(e)))
                }
            }
        }
        // 候选乙的系数写回球上（要在`touched`早退之前：只预测、没有真修正的那些子步也得衰减）
        if ContactSolver.grabPenetrationFade {
            let gateOnBarrier = ContactSolver.grabFadeGate == "barrier"
            for (bi, b) in balloons.enumerated() where penFade[bi] < 1 {
                if gateOnBarrier && !barrierOverrun[bi] { continue }
                if penFade[bi] < b.selfPenetrationFade {
                    b.selfPenetrationFade = penFade[bi]
                    b.selfPenetrationFadeDirection = penFadeDir[bi]
                }
            }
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
                for v in 0..<n { let m = b.solverMasses[v]; mass += m; com += b.solverPositions[v] * m }
                if mass <= 0 { continue }
                com = com * (1.0 / mass)
                var inertia = 0.0
                for v in 0..<n {
                    let rv = b.solverPositions[v] - com
                    inertia += b.solverMasses[v] * rv.lengthSquared
                }
                let netP = untangleNetP[bi]
                // 对质心取矩 = 对原点取矩 - com × P
                let netL = untangleNetL[bi] - (com.x * netP.y - com.y * netP.x)
                let dv = netP * (-1.0 / mass)
                let omega = inertia > 1e-18 ? netL / inertia : 0.0
                let base = accumOffsets[bi]
                for v in 0..<n {
                    let rv = b.solverPositions[v] - com
                    accum[base + v] += dv + Vector2(x: omega * rv.y, y: -omega * rv.x)
                }
            }
        }
        // 3. 限幅施加（位移与搬运部分按同一比例缩放）

        for (bi, b) in balloons.enumerated() {
            let base = accumOffsets[bi]
            for v in 0..<b.vertexCount {

                let d = accum[base + v]
                // An untouched vertex (exact zero) has length 0 below; skip it without the root.
                if d.x == 0 && d.y == 0 { continue }
                let len = d.length
                if len <= 0 { continue }
                if normalPositionOnly, let supports = windowSupports?[bi][v] {
                    let scale = len > maxCorrectionEffective ? maxCorrectionEffective / len : 1.0
                    let proposed = d * scale
                    let p = b.solverPositions[v]
                    let clipped = supports.reduce(proposed) { $1.retainingTangentialPart($0, from: p) }
                    if clipped != proposed {
                        if clipped != .zero {
                            b.displace(vertex: v, by: clipped)
                            guard b.provenanceFailureReason == nil else { return }
                            b.shiftPrevious(vertex: v, by: clipped)
                            guard b.provenanceFailureReason == nil else { return }
                        }
                        continue
                    }
                }
                let scale = len > clamp ? clamp / len : 1.0
                b.displace(vertex: v, by: d * scale); guard b.provenanceFailureReason == nil else { return }
                let s = normalPositionOnly && !(seamRows && ContactSolver.closureCancelsApproach) ? d : accumShift[base + v]
                if s.lengthSquared > 0 { b.shiftPrevious(vertex: v, by: s * scale); guard b.provenanceFailureReason == nil else { return } }
            }
        }
        // Numerical rows bypass the old per-vertex clip: clipping individual
        // samples would destroy the common translation and continuous field.
        if useMaterialResponse {
            commitNumericalSamples(numericalRows,balloons:balloons,positions:numericalPositions,previous:numericalPrevious,
                masses:numericalMasses,totals:numericalTotals,supports:numericalSupports)
        }
        guard balloons.allSatisfy({$0.provenanceFailureReason == nil}) else{return}
        // 滚动球间穿透记录（决策172）：没接触到的顶点自然归零，接触解除后不留陈值
        if !normalPositionOnly && lastPairPenetration.count >= total {
            pairPenetrationNow.withUnsafeBufferPointer { now in
                lastPairPenetration.withUnsafeMutableBufferPointer { last in for i in 0..<total { last[i] = now[i] } }
            }
        }
    }

    /// 自碰撞的内外判定（候选甲的主体，2026-09-18）：顶点`v`在**子步起点**时位于边(e0,e1)的哪一侧。
    ///
    /// 返回 +1 / -1，乘在边的当前外法向上就得到「指向正确一侧」的法向。
    /// 子步起点的构型由子步末端的兜底夹持保证不交叉，所以那一侧就是正确的一侧。
    /// 起点时垂足落在边的展布之外太远（拐角外侧）时符号没有几何意义，返回 nil 退回旧行为。
    static func signedSelfSide(balloon b: SoftBalloon, vertex v: Int, edge0 e0: Int, edge1 e1: Int) -> Double? {
        if v == e0 || v == e1 { return nil }
        let a0 = b.selfCCDStartPositions[e0], a1 = b.selfCCDStartPositions[e1]
        let ab = a1 - a0
        let len2 = ab.lengthSquared
        if len2 < 1e-24 { return nil }
        let t = (b.selfCCDStartPositions[v] - a0).dot(ab) / len2
        if t < -0.5 || t > 1.5 { return nil }
        let len = len2.squareRoot()
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let s = (b.selfCCDStartPositions[v] - a0).dot(nrm)
        if Swift.abs(s) < 1e-9 { return nil }
        // 边在一个子步里转过90度以上就没法把两端的「同一侧」对上号
        let cb = b.solverPositions[e1] - b.solverPositions[e0]
        let lNow = cb.length
        if lNow < 1e-12 { return nil }
        let nNow = Vector2(x: cb.y / lNow, y: -cb.x / lNow)
        if nrm.dot(nNow) <= 0 { return nil }
        return s > 0 ? 1.0 : -1.0
    }

    /// 连续碰撞判据（候选甲，2026-09-18）：顶点`v`在本子步内有没有**穿过**边(e0,e1)。
    ///
    /// 与`untangleTarget`的差别是时间维：那条看的是「现在已经交叉了没有」（事后解缠），
    /// 这条看的是「子步起点在这一侧、子步终点在另一侧」（事前拦截）。
    /// 边自己也在动，所以起点侧拿边的`selfCCDStartPositions`判、终点侧拿边的当前位置判——
    /// 「另一瓣被甩过来撞上静止的顶点」与「顶点被推向静止的另一瓣」两种情形都能判出来。
    ///
    /// 返回(边的当前外法向, 需要沿该法向补的位移, 边上的落点参数t)。
    /// 目标位置是「退回**子步起点那一侧**、间距不超过子步起点原有的那个值、也不超过胶囊半径`skin`」，
    /// 理由见函数体里那段注释。nil 表示本子步没有穿越。
    static func sweptSelfContact(balloon b: SoftBalloon, vertex v: Int, edge0 e0: Int, edge1 e1: Int,
                                 skin: Double) -> (normal: Vector2, separation: Double, t: Double)? {
        if v == e0 || v == e1 { return nil }
        let a0 = b.selfCCDStartPositions[e0], a1 = b.selfCCDStartPositions[e1]
        let c0 = b.solverPositions[e0], c1 = b.solverPositions[e1]
        let abPrev = a1 - a0, abNow = c1 - c0
        let lPrev = abPrev.length, lNow = abNow.length
        if lPrev < 1e-12 || lNow < 1e-12 { return nil }
        let nPrev = Vector2(x: abPrev.y / lPrev, y: -abPrev.x / lPrev)
        let nNow = Vector2(x: abNow.y / lNow, y: -abNow.x / lNow)
        // 边在一个子步里转过90度以上就没法把两端的「同一侧」对上号，交给事后解缠
        if nPrev.dot(nNow) <= 0 { return nil }
        let p0 = b.selfCCDStartPositions[v], p1 = b.solverPositions[v]
        let sStart = (p0 - a0).dot(nPrev)
        let sEnd = (p1 - c0).dot(nNow)
        if sStart == 0 { return nil }
        if sStart * sEnd > 0 { return nil }
        // 落点要落在边的展布之内，否则是从端点外面绕过去的，不算穿越
        // （端点外面本来就有相邻边接着判，在这里当穿越会把正常的绕行也拦下来）
        let t = (p1 - c0).dot(abNow) / (lNow * lNow)
        if t < -0.1 || t > 1.1 { return nil }
        let tc = Swift.min(Swift.max(t, 0.0), 1.0)
        // 目标位置＝「退回子步起点那一侧的接触面」，但**不推得比子步起点还远**。
        // 一律推到胶囊面(skin)是行不通的：一个子步里同一小片轮廓上常常同时有十来条这样的约束
        // （实测一个子步 11 次命中），Jacobi 同时解、每个顶点又要过 `maxCorrection` 的总量限幅，
        // 目标定得越远互相打架越厉害，实测反而拦不住（尾段仍 2.00 对）。
        // 夹回起点那一侧是连续碰撞检测的本义（「把位移夹到接触面」），位移最小、不可能注入能量。
        let back = Swift.min(Swift.max(Swift.abs(sStart), ContactSolver.selfCCDMinSkin), skin)
        let goal = (sStart > 0 ? 1.0 : -1.0) * back
        return (nNow, goal - sEnd, tc)
    }

    /// 「本子步刚形成的交叉」判据（候选甲的第二条，2026-09-18）。
    ///
    /// 与`untangleTarget`用的是同一个几何测试（顶点`v`的相邻轮廓边与边(e0,e1)真相交），
    /// 只多问一句：**子步起点上这一对相交了没有**。没有，就说明这个交叉是本子步刚做出来的，
    /// 那它就还是「穿入」而不是「已经缠住」——可以按全额推回去，而不必像解缠那样
    /// 每子步只走`untangleRelaxation`（0.10）那一点点。
    ///
    /// 为什么光有`sweptSelfContact`不够：两条边也可以**横着滑进来**相交——
    /// 顶点自始至终待在边所在直线的同一侧，只是落点参数 t 从展布外滑进了 [0,1]。
    /// 这时没有任何一个顶点「换过边」，换侧判据看不见它（实测这正是 CCD 单独上阵时
    /// 仍然在第20帧交错的那条路径）。
    ///
    /// 返回口径与`sweptSelfContact`一致：(边的当前外法向, 沿法向要补的位移, 落点参数)。
    /// 目标位置取「相邻端点所在的那一侧、离边`skin`远」——相交时两端必然分居两侧，
    /// 相邻端点那一侧就是正确的一侧（与决策122 的推理同源）。
    /// 与解缠一样只处理「越过去较浅」的那个顶点，深的那个由它自己的候选处理，位移最小。
    static func freshCrossTarget(balloon b: SoftBalloon, vertex v: Int, edge0 e0: Int, edge1 e1: Int,
                                 skin: Double) -> (normal: Vector2, separation: Double, t: Double)? {
        if v == e0 || v == e1 { return nil }
        let pa = b.solverPositions[e0], pb = b.solverPositions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let pv = b.solverPositions[v]
        let sv = (pv - pa).dot(nrm)
        for w in [b.nextVertex[v], b.prevVertex[v]] {
            if w == e0 || w == e1 { continue }
            if !b.guardsSelfCrossing(vertex: v, neighbor: w, edge: e0,
                                     minimumRing: ContactSolver.selfCCDMinRing) { continue }
            let pw = b.solverPositions[w]
            if !PolygonMath.segmentsIntersect(pv, pw, pa, pb) { continue }
            // 子步起点上就已经相交＝旧账，交给解缠慢慢解，这里不插手
            if PolygonMath.segmentsIntersect(b.selfCCDStartPositions[v], b.selfCCDStartPositions[w],
                                             b.selfCCDStartPositions[e0], b.selfCCDStartPositions[e1]) { continue }
            let sw = (pw - pa).dot(nrm)
            if sv * sw >= 0 { continue }
            if Swift.abs(sv) > Swift.abs(sw) { continue }
            let t = Swift.min(Swift.max((pv - pa).dot(ab) / (len * len), 0.0), 1.0)
            // 与`sweptSelfContact`同一条：只夹回子步起点时的间距，不推到胶囊面。
            let abPrev = b.selfCCDStartPositions[e1] - b.selfCCDStartPositions[e0]
            let lPrev = abPrev.length
            var sPrev = Swift.abs(sv)
            if lPrev > 1e-12 {
                let nPrev = Vector2(x: abPrev.y / lPrev, y: -abPrev.x / lPrev)
                sPrev = Swift.abs((b.selfCCDStartPositions[v] - b.selfCCDStartPositions[e0]).dot(nPrev))
            }
            let back = Swift.min(Swift.max(sPrev, ContactSolver.selfCCDMinSkin), skin)
            let goal = (sw > 0 ? 1.0 : -1.0) * back
            return (nrm, goal - sv, t)
        }
        return nil
    }

    /// 解缠判据（决策122）：顶点`v`的相邻轮廓边若与边(e0,e1)真的相交，给出把`v`推回正确一侧的方向与深度。
    /// 相交时v与其相邻端点必然分居(e0,e1)所在直线两侧，正确的一侧就是相邻端点那一侧；
    /// 只在v是「越过去较浅」的那个时才报，深的那个由它自己的候选处理，位移最小。nil表示没交叉。
    static func untangleTarget(balloon b: SoftBalloon, vertex v: Int, edge0 e0: Int, edge1 e1: Int,
                               minimumRing: Int)
        -> (normal: Vector2, depth: Double)? {
        if v == e0 || v == e1 { return nil }
        let pa = b.solverPositions[e0], pb = b.solverPositions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let pv = b.solverPositions[v]
        let sv = (pv - pa).dot(nrm)
        for w in [b.nextVertex[v], b.prevVertex[v]] {
            if w == e0 || w == e1 { continue }
            if !b.guardsSelfCrossing(vertex: v, neighbor: w, edge: e0,
                                     minimumRing: minimumRing) { continue }
            let pw = b.solverPositions[w]
            if !PolygonMath.segmentsIntersect(pv, pw, pa, pb) { continue }
            let sw = (pw - pa).dot(nrm)
            if sv * sw >= 0 { continue }
            if Swift.abs(sv) > Swift.abs(sw) { continue }
            return (sw > 0 ? nrm : nrm * -1.0, Swift.abs(sv))
        }
        return nil
    }
    /// Decision 141's contact viscosity on the relative normal velocity the substep leaves (see
    /// `contactNormalDampingOnLeftVelocity`). Called once per substep with the bodies of the early
    /// pass, after every contact pass and before any body's `endSubstep`, so the substep's own
    /// velocity reconstruction (and its vibration filter memory) sees the result. Each row reads
    /// the current velocity (final position minus history, including the rows before it) and moves
    /// the history by the same share, mass weights and zero net momentum as the early-pass form:
    /// an inelastic share of one contact impulse, so every row only removes kinetic energy, and two
    /// rows on the same pair never remove more than the relative velocity there is (simultaneous
    /// rows on a mutual pair did, reversing it). Positions untouched.
    public mutating func applyContactNormalDamping(balloons: [SoftBalloon], dt: Double) {
        defer { normalDampingRows.removeAll(keepingCapacity: true) }
        guard contactNormalDamping > 0, dt > 0, !normalDampingRows.isEmpty else { return }
        let c = Swift.min(contactNormalDamping, 1.0)
        let positions = balloons.map { $0.solverPositions }, masses = balloons.map { $0.solverMasses }
        var history = balloons.map { $0.solverPreviousPositions }
        var shifted = balloons.map { [Bool](repeating: false, count: $0.vertexCount) }
        var moved = false
        for r in normalDampingRows {
            guard r.a < balloons.count, r.b < balloons.count, r.v < positions[r.a].count,
                  r.e0 < positions[r.b].count, r.e1 < positions[r.b].count,
                  history[r.a].count == positions[r.a].count, history[r.b].count == positions[r.b].count else { continue }
            let dP = positions[r.a][r.v] - history[r.a][r.v]
            let dE = (positions[r.b][r.e0] - history[r.b][r.e0]) * (1.0 - r.t) + (positions[r.b][r.e1] - history[r.b][r.e1]) * r.t
            let relative = (dP - dE).dot(r.n)          // relative normal displacement = vRel * dt
            guard Swift.abs(relative) > 1e-9 * dt else { continue }
            let wP = 1.0 / masses[r.a][r.v], wA = (1.0 - r.t) / masses[r.b][r.e0], wB = r.t / masses[r.b][r.e1]
            let sum = wP + wA + wB
            guard sum > 0 else { continue }
            let kill = r.n * (relative * c)
            history[r.a][r.v] += kill * (wP / sum)
            history[r.b][r.e0] -= kill * (wA / sum)
            history[r.b][r.e1] -= kill * (wB / sum)
            shifted[r.a][r.v] = true; shifted[r.b][r.e0] = true; shifted[r.b][r.e1] = true
            moved = true
        }
        guard moved else { return }
        for (bi, b) in balloons.enumerated() {
            let before = b.solverPreviousPositions
            for v in 0..<b.vertexCount where shifted[bi][v] {
                let d = history[bi][v] - before[v]
                if d.x != 0 || d.y != 0 { b.shiftPrevious(vertex: v, by: d) }
                guard b.provenanceFailureReason == nil else { return }
            }
        }
    }
    /// A refused or aborted substep leaves no rows for a later one.
    public mutating func discardContactNormalDamping() { normalDampingRows.removeAll(keepingCapacity: true) }
    // BEGIN transactional memory (Workflow 5 rollback, see eval-txn/README.md section 1.2)
    /// Cross-frame memory for `PhysicsWorld.rollbackRefusedFrame`. A struct copy shares every buffer
    /// (copy-on-write). The grid scratch is dropped so the copy never pins it; `accum`, `accumShift` and
    /// `pairPenetrationNow` are zeroed per pass, only their length matters (the grow test at the pass start).
    struct TransactionalMemory {fileprivate var solver:ContactSolver;fileprivate let accumCount:Int}
    func transactionalMemory() -> TransactionalMemory {
        var copy=self
        copy.cellCounts=[];copy.cellStart=[];copy.cellEdges=[];copy.hits=[]
        copy.accum=[];copy.accumShift=[];copy.pairPenetrationNow=[]
        return TransactionalMemory(solver:copy,accumCount:accum.count)
    }
    mutating func restoreTransactionalMemory(_ memory: TransactionalMemory) {
        let grid=(cellCounts,cellStart,cellEdges,hits)
        let scratch=accum.count==memory.accumCount ? (accum,accumShift,pairPenetrationNow) :
            ([Vector2](repeating:.zero,count:memory.accumCount),[Vector2](repeating:.zero,count:memory.accumCount),
             [Double](repeating:0,count:memory.accumCount))
        self=memory.solver
        (cellCounts,cellStart,cellEdges,hits)=grid
        (accum,accumShift,pairPenetrationNow)=scratch
    }
    // END transactional memory
}
