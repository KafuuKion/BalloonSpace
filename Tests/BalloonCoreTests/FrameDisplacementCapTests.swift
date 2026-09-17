import XCTest
@testable import BalloonCore

/// 单帧位移上限（决策181）的守门判据。
///
/// **为什么要单独一条**：`CoveredScreenTests.testCrushedBalloonComesBackWithoutTeleporting`
/// 已经有一道0.12 m 的单帧位移闸，但它量的是**窗口撤走之后**的位移；
/// 而「带着压强退避」那一下的96到123 mm 发生在**退避成立的那一帧**，不被任何现有用例覆盖。
/// 这里量的就是后者。
///
/// 场景取自 `scripts/dev/band_main.swift` 的横带几何：屏幕中间一条横带被窗口铺满、上下各留一条
/// 比气球窄的白边，于是气球被压到面积亏空0.53到0.71 才因「被压扁」退避，换层后压强骤释。
final class FrameDisplacementCapTests: XCTestCase {
    /// 13.6英寸1:8等效区域，与`CoveredScreenTests`、`band_main.swift`同口径。
    private let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)

    /// 中间横带的窗口组（`band`为横带占屏高的比例，横向铺`cols`个）。
    private func bandWindows(band: Double, cols: Int = 3) -> [WindowObstacle] {
        let h = board.height * band
        let y = board.minY + (board.height - h) / 2
        let w = board.width / Double(cols)
        return (0..<cols).map { c in
            WindowObstacle(id: 700 + c,
                           frame: BoardRect(x: board.minX + Double(c) * w, y: y, width: w, height: h),
                           previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
        }
    }

    private struct BandRun {
        /// 退避成立那一帧起算的30帧窗口内，最大的单帧质心位移，米。
        var peakAfterOnset = 0.0
        /// 第一只球退避的帧号。
        var firstOnsetFrame = -1
        /// 退避那一刻的面积亏空（复现条件对不对，看这个）。
        var onsetDeficits: [Double] = []
        var clampCount = 0
        var causes: Set<PhysicsWorld.FrameDisplacementCause> = []
        /// 被夹住时原始位移的最大值，米。
        var maxRawClamped = 0.0
    }

    /// 跑横带场景到「都退避完」，逐帧量质心位移。`cap`为无穷即关掉这道闸（A/B用）。
    private func runBandRetreat(cap: Double, frames: Int = 240, count: Int = 6) -> BandRun {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = count + 4
        settings.maxFrameDisplacement = cap
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
        let empty = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: board)], windows: [])
        let covered = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                       windows: bandWindows(band: 0.95))
        _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: count)])
        while world.balloonCount < count { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        // 先在没有窗口的屏幕上落定，再把横带压上来：需求方的实机情形是「窗口后来铺满」
        for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }

        var out = BandRun()
        var previous: [BalloonID: Vector2] = [:]
        var onset: [BalloonID: Int] = [:]
        var lastDeficit: [BalloonID: Double] = [:]
        for id in world.allIDs { previous[id] = world.debugBody(of: id)?.centroid }
        for f in 0..<frames {
            let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: [])
            for b in snap.balloons {
                guard let body = world.debugBody(of: b.id) else { continue }
                let c = body.centroid
                let d = previous[b.id].map { $0.distance(to: c) } ?? 0
                previous[b.id] = c
                if b.layer != .normal, onset[b.id] == nil {
                    onset[b.id] = f
                    if out.firstOnsetFrame < 0 { out.firstOnsetFrame = f }
                    // 退避的决定用的是上一帧末的读数，当帧现场量到的已经是松开之后的值
                    out.onsetDeficits.append(lastDeficit[b.id] ?? body.standardAreaDeficit())
                }
                lastDeficit[b.id] = body.standardAreaDeficit()
                // 换层发生在帧末，压强骤释的位移出现在随后几帧。窗口取15帧（0.25 s）：
                // 这道闸只管退避后的0.35 s（21帧），窗口若取得比它长，量到的就是闸失效之后的自由飞行，
                // 那不是这条判据要管的事（改前的97.5 mm 峰值出现在退避后4帧以内，15帧绰绰有余）。
                if let o = onset[b.id], f >= o, f <= o + 15 {
                    out.peakAfterOnset = Swift.max(out.peakAfterOnset, d)
                }
            }
        }
        out.clampCount = world.frameDisplacementClampCount
        for r in world.frameDisplacementClampLog {
            out.causes.insert(r.cause)
            out.maxRawClamped = Swift.max(out.maxRawClamped, r.rawDisplacement)
        }
        return out
    }

    // MARK: - 退避成立那一帧

    /// 关掉这道闸时，退避那一帧确实会跳出去——先证明这个场景真的复现了缺陷，
    /// 否则下面那条「夹住了」的判据可能只是因为场景根本没触发。
    func testRetreatOnsetTeleportsWhenCapIsOff() {
        let run = runBandRetreat(cap: .infinity)
        XCTAssertGreaterThanOrEqual(run.firstOnsetFrame, 0, "场景没复现出退避")
        XCTAssertEqual(run.clampCount, 0, "上限为无穷时不该夹任何一帧")
        // PROJECT_STATUS 第八节记的是96到123 mm；这里只要求它明显越过40 mm 那道线
        XCTAssertGreaterThan(run.peakAfterOnset, 0.040,
                             "退避成立那一帧的质心位移只有\(run.peakAfterOnset * 1000) mm，场景没复现出「带着压强退避」")
        // 复现条件：退避那一刻球还被压着（决策181 记的亏空区间是0.53到0.71）
        XCTAssertTrue(run.onsetDeficits.contains { $0 > 0.5 },
                      "退避时的面积亏空\(run.onsetDeficits)没有一只超过0.5，压得不够，场景不对")
    }

    /// 本条就是决策181 要求补的守门判据：量的是**退避成立那一帧**，不是「返回普通层之后」。
    func testRetreatOnsetFrameDisplacementIsCapped() {
        let cap = PhysicsSettings().maxFrameDisplacement
        let run = runBandRetreat(cap: cap)
        XCTAssertGreaterThanOrEqual(run.firstOnsetFrame, 0, "场景没复现出退避")
        // 夹到上限之后还会有浮点尾数与「同一帧里上限之外的搬运」，留1%余量
        XCTAssertLessThanOrEqual(run.peakAfterOnset, cap * 1.01,
                                 "退避成立那一帧的质心位移\(run.peakAfterOnset * 1000) mm 超过上限\(cap * 1000) mm")
        XCTAssertGreaterThan(run.clampCount, 0, "这道闸一次都没响，说明它没接上")
        XCTAssertTrue(run.causes.contains(.retreatLayerChange) || run.causes.contains(.positionCorrection),
                      "记下来的来路不对：\(run.causes)")
        XCTAssertGreaterThan(run.maxRawClamped, cap, "记录里的原始位移该大于上限")
    }

    // MARK: - 决策169 那个瞬移（球埋在窗口里被送回普通层）

    /// 决策169 实测382 mm：退避中的球回到普通层时可能正埋在窗口里，而普通层与窗口碰撞，
    /// 接触求解会在**一帧**里把整份穿透推平。产品路径上走的是`returnToNormal`，
    /// 它会点起0.35秒的限速窗口，因此这道位移闸在那里是生效的。
    func testBuriedBalloonReturningToNormalDoesNotTeleport() {
        let cap = PhysicsSettings().maxFrameDisplacement
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 10
        settings.maxFrameDisplacement = cap
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
        let display = DisplayRegion(id: 1, frame: board)
        let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let covered = ObstacleSnapshot(timestamp: 1, displays: [display], windows: bandWindows(band: 0.95))
        // 窗口缩到30%：重叠比降到返回门限以下，`observeCrushRelease`成立，球被送回普通层——
        // 而它这时仍然埋在（缩小后的）窗口里，正是决策169 那个几何
        let shrunk = ObstacleSnapshot(timestamp: 2, displays: [display], windows: bandWindows(band: 0.30))

        _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 6)])
        while world.balloonCount < 6 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: [])
        for _ in 0..<280 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: []) }
        let retreated = snap.balloons.filter { $0.layer != .normal }.count
        XCTAssertGreaterThan(retreated, 0, "先要有球退避，否则测不到返回那一下")

        // 只跟踪缩窗口之前确实退避着的球：一直留在普通层的那些从第0帧起就满足`layer == .normal`，
        // 把它们算进来量到的是窗口让开后的正常运动，不是「返回那一下」
        let watched = Set(snap.balloons.filter { $0.layer != .normal }.map { $0.id })
        var previous: [BalloonID: Vector2] = [:]
        for id in world.allIDs { previous[id] = world.debugBody(of: id)?.centroid }
        var back: [BalloonID: Int] = [:]
        var peak = 0.0
        for f in 0..<180 {
            snap = world.step(realElapsed: 1.0 / 60.0, obstacles: shrunk, commands: [])
            for b in snap.balloons where watched.contains(b.id) {
                guard let c = world.debugBody(of: b.id)?.centroid else { continue }
                let d = previous[b.id].map { $0.distance(to: c) } ?? 0
                previous[b.id] = c
                if b.layer == .normal, back[b.id] == nil { back[b.id] = f }
                // 15帧＝0.25 s，理由同上：闸只管0.35 s
                if let r = back[b.id], f >= r, f <= r + 15 { peak = Swift.max(peak, d) }
            }
        }
        XCTAssertFalse(back.isEmpty, "窗口缩小后没有一只球回到普通层，返回路径没走到")
        XCTAssertLessThanOrEqual(peak, cap * 1.01,
                                 "返回普通层那一帧的质心位移\(peak * 1000) mm 超过上限\(cap * 1000) mm")
    }

    // MARK: - 可调与记录

    /// 上限要能从设置里改（决策181 第二条硬要求）：调大之后同一场景就不再被夹到那么紧。
    func testCapIsAdjustableThroughSettings() {
        let loose = runBandRetreat(cap: 0.200, frames: 240)
        let tight = runBandRetreat(cap: 0.020, frames: 240)
        XCTAssertLessThanOrEqual(tight.peakAfterOnset, 0.020 * 1.01,
                                 "调紧到20 mm 之后仍然量到\(tight.peakAfterOnset * 1000) mm")
        XCTAssertGreaterThan(loose.peakAfterOnset, 0.020,
                             "放宽到200 mm 之后反而没有更大的位移，说明设置没接上")
        XCTAssertGreaterThan(tight.clampCount, loose.clampCount, "调紧之后夹住的次数该更多")
    }

    /// 触发要记一笔（决策181 第三条硬要求）：记录不能无界增长，且快照要带得出计数。
    func testClampLogIsBoundedAndSurfacedInSnapshot() {
        // 这个场景一共只夹得出几十次，撑不满出厂的256条，所以把上限临时调小来验证截断
        let savedLimit = PhysicsWorld.maxFrameDisplacementClampLog
        PhysicsWorld.maxFrameDisplacementClampLog = 8
        defer { PhysicsWorld.maxFrameDisplacementClampLog = savedLimit }
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 10
        settings.maxFrameDisplacement = 0.0005   // 夹到几乎每帧都响，把记录撑满
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
        let display = DisplayRegion(id: 1, frame: board)
        let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let covered = ObstacleSnapshot(timestamp: 1, displays: [display], windows: bandWindows(band: 0.95))
        _ = world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 6)])
        while world.balloonCount < 6 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: [])
        for _ in 0..<260 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: []) }
        XCTAssertGreaterThan(world.frameDisplacementClampCount, PhysicsWorld.maxFrameDisplacementClampLog,
                             "场景没能把记录撑过上限，这条测不到截断")
        XCTAssertEqual(world.frameDisplacementClampLog.count, PhysicsWorld.maxFrameDisplacementClampLog,
                       "记录数组没有按上限截断")
        XCTAssertEqual(snap.frameDisplacementClampCount, world.frameDisplacementClampCount,
                       "快照里的累计计数与世界里的对不上")
        let last = try? XCTUnwrap(world.frameDisplacementClampLog.last)
        XCTAssertNotNil(last)
        if let r = last {
            XCTAssertGreaterThan(r.tick, 0)
            XCTAssertGreaterThan(r.clamped, 0)
            XCTAssertEqual(r.rawDisplacement - r.clamped, 0.0005, accuracy: 1e-9,
                           "夹掉的量该正好是原始位移减去上限")
        }
    }

    /// 关掉这道闸（上限取无穷）时世界要逐位回到改动之前：这是它不该影响正常运动的保证。
    func testInfiniteCapNeverClamps() {
        let run = runBandRetreat(cap: .infinity, frames: 120)
        XCTAssertEqual(run.clampCount, 0)
    }
}
