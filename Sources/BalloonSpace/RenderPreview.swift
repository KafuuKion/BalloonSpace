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
    static func bench(counts: [Int], seconds: Double, outputDirectory: String) {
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
            var snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            for _ in 0..<Int(count / 2 + 120) { snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            var samples: [Double] = []
            let frames = Int(seconds * 60)
            for _ in 0..<frames {
                snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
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

    static func run(outputDirectory: String) {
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
                guard let snapshot = settle(asset: asset, shape: shape, mode: mode, frames: frames) else { continue }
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
                let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
                print("| \(asset.shape) | \(label) | \(mesh.vertexCount) | \(mesh.indices.count / 3) | \(mesh.level) |")
            }
        }
        print("\n写入 \(outputDirectory)")
    }

    /// 让气球在无重力世界里稳定到指定状态，取快照。
    /// 从未充气起充N次后的形态（需求方2026-09-16：rabbit-cookie充一次后右耳有锯齿与切角）。
    static func puffPreview(outputDirectory: String, shapeName: String, puffs: Int) {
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
        var snapshot = world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: shape, color: ColorPreset.defaults[0].balloonColor, count: 1)])
        for _ in 0..<240 { snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let id = snapshot.balloons.first?.id else { return }
        var commands: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: .toEmpty, cursor: nil)]
        for _ in 0..<420 { snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: commands); commands = [] }
        for k in 0...puffs {
            if k > 0 {
                snapshot = world.step(realElapsed: dt, obstacles: obstacles,
                                      commands: [.inflate(id: id, mode: .once, cursor: nil)])
            }
            for _ in 0..<180 { snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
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

    private static func settle(asset: BalloonMeshAsset, shape: BalloonShape, mode: InflateMode?, frames: Int) -> BalloonSnapshot? {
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
        var snapshot = world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: shape,
                                                         color: ColorPreset.defaults[0].balloonColor, count: 1)])
        for _ in 0..<240 { snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let id = snapshot.balloons.first?.id else { return nil }
        if let mode {
            var commands: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: mode, cursor: nil)]
            for _ in 0..<frames {
                snapshot = world.step(realElapsed: dt, obstacles: obstacles, commands: commands)
                commands = []
            }
        }
        return snapshot.balloons.first
    }

    private static func loadAssets() -> [BalloonMeshAsset] {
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

    /// 把纹理读回并写PNG（白底合成，方便看半透明的球皮）。
    private static func write(texture: MTLTexture, width: Int, height: Int, to url: URL) {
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
    static func lighting(outputDirectory: String) {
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
        var snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        for _ in 0..<600 { snapshot = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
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
            var dsnap = dense.step(realElapsed: 1.0 / 60.0, obstacles: wideObstacles, commands: denseCommands)
            for _ in 0..<600 { dsnap = dense.step(realElapsed: 1.0 / 60.0, obstacles: wideObstacles, commands: []) }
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
}

extension RenderPreview {
    /// 运行时形态渲染（需求方2026-09-16反馈notes左右重叠）：**带重力、带地板**地让气球落下并稳定，再渲染。
    /// 既有的`--render-preview`是在无重力、无障碍的世界里稳定到关键形态，形状几乎不偏离参考形状，
    /// 正好避开了「内部顶点由均值坐标插出、凹形处可能翻折」这条渲染侧的失效路径。
    /// 橡皮筋预览（决策150）：两只贴住的气球连一根，出图看垂坠与两端渐变。
    /// 走的是带`connections`的离屏重载——那个重载原来根本不接连接线，所以离屏出图里画不出任何绳子。
    static func ropePreview(outputDirectory: String, slack: Double) {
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
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: assets.map { .registerMesh($0) }
                                  + [restore(cA, at: Vector2(x: 0.7, y: 1.15)),
                                     restore(cB, at: Vector2(x: 1.7, y: 1.15))])
        while snap.balloons.count < 2 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let ids = snap.balloons.map { $0.id }.sorted()
        var commands: [WorldCommand] = [
            .pin(id: ids[0], worldPoint: Vector2(x: 0.7, y: 1.15)),
            .pin(id: ids[1], worldPoint: Vector2(x: 1.7, y: 1.15)),
            .connect(idA: ids[0], idB: ids[1]),
        ]
        for _ in 0..<180 {
            snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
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

    static func gravityRender(outputDirectory: String) {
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
            var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                  commands: [.registerMesh(asset),
                                             .addBalloon(shape: shape,
                                                         color: ColorPreset.defaults[0].balloonColor, count: 1)])
            while snap.balloons.isEmpty {
                snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            }
            for _ in 0..<300 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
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
