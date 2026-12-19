import Testing
import Foundation
@testable import BalloonCore

/// A large window closing a balloon against the screen edge, on the App's World (`ProductionWorld`), R15
/// 「退避恢复不把球突然弹开」 (thread V, 2026-12-06; `PhysicsWorld.closingWallPinch`).
///
/// The wsweep "edge" case of scripts/dev/sidepress-probe: a 1.2 m window moves 0.1 m per frame toward the right display
/// edge over a balloon near it and lands flush. Without the option nothing retreats the balloon while the window crushes
/// it against the edge (Round: area 0.994, 0.906, 0.617, 0.294 over four frames); it retreats only when the flush window
/// covers it, re-inflates in the other layer against the display wall and slides out at 116-134 mm per frame. With the
/// option the corridor between the closing window and the wall retreats it before the crush.
@Suite(.serialized) final class ClosingWallPinchTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    private let dt = 1.0 / 60.0

    private enum WindowPath {
        case slowToEdge
        case closesInOneSample
        case partialWindowClosesInOneSample
        case stopsWithRoom
    }

    private struct Response {
        var areaMinNormal = 9.0, areaAtFirstMove = 0.0, retreatFrame = -1
        var moveAtFirstSample = 0.0, moveMaxAfter = 0.0
        var returnFrame = -1, layerChanges = 0, refusedFrames = 0
    }

    private static func area(_ pts: [Vector2], _ sizes: [Int]) -> Double {
        var k = 0, a = 0.0
        for n in sizes {
            for i in 0..<n { let p = pts[k + i], q = pts[k + (i + 1) % n]; a += p.x * q.y - q.x * p.y }
            k += n
        }
        return 0.5 * a
    }

    /// A 1.2 m window starts 2 cm to the left of the balloon.
    /// Feed the path through the same interpolator and recovery as the App.
    private func run(_ shape: BalloonShape, mode: Int? = nil, path windowPath: WindowPath = .slowToEdge) throws -> Response {
        let saved = PhysicsWorld.closingWallPinch
        if let mode { PhysicsWorld.closingWallPinch = mode }
        defer { PhysicsWorld.closingWallPinch = saved }
        var s = PhysicsSettings()
        let restsOnFloor = windowPath == .closesInOneSample
        if !restsOnFloor { s.gravity = 0 }
        let p = try ProductionWorld(s, seed: 1, display: Self.display)
        var t = 0.0
        func obstacles(_ ws: [WindowObstacle]) -> ObstacleSnapshot {
            ObstacleSnapshot(timestamp: t, displays: [Self.display], windows: ws)
        }
        t += dt
        var f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]),
                                      commands: [p.birth(shape, at: Vector2(x: 2.05, y: restsOnFloor ? 0.45 : 0.8))],
                                      substepsPerFrame: p.substeps)
        var guardCount = 0
        while f.metadata.balloons.isEmpty && guardCount < 30 {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
            guardCount += 1
        }
        let id = try #require(f.metadata.balloons.first?.id)
        for _ in 0..<(restsOnFloor ? 150 : 20) {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
        }
        let i0 = try #require(f.metadata.balloons.firstIndex { $0.id == id })
        let settled = f.physicalBoundary(i0)
        let minX = settled.map(\.x).min()!, minY = settled.map(\.y).min()!, maxY = settled.map(\.y).max()!
        let area0 = Self.area(settled, f.metadata.balloons[i0].loopSizes)
        let ww = 1.2
        let height = windowPath == .partialWindowClosesInOneSample
            ? 0.05 + 0.6 * (maxY - minY)
            : 0.1 + maxY - minY
        func rect(_ x: Double) -> BoardRect { BoardRect(x: x, y: minY - 0.05, width: ww, height: height) }
        var xs = [minX - 0.02 - ww]
        let edgeX = Self.display.frame.maxX - ww
        switch windowPath {
        case .slowToEdge:
            while xs.last! < edgeX - 1e-9 { xs.append(min(xs.last! + 0.1, edgeX)) }
        case .closesInOneSample, .partialWindowClosesInOneSample:
            xs.append(min(xs[0] + 0.4, edgeX))
        case .stopsWithRoom:
            let width = settled.map(\.x).max()! - minX
            xs.append(edgeX - 0.8 * width)
        }
        let stillFrames = 10
        let holdFrames = 60
        var path = Array(repeating: xs[0], count: stillFrames) + xs.dropFirst()
            + Array(repeating: xs.last!, count: holdFrames)
        let withdrawalFrame = path.count
        if windowPath == .closesInOneSample || windowPath == .partialWindowClosesInOneSample {
            path += Array(repeating: xs[0], count: holdFrames)
        }
        var interp = WindowFrameInterpolator()
        var out = Response()
        var last: Vector2?
        var lastLayer = BalloonLayer.normal
        for (k, x) in path.enumerated() {
            t += dt
            let previous = k > 0 ? rect(path[k - 1]) : nil
            let raw = WindowObstacle(id: 20, frame: rect(x), previousFrame: previous,
                                     velocity: previous.map { (rect(x).center - $0.center) * (1 / dt) } ?? .zero,
                                     layer: .normal, cornerRadius: 10 / 455.4)
            let obs = interp.step(raw: obstacles([raw]), dt: dt)
            do {
                f = try p.world.stepOwned(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
            } catch {
                out.refusedFrames += 1
                let r = p.world.recoverRefusedFrame(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
                if let fr = r.frame { f = fr }
            }
            let bi = try #require(f.metadata.balloons.firstIndex { $0.id == id })
            let b = f.metadata.balloons[bi]
            let c = Vector2(x: Double(b.areaCentroid.x), y: Double(b.areaCentroid.y))
            let areaRatio = Self.area(f.physicalBoundary(bi), b.loopSizes) / area0
            if k == stillFrames, let last {
                out.areaAtFirstMove = areaRatio
                out.moveAtFirstSample = (c - last).length * 1000
            }
            if b.layer != lastLayer {
                out.layerChanges += 1
                if b.layer == .normal, out.returnFrame < 0 { out.returnFrame = k - withdrawalFrame }
            }
            if out.retreatFrame < 0 {
                if b.layer == .normal {
                    out.areaMinNormal = min(out.areaMinNormal, areaRatio)
                } else {
                    out.retreatFrame = k
                }
            }
            if out.retreatFrame >= 0, out.retreatFrame < k, let l = last {
                out.moveMaxAfter = max(out.moveMaxAfter, (c - l).length * 1000)
            }
            last = c
            lastLayer = b.layer
        }
        return out
    }

    /// The option (the gap one closing step ahead) retreats the Round before the crush; it leaves the corridor intact
    /// and drifts out slowly (measured: retreat at area 0.993, then at most 28 mm per frame).
    @Test func closingWindowRetreatsBeforeTheCrush() throws {
        let r = try run(.round, mode: 2)
        #expect(r.retreatFrame >= 0)
        #expect(r.areaMinNormal > 0.95, "area \(r.areaMinNormal)")
        #expect(r.moveMaxAfter < 40, "move \(r.moveMaxAfter) mm")
    }

    /// Option off: the measured contrast (crushed on the normal layer, then pushed out of the corner fast).
    @Test func closingWindowCrushesWithoutTheOption() throws {
        let r = try run(.round, mode: 0)
        #expect(r.retreatFrame >= 0)
        #expect(r.areaMinNormal < 0.5, "area \(r.areaMinNormal)")
        #expect(r.moveMaxAfter >= 80, "move \(r.moveMaxAfter) mm")
    }

    @Test(arguments: [WindowPath.closesInOneSample, .partialWindowClosesInOneSample])
    private func oneSampleClosureRetreatsAndReturnsAfterTheWindowWithdraws(_ path: WindowPath) throws {
        let shape: BalloonShape = path == .closesInOneSample ? .rabbitCookie : .round
        let r = try run(shape, path: path)
        #expect(r.retreatFrame == 10, "retreat frame \(r.retreatFrame)")
        #expect(r.areaAtFirstMove > 0.95, "area \(r.areaAtFirstMove)")
        #expect(r.moveAtFirstSample < 40, "first movement \(r.moveAtFirstSample) mm")
        #expect(r.refusedFrames == 0)
        #expect(r.layerChanges == 2)
        #expect((0..<20).contains(r.returnFrame), "return frame after withdrawal \(r.returnFrame)")
    }

    @Test func firstContactWithRoomDoesNotRetreatOnLookaheadAlone() throws {
        let r = try run(.round, path: .stopsWithRoom)
        #expect(r.retreatFrame < 0 || r.retreatFrame > 10, "retreat frame \(r.retreatFrame)")
    }
}
