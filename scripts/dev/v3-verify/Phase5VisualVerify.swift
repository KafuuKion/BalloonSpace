import Foundation
import CoreGraphics
import simd
import BalloonCore
import BalloonSolverV3

// MARK: - Phase 5 Visual Side-by-Side Approved Comparison & 60 fps Motion Self-Screening

private let p5Families = ["round", "heart", "bunny", "notes", "rabbit-cookie", "donut", "treble"]

private func p5ToVectors(_ pts: [SIMD2<Double>]) -> [Vector2] {
    pts.map { Vector2(x: $0.x, y: $0.y) }
}

private func p5Procrustes(_ ref: [SIMD2<Double>], _ cur: [SIMD2<Double>]) -> (maxMM: Double, meanMM: Double, angle: Double) {
    let n = min(ref.count, cur.count)
    guard n >= 3 else { return (0, 0, 0) }
    var c0 = SIMD2<Double>.zero, c1 = SIMD2<Double>.zero
    for i in 0..<n { c0 += ref[i]; c1 += cur[i] }
    c0 /= Double(n); c1 /= Double(n)
    var cross = 0.0, dot = 0.0
    for i in 0..<n {
        let p0 = ref[i] - c0
        let p1 = cur[i] - c1
        cross += p0.x * p1.y - p0.y * p1.x
        dot += p0.x * p1.x + p0.y * p1.y
    }
    let theta = atan2(cross, dot)
    let cs = cos(theta), sn = sin(theta)
    var maxD = 0.0, sumD = 0.0
    for i in 0..<n {
        let p0 = ref[i] - c0
        let tgt = SIMD2<Double>(cs * p0.x - sn * p0.y + c1.x, sn * p0.x + cs * p0.y + c1.y)
        let d = simd_length(cur[i] - tgt)
        if d > maxD { maxD = d }
        sumD += d
    }
    return (maxD * 1000.0, (sumD / Double(n)) * 1000.0, theta)
}

private func p5Crossings(_ pts: [SIMD2<Double>], loops: [LoopInfo]) -> Int {
    var total = 0
    for lp in loops where lp.count >= 4 {
        let s = lp.start, c = lp.count
        for i in 0..<(c - 2) {
            let a0 = pts[s + i], a1 = pts[s + (i + 1) % c]
            for j in (i + 2)..<c {
                if i == 0 && j == c - 1 { continue }
                let b0 = pts[s + j], b1 = pts[s + (j + 1) % c]
                if ContactIPCMath.segmentsCross(a0, a1, b0, b1) { total += 1 }
            }
        }
    }
    return total
}

private func p5LoopArea(_ pts: [SIMD2<Double>], loop: LoopInfo) -> Double {
    var a2 = 0.0
    for k in 0..<loop.count {
        let p = pts[loop.start + k], q = pts[loop.start + (k + 1) % loop.count]
        a2 += p.x * q.y - q.x * p.y
    }
    return 0.5 * a2
}

private final class P5Video {
    let width: Int
    let height: Int
    let ctx: CGContext
    private let buf: UnsafeMutableRawPointer
    private let proc: Process
    private let pipe: Pipe
    private let byteCount: Int

    init(width: Int, height: Int, fps: Int = 60, url: URL) throws {
        self.width = width; self.height = height
        guard let c = makeBitmapContext(width: width, height: height), let d = c.data else {
            throw NSError(domain: "Phase5Verify", code: 1, userInfo: [NSLocalizedDescriptionKey: "CGContext alloc failed"])
        }
        self.ctx = c; self.buf = d; self.byteCount = width * height * 4
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        p.arguments = [
            "-y", "-f", "rawvideo", "-pixel_format", "rgba",
            "-video_size", "\(width)x\(height)", "-framerate", "\(fps)", "-i", "-",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "fast", "-crf", "18", "-movflags", "+faststart",
            url.path
        ]
        let pipe = Pipe()
        p.standardInput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        self.proc = p; self.pipe = pipe
    }

    func push() throws {
        try pipe.fileHandleForWriting.write(contentsOf: Data(bytes: buf, count: byteCount))
    }

    func finish() throws {
        try pipe.fileHandleForWriting.close()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            throw NSError(domain: "Phase5Verify", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "ffmpeg exited \(proc.terminationStatus)"])
        }
    }
}

func runPhase5() throws {
    let outDir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("balloonspace-phase5-verify", isDirectory: true)
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

    var assets: [String: BalloonMeshAssetV2] = [:]
    for fam in p5Families { assets[fam] = try loadV2Asset(fam) }

    print("=== Phase 5: Approved Shape Comparison & 60 fps Motion Verification ===")

    // 1. All-7 Side-by-Side Comparison PNG (top = approved NC7/R141 standard, bottom = live SolverV3 after 120 steps)
    let sheetURL = outDir.appendingPathComponent("phase5-all7-vs-approved.png")
    let W = 2100, H = 820
    if let ctx = makeBitmapContext(width: W, height: H) {
        ctx.setFillColor(CGColor(red: 0.985, green: 0.985, blue: 0.992, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        drawLabel(ctx, text: "Phase 5 Approved Shape Fidelity: Top = Original NC7/R141 Standard | Bottom = Live SolverV3 Equilibrium (120 steps @ 60 Hz)",
                  at: CGPoint(x: 24, y: H - 30), fontSize: 18, color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))

        let cellW = CGFloat(W - 40) / 7.0
        let cellH: CGFloat = 345.0
        let palette: [(CGColor, CGColor)] = [
            (CGColor(red: 0.25, green: 0.72, blue: 0.85, alpha: 0.45), CGColor(red: 0.08, green: 0.42, blue: 0.56, alpha: 1)),
            (CGColor(red: 0.96, green: 0.48, blue: 0.62, alpha: 0.45), CGColor(red: 0.68, green: 0.14, blue: 0.32, alpha: 1)),
            (CGColor(red: 0.52, green: 0.85, blue: 0.68, alpha: 0.45), CGColor(red: 0.12, green: 0.50, blue: 0.32, alpha: 1)),
            (CGColor(red: 0.68, green: 0.60, blue: 0.95, alpha: 0.45), CGColor(red: 0.32, green: 0.22, blue: 0.66, alpha: 1)),
            (CGColor(red: 0.98, green: 0.62, blue: 0.78, alpha: 0.45), CGColor(red: 0.72, green: 0.20, blue: 0.44, alpha: 1)),
            (CGColor(red: 0.98, green: 0.82, blue: 0.36, alpha: 0.45), CGColor(red: 0.64, green: 0.44, blue: 0.06, alpha: 1)),
            (CGColor(red: 0.76, green: 0.44, blue: 0.96, alpha: 0.45), CGColor(red: 0.42, green: 0.12, blue: 0.62, alpha: 1)),
        ]

        for (i, fam) in p5Families.enumerated() {
            let asset = assets[fam]!
            let b = SolverV3Balloon(id: i + 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0
            let w = SolverV3World(balloons: [b])
            for _ in 0..<120 { w.step(dt: 1.0 / 60.0, walls: []) }

            let err = p5Procrustes(b.refStandard, b.positions)
            let sx = p5Crossings(b.positions, loops: b.loops)
            var holeNote = "n/a"
            if b.loops.count > 1 {
                let hCur = -p5LoopArea(b.positions, loop: b.loops[1])
                let hRef = b.refStandardHoleAreas[0]
                holeNote = String(format: "%.0f%%", 100.0 * hCur / max(hRef, 1e-8))
            }
            print(String(format: "  %-14s: maxDev=%.2fmm | meanDev=%.2fmm | hole=%@ | selfX=%d",
                         (fam as NSString).utf8String!, err.maxMM, err.meanMM, holeNote, sx))

            let x0 = 20.0 + CGFloat(i) * cellW
            let topRect = CGRect(x: x0 + 4, y: 405, width: cellW - 8, height: cellH)
            let botRect = CGRect(x: x0 + 4, y: 28, width: cellW - 8, height: cellH)

            for (rect, pts, title, sub) in [
                (topRect, b.refStandard, "\(fam) (Approved)", "NC7/R141 standard"),
                (botRect, b.positions, "\(fam) (SolverV3)", String(format: "max=%.2fmm avg=%.2fmm h=%@ x=%d", err.maxMM, err.meanMM, holeNote, sx)),
            ] {
                ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                ctx.fill(rect)
                ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1))
                ctx.stroke(rect)

                var c = SIMD2<Double>.zero
                var lo = pts[0], hi = pts[0]
                for p in pts {
                    c += p
                    lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y)
                    hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y)
                }
                c = 0.5 * (lo + hi)
                let span = max(hi.x - lo.x, hi.y - lo.y, 0.25) * 1.28
                let scale = min(rect.width, rect.height - 48) / CGFloat(span)
                let map: (Vector2) -> CGPoint = { p in
                    CGPoint(x: rect.midX + CGFloat(p.x - c.x) * scale,
                            y: rect.minY + 18 + (rect.height - 54) * 0.5 + CGFloat(p.y - c.y) * scale)
                }
                drawLoop(ctx, points: p5ToVectors(pts), loops: b.loops, transform: map,
                         strokeColor: palette[i].1, fillColor: palette[i].0, lineWidth: 2.0)
                // Nozzle marker
                let nozPt = map(Vector2(x: 0.5 * (pts[0].x + pts[pts.count - 1].x),
                                        y: 0.5 * (pts[0].y + pts[pts.count - 1].y)))
                ctx.setFillColor(CGColor(red: 0.95, green: 0.22, blue: 0.18, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: nozPt.x - 2.5, y: nozPt.y - 2.5, width: 5, height: 5))
                drawLabel(ctx, text: title, at: CGPoint(x: rect.minX + 10, y: rect.maxY - 22), fontSize: 13,
                          color: CGColor(red: 0.1, green: 0.12, blue: 0.16, alpha: 1))
                drawLabel(ctx, text: sub, at: CGPoint(x: rect.minX + 10, y: rect.minY + 8), fontSize: 10.5,
                          color: CGColor(red: 0.35, green: 0.38, blue: 0.44, alpha: 1))
            }
        }
        try writePNG(ctx, to: sheetURL)
        print("  Wrote PNG: \(sheetURL.path)")
    }

    // 2. User's Exact 3-Balloon Scene: Moving Window Sweep, Roll & Full Elastic Recovery (60 fps, 5.0 s)
    let sweepURL = outDir.appendingPathComponent("phase5-window-sweep-roll-recovery-60fps.mp4")
    do {
        let treble = SolverV3Balloon(id: 1, asset: assets["treble"]!, initialLinearScale: BalloonCalibration.lambdaStd)
        let rabbit = SolverV3Balloon(id: 2, asset: assets["rabbit-cookie"]!, initialLinearScale: BalloonCalibration.lambdaStd)
        let round = SolverV3Balloon(id: 3, asset: assets["round"]!, initialLinearScale: BalloonCalibration.lambdaStd)
        let bodies = [treble, rabbit, round]
        let names = ["treble", "rabbit-cookie", "round"]
        let colors: [(CGColor, CGColor)] = [
            (CGColor(red: 0.75, green: 0.44, blue: 0.98, alpha: 0.52), CGColor(red: 0.44, green: 0.14, blue: 0.68, alpha: 1)),
            (CGColor(red: 1.00, green: 0.57, blue: 0.75, alpha: 0.52), CGColor(red: 0.76, green: 0.18, blue: 0.42, alpha: 1)),
            (CGColor(red: 0.36, green: 0.88, blue: 0.92, alpha: 0.52), CGColor(red: 0.06, green: 0.48, blue: 0.56, alpha: 1)),
        ]
        let startXs = [0.18, 0.56, 0.96]
        for (i, b) in bodies.enumerated() {
            let c = b.areaCentroid()
            let lo = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(startXs[i] - c.x, 0.002 - lo))
        }
        let baseWalls = [
            WallObstacleV3.floor(y: 0.0),
            WallObstacleV3.leftWall(x: -0.35),
            WallObstacleV3.rightWall(x: 1.95),
        ]
        let world = SolverV3World(balloons: bodies)
        let vw = 1280, vh = 720
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: sweepURL)
        let dt = 1.0 / 60.0
        let winW = 0.34, winH = 0.42, vx = 0.90
        var winX = -0.35 - winW
        var spinDeg = [0.0, 0.0, 0.0]
        var prevAng = bodies.map { p5Procrustes($0.refStandard, $0.positions).angle }
        var worstX = 0

        let map: (Vector2) -> CGPoint = { p in
            let scale: CGFloat = 530.0
            return CGPoint(x: 205.0 + CGFloat(p.x) * scale, y: 110.0 + CGFloat(p.y) * scale)
        }

        for frame in 0..<300 {
            let t = Double(frame) * dt
            var activeWalls = baseWalls
            var curWinRect: BoardRect? = nil
            var phase = "Settle"
            if frame >= 30 && frame < 115 {
                phase = "Window Sweep Push + Roll"
                let prevX = winX
                winX += vx * dt
                let prevSDF = RoundedRectSDF(rect: BoardRect(x: prevX, y: 0.02, width: winW, height: winH), cornerRadius: 0.015)
                let curRect = BoardRect(x: winX, y: 0.02, width: winW, height: winH)
                curWinRect = curRect
                activeWalls.append(.roundedRect(sdf: RoundedRectSDF(rect: curRect, cornerRadius: 0.015),
                                                slack: 0.0, velocity: SIMD2(vx, 0.0), previousSDF: prevSDF))
            } else if frame >= 115 && frame < 155 {
                phase = "Window Retreats"
                let prevX = winX
                winX -= 1.45 * dt
                let prevSDF = RoundedRectSDF(rect: BoardRect(x: prevX, y: 0.02, width: winW, height: winH), cornerRadius: 0.015)
                let curRect = BoardRect(x: winX, y: 0.02, width: winW, height: winH)
                curWinRect = curRect
                activeWalls.append(.roundedRect(sdf: RoundedRectSDF(rect: curRect, cornerRadius: 0.015),
                                                slack: 0.0, velocity: SIMD2(-1.45, 0.0), previousSDF: prevSDF))
            } else if frame >= 155 {
                phase = "Elastic Shape Recovery & Settle"
            }

            world.step(dt: dt, walls: activeWalls)
            var hudParts: [String] = []
            for (i, b) in bodies.enumerated() {
                let pr = p5Procrustes(b.refStandard, b.positions)
                var dA = pr.angle - prevAng[i]
                while dA > Double.pi { dA -= 2.0 * Double.pi }
                while dA < -Double.pi { dA += 2.0 * Double.pi }
                spinDeg[i] += dA * 180.0 / Double.pi
                prevAng[i] = pr.angle
                let cx = p5Crossings(b.positions, loops: b.loops)
                if cx > worstX { worstX = cx }
                hudParts.append(String(format: "%@: dev=%.1fmm spin=%+.0f° x=%d", names[i], pr.maxMM, spinDeg[i], cx))
            }

            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            // Floor
            let fY = map(Vector2(x: 0, y: 0)).y
            vid.ctx.setFillColor(CGColor(red: 0.85, green: 0.87, blue: 0.90, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(vw), height: fY))
            vid.ctx.setStrokeColor(CGColor(red: 0.55, green: 0.58, blue: 0.65, alpha: 1))
            vid.ctx.setLineWidth(2.0)
            vid.ctx.move(to: CGPoint(x: 0, y: fY)); vid.ctx.addLine(to: CGPoint(x: CGFloat(vw), y: fY)); vid.ctx.strokePath()

            if let wr = curWinRect {
                let p0 = map(Vector2(x: wr.minX, y: wr.minY))
                let p1 = map(Vector2(x: wr.maxX, y: wr.maxY))
                let rect = CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y)
                let path = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
                vid.ctx.setFillColor(CGColor(red: 0.22, green: 0.28, blue: 0.36, alpha: 0.22))
                vid.ctx.addPath(path); vid.ctx.fillPath()
                vid.ctx.setStrokeColor(CGColor(red: 0.20, green: 0.26, blue: 0.36, alpha: 0.85))
                vid.ctx.setLineWidth(2.5)
                vid.ctx.addPath(path); vid.ctx.strokePath()
            }

            for (i, b) in bodies.enumerated() {
                drawLoop(vid.ctx, points: p5ToVectors(b.positions), loops: b.loops, transform: map,
                         strokeColor: colors[i].1, fillColor: colors[i].0, lineWidth: 2.2)
            }
            drawLabel(vid.ctx, text: String(format: "User 3-Balloon Scene Sweep/Roll/Recovery | t=%.2fs | %@", t, phase),
                      at: CGPoint(x: 24, y: CGFloat(vh - 30)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            drawLabel(vid.ctx, text: hudParts.joined(separator: "   |   "),
                      at: CGPoint(x: 24, y: CGFloat(vh - 54)), fontSize: 13, color: CGColor(red: 0.28, green: 0.32, blue: 0.40, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote MP4: \(sweepURL.path) (worstCross=\(worstX), spinDeg=\(spinDeg.map { String(format: "%.1f", $0) }.joined(separator: ", ")))")
    }

    // 3. Off-Center Grab, Drag, Fling, Wall Bounce & Two-Balloon Elastic Collision (60 fps, 5.0 s)
    let flingURL = outDir.appendingPathComponent("phase5-grab-fling-bounce-60fps.mp4")
    do {
        let rtWorld = SolverV3RuntimeWorld(settings: PhysicsSettings())
        let obs = ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -0.9, y: 0.0, width: 1.8, height: 1.02))]
        )
        var snap = rtWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .positionedBirth(shape: .heart, color: .rose,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.45, y: 0.42), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.22, y: 0.22), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let heartID = snap.balloons[0].id
        let roundID = snap.balloons[1].id
        let vw = 1280, vh = 720
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: flingURL)
        let map: (Vector2) -> CGPoint = { p in
            let scale: CGFloat = 620.0
            return CGPoint(x: 640.0 + CGFloat(p.x) * scale, y: 50.0 + CGFloat(p.y) * scale)
        }
        var cursorPt: Vector2? = nil
        var grabStart = Vector2.zero
        let grabOffset = Vector2(x: 0.05, y: 0.05)

        for frame in 0..<300 {
            var cmds: [WorldCommand] = []
            var phase = "Free Settle"
            if frame == 25, let h = snap.balloons.first(where: { $0.id == heartID }) {
                grabStart = Vector2(x: Double(h.areaCentroid.x) + grabOffset.x, y: Double(h.areaCentroid.y) + grabOffset.y)
                cursorPt = grabStart
                cmds.append(.grabBegin(id: heartID, worldPoint: grabStart))
                phase = "Grab Off-Center"
            } else if frame > 25 && frame <= 65 {
                let u = Double(frame - 25) / 40.0
                let target = Vector2(x: grabStart.x + 0.52 * u, y: grabStart.y + 0.14 * sin(Double.pi * u))
                cmds.append(.grabMove(worldPoint: target))
                cursorPt = target
                phase = "Drag & Accelerate"
            } else if frame == 66 {
                cmds.append(.grabEnd)
                cursorPt = nil
                phase = "Release -> Fling / Spin / Bounce / Collide"
            } else if frame > 66 {
                phase = "Fling / Spin / Wall Bounce / Elastic Collision"
            }

            snap = rtWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: cmds)

            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            let b0 = map(Vector2(x: -0.9, y: 0.0)), b1 = map(Vector2(x: 0.9, y: 1.02))
            vid.ctx.setStrokeColor(CGColor(red: 0.62, green: 0.66, blue: 0.72, alpha: 1))
            vid.ctx.setLineWidth(2.0)
            vid.ctx.stroke(CGRect(x: b0.x, y: b0.y, width: b1.x - b0.x, height: b1.y - b0.y))

            for b in snap.balloons {
                let isHeart = b.id == heartID
                let fill = isHeart
                    ? CGColor(red: 0.98, green: 0.50, blue: 0.66, alpha: 0.55)
                    : CGColor(red: 0.36, green: 0.80, blue: 0.96, alpha: 0.55)
                let stroke = isHeart
                    ? CGColor(red: 0.72, green: 0.14, blue: 0.34, alpha: 1)
                    : CGColor(red: 0.08, green: 0.42, blue: 0.68, alpha: 1)
                let pts = b.vertices.map { Vector2(x: Double($0.x), y: Double($0.y)) }
                var loops: [LoopInfo] = []
                var off = 0
                for (li, sz) in b.loopSizes.enumerated() {
                    loops.append(LoopInfo(kind: li == 0 ? .outer : .hole, start: off, count: sz))
                    off += sz
                }
                drawLoop(vid.ctx, points: pts, loops: loops, transform: map, strokeColor: stroke, fillColor: fill, lineWidth: 2.2)
            }
            if let cp = cursorPt {
                let p = map(cp)
                vid.ctx.setFillColor(CGColor(red: 0.95, green: 0.25, blue: 0.15, alpha: 0.95))
                vid.ctx.fillEllipse(in: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
            }
            let hTxt = snap.balloons.first(where: { $0.id == heartID }).map {
                String(format: "heart=(%.2f,%.2f)", $0.areaCentroid.x, $0.areaCentroid.y)
            } ?? ""
            let rTxt = snap.balloons.first(where: { $0.id == roundID }).map {
                String(format: "round=(%.2f,%.2f)", $0.areaCentroid.x, $0.areaCentroid.y)
            } ?? ""
            drawLabel(vid.ctx, text: String(format: "Off-Center Grab / Fling / Bounce / Collision | t=%.2fs | %@", Double(frame) / 60.0, phase),
                      at: CGPoint(x: 24, y: CGFloat(vh - 30)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            drawLabel(vid.ctx, text: "\(hTxt)   |   \(rTxt)",
                      at: CGPoint(x: 24, y: CGFloat(vh - 54)), fontSize: 13, color: CGColor(red: 0.28, green: 0.32, blue: 0.40, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote MP4: \(flingURL.path)")
    }
    print("Phase 5 visual artifacts complete.")
}

func runQAVerify() throws {
    let outDir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("balloonspace-qa-verify", isDirectory: true)
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    print("=== QA Verification 60 fps MP4 Suite ===")

    let vw = 1280, vh = 720
    let dt = 1.0 / 60.0

    func drawFloor(_ ctx: CGContext, map: (Vector2) -> CGPoint) {
        let fY = map(Vector2(x: 0, y: 0)).y
        ctx.setFillColor(CGColor(red: 0.87, green: 0.89, blue: 0.92, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(vw), height: fY))
        ctx.setStrokeColor(CGColor(red: 0.50, green: 0.55, blue: 0.62, alpha: 1))
        ctx.setLineWidth(2.0)
        ctx.move(to: CGPoint(x: 0, y: fY))
        ctx.addLine(to: CGPoint(x: CGFloat(vw), y: fY))
        ctx.strokePath()
    }

    func drawReferenceLine(_ ctx: CGContext, x: Double, map: (Vector2) -> CGPoint) {
        let p0 = map(Vector2(x: x, y: 0.0)), p1 = map(Vector2(x: x, y: 0.65))
        ctx.setStrokeColor(CGColor(red: 0.85, green: 0.25, blue: 0.25, alpha: 0.45))
        ctx.setLineWidth(1.5)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.move(to: p0); ctx.addLine(to: p1); ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
    }

    // 1. Single rabbit-cookie resting on floor (4.0 s = 240 frames)
    do {
        let url = outDir.appendingPathComponent("qa1-rabbit-floor-rest-60fps.mp4")
        let rabbit = SolverV3Balloon(id: 1, asset: try loadV2Asset("rabbit-cookie"), initialLinearScale: BalloonCalibration.lambdaStd)
        rabbit.translate(by: SIMD2(-rabbit.areaCentroid().x, 0.002 - (rabbit.positions.map(\.y).min() ?? 0.0)))
        let walls = [WallObstacleV3.floor(y: 0.0), WallObstacleV3.leftWall(x: -0.9), WallObstacleV3.rightWall(x: 0.9)]
        let world = SolverV3World(balloons: [rabbit])
        for _ in 0..<60 { world.step(dt: dt, walls: walls) }
        let startX = rabbit.areaCentroid().x
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let map: (Vector2) -> CGPoint = { p in CGPoint(x: 640.0 + CGFloat(p.x) * 850.0, y: 120.0 + CGFloat(p.y) * 850.0) }
        var maxDriftMM = 0.0
        for f in 0..<240 {
            world.step(dt: dt, walls: walls)
            let cx = rabbit.areaCentroid().x
            let driftMM = abs(cx - startX) * 1000.0
            if driftMM > maxDriftMM { maxDriftMM = driftMM }
            vid.ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            drawFloor(vid.ctx, map: map)
            drawReferenceLine(vid.ctx, x: startX, map: map)
            drawLoop(vid.ctx, points: p5ToVectors(rabbit.positions), loops: rabbit.loops, transform: map,
                     strokeColor: CGColor(red: 0.14, green: 0.36, blue: 0.72, alpha: 1),
                     fillColor: CGColor(red: 0.45, green: 0.68, blue: 0.98, alpha: 0.58), lineWidth: 2.5)
            drawLabel(vid.ctx, text: String(format: "QA1 Single rabbit-cookie Floor Rest | t=%.2fs | drift=%.2fmm (max=%.2fmm)", Double(f) / 60.0, driftMM, maxDriftMM),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 18, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print(String(format: "  Wrote %@ (maxDrift=%.2f mm)", url.path, maxDriftMM))
    }

    // 2. Three touching balloons resting on floor (4.0 s = 240 frames)
    do {
        let url = outDir.appendingPathComponent("qa2-three-touching-floor-60fps.mp4")
        let names = ["rabbit-cookie", "round", "heart"]
        let xs = [-0.25, 0.0, 0.25]
        let fills = [
            CGColor(red: 0.45, green: 0.68, blue: 0.98, alpha: 0.58),
            CGColor(red: 0.30, green: 0.84, blue: 0.90, alpha: 0.58),
            CGColor(red: 0.98, green: 0.54, blue: 0.70, alpha: 0.58),
        ]
        let strokes = [
            CGColor(red: 0.14, green: 0.36, blue: 0.72, alpha: 1),
            CGColor(red: 0.08, green: 0.48, blue: 0.56, alpha: 1),
            CGColor(red: 0.70, green: 0.18, blue: 0.36, alpha: 1),
        ]
        var bodies: [SolverV3Balloon] = []
        for i in 0..<3 {
            let b = SolverV3Balloon(id: i + 1, asset: try loadV2Asset(names[i]), initialLinearScale: BalloonCalibration.lambdaStd)
            b.translate(by: SIMD2(xs[i] - b.areaCentroid().x, 0.002 - (b.positions.map(\.y).min() ?? 0.0)))
            bodies.append(b)
        }
        let walls = [WallObstacleV3.floor(y: 0.0), WallObstacleV3.leftWall(x: -0.9), WallObstacleV3.rightWall(x: 0.9)]
        let world = SolverV3World(balloons: bodies)
        for _ in 0..<150 { world.step(dt: dt, walls: walls) }
        let startXs = bodies.map { $0.areaCentroid().x }
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let map: (Vector2) -> CGPoint = { p in CGPoint(x: 640.0 + CGFloat(p.x) * 760.0, y: 120.0 + CGFloat(p.y) * 760.0) }
        var maxDrifts = [0.0, 0.0, 0.0]
        var worstX = 0
        for f in 0..<240 {
            world.step(dt: dt, walls: walls)
            vid.ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            drawFloor(vid.ctx, map: map)
            var parts: [String] = []
            for i in 0..<3 {
                drawReferenceLine(vid.ctx, x: startXs[i], map: map)
                let dMM = abs(bodies[i].areaCentroid().x - startXs[i]) * 1000.0
                if dMM > maxDrifts[i] { maxDrifts[i] = dMM }
                worstX = max(worstX, p5Crossings(bodies[i].positions, loops: bodies[i].loops))
                drawLoop(vid.ctx, points: p5ToVectors(bodies[i].positions), loops: bodies[i].loops, transform: map,
                         strokeColor: strokes[i], fillColor: fills[i], lineWidth: 2.3)
                parts.append(String(format: "%@=%.1fmm", names[i], dMM))
            }
            drawLabel(vid.ctx, text: String(format: "QA2 3-Balloon Touching Floor | t=%.2fs | %@", Double(f) / 60.0, parts.joined(separator: "  ")),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 18, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path) (maxDriftsMM=\(maxDrifts.map { String(format: "%.2f", $0) }.joined(separator: ", ")), worstCross=\(worstX))")
    }

    // 3. Round floor drop & calm bounce (3.0 s = 180 frames)
    do {
        let url = outDir.appendingPathComponent("qa3-round-calm-bounce-60fps.mp4")
        let round = SolverV3Balloon(id: 1, asset: try loadV2Asset("round"), initialLinearScale: BalloonCalibration.lambdaStd)
        round.translate(by: SIMD2(-round.areaCentroid().x, 0.35 - (round.positions.map(\.y).min() ?? 0.0)))
        let walls = [WallObstacleV3.floor(y: 0.0)]
        let world = SolverV3World(balloons: [round])
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let map: (Vector2) -> CGPoint = { p in CGPoint(x: 640.0 + CGFloat(p.x) * 700.0, y: 100.0 + CGFloat(p.y) * 700.0) }
        var touched = false, peakReboundMM = 0.0
        for f in 0..<180 {
            world.step(dt: dt, walls: walls)
            let lo = round.positions.map(\.y).min() ?? 0.0
            if lo <= 0.004 { touched = true }
            else if touched { peakReboundMM = max(peakReboundMM, lo * 1000.0) }
            vid.ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            drawFloor(vid.ctx, map: map)
            drawLoop(vid.ctx, points: p5ToVectors(round.positions), loops: round.loops, transform: map,
                     strokeColor: CGColor(red: 0.08, green: 0.42, blue: 0.68, alpha: 1),
                     fillColor: CGColor(red: 0.36, green: 0.80, blue: 0.96, alpha: 0.58), lineWidth: 2.5)
            drawLabel(vid.ctx, text: String(format: "QA3 Calm Drop & Bounce (0.35m) | t=%.2fs | minY=%.1fmm | peakRebound=%.1fmm", Double(f) / 60.0, lo * 1000.0, peakReboundMM),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 18, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print(String(format: "  Wrote %@ (peakRebound=%.1f mm)", url.path, peakReboundMM))
    }

    // 4. Fast whip drag + sustained screen-edge drag cushion (3.5 s = 210 frames)
    do {
        let url = outDir.appendingPathComponent("qa4-whip-and-edge-drag-60fps.mp4")
        let rt = SolverV3RuntimeWorld(settings: PhysicsSettings())
        let obs = ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -0.9, y: 0.0, width: 1.8, height: 1.0))]
        )
        var snap = rt.step(dt: dt, obstacles: obs, commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.5, y: 0.45), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let id = snap.balloons[0].id
        let c0 = snap.balloons[0].areaCentroid
        let grabStart = Vector2(x: Double(c0.x) + 0.06, y: Double(c0.y))
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let map: (Vector2) -> CGPoint = { p in CGPoint(x: 640.0 + CGFloat(p.x) * 620.0, y: 50.0 + CGFloat(p.y) * 620.0) }
        var maxAspect = 1.0
        var cursor: Vector2? = nil
        for f in 0..<210 {
            var cmds: [WorldCommand] = []
            var phase = "Settle"
            if f == 10 {
                cmds.append(.grabBegin(id: id, worldPoint: grabStart))
                cursor = grabStart
                phase = "Grab"
            } else if f > 10 && f <= 35 {
                let u = Double(f - 10) / 25.0
                let tgt = Vector2(x: grabStart.x + 1.05 * u, y: grabStart.y)
                cmds.append(.grabMove(worldPoint: tgt))
                cursor = tgt
                phase = "Fast Whip Drag"
            } else if f > 35 && f <= 135 {
                let tgt = Vector2(x: 1.20, y: 0.45)
                cmds.append(.grabMove(worldPoint: tgt))
                cursor = tgt
                phase = "Screen-Edge Cushion Hold (cursor +0.30m outside)"
            } else if f == 136 {
                cmds.append(.grabEnd)
                cursor = nil
                phase = "Release"
            } else if f > 136 {
                phase = "Elastic Recovery"
            }
            let stepDt = (f == 22) ? 0.05 : dt // simulate 50 ms frame hitch mid-whip!
            snap = rt.step(dt: stepDt, obstacles: obs, commands: cmds)
            let b = snap.balloons[0]
            let xs = b.vertices.map { Double($0.x) }, ys = b.vertices.map { Double($0.y) }
            let w = max((xs.max() ?? 0) - (xs.min() ?? 0), 1e-4)
            let h = max((ys.max() ?? 0) - (ys.min() ?? 0), 1e-4)
            let aspect = max(w / h, h / w)
            maxAspect = max(maxAspect, aspect)

            vid.ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            let b0 = map(Vector2(x: -0.9, y: 0.0)), b1 = map(Vector2(x: 0.9, y: 1.0))
            vid.ctx.setStrokeColor(CGColor(red: 0.50, green: 0.55, blue: 0.62, alpha: 1))
            vid.ctx.setLineWidth(2.5)
            vid.ctx.stroke(CGRect(x: b0.x, y: b0.y, width: b1.x - b0.x, height: b1.y - b0.y))
            let pts = b.vertices.map { Vector2(x: Double($0.x), y: Double($0.y)) }
            let loops = [LoopInfo(kind: .outer, start: 0, count: b.vertices.count)]
            drawLoop(vid.ctx, points: pts, loops: loops, transform: map,
                     strokeColor: CGColor(red: 0.08, green: 0.42, blue: 0.68, alpha: 1),
                     fillColor: CGColor(red: 0.30, green: 0.86, blue: 0.92, alpha: 0.58), lineWidth: 2.5)
            if let cp = cursor {
                let p = map(cp)
                vid.ctx.setFillColor(CGColor(red: 0.95, green: 0.25, blue: 0.15, alpha: 0.95))
                vid.ctx.fillEllipse(in: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
            }
            drawLabel(vid.ctx, text: String(format: "QA4 %@ | t=%.2fs | aspect=%.2f (max=%.2f)", phase, Double(f) / 60.0, aspect, maxAspect),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 18, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print(String(format: "  Wrote %@ (maxAspect=%.2f)", url.path, maxAspect))
    }

    // 5. Heavy corner squeeze between donut & round (exact user screenshot scenario, 3.0 s)
    do {
        let url = outDir.appendingPathComponent("qa5-corner-squeeze-seam-60fps.mp4")
        let donut = SolverV3Balloon(id: 1, asset: try loadV2Asset("donut"), initialLinearScale: BalloonCalibration.lambdaStd)
        let round = SolverV3Balloon(id: 2, asset: try loadV2Asset("round"), initialLinearScale: BalloonCalibration.lambdaStd)
        donut.translate(by: SIMD2(0.01 - (donut.positions.map(\.x).min() ?? 0.0), 0.01 - (donut.positions.map(\.y).min() ?? 0.0)))
        round.translate(by: SIMD2(0.28 - (round.positions.map(\.x).min() ?? 0.0), 0.16 - (round.positions.map(\.y).min() ?? 0.0)))
        let world = SolverV3World(balloons: [donut, round])
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let map: (Vector2) -> CGPoint = { p in CGPoint(x: 240.0 + CGFloat(p.x) * 950.0, y: 110.0 + CGFloat(p.y) * 950.0) }
        for f in 0..<180 {
            let t = min(1.0, Double(f) / 60.0)
            let rightX = 0.62 - 0.14 * t
            let topY = 0.56 - 0.13 * t
            let winRect = BoardRect(x: 0.16, y: topY, width: 0.60, height: 0.25)
            let walls = [
                WallObstacleV3.leftWall(x: 0.0),
                WallObstacleV3.floor(y: 0.0),
                WallObstacleV3.rightWall(x: rightX),
                WallObstacleV3.roundedRect(sdf: RoundedRectSDF(rect: winRect, cornerRadius: 0.012)),
            ]
            world.step(dt: dt, walls: walls)
            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            drawFloor(vid.ctx, map: map)
            let pR = map(Vector2(x: rightX, y: 0)), pL = map(Vector2(x: 0, y: 0))
            vid.ctx.setStrokeColor(CGColor(red: 0.35, green: 0.40, blue: 0.48, alpha: 1))
            vid.ctx.setLineWidth(3.0)
            vid.ctx.move(to: pL); vid.ctx.addLine(to: CGPoint(x: pL.x, y: CGFloat(vh))); vid.ctx.strokePath()
            vid.ctx.move(to: pR); vid.ctx.addLine(to: CGPoint(x: pR.x, y: CGFloat(vh))); vid.ctx.strokePath()
            let w0 = map(Vector2(x: winRect.minX, y: winRect.minY)), w1 = map(Vector2(x: winRect.maxX, y: winRect.maxY))
            let wr = CGRect(x: w0.x, y: w0.y, width: w1.x - w0.x, height: w1.y - w0.y)
            vid.ctx.setFillColor(CGColor(red: 0.20, green: 0.24, blue: 0.32, alpha: 0.28))
            vid.ctx.fill(wr)
            vid.ctx.setStrokeColor(CGColor(red: 0.15, green: 0.18, blue: 0.25, alpha: 0.85))
            vid.ctx.stroke(wr)
            drawLoop(vid.ctx, points: p5ToVectors(donut.positions), loops: donut.loops, transform: map,
                     strokeColor: CGColor(red: 0.16, green: 0.36, blue: 0.80, alpha: 1),
                     fillColor: CGColor(red: 0.44, green: 0.62, blue: 0.98, alpha: 0.62), lineWidth: 2.2)
            drawLoop(vid.ctx, points: p5ToVectors(round.positions), loops: round.loops, transform: map,
                     strokeColor: CGColor(red: 0.06, green: 0.56, blue: 0.68, alpha: 1),
                     fillColor: CGColor(red: 0.28, green: 0.86, blue: 0.94, alpha: 0.62), lineWidth: 2.2)
            drawLabel(vid.ctx, text: String(format: "QA5 Heavy Corner Squeeze (donut+round) | t=%.2fs | dNeck=%.0f%% rNeck=%.0f%%",
                                            Double(f) / 60.0, donut.neckCompressionLoad * 100, round.neckCompressionLoad * 100),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 18, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path)")
    }

    // 6. Neck elongation under bilateral squeeze & release (round & rabbit-cookie, s=50 vs s=100, 2x2 grid)
    do {
        let url = outDir.appendingPathComponent("qa6-neck-elongation-60fps.mp4")
        let r50 = SolverV3Balloon(id: 1, asset: try loadV2Asset("round"), initialLinearScale: BalloonCalibration.lambdaStd)
        let r100 = SolverV3Balloon(id: 2, asset: try loadV2Asset("round"), initialLinearScale: BalloonCalibration.lambdaStd)
        let rc50 = SolverV3Balloon(id: 3, asset: try loadV2Asset("rabbit-cookie"), initialLinearScale: BalloonCalibration.lambdaStd)
        let rc100 = SolverV3Balloon(id: 4, asset: try loadV2Asset("rabbit-cookie"), initialLinearScale: BalloonCalibration.lambdaStd)
        let all = [r50, r100, rc50, rc100]
        r50.neckSoftness = 50.0; r100.neckSoftness = 100.0
        rc50.neckSoftness = 50.0; rc100.neckSoftness = 100.0
        for b in all { b.gravityAccel = 0.0 }
        let restR = r50.currentNeckLength()
        let restRC = rc50.currentNeckLength()
        let halfWR = 0.5 * ((r50.positions.map(\.x).max() ?? 0.15) - (r50.positions.map(\.x).min() ?? -0.15))
        let halfWRC = 0.5 * ((rc50.positions.map(\.x).max() ?? 0.15) - (rc50.positions.map(\.x).min() ?? -0.15))
        let centers: [SIMD2<Double>] = [SIMD2(-0.38, 0.22), SIMD2(0.38, 0.22), SIMD2(-0.38, -0.22), SIMD2(0.38, -0.22)]
        let halfWs = [halfWR, halfWR, halfWRC, halfWRC]
        for (i, b) in all.enumerated() {
            let c = b.areaCentroid()
            b.translate(by: SIMD2(centers[i].x - c.x, centers[i].y - c.y))
        }
        let worlds = all.map { SolverV3World(balloons: [$0]) }
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let map: (Vector2) -> CGPoint = { p in CGPoint(x: 640.0 + CGFloat(p.x) * 760.0, y: 350.0 + CGFloat(p.y) * 760.0) }
        let styles: [(CGColor, CGColor)] = [
            (CGColor(red: 0.06, green: 0.48, blue: 0.72, alpha: 1), CGColor(red: 0.38, green: 0.82, blue: 0.96, alpha: 0.62)),
            (CGColor(red: 0.68, green: 0.16, blue: 0.38, alpha: 1), CGColor(red: 0.98, green: 0.56, blue: 0.72, alpha: 0.62)),
            (CGColor(red: 0.74, green: 0.52, blue: 0.04, alpha: 1), CGColor(red: 0.99, green: 0.86, blue: 0.36, alpha: 0.62)),
            (CGColor(red: 0.80, green: 0.32, blue: 0.06, alpha: 1), CGColor(red: 0.99, green: 0.66, blue: 0.34, alpha: 0.62)),
        ]
        for f in 0..<220 {
            let phase = f < 130 ? "Progressive Squeeze" : "Release & Recover"
            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            for i in 0..<4 {
                let walls: [WallObstacleV3]
                if f < 130 {
                    let u = min(1.0, Double(f) / 80.0)
                    let hs = halfWs[i] * (1.0 - 0.34 * u)
                    walls = [WallObstacleV3.leftWall(x: centers[i].x - hs), WallObstacleV3.rightWall(x: centers[i].x + hs)]
                } else {
                    walls = []
                }
                worlds[i].step(dt: dt, walls: walls)
                vid.ctx.setStrokeColor(CGColor(red: 0.35, green: 0.40, blue: 0.48, alpha: 0.82))
                vid.ctx.setLineWidth(2.6)
                for w in walls {
                    if case let .halfPlane(n, off) = w {
                        let x = n.x > 0 ? off : -off
                        let p0 = map(Vector2(x: x, y: centers[i].y - 0.19))
                        let p1 = map(Vector2(x: x, y: centers[i].y + 0.19))
                        vid.ctx.move(to: p0); vid.ctx.addLine(to: p1); vid.ctx.strokePath()
                    }
                }
                drawLoop(vid.ctx, points: p5ToVectors(all[i].positions), loops: all[i].loops, transform: map,
                         strokeColor: styles[i].0, fillColor: styles[i].1, lineWidth: 2.2)
            }
            let dr50 = (r50.currentNeckLength() - restR) * 1000.0
            let dr100 = (r100.currentNeckLength() - restR) * 1000.0
            let drc50 = (rc50.currentNeckLength() - restRC) * 1000.0
            let drc100 = (rc100.currentNeckLength() - restRC) * 1000.0
            drawLabel(vid.ctx, text: String(format: "QA6 Neck Front (%@) t=%.2fs | round s50:%+.1fmm s100:%+.1fmm | rabbit-cookie s50:%+.1fmm s100:%+.1fmm",
                                            phase, Double(f) / 60.0, dr50, dr100, drc50, drc100),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path)")
    }

    // 7. Hard mouse drag onto a rounded window corner (zero loop, zero ripple, zero knot retraction)
    do {
        let url = outDir.appendingPathComponent("qa7-window-corner-drag-60fps.mp4")
        let b = SolverV3Balloon(id: 1, asset: try loadV2Asset("round"), initialLinearScale: BalloonCalibration.lambdaStd)
        b.gravityAccel = 0.0
        b.neckSoftness = 80.0
        let winRect = BoardRect(x: -0.45, y: 0.05, width: 0.45, height: 0.45)
        let winWall = WallObstacleV3.roundedRect(sdf: RoundedRectSDF(rect: winRect, cornerRadius: 0.022))
        let world = SolverV3World(balloons: [b])
        let c0 = b.areaCentroid()
        b.translate(by: SIMD2(0.16 - c0.x, -0.02 - c0.y))
        let grabPt = SIMD2(0.10, -0.02)
        var weights = [Double](repeating: 0.0, count: b.vertexCount)
        var wSum = 0.0
        for i in 0..<b.vertexCount {
            let d2 = simd_length_squared(b.positions[i] - grabPt)
            let w = exp(-d2 / (2.0 * 0.08 * 0.08))
            weights[i] = w; wSum += w
        }
        b.grabSpringWeights = weights.map { $0 / max(wSum, 1e-9) }
        b.grabSpringActive = true

        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let map: (Vector2) -> CGPoint = { p in CGPoint(x: 640.0 + CGFloat(p.x) * 1050.0, y: 360.0 + CGFloat(p.y) * 1050.0) }
        let p0 = map(Vector2(x: winRect.minX, y: winRect.minY))
        let p1 = map(Vector2(x: winRect.maxX, y: winRect.maxY))
        let winCG = CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y)
        let cornerR = CGFloat(0.022 * 1050.0)
        for f in 0..<140 {
            let u = min(1.0, Double(f) / 30.0)
            let tgt = SIMD2(0.12 - 0.24 * u, -0.02 + 0.16 * u)
            b.grabSpringTarget = tgt
            world.step(dt: dt, walls: [winWall])
            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            let winPath = CGPath(roundedRect: winCG, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)
            vid.ctx.addPath(winPath)
            vid.ctx.setFillColor(CGColor(red: 0.24, green: 0.26, blue: 0.30, alpha: 0.92))
            vid.ctx.fillPath()
            vid.ctx.addPath(winPath)
            vid.ctx.setStrokeColor(CGColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1))
            vid.ctx.setLineWidth(2.0)
            vid.ctx.strokePath()
            drawLoop(vid.ctx, points: p5ToVectors(b.positions), loops: b.loops, transform: map,
                     strokeColor: CGColor(red: 0.62, green: 0.14, blue: 0.72, alpha: 1),
                     fillColor: CGColor(red: 0.85, green: 0.42, blue: 0.98, alpha: 0.65), lineWidth: 2.3)
            let gp = map(Vector2(x: tgt.x, y: tgt.y))
            vid.ctx.setFillColor(CGColor(red: 0.95, green: 0.25, blue: 0.25, alpha: 0.9))
            vid.ctx.fillEllipse(in: CGRect(x: gp.x - 5, y: gp.y - 5, width: 10, height: 10))
            drawLabel(vid.ctx, text: String(format: "QA7 Window Corner Drag | t=%.2fs | soft=80", Double(f) / 60.0),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 17, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path)")
    }

    // 8. Vertical pinch friction check (Screenshot 1): default mu=0.375 vs mu=0.0 contrast (3.0 s)
    do {
        let url = outDir.appendingPathComponent("qa8-vertical-pinch-friction-60fps.mp4")
        let assetsDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes-v2", isDirectory: true)
        var sDef = PhysicsSettings()
        sDef.softness = 50.0
        sDef.windowFrictionSlider = 60.0
        var sZero = PhysicsSettings()
        sZero.softness = 50.0
        sZero.windowFrictionSlider = 0.0
        let wDef = SolverV3RuntimeWorld(settings: sDef, assetsDirectory: assetsDir)
        let wZero = SolverV3RuntimeWorld(settings: sZero, assetsDirectory: assetsDir)
        let disp = DisplayRegion(id: 1, frame: BoardRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0))
        let win = WindowObstacle(id: 77, frame: BoardRect(x: 0.10, y: 0.10, width: 0.735, height: 0.80), layer: .normal)
        let obs = ObstacleSnapshot(timestamp: 0, displays: [disp], windows: [win])
        let spawn = PositionedBalloonBirth(position: Vector2(x: 0.9175, y: 0.58), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)
        var snapDef = wDef.step(dt: dt, obstacles: obs, commands: [.positionedBirth(shape: .round, color: .rose, placement: spawn)])
        var snapZero = wZero.step(dt: dt, obstacles: obs, commands: [.positionedBirth(shape: .round, color: .ice, placement: spawn)])
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let mapL: (Vector2) -> CGPoint = { p in CGPoint(x: 60.0 + CGFloat(p.x - 0.50) * 1020.0, y: 50.0 + CGFloat(p.y) * 620.0) }
        let mapR: (Vector2) -> CGPoint = { p in CGPoint(x: 700.0 + CGFloat(p.x - 0.50) * 1020.0, y: 50.0 + CGFloat(p.y) * 620.0) }
        var yDef0: Double?
        var yZero0: Double?
        for f in 0..<180 {
            snapDef = wDef.step(dt: dt, obstacles: obs)
            snapZero = wZero.step(dt: dt, obstacles: obs)
            let bDef = snapDef.balloons[0]
            let bZero = snapZero.balloons[0]
            if f == 30 {
                yDef0 = Double(bDef.areaCentroid.y)
                yZero0 = Double(bZero.areaCentroid.y)
            }
            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            for mapFn in [mapL, mapR] {
                let p0 = mapFn(Vector2(x: win.frame.minX, y: win.frame.minY))
                let p1 = mapFn(Vector2(x: win.frame.maxX, y: win.frame.maxY))
                vid.ctx.setFillColor(CGColor(red: 0.25, green: 0.27, blue: 0.31, alpha: 0.85))
                vid.ctx.fill(CGRect(x: max(p0.x, mapFn(Vector2(x: 0.50, y: 0)).x), y: p0.y,
                                    width: p1.x - max(p0.x, mapFn(Vector2(x: 0.50, y: 0)).x), height: p1.y - p0.y))
                let rEdge = mapFn(Vector2(x: 1.0, y: 0.0))
                vid.ctx.setStrokeColor(CGColor(red: 0.12, green: 0.15, blue: 0.20, alpha: 0.95))
                vid.ctx.setLineWidth(3.0)
                vid.ctx.move(to: rEdge); vid.ctx.addLine(to: CGPoint(x: rEdge.x, y: CGFloat(vh - 45))); vid.ctx.strokePath()
            }
            let defLoops = bDef.loops.enumerated().map { idx, r in LoopInfo(kind: idx == 0 ? .outer : .hole, start: r.lowerBound, count: r.count) }
            let zeroLoops = bZero.loops.enumerated().map { idx, r in LoopInfo(kind: idx == 0 ? .outer : .hole, start: r.lowerBound, count: r.count) }
            drawLoop(vid.ctx, points: bDef.vertices.map { Vector2(x: Double($0.x), y: Double($0.y)) }, loops: defLoops, transform: mapL,
                     strokeColor: CGColor(red: 0.78, green: 0.18, blue: 0.32, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.52, blue: 0.62, alpha: 0.68), lineWidth: 2.3)
            drawLoop(vid.ctx, points: bZero.vertices.map { Vector2(x: Double($0.x), y: Double($0.y)) }, loops: zeroLoops, transform: mapR,
                     strokeColor: CGColor(red: 0.08, green: 0.45, blue: 0.72, alpha: 1),
                     fillColor: CGColor(red: 0.38, green: 0.80, blue: 0.96, alpha: 0.68), lineWidth: 2.3)
            let dDef = yDef0.map { ($0 - Double(bDef.areaCentroid.y)) * 1000.0 } ?? 0.0
            let dZero = yZero0.map { ($0 - Double(bZero.areaCentroid.y)) * 1000.0 } ?? 0.0
            drawLabel(vid.ctx, text: String(format: "QA8 Vertical Pinch | t=%.2fs | LEFT default mu=0.375 (drop=%+.1fmm) | RIGHT mu=0.0 (drop=%+.1fmm)",
                                            Double(f) / 60.0, dDef, dZero),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path)")
    }

    // 9. Over-inflation propagating hemispherical front (round & rabbit-cookie standard -> max, 3.0 s)
    do {
        let url = outDir.appendingPathComponent("qa9-overfill-front-60fps.mp4")
        let aR = try loadV2Asset("round")
        let aRC = try loadV2Asset("rabbit-cookie")
        let bR = SolverV3Balloon(id: 1, asset: aR, initialLinearScale: BalloonCalibration.lambdaStd)
        let bRC = SolverV3Balloon(id: 2, asset: aRC, initialLinearScale: BalloonCalibration.lambdaStd)
        bR.gravityAccel = 0.0; bR.neckSoftness = 80.0
        bRC.gravityAccel = 0.0; bRC.neckSoftness = 80.0
        bR.translate(by: SIMD2(-0.34 - bR.areaCentroid().x, 0.02 - bR.areaCentroid().y))
        bRC.translate(by: SIMD2(0.34 - bRC.areaCentroid().x, 0.02 - bRC.areaCentroid().y))
        let wR = SolverV3World(balloons: [bR])
        let wRC = SolverV3World(balloons: [bRC])
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let map: (Vector2) -> CGPoint = { p in CGPoint(x: 640.0 + CGFloat(p.x) * 840.0, y: 390.0 + CGFloat(p.y) * 840.0) }
        for f in 0..<180 {
            let u = f < 120 ? (Double(f) / 120.0) : max(0.0, 1.0 - Double(f - 120) / 60.0)
            bR.setInflationScale(BalloonCalibration.lambdaStd + u * (aR.lambdaMax * 0.96 - BalloonCalibration.lambdaStd))
            bRC.setInflationScale(BalloonCalibration.lambdaStd + u * (aRC.lambdaMax * 0.96 - BalloonCalibration.lambdaStd))
            wR.step(dt: dt, walls: [])
            wRC.step(dt: dt, walls: [])
            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            drawLoop(vid.ctx, points: p5ToVectors(bR.positions), loops: bR.loops, transform: map,
                     strokeColor: CGColor(red: 0.78, green: 0.18, blue: 0.34, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.56, blue: 0.66, alpha: 0.68), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bRC.positions), loops: bRC.loops, transform: map,
                     strokeColor: CGColor(red: 0.74, green: 0.50, blue: 0.05, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.85, blue: 0.38, alpha: 0.68), lineWidth: 2.3)
            drawLabel(vid.ctx, text: String(format: "QA9 Over-Inflation Hemispherical Front (round + rabbit-cookie) | t=%.2fs | progress=%.0f%%",
                                            Double(f) / 60.0, u * 100.0),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path)")
    }

    // 10. Unified Tube Ear Elongation (bunny + rabbit-cookie) & Squeeze-at-Max (round) (3.0 s)
    do {
        let url = outDir.appendingPathComponent("qa10-ears-and-maxsqueeze-60fps.mp4")
        let aB = try loadV2Asset("bunny")
        let aR = try loadV2Asset("round")
        let bB = SolverV3Balloon(id: 1, asset: aB, initialLinearScale: BalloonCalibration.lambdaStd)
        let bR = SolverV3Balloon(id: 2, asset: aR, initialLinearScale: BalloonCalibration.lambdaStd)
        bB.gravityAccel = 0.0; bB.neckSoftness = 70.0
        bR.gravityAccel = 0.0; bR.neckSoftness = 80.0
        let mMaxR = bR.referenceMoles().max
        bR.totalMoles = mMaxR; bR.gas.setTotalMoles(mMaxR)
        let wB = SolverV3World(balloons: [bB])
        let wR = SolverV3World(balloons: [bR])
        for _ in 0..<45 { wR.step(dt: dt, walls: []) }
        bB.translate(by: SIMD2(-0.36 - bB.areaCentroid().x, -0.02 - bB.areaCentroid().y))
        bR.translate(by: SIMD2(0.36 - bR.areaCentroid().x, 0.04 - bR.areaCentroid().y))
        let cB = bB.areaCentroid(), cR = bR.areaCentroid()
        let hwB = 0.5 * ((bB.positions.map(\.x).max() ?? 0) - (bB.positions.map(\.x).min() ?? 0))
        let hwR = 0.5 * ((bR.positions.map(\.x).max() ?? 0) - (bR.positions.map(\.x).min() ?? 0))

        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let map: (Vector2) -> CGPoint = { p in CGPoint(x: 640.0 + CGFloat(p.x) * 820.0, y: 370.0 + CGFloat(p.y) * 820.0) }
        for f in 0..<180 {
            let u = f < 100 ? min(1.0, Double(f) / 60.0) : max(0.0, 1.0 - Double(f - 100) / 50.0)
            let spanB = hwB * (1.0 - 0.32 * u)
            let spanR = hwR * (1.0 - 0.25 * u)
            let bWinL = RoundedRectSDF(rect: BoardRect(x: cB.x - spanB - 0.22, y: cB.y - 0.28, width: 0.22, height: 0.26), cornerRadius: 0.012)
            let bWinR = RoundedRectSDF(rect: BoardRect(x: cB.x + spanB, y: cB.y - 0.28, width: 0.22, height: 0.26), cornerRadius: 0.012)
            wB.step(dt: dt, walls: [.roundedRect(sdf: bWinL), .roundedRect(sdf: bWinR)])
            wR.step(dt: dt, walls: [WallObstacleV3.leftWall(x: cR.x - spanR), WallObstacleV3.rightWall(x: cR.x + spanR)])

            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            for wr in [bWinL.rect, bWinR.rect] {
                let p0 = map(Vector2(x: wr.minX, y: wr.minY)), p1 = map(Vector2(x: wr.maxX, y: wr.maxY))
                vid.ctx.setFillColor(CGColor(red: 0.25, green: 0.28, blue: 0.34, alpha: 0.35))
                vid.ctx.fill(CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y))
            }
            for wx in [cR.x - spanR, cR.x + spanR] {
                let p0 = map(Vector2(x: wx, y: -0.40)), p1 = map(Vector2(x: wx, y: 0.42))
                vid.ctx.setStrokeColor(CGColor(red: 0.20, green: 0.25, blue: 0.32, alpha: 0.8))
                vid.ctx.setLineWidth(2.5)
                vid.ctx.move(to: p0); vid.ctx.addLine(to: p1); vid.ctx.strokePath()
            }
            drawLoop(vid.ctx, points: p5ToVectors(bB.positions), loops: bB.loops, transform: map,
                     strokeColor: CGColor(red: 0.42, green: 0.20, blue: 0.78, alpha: 1),
                     fillColor: CGColor(red: 0.75, green: 0.56, blue: 0.99, alpha: 0.68), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bR.positions), loops: bR.loops, transform: map,
                     strokeColor: CGColor(red: 0.78, green: 0.18, blue: 0.34, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.52, blue: 0.62, alpha: 0.68), lineWidth: 2.3)
            drawLabel(vid.ctx, text: String(format: "QA10 LEFT: Bunny Ear Elongation | RIGHT: Round Squeeze-at-MAX | t=%.2fs", Double(f) / 60.0),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path)")
    }

    // 11. Deep bunny squeeze (Screenshots 1->2) + compressed sideways treble calm check (Screenshot 4) (3.0 s)
    do {
        let url = outDir.appendingPathComponent("qa11-deep-squeeze-and-treble-calm-60fps.mp4")
        let aB = try loadV2Asset("bunny")
        let aT = try loadV2Asset("treble")
        let bB = SolverV3Balloon(id: 1, asset: aB, initialLinearScale: BalloonCalibration.lambdaStd)
        let bT = SolverV3Balloon(id: 2, asset: aT, initialLinearScale: BalloonCalibration.lambdaStd)
        bB.gravityAccel = 4.2; bB.neckSoftness = 80.0
        bT.gravityAccel = 4.2; bT.neckSoftness = 60.0
        // Rotate bunny (neck pointing LEFT) and treble (sideways like Screenshot 4)
        for (b, ccw) in [(bB, false), (bT, true)] {
            let c0 = b.areaCentroid()
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - c0
                let rot = (ccw ? SIMD2<Double>(-r.y, r.x) : SIMD2<Double>(r.y, -r.x)) + c0
                b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
            }
            let minY0 = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
        }
        let maxYB = bB.positions.map(\.y).max() ?? 0.28
        let maxYT = bT.positions.map(\.y).max() ?? 0.28
        let wB = SolverV3World(balloons: [bB])
        let wT = SolverV3World(balloons: [bT])
        let floorW = WallObstacleV3.floor(y: 0.0)

        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let mapL: (Vector2) -> CGPoint = { p in CGPoint(x: 340.0 + CGFloat(p.x) * 860.0, y: 120.0 + CGFloat(p.y) * 860.0) }
        let mapR: (Vector2) -> CGPoint = { p in CGPoint(x: 960.0 + CGFloat(p.x) * 860.0, y: 120.0 + CGFloat(p.y) * 860.0) }
        for f in 0..<180 {
            let uB = min(1.0, Double(f) / 110.0)
            let wyB = (maxYB - 0.02) - (maxYB * 0.54) * uB
            let winB = RoundedRectSDF(rect: BoardRect(x: -0.05, y: wyB, width: 0.42, height: 0.40), cornerRadius: 0.018)
            wB.step(dt: dt, walls: [floorW, .roundedRect(sdf: winB)])

            let uT = min(1.0, Double(f) / 40.0)
            let wyT = (maxYT + 0.02) * (1.0 - uT) + (maxYT * 0.66) * uT
            let winT = RoundedRectSDF(rect: BoardRect(x: -0.34, y: wyT, width: 0.68, height: 0.40), cornerRadius: 0.016)
            wT.step(dt: dt, walls: [floorW, .roundedRect(sdf: winT)])

            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            for (wr, mapFn) in [(winB.rect, mapL), (winT.rect, mapR)] {
                let p0 = mapFn(Vector2(x: wr.minX, y: wr.minY)), p1 = mapFn(Vector2(x: wr.maxX, y: wr.maxY))
                vid.ctx.setFillColor(CGColor(red: 0.22, green: 0.24, blue: 0.28, alpha: 0.85))
                vid.ctx.fill(CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y))
            }
            vid.ctx.setStrokeColor(CGColor(red: 0.15, green: 0.18, blue: 0.22, alpha: 0.85))
            vid.ctx.setLineWidth(2.5)
            vid.ctx.move(to: CGPoint(x: 20, y: 120)); vid.ctx.addLine(to: CGPoint(x: CGFloat(vw - 20), y: 120)); vid.ctx.strokePath()

            drawLoop(vid.ctx, points: p5ToVectors(bB.positions), loops: bB.loops, transform: mapL,
                     strokeColor: CGColor(red: 0.14, green: 0.44, blue: 0.90, alpha: 1),
                     fillColor: CGColor(red: 0.44, green: 0.68, blue: 0.99, alpha: 0.72), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bT.positions), loops: bT.loops, transform: mapR,
                     strokeColor: CGColor(red: 0.84, green: 0.24, blue: 0.56, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.58, blue: 0.78, alpha: 0.72), lineWidth: 2.3)
            var tRms = 0.0
            for v in bT.velocities { tRms += v.x * v.x + v.y * v.y }
            tRms = sqrt(tRms / Double(max(1, bT.vertexCount)))
            drawLabel(vid.ctx, text: String(format: "QA11 LEFT: Bunny Deep Press (neck=%.0fmm) | RIGHT: Treble Stationary Calm (rms=%.4fm/s) | t=%.2fs",
                                            bB.currentNeckLength() * 1000.0, tRms, Double(f) / 60.0),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path)")
    }

    // 12. Donut single-stage compressed neck + Notes MAX/over-MAX sawtooth check (3.0 s)
    do {
        let url = outDir.appendingPathComponent("qa12-donut-neck-and-notes-max-60fps.mp4")
        let aD = try loadV2Asset("donut")
        let aN = try loadV2Asset("notes")
        let bD = SolverV3Balloon(id: 1, asset: aD, initialLinearScale: BalloonCalibration.lambdaStd)
        let bN = SolverV3Balloon(id: 2, asset: aN, initialLinearScale: BalloonCalibration.lambdaStd)
        bD.gravityAccel = 4.2; bD.neckSoftness = 80.0
        bN.gravityAccel = 0.0; bN.neckSoftness = 80.0
        // Rotate donut 90° so neck points LEFT (exact user screenshot orientation!)
        let cD0 = bD.areaCentroid()
        for i in 0..<bD.vertexCount {
            let r = bD.positions[i] - cD0
            let rot = SIMD2<Double>(r.y, -r.x) + cD0
            bD.positions[i] = rot; bD.xCur[i] = rot; bD.xTilde[i] = rot; bD.lastFittedGoal[i] = rot
        }
        let minYD = bD.positions.map(\.y).min() ?? 0.0
        bD.translate(by: SIMD2(-bD.areaCentroid().x, -minYD))
        let maxYD = bD.positions.map(\.y).max() ?? 0.33
        bN.translate(by: SIMD2(-bN.areaCentroid().x, -bN.areaCentroid().y))

        let wD = SolverV3World(balloons: [bD])
        let wN = SolverV3World(balloons: [bN])
        let floorW = WallObstacleV3.floor(y: 0.0)
        let mStdN = bN.referenceMoles().standard
        let mMaxN = bN.referenceMoles().max

        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let mapL: (Vector2) -> CGPoint = { p in CGPoint(x: 340.0 + CGFloat(p.x) * 820.0, y: 120.0 + CGFloat(p.y) * 820.0) }
        let mapR: (Vector2) -> CGPoint = { p in CGPoint(x: 960.0 + CGFloat(p.x) * 680.0, y: 360.0 + CGFloat(p.y) * 680.0) }
        for f in 0..<180 {
            let uD = min(1.0, Double(f) / 90.0)
            let wyD = (maxYD - 0.02) - (maxYD * 0.36) * uD
            let winD = RoundedRectSDF(rect: BoardRect(x: -0.08, y: wyD, width: 0.50, height: 0.40), cornerRadius: 0.018)
            wD.step(dt: dt, walls: [floorW, .roundedRect(sdf: winD)])

            let uN = min(1.0, Double(f) / 110.0)
            let targetM = mStdN + uN * (mMaxN * 1.15 - mStdN)
            bN.totalMoles = targetM
            bN.gas.setTotalMoles(targetM, aroundNode: 0)
            wN.step(dt: dt, walls: [])

            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            let p0 = mapL(Vector2(x: winD.rect.minX, y: winD.rect.minY))
            let p1 = mapL(Vector2(x: winD.rect.maxX, y: winD.rect.maxY))
            vid.ctx.setFillColor(CGColor(red: 0.22, green: 0.24, blue: 0.28, alpha: 0.85))
            vid.ctx.fill(CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y))
            vid.ctx.setStrokeColor(CGColor(red: 0.15, green: 0.18, blue: 0.22, alpha: 0.85))
            vid.ctx.setLineWidth(2.5)
            vid.ctx.move(to: CGPoint(x: 20, y: 120)); vid.ctx.addLine(to: CGPoint(x: 620, y: 120)); vid.ctx.strokePath()

            drawLoop(vid.ctx, points: p5ToVectors(bD.positions), loops: bD.loops, transform: mapL,
                     strokeColor: CGColor(red: 0.04, green: 0.52, blue: 0.72, alpha: 1),
                     fillColor: CGColor(red: 0.34, green: 0.84, blue: 0.96, alpha: 0.72), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bN.positions), loops: bN.loops, transform: mapR,
                     strokeColor: CGColor(red: 0.05, green: 0.56, blue: 0.56, alpha: 1),
                     fillColor: CGColor(red: 0.38, green: 0.86, blue: 0.84, alpha: 0.72), lineWidth: 2.3)
            drawLabel(vid.ctx, text: String(format: "QA12 LEFT: Donut Single-Stage Neck | RIGHT: Notes Std->1.15xMAX Smooth | t=%.2fs", Double(f) / 60.0),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path)")
    }

    // QA13: MAX Sideways Squeeze on Heart & Donut (Screenshots 3 & 4 — continuous onset + straight uncurled neck + zero shoulder kink)
    do {
        let url = outDir.appendingPathComponent("qa13-max-sideways-squeeze-60fps.mp4")
        let assetH = try loadV2Asset("heart")
        let assetD = try loadV2Asset("donut")
        func makeSidewaysMax(_ asset: BalloonMeshAssetV2, id: Int) -> (SolverV3Balloon, Double) {
            let b = SolverV3Balloon(id: id, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 4.2
            b.neckSoftness = 80.0
            let mMax = b.referenceMoles().max
            b.totalMoles = mMax
            b.gas.setTotalMoles(mMax)
            let c0 = b.areaCentroid()
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - c0
                let rot = SIMD2<Double>(-r.y, r.x) + c0
                b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
            }
            let wInit = SolverV3World(balloons: [b])
            for _ in 0..<45 { wInit.step(dt: dt, walls: []) }
            let minY0 = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
            let maxY0 = b.positions.map(\.y).max() ?? 0.38
            return (b, maxY0)
        }
        let (bH, maxYH) = makeSidewaysMax(assetH, id: 1)
        let (bD, maxYD) = makeSidewaysMax(assetD, id: 2)
        let wH = SolverV3World(balloons: [bH])
        let wD = SolverV3World(balloons: [bD])
        let floorW = WallObstacleV3.floor(y: 0.0)
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let mapL: (Vector2) -> CGPoint = { p in CGPoint(x: 310.0 + CGFloat(p.x) * 680.0, y: 120.0 + CGFloat(p.y) * 680.0) }
        let mapR: (Vector2) -> CGPoint = { p in CGPoint(x: 930.0 + CGFloat(p.x) * 680.0, y: 120.0 + CGFloat(p.y) * 680.0) }
        for f in 0..<180 {
            let u = min(1.0, Double(f) / 90.0)
            let wyH = (maxYH + 0.01) - (maxYH * 0.36) * u
            let wyD = (maxYD + 0.01) - (maxYD * 0.36) * u
            let winH = RoundedRectSDF(rect: BoardRect(x: -0.52, y: wyH, width: 0.62, height: 0.40), cornerRadius: 0.018)
            let winD = RoundedRectSDF(rect: BoardRect(x: -0.52, y: wyD, width: 0.62, height: 0.40), cornerRadius: 0.018)
            wH.step(dt: dt, walls: [floorW, .roundedRect(sdf: winH)])
            wD.step(dt: dt, walls: [floorW, .roundedRect(sdf: winD)])

            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            for (win, mp, xMinF, xMaxF) in [(winH, mapL, CGFloat(20), CGFloat(620)), (winD, mapR, CGFloat(660), CGFloat(1260))] {
                let p0 = mp(Vector2(x: win.rect.minX, y: win.rect.minY))
                let p1 = mp(Vector2(x: win.rect.maxX, y: win.rect.maxY))
                vid.ctx.setFillColor(CGColor(red: 0.22, green: 0.24, blue: 0.28, alpha: 0.85))
                vid.ctx.fill(CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y))
                vid.ctx.setStrokeColor(CGColor(red: 0.15, green: 0.18, blue: 0.22, alpha: 0.85))
                vid.ctx.setLineWidth(2.5)
                vid.ctx.move(to: CGPoint(x: xMinF, y: 120)); vid.ctx.addLine(to: CGPoint(x: xMaxF, y: 120)); vid.ctx.strokePath()
            }
            drawLoop(vid.ctx, points: p5ToVectors(bH.positions), loops: bH.loops, transform: mapL,
                     strokeColor: CGColor(red: 0.85, green: 0.24, blue: 0.34, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.54, blue: 0.58, alpha: 0.72), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bD.positions), loops: bD.loops, transform: mapR,
                     strokeColor: CGColor(red: 0.04, green: 0.52, blue: 0.72, alpha: 1),
                     fillColor: CGColor(red: 0.34, green: 0.84, blue: 0.96, alpha: 0.72), lineWidth: 2.3)
            drawLabel(vid.ctx, text: String(format: "QA13 MAX Sideways Squeeze | LEFT: Heart MAX | RIGHT: Donut MAX | t=%.2fs", Double(f) / 60.0),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 16, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print("  Wrote \(url.path)")
    }

    // QA14: Extreme Deep Flat Crush (Screenshots 1-4 repro: 58-66% vertical crush on Donut MAX + Round under wide window)
    do {
        let url = outDir.appendingPathComponent("qa14-deep-flat-crush-60fps.mp4")
        let assetD = try loadV2Asset("donut")
        let assetR = try loadV2Asset("round")
        func makeLeftNeck(_ asset: BalloonMeshAssetV2, id: Int, toMax: Bool) -> (SolverV3Balloon, Double) {
            let b = SolverV3Balloon(id: id, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 4.2
            b.neckSoftness = 80.0
            if toMax {
                let mMax = b.referenceMoles().max
                b.totalMoles = mMax
                b.gas.setTotalMoles(mMax)
            }
            let c0 = b.areaCentroid()
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - c0
                let rot = SIMD2<Double>(r.y, -r.x) + c0 // neck pointing LEFT (-x)
                b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
            }
            let wInit = SolverV3World(balloons: [b])
            for _ in 0..<45 { wInit.step(dt: dt, walls: []) }
            let minY0 = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
            let maxY0 = b.positions.map(\.y).max() ?? 0.36
            return (b, maxY0)
        }
        let (bD, maxYD) = makeLeftNeck(assetD, id: 1, toMax: true)
        let (bR, maxYR) = makeLeftNeck(assetR, id: 2, toMax: true)
        let wD = SolverV3World(balloons: [bD])
        let wR = SolverV3World(balloons: [bR])
        let floorW = WallObstacleV3.floor(y: 0.0)
        let rightBlock = WallObstacleV3.rightWall(x: 0.24)
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let mapL: (Vector2) -> CGPoint = { p in CGPoint(x: 360.0 + CGFloat(p.x) * 680.0, y: 120.0 + CGFloat(p.y) * 680.0) }
        let mapR: (Vector2) -> CGPoint = { p in CGPoint(x: 960.0 + CGFloat(p.x) * 680.0, y: 120.0 + CGFloat(p.y) * 680.0) }
        var rmsD = 0.0, rmsR = 0.0, maxVD = 0.0, maxVR = 0.0
        for f in 0..<210 {
            let u = min(1.0, Double(f) / 90.0)
            // Donut MAX crushed 56% vertically with window edge ending near shoulder + neighbor wall on right (Screenshots 1 & 2)
            let wyD = (maxYD + 0.01) - (maxYD * 0.56) * u
            let winD = RoundedRectSDF(rect: BoardRect(x: -0.14, y: wyD, width: 0.60, height: 0.40), cornerRadius: 0.018)
            wD.step(dt: dt, walls: [floorW, rightBlock, .roundedRect(sdf: winD)])

            // Round MAX crushed 68% vertically under a WIDE horizontal window covering whole body+shoulder (Screenshots 3 & 4)
            let wyR = (maxYR + 0.01) - (maxYR * 0.68) * u
            let winR = RoundedRectSDF(rect: BoardRect(x: -0.60, y: wyR, width: 1.20, height: 0.40), cornerRadius: 0.018)
            wR.step(dt: dt, walls: [floorW, .roundedRect(sdf: winR)])

            func velStats(_ b: SolverV3Balloon) -> (rms: Double, maxV: Double, maxVI: Int) {
                var s2 = 0.0, mv = 0.0, mvi = 0
                for (idx, v) in b.velocities.enumerated() {
                    let v2 = v.x * v.x + v.y * v.y
                    s2 += v2
                    let sp = sqrt(v2)
                    if sp > mv { mv = sp; mvi = idx }
                }
                return (sqrt(s2 / Double(max(1, b.vertexCount))), mv, mvi)
            }
            let stD = velStats(bD), stR = velStats(bR)
            if f >= 140 {
                rmsD = max(rmsD, stD.rms); maxVD = max(maxVD, stD.maxV)
                rmsR = max(rmsR, stR.rms); maxVR = max(maxVR, stR.maxV)
            }
            if f % 30 == 0 || f == 150 || f == 180 || f == 209 {
                print(String(format: "  [QA14 f=%3d] D: load=%.2f fit=%.1fdeg rms=%.4f maxV=%.3f(@%d) | R: load=%.2f fit=%.1fdeg rms=%.4f maxV=%.3f(@%d)",
                             f, bD.neckCompressionLoad, bD.lastFitAngle * 180.0 / .pi, stD.rms, stD.maxV, stD.maxVI,
                             bR.neckCompressionLoad, bR.lastFitAngle * 180.0 / .pi, stR.rms, stR.maxV, stR.maxVI))
            }

            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            for (win, mp, xMinF, xMaxF) in [(winD, mapL, CGFloat(20), CGFloat(620)), (winR, mapR, CGFloat(660), CGFloat(1260))] {
                let p0 = mp(Vector2(x: win.rect.minX, y: win.rect.minY))
                let p1 = mp(Vector2(x: win.rect.maxX, y: win.rect.maxY))
                vid.ctx.setFillColor(CGColor(red: 0.22, green: 0.24, blue: 0.28, alpha: 0.85))
                vid.ctx.fill(CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y))
                vid.ctx.setStrokeColor(CGColor(red: 0.15, green: 0.18, blue: 0.22, alpha: 0.85))
                vid.ctx.setLineWidth(2.5)
                vid.ctx.move(to: CGPoint(x: xMinF, y: 120)); vid.ctx.addLine(to: CGPoint(x: xMaxF, y: 120)); vid.ctx.strokePath()
            }
            drawLoop(vid.ctx, points: p5ToVectors(bD.positions), loops: bD.loops, transform: mapL,
                     strokeColor: CGColor(red: 0.62, green: 0.26, blue: 0.84, alpha: 1),
                     fillColor: CGColor(red: 0.82, green: 0.54, blue: 0.98, alpha: 0.72), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bR.positions), loops: bR.loops, transform: mapR,
                     strokeColor: CGColor(red: 0.88, green: 0.28, blue: 0.56, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.54, blue: 0.76, alpha: 0.72), lineWidth: 2.3)
            drawLabel(vid.ctx, text: String(format: "QA14 Deep Crush | L: Donut MAX (rms=%.4f) | R: Round MAX wide-win (rms=%.4f) | t=%.2fs", stD.rms, stR.rms, Double(f) / 60.0),
                      at: CGPoint(x: 24, y: CGFloat(vh - 34)), fontSize: 15, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print(String(format: "  Wrote %@ (steady D: rms=%.4f maxV=%.3f | R: rms=%.4f maxV=%.3f)", url.path, rmsD, maxVD, rmsR, maxVR))
    }

    // 15. Same-material over-MAX neck expansion (1x -> 8x MAX) & sideways bunny+notes corner calm (3.5 s)
    do {
        let url = outDir.appendingPathComponent("qa15-neck-overmax-and-bunny-calm-60fps.mp4")
        let assetR = try loadV2Asset("round")
        let assetB = try loadV2Asset("bunny")
        let assetN = try loadV2Asset("notes")

        let bR = SolverV3Balloon(id: 1, asset: assetR, initialLinearScale: BalloonCalibration.lambdaStd)
        bR.gravityAccel = 0.0; bR.neckSoftness = 80.0
        let mMaxR = bR.referenceMoles().max
        bR.totalMoles = mMaxR; bR.gas.setTotalMoles(mMaxR)
        let wR = SolverV3World(balloons: [bR])
        for _ in 0..<40 { wR.step(dt: dt, walls: []) }
        bR.translate(by: SIMD2(-bR.areaCentroid().x, -bR.areaCentroid().y))

        let bB = SolverV3Balloon(id: 2, asset: assetB, initialLinearScale: BalloonCalibration.lambdaStd)
        bB.gravityAccel = 4.2; bB.neckSoftness = 80.0
        let cB0 = bB.areaCentroid()
        for i in 0..<bB.vertexCount {
            let r = bB.positions[i] - cB0
            let rot = SIMD2<Double>(r.y, -r.x) + cB0
            bB.positions[i] = rot; bB.xCur[i] = rot; bB.xTilde[i] = rot; bB.lastFittedGoal[i] = rot
        }
        let minYB = bB.positions.map(\.y).min() ?? 0.0
        bB.translate(by: SIMD2(-bB.areaCentroid().x, -minYB))
        let maxYB = bB.positions.map(\.y).max() ?? 0.28

        let bN = SolverV3Balloon(id: 3, asset: assetN, initialLinearScale: BalloonCalibration.lambdaStd)
        bN.gravityAccel = 4.2; bN.neckSoftness = 80.0
        let minYN = bN.positions.map(\.y).min() ?? 0.0
        bN.translate(by: SIMD2(0.34 - bN.areaCentroid().x, -minYN))
        let maxYN = bN.positions.map(\.y).max() ?? 0.42
        let rightX = (bN.positions.map(\.x).max() ?? 0.50) + 0.01
        let wBN = SolverV3World(balloons: [bB, bN])
        let floorW = WallObstacleV3.floor(y: 0.0)
        let rightW = WallObstacleV3.rightWall(x: rightX)
        let bx0 = bB.areaCentroid().x
        let startY = max(maxYB, maxYN) + 0.01
        let targetY = maxYB * 0.56

        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let mapL: (Vector2) -> CGPoint = { p in CGPoint(x: 310.0 + CGFloat(p.x) * 620.0, y: 360.0 + CGFloat(p.y) * 620.0) }
        let mapR: (Vector2) -> CGPoint = { p in CGPoint(x: 840.0 + CGFloat(p.x) * 620.0, y: 120.0 + CGFloat(p.y) * 620.0) }
        var rmsB = 0.0, rmsN = 0.0
        for f in 0..<240 {
            let uOver = min(1.0, Double(f) / 160.0)
            let mult = 1.0 + 7.0 * uOver // 1x MAX -> 8x MAX
            bR.totalMoles = mMaxR * mult
            bR.gas.setTotalMoles(bR.totalMoles)
            wR.step(dt: dt, walls: [])

            let uPress = min(1.0, Double(f) / 100.0)
            let wy = startY * (1.0 - uPress) + targetY * uPress
            let winBN = RoundedRectSDF(rect: BoardRect(x: -0.45, y: wy, width: rightX + 0.36, height: 0.40), cornerRadius: 0.018)
            wBN.step(dt: dt, walls: [floorW, rightW, .roundedRect(sdf: winBN)])

            var sB = 0.0, sN = 0.0
            for v in bB.velocities { sB += v.x * v.x + v.y * v.y }
            for v in bN.velocities { sN += v.x * v.x + v.y * v.y }
            let curRmsB = sqrt(sB / Double(max(1, bB.vertexCount)))
            let curRmsN = sqrt(sN / Double(max(1, bN.vertexCount)))
            if f >= 180 { rmsB = max(rmsB, curRmsB); rmsN = max(rmsN, curRmsN) }

            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))

            // Right panel window + floor + right wall
            let wp0 = mapR(Vector2(x: winBN.rect.minX, y: winBN.rect.minY))
            let wp1 = mapR(Vector2(x: winBN.rect.maxX, y: winBN.rect.maxY))
            vid.ctx.setFillColor(CGColor(red: 0.22, green: 0.24, blue: 0.28, alpha: 0.85))
            vid.ctx.fill(CGRect(x: wp0.x, y: wp0.y, width: wp1.x - wp0.x, height: wp1.y - wp0.y))
            vid.ctx.setStrokeColor(CGColor(red: 0.15, green: 0.18, blue: 0.22, alpha: 0.85))
            vid.ctx.setLineWidth(2.5)
            vid.ctx.move(to: CGPoint(x: 620, y: 120)); vid.ctx.addLine(to: mapR(Vector2(x: rightX, y: 0.0))); vid.ctx.strokePath()
            vid.ctx.move(to: mapR(Vector2(x: rightX, y: 0.0))); vid.ctx.addLine(to: mapR(Vector2(x: rightX, y: 0.70))); vid.ctx.strokePath()

            drawLoop(vid.ctx, points: p5ToVectors(bR.positions), loops: bR.loops, transform: mapL,
                     strokeColor: CGColor(red: 0.82, green: 0.22, blue: 0.44, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.56, blue: 0.70, alpha: 0.72), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bB.positions), loops: bB.loops, transform: mapR,
                     strokeColor: CGColor(red: 0.08, green: 0.58, blue: 0.68, alpha: 1),
                     fillColor: CGColor(red: 0.28, green: 0.92, blue: 0.96, alpha: 0.72), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bN.positions), loops: bN.loops, transform: mapR,
                     strokeColor: CGColor(red: 0.85, green: 0.26, blue: 0.26, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.54, blue: 0.52, alpha: 0.72), lineWidth: 2.3)
            let sR = bR.loops[0].start, cR = bR.loops[0].count
            let wR10 = simd_length(bR.positions[sR + 10] - bR.positions[sR + cR - 11]) * 1000.0
            drawLabel(vid.ctx, text: String(format: "QA15 L: Round %.1fxMAX (len=%.0fmm w10=%.0fmm) | R: Bunny+Notes Corner (dx=%+.0fmm rms=%.3f/%.3f)",
                                            mult, bR.currentNeckLength() * 1000.0, wR10, (bB.areaCentroid().x - bx0) * 1000.0, curRmsB, curRmsN),
                      at: CGPoint(x: 20, y: CGFloat(vh - 34)), fontSize: 14, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print(String(format: "  Wrote %@ (steady bunnyRms=%.4f notesRms=%.4f)", url.path, rmsB, rmsN))
    }

    // QA16: Left = Round mouse drag + sudden stop; Right = Pink Donut pressed deeply onto Cyan Bunny on floor
    do {
        let aR = try loadV2Asset("round")
        let aD = try loadV2Asset("donut")
        let aB = try loadV2Asset("bunny")

        func makeWeights(_ body: SolverV3Balloon, _ pt: SIMD2<Double>) -> [Double] {
            let n = body.vertexCount
            let oc = body.loops.first?.count ?? n
            let rEq = max(sqrt(max(body.lastArea, body.restNetArea) / Double.pi), 1e-3)
            let sigma = max(0.30 * rEq, 1e-3)
            var w = [Double](repeating: 0.0, count: n)
            var wSum = 0.0
            for i in 0..<oc {
                let d = simd_length(body.positions[i] - pt)
                let v = exp(-0.5 * (d * d) / (sigma * sigma)) * body.dualRestLength[i]
                w[i] = v; wSum += v
            }
            if wSum > 1e-18 { for i in 0..<oc { w[i] /= wSum } }
            return w
        }

        let bR = SolverV3Balloon(id: 1, asset: aR, initialLinearScale: BalloonCalibration.lambdaStd)
        bR.gravityAccel = 4.2; bR.neckSoftness = 80.0
        let wL = SolverV3World(balloons: [bR])
        let rStart = bR.areaCentroid() + SIMD2<Double>(0.05, 0.04)
        bR.grabSpringActive = true
        bR.grabSpringWeights = makeWeights(bR, rStart)

        let bB = SolverV3Balloon(id: 1, asset: aB, initialLinearScale: BalloonCalibration.lambdaStd)
        let bD = SolverV3Balloon(id: 2, asset: aD, initialLinearScale: BalloonCalibration.lambdaStd)
        bB.gravityAccel = 4.2; bB.neckSoftness = 80.0
        bD.gravityAccel = 4.2; bD.neckSoftness = 80.0
        let cB0 = bB.areaCentroid()
        for i in 0..<bB.vertexCount {
            let r = bB.positions[i] - cB0
            let rot = SIMD2<Double>(r.y, -r.x) + cB0
            bB.positions[i] = rot; bB.xCur[i] = rot; bB.xTilde[i] = rot; bB.lastFittedGoal[i] = rot
        }
        let cD0 = bD.areaCentroid()
        for i in 0..<bD.vertexCount {
            let r = bD.positions[i] - cD0
            let rot = SIMD2<Double>(-r.y, r.x) + cD0
            bD.positions[i] = rot; bD.xCur[i] = rot; bD.xTilde[i] = rot; bD.lastFittedGoal[i] = rot
        }
        bB.translate(by: SIMD2(-bB.areaCentroid().x, -(bB.positions.map(\.y).min() ?? 0.0)))
        let bTopY = bB.positions.map(\.y).max() ?? 0.28
        let dMinY = bD.positions.map(\.y).min() ?? -0.18
        bD.translate(by: SIMD2(-bD.areaCentroid().x, bTopY - dMinY + 0.01))
        let dTopY = bD.positions.map(\.y).max() ?? 0.65
        let dStart = bD.areaCentroid()
        bD.grabSpringActive = true
        bD.grabSpringWeights = makeWeights(bD, dStart)
        let floorW = WallObstacleV3.floor(y: 0.0)
        let wR = SolverV3World(balloons: [bB, bD])

        let url = outDir.appendingPathComponent("qa16-drag-and-multiballoon-seam-60fps.mp4")
        let vid = try P5Video(width: vw, height: vh, fps: 60, url: url)
        let mapL: (Vector2) -> CGPoint = { v in CGPoint(x: 170.0 + v.x * 580.0, y: 260.0 + v.y * 580.0) }
        let mapR: (Vector2) -> CGPoint = { v in CGPoint(x: 940.0 + v.x * 780.0, y: 120.0 + v.y * 780.0) }

        var rmsD = 0.0, rmsB = 0.0
        for f in 0..<210 {
            let uL = min(1.0, Double(f) / 60.0)
            bR.grabSpringTarget = SIMD2<Double>(rStart.x + 0.42 * uL, rStart.y + 0.14 * sin(uL * Double.pi))
            wL.step(dt: dt, walls: [])

            let uR = min(1.0, Double(f) / 70.0)
            let wy = (dTopY + 0.01) - 0.22 * uR
            let topWin = RoundedRectSDF(rect: BoardRect(x: -0.50, y: wy, width: 1.00, height: 0.30), cornerRadius: 0.018)
            bD.grabSpringTarget = SIMD2<Double>(dStart.x, dStart.y - 0.14 * uR)
            wR.step(dt: dt, walls: [floorW, .roundedRect(sdf: topWin)])

            var sD = 0.0, sB = 0.0
            for v in bD.velocities { sD += v.x * v.x + v.y * v.y }
            for v in bB.velocities { sB += v.x * v.x + v.y * v.y }
            let cD = sqrt(sD / Double(max(1, bD.vertexCount)))
            let cB = sqrt(sB / Double(max(1, bB.vertexCount)))
            if f >= 140 { rmsD = max(rmsD, cD); rmsB = max(rmsB, cB) }

            vid.ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
            vid.ctx.fill(CGRect(x: 0, y: 0, width: vw, height: vh))
            vid.ctx.setStrokeColor(CGColor(red: 0.15, green: 0.18, blue: 0.22, alpha: 0.85))
            vid.ctx.setLineWidth(2.5)
            vid.ctx.move(to: CGPoint(x: 640, y: 120)); vid.ctx.addLine(to: CGPoint(x: 1240, y: 120)); vid.ctx.strokePath()

            drawLoop(vid.ctx, points: p5ToVectors(bR.positions), loops: bR.loops, transform: mapL,
                     strokeColor: CGColor(red: 0.82, green: 0.22, blue: 0.44, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.56, blue: 0.70, alpha: 0.72), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bB.positions), loops: bB.loops, transform: mapR,
                     strokeColor: CGColor(red: 0.08, green: 0.58, blue: 0.68, alpha: 1),
                     fillColor: CGColor(red: 0.28, green: 0.92, blue: 0.96, alpha: 0.72), lineWidth: 2.3)
            drawLoop(vid.ctx, points: p5ToVectors(bD.positions), loops: bD.loops, transform: mapR,
                     strokeColor: CGColor(red: 0.82, green: 0.22, blue: 0.44, alpha: 1),
                     fillColor: CGColor(red: 0.99, green: 0.56, blue: 0.70, alpha: 0.72), lineWidth: 2.3)
            drawLabel(vid.ctx, text: String(format: "QA16 L: Mouse Drag+Hold | R: Donut-on-Bunny Deep Press (rms=%.3f/%.3f)", cD, cB),
                      at: CGPoint(x: 20, y: CGFloat(vh - 34)), fontSize: 14, color: CGColor(red: 0.1, green: 0.12, blue: 0.18, alpha: 1))
            try vid.push()
        }
        try vid.finish()
        print(String(format: "  Wrote %@ (steady rmsD=%.4f rmsB=%.4f)", url.path, rmsD, rmsB))
    }
    print("QA verification MP4s complete.")
}
