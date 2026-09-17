import Foundation

// 颈部纵向伸长诊断（队列「颈部除横向鼓起外还要纵向伸长」；需求方2026-09-17 在0.9.0上报
// 「外力挤压气球时观测不到脖颈伸长的表现」）。
//
// 这个工具**只量不改**：把「颈有多长」「气嘴区被施加多大压差」「它的λ与封顶值」分开逐帧读出来，
// 用来分清三种可能的成因——(a)几何上没有可伸长的对象、(b)压差没上去、(c)压差上去了但λ被封顶锁住。
// 全部离屏：只跑`PhysicsWorld`，不开窗口、不出图、不碰`.app`。
//
// 用法（在仓库根目录跑，资产按相对路径`Resources/meshes`找）：
//   python3 scripts/dev/amalgamate.py --harness scripts/dev/neck_main.swift -o /tmp/neck.swift
//   swiftc -O /tmp/neck.swift -o /tmp/neck
//   /tmp/neck --shape round,heart --force 5 --amps 20,40,60 --grab   # 产品手势（按压总连着抓取）
//   /tmp/neck --shape round,heart --force 5 --amps 40 --grab --wall  # 顶在墙上：鼠标能造出的最强挤压
//   /tmp/neck --shape round --force 0,0.5,1,2,3,5,7.5 --amps 40      # 力度扫描（不加--grab是纯挤压）
//   /tmp/neck --trace --shape round --amps 40 --force 5              # 逐帧跟踪
//   /tmp/neck --dump  --shape round --amps 40 --force 5              # 打出颈附近顶点与最大λ的边
//   /tmp/neck --uncap --shape round --amps 40 --force 5              # A/B：放开气嘴λ封顶（判定成因c）
//   /tmp/neck --normalpress ...          # 换成被标定过的法向按压档（决策152）
//   /tmp/neck --keyframes                # 只读资产：三帧关键形态里颈的几何（伸长的几何上限）
//   /tmp/neck --gain                     # 只读：设计里的「压差 → λ → s_key → 目标颈长」传递函数
//   /tmp/neck --extend                   # 只读：把气嘴区扩到整条颈能换来多少伸长（评估队列原定改法）
//
// 「纵向长度」的口径见`NeckSample`：沿颈自己的中线量，对整只球的转动与颈自身的倾倒都免疫。

func neckLoadAsset(_ shape: String) -> BalloonMeshAsset? {
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? BalloonMeshAsset.load(data)
}

/// 一帧的读数。长度单位一律米，压强Pa；打印时再换成mm。
///
/// **口径注意（第一版踩过的坑）**：一开始把「纵向长度」写成「气嘴顶点在`nozzle.axis`上的投影跨度」，
/// 结果读数被**颈的倾倒**主导——气嘴只有6 mm长、17 mm宽，颈一歪，投影跨度就从6 mm跳到17 mm，
/// 看着像「伸长了180%」，其实一点没长。改成沿颈自己的中线量：
/// 气嘴长 = 唇中点到颈根中点的直线距离，颈长 = 沿各站中点连成的折线长度，两者都与倾倒无关。
struct NeckSample {
    var axialSpan = 0.0        // 气嘴区自身长度：唇中点到颈根中点（顶点93与2）的距离
    var lateralSpan = 0.0      // 气嘴区垂直于自身中线的跨度
    var lengths: [Double] = [] // C_j：沿中线从唇走到第j站的折线长度，与`neckStations`同序
    var widths: [Double] = []  // 第j站的宽度（两个顶点的距离）
    var chamberPressure = 0.0  // 主腔平衡压差（气嘴区施加压差的来源）
    var chamberArea = 0.0
    var chamberAreaRatio = 0.0
    var chamberTargetRatio = 0.0
    var nozzleImposed = 0.0
    var nozzleArea = 0.0
    var nozzleAreaRatio = 0.0     // 面积 / 标准面积
    var nozzleTargetRatio = 0.0   // 目标面积 / 标准面积
    var lambdaStd = 0.0
    var lambdaTarget = 0.0     // √(目标面积 / A_defl)，即逐边真正被要求的λ
    var lambdaArea = 0.0       // √(当前面积 / A_defl)
    var lambdaUncapped = 0.0   // 同一施加压差下**不封顶**求出来的λ
    var lambdaCap = 0.0
    var nozzleEdgeLambdaMax = 0.0
    var bodyEdgeLambdaMax = 0.0   // 整只球的最大边λ：超过law.lambdaMax说明这一档已经把网格压坏，读数不可信
    var sKeyNozzle = 0.0
    var sKeyChamber = 0.0
    var bodyWidth = 0.0        // 沿挤压方向的主体宽度
    var angleDeg = 0.0         // 整只球相对资产标准形态转了多少
}

/// 沿轴的站位编号j（0是唇、1是结、2是气嘴角点即颈根，≥3已经在主腔上）。
let neckStations = [1, 2, 3, 4, 5, 6, 7, 8]

/// 颈的几何（对整只球的平移、转动、以及颈自身的倾倒都免疫）：
/// - `nozzleLength`：气嘴区自身长度，唇中点到颈根中点（`nozzle.vertices`两端那一站）的距离
/// - `nozzleWidth`：气嘴6个顶点垂直于自身中线的跨度（队列说「横向鼓起已符合预期」的就是这一项）
/// - `lengths[k]`：沿中线从唇走到`neckStations[k]`站的**折线**长度
/// - `widths[k]`：该站两个顶点的距离
func neckGeometry(positions: [Vector2], asset: BalloonMeshAsset)
    -> (nozzleLength: Double, nozzleWidth: Double, lengths: [Double], widths: [Double]) {
    let n = positions.count
    let lipA = asset.nozzle.lips[0], lipB = asset.nozzle.lips[1]
    func station(_ j: Int) -> (a: Int, b: Int) { (positiveModulo(lipA - j, n), positiveModulo(lipB + j, n)) }
    func mid(_ j: Int) -> Vector2 {
        let s = station(j)
        return (positions[s.a] + positions[s.b]) * 0.5
    }
    let lipMid = mid(0)
    let rootMid = mid(2)   // 顶点93与2：气嘴区顶点表的两端，也就是颈根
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
    for j in 1...(neckStations.max() ?? 1) {
        let m = mid(j)
        run += prev.distance(to: m)
        prev = m
        if neckStations.contains(j) {
            lengths.append(run)
            let s = station(j)
            widths.append(positions[s.a].distance(to: positions[s.b]))
        }
    }
    return (nozzleLength, hi - lo, lengths, widths)
}

func neckMeasure(_ body: SoftBalloon, gas: GasNetwork, asset: BalloonMeshAsset,
                 law: LatexLaw, tensionScale: Double) -> NeckSample {
    var out = NeckSample()
    let n = body.vertexCount
    let goal = asset.keyframes.standard
    guard goal.count == n, n > 4 else { return out }
    // 最佳拟合旋转（与press的keyframeDeviation同口径）：R把资产标准形态转进当前姿态
    var cp = Vector2.zero, cg = Vector2.zero
    for i in 0..<n { cp += body.positions[i]; cg += goal[i] }
    cp *= 1.0 / Double(n); cg *= 1.0 / Double(n)
    var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
    for i in 0..<n {
        let p = body.positions[i] - cp, q = goal[i] - cg
        a11 += p.x * q.x; a12 += p.x * q.y; a21 += p.y * q.x; a22 += p.y * q.y
    }
    let ang = atan2(a21 - a12, a11 + a22)
    let cs = cos(ang), sn = sin(ang)
    let ax0 = asset.nozzle.axis.normalized(or: Vector2(x: 0, y: -1))
    // 转角本身要报（挤压必然让球转一点，读者得知道有多少），挤压方向也要跟着转：
    // 长度不再用这个坐标系量（改走中线，见`NeckSample`），但「沿挤压方向的主体宽度」要用。
    let axis = Vector2(x: cs * ax0.x - sn * ax0.y, y: sn * ax0.x + cs * ax0.y)
    let side = Vector2(x: -axis.y, y: axis.x)
    out.angleDeg = ang * 180 / Double.pi
    let g = neckGeometry(positions: body.positions, asset: asset)
    out.axialSpan = g.nozzleLength
    out.lateralSpan = g.nozzleWidth
    out.lengths = g.lengths
    out.widths = g.widths

    out.bodyWidth = body.projectedWidth(along: side)
    out.bodyEdgeLambdaMax = body.edgeLambdas().max() ?? 0

    // 区域读数。气嘴区是**喉道**：按设计它不记气体（GasNetwork.syncRegions把喉道的moles钉成0），
    // 尺寸完全由「所连腔的平衡压差 → λ(dp) → 目标面积」决定，所以「气有没有流进气嘴」要看施加压差，不是看摩尔数。
    let nozzleName = asset.nozzle.regionName
    for (ri, r) in body.regions.enumerated() {
        if r.name == nozzleName {
            out.nozzleImposed = r.imposedPressure
            out.nozzleArea = r.area
            out.nozzleAreaRatio = r.area / max(r.standardArea, 1e-18)
            let target = r.targetArea ?? r.standardArea
            out.nozzleTargetRatio = target / max(r.standardArea, 1e-18)
            out.lambdaStd = r.lambdaStd
            out.lambdaTarget = (max(target, 0) / max(r.deflatedArea, 1e-18)).squareRoot()
            out.lambdaArea = (max(r.area, 0) / max(r.deflatedArea, 1e-18)).squareRoot()
            out.lambdaUncapped = r.lambda(atPressure: r.imposedPressure, law: law,
                                          tensionScale: tensionScale, applyCap: false)
            out.lambdaCap = r.lambdaCap
            if let kf = body.keyframeSet, ri < kf.areaTables.count, kf.areaTables[ri].count >= 2 {
                out.sKeyNozzle = KeyframeSet.shapeParameter(table: kf.areaTables[ri],
                                                            area: max(target, r.deflatedArea))
            }
            let lam = body.edgeLambdas()
            for e in 0..<min(lam.count, body.edgeOwner.count) where body.edgeOwner[e] == ri {
                out.nozzleEdgeLambdaMax = max(out.nozzleEdgeLambdaMax, lam[e])
            }
        } else if !r.isThroat && out.chamberArea == 0 {
            out.chamberPressure = ri < gas.chamberPressures.count ? gas.chamberPressures[ri] : 0
            out.chamberArea = r.area
            out.chamberAreaRatio = r.area / max(r.standardArea, 1e-18)
            out.chamberTargetRatio = (r.targetArea ?? r.standardArea) / max(r.standardArea, 1e-18)
            if let kf = body.keyframeSet, ri < kf.areaTables.count, kf.areaTables[ri].count >= 2 {
                out.sKeyChamber = KeyframeSet.shapeParameter(
                    table: kf.areaTables[ri], area: max(r.targetArea ?? r.area, r.deflatedArea))
            }
        }
    }
    return out
}

/// 把颈附近的顶点在「颈自己的坐标系」里打出来（原点唇中点，+y沿颈根到唇），
/// 并列出最大λ的几条边及其所属区域。用来核对读数到底对应什么形状，别拿一个已经压坏的网格算百分比。
func neckDump(_ body: SoftBalloon, asset: BalloonMeshAsset, label: String) {
    let n = body.vertexCount
    let lipA = asset.nozzle.lips[0], lipB = asset.nozzle.lips[1]
    func station(_ j: Int) -> (a: Int, b: Int) { (positiveModulo(lipA - j, n), positiveModulo(lipB + j, n)) }
    let lipMid = (body.positions[lipA] + body.positions[lipB]) * 0.5
    let s2 = station(2)
    let rootMid = (body.positions[s2.a] + body.positions[s2.b]) * 0.5
    let up = (lipMid - rootMid).normalized(or: Vector2(x: 0, y: 1))
    let right = Vector2(x: up.y, y: -up.x)
    print("---- \(label)：颈局部坐标（原点唇中点，+y朝唇，mm）")
    print("  站j\t顶点A\txA\tyA\t顶点B\txB\tyB\t宽")
    for j in 0...8 {
        let s = station(j)
        let a = body.positions[s.a] - lipMid, b = body.positions[s.b] - lipMid
        print(String(format: "  %d\t%d\t%7.2f\t%7.2f\t%d\t%7.2f\t%7.2f\t%7.2f", j,
                     s.a, a.dot(right) * 1000, a.dot(up) * 1000,
                     s.b, b.dot(right) * 1000, b.dot(up) * 1000,
                     body.positions[s.a].distance(to: body.positions[s.b]) * 1000))
    }
    let lam = body.edgeLambdas()
    var order = Array(0..<lam.count)
    order.sort { lam[$0] > lam[$1] }
    var line = "  最大λ的边："
    for e in order.prefix(6) {
        let ri = e < body.edgeOwner.count ? body.edgeOwner[e] : -1
        line += String(format: " [边%d %@ λ=%.2f]", e, ri >= 0 ? body.regions[ri].name : "-", lam[e])
    }
    print(line)
}

/// 一次挤压试验的结果。
struct NeckRun {
    var base = NeckSample()
    var pressed = NeckSample()
    var peakAxialSpan = 0.0
    var peakLengths: [Double] = []
    var peakChamberPressure = 0.0
    var peakBodyLambda = 0.0
    var indent = 0.0        // 主体沿挤压方向的宽度减少量（正值 = 被压扁）
    var peakIndent = 0.0
}

/// 标准充气稳定后从侧面挤压。挤压方向垂直于气嘴轴（「挤主体的腰」），
/// 幅度由光标向内推进的距离给定：`cursorPull`风格下球皮追上光标后外力自然归零，所以幅度可控。
func neckPress(asset: BalloonMeshAsset, amplitude: Double, newtons: Double,
               rampFrames: Int = 90, holdFrames: Int = 330, trace: Bool = false,
               uncap: Bool = false, grab: Bool = false, dump: Bool = false,
               normalPress: Bool = false, wall: Bool = false) -> NeckRun? {
    guard let shapeID = BalloonShape(rawValue: asset.shape) else { return nil }
    var out = NeckRun()
    // 板子放大到4 m见方：挤压会让球皮鼓向别处，不能让墙参与进来
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))
    var s = PhysicsSettings()
    // `.normalPress`是按压力法则**被标定**的那一档（决策152：5 N对19.89 mm），力度与光标无关，
    // 所以它答的是「多大的力压出多深」；`.cursorPull`是产品当前的手势风格，光标走多远就压多深，
    // 答的是「压这么深时颈怎么样」。两档都跑，结论才不依赖手势口径。
    s.surfaceGestureStyle = normalPress ? .normalPress : .cursorPull
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.gravity = 0
    s.surfaceForceNewtons = newtons
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let dt = 1.0 / 60.0
    var snap = world.step(realElapsed: dt, obstacles: obstacles,
                          commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: 1)])
    var guardCount = 0
    while snap.balloons.isEmpty && guardCount < 120 {
        snap = world.step(realElapsed: dt, obstacles: obstacles, commands: [])
        guardCount += 1
    }
    guard let id = snap.balloons.last?.id, let body0 = world.body(of: id), let gas = world.gasNetwork(of: id) else { return nil }
    world.translate(id: id, by: Vector2(x: 2, y: 2) - body0.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<240 { _ = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
    let law = s.latex.law
    let tensionScale = SoftnessMapping.tensionScale(s.softness)
    if uncap {
        // A/B（判定成因c）：只放开气嘴区的λ封顶，别的一概不动
        for r in world.body(of: id)!.regions where r.name == asset.nozzle.regionName { r.lambdaCap = .infinity }
    }
    func sample() -> NeckSample {
        neckMeasure(world.body(of: id)!, gas: gas, asset: asset, law: law, tensionScale: tensionScale)
    }
    // 基线：再跑60帧取平均（静置仍有微小残余运动）
    var acc: [NeckSample] = []
    for _ in 0..<60 {
        _ = world.step(realElapsed: dt, obstacles: obstacles, commands: [])
        acc.append(sample())
    }
    out.base = neckAverage(acc)
    if dump { neckDump(world.body(of: id)!, asset: asset, label: "\(asset.shape) 基线") }

    // 受力点：主体上沿挤压方向最外的那个顶点（避开气嘴自己的6个顶点），光标从那里向内推进
    let b = world.body(of: id)!
    let ax0 = asset.nozzle.axis.normalized(or: Vector2(x: 0, y: -1))
    // 姿态：出生后只做过平移，所以挤压方向可以直接用资产坐标系的轴；
    // 挤压过程中整只球会转一点，那部分由`neckMeasure`每帧重新拟合旋转来扣掉
    let side = Vector2(x: -ax0.y, y: ax0.x)
    let centroid = b.centroid
    let nozzleSet = Set(asset.nozzle.vertices)
    var probe = -1, bestDot = -Double.infinity
    for i in 0..<b.vertexCount where !nozzleSet.contains(i) {
        let d = (b.positions[i] - centroid).dot(side)
        if d > bestDot { bestDot = d; probe = i }
    }
    guard probe >= 0 else { return nil }
    // `--wall`：先把球贴到左边界上，再从右侧朝墙按。产品的鼠标按压总是连着弹簧抓取
    // （`InputRouter.swift:157`），球会跟着光标跑掉、压不到气；顶在墙上才是鼠标能造出的最强挤压。
    if wall {
        var minX = Double.infinity
        for i in 0..<b.vertexCount { minX = min(minX, b.positions[i].x) }
        world.translate(id: id, by: Vector2(x: display.frame.minX + 0.001 - minX, y: 0))
        world.setVelocity(of: id, .zero)
        for _ in 0..<120 { _ = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        var reacc: [NeckSample] = []
        for _ in 0..<60 {
            _ = world.step(realElapsed: dt, obstacles: obstacles, commands: [])
            reacc.append(sample())
        }
        out.base = neckAverage(reacc)
    }
    let start = world.body(of: id)!.positions[probe] + side * 0.005

    var commands: [WorldCommand] = grab
        ? [.grabBegin(id: id, worldPoint: start), .surfaceForceBegin(id: id, worldPoint: start, mode: .press, boosted: false)]
        : [.surfaceForceBegin(id: id, worldPoint: start, mode: .press, boosted: false)]
    out.peakLengths = [Double](repeating: 0, count: neckStations.count)
    var tail: [NeckSample] = []
    let frames = rampFrames + holdFrames
    if trace {
        print("帧\t内陷mm\t气嘴轴向mm\t气嘴横向mm\tL1mm\tL2mm\tL4mm\t主腔压Pa\t气嘴压Pa\tλ目标\tλ无顶\tλ顶\ts_key气嘴\t转角°\t球最大λ")
    }
    for f in 0..<frames {
        let t = min(Double(f + 1) / Double(rampFrames), 1.0)
        let cursor = start - side * (amplitude * t)
        var step = commands
        if f > 0 {
            step = grab ? [.grabMove(worldPoint: cursor), .surfaceForceMove(worldPoint: cursor)]
                        : [.surfaceForceMove(worldPoint: cursor)]
        }
        _ = world.step(realElapsed: dt, obstacles: obstacles, commands: step)
        commands = []
        let m = sample()
        out.peakAxialSpan = max(out.peakAxialSpan, m.axialSpan)
        out.peakChamberPressure = max(out.peakChamberPressure, m.chamberPressure)
        out.peakBodyLambda = max(out.peakBodyLambda, m.bodyEdgeLambdaMax)
        out.peakIndent = max(out.peakIndent, out.base.bodyWidth - m.bodyWidth)
        for (k, v) in m.lengths.enumerated() { out.peakLengths[k] = max(out.peakLengths[k], v) }
        if f >= frames - 60 { tail.append(m) }
        if trace && (f % 15 == 14 || f == 0) {
            print(String(format: "%d\t%.1f\t%.3f\t%.3f\t%.2f\t%.2f\t%.2f\t%.0f\t%.0f\t%.3f\t%.3f\t%.3f\t%.3f\t%+.1f\t%.2f",
                         f + 1, (out.base.bodyWidth - m.bodyWidth) * 1000, m.axialSpan * 1000, m.lateralSpan * 1000,
                         m.lengths[0] * 1000, m.lengths[1] * 1000, m.lengths[3] * 1000,
                         m.chamberPressure, m.nozzleImposed, m.lambdaTarget, m.lambdaUncapped, m.lambdaCap,
                         m.sKeyNozzle, m.angleDeg, m.bodyEdgeLambdaMax))
        }
    }
    out.pressed = neckAverage(tail)
    out.indent = out.base.bodyWidth - out.pressed.bodyWidth
    if dump {
        neckDump(world.body(of: id)!, asset: asset,
                 label: String(format: "%@ 挤压%.0f mm末态", asset.shape, amplitude * 1000))
    }
    return out
}

func neckAverage(_ xs: [NeckSample]) -> NeckSample {
    guard !xs.isEmpty else { return NeckSample() }
    var o = NeckSample()
    let k = 1.0 / Double(xs.count)
    o.lengths = [Double](repeating: 0, count: xs[0].lengths.count)
    o.widths = [Double](repeating: 0, count: xs[0].widths.count)
    for x in xs {
        o.axialSpan += x.axialSpan * k
        o.lateralSpan += x.lateralSpan * k
        for (i, v) in x.lengths.enumerated() { o.lengths[i] += v * k }
        for (i, v) in x.widths.enumerated() { o.widths[i] += v * k }
        o.chamberPressure += x.chamberPressure * k
        o.chamberArea += x.chamberArea * k
        o.chamberAreaRatio += x.chamberAreaRatio * k
        o.chamberTargetRatio += x.chamberTargetRatio * k
        o.nozzleImposed += x.nozzleImposed * k
        o.nozzleArea += x.nozzleArea * k
        o.nozzleAreaRatio += x.nozzleAreaRatio * k
        o.nozzleTargetRatio += x.nozzleTargetRatio * k
        o.lambdaStd += x.lambdaStd * k
        o.lambdaTarget += x.lambdaTarget * k
        o.lambdaArea += x.lambdaArea * k
        o.lambdaUncapped += x.lambdaUncapped * k
        o.lambdaCap += x.lambdaCap * k
        o.nozzleEdgeLambdaMax += x.nozzleEdgeLambdaMax * k
        o.bodyEdgeLambdaMax += x.bodyEdgeLambdaMax * k
        o.sKeyNozzle += x.sKeyNozzle * k
        o.sKeyChamber += x.sKeyChamber * k
        o.bodyWidth += x.bodyWidth * k
        o.angleDeg += x.angleDeg * k
    }
    return o
}

/// 只读资产：三帧关键形态里颈的几何。这是「颈最多能长多长」的上限——
/// 形状匹配的目标就是按s_key在这三帧之间插值，s_key到1就是`max`那一帧，再高的压差也不会更长。
func neckKeyframeCeiling(_ names: [String]) {
    for name in names {
        guard let asset = neckLoadAsset(name) else { print("缺少资产\(name)"); continue }
        let n = asset.vertexCount
        func report(_ label: String, _ P: [Vector2]) {
            guard P.count == n else { print("  \(label)：顶点数不符"); return }
            let g = neckGeometry(positions: P, asset: asset)
            var line = "  \(asset.shape) \(label)\t"
            line += String(format: "气嘴长%6.2f 宽%6.2f", g.nozzleLength * 1000, g.nozzleWidth * 1000)
            for (k, j) in neckStations.enumerated() where [1, 2, 4, 6, 8].contains(j) {
                line += String(format: "  C%d=%6.2f", j, g.lengths[k] * 1000)
            }
            for (k, j) in neckStations.enumerated() where [1, 2, 4, 6, 8].contains(j) {
                line += String(format: "  W%d=%6.2f", j, g.widths[k] * 1000)
            }
            print(line)
        }
        print("===== \(name)：气嘴区顶点\(asset.nozzle.vertices)，腔\(asset.chambers.map { $0.name })，喉道\(asset.throats.map { $0.name })")
        report("未充气", asset.keyframes.deflated)
        report("标准", asset.keyframes.standard)
        report("极限", asset.keyframes.max)
        // 整只球的尺度比（外接半径）：颈的伸长要扣掉它才是「相对主体的伸长」
        func extent(_ P: [Vector2]) -> Double {
            var c = Vector2.zero
            for p in P { c += p }
            c *= 1.0 / Double(P.count)
            var r = 0.0
            for p in P { r = max(r, (p - c).length) }
            return r
        }
        let es = extent(asset.keyframes.standard), em = extent(asset.keyframes.max)
        print(String(format: "  整只球外接半径 标准%.1f mm → 极限%.1f mm（×%.3f）：颈的比值要与这个数比才算「相对伸长」",
                     es * 1000, em * 1000, em / es))
    }
}

/// 设计里的「压差 → 颈长」传递函数（不跑动力学，直接沿用运行期同一串公式）：
/// 施加压差dp → `Region.lambda(atPressure:)` → 目标面积A_defl·λ² → 面积表反查s_key →
/// 形状匹配目标形状 = 三帧关键形态在s_key处的插值 → 量这个目标形状的颈长。
/// 这条曲线回答的是「就算压差上去了，颈按设计能长多少」，与外力大小无关。
func neckGain(_ names: [String]) {
    for name in names {
        guard let asset = neckLoadAsset(name), let shapeID = BalloonShape(rawValue: asset.shape) else {
            print("缺少资产\(name)"); continue
        }
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let dt = 1.0 / 60.0
        var snap = world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.registerMesh(asset), .addBalloon(shape: shapeID, color: .ice, count: 1)])
        var k = 0
        while snap.balloons.isEmpty && k < 120 { snap = world.step(realElapsed: dt, obstacles: obstacles, commands: []); k += 1 }
        guard let id = snap.balloons.last?.id, let body = world.body(of: id), let gas = world.gasNetwork(of: id) else { continue }
        for _ in 0..<240 { _ = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        let law = s.latex.law
        let tensionScale = SoftnessMapping.tensionScale(s.softness)
        guard let ri = body.regions.firstIndex(where: { $0.name == asset.nozzle.regionName }),
              let kf = body.keyframeSet, ri < kf.areaTables.count else { continue }
        let r = body.regions[ri]
        let pStd = gas.chamberPressures.max() ?? 0
        let baseGeom = neckGeometry(positions: asset.keyframes.standard, asset: asset)
        print("===== \(name)：标准状态主腔压差\(Int(pStd)) Pa，气嘴λ_std=\(String(format: "%.3f", r.lambdaStd))，λ封顶=\(String(format: "%.3f", r.lambdaCap))")
        print("  dp倍数\tdp_Pa\tλ无封顶\tλ封顶后\ts_key\t目标气嘴长mm\t比标准\t目标C8mm\t比标准")
        for mult in [1.0, 1.1, 1.25, 1.5, 2.0, 3.0, 4.0, 6.0, 8.0, 12.0] {
            let dp = pStd * mult
            let raw = r.lambda(atPressure: dp, law: law, tensionScale: tensionScale, applyCap: false)
            let capped = min(raw, r.lambdaCap)
            let area = r.deflatedArea * capped * capped
            let sKey = KeyframeSet.shapeParameter(table: kf.areaTables[ri], area: max(area, r.deflatedArea))
            let goal = (0..<body.vertexCount).map { kf.position($0, s: sKey) }
            let g = neckGeometry(positions: goal, asset: asset)
            print(String(format: "  %.2f×\t%.0f\t%.3f\t%.3f\t%+.3f\t%.2f\t\t%+.1f%%\t%.2f\t\t%+.1f%%",
                         mult, dp, raw, capped, sKey, g.nozzleLength * 1000,
                         (g.nozzleLength / baseGeom.nozzleLength - 1) * 100,
                         g.lengths[7] * 1000, (g.lengths[7] / baseGeom.lengths[7] - 1) * 100))
        }
        print("  注：C8那一列几乎不随dp动，因为它量的是**主腔**那一段颈；主腔的目标形状由主腔自己的s_key决定，")
        print("  与气嘴区的dp无关（挤压时主腔面积几乎守恒，它的s_key只动0.001）。")
    }
}

/// 评估队列里原先记的改法：「把气嘴区扩到覆盖整条颈」。**只读资产，不跑物理、不重算资产**。
///
/// 照运行期的同一串定义算：把气嘴区假设成覆盖到第j站（顶点`95-j…95,0…j`，弦封口），
/// 于是A_std与膜长ℓ_std由资产标准形态直接得出；λ_std按`Region.lambdaAtStandardPressure`
/// 反推（气嘴开着`derivesLambdaStdFromThickness`，厚度取1.0，`MeshInstantiation.nozzleThicknessDefault`）；
/// 再按`Region.lambda(atPressure:)`同一条dp_mem(λ) = T(λ)·t·k0/λ求给定压差下的λ。
/// 区域按未充气参考几何均匀缩放，所以长度比就是λ/λ_std。
func neckExtend(_ names: [String]) {
    for name in names {
        guard let asset = neckLoadAsset(name) else { print("缺少资产\(name)"); continue }
        let law = PhysicsSettings().latex.law
        let P = asset.keyframes.standard
        let n = asset.vertexCount
        let lipA = asset.nozzle.lips[0], lipB = asset.nozzle.lips[1]
        // 标准状态主腔压差：用主腔自己的λ_std按同一条膜压公式算，与`GasNetwork`构造时一致
        guard let c0 = asset.chambers.max(by: { $0.vertexIDs.count < $1.vertexIDs.count }) else { continue }
        let aC = PolygonMath.signedArea(of: P, indices: c0.vertexIDs)
        var lC = 0.0
        for k in 0..<c0.vertexIDs.count {
            lC += P[c0.vertexIDs[k]].distance(to: P[c0.vertexIDs[(k + 1) % c0.vertexIDs.count]])
        }
        let lamC = c0.lambdaStd
        let dpStd = law.tension(lamC) * lC / aC
        print("===== \(name)：主腔λ_std=\(String(format: "%.3f", lamC))，由它算出的标准压差\(Int(dpStd)) Pa")
        print("  覆盖到第j站\t区域长mm\tA_std_mm²\t膜长mm\tλ_std\tλ(1.07×dp)\t长度比\t伸长mm\tλ(3×dp)\t长度比\t伸长mm")
        for j in 2...8 {
            var ids: [Int] = []
            for k in stride(from: j, through: 0, by: -1) { ids.append(positiveModulo(lipA - k, n)) }
            for k in 0...j { ids.append(positiveModulo(lipB + k, n)) }
            let a = PolygonMath.signedArea(of: P, indices: ids)
            guard a > 0 else { print("  j=\(j)：多边形不是逆时针，跳过"); continue }
            var l = 0.0
            for k in 0..<(ids.count - 1) { l += P[ids[k]].distance(to: P[ids[k + 1]]) }
            // λ_std：T(λ) = dp_std·A_std/ℓ_std（厚度1.0），二分
            let target = dpStd * a / l
            var lo = 1.0, hi = law.lambdaMax * 0.98
            if law.tension(hi) > target {
                for _ in 0..<60 {
                    let mid = 0.5 * (lo + hi)
                    if law.tension(mid) < target { lo = mid } else { hi = mid }
                }
            }
            let lamStd = 0.5 * (lo + hi)
            // k0 = λ_std·ℓ_std/A_std（等价于ℓ0/A_defl），dp_mem(λ) = T(λ)·k0/λ；取上升分支第一个根
            let k0 = lamStd * l / a
            func dpMem(_ lam: Double) -> Double { lam > 1.0 ? law.tension(lam) * k0 / lam : 0.0 }
            func lambdaAt(_ dp: Double) -> Double {
                var lo = 1.0 + 1e-9, hi = law.lambdaMax * 0.98
                if dpMem(hi) < dp { return hi }
                for _ in 0..<80 {
                    let mid = 0.5 * (lo + hi)
                    if dpMem(mid) < dp { lo = mid } else { hi = mid }
                }
                return 0.5 * (lo + hi)
            }
            let g = neckGeometry(positions: P, asset: asset)
            // 这个假设区域自身的长度：唇中点到第j站中点的中线长度
            let own = j <= 8 ? g.lengths[min(j - 1, g.lengths.count - 1)] : g.lengths.last!
            let lam107 = lambdaAt(dpStd * 1.07), lam3 = lambdaAt(dpStd * 3.0)
            print(String(format: "  j=%d\t\t%7.2f\t%9.1f\t%7.2f\t%.3f\t%.4f\t\t%+.2f%%\t%+.3f\t%.4f\t%+.1f%%\t%+.2f",
                         j, own * 1000, a * 1e6, l * 1000, lamStd, lam107,
                         (lam107 / lamStd - 1) * 100, own * (lam107 / lamStd - 1) * 1000,
                         lam3, (lam3 / lamStd - 1) * 100, own * (lam3 / lamStd - 1) * 1000))
        }
        print("  「1.07×dp」是实测纯挤压（5 N、无抓取）能造出的压差峰值；产品手势（抓取+按压）实测只有1.00×。")
    }
}

// MARK: - 入口

func runNeckHarness() {
    let argv = CommandLine.arguments
    func value(_ flag: String) -> String? {
        guard let k = argv.firstIndex(of: flag), k + 1 < argv.count else { return nil }
        return argv[k + 1]
    }
    var shapes = ["round", "heart"]
    if let s = value("--shape") { shapes = s.split(separator: ",").map(String.init) }
    if argv.contains("--keyframes") {
        neckKeyframeCeiling(shapes)
        return
    }
    if argv.contains("--gain") {
        neckGain(shapes)
        return
    }
    if argv.contains("--extend") {
        neckExtend(shapes)
        return
    }
    let amps = (value("--amps") ?? "20,40,60").split(separator: ",").compactMap { Double($0) }.map { $0 / 1000.0 }
    let forces = (value("--force") ?? "5").split(separator: ",").compactMap { Double($0) }
    let trace = argv.contains("--trace")
    let uncap = argv.contains("--uncap")
    let grab = argv.contains("--grab")
    let dump = argv.contains("--dump")
    let normalPress = argv.contains("--normalpress")
    let wall = argv.contains("--wall")
    print(String(format: "挤压试验：%@，向内推进1.5 s斜坡 + 5.5 s保持；%@%@",
                 normalPress ? "normalPress（力法则标定档，力度与光标无关）" : "cursorPull（产品手势，光标向内走幅度那么远）",
                 uncap ? "【已放开气嘴λ封顶】" : "",
                 (grab ? "【同时弹簧抓取】" : "") + (wall ? "【先把球贴到左边界，朝墙挤】" : "")))
    print("几何（绝对值mm与相对静止基线的百分比）。W2是颈根宽（顶点93与2的距离），打结宽度按它的0.90倍跟随，所以它是判断网格有没有被压坏的关键列")
    print("形状\t力N\t幅度\t内陷\t气嘴长\t\t气嘴宽\t\tW1结宽\t\tW2颈根\t\tC2\t\tC4\t\tC8\t\t球最大λ")
    var runs: [(String, Double, Double, NeckRun)] = []
    for name in shapes {
        guard let asset = neckLoadAsset(name) else { print("缺少资产\(name)"); continue }
        for force in forces {
            for amp in amps {
                guard let r = neckPress(asset: asset, amplitude: amp, newtons: force, trace: trace,
                                        uncap: uncap, grab: grab, dump: dump, normalPress: normalPress,
                                        wall: wall) else {
                    print("\(name)：试验没建起来"); continue
                }
                runs.append((name, force, amp, r))
                func pair(_ now: Double, _ base: Double) -> String {
                    String(format: "%.2f(%+.1f%%)", now * 1000, base > 1e-12 ? (now / base - 1) * 100 : 0)
                }
                var line = String(format: "%@\t%.1f\t%.0f\t%.1f\t", name, force, amp * 1000, r.indent * 1000)
                line += pair(r.pressed.axialSpan, r.base.axialSpan) + "\t"
                line += pair(r.pressed.lateralSpan, r.base.lateralSpan) + "\t"
                line += pair(r.pressed.widths[0], r.base.widths[0]) + "\t"
                line += pair(r.pressed.widths[1], r.base.widths[1]) + "\t"
                for k in [1, 3, 7] { line += pair(r.pressed.lengths[k], r.base.lengths[k]) + "\t" }
                line += String(format: "%.2f→%.2f", r.base.bodyEdgeLambdaMax, r.pressed.bodyEdgeLambdaMax)
                print(line)
            }
        }
    }
    print("")
    print("气与λ（压强Pa）。气嘴区是喉道、不记气体，「气有没有进去」看的是施加压差与由它反推的λ")
    print("形状\t力N\t幅度\t主腔压\t\t主腔面积比\t气嘴压\t\tλ_std\tλ目标\t\tλ无封顶\t\tλ封顶\ts_key气嘴\t\t气嘴实际边λ\ts_key主腔")
    for (name, force, amp, r) in runs {
        print(String(format: "%@\t%.1f\t%.0f\t%.0f→%.0f\t%.4f→%.4f\t%.0f→%.0f\t%.3f\t%.3f→%.3f\t%.3f→%.3f\t%.3f\t%.3f→%.3f\t%.3f→%.3f\t%.4f→%.4f",
                     name, force, amp * 1000,
                     r.base.chamberPressure, r.pressed.chamberPressure,
                     r.base.chamberAreaRatio, r.pressed.chamberAreaRatio,
                     r.base.nozzleImposed, r.pressed.nozzleImposed,
                     r.base.lambdaStd,
                     r.base.lambdaTarget, r.pressed.lambdaTarget,
                     r.base.lambdaUncapped, r.pressed.lambdaUncapped,
                     r.base.lambdaCap,
                     r.base.sKeyNozzle, r.pressed.sKeyNozzle,
                     r.base.nozzleEdgeLambdaMax, r.pressed.nozzleEdgeLambdaMax,
                     r.base.sKeyChamber, r.pressed.sKeyChamber))
    }
    print("")
    print("峰值主腔压（挤压过程中见过的最大值）：" + runs.map { String(format: "%@ %.1fN/%.0fmm %.0f Pa", $0.0, $0.1, $0.2 * 1000, $0.3.peakChamberPressure) }.joined(separator: "，"))
}

runNeckHarness()
