import Testing
import Foundation
@testable import BalloonCore

/// Returns from a retreat on the App's World (`ProductionWorld`), R15 「退避恢复不把球突然弹开」 (thread U, 2026-12-06).
///
/// The rpop mode of scripts/dev/sidepress-probe (RetreatPop.swift) maps returns to the normal layer over the seven
/// families. With the ramp-only return (`PhysicsWorld.retreatReturnExtrusion` off, the default before 2026-12-06) every
/// pop sits on the frame the 0.35 s entry ramp completes: the ramp pushes a fraction of the window cut per frame, which a
/// body that can follow the push slides out with; a body the material holds against it keeps the cut, and the ramp's
/// last frame applies all of it. The two cases here are the two ways that happened: a deep cover (a Bunny on the floor
/// under a covering window that reaches below the floor; returned with 205 vertices inside: 128.8 mm/frame² and area
/// 0.541) and two windows squeezing from both sides (Round: 23.8 mm/frame², area 0.961).
/// `retreatReturnExtrusion` (on by default since the user's 2026-12-06 decision) bounds that push by `retreatMaxSpeed`
/// and pushes each vertex to the nearest region side with display room except the side opposite the body's exit; the
/// default tests check it eases out, the option-off tests keep the old pop as the measured contrast.
@Suite(.serialized) final class RetreatReturnTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    private let dt = 1.0 / 60.0

    private struct Response { var releases = 0, jerkMax = 0.0, areaMin = 9.0 }

    private static func area(_ pts: [Vector2], _ sizes: [Int]) -> Double {
        var k = 0, a = 0.0
        for n in sizes {
            for i in 0..<n { let p = pts[k + i], q = pts[k + (i + 1) % n]; a += p.x * q.y - q.x * p.y }
            k += n
        }
        return 0.5 * a
    }

    /// One balloon settled at (1.2, 0.45) with gravity (or at 0.8 without), then the windows of `motion` per frame,
    /// fed as the App feeds them (WindowFrameInterpolator; a refused frame recovered or dropped). Per return to the normal
    /// layer: the largest centroid jerk (mm per frame²) and lowest area ratio over it and the 30 frames after it.
    private func run(_ shape: BalloonShape, gravity: Bool,
                     motion: (_ box: BoardRect) -> [[BoardRect]]) throws -> Response {
        var s = PhysicsSettings()
        if !gravity { s.gravity = 0 }
        let p = try ProductionWorld(s, seed: 1, display: Self.display)
        var t = 0.0
        func obstacles(_ ws: [WindowObstacle]) -> ObstacleSnapshot {
            ObstacleSnapshot(timestamp: t, displays: [Self.display], windows: ws)
        }
        t += dt
        var f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]),
                                      commands: [p.birth(shape, at: Vector2(x: 1.2, y: gravity ? 0.45 : 0.8))],
                                      substepsPerFrame: p.substeps)
        var guardCount = 0
        while f.metadata.balloons.isEmpty && guardCount < 30 {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
            guardCount += 1
        }
        let id = try #require(f.metadata.balloons.first?.id)
        for _ in 0..<(gravity ? 150 : 20) {
            t += dt
            f = try p.world.stepOwned(realElapsed: dt, obstacles: obstacles([]), commands: [], substepsPerFrame: p.substeps)
        }
        let i0 = try #require(f.metadata.balloons.firstIndex { $0.id == id })
        let settled = f.physicalBoundary(i0)
        let box = BoardRect(x: settled.map(\.x).min()!, y: settled.map(\.y).min()!,
                            width: settled.map(\.x).max()! - settled.map(\.x).min()!,
                            height: settled.map(\.y).max()! - settled.map(\.y).min()!)
        let area0 = Self.area(settled, f.metadata.balloons[i0].loopSizes)
        var interp = WindowFrameInterpolator()
        var centroids: [Vector2?] = [], areas: [Double] = [], layers: [BalloonLayer] = []
        let samples = motion(box)
        for (k, rects) in samples.enumerated() {
            t += dt
            let previous = k > 0 ? samples[k - 1] : nil
            let raws = rects.enumerated().map { j, r -> WindowObstacle in
                let prev = previous.flatMap { j < $0.count ? $0[j] : nil }
                return WindowObstacle(id: 20 + j, frame: r, previousFrame: prev,
                                      velocity: prev.map { (r.center - $0.center) * (1 / dt) } ?? .zero,
                                      layer: .normal, cornerRadius: 10 / 455.4)
            }
            let obs = interp.step(raw: obstacles(raws), dt: dt)
            var accepted = true
            do {
                f = try p.world.stepOwned(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
            } catch {
                let r = p.world.recoverRefusedFrame(realElapsed: dt, obstacles: obs, commands: [], substepsPerFrame: p.substeps)
                if let fr = r.frame { f = fr } else { accepted = false }
            }
            let bi = try #require(f.metadata.balloons.firstIndex { $0.id == id })
            let b = f.metadata.balloons[bi]
            centroids.append(accepted ? Vector2(x: Double(b.areaCentroid.x), y: Double(b.areaCentroid.y)) : nil)
            areas.append(Self.area(f.physicalBoundary(bi), b.loopSizes) / area0)
            layers.append(b.layer)
        }
        var out = Response()
        for k in 1..<layers.count where layers[k] == .normal && layers[k - 1] != .normal {
            out.releases += 1
            for j in k...min(layers.count - 1, k + 30) {
                out.areaMin = min(out.areaMin, areas[j])
                guard j >= 2, let a = centroids[j], let b = centroids[j - 1], let c = centroids[j - 2] else { continue }
                out.jerkMax = max(out.jerkMax, (a - b * 2 + c).length * 1000)
            }
        }
        return out
    }

    /// A window 10 cm wider and taller than the balloon (reaching 5 cm below it, under the floor) approaches at
    /// 0.4 m per frame, stops centred on it for 150 frames, then slides on at 0.02 m per frame until clear.
    private static func cover(_ box: BoardRect) -> [[BoardRect]] {
        let ww = box.width + 0.1, xc = box.center.x - ww / 2
        func r(_ x: Double) -> [BoardRect] { [BoardRect(x: x, y: box.minY - 0.05, width: ww, height: box.height + 0.1)] }
        let n = Int(((xc + ww - box.minX + 0.02) / 0.4).rounded(.up)), x0 = xc - Double(n) * 0.4
        var out = Array(repeating: r(x0), count: 10)
        out += (1...n).map { r(x0 + 0.4 * Double($0)) }
        out += Array(repeating: r(xc), count: 150)
        let xEnd = box.maxX + 0.6, m = Int(((xEnd - xc) / 0.02).rounded(.up))
        out += (1...m).map { r(xc + (xEnd - xc) * Double($0) / Double(m)) }
        return out + Array(repeating: r(xEnd), count: 60)
    }

    /// Two 0.3 m full-height windows close from both sides at 0.02 m per frame each to a gap of a quarter of the
    /// balloon's width, hold 60 frames, then jump open to a gap of half its width and stay 150 frames.
    private static func squeezeStop(_ box: BoardRect) -> [[BoardRect]] {
        func r(_ gap: Double) -> [BoardRect] {
            [BoardRect(x: box.center.x - gap / 2 - 0.3, y: box.minY - 0.05, width: 0.3, height: box.height + 0.1),
             BoardRect(x: box.center.x + gap / 2, y: box.minY - 0.05, width: 0.3, height: box.height + 0.1)]
        }
        let g0 = box.width + 0.04, g1 = 0.25 * box.width
        let n = Int(((g0 - g1) / 0.04).rounded(.up))
        var out = Array(repeating: r(g0), count: 10)
        out += (1...n).map { r(g0 + (g1 - g0) * Double($0) / Double(n)) }
        out += Array(repeating: r(g1), count: 60)
        return out + Array(repeating: r(0.5 * box.width), count: 150)
    }

    private func withExtrusion<T>(_ on: Bool, _ body: () throws -> T) rethrows -> T {
        let saved = PhysicsWorld.retreatReturnExtrusion
        PhysicsWorld.retreatReturnExtrusion = on
        defer { PhysicsWorld.retreatReturnExtrusion = saved }
        return try body()
    }

    @Test func deepCoverReturnEasesOut() throws {
        let r = try run(.bunny, gravity: true, motion: Self.cover)
        #expect(r.releases >= 1)
        #expect(r.jerkMax < 20, "jerk \(r.jerkMax) mm")
        #expect(r.areaMin > 0.95, "area \(r.areaMin)")
    }

    /// The ramp-only return (option off) still pops: the contrast that shows the default test measures the option.
    @Test func deepCoverReturnPopsWithoutExtrusion() throws {
        let r = try withExtrusion(false) { try run(.bunny, gravity: true, motion: Self.cover) }
        #expect(r.releases >= 1)
        #expect(r.jerkMax >= 20 || r.areaMin <= 0.95, "jerk \(r.jerkMax) mm, area \(r.areaMin)")
    }

    @Test func twoWindowSqueezeReturnEasesOut() throws {
        let r = try run(.round, gravity: false, motion: Self.squeezeStop)
        #expect(r.releases >= 1)
        #expect(r.jerkMax < 12, "jerk \(r.jerkMax) mm")
        #expect(r.areaMin > 0.95, "area \(r.areaMin)")
    }

    @Test func twoWindowSqueezeReturnPopsWithoutExtrusion() throws {
        let r = try withExtrusion(false) { try run(.round, gravity: false, motion: Self.squeezeStop) }
        #expect(r.releases >= 1)
        #expect(r.jerkMax >= 12, "jerk \(r.jerkMax) mm")
    }
}
