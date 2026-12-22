import Foundation
import CoreGraphics
import BalloonCore
import BalloonSolverV3

// MARK: - Phase 2 Headless SolverV3 Verification, Benchmarks & 60 fps Video Suite

private let phase2Families = ["round", "heart", "bunny", "notes", "rabbit-cookie", "donut", "treble"]

func loadV2Asset(_ name: String) throws -> BalloonMeshAssetV2 {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let url = root.appendingPathComponent("Resources/meshes-v2/\(name).balloonmesh2")
    let data = try Data(contentsOf: url)
    return try JSONDecoder().decode(BalloonMeshAssetV2.self, from: data)
}

private struct ContactDiagnostics {
    var maxWallPenMM: Double
    var interBalloonPenMM: Double
    var minInterBalloonGapMM: Double
    var selfCrossings: Int
    var firstCrossPair: String?
    var neckMaxTurnDeg: Double
    var holeAreaRatio: Double?
    var maxStretch: Double
    var minStretch: Double
    var hasNaN: Bool
}

private func toVectors(_ pts: [SIMD2<Double>]) -> [Vector2] {
    pts.map { Vector2(x: $0.x, y: $0.y) }
}

private func shiftBalloon(_ b: SolverV3Balloon, by delta: SIMD2<Double>) {
    for i in 0..<b.vertexCount { b.positions[i] += delta }
}

private func rotateBalloon(_ b: SolverV3Balloon, angle: Double) {
    var com = SIMD2<Double>.zero
    for p in b.positions { com += p }
    com /= Double(max(1, b.vertexCount))
    let c = cos(angle), s = sin(angle)
    for i in 0..<b.vertexCount {
        let d = b.positions[i] - com
        b.positions[i] = com + SIMD2(c * d.x - s * d.y, s * d.x + c * d.y)
    }
}

private func boundingBox(_ pts: [SIMD2<Double>]) -> (min: SIMD2<Double>, max: SIMD2<Double>) {
    var lo = pts[0], hi = pts[0]
    for p in pts {
        lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y)
        hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y)
    }
    return (lo, hi)
}

@inline(__always)
private func segsIntersect(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ d: SIMD2<Double>) -> Bool {
    let ab = b - a, cd = d - c, ac = c - a
    let denom = ab.x * cd.y - ab.y * cd.x
    if abs(denom) < 1e-13 { return false }
    let t = (ac.x * cd.y - ac.y * cd.x) / denom
    let u = (ac.x * ab.y - ac.y * ab.x) / denom
    return t > 1e-6 && t < (1.0 - 1e-6) && u > 1e-6 && u < (1.0 - 1e-6)
}

@inline(__always)
private func pointSegDist(_ p: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
    let ab = b - a
    let l2 = ab.x * ab.x + ab.y * ab.y
    let t = l2 > 1e-14 ? min(max(((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / l2, 0.0), 1.0) : 0.0
    let c = a + t * ab
    let d = p - c
    return sqrt(d.x * d.x + d.y * d.y)
}

private func signedLoopArea(_ pts: [SIMD2<Double>], loop: LoopInfo) -> Double {
    var a = 0.0
    for k in 0..<loop.count {
        let p = pts[loop.start + k]
        let q = pts[loop.start + (k + 1) % loop.count]
        a += p.x * q.y - q.x * p.y
    }
    return 0.5 * a
}

private func countSelfCrossings(_ pts: [SIMD2<Double>], loops: [LoopInfo]) -> (Int, String?) {
    var segs: [(a: Int, b: Int)] = []
    for lp in loops where lp.count >= 3 {
        for k in 0..<lp.count {
            segs.append((lp.start + k, lp.start + (k + 1) % lp.count))
        }
    }
    var count = 0
    var firstPair: String? = nil
    for i in 0..<segs.count {
        let sa = segs[i]
        for j in (i + 1)..<segs.count {
            let sb = segs[j]
            if sa.a == sb.a || sa.a == sb.b || sa.b == sb.a || sa.b == sb.b { continue }
            if segsIntersect(pts[sa.a], pts[sa.b], pts[sb.a], pts[sb.b]) {
                count += 1
                if firstPair == nil { firstPair = "(\(sa.a)-\(sa.b) x \(sb.a)-\(sb.b))" }
            }
        }
    }
    return (count, firstPair)
}

private func countInterPenetrationsAndGap(
    _ b1: SolverV3Balloon,
    _ b2: SolverV3Balloon
) -> (crossings: Int, minGapMM: Double, seamMid: SIMD2<Double>) {
    var crossings = 0
    let s1 = b1.loops.first ?? LoopInfo(kind: .outer, start: 0, count: b1.vertexCount)
    let s2 = b2.loops.first ?? LoopInfo(kind: .outer, start: 0, count: b2.vertexCount)
    for i in 0..<s1.count {
        let a1 = b1.positions[s1.start + i]
        let a2 = b1.positions[s1.start + (i + 1) % s1.count]
        for j in 0..<s2.count {
            let c1 = b2.positions[s2.start + j]
            let c2 = b2.positions[s2.start + (j + 1) % s2.count]
            if segsIntersect(a1, a2, c1, c2) { crossings += 1 }
        }
    }
    var minGap = Double.infinity
    var bestPt = b1.positions[0]
    for i in 0..<s1.count {
        let p = b1.positions[s1.start + i]
        for j in 0..<s2.count {
            let a = b2.positions[s2.start + j]
            let b = b2.positions[s2.start + (j + 1) % s2.count]
            let d = pointSegDist(p, a, b)
            if d < minGap {
                minGap = d
                bestPt = 0.5 * (p + 0.5 * (a + b))
            }
        }
    }
    return (crossings, minGap * 1000.0, bestPt)
}

private func inspectBalloon(_ b: SolverV3Balloon, walls: [WallObstacleV3]) -> ContactDiagnostics {
    var hasNaN = false
    var maxPen = 0.0
    for p in b.positions {
        if p.x.isNaN || p.y.isNaN || p.x.isInfinite || p.y.isInfinite { hasNaN = true }
        for w in walls {
            let d = w.evaluate(p).distance
            if d < 0 { maxPen = max(maxPen, -d * 1000.0) }
        }
    }
    var maxLam = 0.0, minLam = Double.infinity
    for lp in b.loops where lp.count >= 3 {
        for k in 0..<lp.count {
            let i = lp.start + k
            let j = lp.start + (k + 1) % lp.count
            let d = b.positions[j] - b.positions[i]
            let lam = sqrt(d.x * d.x + d.y * d.y) / b.restEdgeLengths[i]
            maxLam = max(maxLam, lam)
            minLam = min(minLam, lam)
        }
    }
    var neckTurn = 0.0
    let oc = b.loops[0].count
    for i in 4..<(oc - 4) where !b.designCornerMask[i] {
        if i < (oc / 6) || i > (oc - oc / 6) {
            let em = b.positions[i] - b.positions[b.edgePrev[i]]
            let ep = b.positions[b.edgeNext[i]] - b.positions[i]
            let deg = abs(atan2(em.x * ep.y - em.y * ep.x, em.x * ep.x + em.y * ep.y) * 180.0 / Double.pi)
            neckTurn = max(neckTurn, deg)
        }
    }
    var holeRatio: Double? = nil
    if b.loops.count > 1 && !b.restHoleAreas.isEmpty {
        let aHole = abs(signedLoopArea(b.positions, loop: b.loops[1]))
        holeRatio = aHole / max(b.restHoleAreas[0], 1e-12)
    }
    let (sx, sPair) = countSelfCrossings(b.positions, loops: b.loops)
    return ContactDiagnostics(
        maxWallPenMM: maxPen,
        interBalloonPenMM: 0,
        minInterBalloonGapMM: 0,
        selfCrossings: sx,
        firstCrossPair: sPair,
        neckMaxTurnDeg: neckTurn,
        holeAreaRatio: holeRatio,
        maxStretch: maxLam,
        minStretch: minLam,
        hasNaN: hasNaN
    )
}

// MARK: - Video Writer Helper

private final class VideoStream {
    let width: Int
    let height: Int
    let ctx: CGContext
    private let buffer: UnsafeMutableRawPointer
    private let proc: Process
    private let pipe: Pipe
    private let frameByteCount: Int

    init(width: Int, height: Int, fps: Int = 60, outURL: URL) throws {
        self.width = width
        self.height = height
        guard let c = makeBitmapContext(width: width, height: height), let buf = c.data else {
            throw NSError(domain: "Phase2Verify", code: 1, userInfo: [NSLocalizedDescriptionKey: "Context alloc failed"])
        }
        self.ctx = c
        self.buffer = buf
        self.frameByteCount = width * height * 4

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        p.arguments = [
            "-y", "-f", "rawvideo", "-pixel_format", "rgba",
            "-video_size", "\(width)x\(height)", "-framerate", "\(fps)", "-i", "-",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "19", "-movflags", "+faststart",
            outURL.path,
        ]
        let pipe = Pipe()
        p.standardInput = pipe
        p.standardError = Pipe()
        try p.run()
        self.proc = p
        self.pipe = pipe
    }

    func pushFrame() throws {
        let data = Data(bytes: buffer, count: frameByteCount)
        try pipe.fileHandleForWriting.write(contentsOf: data)
    }

    func finish() throws {
        try pipe.fileHandleForWriting.close()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            throw NSError(domain: "Phase2Verify", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "ffmpeg failed"])
        }
    }
}

private func makeTransform(worldCenter: SIMD2<Double>, span: SIMD2<Double>, rect: CGRect) -> (Vector2) -> CGPoint {
    let scale = min(rect.width / CGFloat(span.x), rect.height / CGFloat(span.y))
    return { p in
        CGPoint(x: rect.midX + CGFloat(p.x - worldCenter.x) * scale,
                y: rect.midY + CGFloat(p.y - worldCenter.y) * scale)
    }
}

private func drawWallRect(_ ctx: CGContext, sdf: RoundedRectSDF, map: (Vector2) -> CGPoint, fill: CGColor, stroke: CGColor) {
    let minPt = map(Vector2(x: sdf.rect.minX, y: sdf.rect.minY))
    let maxPt = map(Vector2(x: sdf.rect.maxX, y: sdf.rect.maxY))
    let r = CGRect(x: minPt.x, y: minPt.y, width: maxPt.x - minPt.x, height: maxPt.y - minPt.y)
    ctx.setFillColor(fill)
    ctx.fill(r)
    ctx.setStrokeColor(stroke)
    ctx.setLineWidth(1.8)
    ctx.stroke(r)
}

// MARK: - Main Phase 2 Entrypoint

func runPhase2() throws {
    setbuf(stdout, nil)
    let fm = FileManager.default
    let tmpBase = ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp"
    let outDir = URL(fileURLWithPath: tmpBase).appendingPathComponent("balloonspace-phase2-verify")
    try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

    var assets: [String: BalloonMeshAssetV2] = [:]
    for fam in phase2Families { assets[fam] = try loadV2Asset(fam) }

    print("=== Phase 2: Checked-Exclusivity SolverV3 Verification & Benchmarks ===")

    // ---------------------------------------------------------
    // 0. Layer A Micro-Benchmark (Zero-UI CPU timing)
    // ---------------------------------------------------------
    var benchResults: [(label: String, medianMS: Double, p95MS: Double)] = []
    do {
        func benchmark(label: String, steps: Int = 240, body: () -> Void) {
            var times: [Double] = []
            times.reserveCapacity(steps)
            for _ in 0..<15 { body() } // warmup
            for _ in 0..<steps {
                let t0 = DispatchTime.now().uptimeNanoseconds
                body()
                let t1 = DispatchTime.now().uptimeNanoseconds
                times.append(Double(t1 - t0) / 1e6)
            }
            times.sort()
            benchResults.append((label, times[times.count / 2], times[Int(Double(times.count) * 0.95)]))
        }

        let bRound = SolverV3Balloon(asset: assets["round"]!, initialLinearScale: 4.2)
        let wSingle = SolverV3World(balloons: [bRound])
        let box0 = boundingBox(bRound.positions)
        let floorOnly = [WallObstacleV3.floor(y: box0.min.y - 0.002)]
        benchmark(label: "1x round (floor)") { wSingle.step(dt: 1.0 / 60.0, walls: floorOnly) }

        let bDonut = SolverV3Balloon(asset: assets["donut"]!, initialLinearScale: 4.2)
        let wDonut = SolverV3World(balloons: [bDonut])
        let boxD = boundingBox(bDonut.positions)
        let wallsD = [
            WallObstacleV3.floor(y: boxD.min.y - 0.002),
            WallObstacleV3.leftWall(x: boxD.min.x + 0.03),
            WallObstacleV3.rightWall(x: boxD.max.x - 0.03),
        ]
        benchmark(label: "1x donut (hsqz)") { wDonut.step(dt: 1.0 / 60.0, walls: wallsD) }

        let b1 = SolverV3Balloon(id: 1, asset: assets["round"]!, initialLinearScale: 4.2)
        let b2 = SolverV3Balloon(id: 2, asset: assets["heart"]!, initialLinearScale: 4.2)
        let b3 = SolverV3Balloon(id: 3, asset: assets["donut"]!, initialLinearScale: 4.2)
        let xSpan1 = boundingBox(b1.positions).max.x - boundingBox(b1.positions).min.x
        let xSpan2 = boundingBox(b2.positions).max.x - boundingBox(b2.positions).min.x
        let xSpan3 = boundingBox(b3.positions).max.x - boundingBox(b3.positions).min.x
        shiftBalloon(b1, by: SIMD2(-0.5 * xSpan2 - 0.5 * xSpan1 - 0.002, 0))
        shiftBalloon(b2, by: SIMD2(0.0, 0.0))
        shiftBalloon(b3, by: SIMD2(0.5 * xSpan2 + 0.5 * xSpan3 + 0.002, 0))
        let w3 = SolverV3World(balloons: [b1, b2, b3])
        let bb3 = boundingBox(b1.positions + b2.positions + b3.positions)
        let walls3 = [
            WallObstacleV3.floor(y: bb3.min.y - 0.002),
            WallObstacleV3.leftWall(x: bb3.min.x + 0.02),
            WallObstacleV3.rightWall(x: bb3.max.x - 0.02),
        ]
        benchmark(label: "3-balloon contact") { w3.step(dt: 1.0 / 60.0, walls: walls3) }

        print("\n[Layer A CPU Micro-Benchmark @ 60Hz]")
        for r in benchResults {
            print(String(format: "  %-20s : median = %.3f ms/step | p95 = %.3f ms/step",
                         (r.label as NSString).utf8String!, r.medianMS, r.p95MS))
        }
    }

    var allPassed = true
    for r in benchResults where r.label == "3-balloon contact" {
        if r.medianMS > 4.0 { allPassed = false; print("FAIL: 3-balloon CPU > 4.0 ms") }
    }

    // ---------------------------------------------------------
    // Suite 1: All 7 Families Bilateral hsqz100 -> MP4
    // ---------------------------------------------------------
    var hsqzWorst: [String: ContactDiagnostics] = [:]
    var hsqzSnapshot: [String: [Vector2]] = [:]
    let hsqzURL = outDir.appendingPathComponent("phase2-all7-hsqz100.mp4")
    do {
        var sims: [(name: String, world: SolverV3World, balloon: SolverV3Balloon, box0: (min: SIMD2<Double>, max: SIMD2<Double>), floorY: Double)] = []
        for fam in phase2Families {
            let b = SolverV3Balloon(asset: assets[fam]!, initialLinearScale: 4.2)
            let box0 = boundingBox(b.positions)
            let floorY = box0.min.y - 0.003
            let w = SolverV3World(balloons: [b])
            sims.append((fam, w, b, box0, floorY))
            hsqzWorst[fam] = ContactDiagnostics(maxWallPenMM: 0, interBalloonPenMM: 0, minInterBalloonGapMM: 0,
                                                selfCrossings: 0, firstCrossPair: nil, neckMaxTurnDeg: 0,
                                                holeAreaRatio: b.loops.count > 1 ? 1.0 : nil,
                                                maxStretch: 1, minStretch: 1, hasNaN: false)
        }

        let W = 1280, H = 720, totalFrames = 240
        let stream = try VideoStream(width: W, height: H, fps: 60, outURL: hsqzURL)
        let cols = 4, rows = 2
        let cellW = CGFloat(W) / CGFloat(cols), cellH = CGFloat(H - 44) / CGFloat(rows)
        let titleCol = CGColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1.0)
        let wallStroke = CGColor(red: 0.80, green: 0.22, blue: 0.22, alpha: 0.90)
        let bodyFill = CGColor(red: 0.20, green: 0.56, blue: 0.95, alpha: 0.30)
        let bodyStroke = CGColor(red: 0.06, green: 0.30, blue: 0.72, alpha: 0.95)

        for frame in 0..<totalFrames {
            // Smooth squeeze schedule: 0..100 compress 0->1, 100..145 hold 1, 145..240 release 1->0
            let sqzFrac: Double
            let stage: String
            if frame < 100 {
                let u = Double(frame) / 99.0
                sqzFrac = 0.5 - 0.5 * cos(Double.pi * u)
                stage = "Squeezing inward"
            } else if frame < 145 {
                sqzFrac = 1.0
                stage = "Hold peak hsqz100"
            } else {
                let u = Double(frame - 145) / 94.0
                sqzFrac = 1.0 - (0.5 - 0.5 * cos(Double.pi * u))
                stage = "Releasing"
            }

            stream.ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1.0))
            stream.ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            drawLabel(stream.ctx,
                      text: String(format: "Suite 1: All 7 Families Bilateral hsqz100 | %@ (%.0f%%) | f=%03d/%d",
                                   stage, sqzFrac * 100.0, frame, totalFrames),
                      at: CGPoint(x: 18, y: CGFloat(H - 28)), fontSize: 15, color: titleCol)

            for idx in 0..<sims.count {
                let s = sims[idx]
                let halfW0 = 0.5 * (s.box0.max.x - s.box0.min.x)
                let midX = 0.5 * (s.box0.min.x + s.box0.max.x)
                // Squeeze down to 62% of initial standard width (`hsqz100` bilateral compression)
                let halfCur = halfW0 * (1.08 - 0.46 * sqzFrac)
                let leftX = midX - halfCur, rightX = midX + halfCur
                let walls = [
                    WallObstacleV3.floor(y: s.floorY),
                    WallObstacleV3.leftWall(x: leftX),
                    WallObstacleV3.rightWall(x: rightX),
                ]
                s.world.step(dt: 1.0 / 60.0, walls: walls)

                let d = inspectBalloon(s.balloon, walls: walls)
                var w = hsqzWorst[s.name]!
                w.maxWallPenMM = max(w.maxWallPenMM, d.maxWallPenMM)
                if d.selfCrossings > 0 && w.firstCrossPair == nil { w.firstCrossPair = d.firstCrossPair }
                w.selfCrossings = max(w.selfCrossings, d.selfCrossings)
                w.neckMaxTurnDeg = max(w.neckMaxTurnDeg, d.neckMaxTurnDeg)
                if let hr = d.holeAreaRatio, let prev = w.holeAreaRatio { w.holeAreaRatio = min(prev, hr) }
                w.maxStretch = max(w.maxStretch, d.maxStretch)
                w.hasNaN = w.hasNaN || d.hasNaN
                hsqzWorst[s.name] = w

                if frame == 120 { hsqzSnapshot[s.name] = toVectors(s.balloon.positions) }

                let r = idx / cols, c = idx % cols
                let rect = CGRect(x: CGFloat(c) * cellW + 6, y: CGFloat(H - 44) - CGFloat(r + 1) * cellH + 6,
                                  width: cellW - 12, height: cellH - 12)
                stream.ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                stream.ctx.fill(rect)
                stream.ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1))
                stream.ctx.stroke(rect)

                let spanX = max(s.box0.max.x - s.box0.min.x, 0.20) + 0.14
                let spanY = max(s.box0.max.y - s.box0.min.y, 0.20) + 0.22
                let midY = s.floorY + 0.45 * (s.box0.max.y - s.box0.min.y)
                let map = makeTransform(worldCenter: SIMD2(midX, midY), span: SIMD2(spanX, spanY), rect: rect.insetBy(dx: 8, dy: 22))

                // Draw plates & floor inside plot clip
                stream.ctx.saveGState()
                stream.ctx.clip(to: rect.insetBy(dx: 4, dy: 18))
                stream.ctx.setStrokeColor(wallStroke)
                stream.ctx.setLineWidth(2.0)
                let fL = map(Vector2(x: leftX, y: s.floorY)), fR = map(Vector2(x: rightX, y: s.floorY))
                let tL = map(Vector2(x: leftX, y: s.floorY + spanY)), tR = map(Vector2(x: rightX, y: s.floorY + spanY))
                stream.ctx.move(to: fL); stream.ctx.addLine(to: fR); stream.ctx.strokePath()
                stream.ctx.move(to: fL); stream.ctx.addLine(to: tL); stream.ctx.strokePath()
                stream.ctx.move(to: fR); stream.ctx.addLine(to: tR); stream.ctx.strokePath()

                drawLoop(stream.ctx, points: toVectors(s.balloon.positions), loops: assets[s.name]!.loops,
                         transform: map, strokeColor: bodyStroke, fillColor: bodyFill, lineWidth: 1.8)
                stream.ctx.restoreGState()

                drawLabel(stream.ctx, text: String(format: "%@ | pen:%.2fmm", s.name, d.maxWallPenMM),
                          at: CGPoint(x: rect.minX + 8, y: rect.maxY - 18), fontSize: 12, color: titleCol)
            }

            // 8th panel: Donut hole + neck zoomed inset
            if let dSim = sims.first(where: { $0.name == "donut" }) {
                let rect = CGRect(x: CGFloat(3) * cellW + 6, y: 6, width: cellW - 12, height: cellH - 12)
                stream.ctx.setFillColor(CGColor(red: 0.99, green: 0.99, blue: 1, alpha: 1))
                stream.ctx.fill(rect)
                stream.ctx.setStrokeColor(CGColor(red: 0.80, green: 0.84, blue: 0.90, alpha: 1))
                stream.ctx.stroke(rect)
                let db = boundingBox(dSim.balloon.positions)
                let dMid = 0.5 * (db.min + db.max)
                let mapZ = makeTransform(worldCenter: SIMD2(dMid.x, dMid.y - 0.02), span: SIMD2(0.16, 0.16), rect: rect.insetBy(dx: 8, dy: 22))
                stream.ctx.saveGState()
                stream.ctx.clip(to: rect.insetBy(dx: 4, dy: 18))
                drawLoop(stream.ctx, points: toVectors(dSim.balloon.positions), loops: assets["donut"]!.loops,
                         transform: mapZ, strokeColor: bodyStroke, fillColor: bodyFill, lineWidth: 2.2)
                stream.ctx.restoreGState()
                let hr = hsqzWorst["donut"]?.holeAreaRatio ?? 1.0
                drawLabel(stream.ctx, text: String(format: "Zoom: donut hole (ratio=%.2f)", hr),
                          at: CGPoint(x: rect.minX + 8, y: rect.maxY - 18), fontSize: 12, color: titleCol)
            }

            try stream.pushFrame()
        }
        try stream.finish()

        print("\n[Suite 1: All 7 Families hsqz100]")
        for fam in phase2Families {
            let d = hsqzWorst[fam]!
            let holeOK = (d.holeAreaRatio ?? 1.0) >= 0.30
            let ok = !d.hasNaN && d.maxWallPenMM < 0.05 && d.selfCrossings == 0 && holeOK
            if !ok { allPassed = false }
            let holeStr = d.holeAreaRatio.map { String(format: "%.2f", $0) } ?? "n/a"
            let crossExtra = d.firstCrossPair.map { " \($0)" } ?? ""
            print(String(format: "  %-14s : maxWallPen=%.3fmm | selfX=%d%s | neckTurn=%.1f° | holeMin=%-4s | lamMax=%.2f | %@",
                         (fam as NSString).utf8String!, d.maxWallPenMM, d.selfCrossings, (crossExtra as NSString).utf8String!,
                         d.neckMaxTurnDeg, (holeStr as NSString).utf8String!, d.maxStretch, ok ? "PASS" : "FAIL"))
        }
    }

    // ---------------------------------------------------------
    // Suite 2: Floor Press -> Lateral Roll -> Instant Release Bounce -> MP4
    // ---------------------------------------------------------
    let bounceURL = outDir.appendingPathComponent("phase2-floor-roll-bounce.mp4")
    var bounceSnapshot: [Vector2] = []
    do {
        let b1 = SolverV3Balloon(asset: assets["rabbit-cookie"]!, initialLinearScale: 4.2)
        let b2 = SolverV3Balloon(asset: assets["round"]!, initialLinearScale: 4.2)
        let box1 = boundingBox(b1.positions), box2 = boundingBox(b2.positions)
        shiftBalloon(b1, by: SIMD2(0, -box1.min.y + 0.002))
        shiftBalloon(b2, by: SIMD2(0, -box2.min.y + 0.002))
        let w1 = SolverV3World(balloons: [b1]), w2 = SolverV3World(balloons: [b2])

        let W = 1280, H = 640, totalFrames = 240
        let stream = try VideoStream(width: W, height: H, fps: 60, outURL: bounceURL)
        let halfW = CGFloat(W) * 0.5
        let h1 = boundingBox(b1.positions).max.y - boundingBox(b1.positions).min.y
        let h2 = boundingBox(b2.positions).max.y - boundingBox(b2.positions).min.y
        var maxPenBounce = 0.0, maxCrossBounce = 0

        for frame in 0..<totalFrames {
            let t = Double(frame) / 60.0
            let showTopWall = frame < 125
            let pressFrac = min(1.0, max(0.0, Double(frame) / 45.0))
            let rollX: Double = frame < 45 ? 0.0 : (Double(frame - 45) / 80.0) * 0.14
            let topY1 = showTopWall ? (h1 * (1.02 - 0.36 * pressFrac)) : 2.0
            let topY2 = showTopWall ? (h2 * (1.02 - 0.36 * pressFrac)) : 2.0

            let win1 = RoundedRectSDF(rect: BoardRect(x: (rollX - 0.02) - 0.22, y: topY1, width: 0.44, height: 0.24), cornerRadius: 0.02)
            let win2 = RoundedRectSDF(rect: BoardRect(x: (rollX - 0.02) - 0.22, y: topY2, width: 0.44, height: 0.24), cornerRadius: 0.02)

            let floorW = WallObstacleV3.floor(y: 0.0)
            let stopWalls = [WallObstacleV3.leftWall(x: -0.34), WallObstacleV3.rightWall(x: 0.42)]
            let walls1 = (showTopWall ? [floorW, WallObstacleV3.roundedRect(sdf: win1)] : [floorW]) + stopWalls
            let walls2 = (showTopWall ? [floorW, WallObstacleV3.roundedRect(sdf: win2)] : [floorW]) + stopWalls

            w1.step(dt: 1.0 / 60.0, walls: walls1)
            w2.step(dt: 1.0 / 60.0, walls: walls2)

            let d1 = inspectBalloon(b1, walls: walls1), d2 = inspectBalloon(b2, walls: walls2)
            maxPenBounce = max(maxPenBounce, max(d1.maxWallPenMM, d2.maxWallPenMM))
            maxCrossBounce = max(maxCrossBounce, max(d1.selfCrossings, d2.selfCrossings))
            if frame == 135 { bounceSnapshot = toVectors(b1.positions) }

            stream.ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1))
            stream.ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            let status = showTopWall ? (frame < 45 ? "Pressing onto floor" : "Rolling right") : "Window vanished -> pop-back & bounce"
            drawLabel(stream.ctx, text: String(format: "Suite 2: Floor Roll & Bounce | t=%.2fs | %@", t, status),
                      at: CGPoint(x: 18, y: CGFloat(H - 28)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))

            for (pi, item) in [(b1, "rabbit-cookie", win1), (b2, "round", win2)].enumerated() {
                let rect = CGRect(x: CGFloat(pi) * halfW + 10, y: 12, width: halfW - 20, height: CGFloat(H - 54))
                stream.ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); stream.ctx.fill(rect)
                stream.ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1)); stream.ctx.stroke(rect)

                let map = makeTransform(worldCenter: SIMD2(0.05, 0.21), span: SIMD2(0.84, 0.56), rect: rect.insetBy(dx: 12, dy: 24))
                stream.ctx.saveGState(); stream.ctx.clip(to: rect.insetBy(dx: 6, dy: 20))
                // Floor line
                stream.ctx.setStrokeColor(CGColor(red: 0.35, green: 0.38, blue: 0.42, alpha: 1)); stream.ctx.setLineWidth(2.4)
                stream.ctx.move(to: map(Vector2(x: -0.5, y: 0))); stream.ctx.addLine(to: map(Vector2(x: 0.5, y: 0))); stream.ctx.strokePath()
                if showTopWall {
                    drawWallRect(stream.ctx, sdf: item.2, map: map,
                                 fill: CGColor(red: 0.88, green: 0.25, blue: 0.25, alpha: 0.15),
                                 stroke: CGColor(red: 0.82, green: 0.20, blue: 0.20, alpha: 0.9))
                }
                drawLoop(stream.ctx, points: toVectors(item.0.positions), loops: item.0.loops, transform: map,
                         strokeColor: CGColor(red: 0.08, green: 0.35, blue: 0.80, alpha: 1),
                         fillColor: CGColor(red: 0.22, green: 0.60, blue: 0.96, alpha: 0.30), lineWidth: 2.0)
                stream.ctx.restoreGState()
                drawLabel(stream.ctx, text: item.1, at: CGPoint(x: rect.minX + 12, y: rect.maxY - 22),
                          fontSize: 15, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))
            }
            try stream.pushFrame()
        }
        try stream.finish()
        let ok = maxPenBounce < 0.05 && maxCrossBounce == 0
        if !ok { allPassed = false }
        print(String(format: "\n[Suite 2: Floor Roll & Bounce] maxWallPen=%.3fmm | selfX=%d -> %@", maxPenBounce, maxCrossBounce, ok ? "PASS" : "FAIL"))
    }

    // ---------------------------------------------------------
    // Suite 3: Two-Balloon Coupled Contact + 3x Seam Zoom -> MP4
    // ---------------------------------------------------------
    let twoURL = outDir.appendingPathComponent("phase2-two-balloon-contact.mp4")
    var twoSeamPair: (b1: [Vector2], b2: [Vector2], l1: [LoopInfo], l2: [LoopInfo], mid: Vector2)? = nil
    do {
        func makePair(_ f1: String, _ f2: String) -> (SolverV3Balloon, SolverV3Balloon, SolverV3World, Double, Double, Double) {
            let a = SolverV3Balloon(id: 1, asset: assets[f1]!, initialLinearScale: 4.2)
            let b = SolverV3Balloon(id: 2, asset: assets[f2]!, initialLinearScale: 4.2)
            let ba = boundingBox(a.positions), bb = boundingBox(b.positions)
            let minY = min(ba.min.y, bb.min.y) - 0.002
            // Align right edge of `a` at x = -0.002 and left edge of `b` at x = +0.002
            shiftBalloon(a, by: SIMD2(-ba.max.x - 0.002, -minY + 0.004))
            shiftBalloon(b, by: SIMD2(-bb.min.x + 0.002, -minY + 0.004))
            let combined = boundingBox(a.positions + b.positions)
            let midX = 0.5 * (combined.min.x + combined.max.x)
            let halfSpan = 0.5 * (combined.max.x - combined.min.x)
            let midY = 0.5 * (combined.min.y + combined.max.y)
            let w = SolverV3World(balloons: [a, b])
            return (a, b, w, halfSpan, midX, midY)
        }
        let pA = makePair("round", "round")
        let pB = makePair("heart", "donut")

        // Floor settle for 15 frames so balloons start resting gently before horizontal compression
        for _ in 0..<15 {
            pA.2.step(dt: 1.0 / 60.0, walls: [WallObstacleV3.floor(y: 0.0)])
            pB.2.step(dt: 1.0 / 60.0, walls: [WallObstacleV3.floor(y: 0.0)])
        }

        let W = 1280, H = 720, totalFrames = 240
        let stream = try VideoStream(width: W, height: H, fps: 60, outURL: twoURL)
        var worstCross = 0, peakGapDuringPress = 999.0

        for frame in 0..<totalFrames {
            let pressU = frame < 110 ? (0.5 - 0.5 * cos(Double.pi * Double(frame) / 109.0))
                                     : (frame < 165 ? 1.0 : 1.0 - (0.5 - 0.5 * cos(Double.pi * Double(frame - 165) / 74.0)))
            let slideY = frame >= 60 && frame < 165 ? 0.025 * sin(Double.pi * 2.0 * Double(frame - 60) / 105.0) : 0.0

            func stepPair(_ p: (SolverV3Balloon, SolverV3Balloon, SolverV3World, Double, Double, Double), ceilY: Double?) -> (Int, Double, SIMD2<Double>, Double, Double) {
                let halfSpan = p.3 * (1.03 - 0.19 * pressU)
                let leftX = p.4 - halfSpan, rightX = p.4 + halfSpan
                // Gentle grab on second balloon top apex to induce vertical sliding along contact seam without yanking the bottom knot
                let b2Box = boundingBox(p.1.positions)
                let slideIdx = (p.1.loops.first?.count ?? p.1.vertexCount) / 2
                p.1.grabVertex = slideIdx
                p.1.grabTarget = SIMD2(0.5 * (b2Box.min.x + b2Box.max.x), b2Box.max.y + slideY)
                p.1.grabStiffness = frame >= 60 && frame < 165 ? 18.0 : 0.0
                var walls = [
                    WallObstacleV3.floor(y: 0.0),
                    WallObstacleV3.leftWall(x: leftX),
                    WallObstacleV3.rightWall(x: rightX),
                ]
                if let cy = ceilY { walls.append(WallObstacleV3.ceiling(y: cy)) }
                p.2.step(dt: 1.0 / 60.0, walls: walls)
                let (cx, gap, mid) = countInterPenetrationsAndGap(p.0, p.1)
                return (cx, gap, mid, leftX, rightX)
            }

            let ceilA = max(boundingBox(pA.0.positions).max.y, boundingBox(pA.1.positions).max.y) + 0.03
            let rA = stepPair(pA, ceilY: frame == 0 ? ceilA : 0.34)
            let rB = stepPair(pB, ceilY: nil)
            worstCross = max(worstCross, max(rA.0, rB.0))
            if frame >= 70 && frame <= 160 { peakGapDuringPress = min(peakGapDuringPress, max(rA.1, rB.1)) }
            if frame == 120 {
                twoSeamPair = (toVectors(pB.0.positions), toVectors(pB.1.positions), pB.0.loops, pB.1.loops, Vector2(x: rB.2.x, y: rB.2.y))
            }

            stream.ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1)); stream.ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            drawLabel(stream.ctx, text: String(format: "Suite 3: Two-Balloon Coupled Contact + 3x Seam Zoom | squeeze=%.0f%% | cross=%d | gap=%.2fmm / %.2fmm",
                                               pressU * 100, worstCross, rA.1, rB.1),
                      at: CGPoint(x: 18, y: CGFloat(H - 28)), fontSize: 15, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))

            let col1 = CGColor(red: 0.08, green: 0.42, blue: 0.85, alpha: 0.95)
            let fill1 = CGColor(red: 0.25, green: 0.62, blue: 0.96, alpha: 0.30)
            let col2 = CGColor(red: 0.85, green: 0.28, blue: 0.45, alpha: 0.95)
            let fill2 = CGColor(red: 0.95, green: 0.45, blue: 0.60, alpha: 0.30)

            let panels: [(CGRect, (SolverV3Balloon, SolverV3Balloon, SolverV3World, Double, Double, Double), Double, Double, String, SIMD2<Double>, SIMD2<Double>)] = [
                (CGRect(x: 12, y: 360, width: 622, height: 316), pA, rA.3, rA.4, "round + round (full)", SIMD2(pA.4, pA.5 + 0.02), SIMD2(0.72, 0.38)),
                (CGRect(x: 646, y: 360, width: 622, height: 316), pB, rB.3, rB.4, "heart + donut (full)", SIMD2(pB.4, pB.5 + 0.02), SIMD2(0.72, 0.38)),
                (CGRect(x: 12, y: 12, width: 622, height: 336), pA, rA.3, rA.4, String(format: "round+round 3x Seam Zoom (gap=%.2fmm)", rA.1), rA.2, SIMD2(0.11, 0.14)),
                (CGRect(x: 646, y: 12, width: 622, height: 336), pB, rB.3, rB.4, String(format: "heart+donut 3x Seam Zoom (gap=%.2fmm)", rB.1), rB.2, SIMD2(0.11, 0.14)),
            ]
            for pn in panels {
                stream.ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); stream.ctx.fill(pn.0)
                stream.ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1)); stream.ctx.stroke(pn.0)
                let map = makeTransform(worldCenter: pn.5, span: pn.6, rect: pn.0.insetBy(dx: 10, dy: 24))
                stream.ctx.saveGState(); stream.ctx.clip(to: pn.0.insetBy(dx: 4, dy: 20))
                drawLoop(stream.ctx, points: toVectors(pn.1.0.positions), loops: pn.1.0.loops, transform: map, strokeColor: col1, fillColor: fill1, lineWidth: 2.0)
                drawLoop(stream.ctx, points: toVectors(pn.1.1.positions), loops: pn.1.1.loops, transform: map, strokeColor: col2, fillColor: fill2, lineWidth: 2.0)
                stream.ctx.setStrokeColor(CGColor(red: 0.82, green: 0.22, blue: 0.22, alpha: 0.8)); stream.ctx.setLineWidth(1.8)
                stream.ctx.move(to: map(Vector2(x: pn.2, y: 0))); stream.ctx.addLine(to: map(Vector2(x: pn.2, y: 0.4))); stream.ctx.strokePath()
                stream.ctx.move(to: map(Vector2(x: pn.3, y: 0))); stream.ctx.addLine(to: map(Vector2(x: pn.3, y: 0.4))); stream.ctx.strokePath()
                stream.ctx.restoreGState()
                drawLabel(stream.ctx, text: pn.4, at: CGPoint(x: pn.0.minX + 10, y: pn.0.maxY - 20), fontSize: 13, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))
            }
            try stream.pushFrame()
        }
        try stream.finish()
        let ok = worstCross == 0 && peakGapDuringPress < 0.75
        if !ok { allPassed = false }
        print(String(format: "\n[Suite 3: Two-Balloon Contact] interCrossings=%d | tightContactGap=%.2fmm -> %@",
                     worstCross, peakGapDuringPress, ok ? "PASS" : "FAIL"))
    }

    // ---------------------------------------------------------
    // Suite 4: `notes` Directional Fill (R23 + 1D Hagen-Poiseuille) -> MP4
    // ---------------------------------------------------------
    let notesURL = outDir.appendingPathComponent("phase2-notes-local-fill.mp4")
    var notesLeftSnapshot: [Vector2] = []
    do {
        let notesAsset = assets["notes"]!
        let bLeft = SolverV3Balloon(id: 1, asset: notesAsset, material: .r23Bathtub, initialLinearScale: 1.5)
        let bRight = SolverV3Balloon(id: 2, asset: notesAsset, material: .r23Bathtub, initialLinearScale: 1.5)
        let bLBox0 = boundingBox(bLeft.positions)
        let bRBox0 = boundingBox(bRight.positions)
        let floorNotesL = bLBox0.min.y - 0.10
        let floorNotesR = bRBox0.min.y - 0.10
        let wLeft = SolverV3World(balloons: [bLeft])
        let wRight = SolverV3World(balloons: [bRight])

        let W = 1280, H = 640, totalFrames = 240
        let stream = try VideoStream(width: W, height: H, fps: 60, outURL: notesURL)
        var leftFirstLagOK = false, rightReverseLagOK = false
        var peakWaveDiffLeft = 0.0, peakWaveDiffRight = 0.0

        for frame in 0..<totalFrames {
            let u = min(1.0, Double(frame) / 170.0)
            let targetScale = 1.5 + 3.0 * u
            bLeft.setInflationScale(targetScale, aroundNode: 0)
            bRight.setInflationScale(targetScale, aroundNode: max(0, bRight.gas.centerline.count - 1))

            wLeft.step(dt: 1.0 / 60.0, walls: [WallObstacleV3.floor(y: floorNotesL)])
            wRight.step(dt: 1.0 / 60.0, walls: [WallObstacleV3.floor(y: floorNotesR)])

            let pL = bLeft.gas.nodePressures
            let pR = bRight.gas.nodePressures
            if pL.count >= 4 {
                let dL = (pL.first! - pL.last!) / 1000.0
                if dL > peakWaveDiffLeft { peakWaveDiffLeft = dL }
                if dL > 0.2 { leftFirstLagOK = true }
            }
            if pR.count >= 4 {
                let dR = (pR.last! - pR.first!) / 1000.0
                if dR > peakWaveDiffRight { peakWaveDiffRight = dR }
                if dR > 0.2 { rightReverseLagOK = true }
            }
            if frame == 95 { notesLeftSnapshot = toVectors(bLeft.positions) }

            stream.ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1)); stream.ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            drawLabel(stream.ctx, text: String(format: "Suite 4: notes Directional Local Fill (R23 + 1D Hagen-Poiseuille) | scale=%.2fx | f=%03d/%d",
                                               targetScale, frame, totalFrames),
                      at: CGPoint(x: 18, y: CGFloat(H - 28)), fontSize: 15, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))

            for (pi, item) in [(bLeft, "Left Nozzle Fill (LH->LS->BL->BR->RH->RS)"), (bRight, "Right Cursor Fill (RS->RH->BR->BL->LS->LH)")].enumerated() {
                let rect = CGRect(x: CGFloat(pi) * 630 + 10, y: 12, width: 620, height: CGFloat(H - 54))
                stream.ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); stream.ctx.fill(rect)
                stream.ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1)); stream.ctx.stroke(rect)

                let plot = CGRect(x: rect.minX + 10, y: rect.minY + 130, width: rect.width - 20, height: rect.height - 165)
                let curB = boundingBox(item.0.positions)
                let curCenter = 0.5 * (curB.min + curB.max)
                let map = makeTransform(worldCenter: curCenter, span: SIMD2(0.48, 0.36), rect: plot)
                drawLoop(stream.ctx, points: toVectors(item.0.positions), loops: item.0.loops, transform: map,
                         strokeColor: CGColor(red: 0.08, green: 0.32, blue: 0.78, alpha: 1),
                         fillColor: CGColor(red: 0.25, green: 0.65, blue: 0.95, alpha: 0.28), lineWidth: 2.0)

                // Draw pressure bars along centerline nodes 0..9
                let ps = item.0.gas.nodePressures
                let pEnv = PhysicsConstants.standardAtmosphere
                let barBaseY = rect.minY + 26
                let barW = (rect.width - 40) / CGFloat(max(1, ps.count))
                for k in 0..<ps.count {
                    let overKPa = max(0.0, (ps[k] - pEnv) / 1000.0)
                    let h = min(84.0, overKPa * 4.2)
                    let bRect = CGRect(x: rect.minX + 20 + CGFloat(k) * barW, y: barBaseY, width: barW - 4, height: CGFloat(h))
                    stream.ctx.setFillColor(CGColor(red: 0.95, green: 0.45, blue: 0.15, alpha: 0.85))
                    stream.ctx.fill(bRect)
                }
                drawLabel(stream.ctx, text: item.1, at: CGPoint(x: rect.minX + 12, y: rect.maxY - 22), fontSize: 13, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))
            }
            try stream.pushFrame()
        }
        try stream.finish()
        let ok = leftFirstLagOK && rightReverseLagOK
        if !ok { allPassed = false }
        print(String(format: "\n[Suite 4: notes Directional Fill] leftWave=%.2f kPa | rightReverseWave=%.2f kPa -> %@",
                     peakWaveDiffLeft, peakWaveDiffRight, ok ? "PASS" : "FAIL"))
    }

    // ---------------------------------------------------------
    // Suite 5: R23 Whip Drag + Moving Window Sweep + Softness 0 & 100 -> MP4
    // ---------------------------------------------------------
    let whipURL = outDir.appendingPathComponent("phase2-r23-whip-extremes.mp4")
    var whipSnap: [Vector2] = [], soft100Snap: [Vector2] = []
    do {
        let bWhip = SolverV3Balloon(id: 1, asset: assets["round"]!, material: .r23Bathtub, initialLinearScale: 4.0)
        bWhip.grabVertex = bWhip.loops[0].count / 2
        bWhip.grabStiffness = 140.0
        let whipBox0 = boundingBox(bWhip.positions)
        let whipMidX = 0.5 * (whipBox0.min.x + whipBox0.max.x)
        let whipFloorY = whipBox0.min.y - 0.015
        let whipTopY = whipBox0.max.y
        let wWhip = SolverV3World(balloons: [bWhip])

        let bSweep = SolverV3Balloon(id: 2, asset: assets["heart"]!, initialLinearScale: 4.2)
        let sweepBox0 = boundingBox(bSweep.positions)
        let sweepMidX = 0.5 * (sweepBox0.min.x + sweepBox0.max.x)
        let sweepMidY = 0.5 * (sweepBox0.min.y + sweepBox0.max.y)
        let sweepFloorY = sweepBox0.min.y - 0.005
        let wSweep = SolverV3World(balloons: [bSweep])

        let bSoft100 = SolverV3Balloon(id: 3, asset: assets["bunny"]!, initialLinearScale: 4.2)
        bSoft100.softness = 100.0
        let softBox0 = boundingBox(bSoft100.positions)
        let softMidX = 0.5 * (softBox0.min.x + softBox0.max.x)
        let softHalfW0 = 0.5 * (softBox0.max.x - softBox0.min.x)
        let softFloorY = softBox0.min.y - 0.01
        let wSoft = SolverV3World(balloons: [bSoft100])

        let W = 1280, H = 480, totalFrames = 240
        let stream = try VideoStream(width: W, height: H, fps: 60, outURL: whipURL)
        var maxWhipPen = 0.0, maxSweepPen = 0.0, soft100Cross = 0

        for frame in 0..<totalFrames {
            let t = Double(frame) / 60.0
            // 1. Whip drag & release at t=2.5s
            if frame < 150 {
                let amp = 0.16 * sin(t * 8.5)
                bWhip.grabTarget = SIMD2(whipMidX + amp, whipTopY + 0.03 * cos(t * 6.0))
                bWhip.grabStiffness = 140.0
            } else {
                bWhip.grabStiffness = 0.0
            }
            let whipWalls = [WallObstacleV3.floor(y: whipFloorY)]
            wWhip.step(dt: 1.0 / 60.0, walls: whipWalls)

            // 2. Fast moving window sweep across heart body + slight ceiling corridor
            let wx = sweepMidX - 0.28 + 0.56 * Double(frame) / Double(totalFrames - 1)
            let winSweep = RoundedRectSDF(rect: BoardRect(x: wx - 0.050, y: sweepMidY - 0.050, width: 0.10, height: 0.10), cornerRadius: 0.015)
            let sweepWalls = [
                WallObstacleV3.floor(y: sweepFloorY),
                WallObstacleV3.roundedRect(sdf: winSweep),
            ]
            wSweep.step(dt: 1.0 / 60.0, walls: sweepWalls)

            // 3. Softness = 100 extreme squash on bunny
            let halfS = softHalfW0 * (1.06 - 0.38 * (0.5 - 0.5 * cos(t * 3.0)))
            let softWalls = [
                WallObstacleV3.floor(y: softFloorY),
                WallObstacleV3.leftWall(x: softMidX - halfS),
                WallObstacleV3.rightWall(x: softMidX + halfS),
            ]
            wSoft.step(dt: 1.0 / 60.0, walls: softWalls)

            let dw = inspectBalloon(bWhip, walls: whipWalls)
            let ds = inspectBalloon(bSweep, walls: sweepWalls)
            let db = inspectBalloon(bSoft100, walls: softWalls)
            maxWhipPen = max(maxWhipPen, dw.maxWallPenMM)
            maxSweepPen = max(maxSweepPen, ds.maxWallPenMM)
            soft100Cross = max(soft100Cross, max(db.selfCrossings, max(dw.selfCrossings, ds.selfCrossings)))
            if frame == 90 { whipSnap = toVectors(bWhip.positions) }
            if frame == 120 { soft100Snap = toVectors(bSoft100.positions) }

            stream.ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1)); stream.ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            drawLabel(stream.ctx, text: String(format: "Suite 5: R23 Whip Drag | Fast Window Sweep | Softness=100 Extremes | f=%03d/%d", frame, totalFrames),
                      at: CGPoint(x: 18, y: CGFloat(H - 28)), fontSize: 15, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))

            let pSpecs: [(CGRect, SolverV3Balloon, String, RoundedRectSDF?, SIMD2<Double>)] = [
                (CGRect(x: 10, y: 10, width: 410, height: 425), bWhip, "1. R23 Whip Drag + Release", nil, SIMD2(whipMidX, whipFloorY + 0.19)),
                (CGRect(x: 435, y: 10, width: 410, height: 425), bSweep, "2. Fast Moving Window Sweep", winSweep, SIMD2(sweepMidX, sweepFloorY + 0.19)),
                (CGRect(x: 860, y: 10, width: 410, height: 425), bSoft100, "3. Bunny Softness=100 Squash", nil, SIMD2(softMidX, softFloorY + 0.21)),
            ]
            for sp in pSpecs {
                stream.ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); stream.ctx.fill(sp.0)
                stream.ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1)); stream.ctx.stroke(sp.0)
                let map = makeTransform(worldCenter: sp.4, span: SIMD2(0.58, 0.52), rect: sp.0.insetBy(dx: 10, dy: 24))
                stream.ctx.saveGState(); stream.ctx.clip(to: sp.0.insetBy(dx: 4, dy: 20))
                if let sdf = sp.3 {
                    drawWallRect(stream.ctx, sdf: sdf, map: map,
                                 fill: CGColor(red: 0.9, green: 0.25, blue: 0.25, alpha: 0.2),
                                 stroke: CGColor(red: 0.85, green: 0.2, blue: 0.2, alpha: 0.95))
                }
                drawLoop(stream.ctx, points: toVectors(sp.1.positions), loops: sp.1.loops, transform: map,
                         strokeColor: CGColor(red: 0.08, green: 0.35, blue: 0.82, alpha: 1),
                         fillColor: CGColor(red: 0.25, green: 0.62, blue: 0.96, alpha: 0.30), lineWidth: 2.0)
                stream.ctx.restoreGState()
                drawLabel(stream.ctx, text: sp.2, at: CGPoint(x: sp.0.minX + 10, y: sp.0.maxY - 20), fontSize: 13, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))
            }
            try stream.pushFrame()
        }
        try stream.finish()
        let ok = maxWhipPen < 0.05 && maxSweepPen < 0.20 && soft100Cross == 0
        if !ok { allPassed = false }
        print(String(format: "\n[Suite 5: Extremes] whipPen=%.3fmm | sweepPen=%.3fmm | soft100Cross=%d -> %@",
                     maxWhipPen, maxSweepPen, soft100Cross, ok ? "PASS" : "FAIL"))
    }

    // ---------------------------------------------------------
    // Summary Proof Collage PNG
    // ---------------------------------------------------------
    let summaryURL = outDir.appendingPathComponent("phase2-summary-proof.png")
    if let ctx = makeBitmapContext(width: 1800, height: 1100) {
        ctx.setFillColor(CGColor(red: 0.98, green: 0.98, blue: 0.99, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1800, height: 1100))
        drawLabel(ctx, text: "Phase 2 SolverV3 Verification Summary (All 7 Families v2 + Contact + R23 + 1D Notes)",
                  at: CGPoint(x: 28, y: 1064), fontSize: 20, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))

        let cells: [(String, [Vector2], [LoopInfo], [Vector2]?, [LoopInfo]?)] = [
            ("1. hsqz100 (donut peak)", hsqzSnapshot["donut"] ?? [], assets["donut"]!.loops, nil, nil),
            ("2. Floor roll & bounce (rabbit)", bounceSnapshot, assets["rabbit-cookie"]!.loops, nil, nil),
            ("3. 2-Balloon contact (heart+donut)", twoSeamPair?.b1 ?? [], twoSeamPair?.l1 ?? [], twoSeamPair?.b2, twoSeamPair?.l2),
            ("4. notes directional fill (wave)", notesLeftSnapshot, assets["notes"]!.loops, nil, nil),
            ("5. R23 whip drag (round)", whipSnap, assets["round"]!.loops, nil, nil),
            ("6. Bunny softness=100 squash", soft100Snap, assets["bunny"]!.loops, nil, nil),
        ]
        for (idx, item) in cells.enumerated() {
            let r = idx / 3, c = idx % 3
            let rect = CGRect(x: 20 + CGFloat(c) * 588, y: 18 + CGFloat(1 - r) * 518, width: 572, height: 500)
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(rect)
            ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1)); ctx.stroke(rect)
            if !item.1.isEmpty {
                let allPts = item.3 != nil ? [item.1, item.3!] : [item.1]
                let b = worldBounds(allPts)
                let mid = Vector2(x: 0.5 * (b.min.x + b.max.x), y: 0.5 * (b.min.y + b.max.y))
                let span = SIMD2(max(b.max.x - b.min.x, 0.1) + 0.06, max(b.max.y - b.min.y, 0.1) + 0.06)
                let map = makeTransform(worldCenter: SIMD2(mid.x, mid.y), span: span, rect: rect.insetBy(dx: 16, dy: 30))
                drawLoop(ctx, points: item.1, loops: item.2, transform: map,
                         strokeColor: CGColor(red: 0.08, green: 0.35, blue: 0.82, alpha: 1),
                         fillColor: CGColor(red: 0.25, green: 0.62, blue: 0.96, alpha: 0.28), lineWidth: 2.0)
                if let p2 = item.3, let l2 = item.4 {
                    drawLoop(ctx, points: p2, loops: l2, transform: map,
                             strokeColor: CGColor(red: 0.85, green: 0.25, blue: 0.45, alpha: 1),
                             fillColor: CGColor(red: 0.95, green: 0.45, blue: 0.60, alpha: 0.28), lineWidth: 2.0)
                }
            }
            drawLabel(ctx, text: item.0, at: CGPoint(x: rect.minX + 14, y: rect.maxY - 26), fontSize: 15, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))
        }
        try writePNG(ctx, to: summaryURL)
    }

    print("\nPhase 2 Artifacts:")
    print("  Summary PNG  : \(summaryURL.path)")
    print("  hsqz100 MP4  : \(hsqzURL.path)")
    print("  Bounce MP4   : \(bounceURL.path)")
    print("  Contact MP4  : \(twoURL.path)")
    print("  notes MP4    : \(notesURL.path)")
    print("  Extremes MP4 : \(whipURL.path)")

    if !allPassed {
        fputs("ERROR: One or more Phase 2 verification checks failed!\n", stderr)
        exit(1)
    }
    print("ALL PHASE 2 CHECKS PASSED!")
}
