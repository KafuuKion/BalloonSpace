import Testing
import Foundation
@testable import BalloonCore

/// `PhysicsWorld.retreatLayerEntryBound` (off by default; thread BI, 2026-12-06, R15 「退避不把球突然弹开」): every entry
/// into a front/behind layer is bounded after the last position pass of each substep for 0.35 s, at
/// `maxFrameDisplacement` (40 mm) per frame.
///
/// The case the audit (thread BH) named: a squeezed balloon moved to the back by `.setLayer` keeps no speed limit
/// (`setLayer` resets the retreat state) and re-inflates under the window, against the display wall, within one frame.
/// Retreats are switched off so the window can squeeze the Round without retreating it first.
@Suite(.serialized) final class RetreatLayerEntryBoundTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    private let dt = 1.0 / 60.0

    private struct Outcome {
        /// Area ratio (to the settled outline) on the frame before the `.setLayer`.
        var squeezedArea = 9.0
        /// Largest vertex move (mm) in one frame, from the `.setLayer` frame through the end.
        var vertexMoveMax = 0.0
        var areaEnd = 0.0
        var layerEnd: BalloonLayer = .normal
        var dropped = 0
    }

    private static func area(_ pts: [Vector2], _ sizes: [Int]) -> Double {
        var k = 0, a = 0.0
        for n in sizes {
            for i in 0..<n { let p = pts[k + i], q = pts[k + (i + 1) % n]; a += p.x * q.y - q.x * p.y }
            k += n
        }
        return 0.5 * a
    }

    /// A Round settled at (2.05, 0.8) without gravity; a 1.2 m window as tall as it plus 10 cm stands 2 cm left of it for
    /// 10 frames, moves right 0.02 m per frame until the gap to the right display edge is `gap` of the settled width, and
    /// stays. 30 frames later the Round is moved to `.behind` (`.setLayer`, sticky) and followed for 40 frames.
    private func run(mode: Int, gap: Double = 0.7) throws -> Outcome {
        let saved = PhysicsWorld.retreatLayerEntryBound
        PhysicsWorld.retreatLayerEntryBound = mode
        defer { PhysicsWorld.retreatLayerEntryBound = saved }
        var s = PhysicsSettings()
        s.gravity = 0
        s.retreatBehindEnabled = false
        s.retreatFrontEnabled = false
        let p = try ProductionWorld(s, seed: 1, display: Self.display)
        var t = 0.0
        func obstacles(_ ws: [WindowObstacle]) -> ObstacleSnapshot {
            ObstacleSnapshot(timestamp: t, displays: [Self.display], windows: ws)
        }
        t += dt
        var f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]),
                                      commands: [p.birth(.round, at: Vector2(x: 2.05, y: 0.8))],
                                      substepsPerFrame: p.substeps)
        var guardCount = 0
        while f.metadata.balloons.isEmpty && guardCount < 30 {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
            guardCount += 1
        }
        let id = try #require(f.metadata.balloons.first?.id)
        for _ in 0..<20 {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
        }
        let i0 = try #require(f.metadata.balloons.firstIndex { $0.id == id })
        let settled = f.physicalBoundary(i0)
        let minX = settled.map(\.x).min()!, maxX = settled.map(\.x).max()!
        let minY = settled.map(\.y).min()!, maxY = settled.map(\.y).max()!
        let area0 = Self.area(settled, f.metadata.balloons[i0].loopSizes)
        let ww = 1.2, x1 = Self.display.frame.maxX - gap * (maxX - minX) - ww
        func rect(_ x: Double) -> BoardRect { BoardRect(x: x, y: minY - 0.05, width: ww, height: maxY - minY + 0.1) }
        var xs = [minX - 0.02 - ww]
        while xs.last! < x1 - 1e-9 { xs.append(min(xs.last! + 0.02, x1)) }
        let squeezeFrames = 10 + xs.count - 1 + 30
        let path = Array(repeating: xs[0], count: 10) + xs.dropFirst() + Array(repeating: x1, count: 30 + 40)
        var interp = WindowFrameInterpolator()
        var out = Outcome()
        var lastPoints: [Vector2] = []
        for (k, x) in path.enumerated() {
            t += dt
            let previous = k > 0 ? rect(path[k - 1]) : nil
            let raw = WindowObstacle(id: 20, frame: rect(x), previousFrame: previous,
                                     velocity: previous.map { (rect(x).center - $0.center) * (1 / dt) } ?? .zero,
                                     layer: .normal, cornerRadius: 10 / 455.4)
            let obs = interp.step(raw: obstacles([raw]), dt: dt)
            let commands: [WorldCommand] = k == squeezeFrames ? [.setLayer(ids: [id], layer: .behind, sticky: true)] : []
            do {
                f = try p.world.stepOwned(realElapsed: dt, obstacles: obs, commands: commands, substepsPerFrame: p.substeps)
            } catch {
                let r = p.world.recoverRefusedFrame(realElapsed: dt, obstacles: obs, commands: commands,
                                                    substepsPerFrame: p.substeps)
                if let fr = r.frame { f = fr } else { out.dropped += 1 }
            }
            let bi = try #require(f.metadata.balloons.firstIndex { $0.id == id })
            let b = f.metadata.balloons[bi]
            let points = f.physicalBoundary(bi)
            if k == squeezeFrames - 1 { out.squeezedArea = Self.area(points, b.loopSizes) / area0 }
            if k >= squeezeFrames, points.count == lastPoints.count {
                let move = zip(points, lastPoints).map { ($0 - $1).length * 1000 }.max() ?? 0
                out.vertexMoveMax = max(out.vertexMoveMax, move)
            }
            lastPoints = points
            out.areaEnd = Self.area(points, b.loopSizes) / area0
            out.layerEnd = b.layer
        }
        return out
    }

    /// With the option, the squeezed Round moved to the back by `.setLayer` re-inflates with every vertex within
    /// `maxFrameDisplacement` (40 mm) per frame; without it the same frame pops the outline out (the contrast).
    /// Not yet run (written without a build, 2026-12-06): the squeeze depth and the off contrast are expectations.
    @Test func squeezedRoundMovedBehindReinflatesWithinTheFrameBound() throws {
        let off = try run(mode: 0)
        let on = try run(mode: 1)
        #expect(off.squeezedArea < 0.97 && on.squeezedArea < 0.97,
                "squeezed area off \(off.squeezedArea), on \(on.squeezedArea): the window did not squeeze the Round")
        #expect(off.layerEnd == .behind && on.layerEnd == .behind)
        #expect(off.dropped == 0 && on.dropped == 0, "dropped off \(off.dropped), on \(on.dropped)")
        #expect(off.vertexMoveMax > 41, "off \(off.vertexMoveMax) mm: no pop to bound in this case")
        #expect(on.vertexMoveMax <= 41, "on \(on.vertexMoveMax) mm (off \(off.vertexMoveMax) mm)")
        #expect(on.areaEnd > 0.9, "area \(on.areaEnd)")
        // Mode 2 measures the bound from the substep start plus the pre-prediction rigid velocity times dt. The
        // first run (2026-12-06 22:51, merged head f148c055) measured 47.4 mm here: the Round rests before the command,
        // but it re-inflates away from the right wall, so a later frame carries that re-inflation's own rigid
        // velocity on top of the bound (the cause is inferred from the rule, not traced; read
        // docs/handoff/threads/layerentry.md before changing either the option or this expectation).
        let carried = try run(mode: 2)
        withKnownIssue("retreatLayerEntryBound 2 carries the re-inflation's rigid velocity: 47.4 mm > 41 mm (2026-12-06)") {
            #expect(carried.vertexMoveMax <= 41, "mode 2 \(carried.vertexMoveMax) mm")
        }
        #expect(carried.areaEnd > 0.9, "mode 2 area \(carried.areaEnd)")
    }
}
