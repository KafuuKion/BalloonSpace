import Testing
import Foundation
@testable import BalloonCore

/// 窗口遮盖与拥挤退避（需求方2026-09-16）：窗口压上来时气球应当退避而不是被压扁。
@Suite final class RetreatCoverageTests {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))

    private func makeWorld(_ configure: ((inout PhysicsSettings) -> Void)? = nil) -> PhysicsWorld {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.maxBalloonCount = 20
        configure?(&s)
        return PhysicsWorld(settings: s, rng: RandomSource(seed: 20260916))
    }

    private func obstacles(_ windows: [WindowObstacle]) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: 0, displays: [display], windows: windows)
    }

    /// 决策147：窗口铺满整屏时，抛出去的球应当按惯性飞，而不是被`driftOutOfCover`每帧按回原地。
    /// 断言的是**位移**不是速度：`translate`只改`positions`，速度回算看不到它，
    /// 所以病征恰恰是「速度读数正常、位置却走不动」，只看速度会漏掉。
    @Test func testThrownBalloonKeepsItsPathUnderFullScreenWindow() throws {
        let world = makeWorld { $0.gravity = 0 }
        let empty = obstacles([])
        var snap = try world.step(realElapsed: 0, obstacles: empty,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        while snap.balloons.isEmpty { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        let id = snap.balloons[0].id
        // 盖住屏幕96%：可用面积小于「最大一只球标准面积的两倍」，拥挤判据成立
        let cover = WindowObstacle(id: 901, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.45),
                                   previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
        let obs = obstacles([cover])
        for _ in 0..<180 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: []) }
        #expect(snap.balloons[0].layer != .normal, "窗口铺满时应当因拥挤退避")

        let body = try #require(world.debugBody(of: id))
        try world.translate(id: id, by: Vector2(x: 0.45, y: 0.75) - body.centroid)
        world.setVelocity(of: id, Vector2(x: 0.8, y: 0))
        let start = body.centroid
        for _ in 0..<180 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: []) }
        let travelled = body.centroid.x - start.x
        #expect(travelled > 0.3, "改动前只前进0.1 m就停死并往回退（本机实测103 mm）")
        #expect(abs(body.centroid.y - start.y) < 0.1, "不该被drift横向推走")
    }

    /// 覆盖整个显示器的窗口：全部退避，且形态与速度都健康。
    @Test func testFullScreenWindowMakesEveryoneRetreat() throws {
        let world = makeWorld()
        let empty = obstacles([])
        var snap = try world.step(realElapsed: 0, obstacles: empty,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 4)])
        while snap.balloons.count < 4 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        for _ in 0..<120 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: empty, commands: []) }
        #expect(snap.balloons.allSatisfy { $0.layer == .normal }, "没有窗口时不该退避")

        let full = WindowObstacle(id: 900, frame: display.frame, previousFrame: nil, velocity: .zero,
                                  layer: .normal, cornerRadius: 0.0012)
        for _ in 0..<60 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([full]), commands: []) }
        #expect(snap.balloons.allSatisfy { $0.layer != .normal }, "全屏窗口下应当全部退避")
        for b in snap.balloons {
            guard let body = world.debugBody(of: b.id) else { continue }
            var area = 0.0, std = 0.0
            for r in body.regions where !r.isThroat { area += r.area; std += r.standardArea }
            #expect((area / std) > 0.8, "退避之后形态应当完好，而不是被压扁")
            #expect(body.maxSpeed() < 2.0, "退避不该把气球弹出去（瞬移）")
        }
    }

    /// 退避之后，窗口不走就不回去（需求方：在窗口面积回到合理状态前不回到原层）。
    @Test func testStaysRetreatedWhileWindowRemains() throws {
        let world = makeWorld()
        let full = WindowObstacle(id: 901, frame: display.frame, previousFrame: nil, velocity: .zero,
                                  layer: .normal, cornerRadius: 0.0012)
        var snap = try world.step(realElapsed: 0, obstacles: obstacles([]),
                              commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        while snap.balloons.count < 2 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([]), commands: []) }
        for _ in 0..<300 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([full]), commands: []) }
        #expect(snap.balloons.allSatisfy { $0.layer != .normal }, "窗口还在就不该回去")
        for _ in 0..<120 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([]), commands: []) }
        #expect(snap.balloons.allSatisfy { $0.layer == .normal }, "窗口走了应当回到普通层")
    }

    /// 被拖动中的气球顶到窗口时退到前方，且拖拽不中断（需求方2026-09-16）。
    @Test func testDraggedBalloonRetreatsToFront() throws {
        let world = makeWorld()
        var snap = try world.step(realElapsed: 0, obstacles: obstacles([]),
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons[0].id
        try world.translate(id: id, by: Vector2(x: 1.9, y: 0.75) - world.body(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<60 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([]), commands: []) }
        // 抓住之后，一个大窗口正好盖上来：此时应当退到前方，而不是被压在窗口里
        let target = world.body(of: id)!.centroid
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([]),
                          commands: [.grabBegin(id: id, worldPoint: target)])
        let win = WindowObstacle(id: 902, frame: display.frame, previousFrame: nil, velocity: .zero,
                                 layer: .normal, cornerRadius: 0.0012)
        for _ in 0..<60 {
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([win]),
                              commands: [.grabMove(worldPoint: target)])
        }
        #expect(snap.balloons[0].layer == .front, "拖动中顶到窗口应当退到前方")
        #expect(snap.balloons[0].isGrabbed, "退避不该打断拖拽")
    }

    /// Ready-state corruption is rejected before the old silent-recovery path.
    @Test func testUnownedNonfiniteMutationIsRejectedWithoutPublication() throws {
        let world = makeWorld()
        var snap = try world.step(realElapsed: 0, obstacles: obstacles([]),
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons[0].id
        for _ in 0..<60 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([]), commands: []) }
        let body = try #require(world.debugBody(of: id))
        let poseBits = body.positions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
        let historyBits = body.previousPositions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
        let referenceBits = body.selfCCDStartPositions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
        let incarnation = body.provenanceIncarnation, generation = body.provenanceCommittedGeneration
        let terminalCalls = body.terminalConstraintCalls
        #expect(body.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        #expect(!body.isUnrecoverable)
        #expect(body.provenanceFailureReason == nil)
        // Preserve the original attempted fault and its timing. The unauthorized
        // nonfinite write is now refused; no corrupted accepted root is invented.
        body.setVertex(0, position: Vector2(x: .infinity, y: 0))
        body.updateRegionGeometry()
        #expect(body.provenanceFailureReason == ("contact_provenance_unowned_pose_write"))
        #expect((body.positions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }) == poseBits)
        #expect(!body.isUnrecoverable)
        #expect(body.provenanceIncarnation == incarnation)
        #expect(body.provenanceCommittedGeneration == generation)
        do { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([]), commands: []); Issue.record("expected an error") } catch { #expect(error is WorldStepFailure) }
        let failure = try #require(world.firstProvenanceFrameFailure)
        #expect(failure.reason == ("contact_provenance_unowned_pose_write"))
        #expect(failure.completedGlobalSubsteps == 0)
        #expect(failure.publishedTime == snap.simTime)
        #expect(failure.diagnosticSnapshot.simTime == snap.simTime)
        let after = try #require(world.debugBody(of: id))
        #expect(after === body)
        #expect((after.positions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }) == poseBits)
        #expect((after.previousPositions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }) == historyBits)
        #expect((after.selfCCDStartPositions.flatMap { [$0.x.bitPattern, $0.y.bitPattern] }) == referenceBits)
        #expect(after.provenanceIncarnation == incarnation)
        #expect(after.provenanceCommittedGeneration == generation)
        #expect(after.terminalConstraintCalls == terminalCalls)
        #expect(!after.isUnrecoverable)
        #expect(failure.diagnosticSnapshot.balloons.first?.layer == snap.balloons.first?.layer)
    }
}
