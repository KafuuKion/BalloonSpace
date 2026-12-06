import Testing
import Foundation
@testable import BalloonCore

/// waterfix diagnostics, NOT for commit: BSOL outline dumps (scripts/dev/visible-spike format, physical
/// boundary) of the gate route (WaterPuffReproTests.waterPuffsSettleGrabAndEmptyWithoutRefusal) with water and
/// with air puffs, plus the frames whose wet evaluations resolved local folds. Runs only with WATERFIX_OUTLINES=<dir>.
@Suite(.serialized) final class WaterfixDiagnosticTests {
    static let outDir = ProcessInfo.processInfo.environment["WATERFIX_OUTLINES"]

    /// Same-process cost of the fold path against the strict path (200-vertex circle, one twist).
    @Test func benchmarkFoldPath() throws {
        guard Self.outDir != nil else { return }
        let n = 200
        let plain = HydrostaticsTests.foldCircle(n: n)
        let twisted = HydrostaticsTests.twisted(plain, at: 98)
        let twice = HydrostaticsTests.twisted(twisted, at: 104)
        let h = HydrostaticsTests()
        let sealed = try FixedDepthCavity.knotSealedOuter(outer: Array(0..<n), knots: [n - 2, 1], lips: [n - 1, 0],
                                                          nozzleVertices: Set([n - 3, n - 2, n - 1, 0, 1, 2]))
        func time(_ label: String, _ reps: Int, _ body: () throws -> Void) rethrows {
            let t0 = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<reps { try body() }
            print("[bench] \(label): \(Double(DispatchTime.now().uptimeNanoseconds - t0) / Double(reps) / 1000) us")
        }
        for _ in 0..<2 {
            try time("wet evaluation, simple outline", 300) { _ = try h.sealedFoldEvaluation(plain, crossings: .withinLoop) }
            try time("wet evaluation, one local fold", 300) { _ = try h.sealedFoldEvaluation(twisted, crossings: .withinLoop) }
            try time("wet evaluation, two local folds", 300) { _ = try h.sealedFoldEvaluation(twice, crossings: .withinLoop) }
            try time("resolver alone, one fold", 300) {
                _ = try FixedDepthCavity.resolvingLoopFolds(positions: twisted, loops: [sealed], rings: [Array(0..<n)], resolution: .withinLoop)
            }
            try time("strict cavity init, simple outline", 300) {
                _ = try FixedDepthCavity(positions: plain, outer: sealed, depth: .fixed(1))
            }
        }
    }

    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"], [true, false])
    func dumpGateRoute(family: String, water: Bool) throws {
        guard let dir = Self.outDir else { return }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let name = "\(family)-\(water ? "water" : "air")"
        let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).bsol")
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        var d = Data()
        func i32(_ v: Int) { var x = Int32(v).littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f64(_ v: Double) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f32(_ v: Float) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        let nozzle = p.asset(BalloonShape(rawValue: family)!)?.nozzle.vertices ?? []
        d.append(contentsOf: Array("BSOL1\0\0\0".utf8)); i32(1); i32(nozzle.count); nozzle.forEach(i32)
        h.write(d)
        var frames = 0, foldFrames: [Int] = []
        var foldTime = 0.0, plainTime = 0.0, plainFrames = 0
        func step(_ commands: [WorldCommand] = [], _ phase: String) throws {
            let before = LoopFoldStatistics.snapshot.evaluations
            let t0 = DispatchTime.now().uptimeNanoseconds
            let snap = try p.step(commands)
            let dt = Double(DispatchTime.now().uptimeNanoseconds - t0) * 1e-6
            frames += 1
            if LoopFoldStatistics.snapshot.evaluations > before { foldFrames.append(frames); foldTime += dt }
            else if phase == "settle" || phase == "puff" { plainTime += dt; plainFrames += 1 }
            guard let b = snap.balloons.first(where: { $0.id == id }) else { return }
            d = Data()
            d.append(contentsOf: Array("FRM1".utf8)); i32(frames); f64(Double(frames) / 60)
            let ph = Array(phase.utf8); i32(ph.count); d.append(contentsOf: ph); f32(Float(b.fillRatio))
            i32(0)
            i32(b.contactNormals.count); for c in b.contactNormals { i32(c.vertex); i32(c.windowID ?? -1) }
            i32(b.loopSizes.count); b.loopSizes.forEach(i32); for v in b.vertices { f32(v.x); f32(v.y) }
            i32(0)
            h.write(d)
        }
        let species: GasSpecies = water ? .liquidWater : .air
        for k in 0..<3 {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            try step([.setNextGas(species: species), .inflate(id: id, mode: .once, cursor: nil)], "puff")
            for _ in 0..<59 { try step([], "puff") }
            _ = k
        }
        for _ in 0..<300 { try step([], "settle") }
        var cursor = try p.body(id).centroid
        try step([.grabBegin(id: id, worldPoint: cursor)], "grab")
        for _ in 0..<29 { try step([], "grab") }
        for _ in 0..<60 { cursor += Vector2(x: 0.3 / 60, y: 0); try step([.grabMove(worldPoint: cursor)], "grab") }
        try step([.grabEnd], "grab")
        try step([.inflate(id: id, mode: .toEmpty, cursor: nil)], "deflate")
        for _ in 0..<239 { try step([], "deflate") }
        try (foldFrames.map(String.init).joined(separator: "\n") + "\n").write(
            to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).folds.txt"), atomically: true, encoding: .utf8)
        print("[waterfix-diag] \(name): \(frames) frames, folds resolved in \(foldFrames.count); mean step ms: fold frames \(foldFrames.isEmpty ? 0 : foldTime / Double(foldFrames.count)), other puff/settle frames \(plainFrames == 0 ? 0 : plainTime / Double(plainFrames))")
    }
    /// The window press route (WaterPuffReproTests.windowPressesAWaterBalloonWithoutRefusal): BSOL frames, fold frames,
    /// frames whose frame-end outline crosses itself remotely (ring > 12), and refused frames (App recovery).
    @Test(arguments: ["notes", "rabbit-cookie"], [true, false])
    func dumpPressRoute(family: String, water: Bool) throws {
        guard let dir = Self.outDir else { return }
        var zeroFrames = 0
        let k8 = ProcessInfo.processInfo.environment
        // The filter run is dedicated to this diagnostic: values stay set for the process.
        if let s = k8["WATERFIX_AREASMOOTH"], let n = Int(s) { SoftBalloon.gasAreaSmoothHalfWidth = n }
        if k8["WATERFIX_ASARC"] == "1" { SoftBalloon.gasAreaSmoothByArcLength = true }
        if k8["WATERFIX_FOLDCLIP"] == "1" { SoftBalloon.gasAreaFoldClip = true }
        if let s = k8["WATERFIX_FOLDKEEP"], let x = Double(s) { SoftBalloon.gasAreaFoldClipKeep = x }
        if let s = k8["WATERFIX_FOLDRING"], let n = Int(s) { SoftBalloon.gasAreaFoldClipRing = n }
        if k8["WATERFIX_MOUTHRIGID"] == "1" { SoftBalloon.gasAreaMouthRigid = true }
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let name = "\(family)-\(water ? "water" : "air")"
        let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).bsol")
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        var d = Data()
        func i32(_ v: Int) { var x = Int32(v).littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f64(_ v: Double) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func f32(_ v: Float) { var x = v.bitPattern.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        let nozzle = p.asset(BalloonShape(rawValue: family)!)?.nozzle.vertices ?? []
        d.append(contentsOf: Array("BSOL1\0\0\0".utf8)); i32(1); i32(nozzle.count); nozzle.forEach(i32)
        h.write(d)
        var frames = 0, foldFrames: [Int] = [], remoteFrames: [String] = [], refused: [String] = []
        var pending: [WorldCommand] = []
        func write(_ snap: WorldSnapshot, _ phase: String) {
            guard let b = snap.balloons.first(where: { $0.id == id }) else { return }
            d = Data()
            d.append(contentsOf: Array("FRM1".utf8)); i32(frames); f64(Double(frames) / 60)
            let ph = Array(phase.utf8); i32(ph.count); d.append(contentsOf: ph); f32(Float(b.fillRatio))
            i32(0)
            i32(b.contactNormals.count); for c in b.contactNormals { i32(c.vertex); i32(c.windowID ?? -1) }
            i32(b.loopSizes.count); b.loopSizes.forEach(i32); for v in b.vertices { f32(v.x); f32(v.y) }
            i32(0)
            h.write(d)
        }
        func step(_ commands: [WorldCommand] = [], _ obstacles: ObstacleSnapshot? = nil, _ phase: String) {
            let all = pending + commands; pending = []
            let before = LoopFoldStatistics.snapshot.evaluations
            frames += 1
            do { write(try p.step(all, obstacles), phase) }
            catch {
                refused.append("\(frames) \(phase): \(error)")
                let r = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: obstacles ?? p.obstacles(), commands: all,
                                                    substepsPerFrame: p.substeps)
                if let snap = r.frame { write(snap.metadata, phase) } else if r.event.rolledBack { pending = all.filter(\.survivesDroppedFrame) }
            }
            if LoopFoldStatistics.snapshot.evaluations > before { foldFrames.append(frames) }
            if let b = p.world.body(of: id), b.velocities.allSatisfy({ $0.x == 0 && $0.y == 0 }) { zeroFrames += 1 }
            if let b = p.world.body(of: id) {
                let remote = WaterPuffReproTests.outlineCrossings(b).filter { Int($0.split(separator: " ").last!)! > SoftBalloon.numericalSelfContactLocalRing }
                if !remote.isEmpty { remoteFrames.append("\(frames) \(phase) \(remote.count) \(remote.prefix(2))") }
            }
        }
        let species: GasSpecies = water ? .liquidWater : .air
        for k in 0..<3 {
            if water { try p.world.validateSharedWaterInput(balloonID: id) }
            step([.setNextGas(species: species), .inflate(id: id, mode: .once, cursor: nil)], nil, "puff")
            for _ in 0..<59 { step([], nil, "puff") }
            _ = k
        }
        for _ in 0..<120 { step([], nil, "settle") }
        func outerArea() throws -> Double {
            let b = try p.body(id), l = b.loopRanges[0]
            return abs(PolygonMath.signedArea(of: b.positions, indices: Array(l.start..<(l.start + l.count))))
        }
        let f = p.display.frame
        let area0 = try outerArea()
        var edge = try p.body(id).boundingBox.maxY + 0.02
        var previous: BoardRect? = nil
        let maxStep = (200.0 / 642.86) / 60.0
        var smallest = 1.0
        for k in 0..<420 {
            let rect = BoardRect(x: f.minX, y: edge, width: f.width, height: max(f.maxY - edge, 0.001))
            let v = previous.map { Vector2(x: 0, y: (rect.minY - $0.minY) * 60) } ?? .zero
            let window = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v, layer: .normal,
                                        cornerRadius: 0.0012)
            previous = rect
            step([], p.obstacles([window], timestamp: Double(k) / 60), k < 300 ? "press" : "lift")
            let ratio = try outerArea() / area0
            smallest = min(smallest, ratio)
            if k < 300 { edge -= max(-maxStep, min(maxStep, 0.05 * (ratio - 0.8))); edge = max(edge, f.minY + 0.010) }
            else { edge = min(edge + maxStep, f.maxY) }
        }
        for _ in 0..<120 { step([], nil, "after") }
        let base = URL(fileURLWithPath: dir)
        try (foldFrames.map(String.init).joined(separator: "\n") + "\n").write(to: base.appendingPathComponent("\(name).folds.txt"), atomically: true, encoding: .utf8)
        try (remoteFrames.joined(separator: "\n") + "\n").write(to: base.appendingPathComponent("\(name).remote.txt"), atomically: true, encoding: .utf8)
        try (refused.joined(separator: "\n") + "\n").write(to: base.appendingPathComponent("\(name).refused.txt"), atomically: true, encoding: .utf8)
        print("[waterfix-press] \(name): \(frames) frames, smallest ratio \(smallest), fold frames \(foldFrames.count), frame-end remote crossings \(remoteFrames.count), refused \(refused.count), all-zero-velocity frames \(zeroFrames)")
    }
}
