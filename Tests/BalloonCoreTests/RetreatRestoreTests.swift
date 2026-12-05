import Testing
import Foundation
@testable import BalloonCore

/// 「气球退避到窗口后方之后不会自动返回普通层」的守门（需求方2026-09-18 的优先缺陷，
/// 原话「重启就在后面」）。两条真因各有一组用例：
///
/// (一) 存档恢复出来的`.behind`没有任何退避状态，`endFrame`那一整段返回判定的入口是
///      `retreat.isRetreated`，于是四条返回判据一条都不进，它被当成「用户显式摆的层级」永不归还。
/// (二) `observeCoverageRelease`的返回线`max(threshold - hysteresis, 0)`在阈值 ≤ 回滞（0.15）时塌到0，
///      而遮盖比按定义非负，于是`coverage >= 0`恒成立、这条退避永远不返回。
@Suite final class RetreatRestoreTests {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    let dt = 1.0 / 60.0

    private func makeWorld() -> PhysicsWorld {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.retreatFrontEnabled = false        // 固定退后方，免得抽签把断言搅乱
        s.retreatBehindEnabled = true
        return PhysicsWorld(settings: s, rng: RandomSource(seed: 20260918))
    }

    private func obstacles(_ windows: [WindowObstacle]) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: 0, displays: [display], windows: windows)
    }

    private func window(_ id: Int, _ r: BoardRect) -> WindowObstacle {
        WindowObstacle(id: id, frame: r, previousFrame: r, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
    }

    // MARK: 真因一：存档恢复
    //
    // The restore cases run on the App's save route (rewritten 2026-12-05, known-issue review,
    // docs/reviews/known-issues-20261205.md). They used to restore with a bare `.restoreBalloon`
    // (no ordinary gas/fluid archive) into the reference World, which Core now rejects, so no body
    // was born. The App saves the owned checkpoint (R141OwnedAppRuntime: R141OwnedSession v3 holds
    // `captureOwnedCheckpoint()`) and on relaunch calls `restoreOwnedCheckpoint` on a fresh World of
    // the same construction; the expectations are unchanged.

    /// The App's World with the state in place, saved, and restored into a fresh App World.
    /// `.behind` without `explicit`: born under a full-screen window (spawned behind, a real retreat
    /// state). `.behind` with `explicit`: born in the clear, then placed behind by `setLayer`.
    private func savedAndRestored(layer: BalloonLayer, explicit: Bool,
                                  windows: [WindowObstacle]) throws -> (world: PhysicsWorld, id: BalloonID) {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.retreatFrontEnabled = false
        settings.retreatBehindEnabled = true
        let p = try ProductionWorld(settings, seed: 20260918, display: display, windows: windows)
        let obs = obstacles(windows)
        let id = try p.spawn(.round, at: Vector2(x: 1.15, y: 0.75), obstacles: obs)
        if explicit { try p.step([.setLayer(ids: [id], layer: layer)], obs) }
        for _ in 0..<30 { try p.step([], obs) }
        try #require(p.world.layer(of: id) == layer, "the saved state is not on the \(layer) layer")
        let data = try p.world.captureOwnedCheckpoint()

        let catalog = try ProductionWorld.catalog()
        let world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 20260918),
            birthMaterialPolicies: catalog.policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        world.transactionalFrames = true
        world.numericalContactMetersPerPixel = p.world.numericalContactMetersPerPixel
        world.setMaterialTailRowCandidateEnabled(true)
        let frame = try world.restoreOwnedCheckpoint(data, obstacles: obs, assets: catalog.assets)
        let restored = try #require(frame.metadata.balloons.first?.id, "the checkpoint restored no balloon")
        return (world, restored)
    }

    private func step(_ world: PhysicsWorld, _ windows: [WindowObstacle]) throws -> WorldSnapshot {
        try world.stepOwned(realElapsed: dt, obstacles: obstacles(windows), commands: [], substepsPerFrame: 4).metadata
    }

    /// 恢复出来的「退避层级」要带可返回的退避状态，窗口一让开就回普通层。
    /// 改动前：`isRetreated == false`，600帧内从未返回（本轮离屏实测）。
    @Test func testRestoredRetreatLayerComesBackWhenWindowsClear() throws {
        let cover = window(801, display.frame)
        let (world, id) = try savedAndRestored(layer: .behind, explicit: false, windows: [cover])
        let state = try #require(world.retreatState(of: id))
        #expect(state.isRetreated, "恢复出来的后层气球必须带退避状态，否则返回判据一条都不进")
        #expect(state.isSpawnedBehind, "按`observeSpawnBehindRelease`的口径返回（没有致压窗口可记）")
        #expect(world.layer(of: id) == .behind)

        // 窗口还在：不该回去
        for _ in 0..<120 { _ = try step(world, [cover]) }
        #expect(world.layer(of: id) == .behind, "窗口还盖着就该继续留在后层")

        // 窗口让开：应当很快回去
        var returned = -1
        for f in 1...300 {
            _ = try step(world, [])
            if world.layer(of: id) == .normal { returned = f; break }
        }
        #expect(returned > 0, "窗口让开后应当回到普通层（改动前：从未）")
        #expect(returned < 60, "让开之后一秒内就该回去")
        #expect((world.retreatState(of: id)?.isRetreated) == false, "回去了就不该还挂着退避状态")
    }

    /// 用户显式摆的层级照旧不归还——这是设计，不是缺陷（决策165／IF-6）。
    @Test func testRestoredExplicitLayerNeverComesBack() throws {
        let (world, id) = try savedAndRestored(layer: .behind, explicit: true, windows: [])
        #expect((world.retreatState(of: id)?.isRetreated) == false, "显式层级不该带退避状态")
        var snap = try step(world, [])
        #expect((snap.balloons.first { $0.id == id }?.layerIsExplicit) == true, "显式标记要随存档恢复")
        for _ in 0..<600 { snap = try step(world, []) }
        #expect(world.layer(of: id) == .behind, "用户显式摆的层级不归还")
    }

    /// 恢复到普通层的球不受影响（既有行为）。
    @Test func testRestoredNormalLayerIsUntouched() throws {
        let (world, id) = try savedAndRestored(layer: .normal, explicit: false, windows: [])
        #expect(world.layer(of: id) == .normal)
        #expect((world.retreatState(of: id)?.isRetreated) == false)
        for _ in 0..<60 { _ = try step(world, []) }
        #expect(world.layer(of: id) == .normal)
    }

    /// `setLayer`把层级标成「显式」，`returnToNormal`／退避把它清掉。快照要能读到这一位，
    /// 否则`WorldPersistence`存不下来。
    @Test func testExplicitFlagRoundTripsThroughSnapshot() throws {
        let world = makeWorld()
        var snap = try world.step(realElapsed: 0, obstacles: obstacles([]),
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        while snap.balloons.isEmpty { snap = try world.step(realElapsed: dt, obstacles: obstacles([]), commands: []) }
        let id = snap.balloons[0].id
        #expect(!snap.balloons[0].layerIsExplicit, "新出生的球不是显式层级")

        snap = try world.step(realElapsed: dt, obstacles: obstacles([]), commands: [.setLayer(ids: [id], layer: .behind)])
        #expect(snap.balloons[0].layer == .behind)
        #expect(snap.balloons[0].layerIsExplicit, "右键菜单摆的层级要标成显式")

        snap = try world.step(realElapsed: dt, obstacles: obstacles([]), commands: [.setLayer(ids: [id], layer: .normal)])
        #expect(!snap.balloons[0].layerIsExplicit, "摆回普通层等于放弃显式摆放")
    }

    /// 诊断（`balloonctl retreat`）要能把「在非普通层却没有退避状态」这一幕直接说出来。
    @Test func testDiagnosticsReportRestoredRetreatState() throws {
        let cover = window(802, display.frame)
        let (world, id) = try savedAndRestored(layer: .behind, explicit: false, windows: [cover])
        let snap = try step(world, [cover])
        let d = try #require(snap.retreatDiagnostics.first { $0.id == id })
        #expect(d.layer == .behind)
        #expect(!d.layerIsExplicit)
        #expect(d.isRetreated)
        #expect(d.reason == ("后层出生或存档恢复"))
        #expect(d.allWindowOverlap > d.allWindowOverlapLimit, "全屏窗口盖着，返回判据不该成立")
        #expect(!d.releaseSatisfied)
        #expect(!d.verdict.isEmpty)

        // 显式摆的球，诊断要说清「这是设计」
        _ = try world.stepOwned(realElapsed: dt, obstacles: obstacles([cover]),
                                commands: [.setLayer(ids: [id], layer: .behind)], substepsPerFrame: 4)
        let after = try step(world, [cover])
        let e = try #require(after.retreatDiagnostics.first { $0.id == id })
        #expect(e.layerIsExplicit)
        #expect(!e.isRetreated)
        #expect(e.verdict.contains("显式"), "诊断要把「用户显式摆的」与缺陷分开：\(e.verdict)")
    }

    // MARK: 真因二：遮盖返回线塌到0

    /// 遮盖比按定义非负，返回线一旦是0，`coverage >= 0`恒成立、这条退避永远不返回。
    /// 而「退避遮盖阈值」滑块的下限是5%、回滞固定0.15。
    @Test func testCoverageReleaseLineNeverCollapsesToZero() {
        for threshold in [0.05, 0.10, 0.15, 0.20, 0.50, 0.90] {
            let line = RetreatStateMachine.coverageReleaseThreshold(threshold: threshold, hysteresis: 0.15)
            #expect(line > 0, "阈值\(threshold)时返回线塌到0，遮盖退避变成单向阀")
            #expect(line <= threshold, "返回线不该高过触发阈值，否则一退避就立刻回去")
        }
    }

    /// 阈值 ≥ 0.30 时`threshold - hysteresis`本来就不低于`threshold / 2`，返回线**逐位不变**。
    @Test func testCoverageReleaseLineUnchangedForDefaultSettings() {
        for threshold in [0.30, 0.50, 0.75, 0.90, 1.00] {
            #expect(abs(RetreatStateMachine.coverageReleaseThreshold(threshold: threshold, hysteresis: 0.15) - (threshold - 0.15)) <= 1e-12, "默认档位（含0.90）不该被这次改动挪动")
        }
    }

    /// 端到端：低阈值下窗口完全让开，遮盖退避必须归还。改动前三档全是「从未」。
    @Test func testLowCoverageThresholdStillReleases() {
        for threshold in [0.05, 0.10, 0.15] {
            var m = RetreatStateMachine()
            m.forceRetreat(blockers: [], crowded: false, covered: true, speedLimitSeconds: 0)
            // 最短停留时间（需求方1.1.0 第4条新增的滞回）先走满：这条量的是**返回线**、不是滞回。
            m.tickRetreated(RetreatStateMachine.minRetreatDwellSeconds + 0.01)
            do { let observed = m.observeCoverageRelease(coverage: 0.0, threshold: threshold, hysteresis: 0.15); #expect(observed, "阈值\(threshold)、遮盖比0（窗口已经完全让开）时仍不返回") }
            #expect(!m.isRetreated)
        }
    }
}
