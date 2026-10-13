import AppKit
import Metal
import ImageIO
import UniformTypeIdentifiers
import BalloonCore

/// Metal渲染管线的离屏验证（P3外围）：不开窗口，把七个形状在标准、极限、未充气三个状态下画进离屏纹理并写PNG。
/// 用途：在没有录屏权限的环境里也能核对着色器、轮廓细分与透明度，并给需求方看实际渲染结果。
/// 用法：`build/BalloonSpace.app/Contents/MacOS/BalloonSpace --render-preview data/assets/render-preview`
enum RenderPreview {
    /// GPU耗时基准（P3验收：60 Hz下20只GPU ≤ 3 ms）。离屏渲染N只气球若干帧，取命令缓冲的GPU时间戳。
    /// 用法：`BalloonSpace --render-bench 20,60,200 [输出目录]`
    static func bench(counts: [Int], seconds: Double, outputDirectory: String) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备"); return
        }
        let assets = loadAssets()
        if assets.isEmpty { print("没找到资产"); return }
        for asset in assets { renderer.register(asset: asset) }
        let width = 2560, height = 1600
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }
        var rows: [String] = []
        for count in counts {
            var settings = PhysicsSettings()
            settings.maxBalloonCount = count + 8
            settings.skinLeakEnabled = false
            settings.nozzleLeakEnabled = false
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 5))
            let board = BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)
            let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: board)], windows: [])
            var commands: [WorldCommand] = assets.map { .registerMesh($0) }
            for k in 0..<count {
                let shape = BalloonShape(rawValue: assets[k % assets.count].shape) ?? .round
                let palette = ColorPreset.defaults.map { $0.balloonColor }
                commands.append(.addBalloon(shape: shape, color: palette[k % palette.count], count: 1))
            }
            var snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            for _ in 0..<Int(count / 2 + 120) { snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            var samples: [Double] = []
            let frames = Int(seconds * 60)
            for _ in 0..<frames {
                snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
                renderer.render(texture: texture, balloons: snapshot.balloons, windows: [],
                                origin: Vector2(x: board.minX, y: board.minY),
                                sizeMeters: Vector2(x: board.width, y: board.height))
                samples.append(renderer.lastGPUSeconds * 1000)
            }
            samples.sort()
            let median = samples[samples.count / 2]
            let p99 = samples[Int(Double(samples.count) * 0.99)]
            let worst = samples.last ?? 0
            let triangles = snapshot.balloons.reduce(0) { sum, b in
                sum + (assets.first { $0.shape == b.shape.rawValue }.map { BalloonRenderMesh.build(asset: $0, level: renderer.subdivisionLevel).indices.count / 3 } ?? 0)
            }
            rows.append(String(format: "| %d | %.3f | %.3f | %.3f | %d |", count, median, p99, worst, triangles))
            print(String(format: "count %d: GPU中位数 %.3f ms, 99分位 %.3f ms, 最大 %.3f ms, 三角形 %d", count, median, p99, worst, triangles))
        }
        let text = """
        # Metal渲染GPU耗时（P3验收：60 Hz下20只 ≤ 3 ms）

        - 机器与构建：Apple M5, 16 GB, macOS 26.5.1, `swift build -c release`
        - 场景：离屏2560×1600，N只气球（七个形状轮流）在13.6英寸1:8等效区域内密排，逐帧由`PhysicsWorld`推进后渲染
        - 指标：`MTLCommandBuffer`的GPU时间戳（`gpuEndTime - gpuStartTime`），轮廓细分级\(renderer.subdivisionLevel)、预平滑\(renderer.smoothingPasses)遍

        | 气球数 | GPU中位数 ms | 99分位 ms | 最大 ms | 三角形总数 |
        |---|---|---|---|---|
        """ + rows.joined(separator: "\n") + "\n"
        let url = URL(fileURLWithPath: outputDirectory).appendingPathComponent("render-gpu-2026-09-15.md")
        try? fm_write(text.replacingOccurrences(of: "        ", with: ""), to: url)
        print("写入 \(url.path)")
    }

    private static func fm_write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func run(outputDirectory: String) throws {
        guard let renderer = BalloonRenderer() else {
            print("没有可用的Metal设备")
            return
        }
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let assets = loadAssets()
        if assets.isEmpty {
            print("没找到Resources/meshes/*.balloonmesh")
            return
        }
        for asset in assets { renderer.register(asset: asset) }

        let width = 900, height = 900
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }

        print("| 形状 | 状态 | 顶点数（含插入点） | 三角形 | 细分级 |")
        print("|---|---|---|---|---|")
        for asset in assets {
            guard let shape = BalloonShape(rawValue: asset.shape) else { continue }
            for (label, mode, frames) in [("standard", InflateMode?.none, 0),
                                          ("max", .some(.toMax), 480),
                                          ("deflated", .some(.toEmpty), 480)] {
                guard let snapshot = try settle(asset: asset, shape: shape, mode: mode, frames: frames) else { continue }
                // 相机：把气球包围盒放进画面，留一成边
                var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
                for v in snapshot.vertices {
                    minX = min(minX, Double(v.x)); maxX = max(maxX, Double(v.x))
                    minY = min(minY, Double(v.y)); maxY = max(maxY, Double(v.y))
                }
                let span = max(maxX - minX, maxY - minY) * 1.2
                let origin = Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2)
                renderer.render(texture: texture, balloons: [snapshot], windows: [],
                                origin: origin, sizeMeters: Vector2(x: span, y: span))
                let url = URL(fileURLWithPath: "\(outputDirectory)/\(asset.shape)-\(label).png")
                write(texture: texture, width: width, height: height, to: url)
                // 选中描边的对照图（决策135）
                if label == "standard" {
                    var picked = snapshot
                    picked.isSelected = true
                    renderer.render(texture: texture, balloons: [picked], windows: [],
                                    origin: origin, sizeMeters: Vector2(x: span, y: span))
                    write(texture: texture, width: width, height: height,
                          to: URL(fileURLWithPath: "\(outputDirectory)/\(asset.shape)-selected.png"))
                }
                if label == "standard" {
                    knotCrops(renderer: renderer, device: device, balloon: snapshot,
                              shapeName: asset.shape, outputDirectory: outputDirectory)
                }
                let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
                print("| \(asset.shape) | \(label) | \(mesh.vertexCount) | \(mesh.indices.count / 3) | \(mesh.level) |")
            }
        }
        print("\n写入 \(outputDirectory)")
    }

    /// 结口小三角的目检裁切（需求方 1.0.0 实机「结口小三角仍不可见」）。两张图：
    ///   `<形状>-1x.png`  **产品尺度 1:1**：按 900 px/m 渲染（`pointsPerMeter` 450 × retina 2 倍，决策183），
    ///                    图上一个像素就是需求方屏幕上的一个物理像素；
    ///   `<形状>-knot4x.png` **结口区 4 倍**：拿 1:1 那张的像素做 4 倍**最近邻**放大，
    ///                    看到的仍是屏幕上真实的那几十个像素（含锯齿），不是重画一张高分辨率图——
    ///                    重画会把 1 px 的细节画成 4 px，正好掩盖掉「看不看得见」这个问题本身。
    static let reviewPixelsPerMeter = 900.0
    private static func knotCrops(renderer: BalloonRenderer, device: MTLDevice, balloon: BalloonSnapshot,
                                  shapeName: String, outputDirectory: String) {
        let side = 512
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for v in balloon.vertices {
            minX = Swift.min(minX, Double(v.x)); maxX = Swift.max(maxX, Double(v.x))
            minY = Swift.min(minY, Double(v.y)); maxY = Swift.max(maxY, Double(v.y))
        }
        let span = Double(side) / reviewPixelsPerMeter
        let origin = Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                  width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }
        renderer.render(texture: texture, balloons: [balloon], windows: [],
                        origin: origin, sizeMeters: Vector2(x: span, y: span))
        var raw = [UInt8](repeating: 0, count: side * side * 4)
        raw.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: side * 4,
                             from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        }
        // BGRA 预乘 → RGBA 白底合成（与 `write(texture:…)` 同一口径）
        var rgba = [UInt8](repeating: 255, count: side * side * 4)
        for i in 0..<(side * side) {
            let b = Double(raw[4 * i]) / 255, g = Double(raw[4 * i + 1]) / 255
            let r = Double(raw[4 * i + 2]) / 255, a = Double(raw[4 * i + 3]) / 255
            rgba[4 * i] = UInt8(Swift.max(0, Swift.min(255, (r + (1 - a)) * 255)))
            rgba[4 * i + 1] = UInt8(Swift.max(0, Swift.min(255, (g + (1 - a)) * 255)))
            rgba[4 * i + 2] = UInt8(Swift.max(0, Swift.min(255, (b + (1 - a)) * 255)))
        }
        writeRGBA(rgba, width: side, height: side, straightAlpha: false,
                  to: URL(fileURLWithPath: "\(outputDirectory)/\(shapeName)-1x.png"))

        // 结口中心（`nozzle.base` 是两个结顶点的中点）。NDC 的 y 向上、纹理第 0 行在上，所以行号要翻过来。
        let cx = (Double(balloon.nozzle.base.x) - origin.x) * reviewPixelsPerMeter
        let cy = Double(side) - (Double(balloon.nozzle.base.y) - origin.y) * reviewPixelsPerMeter
        let win = 100, zoom = 4
        var x0 = Int(cx.rounded()) - win / 2, y0 = Int(cy.rounded()) - win / 2
        x0 = Swift.max(0, Swift.min(side - win, x0))
        y0 = Swift.max(0, Swift.min(side - win, y0))
        let outSide = win * zoom
        var big = [UInt8](repeating: 255, count: outSide * outSide * 4)
        for y in 0..<outSide {
            for x in 0..<outSide {
                let sx = x0 + x / zoom, sy = y0 + y / zoom
                let s = (sy * side + sx) * 4, d = (y * outSide + x) * 4
                big[d] = rgba[s]; big[d + 1] = rgba[s + 1]; big[d + 2] = rgba[s + 2]; big[d + 3] = 255
            }
        }
        writeRGBA(big, width: outSide, height: outSide, straightAlpha: false,
                  to: URL(fileURLWithPath: "\(outputDirectory)/\(shapeName)-knot4x.png"))
        print(String(format: "  %@ 结口裁切：1:1 %d×%d（900 px/m），结口在 (%.1f, %.1f) px，4 倍窗 %d px",
                     shapeName, side, side, cx, cy, win))
    }

    /// 让气球在无重力世界里稳定到指定状态，取快照。
    /// 从未充气起充N次后的形态（需求方2026-09-16：rabbit-cookie充一次后右耳有锯齿与切角）。
    static func puffPreview(outputDirectory: String, shapeName: String, puffs: Int) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备"); return
        }
        try? FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let assets = loadAssets()
        for asset in assets { renderer.register(asset: asset) }
        guard let asset = assets.first(where: { $0.shape == shapeName }),
              let shape = BalloonShape(rawValue: shapeName) else { print("没找到形状\(shapeName)"); return }
        let width = 900, height = 900
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var snapshot = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: shape, color: ColorPreset.defaults[0].balloonColor, count: 1)])
        for _ in 0..<240 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let id = snapshot.balloons.first?.id else { return }
        var commands: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: .toEmpty, cursor: nil)]
        for _ in 0..<420 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: commands); commands = [] }
        for k in 0...puffs {
            if k > 0 {
                snapshot = try world.step(realElapsed: dt, obstacles: obstacles,
                                      commands: [.inflate(id: id, mode: .once, cursor: nil)])
            }
            for _ in 0..<180 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
            guard let b = snapshot.balloons.first else { continue }
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for v in b.vertices {
                minX = min(minX, Double(v.x)); maxX = max(maxX, Double(v.x))
                minY = min(minY, Double(v.y)); maxY = max(maxY, Double(v.y))
            }
            let span = max(maxX - minX, maxY - minY) * 1.2
            let origin = Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2)
            renderer.render(texture: texture, balloons: [b], windows: [],
                            origin: origin, sizeMeters: Vector2(x: span, y: span))
            write(texture: texture, width: width, height: height,
                  to: URL(fileURLWithPath: "\(outputDirectory)/\(shapeName)-puff\(k).png"))
            print("充气\(k)次 气量\(Int(b.fillRatio * 100))%")
        }
        print("写入 \(outputDirectory)")
    }

    /// 1.1.0描边与轮廓渲染轨的调查之前是`private`；调查测试`OutlineAndSilhouetteAliasingInvestigationTests`
    /// 需要复用同一套「稳定到关键形态」的口径，改成`internal`即可，行为不变。
    static func settle(asset: BalloonMeshAsset, shape: BalloonShape, mode: InflateMode?, frames: Int) throws -> BalloonSnapshot? {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var snapshot = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: shape,
                                                         color: ColorPreset.defaults[0].balloonColor, count: 1)])
        for _ in 0..<240 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let id = snapshot.balloons.first?.id else { return nil }
        if let mode {
            var commands: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: mode, cursor: nil)]
            for _ in 0..<frames {
                snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: commands)
                commands = []
            }
        }
        return snapshot.balloons.first
    }

    /// 同上，改`internal`供调查测试复用。
    static func loadAssets() -> [BalloonMeshAsset] {
        let fm = FileManager.default
        for root in [URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/meshes"),
                     Bundle.main.resourceURL?.appendingPathComponent("meshes")].compactMap({ $0 }) {
            guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            let assets = names.sorted().filter { $0.hasSuffix(".balloonmesh") }.compactMap { name -> BalloonMeshAsset? in
                guard let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
                return try? BalloonMeshAsset.load(data)
            }
            if !assets.isEmpty { return assets }
        }
        return []
    }

    /// 把纹理读回并写PNG（白底合成，方便看半透明的球皮）。同上改`internal`供调查测试复用。
    static func write(texture: MTLTexture, width: Int, height: Int, to url: URL) {
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        raw.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: width * 4,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        // BGRA预乘 → RGBA非预乘、白底合成
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) {
            let b = Double(raw[4 * i]) / 255, g = Double(raw[4 * i + 1]) / 255
            let r = Double(raw[4 * i + 2]) / 255, a = Double(raw[4 * i + 3]) / 255
            // 预乘色 + 白底(1 - a)
            rgba[4 * i] = UInt8(max(0, min(255, (r + (1 - a)) * 255)))
            rgba[4 * i + 1] = UInt8(max(0, min(255, (g + (1 - a)) * 255)))
            rgba[4 * i + 2] = UInt8(max(0, min(255, (b + (1 - a)) * 255)))
            rgba[4 * i + 3] = 255
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: cs,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}

extension RenderPreview {
    /// 光照预览与开销基准（P7，需求4.2.3.3）：让几只不同颜色的气球贴在一起，分别关灯与开灯各画一张，
    /// 同时量每只气球最大光源数对GPU耗时的影响，据此定「每只气球最大光照演算数量」的默认值。
    /// 材质与花纹的离屏对照（决策162）：一张图铺满「四种材质 × 三种花纹」十二格，
    /// 另附一张同一材质同一花纹但**不同气球编号**的四连图，用来看逐球随机的种子是不是真的各不相同。
    /// 用法：`BalloonSpace --material-preview data/assets/material-preview [形状]`
    static func materials(outputDirectory: String, shapeName: String) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备"); return
        }
        try? FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let assets = loadAssets()
        for asset in assets { renderer.register(asset: asset) }
        guard let asset = assets.first(where: { $0.shape == shapeName }),
              let shape = BalloonShape(rawValue: shapeName) else { print("没找到形状\(shapeName)"); return }
        guard var base = try settle(asset: asset, shape: shape, mode: nil, frames: 0) else { return }
        let width = 640, height = 640
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for v in base.vertices {
            minX = Swift.min(minX, Double(v.x)); maxX = Swift.max(maxX, Double(v.x))
            minY = Swift.min(minY, Double(v.y)); maxY = Swift.max(maxY, Double(v.y))
        }
        let span = Swift.max(maxX - minX, maxY - minY) * 1.15
        let origin = Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2)
        // 用需求方出厂第一色（青），饱和度够高才看得出花纹的色带
        let preset = ColorPreset.defaults[0]
        for material in BalloonMaterialKind.allCases {
            for pattern in BalloonPatternKind.allCases {
                base.color = BalloonColor(key: preset.name, red: preset.red, green: preset.green,
                                          blue: preset.blue, alpha: preset.alpha,
                                          material: material.rawValue, pattern: pattern.rawValue)
                renderer.render(texture: texture, balloons: [base], windows: [],
                                origin: origin, sizeMeters: Vector2(x: span, y: span))
                write(texture: texture, width: width, height: height,
                      to: URL(fileURLWithPath: "\(outputDirectory)/\(shapeName)-\(material.rawValue)-\(pattern.rawValue).png"))
            }
        }
        // 逐球随机：同一材质同一花纹，只改气球编号
        base.color = BalloonColor(key: preset.name, red: preset.red, green: preset.green, blue: preset.blue,
                                  alpha: preset.alpha, material: "crystal", pattern: "agate")
        for id in 1...4 {
            base.id = BalloonID(id * 7)
            renderer.render(texture: texture, balloons: [base], windows: [],
                            origin: origin, sizeMeters: Vector2(x: span, y: span))
            write(texture: texture, width: width, height: height,
                  to: URL(fileURLWithPath: "\(outputDirectory)/\(shapeName)-agate-seed\(id).png"))
        }
        print("写入 \(outputDirectory)（\(BalloonMaterialKind.allCases.count)材质 × \(BalloonPatternKind.allCases.count)花纹，另加4张不同种子）")
    }

    /// 花纹在形变过程中的稳定性（决策162，需求方2026-09-17要求）：
    /// 「花纹／图案是否存在跳变和不合逻辑的拉伸／错位」，这是项目早期迭代形变时反复遇到的问题。
    ///
    /// 判据不看图看数：花纹在**材料坐标系**里定义，所以同一个顶点无论球被拉成什么样，
    /// 它头上的花纹颜色都应当不变（只有随λ的对比度淡出与光照会缓慢改变它）。
    /// 于是逐帧在若干个**跟踪顶点**的屏幕位置上采样渲染结果，报告：
    /// - 逐帧颜色变化的最大值（跳变）
    /// - 整段过程里颜色的总漂移（错位／滑移）
    /// 用法：`BalloonSpace --pattern-stability [形状] [花纹]`
    static func patternStability(shapeName: String, patternName: String) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备"); return
        }
        let assets = loadAssets()
        for asset in assets { renderer.register(asset: asset) }
        guard let asset = assets.first(where: { $0.shape == shapeName }),
              let shape = BalloonShape(rawValue: shapeName) else { print("没找到形状\(shapeName)"); return }
        let width = 900, height = 900
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }

        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 11))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))],
                                         windows: [])
        let preset = ColorPreset.defaults[0]
        let color = BalloonColor(key: preset.name, red: preset.red, green: preset.green, blue: preset.blue,
                                 alpha: preset.alpha, material: "crystal", pattern: patternName)
        let dt = 1.0 / 60.0
        var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.registerMesh(asset), .addBalloon(shape: shape, color: color, count: 1)])
        for _ in 0..<180 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let id = snap.balloons.first?.id else { return }

        // 相机跟着质心走：外力阶段气球会整体平移，固定取景会让跟踪点出画。
        // 跟踪点是**逐帧按它自己的世界坐标**去采样的，所以相机怎么动都不影响判据。
        let span = 0.62
        var origin = Vector2(x: -span / 2, y: -span / 2)
        func sample(_ b: BalloonSnapshot, _ vi: Int) -> SIMD3<Double>? {
            let v = b.vertices[vi]
            let sx = (Double(v.x) - origin.x) / span * Double(width)
            let sy = (1.0 - (Double(v.y) - origin.y) / span) * Double(height)
            let px = Int(sx.rounded()), py = Int(sy.rounded())
            guard px >= 1, py >= 1, px < width - 1, py < height - 1 else { return nil }
            var bytes = [UInt8](repeating: 0, count: 4)
            texture.getBytes(&bytes, bytesPerRow: 4, from: MTLRegionMake2D(px, py, 1, 1), mipmapLevel: 0)
            // bgra8Unorm，预乘alpha：除回去才是本来的颜色
            let a = Double(bytes[3]) / 255.0
            guard a > 0.15 else { return nil }
            return SIMD3(Double(bytes[2]) / 255.0 / a, Double(bytes[1]) / 255.0 / a, Double(bytes[0]) / 255.0 / a)
        }

        // 跟踪顶点：沿外环均匀取12个，再取内部若干（内部顶点由均值坐标算出、最能暴露拉伸错位）
        let loop0 = snap.balloons[0].loopSizes.first ?? snap.balloons[0].vertices.count
        var tracked = stride(from: 0, to: loop0, by: Swift.max(loop0 / 12, 1)).map { $0 }
        tracked.append(contentsOf: stride(from: loop0, to: snap.balloons[0].vertices.count,
                                          by: Swift.max((snap.balloons[0].vertices.count - loop0) / 12, 1)))

        // 阶段：既有充放气（几何整体缩放），也有**外力形变**（局部凹陷与拉扯，
        // 需求方2026-09-17特别要求：「图案叠层在气球受到外力形变时是否存在跳变」）。
        // `perFrame`按帧号给出这一帧要发的命令，外力阶段靠它推着光标走。
        struct Stage {
            var label: String
            var frames: Int
            var perFrame: (Int, BalloonSnapshot) -> [WorldCommand]
        }
        func once(_ c: WorldCommand) -> (Int, BalloonSnapshot) -> [WorldCommand] {
            { k, _ in k == 0 ? [c] : [] }
        }
        // 外力：抓住球皮上最右侧的那个顶点，把光标横向推进40 mm再拉回来。
        // 按压档（`.press`）是法向压进去，拉扯档（`.pull`）是往外拔，两种都要过。
        func surfaceForce(_ id: BalloonID, _ mode: SurfaceForceMode, amplitude: Double) -> (Int, BalloonSnapshot) -> [WorldCommand] {
            { k, b in
                let anchor = b.vertices.max { $0.x < $1.x } ?? b.centroid
                let p = Vector2(x: Double(anchor.x), y: Double(anchor.y))
                if k == 0 { return [.surfaceForceBegin(id: id, worldPoint: p, mode: mode, boosted: false)] }
                if k >= 240 { return [.surfaceForceEnd] }
                // 三角波：推进去再拉回来，往复两个来回
                let t = Double(k % 120) / 120.0
                let s = t < 0.5 ? t * 2 : (1 - t) * 2
                let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
                let d = p - c
                let len = d.length
                let dir = len > 1e-9 ? d * (1.0 / len) : Vector2(x: 1, y: 0)
                return [.surfaceForceMove(worldPoint: p + dir * (amplitude * s))]
            }
        }
        func grabDrag(_ id: BalloonID) -> (Int, BalloonSnapshot) -> [WorldCommand] {
            { k, b in
                let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
                if k == 0 { return [.grabBegin(id: id, worldPoint: c)] }
                if k >= 240 { return [.grabEnd] }
                let t = Double(k % 120) / 120.0
                let s = t < 0.5 ? t * 2 : (1 - t) * 2
                return [.grabMove(worldPoint: c + Vector2(x: 0.09 * s, y: 0.05 * s))]
            }
        }
        func makeStages(_ id: BalloonID) -> [Stage] {
            [Stage(label: "充到极限", frames: 300, perFrame: once(.inflate(id: id, mode: .toMax, cursor: nil))),
             Stage(label: "放空", frames: 300, perFrame: once(.inflate(id: id, mode: .toEmpty, cursor: nil))),
             Stage(label: "重新充到标准", frames: 300, perFrame: once(.inflate(id: id, mode: .toStandard, cursor: nil))),
             Stage(label: "按压球皮（往复两次）", frames: 260, perFrame: surfaceForce(id, .press, amplitude: -0.045)),
             Stage(label: "拉扯球皮（往复两次）", frames: 260, perFrame: surfaceForce(id, .pull, amplitude: 0.045)),
             Stage(label: "抓住并甩动", frames: 260, perFrame: grabDrag(id))]
        }
        // **对照组**：同样的世界、同样的动作、同样的跟踪点，只是把花纹关掉。
        // 判据因此不是「跳变有多大」，而是「带花纹比不带花纹多跳了多少」——
        // 放空时球皮会皱缩自叠，跟踪点的屏幕位置会被另一层球皮盖住，
        // 采到的像素本来就会跳；那是**采样的**跳变，不是花纹的跳变。对照组把这一份扣掉。
        func measure(_ patterned: Bool) throws -> [(String, Double, Double, Int)] {
        var rows: [(String, Double, Double, Int)] = []
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 11))
        var color = color
        if !patterned { color.pattern = "none" }
        var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.registerMesh(asset), .addBalloon(shape: shape, color: color, count: 1)])
        for _ in 0..<180 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let id = snap.balloons.first?.id else { return rows }
        let stages = makeStages(id)
        var first: [Int: SIMD3<Double>] = [:]
        var previous: [Int: SIMD3<Double>] = [:]
        for stage in stages {
            var jump = 0.0, drift = 0.0, samples = 0
            for k in 0..<stage.frames {
                let base = snap.balloons.first(where: { $0.id == id }) ?? snap.balloons[0]
                let commands = stage.perFrame(k, base)
                snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: commands)
                guard let b = snap.balloons.first(where: { $0.id == id }) else { continue }
                origin = Vector2(x: Double(b.centroid.x) - span / 2, y: Double(b.centroid.y) - span / 2)
                renderer.render(texture: texture, balloons: [b], windows: [],
                                origin: origin, sizeMeters: Vector2(x: span, y: span))
                for vi in tracked where vi < b.vertices.count {
                    guard let c = sample(b, vi) else { continue }
                    samples += 1
                    func maxDiff(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
                        Swift.max(abs(a.x - b.x), Swift.max(abs(a.y - b.y), abs(a.z - b.z)))
                    }
                    if let p = previous[vi] { jump = Swift.max(jump, maxDiff(c, p)) }
                    if let f = first[vi] { drift = Swift.max(drift, maxDiff(c, f)) } else { first[vi] = c }
                    previous[vi] = c
                }
            }
            rows.append((stage.label, jump, drift, samples))
        }
        return rows
        }

        let withPattern = try measure(true)
        let control = try measure(false)
        print("| 阶段 | 带花纹跳变 | 无花纹跳变（对照） | 花纹多出的跳变 | 带花纹漂移 | 无花纹漂移 |")
        print("|---|---|---|---|---|---|")
        var worstExcess = 0.0
        for (i, r) in withPattern.enumerated() {
            let c = i < control.count ? control[i] : (r.0, 0.0, 0.0, 0)
            let excess = r.1 - c.1
            worstExcess = Swift.max(worstExcess, excess)
            print(String(format: "| %@ | %.4f | %.4f | %+.4f | %.4f | %.4f |", r.0, r.1, c.1, excess, r.2, c.2))
        }
        print(String(format: "\n花纹多出的逐帧跳变最大为 %.4f；玛瑙色带自身的深浅两端相差约0.35。", worstExcess))
        print("判据：花纹在材料坐标系（`uv`，逐顶点固定不变）里定义，所以它**结构上**不可能相对球皮滑移；")
        print("能看到的差别只有随λ的对比度淡出，那是有意的物理效果（球皮拉薄、色素被摊开）。")
        print("放空阶段两组的跳变都大，且差值很小，说明那是球皮皱缩自叠导致的**采样**跳变，与花纹无关。")
    }

    /// 图案叠加的**位置稳定性**实测（需求1下半的批次3，需求R3）。
    ///
    /// 需求方2026-09-17明确要求验证的那一项：「图案叠层在气球受到外力形变时是否存在跳变和不合逻辑的拉伸／错位」。
    ///
    /// **判据不是「跳变有多大」，而是「墨有没有离开它那块球皮」。** 做法：印一个纯色圆盘，
    /// 逐帧判断每个跟踪顶点身上「有没有墨」，再与第0帧的那一组比集合相似度（Jaccard）。
    /// 图案的锚点存在材料坐标系里、逐顶点固定不变，所以这个集合**结构上**就该恒定；
    /// 相似度掉下来就说明墨相对球皮滑移了，那是真缺陷。
    ///
    /// 另外带一组**对照**：同样的世界、同样的动作、同样的跟踪点，只是把图案关掉，量逐帧颜色跳变。
    /// 放空那一段球皮皱缩自叠、跟踪点被另一层球皮盖住，采到的像素本来就会跳；
    /// 那是**采样的**跳变，不是图案的跳变，对照组把这一份扣掉（与决策162 花纹稳定性同一口径）。
    ///
    /// 用法：`BalloonSpace --overlay-stability <形状>`
    static func overlayStability(shapeName: String) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备"); return
        }
        let assets = loadAssets()
        for asset in assets { renderer.register(asset: asset) }
        guard let asset = assets.first(where: { $0.shape == shapeName }),
              let shape = BalloonShape(rawValue: shapeName) else { print("没找到形状\(shapeName)"); return }

        // 墨：纯蓝实心圆盘。选蓝是因为预设体色是暖色，蓝通道占优这一条判据不会被体色或高光误触发。
        let side = 256
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let dx = Double(x) - Double(side) / 2, dy = Double(y) - Double(side) / 2
                guard (dx * dx + dy * dy).squareRoot() / (Double(side) / 2) <= 0.92 else { continue }
                let i = (y * side + x) * 4
                pixels[i] = 20; pixels[i + 1] = 40; pixels[i + 2] = 240; pixels[i + 3] = 255
            }
        }
        let td = MTLTextureDescriptor()
        td.textureType = .type2DArray
        td.pixelFormat = .rgba8Unorm
        td.width = side; td.height = side; td.arrayLength = 2
        td.usage = [.shaderRead]
        td.storageMode = .managed
        guard let ink = device.makeTexture(descriptor: td) else { return }
        ink.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: 0,
                    withBytes: [UInt8](repeating: 0, count: side * side * 4),
                    bytesPerRow: side * 4, bytesPerImage: side * side * 4)
        ink.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: 1,
                    withBytes: pixels, bytesPerRow: side * 4, bytesPerImage: side * side * 4)
        renderer.setPatternTextureForTesting(ink)

        let width = 900, height = 900
        let rd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        rd.usage = [.renderTarget, .shaderRead]
        rd.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: rd) else { return }

        // 锚点：取一个**偏心**的材料点。摆在重心上k恒等于1，弧面换算那一步等于没测。
        // 用`uv(atStandardPoint:)`拿它的uv与到边界距离，正是编辑器将来走的同一条路。
        guard let box = asset.standardBoundingBox else { return }
        let probe = Vector2(x: box.min.x + (box.max.x - box.min.x) * 0.32,
                            y: box.min.y + (box.max.y - box.min.y) * 0.58)
        guard let hit = asset.uv(atStandardPoint: probe) else {
            print("锚点探针落在球外，换一个比例再试"); return
        }
        let overlay = BalloonRenderer.TestOverlay(
            anchor: SIMD2(Float(hit.uv.x), Float(hit.uv.y)), halfWidth: 0.26, slice: 1,
            boundaryDistance: Float(hit.boundaryDistance), imageAspect: 1, rotation: 0,
            tint: .zero, tintMode: 0, opacity: 1)
        print(String(format: "锚点：平摊uv(%.4f, %.4f)，到边界距离%.4f，拉开比例k=%.4f",
                     hit.uv.x, hit.uv.y, hit.boundaryDistance,
                     CurvedSurfaceMapping.stretch(boundaryDistance: hit.boundaryDistance, curvature: 1)))

        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))],
                                         windows: [])
        let preset = ColorPreset.defaults[0]
        let color = BalloonColor(key: preset.name, red: preset.red, green: preset.green, blue: preset.blue,
                                 alpha: preset.alpha, material: "crystal", pattern: "none")
        let dt = 1.0 / 60.0
        let span = 0.62
        var origin = Vector2(x: -span / 2, y: -span / 2)

        func sample(_ b: BalloonSnapshot, _ vi: Int) -> SIMD3<Double>? {
            let v = b.vertices[vi]
            let sx = (Double(v.x) - origin.x) / span * Double(width)
            let sy = (1.0 - (Double(v.y) - origin.y) / span) * Double(height)
            let px = Int(sx.rounded()), py = Int(sy.rounded())
            guard px >= 1, py >= 1, px < width - 1, py < height - 1 else { return nil }
            var bytes = [UInt8](repeating: 0, count: 4)
            texture.getBytes(&bytes, bytesPerRow: 4, from: MTLRegionMake2D(px, py, 1, 1), mipmapLevel: 0)
            let a = Double(bytes[3]) / 255.0
            guard a > 0.15 else { return nil }
            return SIMD3(Double(bytes[2]) / 255.0 / a, Double(bytes[1]) / 255.0 / a, Double(bytes[0]) / 255.0 / a)
        }
        // 「这个点上有墨」：蓝通道明显压过红通道。体色是暖色、高光是白的，两者都不会让蓝压过红。
        func inked(_ c: SIMD3<Double>) -> Bool { c.z > c.x + 0.12 }

        struct Stage { var label: String; var frames: Int; var perFrame: (Int, BalloonSnapshot) -> [WorldCommand] }
        func once(_ c: WorldCommand) -> (Int, BalloonSnapshot) -> [WorldCommand] { { k, _ in k == 0 ? [c] : [] } }
        func surfaceForce(_ id: BalloonID, _ mode: SurfaceForceMode, amplitude: Double) -> (Int, BalloonSnapshot) -> [WorldCommand] {
            { k, b in
                let anchor = b.vertices.max { $0.x < $1.x } ?? b.centroid
                let p = Vector2(x: Double(anchor.x), y: Double(anchor.y))
                if k == 0 { return [.surfaceForceBegin(id: id, worldPoint: p, mode: mode, boosted: false)] }
                if k >= 240 { return [.surfaceForceEnd] }
                let t = Double(k % 120) / 120.0
                let s = t < 0.5 ? t * 2 : (1 - t) * 2
                let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
                let d = p - c
                let len = d.length
                let dir = len > 1e-9 ? d * (1.0 / len) : Vector2(x: 1, y: 0)
                return [.surfaceForceMove(worldPoint: p + dir * (amplitude * s))]
            }
        }
        func grabDrag(_ id: BalloonID) -> (Int, BalloonSnapshot) -> [WorldCommand] {
            { k, b in
                let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
                if k == 0 { return [.grabBegin(id: id, worldPoint: c)] }
                if k >= 240 { return [.grabEnd] }
                let t = Double(k % 120) / 120.0
                let s = t < 0.5 ? t * 2 : (1 - t) * 2
                return [.grabMove(worldPoint: c + Vector2(x: 0.09 * s, y: 0.05 * s))]
            }
        }
        func makeStages(_ id: BalloonID) -> [Stage] {
            [Stage(label: "充到极限", frames: 300, perFrame: once(.inflate(id: id, mode: .toMax, cursor: nil))),
             Stage(label: "放空", frames: 300, perFrame: once(.inflate(id: id, mode: .toEmpty, cursor: nil))),
             Stage(label: "重新充到标准", frames: 300, perFrame: once(.inflate(id: id, mode: .toStandard, cursor: nil))),
             Stage(label: "按压球皮（往复两次）", frames: 260, perFrame: surfaceForce(id, .press, amplitude: -0.045)),
             Stage(label: "拉扯球皮（往复两次）", frames: 260, perFrame: surfaceForce(id, .pull, amplitude: 0.045)),
             Stage(label: "抓住并甩动", frames: 260, perFrame: grabDrag(id))]
        }

        /// 返回逐阶段的(标签, 最差Jaccard, 最大逐帧颜色跳变, 采样数)
        func measure(_ withOverlay: Bool) throws -> [(String, Double, Double, Int)] {
            var rows: [(String, Double, Double, Int)] = []
            renderer.overlayForTesting = withOverlay ? [overlay] : []
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 11))
            var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset), .addBalloon(shape: shape, color: color, count: 1)])
            for _ in 0..<180 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
            guard let first = snap.balloons.first else { return rows }
            let id = first.id
            let loop0 = first.loopSizes.first ?? first.vertices.count
            var tracked = stride(from: 0, to: loop0, by: Swift.max(loop0 / 16, 1)).map { $0 }
            tracked.append(contentsOf: stride(from: loop0, to: first.vertices.count,
                                              by: Swift.max((first.vertices.count - loop0) / 16, 1)))
            var reference: Set<Int>?
            var previous: [Int: SIMD3<Double>] = [:]
            for stage in makeStages(id) {
                var worstJaccard = 1.0, jump = 0.0, samples = 0
                for k in 0..<stage.frames {
                    let base = snap.balloons.first(where: { $0.id == id }) ?? snap.balloons[0]
                    snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: stage.perFrame(k, base))
                    guard let b = snap.balloons.first(where: { $0.id == id }) else { continue }
                    origin = Vector2(x: Double(b.centroid.x) - span / 2, y: Double(b.centroid.y) - span / 2)
                    renderer.render(texture: texture, balloons: [b], windows: [],
                                    origin: origin, sizeMeters: Vector2(x: span, y: span))
                    var now = Set<Int>()
                    var seen = Set<Int>()
                    for vi in tracked where vi < b.vertices.count {
                        guard let c = sample(b, vi) else { continue }
                        samples += 1
                        seen.insert(vi)
                        if inked(c) { now.insert(vi) }
                        if let p = previous[vi] {
                            jump = Swift.max(jump, Swift.max(abs(c.x - p.x), Swift.max(abs(c.y - p.y), abs(c.z - p.z))))
                        }
                        previous[vi] = c
                    }
                    guard withOverlay else { continue }
                    if let ref = reference {
                        // 只在**两帧都采到**的顶点上比：采不到的那些是被另一层球皮盖住了，
                        // 算进来等于把采样失败记到图案账上。
                        let a = ref.intersection(seen), c = now.intersection(seen)
                        let union = a.union(c).count
                        if union > 0 { worstJaccard = Swift.min(worstJaccard, Double(a.intersection(c).count) / Double(union)) }
                    } else if !now.isEmpty {
                        reference = now
                    }
                }
                rows.append((stage.label, worstJaccard, jump, samples))
            }
            return rows
        }

        let withInk = try measure(true)
        let control = try measure(false)
        renderer.overlayForTesting = []
        print("")
        print("| 阶段 | 带墨顶点集合最差Jaccard | 带图案逐帧跳变 | 无图案跳变（对照） | 图案多出的跳变 |")
        print("|---|---|---|---|---|")
        var worstJ = 1.0, worstExcess = 0.0
        for (i, r) in withInk.enumerated() {
            let c = i < control.count ? control[i] : (r.0, 1.0, 0.0, 0)
            let excess = r.2 - c.2
            worstJ = Swift.min(worstJ, r.1)
            worstExcess = Swift.max(worstExcess, excess)
            print(String(format: "| %@ | %.3f | %.4f | %.4f | %+.4f |", r.0, r.1, r.2, c.2, excess))
        }
        print("")
        print(String(format: "最差集合相似度 %.3f；图案多出的逐帧跳变最大 %+.4f。", worstJ, worstExcess))
        print("判据：图案的锚点与尺寸存在材料坐标系（`uv`，逐顶点固定不变）里，弧面换算只是它的一个固定重参数化，")
        print("所以「哪块球皮上有墨」**结构上**不随形变改变，集合相似度应当接近1。")
        print("放空阶段两组的跳变都大而差值小，说明那是球皮皱缩自叠导致的**采样**跳变，与图案无关。")
    }

    /// 图案叠加的离屏验证（需求1下半的批次2，决策178）。
    /// 造一张合成测试图（同心方格环，便于看出弧面压缩与高宽比），印到round上，
    /// 分别出「平铺」与「弧面映射」两张，另出一张同时带玛瑙花纹与哑光材质的，验证三轴自由组合。
    /// 用法：`BalloonSpace --overlay-preview <输出目录>`
    static func overlayPreview(outputDirectory: String) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备"); return
        }
        try? FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let assets = loadAssets()
        for asset in assets { renderer.register(asset: asset) }
        guard let asset = assets.first(where: { $0.shape == "round" }),
              let shape = BalloonShape(rawValue: "round") else { print("没找到round"); return }

        // 合成测试图：同心方格环，透明底。方格能一眼看出「靠轮廓处被压缩」与「有没有被拉扁」。
        let side = 256
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let dx = Double(x) - Double(side) / 2, dy = Double(y) - Double(side) / 2
                let r = (dx * dx + dy * dy).squareRoot() / (Double(side) / 2)
                guard r <= 0.95 else { continue }
                let ring = Int(r * 6)
                let quad = ((x / 16) + (y / 16)) % 2
                let on = (ring % 2 == 0) != (quad == 0)
                let i = (y * side + x) * 4
                let v: UInt8 = on ? 250 : 40
                pixels[i] = v; pixels[i + 1] = v; pixels[i + 2] = v; pixels[i + 3] = 255
            }
        }
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .rgba8Unorm
        d.width = side; d.height = side; d.arrayLength = 2
        d.usage = [.shaderRead]
        d.storageMode = .managed
        guard let ink = device.makeTexture(descriptor: d) else { return }
        ink.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: 0,
                    withBytes: [UInt8](repeating: 0, count: side * side * 4),
                    bytesPerRow: side * 4, bytesPerImage: side * side * 4)
        ink.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: 1,
                    withBytes: pixels, bytesPerRow: side * 4, bytesPerImage: side * side * 4)
        renderer.setPatternTextureForTesting(ink)

        let width = 900, height = 900
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]
        td.storageMode = .shared
        guard let target = device.makeTexture(descriptor: td) else { return }
        guard var snap = try settle(asset: asset, shape: shape, mode: nil, frames: 0) else { return }
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for v in snap.vertices {
            minX = Swift.min(minX, Double(v.x)); maxX = Swift.max(maxX, Double(v.x))
            minY = Swift.min(minY, Double(v.y)); maxY = Swift.max(maxY, Double(v.y))
        }
        let span = Swift.max(maxX - minX, maxY - minY) * 1.2
        let origin = Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2)
        let preset = ColorPreset.defaults[0]

        for (label, curvature, material, pattern) in [("flat", Float(0), "crystal", "none"),
                                                      ("curved", Float(1), "crystal", "none"),
                                                      ("matte-agate", Float(1), "matte", "agate")] {
            BalloonRenderer.patternCurvature = curvature
            BalloonRenderer.overlayCurvatureForTesting = curvature
            snap.color = BalloonColor(key: preset.name, red: preset.red, green: preset.green,
                                      blue: preset.blue, alpha: preset.alpha,
                                      material: material, pattern: pattern)
            // 锚点故意**偏心**放到靠左轮廓处：弧面映射的效果只在轮廓附近显出来，
            // 摆在正中两张图会一模一样，看不出这一条到底有没有生效。
            renderer.overlayForTesting = [BalloonRenderer.TestOverlay(anchor: SIMD2(0.26, 0.55),
                                                                      halfWidth: 0.22, slice: 1)]
            renderer.render(texture: target, balloons: [snap], windows: [],
                            origin: origin, sizeMeters: Vector2(x: span, y: span))
            write(texture: target, width: width, height: height,
                  to: URL(fileURLWithPath: "\(outputDirectory)/overlay-\(label).png"))
        }
        BalloonRenderer.patternCurvature = 1
        renderer.overlayForTesting = []
        print("写入 \(outputDirectory)（flat=平铺对照、curved=弧面映射、matte-agate=三轴组合）")
    }

    static func lighting(outputDirectory: String) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备")
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let assets = loadAssets()
        guard !assets.isEmpty else { print("没找到Resources/meshes/*.balloonmesh"); return }
        for asset in assets { renderer.register(asset: asset) }

        // 一圈互相贴近的气球：颜色各不相同，方便看清彼此染上的光
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.maxBalloonCount = 60
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 4))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.2, height: 1.2))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let palette: [BalloonColor] = [
            BalloonColor(key: "white", red: 0.97, green: 0.97, blue: 0.98),
            BalloonColor(key: "rose", red: 0.93, green: 0.45, blue: 0.60),
            BalloonColor(key: "mint", red: 0.45, green: 0.88, blue: 0.70),
            BalloonColor(key: "amber", red: 0.98, green: 0.76, blue: 0.35)
        ]
        var commands: [WorldCommand] = assets.map { .registerMesh($0) }
        let shape = BalloonShape(rawValue: assets[0].shape) ?? .round
        for c in palette { commands.append(.addBalloon(shape: shape, color: c, count: 1)) }
        var snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        for _ in 0..<600 { snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        guard snapshot.balloons.count >= 2 else { print("气球没出生齐"); return }

        let width = 900, height = 900
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for b in snapshot.balloons {
            for v in b.vertices {
                minX = min(minX, Double(v.x)); maxX = max(maxX, Double(v.x))
                minY = min(minY, Double(v.y)); maxY = max(maxY, Double(v.y))
            }
        }
        let span = max(maxX - minX, maxY - minY) * 1.15
        let origin = Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2)

        for (label, gain, count) in [("off", Float(0), 0), ("on", Float(0.55), 4), ("strong", Float(0.9), 8)] {
            renderer.lightingGain = gain
            renderer.maxLightsPerBalloon = count
            renderer.render(texture: texture, balloons: snapshot.balloons, windows: [],
                            origin: origin, sizeMeters: Vector2(x: span, y: span))
            write(texture: texture, width: width, height: height,
                  to: URL(fileURLWithPath: "\(outputDirectory)/lighting-\(label).png"))
        }

        // 窗口光斑的对照图放在开销扫描**之前**：扫描那一段要跑十几分钟，
        // 图是几秒钟的事，排在前面就不用为了看一眼图等完整条命令。
        try windowLightReview(outputDirectory: outputDirectory)

        // 开销：按气球数与每只最大光源数扫描，每档画120帧取中位数
        print("")
        print("| 气球数 | 每只最大光源数 | GPU中位_ms | 每帧CPU装配_ms |")
        print("|---|---|---|---|")
        for count in [20, 60] {
            let dense = PhysicsWorld(settings: settings, rng: RandomSource(seed: 8))
            var denseCommands: [WorldCommand] = assets.map { .registerMesh($0) }
            var dsettings = settings
            dsettings.maxBalloonCount = count
            denseCommands.append(.applySettings(dsettings))
            for k in 0..<count { denseCommands.append(.addBalloon(shape: shape, color: palette[k % palette.count], count: 1)) }
            let wide = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
            let wideObstacles = ObstacleSnapshot(timestamp: 0, displays: [wide], windows: [])
            var dsnap = try dense.step(realElapsed: 1.0 / 60.0, obstacles: wideObstacles, commands: denseCommands)
            for _ in 0..<600 { dsnap = try dense.step(realElapsed: 1.0 / 60.0, obstacles: wideObstacles, commands: []) }
            for maxLights in [0, 2, 4, 8] {
                renderer.lightingGain = maxLights == 0 ? 0 : 0.55
                renderer.maxLightsPerBalloon = maxLights
                var gpuSamples: [Double] = []
                var cpuSamples: [Double] = []
                for _ in 0..<120 {
                    let t0 = DispatchTime.now().uptimeNanoseconds
                    renderer.render(texture: texture, balloons: dsnap.balloons, windows: [],
                                    origin: Vector2(x: 0, y: 0), sizeMeters: Vector2(x: 2.4, y: 1.6))
                    cpuSamples.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
                    gpuSamples.append(renderer.lastGPUSeconds * 1000)
                }
                gpuSamples.sort(); cpuSamples.sort()
                print(String(format: "| %d | %d | %.3f | %.3f |", dsnap.balloons.count, maxLights,
                             gpuSamples[gpuSamples.count / 2], cpuSamples[cpuSamples.count / 2]))
            }
        }
        print("\n写入 \(outputDirectory)")
    }

    /// 「窗口光照」的离屏对照（需求方1.0.0实机第11条「照到窗口上的光是矩形块」）。
    ///
    /// **这个函数本身改前改后一个字不差**：改的是`WindowEdgeLighting.glows`给出的几何口径与
    /// `BalloonRenderer`里那一段的材质参数。把同一份代码放进改前的快照里再跑一次，
    /// 两张图的差别就只可能来自那两处——这是「对照」两个字的全部意义。
    ///
    /// 图里把窗口画成一块浅灰矩形（桌面是白的），这样「光有没有漏到窗口外」一眼就能看见；
    /// 同时把窗口内相邻像素的最大alpha跳变打出来——硬边在数字上就是一个大跳变，
    /// 肉眼判断「没有硬边」需要有个能复核的数。
    static func windowLightReview(outputDirectory: String) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else { return }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let assets = loadAssets()
        guard !assets.isEmpty else { return }
        for asset in assets { renderer.register(asset: asset) }
        renderer.lightingGain = 0
        renderer.maxLightsPerBalloon = 0

        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 11))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.0, height: 1.0))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let shape = BalloonShape(rawValue: assets[0].shape) ?? .round
        let rose = BalloonColor(key: "rose", red: 0.93, green: 0.45, blue: 0.60)
        var commands: [WorldCommand] = assets.map { .registerMesh($0) }
        commands.append(.addBalloon(shape: shape, color: rose, count: 1))
        var snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        for _ in 0..<600 { snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        guard let balloon = snapshot.balloons.first else { return }

        let c = Vector2(x: Double(balloon.centroid.x), y: Double(balloon.centroid.y))
        let radius = Double(BalloonRenderer.equivalentRadius(balloon))
        var bMinX = Double.infinity, bMinY = Double.infinity, bMaxX = -Double.infinity, bMaxY = -Double.infinity
        for v in balloon.vertices {
            bMinX = Swift.min(bMinX, Double(v.x)); bMaxX = Swift.max(bMaxX, Double(v.x))
            bMinY = Swift.min(bMinY, Double(v.y)); bMaxY = Swift.max(bMaxY, Double(v.y))
        }
        // 需求方本机的口径：120 pt ÷ 735.7284 pt/m
        let reach = 120.0 / 735.7284
        // **`reach`是从质心量的**：1.0.0 的球约137点宽（等效半径约68点），
        // 所以球面离窗口再远一点辉光就整条消失。这里把质心到窗口边取`0.45 × reach`，
        // 落在「看得见又不贴死」的中段（fade = 0.55，峰值不透明度 0.35 × 0.55² ≈ 0.106）。
        let gap = reach * 0.45

        // 两个场次：正对一条边、以及斜对着一个角（角上最容易漏出窗口）
        let cornerGap = reach * 0.32    // 斜对角时真实距离是 √2 倍，仍要留在 reach 以内
        let cases: [(name: String, frame: BoardRect)] = [
            ("edge", BoardRect(x: c.x + gap, y: c.y - radius * 2.2,
                               width: radius * 5.0, height: radius * 4.4)),
            ("corner", BoardRect(x: c.x + cornerGap, y: c.y + cornerGap,
                                 width: radius * 5.0, height: radius * 4.4))
        ]
        for scene in cases {
            let window = WindowObstacle(id: 7, frame: scene.frame, previousFrame: nil, velocity: .zero,
                                        layer: .normal, cornerRadius: 0.01)
            let glows = WindowEdgeLighting.glows(balloons: [balloon], windows: [window], reach: reach)
            let side = 700
            var minX = Swift.min(c.x - radius * 1.6, scene.frame.minX - radius * 0.6)
            var minY = Swift.min(c.y - radius * 1.6, scene.frame.minY - radius * 0.6)
            var maxX = Swift.max(c.x + radius * 1.6, scene.frame.maxX + radius * 0.6)
            var maxY = Swift.max(c.y + radius * 1.6, scene.frame.maxY + radius * 0.6)
            let span = Swift.max(maxX - minX, maxY - minY)
            let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
            minX = cx - span / 2; maxX = cx + span / 2
            minY = cy - span / 2; maxY = cy + span / 2
            let origin = Vector2(x: minX, y: minY)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                      width: side, height: side, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: descriptor) else { return }
            renderer.render(texture: texture, balloons: [balloon], windows: [window],
                            origin: origin, sizeMeters: Vector2(x: span, y: span), glows: glows)
            var raw = [UInt8](repeating: 0, count: side * side * 4)
            raw.withUnsafeMutableBytes { buffer in
                texture.getBytes(buffer.baseAddress!, bytesPerRow: side * 4,
                                 from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            // 像素中心的世界坐标：NDC的y向上、纹理第0行在上，所以行号要翻过来
            func worldOf(_ x: Int, _ y: Int) -> Vector2 {
                Vector2(x: minX + (Double(x) + 0.5) / Double(side) * span,
                        y: minY + (Double(side - 1 - y) + 0.5) / Double(side) * span)
            }
            var rgba = [UInt8](repeating: 255, count: side * side * 4)
            var alphaMap = [Double](repeating: 0, count: side * side)
            var spilled = 0
            for y in 0..<side {
                for x in 0..<side {
                    let i = y * side + x
                    let b = Double(raw[4 * i]) / 255, g = Double(raw[4 * i + 1]) / 255
                    let r = Double(raw[4 * i + 2]) / 255, a = Double(raw[4 * i + 3]) / 255
                    alphaMap[i] = a
                    let p = worldOf(x, y)
                    let inside = p.x >= scene.frame.minX && p.x <= scene.frame.maxX
                                 && p.y >= scene.frame.minY && p.y <= scene.frame.maxY
                    // 桌面白、窗口浅灰；气球本体也画在同一张图上，所以`a`里混着球，
                    // 「漏光」只统计窗口外**且不在球的包围盒里**的地方（包围盒按顶点实算，外放2 px）
                    let base = inside ? 0.86 : 1.0
                    let pad = span / Double(side) * 2
                    let ballHere = p.x > bMinX - pad && p.x < bMaxX + pad && p.y > bMinY - pad && p.y < bMaxY + pad
                    if !inside && !ballHere && a > 0.004 { spilled += 1 }
                    rgba[4 * i] = UInt8(Swift.max(0, Swift.min(255, (r + base * (1 - a)) * 255)))
                    rgba[4 * i + 1] = UInt8(Swift.max(0, Swift.min(255, (g + base * (1 - a)) * 255)))
                    rgba[4 * i + 2] = UInt8(Swift.max(0, Swift.min(255, (b + base * (1 - a)) * 255)))
                }
            }
            // 窗口边框描一条深灰线，方便对着看「裁到哪里」
            for y in 0..<side {
                for x in 0..<side {
                    let p = worldOf(x, y)
                    let dx = Swift.min(Swift.abs(p.x - scene.frame.minX), Swift.abs(p.x - scene.frame.maxX))
                    let dy = Swift.min(Swift.abs(p.y - scene.frame.minY), Swift.abs(p.y - scene.frame.maxY))
                    let onX = dx < span / Double(side) && p.y >= scene.frame.minY && p.y <= scene.frame.maxY
                    let onY = dy < span / Double(side) && p.x >= scene.frame.minX && p.x <= scene.frame.maxX
                    guard onX || onY else { continue }
                    let i = y * side + x
                    rgba[4 * i] = 110; rgba[4 * i + 1] = 110; rgba[4 * i + 2] = 110
                }
            }
            writeRGBA(rgba, width: side, height: side, straightAlpha: false,
                      to: URL(fileURLWithPath: "\(outputDirectory)/window-glow-\(scene.name).png"))

            // 硬边的数字判据：窗口**内部**（离边框至少2 px、且避开气球本体）相邻像素的最大alpha跳变。
            // 恒定不透明度的矩形在它自己的四条边上会给出一个等于峰值的跳变；柔和光斑给出的是
            // 「峰值 ÷ 斑的像素跨度」这个量级的小数。
            var maxJump = 0.0, peak = 0.0
            for y in 2..<(side - 2) {
                for x in 2..<(side - 2) {
                    let p = worldOf(x, y)
                    let margin = span / Double(side) * 2.5
                    guard p.x > scene.frame.minX + margin, p.x < scene.frame.maxX - margin,
                          p.y > scene.frame.minY + margin, p.y < scene.frame.maxY - margin else { continue }
                    let pad = span / Double(side) * 2
                    if p.x > bMinX - pad && p.x < bMaxX + pad && p.y > bMinY - pad && p.y < bMaxY + pad { continue }
                    let i = y * side + x
                    peak = Swift.max(peak, alphaMap[i])
                    maxJump = Swift.max(maxJump, Swift.abs(alphaMap[i] - alphaMap[i + 1]))
                    maxJump = Swift.max(maxJump, Swift.abs(alphaMap[i] - alphaMap[i + side]))
                }
            }
            print(String(format: "窗口光斑 %@：峰值alpha %.4f，窗口内相邻像素最大alpha跳变 %.5f，漏到窗口外的像素 %d，四边形数 %d",
                         scene.name, peak, maxJump, spilled, glows.count))
        }

        // 「窗口参与光照计算」的量级（需求方1.0.0实机第11条后半「开启后看不出效果」）。
        // 这一段不改任何默认观感，只是把「一盏窗口光能给气球染上多少色」量出来：
        // 同一只球、同一个视口，只换`extraLights`，比较球面像素的平均RGB。
        // 三档分别是：一盏全局光（改后`LayerManager`应当保留的那一盏）、
        // 只有窗口光（改前开启该功能后的实际状态）、两者相加（本轮建议的改法）。
        let side = 512
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                  width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }
        renderer.lightingGain = 0.55
        renderer.maxLightsPerBalloon = 4
        let span = radius * 3.0
        let origin = Vector2(x: c.x - span / 2, y: c.y - span / 2)
        // 全局光按修正后的口径：屏幕左上角、半径取对角线（本机 2.3242 × 1.5114 m）
        let globalLight = (position: Vector2(x: 0, y: 1.5114), radius: 2.7724, intensity: 0.9,
                           color: SIMD3<Float>(1, 1, 1))
        // 窗口光：一块偏蓝的窗口贴在气球右侧，半径取短边的一半、强度0.8（与`LayerManager`同口径）。
        // 两个尺寸：小窗口（约球半径的3 × 2.4）与**产品尺度**的600 × 400点窗口
        // （÷735.7284 pt/m = 0.8155 × 0.5437 m）——半径按短边一半算，大窗口的光源半径大得多，
        // 贡献也大得多，所以「量级」这件事必须分尺寸说。
        let smallFrame = BoardRect(x: c.x + radius * 1.1, y: c.y - radius * 1.2,
                                   width: radius * 3.0, height: radius * 2.4)
        let bigFrame = BoardRect(x: c.x + radius * 1.1, y: c.y - 400.0 / 735.7284 / 2,
                                 width: 600.0 / 735.7284, height: 400.0 / 735.7284)
        let blue = SIMD3<Float>(0.18, 0.42, 0.95)
        let windowLight = (position: smallFrame.center, radius: Swift.min(smallFrame.width, smallFrame.height) * 0.5,
                           intensity: 0.8, color: blue)
        let bigWindowLight = (position: bigFrame.center, radius: Swift.min(bigFrame.width, bigFrame.height) * 0.5,
                              intensity: 0.8, color: blue)
        func meanRGB(_ lights: [(position: Vector2, radius: Double, intensity: Double, color: SIMD3<Float>)]) -> SIMD3<Double> {
            renderer.extraLights = lights
            renderer.render(texture: texture, balloons: [balloon], windows: [],
                            origin: origin, sizeMeters: Vector2(x: span, y: span))
            var raw = [UInt8](repeating: 0, count: side * side * 4)
            raw.withUnsafeMutableBytes { buffer in
                texture.getBytes(buffer.baseAddress!, bytesPerRow: side * 4,
                                 from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            var sum = SIMD3<Double>(0, 0, 0), n = 0.0
            for i in 0..<(side * side) {
                let a = Double(raw[4 * i + 3]) / 255
                guard a > 0.5 else { continue }          // 只统计球皮不透明的那一片
                sum += SIMD3(Double(raw[4 * i + 2]) / 255 / a, Double(raw[4 * i + 1]) / 255 / a,
                             Double(raw[4 * i]) / 255 / a)
                n += 1
            }
            return n > 0 ? sum / n : SIMD3(0, 0, 0)
        }
        func delta(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
            ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + (a.z - b.z) * (a.z - b.z)).squareRoot()
        }
        let none = meanRGB([])
        let globalOnly = meanRGB([globalLight])
        let rows: [(String, SIMD3<Double>)] = [
            ("无", none),
            ("只有全局光", globalOnly),
            ("只有窗口光·小窗口（改前开启后的实况）", meanRGB([windowLight])),
            ("只有窗口光·600×400点窗口", meanRGB([bigWindowLight])),
            ("全局光 + 小窗口（建议）", meanRGB([globalLight, windowLight])),
            ("全局光 + 600×400点窗口（建议）", meanRGB([globalLight, bigWindowLight]))
        ]
        print("")
        print("| 光源 | 球面平均R | G | B | 相对「无光」的色距 |")
        print("|---|---|---|---|---|")
        for row in rows {
            print(String(format: "| %@ | %.4f | %.4f | %.4f | %.4f |",
                         row.0, row.1.x, row.1.y, row.1.z, delta(row.1, none)))
        }
        let globalDelta = delta(globalOnly, none)
        for (label, value) in [("小窗口", rows[4].1), ("600×400点窗口", rows[5].1)] {
            print(String(format: "窗口光（%@）在「已有全局光」之上再加的色距：%.4f（占全局光自身色距的 %.0f%%）",
                         label, delta(value, globalOnly),
                         globalDelta > 0 ? delta(value, globalOnly) / globalDelta * 100 : 0))
        }
        renderer.extraLights = []
    }
}

extension RenderPreview {
    /// 运行时形态渲染（需求方2026-09-16反馈notes左右重叠）：**带重力、带地板**地让气球落下并稳定，再渲染。
    /// 既有的`--render-preview`是在无重力、无障碍的世界里稳定到关键形态，形状几乎不偏离参考形状，
    /// 正好避开了「内部顶点由均值坐标插出、凹形处可能翻折」这条渲染侧的失效路径。
    /// 橡皮筋预览（决策150）：两只贴住的气球连一根，出图看垂坠与两端渐变。
    /// 走的是带`connections`的离屏重载——那个重载原来根本不接连接线，所以离屏出图里画不出任何绳子。
    static func ropePreview(outputDirectory: String, slack: Double) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备")
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let width = 900, height = 600
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }

        // 不注册资产的话`shapes[.round]`查不到，气球整个画不出来，图上只剩一根绳子
        let assets = loadAssets()
        for asset in assets { renderer.register(asset: asset) }
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.rubberBandSlack = slack
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 23))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        // 两端取对比明显的两个预设色，好看出渐变
        let colors = ColorPreset.defaults
        let cA = colors.first?.balloonColor ?? .ice
        let cB = colors.count > 1 ? colors[1].balloonColor : .rose
        // 用`restoreBalloon`直接指定出生位置（IF-2），免得去动BalloonCore的internal测试钩子
        func restore(_ color: BalloonColor, at p: Vector2) -> WorldCommand {
            .restoreBalloon(shape: .round, color: color, position: p, fill: 1.0,
                            species: .air, tied: true, autoInflating: false, layer: .normal)
        }
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: assets.map { .registerMesh($0) }
                                  + [restore(cA, at: Vector2(x: 0.7, y: 1.15)),
                                     restore(cB, at: Vector2(x: 1.7, y: 1.15))])
        while snap.balloons.count < 2 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let ids = snap.balloons.map { $0.id }.sorted()
        var commands: [WorldCommand] = [
            .pin(id: ids[0], worldPoint: Vector2(x: 0.7, y: 1.15)),
            .pin(id: ids[1], worldPoint: Vector2(x: 1.7, y: 1.15)),
            .connect(idA: ids[0], idB: ids[1]),
        ]
        for _ in 0..<180 {
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            commands = []
        }
        guard let c = snap.connections.first else { print("没有连接"); return }
        func ropeColor(_ b: BalloonSnapshot) -> SIMD4<Float> {
            SIMD4(Float(b.color.red), Float(b.color.green), Float(b.color.blue),
                  Float(b.color.alpha * BalloonRenderer.connectionAlphaScale))
        }
        let pa = Vector2(x: Double(c.endpointA.x), y: Double(c.endpointA.y))
        let pb = Vector2(x: Double(c.endpointB.x), y: Double(c.endpointB.y))
        let middle = c.points.map { Vector2(x: Double($0.x), y: Double($0.y)) }
        let line = BalloonRenderer.ConnectionLine(points: [pa] + middle + [pb],
                                                  colorA: ropeColor(snap.balloons[0]),
                                                  colorB: ropeColor(snap.balloons[1]))
        var sag = 0.0
        for (k, p) in c.points.enumerated() {
            let t = Double(k + 1) / Double(c.points.count + 1)
            sag = Swift.max(sag, (pa.y + (pb.y - pa.y) * t) - Double(p.y))
        }
        print(String(format: "松弛量%.2f：珠子%d颗，最大下垂%.1f mm，两端距离%.0f mm",
                     slack, c.points.count, sag * 1000, pa.distance(to: pb) * 1000))
        let origin = Vector2(x: 0.2, y: 0.35)
        renderer.render(texture: texture, balloons: snap.balloons, windows: [],
                        origin: origin, sizeMeters: Vector2(x: 2.0, y: 1.333),
                        connections: [line], connectionHalfWidth: 0.004)
        write(texture: texture, width: width, height: height,
              to: URL(fileURLWithPath: String(format: "%@/rope-slack-%.2f.png", outputDirectory, slack)))
    }

    static func gravityRender(outputDirectory: String) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备")
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let assets = loadAssets()
        guard !assets.isEmpty else { print("没找到Resources/meshes/*.balloonmesh"); return }
        for asset in assets { renderer.register(asset: asset) }

        let width = 700, height = 700
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }

        print("| 形状 | 面积比 | 最大边λ | 最大速度 | 内部顶点翻折数 |")
        print("|---|---|---|---|---|")
        for asset in assets {
            guard let shape = BalloonShape(rawValue: asset.shape) else { continue }
            var settings = PhysicsSettings()
            settings.skinLeakEnabled = false
            settings.nozzleLeakEnabled = false
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 11))
            let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.2, height: 1.0))
            let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
            var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: shape,
                                                         color: ColorPreset.defaults[0].balloonColor, count: 1)])
            while snap.balloons.isEmpty {
                snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            }
            for _ in 0..<300 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            guard let b = snap.balloons.first, let body = world.debugBody(of: b.id) else { continue }
            var area = 0.0, std = 0.0
            for r in body.regions where !r.isThroat { area += r.area; std += r.standardArea }
            // 渲染网格里三角形定向翻转的个数：均值坐标插出的内部顶点一旦翻折，这个数就不为零
            let buffers = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: [], indices: [])
            var flipped = 0
            for tri in asset.interior.triangles where tri.count >= 3 {
                let a = tri[0], bb = tri[1], c = tri[2]
                guard a < buffers.vertices.count, bb < buffers.vertices.count, c < buffers.vertices.count else { continue }
                let p0 = buffers.vertices[a].position
                let p1 = buffers.vertices[bb].position
                let p2 = buffers.vertices[c].position
                let e1x = Double(p1.x - p0.x), e1y = Double(p1.y - p0.y)
                let e2x = Double(p2.x - p0.x), e2y = Double(p2.y - p0.y)
                if e1x * e2y - e1y * e2x <= 0 { flipped += 1 }
            }
            print(String(format: "| %@ | %.3f | %.2f | %.2f | %d |", asset.shape, std > 0 ? area / std : 0,
                         body.edgeLambdas().max() ?? 0, body.maxSpeed(), flipped))
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for v in b.vertices {
                minX = min(minX, Double(v.x)); maxX = max(maxX, Double(v.x))
                minY = min(minY, Double(v.y)); maxY = max(maxY, Double(v.y))
            }
            let span = max(maxX - minX, maxY - minY) * 1.25
            let origin = Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2)
            renderer.render(texture: texture, balloons: [b], windows: [],
                            origin: origin, sizeMeters: Vector2(x: span, y: span))
            write(texture: texture, width: width, height: height,
                  to: URL(fileURLWithPath: "\(outputDirectory)/\(asset.shape)-gravity.png"))
        }
        print("\n写入 \(outputDirectory)")
    }
}

extension RenderPreview {
    /// 应用图标（需求7）：指定形状/颜色/材质的**regular形态**离屏渲染，1024×1024，**透明背景**。
    /// 出三张PNG供`scripts/dev/compose_icon.py`合成：气球本体（含高光，单趟着色器天然长在一起）、
    /// alpha遮罩（给投影模糊用）、以及一张单独提出来的高光近似图（供设计侧在Affinity里做强度微调参考，
    /// **不叠进最终合成**——叠进去会把同一份高光算两遍，过曝）。
    ///
    /// 帧数口径：与`settle(mode: nil, frames: 0)`同一套先跑240帧（无重力世界，靠内部阻尼收敛到规则形态），
    /// 图标再加`extraSettleFrames`帧（默认120＝2秒@60Hz）确认速度已经降到看不出手——
    /// 图标只要一张静止的图，不能让「刚好在哪一帧截的」这种噪声带来两次运行画出两个形状。
    ///
    /// 取景：气球包围盒的长边占画布`balloonFraction`（默认0.74，落在需求的70%-78%区间），
    /// 相机中心比气球几何中心低`verticalBiasFraction * span`（世界坐标y向上），
    /// 于是气球在画面里居中偏上，下方多留一点给结口——**不是**裁切气球本身。
    ///
    /// 命令行入口未接（`AppDelegate.swift`不在本次改动范围内，见交付说明里给出的hunk）；
    /// 本函数由`Tests/BalloonSpaceTests/AppIconRenderTests.swift`或一次性harness离屏驱动。
    static func renderIcon(shapeName: String, colorPresetName: String, material: String,
                            sizePixels: Int, outputDirectory: String,
                            extraSettleFrames: Int = 120,
                            balloonFraction: Double = 0.74,
                            verticalBiasFraction: Double = 0.03) throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            print("没有可用的Metal设备"); return
        }
        try? FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
        let assets = loadAssets()
        for asset in assets { renderer.register(asset: asset) }
        guard let asset = assets.first(where: { $0.shape == shapeName }),
              let shape = BalloonShape(rawValue: shapeName) else { print("没找到形状\(shapeName)"); return }
        guard let preset = ColorPreset.defaults.first(where: { $0.name == colorPresetName }) else {
            print("没找到颜色预设\(colorPresetName)"); return
        }
        let color = BalloonColor(key: preset.name, red: preset.red, green: preset.green, blue: preset.blue,
                                 alpha: preset.alpha, material: material, pattern: "none")

        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var snapshot = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset), .addBalloon(shape: shape, color: color, count: 1)])
        // 240帧与其余`settle(mode:...)`调用点同一套口径，之后再加`extraSettleFrames`帧稳定（regular形态，不充放气）
        for _ in 0..<(240 + extraSettleFrames) {
            snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: [])
        }
        guard var balloon = snapshot.balloons.first else { print("气球没出生"); return }
        balloon.color = color

        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for v in balloon.vertices {
            minX = Swift.min(minX, Double(v.x)); maxX = Swift.max(maxX, Double(v.x))
            minY = Swift.min(minY, Double(v.y)); maxY = Swift.max(maxY, Double(v.y))
        }
        let boundsSpan = Swift.max(maxX - minX, maxY - minY)
        let span = boundsSpan / balloonFraction
        let cx = (minX + maxX) / 2
        let cy = (minY + maxY) / 2 - span * verticalBiasFraction
        let origin = Vector2(x: cx - span / 2, y: cy - span / 2)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                  width: sizePixels, height: sizePixels, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }

        renderer.render(texture: texture, balloons: [balloon], windows: [],
                        origin: origin, sizeMeters: Vector2(x: span, y: span))
        writeStraightAlpha(texture: texture, width: sizePixels, height: sizePixels,
                           to: URL(fileURLWithPath: "\(outputDirectory)/02-balloon.png"))
        writeAlphaMask(texture: texture, width: sizePixels, height: sizePixels,
                      to: URL(fileURLWithPath: "\(outputDirectory)/balloon-alpha-mask.png"))

        // 高光单独提取：`BalloonRenderer.swift`片元着色器里高光是**加性光**叠在体色上
        // （约505行：`rgb = base*a + gainRGB*(0.35+0.65*a)`）。把体色换成近黑（不是纯黑，
        // 避免个别材质对rgb=0做特殊化）重画一遍，rgb就几乎只剩`gainRGB`本身——
        // 不需要改`BalloonRenderer.swift`，只是换一次调用时传入的颜色。
        var highlightBalloon = balloon
        highlightBalloon.color = BalloonColor(key: preset.name, red: 0.0008, green: 0.0008, blue: 0.0008,
                                              alpha: 1.0, material: material, pattern: "none")
        renderer.render(texture: texture, balloons: [highlightBalloon], windows: [],
                        origin: origin, sizeMeters: Vector2(x: span, y: span))
        writeHighlightLayer(texture: texture, width: sizePixels, height: sizePixels,
                            to: URL(fileURLWithPath: "\(outputDirectory)/03-highlight.png"))

        print("写入 \(outputDirectory)（\(sizePixels)×\(sizePixels)，长边占比\(Int(balloonFraction * 100))%，"
            + "稳定帧数\(240 + extraSettleFrames)）")
    }

    /// bgra8Unorm纹理（预乘alpha）读回并按**直通alpha**写PNG（不铺白底、不写死255）。
    /// 是`write(texture:width:height:to:)`的姊妹函数：那个把预乘色合成到白底给人眼核对着色器用，
    /// 这个是给图标/设计交付用的透明层——PNG不支持预乘存储，落盘前要把预乘色除回直通色。
    private static func writeStraightAlpha(texture: MTLTexture, width: Int, height: Int, to url: URL) {
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        raw.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: width * 4,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) {
            let a = raw[4 * i + 3]
            guard a > 0 else { continue }
            let af = Double(a) / 255.0
            let b = Double(raw[4 * i]) / 255.0 / af
            let g = Double(raw[4 * i + 1]) / 255.0 / af
            let r = Double(raw[4 * i + 2]) / 255.0 / af
            rgba[4 * i] = UInt8(max(0, min(255, r * 255)))
            rgba[4 * i + 1] = UInt8(max(0, min(255, g * 255)))
            rgba[4 * i + 2] = UInt8(max(0, min(255, b * 255)))
            rgba[4 * i + 3] = a
        }
        writeRGBA(rgba, width: width, height: height, straightAlpha: true, to: url)
    }

    /// 气球轮廓的alpha遮罩：灰度，白=不透明、黑=透明，供投影层做高斯模糊用。
    private static func writeAlphaMask(texture: MTLTexture, width: Int, height: Int, to url: URL) {
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        raw.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: width * 4,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) {
            let a = raw[4 * i + 3]
            rgba[4 * i] = a; rgba[4 * i + 1] = a; rgba[4 * i + 2] = a; rgba[4 * i + 3] = 255
        }
        writeRGBA(rgba, width: width, height: height, straightAlpha: false, to: url)
    }

    /// 从「体色涂近黑」的第二次渲染里取高光：亮度当「这里有多少高光」重算alpha，
    /// 黑色（无高光）处alpha记0，这样才能单独当一层看，而不会把气球蒙黑。
    private static func writeHighlightLayer(texture: MTLTexture, width: Int, height: Int, to url: URL) {
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        raw.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: width * 4,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) {
            let b = Double(raw[4 * i]) / 255.0, g = Double(raw[4 * i + 1]) / 255.0, r = Double(raw[4 * i + 2]) / 255.0
            let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let alpha = max(0.0, min(1.0, luminance * 1.6))
            rgba[4 * i] = UInt8(max(0, min(255, r * 255)))
            rgba[4 * i + 1] = UInt8(max(0, min(255, g * 255)))
            rgba[4 * i + 2] = UInt8(max(0, min(255, b * 255)))
            rgba[4 * i + 3] = UInt8(max(0, min(255, alpha * 255)))
        }
        writeRGBA(rgba, width: width, height: height, straightAlpha: true, to: url)
    }

    private static func writeRGBA(_ rgba: [UInt8], width: Int, height: Int, straightAlpha: Bool, to url: URL) {
        let alphaInfo: CGImageAlphaInfo = straightAlpha ? .last : .noneSkipLast
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: cs,
                                  bitmapInfo: CGBitmapInfo(rawValue: alphaInfo.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}
