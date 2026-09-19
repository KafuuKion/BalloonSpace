import Foundation

// 「退避闪动与钻缝」的场景化复现（需求方 1.1.0 实机反馈第 4、5 条，2026-09-18 夜）。
//
// 与既有探针的分工：`band_main --squeeze-release` 扫的是「窗口缩回到盖住 X% 之后回不回来」，
// 它把窗口冻住、只问一次「回不回」；需求方报的是**回去之后又被赶走、来回跳**，
// 以及**退避之后主动钻进比自己窄的缝**。这两件事都要连续几百帧、看换层的**序列**才量得出来，
// 所以另起一份。三个场景：
//   --press  一扇窗口从屏幕上方匀速压下来直到球退避，再停住（第 4 条的原型）
//   --gap    两扇窗口之间留一条比球窄的缝（0.5/0.7/0.9 倍球宽），球从上方落下（第 5 条的原型）
//   --slide  窗口在球上方左右滑动（第 4 条里「窗口挤着它」的动态版）
// 七个形状全跑（需求方第 11 条：修复时测全部气球）。
//
// 量什么（每场景每形状一行）：
//   换层次数与「每 10 s 换层次数」、换层时刻的面积比、全程最小面积比、退避后停留时间分布。
// 面积比 = 1 - `standardAreaDeficit()`，未挤压为 1.00。

/// 显示器口径与 `band_main` 一致（13.6 英寸、1:8 等效），两份探针的数字才能互相印证。
let flickerDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
let flickerCornerRadius = 0.0012
let flickerTrace = CommandLine.arguments.contains("--trace")

func flickerLoadMeshes() -> [BalloonMeshAsset] {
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

extension PhysicsWorld {
    /// 退避成因（与 `band_main.bandReason` 同一口径，多认「后层出生」与「仅移动一次」两条）。
    func flickerReason(_ id: BalloonID) -> String {
        guard let b = balloons.first(where: { $0.id == id }), b.retreat.isRetreated else { return "-" }
        if b.retreat.isCrowded { return "拥挤" }
        if b.retreat.isCovered { return "遮盖" }
        if b.retreat.isCrushed { return "压扁" }
        if b.retreat.isSpawnedBehind { return "后层出生" }
        if b.retreat.isManualOnce { return "仅移动一次" }
        return "挤压"
    }

    /// 这一帧的读数：面积比、层级、成因、返回判据看的那个重叠比、窗口接触数。
    func flickerProbe(_ id: BalloonID) -> (areaRatio: Double, layer: BalloonLayer, reason: String,
                                           blockerOverlap: Double, allOverlap: Double,
                                           windowContacts: Int, centroid: Vector2, width: Double,
                                           squeeze: Double)? {
        guard let b = balloons.first(where: { $0.id == id }) else { return nil }
        let zone = b.body.boundingBox.expanded(by: RetreatStateMachine.safetyMargin)
        let area = Swift.max(zone.width * zone.height, 1e-12)
        func overlap(_ include: (WindowObstacle) -> Bool) -> Double {
            var sum = 0.0
            for w in lastObstacles.windows where include(w) {
                let x0 = Swift.max(w.frame.minX, zone.minX), x1 = Swift.min(w.frame.maxX, zone.maxX)
                let y0 = Swift.max(w.frame.minY, zone.minY), y1 = Swift.min(w.frame.maxY, zone.maxY)
                if x1 > x0 && y1 > y0 { sum += (x1 - x0) * (y1 - y0) }
            }
            return sum / area
        }
        let blockers = b.retreat.blockerIDs
        return (1.0 - b.body.standardAreaDeficit(), b.layer, flickerReason(id),
                overlap { blockers.contains($0.id) }, overlap { $0.layer == .normal },
                b.frameContacts.filter { $0.windowID != nil }.count,
                b.body.boundingBox.center, b.body.boundingBox.width,
                b.body.worstSqueezeFraction())
    }
}

/// 一次跑的统计：换层序列、面积比、停留时长。
struct FlickerStats {
    var frames = 0
    /// 换层次数（普通层 ↔ 退避层，任一方向都算一次）。
    var flips = 0
    /// 换层那一帧的面积比。
    var areaAtFlip: [Double] = []
    var minArea = 1.0
    /// 每一段「退避中」的帧数。
    var dwellFrames: [Int] = []
    /// 每一段「回到普通层」的帧数（回去之后多快又被赶走）。
    var normalFrames: [Int] = []
    /// 退避成因直方图。
    var reasons: [String: Int] = [:]
    /// 全程见过的最小「自由缝宽 / 球宽」（只在 --gap 里有意义）。
    var minGapRatio = Double.infinity
    /// 球身真的探进缝里那些帧的最小面积比（「挤成不合理的形状」的量具）。
    var minAreaInGap = Double.infinity
    /// **回到普通层之后 120 帧里的最小面积比**。这是「回去的那一刻窗口是不是立刻重新挤它」
    /// 的直接量具：判据说「可以回去了」，回去之后却马上被压到只剩两三成面积，就说明判据量错了东西。
    var minAreaAfterReturn = Double.infinity
    /// 回到普通层之后 300 帧内又退避的次数。
    var reRetreats = 0
    private var lastRetreated: Bool?
    private var segment = 0
    private var sinceReturn = -1

    mutating func observe(areaRatio: Double, retreated: Bool, reason: String) {
        frames += 1
        minArea = Swift.min(minArea, areaRatio)
        if reason != "-" { reasons[reason, default: 0] += 1 }
        if sinceReturn >= 0 {
            if sinceReturn < 120 { minAreaAfterReturn = Swift.min(minAreaAfterReturn, areaRatio) }
            if retreated && sinceReturn < 300 { reRetreats += 1; sinceReturn = -1 } else { sinceReturn += 1 }
        }
        if let p = lastRetreated, p, !retreated { sinceReturn = 0 }
        if let previous = lastRetreated {
            if previous != retreated {
                flips += 1
                areaAtFlip.append(areaRatio)
                if previous { dwellFrames.append(segment) } else { normalFrames.append(segment) }
                segment = 1
            } else {
                segment += 1
            }
        } else {
            segment = 1
        }
        lastRetreated = retreated
    }

    /// 最后一段没有收尾的也算进去（否则「一直待着不回来」那种最长的一段被丢掉）。
    mutating func finish() {
        guard let last = lastRetreated else { return }
        if last { dwellFrames.append(segment) } else { normalFrames.append(segment) }
    }

    var flipsPer10s: Double { frames > 0 ? Double(flips) * 600.0 / Double(frames) : 0 }
    var meanAreaAtFlip: Double {
        areaAtFlip.isEmpty ? 1.0 : areaAtFlip.reduce(0, +) / Double(areaAtFlip.count)
    }
    var minAreaAtFlip: Double { areaAtFlip.min() ?? 1.0 }
    /// 停留时长（秒）的最小/中位/最大。
    func dwellSeconds() -> (min: Double, median: Double, max: Double) {
        guard !dwellFrames.isEmpty else { return (0, 0, 0) }
        let s = dwellFrames.sorted()
        return (Double(s[0]) / 60.0, Double(s[s.count / 2]) / 60.0, Double(s[s.count - 1]) / 60.0)
    }
    var dominantReason: String {
        reasons.max { a, b in a.value < b.value }?.key ?? "-"
    }
}

/// 建一个世界并放一只指定形状的球，等它落定。返回 (world, id, 静止时的包围盒)。
func flickerMakeWorld(shape: BalloonShape, assets: [BalloonMeshAsset], seed: UInt64,
                      at target: Vector2?, settle: Int = 180) -> (PhysicsWorld, BalloonID, BoardRect)? {
    var settings = PhysicsSettings()
    settings.maxBalloonCount = 8
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: seed))
    let empty = ObstacleSnapshot(timestamp: 0, displays: [flickerDisplay], windows: [])
    var commands: [WorldCommand] = assets.map { .registerMesh($0) }
    commands.append(.addBalloon(shape: shape, color: .ice, count: 1))
    _ = world.step(realElapsed: 0, obstacles: empty, commands: commands)
    var guard0 = 0
    while world.balloonCount < 1 && guard0 < 120 {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: [])
        guard0 += 1
    }
    guard let body = world.debugBody(of: world.allIDs.first ?? -1) else { return nil }
    let id = world.allIDs[0]
    if let t = target {
        world.translate(id: id, by: t - body.centroid)
        world.setVelocity(of: id, .zero)
    }
    for _ in 0..<settle { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
    guard let settled = world.debugBody(of: id)?.boundingBox else { return nil }
    return (world, id, settled)
}

/// 场景一：一扇窗口从屏幕上方匀速压下来直到球退避，再停住。
///
/// 球停在屏幕中偏下、贴底墙，窗口下边缘从天花板匀速往下走（`--press-speed` 点每秒，默认 300），
/// **压到球退避、或者压到设定的深度**那一帧停住，此后观察 `--observe` 帧（默认 1200 帧＝20 s）。
///
/// 为什么要有「深度」这一档：一扇铺满屏宽、一压到底的窗口会把球整只盖住，重叠比恒为 1.000，
/// 四条返回判据一条也不会成立——球安安静静待在退避层，**量不到任何跳动**（实测 round：
/// 退避后 300 帧 0 换层）。需求方看到的「窗口挤着气球时频繁跳动」发生在**窗口只压住球一截**
/// 的时候，所以深度要能扫（`--press-depth`，窗口下边缘越过球顶多少个球高，默认 0.55），
/// 窗口宽度也要能收（`--press-width`，占屏宽的比例，默认 0.60：只有窗口比球宽不了太多，
/// `driftOutOfCover`才推得动它、重叠比才会在门限上下来回穿）。
func flickerPressRun(shape: BalloonShape, assets: [BalloonMeshAsset],
                     speedPointsPerSecond: Double, depth: Double, widthFraction: Double,
                     observeFrames: Int) -> FlickerStats {
    var stats = FlickerStats()
    let f = flickerDisplay.frame
    guard let (world, id, box) = flickerMakeWorld(shape: shape, assets: assets, seed: 20260918,
                                                  at: Vector2(x: f.width / 2, y: 0.20)) else { return stats }
    let speed = speedPointsPerSecond / 735.7                     // 点每秒 → 米每秒
    let stopAt = box.maxY - depth * box.height                   // 窗口下边缘压到这儿就停
    let winW = f.width * widthFraction
    let winX = f.minX + (f.width - winW) / 2
    var bottom = f.maxY                                          // 窗口下边缘，从天花板开始往下走
    var previous: BoardRect? = nil
    var frozen = false
    var k = 0
    let dt = 1.0 / 60.0
    let pressCap = 1800
    while k < pressCap + observeFrames {
        if !frozen { bottom = Swift.max(stopAt, f.maxY - speed * Double(k) * dt) }
        let rect = BoardRect(x: winX, y: bottom, width: winW, height: Swift.max(f.maxY - bottom, 1e-4))
        let win = WindowObstacle(id: 801, frame: rect, previousFrame: previous,
                                 velocity: Vector2(x: 0, y: previous.map { (rect.minY - $0.minY) * 60 } ?? 0),
                                 layer: .normal, cornerRadius: flickerCornerRadius)
        previous = rect
        _ = world.step(realElapsed: dt,
                       obstacles: ObstacleSnapshot(timestamp: Double(k) * dt, displays: [flickerDisplay], windows: [win]),
                       commands: [])
        guard let p = world.flickerProbe(id) else { k += 1; continue }
        if flickerTrace && (k % 10 == 0 || frozen) {
            print(String(format: "  [追踪] 帧%d 窗下沿%.3f 心(%.3f,%.3f) 面积比%.3f 层%@ 成因%@ 致压重叠%.3f 全窗重叠%.3f 接触%d 挤压量%.3f",
                         k, bottom, p.centroid.x, p.centroid.y, p.areaRatio, p.layer.rawValue, p.reason,
                         p.blockerOverlap, p.allOverlap, p.windowContacts, p.squeeze))
        }
        if !frozen {
            if p.reason != "-" { frozen = true; k = pressCap }   // 退避成立：窗口停住，进入观察段
            else if bottom <= stopAt + 1e-9 { frozen = true; k = pressCap }
        } else {
            stats.observe(areaRatio: p.areaRatio, retreated: p.reason != "-", reason: p.reason)
        }
        k += 1
    }
    stats.finish()
    return stats
}

/// 场景二：两扇窗口之间留一条比球窄的缝，球从上方被压下来。
///
/// 需求方第5条的原话是「气球从屏幕上方**被窗口挤压直到退避后**，会寻找窗口之间任何缝隙主动挤进去」，
/// 所以光让球自由落体到两扇窗口上是复现不出来的（实测：球落到左窗顶上就停住，面积比全程 1.000、
/// 0 次换层）——**先得有那一次退避**。这里的几何是三扇窗：下面两扇左右并排、中间留一条宽
/// `ratio × 球宽` 的竖缝；上面一扇从天花板压下来，把球按在左窗顶上直到退避（或压到
/// `--gap-depth` 球高，默认 1.0），然后三扇都不动，观察 `--observe` 帧。
///
/// 量「钻缝」：球的包围盒横跨缝口、并且质心已经低于下面两扇窗的顶边时，记下
/// 「自由缝宽 / 球宽」与当时的面积比——这两个数就是「把自己挤成不合理的形状」的量具。
func flickerGapRun(shape: BalloonShape, assets: [BalloonMeshAsset],
                   ratio: Double, depth: Double, observeFrames: Int) -> FlickerStats {
    var stats = FlickerStats()
    let f = flickerDisplay.frame
    guard let (world, id, box) = flickerMakeWorld(shape: shape, assets: assets, seed: 20260918,
                                                  at: nil, settle: 120) else { return stats }
    let ballWidth = box.width
    let ballHeight = box.height
    let gap = ballWidth * ratio
    // 几何：屏幕中部一条**横带**被两扇窗口铺满，正中留一条宽 `ratio × 球宽` 的竖缝；
    // 球从横带上方落到缝旁边，再由一扇从天花板降下来的横带把它按下去。
    // 两条带都只有 0.22 屏高，三扇窗一共盖掉四成多，`windowLayerCrowding` 远在 1.0 以下——
    // 否则成因会变成「拥挤」，量到的就不是这一条了（实测：三扇大窗时 round 主因是拥挤、全程不动）。
    let bandBottom = f.minY + f.height * 0.30
    let bandHeight = f.height * 0.22
    let wallTop = bandBottom + bandHeight
    let leftW = (f.width - gap) / 2
    let left = BoardRect(x: f.minX, y: bandBottom, width: leftW, height: bandHeight)
    let right = BoardRect(x: f.minX + leftW + gap, y: bandBottom, width: leftW, height: bandHeight)
    // 球落在缝左边一个球宽处（离缝口有距离，才谈得上「主动去找」）
    world.translate(id: id, by: Vector2(x: left.maxX - ballWidth, y: wallTop + ballHeight * 0.9) - box.center)
    world.setVelocity(of: id, .zero)
    let base = [
        WindowObstacle(id: 811, frame: left, previousFrame: left, velocity: .zero,
                       layer: .normal, cornerRadius: flickerCornerRadius),
        WindowObstacle(id: 812, frame: right, previousFrame: right, velocity: .zero,
                       layer: .normal, cornerRadius: flickerCornerRadius)
    ]
    for _ in 0..<120 {
        _ = world.step(realElapsed: 1.0 / 60.0,
                       obstacles: ObstacleSnapshot(timestamp: 0, displays: [flickerDisplay], windows: base), commands: [])
    }
    guard let rest = world.debugBody(of: id)?.boundingBox else { return stats }
    let stopAt = rest.maxY - depth * rest.height
    let speed = 300.0 / 735.7
    var previous: BoardRect? = nil
    var frozen = false
    var ceiling = f.maxY
    var k = 0
    let dt = 1.0 / 60.0
    let pressCap = 1800
    while k < pressCap + observeFrames {
        if !frozen { ceiling = Swift.max(stopAt, f.maxY - speed * Double(k) * dt) }
        // 压下来的这一扇是**一条横带**而不是「从天花板到这儿」的大矩形：后者连同下面两扇一共盖掉
        // 九成屏幕，`windowLayerCrowding`直接过 1.0，退避成因变成「拥挤」，就量不到要量的那条了
        // （实测：三扇大窗时 round 的主因是拥挤、全程停在退避层不动）。
        let rect = BoardRect(x: f.minX, y: ceiling, width: f.width, height: bandHeight)
        let top = WindowObstacle(id: 813, frame: rect, previousFrame: previous,
                                 velocity: Vector2(x: 0, y: previous.map { (rect.minY - $0.minY) * 60 } ?? 0),
                                 layer: .normal, cornerRadius: flickerCornerRadius)
        previous = rect
        _ = world.step(realElapsed: dt,
                       obstacles: ObstacleSnapshot(timestamp: Double(k) * dt, displays: [flickerDisplay],
                                                   windows: base + [top]),
                       commands: [])
        guard let p = world.flickerProbe(id) else { k += 1; continue }
        if flickerTrace && k % 15 == 0 {
            print(String(format: "  [追踪] 帧%d 顶窗下沿%.3f 心(%.3f,%.3f) 面积比%.3f 层%@ 成因%@ 致压重叠%.3f 全窗重叠%.3f",
                         k, ceiling, p.centroid.x, p.centroid.y, p.areaRatio, p.layer.rawValue, p.reason,
                         p.blockerOverlap, p.allOverlap))
        }
        if !frozen {
            if p.reason != "-" || ceiling <= stopAt + 1e-9 { frozen = true; k = pressCap }
        } else {
            stats.observe(areaRatio: p.areaRatio, retreated: p.reason != "-", reason: p.reason)
            let span = BoardRect(x: p.centroid.x - p.width / 2, y: 0, width: p.width, height: 1)
            if span.minX < right.minX && span.maxX > left.maxX && p.centroid.y < wallTop {
                stats.minGapRatio = Swift.min(stats.minGapRatio, gap / Swift.max(ballWidth, 1e-9))
                stats.minAreaInGap = Swift.min(stats.minAreaInGap, p.areaRatio)
            }
        }
        k += 1
    }
    stats.finish()
    return stats
}

/// 场景三：窗口在球上方左右滑动。
///
/// 球贴底墙、靠在屏幕左缘（离左墙一个球宽），一扇高度盖住球全身、宽 45% 屏的窗口以
/// `--slide-speed`（默认 200 点每秒）左右来回。窗口扫到最左时把球顶在左墙上——窗口边缘与墙
/// 方向相反，正是「挤压」那条退避的触发构型；窗口再往右滑，挤压解除。
/// 一个来回就是一次「该退避 → 该返回」，最容易暴露「没有滞回」。
func flickerSlideRun(shape: BalloonShape, assets: [BalloonMeshAsset],
                     speedPointsPerSecond: Double, observeFrames: Int) -> FlickerStats {
    // `--slide-bite`：窗口左沿最左停在离左墙多少个球宽处（见下面 xNear）。
    var stats = FlickerStats()
    let f = flickerDisplay.frame
    guard let (world, id, box) = flickerMakeWorld(shape: shape, assets: assets, seed: 20260918,
                                                  at: nil, settle: 120) else { return stats }
    world.translate(id: id, by: Vector2(x: f.minX + box.width, y: f.minY + box.height / 2) - box.center)
    world.setVelocity(of: id, .zero)
    let empty = ObstacleSnapshot(timestamp: 0, displays: [flickerDisplay], windows: [])
    for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
    guard let rest = world.debugBody(of: id)?.boundingBox else { return stats }
    let speed = speedPointsPerSecond / 735.7
    let w = f.width * 0.45
    let h = rest.height * 1.60
    let y = rest.minY - rest.height * 0.30                     // 窗口竖向把球整只罩住
    // 行程：窗口左沿最左走到「离左墙 bite 个球宽」（bite<1 才真的把球顶在墙上、构成反向接触对），
    // 最右走到完全离开球。bite 默认 0.45：挤压量 q = 1 - bite 刚好越过 0.50 那条触发线。
    let bite = flickerArg("--slide-bite", 0.45)
    let xNear = f.minX + rest.width * bite
    let xFar = rest.maxX + rest.width * 1.20
    let travel = xFar - xNear
    var previous: BoardRect? = nil
    let dt = 1.0 / 60.0
    let period = 2 * travel / Swift.max(speed, 1e-9)
    for k in 0..<observeFrames {
        let t = (Double(k) * dt).truncatingRemainder(dividingBy: period)
        let x = t < period / 2 ? xFar - speed * t : xNear + speed * (t - period / 2)
        let rect = BoardRect(x: x, y: y, width: w, height: h)
        let win = WindowObstacle(id: 821, frame: rect, previousFrame: previous,
                                 velocity: Vector2(x: previous.map { (rect.minX - $0.minX) * 60 } ?? 0, y: 0),
                                 layer: .normal, cornerRadius: flickerCornerRadius)
        previous = rect
        _ = world.step(realElapsed: dt,
                       obstacles: ObstacleSnapshot(timestamp: Double(k) * dt, displays: [flickerDisplay], windows: [win]),
                       commands: [])
        guard let p = world.flickerProbe(id) else { continue }
        if flickerTrace && k % 15 == 0 {
            print(String(format: "  [追踪] 帧%d 窗左沿%.3f 心x%.3f 面积比%.3f 层%@ 成因%@ 致压重叠%.3f",
                         k, x, p.centroid.x, p.areaRatio, p.layer.rawValue, p.reason, p.blockerOverlap))
        }
        stats.observe(areaRatio: p.areaRatio, retreated: p.reason != "-", reason: p.reason)
    }
    stats.finish()
    return stats
}

func flickerArg(_ name: String, _ fallback: Double) -> Double {
    let argv = CommandLine.arguments
    if let k = argv.firstIndex(of: name), k + 1 < argv.count, let d = Double(argv[k + 1]) { return d }
    return fallback
}

func flickerShapes() -> [BalloonShape] {
    let argv = CommandLine.arguments
    if let k = argv.firstIndex(of: "--shape"), k + 1 < argv.count,
       let s = BalloonShape(rawValue: argv[k + 1]) { return [s] }
    return BalloonShape.allCases
}

/// 一行表格。
func flickerRow(_ label: String, _ s: FlickerStats) -> String {
    let d = s.dwellSeconds()
    let gap = s.minGapRatio.isFinite
        ? String(format: "%.2f／%.3f", s.minGapRatio, s.minAreaInGap.isFinite ? s.minAreaInGap : 1.0) : "-"
    let back = s.minAreaAfterReturn.isFinite ? String(format: "%.3f", s.minAreaAfterReturn) : "-"
    return String(format: "| %@ | %d | %.1f | %.3f | %.3f | %@ | %d | %.2f/%.2f/%.2f | %@ | %@ |",
                  label, s.flips, s.flipsPer10s, s.meanAreaAtFlip, s.minArea, back, s.reRetreats,
                  d.min, d.median, d.max, s.dominantReason, gap)
}

let flickerHeader = """
| 形状 | 换层 | 每10s | 换层面积比 | 全程最小面积比 | 回去后120帧最小面积比 | 再退避 | 停留 min/中位/max s | 主因 | 钻缝(缝宽比／缝内面积比) |
|---|---|---|---|---|---|---|---|---|---|
"""

/// 把三档旗子一次性摆到「改前」或「改后」。探针默认读产品当前值，`--baseline` 强制回到 1.1.0 的口径。
func flickerApplyFlags() {
    let argv = CommandLine.arguments
    if argv.contains("--baseline") {
        RetreatStateMachine.minRetreatDwellSeconds = 0
        RetreatStateMachine.restShapeReleaseEnabled = false
        RetreatStateMachine.freeSpanReleaseFactor = 0
        RetreatStateMachine.squeezeReleaseMaxOverlap = 0.30
        PhysicsWorld.crushReleaseMaxOverlap = 0.25
    }
    if let k = argv.firstIndex(of: "--dwell"), k + 1 < argv.count, let d = Double(argv[k + 1]) {
        RetreatStateMachine.minRetreatDwellSeconds = d
    }
    if argv.contains("--rest-shape") { RetreatStateMachine.restShapeReleaseEnabled = true }
    if let k = argv.firstIndex(of: "--free-span"), k + 1 < argv.count, let d = Double(argv[k + 1]) {
        RetreatStateMachine.freeSpanReleaseFactor = d
    }
    if argv.contains("--no-rest-shape") { RetreatStateMachine.restShapeReleaseEnabled = false }
    flickerApplyTrack2Flags()
}

/// 轨二（决策215）六旗的逐项 A/B 开关，口径与 `neck_contact_main` 的
/// `--fix30/--gascap/--knotbasis/--neckwidth/--beyond/--flatnozzle/--unfold-contact` 完全一致。
///
/// 加这一组是为了 `data/investigations/squeeze-retreat-regression-2026-09-19/` 那次单旗二分：
/// 场景二（两窗夹缝）在合并态把 round 压到标准面积的 1%，归因要逐旗单关重跑，
/// 原来只能改合并文件里的 static 再重编，一个旗子一次编译。
func flickerApplyTrack2Flags() {
    let argv = CommandLine.arguments
    func off(_ name: String) -> Bool {
        guard let k = argv.firstIndex(of: name), k + 1 < argv.count else { return false }
        return argv[k + 1] == "off"
    }
    if off("--fix30") {
        SoftBalloon.knotWidthBasisClamped = false
        SoftBalloon.neckWidthClampEnabled = false
        SoftBalloon.knotBeyondClampEnabled = false
        SoftBalloon.nozzleTargetSqueezeCapEnabled = false
        SoftBalloon.unfoldSkipsFlatNozzle = false
        SoftBalloon.unfoldSkipsContactedVertices = false
    }
    if off("--knotbasis") { SoftBalloon.knotWidthBasisClamped = false }
    if off("--neckwidth") { SoftBalloon.neckWidthClampEnabled = false }
    if off("--beyond") { SoftBalloon.knotBeyondClampEnabled = false }
    if off("--gascap") { SoftBalloon.nozzleTargetSqueezeCapEnabled = false }
    if off("--flatnozzle") { SoftBalloon.unfoldSkipsFlatNozzle = false }
    if off("--unfold-contact") { SoftBalloon.unfoldSkipsContactedVertices = false }
    // 决策222：跳过只认墙的接触（默认开）；`--walls-only off` 回到决策215 的一视同仁。
    if off("--walls-only") { SoftBalloon.unfoldContactSkipWallsOnly = false }
    if let k = argv.firstIndex(of: "--main-area-floor"), k + 1 < argv.count, let v = Double(argv[k + 1]) {
        SoftBalloon.unfoldContactSkipMainAreaFloor = v
    }
}

func flickerMain() {
    let argv = CommandLine.arguments
    let assets = flickerLoadMeshes()
    let observe = Int(flickerArg("--observe", 1200))
    flickerApplyFlags()
    let tag = argv.contains("--baseline") ? "改前（1.1.0 口径）" : "当前口径"
    print("# 退避闪动与钻缝探针（\(tag)，观察 \(observe) 帧 = \(String(format: "%.1f", Double(observe) / 60)) s）")
    print("# 旗子：minRetreatDwellSeconds=\(RetreatStateMachine.minRetreatDwellSeconds) "
          + "restShapeRelease=\(RetreatStateMachine.restShapeReleaseEnabled) "
          + "squeezeRelease=\(RetreatStateMachine.squeezeReleaseMaxOverlap) "
          + "crushRelease=\(PhysicsWorld.crushReleaseMaxOverlap) "
          + "freeSpan=\(RetreatStateMachine.freeSpanReleaseFactor)")
    let shapes = flickerShapes()
    if argv.contains("--press") || argv.contains("--all") {
        let speed = flickerArg("--press-speed", 300)
        let width = flickerArg("--press-width", 0.60)
        let depths = argv.contains("--press-sweep") ? [0.35, 0.45, 0.55, 0.65, 0.75] : [flickerArg("--press-depth", 0.55)]
        for depth in depths {
            print("\n## 场景一 窗口从上方压下再停住（\(Int(speed)) 点每秒，窗宽 \(width) 屏，压入深度 \(depth) 球高）\n")
            print(flickerHeader)
            for s in shapes {
                print(flickerRow(s.rawValue, flickerPressRun(shape: s, assets: assets,
                                                             speedPointsPerSecond: speed, depth: depth,
                                                             widthFraction: width, observeFrames: observe)))
            }
        }
    }
    if argv.contains("--gap") || argv.contains("--all") {
        for ratio in [0.5, 0.7, 0.9] {
            print("\n## 场景二 两窗之间留 \(ratio) 倍球宽的缝，球从上方落下\n")
            print(flickerHeader)
            for s in shapes {
                print(flickerRow(s.rawValue, flickerGapRun(shape: s, assets: assets, ratio: ratio,
                                                           depth: flickerArg("--gap-depth", 1.0),
                                                           observeFrames: observe)))
            }
        }
    }
    if argv.contains("--slide") || argv.contains("--all") {
        let speed = flickerArg("--slide-speed", 200)
        print("\n## 场景三 窗口在球上方左右滑动（\(Int(speed)) 点每秒）\n")
        print(flickerHeader)
        for s in shapes {
            print(flickerRow(s.rawValue, flickerSlideRun(shape: s, assets: assets,
                                                         speedPointsPerSecond: speed, observeFrames: observe)))
        }
    }
}

flickerMain()
