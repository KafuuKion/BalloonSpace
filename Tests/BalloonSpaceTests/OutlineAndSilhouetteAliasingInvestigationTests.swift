import XCTest
import Metal
import simd
import BalloonCore
@testable import BalloonSpace

/// 1.1.0需求方实机反馈第7条（描边锯齿）与第9条渲染侧（放气态轮廓锯齿）的离屏出图与像素级量具。
/// 拐角候选的几何回归数字在`OutlineCornerJoinTests`（纯几何、不需要Metal，跑得快）；这里补两件
/// 那边做不到的事：(一) 真实气球场景（放气态bunny压heart气嘴、放气态rabbit-cookie、标准态heart）
/// 各拐角候选的PNG对照，供需求方直接看图；(二) 抗锯齿管线（`BalloonRenderer.antialiasSampleCount`）
/// 开关前后的轮廓像素锯齿度，量法是沿轮廓法向对alpha通道做子像素采样、量10%到90%过渡宽度的方差。
///
/// 输出目录默认是系统临时目录，也可用`BALLOON_OUTLINE_ALIASING_OUTPUT_DIR`显式指定。
/// 跑一次生成全部图与数字表，README由此照抄，原始文本另存`numbers.md`。
final class OutlineAndSilhouetteAliasingInvestigationTests: XCTestCase {
    private static let outputDir: String = {
        if let explicit = ProcessInfo.processInfo.environment["BALLOON_OUTLINE_ALIASING_OUTPUT_DIR"],
           !explicit.isEmpty {
            return explicit
        }
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("balloon-probe-outline-silhouette-aliasing-\(ProcessInfo.processInfo.processIdentifier)")
            .path
    }()
    private static let shapes = ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie"]

    private var savedStyle: BalloonRenderer.CornerJoinStyle = .roundJoin
    private var savedSamples: Int = 4

    /// 方案B15：本套件是探针/调查型套件（单跑166 s），日常全量默认跳过，出包前用
    /// `BALLOON_SLOW_TESTS=1`（或`scripts/dev/test_fast.sh --slow`）显式跑一遍。
    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BALLOON_SLOW_TESTS"] == "1",
                           "慢套件，设 BALLOON_SLOW_TESTS=1 才跑")
    }

    override func setUp() {
        super.setUp()
        savedStyle = BalloonRenderer.cornerJoinStyle
        savedSamples = BalloonRenderer.antialiasSampleCount
        try? FileManager.default.createDirectory(atPath: Self.outputDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        BalloonRenderer.cornerJoinStyle = savedStyle
        BalloonRenderer.antialiasSampleCount = savedSamples
        super.tearDown()
    }

    private func makeRenderer() throws -> (BalloonRenderer, MTLDevice) {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("没有可用的Metal设备")
        }
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        return (renderer, device)
    }

    private func makeTexture(device: MTLDevice, size: Int, pixelFormat: MTLPixelFormat = .bgra8Unorm) -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: size, height: size, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        return device.makeTexture(descriptor: descriptor)!
    }

    /// 围绕一批气球的取景框（留一成边），与`RenderPreview.run()`同一口径。
    private func frame(for balloons: [BalloonSnapshot]) -> (origin: Vector2, size: Vector2) {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for b in balloons {
            for v in b.vertices {
                minX = min(minX, Double(v.x)); maxX = max(maxX, Double(v.x))
                minY = min(minY, Double(v.y)); maxY = max(maxY, Double(v.y))
            }
        }
        let span = max(maxX - minX, maxY - minY) * 1.2
        return (Vector2(x: (minX + maxX) / 2 - span / 2, y: (minY + maxY) / 2 - span / 2), Vector2(x: span, y: span))
    }

    // MARK: - 场景一：放气态bunny压着heart的气嘴

    /// 用`restoreBalloon`把heart钉在原点（标准态），bunny放在heart气嘴正上方、接近放空，
    /// 松手让重力与球间接触把bunny压向heart的气嘴区，制造真实的接触折痕（不追求跟实机截图
    /// 逐像素一致，只求「同一类接触折痕」，供需求方看图判断修复效果，量化对照见geometry数字表）。
    private func bunnyPressingHeartNozzleScene() throws -> [BalloonSnapshot] {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 11))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0
        let assets = RenderPreview.loadAssets()
        var commands: [WorldCommand] = assets.map { .registerMesh($0) }
        commands.append(.restoreBalloon(shape: .heart, color: ColorPreset.defaults[0].balloonColor,
                                        position: Vector2(x: 0, y: 0), fill: 1.0, species: .air,
                                        tied: true, autoInflating: false, layer: .normal))
        var snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: commands)
        for _ in 0..<60 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let heart = snapshot.balloons.first else { return [] }
        let nozzle = Vector2(x: Double(heart.nozzle.base.x), y: Double(heart.nozzle.base.y))
        // bunny放在气嘴正上方一点，近乎放空（fill很低），让它落下来压在气嘴区
        let dropFrom = nozzle + Vector2(x: 0, y: 0.05)
        snapshot = try world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.restoreBalloon(shape: .bunny, color: ColorPreset.defaults[3].balloonColor,
                                                         position: dropFrom, fill: 0.04, species: .air,
                                                         tied: true, autoInflating: false, layer: .normal)])
        for _ in 0..<420 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        return snapshot.balloons
    }

    // MARK: - 数字量具：带子顶点离中心线（原轮廓折线）最近线段的距离／目标半径

    /// 对一个真实气球快照的选中描边，量三层带（发光、外实带、内白带）里最大的「顶点偏移／目标半径」比值。
    /// 「偏移」按顶点到**原始轮廓折线最近那一段**的距离算，不能只比较到某个固定顶点的距离——
    /// 带子铺在整条轮廓上，远离尖角的顶点自然离尖角很远，但离它们自己那段轮廓仍然很近
    /// （`OutlineCornerJoinTests`里同一个坑踩过一次，这里的合成场景更大，不修会更明显）。
    private func maxSelectionOffsetRatio(_ b: BalloonSnapshot) -> Double {
        let outerW = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionOuterBandFraction, minimum: 0)
        let innerW = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionInnerBandFraction, minimum: 0)
        let glowW = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionGlowFraction, minimum: 0)
        var worst = 0.0
        func scan(_ width: Double, side: Double, from: Double) {
            guard width > 0 else { return }
            let band = BalloonRenderer.selectionBand(b, width: width, side: side, from: from)
            var start = 0
            for count in b.loopSizes {
                defer { start += count }
                guard count >= 3, start + count <= b.vertices.count else { continue }
                let loop = (0..<count).map { b.vertices[start + $0] }
                for v in band {
                    var best = Double.infinity
                    let p = Vector2(x: Double(v.position.x), y: Double(v.position.y))
                    for k in 0..<count {
                        let a = Vector2(x: Double(loop[k].x), y: Double(loop[k].y))
                        let c = Vector2(x: Double(loop[(k + 1) % count].x), y: Double(loop[(k + 1) % count].y))
                        best = Swift.min(best, PolygonMath.closestPoint(on: a, c, to: p).distance(to: p))
                    }
                    worst = Swift.max(worst, best / (from + width))
                }
            }
        }
        scan(outerW, side: -1, from: 0)
        scan(innerW, side: 1, from: 0)
        scan(glowW, side: -1, from: outerW)
        return worst
    }

    /// 三个场景 × 四种拐角候选的PNG对照，加一张「候选数字表」。
    func testCornerJoinCandidatesOnRealScenes() throws {
        let (renderer, device) = try makeRenderer()
        let texture = makeTexture(device: device, size: 900)
        let styles: [(String, BalloonRenderer.CornerJoinStyle)] = [
            ("baseline-miter3x", .miterCapped3x), ("candidate-miter1.5x", .miterCapped1_5x),
            ("candidate-roundjoin", .roundJoin), ("candidate-chaikin", .chaikinPreSmooth)
        ]
        var rows: [String] = ["| 场景 | 候选 | 最大偏移/目标半径 | 描边三角形数 |", "|---|---|---|---|"]

        func renderScene(_ name: String, _ balloons: [BalloonSnapshot]) {
            guard let picked = balloons.first else { print("场景\(name)没有气球，跳过"); return }
            var selected = picked
            selected.isSelected = true
            let others = Array(balloons.dropFirst())
            let (origin, size) = frame(for: balloons)
            for (label, style) in styles {
                BalloonRenderer.cornerJoinStyle = style
                renderer.render(texture: texture, balloons: [selected] + others, windows: [], origin: origin, sizeMeters: size)
                RenderPreview.write(texture: texture, width: 900, height: 900,
                                    to: URL(fileURLWithPath: "\(Self.outputDir)/\(name)-\(label).png"))
                let ratio = maxSelectionOffsetRatio(selected)
                let w = BalloonRenderer.selectionBandWidth(selected, fraction: BalloonRenderer.selectionOuterBandFraction, minimum: 0)
                let triCount = BalloonRenderer.selectionBand(selected, width: w, side: -1).count / 3
                rows.append("| \(name) | \(label) | \(String(format: "%.3f", ratio)) | \(triCount) |")
            }
        }

        renderScene("bunny-presses-heart-nozzle", try bunnyPressingHeartNozzleScene())
        if let rabbit = try RenderPreview.settle(asset: RenderPreview.loadAssets().first { $0.shape == "rabbit-cookie" }!,
                                             shape: .rabbitCookie, mode: .toEmpty, frames: 480) {
            renderScene("rabbit-cookie-deflated-alone", [rabbit])
        }
        if let heart = try RenderPreview.settle(asset: RenderPreview.loadAssets().first { $0.shape == "heart" }!,
                                            shape: .heart, mode: nil, frames: 0) {
            renderScene("heart-standard", [heart])
        }
        let text = rows.joined(separator: "\n") + "\n"
        try? text.write(toFile: "\(Self.outputDir)/corner-join-candidates.md", atomically: true, encoding: .utf8)
        print(text)
    }

    // MARK: - 抗锯齿：轮廓像素锯齿度（沿法向采样alpha过渡宽度的方差）

    /// 读回纹理的alpha通道（0到1）。`bgra8Unorm`每像素4字节整数，`rgba16Float`每像素8字节半精度浮点，
    /// 两条格式的字节布局不同，按`texture.pixelFormat`分别处理（EDR笔记用得到，决策185/203同一口径）。
    private func readAlpha(texture: MTLTexture, size: Int) -> [Float] {
        if texture.pixelFormat == .rgba16Float {
            var raw = [Float16](repeating: 0, count: size * size * 4)
            raw.withUnsafeMutableBytes { buffer in
                texture.getBytes(buffer.baseAddress!, bytesPerRow: size * 8, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
            }
            var alpha = [Float](repeating: 0, count: size * size)
            for i in 0..<(size * size) { alpha[i] = Float(raw[4 * i + 3]) }
            return alpha
        }
        var raw = [UInt8](repeating: 0, count: size * size * 4)
        raw.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        }
        var alpha = [Float](repeating: 0, count: size * size)
        for i in 0..<(size * size) { alpha[i] = Float(raw[4 * i + 3]) / 255 }
        return alpha
    }

    /// 轮廓像素锯齿度：逐行、逐列扫描alpha，找0.5交叉点，量10%到90%过渡跨过的像素数，
    /// 汇总全部交叉点的均值与方差。锯齿越明显（阶梯状硬边），不同交叉点的过渡宽度差异越大
    /// （轴向边0到1像素、斜向边视角度跳到2到3像素），方差就越大；良好的抗锯齿应当让过渡宽度
    /// 与边的朝向基本无关，方差明显更小。
    /// 每个0.5交叉点的「瞬时过渡宽度」取`1/|Δalpha|`（像素），封顶20 px防止极小`Δalpha`的病态值。
    /// 硬边（无抗锯齿）在交叉像素上`Δalpha`接近1（宽度≈1px）；4×MSAA把覆盖率摊到2到4个像素上，
    /// `Δalpha`按比例变小、宽度随之变大——这是**预期且正确**的方向，均值变大不代表变差。
    /// 早先按「从交叉点往外走到alpha<0.1／>0.9」量宽度的写法有方向性bug：一半的交叉点（取决于
    /// 是从亮到暗还是从暗到亮）会往错误方向越走越远，一路走到扫描线边界，量出上百像素的假宽度，
    /// 均值被完全带偏（该版本从未提交，发现于本轮离屏出图核对阶段）。改成瞬时`1/|Δalpha|`后
    /// 不再有方向性，且天然有界。
    private func edgeTransitionStats(alpha: [Float], size: Int) -> (mean: Double, variance: Double, count: Int) {
        var widths: [Double] = []
        func scan(_ get: (Int) -> Float, _ n: Int) {
            for i in 0..<(n - 1) {
                let a = get(i), b = get(i + 1)
                guard (a < 0.5) != (b < 0.5) else { continue }
                let delta = Double(abs(b - a))
                guard delta > 1.0 / 20.0 else { widths.append(20.0); continue }
                widths.append(1.0 / delta)
            }
        }
        for y in stride(from: 0, to: size, by: 4) { scan({ x in alpha[y * size + x] }, size) }
        for x in stride(from: 0, to: size, by: 4) { scan({ y in alpha[y * size + x] }, size) }
        guard !widths.isEmpty else { return (0, 0, 0) }
        let mean = widths.reduce(0, +) / Double(widths.count)
        let variance = widths.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(widths.count)
        return (mean, variance, widths.count)
    }

    /// 七个形状放气态，抗锯齿开（4×MSAA）关（1×）各出一张图，量轮廓像素锯齿度。
    func testAntialiasingBeforeAfterOnDeflatedShapes() throws {
        let (renderer, device) = try makeRenderer()
        let texture = makeTexture(device: device, size: 900)
        BalloonRenderer.cornerJoinStyle = .roundJoin
        var rows: [String] = ["| 形状 | 抗锯齿 | 过渡宽度均值(px) | 过渡宽度变异系数 | 采样交叉点数 |", "|---|---|---|---|---|"]
        for shape in Self.shapes {
            guard let asset = RenderPreview.loadAssets().first(where: { $0.shape == shape }),
                  let balloonShape = BalloonShape(rawValue: shape),
                  let snapshot = try RenderPreview.settle(asset: asset, shape: balloonShape, mode: .toEmpty, frames: 480) else { continue }
            let (origin, size) = frame(for: [snapshot])
            for (label, samples) in [("1x（关，旧行为）", 1), ("4x（默认，1.1.0新增）", 4)] {
                BalloonRenderer.antialiasSampleCount = samples
                renderer.render(texture: texture, balloons: [snapshot], windows: [], origin: origin, sizeMeters: size)
                RenderPreview.write(texture: texture, width: 900, height: 900,
                                    to: URL(fileURLWithPath: "\(Self.outputDir)/\(shape)-deflated-msaa\(samples)x.png"))
                let alpha = readAlpha(texture: texture, size: 900)
                let (mean, variance, count) = edgeTransitionStats(alpha: alpha, size: 900)
                // 变异系数（标准差/均值）：均值本来就会因为MSAA把覆盖率摊开而变大，方差跟着等比例
                // 变大不代表变差；变异系数才是「过渡宽度是否随边的朝向大幅波动」的可比数字，
                // 越小说明轮廓在各个角度看起来越均匀（这才是「锯齿感」的直接对立面）。
                let cv = mean > 1e-9 ? variance.squareRoot() / mean : 0
                rows.append(String(format: "| %@ | %@ | %.3f | %.3f | %d |", shape, label, mean, cv, count))
            }
        }
        let text = rows.joined(separator: "\n") + "\n"
        try? text.write(toFile: "\(Self.outputDir)/antialiasing-before-after.md", atomically: true, encoding: .utf8)
        print(text)
    }

    /// EDR渲染目标（`rgba16Float`）下抗锯齿是否同样生效，只量不改（决策185/203的EDR渲染侧待办）。
    func testAntialiasingUnderEDRPixelFormat() throws {
        let (renderer, device) = try makeRenderer()
        guard let asset = RenderPreview.loadAssets().first(where: { $0.shape == "heart" }),
              let snapshot = try RenderPreview.settle(asset: asset, shape: .heart, mode: .toEmpty, frames: 480) else {
            throw XCTSkip("缺少heart资产")
        }
        let (origin, size) = frame(for: [snapshot])
        var rows: [String] = ["| 像素格式 | 抗锯齿 | 过渡宽度均值(px) | 过渡宽度变异系数 |", "|---|---|---|---|"]
        for (formatLabel, format) in [("SDR bgra8Unorm", MTLPixelFormat.bgra8Unorm), ("EDR rgba16Float", .rgba16Float)] {
            let texture = makeTexture(device: device, size: 900, pixelFormat: format)
            for (label, samples) in [("1x", 1), ("4x", 4)] {
                BalloonRenderer.antialiasSampleCount = samples
                renderer.render(texture: texture, balloons: [snapshot], windows: [], origin: origin, sizeMeters: size)
                let alpha = readAlpha(texture: texture, size: 900)
                let (mean, variance, _) = edgeTransitionStats(alpha: alpha, size: 900)
                let cv = mean > 1e-9 ? variance.squareRoot() / mean : 0
                rows.append(String(format: "| %@ | %@ | %.3f | %.3f |", formatLabel, label, mean, cv))
            }
        }
        let text = rows.joined(separator: "\n") + "\n"
        try? text.write(toFile: "\(Self.outputDir)/edr-antialiasing-note.md", atomically: true, encoding: .utf8)
        print(text)
    }
}
