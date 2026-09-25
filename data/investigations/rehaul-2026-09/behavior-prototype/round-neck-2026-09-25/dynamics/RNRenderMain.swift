import AppKit
import CoreText
import CryptoKit
import Metal
import simd
import BalloonCore

// Round-neck batch (RN-2026-09-25) copy of preview-2026-09-25/SequenceRenderMain.swift. Changes: with --neck-sections
// FILE.json the label under the body is the round-neck reading (centreline from the knot pair midpoint through material
// sections of the normal state to the shoulder, the upper edge of the shoulder band; width at 50 % of the neck region),
// the same口径 as scripts/measure.py; scenes whose name starts with "inflate" count as deflated starts in the self-check.
//
// Preview video driver, second batch (task V2-PREVIEW2; copied from preview-2026-09-24 and adapted). Compiled together with the unmodified product sources of the BalloonSpace
// target (everything except main.swift) against BalloonCore and BalloonMeshKit built from Sources/, so the frames come
// from the product `BalloonRenderer.render(texture:)` offscreen path; Sources/ is not changed. No window, no drawable,
// no screen capture: every frame is rendered into an MTLTexture, read back, composited with CoreGraphics over a plain
// backdrop (ground, walls, cursor, text) and piped as raw BGRA to ffmpeg (libx264, yuv420p).
//
//   render --assets DIR [--mass-dir DIR] --seq STEM --out FILE.mp4 --width W [--label TEXT]
//       a balloon-seq/2 sequence written by V2SequenceMain (2.x data prototype, SSF-Q67 assets in DIR); with --mass-dir
//       the mass files are checked against the recorded SHA-256 too, and the 2.x self-check (SELFCHECK line) runs on every
//       frame; the gas and hand readings of STEM.readings.ndjson are drawn as text
//   legacy --assets DIR --scene squeeze|squeeze-max|inflate --out FILE.mp4 --width W [--label TEXT] [--dump FILE.ndjson]
//       the closest 1.x equivalent of the scene script run live on the product 1.x PhysicsWorld (legacy engine, 60 Hz
//       realElapsed steps, 1.x assets in DIR), rendered from its own snapshots; with --dump every frame's boundary vertices
//       and gas readings are written for the analysis; it also prints how far the 2.x snapshot derivation (lambda and
//       region shape from geometry) is from the engine's own values on the same frames.
// Both commands draw the 1.x neck_main midline reading (neck length C8 from the lip midpoint over stations 1 to 8, and
// the length an isotropic scaling of the standard keyframe by the current body scale would give) next to every body.
//
// Snapshot of a 2.x body: vertices = the asset boundary positions; loopSizes from the asset; per region (chambers then
// throats, the order `BalloonMeshBuffers` indexes): a chamber takes lambda = boundary-edge perimeter / (standard-keyframe
// perimeter / lambdaStd) as 1.x `lambdaMean` and its shape from its polygon area as 1.x `Region.shapeParameter`
// (A_defl = A_std / lambdaStd^2, A_max = A_defl lambdaMax^2). A throat takes the shape of its neighbour chamber (its own
// polygon area saturates toward -1 under ordinary neck deformation) and its geometric stretch (perimeter over the asset
// `unstretchedEdgeLength` of its edges); per vertex the corners a throat shares with a chamber keep the chamber lambda and
// the two throat vertices after each corner blend linearly toward the throat lambda (weights 1/3, 2/3), as 1.x
// `SoftBalloon.lambdaPerVertex` (Q25). What stays different is the throat lambda itself: 1.x uses the pressure target
// sqrt(A_target / A_defl), 2.x the geometry; the legacy command prints the throat lambda the 1.x vertex field implies next
// to the derived one. Its derivation check compares chamber vertices (corners included), chamber shapes and the negative
// part of throat shapes (the only part the renderer reads) against tolerances and exits with status 3 when they are
// exceeded; throat-interior lambda is reported only. Nozzle frame from the knot and lip pairs as 1.x `makeSnapshot`.
//
// A sequence is rendered only when every body's .balloonmesh still hashes as recorded and its vertex and loop counts match.

struct SeqBodyInfo: Codable {
    let shape: String
    let color: Int
    let vertexCount: Int
    let loopSizes: [Int]
    let world: Int
    let renderOffset: [Double]
    let assetSHA256: String
    let massSHA256: String
}

struct SeqManifest: Codable {
    let format: String
    let engine: String
    let scene: String
    let title: String
    let caption: String
    let taskID: String
    let sourceCommit: String
    let inputsSHA256: String
    let startedAt: String
    let finishedAt: String
    let frameInterval: Double
    let frameCount: Int
    let camera: [Double]
    let ground: Double?
    let walls: [[[Double]]]
    let bodies: [SeqBodyInfo]
    let status: [String]
    let cpuSeconds: Double
    let balloonFriction: Double?
    let windowFriction: Double?
}

/// The per-frame readings the recorder writes next to the frames (only the fields drawn here).
struct SeqBodyReading: Codable {
    let pressureDeltaPa: Double
    let standardRatio: Double
    let area: Double
    let areaGoal: Double
}

struct SeqHandReading: Codable {
    let body: Int
    let forceMagnitude: Double
}

struct SeqFrameReading: Codable {
    let frame: Int
    let time: Double
    let bodies: [SeqBodyReading]
    let hands: [SeqHandReading]
}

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

// MARK: - 2.x sequence

func renderSequence(assetsDirectory: String, massDirectory: String?, stem: String, output: String, width: Int, label: String) {
    guard let manifestData = try? Data(contentsOf: URL(fileURLWithPath: stem + ".json")),
          let manifest = try? JSONDecoder().decode(SeqManifest.self, from: manifestData),
          let frames = try? Data(contentsOf: URL(fileURLWithPath: stem + ".bin")) else { fail("cannot read \(stem)") }
    let loaded = loadAssets(assetsDirectory)
    let assets = loaded.map(\.asset)
    var tables: [String: ShapeTables] = [:], hashes: [String: String] = [:]
    for (asset, sha) in loaded { tables[asset.shape] = ShapeTables(asset: asset); hashes[asset.shape] = sha }
    // The sequence must match the assets it is drawn with: same file bytes, vertex count and loops.
    for (b, info) in manifest.bodies.enumerated() {
        guard let table = tables[info.shape] else { fail("body \(b): no asset \(info.shape) in \(assetsDirectory)") }
        guard hashes[info.shape] == info.assetSHA256 else {
            fail("body \(b): \(info.shape).balloonmesh sha256 \(hashes[info.shape] ?? "-") differs from the recorded \(info.assetSHA256)")
        }
        guard info.vertexCount == table.asset.vertexCount, info.loopSizes == table.loopSizes else {
            fail("body \(b): \(info.shape) vertexCount/loops \(info.vertexCount)/\(info.loopSizes) vs asset \(table.asset.vertexCount)/\(table.loopSizes)")
        }
        guard info.renderOffset.count == 2, info.renderOffset.allSatisfy(\.isFinite) else { fail("body \(b): bad renderOffset \(info.renderOffset)") }
        if let massDirectory {
            let path = "\(massDirectory)/\(info.shape)-standard-mass.json"
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { fail("body \(b): cannot read \(path)") }
            let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard sha == info.massSHA256 else { fail("body \(b): \(path) sha256 \(sha) differs from the recorded \(info.massSHA256)") }
        }
    }
    guard manifest.format == "balloon-seq/2" else { fail("\(stem): format \(manifest.format), this driver reads balloon-seq/2") }
    let readingText = (try? String(contentsOfFile: stem + ".readings.ndjson", encoding: .utf8)) ?? ""
    let readings = readingText.split(separator: "\n").compactMap { try? JSONDecoder().decode(SeqFrameReading.self, from: Data($0.utf8)) }
    guard readings.count == manifest.frameCount else { fail("\(stem): \(readings.count) readings for \(manifest.frameCount) frames") }
    let sink = FrameSink(assets: assets, width: width, camera: manifest.camera, ground: manifest.ground, walls: manifest.walls, output: output)
    let floats = frames.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    let perFrame = 7 + manifest.bodies.reduce(0) { $0 + 4 + 2 * $1.vertexCount }
    guard floats.count == perFrame * manifest.frameCount else { fail("frame size mismatch \(floats.count) vs \(perFrame) x \(manifest.frameCount)") }
    let stopped = manifest.status.filter { $0 != "completed" }
    let captionLines = wrap(manifest.caption, limit: width >= 1200 ? 80 : 60)
    // 2.x self-check (review round 2, V5): frame 0 of a scene that starts from the standard keyframe must derive chamber
    // lambda = lambdaStd and shape 0 (this pins the bin layout and vertex order against the asset; renderOffset is a pure
    // translation, invisible to lambda and shape, and is only checked to be finite), fill and
    // flags must be in range, and outside the inflate scene no region shape may fall below `standardShapeFloor` (a
    // negative region shape switches on the product's deflated render smoothing).
    let startsStandard = !manifest.scene.hasPrefix("inflate")
    var frame0Lambda = 0.0, frame0Shape = 0.0, minShape = Double.infinity, fillRange = (Double.infinity, -Double.infinity)
    for n in 0..<manifest.frameCount {
        var k = n * perFrame
        let cursorCount = Int(floats[k])
        var cursors: [(SIMD2<Double>, Int)] = []
        for j in 0..<cursorCount {
            cursors.append((SIMD2(Double(floats[k + 1 + 3 * j]), Double(floats[k + 2 + 3 * j])), Int(floats[k + 3 + 3 * j])))
        }
        k += 7
        var balloons: [BalloonSnapshot] = []
        var fills: [Double] = []
        var stoppedAt: [SIMD2<Double>] = []
        var labels: [(SIMD2<Double>, [String])] = []
        var gasLines: [String] = []
        for (b, info) in manifest.bodies.enumerated() {
            let fill = Double(floats[k]), flags = Int(floats[k + 1])
            let pressureDelta = Double(floats[k + 2]), standardRatio = Double(floats[k + 3])
            guard fill.isFinite, fill >= -1e-6, fill <= 1 + 1e-6, Float(flags) == floats[k + 1], (0...3).contains(flags) else {
                fail("frame \(n) body \(b): fill \(fill) or flags \(floats[k + 1]) out of range")
            }
            fillRange = (min(fillRange.0, fill), max(fillRange.1, fill))
            k += 4
            let offset = SIMD2<Float>(Float(info.renderOffset[0]), Float(info.renderOffset[1]))
            var p: [SIMD2<Float>] = []
            p.reserveCapacity(info.vertexCount)
            for v in 0..<info.vertexCount { p.append(SIMD2(floats[k + 2 * v], floats[k + 2 * v + 1]) + offset) }
            k += 2 * info.vertexCount
            guard let table = tables[info.shape] else { fail("no asset \(info.shape)") }
            let state = table.regionState(p)
            minShape = min(minShape, Double(state.shape.min() ?? 0))
            if n == 0 {
                for c in 0..<table.chamberCount {
                    frame0Lambda = max(frame0Lambda, abs(Double(state.lambda[c]) - table.asset.chambers[c].lambdaStd))
                    frame0Shape = max(frame0Shape, abs(Double(state.shape[c])))
                }
            }
            balloons.append(table.snapshot(id: b + 1, positions: p, color: palette(info.color), grabbed: flags & 1 != 0))
            fills.append(fill)
            let pd = p.map { SIMD2(Double($0.x), Double($0.y)) }
            labels.append(neckLabel(table: table, points: pd))
            let reading = readings[n].bodies[b]
            var line = "球\(b + 1) \(info.shape)：n/n_std \(String(format: "%.2f", standardRatio))，ΔP \(String(format: "%.1f", pressureDelta / 1000)) kPa"
            line += "，A/A目标-1 \(String(format: "%+.2f", 100 * (reading.area / reading.areaGoal - 1)))%"
            if let hand = readings[n].hands.first(where: { $0.body == b }) { line += "，抓力 \(String(format: "%.2f", hand.forceMagnitude)) N" }
            gasLines.append(line)
            if flags & 2 != 0 {
                let top = p.max { $0.y < $1.y }!
                stoppedAt.append(SIMD2(Double(top.x), Double(top.y) + 0.03))
            }
        }
        let right = ["t = \(String(format: "%.2f", Double(n) * manifest.frameInterval)) s"] + gasLines
        // Scene description under the title, the engine line (the last caption segment) in the ground band.
        sink.frame(balloons: balloons, cursors: cursors, topLeft: [manifest.title, label] + captionLines.dropLast(), topRight: right,
                   bottom: captionLines.suffix(1) + (stopped.isEmpty ? [] : ["求解器停止：" + stopped.joined(separator: "；")]), stoppedAt: stoppedAt,
                   labels: labels)
    }
    sink.finish()
    print("RENDERED \(output) frames=\(manifest.frameCount) size=\(width)x\(sink.height)")
    print(String(format: "SELFCHECK frame 0 chambers max|lambda - lambdaStd| = %.4f, max|shape| = %.4f%@; min region shape %.4f%@; fill [%.3f, %.3f]",
                 frame0Lambda, frame0Shape, startsStandard ? String(format: " (tolerance %.3f, %.3f)", frame0LambdaTolerance, frame0ShapeTolerance) : " (deflated start, reported only)",
                 minShape, startsStandard ? String(format: " (floor %.2f)", standardShapeFloor) : " (reported only)", fillRange.0, fillRange.1))
    if startsStandard && (frame0Lambda > frame0LambdaTolerance || frame0Shape > frame0ShapeTolerance || minShape < standardShapeFloor) {
        FileHandle.standardError.write(Data("SELFCHECK FAILED\n".utf8))
        exit(3)
    }
}

/// Round-neck sections (--neck-sections): knot pair and, in order, material sections (i, j, t) x 2 of the normal state.
struct NeckSections: Decodable {
    let knot: [Int]
    let names: [String]
    let sections: [[[Double]]]
}

let neckSections: NeckSections? = argument("--neck-sections").map { path in
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)), let s = try? JSONDecoder().decode(NeckSections.self, from: data) else {
        fail("cannot read --neck-sections \(path)")
    }
    return s
}

/// Neck reading drawn under a body: the neck_main C8 and the isotropic-scaling baseline C8(standard keyframe) x body scale,
/// or with --neck-sections the round-neck length (knot to shoulder) and the width at 50 % of the neck region.
func neckLabel(table: ShapeTables, points: [SIMD2<Double>]) -> (SIMD2<Double>, [String]) {
    if let ns = neckSections {
        func at(_ c: [Double]) -> SIMD2<Double> {
            let i = Int(c[0]), j = Int(c[1]), t = c[2]
            return points[i] * (1 - t) + points[j] * t
        }
        var previous = (points[ns.knot[0]] + points[ns.knot[1]]) * 0.5
        var run = 0.0, shoulder = 0.0, mid = 0.0
        for (name, sec) in zip(ns.names, ns.sections) {
            let l = at(sec[0]), r = at(sec[1])
            let m = (l + r) * 0.5
            run += simd_length(m - previous)
            previous = m
            if name == "shoulder" { shoulder = run }
            if name == "q50" { mid = simd_length(l - r) }
        }
        let lowest = points.prefix(table.outerCount).min { $0.y < $1.y }!
        let centreX = points.prefix(table.outerCount).reduce(0.0) { $0 + $1.x } / Double(table.outerCount)
        return (SIMD2(centreX, lowest.y), [String(format: "颈长%.1fcm（结口到肩部）", shoulder * 100),
                                           String(format: "颈宽%.1fcm（颈部区域50%%处）", mid * 100)])
    }
    let reading = table.neck(points)
    let lowest = points.prefix(table.outerCount).min { $0.y < $1.y }!
    let centreX = points.prefix(table.outerCount).reduce(0.0) { $0 + $1.x } / Double(table.outerCount)
    return (SIMD2(centreX, lowest.y), [String(format: "颈长%.0fmm（等比%.0f）", reading.c8 * 1000, table.standardC8 * reading.scale * 1000),
                                       String(format: "颈中宽（站%d）%.0fmm", table.midStation, reading.wMid * 1000)])
}

/// Tolerances of the 2.x self-check. Frame 0 is the translated standard keyframe, so only float rounding remains (all seven
/// scenes give 0.0000); rotating one body's vertex order by a single index already moves the chamber lambda by 0.0022.
let frame0LambdaTolerance = 0.001
let frame0ShapeTolerance = 0.001
let standardShapeFloor = -0.1

// MARK: - 1.x legacy engine

final class LegacyScene {
    let world: PhysicsWorld
    let obstacles: ObstacleSnapshot
    var snapshot: WorldSnapshot
    let assets: [String: BalloonMeshAsset]
    let offset: SIMD2<Float>

    init(assets: [BalloonMeshAsset], board: BoardRect, offset: SIMD2<Float> = .zero, configure: (inout PhysicsSettings) -> Void = { _ in }) {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        configure(&settings)
        world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: board)], windows: [])
        self.assets = Dictionary(uniqueKeysWithValues: assets.map { ($0.shape, $0) })
        self.offset = offset
        snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: assets.map { .registerMesh($0) })
    }

    /// Restores a standard-fill balloon whose vertex-mean centroid is placed so that the standard keyframe would be centred
    /// at `x` with its lowest point at `bottom`.
    func spawn(_ shape: String, x: Double, bottom: Double, color: Int, fill: Double = 1.0) -> BalloonID {
        let asset = assets[shape]!
        let frame = fill < 0.5 ? asset.keyframes.deflated : asset.keyframes.standard
        let n = Double(frame.count)
        let cx = frame.reduce(0.0) { $0 + $1.x } / n, cy = frame.reduce(0.0) { $0 + $1.y } / n
        let minX = frame.map(\.x).min()!, maxX = frame.map(\.x).max()!, minY = frame.map(\.y).min()!
        let position = Vector2(x: x + cx - 0.5 * (minX + maxX), y: bottom + cy - minY)
        let before = Set(snapshot.balloons.map(\.id))
        var commands: [WorldCommand] = [.restoreBalloon(shape: BalloonShape(rawValue: shape)!, color: palette(color), position: position, fill: fill,
                                                        species: .air, tied: true, autoInflating: false, layer: .normal)]
        for _ in 0..<30 {
            snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            commands = []
            if let id = snapshot.balloons.map(\.id).first(where: { !before.contains($0) }) { return id }
        }
        fail("legacy spawn of \(shape) did not appear")
    }

    func step(_ commands: [WorldCommand]) { snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands) }

    var balloons: [BalloonSnapshot] {
        snapshot.balloons.map { b in
            var s = b
            if offset != .zero {
                s.vertices = b.vertices.map { $0 + offset }
                s.centroid += offset
                s.nozzle.base += offset
            }
            return s
        }
    }
}

struct LegacyDumpBalloon: Codable {
    let shape: String
    let vertices: [[Double]]
    let pressureDeltaPa: Double
    let fillRatio: Double
    let totalMoles: Double
    let isGrabbed: Bool
    let isPinned: Bool
    let layer: String
}

struct LegacyDumpFrame: Codable {
    let frame: Int
    let time: Double
    let balloons: [LegacyDumpBalloon]
    let cursors: [[Double]]
    let pins: [[Double]]
}

func renderLegacy(assetsDirectory: String, scene: String, output: String, width: Int, label: String, dump: String?) {
    let assets = loadAssets(assetsDirectory).map(\.asset)
    var tables: [String: ShapeTables] = [:]
    for asset in assets { tables[asset.shape] = ShapeTables(asset: asset) }
    let h0 = 1e-5
    var camera = [-0.86, -0.10, 1.72, 0.9675]
    var scenes: [LegacyScene] = []
    var duration = 5.0
    var title = "", caption = ""
    var hasGround = true
    // Per-frame script: frame index, time at the frame end, scenes; steps the scenes and returns the cursors and pins to draw.
    var script: (Int, Double, [LegacyScene]) -> (cursors: [(SIMD2<Double>, Int)], pins: [SIMD2<Double>]) = { _, _, scenes in
        for s in scenes { s.step([]) }
        return ([], [])
    }
    // 1.x region shapes follow the target area while a fill changes (and a 1.x balloon born with fill 0 has target area
    // A_defl while its geometry is the rescaled deflated keyframe): these windows are reported apart from the shape checks.
    var transitions: [(Double, Double)] = []
    switch scene {
    case "squeeze", "squeeze-max":
        // 1.x has one grab: the closest equivalent of the two 2.x grabs is a grab (the 1.x grab spring, 26 rad/s as the 2.x
        // hand) at the right body's outermost vertex together with a drag (dragBegin, the whole body follows the cursor)
        // at the left body's outermost vertex, the two cursors moving 60 mm toward each other over the same ramp and
        // released together (LEGACY_SQUEEZE=pin: the left body pinned instead and the right cursor moving 120 mm). Zero
        // gravity, a 4 m display so that no display edge is near, 1.x default friction.
        let isMax = scene == "squeeze-max"
        hasGround = false
        camera = isMax ? [-1.2, -0.45, 2.4, 1.35] : [-1.0, 0.14, 2.0, 1.125]
        let board = BoardRect(x: -2.0, y: -1.0, width: 4.0, height: 4.0)
        // Retreat off: a 1.x body squeezed by another retreats behind (or in front of) it and the pair passes through
        // each other, which the 2.x prototype (no retreat controller in these runs) does not do.
        let s = LegacyScene(assets: assets, board: board) { settings in
            settings.gravity = 0
            settings.overInflationRecoverySlider = 0
            settings.majorChangeTransitionDuration = 1.0
            settings.retreatBehindEnabled = false
            settings.retreatFrontEnabled = false
        }
        let asset = assets.first { $0.shape == "round" }!
        let std = asset.keyframes.standard, mx = asset.keyframes.max
        let stdWidth = std.map(\.x).max()! - std.map(\.x).min()!
        let maxWidth = mx.map(\.x).max()! - mx.map(\.x).min()!
        let a: BalloonID, b: BalloonID
        if isMax {
            let centre = 0.5 * (maxWidth + 0.020)
            a = s.spawn("round", x: -centre, bottom: 0.40, color: 0)
            b = s.spawn("round", x: centre, bottom: 0.40, color: 3)
        } else {
            // As the 2.x squeeze: the left body's box centred at -0.15, the right one 20 mm to its right.
            a = s.spawn("round", x: -0.15, bottom: 0.25, color: 0)
            b = s.spawn("round", x: -0.15 + stdWidth + 0.020, bottom: 0.25, color: 3)
        }
        scenes = [s]
        duration = isMax ? 6.0 : 4.0
        let press = isMax ? 2.0 : 0.0, rampStart = isMax ? 2.2 : 0.2, rampEnd = isMax ? 2.7 : 0.7, release = isMax ? 3.7 : 1.7
        if isMax { transitions = [(0.0, 1.5)] }
        // LEGACY_SQUEEZE=pin (default drag): the left body pinned at its outermost vertex and the right cursor moving 120 mm.
        let usePin = ProcessInfo.processInfo.environment["LEGACY_SQUEEZE"] == "pin"
        var leftPoint: SIMD2<Double>?, grabPoint: SIMD2<Double>?
        var inflated = false, releasedFlag = false
        script = { _, t, scenes in
            let s = scenes[0]
            var commands: [WorldCommand] = []
            if isMax && !inflated {
                inflated = true
                commands += [.inflate(id: a, mode: .toMax, cursor: nil), .inflate(id: b, mode: .toMax, cursor: nil)]
            }
            if leftPoint == nil, t >= press - 1e-9 {
                let left = s.snapshot.balloons.first { $0.id == a }!.vertices.min { $0.x < $1.x }!
                let right = s.snapshot.balloons.first { $0.id == b }!.vertices.max { $0.x < $1.x }!
                leftPoint = SIMD2(Double(left.x), Double(left.y))
                grabPoint = SIMD2(Double(right.x), Double(right.y))
                let lp = Vector2(x: leftPoint!.x, y: leftPoint!.y)
                commands += [usePin ? .pin(id: a, worldPoint: lp) : .dragBegin(id: a, worldPoint: lp),
                             .grabBegin(id: b, worldPoint: Vector2(x: grabPoint!.x, y: grabPoint!.y))]
                s.step(commands)
                return ([(grabPoint!, 1)] + (usePin ? [] : [(leftPoint!, 2)]), usePin ? [leftPoint!] : [])
            }
            guard let lp = leftPoint, let grab = grabPoint else { s.step(commands); return ([], []) }
            if !releasedFlag, t > release + 1e-9 {
                releasedFlag = true
                s.step(commands + [usePin ? .unpin(id: a) : .dragEnd, .grabEnd])
                return ([], [])
            }
            if releasedFlag { s.step(commands); return ([], []) }
            let u = min(max(t - rampStart, 0.0) / (rampEnd - rampStart), 1.0)
            let c = grab + SIMD2((usePin ? -0.120 : -0.060) * u, 0.0)
            let l = lp + SIMD2(usePin ? 0.0 : 0.060 * u, 0.0)
            if usePin {
                s.step(commands + [.grabMove(worldPoint: Vector2(x: c.x, y: c.y))])
                return ([(c, 1)], [lp])
            }
            s.step(commands + [.dragMove(worldPoint: Vector2(x: l.x, y: l.y)), .grabMove(worldPoint: Vector2(x: c.x, y: c.y))])
            return ([(c, 1), (l, 2)], [])
        }
        title = isMax ? "两只round充到极限后挤压（高压）" : "两只round挤压后松手（有摩擦）"
        caption = isMax
            ? "零重力，两只round标准态出生，t=0起1s内充到极限，2.0s左球外侧顶点拖移（dragBegin）、右球外侧顶点抓住，2.2至2.7s两光标相向各移60mm，保持到3.7s同时松手，退避关"
            : "零重力，两只round标准态相距20mm，t=0起左球外侧顶点拖移（dragBegin）、右球外侧顶点抓住，0.2至0.7s两光标相向各移60mm，保持到1.7s同时松手，退避关"
    case "inflate":
        let board = BoardRect(x: -0.8, y: 0, width: 1.6, height: 1.5)
        let s = LegacyScene(assets: assets, board: board) { settings in
            settings.majorChangeTransitionDuration = 2.0
            settings.overInflationRecoverySlider = 0
        }
        let round = s.spawn("round", x: -0.38, bottom: 2.0 * h0, color: 0, fill: 0.0)
        let notes = s.spawn("notes", x: 0.32, bottom: 2.0 * h0, color: 1, fill: 0.0)
        scenes = [s]
        duration = 11.5
        transitions = [(0.0, 2.8), (3.3, 5.8), (7.3, 11.5)]
        var sent = Set<Int>()
        script = { _, t, scenes in
            let s = scenes[0]
            var commands: [WorldCommand] = []
            for (k, start, mode) in [(0, 0.3, InflateMode.toStandard), (1, 3.3, .toMax), (2, 7.3, .toEmpty)] where !sent.contains(k) && t >= start - 1e-9 {
                sent.insert(k)
                if k == 2 {
                    var settings = s.world.settings
                    settings.majorChangeTransitionDuration = 3.0
                    commands.append(.applySettings(settings))
                }
                commands += [.inflate(id: round, mode: mode, cursor: nil), .inflate(id: notes, mode: mode, cursor: nil)]
            }
            s.step(commands)
            return ([], [])
        }
        title = "round与notes充放气（放气态→标准→极限→静置→放气）"
        caption = "1.x：round、notes以气量0出生在地面上，0.3s标准充气、3.3s充到极限、静置到7.3s、7.3s完全放气（过渡时长2s、2s、3s，过充回收关）"
    default:
        fail("unknown legacy scene \(scene)")
    }
    // The display edges at x = +-0.8 m are the 1.x side walls of the ground scene (drawn as the 2.x walls).
    let walls: [[[Double]]] = hasGround ? [[[-1.0, -0.3], [-0.8, -0.3], [-0.8, 1.2], [-1.0, 1.2]], [[0.8, -0.3], [1.0, -0.3], [1.0, 1.2], [0.8, 1.2]]] : []
    let sink = FrameSink(assets: assets, width: width, camera: camera, ground: hasGround ? 0.0 : nil, walls: walls, output: output)
    let captionLines = wrap(caption + (walls.isEmpty ? "" : "，左右墙（屏幕边界）在±0.8m") + "；1.x legacy引擎（1.2.2build16的BalloonCore），60Hz步进，含1.x默认摩擦，1.x资产", limit: width >= 1200 ? 80 : 60)
    let frames = Int((duration * 60).rounded())
    var dumpHandle: FileHandle?
    if let dump {
        FileManager.default.createFile(atPath: dump, contents: nil)
        dumpHandle = FileHandle(forWritingAtPath: dump)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    var lambdaError = 0.0, shapeError = 0.0, transitionShapeError = 0.0, throatLambdaError = 0.0, throatShapeError = 0.0
    var transitionThroatShapeError = 0.0, throatRawShapeError = 0.0, compared = 0
    var cursors: [(SIMD2<Double>, Int)] = []
    var pins: [SIMD2<Double>] = []
    for n in 0...frames {
        let t = Double(n) / 60.0
        if n > 0 { (cursors, pins) = script(n, t, scenes) }
        let balloons = scenes.flatMap(\.balloons)
        let inTransition = transitions.contains { t >= $0.0 - 1e-9 && t <= $0.1 + 1e-9 }
        // The 2.x derivation against the engine's own lambda and region shape on the same geometry.
        for s in scenes {
            for b in s.snapshot.balloons {
                guard let table = tables[b.shape.rawValue], b.vertices.count == table.asset.vertexCount else { continue }
                let state = table.regionState(b.vertices)
                let derived = table.vertexLambda(state.lambda)
                for i in derived.indices {
                    let e = Double(abs(derived[i] - min(b.lambdaPerVertex[i], Float(table.asset.lambdaMax))))
                    if table.throatInterior.contains(i) { throatLambdaError = max(throatLambdaError, e) } else { lambdaError = max(lambdaError, e) }
                }
                for r in state.shape.indices where r < b.regionShape.count {
                    let isThroat = r >= table.chamberCount
                    if isThroat && !inTransition { throatRawShapeError = max(throatRawShapeError, Double(abs(state.shape[r] - b.regionShape[r]))) }
                    let e = isThroat ? Double(abs(min(state.shape[r], 0) - min(b.regionShape[r], 0))) : Double(abs(state.shape[r] - b.regionShape[r]))
                    switch (isThroat, inTransition) {
                    case (true, true): transitionThroatShapeError = max(transitionThroatShapeError, e)
                    case (true, false): throatShapeError = max(throatShapeError, e)
                    case (false, true): transitionShapeError = max(transitionShapeError, e)
                    case (false, false): shapeError = max(shapeError, e)
                    }
                }
                compared += 1
            }
        }
        var right = ["t = \(String(format: "%.2f", t)) s"]
        var labels: [(SIMD2<Double>, [String])] = []
        var dumped: [LegacyDumpBalloon] = []
        for (k, b) in balloons.enumerated() {
            right.append("球\(k + 1) \(b.shape.rawValue)：气量 \(String(format: "%.2f", b.fillRatio))×标准，ΔP \(String(format: "%.1f", b.pressureDeltaPa / 1000)) kPa")
            let points = b.vertices.map { SIMD2(Double($0.x), Double($0.y)) }
            if let table = tables[b.shape.rawValue], points.count == table.asset.vertexCount { labels.append(neckLabel(table: table, points: points)) }
            dumped.append(LegacyDumpBalloon(shape: b.shape.rawValue, vertices: points.map { [$0.x, $0.y] }, pressureDeltaPa: b.pressureDeltaPa,
                                            fillRatio: b.fillRatio, totalMoles: b.totalMoles, isGrabbed: b.isGrabbed, isPinned: b.isPinned,
                                            layer: "\(b.layer)"))
        }
        if let dumpHandle, var line = try? encoder.encode(LegacyDumpFrame(frame: n, time: t, balloons: dumped, cursors: cursors.map { [$0.0.x, $0.0.y] },
                                                                          pins: pins.map { [$0.x, $0.y] })) {
            line.append(0x0A)
            dumpHandle.write(line)
        }
        sink.frame(balloons: balloons, cursors: cursors, topLeft: [title, label] + captionLines.dropLast(), topRight: right,
                   bottom: Array(captionLines.suffix(1)), labels: labels, pins: pins)
    }
    sink.finish()
    try? dumpHandle?.close()
    print("RENDERED \(output) frames=\(frames + 1) size=\(width)x\(sink.height)")
    print(String(format: "DERIVATION chambers (corners included): max|lambda - lambda_1x| = %.4f (tolerance %.3f), max|shape - shape_1x| = %.4f (tolerance %.2f); throat shape (neighbour chamber): max|min(shape,0) - min(shape_1x,0)| = %.4f (tolerance %.2f), raw max|shape - shape_1x| = %.4f%@; throat interiors (reported only): max|lambda - lambda_1x| = %.4f; %d balloon frames",
                 lambdaError, lambdaTolerance, shapeError, shapeTolerance, throatShapeError, shapeTolerance, throatRawShapeError,
                 transitions.isEmpty ? "" : String(format: "; in report-only fill windows chamber shape %.4f, throat shape %.4f", transitionShapeError, transitionThroatShapeError),
                 throatLambdaError, compared))
    if lambdaError > lambdaTolerance || shapeError > shapeTolerance || throatShapeError > shapeTolerance || compared == 0 {
        FileHandle.standardError.write(Data("DERIVATION FAILED: chamber lambda, chamber shape or throat shape outside tolerance\n".utf8))
        exit(3)
    }
}

/// Tolerances of the chamber derivation check (same geometry, so only float rounding and the 1.x fill bookkeeping remain).
let lambdaTolerance = 0.005
let shapeTolerance = 0.05

@main
enum SequenceRenderMain {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arguments = CommandLine.arguments
        guard arguments.count > 1, let assets = argument("--assets"), let output = argument("--out") else {
            fail("render|legacy --assets DIR --out FILE.mp4 [--seq STEM | --scene S] [--width W] [--label TEXT]")
        }
        let width = Int(argument("--width") ?? "1280") ?? 1280
        switch arguments[1] {
        case "render":
            guard let stem = argument("--seq") else { fail("--seq STEM") }
            renderSequence(assetsDirectory: assets, massDirectory: argument("--mass-dir"), stem: stem, output: output, width: width, label: argument("--label") ?? "2.x data原型")
        case "legacy":
            guard let scene = argument("--scene") else { fail("--scene S") }
            renderLegacy(assetsDirectory: assets, scene: scene, output: output, width: width, label: argument("--label") ?? "1.x legacy", dump: argument("--dump"))
        default:
            fail("unknown command \(arguments[1])")
        }
    }
}
