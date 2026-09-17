import Foundation

// 「屏幕中间一条横带被窗口铺满、上下各留一条窄白边」这个几何下的退避复现（需求方2026-09-17）。
// 这一版几何必须单列出来：既有的`--coverspawn`用的是屏幕正中一个方窗，四周留一圈**等宽**的边，
// 气球总能在某个方向上找到跟自己一样宽的空处；而横带几何里留白只有一条**比气球窄**的带，
// 气球无论退到哪里，包围盒都仍然压在窗口上——退避的返回判据全部按「窗口有没有让开」写的，
// 于是在这个几何下一条也不会成立。

/// 显示器口径与其他诊断一致（13.6英寸、1:8等效）。
let bandDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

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
                 PhysicsWorld.crushRetreatDelay, PhysicsWorld.crushReleaseMaxOverlap))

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
    aggressive = argv.contains("--aggressive")
    var settings = PhysicsSettings()
    settings.maxBalloonCount = 8
    if aggressive { settings.maxSqueezeSlider = 100; settings.maxAreaDeficitSlider = 100 }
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
    var x = -wWidth
    var previous: BoardRect? = nil
    print(String(format: "窗口%.0f×%.0f mm以%.2f m/s横扫；挤压门限%.2f 亏空门限%.2f",
                 wWidth * 1000, wHeight * 1000, speed, settings.squeezeThreshold, settings.areaDeficitThreshold))
    print("帧\t层级\t亏空\t挤压\t遮盖\t驻留s\t成因")
    var retreated = false
    for f in 0..<600 {
        let frame = BoardRect(x: x, y: bandDisplay.frame.minY + (bandDisplay.frame.height - wHeight) / 2,
                              width: wWidth, height: wHeight)
        let win = WindowObstacle(id: 800, frame: frame, previousFrame: previous,
                                 velocity: Vector2(x: speed, y: 0), layer: .normal, cornerRadius: 0.0012)
        previous = frame
        x += speed / 60.0
        let snap = world.step(realElapsed: 1.0 / 60.0,
                              obstacles: ObstacleSnapshot(timestamp: Double(f) / 60.0, displays: [bandDisplay], windows: [win]),
                              commands: [])
        guard let p = world.bandProbe(id), let b = snap.balloons.first else { continue }
        let reason = world.bandReason(id)
        if reason != "-" { retreated = true }
        if f % 30 == 0 || (reason != "-" && f % 5 == 0) {
            print(String(format: "%d\t%@\t%.3f\t%.3f\t%.3f\t%.2f\t%@", f, b.layer.rawValue,
                         p.deficit, p.squeeze, p.coverage, p.crowdDuration, reason))
        }
    }
    print(retreated ? "结论：扫过程中发生了退避" : "结论：扫过程中没有退避（期望）")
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
    var previous: BoardRect? = nil
    print(String(format: "横带下边缘由60%%长到%.0f%%（%.1fs），气球压在底墙上；挤压门限%.2f 亏空门限%.2f%@",
                 target * 100, seconds, settings.squeezeThreshold, settings.areaDeficitThreshold,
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
        let top = argv.contains("--pin-top")
            ? f.minY + (f.height + f.height * 0.60) / 2
            : f.minY + (f.height + h) / 2
        let frame = BoardRect(x: f.minX, y: top - h, width: f.width, height: h)
        let win = WindowObstacle(id: 701, frame: frame, previousFrame: previous,
                                 velocity: Vector2(x: 0, y: previous.map { (frame.minY - $0.minY) * 60 } ?? 0),
                                 layer: .normal, cornerRadius: 0.0012)
        previous = frame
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
        let snap = world.step(realElapsed: 1.0 / 60.0,
                              obstacles: ObstacleSnapshot(timestamp: Double(k) / 60.0, displays: [bandDisplay], windows: [win]),
                              commands: commands)
        guard let p = world.bandProbe(id), let b = snap.balloons.first else { continue }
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

if CommandLine.arguments.contains("--rotate") {
    bandRotationDiagnostics()
} else if CommandLine.arguments.contains("--sweep") {
    bandSweepDiagnostics()
} else if CommandLine.arguments.contains("--grow") {
    bandGrowDiagnostics()
} else {
    bandDiagnostics()
}
