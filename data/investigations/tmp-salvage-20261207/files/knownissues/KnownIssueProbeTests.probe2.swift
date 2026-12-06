import Testing
import Foundation
@testable import BalloonCore

// TEMPORARY probe 2 (thread Q, not for commit): diagnostics for the remaining known issues.
private let pb13 = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
private let pb24 = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))

@Suite(.serialized) final class KnownIssueProbeTests {
    func log(_ s: String) { print("[probe2] " + s) }
    func fmt(_ x: Double) -> String { String(format: "%.5g", x) }
    func radius(_ b: SoftBalloon, _ dir: Vector2) -> Double { b.positions.map { ($0 - b.centroid).dot(dir) }.max()! }
    func nearest(_ b: SoftBalloon, _ point: Vector2) -> Int {
        b.positions.indices.min { b.positions[$0].distance(to: point) < b.positions[$1].distance(to: point) }!
    }

    // A. press attenuation factors, reference and production, 5 N and 20 N
    @Test func probePressFactors() throws {
        for production in [false, true] {
            for newtons in [5.0, 20.0] {
                do {
                    var s = PhysicsSettings(); s.skinLeakEnabled = false; s.nozzleLeakEnabled = false; s.gravity = 0
                    s.surfaceGestureStyle = .normalPress; s.surfaceForceNewtons = newtons
                    let world: PhysicsWorld
                    let cmdStep: ([WorldCommand]) throws -> Void
                    let id: BalloonID
                    let obs = ObstacleSnapshot(timestamp: 0, displays: [pb24], windows: [])
                    if production {
                        let p = try ProductionWorld(s, seed: 3, display: pb24)
                        world = p.world
                        id = try p.spawn(.round, at: Vector2(x: 1.2, y: 0.8))
                        cmdStep = { try p.step($0) }
                    } else {
                        world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
                        let snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
                        id = snap.balloons.last!.id
                        cmdStep = { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: $0) }
                    }
                    let stepF: () throws -> Void = { try cmdStep([]) }
                    try world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
                    world.setVelocity(of: id, .zero)
                    for _ in 0..<120 { try stepF() }
                    let dir = Vector2(x: 1, y: 0)
                    let b0 = world.body(of: id)!
                    let point = b0.centroid + dir * (radius(b0, dir) - 0.005)
                    let v = nearest(b0, point)
                    let r0 = b0.positions[v].distance(to: b0.centroid)
                    try cmdStep([.grabBegin(id: id, worldPoint: point), .surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)])
                    for _ in 0..<239 { try stepF() }
                    let b = world.body(of: id)!
                    let gas = world.gasNetwork(of: id)!
                    log("press \(production ? "production" : "reference") \(newtons) N: depth \(fmt((r0 - b.positions[v].distance(to: b.centroid)) * 1000)) mm fill \(fmt(gas.committedHandFillFraction)) fullFill \(PhysicsWorld.surfaceForceFullFill) brake \(fmt(b.deformationBrake(limit: max(s.surfaceForceMaxDepthFraction, 0.05)))) widthRatio \(fmt(b.widthRatio(along: dir))) penFade \(fmt(b.selfPenetrationFade)) vertices \(b.vertexCount)")
                } catch { log("press error \(production) \(newtons): \(error)") }
            }
        }
    }

    // B. reinflate: sleep state and position-derived deformation
    @Test func probeReinflateSleep() throws {
        for shape in [BalloonShape.treble, .notes] {
            do {
                var settings = PhysicsSettings(); settings.gravity = 0; settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
                let p = try ProductionWorld(settings, seed: 7, display: pb13)
                let target = Vector2(x: 1.15, y: 0.75)
                let id = try p.spawn(shape, at: target)
                try p.world.translate(id: id, by: target - p.body(id).centroid)
                p.world.setVelocity(of: id, .zero)
                for frame in 1...240 { try p.step(frame == 1 ? [.tieNozzle(id: id)] : []) }
                for frame in 1...480 { try p.step(frame == 1 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : []) }
                for _ in 1...300 { try p.step() }
                for frame in 1...480 { try p.step(frame == 1 ? [.inflate(id: id, mode: .toStandard, cursor: nil)] : []) }
                var prev = try p.body(id).positions
                var rows: [String] = []
                for f in 1...600 {
                    try p.step()
                    let b = try p.body(id)
                    let pos = b.positions
                    let maxMove = zip(pos, prev).map { $0.distance(to: $1) }.max() ?? 0
                    // position-derived velocities, rigid part removed
                    let vel = zip(pos, prev).map { ($0 - $1) * 60.0 }
                    var c = Vector2.zero, m = 0.0, vc = Vector2.zero
                    for i in pos.indices { c += pos[i] * b.masses[i]; vc += vel[i] * b.masses[i]; m += b.masses[i] }
                    c *= 1 / m; vc *= 1 / m
                    var L = 0.0, I = 0.0
                    for i in pos.indices { let r = pos[i] - c; let rv = vel[i] - vc; L += b.masses[i] * (r.x * rv.y - r.y * rv.x); I += b.masses[i] * r.lengthSquared }
                    let w = I > 0 ? L / I : 0
                    var sum = 0.0
                    for i in pos.indices { let r = pos[i] - c; let res = vel[i] - (vc + Vector2(x: -w * r.y, y: w * r.x)); sum += b.masses[i] * res.lengthSquared }
                    let posRMS = (sum / m).squareRoot()
                    let asleep = p.world.sleepingBalloonIDs.contains(id)
                    if f <= 5 || f == 10 || f == 20 || f == 30 || f == 60 || f == 120 || f == 300 || f == 600 {
                        rows.append("\(f):sleep=\(asleep) move=\(fmt(maxMove * 1000))mm posRMS=\(fmt(posRMS * 1000))mm/s velMax=\(fmt(b.velocities.map { $0.length }.max() ?? 0))")
                    }
                    prev = pos
                }
                log("reinflate \(shape.rawValue): \(rows.joined(separator: " | "))")
            } catch { log("reinflate \(shape.rawValue) error \(error)") }
        }
    }

    // C. nozzle against the wall: full series from the translate
    @Test func probeNozzleWallFull() throws {
        do {
            var s = PhysicsSettings(); s.maxBalloonCount = 4; s.skinLeakEnabled = false; s.nozzleLeakEnabled = false
            s.retreatBehindEnabled = false; s.retreatFrontEnabled = false; s.maxSqueezeSlider = 100; s.maxAreaDeficitSlider = 100; s.maxBalloonSqueezeSlider = 100
            let p = try ProductionWorld(s, seed: 20260918, display: pb13)
            let asset = try #require(p.asset(.round))
            let id = try p.spawn(.round, at: pb13.frame.center)
            for _ in 0..<240 { try p.step() }
            let body = try p.body(id)
            var c = Vector2.zero
            for q in body.positions { c += q }
            c *= 1.0 / Double(body.vertexCount)
            let cs = Foundation.cos(-Double.pi / 2), sn = Foundation.sin(-Double.pi / 2)
            try body.beginExplicitRebuild(reason: "nozzle_wall_orientation_setup")
            body.setPositions(body.positions.map { q in let d = q - c; return Vector2(x: c.x + cs * d.x - sn * d.y, y: c.y + sn * d.x + cs * d.y) }, resetVelocity: true)
            try body.sealColdProvenance(reason: "nozzle_wall_orientation_setup")
            for _ in 0..<60 { try p.step() }
            let box = try p.body(id).boundingBox
            let f = pb13.frame
            try p.world.translate(id: id, by: Vector2(x: f.minX + 0.002 - box.minX, y: f.minY + 0.002 - box.minY))
            p.world.setVelocity(of: id, .zero)
            let lA = asset.nozzle.lips[0], lB = asset.nozzle.lips[1]
            var tips: [Vector2] = [], sleeps: [Bool] = [], cents: [Vector2] = []
            for _ in 0..<1500 {
                try p.step()
                let b = try p.body(id)
                var cc = Vector2.zero
                for q in b.positions { cc += q }
                cc *= 1.0 / Double(b.vertexCount)
                tips.append((b.positions[lA] + b.positions[lB]) * 0.5 - cc)
                cents.append(cc)
                sleeps.append(p.world.sleepingBalloonIDs.contains(id))
            }
            let final = tips.last!
            let firstSleep = sleeps.firstIndex(of: true) ?? -1
            var row: [String] = []
            for k in stride(from: 0, to: 1500, by: 30) { row.append("\(k):\(fmt((tips[k] - final).length * 1000))\(sleeps[k] ? "z" : "")") }
            log("nozzle wall: first sleep frame \(firstSleep); tip deviation from final (mm, z=asleep) every 30 frames: \(row.joined(separator: " "))")
            var crow: [String] = []
            for k in stride(from: 0, to: 600, by: 30) { crow.append("\(k):\(fmt(cents[k].x * 1000)),\(fmt(cents[k].y * 1000))") }
            log("nozzle wall centroid mm: \(crow.joined(separator: " "))")
            // windows used by the test: frames 300..<900 after the translate
            func dev(_ xs: ArraySlice<Vector2>) -> Double { var m = Vector2.zero; for s in xs { m += s }; m *= 1.0 / Double(xs.count); return xs.map { ($0 - m).length }.max() ?? 0 }
            log("nozzle wall maxdev 300-900 \(fmt(dev(tips[300..<900]) * 1000)) mm, 600-1200 \(fmt(dev(tips[600..<1200]) * 1000)) mm, 900-1500 \(fmt(dev(tips[900..<1500]) * 1000)) mm")
        } catch { log("nozzle wall error \(error)") }
    }

    // D. window crossing geometry, reference and production
    @Test func probeCrossingGeometry() throws {
        let crossing = WindowObstacle(id: 20, frame: BoardRect(x: 1.5, y: 0.6, width: 0.06, height: 0.4),
                                      previousFrame: BoardRect(x: 0.6, y: 0.6, width: 0.06, height: 0.4), velocity: Vector2(x: 54, y: 0))
        func report(_ label: String, _ b: SoftBalloon) {
            let pos = b.positions
            let behind = pos.filter { $0.x < 1.5 && $0.y > 0.6 && $0.y < 1.0 }.count
            let inside = pos.filter { $0.x >= 1.5 && $0.x <= 1.56 && $0.y > 0.6 && $0.y < 1.0 }.count
            let left = pos.indices.min { pos[$0].x < pos[$1].x }!
            // edges crossing the window's leading or trailing face within its y-span
            var crossings = 0
            for i in pos.indices {
                let a = pos[i], c = pos[(i + 1) % pos.count]
                for xf in [1.5, 1.56] where (a.x - xf) * (c.x - xf) < 0 {
                    let t = (xf - a.x) / (c.x - a.x); let y = a.y + (c.y - a.y) * t
                    if y > 0.6 && y < 1.0 { crossings += 1 }
                }
            }
            let ys = pos.map { $0.y }
            log("crossing \(label): centroid \(fmt(b.centroid.x)),\(fmt(b.centroid.y)) vx \(fmt(b.centerVelocity.x)) leftmost (\(fmt(pos[left].x)), \(fmt(pos[left].y))) behindInSpan \(behind) insideWindow \(inside) faceCrossings \(crossings) yRange \(fmt(ys.min()!))..\(fmt(ys.max()!)) n \(pos.count)")
        }
        do {
            var s = PhysicsSettings(); s.maxBalloonCount = 200; s.gravity = 0
            let p = try ProductionWorld(s, seed: 1, display: pb24)
            let c = Vector2(x: 1.2, y: 0.8)
            let id = try p.spawn(.round, at: c)
            try p.world.translate(id: id, by: c - p.body(id).centroid)
            p.world.setVelocity(of: id, .zero)
            report("production before", try p.body(id))
            try p.step([], p.obstacles([crossing]))
            report("production after", try p.body(id))
            try p.step([], p.obstacles([crossing]))
            report("production +1", try p.body(id))
        } catch { log("crossing production error \(error)") }
        do {
            var s = PhysicsSettings(); s.gravity = 0
            let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 1))
            let obs = ObstacleSnapshot(timestamp: 0, displays: [pb24], windows: [])
            let snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
            let id = snap.balloons.last!.id
            try world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
            world.setVelocity(of: id, .zero)
            _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: ObstacleSnapshot(timestamp: 0, displays: [pb24], windows: [crossing]), commands: [])
            report("reference after", world.body(of: id)!)
        } catch { log("crossing reference error \(error)") }
    }

    // E. rope midpoint drag on the App's World (R16)
    @Test func probeRopeMidpoint() throws {
        for slack in [0.0, 0.15] {
            do {
                var s = PhysicsSettings(); s.gravity = 0; s.rubberBandSlack = slack
                let p = try ProductionWorld(s, seed: 7, display: pb24)
                let a = try p.spawn(.round, at: Vector2(x: 0.9, y: 0.8))
                let b = try p.spawn(.round, at: Vector2(x: 1.6, y: 0.8))
                for _ in 0..<30 { try p.step() }
                var snap = try p.step([.connect(idA: a, idB: b)])
                for _ in 0..<60 { snap = try p.step() }
                let conn = try #require(snap.connections.first)
                let cid = try #require(conn.id)
                let ca0 = try p.body(a).centroid, cb0 = try p.body(b).centroid
                let mid0 = p.world.ropeMidpointPositions(connectionID: cid)!
                let m0 = mid0[mid0.count / 2]
                let lease = try #require(p.world.beginRopeMidpointDrag(connectionID: cid, materialS: 0.5, pointer: m0))
                var seq: UInt64 = 0
                var aRow: [String] = []
                for k in 1...60 {
                    seq += 1
                    let pointer = m0 + Vector2(x: 0, y: 0.25 * Swift.min(Double(k) / 30.0, 1.0))
                    _ = p.world.moveRopeMidpointDrag(lease, pointer: pointer, sequence: seq)
                    try p.step()
                    if k % 15 == 0 {
                        let da = try p.body(a).centroid - ca0, db = try p.body(b).centroid - cb0
                        aRow.append("\(k): A \(fmt(da.y * 1000)),\(fmt(da.x * 1000)) B \(fmt(db.y * 1000)),\(fmt(db.x * 1000))")
                    }
                }
                func chordOffset() throws -> Double {
                    let pts = p.world.ropeMidpointPositions(connectionID: cid)!
                    let e0 = pts.first!, e1 = pts.last!, m = pts[pts.count / 2]
                    let d = (e1 - e0).normalized(or: Vector2(x: 1, y: 0))
                    let r = m - e0
                    return abs(r.x * d.y - r.y * d.x)
                }
                let held = try chordOffset()
                _ = p.world.endRopeMidpointDrag(lease)
                var rel: [String] = []
                for k in 1...120 { try p.step(); if k % 20 == 0 { let o = try chordOffset(); rel.append("\(k):\(fmt(o * 1000))") } }
                log("rope slack \(slack): moves (mm, y,x) \(aRow.joined(separator: " | ")); held chord offset \(fmt(held * 1000)) mm; after release \(rel.joined(separator: " ")); rest \(conn.points.count) pts")
            } catch { log("rope slack \(slack) error \(error)") }
        }
    }

    // F. membrane tier birth count
    @Test func probeTierBirths() throws {
        do {
            var s = PhysicsSettings(); s.maxBalloonCount = 200; s.skinLeakEnabled = false; s.nozzleLeakEnabled = false
            var windows: [WindowObstacle] = []
            for k in 0..<6 {
                let c = k % 3, r = k / 3
                windows.append(WindowObstacle(id: 200 + k, frame: BoardRect(x: 0.15 + Double(c) * 2.317 / 3, y: 0.15 + Double(r) * 1.506 / 2, width: 0.54, height: 0.52), previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.0012))
            }
            let p = try ProductionWorld(s, seed: 20260914, display: pb13, windows: windows)
            let obs = p.obstacles(windows)
            let shapes: [BalloonShape] = [.round, .heart, .bunny, .donut, .treble, .notes, .rabbitCookie]
            var births: [WorldCommand] = []
            for k in 0..<40 { births += p.appBirths(shapes[k % shapes.count], count: 1, obstacles: obs) }
            var layers: [String: Int] = [:]
            for c in births { if case let .positionedBirth(_, _, _, placement) = c { layers["\(placement.layer)", default: 0] += 1 } }
            var snap = try p.step(births, obs)
            var counts: [Int] = []
            for k in 0..<180 { snap = try p.step([], obs); if k % 30 == 0 { counts.append(snap.balloons.count) } }
            log("tier births: \(births.count) commands, layers \(layers), counts \(counts), progress \(String(describing: snap.ordinaryBirthProgress))")
        } catch { log("tier births error \(error)") }
    }
}
