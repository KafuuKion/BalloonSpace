import Testing
import Foundation
@testable import BalloonCore

/// A frame that crushes a balloon to zero area is refused at its end (`PhysicsWorld.refuseCollapsedFrameEnd`, on since
/// 2026-12-06), so the refused-frame recovery can retreat the balloon from the state before it.
///
/// Thread V's case (wsweep "edge", Treble, no gravity, 0.02 m per frame, `closingWallPinch` off): a 1.2 m window closes the
/// Treble against the right display edge. The window's first frame flush with the edge flattened it to area -0.000 and
/// that frame was accepted. Every later frame measures its start pose and was refused as "nonpositive numerical area";
/// the recovery's forced retreat re-steps from the same collapsed pose and is refused too, so every frame was dropped
/// (119 in a row in the probe) and the App fails after 3 s of drops.
@Suite(.serialized) final class CollapsedFrameEndTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    private let dt = 1.0 / 60.0

    private struct Outcome {
        var maxDropped = 0, recovered = 0, left = false, areaEnd = 0.0, leaveMove = 0.0, moveMaxAfterLeave = 0.0
        /// The largest vertex move (mm) in the frame the balloon left the normal layer (the recovered frame).
        var leaveVertexMove = 0.0
    }

    private static func area(_ pts: [Vector2], _ sizes: [Int]) -> Double {
        var k = 0, a = 0.0
        for n in sizes {
            for i in 0..<n { let p = pts[k + i], q = pts[k + (i + 1) % n]; a += p.x * q.y - q.x * p.y }
            k += n
        }
        return 0.5 * a
    }

    /// The balloon settles at (2.05, 0.8) without gravity (born at (2.05, 0.45) and settled on the floor with it); a 1.2 m window as tall as it plus 10 cm stands 2 cm left of
    /// it for 10 frames, moves right `step` per frame until flush with the display edge and stays 90 frames. Fed as the
    /// App feeds windows: a refused frame is recovered (`recoverRefusedFrame`) or dropped.
    private func run(_ shape: BalloonShape, step: Double, refuseAtEnd: Bool = true, gravity: Bool = false,
                     easeOut: Bool = false, afterPasses: Bool = false) throws -> Outcome {
        let saved = (PhysicsWorld.refuseCollapsedFrameEnd, PhysicsWorld.closingWallPinch, PhysicsWorld.recoveryRetreatEasesOut,
                     PhysicsWorld.recoveryRetreatEasesOutAfterPasses)
        PhysicsWorld.refuseCollapsedFrameEnd = refuseAtEnd
        PhysicsWorld.closingWallPinch = 0
        PhysicsWorld.recoveryRetreatEasesOut = easeOut
        PhysicsWorld.recoveryRetreatEasesOutAfterPasses = afterPasses
        defer {
            (PhysicsWorld.refuseCollapsedFrameEnd, PhysicsWorld.closingWallPinch, PhysicsWorld.recoveryRetreatEasesOut,
             PhysicsWorld.recoveryRetreatEasesOutAfterPasses) = saved
        }
        var s = PhysicsSettings()
        if !gravity { s.gravity = 0 }
        let p = try ProductionWorld(s, seed: 1, display: Self.display)
        var t = 0.0
        func obstacles(_ ws: [WindowObstacle]) -> ObstacleSnapshot {
            ObstacleSnapshot(timestamp: t, displays: [Self.display], windows: ws)
        }
        t += dt
        var f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]),
                                      commands: [p.birth(shape, at: Vector2(x: 2.05, y: gravity ? 0.45 : 0.8))],
                                      substepsPerFrame: p.substeps)
        var guardCount = 0
        while f.metadata.balloons.isEmpty && guardCount < 30 {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
            guardCount += 1
        }
        let id = try #require(f.metadata.balloons.first?.id)
        // As the probe's wsweep: 20 frames without gravity, 150 with it (it lands and settles on the floor).
        for _ in 0..<(gravity ? 150 : 20) {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
        }
        let i0 = try #require(f.metadata.balloons.firstIndex { $0.id == id })
        let settled = f.physicalBoundary(i0)
        let minX = settled.map(\.x).min()!, minY = settled.map(\.y).min()!, maxY = settled.map(\.y).max()!
        let area0 = Self.area(settled, f.metadata.balloons[i0].loopSizes)
        let ww = 1.2, x1 = Self.display.frame.maxX - ww
        func rect(_ x: Double) -> BoardRect { BoardRect(x: x, y: minY - 0.05, width: ww, height: maxY - minY + 0.1) }
        var xs = [minX - 0.02 - ww]
        while xs.last! < x1 - 1e-9 { xs.append(min(xs.last! + step, x1)) }
        let path = Array(repeating: xs[0], count: 10) + xs.dropFirst() + Array(repeating: x1, count: 90)
        var interp = WindowFrameInterpolator()
        var out = Outcome(), dropped = 0
        var last: Vector2?, lastPoints: [Vector2] = []
        for (k, x) in path.enumerated() {
            t += dt
            let previous = k > 0 ? rect(path[k - 1]) : nil
            let raw = WindowObstacle(id: 20, frame: rect(x), previousFrame: previous,
                                     velocity: previous.map { (rect(x).center - $0.center) * (1 / dt) } ?? .zero,
                                     layer: .normal, cornerRadius: 10 / 455.4)
            let obs = interp.step(raw: obstacles([raw]), dt: dt)
            do {
                f = try p.world.stepOwned(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
                dropped = 0
            } catch {
                let r = p.world.recoverRefusedFrame(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
                if let fr = r.frame {
                    f = fr; out.recovered += 1; dropped = 0
                } else {
                    // The App drops the frame (the world holds the last accepted state) and steps again.
                    dropped += 1; out.maxDropped = max(out.maxDropped, dropped)
                }
            }
            let bi = try #require(f.metadata.balloons.firstIndex { $0.id == id })
            let b = f.metadata.balloons[bi]
            let c = Vector2(x: Double(b.areaCentroid.x), y: Double(b.areaCentroid.y))
            let move = last.map { (c - $0).length * 1000 } ?? 0
            let points = f.physicalBoundary(bi)
            if out.left { out.moveMaxAfterLeave = max(out.moveMaxAfterLeave, move) }
            else if b.layer != .normal {
                out.left = true; out.leaveMove = move
                if points.count == lastPoints.count {
                    out.leaveVertexMove = zip(points, lastPoints).map { ($0 - $1).length * 1000 }.max() ?? 0
                }
            }
            last = c; lastPoints = points
            out.areaEnd = Self.area(f.physicalBoundary(bi), b.loopSizes) / area0
        }
        return out
    }

    /// Refused at its end, the crushing frame is recovered by a retreat: no frame is dropped and the Treble is whole.
    @Test func crushedTrebleRetreatsInsteadOfStallingTheWorld() throws {
        let r = try run(.treble, step: 0.02)
        #expect(r.maxDropped == 0, "dropped \(r.maxDropped) frames in a row")
        #expect(r.recovered >= 1)
        #expect(r.left)
        #expect(r.areaEnd > 0.9, "area \(r.areaEnd)")
    }

    /// The old acceptance, the measured contrast: every frame after the crush is dropped (the App fails after 3 s).
    @Test func acceptedCollapseStallsTheWorld() throws {
        let r = try run(.treble, step: 0.02, refuseAtEnd: false)
        #expect(r.maxDropped >= 60, "dropped \(r.maxDropped) frames in a row")
        #expect(r.areaEnd < 0.05, "area \(r.areaEnd)")
    }

    /// `recoveryRetreatEasesOut` (off by default): after the recovered frame the forced retreat re-inflates under the
    /// corridor recovery bound instead of springing off the wall. Round with gravity, window at 0.1 m per frame, recovered
    /// once: the largest centroid move once the window stopped was 111 mm without and 12 mm with it in the probe (wsweep
    /// edge, 2026-12-06). The recovered frame itself still jumps with the option (here about 55 mm; Treble 121 mm): the
    /// bound runs before the wall projection and later passes of the same substep move the squeezed outline further.
    @Test func forcedRetreatEasesOutWithTheOption() throws {
        let off = try run(.round, step: 0.1, gravity: true)
        let on = try run(.round, step: 0.1, gravity: true, easeOut: true)
        #expect(off.recovered >= 1 && on.recovered >= 1)
        #expect(off.moveMaxAfterLeave >= 60, "off \(off.moveMaxAfterLeave) mm after, \(off.leaveMove) mm at the recovery")
        #expect(on.moveMaxAfterLeave < 30, "on \(on.moveMaxAfterLeave) mm after, \(on.leaveMove) mm at the recovery")
        #expect(on.maxDropped == 0 && on.areaEnd > 0.9, "area \(on.areaEnd)")
    }

    /// `recoveryRetreatEasesOutAfterPasses` (off by default): the forced retreat is bounded after the last position pass of
    /// every substep, at `maxFrameDisplacement` (40 mm) per frame, so the recovered frame itself no longer jumps either.
    /// Probe (wsweep edge, 2026-12-06), largest vertex move in the recovered frame: Round with gravity at 0.1 m per frame
    /// 290 mm off, 186 mm with `recoveryRetreatEasesOut`, 40 mm with this; Treble without gravity at 0.02: 294, 249, 40.
    @Test func recoveredFrameDoesNotJumpWithBoundAfterPasses() throws {
        let off = try run(.round, step: 0.1, gravity: true)
        let on = try run(.round, step: 0.1, gravity: true, afterPasses: true)
        #expect(off.recovered >= 1 && on.recovered >= 1)
        #expect(off.leaveVertexMove >= 100, "off \(off.leaveVertexMove) mm")
        #expect(on.leaveVertexMove <= 41, "on \(on.leaveVertexMove) mm (centroid \(on.leaveMove) mm)")
        #expect(on.leaveMove < 30, "centroid \(on.leaveMove) mm at the recovery")
        #expect(on.moveMaxAfterLeave < 30, "\(on.moveMaxAfterLeave) mm after the recovery")
        #expect(on.maxDropped == 0 && on.areaEnd > 0.9, "area \(on.areaEnd)")
        let treble = try run(.treble, step: 0.02, afterPasses: true)
        #expect(treble.recovered >= 1 && treble.maxDropped == 0)
        #expect(treble.leaveVertexMove <= 41, "Treble \(treble.leaveVertexMove) mm")
        #expect(treble.areaEnd > 0.9, "Treble area \(treble.areaEnd)")
    }
}
