import Testing
import Foundation
import Metal
import AppKit
import ImageIO
import UniformTypeIdentifiers
import simd
import BalloonCore
import BalloonMeshKit
import BalloonSolverV3
@testable import BalloonSpace

@Suite("Phase 4 Wet Hydrostatics & SVG v2 Visual Tests")
struct Phase4WetAndSVGTests {
    private static var assetsV2Dir: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes-v2", isDirectory: true)
    }

    private static var outDir: URL {
        URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("balloonspace-phase4-verify", isDirectory: true)
    }

    private func makeRenderTarget(device: MTLDevice, width: Int, height: Int) throws -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw NSError(domain: "Phase4WetAndSVGTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "MTLTexture allocation failed"])
        }
        return tex
    }

    private func readBGRAOverCream(texture: MTLTexture, scratchBGRA: inout [UInt8], outRGB: inout [UInt8]) {
        let w = texture.width, h = texture.height
        if scratchBGRA.count != w * h * 4 { scratchBGRA = [UInt8](repeating: 0, count: w * h * 4) }
        if outRGB.count != w * h * 3 { outRGB = [UInt8](repeating: 0, count: w * h * 3) }
        scratchBGRA.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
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
            throw NSError(domain: "Phase4WetAndSVGTests", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        CGImageDestinationAddImage(dest, image, nil)
        if !CGImageDestinationFinalize(dest) {
            throw NSError(domain: "Phase4WetAndSVGTests", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to write PNG"])
        }
    }

    @Test("Wet water balloon drop, top-pin pear sag, and slosh pendulum render cleanly via Metal (PNG + 60fps MP4)")
    func testWetBalloonDropPearSagAndSloshVideo() throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        guard let renderer = BalloonRenderer() else {
            Issue.record("Metal device unavailable")
            return
        }
        renderer.liquidSurfaceVisible = true
        for fam in ["round", "donut"] {
            let url = Self.assetsV2Dir.appendingPathComponent("\(fam).balloonmesh2")
            let v2 = try BalloonMeshAssetV2.load(Data(contentsOf: url))
            renderer.register(asset: v2.toLegacyAsset())
        }

        let obs = ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -1.1, y: -0.45, width: 2.2, height: 1.24))]
        )
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings(), assetsDirectory: Self.assetsV2Dir)
        let dryColor = BalloonColor(key: "rose-air", red: 0.98, green: 0.72, blue: 0.80, alpha: 0.92, material: "matte")
        let wetColor = BalloonColor(key: "sky-water", red: 0.62, green: 0.86, blue: 0.98, alpha: 0.82, material: "crystal")

        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            // Exercise a free surface: replacing all contents with water leaves no air pocket.
            .setNextGas(species: .liquidWater),
            .positionedBirth(shape: .round, color: wetColor,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.06, y: 0.02), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .setNextGas(species: .air),
            .positionedBirth(shape: .round, color: dryColor,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.34, y: -0.20), layer: .normal, neckSoftnessDefault: 50, sizeScale: 0.88)),
        ])
        let wetID = snap.balloons[0].id
        let dryID = snap.balloons[1].id
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .setGas(id: dryID, species: .air),
        ])

        let width = 1280, height = 720
        let tex = try makeRenderTarget(device: renderer.device, width: width, height: height)
        let origin = Vector2(x: -0.68, y: -0.48)
        let sizeMeters = Vector2(x: 1.36, y: 1.36 * Double(height) / Double(width))

        let mp4URL = Self.outDir.appendingPathComponent("phase4-wet-slosh-60fps.mp4")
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

        var scratchBGRA = [UInt8]()
        var outRGB = [UInt8]()
        var panelRGBs: [[UInt8]] = []
        var sawLiquidSurface = false
        var sawSloshTilt = false
        var liftAnchor = Vector2(x: 0.06, y: 0.10)

        for f in 0..<240 {
            var cmds: [WorldCommand] = []
            if f == 70, let wet = snap.balloons.first(where: { $0.id == wetID }),
               let topPt = wet.vertices.max(by: { $0.y < $1.y }) {
                liftAnchor = Vector2(x: Double(topPt.x), y: Double(topPt.y))
                cmds.append(.pin(id: wetID, worldPoint: liftAnchor))
            } else if f > 70 && f <= 130 {
                let u = Double(f - 70) / 60.0
                let liftY = liftAnchor.y + 0.22 * (1.0 - cos(Double.pi * u)) * 0.5
                cmds.append(.pin(id: wetID, worldPoint: Vector2(x: liftAnchor.x, y: liftY)))
            } else if f > 130 && f <= 195 {
                let u = Double(f - 130) / 65.0
                let baseY = liftAnchor.y + 0.22
                let swingX = liftAnchor.x + 0.24 * sin(2.0 * Double.pi * u)
                cmds.append(.pin(id: wetID, worldPoint: Vector2(x: swingX, y: baseY)))
            } else if f == 196 {
                cmds.append(.pin(id: wetID, worldPoint: Vector2(x: liftAnchor.x, y: liftAnchor.y + 0.22)))
            }

            snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: cmds)
            if let wet = snap.balloons.first(where: { $0.id == wetID }) {
                #expect(Double(wet.vertices.map(\.y).min()!) >= -0.4515)
                if let surf = wet.liquidSurfaces?.first {
                    sawLiquidSurface = true
                    if abs(surf.normal.x) > 0.03 { sawSloshTilt = true }
                }
            }
            let ok = renderer.render(texture: tex, balloons: snap.balloons, windows: [], origin: origin, sizeMeters: sizeMeters)
            #expect(ok)
            readBGRAOverCream(texture: tex, scratchBGRA: &scratchBGRA, outRGB: &outRGB)
            try pipe.fileHandleForWriting.write(contentsOf: Data(outRGB))

            if f == 65 || f == 128 || f == 165 {
                panelRGBs.append(outRGB)
            }
        }
        try pipe.fileHandleForWriting.close()
        ff.waitUntilExit()
        #expect(ff.terminationStatus == 0)
        #expect(sawLiquidSurface)
        #expect(sawSloshTilt)

        // Assemble 3-panel triptych PNG (1920x360 scaled side-by-side) of floor drop, top-pin pear sag, and slosh peak
        let panelW = 640, panelH = 360
        var sheetRGB = [UInt8](repeating: 245, count: panelW * 3 * panelH * 3)
        for (pIdx, src) in panelRGBs.enumerated() where pIdx < 3 {
            let xOff = pIdx * panelW
            for y in 0..<panelH {
                let sy = min(height - 1, y * 2)
                for x in 0..<panelW {
                    let sx = min(width - 1, x * 2)
                    let si = (sy * width + sx) * 3
                    let di = (y * (panelW * 3) + (xOff + x)) * 3
                    sheetRGB[di]     = src[si]
                    sheetRGB[di + 1] = src[si + 1]
                    sheetRGB[di + 2] = src[si + 2]
                }
            }
        }
        try writePNG(rgb: sheetRGB, width: panelW * 3, height: panelH, to: Self.outDir.appendingPathComponent("phase4-wet-hydrostatics.png"))
    }

    @Test("SVG v2 custom shapes (simple + hole) build, JSON roundtrip, simulate in SolverV3, and render via Metal")
    func testSVGv2EndToEndRender() throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let cuteStarSVG = """
        <svg viewBox="0 0 240 240" xmlns="http://www.w3.org/2000/svg">
          <path d="M 120 20 C 138 20 148 56 164 68 C 180 80 218 80 222 98 C 226 116 194 140 188 158 C 182 176 198 212 182 222 C 166 232 138 206 120 206 C 102 206 74 232 58 222 C 42 212 58 176 52 158 C 46 140 14 116 18 98 C 22 80 60 80 76 68 C 92 56 102 20 120 20 Z" fill="#ffe0aa"/>
        </svg>
        """
        let holeRingSVG = """
        <svg viewBox="0 0 200 200" xmlns="http://www.w3.org/2000/svg">
          <path fill-rule="evenodd" d="M 100 15 C 148 15 185 52 185 100 C 185 148 148 185 100 185 C 52 185 15 148 15 100 C 15 52 52 15 100 15 Z M 100 62 C 79 62 62 79 62 100 C 62 121 79 138 100 138 C 121 138 138 121 138 100 C 138 79 121 62 100 62 Z" fill="#b8e4ff"/>
        </svg>
        """

        let starEncoded = try JSONEncoder().encode(try SVGv2Pipeline.buildAssetV2(
            fromSVGData: Data(cuteStarSVG.utf8),
            options: SVGv2Pipeline.Options(shapeName: "custom:star")
        ))
        let ringEncoded = try JSONEncoder().encode(try SVGv2Pipeline.buildAssetV2(
            fromSVGData: Data(holeRingSVG.utf8),
            options: SVGv2Pipeline.Options(shapeName: "custom:ring")
        ))
        let starV2 = try BalloonMeshAssetV2.load(starEncoded)
        let ringV2 = try BalloonMeshAssetV2.load(ringEncoded)

        // Verify CustomShapeRuntimeSession v2 helper
        let session = try CustomShapeRuntimeSession(v2Asset: starV2, expectedShapeID: "custom:star")
        #expect(session.vertexCount == starV2.vertexCount)

        guard let renderer = BalloonRenderer() else {
            Issue.record("Metal device unavailable")
            return
        }
        renderer.register(asset: starV2.toLegacyAsset())
        renderer.register(asset: ringV2.toLegacyAsset())

        let world = SolverV3RuntimeWorld(settings: PhysicsSettings())
        world.registerAssetV2(starV2)
        world.registerAssetV2(ringV2)

        let obs = ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -1.0, y: -0.35, width: 2.0, height: 1.2))]
        )
        let starColor = BalloonColor(key: "custom-star", red: 0.99, green: 0.86, blue: 0.54, alpha: 0.93, material: "pearl")
        let ringColor = BalloonColor(key: "custom-ring", red: 0.62, green: 0.85, blue: 0.98, alpha: 0.90, material: "crystal")
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .positionedBirth(shape: .custom("custom:star"), color: starColor,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.22, y: 0.12), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .positionedBirth(shape: .custom("custom:ring"), color: ringColor,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.22, y: 0.12), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        for _ in 0..<75 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs)
        }
        #expect(snap.balloons.count == 2)
        for b in snap.balloons {
            #expect(b.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            #expect(Double(b.vertices.map(\.y).min()!) >= -0.3515)
        }

        let width = 1280, height = 720
        let tex = try makeRenderTarget(device: renderer.device, width: width, height: height)
        let origin = Vector2(x: -0.60, y: -0.40)
        let sizeMeters = Vector2(x: 1.20, y: 1.20 * Double(height) / Double(width))
        let ok = renderer.render(texture: tex, balloons: snap.balloons, windows: [], origin: origin, sizeMeters: sizeMeters)
        #expect(ok)
        var scratchBGRA = [UInt8]()
        var outRGB = [UInt8]()
        readBGRAOverCream(texture: tex, scratchBGRA: &scratchBGRA, outRGB: &outRGB)
        try writePNG(rgb: outRGB, width: width, height: height, to: Self.outDir.appendingPathComponent("phase4-svg-v2-metal.png"))
    }

    @Test("All 7 shapes render via Metal with uniform shoulder rim opacity (zero washed-out transparent band)")
    func testAllSevenShapesMetalShoulderOpacityUniform() throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        guard let renderer = BalloonRenderer() else {
            Issue.record("Metal device unavailable")
            return
        }
        let specs: [(BalloonShape, BalloonColor, Vector2)] = [
            (.round, BalloonColor(key: "rose", red: 0.98, green: 0.52, blue: 0.64, alpha: 0.88, material: "crystal"), Vector2(x: -0.60, y: 0.22)),
            (.donut, BalloonColor(key: "cyan", red: 0.14, green: 0.80, blue: 0.96, alpha: 0.88, material: "crystal"), Vector2(x: -0.18, y: 0.22)),
            (.heart, BalloonColor(key: "coral", red: 0.98, green: 0.40, blue: 0.44, alpha: 0.88, material: "crystal"), Vector2(x: 0.26, y: 0.22)),
            (.bunny, BalloonColor(key: "sky", red: 0.26, green: 0.76, blue: 0.98, alpha: 0.88, material: "crystal"), Vector2(x: 0.64, y: 0.22)),
            (.rabbitCookie, BalloonColor(key: "periwinkle", red: 0.50, green: 0.66, blue: 0.98, alpha: 0.88, material: "crystal"), Vector2(x: -0.44, y: -0.22)),
            (.notes, BalloonColor(key: "mint", red: 0.28, green: 0.84, blue: 0.78, alpha: 0.88, material: "crystal"), Vector2(x: 0.04, y: -0.22)),
            (.treble, BalloonColor(key: "pink", red: 0.96, green: 0.52, blue: 0.80, alpha: 0.88, material: "crystal"), Vector2(x: 0.48, y: -0.22)),
        ]
        for (sh, _, _) in specs {
            let url = Self.assetsV2Dir.appendingPathComponent("\(sh.rawValue).balloonmesh2")
            let v2 = try BalloonMeshAssetV2.load(Data(contentsOf: url))
            renderer.register(asset: v2.toLegacyAsset())
        }
        let settings = PhysicsSettings()
        let obs = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: BoardRect(x: -1.1, y: -0.6, width: 2.2, height: 1.2))])
        let world = SolverV3RuntimeWorld(settings: settings, assetsDirectory: Self.assetsV2Dir)
        let cmds: [WorldCommand] = specs.map { (sh, col, pos) in
            .positionedBirth(shape: sh, color: col, placement: PositionedBalloonBirth(position: pos, layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0))
        }
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: cmds)
        for _ in 0..<2 { snap = world.step(dt: 1.0 / 60.0, obstacles: obs) }
        #expect(snap.balloons.count == 7)
        for b in snap.balloons {
            let oc = b.loopSizes.first ?? b.lambdaPerVertex.count
            for j in 15...25 {
                #expect(b.lambdaPerVertex[j] <= 4.9, "\(b.shape) shoulder lambda spike at j=\(j): \(b.lambdaPerVertex[j])")
                #expect(b.lambdaPerVertex[oc - 1 - j] <= 4.9, "\(b.shape) shoulder lambda spike at j=\(oc - 1 - j): \(b.lambdaPerVertex[oc - 1 - j])")
            }
        }

        let width = 1440, height = 840
        let tex = try makeRenderTarget(device: renderer.device, width: width, height: height)
        let origin = Vector2(x: -0.90, y: -0.54)
        let sizeMeters = Vector2(x: 1.80, y: 1.80 * Double(height) / Double(width))
        let ok = renderer.render(texture: tex, balloons: snap.balloons, windows: [], origin: origin, sizeMeters: sizeMeters)
        #expect(ok)
        var scratchBGRA = [UInt8]()
        var outRGB = [UInt8]()
        readBGRAOverCream(texture: tex, scratchBGRA: &scratchBGRA, outRGB: &outRGB)
        try writePNG(rgb: outRGB, width: width, height: height, to: Self.outDir.appendingPathComponent("all7-metal-shoulder-opacity.png"))
    }
}
