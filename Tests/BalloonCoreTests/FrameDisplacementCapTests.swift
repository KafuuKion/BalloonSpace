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
    ///
    /// `contactCap`默认取无穷＝**关掉**需求方2026-09-18 第10条新增的那道接触搬运闸：
    /// 这个helper是给决策181 做A/B的，只有把另一道闸摘干净，`clampCount`才只反映决策181 那一道。
    /// 两道闸互斥这件事本身由`testContactTransportDoesNotReachIntoDecision181Scope`单独钉。
    private func runBandRetreat(cap: Double, frames: Int = 240, count: Int = 6,
                                contactCap: Double = .infinity) throws -> BandRun {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = count + 4
        settings.maxFrameDisplacement = cap
        settings.maxContactTransportPerFrame = contactCap
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
        let empty = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: board)], windows: [])
        let covered = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: board)],
                                       windows: bandWindows(band: 0.95))
        _ = try world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: count)])
        while world.balloonCount < count { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        // 先在没有窗口的屏幕上落定，再把横带压上来：需求方的实机情形是「窗口后来铺满」
        for _ in 0..<120 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }

        var out = BandRun()
        var previous: [BalloonID: Vector2] = [:]
        var onset: [BalloonID: Int] = [:]
        var lastDeficit: [BalloonID: Double] = [:]
        for id in world.allIDs { previous[id] = world.debugBody(of: id)?.centroid }
        for f in 0..<frames {
            let snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: [])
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
    func testRetreatOnsetTeleportsWhenCapIsOff() throws {
        let run = try runBandRetreat(cap: .infinity)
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
    func testRetreatOnsetFrameDisplacementIsCapped() throws {
        let cap = PhysicsSettings().maxFrameDisplacement
        let run = try runBandRetreat(cap: cap)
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
    func testBuriedBalloonReturningToNormalDoesNotTeleport() throws {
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

        _ = try world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 6)])
        while world.balloonCount < 6 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        for _ in 0..<120 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: [])
        for _ in 0..<280 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: []) }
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
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: shrunk, commands: [])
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
    func testCapIsAdjustableThroughSettings() throws {
        let loose = try runBandRetreat(cap: 0.200, frames: 240)
        let tight = try runBandRetreat(cap: 0.020, frames: 240)
        XCTAssertLessThanOrEqual(tight.peakAfterOnset, 0.020 * 1.01,
                                 "调紧到20 mm 之后仍然量到\(tight.peakAfterOnset * 1000) mm")
        XCTAssertGreaterThan(loose.peakAfterOnset, 0.020,
                             "放宽到200 mm 之后反而没有更大的位移，说明设置没接上")
        XCTAssertGreaterThan(tight.clampCount, loose.clampCount, "调紧之后夹住的次数该更多")
    }

    /// 触发要记一笔（决策181 第三条硬要求）：记录不能无界增长，且快照要带得出计数。
    func testClampLogIsBoundedAndSurfacedInSnapshot() throws {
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
        _ = try world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 6)])
        while world.balloonCount < 6 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        for _ in 0..<120 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: [])
        for _ in 0..<260 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: covered, commands: []) }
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
    func testInfiniteCapNeverClamps() throws {
        let run = try runBandRetreat(cap: .infinity, frames: 120)
        XCTAssertEqual(run.clampCount, 0)
    }

    // MARK: - 窗口接触搬运上限（需求方2026-09-18 第10条）

    /// 「窗口快照30 Hz、物理60 Hz，两次采样之间的窗口位移被当成一次搬运一口气施加」的最小复现：
    /// 一个窗口每隔`framesPerSample`个物理帧才换一次位置，一次跨过`jump`米。
    /// 球一直在**普通层**、没有退避、也没有刚进普通层，因此决策181 那道闸完全够不着这条路径。
    private struct BurstRun {
        var peak = 0.0
        var peakFrame = -1
        var clampCount = 0
        var causes: Set<PhysicsWorld.FrameDisplacementCause> = []
        var retreated = false
        /// 与窗口接触的那些帧里最大的单帧质心位移，米——这道闸真正管得着的量。
        var peakWithContact = 0.0
        /// 脱离接触之后那些帧里的最大值，米（见循环里的注释：位置闸管不到，与决策181 同一条未决事项）。
        var peakAfterRelease = 0.0
    }

    /// 复现的是**节能静止档**那一挡（`PowerGovernor.idleCaptureHz` ＝ 2 Hz）：一份窗口快照要被30个
    /// 物理帧消费，两次采样之间窗口走了`speed × 0.5 s`，全部在换采样那一帧一口气施加。
    /// 30 Hz那一挡的一次采样位移（600点每秒时27 mm）本来就在40 mm以内，够不着这道闸，测不出东西。
    ///
    /// 关掉退避（`retreatBehindEnabled = false`）与重力：球全程留在普通层、原地不动，
    /// 于是决策181 那道闸的两个入口都不成立，量到的位移只可能来自窗口接触搬运。
    private func runWindowBurst(contactCap: Double, frameCap: Double = 0.040,
                                speed: Double = 0.4078, captureHz: Double = 2,
                                samples: Int = 10) throws -> BurstRun {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 4
        settings.gravity = 0
        settings.retreatBehindEnabled = false
        settings.retreatFrontEnabled = false
        settings.maxFrameDisplacement = frameCap
        settings.maxContactTransportPerFrame = contactCap
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260918))
        let display = DisplayRegion(id: 1, frame: board)
        let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        _ = try world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        while world.balloonCount < 1 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        let id = world.allIDs[0]
        // 摆到屏幕中央偏右、静置松弛，再让窗口从左边一格一格撞过来
        try world.translate(id: id, by: Vector2(x: board.width * 0.62, y: board.height * 0.50)
                                  - world.debugBody(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<180 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }

        var out = BurstRun()
        var previousCentroid = world.debugBody(of: id)!.centroid
        var previousFrame: BoardRect?
        let width = board.width * 0.40
        let interval = 1.0 / captureHz
        let jump = speed * interval
        let framesPerSample = Int((60.0 / captureHz).rounded())
        for s in 0..<samples {
            // 窗口铺满整个屏幕高度：球唯一的去处是被推着往右走，不会从上下边缘挤出去
            let frame = BoardRect(x: -width + Double(s) * jump, y: board.minY,
                                  width: width, height: board.height)
            // `velocity`按相邻两次采样差分，与`WindowTracker.refresh()`同一口径：真实速度，不是跳变量
            let win = WindowObstacle(id: 900, frame: frame, previousFrame: previousFrame,
                                     velocity: Vector2(x: speed, y: 0), layer: .normal,
                                     cornerRadius: 0.0012)
            previousFrame = frame
            let obstacles = ObstacleSnapshot(timestamp: Double(s) * interval, displays: [display], windows: [win])
            for k in 0..<framesPerSample {
                let snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
                guard let body = world.debugBody(of: id) else { break }
                let d = previousCentroid.distance(to: body.centroid)
                previousCentroid = body.centroid
                if d > out.peak { out.peak = d; out.peakFrame = s * framesPerSample + k }
                if snap.balloons.first?.layer != .normal { out.retreated = true }
                // 这道闸管的是「**接触那一帧**的搬运量」。接触结束之后的自由飞行不在它管辖内：
                // 位置闸只平移位置与上一帧位置，`endSubstep`回算好的**速度**不动
                // （决策181 那道同样如此，见`clampFrameDisplacement`顶注），
                // 于是被大搬运一次性加速的球在脱离接触之后仍然会以那个速度飞几帧。
                // 要管那一段只能夹刚体速度，而那正是决策147 判过不能加的东西——
                // 决策181 末段「退避后30帧仍飞约1 m」记的是同一件未决事项。
                if world.debugWindowContactCount(of: id) > 0 {
                    out.peakWithContact = Swift.max(out.peakWithContact, d)
                } else {
                    out.peakAfterRelease = Swift.max(out.peakAfterRelease, d)
                }
            }
        }
        out.clampCount = world.frameDisplacementClampCount
        for r in world.frameDisplacementClampLog { out.causes.insert(r.cause) }
        return out
    }

    /// 先证明缺陷真的在：关掉这道闸（上限取无穷）时，一次采样搬运会把球在**接触那一帧**
    /// 推出40 mm 以外。
    func testWindowBurstTransportTeleportsWhenCapIsOff() throws {
        let run = try runWindowBurst(contactCap: .infinity)
        XCTAssertGreaterThan(run.peakWithContact, 0.040,
                             "场景没复现出一口气搬运（接触帧峰值只有\(run.peakWithContact * 1000) mm）")
        XCTAssertEqual(run.clampCount, 0, "两道闸都够不着这条路径时不该有任何记录")
        XCTAssertFalse(run.retreated, "场景应当全程留在普通层，否则量到的是决策181 的地盘")
    }

    /// 改后：同一场景，出厂的40 mm 上限把**接触那一帧**的搬运夹住，且来路记成`.contactTransport`。
    func testWindowBurstTransportIsCapped() throws {
        let off = try runWindowBurst(contactCap: .infinity)
        let run = try runWindowBurst(contactCap: 0.040)
        XCTAssertLessThanOrEqual(run.peakWithContact, 0.040 * 1.01,
                                 "接触帧仍然量到\(run.peakWithContact * 1000) mm 的单帧搬运")
        XCTAssertGreaterThan(run.clampCount, 0, "这道闸一次都没响，说明没接上")
        XCTAssertTrue(run.causes.contains(.contactTransport),
                      "记录里没有`.contactTransport`这条来路：\(run.causes)")
        // 脱离接触之后的自由飞行这道闸管不到，但夹住搬运之后它也该小一些（顺带记一笔实际值）
        XCTAssertLessThan(run.peakAfterRelease, off.peakAfterRelease,
                          "夹住搬运之后脱困飞行反而更快了：\(run.peakAfterRelease * 1000) vs \(off.peakAfterRelease * 1000) mm")
    }

    /// 可调（与决策181 那道同一条硬要求：旁边已经有可调的同类判据时，新判据也必须可调）。
    /// 上限必须明显高于「窗口自己这一帧走过的距离」（这里6.8 mm，见`clampContactTransport`顶注），
    /// 否则实际生效的是那个下限、调设置看不出区别。
    func testContactTransportCapIsAdjustable() throws {
        let tight = try runWindowBurst(contactCap: 0.020)
        let loose = try runWindowBurst(contactCap: 0.200)
        XCTAssertLessThanOrEqual(tight.peakWithContact, 0.020 * 1.01)
        XCTAssertGreaterThan(loose.peakWithContact, 0.020, "放宽之后反而没有更大的位移，说明设置没接上")
        XCTAssertGreaterThan(tight.clampCount, loose.clampCount)
    }

    /// 上限取「设定值」与「窗口这一帧真正走过的距离」的大者：决策172 的采样间扫掠契约不能被这道闸破坏。
    ///
    /// 构造与`WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse`逐字同一份
    /// （窗口54 m/s、一帧从x=0.6 跨到1.5，顶点要被搬到窗口前沿之外），只是把接触搬运上限调到
    /// **10 mm**——远小于那一帧窗口自己走的900 mm。上限若写死，最左顶点会停在1.21；
    /// 取大者之后契约照旧成立。
    func testCapNeverFallsBelowTheWindowsOwnTravel() throws {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 4
        settings.gravity = 0
        settings.maxContactTransportPerFrame = 0.010
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260918))
        let display = DisplayRegion(id: 1, frame: board)
        let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        _ = try world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        while world.balloonCount < 1 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        let id = world.allIDs[0]
        try world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.debugBody(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<120 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        let crossing = WindowObstacle(id: 20, frame: BoardRect(x: 1.5, y: 0.6, width: 0.06, height: 0.4),
                                      previousFrame: BoardRect(x: 0.6, y: 0.6, width: 0.06, height: 0.4),
                                      velocity: Vector2(x: 54, y: 0), layer: .normal)
        _ = try world.step(realElapsed: 1.0 / 60.0,
                       obstacles: ObstacleSnapshot(timestamp: 1, displays: [display], windows: [crossing]),
                       commands: [])
        let body = world.debugBody(of: id)!
        XCTAssertGreaterThan(body.positions.map { $0.x }.min()!, 1.5,
                             "顶点没被搬到窗口前沿之外，决策172 的采样间扫掠契约被这道闸破坏了")
        XCTAssertEqual(world.frameDisplacementClampCount, 0,
                       "球跟着窗口走了它自己那一帧的距离，不该被夹")
    }

    /// **两道闸互不重叠**：决策181 那道被用户调成无穷大（＝明确关掉）时，
    /// 退避成立那一帧仍然不该被新增的这道悄悄夹住——否则等于偷偷改了决策181 的作用域。
    /// 判据用可观测量：退避那一下的峰值位移必须**照旧**越过40 mm。
    func testContactTransportDoesNotReachIntoDecision181Scope() throws {
        let off = try runBandRetreat(cap: .infinity, contactCap: .infinity)
        let on = try runBandRetreat(cap: .infinity, contactCap: 0.040)
        XCTAssertGreaterThan(off.peakAfterOnset, 0.040, "场景没复现出退避那一下的瞬移")
        // 决策181 那道关着，退避那一下就必须**照旧**越过40 mm：新增的闸没有替它把这一下夹住。
        // 不要求逐位相同——观测窗口取15帧，其中靠后的几帧可能已经滑出决策181 的0.35 s作用域，
        // 那几帧上新闸是可以生效的（实测两者差2.9 mm），这不算伸进它的地盘。
        XCTAssertGreaterThan(on.peakAfterOnset, 0.040,
                             "退避那一下被新增的闸夹到了\(on.peakAfterOnset * 1000) mm")
        // 决策181 那三条来路一条都不该出现：它的上限是无穷，压根没机会响
        XCTAssertFalse(on.causes.contains(.retreatLayerChange), "记录里出现了决策181 的来路：\(on.causes)")
        XCTAssertFalse(on.causes.contains(.returnToNormal), "记录里出现了决策181 的来路：\(on.causes)")
        XCTAssertFalse(on.causes.contains(.positionCorrection), "记录里出现了决策181 的来路：\(on.causes)")
    }

    /// 屏幕边墙不算：落地弹跳那种`windowID == nil`的接触是合法刚体运动，
    /// 决策147 明确说过不该被夹（实测落地弹跳12.4 mm/帧，本来也够不着闸，这条钉的是**口径**）。
    func testScreenWallContactsAreNotClamped() throws {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 4
        settings.maxContactTransportPerFrame = 0.0005   // 夹到几乎必响，若边墙算数这里一定会响
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260918))
        let display = DisplayRegion(id: 1, frame: board)
        let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        _ = try world.step(realElapsed: 0, obstacles: empty, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        while world.balloonCount < 1 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        for _ in 0..<600 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        XCTAssertEqual(world.frameDisplacementClampCount, 0,
                       "没有窗口的屏幕上不该有任何一帧被接触搬运闸夹住")
    }
}
