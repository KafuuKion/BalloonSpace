import Foundation

// 「退避之后不会自动返回普通层」的离屏返回矩阵（需求方 2026-09-18 优先缺陷）。
//
// 矩阵 = 五种退避原因（遮盖／拥挤／压扁／挤压／出生后层）× 五种「窗口让开」
// （平移走／缩小／从窗口表消失（关闭）／最小化／换到另一块显示器）。
// 每格量：让开之后 N 帧内有没有回到普通层、第几帧回。任何「从未」都是缺陷。
//
// 为什么要单独一个工具：既有的 band_main 只走「挤压」与「压扁」两条，
// 而且只试过「窗口缩回」一种让开方式；本次要把返回判据的入口全部走一遍。

let rmDt = 1.0 / 60.0
let rmScreen = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)
let rmDisplay1 = DisplayRegion(id: 1, frame: rmScreen)
/// 第二块显示器摆在右边（口径与 DisplayManager 的「广域」一致：allowedBounds 取并集外接矩形）。
let rmDisplay2 = DisplayRegion(id: 2, frame: BoardRect(x: 2.417, y: 0, width: 2.317, height: 1.506))

func rmWindow(_ id: Int, _ r: BoardRect) -> WindowObstacle {
    // previousFrame 填成与当前相同＝「窗口早就在」，避开决策173 的新窗口接触斜坡。
    WindowObstacle(id: id, frame: r, previousFrame: r, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
}

extension PhysicsWorld {
    /// 诊断探针：返回判据各自看的那些量，全部取自产品路径同一批函数。
    func rmProbe(_ id: BalloonID) -> (layer: BalloonLayer, retreated: Bool, reason: String,
                                      coverage: Double, crowding: Double,
                                      allOverlap: Double, blockerOverlap: Double,
                                      deficit: Double, squeeze: Double, blockers: [Int])? {
        guard let b = balloons.first(where: { $0.id == id }) else { return nil }
        let zone = b.body.boundingBox.expanded(by: RetreatStateMachine.safetyMargin)
        let area = Swift.max(zone.width * zone.height, 1e-12)
        func ratio(_ keep: (WindowObstacle) -> Bool) -> Double {
            var o = 0.0
            for w in lastObstacles.windows where keep(w) {
                let x0 = Swift.max(w.frame.minX, zone.minX), x1 = Swift.min(w.frame.maxX, zone.maxX)
                let y0 = Swift.max(w.frame.minY, zone.minY), y1 = Swift.min(w.frame.maxY, zone.maxY)
                if x1 > x0 && y1 > y0 { o += (x1 - x0) * (y1 - y0) }
            }
            return o / area
        }
        var reason = "无"
        if b.retreat.isRetreated {
            if b.retreat.isCrowded { reason = "拥挤" }
            else if b.retreat.isCovered { reason = "遮盖" }
            else if b.retreat.isCrushed { reason = "压扁" }
            else if b.retreat.isSpawnedBehind { reason = "出生后层" }
            else { reason = "挤压" }
        }
        return (b.layer, b.retreat.isRetreated, reason,
                windowCoverage(of: b).coverage, windowLayerCrowding(),
                ratio { $0.layer == .normal }, ratio { b.retreat.blockerIDs.contains($0.id) },
                b.body.standardAreaDeficit(), b.body.worstSqueezeFraction(),
                b.retreat.blockerIDs.sorted())
    }

    /// 只读：某只球是否还在世界里。
    func rmHas(_ id: BalloonID) -> Bool { balloons.contains { $0.id == id } }

    /// 构造用：按产品路径的同一条调用把某只球放进指定原因的退避态。
    /// 用它是因为有几条原因（尤其「遮盖」）在离屏几何里很难自然压出来，而返回矩阵问的是
    /// **返回判据**，与「怎么进去的」无关。自然触发得到的行单独标注。
    func rmForce(_ id: BalloonID, reason: String, blockers: Set<Int>) {
        guard let b = balloons.first(where: { $0.id == id }) else { return }
        b.retreat.forceRetreat(blockers: blockers,
                               crowded: reason == "拥挤", covered: reason == "遮盖",
                               crushed: reason == "压扁", spawnedBehind: reason == "出生后层",
                               speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
        b.layer = .behind
    }
}

func rmLoadAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    var out: [BalloonMeshAsset] = []
    for name in names.sorted() where name.hasSuffix(".balloonmesh") {
        if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
           let asset = try? BalloonMeshAsset.load(data) { out.append(asset) }
    }
    return out
}

func rmSettings() -> PhysicsSettings {
    var s = PhysicsSettings()
    s.retreatBehindEnabled = true
    s.retreatFrontEnabled = false      // 固定退到后方，免得抽签把结果搅乱
    s.retreatBehindProbability = 100
    return s
}

// MARK: - 场景

/// 一个场景：触发阶段的窗口序列 + 让开阶段的窗口变换。
struct RMScenario {
    var name: String
    /// 触发用窗口（帧号 → 窗口表）。单屏与双屏各一份：双屏下 allowedBounds 是两块屏的并集外接矩形，
    /// 拥挤判据的分母跟着变大，用同一份窗口表根本压不出「拥挤」。
    var windows: (Int) -> [WindowObstacle]
    var windows2: ((Int) -> [WindowObstacle])? = nil
    /// 触发阶段最多跑几帧。
    var triggerFrames: Int
    var shape: BalloonShape = .round
    /// 触发窗口出现之前先空跑几帧让球落定（出生时就铺满窗口会走成「出生后层」那条）。
    var settleFrames: Int = 0
    /// 出生后把球搬到这里（nil＝不动）。**双屏下也要搬**，否则 spawnPosition 会把它生到第二块屏上。
    var place: Vector2? = nil
}

enum RMYield: String, CaseIterable {
    case move = "平移走"
    case shrink = "缩小"
    case close = "关闭(离表)"
    case minimize = "最小化"
    case otherDisplay = "换到另一屏"
}

/// 让开变换：作用在触发阶段最后一份窗口表上。`zone`是气球包围盒外扩安全区，
/// 「平移走」按「刚好不再压着它的最短位移」算，尽量让窗口仍留在屏幕上（真人拖窗就是这样）。
func rmApplyYield(_ yield: RMYield, to windows: [WindowObstacle], displays: [DisplayRegion],
                  zone: BoardRect) -> (windows: [WindowObstacle], note: String) {
    switch yield {
    case .close, .minimize:
        // `CGWindowListCopyWindowInfo([.optionOnScreenOnly])` 不列最小化窗口，
        // 所以「最小化」在窗口表口径上与「关闭」完全一样（WindowTracker.swift:228）。
        return ([], "")
    case .move:
        let m = 0.02
        var offScreen = false
        let bounds = displays[0].frame
        let out = windows.map { w -> WindowObstacle in
            let candidates: [Vector2] = [
                Vector2(x: zone.maxX - w.frame.minX + m, y: 0),
                Vector2(x: zone.minX - w.frame.maxX - m, y: 0),
                Vector2(x: 0, y: zone.maxY - w.frame.minY + m),
                Vector2(x: 0, y: zone.minY - w.frame.maxY - m),
            ]
            // 先挑「移完还与屏幕有交集」的，再在其中取最短；都不满足就取最短并记一笔
            func stillOnScreen(_ d: Vector2) -> Bool {
                let f = BoardRect(x: w.frame.minX + d.x, y: w.frame.minY + d.y, width: w.frame.width, height: w.frame.height)
                return f.maxX > bounds.minX && f.minX < bounds.maxX && f.maxY > bounds.minY && f.minY < bounds.maxY
            }
            let onScreen = candidates.filter(stillOnScreen)
            let pick = (onScreen.isEmpty ? candidates : onScreen).min { $0.length < $1.length }!
            if onScreen.isEmpty { offScreen = true }
            return rmWindow(w.id, BoardRect(x: w.frame.minX + pick.x, y: w.frame.minY + pick.y,
                                            width: w.frame.width, height: w.frame.height))
        }
        return (out, offScreen ? "已移出屏幕" : "")
    case .shrink:
        // 缩到原尺寸的 8%，锚在左上角（macOS 窗口从右下角改尺寸，左上角不动）。
        let out = windows.map { w in
            rmWindow(w.id, BoardRect(x: w.frame.minX, y: w.frame.maxY - w.frame.height * 0.08,
                                     width: w.frame.width * 0.08, height: w.frame.height * 0.08))
        }
        return (out, "")
    case .otherDisplay:
        guard displays.count >= 2 else { return (windows, "只有一块屏") }
        let dx = displays[1].frame.minX - displays[0].frame.minX
        let out = windows.map { w in
            rmWindow(w.id, BoardRect(x: w.frame.minX + dx, y: w.frame.minY, width: w.frame.width, height: w.frame.height))
        }
        return (out, "")
    }
}

struct RMCell {
    var cause: String
    var yield: RMYield
    var returnedFrame: Int?      // nil＝从未
    var triggerFrame: Int
    var finalLayer: String
    var finalAllOverlap: Double
    var finalBlockerOverlap: Double
    var finalCoverage: Double
    var finalCrowding: Double
    var note: String
}

let rmReleaseFrames = 600

/// 跑一格。`forceCause` 非空时用 `rmForce` 直接构造那条原因（自然触发不到时）。
func rmRun(scenario: RMScenario, yield: RMYield, forceCause: String?) -> RMCell {
    let world = PhysicsWorld(settings: rmSettings(), rng: RandomSource(seed: 7))
    let twoDisplays = (yield == .otherDisplay)
    let displays: [DisplayRegion] = twoDisplays ? [rmDisplay1, rmDisplay2] : [rmDisplay1]
    let plan: (Int) -> [WindowObstacle] = (twoDisplays ? (scenario.windows2 ?? scenario.windows) : scenario.windows)

    var commands: [WorldCommand] = rmLoadAssets().map { .registerMesh($0) }
    commands.append(.addBalloon(shape: scenario.shape, color: .ice, decor: .none, count: 1))
    var obstacles = ObstacleSnapshot(timestamp: 0, displays: displays, windows: [])
    _ = world.step(realElapsed: rmDt, obstacles: obstacles, commands: commands)
    guard let id = world.allIDs.first else {
        return RMCell(cause: forceCause ?? "?", yield: yield, returnedFrame: nil, triggerFrame: -1,
                      finalLayer: "-", finalAllOverlap: 0, finalBlockerOverlap: 0, finalCoverage: 0,
                      finalCrowding: 0, note: "出生失败")
    }
    if let p = scenario.place, let b = world.body(of: id) {
        world.translate(id: id, by: p - b.centroid)
    }
    // 落定阶段（空窗口表）
    for f in 0..<scenario.settleFrames {
        _ = world.step(realElapsed: rmDt,
                       obstacles: ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: displays, windows: []),
                       commands: [])
    }

    // 触发阶段
    var triggerFrame = -1
    var cause = "无"
    var lastWindows = plan(0)
    for f in 1...scenario.triggerFrames {
        lastWindows = plan(f)
        obstacles = ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: displays, windows: lastWindows)
        _ = world.step(realElapsed: rmDt, obstacles: obstacles, commands: [])
        guard let p = world.rmProbe(id) else { break }
        if p.retreated && p.layer != .normal {
            triggerFrame = f
            cause = p.reason
            break
        }
    }
    var note = ""
    if let forced = forceCause {
        if triggerFrame < 0 || cause != forced {
            world.rmForce(id, reason: forced, blockers: Set(lastWindows.map { $0.id }))
            note = triggerFrame < 0 ? "构造(自然未触发)" : "构造(自然触发的是\(cause))"
            cause = forced
            triggerFrame = triggerFrame < 0 ? scenario.triggerFrames : triggerFrame
        } else {
            note = "自然触发"
        }
    } else {
        note = triggerFrame < 0 ? "未触发" : "自然触发"
    }

    // 让开阶段
    let zone = (world.body(of: id)?.boundingBox ?? rmScreen).expanded(by: RetreatStateMachine.safetyMargin)
    let (yielded, yieldNote) = rmApplyYield(yield, to: lastWindows, displays: displays, zone: zone)
    if !yieldNote.isEmpty { note += (note.isEmpty ? "" : "；") + yieldNote }
    var returned: Int? = nil
    var probe = world.rmProbe(id)
    for f in 1...rmReleaseFrames {
        obstacles = ObstacleSnapshot(timestamp: Double(scenario.triggerFrames + f) * rmDt,
                                     displays: displays, windows: yielded)
        _ = world.step(realElapsed: rmDt, obstacles: obstacles, commands: [])
        probe = world.rmProbe(id)
        guard let p = probe else { break }
        if p.layer == .normal { returned = f; break }
    }
    let p = probe
    return RMCell(cause: cause, yield: yield, returnedFrame: returned, triggerFrame: triggerFrame,
                  finalLayer: p?.layer.rawValue ?? "-", finalAllOverlap: p?.allOverlap ?? -1,
                  finalBlockerOverlap: p?.blockerOverlap ?? -1, finalCoverage: p?.coverage ?? -1,
                  finalCrowding: p?.crowding ?? -1, note: note)
}

// MARK: - 具体几何

/// 气球固定落点（显示器一的底部中间）。
let rmPlace = Vector2(x: 1.15, y: 0.20)

/// 挤压：球落在地面上，一扇比它宽得多的窗口下边缘一路压到地板。
/// 这是**唯一**能干净压出「挤压」的几何：全宽窗口压到同样深度时空闲面积不够、「拥挤」抢先（拥挤度 1.063）；
/// 1.20 m 宽的居中窗口压不住，球从侧面挤出去（实测 400 帧不触发）；贴左墙的 1.30 m 窗口会先满「压扁」。
func rmSqueezeScenario() -> RMScenario {
    let plan: (Int) -> [WindowObstacle] = { f in
        let t = Swift.min(Double(f) / 40.0, 1.0)
        let bottom = 0.40 * (1 - t)
        return [rmWindow(701, BoardRect(x: 0.35, y: bottom, width: 1.60, height: 1.30 - bottom))]
    }
    return RMScenario(name: "挤压", windows: plan, windows2: plan, triggerFrames: 400,
                      settleFrames: 90, place: rmPlace)
}

/// 压扁：球先落定，再让一条 95% 的横带盖上来。
func rmCrushScenario() -> RMScenario {
    let plan: (Int) -> [WindowObstacle] = { _ in
        let h = rmScreen.height * 0.95
        let y = rmScreen.minY + (rmScreen.height - h) / 2
        return [rmWindow(702, BoardRect(x: 0, y: y, width: rmScreen.width, height: h))]
    }
    return RMScenario(name: "压扁", windows: plan, windows2: plan, triggerFrames: 500,
                      settleFrames: 90, place: rmPlace)
}

/// 拥挤：窗口把可用区域盖到只剩左下角一个刚好装得下气球的口袋。
/// 口袋要**装得下**，否则球先被挤压／压扁退避，轮不到拥挤那条。
/// 双屏那一列必须把两块屏都盖上：`windowLayerCrowding` 的分母是 `allowedBounds`，
/// 也就是两块屏的并集外接矩形，只盖一块屏根本压不出拥挤。
func rmCrowdScenario() -> RMScenario {
    let pocket = 0.34
    return RMScenario(name: "拥挤",
                      windows: { _ in
                          [rmWindow(703, BoardRect(x: pocket, y: 0, width: rmScreen.maxX - pocket, height: rmScreen.height)),
                           rmWindow(704, BoardRect(x: 0, y: pocket, width: pocket, height: rmScreen.maxY - pocket))]
                      },
                      windows2: { _ in
                          [rmWindow(703, BoardRect(x: pocket, y: 0, width: rmDisplay2.frame.maxX - pocket, height: rmScreen.height)),
                           rmWindow(704, BoardRect(x: 0, y: pocket, width: pocket, height: rmScreen.maxY - pocket))]
                      },
                      triggerFrames: 300, settleFrames: 60, place: Vector2(x: 0.17, y: 0.16))
}

/// 遮盖：窗口**整只包住**气球（单窗遮盖比 1.0），但不把它压出挤压量。
/// 这一格必须构造（`rmForce`）：「遮盖」与「挤压」看的是同一份形变，而挤压的驻留期是 0.16 s、
/// 遮盖是 0.6 s，只要窗口与墙形成一对反向接触，挤压一定先触发——实测在能构造的每个几何里都是如此。
/// 这里让窗口刚好罩住静止的球、不去压它，于是两条都不自然触发，再按产品路径把「遮盖」那条摆上，
/// 检验的是 `observeCoverageRelease` 这条返回判据本身。
func rmCoverScenario() -> RMScenario {
    let plan: (Int) -> [WindowObstacle] = { _ in
        [rmWindow(702, BoardRect(x: 0.35, y: 0.0, width: 1.60, height: 1.30))]
    }
    return RMScenario(name: "遮盖", windows: plan, windows2: plan, triggerFrames: 3,
                      settleFrames: 90, place: rmPlace)
}

/// 出生后层：notes 生在一条 82% 的横带里，前 10 帧查出真自交后转后方层。
/// 这一条不能先落定——它问的就是出生那一刻。双屏下两块屏都要铺，否则球会生到空着的第二块屏上。
func rmSpawnBehindScenario() -> RMScenario {
    let band: (Int, Double, Double) -> WindowObstacle = { id, x, w in
        let h = rmScreen.height * 0.82
        let y = rmScreen.minY + (rmScreen.height - h) / 2
        return rmWindow(id, BoardRect(x: x, y: y, width: w, height: h))
    }
    return RMScenario(name: "出生后层",
                      windows: { _ in [band(706, 0, rmScreen.width)] },
                      windows2: { _ in [band(706, 0, rmScreen.width),
                                        band(707, rmDisplay2.frame.minX, rmDisplay2.frame.width)] },
                      triggerFrames: 60, shape: .notes)
}

// MARK: - Dock 旁路场景（真机怀疑点）

/// 「窗口让开了，但屏幕底部还有一条 Dock」：Dock 默认进窗口表（AppSettings.dock = true），
/// 而气球落在地面上，包围盒外扩安全区被 Dock 盖住的比例可能一直高于门限。
func rmDockBarRelease(dockPoints: Double) -> (ratio: Double, returned: Int?, retreated: Bool) {
    let world = PhysicsWorld(settings: rmSettings(), rng: RandomSource(seed: 7))
    // 13.6 英寸屏 982 pt 高对应 1.506 m
    let dockHeight = dockPoints / 982.0 * rmScreen.height
    let dock = rmWindow(900, BoardRect(x: rmScreen.width * 0.25, y: 0,
                                       width: rmScreen.width * 0.5, height: dockHeight))
    // 与「挤压」那一格同一个压法：一扇比球宽得多的窗口下边缘压到地板
    let presser = rmWindow(901, BoardRect(x: 0.35, y: 0.0, width: 1.60, height: 1.30))
    var commands: [WorldCommand] = rmLoadAssets().map { .registerMesh($0) }
    commands.append(.addBalloon(shape: .round, color: .ice, decor: .none, count: 1))
    _ = world.step(realElapsed: rmDt, obstacles: ObstacleSnapshot(timestamp: 0, displays: [rmDisplay1], windows: [dock]),
                   commands: commands)
    guard let id = world.allIDs.first, let b = world.body(of: id) else { return (0, nil, false) }
    world.translate(id: id, by: rmPlace - b.centroid)
    for f in 0..<90 {
        _ = world.step(realElapsed: rmDt, obstacles: ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: [rmDisplay1], windows: [dock]), commands: [])
    }
    for f in 1...400 {
        _ = world.step(realElapsed: rmDt,
                       obstacles: ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: [rmDisplay1], windows: [dock, presser]),
                       commands: [])
        if let p = world.rmProbe(id), p.retreated { break }
    }
    guard let entered = world.rmProbe(id), entered.retreated else { return (-1, nil, false) }
    var returned: Int? = nil
    var ratio = entered.allOverlap
    for f in 1...rmReleaseFrames {
        _ = world.step(realElapsed: rmDt,
                       obstacles: ObstacleSnapshot(timestamp: Double(400 + f) * rmDt, displays: [rmDisplay1], windows: [dock]),
                       commands: [])
        guard let p = world.rmProbe(id) else { break }
        ratio = p.allOverlap
        if p.layer == .normal { returned = f; break }
    }
    return (ratio, returned, true)
}

/// 同一条 Dock 旁路，但走**压扁**那条退避：它的返回判据看的是「**所有**普通层窗口」的重叠比，
/// 与触发它的窗口无关，所以一条与退避毫无关系的 Dock 也能把返回判据顶住。
/// （「挤压」那条只看 `blockerIDs`，Dock 不在里面，所以不受影响——上面那张表量到的就是这个。）
func rmDockCrushRelease(dockPoints: Double) -> (ratio: Double, returned: Int?, reason: String) {
    let world = PhysicsWorld(settings: rmSettings(), rng: RandomSource(seed: 7))
    let dockHeight = dockPoints / 982.0 * rmScreen.height
    let dock = rmWindow(900, BoardRect(x: rmScreen.width * 0.25, y: 0,
                                       width: rmScreen.width * 0.5, height: dockHeight))
    let h = rmScreen.height * 0.95
    let band = rmWindow(902, BoardRect(x: 0, y: rmScreen.minY + (rmScreen.height - h) / 2,
                                       width: rmScreen.width, height: h))
    var commands: [WorldCommand] = rmLoadAssets().map { .registerMesh($0) }
    commands.append(.addBalloon(shape: .round, color: .ice, decor: .none, count: 1))
    _ = world.step(realElapsed: rmDt, obstacles: ObstacleSnapshot(timestamp: 0, displays: [rmDisplay1], windows: [dock]),
                   commands: commands)
    guard let id = world.allIDs.first, let b = world.body(of: id) else { return (0, nil, "-") }
    world.translate(id: id, by: rmPlace - b.centroid)
    for f in 0..<90 {
        _ = world.step(realElapsed: rmDt, obstacles: ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: [rmDisplay1], windows: [dock]), commands: [])
    }
    var reason = "未触发"
    for f in 1...600 {
        _ = world.step(realElapsed: rmDt,
                       obstacles: ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: [rmDisplay1], windows: [dock, band]),
                       commands: [])
        if let p = world.rmProbe(id), p.retreated { reason = p.reason; break }
    }
    guard reason != "未触发" else { return (-1, nil, reason) }
    var returned: Int? = nil
    var ratio = 0.0
    for f in 1...rmReleaseFrames {
        _ = world.step(realElapsed: rmDt,
                       obstacles: ObstacleSnapshot(timestamp: Double(600 + f) * rmDt, displays: [rmDisplay1], windows: [dock]),
                       commands: [])
        guard let p = world.rmProbe(id) else { break }
        ratio = p.allOverlap
        if p.layer == .normal { returned = f; break }
    }
    return (ratio, returned, reason)
}

// MARK: - 存档恢复路径

/// 存档恢复：一只 `.behind` 的球经 `restoreBalloon(layer: .behind)` 回来之后有没有退避状态，
/// 窗口让开之后会不会归还。
func rmRestorePath() -> (hasRetreat: Bool, reason: String, returned: Int?) {
    let world = PhysicsWorld(settings: rmSettings(), rng: RandomSource(seed: 7))
    var commands: [WorldCommand] = rmLoadAssets().map { .registerMesh($0) }
    commands.append(.restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 1.15, y: 0.5),
                                    fill: 1.0, species: .air, tied: true, autoInflating: false,
                                    layer: .behind, decor: .none))
    // 恢复时窗口铺满（模拟「重启时窗口还在」），随后窗口让开
    let presser = rmWindow(910, BoardRect(x: 0, y: 0, width: rmScreen.width, height: rmScreen.height))
    _ = world.step(realElapsed: rmDt, obstacles: ObstacleSnapshot(timestamp: 0, displays: [rmDisplay1], windows: [presser]),
                   commands: commands)
    guard let id = world.allIDs.first, let p0 = world.rmProbe(id) else { return (false, "-", nil) }
    let has = p0.retreated
    let reason = p0.reason
    var returned: Int? = nil
    for f in 1...rmReleaseFrames {
        _ = world.step(realElapsed: rmDt,
                       obstacles: ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: [rmDisplay1], windows: []),
                       commands: [])
        guard let p = world.rmProbe(id) else { break }
        if p.layer == .normal { returned = f; break }
    }
    return (has, reason, returned)
}

/// 存档恢复 × Dock：恢复出来的球落在 Dock 上方时还回不回得来。
/// 这是真机上最常见的一种摆位（空气球会沉到屏幕底部），而恢复走的
/// `observeSpawnBehindRelease` 看的是**所有**普通层窗口的重叠比，Dock 默认在窗口表里。
func rmRestoreOverDock(dockPoints: Double, restoreY: Double) -> (ratio: Double, returned: Int?) {
    let world = PhysicsWorld(settings: rmSettings(), rng: RandomSource(seed: 7))
    let dockHeight = dockPoints / 982.0 * rmScreen.height
    let dock = rmWindow(900, BoardRect(x: rmScreen.width * 0.25, y: 0,
                                       width: rmScreen.width * 0.5, height: dockHeight))
    var commands: [WorldCommand] = rmLoadAssets().map { .registerMesh($0) }
    commands.append(.restoreBalloon(shape: .round, color: .ice,
                                    position: Vector2(x: rmScreen.width * 0.5, y: restoreY),
                                    fill: 1.0, species: .air, tied: true, autoInflating: false,
                                    layer: .behind, decor: .none))
    _ = world.step(realElapsed: rmDt, obstacles: ObstacleSnapshot(timestamp: 0, displays: [rmDisplay1], windows: [dock]),
                   commands: commands)
    guard let id = world.allIDs.first else { return (-1, nil) }
    var returned: Int? = nil
    var ratio = 0.0
    for f in 1...rmReleaseFrames {
        _ = world.step(realElapsed: rmDt,
                       obstacles: ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: [rmDisplay1], windows: [dock]),
                       commands: [])
        guard let p = world.rmProbe(id) else { break }
        ratio = p.allOverlap
        if p.layer == .normal { returned = f; break }
    }
    return (ratio, returned)
}

/// 遮盖返回判据的门限恒真检查：`retreatCoverage` 滑块可以调到 5%（AppSettings.swift:765），
/// 而回滞固定 0.15，于是 `max(threshold - hysteresis, 0) == 0`、`coverage >= 0` 恒成立。
func rmCoverageHysteresisProbe() -> [(threshold: Double, released: Bool)] {
    var out: [(Double, Bool)] = []
    for t in [0.05, 0.10, 0.15, 0.20, 0.50, 0.90] {
        var m = RetreatStateMachine()
        m.forceRetreat(blockers: [], crowded: false, covered: true, speedLimitSeconds: 0)
        // 窗口已经完全让开：遮盖比 0
        out.append((t, m.observeCoverageRelease(coverage: 0.0, threshold: t, hysteresis: 0.15)))
    }
    return out
}

// MARK: - 主程序

func rmFormat(_ cell: RMCell) -> String {
    let r = cell.returnedFrame.map { "\($0)" } ?? "从未"
    return String(format: "| %@ | %@ | %@ | %d | %@ | %.3f | %.3f | %.3f | %.3f | %@ |",
                  cell.cause, cell.yield.rawValue, r, cell.triggerFrame, cell.finalLayer,
                  cell.finalAllOverlap, cell.finalBlockerOverlap, cell.finalCoverage,
                  cell.finalCrowding, cell.note)
}

let rmScenarios: [(String, RMScenario)] = [
    ("遮盖", rmCoverScenario()),
    ("拥挤", rmCrowdScenario()),
    ("压扁", rmCrushScenario()),
    ("挤压", rmSqueezeScenario()),
    ("出生后层", rmSpawnBehindScenario()),
]

let rmArgs = Set(CommandLine.arguments.dropFirst())

/// 逐帧打印某个场景的判据量（调试用）。
func rmTrace(_ scenario: RMScenario) {
    let world = PhysicsWorld(settings: rmSettings(), rng: RandomSource(seed: 7))
    var commands: [WorldCommand] = rmLoadAssets().map { .registerMesh($0) }
    commands.append(.addBalloon(shape: scenario.shape, color: .ice, decor: .none, count: 1))
    _ = world.step(realElapsed: rmDt, obstacles: ObstacleSnapshot(timestamp: 0, displays: [rmDisplay1], windows: []), commands: commands)
    guard let id = world.allIDs.first else { return }
    if let p = scenario.place, let b = world.body(of: id) { world.translate(id: id, by: p - b.centroid) }
    for f in 0..<scenario.settleFrames {
        _ = world.step(realElapsed: rmDt, obstacles: ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: [rmDisplay1], windows: []), commands: [])
    }
    print("帧\t层\t原因\t遮盖比\t拥挤\t亏空\t挤压量\t接触\t窗底\tbbox")
    for f in 1...scenario.triggerFrames {
        let ws = scenario.windows(f)
        _ = world.step(realElapsed: rmDt, obstacles: ObstacleSnapshot(timestamp: Double(f) * rmDt, displays: [rmDisplay1], windows: ws), commands: [])
        guard let p = world.rmProbe(id), let b = world.body(of: id) else { break }
        let c = world.debugContactInfo(of: id)
        if f % 10 == 0 || p.retreated {
            print(String(format: "%d\t%@\t%@\t%.3f\t%.3f\t%.3f\t%.3f\t%d/%@\t%.3f\t%.3f..%.3f",
                         f, p.layer.rawValue, p.reason, p.coverage, p.crowding, p.deficit, p.squeeze,
                         c.count, c.pinched ? "夹" : "-", ws.first?.frame.minY ?? -1,
                         b.boundingBox.minY, b.boundingBox.maxY))
        }
        if p.retreated { break }
    }
}

if rmArgs.contains("--trace") {
    for (n, sc) in [("挤压", rmSqueezeScenario()), ("遮盖", rmCoverScenario()), ("拥挤", rmCrowdScenario()), ("压扁", rmCrushScenario())] {
        print("=== \(n)")
        rmTrace(sc)
    }
    exit(0)
}

print("# 退避返回矩阵")
print("")
print("| 原因 | 让开方式 | 返回帧 | 退避帧 | 末态层 | 全窗重叠比 | 致压窗重叠比 | 单窗遮盖比 | 拥挤度 | 备注 |")
print("|---|---|---|---|---|---|---|---|---|---|")
for (cause, scenario) in rmScenarios {
    for yield in RMYield.allCases {
        let cell = rmRun(scenario: scenario, yield: yield, forceCause: cause)
        print(rmFormat(cell))
        fflush(stdout)
    }
}

print("")
print("## 存档恢复路径")
let restore = rmRestorePath()
print("restoreBalloon(layer:.behind) 之后：retreat.isRetreated = \(restore.hasRetreat)，原因 = \(restore.reason)")
print("窗口全部消失之后 \(rmReleaseFrames) 帧内返回普通层：\(restore.returned.map { "第\($0)帧" } ?? "从未")")

print("")
print("## Dock 旁路（致压窗口撤走，底部只留一条 Dock）")
print("| Dock 高度pt | 末态全窗重叠比 | 门限 | 返回 |")
print("|---|---|---|---|")
for h in [50.0, 70.0, 90.0, 110.0, 130.0] {
    let d = rmDockBarRelease(dockPoints: h)
    print(String(format: "| %.0f | %@ | %.2f | %@ |", h,
                 d.retreated ? String(format: "%.3f", d.ratio) : "未退避",
                 PhysicsWorld.crushReleaseMaxOverlap,
                 d.returned.map { "第\($0)帧" } ?? "从未"))
}
print("")
print("## Dock 旁路（压扁退避：返回判据看的是所有普通层窗口）")
print("| Dock 高度pt | 退避原因 | 末态全窗重叠比 | 门限 | 返回 |")
print("|---|---|---|---|---|")
for h in [50.0, 70.0, 90.0, 110.0, 130.0] {
    let d = rmDockCrushRelease(dockPoints: h)
    print(String(format: "| %.0f | %@ | %.3f | %.2f | %@ |", h, d.reason, d.ratio,
                 PhysicsWorld.crushReleaseMaxOverlap,
                 d.returned.map { "第\($0)帧" } ?? "从未"))
}

print("")
print("## 存档恢复的球落在 Dock 上方")
print("| Dock 高度pt | 恢复质心y | 末态全窗重叠比 | 门限 | 返回 |")
print("|---|---|---|---|---|")
for (h, y) in [(50.0, 0.14), (70.0, 0.14), (90.0, 0.14), (70.0, 0.30), (70.0, 0.75)] {
    let r = rmRestoreOverDock(dockPoints: h, restoreY: y)
    print(String(format: "| %.0f | %.2f | %.3f | %.2f | %@ |", h, y, r.ratio,
                 PhysicsWorld.crushReleaseMaxOverlap, r.returned.map { "第\($0)帧" } ?? "从未"))
}

print("")
print("## 遮盖返回判据的门限恒真检查（回滞固定 0.15，遮盖比喂 0）")
for r in rmCoverageHysteresisProbe() {
    print(String(format: "threshold=%.2f  →  observeCoverageRelease(coverage:0) = %@", r.threshold, r.released ? "true" : "false"))
}
