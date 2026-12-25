import Foundation
import CoreGraphics
import ImageIO
import Metal
import simd
import Testing
import UniformTypeIdentifiers
import BalloonCore
import BalloonSolverV3
@testable import BalloonSpace

@Suite(.serialized) struct Phase3RendererBenchmarkTests {

    private func loadV2Asset(_ name: String) throws -> BalloonMeshAssetV2 {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent("Resources/meshes-v2/\(name).balloonmesh2")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(BalloonMeshAssetV2.self, from: data)
    }

    private func makeSnapshot(
        id: Int,
        balloon b: SolverV3Balloon,
        shape: BalloonShape,
        color: BalloonColor,
        isSelected: Bool
    ) -> BalloonSnapshot {
        var verts = [SIMD2<Float>](repeating: .zero, count: b.vertexCount)
        var lambdas = [Float](repeating: 1.0, count: b.vertexCount)
        var mean = SIMD2<Double>.zero
        for i in 0..<b.vertexCount {
            let p = b.positions[i]
            verts[i] = SIMD2(Float(p.x), Float(p.y))
            mean += p
            let nxt = b.edgeNext[i]
            let prv = b.edgePrev[i]
            let lNext = simd_length(b.positions[nxt] - p) / b.restEdgeLengths[i]
            let lPrev = simd_length(p - b.positions[prv]) / b.restEdgeLengths[prv]
            lambdas[i] = Float(max(1.0, 0.5 * (lNext + lPrev)))
        }
        mean /= Double(max(1, b.vertexCount))
        let noz0 = b.positions[b.nozzle.vertices.first ?? 0]
        let noz1 = b.positions[b.nozzle.vertices.last ?? 0]
        let nozMid = 0.5 * (noz0 + noz1)
        let nozzle = NozzleSnapshot(
            base: SIMD2(Float(nozMid.x), Float(nozMid.y)),
            axis: SIMD2<Float>(0, -1),
            isTied: b.isTied,
            lipWidth: Float(simd_length(noz1 - noz0))
        )
        var snap = BalloonSnapshot(
            id: id,
            shape: shape,
            color: color,
            layer: .normal,
            vertices: verts,
            loopSizes: b.loops.map(\.count),
            lambdaPerVertex: lambdas,
            regionShape: [0, 0],
            nozzle: nozzle,
            contactNormals: [],
            isSelected: isSelected,
            isGrabbed: false,
            isPinned: false,
            isAutoInflating: false,
            pressureDeltaPa: b.gas.nodePressures.first ?? 2500.0,
            totalMoles: b.totalMoles,
            fillRatio: 1.0,
            dominantSpecies: .air,
            centroid: SIMD2(Float(mean.x), Float(mean.y))
        )
        snap.windowContactGeometrySolved = true
        return snap
    }

    private func makeRenderTarget(device: MTLDevice, width: Int, height: Int, format: MTLPixelFormat = .bgra8Unorm) throws -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw NSError(domain: "Phase3RendererBenchmark", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate MTLTexture"])
        }
        return tex
    }

    private func cameraFitting(balloons: [BalloonSnapshot], width: Int, height: Int, marginFrac: Double = 0.14) -> (origin: Vector2, sizeMeters: Vector2) {
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for b in balloons {
            for p in b.vertices {
                minX = min(minX, Double(p.x))
                maxX = max(maxX, Double(p.x))
                minY = min(minY, Double(p.y))
                maxY = max(maxY, Double(p.y))
            }
        }
        let bw = max(maxX - minX, 0.2)
        let bh = max(maxY - minY, 0.2)
        let aspect = Double(width) / Double(height)
        var wSpan = bw * (1.0 + 2.0 * marginFrac)
        var hSpan = bh * (1.0 + 2.0 * marginFrac)
        if wSpan / hSpan < aspect {
            wSpan = hSpan * aspect
        } else {
            hSpan = wSpan / aspect
        }
        let cx = 0.5 * (minX + maxX)
        let cy = 0.5 * (minY + maxY)
        return (Vector2(x: cx - 0.5 * wSpan, y: cy - 0.5 * hSpan), Vector2(x: wSpan, y: hSpan))
    }

    private func readBGRAOverCream(texture: MTLTexture, scratchBGRA: inout [UInt8], outRGB: inout [UInt8]) {
        let w = texture.width, h = texture.height
        let neededBGRA = w * h * 4
        if scratchBGRA.count != neededBGRA { scratchBGRA = [UInt8](repeating: 0, count: neededBGRA) }
        let neededRGB = w * h * 3
        if outRGB.count != neededRGB { outRGB = [UInt8](repeating: 0, count: neededRGB) }
        scratchBGRA.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        // Composite premultiplied BGRA over a warm pastel cream studio backdrop (#FAF6EE -> #EFEADF top-to-bottom)
        for y in 0..<h {
            let fy = Double(y) / Double(max(1, h - 1))
            let bgR = 250.0 - 11.0 * fy
            let bgG = 246.0 - 12.0 * fy
            let bgB = 238.0 - 14.0 * fy
            let rowStart = y * w
            for x in 0..<w {
                let i4 = (rowStart + x) * 4
                let i3 = (rowStart + x) * 3
                let pb = Double(scratchBGRA[i4])
                let pg = Double(scratchBGRA[i4 + 1])
                let pr = Double(scratchBGRA[i4 + 2])
                let invA = 1.0 - Double(scratchBGRA[i4 + 3]) / 255.0
                outRGB[i3]     = UInt8(min(255.0, max(0.0, pr + bgR * invA)))
                outRGB[i3 + 1] = UInt8(min(255.0, max(0.0, pg + bgG * invA)))
                outRGB[i3 + 2] = UInt8(min(255.0, max(0.0, pb + bgB * invA)))
            }
        }
    }

    private func writePNG(rgb: [UInt8], width: Int, height: Int, to url: URL) throws {
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) {
            rgba[4 * i] = rgb[3 * i]
            rgba[4 * i + 1] = rgb[3 * i + 1]
            rgba[4 * i + 2] = rgb[3 * i + 2]
        }
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "Phase3RendererBenchmark", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "Phase3RendererBenchmark", code: 3, userInfo: [NSLocalizedDescriptionKey: "CGImageDestinationFinalize failed"])
        }
    }

    @Test("Layer B: Metal 4x MSAA 1080p GPU timing <= 6ms, zero steady allocs, and visual proof PNG + 60fps MP4")
    func testLayerBMetalBenchmarkAndVisualProof() throws {
        guard let renderer = BalloonRenderer() else {
            Issue.record("Metal device/renderer unavailable on this host")
            return
        }
        renderer.lightingGain = 0.65
        renderer.specularGain = 0.55
        renderer.sparkleHighlightsEnabled = true

        let allNames = ["round", "heart", "bunny", "notes", "rabbit-cookie", "donut", "treble"]
        let allShapes: [BalloonShape] = [.round, .heart, .bunny, .notes, .rabbitCookie, .donut, .treble]
        var assetsByName: [String: BalloonMeshAssetV2] = [:]
        for name in allNames {
            let asset = try loadV2Asset(name)
            assetsByName[name] = asset
            renderer.register(assetV2: asset)
        }

        let tex1080 = try makeRenderTarget(device: renderer.device, width: 1920, height: 1080, format: .bgra8Unorm)

        func measureScene(label: String, balloons: [BalloonSnapshot], connections: [BalloonRenderer.ConnectionLine] = []) -> (gpuMedianMs: Double, gpuP95Ms: Double, wallMedianMs: Double, allocsAfterWarmup: Int) {
            let cam = cameraFitting(balloons: balloons, width: 1920, height: 1080, marginFrac: 0.25)
            // 6 warmup frames so ring buffers (3 slots) & MSAA/mask textures reach steady state
            for _ in 0..<6 {
                var moving = balloons
                moving[0].vertices[0].x += 1e-6
                _ = renderer.render(texture: tex1080, balloons: moving, windows: [], origin: cam.origin, sizeMeters: cam.sizeMeters, connections: connections)
            }
            var gpuSamples: [Double] = []
            var wallSamples: [Double] = []
            var steadyAllocs = 0
            for step in 0..<30 {
                // Perturb boundary slightly every frame to defeat ReferenceGeometryCache and benchmark true dynamic frame cost!
                var dynamicBalloons = balloons
                for bi in dynamicBalloons.indices {
                    dynamicBalloons[bi].vertices[0].x += Float((step % 2 == 0) ? 1.5e-5 : -1.5e-5)
                }
                let t0 = DispatchTime.now().uptimeNanoseconds
                let ok = renderer.render(texture: tex1080, balloons: dynamicBalloons, windows: [], origin: cam.origin, sizeMeters: cam.sizeMeters, connections: connections)
                let t1 = DispatchTime.now().uptimeNanoseconds
                #expect(ok)
                steadyAllocs += renderer.lastFrameBufferAllocations
                gpuSamples.append(renderer.lastGPUSeconds * 1000.0)
                wallSamples.append(Double(t1 - t0) / 1e6)
            }
            gpuSamples.sort()
            wallSamples.sort()
            let gpuMed = gpuSamples[gpuSamples.count / 2]
            let gpuP95 = gpuSamples[Int(Double(gpuSamples.count - 1) * 0.95)]
            let wallMed = wallSamples[wallSamples.count / 2]
            print(String(format: "[LayerB GPU] %-24s | gpuMed=%.3f ms gpuP95=%.3f ms | cpu+gpuWallMed=%.3f ms | steadyAllocs=%d",
                         (label as NSString).utf8String!, gpuMed, gpuP95, wallMed, steadyAllocs))
            return (gpuMed, gpuP95, wallMed, steadyAllocs)
        }

        // Build individual benchmark balloons
        let donutAsset = assetsByName["donut"]!
        let trebleAsset = assetsByName["treble"]!
        let roundAsset = assetsByName["round"]!
        let heartAsset = assetsByName["heart"]!

        let donutSim = SolverV3Balloon(id: 1, asset: donutAsset, initialLinearScale: 4.2)
        let trebleSim = SolverV3Balloon(id: 2, asset: trebleAsset, initialLinearScale: 4.2)
        let roundSim = SolverV3Balloon(id: 3, asset: roundAsset, initialLinearScale: 4.2)
        let heartSim = SolverV3Balloon(id: 4, asset: heartAsset, initialLinearScale: 4.2)
        for i in 0..<roundSim.vertexCount { roundSim.positions[i].x -= 0.42 }
        for i in 0..<heartSim.vertexCount { heartSim.positions[i].x += 0.42 }

        let donutUnselected = makeSnapshot(id: 1, balloon: donutSim, shape: .donut,
                                           color: BalloonColor(key: "pearl-sky", red: 0.68, green: 0.85, blue: 0.95, alpha: 0.92, material: "pearl"),
                                           isSelected: false)
        let donutSelected = makeSnapshot(id: 1, balloon: donutSim, shape: .donut,
                                         color: BalloonColor(key: "pearl-sky", red: 0.68, green: 0.85, blue: 0.95, alpha: 0.92, material: "pearl"),
                                         isSelected: true)
        let trebleSelected = makeSnapshot(id: 2, balloon: trebleSim, shape: .treble,
                                          color: BalloonColor(key: "lavender", red: 0.80, green: 0.72, blue: 0.96, alpha: 0.90, material: "crystal"),
                                          isSelected: true)
        let roundSnap = makeSnapshot(id: 3, balloon: roundSim, shape: .round,
                                     color: BalloonColor.ice, isSelected: false)
        let heartSnap = makeSnapshot(id: 4, balloon: heartSim, shape: .heart,
                                     color: BalloonColor(key: "berry", red: 0.95, green: 0.56, blue: 0.68, alpha: 0.92, material: "crystal", pattern: "agate"),
                                     isSelected: false)
        let rope = BalloonRenderer.ConnectionLine(
            points: [Vector2(x: Double(roundSnap.areaCentroid.x), y: Double(roundSnap.areaCentroid.y)),
                     Vector2(x: Double(heartSnap.areaCentroid.x), y: Double(heartSnap.areaCentroid.y))],
            colorA: SIMD4(Float(roundSnap.color.red), Float(roundSnap.color.green), Float(roundSnap.color.blue), 0.85),
            colorB: SIMD4(Float(heartSnap.color.red), Float(heartSnap.color.green), Float(heartSnap.color.blue), 0.85)
        )

        let mDonutU = measureScene(label: "donut_unselected_1080p", balloons: [donutUnselected])
        let mDonutS = measureScene(label: "donut_selected_1080p", balloons: [donutSelected])
        let mTrebleS = measureScene(label: "treble_selected_1080p", balloons: [trebleSelected])
        let mMulti3 = measureScene(label: "3balloon_contact_1080p", balloons: [roundSnap, heartSnap, donutSelected], connections: [rope])

        #expect(mDonutU.gpuMedianMs <= 6.0)
        #expect(mDonutS.gpuMedianMs <= 6.0)
        #expect(mTrebleS.gpuMedianMs <= 6.0)
        #expect(mMulti3.gpuMedianMs <= 6.0)
        #expect(mMulti3.wallMedianMs < 16.6)
        #expect(mDonutS.allocsAfterWarmup == 0)
        #expect(mMulti3.allocsAfterWarmup == 0)

        // Generate real Metal visual proof artifacts in $TMPDIR/balloonspace-phase3-verify
        let outDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("balloonspace-phase3-verify", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // 1) phase3a-metal-all7.png: all 7 families in a tidy 4+3 studio showcase
        let colors: [BalloonColor] = [
            BalloonColor(key: "sky", red: 0.68, green: 0.88, blue: 0.96, alpha: 0.86, material: "crystal"),
            BalloonColor(key: "blush", red: 0.97, green: 0.66, blue: 0.76, alpha: 0.94, material: "pearl", pattern: "agate"),
            BalloonColor(key: "mint", red: 0.68, green: 0.92, blue: 0.82, alpha: 0.92, material: "matte"),
            BalloonColor(key: "lilac", red: 0.82, green: 0.72, blue: 0.96, alpha: 0.90, material: "pearl", pattern: "cloud"),
            BalloonColor(key: "peach", red: 0.98, green: 0.80, blue: 0.66, alpha: 0.94, material: "matte"),
            BalloonColor(key: "butter", red: 0.98, green: 0.89, blue: 0.62, alpha: 0.90, material: "crystal"),
            BalloonColor(key: "berry", red: 0.93, green: 0.56, blue: 0.72, alpha: 0.92, material: "pearl"),
        ]
        var showcaseSnaps: [BalloonSnapshot] = []
        for idx in 0..<allNames.count {
            let asset = assetsByName[allNames[idx]]!
            let b = SolverV3Balloon(id: 100 + idx, asset: asset, initialLinearScale: 4.1)
            let w = SolverV3World(balloons: [b])
            // Lettle gently for 8 frames so pose is natural/plump
            var loY = Double.infinity
            for p in b.positions { loY = min(loY, p.y) }
            for _ in 0..<8 { w.step(dt: 1.0 / 60.0, walls: [WallObstacleV3.floor(y: loY - 0.002)]) }
            if allNames[idx] == "donut" || allNames[idx] == "treble" {
                let oc = b.loops[0].count
                if allNames[idx] == "donut" {
                    // Check smooth circular body (skipping intentional crisp D3 neck-shoulder corner j <= 16)
                    for k in 17..<(oc - 17) {
                        let p0 = b.positions[k - 1], p1 = b.positions[k], p2 = b.positions[k + 1]
                        let v1 = p1 - p0, v2 = p2 - p1
                        let d = (v1.x * v2.x + v1.y * v2.y) / max(simd_length(v1) * simd_length(v2), 1e-12)
                        #expect(d > 0.96, "Donut smooth boundary kink at k=\(k): dot=\(d)")
                    }
                }
                let lp = b.loops[1]
                var hArea = 0.0
                for k in 0..<lp.count {
                    let p = b.positions[lp.start + k], q = b.positions[lp.start + (k + 1) % lp.count]
                    hArea += p.x * q.y - q.x * p.y
                }
                let restHA = b.restHoleAreas[0] * (4.1 * 4.1)
                #expect(abs(0.5 * hArea) >= restHA * 0.50, "\(allNames[idx]) hole collapsed below 50% standard target")
            }
            // Normalize centroid to studio grid slot
            var c = SIMD2<Double>.zero
            for p in b.positions { c += p }
            c /= Double(b.vertexCount)
            let row = idx < 4 ? 0 : 1
            let col = idx < 4 ? idx : (idx - 4)
            let xOff = row == 0 ? (Double(col) - 1.5) * 0.58 : (Double(col) - 1.0) * 0.66
            let yOff = row == 0 ? 0.30 : -0.26
            let shift = SIMD2<Double>(xOff, yOff) - c
            for i in 0..<b.vertexCount { b.positions[i] += shift }
            let selected = (idx == 2 || idx == 5) // Highlight bunny + donut hole halo
            showcaseSnaps.append(makeSnapshot(id: 100 + idx, balloon: b, shape: allShapes[idx], color: colors[idx], isSelected: selected))
        }
        let camAll7 = cameraFitting(balloons: showcaseSnaps, width: 1920, height: 1080, marginFrac: 0.14)
        let okPNG = renderer.render(texture: tex1080, balloons: showcaseSnaps, windows: [], origin: camAll7.origin, sizeMeters: camAll7.sizeMeters)
        #expect(okPNG)
        var scratchBGRA = [UInt8]()
        var outRGB = [UInt8]()
        readBGRAOverCream(texture: tex1080, scratchBGRA: &scratchBGRA, outRGB: &outRGB)
        let pngURL = outDir.appendingPathComponent("phase3a-metal-all7.png")
        try writePNG(rgb: outRGB, width: 1920, height: 1080, to: pngURL)

        // 2) phase3a-metal-donut-contact.mp4 (1280x720, 60 fps, 240 frames): heart + donut live SolverV3 contact rendered via real Metal
        let tex720 = try makeRenderTarget(device: renderer.device, width: 1280, height: 720, format: .bgra8Unorm)
        let bHeart = SolverV3Balloon(id: 201, asset: heartAsset, initialLinearScale: 4.2)
        let bDonut = SolverV3Balloon(id: 202, asset: donutAsset, initialLinearScale: 4.2)
        func boxOf(_ b: SolverV3Balloon) -> (minX: Double, maxX: Double, minY: Double, maxY: Double) {
            var lx = Double.infinity, hx = -Double.infinity, ly = Double.infinity, hy = -Double.infinity
            for p in b.positions { lx = min(lx, p.x); hx = max(hx, p.x); ly = min(ly, p.y); hy = max(hy, p.y) }
            return (lx, hx, ly, hy)
        }
        let bh = boxOf(bHeart), bd = boxOf(bDonut)
        let wHeart = bh.maxX - bh.minX, wDonut = bd.maxX - bd.minX
        for i in 0..<bHeart.vertexCount { bHeart.positions[i] += SIMD2<Double>(-bh.maxX - 0.025, -bh.minY + 0.06) }
        for i in 0..<bDonut.vertexCount { bDonut.positions[i] += SIMD2<Double>(-bd.minX + 0.025, -bd.minY + 0.06) }

        let contactWorld = SolverV3World(balloons: [bHeart, bDonut])
        let fixedCamHalfW = max(wHeart, wDonut) * 1.45
        let fixedOrigin = Vector2(x: -fixedCamHalfW, y: -0.05)
        let fixedSize = Vector2(x: 2.0 * fixedCamHalfW, y: 2.0 * fixedCamHalfW * 720.0 / 1280.0)

        let mp4URL = outDir.appendingPathComponent("phase3a-metal-donut-contact.mp4")
        try? FileManager.default.removeItem(at: mp4URL)
        let ff = Process()
        ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ff.arguments = [
            "-y", "-f", "rawvideo", "-vcodec", "rawvideo",
            "-pix_fmt", "rgb24", "-s", "1280x720", "-r", "60",
            "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p",
            "-preset", "fast", "-crf", "17", "-movflags", "+faststart",
            mp4URL.path
        ]
        let pipe = Pipe()
        ff.standardInput = pipe
        ff.standardOutput = FileHandle.nullDevice
        ff.standardError = FileHandle.nullDevice
        try ff.run()

        let cHeart = BalloonColor(key: "rose-pearl", red: 0.96, green: 0.62, blue: 0.74, alpha: 0.93, material: "pearl", pattern: "agate")
        let cDonut = BalloonColor(key: "sky-crystal", red: 0.58, green: 0.84, blue: 0.97, alpha: 0.88, material: "crystal")
        for f in 0..<240 {
            let halfSpan: Double
            if f < 40 {
                // Fall gently onto floor
                halfSpan = 0.56 * (wHeart + wDonut)
            } else if f < 120 {
                // Smooth bilateral squeeze together into tight contact
                let t = Double(f - 40) / 79.0
                let ease = 0.5 - 0.5 * cos(Double.pi * t)
                halfSpan = (0.56 - 0.17 * ease) * (wHeart + wDonut)
            } else if f < 150 {
                // Hold tight contact
                halfSpan = 0.39 * (wHeart + wDonut)
            } else {
                // Release walls and spring apart naturally
                let t = min(1.0, Double(f - 150) / 25.0)
                halfSpan = (0.39 + 0.32 * t) * (wHeart + wDonut)
            }
            let walls = [
                WallObstacleV3.floor(y: 0.0),
                WallObstacleV3.leftWall(x: -halfSpan),
                WallObstacleV3.rightWall(x: halfSpan),
            ]
            contactWorld.step(dt: 1.0 / 60.0, walls: walls)
            if f == 110 || f == 135 {
                let oc = bDonut.loops[0].count
                for k in 17..<(oc - 17) {
                    let p0 = bDonut.positions[k - 1], p1 = bDonut.positions[k], p2 = bDonut.positions[k + 1]
                    let v1 = p1 - p0, v2 = p2 - p1
                    let d = (v1.x * v2.x + v1.y * v2.y) / max(simd_length(v1) * simd_length(v2), 1e-12)
                    #expect(d > 0.55, "Donut squeezed wall sawtooth at f=\(f) k=\(k): dot=\(d)")
                }
            }
            let snapH = makeSnapshot(id: 201, balloon: bHeart, shape: .heart, color: cHeart, isSelected: false)
            let snapD = makeSnapshot(id: 202, balloon: bDonut, shape: .donut, color: cDonut, isSelected: true)
            let ropeContact = BalloonRenderer.ConnectionLine(
                points: [Vector2(x: Double(snapH.areaCentroid.x), y: Double(snapH.areaCentroid.y)),
                         Vector2(x: Double(snapD.areaCentroid.x), y: Double(snapD.areaCentroid.y))],
                colorA: SIMD4(Float(cHeart.red), Float(cHeart.green), Float(cHeart.blue), 0.78),
                colorB: SIMD4(Float(cDonut.red), Float(cDonut.green), Float(cDonut.blue), 0.78)
            )
            let okFrame = renderer.render(texture: tex720, balloons: [snapH, snapD], windows: [],
                                          origin: fixedOrigin, sizeMeters: fixedSize, connections: [ropeContact])
            #expect(okFrame)
            readBGRAOverCream(texture: tex720, scratchBGRA: &scratchBGRA, outRGB: &outRGB)
            pipe.fileHandleForWriting.write(Data(outRGB))
        }
        try pipe.fileHandleForWriting.close()
        ff.waitUntilExit()
        #expect(ff.terminationStatus == 0)
        #expect(FileManager.default.fileExists(atPath: pngURL.path))
        #expect(FileManager.default.fileExists(atPath: mp4URL.path))
        print("[LayerB Visual] Wrote \(pngURL.path) and \(mp4URL.path)")
    }
}
