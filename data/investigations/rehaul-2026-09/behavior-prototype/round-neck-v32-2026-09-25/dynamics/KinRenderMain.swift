import AppKit
import CoreText
import CryptoKit
import Metal
import simd
import BalloonCore
import ImageIO
import UniformTypeIdentifiers

// RN3-2026-09-25 (copy of round-neck-v2-2026-09-25/dynamics/KinRenderMain.swift; change: optional per-frame panel labels
// `labels` in the manifest, written by scripts/kinematic_v3.py). RN2-2026-09-25 kinematic timing preview driver. The helpers below (argument, fail, ShapeTables, FrameSink, loadAssets,
// palette, wrap) are copied verbatim from round-neck-2026-09-25/dynamics/RNRenderMain.swift (itself a copy of the
// preview-2026-09-25 driver); compiled with the unmodified BalloonSpace target sources against BalloonCore and
// BalloonMeshKit built from Sources/, so every frame comes from the product `BalloonRenderer.render(texture:)` offscreen
// path (no window, no screen capture). Input: kin.json + kin.bin of scripts/kinematic_v2.py (boundary positions only,
// keyframe interpolation with separate neck and body progress; NOT a physics run). Output: the MP4 and, with --stills DIR,
// one PNG per manifest still frame.
//   kin --assets DIR --kin STEM --out FILE.mp4 [--width W] [--stills DIR]

func argument(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

/// Geometry tables of one asset for the 2.x snapshot derivation.
struct ShapeTables {
    let asset: BalloonMeshAsset
    /// Per region (chambers then throats): vertex IDs, boundary edges (i, next i) inside the region, rest perimeter,
    /// deflated and standard area.
    let regionVertices: [[Int]]
    let regionEdges: [[(Int, Int)]]
    let restPerimeter: [Double]
    let deflatedArea: [Double]
    let standardArea: [Double]
    let loopSizes: [Int]
    /// Number of chambers (regions after them are throats) and the chamber whose shape each throat takes.
    let chamberCount: Int
    let throatChamber: [Int]
    /// Ring neighbours of every vertex.
    let next: [Int]
    let previous: [Int]
    /// Vertices of a throat that no chamber holds (the corners a throat shares with a chamber are chamber vertices).
    let throatInterior: Set<Int>
    /// 1.x neck_main midline (scripts/dev/neck_main.swift `neckGeometry`): station j is the pair (lipA - j, lipB + j) of the
    /// outer loop; body-scale fit vertices are the outer loop without stations 0 to `neckWindow`; the standard keyframe.
    static let neckWindow = 12
    let outerCount: Int
    let lips: (Int, Int)
    let bodyFit: [Int]
    let standardPoints: [SIMD2<Double>]
    /// Mid-neck station: halfway (rounded up) between the root station 2 and the first station whose standard-keyframe width
    /// is twice the root width (round 5, notes 3).
    var midStation = 5

    init(asset: BalloonMeshAsset) {
        self.asset = asset
        var next = [Int](repeating: 0, count: asset.vertexCount), previous = next
        for loop in asset.loops {
            for k in 0..<loop.count {
                next[loop.start + k] = loop.start + (k + 1) % loop.count
                previous[loop.start + k] = loop.start + (k + loop.count - 1) % loop.count
            }
        }
        let std = asset.keyframes.standard
        var vertices: [[Int]] = [], edges: [[(Int, Int)]] = [], rest: [Double] = [], defl: [Double] = [], stdArea: [Double] = []
        let regions: [([Int], Double, Bool)] = asset.chambers.map { ($0.vertexIDs, $0.lambdaStd, false) }
            + asset.throats.map { ($0.vertexIDs, $0.lambdaStd, true) }
        for (ids, lambdaStd, isThroat) in regions {
            let set = Set(ids)
            let e = ids.filter { set.contains(next[$0]) }.map { ($0, next[$0]) }
            let perimeter = e.reduce(0.0) { $0 + std[$1.0].distance(to: std[$1.1]) }
            let area = ShapeTables.area(ids, std.map { SIMD2(Float($0.x), Float($0.y)) })
            vertices.append(ids)
            edges.append(e)
            rest.append(isThroat ? e.reduce(0.0) { $0 + asset.unstretchedEdgeLength[$1.0] } : perimeter / max(lambdaStd, 1e-9))
            stdArea.append(area)
            defl.append(area / (lambdaStd * lambdaStd))
        }
        chamberCount = asset.chambers.count
        throatChamber = asset.throats.map { throat in
            if let name = throat.neighbors.first, let k = asset.chambers.firstIndex(where: { $0.name == name }) { return k }
            return asset.chambers.firstIndex { !Set($0.vertexIDs).isDisjoint(with: throat.vertexIDs) } ?? 0
        }
        let chamberVertices = Set(asset.chambers.flatMap(\.vertexIDs))
        throatInterior = Set(asset.throats.flatMap(\.vertexIDs)).subtracting(chamberVertices)
        self.next = next
        self.previous = previous
        regionVertices = vertices
        regionEdges = edges
        restPerimeter = rest
        deflatedArea = defl
        standardArea = stdArea
        loopSizes = asset.loops.map(\.count)
        let outer = asset.loops.first { $0.kind == .outer } ?? asset.loops[0]
        outerCount = outer.count
        lips = (asset.nozzle.lips[0], asset.nozzle.lips[1])
        var excluded = Set<Int>()
        for j in 0...ShapeTables.neckWindow {
            excluded.insert(((asset.nozzle.lips[0] - j) % outer.count + outer.count) % outer.count)
            excluded.insert((asset.nozzle.lips[1] + j) % outer.count)
        }
        bodyFit = (0..<outer.count).filter { !excluded.contains($0) }
        standardPoints = std.map { SIMD2($0.x, $0.y) }
        let n = outer.count, l0 = asset.nozzle.lips[0], l1 = asset.nozzle.lips[1]
        let points = standardPoints
        func width(_ j: Int) -> Double { simd_distance(points[((l0 - j) % n + n) % n], points[(l1 + j) % n]) }
        let shoulder = (3...12).first { width($0) >= 2.0 * width(2) } ?? 8
        midStation = (2 + shoulder + 1) / 2
    }

    /// neck_main reading of points `p`: C8 (lip midpoint to station 8 along the station midpoints), station widths
    /// W2 (root), W5, W8, and the body scale s of the best similarity from the standard keyframe to `p` on `bodyFit`.
    func neck(_ p: [SIMD2<Double>]) -> (c8: Double, w2: Double, wMid: Double, w8: Double, scale: Double) {
        let n = outerCount
        func station(_ j: Int) -> (Int, Int) { (((lips.0 - j) % n + n) % n, (lips.1 + j) % n) }
        func mid(_ j: Int) -> SIMD2<Double> { let s = station(j); return (p[s.0] + p[s.1]) * 0.5 }
        func width(_ j: Int) -> Double { let s = station(j); return simd_distance(p[s.0], p[s.1]) }
        var run = 0.0
        var previous = mid(0)
        for j in 1...8 { let m = mid(j); run += simd_distance(previous, m); previous = m }
        var ca = SIMD2<Double>(0, 0), cb = SIMD2<Double>(0, 0)
        for i in bodyFit { ca += standardPoints[i]; cb += p[i] }
        ca /= Double(bodyFit.count); cb /= Double(bodyFit.count)
        // |k| of the complex least-squares k = <za, zb> / <za, za> (Umeyama similarity scale).
        var re = 0.0, im = 0.0, norm = 0.0
        for i in bodyFit {
            let a = standardPoints[i] - ca, b = p[i] - cb
            re += a.x * b.x + a.y * b.y
            im += a.x * b.y - a.y * b.x
            norm += a.x * a.x + a.y * a.y
        }
        return (run, width(2), width(midStation), width(8), (re * re + im * im).squareRoot() / norm)
    }

    /// C8 of the standard keyframe.
    var standardC8: Double { neck(standardPoints).c8 }

    static func area(_ ids: [Int], _ p: [SIMD2<Float>]) -> Double {
        var s = 0.0
        for k in ids.indices {
            let a = p[ids[k]], b = p[ids[(k + 1) % ids.count]]
            s += Double(a.x) * Double(b.y) - Double(b.x) * Double(a.y)
        }
        return abs(0.5 * s)
    }

    /// Per-region lambda and region shape of boundary positions `p`.
    func regionState(_ p: [SIMD2<Float>]) -> (lambda: [Float], shape: [Float]) {
        var lambda: [Float] = [], shape: [Float] = []
        for r in regionVertices.indices {
            let perimeter = regionEdges[r].reduce(0.0) { $0 + Double(simd_distance(p[$1.0], p[$1.1])) }
            lambda.append(Float(min(restPerimeter[r] > 0 ? perimeter / restPerimeter[r] : 1.0, asset.lambdaMax)))
            // A throat takes the shape of its neighbour chamber: its own polygon area has a span of only about a quarter of
            // A_std below the standard state, so ordinary neck deformation saturated it toward -1 and switched on the
            // product's deflated render smoothing (A7) on standard balloons (review round 2, V3).
            if r >= chamberCount { continue }
            let a = ShapeTables.area(regionVertices[r], p)
            let ad = deflatedArea[r], astd = standardArea[r], amax = ad * asset.lambdaMax * asset.lambdaMax
            let s = a <= astd ? max(-1.0, (a - ad) / max(astd - ad, 1e-12) - 1.0) : min(1.0, (a - astd) / max(amax - astd, 1e-12))
            shape.append(Float(s))
        }
        for chamber in throatChamber { shape.append(shape[chamber]) }
        return (lambda, shape)
    }

    /// Per-vertex lambda as 1.x `SoftBalloon.lambdaPerVertex`: the region value (chambers first, throats override), then
    /// every corner a throat shares with a chamber takes the chamber lambda and the next two throat vertices on each side
    /// blend linearly toward the throat lambda.
    func vertexLambda(_ regionLambda: [Float]) -> [Float] {
        var out = [Float](repeating: 1, count: asset.vertexCount)
        for r in regionVertices.indices { for v in regionVertices[r] { out[v] = regionLambda[r] } }
        for t in chamberCount..<regionVertices.count {
            let ids = Set(regionVertices[t])
            for v in regionVertices[t] {
                for c in 0..<chamberCount where regionVertices[c].contains(v) {
                    let lamC = regionLambda[c], lamT = regionLambda[t]
                    out[v] = lamC
                    var forward = v, backward = v
                    for step in 1...2 {
                        let w = Float(step) / 3.0
                        forward = next[forward]
                        backward = previous[backward]
                        for u in [forward, backward] where ids.contains(u) && throatInterior.contains(u) { out[u] = lamC * (1 - w) + lamT * w }
                    }
                }
            }
        }
        return out
    }

    /// The throat lambda a 1.x per-vertex field implies: each throat-interior vertex is lamC (1 - w) + lamT w, with lamC
    /// and w taken from this derivation (chamber lambdas agree with 1.x within the check tolerance), solved for lamT and
    /// averaged over the throat. One value per throat.
    func impliedThroatLambda(derived regionLambda: [Float], vertexLambda1x: [Float]) -> [Float] {
        var out: [Float] = []
        for t in chamberCount..<regionVertices.count {
            var zero = regionLambda, one = regionLambda
            zero[t] = 0
            one[t] = 1
            let base = vertexLambda(zero), unit = vertexLambda(one)
            var sum: Float = 0, count: Float = 0
            for u in regionVertices[t] where throatInterior.contains(u) {
                let w = unit[u] - base[u]
                guard w > 0.2 else { continue }
                sum += (min(vertexLambda1x[u], Float(asset.lambdaMax)) - base[u]) / w
                count += 1
            }
            out.append(count > 0 ? sum / count : .nan)
        }
        return out
    }

    func snapshot(id: Int, positions p: [SIMD2<Float>], color: BalloonColor, grabbed: Bool) -> BalloonSnapshot {
        let state = regionState(p)
        let knotA = asset.nozzle.knot[0], knotB = asset.nozzle.knot[1], lipA = asset.nozzle.lips[0], lipB = asset.nozzle.lips[1]
        let knotMid = (p[knotA] + p[knotB]) * 0.5, lipMid = (p[lipA] + p[lipB]) * 0.5
        let d = lipMid - knotMid
        let axis = simd_length(d) > 1e-9 ? d / simd_length(d) : SIMD2<Float>(0, -1)
        var c = SIMD2<Float>(0, 0)
        for q in p { c += q }
        c /= Float(p.count)
        return BalloonSnapshot(
            id: BalloonID(id), shape: BalloonShape(rawValue: asset.shape) ?? .round, color: color, layer: .normal,
            vertices: p, loopSizes: loopSizes, lambdaPerVertex: vertexLambda(state.lambda), regionShape: state.shape,
            nozzle: NozzleSnapshot(base: knotMid, axis: axis, isTied: true, lipWidth: simd_distance(p[lipA], p[lipB])),
            contactNormals: [], isSelected: false, isGrabbed: grabbed, isPinned: false, isAutoInflating: false,
            pressureDeltaPa: 0, totalMoles: 0, fillRatio: 0, dominantSpecies: .air, centroid: c)
    }
}

/// Offscreen product renderer plus backdrop, overlays and the ffmpeg pipe.
final class FrameSink {
    let renderer: BalloonRenderer
    let texture: MTLTexture
    let width: Int, height: Int
    let camera: [Double]
    let ground: Double?
    let walls: [[[Double]]]
    let context: CGContext
    let process: Process
    let pipe: Pipe
    var raw: [UInt8]

    init(assets: [BalloonMeshAsset], width: Int, camera requested: [Double], ground: Double?, walls: [[[Double]]], output: String) {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else { fail("no Metal device") }
        for asset in assets { renderer.register(asset: asset) }
        self.renderer = renderer
        self.width = width
        // Even height from the camera aspect; the camera height follows the rounded pixel height (square pixels).
        let h = Int((Double(width) * requested[3] / requested[2] / 2.0).rounded()) * 2
        height = h
        camera = [requested[0], requested[1], requested[2], requested[2] * Double(h) / Double(width)]
        self.ground = ground
        self.walls = walls
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: h, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { fail("no texture") }
        self.texture = texture
        raw = [UInt8](repeating: 0, count: width * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { fail("no context") }
        self.context = context
        process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        process.arguments = ["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(width)x\(h)", "-r", "60",
                             "-i", "-", "-c:v", "libx264", "-preset", "slow", "-crf", argument("--crf") ?? "20", "-pix_fmt", "yuv420p",
                             "-movflags", "+faststart", output]
        pipe = Pipe()
        process.standardInput = pipe
        do { try process.run() } catch { fail("ffmpeg: \(error)") }
    }

    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: (x - camera[0]) / camera[2] * Double(width), y: (y - camera[1]) / camera[3] * Double(height))
    }

    func text(_ string: String, at p: CGPoint, size: CGFloat, color: CGColor, bold: Bool = false) {
        let font = CTFontCreateWithName((bold ? "PingFangSC-Semibold" : "PingFangSC-Regular") as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): color]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        context.textPosition = p
        CTLineDraw(line, context)
    }

    func textWidth(_ string: String, size: CGFloat) -> CGFloat {
        let font = CTFontCreateWithName("PingFangSC-Regular" as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.init(kCTFontAttributeName as String): font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// Renders one frame: backdrop, balloons through the product renderer, cursors, then the text lines.
    func frame(balloons: [BalloonSnapshot], cursors: [(SIMD2<Double>, Int)], topLeft: [String], topRight: [String], bottom: [String],
               stoppedAt: [SIMD2<Double>] = [], labels: [(SIMD2<Double>, [String])] = [], pins: [SIMD2<Double>] = []) {
        let c = context
        c.setFillColor(CGColor(srgbRed: 0.925, green: 0.935, blue: 0.95, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let solid = CGColor(srgbRed: 0.78, green: 0.80, blue: 0.84, alpha: 1)
        let edge = CGColor(srgbRed: 0.55, green: 0.58, blue: 0.63, alpha: 1)
        if let ground {
            let y = point(0, ground).y
            c.setFillColor(solid)
            c.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: y))
            c.setStrokeColor(edge)
            c.setLineWidth(1.5)
            c.strokeLineSegments(between: [CGPoint(x: 0, y: y), CGPoint(x: CGFloat(width), y: y)])
        }
        for polygon in walls {
            c.beginPath()
            for (k, v) in polygon.enumerated() {
                let q = point(v[0], v[1])
                if k == 0 { c.move(to: q) } else { c.addLine(to: q) }
            }
            c.closePath()
            c.setFillColor(solid)
            c.setStrokeColor(edge)
            c.setLineWidth(1.5)
            c.drawPath(using: .fillStroke)
        }
        renderer.render(texture: texture, balloons: balloons, windows: [], origin: Vector2(x: camera[0], y: camera[1]),
                        sizeMeters: Vector2(x: camera[2], y: camera[3]))
        raw.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        let provider = CGDataProvider(data: Data(raw) as CFData)!
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let scale = CGFloat(width) / 1280.0
        for (p, kind) in cursors {
            let q = point(p.x, p.y)
            let r = 7.0 * max(scale, 0.8)
            c.setStrokeColor(kind == 1 ? CGColor(srgbRed: 0.1, green: 0.1, blue: 0.12, alpha: 0.9) : CGColor(srgbRed: 0.05, green: 0.35, blue: 0.75, alpha: 0.9))
            c.setLineWidth(2)
            c.strokeEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
            c.strokeLineSegments(between: [CGPoint(x: q.x - 2 * r, y: q.y), CGPoint(x: q.x - 0.4 * r, y: q.y),
                                           CGPoint(x: q.x + 0.4 * r, y: q.y), CGPoint(x: q.x + 2 * r, y: q.y),
                                           CGPoint(x: q.x, y: q.y - 2 * r), CGPoint(x: q.x, y: q.y - 0.4 * r),
                                           CGPoint(x: q.x, y: q.y + 0.4 * r), CGPoint(x: q.x, y: q.y + 2 * r)])
            text(kind == 1 ? "抓取" : "移动", at: CGPoint(x: q.x + 2.2 * r, y: q.y + 1.2 * r), size: 13 * max(scale, 0.9), color: CGColor(gray: 0.15, alpha: 1))
        }
        // Text stays inside the visible wall faces.
        let leftFace = walls.map { $0.map { $0[0] }.max()! }.filter { $0 < 0 }.max().map { point($0, 0).x } ?? 0
        let rightFace = walls.map { $0.map { $0[0] }.min()! }.filter { $0 > 0 }.min().map { point($0, 0).x } ?? CGFloat(width)
        let left = max(0, leftFace) + 14 * scale
        let right = min(CGFloat(width), rightFace) - 14 * scale
        let ink = CGColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 1)
        let soft = CGColor(srgbRed: 0.22, green: 0.24, blue: 0.28, alpha: 1)
        let size = 17 * max(scale, 0.75)
        for (k, line) in topLeft.enumerated() {
            let y = k == 0 ? 26.0 : 50.0 + CGFloat(k - 1) * 20
            text(line, at: CGPoint(x: left, y: CGFloat(height) - y * max(scale, 0.8)), size: k == 0 ? size * 1.1 : size * 0.8,
                 color: k == 0 ? ink : soft, bold: k == 0)
        }
        for (k, line) in topRight.enumerated() {
            let s = size * 0.9
            text(line, at: CGPoint(x: right - textWidth(line, size: s), y: CGFloat(height) - (26 + CGFloat(k) * 22) * max(scale, 0.8)), size: s, color: ink)
        }
        for (k, line) in bottom.reversed().enumerated() {
            text(line, at: CGPoint(x: left, y: (12 + CGFloat(k) * 18) * max(scale, 0.8)), size: size * 0.75, color: soft)
        }
        for p in pins {
            let q = point(p.x, p.y)
            let r = 6.0 * max(scale, 0.8)
            c.setFillColor(CGColor(srgbRed: 0.75, green: 0.15, blue: 0.1, alpha: 0.9))
            c.fillEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
            text("贴住", at: CGPoint(x: q.x + 1.6 * r, y: q.y + 1.2 * r), size: 13 * max(scale, 0.9), color: CGColor(gray: 0.15, alpha: 1))
        }
        for (p, lines) in labels {
            let q = point(p.x, p.y)
            let s = 13 * max(scale, 0.75)
            for (k, line) in lines.enumerated() {
                text(line, at: CGPoint(x: q.x - 0.5 * textWidth(line, size: s), y: q.y - CGFloat(k + 1) * (s + 3)), size: s, color: soft)
            }
        }
        for p in stoppedAt {
            let q = point(p.x, p.y)
            text("求解停止", at: CGPoint(x: q.x - 30, y: q.y), size: size, color: CGColor(srgbRed: 0.8, green: 0.1, blue: 0.1, alpha: 1), bold: true)
        }
        guard let data = c.data else { fail("no context data") }
        pipe.fileHandleForWriting.write(Data(bytes: data, count: width * height * 4))
    }

    func finish() {
        try? pipe.fileHandleForWriting.close()
        process.waitUntilExit()
        if process.terminationStatus != 0 { fail("ffmpeg exited with \(process.terminationStatus)") }
    }
}

/// Every .balloonmesh of `directory` with the SHA-256 of its file.
func loadAssets(_ directory: String) -> [(asset: BalloonMeshAsset, sha256: String)] {
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []).filter { $0.hasSuffix(".balloonmesh") }.sorted()
    return names.compactMap { name in
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: directory).appendingPathComponent(name)),
              let asset = try? BalloonMeshAsset.load(data) else { return nil }
        return (asset, SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }
}

func palette(_ k: Int) -> BalloonColor { ColorPreset.defaults[k % ColorPreset.defaults.count].balloonColor }

/// Splits a long caption into lines of at most `limit` characters at the Chinese comma and semicolon.
func wrap(_ caption: String, limit: Int) -> [String] {
    var lines: [String] = [], current = ""
    for part in caption.split(separator: "；", omittingEmptySubsequences: true).map(String.init) {
        for piece in part.split(separator: "，").map(String.init) {
            let candidate = current.isEmpty ? piece : current + "，" + piece
            if candidate.count > limit, !current.isEmpty { lines.append(current); current = piece } else { current = candidate }
        }
        lines.append(current)
        current = ""
    }
    return lines
}

struct KinManifest: Decodable {
    struct Still: Decodable { let t: Double; let frame: Int }
    let fps: Int
    let frameCount: Int
    let vertexCount: Int
    let bodies: Int
    let camera: [Double]
    let panelX: [Double]
    let panels: [String]
    let title: String
    let caption: String
    let progress: [[[Double]]]
    let labels: [[[String]]]?
    let stills: [Still]
}

func stateName(_ f: Double) -> String {
    if f < 0.02 { return "放气" }
    if f < 0.49 { return String(format: "放气→标准 %.0f%%", 200 * f) }
    if f < 0.51 { return "标准" }
    if f < 0.985 { return String(format: "标准→极限 %.0f%%", 200 * (f - 0.5)) }
    return "极限"
}

func savePNG(_ context: CGContext, _ path: String) {
    guard let image = context.makeImage(),
          let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fail("cannot write \(path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    if !CGImageDestinationFinalize(dest) { fail("cannot finalize \(path)") }
}

func renderKin(assetsDirectory: String, stem: String, output: String, width: Int, stills: String?) {
    guard let md = try? Data(contentsOf: URL(fileURLWithPath: stem + ".json")),
          let man = try? JSONDecoder().decode(KinManifest.self, from: md),
          let bin = try? Data(contentsOf: URL(fileURLWithPath: stem + ".bin")) else { fail("cannot read \(stem)") }
    let loaded = loadAssets(assetsDirectory)
    guard let asset = loaded.first?.asset, asset.vertexCount == man.vertexCount else { fail("asset / vertex count mismatch") }
    let table = ShapeTables(asset: asset)
    let floats = bin.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    let per = man.bodies * man.vertexCount * 2
    guard floats.count == per * man.frameCount else { fail("frame size \(floats.count) vs \(per) x \(man.frameCount)") }
    let sink = FrameSink(assets: [asset], width: width, camera: man.camera, ground: nil, walls: [], output: output)
    let stillFrames = Dictionary(uniqueKeysWithValues: man.stills.map { ($0.frame, $0.t) })
    if let stills { try? FileManager.default.createDirectory(atPath: stills, withIntermediateDirectories: true) }
    var minShape = Double.infinity
    for n in 0..<man.frameCount {
        var balloons: [BalloonSnapshot] = []
        var labels: [(SIMD2<Double>, [String])] = []
        for b in 0..<man.bodies {
            var p: [SIMD2<Float>] = []
            p.reserveCapacity(man.vertexCount)
            let k = n * per + b * man.vertexCount * 2
            for v in 0..<man.vertexCount { p.append(SIMD2(floats[k + 2 * v], floats[k + 2 * v + 1])) }
            minShape = min(minShape, Double(table.regionState(p).shape.min() ?? 0))
            balloons.append(table.snapshot(id: b + 1, positions: p, color: palette(b == 1 ? 3 : (b == 2 ? 5 : 0)), grabbed: false))
            let pr = man.progress[n][b]
            if let lb = man.labels { labels.append((SIMD2(man.panelX[b], 0.088), lb[n][b])) } else {
                labels.append((SIMD2(man.panelX[b], 0.088), [man.panels[b], "球身 " + stateName(pr[0]), "颈部 " + stateName(pr[1])]))
            }
        }
        let t = Double(n) / Double(man.fps)
        sink.frame(balloons: balloons, cursors: [], topLeft: [man.title] + wrap(man.caption, limit: width >= 1600 ? 90 : 60),
                   topRight: [String(format: "t = %.2f s", t)], bottom: [], labels: labels)
        if let stills, let tt = stillFrames[n] {
            savePNG(sink.context, "\(stills)/still-t\(String(format: "%.2f", tt)).png")
        }
    }
    sink.finish()
    print(String(format: "KIN frames %d, min region shape %.3f", man.frameCount, minShape))
}

@main
enum KinRenderMain {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard CommandLine.arguments.count > 1, CommandLine.arguments[1] == "kin", let assets = argument("--assets"),
              let stem = argument("--kin"), let output = argument("--out") else {
            fail("kin --assets DIR --kin STEM --out FILE.mp4 [--width W] [--stills DIR]")
        }
        renderKin(assetsDirectory: assets, stem: stem, output: output, width: Int(argument("--width") ?? "1920") ?? 1920,
                  stills: argument("--stills"))
    }
}
