import Foundation

// `ContactSolver`那条力路径上的颈部测量（PROJECT_STATUS 第零节第2条、第六节末尾那条「下一步是一次测量」）。
//
// 已有的`neck_main.swift`量的是**鼠标手势**那条路径（抓取+按压），结论是产品手势下主腔面积只压掉0.08%，
// 离气压通道需要的4.83%差60倍。需求方点名的另一路——**窗口推挤与气球互碰**——走的是
// `PhysicsWorld.projectWindows` → `SoftBalloon.resolveContact` 与 `ContactSolver.project`，
// 力上限与鼠标那套完全不同，而且从来没人量过颈根。这个工具专门量那一路。
//
// 只量不改：不碰内核，只跑`PhysicsWorld`，全程离屏。
//
// 用法（仓库根目录跑，资产按相对路径`Resources/meshes`找）：
//   python3 scripts/dev/amalgamate.py --harness scripts/dev/neck_contact_main.swift -o /tmp/nc.swift
//   swiftc -O /tmp/nc.swift -o /tmp/nc
//   /tmp/nc --scan                                   # 主扫描：7形状 × 3场景 × 4档压缩比
//   /tmp/nc --scan --shape round --scenario top
//   /tmp/nc --scan --retreat-on                      # 产品默认（退避开着）：看实际能压到哪一档
//   /tmp/nc --scan --speed 0.933                     # 窗口速度600点/秒（默认0.311 = 200点/秒）
//   /tmp/nc --trace --shape round --scenario top --target 0.85
//
// 三个场景：
//   top   窗口从上方长下来，把静止的气球压在地板上（需求方日常「把窗口往下拖」）
//   side  窗口从右侧长过来，把气球压在左墙上
//   pair  两只同形状气球并排，右边那只被窗口推向左边那只；**量左边那只**（它只受墙与另一只球的力，
//         不碰窗口），这就是「气球互碰」那一路
//
// 两个口径坑沿用第六节（否则读数没法与那一节对照）：
//   （一）颈长沿颈自己的中线量（唇中点到颈根中点、各站中点折线长），不按`nozzle.axis`投影；
//   （二）从`git archive`的干净快照编译，不要用工作树。

/// 屏幕口径与`band_main.swift`一致（13.6英寸、1:8等效）。`pointsPerMeter` = 642.86。
let ncPointsPerMeter = 642.86
let ncDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

func ncLoadAsset(_ shape: String) -> BalloonMeshAsset? {
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? BalloonMeshAsset.load(data)
}

/// 沿轴的站位编号（0是唇、2是颈根即气嘴区顶点表的两端、≥3已经在主腔上）。与`neck_main.swift`同序。
let ncStations = [1, 2, 3, 4, 5, 6, 7, 8]

/// 颈的几何，对整只球的平移／转动与颈自身的倾倒都免疫（照抄`neck_main.swift`的口径，见那里的注释）。
func ncNeckGeometry(positions: [Vector2], asset: BalloonMeshAsset)
    -> (nozzleLength: Double, nozzleWidth: Double, lengths: [Double], widths: [Double]) {
    let n = positions.count
    let lipA = asset.nozzle.lips[0], lipB = asset.nozzle.lips[1]
    func station(_ j: Int) -> (a: Int, b: Int) { (positiveModulo(lipA - j, n), positiveModulo(lipB + j, n)) }
    func mid(_ j: Int) -> Vector2 {
        let s = station(j)
        return (positions[s.a] + positions[s.b]) * 0.5
    }
    let lipMid = mid(0)
    let rootMid = mid(2)
    let nozzleLength = lipMid.distance(to: rootMid)
    let localAxis = (lipMid - rootMid).normalized(or: Vector2(x: 0, y: 1))
    let localSide = Vector2(x: -localAxis.y, y: localAxis.x)
    var lo = Double.infinity, hi = -Double.infinity
    for v in asset.nozzle.vertices where v >= 0 && v < n {
        let d = positions[v].dot(localSide)
        lo = min(lo, d); hi = max(hi, d)
    }
    var lengths: [Double] = [], widths: [Double] = []
    var run = 0.0
    var prev = lipMid
    for j in 1...(ncStations.max() ?? 1) {
        let m = mid(j)
        run += prev.distance(to: m)
        prev = m
        if ncStations.contains(j) {
            lengths.append(run)
            let s = station(j)
            widths.append(positions[s.a].distance(to: positions[s.b]))
        }
    }
    return (nozzleLength, hi - lo, lengths, widths)
}

/// 「颈根边」的定义：环上两端都落在第0到第4站之间的那些边（两侧各一串）。
/// 它同时覆盖气嘴区自己的边（站0到2）与紧邻的两条主腔颈边（站2到4）——
/// 第六节里冲到6.7到8.2的正是后者（「**主腔**颈部的边λ」）。
func ncNeckEdgeIDs(asset: BalloonMeshAsset, body: SoftBalloon, upTo jMax: Int = 4) -> [Int] {
    let n = body.vertexCount
    let lipA = asset.nozzle.lips[0], lipB = asset.nozzle.lips[1]
    var set = Set<Int>()
    for j in 0...jMax {
        set.insert(positiveModulo(lipA - j, n))
        set.insert(positiveModulo(lipB + j, n))
    }
    var out: [Int] = []
    for e in 0..<n where set.contains(e) && set.contains(body.nextVertex[e]) { out.append(e) }
    return out
}

/// 一帧的读数。长度米、压强Pa、力N；打印时换成mm。
struct NCSample {
    var nozzleLength = 0.0     // 气嘴长：唇中点到颈根中点
    var nozzleWidth = 0.0
    var lengths: [Double] = [] // 沿中线走到各站的折线长（索引与`ncStations`同序；C8是整条颈）
    var widths: [Double] = []
    var chamberPressure = 0.0  // 主腔平衡压差
    var chamberArea = 0.0
    var chamberRatioStd = 0.0  // 主腔面积 / 标准面积
    var nozzleImposed = 0.0    // 气嘴区（喉道）被施加的压差
    var lambdaStd = 0.0
    var lambdaTarget = 0.0     // 逐边真正被要求的λ = √(目标面积/A_defl)
    var sKeyNozzle = 0.0
    var sKeyChamber = 0.0
    var lambdaRoot = 0.0       // 颈根边λ最大值（站0到4）
    var lambdaNozzleRegion = 0.0
    var lambdaBody = 0.0       // 整只球的最大边λ
    var forceWindow = 0.0      // 等效窗口接触力
    var forceOther = 0.0       // 等效墙与球间接触力
    var windowContacts = 0.0
    var nozzleWindowContacts = 0.0  // 气嘴区6个顶点里有几个直接被窗口压着（判断「颈是不是被直接碾」）
    var angleDeg = 0.0
}

/// 「主腔」= 面积最大的非喉道区域（bunny／rabbit-cookie 这类多腔形状不能取第一个）。
func ncMainChamberIndex(_ body: SoftBalloon) -> Int? {
    var best = -1, bestA = -Double.infinity
    for (i, r) in body.regions.enumerated() where !r.isThroat {
        if r.standardArea > bestA { bestA = r.standardArea; best = i }
    }
    return best >= 0 ? best : nil
}

func ncMeasure(world: PhysicsWorld, id: BalloonID, asset: BalloonMeshAsset,
               law: LatexLaw, tensionScale: Double, neckEdges: [Int], nozzleVerts: Set<Int>) -> NCSample {
    var out = NCSample()
    guard let body = world.body(of: id), let gas = world.gasNetwork(of: id) else { return out }
    let n = body.vertexCount
    let goal = asset.keyframes.standard
    guard goal.count == n, n > 4 else { return out }
    // 最佳拟合旋转只用来报转角（长度全部走中线，不需要这个坐标系）
    var cp = Vector2.zero, cg = Vector2.zero
    for i in 0..<n { cp += body.positions[i]; cg += goal[i] }
    cp *= 1.0 / Double(n); cg *= 1.0 / Double(n)
    var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
    for i in 0..<n {
        let p = body.positions[i] - cp, q = goal[i] - cg
        a11 += p.x * q.x; a12 += p.x * q.y; a21 += p.y * q.x; a22 += p.y * q.y
    }
    out.angleDeg = atan2(a21 - a12, a11 + a22) * 180 / Double.pi

    let g = ncNeckGeometry(positions: body.positions, asset: asset)
    out.nozzleLength = g.nozzleLength
    out.nozzleWidth = g.nozzleWidth
    out.lengths = g.lengths
    out.widths = g.widths

    let lam = body.edgeLambdas()
    out.lambdaBody = lam.max() ?? 0
    for e in neckEdges where e < lam.count { out.lambdaRoot = max(out.lambdaRoot, lam[e]) }

    let nozzleName = asset.nozzle.regionName
    let mainIdx = ncMainChamberIndex(body)
    for (ri, r) in body.regions.enumerated() {
        if r.name == nozzleName {
            out.nozzleImposed = r.imposedPressure
            out.lambdaStd = r.lambdaStd
            let target = r.targetArea ?? r.standardArea
            out.lambdaTarget = (max(target, 0) / max(r.deflatedArea, 1e-18)).squareRoot()
            if let kf = body.keyframeSet, ri < kf.areaTables.count, kf.areaTables[ri].count >= 2 {
                out.sKeyNozzle = KeyframeSet.shapeParameter(table: kf.areaTables[ri],
                                                           area: max(target, r.deflatedArea))
            }
            for e in 0..<min(lam.count, body.edgeOwner.count) where body.edgeOwner[e] == ri {
                out.lambdaNozzleRegion = max(out.lambdaNozzleRegion, lam[e])
            }
        }
        if ri == mainIdx {
            out.chamberPressure = ri < gas.chamberPressures.count ? gas.chamberPressures[ri] : 0
            out.chamberArea = r.area
            out.chamberRatioStd = r.area / max(r.standardArea, 1e-18)
            if let kf = body.keyframeSet, ri < kf.areaTables.count, kf.areaTables[ri].count >= 2 {
                out.sKeyChamber = KeyframeSet.shapeParameter(
                    table: kf.areaTables[ri], area: max(r.targetArea ?? r.area, r.deflatedArea))
            }
        }
    }
    let fc = world.ncContactForces(id, nozzleVerts: nozzleVerts)
    out.forceWindow = fc.window
    out.forceOther = fc.other
    out.windowContacts = Double(fc.windowVertices)
    out.nozzleWindowContacts = Double(fc.nozzleWindowVertices)
    return out
}

func ncAverage(_ xs: [NCSample]) -> NCSample {
    guard !xs.isEmpty else { return NCSample() }
    var o = NCSample()
    let k = 1.0 / Double(xs.count)
    o.lengths = [Double](repeating: 0, count: xs[0].lengths.count)
    o.widths = [Double](repeating: 0, count: xs[0].widths.count)
    for x in xs {
        o.nozzleLength += x.nozzleLength * k
        o.nozzleWidth += x.nozzleWidth * k
        for (i, v) in x.lengths.enumerated() where i < o.lengths.count { o.lengths[i] += v * k }
        for (i, v) in x.widths.enumerated() where i < o.widths.count { o.widths[i] += v * k }
        o.chamberPressure += x.chamberPressure * k
        o.chamberArea += x.chamberArea * k
        o.chamberRatioStd += x.chamberRatioStd * k
        o.nozzleImposed += x.nozzleImposed * k
        o.lambdaStd += x.lambdaStd * k
        o.lambdaTarget += x.lambdaTarget * k
        o.sKeyNozzle += x.sKeyNozzle * k
        o.sKeyChamber += x.sKeyChamber * k
        o.lambdaRoot += x.lambdaRoot * k
        o.lambdaNozzleRegion += x.lambdaNozzleRegion * k
        o.lambdaBody += x.lambdaBody * k
        o.forceWindow += x.forceWindow * k
        o.forceOther += x.forceOther * k
        o.windowContacts += x.windowContacts * k
        o.nozzleWindowContacts += x.nozzleWindowContacts * k
        o.angleDeg += x.angleDeg * k
    }
    return o
}

extension PhysicsWorld {
    /// 等效接触力（N）。位置法接触没有显式的力，这里按位置法的标准口径由**驻留穿透**反推：
    /// F_i = m_i · δ_i / dt_sub²，δ取上一子步记录的穿透深度（`SoftBalloon.lastPenetration`，
    /// 它正是`resolveContact`每个子步要抵消的那一份），dt_sub = `PhysicsWorld.substepDuration`。
    /// 按接触法向的来源分成「窗口」与「墙＋球间」两列（`contactNormals[i].windowID`区分）。
    /// 这是一个**推算量**，与`surfaceForceNewtons`那种直接施加的力不是同一种测量，读的时候要记得。
    func ncContactForces(_ id: BalloonID, nozzleVerts: Set<Int>)
        -> (window: Double, other: Double, windowVertices: Int, nozzleWindowVertices: Int) {
        guard let b = balloons.first(where: { $0.id == id }) else { return (0, 0, 0, 0) }
        let body = b.body
        guard body.lastPenetration.count == body.vertexCount else { return (0, 0, 0, 0) }
        let dt = PhysicsWorld.substepDuration
        var fw = 0.0, fo = 0.0, nw = 0, nn = 0
        for i in 0..<body.vertexCount {
            let d = body.lastPenetration[i]
            guard d > 0 else { continue }
            let f = body.masses[i] * d / (dt * dt)
            if let cn = b.contactNormals[i], cn.windowID != nil {
                fw += f; nw += 1
                if nozzleVerts.contains(i) { nn += 1 }
            } else { fo += f }
        }
        return (fw, fo, nw, nn)
    }

    /// 退避成因（与`band_main.swift`同口径，「压扁」单列）。
    func ncRetreatReason(_ id: BalloonID) -> String {
        guard let b = balloons.first(where: { $0.id == id }), b.retreat.isRetreated else { return "-" }
        if b.retreat.isCrowded { return "拥挤" }
        if b.retreat.isCovered { return "遮盖" }
        if b.retreat.isCrushed { return "压扁" }
        return "挤压"
    }
}

/// 把颈附近的顶点在「颈自己的坐标系」里打出来（原点唇中点，+y沿颈根到唇），并列出最大λ的几条边。
/// 用来核对「颈长+X%」到底是**轴向伸长**还是**颈根被撑成喇叭口**——两者在C8上都会读出增加，
/// 但只有前者是需求方要的效果。`clampEdgeStretch`的兜底上限是`PhysicsWorld.maxEdgeStretch`
/// （= λ_max × 1.5 = 8.715），λ贴着这个数就说明这条边已经顶到引擎允许的绝对上限。
func ncDump(_ world: PhysicsWorld, id: BalloonID, asset: BalloonMeshAsset, label: String) {
    guard let body = world.body(of: id) else { return }
    let n = body.vertexCount
    let lipA = asset.nozzle.lips[0], lipB = asset.nozzle.lips[1]
    func station(_ j: Int) -> (a: Int, b: Int) { (positiveModulo(lipA - j, n), positiveModulo(lipB + j, n)) }
    let lipMid = (body.positions[lipA] + body.positions[lipB]) * 0.5
    let s2 = station(2)
    let rootMid = (body.positions[s2.a] + body.positions[s2.b]) * 0.5
    let up = (lipMid - rootMid).normalized(or: Vector2(x: 0, y: 1))
    let right = Vector2(x: up.y, y: -up.x)
    print("---- \(label)：颈局部坐标（原点唇中点，+y朝唇，mm）")
    print("  站j\t顶点A\txA\tyA\t顶点B\txB\tyB\t宽\t中点到唇的y")
    for j in 0...8 {
        let s = station(j)
        let a = body.positions[s.a] - lipMid, b = body.positions[s.b] - lipMid
        let mid = (body.positions[s.a] + body.positions[s.b]) * 0.5 - lipMid
        print(String(format: "  %d\t%d\t%7.2f\t%7.2f\t%d\t%7.2f\t%7.2f\t%7.2f\t%7.2f", j,
                     s.a, a.dot(right) * 1000, a.dot(up) * 1000,
                     s.b, b.dot(right) * 1000, b.dot(up) * 1000,
                     body.positions[s.a].distance(to: body.positions[s.b]) * 1000,
                     mid.dot(up) * 1000))
    }
    let lam = body.edgeLambdas()
    var order = Array(0..<lam.count)
    order.sort { lam[$0] > lam[$1] }
    var line = "  最大λ的边（兜底上限 maxEdgeStretch=\(String(format: "%.3f", PhysicsWorld.maxEdgeStretch))）："
    for e in order.prefix(6) {
        let ri = e < body.edgeOwner.count ? body.edgeOwner[e] : -1
        line += String(format: " [边%d %@ λ=%.2f]", e, ri >= 0 ? body.regions[ri].name : "-", lam[e])
    }
    print(line)
}

/// 一次「压到某一档再撤走窗口」的结果。
// MARK: - 逐阶段读数（--stage）

/// 一个子步内部各阶段的边λ读数。用来回答「哪一阶段把颈根边拉过去、哪一阶段又没拉回来」。
/// `PhysicsWorld`把子步的各阶段拆开逐球调用，从外面只能看到帧末，中间态要靠`SoftBalloon.diagnosticStageHook`。
final class NCStageRec {
    var body: SoftBalloon?
    var neckEdges: [Int] = []
    var lambdaMax = 5.81
    var fallback = 8.715
    var active = false
    var substep = 0
    var rows: [(substep: Int, stage: String, root: Double, whole: Double, overMax: Int, overFallback: Int, track: Double, argmax: Int, top: String)] = []
    /// 跟踪的那一条边（取上一帧颈根λ最大的那条）。
    var track = -1
    var lastArgmax = -1
}
let ncStageRec = NCStageRec()

func ncInstallStageHook() {
    SoftBalloon.diagnosticStageHook = { stage, b in
        guard ncStageRec.active, b === ncStageRec.body else { return }
        if stage.hasPrefix("1") { ncStageRec.substep += 1 }
        let lam = b.edgeLambdas()
        var root = 0.0
        for e in ncStageRec.neckEdges where e < lam.count { root = max(root, lam[e]) }
        var whole = 0.0, overMax = 0, overFallback = 0, argmax = -1
        for (i, l) in lam.enumerated() {
            if l > whole { whole = l; argmax = i }
            if l > ncStageRec.lambdaMax { overMax += 1 }
            if l > ncStageRec.fallback { overFallback += 1 }
        }
        ncStageRec.lastArgmax = argmax
        let track = (ncStageRec.track >= 0 && ncStageRec.track < lam.count) ? lam[ncStageRec.track] : 0
        var top = lam.enumerated().map { ($0.offset, $0.element) }
        top.sort { $0.1 > $1.1 }
        let topStr = top.prefix(5).map { String(format: "%d:%.3f", $0.0, $0.1) }.joined(separator: " ")
        ncStageRec.rows.append((ncStageRec.substep, stage, root, whole, overMax, overFallback, track, argmax, topStr))
    }
}

func ncPrintStage() {
    print("子步\t阶段\t\tλ颈根峰\tλ全球峰\t最大边\t越λ_max边数\t越兜底边数\t跟踪边λ\t前5大边λ")
    for r in ncStageRec.rows {
        print(String(format: "%d\t%@\t%.3f\t%.3f\t%d\t%d\t%d\t%.3f\t%@",
                     r.substep, r.stage, r.root, r.whole, r.argmax, r.overMax, r.overFallback, r.track, r.top))
    }
}

struct NCRun {
    var shape = ""
    var scenario = ""
    var target = 0.0
    var base = NCSample()       // 自由态（窗口还没来，静置平均）
    var held = NCSample()       // 达到该档后窗口停住、保持60帧的平均
    var released = NCSample()   // 窗口撤走120帧后的平均
    var reachedRatio = 1.0      // 实际压到的最小面积比（相对自由态）
    var heldRatio = 1.0         // 保持段的平均面积比（相对自由态）
    var releasedRatio = 1.0
    var hitTarget = false
    var peakChamberPressure = 0.0
    var peakNozzleImposed = 0.0
    var peakLambdaRoot = 0.0
    var peakLambdaBody = 0.0
    var peakForceWindow = 0.0
    var peakForceOther = 0.0
    var peakNozzleLength = 0.0
    var peakNeckLength = 0.0
    var retreatFrame = -1
    var retreatReason = "-"
    var ratioAtRetreat = 0.0
    var stopReason = ""
    var travelMM = 0.0          // 窗口边缘往里走了多少
    var frames = 0
}

func ncSettings(retreat: Bool) -> PhysicsSettings {
    var s = PhysicsSettings()
    s.maxBalloonCount = 8
    // 与第六节同口径：关掉漏气，免得几秒的量测里气量自己变（`--leak`可以打开做A/B）
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    if !retreat {
        // 「退避关掉」：三条门限全推到永不触发，再把前后两层退避都关了
        s.retreatBehindEnabled = false
        s.retreatFrontEnabled = false
        s.maxSqueezeSlider = 100
        s.maxAreaDeficitSlider = 100
        s.maxBalloonSqueezeSlider = 100
    }
    return s
}

/// 主试验。`scenario`取"top"/"side"/"pair"。
func ncRun(asset: BalloonMeshAsset, scenario: String, target: Double, speed: Double,
           retreat: Bool, leak: Bool, trace: Bool, dump: Bool = false,
           releaseFrames: Int = 120, stage: Bool = false) -> NCRun? {
    guard let shapeID = BalloonShape(rawValue: asset.shape) else { return nil }
    var out = NCRun()
    out.shape = asset.shape
    out.scenario = scenario
    out.target = target
    var s = ncSettings(retreat: retreat)
    if leak { s.skinLeakEnabled = true; s.nozzleLeakEnabled = true }
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 20260917))
    let f = ncDisplay.frame
    let empty = ObstacleSnapshot(timestamp: 0, displays: [ncDisplay], windows: [])
    let dt = 1.0 / 60.0
    let count = scenario == "pair" ? 2 : 1
    var snap = world.step(realElapsed: dt, obstacles: empty,
                          commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: count)])
    var guardCount = 0
    while world.balloonCount < count && guardCount < 300 {
        snap = world.step(realElapsed: dt, obstacles: empty, commands: [])
        guardCount += 1
    }
    guard world.balloonCount == count else { return nil }
    _ = snap
    let ids = world.allIDs.sorted()
    // 出生后先落到地面稳定
    for _ in 0..<240 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }

    // 摆位：都贴到左下角，pair再把第二只放到第一只右边
    func box(_ id: BalloonID) -> BoardRect { world.body(of: id)!.boundingBox }
    if scenario == "pair" {
        let b0 = box(ids[0])
        world.translate(id: ids[0], by: Vector2(x: f.minX + 0.002 - b0.minX, y: 0))
        world.setVelocity(of: ids[0], .zero)
        for _ in 0..<60 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }
        let a = box(ids[0]), b1 = box(ids[1])
        world.translate(id: ids[1], by: Vector2(x: a.maxX + 0.004 - b1.minX, y: a.minY - b1.minY))
        world.setVelocity(of: ids[1], .zero)
    } else {
        let b0 = box(ids[0])
        let dx = scenario == "side" ? f.minX + 0.002 - b0.minX : f.minX + f.width / 2 - (b0.minX + b0.width / 2)
        world.translate(id: ids[0], by: Vector2(x: dx, y: 0))
        world.setVelocity(of: ids[0], .zero)
    }
    for _ in 0..<180 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }

    // 被测的那一只：pair量左边那只（只受墙与另一只球的力，不碰窗口）
    let id = ids[0]
    guard let body0 = world.body(of: id) else { return nil }
    let law = s.latex.law
    let tensionScale = SoftnessMapping.tensionScale(s.softness)
    let neckEdges = ncNeckEdgeIDs(asset: asset, body: body0)
    let nozzleVerts = Set(asset.nozzle.vertices)
    func sample() -> NCSample {
        ncMeasure(world: world, id: id, asset: asset, law: law, tensionScale: tensionScale,
                  neckEdges: neckEdges, nozzleVerts: nozzleVerts)
    }
    var acc: [NCSample] = []
    for _ in 0..<60 {
        _ = world.step(realElapsed: dt, obstacles: empty, commands: [])
        acc.append(sample())
    }
    out.base = ncAverage(acc)
    let baseArea = max(out.base.chamberArea, 1e-18)
    guard baseArea > 1e-12 else { return nil }
    if dump { ncDump(world, id: id, asset: asset, label: "\(asset.shape)/\(scenario) 自由态") }

    // 窗口起点：贴着被推那一只的外侧
    let pushedBox = box(scenario == "pair" ? ids[1] : ids[0])
    var edge = scenario == "top" ? pushedBox.maxY + 0.02 : pushedBox.maxX + 0.02
    let limit = scenario == "top" ? f.minY + 0.010 : f.minX + 0.010
    var previous: BoardRect? = nil
    func makeWindow(_ e: Double) -> WindowObstacle {
        let rect = scenario == "top"
            ? BoardRect(x: f.minX, y: e, width: f.width, height: max(f.maxY - e, 0.001))
            : BoardRect(x: e, y: f.minY, width: max(f.maxX - e, 0.001), height: f.height)
        let v = previous.map { p in scenario == "top"
            ? Vector2(x: 0, y: (rect.minY - p.minY) * 60)
            : Vector2(x: (rect.minX - p.minX) * 60, y: 0) } ?? Vector2.zero
        let w = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v,
                               layer: .normal, cornerRadius: 0.0012)
        previous = rect
        return w
    }

    func recordPeaks(_ m: NCSample) {
        out.peakChamberPressure = max(out.peakChamberPressure, m.chamberPressure)
        out.peakNozzleImposed = max(out.peakNozzleImposed, m.nozzleImposed)
        out.peakLambdaRoot = max(out.peakLambdaRoot, m.lambdaRoot)
        out.peakLambdaBody = max(out.peakLambdaBody, m.lambdaBody)
        out.peakForceWindow = max(out.peakForceWindow, m.forceWindow)
        out.peakForceOther = max(out.peakForceOther, m.forceOther)
        out.peakNozzleLength = max(out.peakNozzleLength, m.nozzleLength)
        if let c8 = m.lengths.last { out.peakNeckLength = max(out.peakNeckLength, c8) }
    }

    if trace {
        print("帧\t窗口行程mm\t面积比\t气嘴长mm\t颈长C8mm\t颈根宽mm\t主腔dpPa\t气嘴dpPa\tλ目标\tλ颈根\tλ全球\t窗口力N\t其他力N\t气嘴被压\t转角°\t退避")
    }
    let startEdge = edge
    // **闭环逼近**：第一版按定速一路压到底，穿越目标那一帧就停，结果被冲量主导
    // （pair档实测冲过头到0.69、主腔压差冲到10.5倍），量到的不是「这一档」而是「这一撞」。
    // 改成对面积比做比例控制：每帧的步长按误差给，但**上限仍是产品速度**，
    // 所以第一次逼近照样是以产品速度撞上去的（冲击峰值照样记进peak），随后稳定在目标档上。
    let maxStep = speed / 60.0
    let kp = 0.05          // m / 单位面积比：误差0.01 → 0.5 mm/帧
    let controlFrames = 480
    let freezeFrames = 150
    var hold: [NCSample] = []
    var lastRatio = 1.0
    for k in 0..<(controlFrames + freezeFrames) {
        // `--stage`：冻结段（准静态平衡）里挑一帧，把子步内部各阶段的λ读出来
        if stage && k == controlFrames + 100 {
            ncStageRec.body = world.body(of: id)
            ncStageRec.neckEdges = neckEdges
            ncStageRec.lambdaMax = law.lambdaMax
            ncStageRec.fallback = law.lambdaMax * 1.5
            let lam = world.body(of: id)!.edgeLambdas()
            var best = -1, bestL = -1.0
            for e in neckEdges where lam[e] > bestL { bestL = lam[e]; best = e }
            ncStageRec.track = best
            ncStageRec.substep = 0
            ncStageRec.rows.removeAll()
            ncStageRec.active = true
        }
        let win = makeWindow(edge)
        let obs = ObstacleSnapshot(timestamp: Double(k) / 60.0, displays: [ncDisplay], windows: [win])
        _ = world.step(realElapsed: dt, obstacles: obs, commands: [])
        if stage && ncStageRec.active {
            ncStageRec.active = false
            print(String(format: "—— %@/%@ 冻结段第%d帧，跟踪边%d，面积比%.4f",
                         asset.shape, scenario, k, ncStageRec.track,
                         (world.body(of: id).map { b in b.regions.filter { !$0.isThroat }.map { $0.area }.max() ?? 0 } ?? 0) / baseArea))
            ncPrintStage()
        }
        let m = sample()
        recordPeaks(m)
        let ratio = m.chamberArea / baseArea
        lastRatio = ratio
        out.reachedRatio = min(out.reachedRatio, ratio)
        let reason = world.ncRetreatReason(id)
        let pushedReason = scenario == "pair" ? world.ncRetreatReason(ids[1]) : "-"
        if out.retreatFrame < 0 && (reason != "-" || pushedReason != "-") {
            out.retreatFrame = k
            out.retreatReason = reason != "-" ? reason : "推的那只:" + pushedReason
            out.ratioAtRetreat = ratio
        }
        if trace && (k % 20 == 19 || k == 0) {
            print(String(format: "%d\t%.1f\t%.4f\t%.3f\t%.2f\t%.2f\t%.0f\t%.0f\t%.4f\t%.3f\t%.3f\t%.2f\t%.2f\t%.0f\t%+.1f\t%@",
                         k, (startEdge - edge) * 1000, ratio, m.nozzleLength * 1000,
                         (m.lengths.last ?? 0) * 1000, (m.widths.count > 1 ? m.widths[1] : 0) * 1000,
                         m.chamberPressure, m.nozzleImposed,
                         m.lambdaTarget, m.lambdaRoot, m.lambdaBody, m.forceWindow, m.forceOther,
                         m.nozzleWindowContacts, m.angleDeg, reason))
        }
        if ratio <= target + 0.004 && ratio >= target - 0.004 { out.hitTarget = true }
        // 退避成立之后窗口换层就不再作用于它（`projectWindows`只处理同层），再压下去没有意义
        if out.retreatFrame >= 0 && k > out.retreatFrame + 90 { out.stopReason = "退避成立"; out.frames = k; break }
        if k >= controlFrames {
            if k >= controlFrames + freezeFrames - 60 { hold.append(m) }   // 冻结段的后60帧
            continue
        }
        let err = ratio - target
        let step = max(-maxStep, min(maxStep, kp * err))
        edge -= step
        if edge <= limit { edge = limit; if out.stopReason.isEmpty { out.stopReason = "窗口走到头" } }
        out.frames = k
    }
    if out.stopReason.isEmpty { out.stopReason = hold.isEmpty ? "未收敛" : "收敛" }
    out.travelMM = (startEdge - edge) * 1000
    if hold.isEmpty { hold = [sample()] }
    out.held = ncAverage(hold)
    out.heldRatio = out.held.chamberArea / baseArea
    out.hitTarget = abs(out.heldRatio - target) <= 0.01
    _ = lastRatio
    if dump { ncDump(world, id: id, asset: asset, label: String(format: "%@/%@ 压到面积比%.4f", asset.shape, scenario, out.heldRatio)) }

    // 撤走窗口，`releaseFrames`帧后再量（后20帧平均）。默认120帧＝2 s；
    // `--release 600`用来分辨「没回落」是真的永久形变还是只是回落得慢。
    var rel: [NCSample] = []
    for r in 0..<releaseFrames {
        _ = world.step(realElapsed: dt, obstacles: empty, commands: [])
        if r >= releaseFrames - 20 { rel.append(sample()) }
    }
    out.released = ncAverage(rel)
    out.releasedRatio = out.released.chamberArea / baseArea
    if dump { ncDump(world, id: id, asset: asset, label: "\(asset.shape)/\(scenario) 撤走窗口120帧后") }
    return out
}

// MARK: - 打印

func ncPct(_ now: Double, _ base: Double) -> Double { base > 1e-12 ? (now / base - 1) * 100 : 0 }

func ncPrintHeader() {
    print("形状\t场景\t目标档\t达标\t保持面积比\t最低面积比\t气嘴长mm\t气嘴长%\t颈长C8mm\t颈长%\tC4%\t颈根宽W2%\t主腔dp\t气嘴dp\tdp倍数\tλ目标\t气压通道应得%\tλ颈根\tλ颈根峰\tλ气嘴区\tλ全球峰\t窗口力N\t其他力N\t气嘴被压顶点\t退避帧\t成因\t退避时面积比\t行程mm\t停因\t撤走后颈长%\t撤走后气嘴长%\t撤走后λ颈根\t撤走后面积比")
}

func ncPrintRun(_ r: NCRun) {
    let b = r.base, h = r.held, d = r.released
    let c8 = { (s: NCSample) -> Double in s.lengths.last ?? 0 }
    let c4 = { (s: NCSample) -> Double in s.lengths.count > 3 ? s.lengths[3] : 0 }
    let w2 = { (s: NCSample) -> Double in s.widths.count > 1 ? s.widths[1] : 0 }
    // 「气压通道应得%」：气嘴区目标面积 = A_defl·λ²，线尺寸∝λ，所以纯气压通道能要求的长度变化就是λ目标的变化。
    // 实测长度变化远大于这一列，就说明是力学带动而不是气被挤进颈里。
    let gasPct = ncPct(h.lambdaTarget, b.lambdaTarget)
    print(String(format: "%@\t%@\t%.2f\t%@\t%.4f\t%.4f\t%.3f\t%+.1f%%\t%.2f\t%+.1f%%\t%+.1f%%\t%+.1f%%\t%.0f→%.0f\t%.0f→%.0f\t%.3f×\t%.4f→%.4f\t%+.2f%%\t%.2f→%.2f\t%.2f\t%.2f→%.2f\t%.2f\t%.1f\t%.1f\t%.1f\t%@\t%@\t%.4f\t%.0f\t%@\t%+.1f%%\t%+.1f%%\t%.2f\t%.4f",
                 r.shape, r.scenario, r.target, r.hitTarget ? "是" : "否",
                 r.heldRatio, r.reachedRatio,
                 h.nozzleLength * 1000, ncPct(h.nozzleLength, b.nozzleLength),
                 c8(h) * 1000, ncPct(c8(h), c8(b)), ncPct(c4(h), c4(b)), ncPct(w2(h), w2(b)),
                 b.chamberPressure, h.chamberPressure,
                 b.nozzleImposed, h.nozzleImposed,
                 b.chamberPressure > 1e-9 ? h.chamberPressure / b.chamberPressure : 0,
                 b.lambdaTarget, h.lambdaTarget, gasPct,
                 b.lambdaRoot, h.lambdaRoot, r.peakLambdaRoot,
                 b.lambdaNozzleRegion, h.lambdaNozzleRegion,
                 r.peakLambdaBody,
                 r.peakForceWindow, r.peakForceOther, h.nozzleWindowContacts,
                 r.retreatFrame >= 0 ? "\(r.retreatFrame)" : "-", r.retreatReason, r.ratioAtRetreat,
                 r.travelMM, r.stopReason,
                 ncPct(c8(d), c8(b)), ncPct(d.nozzleLength, b.nozzleLength), d.lambdaRoot, r.releasedRatio))
}

/// 门限扫描：窗口以**准静态的慢速**（默认2 mm/s）往里爬，记下颈根λ第一次越过
/// λ_max（5.81）与第一次贴上兜底上限`maxEdgeStretch`（= λ_max × 1.5 = 8.715）时的面积比、
/// 颈根宽、颈长、主腔压差倍数与窗口接触力。主扫描的档位是0.999／0.995／0.99…，
/// 越界发生在0.999与0.995之间，分辨不出来，所以要单独爬一遍。
func ncThreshold(shapes: [String], scenarios: [String], creep: Double, retreat: Bool) {
    let backstop = PhysicsWorld.maxEdgeStretch
    print(String(format: "门限扫描：窗口以%.1f mm/s准静态往里爬；λ_max=%.2f，兜底上限maxEdgeStretch=%.3f；退避%@",
                 creep * 1000, PhysicsSettings().latex.law.lambdaMax, backstop, retreat ? "开" : "关"))
    print("形状\t场景\t越λ_max时面积比\t越λ_max时颈根宽%\t越λ_max时颈长%\t越λ_max时dp倍数\t越λ_max时窗口力N\t贴兜底时面积比\t贴兜底时颈根宽%\t贴兜底时dp倍数\t贴兜底时窗口力N\t爬到底面积比\t末态λ颈根\t退避帧\t退避时面积比\t退避成因")
    for name in shapes {
        guard let asset = ncLoadAsset(name), let shapeID = BalloonShape(rawValue: asset.shape) else {
            print("缺少资产\(name)"); continue
        }
        for sc in scenarios {
            let s = ncSettings(retreat: retreat)
            let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 20260917))
            let f = ncDisplay.frame
            let empty = ObstacleSnapshot(timestamp: 0, displays: [ncDisplay], windows: [])
            let dt = 1.0 / 60.0
            let count = sc == "pair" ? 2 : 1
            _ = world.step(realElapsed: dt, obstacles: empty,
                           commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: count)])
            var g = 0
            while world.balloonCount < count && g < 300 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []); g += 1 }
            guard world.balloonCount == count else { print("\(name)/\(sc)：没建起来"); continue }
            let ids = world.allIDs.sorted()
            for _ in 0..<240 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }
            func box(_ id: BalloonID) -> BoardRect { world.body(of: id)!.boundingBox }
            if sc == "pair" {
                let b0 = box(ids[0])
                world.translate(id: ids[0], by: Vector2(x: f.minX + 0.002 - b0.minX, y: 0))
                world.setVelocity(of: ids[0], .zero)
                for _ in 0..<60 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }
                let a = box(ids[0]), b1 = box(ids[1])
                world.translate(id: ids[1], by: Vector2(x: a.maxX + 0.004 - b1.minX, y: a.minY - b1.minY))
                world.setVelocity(of: ids[1], .zero)
            } else {
                let b0 = box(ids[0])
                let dx = sc == "side" ? f.minX + 0.002 - b0.minX : f.minX + f.width / 2 - (b0.minX + b0.width / 2)
                world.translate(id: ids[0], by: Vector2(x: dx, y: 0))
                world.setVelocity(of: ids[0], .zero)
            }
            for _ in 0..<180 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }
            let id = ids[0]
            guard let body0 = world.body(of: id) else { continue }
            let law = s.latex.law
            let ts = SoftnessMapping.tensionScale(s.softness)
            let edges = ncNeckEdgeIDs(asset: asset, body: body0)
            let nv = Set(asset.nozzle.vertices)
            func sample() -> NCSample {
                ncMeasure(world: world, id: id, asset: asset, law: law, tensionScale: ts, neckEdges: edges, nozzleVerts: nv)
            }
            var acc: [NCSample] = []
            for _ in 0..<60 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []); acc.append(sample()) }
            let base = ncAverage(acc)
            let baseArea = max(base.chamberArea, 1e-18)
            let baseW2 = base.widths.count > 1 ? base.widths[1] : 1
            let baseC8 = base.lengths.last ?? 1

            let pushedBox = box(sc == "pair" ? ids[1] : ids[0])
            var edge = sc == "top" ? pushedBox.maxY + 0.005 : pushedBox.maxX + 0.005
            let limit = sc == "top" ? f.minY + 0.010 : f.minX + 0.010
            var previous: BoardRect? = nil
            var atMax: (Double, Double, Double, Double, Double)? = nil
            var atStop: (Double, Double, Double, Double)? = nil
            var retreatFrame = -1, retreatRatio = 0.0, retreatWhy = "-"
            var lastRatio = 1.0, lastLam = 0.0
            for k in 0..<12000 {
                let rect = sc == "top"
                    ? BoardRect(x: f.minX, y: edge, width: f.width, height: max(f.maxY - edge, 0.001))
                    : BoardRect(x: edge, y: f.minY, width: max(f.maxX - edge, 0.001), height: f.height)
                let v = previous.map { p in sc == "top" ? Vector2(x: 0, y: (rect.minY - p.minY) * 60)
                                                        : Vector2(x: (rect.minX - p.minX) * 60, y: 0) } ?? Vector2.zero
                let win = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v,
                                         layer: .normal, cornerRadius: 0.0012)
                previous = rect
                _ = world.step(realElapsed: dt,
                               obstacles: ObstacleSnapshot(timestamp: Double(k) / 60.0, displays: [ncDisplay], windows: [win]),
                               commands: [])
                let m = sample()
                let ratio = m.chamberArea / baseArea
                lastRatio = ratio; lastLam = m.lambdaRoot
                let w2 = m.widths.count > 1 ? m.widths[1] : 0
                let c8 = m.lengths.last ?? 0
                if atMax == nil && m.lambdaRoot > law.lambdaMax {
                    atMax = (ratio, ncPct(w2, baseW2), ncPct(c8, baseC8),
                             m.chamberPressure / max(base.chamberPressure, 1e-9), m.forceWindow)
                }
                if atStop == nil && m.lambdaRoot >= backstop * 0.999 {
                    atStop = (ratio, ncPct(w2, baseW2), m.chamberPressure / max(base.chamberPressure, 1e-9), m.forceWindow)
                }
                if retreatFrame < 0 {
                    let r1 = world.ncRetreatReason(id)
                    let r2 = sc == "pair" ? world.ncRetreatReason(ids[1]) : "-"
                    if r1 != "-" || r2 != "-" {
                        retreatFrame = k; retreatRatio = ratio
                        retreatWhy = r1 != "-" ? r1 : "推的那只:" + r2
                    }
                }
                if ratio < 0.85 || retreatFrame >= 0 { break }
                edge -= creep / 60.0
                if edge <= limit { break }
            }
            func fmt5(_ t: (Double, Double, Double, Double, Double)?) -> String {
                guard let t = t else { return "未越界\t-\t-\t-\t-" }
                return String(format: "%.4f\t%+.0f%%\t%+.0f%%\t%.3f×\t%.1f", t.0, t.1, t.2, t.3, t.4)
            }
            func fmt4(_ t: (Double, Double, Double, Double)?) -> String {
                guard let t = t else { return "没贴到\t-\t-\t-" }
                return String(format: "%.4f\t%+.0f%%\t%.3f×\t%.1f", t.0, t.1, t.2, t.3)
            }
            print("\(name)\t\(sc)\t" + fmt5(atMax) + "\t" + fmt4(atStop)
                  + String(format: "\t%.4f\t%.2f\t%@\t%.4f\t%@", lastRatio, lastLam,
                           retreatFrame >= 0 ? "\(retreatFrame)" : "-", retreatRatio, retreatWhy))
        }
    }
}

/// 自由态（静置、没有窗口）的基准表：README 里要有这一张，百分比才有分母。
func ncPrintBaselines(_ shapes: [String]) {
    print("形状\t自由态气嘴长mm\t自由态颈长C8mm\t自由态颈根宽W2mm\t自由态主腔dpPa\t自由态λ目标\t自由态λ颈根\t自由态λ全球\tλ_max\t气嘴区顶点\t主腔名")
    for name in shapes {
        guard let asset = ncLoadAsset(name), let shapeID = BalloonShape(rawValue: asset.shape) else {
            print("缺少资产\(name)"); continue
        }
        let s = ncSettings(retreat: false)
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 20260917))
        let empty = ObstacleSnapshot(timestamp: 0, displays: [ncDisplay], windows: [])
        let dt = 1.0 / 60.0
        _ = world.step(realElapsed: dt, obstacles: empty,
                       commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: 1)])
        var g = 0
        while world.balloonCount < 1 && g < 300 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []); g += 1 }
        guard let id = world.allIDs.first, let body = world.body(of: id) else { print("\(name)：没建起来"); continue }
        for _ in 0..<420 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }
        let law = s.latex.law
        let ts = SoftnessMapping.tensionScale(s.softness)
        let edges = ncNeckEdgeIDs(asset: asset, body: body)
        let nv = Set(asset.nozzle.vertices)
        var acc: [NCSample] = []
        for _ in 0..<60 {
            _ = world.step(realElapsed: dt, obstacles: empty, commands: [])
            acc.append(ncMeasure(world: world, id: id, asset: asset, law: law, tensionScale: ts,
                                 neckEdges: edges, nozzleVerts: nv))
        }
        let m = ncAverage(acc)
        let mainName = ncMainChamberIndex(body).map { body.regions[$0].name } ?? "-"
        print(String(format: "%@\t%.3f\t%.2f\t%.2f\t%.0f\t%.4f\t%.3f\t%.3f\t%.2f\t%d\t%@",
                     name, m.nozzleLength * 1000, m.lengths.last.map { $0 * 1000 } ?? 0,
                     m.widths.count > 1 ? m.widths[1] * 1000 : 0,
                     m.chamberPressure, m.lambdaTarget, m.lambdaRoot, m.lambdaBody,
                     law.lambdaMax, asset.nozzle.vertices.count, mainName))
    }
}

// MARK: - 入口

func ncMain() {
    let argv = CommandLine.arguments
    func value(_ flag: String) -> String? {
        guard let k = argv.firstIndex(of: flag), k + 1 < argv.count else { return nil }
        return argv[k + 1]
    }
    let allShapes = ["round", "heart", "bunny", "donut", "rabbit-cookie", "notes", "treble"]
    var shapes = allShapes
    if let v = value("--shape") { shapes = v.split(separator: ",").map(String.init) }
    var scenarios = ["top", "side", "pair"]
    if let v = value("--scenario") { scenarios = v.split(separator: ",").map(String.init) }
    var targets = [0.99, 0.95, 0.90, 0.85]
    if let v = value("--target") { targets = v.split(separator: ",").compactMap { Double($0) } }
    // 需求方拖窗口的量级：200到600点/秒，`pointsPerMeter` = 642.86 → 0.311到0.933 m/s
    let speed = Double(value("--speed") ?? "") ?? 200.0 / ncPointsPerMeter
    let retreat = argv.contains("--retreat-on")
    let leak = argv.contains("--leak")
    let trace = argv.contains("--trace")
    let dump = argv.contains("--dump")
    let stage = argv.contains("--stage")
    if stage { ncInstallStageHook() }

    // 颈根修法的候选开关（2026-09-17）。`off`＝改前行为，用来出同一张表的对照列。
    let fix = value("--fix") ?? "neck"
    SoftBalloon.neckStretchRing = Int(value("--ring") ?? "") ?? 2
    let sweeps = Int(value("--sweeps") ?? "") ?? 8
    SoftBalloon.clampSweeps = Int(value("--clamp-sweeps") ?? "") ?? 8
    // 只做诊断：把决策123 的翻转区兜底关掉，验证「兜底之后还有谁在拉长颈根边」
    if let u = Double(value("--unfold") ?? "") { PhysicsWorld.unfoldRate = u }
    switch fix {
    case "off":
        SoftBalloon.neckStretchClamp = .off
    case "neck":
        SoftBalloon.neckStretchClamp = .neck
    case "global":
        SoftBalloon.neckStretchClamp = .global
    case "iter":
        SoftBalloon.neckStretchClamp = .off
        SoftBalloon.neckEdgeExtraSweeps = sweeps
    case "damp":
        SoftBalloon.neckStretchClamp = .off
        SoftBalloon.contactLambdaFalloff = true
        SoftBalloon.contactFalloffOnset = Double(value("--onset") ?? "") ?? 0.8
    case "neck+damp":
        SoftBalloon.neckStretchClamp = .neck
        SoftBalloon.contactLambdaFalloff = true
    default:
        print("未知 --fix \(fix)；可用 off / neck / global / iter / damp / neck+damp"); return
    }
    print("修法：--fix \(fix)（颈根窗口 ring=\(SoftBalloon.neckStretchRing)，额外扫掠 \(SoftBalloon.neckEdgeExtraSweeps)，接触衰减 \(SoftBalloon.contactLambdaFalloff)）")
    // 第三十批（2026-09-18）三条新封顶的 A/B 开关。`--fix30 off` 一次全关＝改前行为。
    if value("--fix30") == "off" {
        SoftBalloon.knotWidthBasisClamped = false
        SoftBalloon.neckWidthClampEnabled = false
        SoftBalloon.knotBeyondClampEnabled = false
        SoftBalloon.nozzleTargetSqueezeCapEnabled = false
        SoftBalloon.unfoldSkipsFlatNozzle = false
        SoftBalloon.unfoldSkipsContactedVertices = false
    }
    if value("--gascap") == "off" { SoftBalloon.nozzleTargetSqueezeCapEnabled = false }
    if value("--knotbasis") == "off" { SoftBalloon.knotWidthBasisClamped = false }
    if value("--neckwidth") == "off" { SoftBalloon.neckWidthClampEnabled = false }
    if value("--beyond") == "off" { SoftBalloon.knotBeyondClampEnabled = false }
    if let v = Double(value("--allow") ?? "") { SoftBalloon.neckWidthAllowance = v }
    if let v = Int(value("--stations") ?? "") { SoftBalloon.neckWidthStations = v }
    if let v = Double(value("--beyond-allow") ?? "") { SoftBalloon.knotBeyondAllowance = v }
    if let v = Double(value("--stem-allow") ?? "") { SoftBalloon.knotStemAllowance = v }
    // 第 3 条（边界姿态下的自激扭动）用的逐项 A/B 开关
    if let v = Double(value("--knotw") ?? "") { MeshInstantiation.knotWidthRatio = v }
    if value("--rotinv") == "off" { SoftBalloon.rotationInvariantWidthEnabled = false }
    if value("--flatnozzle") == "off" { SoftBalloon.unfoldSkipsFlatNozzle = false }
    if value("--unfold-contact") == "off" { SoftBalloon.unfoldSkipsContactedVertices = false }
    // 决策222：跳过只认墙的接触（默认开）；`--walls-only off` 回到决策215 的一视同仁。
    if value("--walls-only") == "off" { SoftBalloon.unfoldContactSkipWallsOnly = false }
    if let v = Double(value("--main-area-floor") ?? "") { SoftBalloon.unfoldContactSkipMainAreaFloor = v }
    if let v = Int(value("--width-sweeps") ?? "") { SoftBalloon.neckWidthSweeps = v }
    if let v = Double(value("--width-relax") ?? "") { SoftBalloon.neckWidthRelax = v }
    print("第三十批封顶：结口基准封顶 \(SoftBalloon.knotWidthBasisClamped)，颈横向封顶 \(SoftBalloon.neckWidthClampEnabled)（余量 \(SoftBalloon.neckWidthAllowance)，站数 \(SoftBalloon.neckWidthStations)），结后不膨胀 \(SoftBalloon.knotBeyondClampEnabled)（余量 \(SoftBalloon.knotBeyondAllowance)）")
    let releaseFrames = Int(value("--release") ?? "") ?? 120

    print(String(format: "窗口速度%.3f m/s（%.0f 点/秒，pointsPerMeter=%.2f）；退避%@；漏气%@；屏幕%.3f×%.3f m",
                 speed, speed * ncPointsPerMeter, ncPointsPerMeter,
                 retreat ? "开（产品默认）" : "关（--no-retreat 等效）", leak ? "开" : "关",
                 ncDisplay.frame.width, ncDisplay.frame.height))
    print("撤走窗口后的观察窗：\(releaseFrames) 帧（\(String(format: "%.1f", Double(releaseFrames) / 60)) s）")
    print("口径：颈长沿颈自己的中线量（唇中点→颈根中点、各站中点折线）；面积比 = 主腔面积 / 自由态主腔面积；")
    print("      λ_max = \(String(format: "%.2f", PhysicsSettings().latex.law.lambdaMax))；接触力由驻留穿透反推 F = m·δ/dt_sub²，是推算量。")
    print("")
    if argv.contains("--baseline") { ncPrintBaselines(shapes); return }
    if argv.contains("--knot") {
        var ts = [0.95, 0.90, 0.85]
        if let v = value("--target") { ts = v.split(separator: ",").compactMap { Double($0) } }
        ncKnotScan(shapes: shapes, scenarios: scenarios, targets: ts, speed: speed, retreat: retreat)
        return
    }
    if argv.contains("--corner") {
        let spots = (value("--spots") ?? "bl,b,br,l,r,tl,t,tr").split(separator: ",").map(String.init)
        let orients = (value("--orient") ?? "down,side").split(separator: ",").map(String.init)
        let seconds = Double(value("--seconds") ?? "") ?? 15.0
        ncCornerScan(shapes: shapes, spots: spots, orients: orients, seconds: seconds)
        return
    }
    if argv.contains("--threshold") {
        let creep = Double(value("--creep") ?? "") ?? 0.004
        ncThreshold(shapes: shapes, scenarios: scenarios, creep: creep, retreat: retreat)
        return
    }
    if !trace && !dump && !stage { ncPrintHeader() }
    for name in shapes {
        guard let asset = ncLoadAsset(name) else { print("缺少资产\(name)"); continue }
        for sc in scenarios {
            for t in targets {
                guard let r = ncRun(asset: asset, scenario: sc, target: t, speed: speed,
                                    retreat: retreat, leak: leak, trace: trace, dump: dump,
                                    releaseFrames: releaseFrames, stage: stage) else {
                    print("\(name)/\(sc)/\(t)：试验没建起来"); continue
                }
                if trace || dump || stage {
                    print("—— \(name)/\(sc)/目标\(t)：\(r.stopReason)，保持面积比\(String(format: "%.4f", r.heldRatio))，峰值λ颈根\(String(format: "%.2f", r.peakLambdaRoot))")
                } else { ncPrintRun(r) }
            }
        }
    }
}

// MARK: - 结口与三角区（2026-09-18，第三十批第 2、3、10 条）

/// 结口区的一组读数。全部沿「颈自己的坐标系」量，对整只球的平移与转动免疫。
struct NCKnot {
    var rootW = 0.0        // 气嘴区两端顶点间距（`nozzle.vertices[0]` 与 `[5]`）
    var knotW = 0.0        // 两个结顶点间距
    var lipW = 0.0         // 两个唇顶点间距
    var neckAxial = 0.0    // 根中点到唇中点
    var triW = 0.0         // 三角区宽度差（腰之后最宽的一对减腰）
    var triH = 0.0         // 三角区高（腰到最宽处的轴向距离）
    var beyondArea = 0.0   // 结口之后那一块四边形（knotA,lipA,lipB,knotB）的面积
    var nozzleArea = 0.0   // 气嘴区六边形面积
    var nozzleTarget = 0.0 // 气嘴区被要求的目标面积
    var sKey = 0.0         // 气嘴区形态参数
    var c8 = 0.0           // 沿中线整条颈长
    var w4 = 0.0           // 站4宽（主腔那一侧的颈宽，喇叭口的读数）
    var chamberArea = 0.0
    var chamberDp = 0.0      // virial 读数（`region.virialPressure`），近 λ_max 处极敏感，只当定性用
    var gasDp = 0.0          // 气体状态给的平衡压差（`GasNetwork.chamberPressures`），喉道就是按它定目标的
    var lamBody = 0.0        // 全球最大边 λ
    var nozzleArea0 = 0.0    // 资产标准帧的气嘴区面积（不随时间变，做分母用）
    var beyondArea0 = 0.0
    var selfInt = 0.0        // 是否自交（0/1）
}

func ncMeasureKnot(body: SoftBalloon, asset: BalloonMeshAsset, gas: GasNetwork? = nil) -> NCKnot {
    var k = NCKnot()
    let p = body.positions
    let ids = asset.nozzle.vertices
    guard ids.count == 6 else { return k }
    let rootA = ids[0], rootB = ids[5]
    let kA = asset.nozzle.knot[0], kB = asset.nozzle.knot[1]
    let lA = asset.nozzle.lips[0], lB = asset.nozzle.lips[1]
    k.rootW = p[rootA].distance(to: p[rootB])
    k.knotW = p[kA].distance(to: p[kB])
    k.lipW = p[lA].distance(to: p[lB])
    let rootMid = (p[rootA] + p[rootB]) * 0.5
    let lipMid = (p[lA] + p[lB]) * 0.5
    let knotMid = (p[kA] + p[kB]) * 0.5
    k.neckAxial = rootMid.distance(to: lipMid)
    let axis = (lipMid - rootMid).normalized(or: Vector2(x: 0, y: 1))
    // 三角：从颈根往唇尖走，宽度的最大一次回升（与 `KnotReport.waist` 同口径，只取气嘴自己的三对）
    let widths = [k.rootW, k.knotW, k.lipW]
    let axials = [0.0, (knotMid - rootMid).dot(axis), (lipMid - rootMid).dot(axis)]
    var best = -Double.infinity, wi = 0, fi = 0
    for a in 0..<3 {
        for b in (a + 1)..<3 where widths[b] - widths[a] > best {
            best = widths[b] - widths[a]; wi = a; fi = b
        }
    }
    k.triW = best
    k.triH = axials[fi] - axials[wi]
    k.beyondArea = abs(PolygonMath.signedArea(of: p, indices: [kA, lA, lB, kB]))
    k.nozzleArea = abs(PolygonMath.signedArea(of: p, indices: ids))
    let g = ncNeckGeometry(positions: p, asset: asset)
    k.c8 = g.lengths.last ?? 0
    k.w4 = g.widths.count > 3 ? g.widths[3] : 0
    for (ri, r) in body.regions.enumerated() where r.name == asset.nozzle.regionName {
        k.nozzleTarget = r.targetArea ?? r.standardArea
        if let kf = body.keyframeSet, ri < kf.areaTables.count, kf.areaTables[ri].count >= 2 {
            k.sKey = KeyframeSet.shapeParameter(table: kf.areaTables[ri],
                                                area: max(k.nozzleTarget, r.deflatedArea))
        }
    }
    if let mi = ncMainChamberIndex(body) {
        k.chamberArea = body.regions[mi].area
        k.chamberDp = body.regions[mi].virialPressure
        if let g = gas, mi < g.chamberPressures.count { k.gasDp = g.chamberPressures[mi] }
    }
    k.nozzleArea0 = abs(PolygonMath.signedArea(of: asset.keyframes.standard, indices: ids))
    k.beyondArea0 = abs(PolygonMath.signedArea(of: asset.keyframes.standard, indices: [kA, lA, lB, kB]))
    k.lamBody = body.edgeLambdas().max() ?? 0
    k.selfInt = body.hasTrueSelfIntersection() ? 1 : 0
    return k
}

func ncAvgKnot(_ xs: [NCKnot]) -> NCKnot {
    guard !xs.isEmpty else { return NCKnot() }
    var o = NCKnot()
    let c = 1.0 / Double(xs.count)
    for x in xs {
        o.rootW += x.rootW * c; o.knotW += x.knotW * c; o.lipW += x.lipW * c
        o.neckAxial += x.neckAxial * c; o.triW += x.triW * c; o.triH += x.triH * c
        o.beyondArea += x.beyondArea * c; o.nozzleArea += x.nozzleArea * c
        o.nozzleTarget += x.nozzleTarget * c; o.sKey += x.sKey * c
        o.c8 += x.c8 * c; o.w4 += x.w4 * c
        o.chamberArea += x.chamberArea * c; o.chamberDp += x.chamberDp * c
        o.nozzleArea0 = x.nozzleArea0; o.beyondArea0 = x.beyondArea0
        o.gasDp += x.gasDp * c; o.lamBody = max(o.lamBody, x.lamBody); o.selfInt = max(o.selfInt, x.selfInt)
    }
    return o
}

struct NCKnotRun { var base = NCKnot(); var held = NCKnot(); var ratio = 1.0 }

func ncPrintKnotRow(name: String, sc: String, tag: String, ratio: Double, m: NCKnot, b: NCKnot) {
    func pct(_ a: Double, _ c: Double) -> Double { c > 1e-15 ? (a / c - 1) * 100 : 0 }
    print(String(format: "%@\t%@\t%@\t%.4f\t%.2f\t%+.1f%%\t%.2f\t%+.1f%%\t%.2f\t%+.1f%%\t%.2f\t%.2f\t%+.1f%%\t%.2f\t%+.1f%%\t%.1f\t%+.1f%%\t%.1f\t%+.1f%%\t%.1f\t%+.1f%%\t%+.3f\t%.2f\t%+.1f%%\t%.2f\t%+.1f%%\t%.0f\t%+.1f%%\t%.0f\t%+.1f%%\t%.2f\t%.0f\t%.3f\t%.3f",
                 name, sc, tag, ratio,
                 m.rootW * 1000, pct(m.rootW, b.rootW),
                 m.knotW * 1000, pct(m.knotW, b.knotW),
                 m.lipW * 1000, pct(m.lipW, b.lipW),
                 m.triW * 1000, m.triW * 900, pct(m.triW, b.triW),
                 m.triH * 1000, pct(m.triH, b.triH),
                 m.beyondArea * 1e6, pct(m.beyondArea, b.beyondArea),
                 m.nozzleArea * 1e6, pct(m.nozzleArea, b.nozzleArea),
                 m.nozzleTarget * 1e6, pct(m.nozzleTarget, b.nozzleTarget),
                 m.sKey,
                 m.c8 * 1000, pct(m.c8, b.c8),
                 m.w4 * 1000, pct(m.w4, b.w4),
                 m.chamberDp, pct(m.chamberDp, b.chamberDp),
                 m.gasDp, pct(m.gasDp, b.gasDp), m.lamBody, m.selfInt,
                 m.nozzleArea0 > 1e-15 ? m.nozzleArea / m.nozzleArea0 : 0,
                 m.beyondArea0 > 1e-15 ? m.beyondArea / m.beyondArea0 : 0))
}

/// 结口扫描：自由态 + 三档挤压（0.95/0.90/0.85），量结口宽、三角区尺寸、颈根宽、结口之后的面积。
func ncKnotScan(shapes: [String], scenarios: [String], targets: [Double], speed: Double, retreat: Bool) {
    print("结口与三角区扫描：自由态与各档挤压；长度 mm，面积 mm²，px 按 900 px/m（决策183）")
    print("形状\t场景\t档\t保持面积比\t颈根宽mm\t颈根宽%\t结口宽mm\t结口宽%\t唇宽mm\t唇宽%\t三角宽差mm\t三角宽差px\t三角宽差%\t三角高mm\t三角高%\t结后面积mm²\t结后面积%\t气嘴区面积mm²\t气嘴区面积%\t气嘴目标面积mm²\t气嘴目标%\ts_key气嘴\t颈长C8mm\t颈长C8%\t颈宽W4mm\t颈宽W4%\t主腔virialPa\tvirial%\t气体dpPa\t气体dp%\t全球最大λ\t自交\t气嘴区÷标准帧\t结后÷标准帧")
    for name in shapes {
        guard let asset = ncLoadAsset(name) else { print("缺少资产\(name)"); continue }
        for sc in scenarios {
            var baseK: NCKnot? = nil
            for t in targets {
                guard let r = ncKnotRun(asset: asset, scenario: sc, target: t, speed: speed, retreat: retreat) else {
                    print("\(name)/\(sc)/\(t)：试验没建起来"); continue
                }
                if baseK == nil {
                    baseK = r.base
                    ncPrintKnotRow(name: name, sc: sc, tag: "自由", ratio: 1.0, m: r.base, b: r.base)
                }
                ncPrintKnotRow(name: name, sc: sc, tag: String(format: "%.2f", t), ratio: r.ratio, m: r.held, b: baseK!)
            }
        }
    }
}

func ncKnotRun(asset: BalloonMeshAsset, scenario: String, target: Double, speed: Double, retreat: Bool) -> NCKnotRun? {
    guard let shapeID = BalloonShape(rawValue: asset.shape) else { return nil }
    var out = NCKnotRun()
    let s = ncSettings(retreat: retreat)
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 20260918))
    let f = ncDisplay.frame
    let empty = ObstacleSnapshot(timestamp: 0, displays: [ncDisplay], windows: [])
    let dt = 1.0 / 60.0
    let count = scenario == "pair" ? 2 : 1
    _ = world.step(realElapsed: dt, obstacles: empty,
                   commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: count)])
    var g = 0
    while world.balloonCount < count && g < 300 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []); g += 1 }
    guard world.balloonCount == count else { return nil }
    let ids = world.allIDs.sorted()
    for _ in 0..<240 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }
    func box(_ id: BalloonID) -> BoardRect { world.body(of: id)!.boundingBox }
    if scenario == "pair" {
        let b0 = box(ids[0])
        world.translate(id: ids[0], by: Vector2(x: f.minX + 0.002 - b0.minX, y: 0))
        world.setVelocity(of: ids[0], .zero)
        for _ in 0..<60 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }
        let a = box(ids[0]), b1 = box(ids[1])
        world.translate(id: ids[1], by: Vector2(x: a.maxX + 0.004 - b1.minX, y: a.minY - b1.minY))
        world.setVelocity(of: ids[1], .zero)
    } else {
        let b0 = box(ids[0])
        let dx = scenario == "side" ? f.minX + 0.002 - b0.minX : f.minX + f.width / 2 - (b0.minX + b0.width / 2)
        world.translate(id: ids[0], by: Vector2(x: dx, y: 0))
        world.setVelocity(of: ids[0], .zero)
    }
    for _ in 0..<180 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }
    let id = ids[0]
    guard let body = world.body(of: id) else { return nil }
    var acc: [NCKnot] = []
    for _ in 0..<60 {
        _ = world.step(realElapsed: dt, obstacles: empty, commands: [])
        acc.append(ncMeasureKnot(body: body, asset: asset, gas: world.gasNetwork(of: id)))
    }
    out.base = ncAvgKnot(acc)
    let baseArea = max(out.base.chamberArea, 1e-18)

    let pushedBox = box(scenario == "pair" ? ids[1] : ids[0])
    var edge = scenario == "top" ? pushedBox.maxY + 0.02 : pushedBox.maxX + 0.02
    let limit = scenario == "top" ? f.minY + 0.010 : f.minX + 0.010
    var previous: BoardRect? = nil
    let maxStep = speed / 60.0
    let kp = 0.05
    let controlFrames = 480, freezeFrames = 150
    var hold: [NCKnot] = []
    for k in 0..<(controlFrames + freezeFrames) {
        let rect = scenario == "top"
            ? BoardRect(x: f.minX, y: edge, width: f.width, height: max(f.maxY - edge, 0.001))
            : BoardRect(x: edge, y: f.minY, width: max(f.maxX - edge, 0.001), height: f.height)
        let v = previous.map { p in scenario == "top" ? Vector2(x: 0, y: (rect.minY - p.minY) * 60)
                                                      : Vector2(x: (rect.minX - p.minX) * 60, y: 0) } ?? Vector2.zero
        let win = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v,
                                 layer: .normal, cornerRadius: 0.0012)
        previous = rect
        _ = world.step(realElapsed: dt,
                       obstacles: ObstacleSnapshot(timestamp: Double(k) / 60.0, displays: [ncDisplay], windows: [win]),
                       commands: [])
        let m = ncMeasureKnot(body: body, asset: asset, gas: world.gasNetwork(of: id))
        let ratio = m.chamberArea / baseArea
        if k >= controlFrames {
            if k >= controlFrames + freezeFrames - 60 { hold.append(m) }
            continue
        }
        let step = max(-maxStep, min(maxStep, kp * (ratio - target)))
        edge -= step
        if edge <= limit { edge = limit }
    }
    if hold.isEmpty { hold = [ncMeasureKnot(body: body, asset: asset, gas: world.gasNetwork(of: id))] }
    out.held = ncAvgKnot(hold)
    out.ratio = out.held.chamberArea / baseArea
    return out
}

// MARK: - 边界姿态下的自激扭动（第三十批第 3 条）

/// 八个落位：四角 bl/br/tl/tr 与四边 l/r/t/b。重力只压得住底边那三个，
/// 其余五个用一块**静止窗口**当搁板把球托在该高度（窗口不动、速度为零，只提供接触）。
/// 搁板是不是必需，看 bl/b/br 三个无窗口的行是不是也在抖。
func ncCornerScan(shapes: [String], spots: [String], orients: [String], seconds: Double) {
    let dt = 1.0 / 60.0
    let settle = 300                       // 5 s 落位
    let frames = Int(seconds * 60)
    print(String(format: "边界姿态扫描：每例落位 %.1f s 后观测 %.1f s（统计取后 2/3）；搁板窗口静止；退避关",
                 Double(settle) / 60, seconds))
    print("形状\t落位\t搁板\t气嘴朝向\t球心速度RMS mm/s\t球心峰速 mm/s\t气嘴尖相对球心振幅RMS mm\t气嘴尖峰峰值 mm\t颈轴角峰峰值°\t颈轴角主周期帧\t整球转角峰峰值°\t球心漂移 mm\t动能均值 µJ\t最大边λ")
    for name in shapes {
        guard let asset = ncLoadAsset(name) else { print("缺少资产\(name)"); continue }
        for spot in spots {
            for o in orients {
                guard let r = ncCornerRun(asset: asset, spot: spot, orient: o, settle: settle, frames: frames, dt: dt) else {
                    print("\(name)/\(spot)/\(o)：没建起来"); continue
                }
                print(r)
            }
        }
    }
}

func ncCornerRun(asset: BalloonMeshAsset, spot: String, orient: String, settle: Int, frames: Int, dt: Double) -> String? {
    guard let shapeID = BalloonShape(rawValue: asset.shape) else { return nil }
    let s = ncSettings(retreat: false)
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 20260918))
    let f = ncDisplay.frame
    let empty = ObstacleSnapshot(timestamp: 0, displays: [ncDisplay], windows: [])
    _ = world.step(realElapsed: dt, obstacles: empty,
                   commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: 1)])
    var g = 0
    while world.balloonCount < 1 && g < 300 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []); g += 1 }
    guard let id = world.allIDs.first, let body = world.body(of: id) else { return nil }
    for _ in 0..<240 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }

    // 姿态：绕自身质心刚体旋转（形状匹配用最佳拟合旋转，刚体转动不改变任何目标）
    let angle: Double
    switch orient {
    case "down": angle = 0
    case "side": angle = -Double.pi / 2
    case "side2": angle = Double.pi / 2
    case "up": angle = Double.pi
    default: angle = 0
    }
    if angle != 0 {
        var c = Vector2.zero
        for p in body.positions { c += p }
        c *= 1.0 / Double(body.vertexCount)
        let cs = cos(angle), sn = sin(angle)
        let rotated = body.positions.map { p -> Vector2 in
            let d = p - c
            return Vector2(x: c.x + cs * d.x - sn * d.y, y: c.y + sn * d.x + cs * d.y)
        }
        body.setPositions(rotated, resetVelocity: true)
        for _ in 0..<60 { _ = world.step(realElapsed: dt, obstacles: empty, commands: []) }
    }

    // 落位：把包围盒摆到指定边界上；非底边的用一块静止窗口当搁板
    let bb = body.boundingBox
    let eps = 0.002
    var shelfTop: Double? = nil
    var dx = 0.0, dy = 0.0
    switch spot {
    case "bl": dx = f.minX + eps - bb.minX; dy = f.minY + eps - bb.minY
    case "b":  dx = f.minX + f.width / 2 - (bb.minX + bb.width / 2); dy = f.minY + eps - bb.minY
    case "br": dx = f.maxX - eps - bb.maxX; dy = f.minY + eps - bb.minY
    case "l":  dx = f.minX + eps - bb.minX; dy = f.minY + f.height * 0.35 - bb.minY; shelfTop = f.minY + f.height * 0.35
    case "r":  dx = f.maxX - eps - bb.maxX; dy = f.minY + f.height * 0.35 - bb.minY; shelfTop = f.minY + f.height * 0.35
    case "tl": dx = f.minX + eps - bb.minX; dy = f.maxY - eps - bb.maxY; shelfTop = f.maxY - eps - bb.height
    case "t":  dx = f.minX + f.width / 2 - (bb.minX + bb.width / 2); dy = f.maxY - eps - bb.maxY; shelfTop = f.maxY - eps - bb.height
    case "tr": dx = f.maxX - eps - bb.maxX; dy = f.maxY - eps - bb.maxY; shelfTop = f.maxY - eps - bb.height
    default: return nil
    }
    world.translate(id: id, by: Vector2(x: dx, y: dy))
    world.setVelocity(of: id, .zero)
    var obstacles = empty
    if let top = shelfTop {
        let shelf = WindowObstacle(id: 800, frame: BoardRect(x: f.minX, y: f.minY, width: f.width, height: max(top - f.minY, 0.001)),
                                   previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
        obstacles = ObstacleSnapshot(timestamp: 0, displays: [ncDisplay], windows: [shelf])
    }
    for _ in 0..<settle { _ = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }

    let ids6 = asset.nozzle.vertices
    let lA = asset.nozzle.lips[0], lB = asset.nozzle.lips[1]
    let rootA = ids6[0], rootB = ids6[5]
    var centroids: [Vector2] = [], tipRel: [Vector2] = [], neckAngle: [Double] = [], bodyAngle: [Double] = []
    var energy = 0.0, lamMax = 0.0
    let goal = asset.keyframes.standard
    for _ in 0..<frames {
        _ = world.step(realElapsed: dt, obstacles: obstacles, commands: [])
        var c = Vector2.zero
        for p in body.positions { c += p }
        c *= 1.0 / Double(body.vertexCount)
        centroids.append(c)
        let lipMid = (body.positions[lA] + body.positions[lB]) * 0.5
        let rootMid = (body.positions[rootA] + body.positions[rootB]) * 0.5
        tipRel.append(lipMid - c)
        let ax = lipMid - rootMid
        neckAngle.append(atan2(ax.y, ax.x) * 180 / Double.pi)
        // 整球最佳拟合转角
        var cg = Vector2.zero
        for p in goal { cg += p }
        cg *= 1.0 / Double(goal.count)
        var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
        for i in 0..<body.vertexCount {
            let p = body.positions[i] - c, q = goal[i] - cg
            a11 += p.x * q.x; a12 += p.x * q.y; a21 += p.y * q.x; a22 += p.y * q.y
        }
        bodyAngle.append(atan2(a21 - a12, a11 + a22) * 180 / Double.pi)
        energy += body.kineticEnergy()
        lamMax = max(lamMax, body.edgeLambdas().max() ?? 0)
    }
    // 统计只取后 2/3（前 1/3 留给落位后的余振）
    let s0 = frames / 3
    func ppAngle(_ xs: [Double]) -> Double {
        let seg = Array(xs[s0...])
        return (seg.max() ?? 0) - (seg.min() ?? 0)
    }
    var vsum = 0.0, vmax = 0.0
    for k in (s0 + 1)..<frames {
        let v = centroids[k].distance(to: centroids[k - 1]) / dt
        vsum += v * v; vmax = max(vmax, v)
    }
    let vrms = (vsum / Double(max(frames - s0 - 1, 1))).squareRoot()
    var tm = Vector2.zero
    for k in s0..<frames { tm += tipRel[k] }
    tm *= 1.0 / Double(frames - s0)
    var trms = 0.0, tpp = 0.0
    for k in s0..<frames {
        let d = (tipRel[k] - tm).length
        trms += d * d; tpp = max(tpp, d)
    }
    trms = (trms / Double(frames - s0)).squareRoot()
    // 主周期：对去均值的颈轴角序列做自相关，取第一个正峰
    let seg = Array(neckAngle[s0...])
    let mean = seg.reduce(0, +) / Double(seg.count)
    let x = seg.map { $0 - mean }
    var bestLag = 0, bestVal = -Double.infinity
    let maxLag = min(240, x.count / 2)
    if maxLag > 4 {
        for lag in 3...maxLag {
            var acc = 0.0
            for i in 0..<(x.count - lag) { acc += x[i] * x[i + lag] }
            acc /= Double(x.count - lag)
            if acc > bestVal { bestVal = acc; bestLag = lag }
        }
    }
    let drift = centroids[frames - 1].distance(to: centroids[s0])
    return String(format: "%@\t%@\t%@\t%@\t%.3f\t%.3f\t%.4f\t%.4f\t%.3f\t%d\t%.3f\t%.2f\t%.3f\t%.3f",
                  asset.shape, spot, shelfTop == nil ? "无" : "有", orient,
                  vrms * 1000, vmax * 1000, trms * 1000, tpp * 1000,
                  ppAngle(neckAngle), bestLag, ppAngle(bodyAngle), drift * 1000,
                  energy / Double(frames) * 1e6, lamMax)
}

ncMain()
