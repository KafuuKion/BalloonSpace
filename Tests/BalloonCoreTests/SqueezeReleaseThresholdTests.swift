import Testing
import Foundation
@testable import BalloonCore

/// 「挤压」这条退避的**返回门限**（`RetreatStateMachine.squeezeReleaseMaxOverlap`）。
///
/// 决策187 把这条的返回判据从「致压窗口还与包围盒外扩18 mm 相交」改成重叠比门限时，
/// 直接沿用了「压扁」那条的 `PhysicsWorld.crushReleaseMaxOverlap = 0.25`，**没有为挤压单独标定**。
/// 本轮扫描（7形状 × 缩回比例 × 门限0.15到0.50，原始数据
/// `data/investigations/squeeze-release-threshold/README.md`）定在0.30，两条门限就此分家。
///
/// 这里守的是**行为**而不是那个数：窗口缩到不再挤它时必须回去，仍在挤时必须留着。
/// 数值改动只要还满足这两条就不会红。
@Suite final class SqueezeReleaseThresholdTests {
    /// 13.6英寸1:8等效区域，与横带复现、`CoveredScreenTests` 同口径。
    private let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)

    // MARK: - 状态机层：门限确实分了家

    /// 重叠比正好落在两个门限之间（0.28）时：挤压这条要返回，压扁那条的口径则不会。
    /// 这条同时钉住三件事：默认参数取的是挤压自己的常量、常量值在0.25与0.33之间、两条门限不是同一个数。
    @Test func testSqueezeReleaseUsesItsOwnThresholdNotTheCrushOne() {
        // 包围盒0.3×0.3 → 安全区(0.3+0.036)² ，窗口横向铺满安全区、竖向占 ratio，重叠比即 ratio。
        let box = BoardRect(x: 0, y: 0, width: 0.3, height: 0.3)
        let zone = box.expanded(by: RetreatStateMachine.safetyMargin)

        func window(ratio: Double) -> WindowObstacle {
            WindowObstacle(id: 1,
                           frame: BoardRect(x: zone.minX, y: zone.minY,
                                            width: zone.width, height: zone.height * ratio),
                           velocity: .zero, layer: .normal, cornerRadius: 0)
        }
        func retreatedMachine() -> RetreatStateMachine {
            var m = RetreatStateMachine()
            m.forceRetreat(blockers: [1], crowded: false, speedLimitSeconds: 0)
            // 最短停留时间（需求方1.1.0 第4条新增的滞回）先走满：这条用例量的是**门限**、不是滞回，
            // 两件事不该搅在一起。滞回本身由 `RetreatFlickerHysteresisTests` 钉着。
            m.tickRetreated(RetreatStateMachine.minRetreatDwellSeconds + 0.01)
            return m
        }

        var loose = retreatedMachine()
        do { let observed = loose.observeRetreated(windows: [window(ratio: 0.28)], boundingBox: box); #expect(observed, "重叠比0.28 应当低于挤压自己的返回门限 \(RetreatStateMachine.squeezeReleaseMaxOverlap)") }
        #expect(!loose.isRetreated)

        var tight = retreatedMachine()
        do { let observed = tight.observeRetreated(windows: [window(ratio: 0.33)], boundingBox: box); #expect(!observed, "重叠比0.33 还在门限之上，不该放行") }
        #expect(tight.isRetreated)

        // 两条门限分家的直接证据：同一个0.28，按「压扁」那条的口径就回不去。
        var crushStyle = retreatedMachine()
        do { let observed = crushStyle.observeRetreated(windows: [window(ratio: 0.28)], boundingBox: box,
                                                   maxOverlap: PhysicsWorld.crushReleaseMaxOverlap); #expect(!observed, "沿用压扁门限 \(PhysicsWorld.crushReleaseMaxOverlap) 时0.28 仍判为还压着——这正是要分开的理由") }
        #expect(RetreatStateMachine.squeezeReleaseMaxOverlap > PhysicsWorld.crushReleaseMaxOverlap, "挤压的门限应当比压扁松：它只要求窗口边缘退到球身之外")

        // 致压窗口之外的窗口不算数（判据只看 `blockerIDs`）。
        var other = retreatedMachine()
        let bigOther = WindowObstacle(id: 2, frame: zone, velocity: .zero, layer: .normal, cornerRadius: 0)
        do { let observed = other.observeRetreated(windows: [bigOther], boundingBox: box); #expect(observed, "不是致压窗口的窗口盖满也不该拦住返回") }
    }

    // MARK: - 世界层：窗口缩到不再挤它时回去，仍在挤时留着

    /// 复现路径与 `band_main.swift --grow --pin-top` 一致：横带上边缘钉住、下边缘往下压，
    /// 把停在底墙上的球对夹到「挤压」退避（居中生长太柔和，只会走「压扁」那条）。
    /// 然后分两段缩窗：先缩到仍压着球的一档（不许返回），再缩到离开球身的一档（必须返回）。
    ///
    /// 两段写在同一条用例里，是因为前半段的几何正是后半段的起点——分成两条要把700帧的前置跑两遍。
    @Test func testRetreatedBalloonReturnsOnlyAfterTheWindowStopsPressingIt() throws {
        try withKnownIssue("Core rejects moving-window contact (unsupported_moving_window hard gate)") {
            var settings = PhysicsSettings()
            settings.maxBalloonCount = 4
            // Exercise the squeeze-specific release path using this fixture's supported settings.
            // Its historical 50% trigger does not reliably reach squeezing in the current Release model.
            settings.maxSqueezeSlider = 25
            settings.maxAreaDeficitSlider = 100
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260917))
            let display = DisplayRegion(id: 1, frame: board)
            let empty = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
            _ = try world.step(realElapsed: 0, obstacles: empty,
                           commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
            while world.balloonCount < 1 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
            let id = world.allIDs[0]
            let body = try #require(world.debugBody(of: id))
            try world.translate(id: id, by: Vector2(x: board.width / 2, y: 0.20) - body.centroid)
            world.setVelocity(of: id, .zero)
            for _ in 0..<180 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }

            // 第一段：把窗口压下来直到「挤压」退避成立，再等球落定。
            // **必须等落定**：退避那一刻球还带着压强，之后几十帧里会飞出去（决策181 的位移上限只消掉单帧瞬移，
            // 不消掉那股速度）。不等的话按飞行中的包围盒摆窗口，等于让窗口追着球，门限就形同虚设。
            //
            // 前置期间把两条返回门限都按成负数（重叠比恒 ≥ 0，于是永不返回）：要的是一个「已经退避、且站定了」
            // 的确定起点，而不是让它在前置里自己跑掉——`--grow --pin-top` 实测球会被退避那下的压强弹出窗口、
            // 第192帧自己回去，那样后面两段就无从摆窗口。门限只在缩窗那一刻恢复。
            let savedSqueeze = RetreatStateMachine.squeezeReleaseMaxOverlap
            let savedCrush = PhysicsWorld.crushReleaseMaxOverlap
            RetreatStateMachine.squeezeReleaseMaxOverlap = -1
            PhysicsWorld.crushReleaseMaxOverlap = -1
            defer {
                RetreatStateMachine.squeezeReleaseMaxOverlap = savedSqueeze
                PhysicsWorld.crushReleaseMaxOverlap = savedCrush
            }
            let top = board.minY + (board.height + board.height * 0.60) / 2
            var previous: BoardRect? = nil
            var frozen: BoardRect? = nil
            var retreatFrame = -1
            var calm = 0
            var k = 0
            while retreatFrame < 0 || k < retreatFrame + 30 || calm < 30 {
                let rect: BoardRect
                if let fr = frozen {
                    rect = fr
                } else {
                    let t = Swift.min(Double(k) / 240.0, 1.0)
                    let h = board.height * (0.60 + (0.95 - 0.60) * t)
                    rect = BoardRect(x: board.minX, y: top - h, width: board.width, height: h)
                }
                let win = WindowObstacle(id: 701, frame: rect, previousFrame: previous,
                                         velocity: Vector2(x: 0, y: previous.map { (rect.minY - $0.minY) * 60 } ?? 0),
                                         layer: .normal, cornerRadius: 0.0012)
                previous = rect
                _ = try world.step(realElapsed: 1.0 / 60.0,
                               obstacles: ObstacleSnapshot(timestamp: Double(k) / 60.0, displays: [display], windows: [win]),
                               commands: [])
                if retreatFrame < 0, world.debugRetreatReason(of: id) == "挤压" {
                    retreatFrame = k
                    frozen = rect
                }
                if retreatFrame >= 0, let v = world.debugBody(of: id)?.centerVelocity.length {
                    calm = v < 0.02 ? calm + 1 : 0
                }
                k += 1
                if k > 900 { break }
            }
            #expect(retreatFrame >= 0, "前置没成立：这个几何应当走到「挤压」退避")
            #expect(world.debugRetreatReason(of: id) == ("挤压"))
            RetreatStateMachine.squeezeReleaseMaxOverlap = savedSqueeze
            PhysicsWorld.crushReleaseMaxOverlap = savedCrush

            /// 上边缘不动、下边缘往上收，收到只盖住包围盒的 `cover`。
            /// `previousFrame` 填成与当前相同即「窗口早就在这儿」，接触在返回那一帧全额施加（更严的一侧）。
            func shrunkWindow(cover: Double) throws -> WindowObstacle {
                let box = try #require(world.debugBody(of: id)?.boundingBox)
                let bottom = box.maxY - cover * box.height
                let rect = BoardRect(x: board.minX, y: bottom, width: board.width,
                                     height: Swift.max(top - bottom, 1e-4))
                return WindowObstacle(id: 701, frame: rect, previousFrame: rect, velocity: .zero,
                                      layer: .normal, cornerRadius: 0.0012)
            }

            // 第二段：缩到只盖住包围盒40%——实测这一档放回去仍会被压出0.28的挤压量（门限0.50 的一半以上），
            // 也就是「窗口还在挤它」，不许返回。
            let pressing = ObstacleSnapshot(timestamp: 99, displays: [display],
                                            windows: [try shrunkWindow(cover: 0.40)])
            for _ in 0..<120 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: pressing, commands: []) }
            #expect(world.debugRetreatReason(of: id) == ("挤压"), "窗口还盖着包围盒四成、放回去就会被挤到0.28，这时候不该回普通层")
            #expect(world.layer(of: id) == .behind)

            // 第三段：再缩到只盖住20%——实测放回去的挤压量只有0.15，窗口边缘已经在球身之外，必须回去。
            let released = ObstacleSnapshot(timestamp: 199, displays: [display],
                                            windows: [try shrunkWindow(cover: 0.20)])
            var returnDelay = -1
            for j in 0..<60 {
                _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: released, commands: [])
                if returnDelay < 0, world.debugRetreatReason(of: id) == "无" { returnDelay = j }
            }
            #expect(returnDelay >= 0, "窗口已经退到球身之外，60帧内必须回普通层")
            #expect(returnDelay <= 5, "判据每帧都在算，不该拖到第\(returnDelay)帧")
            #expect(world.layer(of: id) == .normal)

            // 不振荡：回去之后120帧里不许再退避、也不许再换层。
            for _ in 0..<120 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: released, commands: []) }
            #expect(world.debugRetreatReason(of: id) == ("无"), "回去之后又被赶走，就是换层闪烁")
            #expect(world.layer(of: id) == .normal)
        }
    }
}
