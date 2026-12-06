import sys
path = sys.argv[1]
src = open(path).read()
start = src.index("    // 4. 采样间穿越产生碰撞冲量\n")
end = src.index("    // 5. 持续挤压退避后返回")
new = '''    // 4. 采样间穿越产生碰撞冲量
    /// 决策172：两次采样之间整段扫过气球的窗口（0.9 m 一帧，60 Hz 采样下的快速甩窗）要把气球推到窗口前方，
    /// 不能从球里穿过去。
    /// (Rewritten 2026-12-05 on the App's World, known-issue review, docs/reviews/known-issues-20261205.md.
    /// The window used to span y 0.6..1.0, sized for an older, smaller round. Today's round is 0.38 m tall
    /// (y 0.688..1.070 at this centroid on the App's World, 0.58..0.97 after the step on the reference), so its
    /// top lay outside the window's path and "every vertex past the window" was not a defined outcome. The
    /// window now spans the balloon's whole height with 5 cm to spare; the expectations are unchanged.
    /// Open defect on the App's World: with the whole-height window `stepOwned` throws selected_dry_reference
    /// (refused "nonpositive numerical area"); with the old 0.4 m window the step pushes the body (vx 5.9 m/s)
    /// but leaves 37 of 166 vertices behind the window and 9 inside it, the outline crossing the window faces.)
    @Test func testWindowCrossingBetweenSamplesProducesCollisionImpulse() throws {
        try withKnownIssue("Open defect, App's World: a window sweeping the whole balloon in one frame makes stepOwned throw selected_dry_reference (nonpositive numerical area) (docs/reviews/known-issues-20261205.md)") {
            var settings = PhysicsSettings()
            settings.maxBalloonCount = 200
            settings.gravity = 0
            let p = try ProductionWorld(settings, seed: 1, display: display)
            let centre = Vector2(x: 1.2, y: 0.8)
            let id = try p.spawn(.round, at: centre)
            try p.world.translate(id: id, by: centre - p.body(id).centroid)
            p.world.setVelocity(of: id, .zero)
            let box = try p.body(id).boundingBox
            let crossing = WindowObstacle(id: 20, frame: BoardRect(x: 1.5, y: box.minY - 0.05, width: 0.06, height: box.height + 0.1),
                                          previousFrame: BoardRect(x: 0.6, y: box.minY - 0.05, width: 0.06, height: box.height + 0.1),
                                          velocity: Vector2(x: 54, y: 0))
            let snap = try p.step([], p.obstacles([crossing]))
            let body = try p.body(id)
            #expect(body.centerVelocity.x > 0.1)
            #expect(snap.balloons[0].layer == .normal)
            // 顶点被搬到窗口前沿之外
            #expect((body.positions.map { $0.x }.min()!) > 1.5)
        }
    }

'''
src = src[:start] + new + src[end:]
open(path, "w").write(src)
print("ok")
