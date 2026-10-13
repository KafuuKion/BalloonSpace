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
    /// 自碰撞的**连续碰撞检测**（2026-09-18，候选甲）：见`project`里 1.5 步的长注释。
    /// 关掉即回到 2026-09-18 之前的行为，只为 A/B 保留。
    public static var selfCCDEnabled = true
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
        guard balloons.allSatisfy({ $0.provenanceFailureReason == nil }) else { return }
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
                let dv = a.positions[c.vertex] - a.previousPositions[c.vertex]
                let de = (b.positions[e0] - b.previousPositions[e0]) * (1.0 - bestT)
                    + (b.positions[e1] - b.previousPositions[e1]) * bestT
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
                for e in c.edges where a.guardsSelfCrossing(vertex: c.vertex, edge: e,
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
                    let wPc = 1.0 / a.masses[c.vertex]
                    let wAc = (1.0 - tc) * (1.0 - tc) / a.masses[g0]
                    let wBc = tc * tc / a.masses[g1]
                    let wsumc = wPc + wAc + wBc
                    if wsumc > 0 {
                        let lam = sep / wsumc
                        let base = accumOffsets[c.vertexBalloon]
                        accum[base + c.vertex] += hit.normal * (lam * wPc)
                        accum[base + g0] += hit.normal * (-lam * (1.0 - tc) / a.masses[g0])
                        accum[base + g1] += hit.normal * (-lam * tc / a.masses[g1])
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
                for e in c.edges where a.guardsSelfCrossing(vertex: c.vertex, edge: e,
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
                                                               edges: c.edges, radius: rGuard) {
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
            var pen = dist - rSpacing
            if isSelf, pen < 0, let hook = ContactSolver.diagnosticSelfBarrierHook {
                SoftBalloon.withProvenanceObservation {
                    hook(a.ringDistance(c.vertex, e0), rSpacing, dist, goalGap, c.vertex, e0, e1)
                }
                guard balloons.allSatisfy({ $0.provenanceFailureReason == nil }) else { return }
            }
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
        // 候选甲的第三条：把「环距够远的自碰撞候选对」交给`SoftBalloon.endSubstep`末端的兜底夹持。
        // 为什么不在这里夹：自碰撞求解跑在子步的**接触**位（第4步），而腔面积、逐边、形状匹配
        // 跑在它**之后**（第5步）——实测接触后已经解干净（0对、间距1.14 mm）的子步，
        // 被`projectGasArea`重新压出2对（隔离快照逐阶段读数）。夹持必须放在子步真正的末尾，
        // 而那里（`endSubstep`）看不到候选表，所以候选对由这里递过去。
        if ContactSolver.selfCCDEnabled {
            let minRing = ContactSolver.selfCCDMinRing
            for c in candidates where c.vertexBalloon == c.edgeBalloon {
                let a = balloons[c.vertexBalloon]
                for e in c.edges where a.guardsSelfCrossing(vertex: c.vertex, edge: e, minimumRing: minRing) {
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
                b.displace(vertex: v, by: d * scale); guard b.provenanceFailureReason == nil else { return }
                let s = accumShift[base + v]
                if s.lengthSquared > 0 { b.shiftPrevious(vertex: v, by: s * scale); guard b.provenanceFailureReason == nil else { return } }
            }
        }
        // 滚动球间穿透记录（决策172）：没接触到的顶点自然归零，接触解除后不留陈值
        if lastPairPenetration.count >= total {
            for i in 0..<total { lastPairPenetration[i] = pairPenetrationNow[i] }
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
        let cb = b.positions[e1] - b.positions[e0]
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
        let c0 = b.positions[e0], c1 = b.positions[e1]
        let abPrev = a1 - a0, abNow = c1 - c0
        let lPrev = abPrev.length, lNow = abNow.length
        if lPrev < 1e-12 || lNow < 1e-12 { return nil }
        let nPrev = Vector2(x: abPrev.y / lPrev, y: -abPrev.x / lPrev)
        let nNow = Vector2(x: abNow.y / lNow, y: -abNow.x / lNow)
        // 边在一个子步里转过90度以上就没法把两端的「同一侧」对上号，交给事后解缠
        if nPrev.dot(nNow) <= 0 { return nil }
        let p0 = b.selfCCDStartPositions[v], p1 = b.positions[v]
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
        let pa = b.positions[e0], pb = b.positions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let pv = b.positions[v]
        let sv = (pv - pa).dot(nrm)
        for w in [b.nextVertex[v], b.prevVertex[v]] {
            if w == e0 || w == e1 { continue }
            if !b.guardsSelfCrossing(vertex: v, neighbor: w, edge: e0,
                                     minimumRing: ContactSolver.selfCCDMinRing) { continue }
            let pw = b.positions[w]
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
        let pa = b.positions[e0], pb = b.positions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let pv = b.positions[v]
        let sv = (pv - pa).dot(nrm)
        for w in [b.nextVertex[v], b.prevVertex[v]] {
            if w == e0 || w == e1 { continue }
            if !b.guardsSelfCrossing(vertex: v, neighbor: w, edge: e0,
                                     minimumRing: minimumRing) { continue }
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
