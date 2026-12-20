import Foundation

/// 单只气球的窗口接触观测（每帧汇总）。
public struct WindowContactObservation: Equatable, Codable, Sendable {
    public var normal: Vector2
    /// 窗口编号；边界墙与气球接触为nil。
    public var windowID: Int?
    /// 这处接触来自另一只气球（决策133）。原来只记窗口与墙，于是「气球之间的最大挤压量」
    /// 那条设置实际管的是墙、而不是气球，设成100也拦不住真正的触发源（需求方2026-09-16）。
    public var isBalloon: Bool

    public init(normal: Vector2, windowID: Int?, isBalloon: Bool = false) {
        self.normal = normal
        self.windowID = windowID
        self.isBalloon = isBalloon
    }
}

/// 退避状态机（算法设计5.7，沿用Spike A四态机与0.16 s门限，Q12）。
/// 触发：存在方向相反的两个接触（至少一个来自窗口）且挤压量q = 1 - w_n/w_n,free ≥ q_th持续0.16 s。
/// 退避后**致压窗口盖住的比例降到门限以下**才返回（原来是「致压窗口全部离开AABB外扩18 mm的安全区」，
/// 那条对比气球大的窗口永远不成立，见`observeRetreated`）。
public struct RetreatStateMachine: Equatable, Codable, Sendable {
    public static let retreatDelay: Double = 0.16
    public static let safetyMargin: Double = 0.018

    /// 「挤压」这一条退避的返回门限：致压窗口盖住安全区的比例降到这个值以下才回普通层。
    ///
    /// **与「压扁」那条（`PhysicsWorld.crushReleaseMaxOverlap`）分成两个常量，因为两条退避问的不是同一件事。**
    /// 决策187 把挤压的返回判据改成重叠比时直接沿用了压扁的0.25，当时没有标定过。
    /// 压扁的成因是「窗口整片压在身上，把面积挤掉」，它要求窗口几乎全部让开；
    /// 挤压的成因是「窗口边缘把球顶在另一侧障碍上」，只要那条边缘退到球身之外就已经不挤它了，
    /// 此时窗口仍可能盖着包围盒的一大截——用压扁那档口径会把这种「其实已经松开」的局面判成还压着。
    ///
    /// **0.30 是扫描定出来的**（原始数据 `data/investigations/squeeze-release-threshold/README.md`）：
    /// round／treble／notes 走满「缩回比例 X（窗口只盖住包围盒 X，9档）× 门限0.15到0.50（7档）」，
    /// 另外4个形状在0.25／0.30／0.35 三档上复核，共253格。
    /// 地面真相取「放回普通层之后120帧的挤压量峰值」（这条退避的触发量就是它，门限0.50，
    /// 取一半0.25 当回滞，与 `observeCoverageRelease` 的「阈值减回滞」同口径）。
    /// 实测：X=0.20 时挤压峰0.15到0.23（松开了），X=0.25 时0.24到0.26（临界），X=0.30 时0.22到0.29（还压着）。
    /// 逐档计分（7形状那43格）：0.25 有7格「该返回却没返回」、0.35 有7格「不该返回却返回」，
    /// **只有0.30 两侧各只剩1格临界**，且全表返回后换层0次、300帧内再退避0次。
    /// 注意分母是包围盒**外扩18 mm 安全区**的面积，所以与「盖住包围盒 X」差一截常数项
    /// （实测最小二乘：重叠比 = 0.047 + 0.906·X，残差最大0.010），0.30 对应「盖住包围盒约27%」。
    ///
    /// **偏严的一侧是安全的一侧**：放回去时窗口还压着，就是决策169 那条「回到窗口内部被一帧撕平」的入口。
    /// 本次扫描在0.35、0.40 上没量到再退避，但那只是这一种几何，不足以支持再放宽。
    public static var squeezeReleaseMaxOverlap: Double = 0.30

    // MARK: - 「频繁跳动、观感接近闪动」的三档候选（需求方1.1.0 实机第4、5条，2026-09-18 夜）

    /// **候选一：退避后的最短停留时间（滞回）**，s。0 即 1.1.0 的口径（没有滞回）。
    ///
    /// 1.1.0 的四条返回判据全是**无记忆的几何比较**：这一帧重叠比降到门限以下就回普通层，
    /// 而回去的那一帧窗口仍然在原地——只要重叠比正好在门限两侧抖，就是
    /// 「回去 → 被挤 → 退避 → 回去」的定频振荡。决策164 的注释里其实已经写过一次
    /// （「实测600帧里来回301次，换层本身就是一种闪烁」），当时的解法是给压扁那条换判据，
    /// 没有给**任何一条**加时间滞回。
    ///
    /// 这条闸只管「刚退避完不许马上回去」，不改任何一条判据的几何口径：几何说可以回了，
    /// 也要等满这段时间。只作用于世界判出来的三条（挤压、压扁、遮盖）；
    /// 「拥挤」有自己的`crowdDuration`，「后层出生／存档恢复」与「仅移动一次」不是退避
    /// （前者要尽快回来，`RetreatRestoreTests`钉着 1 到 12 帧；后者的语义就是「没理由待着就回来」，
    /// 决策213 已与菜单置灰同源），都不受这条闸管。
    ///
    /// **0.35 是默认值，取自`PhysicsWorld.retreatSpeedLimitSeconds`**，不另立一个时间常数：
    /// 那一段本来就是「刚换完层、别乱动」的窗口，把「别急着换回去」并进同一段语义一致。
    /// **实测它在本轮 21 格里逐位不改任何一个数**（三场景 × 七形状，改前改后表完全相同），
    /// 因为这些几何里最短的一次停留是 0.63 s，本来就在 0.35 以上；
    /// 它的作用是**上界**：无论几何怎么摆，换层频率被钉死在 2.86 次每秒以下，
    /// 而 1.1.0 对此没有任何上界（决策164 注释里记过的那次是 600 帧 301 次，即 30 次每秒）。
    public static var minRetreatDwellSeconds: Double = 0.35

    /// **候选二：返回判据改量「静止形状放回去之后被盖住多少」**。false 即 1.1.0 的口径。
    ///
    /// 1.1.0 量的是**当前包围盒**。退避层不与窗口碰撞，球在那儿是舒展的，所以这个包围盒
    /// 在「退避中」这一侧接近静止形状；但`driftOutOfCover`会把球往窗口外推，推到一半时
    /// 包围盒已经探出窗口、重叠比掉到门限以下，而**球身仍有一大截在窗口里**。
    /// 打开这条之后，判据用的框改成「以当前包围盒中心为心、边长取`goalWidth`（未受力的自由宽度）」，
    /// 也就是「把这只球按静止形状放回这个位置，窗口会盖住它多少」。
    /// 取`max(goalWidth, 当前包围盒)`，保证这个框永远不比 1.1.0 那个小——偏严的一侧是安全的一侧
    /// （决策194 末段）。
    public static var restShapeReleaseEnabled = false

    /// **候选三：再加一道「自由缝宽 ≥ 球宽 × 系数」**。0 即关闭。
    ///
    /// 冲着需求方第5条（钻缝）来的：重叠比的分子是**面积**，两扇窗口之间一条比球窄的竖缝，
    /// 只要窗口在竖直方向只压住球的一截，面积重叠比就可以低到门限以下，
    /// 而那条缝根本塞不进这只球。这条闸问的是长度不是面积：球所在的那条横带上，
    /// 最宽的一条连续空处够不够它站。
    public static var freeSpanReleaseFactor: Double = 0

    /// 判「这扇窗口挡不挡得住这条横带」的竖向重叠下限（占安全区高度的比例）。
    ///
    /// **取 0.50 是为了与决策194 标定过的那一族几何严格分开**：那一族是「全屏宽的窗口从上方
    /// 压进包围盒 X%」，X 一路扫到 0.70，门限定在重叠比 0.30（约合盖住包围盒 27%）。
    /// 若这道闸把「竖向只压进 27% 的全宽窗口」也算成挡路，那一族的返回全部会被否掉，
    /// 等于偷偷把 0.30 改成 0——正是 1.0.0 那条「退避后不回来」的入口。
    /// 定在 0.50 之后，这道闸只在「窗口切进球身一半以上的高度」时才发声，
    /// 那已经不是「从上面压一截」而是「球嵌在两扇窗中间」，与决策194 那一族不相交。
    public static var freeSpanMinVerticalOverlap: Double = 0.50

    public private(set) var compressionDuration: Double = 0
    public private(set) var compressionBlockerIDs: Set<Int> = []
    /// 退避中时记录致压窗口。
    public private(set) var blockerIDs: Set<Int> = []
    struct TopWindowRelease: Equatable, Codable, Sendable {
        /// Last height of the receding support, until the contour separates.
        var floor: Double?
    }
    var topWindowRelease: TopWindowRelease?
    /// Nil only for older saved retreats where the entry reason was not recorded.
    var enteredClosedWindowCorridor: Bool?
    /// True when the refused-frame recovery forced this retreat (`PhysicsWorld.recoverRefusedFrame`); nil otherwise,
    /// and in saves from before 2026-12-06 (an absent key). Read by `PhysicsWorld.recoveryRetreatEasesOut` and `recoveryRetreatEasesOutAfterPasses`.
    var enteredByRefusalRecovery: Bool?
    public private(set) var isRetreated: Bool = false
    /// 最近一次计算的挤压量（诊断）。
    public private(set) var lastSqueeze: Double = 0
    /// 因「可用面积装不下」而退避（需求方2026-09-16）：这种退避与具体某个窗口无关，
    /// 因此返回条件不是「致压窗口离开安全区」而是「拥挤解除」。
    public private(set) var isCrowded: Bool = false
    /// 因「被窗口盖住大半」而退避：返回条件是遮盖比例降下来。
    /// 不能沿用「致压窗口离开安全区」那一套：退避之后气球不再与窗口碰撞、也就不会被推出去，
    /// 窗口不动的话它会永远留在窗口里，于是永远回不来（需求方2026-09-16反馈的「窗口挤压失效」）。
    public private(set) var isCovered: Bool = false
    /// 因「被压扁」而退避（决策164）：成因是面积亏空，返回也要看面积亏空。
    public private(set) var isCrushed: Bool = false
    /// 「没有致压窗口可记的后层状态」：出生时留白装不下（交接段第十一节、决策196），
    /// 以及**从存档恢复的非显式后层**（需求方2026-09-18 的优先缺陷，见`PhysicsWorld.spawn`）。
    /// 它不是「退避」——这只球从来没进过普通层（出生），或者进没进过已经无从知道（恢复），
    /// 也就没有任何致压窗口可记，`blockerIDs`是空的。
    /// 但返回路径必须与退避同一套：留在后层等窗口让开，让开了就回普通层。
    /// 因此借用同一个状态机，只是多一条原因；返回判据与决策187 的「挤压」「压扁」同口径
    /// （包围盒与所有普通层窗口的重叠比降到`maxOverlap`以下），见`observeSpawnBehindRelease`。
    public private(set) var isSpawnedBehind: Bool = false
    /// 用户从菜单「仅单次移动」把它挪到了别的层（需求方2026-09-18菜单变更第2项，
    /// `WorldCommand.setLayer(sticky: false)`）。
    ///
    /// 它同样不是「世界判出来的退避」——没有致压窗口可记，`blockerIDs`是空的。
    /// 借用这个状态机的唯一理由是**返回路径**：需求原文「挪一次、之后退避与返回逻辑照常」，
    /// 而四条返回判据都要求`isRetreated`，不登记的话这只球会永久停在那一层（与显式锁定无从区分）。
    /// 返回判据与「压扁」「出生在后层」同口径（所有普通层窗口对包围盒的重叠比降到门限以下），
    /// 见`observeManualMoveRelease`。
    public private(set) var isManualOnce: Bool = false
    /// 退避后的限速剩余时间，s。
    public private(set) var speedLimitRemaining: Double = 0
    /// 拥挤/遮盖条件已经连续成立的时长，s（决策133）。
    public private(set) var crowdDuration: Double = 0
    /// 本次退避已经持续的时长，s（诊断用；返回判据一律看几何，不看时间，理由见`observeRetreated`）。
    public private(set) var retreatedDuration: Double = 0

    /// 本次退避的计时。
    public mutating func tickRetreated(_ dt: Double) {
        if isRetreated { retreatedDuration += dt }
    }

    /// 拥挤/遮盖条件成立时累计计时，达到`delay`返回true。
    public mutating func tickCrowd(_ dt: Double, delay: Double) -> Bool {
        crowdDuration += dt
        return crowdDuration >= delay
    }

    /// 条件不再成立时快速回落。
    public mutating func decayCrowd(_ dt: Double) {
        crowdDuration = Swift.max(0, crowdDuration - dt * 3)
    }

    public init() {}

    /// 普通层每帧观测。返回true表示应当退避（调用方抽签决定前后层）。
    /// `contactVertices`：本帧逐顶点的接触记录（`BalloonInstance.contactNormals`），只用来确定在哪里量宽度，
    /// 见`localWidths`。
    public mutating func observe(contacts: [WindowContactObservation], balloon: SoftBalloon, dt: Double,
                                 squeezeThreshold: Double, balloonSqueezeThreshold: Double? = nil,
                                 contactVertices: [Int: ContactNormalSnapshot] = [:],
                                 allowPeerOnlySqueeze: Bool = false) -> Bool {
        if isRetreated { return false }
        let balloonThreshold = balloonSqueezeThreshold ?? squeezeThreshold
        if (squeezeThreshold.isInfinite && balloonThreshold.isInfinite) || contacts.isEmpty {
            decay(dt)
            return false
        }
        // 对侧是窗口还是气球，阈值分开（决策125）：拖动时球撞球本来就该先变形，
        // 用窗口那一档的阈值会让它过早退避（需求方2026-09-16）。
        // 主接触可以是窗口，也可以是另一只气球（决策133）：原来只认窗口，
        // 纯粹被别的气球夹住时这条根本不触发，「气球之间的最大挤压量」也就无从生效。
        // 每一对方向相反的接触面各量一次局部挤压量，取最大的那一对（至少一面来自窗口或气球）。
        let faces = Self.contactFaces(contacts: contacts, balloon: balloon, contactVertices: contactVertices)
        var q = -Double.infinity
        var exceeded = false
        for (i, a) in faces.enumerated() {
            for b in faces[(i + 1)...] where a.normal.dot(b.normal) < -0.55 && (a.counts || b.counts) {
                // 两处接触里只要有一处来自气球，就按「气球之间」那档阈值走
                let threshold = (a.isBalloon || b.isBalloon) ? balloonThreshold : squeezeThreshold
                guard threshold.isFinite else { continue }
                // 截面线截不到当前或静止轮廓时，这一对量不出宽度，不参与取最大。
                guard let w = Self.localWidths(balloon: balloon, along: a.normal, faces: a.vertices, b.vertices) else { continue }
                let pair = w.free > 0 ? 1.0 - w.width / w.free : 0.0
                q = max(q, pair)
                if pair >= threshold { exceeded = true }
            }
        }
        guard q > -Double.infinity else {
            decay(dt)
            return false
        }
        lastSqueeze = q
        if exceeded {
            compressionDuration += dt
            for c in contacts { if let id = c.windowID { compressionBlockerIDs.insert(id) } }
        } else {
            decay(dt)
        }
        // Without a window, a currently exceeded opposing pair can only involve a peer.
        // The live World checks occupied peer contours before returning to the normal layer.
        if compressionDuration >= RetreatStateMachine.retreatDelay
            && (!compressionBlockerIDs.isEmpty || (allowPeerOnlySqueeze && exceeded)) {
            blockerIDs = compressionBlockerIDs
            isRetreated = true
            enteredClosedWindowCorridor = false
            enteredByRefusalRecovery = nil
            compressionDuration = 0
            compressionBlockerIDs.removeAll()
            return true
        }
        return false
    }

    private mutating func decay(_ dt: Double) {
        compressionDuration = max(0, compressionDuration - dt * 2)
        if compressionDuration == 0 { compressionBlockerIDs.removeAll() }
    }

    /// 挤压量的分子与分母（需求方2026-11-29 21:20）：两处对向接触之间、球在那个位置的局部宽度，
    /// 对比静止形状同一截面的宽度。侧向夹住时（一段被两扇窗夹窄、其余部分从窗下鼓出去），
    /// 整体投影宽度与面积都看不出被夹的那段；按截面量就能看出来。
    ///
    /// 只看球自己的形状，接触只用来确定在哪里量。截面取两个接触面横向范围中心的中点：
    /// 当前宽度是当前轮廓在该截面上的弦长；静止宽度是同一批顶点在静止形状上定出的截面的弦长，
    /// 静止形状的朝向与面积缩放与`goalWidth`相同。截面线截不到任一轮廓时返回nil。
    static func localWidths(balloon: SoftBalloon, along n: Vector2, faces a: [Int], _ b: [Int]) -> (width: Double, free: Double)? {
        let current = balloon.positions
        var d = n
        if SoftBalloon.rotationInvariantWidthEnabled {
            let r = balloon.restFrameRotation()
            d = Vector2(x: r.cos * n.x + r.sin * n.y, y: -r.sin * n.x + r.cos * n.y)
        }
        let rest = balloon.restPositions
        var lo = Double.infinity, hi = -Double.infinity
        for p in rest { lo = min(lo, p.dot(d)); hi = max(hi, p.dot(d)) }
        let scale = hi > lo ? balloon.goalWidth(along: n) / (hi - lo) : 1
        guard let width = chord(current, next: balloon.nextVertex, along: n, faces: a, b),
              let free = chord(rest, next: balloon.nextVertex, along: d, faces: a, b) else { return nil }
        return (width, free * scale)
    }

    /// 本帧的接触面。窗口与墙按逐顶点接触记录分面：同一个窗口（或墙）压在球上的顶点，按接触法线的主方向
    /// （窗口是矩形，墙是水平或竖直的）分成至多四面，面的法线取那个主方向；一个窗口可以同时从侧面和下沿压着球。
    /// 球与球的接触、以及没有逐顶点记录的接触（刚体路径等），取球在那一侧最外的顶点。
    /// `counts`：窗口或气球的接触面（只有墙对墙的一对不算挤压，与原来相同）。
    struct ContactFace {
        var normal: Vector2
        var vertices: [Int]
        var isBalloon: Bool
        var counts: Bool
    }
    static func contactFaces(contacts: [WindowContactObservation], balloon: SoftBalloon,
                             contactVertices: [Int: ContactNormalSnapshot]) -> [ContactFace] {
        func side(_ x: Double, _ y: Double) -> Vector2 {
            abs(x) >= abs(y) ? Vector2(x: x < 0 ? -1 : 1, y: 0) : Vector2(x: 0, y: y < 0 ? -1 : 1)
        }
        var faces: [ContactFace] = []
        var index: [String: Int] = [:]
        for v in contactVertices.values.sorted(by: { $0.vertex < $1.vertex }) {
            let n = side(Double(v.normal.x), Double(v.normal.y))
            let key = "\(v.windowID.map(String.init) ?? "wall") \(n.x) \(n.y)"
            if let k = index[key] { faces[k].vertices.append(v.vertex); continue }
            index[key] = faces.count
            faces.append(ContactFace(normal: n, vertices: [v.vertex], isBalloon: false, counts: v.windowID != nil))
        }
        let current = balloon.positions
        for c in contacts {
            let recorded = !c.isBalloon && contactVertices.values.contains { v in
                if let id = c.windowID { return v.windowID == id }
                return v.windowID == nil
            }
            guard !recorded else { continue }
            var outermost = 0, reach = -Double.infinity
            for i in current.indices where -current[i].dot(c.normal) > reach {
                reach = -current[i].dot(c.normal)
                outermost = i
            }
            faces.append(ContactFace(normal: c.normal, vertices: [outermost], isBalloon: c.isBalloon,
                                     counts: c.windowID != nil || c.isBalloon))
        }
        return faces
    }

    /// 轮廓（含洞环）被一条沿`n`的直线截出的宽度。直线放在两个接触面横向范围中心的中点。
    /// 直线截不到轮廓时返回 nil。
    private static func chord(_ points: [Vector2], next: [Int], along n: Vector2, faces a: [Int], _ b: [Int]) -> Double? {
        let across = Vector2(x: -n.y, y: n.x)
        let ta = a.map { points[$0].dot(across) }, tb = b.map { points[$0].dot(across) }
        let centerA = (ta.min()! + ta.max()!) / 2
        let centerB = (tb.min()! + tb.max()!) / 2
        let at = (centerA + centerB) / 2
        var lo = Double.infinity, hi = -Double.infinity
        for i in points.indices {
            let p = points[i], q = points[next[i]]
            let up = p.dot(across) - at, uq = q.dot(across) - at
            guard (up <= 0) != (uq <= 0) else { continue }
            let t = (p + (q - p) * (up / (up - uq))).dot(n)
            lo = min(lo, t); hi = max(hi, t)
        }
        return hi > lo ? hi - lo : nil
    }

    /// 退避中每帧观测（「挤压」这一条）。返回true表示应当返回普通层。
    ///
    /// **判据是「致压窗口盖住的比例降下来了」，不是「致压窗口不再与包围盒相交」**（需求方2026-09-17）。
    /// 原来那条不相交判据对**比气球大的窗口永远不成立**：气球退到那条窄留白里，包围盒仍然伸进窗口，
    /// 于是致压窗口哪怕挪了位置、只要还在附近就算「还挡着」，而最大化的窗口从不离开气球的邻域。
    /// 本机复现：窗口往下压到81%屏高时第159帧按挤压退避，此后840帧窗口接触数恒为0、永不返回。
    /// 改用与「压扁」同一个口径（重叠比例≤`maxOverlap`）之后，窗口一让开或者一挪走就回去。
    ///
    /// **不要在这里加定时重试**（试过，量过，有害）：「躲够久就回普通层看一眼」在铺满的横带下
    /// 等于把气球放回窗口内部，SDF把各顶点推向各自最近的那条边、把球撕平，
    /// 实测6帧内面积亏空从0.000冲到0.997，0.25秒后再次退避、随即以6.65 m/s弹开
    /// （单帧质心位移164 mm，之后约30帧里飞掉1.5 m）——正是需求方报的「瞬间拉扯到整屏高度再瞬移」。
    /// 重叠比一直不降说明那里真的没有它的位置，安静地待着是对的；窗口一动判据就成立，并不锁死
    /// （实测：横带由95%缩回55%时，6只全部在缩窗那一帧回到普通层）。
    ///
    /// `maxOverlap` 默认取 `squeezeReleaseMaxOverlap`——这一条自己的门限，不再与「压扁」共用，理由见那个常量。
    public mutating func observeRetreated(windows: [WindowObstacle], boundingBox: BoardRect,
                                          restBox: BoardRect? = nil,
                                          maxOverlap: Double = RetreatStateMachine.squeezeReleaseMaxOverlap) -> Bool {
        if !isRetreated || isCrowded || isCovered || isCrushed || isSpawnedBehind || isManualOnce { return false }
        if !dwellSatisfied { return false }
        if Self.releaseBlocked(windows: windows, boundingBox: boundingBox, restBox: restBox,
                               maxOverlap: maxOverlap,
                               include: { self.blockerIDs.contains($0.id) }) { return false }
        finishRetreat()
        return true
    }

    /// 最短停留时间这道闸（候选一）。`retreatedDuration`由`tickRetreated`在返回判定之前累加。
    private var dwellSatisfied: Bool {
        retreatedDuration >= RetreatStateMachine.minRetreatDwellSeconds
    }

    /// 三条几何返回判据的公共闸：还压着＝true＝不返回。
    ///
    /// 第一道永远是 1.1.0 的重叠比（只是框可能换成静止形状那个，候选二）；
    /// 第二道是自由缝宽（候选三，系数为0 时整道不存在）。两道都关时逐位等于 1.1.0。
    private static func releaseBlocked(windows: [WindowObstacle], boundingBox: BoardRect, restBox: BoardRect?,
                                       maxOverlap: Double,
                                       include: (WindowObstacle) -> Bool) -> Bool {
        let box = restShapeReleaseEnabled ? (restBox ?? boundingBox) : boundingBox
        if overlapRatio(windows: windows, boundingBox: box, include: include) > maxOverlap { return true }
        let factor = freeSpanReleaseFactor
        if factor > 0 {
            let reference = restBox ?? boundingBox
            // Measure enough horizontal space for the free width. A compressed current
            // box alone would reject release even after every window has disappeared.
            // Keep the current vertical band and the original overlap-ratio criterion.
            let spanWidth = Swift.max(box.width, reference.width * factor)
            let zone = BoardRect(x: box.center.x - spanWidth / 2, y: box.minY,
                                 width: spanWidth, height: box.height).expanded(by: safetyMargin)
            if freeSpanWidth(windows: windows, zone: zone, include: include) < reference.width * factor {
                return true
            }
        }
        return false
    }

    /// 安全区所在的那条横带上，不被`include`选中的窗口挡住的**最宽一条连续空处**，米。
    ///
    /// 只算竖向真正压住这条横带的窗口（`freeSpanMinVerticalOverlap`），擦到一个角的不算。
    /// 没有窗口挡住时返回整条横带的宽度。静态纯函数，与`overlapRatio`同一层。
    public static func freeSpanWidth(windows: [WindowObstacle], zone: BoardRect,
                                     include: (WindowObstacle) -> Bool) -> Double {
        var blocked: [(Double, Double)] = []
        for w in windows where include(w) {
            let y0 = Swift.max(w.frame.minY, zone.minY), y1 = Swift.min(w.frame.maxY, zone.maxY)
            guard y1 - y0 >= zone.height * freeSpanMinVerticalOverlap else { continue }
            let x0 = Swift.max(w.frame.minX, zone.minX), x1 = Swift.min(w.frame.maxX, zone.maxX)
            if x1 > x0 { blocked.append((x0, x1)) }
        }
        if blocked.isEmpty { return zone.width }
        blocked.sort { $0.0 < $1.0 }
        var best = 0.0
        var cursor = zone.minX
        for (a, b) in blocked {
            if a > cursor { best = Swift.max(best, a - cursor) }
            cursor = Swift.max(cursor, b)
        }
        return Swift.max(best, zone.maxX - cursor)
    }

    /// 「仅移动一次」这一下**能不能留住**：普通层窗口盖住包围盒安全区的比例还在门限之上。
    ///
    /// 纯函数，`observeManualMoveRelease`调的就是它（返回true＝还压着＝不归还），
    /// 菜单那边也调它来决定父项是否置灰（需求方2026-09-18：身上没有窗口时「仅移动一次」
    /// 同一帧就被归还、看起来像没反应，那种情况直接置灰）。
    ///
    /// **必须是同一份代码而不是「同样的算法」**：两处一旦各写一遍，就会出现
    /// 「能点但当帧归还」或者「置灰但其实能留住」——判据与置灰条件必须逐位同源。
    /// 静态、无状态：菜单只有快照（包围盒与窗口表），没有、也不该有状态机实例。
    public static func canHoldManualMove(windows: [WindowObstacle], boundingBox: BoardRect,
                                         maxOverlap: Double) -> Bool {
        // Moving layers cannot get the balloon past a Dock obstacle that blocks every layer.
        overlapRatio(windows: windows, boundingBox: boundingBox,
                     include: { $0.layer == .normal && !$0.blocksAllBalloonLayers }) > maxOverlap
    }

    /// 包围盒外扩安全区被这些窗口盖住的面积比。三条返回判据（挤压、压扁、出生在后层）
    /// 用的是同一套算式，只有「算哪些窗口」不同，抽出来免得三份各自漂移。
    ///
    /// 写成静态的（本身就不读实例状态，`include`要用`blockerIDs`的那一处由调用方闭包捕获），
    /// 这样`canHoldManualMove`那条纯函数能与四条返回判据共用同一份算式。
    ///
    /// 盖住的面积取**并集**（`PhysicsWorld.rectUnionArea`，与`windowLayerCrowding`同一份算式）：
    /// 叠放的普通窗口按一个合并障碍算（需求方2026-10-25「重叠普通窗口合并为一个大障碍」）。
    /// 按逐窗求和时，两扇叠着的窗只盖住安全区17%，却记成30%，压过0.25的返回门限，
    /// 球就一直留在后层（P1 离屏回放 `interaction-audit-20261129/p1/w1-stacked-release`）。
    /// 只有一扇窗与安全区相交时与原求和逐位相同。
    private static func overlapRatio(windows: [WindowObstacle], boundingBox: BoardRect,
                                     include: (WindowObstacle) -> Bool) -> Double {
        let zone = boundingBox.expanded(by: RetreatStateMachine.safetyMargin)
        let area = Swift.max(zone.width * zone.height, 1e-12)
        let frames = windows.filter(include).map(\.frame)
        return PhysicsWorld.rectUnionArea(frames, clippedTo: zone) / area
    }

    /// `overlapRatio`的模块内入口：「新窗口深压即退避」用同一算式量进入（与挤压归还同口径）。
    static func windowOverlapRatio(windows: [WindowObstacle], boundingBox: BoardRect,
                                   include: (WindowObstacle) -> Bool) -> Double {
        overlapRatio(windows: windows, boundingBox: boundingBox, include: include)
    }

    /// 因拥挤而立刻退避（不等0.16 s门限）。`blockers`为当前压着它的窗口，可为空。
    public mutating func forceRetreat(blockers: Set<Int>, crowded: Bool, covered: Bool = false,
                                      crushed: Bool = false, spawnedBehind: Bool = false,
                                      manualOnce: Bool = false,
                                      speedLimitSeconds: Double) {
        isRetreated = true
        isCrowded = crowded
        isCovered = covered
        isCrushed = crushed
        isSpawnedBehind = spawnedBehind
        isManualOnce = manualOnce
        blockerIDs = blockers
        topWindowRelease = nil
        enteredClosedWindowCorridor = false
        enteredByRefusalRecovery = nil
        compressionDuration = 0
        compressionBlockerIDs.removeAll()
        crowdDuration = 0
        retreatedDuration = 0
        speedLimitRemaining = speedLimitSeconds
    }

    /// 解除退避的公共收尾。四条返回判据各自的条件不同，清的东西是同一套。
    private mutating func finishRetreat() {
        isRetreated = false
        enteredClosedWindowCorridor = nil
        enteredByRefusalRecovery = nil
        isCrowded = false
        isCovered = false
        isCrushed = false
        isSpawnedBehind = false
        isManualOnce = false
        blockerIDs.removeAll()
        topWindowRelease = nil
        retreatedDuration = 0
    }

    /// 重新开始限速倒计时（决策169）：回到普通层那一刻也要限速，理由见`PhysicsWorld.returnToNormal`。
    public mutating func beginSpeedLimit(seconds: Double) {
        speedLimitRemaining = Swift.max(speedLimitRemaining, seconds)
    }

    /// Workflow 5 flicker rule: a dwell-gated release (crushed, covered, squeeze) waits `seconds` more from now.
    public mutating func extendDwell(seconds: Double) {
        guard isRetreated else { return }
        retreatedDuration = Swift.min(retreatedDuration, RetreatStateMachine.minRetreatDwellSeconds - seconds)
    }

    /// 退避后的限速倒计时。
    public mutating func tickSpeedLimit(_ dt: Double) {
        if speedLimitRemaining > 0 { speedLimitRemaining = Swift.max(0, speedLimitRemaining - dt) }
    }

    /// 拥挤退避的返回判定：拥挤解除才回去（需求方2026-09-16「在窗口面积回到合理状态前，不回到原层」）。
    public mutating func observeCrowdRelease(stillCrowded: Bool) -> Bool {
        guard isRetreated, isCrowded else { return false }
        if stillCrowded { return false }
        finishRetreat()
        return true
    }

    /// 「被压扁」退避的返回判定（决策164）：**身上没有窗口压着了**才回普通层。
    ///
    /// **必须自成一条，而且判据不能是面积**。这条退避的成因恰恰是「遮盖比与被压宽度都够不着门限」，
    /// 若沿用`observeCoverageRelease`，遮盖比本来就低于门限，气球退避后下一帧就被放回去。
    /// 改用「面积恢复了才回去」同样不行：退避层不与窗口碰撞，一退避面积立刻就恢复，
    /// 于是回到普通层、又被压扁、又等满驻留期、又退避——实测600帧里来回301次，
    /// 而每次换层都会把气球画到另一个覆盖窗口上，**换层本身就是一种闪烁**。
    /// 唯一稳定的判据是看外因：压着它的那些窗口还在不在它身上。
    /// `maxOverlap`是回去时允许的**最大重叠比例**（相对包围盒面积）。
    ///
    /// **判据是「重叠够小」而不是「重叠为零」，也不是「躲够久了就无条件回去」**（决策169）。三条都试过：
    /// 「重叠为零」在静止窗口下永远不成立，球一退避就永远消失（需求方实测「开启后方退避后
    /// 窗口完全和气球没有任何互动了」）；「躲够久就无条件回去」则会**回到窗口内部**，
    /// 而普通层是与窗口碰撞的，接触求解在**一帧**里把整个穿透推平——实测单帧质心位移382 mm，
    /// 屏幕上就是需求方报的「瞬间拉扯到整个屏幕高度然后瞬移到另一边」。
    /// **注意这一下限速拦不住**：它是位置修正不是速度，与决策147 那次是同一类错误。
    /// 取一个小而非零的门限，日常那种会移动的窗口一让开就回去。
    ///
    /// **决策169 的注释里还承诺过一条「等不到就定时回去重试」，那个机制从来没有实现过，而且不该实现。**
    /// 实测（本轮，band 0.92的横带）：把它做出来之后，重试那一刻气球被放回窗口内部，
    /// SDF把各顶点推向各自最近的那条边、把球撕平，6帧内面积亏空由0.000冲到0.997，
    /// 0.25秒后再次退避、随即以6.65 m/s弹开——单帧质心位移164 mm、约30帧里飞掉1.5 m，
    /// 正是需求方报的「瞬间拉扯到整屏高度再瞬移」。`returnToNormalRampSeconds`只能压住位置修正那一下，
    /// 压不住「深埋在大矩形里被逐顶点撕开」。重叠比一直不降说明那里真的没有它的位置。
    public mutating func observeCrushRelease(windows: [WindowObstacle], boundingBox: BoardRect,
                                             restBox: BoardRect? = nil,
                                             maxOverlap: Double = 0) -> Bool {
        guard isRetreated, isCrushed, !isCrowded else { return false }
        if !dwellSatisfied { return false }
        if Self.crushReleaseBlocked(windows: windows, boundingBox: boundingBox, restBox: restBox,
                                    maxOverlap: maxOverlap) { return false }
        finishRetreat()
        return true
    }

    /// The windows still hold a crush retreat (`observeCrushRelease`): true = it would not return. The same
    /// expression gates the crush entry under `PhysicsWorld.crushRetreatNeedsWindowHold`.
    static func crushReleaseBlocked(windows: [WindowObstacle], boundingBox: BoardRect, restBox: BoardRect?,
                                    maxOverlap: Double) -> Bool {
        releaseBlocked(windows: windows, boundingBox: boundingBox, restBox: restBox,
                       maxOverlap: maxOverlap, include: { $0.layer == .normal })
    }

    /// 「出生时留白装不下」那条的返回判定（交接段第十一节）：窗口让开了就回普通层。
    ///
    /// 口径与`observeCrushRelease`**完全一致**（决策187 定的重叠比门限，看的是所有普通层窗口，
    /// 而不是`blockerIDs`——这只球从没进过普通层，压根没有致压窗口可记）。
    /// 沿用同一条而不是另立新判据的理由与决策187 第二条相同：
    /// 「不相交」对比气球大的窗口永远不成立，「躲够久就回去」会把球放回窗口内部再被一帧撕平。
    public mutating func observeSpawnBehindRelease(windows: [WindowObstacle], boundingBox: BoardRect,
                                                   maxOverlap: Double = 0) -> Bool {
        guard isRetreated, isSpawnedBehind, !isCrowded, !isCrushed, !isCovered else { return false }
        if Self.overlapRatio(windows: windows, boundingBox: boundingBox,
                             include: { $0.layer == .normal }) > maxOverlap { return false }
        finishRetreat()
        return true
    }

    /// 「仅单次移动」的返回判定（需求方2026-09-18菜单变更第2项）。
    ///
    /// 口径与`observeSpawnBehindRelease`**逐字相同**（所有普通层窗口对包围盒外扩安全区的重叠比），
    /// 理由也相同：这只球没有致压窗口可记；「不相交」对比气球大的窗口永远不成立；
    /// 「躲够久就回去」会把球放回窗口内部再被一帧撕平（决策169 实测）。
    ///
    /// **一个已知的退化情形**：身上压根没有窗口时重叠比就是0，于是「移动一次」在下一帧就被归还。
    /// 这是语义本身决定的（「之后退避与返回逻辑照常」＝没有理由待在那一层就回来），
    /// 不是判据取错；若需求方要「先待够一会儿」，那是另加一条驻留期，不是改这里的门限。
    /// **需求方2026-09-18定案**：这种情况在菜单那一侧直接把父项置灰，而不是让用户点了没反应——
    /// 菜单调的是下面这条`canHoldManualMove`，与这里同一份代码，不会出现「能点但当帧归还」。
    public mutating func observeManualMoveRelease(windows: [WindowObstacle], boundingBox: BoardRect,
                                                  maxOverlap: Double = 0) -> Bool {
        guard isRetreated, isManualOnce, !isCrowded, !isCrushed, !isCovered, !isSpawnedBehind else { return false }
        if Self.canHoldManualMove(windows: windows, boundingBox: boundingBox, maxOverlap: maxOverlap) { return false }
        finishRetreat()
        return true
    }

    /// 遮盖退避的返回判定：遮盖比例降到`阈值 - 回滞`以下才回去。
    public mutating func observeCoverageRelease(coverage: Double, threshold: Double, hysteresis: Double) -> Bool {
        guard isRetreated, isCovered, !isCrowded, !isCrushed, !isSpawnedBehind else { return false }
        if !dwellSatisfied { return false }
        if coverage >= RetreatStateMachine.coverageReleaseThreshold(threshold: threshold, hysteresis: hysteresis) {
            return false
        }
        finishRetreat()
        return true
    }

    /// 遮盖退避真正用的返回线。
    ///
    /// **不能直接写`max(threshold - hysteresis, 0)`**：遮盖比按定义非负，一旦这条线落到0，
    /// `coverage >= 0`就恒成立，这条退避**永远不返回**。而「退避遮盖阈值」是一条 5 到 100 的滑块
    /// （`AppSettings.retreatCoverage`，`SettingsTabs.swift`），回滞却是固定的 0.15——
    /// 用户把滑块调到 15% 及以下，遮盖退避就变成一条单向阀。
    /// 实测（本轮离屏，喂 coverage = 0，即窗口已经完全让开）：阈值 0.05／0.10／0.15 三档
    /// `observeCoverageRelease` 一律返回 false，0.20 起才 true。
    ///
    /// 改法是给回滞留一道地板：返回线不低于阈值的一半。阈值 ≥ 0.30 时`threshold - hysteresis`
    /// 本来就不小于`threshold / 2`，所以**默认 0.90 与任何 ≥ 0.30 的设置逐位不变**（0.90 - 0.15 = 0.75）；
    /// 只有原本会塌到 0 的那一段被抬起来。
    public static func coverageReleaseThreshold(threshold: Double, hysteresis: Double) -> Double {
        Swift.max(threshold - hysteresis, threshold * 0.5)
    }

    /// 外部强制复位（贴住解除、移除等）。
    public mutating func reset() {
        self = RetreatStateMachine()
    }

    private func rectsIntersect(_ a: BoardRect, _ b: BoardRect) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }
}
