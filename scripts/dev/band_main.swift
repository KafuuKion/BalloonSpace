import Foundation

// 「屏幕中间一条横带被窗口铺满、上下各留一条窄白边」这个几何下的退避复现（需求方2026-09-17）。
// 这一版几何必须单列出来：既有的`--coverspawn`用的是屏幕正中一个方窗，四周留一圈**等宽**的边，
// 气球总能在某个方向上找到跟自己一样宽的空处；而横带几何里留白只有一条**比气球窄**的带，
// 气球无论退到哪里，包围盒都仍然压在窗口上——退避的返回判据全部按「窗口有没有让开」写的，
// 于是在这个几何下一条也不会成立。

/// 显示器口径与其他诊断一致（13.6英寸、1:8等效）。
let bandDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

/// 屏上「点」与世界「米」的换算（本机实测口径，与`LayerManager.globalLight`注释里那一行同一个数）。
/// 需求方按点每秒描述窗口速度（100/300/600 点每秒），这里据此换成世界速度。
let bandPointsPerMeter = 735.7

/// 「窗口快照按`captureHz`采样、物理按60 Hz推进」的复现器（需求方2026-09-18 第10条）。
///
/// 产品里这两个频率天生不同（`WindowTracker`默认30 Hz，节能静止档降到2 Hz；物理60 Hz），
/// 而既有的`--sweep`/`--grow`每个物理帧都现造一份新窗口矩形，等于**采样与物理同频**，
/// 于是复现不出需求方看到的「隔几帧才更新挤压态、变化大就瞬移」。
/// 这个类型把采样握住：只有到了采样间隔才换一份新快照（`previousFrame`与`velocity`都按
/// **相邻两次采样**差分，与`WindowTracker.refresh()`同一口径），其余物理帧重复喂同一份。
/// `interpolate`打开时再过一道`WindowFrameInterpolator`，也就是本次的改法。
struct BandCapture {
    var captureHz: Double = 60
    var interpolate = false
    var cornerRadius = 0.0012
    private var previousSampled: [Int: BoardRect] = [:]
    private var held: ObstacleSnapshot?
    private var lastSampleTime: Double?
    private var interpolator = WindowFrameInterpolator()
    /// 上一物理帧真正喂给世界的矩形，用来数「喂进去的窗口位置多少帧才变一次」。
    private var lastPresented: [Int: BoardRect] = [:]
    /// 上一物理帧窗口的**真实**位置，用来只在「窗口确实在动」的那些帧上统计更新间隔——
    /// `--grow`的窗口只在前几百毫秒里长，后面几百帧一动不动，把静止段算进去会把间隔冲淡成一个
    /// 与缺陷无关的数（改前7.10、改后3.55，比值对但绝对值没有意义）。
    private var lastTruth: [Int: BoardRect] = [:]
    /// 窗口真在动的那些帧里，呈现矩形发生变化的次数与这些帧的总数。
    private(set) var presentedChangeCount = 0
    private(set) var movingFrameCount = 0
    /// 这一物理帧窗口的真实位置变了没有。调用方据此把统计分成「窗口在动」与「窗口停了」两段——
    /// `--grow`里退避与返回发生在窗口停下之后，那一下的位移属决策181 管的范围，
    /// 与本次要修的「搬运一口气施加」不是同一回事，混在一起量会把两者的数字搅在一块。
    private(set) var truthMovedThisFrame = false

    /// - Parameters:
    ///   - truth: 这一物理帧窗口**真正**在哪（连续运动的解析值），id → 矩形。
    ///   - now: 世界时间，秒。
    ///   - dt: 这一个物理帧的时长，秒。
    /// - Returns: 这一帧喂给`PhysicsWorld.step`的障碍物快照。
    mutating func step(truth: [Int: BoardRect], displays: [DisplayRegion],
                       now: Double, dt: Double) -> ObstacleSnapshot {
        let interval = 1.0 / Swift.max(captureHz, 1e-9)
        if lastSampleTime == nil || now - lastSampleTime! >= interval - 1e-9 {
            let elapsed = lastSampleTime.map { Swift.max(now - $0, 1e-9) } ?? interval
            var windows: [WindowObstacle] = []
            for id in truth.keys.sorted() {
                let f = truth[id]!
                let prev = previousSampled[id]
                let v = prev.map { Vector2(x: (f.center.x - $0.center.x) / elapsed,
                                           y: (f.center.y - $0.center.y) / elapsed) } ?? .zero
                windows.append(WindowObstacle(id: id, frame: f, previousFrame: prev, velocity: v,
                                              layer: .normal, cornerRadius: cornerRadius))
            }
            previousSampled = truth
            lastSampleTime = now
            held = ObstacleSnapshot(timestamp: now, displays: displays, windows: windows)
        }
        var out = held ?? ObstacleSnapshot(timestamp: now, displays: displays, windows: [])
        if interpolate { out = interpolator.step(raw: out, dt: dt) }
        let moving = !lastTruth.isEmpty && truth != lastTruth
        lastTruth = truth
        truthMovedThisFrame = moving
        let presented = Dictionary(uniqueKeysWithValues: out.windows.map { ($0.id, $0.frame) })
        if moving {
            movingFrameCount += 1
            if !lastPresented.isEmpty && presented != lastPresented { presentedChangeCount += 1 }
        }
        lastPresented = presented
        return out
    }

    /// 窗口真在动的那一段里，喂进物理的窗口位置平均多少帧才变一次。1.00＝每个物理帧都在变（目标）。
    var presentedUpdateIntervalFrames: Double {
        presentedChangeCount > 0 ? Double(movingFrameCount) / Double(presentedChangeCount) : Double(movingFrameCount)
    }

    /// 命令行开关：`--capture-hz N`（默认60＝与物理同频，等于既有行为）、`--interpolate`。
    static func fromArguments() -> BandCapture {
        var c = BandCapture()
        let argv = CommandLine.arguments
        if let k = argv.firstIndex(of: "--capture-hz"), k + 1 < argv.count, let d = Double(argv[k + 1]) { c.captureHz = d }
        c.interpolate = argv.contains("--interpolate")
        return c
    }
}

/// 逐帧质心位移的峰值与均值（毫米），以及「>上限」的尖峰计数。
struct BandTransportStats {
    var peak = 0.0
    var peakFrame = -1
    private var sum = 0.0
    private var count = 0
    private var spikes = 0
    /// 数尖峰用的阈值，米（决策181 与新增的接触搬运上限同为40 mm）。
    var spikeThreshold = 0.040
    private var previous: Vector2?

    mutating func observe(centroid: Vector2, frame: Int) {
        defer { previous = centroid }
        guard let p = previous else { return }
        let d = p.distance(to: centroid)
        sum += d
        count += 1
        // 乘1.001 是为了不把「被闸夹到正好等于上限」的那些帧算成尖峰（夹完的值在浮点上会略大于上限）
        if d > spikeThreshold * 1.001 { spikes += 1 }
        if d > peak { peak = d; peakFrame = frame }
    }

    /// 只更新「上一帧质心」而不计入统计：分段统计时用，免得跨过被跳过的那一段再算一次大位移。
    mutating func skip(centroid: Vector2) { previous = centroid }

    var meanMillimeters: Double { count > 0 ? sum / Double(count) * 1000 : 0 }
    var peakMillimeters: Double { peak * 1000 }
    var spikeCount: Int { spikes }
    var sampleCount: Int { count }
}

/// `--transport-cap <毫米|inf>`：改前改后对照用，把接触搬运上限调开或关掉。
func bandApplyTransportCap(_ settings: inout PhysicsSettings) {
    let argv = CommandLine.arguments
    guard let k = argv.firstIndex(of: "--transport-cap"), k + 1 < argv.count else { return }
    let raw = argv[k + 1]
    if raw == "inf" || raw == "off" {
        settings.maxContactTransportPerFrame = .infinity
    } else if let d = Double(raw) {
        settings.maxContactTransportPerFrame = d / 1000.0
    }
}

/// 中间横带的窗口组：`band`是横带占屏高的比例，`cols`是横向铺几个窗口。
func bandWindows(band: Double, cols: Int) -> [WindowObstacle] {
    let f = bandDisplay.frame
    let h = f.height * band
    let y = f.minY + (f.height - h) / 2
    var out: [WindowObstacle] = []
    let w = f.width / Double(max(cols, 1))
    for c in 0..<max(cols, 1) {
        out.append(WindowObstacle(id: 700 + c,
                                  frame: BoardRect(x: f.minX + Double(c) * w, y: y, width: w, height: h),
                                  previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012))
    }
    return out
}

extension SoftBalloon {
    /// 相对静息形状的刚体最佳拟合转角，度。
    /// **退避判据要和它一起看**：`worstSqueezeFraction`的分子沿固定世界轴投影当前形状、
    /// 分母投影的是参考朝向下的静息形状（`goalWidth`），所以纯刚体旋转也会被读成「被压扁」。
    /// 退避恰好发生在气球转过身之后，就说明触发它的是旋转而不是窗口。
    func bandFitAngleDegrees() -> Double {
        var cNow = Vector2.zero, cRest = Vector2.zero
        for i in 0..<vertexCount { cNow += positions[i]; cRest += restPositions[i] }
        let inv = 1.0 / Double(Swift.max(vertexCount, 1))
        cNow *= inv
        cRest *= inv
        var sxx = 0.0, sxy = 0.0
        for i in 0..<vertexCount {
            let q = restPositions[i] - cRest
            let p = positions[i] - cNow
            sxx += p.x * q.x + p.y * q.y
            sxy += p.y * q.x - p.x * q.y
        }
        return atan2(sxy, sxx) * 180 / Double.pi
    }
}

extension PhysicsWorld {
    /// 复现要打的那一组数：三条退避判据各自的输入量、以及「压扁返回判据」看的那个重叠比。
    /// 全部取自产品路径同一批私有函数，不另算一份，免得诊断与真实判定分岔。
    func bandProbe(_ id: BalloonID) -> (deficit: Double, squeeze: Double, coverage: Double,
                                        crowding: Double, releaseOverlap: Double,
                                        contacts: Int, windowContacts: Int, crowdDuration: Double,
                                        fitAngle: Double)? {
        guard let b = balloons.first(where: { $0.id == id }) else { return nil }
        let zone = b.body.boundingBox.expanded(by: RetreatStateMachine.safetyMargin)
        let area = Swift.max(zone.width * zone.height, 1e-12)
        var overlap = 0.0
        for w in lastObstacles.windows where w.layer == .normal {
            let x0 = Swift.max(w.frame.minX, zone.minX), x1 = Swift.min(w.frame.maxX, zone.maxX)
            let y0 = Swift.max(w.frame.minY, zone.minY), y1 = Swift.min(w.frame.maxY, zone.maxY)
            if x1 > x0 && y1 > y0 { overlap += (x1 - x0) * (y1 - y0) }
        }
        return (b.body.standardAreaDeficit(), b.body.worstSqueezeFraction(),
                windowCoverage(of: b).coverage, windowLayerCrowding(), overlap / area,
                b.frameContacts.count, b.frameContacts.filter { $0.windowID != nil }.count,
                b.retreat.crowdDuration, b.body.bandFitAngleDegrees())
    }

    /// 决策181 排查用：这道位移闸是被哪一条点起来的。
    func bandRetreatState(_ id: BalloonID) -> (layer: BalloonLayer, retreated: Bool, speedLimit: Double,
                                               normalEntry: Double, contacts: Int)? {
        guard let b = balloons.first(where: { $0.id == id }) else { return nil }
        return (b.layer, b.retreat.isRetreated, b.retreat.speedLimitRemaining,
                b.normalLayerEntryRemaining, b.frameContacts.count)
    }

    /// 退避成因（含「压扁」，`debugRetreatReason`把压扁和挤压混成了一类）。
    func bandReason(_ id: BalloonID) -> String {
        guard let b = balloons.first(where: { $0.id == id }), b.retreat.isRetreated else { return "-" }
        if b.retreat.isCrowded { return "拥挤" }
        if b.retreat.isCovered { return "遮盖" }
        if b.retreat.isCrushed { return "压扁" }
        return "挤压"
    }
}

func bandDiagnostics() {
    var band = 0.70
    var cols = 3
    var count = 6
    var frames = 900
    var removeAt = -1
    var aggressive = false
    var retreatOff = false
    var perBalloon = false
    let argv = CommandLine.arguments
    func value(_ name: String) -> String? {
        guard let k = argv.firstIndex(of: name), k + 1 < argv.count else { return nil }
        return argv[k + 1]
    }
    if let v = value("--band"), let d = Double(v) { band = d }
    if let v = value("--cols"), let d = Int(v) { cols = d }
    if let v = value("--count"), let d = Int(v) { count = d }
    if let v = value("--frames"), let d = Int(v) { frames = d }
    if let v = value("--remove-at"), let d = Int(v) { removeAt = d }
    // 「窗口缩小但没关掉」：日常最常见的解除方式，也是四条返回判据唯一真的会成立的场合
    var shrinkAt = -1
    var shrinkTo = 0.5
    if let v = value("--shrink-at"), let d = Int(v) { shrinkAt = d }
    if let v = value("--shrink-to"), let d = Double(v) { shrinkTo = d }
    aggressive = argv.contains("--aggressive")
    retreatOff = argv.contains("--retreat-off")
    perBalloon = argv.contains("--per-balloon")

    var settings = PhysicsSettings()
    settings.maxBalloonCount = 200
    if aggressive {
        // 需求方说的「改到激进数值（允许气球被压）」：两条门限都推到永不触发
        settings.maxSqueezeSlider = 100
        settings.maxAreaDeficitSlider = 100
        settings.maxBalloonSqueezeSlider = 100
    }
    if retreatOff {
        settings.retreatBehindEnabled = false
        settings.retreatFrontEnabled = false
    }
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
    let empty = ObstacleSnapshot(timestamp: 0, displays: [bandDisplay], windows: [])
    let windows = bandWindows(band: band, cols: cols)
    let obstacles = ObstacleSnapshot(timestamp: 1, displays: [bandDisplay], windows: windows)
    // 需求方的实机情形是「启动时桌面已经被铺满」，出生就带着窗口；另一档是先稳定再压上窗口
    let atSpawn = argv.contains("--windows-at-spawn")
    let settle = atSpawn ? obstacles : empty
    _ = world.step(realElapsed: 0, obstacles: settle,
                   commands: [.addBalloon(shape: .round, color: .ice, count: count)])
    while world.balloonCount < count { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: settle, commands: []) }
    if !atSpawn { for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) } }
    let covered = windows.reduce(0.0) { $0 + $1.frame.width * $1.frame.height }
    let strip = bandDisplay.frame.height * (1 - band) / 2
    var goalHeight = 0.0
    for id in world.allIDs {
        if let body = world.debugBody(of: id) { goalHeight = Swift.max(goalHeight, body.goalWidth(along: Vector2(x: 0, y: 1))) }
    }
    print(String(format: "横带%.0f%%、%d个窗口、覆盖屏幕%.1f%%；上下留白各%.0f mm，气球自由高度%.0f mm（留白/气球=%.2f）",
                 band * 100, cols, covered / (bandDisplay.frame.width * bandDisplay.frame.height) * 100,
                 strip * 1000, goalHeight * 1000, strip / Swift.max(goalHeight, 1e-9)))
    print(String(format: "设置：后方退避%@ 前方退避%@ 挤压门限%.2f 亏空门限%.2f 驻留期(压扁)%.1fs 返回重叠门限%.2f",
                 settings.retreatBehindEnabled ? "开" : "关", settings.retreatFrontEnabled ? "开" : "关",
                 settings.squeezeThreshold, settings.areaDeficitThreshold,
                 PhysicsWorld.crushRetreatDelay, PhysicsWorld.crushReleaseMaxOverlap)
          + String(format: " 挤压返回门限%.2f", RetreatStateMachine.squeezeReleaseMaxOverlap))

    var retreatFrame: [BalloonID: Int] = [:]
    var retreatReason: [BalloonID: String] = [:]
    var retreatDeficit: [BalloonID: Double] = [:]
    var retreatSqueeze: [BalloonID: Double] = [:]
    var retreatAngle: [BalloonID: Double] = [:]
    var returnFrame: [BalloonID: Int] = [:]
    var flips = 0
    var previousLayer: [BalloonID: BalloonLayer] = [:]
    var worstJump = 0.0
    var previousCentroid: [BalloonID: Vector2] = [:]
    var peakDeficitNormal = 0.0
    // 退避的决定是在帧首`applyCrowdingRetreat`里做的，用的是**上一帧末**的读数；
    // 在退避那一帧现场量到的已经是松开之后的值（实测亏空从0.72掉到0.02），据此判成因会看错
    var lastProbe: [BalloonID: (deficit: Double, squeeze: Double, angle: Double)] = [:]

    let shrunk = ObstacleSnapshot(timestamp: 2, displays: [bandDisplay], windows: bandWindows(band: shrinkTo, cols: cols))
    print("帧\t普通\t后方\t前方\t最大亏空\t最大挤压\t最大遮盖\t拥挤比\t窗口接触数\t返回重叠(退避者)\t成因")
    for f in 0..<frames {
        var now = obstacles
        if removeAt >= 0 && f >= removeAt { now = empty }
        if shrinkAt >= 0 && f >= shrinkAt { now = shrunk }
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: now, commands: [])
        var normal = 0, behind = 0, front = 0
        var maxDeficit = 0.0, maxSqueeze = 0.0, maxCoverage = 0.0, crowding = 0.0
        var windowContacts = 0
        var releaseOverlaps: [Double] = []
        var reasons: [String: Int] = [:]
        for b in snap.balloons {
            switch b.layer {
            case .normal: normal += 1
            case .behind: behind += 1
            case .front: front += 1
            }
            guard let p = world.bandProbe(b.id) else { continue }
            maxDeficit = Swift.max(maxDeficit, p.deficit)
            maxSqueeze = Swift.max(maxSqueeze, p.squeeze)
            maxCoverage = Swift.max(maxCoverage, p.coverage)
            crowding = p.crowding
            windowContacts += p.windowContacts
            if b.layer == .normal { peakDeficitNormal = Swift.max(peakDeficitNormal, p.deficit) }
            let reason = world.bandReason(b.id)
            if reason != "-" {
                reasons[reason, default: 0] += 1
                releaseOverlaps.append(p.releaseOverlap)
                if retreatFrame[b.id] == nil {
                    retreatFrame[b.id] = f
                    retreatReason[b.id] = reason
                    let d = lastProbe[b.id] ?? (p.deficit, p.squeeze, p.fitAngle)
                    retreatDeficit[b.id] = d.deficit
                    retreatSqueeze[b.id] = d.squeeze
                    retreatAngle[b.id] = d.angle
                }
            } else if retreatFrame[b.id] != nil && returnFrame[b.id] == nil {
                returnFrame[b.id] = f
            }
            lastProbe[b.id] = (p.deficit, p.squeeze, p.fitAngle)
            let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
            if let prev = previousCentroid[b.id] { worstJump = Swift.max(worstJump, prev.distance(to: c)) }
            previousCentroid[b.id] = c
            if let prev = previousLayer[b.id], prev != b.layer { flips += 1 }
            previousLayer[b.id] = b.layer
            if perBalloon && (f < 30 || f % 60 == 0) {
                print(String(format: "   球%d 帧%d 层=%@ 亏空%.3f 挤压%.3f 遮盖%.3f 拥挤%.3f 驻留%.2fs 接触%d(窗%d) 返回重叠%.3f 转角%.1f度 %@",
                             b.id, f, b.layer.rawValue, p.deficit, p.squeeze, p.coverage, p.crowding,
                             p.crowdDuration, p.contacts, p.windowContacts, p.releaseOverlap, p.fitAngle, reason))
            }
        }
        guard f % 60 == 0 || f == frames - 1 || (removeAt >= 0 && f == removeAt) else { continue }
        let overlapText = releaseOverlaps.isEmpty ? "-"
            : String(format: "%.3f..%.3f", releaseOverlaps.min()!, releaseOverlaps.max()!)
        let reasonText = reasons.isEmpty ? "无" : reasons.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value)" }.joined(separator: " ")
        print(String(format: "%d\t%d\t%d\t%d\t%.3f\t%.3f\t%.3f\t%.3f\t%d\t%@\t%@", f, normal, behind, front,
                     maxDeficit, maxSqueeze, maxCoverage, crowding, windowContacts, overlapText, reasonText))
    }

    print("--- 逐球退避明细 ---")
    print("球\t退避帧\t成因\t退避时亏空\t退避时挤压\t退避时转角度\t返回帧")
    for id in world.allIDs.sorted() {
        print(String(format: "%d\t%@\t%@\t%@\t%@\t%@\t%@", id,
                     retreatFrame[id].map { "\($0)" } ?? "从未",
                     retreatReason[id] ?? "-",
                     retreatDeficit[id].map { String(format: "%.3f", $0) } ?? "-",
                     retreatSqueeze[id].map { String(format: "%.3f", $0) } ?? "-",
                     retreatAngle[id].map { String(format: "%.1f", $0) } ?? "-",
                     returnFrame[id].map { "\($0)" } ?? "从未"))
    }
    let neverRetreated = world.allIDs.filter { retreatFrame[$0] == nil }.count
    print(String(format: "汇总：共%d只，退避%d只、从未退避%d只、换层%d次；普通层最大亏空%.3f；最大单帧质心位移%.1f mm",
                 world.allIDs.count, world.allIDs.count - neverRetreated, neverRetreated, flips,
                 peakDeficitNormal, worstJump * 1000))
}

/// 单个窗口横向扫过一只静止气球：日常那种「窗口扫一下」不该把气球退避走。
func bandSweepDiagnostics() {
    var speed = 0.30      // m/s，世界尺度；1:8下相当于屏上约37 mm/s
    var aggressive = false
    let argv = CommandLine.arguments
    if let k = argv.firstIndex(of: "--speed"), k + 1 < argv.count, let d = Double(argv[k + 1]) { speed = d }
    // 需求方按屏上「点每秒」描述窗口速度（100/300/600），换成世界速度
    if let k = argv.firstIndex(of: "--speed-points"), k + 1 < argv.count, let d = Double(argv[k + 1]) {
        speed = d / bandPointsPerMeter
    }
    aggressive = argv.contains("--aggressive")
    var settings = PhysicsSettings()
    settings.maxBalloonCount = 8
    if aggressive { settings.maxSqueezeSlider = 100; settings.maxAreaDeficitSlider = 100 }
    bandApplyTransportCap(&settings)
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
    let empty = ObstacleSnapshot(timestamp: 0, displays: [bandDisplay], windows: [])
    _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    while world.balloonCount < 1 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
    let id = world.allIDs[0]
    let body = world.debugBody(of: id)!
    world.translate(id: id, by: Vector2(x: bandDisplay.frame.width / 2, y: bandDisplay.frame.height / 2) - body.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }

    let wWidth = bandDisplay.frame.width * 0.45
    let wHeight = bandDisplay.frame.height * 0.6
    var capture = BandCapture.fromArguments()
    var stats = BandTransportStats()
    var squeezeChanges = 0
    var previousSqueeze: Double?
    // 三档速度要**等位移**比才有意义：帧数固定时快档的窗口会整个扫出屏幕、把球埋进去再从
    // 另一侧挤出来（那一下的峰值是脱困后的自由飞行，属决策147 说的刚体运动，两道闸都不该管）。
    // `--frames`让调用方按`位移 ÷ 速度`把三档对齐。
    var sweepFrames = 600
    if let k = argv.firstIndex(of: "--frames"), k + 1 < argv.count, let d = Int(argv[k + 1]) { sweepFrames = d }
    print(String(format: "窗口%.0f×%.0f mm以%.3f m/s（屏上%.0f 点每秒）横扫%d帧；采样%.0f Hz 插值%@ 搬运上限%@；挤压门限%.2f 亏空门限%.2f",
                 wWidth * 1000, wHeight * 1000, speed, speed * bandPointsPerMeter, sweepFrames,
                 capture.captureHz, capture.interpolate ? "开" : "关",
                 settings.maxContactTransportPerFrame.isFinite
                    ? String(format: "%.0f mm", settings.maxContactTransportPerFrame * 1000) : "关",
                 settings.squeezeThreshold, settings.areaDeficitThreshold))
    print("帧\t层级\t亏空\t挤压\t遮盖\t驻留s\t成因")
    var retreated = false
    for f in 0..<sweepFrames {
        let now = Double(f) / 60.0
        // 窗口的**真实**位置是时间的连续函数；采样由`BandCapture`负责握住
        let frame = BoardRect(x: -wWidth + speed * now,
                              y: bandDisplay.frame.minY + (bandDisplay.frame.height - wHeight) / 2,
                              width: wWidth, height: wHeight)
        let obstacles = capture.step(truth: [800: frame], displays: [bandDisplay], now: now, dt: 1.0 / 60.0)
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        guard let p = world.bandProbe(id), let b = snap.balloons.first else { continue }
        stats.spikeThreshold = Swift.min(settings.maxFrameDisplacement, 0.040)
        stats.observe(centroid: Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y)), frame: f)
        if let ps = previousSqueeze, abs(ps - p.squeeze) > 1e-9 { squeezeChanges += 1 }
        previousSqueeze = p.squeeze
        let reason = world.bandReason(id)
        if reason != "-" { retreated = true }
        if f % 30 == 0 || (reason != "-" && f % 5 == 0) {
            print(String(format: "%d\t%@\t%.3f\t%.3f\t%.3f\t%.2f\t%@", f, b.layer.rawValue,
                         p.deficit, p.squeeze, p.coverage, p.crowdDuration, reason))
        }
    }
    print(retreated ? "结论：扫过程中发生了退避" : "结论：扫过程中没有退避（期望）")
    print(String(format: "搬运：单帧质心位移峰值%.1f mm(第%d帧)、均值%.2f mm、>40 mm尖峰%d次；呈现窗口更新间隔%.2f 帧；挤压值变化间隔%.2f 帧；位移闸夹住%d次",
                 stats.peakMillimeters, stats.peakFrame, stats.meanMillimeters, stats.spikeCount,
                 capture.presentedUpdateIntervalFrames,
                 squeezeChanges > 0 ? Double(sweepFrames - 1) / Double(squeezeChanges) : Double(sweepFrames),
                 world.frameDisplacementClampCount))
    for r in world.frameDisplacementClampLog.suffix(8) {
        print(String(format: "  夹：帧%d 球%d 来路%@ 原始%.1f mm 夹掉%.1f mm",
                     r.tick, r.balloonID, r.cause.rawValue, r.rawDisplacement * 1000, r.clamped * 1000))
    }
}

/// 「用户把窗口往下拖，把停在屏幕底边的气球压住」——这是日常最容易发生的一种挤压。
/// 横带的下边缘从占屏60%长到`--to`，气球被窗口与底墙对夹。
func bandGrowDiagnostics() {
    var target = 0.95
    var seconds = 4.0
    var aggressive = false
    var rightClickAt = -1
    let argv = CommandLine.arguments
    if let k = argv.firstIndex(of: "--to"), k + 1 < argv.count, let d = Double(argv[k + 1]) { target = d }
    if let k = argv.firstIndex(of: "--seconds"), k + 1 < argv.count, let d = Double(argv[k + 1]) { seconds = d }
    if let k = argv.firstIndex(of: "--rightclick-at"), k + 1 < argv.count, let d = Int(argv[k + 1]) { rightClickAt = d }
    // 「压完了再把窗口挪回去」：需求方日常就是这么操作的，也是四条返回判据唯一真的会成立的场合
    var shrinkAt = -1
    if let k = argv.firstIndex(of: "--shrink-at"), k + 1 < argv.count, let d = Int(argv[k + 1]) { shrinkAt = d }
    aggressive = argv.contains("--aggressive")
    var settings = PhysicsSettings()
    settings.maxBalloonCount = 8
    if aggressive { settings.maxSqueezeSlider = 100; settings.maxAreaDeficitSlider = 100 }
    bandApplyTransportCap(&settings)
    // 需求方按屏上「点每秒」描述窗口速度：下边缘以这个速度往下走，`seconds`据此反算。
    // 这一档隐含`--pin-top`（上边缘不动、只有下边缘往下压），也就是「把窗口往下拖压住底边的球」。
    var pinTop = argv.contains("--pin-top")
    if let k = argv.firstIndex(of: "--edge-speed-points"), k + 1 < argv.count, let pts = Double(argv[k + 1]) {
        pinTop = true
        let travel = bandDisplay.frame.height * (target - 0.60)
        seconds = travel / (pts / bandPointsPerMeter)
    }
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
    let empty = ObstacleSnapshot(timestamp: 0, displays: [bandDisplay], windows: [])
    _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
    while world.balloonCount < 1 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
    let id = world.allIDs[0]
    let body = world.debugBody(of: id)!
    world.translate(id: id, by: Vector2(x: bandDisplay.frame.width / 2, y: 0.20) - body.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }

    let f = bandDisplay.frame
    var frames = Int(seconds * 60) + 600
    if let k = argv.firstIndex(of: "--frames"), k + 1 < argv.count, let d = Int(argv[k + 1]) { frames = d }
    var capture = BandCapture.fromArguments()
    var stats = BandTransportStats()
    var movingStats = BandTransportStats()
    var squeezeChanges = 0
    var previousSqueeze: Double?
    print(String(format: "挤压返回门限%.2f", RetreatStateMachine.squeezeReleaseMaxOverlap))
    print(String(format: "横带下边缘由60%%长到%.0f%%（%.2fs，边缘%.0f 点每秒），气球压在底墙上；采样%.0f Hz 插值%@ 搬运上限%@；挤压门限%.2f 亏空门限%.2f%@",
                 target * 100, seconds,
                 seconds > 0 ? bandDisplay.frame.height * (target - 0.60) / seconds * bandPointsPerMeter : 0,
                 capture.captureHz, capture.interpolate ? "开" : "关",
                 settings.maxContactTransportPerFrame.isFinite
                    ? String(format: "%.0f mm", settings.maxContactTransportPerFrame * 1000) : "关",
                 settings.squeezeThreshold, settings.areaDeficitThreshold,
                 rightClickAt >= 0 ? "；第\(rightClickAt)帧右键一次" : ""))
    print("帧\t层级\t亏空\t挤压\t遮盖\t拥挤\t驻留s\t窗口接触\t返回重叠\t成因\t位移mm\t最大顶点速度\t转角度")
    var retreatedAt = -1, returnedAt = -1
    var rightClicked = false, rightClickReleased = false
    var flips = 0
    var previousLayer: BalloonLayer? = nil
    var previousCentroid: Vector2? = nil
    var worstJump = 0.0, worstJumpFrame = -1
    var layerLog: [(Int, BalloonLayer)] = []
    for k in 0..<frames {
        var t = Swift.min(Double(k) / (seconds * 60), 1.0)
        if shrinkAt >= 0 && k >= shrinkAt { t = Swift.max(0, 1.0 - Double(k - shrinkAt) / 60.0) }
        let bandNow = 0.60 + (target - 0.60) * t
        let h = f.height * bandNow
        // 横带默认居中（需求方描述的「中间横向部分」），上下留白同步变窄；
        // `--pin-top`改成「只有下边缘往下走」，也就是用户把一个窗口往下拖压住底边的球——
        // 这一档才会走到「挤压」那条退避（居中生长太柔和，只会走「压扁」）
        let top = pinTop
            ? f.minY + (f.height + f.height * 0.60) / 2
            : f.minY + (f.height + h) / 2
        let frame = BoardRect(x: f.minX, y: top - h, width: f.width, height: h)
        var commands: [WorldCommand] = []
        if rightClickAt >= 0 && k == rightClickAt && !rightClicked {
            rightClicked = true
            let c = world.debugBody(of: id)!.centroid
            commands.append(.grabBegin(id: id, worldPoint: c))
        }
        // 菜单关闭＝松手，按`InputRouter`的实际时序在30帧后发`grabEnd`
        if rightClicked && !rightClickReleased && rightClickAt >= 0 && k == rightClickAt + 30 {
            rightClickReleased = true
            commands.append(.grabEnd)
        }
        let obstacles = capture.step(truth: [701: frame], displays: [bandDisplay],
                                     now: Double(k) / 60.0, dt: 1.0 / 60.0)
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        guard let p = world.bandProbe(id), let b = snap.balloons.first else { continue }
        let c0 = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
        stats.observe(centroid: c0, frame: k)
        // 窗口真在动的那一段单列：退避与返回那一下发生在窗口停下之后，归决策181 管（见`truthMovedThisFrame`）
        if capture.truthMovedThisFrame { movingStats.observe(centroid: c0, frame: k) } else { movingStats.skip(centroid: c0) }
        if let ps = previousSqueeze, abs(ps - p.squeeze) > 1e-9 { squeezeChanges += 1 }
        previousSqueeze = p.squeeze
        let reason = world.bandReason(id)
        if reason != "-" && retreatedAt < 0 { retreatedAt = k }
        if retreatedAt >= 0 && reason == "-" && returnedAt < 0 { returnedAt = k }
        if let pl = previousLayer, pl != b.layer { flips += 1; layerLog.append((k, b.layer)) }
        previousLayer = b.layer
        let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
        let frameJump = previousCentroid.map { $0.distance(to: c) } ?? 0
        if frameJump > worstJump { worstJump = frameJump; worstJumpFrame = k }
        previousCentroid = c
        var traceFrom = -1, traceTo = -1
        if let j = argv.firstIndex(of: "--trace"), j + 2 < argv.count {
            traceFrom = Int(argv[j + 1]) ?? -1
            traceTo = Int(argv[j + 2]) ?? -1
        }
        let interesting = (k >= traceFrom && k <= traceTo) || k % 60 == 0 || k == frames - 1
            || (retreatedAt >= 0 && abs(k - retreatedAt) <= 2) || (returnedAt >= 0 && abs(k - returnedAt) <= 2)
            || (rightClickAt >= 0 && (abs(k - rightClickAt) <= 1 || abs(k - rightClickAt - 30) <= 1))
        if interesting {
            print(String(format: "%d\t%@\t%.3f\t%.3f\t%.3f\t%.3f\t%.2f\t%d\t%.3f\t%@\t%.1f\t%.2f\t%.1f", k, b.layer.rawValue,
                         p.deficit, p.squeeze, p.coverage, p.crowding, p.crowdDuration,
                         p.windowContacts, p.releaseOverlap, reason, frameJump * 1000,
                         world.debugBody(of: id)?.maxSpeed() ?? 0, p.fitAngle))
        }
    }
    print(String(format: "结论：退避帧%@、返回帧%@、末态层级%@、%d帧里换层%d次、最大单帧质心位移%.1f mm(第%d帧)",
                 retreatedAt >= 0 ? "\(retreatedAt)" : "从未",
                 returnedAt >= 0 ? "\(returnedAt)" : "从未",
                 world.layer(of: id)?.rawValue ?? "-", frames, flips, worstJump * 1000, worstJumpFrame))
    print("换层记录：" + layerLog.map { "\($0.0)→\($0.1.rawValue)" }.joined(separator: " "))
    print(String(format: "搬运(全程)：单帧质心位移峰值%.1f mm(第%d帧)、均值%.2f mm、>40 mm尖峰%d次；呈现窗口更新间隔%.2f 帧；挤压值变化间隔%.2f 帧；位移闸夹住%d次",
                 stats.peakMillimeters, stats.peakFrame, stats.meanMillimeters, stats.spikeCount,
                 capture.presentedUpdateIntervalFrames,
                 squeezeChanges > 0 ? Double(frames - 1) / Double(squeezeChanges) : Double(frames),
                 world.frameDisplacementClampCount))
    print(String(format: "搬运(窗口在动的%d帧)：峰值%.1f mm(第%d帧)、均值%.2f mm、>40 mm尖峰%d次",
                 movingStats.sampleCount, movingStats.peakMillimeters, movingStats.peakFrame,
                 movingStats.meanMillimeters, movingStats.spikeCount))
    for r in world.frameDisplacementClampLog.suffix(8) {
        print(String(format: "  夹：帧%d 球%d 来路%@ 原始%.1f mm 夹掉%.1f mm",
                     r.tick, r.balloonID, r.cause.rawValue, r.rawDisplacement * 1000, r.clamped * 1000))
    }
}

extension SoftBalloon {
    /// 绕顶点算术中心做纯刚体旋转（诊断用）。同步转`previousPositions`，所以不注入速度：
    /// 这样量到的读数只含旋转，不含任何形变，凡是不为零的挤压量都是判据自己造出来的。
    func bandRotate(degrees: Double) {
        let a = degrees * Double.pi / 180
        let cs = cos(a), sn = sin(a)
        var c = Vector2.zero
        for p in positions { c += p }
        c *= 1.0 / Double(Swift.max(vertexCount, 1))
        for i in 0..<vertexCount {
            let q = positions[i] - c
            positions[i] = c + Vector2(x: cs * q.x - sn * q.y, y: sn * q.x + cs * q.y)
            let r = previousPositions[i] - c
            previousPositions[i] = c + Vector2(x: cs * r.x - sn * r.y, y: sn * r.x + cs * r.y)
        }
    }
}

/// 纯刚体旋转会被退避判据读成多少「被压扁」（需求方2026-09-17的第二条线索）。
/// 判据的分子沿固定世界轴投影当前形状、分母投影参考朝向下的静息形状，两者不同步，
/// 于是转过身的气球凭空得到一份挤压读数。这里直接量它，单位与`squeezeThreshold`（默认0.50）可比。
func bandRotationDiagnostics() {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    var assets: [BalloonMeshAsset] = []
    if let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) {
        for name in names.sorted() where name.hasSuffix(".balloonmesh") {
            if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
               let a = try? BalloonMeshAsset.load(data) { assets.append(a) }
        }
    }
    var shapes: [BalloonShape] = assets.compactMap { BalloonShape(rawValue: $0.shape) }
    if shapes.isEmpty { shapes = [.round] }
    let angles = [0.0, 15, 30, 45, 60, 75, 90, 120, 180]
    print("形状\t" + angles.map { String(format: "%.0f度", $0) }.joined(separator: "\t"))
    let big = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
    let empty = ObstacleSnapshot(timestamp: 0, displays: [big], windows: [])
    for shape in shapes {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 4
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        var commands: [WorldCommand] = assets.map { .registerMesh($0) }
        commands.append(.addBalloon(shape: shape, color: .ice, count: 1))
        _ = world.step(realElapsed: 0, obstacles: empty, commands: commands)
        while world.balloonCount < 1 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        let id = world.allIDs[0]
        for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        guard let body = world.debugBody(of: id) else { continue }
        var row: [String] = []
        var done = 0.0
        for a in angles {
            body.bandRotate(degrees: a - done)
            done = a
            row.append(String(format: "%.3f", body.worstSqueezeFraction()))
        }
        print(shape.rawValue + "\t" + row.joined(separator: "\t"))
    }
    print(String(format: "（挤压门限默认%.2f；这一列里超过它的形状，光是转过身就够触发退避）",
                 PhysicsSettings().squeezeThreshold))
}

// MARK: - 决策181：单帧位移上限的作用域测量（`--dispcap`）

/// 逐帧质心位移的峰值记录。位移取`SoftBalloon.centroid`（Double），不走快照的Float。
struct BandJumpPeak {
    var peak = 0.0
    var peakFrame = -1
    var previous: [BalloonID: Vector2] = [:]

    mutating func observe(_ world: PhysicsWorld, frame: Int, ids: [BalloonID]) {
        for id in ids {
            guard let c = world.debugBody(of: id)?.centroid else { continue }
            if let p = previous[id] {
                let d = p.distance(to: c)
                if d > peak { peak = d; peakFrame = frame }
            }
            previous[id] = c
        }
    }
}

/// 决策181 拿 40 mm/帧做全局兜底，理由只有「正常抛掷 25.3 mm/帧」这一个数。
/// 但自由落体、落地弹跳、握住拖动、更快的抛掷这些**合法**运动的单帧位移峰值此前没人量过，
/// 而作用域（全局兜底 vs 只挂在退避限速窗口内）完全取决于这些数会不会越过 40 mm。
/// 这个模式逐场景量一个峰值，单位毫米；异常侧（退避成立那一帧、决策169 的构造瞬移）一并量，作对照。
func bandDisplacementCapDiagnostics() {
    let argv = CommandLine.arguments
    let onlyScene = argv.firstIndex(of: "--scene").flatMap { $0 + 1 < argv.count ? argv[$0 + 1] : nil }
    func wants(_ name: String) -> Bool { onlyScene == nil || onlyScene == name }
    let frameMs = 1000.0 / 60.0
    print("场景\t峰值mm\t等效m每s\t峰值帧\t备注")
    func report(_ name: String, _ peak: Double, _ frame: Int, _ note: String) {
        print(String(format: "%@\t%.1f\t%.2f\t%d\t%@", name, peak * 1000, peak * 60, frame, note))
    }

    // --- 场景一、二：自由落体与落地弹跳（真实屏幕口径，默认设置，无窗口）---
    if wants("fall") {
        var s = PhysicsSettings()
        s.maxBalloonCount = 4
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 1811))
        let empty = ObstacleSnapshot(timestamp: 0, displays: [bandDisplay], windows: [])
        _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        while world.balloonCount < 1 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        let id = world.allIDs[0]
        for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        guard let body = world.debugBody(of: id) else { return }
        // 摆到屏幕顶端、速度清零，让它从最高处自由落下
        let box = body.boundingBox
        world.translate(id: id, by: Vector2(x: bandDisplay.frame.width * 0.5,
                                            y: bandDisplay.frame.maxY - box.height * 0.5 - 0.002)
                                  - body.centroid)
        world.setVelocity(of: id, .zero)
        var fall = BandJumpPeak(), bounce = BandJumpPeak()
        var landed = false
        var maxSpeed = 0.0
        for f in 0..<1200 {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: [])
            guard let b = world.debugBody(of: id) else { break }
            maxSpeed = Swift.max(maxSpeed, b.centerVelocity.length)
            if !landed && b.boundingBox.minY <= bandDisplay.frame.minY + 0.003 { landed = true }
            if landed { bounce.observe(world, frame: f, ids: [id]) } else { fall.observe(world, frame: f, ids: [id]) }
        }
        report("自由落体", fall.peak, fall.peakFrame, String(format: "触地前；全程最大质心速度%.2f m/s", maxSpeed))
        report("落地弹跳", bounce.peak, bounce.peakFrame, "触地后1200帧内")
    }

    // --- 场景三：抛掷（握住期与松手后分开计）---
    // 世界是真实屏幕的8倍尺度（2.317 m 对应13.6英寸屏），所以光标在物理屏上1 m/s ≈ 世界8 m/s。
    // 逐档扫光标速度，既要看松手后的自由飞行（决策120 量的就是这一段），也要看握住期本身。
    if wants("throw") {
        for step in [0.02, 0.05, 0.10, 0.20] {
            var s = PhysicsSettings()
            s.maxBalloonCount = 4
            let big = DisplayRegion(id: 9, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
            let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 1812))
            let empty = ObstacleSnapshot(timestamp: 0, displays: [big], windows: [])
            _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
            while world.balloonCount < 1 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
            let id = world.allIDs[0]
            world.translate(id: id, by: Vector2(x: 4, y: 10) - world.debugBody(of: id)!.centroid)
            world.setVelocity(of: id, .zero)
            for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
            var point = world.debugBody(of: id)!.centroid
            var held = BandJumpPeak(), flight = BandJumpPeak()
            var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point)]
            for f in 0..<30 {
                point = point + Vector2(x: step, y: 0)
                commands.append(.grabMove(worldPoint: point))
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: commands)
                commands = []
                held.observe(world, frame: f, ids: [id])
            }
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: [.grabEnd])
            var releaseSpeed = 0.0
            for f in 0..<240 {
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: [])
                if f == 0 { releaseSpeed = world.debugBody(of: id)?.centerVelocity.length ?? 0 }
                flight.observe(world, frame: f, ids: [id])
            }
            let label = String(format: "%.0f", step * 60)
            report("抛掷握住期(光标\(label)m每s)", held.peak, held.peakFrame, "光标每帧走\(Int(step * 1000)) mm")
            report("抛掷松手后(光标\(label)m每s)", flight.peak, flight.peakFrame,
                   String(format: "松手瞬间质心速度%.2f m/s", releaseSpeed))
        }
    }

    // --- 场景四：拖动跟随（`dragBegin`那条路径，子步内另有10 m/s·dt的限幅）---
    if wants("drag") {
        for step in [0.05, 0.20] {
            var s = PhysicsSettings()
            s.maxBalloonCount = 4
            let big = DisplayRegion(id: 9, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
            let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 1813))
            let empty = ObstacleSnapshot(timestamp: 0, displays: [big], windows: [])
            _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
            while world.balloonCount < 1 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
            let id = world.allIDs[0]
            world.translate(id: id, by: Vector2(x: 4, y: 10) - world.debugBody(of: id)!.centroid)
            world.setVelocity(of: id, .zero)
            for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
            var point = world.debugBody(of: id)!.centroid
            var held = BandJumpPeak()
            var commands: [WorldCommand] = [.dragBegin(id: id, worldPoint: point)]
            for f in 0..<40 {
                point = point + Vector2(x: step, y: 0)
                commands.append(.dragMove(worldPoint: point))
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: commands)
                commands = []
                held.observe(world, frame: f, ids: [id])
            }
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: [.dragEnd])
            report(String(format: "拖动跟随(光标%.0fm每s)", step * 60), held.peak, held.peakFrame,
                   "光标每帧走\(Int(step * 1000)) mm")
        }
    }

    // --- 场景五：退避成立那一帧（异常侧，PROJECT_STATUS 第八节量到96到123 mm）---
    // 复现口径与 `data/investigations/wip-merge-retreat-half/README.md` 同一条：`--band 0.95`，
    // 250帧内4只球因「压扁」退避、普通层最大亏空0.723、最大单帧质心位移97.5 mm。
    // `--shrink-at` 之后窗口缩到半带，退避解除走的是产品里真正的 `returnToNormal`（决策169 那条路径）。
    if wants("retreat") {
        var s = PhysicsSettings()
        s.maxBalloonCount = 200
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 20260917))
        let empty = ObstacleSnapshot(timestamp: 0, displays: [bandDisplay], windows: [])
        let obstacles = ObstacleSnapshot(timestamp: 1, displays: [bandDisplay], windows: bandWindows(band: 0.95, cols: 3))
        let shrunk = ObstacleSnapshot(timestamp: 2, displays: [bandDisplay], windows: bandWindows(band: 0.30, cols: 3))
        let shrinkAt = 400
        _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 6)])
        while world.balloonCount < 6 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        var previous: [BalloonID: Vector2] = [:]
        var onsetFrame: [BalloonID: Int] = [:]
        var onsetDeficit: [BalloonID: Double] = [:]
        var onsetPeak: [BalloonID: Double] = [:]
        var onsetTravel: [BalloonID: Vector2] = [:]
        var backFrame: [BalloonID: Int] = [:]
        var backPeak: [BalloonID: Double] = [:]
        var lastDeficit: [BalloonID: Double] = [:]
        var peak = 0.0, peakFrame = -1
        var backOverall = 0.0, backOverallFrame = -1
        for id in world.allIDs { previous[id] = world.debugBody(of: id)?.centroid }
        for f in 0..<600 {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: f >= shrinkAt ? shrunk : obstacles, commands: [])
            for id in world.allIDs {
                guard let c = world.debugBody(of: id)?.centroid, let p = world.bandProbe(id) else { continue }
                let d = previous[id].map { $0.distance(to: c) } ?? 0
                previous[id] = c
                let retreated = world.bandReason(id) != "-"
                if retreated && onsetFrame[id] == nil {
                    onsetFrame[id] = f
                    onsetDeficit[id] = lastDeficit[id] ?? p.deficit
                    onsetTravel[id] = c
                }
                if !retreated, onsetFrame[id] != nil, backFrame[id] == nil, f > shrinkAt { backFrame[id] = f }
                lastDeficit[id] = p.deficit
                // 退避成立那一帧起算的30帧窗口：换层发生在帧末，压强骤释的位移出现在随后几帧
                if let of = onsetFrame[id], f >= of, f <= of + 30 {
                    onsetPeak[id] = Swift.max(onsetPeak[id] ?? 0, d)
                    if d > peak { peak = d; peakFrame = f }
                }
                if let bf = backFrame[id], f >= bf, f <= bf + 30 {
                    backPeak[id] = Swift.max(backPeak[id] ?? 0, d)
                    if d > backOverall { backOverall = d; backOverallFrame = f }
                }
                // 退避后30帧飞了多远（PROJECT_STATUS：约30帧飞掉1.5 m）
                if let of = onsetFrame[id], f == of + 30, let start = onsetTravel[id] {
                    print(String(format: "  球%d 退避后30帧飞行距离%.0f mm", id, start.distance(to: c) * 1000))
                }
            }
        }
        for id in world.allIDs.sorted() {
            print(String(format: "  球%d 退避帧%@ 退避时亏空%@ 退避起30帧内峰值%.1f mm；返回帧%@ 返回起30帧内峰值%.1f mm", id,
                         onsetFrame[id].map { "\($0)" } ?? "从未",
                         onsetDeficit[id].map { String(format: "%.3f", $0) } ?? "-",
                         (onsetPeak[id] ?? 0) * 1000,
                         backFrame[id].map { "\($0)" } ?? "从未",
                         (backPeak[id] ?? 0) * 1000))
        }
        report("退避成立那一帧", peak, peakFrame, "横带95%、3窗、6球；退避起30帧窗口内的最大值")
        report("返回普通层那一帧", backOverall, backOverallFrame, "窗口缩到30%后走 returnToNormal")
    }

    // --- 场景六：决策169 的382 mm 构造（球埋在窗口里被送回普通层）---
    // 现产品路径不再无条件回层（决策169 改成了重叠门限），所以用显式`setLayer`把同一个几何构造出来：
    // 埋在窗口正中的球一回普通层，接触求解就要在一帧里推平整份穿透。
    if wants("teleport") {
        var s = PhysicsSettings()
        s.maxBalloonCount = 4
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 1814))
        let f = bandDisplay.frame
        let window = WindowObstacle(id: 900, frame: BoardRect(x: f.minX, y: f.minY, width: f.width, height: f.height * 0.9),
                                    previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
        let obstacles = ObstacleSnapshot(timestamp: 1, displays: [bandDisplay], windows: [window])
        let empty = ObstacleSnapshot(timestamp: 0, displays: [bandDisplay], windows: [])
        _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        while world.balloonCount < 1 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        let id = world.allIDs[0]
        for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        // 先送到后方层，再摆进窗口正中央，让它安静地埋着
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.setLayer(ids: [id], layer: .behind)])
        world.translate(id: id, by: Vector2(x: window.frame.minX + window.frame.width * 0.5,
                                            y: window.frame.minY + window.frame.height * 0.5)
                                  - world.debugBody(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        var jump = BandJumpPeak()
        jump.previous[id] = world.debugBody(of: id)!.centroid
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.setLayer(ids: [id], layer: .normal)])
        jump.observe(world, frame: 0, ids: [id])
        for k in 1..<120 {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            jump.observe(world, frame: k, ids: [id])
        }
        report("决策169构造", jump.peak, jump.peakFrame, "埋在90%窗口正中的球被送回普通层")
    }
    // --- 场景七：`press_main.swift --throwtest` 的同一条序列，用来查这道闸有没有碰到抛掷 ---
    // 决策120 的验收数字就是从那条序列出来的，必须逐位不变，所以要能把「哪一帧被夹了」打出来。
    if wants("throwtest") {
        let big = DisplayRegion(id: 9, frame: BoardRect(x: 0, y: 0, width: 20, height: 20))
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let empty = ObstacleSnapshot(timestamp: 0, displays: [big], windows: [])
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: empty,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        while snap.balloons.isEmpty { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        let id = snap.balloons.last!.id
        world.translate(id: id, by: Vector2(x: 4, y: 10) - world.debugBody(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        var cmds: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: .toEmpty, cursor: nil)]
        for _ in 0..<420 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: cmds); cmds = [] }
        for _ in 0..<2 {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: [.inflate(id: id, mode: .once, cursor: nil)])
            for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        }
        var point = world.debugBody(of: id)!.centroid
        var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point)]
        for _ in 0..<30 {
            point = point + Vector2(x: 0.05, y: 0)
            commands.append(.grabMove(worldPoint: point))
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: commands)
            commands = []
        }
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: [.grabEnd])
        let verbose = argv.contains("--verbose")
        for k in 0..<240 {
            let sn = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: [])
            // `--verbose`：松手后逐帧打退避状态。查「这道闸是被哪一条点起来的」时用，
            // 本次就是靠它查出「气量近零的球会同帧退避又返回、把限速窗口点亮0.35秒」。
            if verbose, k < 12, let st = world.bandRetreatState(id) {
                print(String(format: "   松手后%d帧 tick%d 层=%@ 退避=%@ 限速余%.3f 进普通层余%.3f 接触%d",
                             k, sn.tick, st.layer.rawValue, st.retreated ? "是" : "否",
                             st.speedLimit, st.normalEntry, st.contacts))
            }
        }
        print(String(format: "  抛掷序列：夹住%d次", world.frameDisplacementClampCount))
        for r in world.frameDisplacementClampLog.prefix(12) {
            print(String(format: "   帧%d 球%d 来路%@ 原始%.1f mm 夹掉%.1f mm",
                         r.tick, r.balloonID, r.cause.rawValue, r.rawDisplacement * 1000, r.clamped * 1000))
        }
    }
    print(String(format: "（一帧=%.2f ms；40 mm/帧等效2.40 m/s）", frameMs))
}

// MARK: - 「挤压」返回门限的一档扫描（`--squeeze-release`）

/// 「落定」判据：质心速度低于这个值（m/s）连续30帧。可用 `--calm` 改，`--settle-cap` 改上限帧数。
var squeezeCalmSpeed = 0.01
var squeezeSettleCap = 900
var squeezeTraceSettle = false

/// `Resources/meshes` 下的全部资产（treble、notes 这些非内置形状要先注册才能出生）。
func bandLoadMeshes() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    var assets: [BalloonMeshAsset] = []
    if let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) {
        for name in names.sorted() where name.hasSuffix(".balloonmesh") {
            if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
               let a = try? BalloonMeshAsset.load(data) { assets.append(a) }
        }
    }
    return assets
}

/// 一次「挤压退避已成立 → 致压窗口缩回到只盖住包围盒 X% → 看它回不回来」的读数。
struct SqueezeReleaseRun {
    var retreatFrame = -1
    var retreatReason = "-"
    /// 缩窗那一帧的返回重叠比。判据直接比的就是这个量，它的分母是包围盒外扩18 mm 的安全区面积，
    /// 所以与「盖住包围盒 X%」不是同一个数（round 上约为 0.05 + 0.90·X）。
    var overlapAtShrink = 0.0
    /// 返回帧（相对缩窗帧的偏移）。-1 表示在观察窗口内从未返回。
    var returnDelay = -1
    /// 返回后120帧内的最大面积亏空与最大挤压量：判「窗口是不是又在挤它」。
    var peakDeficit = 0.0
    var peakSqueeze = 0.0
    /// 返回后120帧内窗口接触数的峰值（0 表示窗口根本没碰到它）。
    var peakWindowContacts = 0
    /// 返回后300帧内的再退避帧（相对返回帧），-1 表示没有。
    var reRetreatDelay = -1
    /// 返回之后的换层次数（振荡判据：正常是0，回去又被赶走就不是0）。
    var flipsAfterReturn = 0
    /// 从退避成立到「落定」用了多少帧；-1 表示这一档根本没走到退避、或在 `--settle-cap` 帧内没落定，整行作废。
    var settleFrames = 0
}

/// 一次扫描。`coverX` 是缩回后窗口盖住气球包围盒的比例，`threshold` 是返回门限。
/// 几何沿用 `--grow --pin-top`：横带的下边缘往下压，把停在底墙上的气球对夹——
/// 这是唯一会走到「挤压」那条退避的构造（居中生长太柔和，只会走「压扁」，见 `bandGrowDiagnostics`）。
func squeezeReleaseRun(shape: BalloonShape, assets: [BalloonMeshAsset],
                       coverX: Double, threshold: Double,
                       holdFrames: Int = 30, observeFrames: Int = 420) -> SqueezeReleaseRun {
    // 第一段（把球压到退避）一律用「永不返回」，好让各档门限在缩窗之前走的是**同一条轨迹**；
    // 门限只在缩窗那一刻才置成被扫的值。负数即永不返回（`overlap / area` 恒 ≥ 0）。
    func setThreshold(_ v: Double) {
        PhysicsWorld.crushReleaseMaxOverlap = v
        RetreatStateMachine.squeezeReleaseMaxOverlap = v
    }
    // 存下产品默认值再改，免得这里写死一份、内核改了默认值之后两边对不上
    let savedCrush = PhysicsWorld.crushReleaseMaxOverlap
    let savedSqueeze = RetreatStateMachine.squeezeReleaseMaxOverlap
    setThreshold(-1)
    defer {
        PhysicsWorld.crushReleaseMaxOverlap = savedCrush
        RetreatStateMachine.squeezeReleaseMaxOverlap = savedSqueeze
    }
    var settings = PhysicsSettings()
    settings.maxBalloonCount = 8
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
    let empty = ObstacleSnapshot(timestamp: 0, displays: [bandDisplay], windows: [])
    var commands: [WorldCommand] = assets.map { .registerMesh($0) }
    commands.append(.addBalloon(shape: shape, color: .ice, count: 1))
    _ = world.step(realElapsed: 0, obstacles: empty, commands: commands)
    while world.balloonCount < 1 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
    let id = world.allIDs[0]
    guard let body = world.debugBody(of: id) else { return SqueezeReleaseRun() }
    world.translate(id: id, by: Vector2(x: bandDisplay.frame.width / 2, y: 0.20) - body.centroid)
    world.setVelocity(of: id, .zero)
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }

    var out = SqueezeReleaseRun()
    let f = bandDisplay.frame
    let top = f.minY + (f.height + f.height * 0.60) / 2   // `--pin-top`：上边缘钉住，只有下边缘往下走
    let seconds = 4.0
    var previous: BoardRect? = nil
    var frozen: BoardRect? = nil                          // 退避成立之后窗口不再继续长，免得多一个变量
    var layer: BalloonLayer? = nil
    var flips = 0

    // 第一段：把窗口压下来，等「挤压」退避成立，再**等它落定**。
    // 不能只等固定帧数：退避那一刻球还带着压强，30帧里能飞掉约1 m（PROJECT_STATUS 第八节，
    // 决策181 的位移上限只消掉单帧瞬移、不消掉那股速度），此时量到的包围盒在半空中，
    // 按它摆窗口就等于「窗口追着飞行中的球」，缩窗之后球一落地就自己掉出窗口、门限形同虚设。
    // 判据取「质心速度连续30帧低于 `--calm`（默认10 mm/s）」，上限 `--settle-cap` 帧（默认900）。
    var k = 0
    var calm = 0
    while out.retreatFrame < 0 || k < out.retreatFrame + holdFrames || calm < 30 {
        let rect: BoardRect
        if let fr = frozen {
            rect = fr
        } else {
            let t = Swift.min(Double(k) / (seconds * 60), 1.0)
            let h = f.height * (0.60 + (0.95 - 0.60) * t)
            rect = BoardRect(x: f.minX, y: top - h, width: f.width, height: h)
        }
        let win = WindowObstacle(id: 701, frame: rect, previousFrame: previous,
                                 velocity: Vector2(x: 0, y: previous.map { (rect.minY - $0.minY) * 60 } ?? 0),
                                 layer: .normal, cornerRadius: 0.0012)
        previous = rect
        let snap = world.step(realElapsed: 1.0 / 60.0,
                              obstacles: ObstacleSnapshot(timestamp: Double(k) / 60.0, displays: [bandDisplay], windows: [win]),
                              commands: [])
        if let b = snap.balloons.first {
            if let pl = layer, pl != b.layer { flips += 1 }
            layer = b.layer
        }
        let reason = world.bandReason(id)
        if reason != "-" && out.retreatFrame < 0 {
            out.retreatFrame = k
            out.retreatReason = reason
            frozen = rect
        }
        if out.retreatFrame >= 0, let v = world.debugBody(of: id)?.centerVelocity.length {
            calm = v < squeezeCalmSpeed ? calm + 1 : 0
            if squeezeTraceSettle && k % 30 == 0 {
                print(String(format: "  [落定追踪] 帧%d 速度%.4f m/s 连续静止%d", k, v, calm))
            }
        }
        k += 1
        if k > squeezeSettleCap { out.settleFrames = -1; return out }   // 落不定的场景整行作废，settleFrames=-1
    }
    out.settleFrames = k - out.retreatFrame

    // 第二段：窗口缩回到只盖住包围盒 coverX。上边缘不动、只把下边缘往上收，
    // `previousFrame` 填成与当前相同即「窗口早就在这儿」，让接触在返回那一帧全额施加（更严的一侧）。
    guard let box = world.debugBody(of: id)?.boundingBox else { return out }
    let bottom = box.maxY - coverX * box.height
    let shrunk = BoardRect(x: f.minX, y: bottom, width: f.width, height: Swift.max(top - bottom, 1e-4))
    let shrunkWindow = WindowObstacle(id: 701, frame: shrunk, previousFrame: shrunk, velocity: .zero,
                                      layer: .normal, cornerRadius: 0.0012)
    let after = ObstacleSnapshot(timestamp: 99, displays: [bandDisplay], windows: [shrunkWindow])
    // 缩窗那一刻的重叠比：按判据自己的口径（包围盒外扩安全余量后的面积）现算，
    // 不能等步进完再读——门限一旦放行，球就已经动起来了，读到的是返回之后的几何。
    let zone = box.expanded(by: RetreatStateMachine.safetyMargin)
    let ox0 = Swift.max(shrunk.minX, zone.minX), ox1 = Swift.min(shrunk.maxX, zone.maxX)
    let oy0 = Swift.max(shrunk.minY, zone.minY), oy1 = Swift.min(shrunk.maxY, zone.maxY)
    out.overlapAtShrink = (ox1 > ox0 && oy1 > oy0 ? (ox1 - ox0) * (oy1 - oy0) : 0)
        / Swift.max(zone.width * zone.height, 1e-12)
    setThreshold(threshold)
    var returned = -1
    for j in 0..<observeFrames {
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: after, commands: [])
        guard let p = world.bandProbe(id), let b = snap.balloons.first else { continue }
        if let pl = layer, pl != b.layer { flips += 1; if returned >= 0 { out.flipsAfterReturn += 1 } }
        layer = b.layer
        let reason = world.bandReason(id)
        if returned < 0 {
            if reason == "-" { returned = j; out.returnDelay = j }
        } else {
            if j - returned <= 120 {
                out.peakDeficit = Swift.max(out.peakDeficit, p.deficit)
                out.peakSqueeze = Swift.max(out.peakSqueeze, p.squeeze)
                out.peakWindowContacts = Swift.max(out.peakWindowContacts, p.windowContacts)
            }
            if reason != "-" && out.reRetreatDelay < 0 && j - returned <= 300 { out.reRetreatDelay = j - returned }
        }
    }
    return out
}

/// 门限 × 缩回比例 × 形状的全组合。`--truth` 只跑门限1.0 那一列（地面真相：窗口到底还挤不挤它）。
func squeezeReleaseDiagnostics() {
    let argv = CommandLine.arguments
    func value(_ name: String) -> String? {
        guard let k = argv.firstIndex(of: name), k + 1 < argv.count else { return nil }
        return argv[k + 1]
    }
    let assets = bandLoadMeshes()
    var shapes: [BalloonShape] = ["round", "treble", "notes"].compactMap { BalloonShape(rawValue: $0) }
    if let v = value("--shapes") { shapes = v.split(separator: ",").compactMap { BalloonShape(rawValue: String($0)) } }
    var covers = [0.0, 0.10, 0.20, 0.25, 0.30, 0.40, 0.50, 0.60, 0.70]
    if let v = value("--covers") { covers = v.split(separator: ",").compactMap { Double($0) } }
    var thresholds = [0.15, 0.20, 0.25, 0.30, 0.35, 0.40, 0.50]
    if let v = value("--thresholds") { thresholds = v.split(separator: ",").compactMap { Double($0) } }
    if argv.contains("--truth") { thresholds = [1.0] }
    if let v = value("--calm"), let d = Double(v) { squeezeCalmSpeed = d }
    if let v = value("--settle-cap"), let d = Int(v) { squeezeSettleCap = d }
    squeezeTraceSettle = argv.contains("--trace-settle")
    let s = PhysicsSettings()
    print(String(format: "挤压门限%.2f 亏空门限%.2f；判据(a)「已松开」＝返回后120帧亏空<%.3f 且挤压<%.3f",
                 s.squeezeThreshold, s.areaDeficitThreshold, s.areaDeficitThreshold / 2, s.squeezeThreshold / 2))
    print("形状\t缩回X\t门限\t重叠比\t退避帧\t成因\t落定帧\t返回延迟\t峰值亏空\t峰值挤压\t窗口接触\t再退避\t返回后换层")
    for shape in shapes {
        for x in covers {
            for t in thresholds {
                let r = squeezeReleaseRun(shape: shape, assets: assets, coverX: x, threshold: t)
                print(String(format: "%@\t%.2f\t%.2f\t%.3f\t%@\t%@\t%@\t%@\t%.3f\t%.3f\t%d\t%@\t%d",
                             shape.rawValue, x, t, r.overlapAtShrink,
                             r.retreatFrame >= 0 ? "\(r.retreatFrame)" : "从未", r.retreatReason,
                             r.settleFrames >= 0 ? "\(r.settleFrames)" : "落不定",
                             r.returnDelay >= 0 ? "\(r.returnDelay)" : "从未",
                             r.peakDeficit, r.peakSqueeze, r.peakWindowContacts,
                             r.reRetreatDelay >= 0 ? "\(r.reRetreatDelay)" : "无", r.flipsAfterReturn))
                fflush(stdout)
            }
        }
    }
}

// 全局：`--squeeze-threshold <x>` 把「挤压」这条的返回门限设成 x。
// A/B 对照要的就是「同一条命令、只换这一个数」，所以放在模式分发之前。
// （`--squeeze-release` 自己逐格设门限，不看这个值。）
if let k = CommandLine.arguments.firstIndex(of: "--squeeze-threshold"), k + 1 < CommandLine.arguments.count,
   let d = Double(CommandLine.arguments[k + 1]) {
    RetreatStateMachine.squeezeReleaseMaxOverlap = d
}

if CommandLine.arguments.contains("--squeeze-release") {
    squeezeReleaseDiagnostics()
} else if CommandLine.arguments.contains("--dispcap") {
    bandDisplacementCapDiagnostics()
} else if CommandLine.arguments.contains("--rotate") {
    bandRotationDiagnostics()
} else if CommandLine.arguments.contains("--sweep") {
    bandSweepDiagnostics()
} else if CommandLine.arguments.contains("--grow") {
    bandGrowDiagnostics()
} else {
    bandDiagnostics()
}
