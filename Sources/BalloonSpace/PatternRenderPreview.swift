import AppKit
import Metal
import BalloonCore
import BalloonSolverV3

/// Values used for a single offscreen pattern image.
struct PatternOverlayRenderSettings: Equatable {
    var curvature: Float
    var inkCoverage: Float
    var stretchFade: Float
    var antialiasSampleCount = BalloonRenderer.antialiasSampleCount

    static var current: Self {
        Self(curvature: BalloonRenderer.patternCurvature, inkCoverage: BalloonRenderer.overlayInkCoverage,
             stretchFade: BalloonRenderer.overlayStretchFade)
    }
}

/// 「图案配置」页签的真管线预览（需求方2026-09-18第16条第4、7项）。
///
/// 方案`docs/pattern-overlay-design.md`§6.3原文要求画布背景走真正的Metal管线（材质/花纹/图案的
/// 所见即所得），批次5/6按当时的环境限制简化成`OverlayCanvasView.swift`里的线稿+2D近似
/// （`OverlayPatternPreview`，不做弧面映射）。需求方2026-09-18实测指出：预览没有弧面映射效果、
/// 也没法选气球颜色看实际渲染结果——这两条只有真管线能给。
///
/// **不改`RenderPreview.swift`与`BalloonRenderer.swift`**（任务边界）：本类只调用它们已经公开的
/// 接口（`BalloonRenderer.register(asset:)`／`.setPatternImages`／`.setShapeOverlays`／
/// `.render(texture:balloons:windows:origin:sizeMeters:)`），不动它们的实现。`settle()`与纹理转
/// `CGImage`两段是`RenderPreview.swift`里同名逻辑的最小复刻（那两个函数是`private`，
/// 跨文件调不到；只复刻「标准态静置」与「预乘BGRA转直通alpha」这两小段，不复制其余诊断路径）。
///
/// 预览请求保存当时的颜色和印花设置，后台静置完成后仍用这份输入画图。
///
/// **节流与线程**：`requestRender`把连续调用合并到最后一次（60 ms），真正的渲染在专用后台队列跑，
/// 完成后切回主线程回调——设置窗口拖滑杆时不会每帧都占用主线程等GPU。
final class PatternRenderPreview {
    static let shared = PatternRenderPreview()

    private let renderer: BalloonRenderer?
    private var registeredAssets: [String: BalloonMeshAsset] = [:]
    /// 每个形状标准态的静置快照缓存：图案配置、颜色、全局参数都不影响气球本身的顶点几何，
    /// 只有形状变了才需要重新起一个物理世界静置（一次约240物理步，不必每次渲染都重跑）。
    private var settledByShape: [String: BalloonSnapshot] = [:]
    private struct Settling {
        let shape: String
        let world: SolverV3RuntimeWorld
        var snapshot: WorldSnapshot
        var completedSteps: Int
    }

    // Keep only the last two interrupted previews. The render queue owns
    // these private worlds, which never draw until all settling steps finish.
    private var interruptedSettling: [Settling] = []
    private let queue = DispatchQueue(label: "com.balloonspace.pattern-render-preview", qos: .userInitiated)
    private var pendingWorkItem: DispatchWorkItem?
    private let demandLock = NSLock()
    private var demand: (id: UUID, geometry: Geometry)?

    private struct Geometry: Equatable {
        let shape: BalloonShape
        let asset: BalloonMeshAsset
    }

    /// 节流间隔。用户连续拖滑杆/拖分栏时，中间几次请求会被取消，只有停下来的最后一次真的渲染。
    static let throttleInterval: TimeInterval = 0.06

    private init() {
        renderer = BalloonRenderer()
    }

    /// 一次渲染请求需要的全部输入。值类型，可以安全地从主线程构造后传给后台队列。
    struct Request: Equatable {
        var shape: BalloonShape
        var asset: BalloonMeshAsset
        /// 「预览颜色」（需求方2026-09-18第16条第7项：原来没法选颜色看效果）。
        var color: BalloonColor
        var config: ShapeOverlayConfig
        var images: [PatternImage]
        var colorPresets: [ColorPreset]
        /// 画布当前尺寸：渲染纹理按同一比例开，配合`OverlayCanvasGeometry`同一份`origin`/`span`，
        /// 保证渲染图与手柄/点选命中用的相机参数逐像素对齐，切换预览时画面不跳。
        var viewSize: CGSize
        var overlaySettings = PatternOverlayRenderSettings.current

        // Library and layer names are shown in the editor, not painted into the preview.
        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.shape == rhs.shape && lhs.asset == rhs.asset && lhs.color == rhs.color &&
            lhs.config.enabled == rhs.config.enabled && lhs.config.selection == rhs.config.selection &&
            sameAppearance(lhs.config.slots, rhs.config.slots, name: \.name) &&
            sameAppearance(lhs.images, rhs.images, name: \.name) &&
            lhs.colorPresets == rhs.colorPresets && lhs.viewSize == rhs.viewSize &&
            lhs.overlaySettings == rhs.overlaySettings
        }

        private static func sameAppearance<T: Equatable>(
            _ lhs: [T], _ rhs: [T], name: WritableKeyPath<T, String>
        ) -> Bool {
            lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { old, new in
                var previous = old
                previous[keyPath: name] = new[keyPath: name]
                return previous == new
            }
        }
    }

    /// The editor can satisfy a selection from its cache without submitting another render.
    func cancelRender() {
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
        demandLock.withLock { demand = nil }
    }

    /// 节流请求一次渲染；完成后返回主线程。画布尺寸或资产不可用时退回轮廓。
    func requestRender(_ request: Request, completion: @escaping (CGImage?) -> Void) {
        guard renderer != nil, request.viewSize.width > 1, request.viewSize.height > 1 else {
            cancelRender()
            completion(nil)
            return
        }
        pendingWorkItem?.cancel()
        let id = UUID()
        let geometry = Geometry(shape: request.shape, asset: request.asset)
        demandLock.withLock { demand = (id, geometry) }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // Color and print edits reuse this geometry. Only a different shape
            // or asset makes settling obsolete.
            let continueSettling = { self.demandLock.withLock { self.demand?.geometry == geometry } }
            let isLatest = { self.demandLock.withLock { self.demand?.id == id } }
            do {
                let image = try self.renderSync(request, continueSettling: continueSettling, shouldDraw: isLatest)
                if image != nil || isLatest() {
                    DispatchQueue.main.async { completion(image) }
                }
            } catch {
                guard isLatest() else { return }
                let message = String(describing: error)
                NSLog("Pattern preview physics failed: %@", message)
                DispatchQueue.main.async {
                    guard isLatest() else { return }
                    completion(nil)
                }
            }
        }
        pendingWorkItem = work
        queue.asyncAfter(deadline: .now() + Self.throttleInterval, execute: work)
    }

    /// 直接同步渲染（供单元测试用，绕开节流；正常渲染路径走上面的`requestRender`）。
    func renderForTesting(_ request: Request) throws -> CGImage? {
        try renderSync(request)
    }

    /// 复刻`RenderPreview.settle(asset:shape:mode:frames:)`里「标准态、无重力静置240步」那一段
    /// （该函数是`private`，本类需要同一份逻辑但摸不到，最小复刻，不额外加其它诊断分支）。
    ///
    /// **静置完之后要整体平移一次，对齐到资产的参考坐标系**（实测踩过的坑，
    /// `data/investigations/pattern-ui-round-2/README.md`「真管线预览调试」一节）：
    /// 物理世界里静置出来的球停在4×4米显示区域里的某个随机位置，而`OverlayCanvasGeometry`
    /// （画布点选、2D近似共用的那一份相机）假定的是资产自己的参考/标准态局部坐标系
    /// （`asset.standardBoundingBox`附近）。两者是不同的坐标系，直接拿静置结果的世界坐标
    /// 喂给按参考坐标系开的相机，画出来的球会跑到画布外面——实测整张纹理alpha全零、
    /// `render()`本身返回`true`（渲染流程没有报错，只是相机根本没对着球）。
    /// 静置就是让局部几何收敛到标准态，所以只需要一次刚性平移（顶点包围盒中心对齐到
    /// 参考包围盒中心），不需要旋转或缩放；气嘴基点与质心跟着同一个位移走。
    private func settled(shape: BalloonShape, asset: BalloonMeshAsset,
                         continueSettling: () -> Bool) throws -> BalloonSnapshot? {
        if let cached = settledByShape[shape.rawValue] { return cached }
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var progress: Settling
        if let index = interruptedSettling.firstIndex(where: { $0.shape == shape.rawValue }) {
            progress = interruptedSettling.remove(at: index)
        } else {
            var settings = PhysicsSettings()
            settings.skinLeakEnabled = false
            settings.nozzleLeakEnabled = false
            settings.overInflationRecoverySlider = 0
            settings.gravity = 0
            let world = SolverV3RuntimeWorld(settings: settings)
            var cmds: [WorldCommand] = []
            if shape.isCustom || world.registeredAssetsV2[shape.rawValue] == nil {
                cmds.append(.registerMesh(asset))
            }
            cmds.append(.addBalloon(shape: shape, color: ColorPreset.defaults[0].balloonColor, count: 1))
            let snapshot = world.step(dt: dt, obstacles: obstacles, commands: cmds)
            progress = Settling(shape: shape.rawValue, world: world, snapshot: snapshot, completedSteps: 0)
        }
        while progress.completedSteps < 240 {
            guard continueSettling() else {
                interruptedSettling.append(progress)
                if interruptedSettling.count > 2 { interruptedSettling.removeFirst() }
                return nil
            }
            progress.snapshot = progress.world.step(dt: dt, obstacles: obstacles, commands: [])
            progress.completedSteps += 1
        }
        guard var snap = progress.snapshot.balloons.first else { return nil }

        if let box = asset.standardBoundingBox, !snap.vertices.isEmpty {
            var minX = Float.infinity, minY = Float.infinity, maxX = -Float.infinity, maxY = -Float.infinity
            for v in snap.vertices {
                minX = Swift.min(minX, v.x); maxX = Swift.max(maxX, v.x)
                minY = Swift.min(minY, v.y); maxY = Swift.max(maxY, v.y)
            }
            let snapCenter = SIMD2<Float>((minX + maxX) / 2, (minY + maxY) / 2)
            let assetCenter = SIMD2<Float>(Float((box.min.x + box.max.x) / 2), Float((box.min.y + box.max.y) / 2))
            let offset = assetCenter - snapCenter
            for i in snap.vertices.indices { snap.vertices[i] += offset }
            snap.nozzle.base += offset
            snap.centroid += offset
            snap.areaCentroid += offset
        }

        settledByShape[shape.rawValue] = snap
        return snap
    }

    private func renderSync(_ request: Request, continueSettling: () -> Bool = { true },
                            shouldDraw: () -> Bool = { true }) throws -> CGImage? {
        guard let renderer, continueSettling() else { return nil }
        let shape = request.shape.rawValue
        if registeredAssets[shape] != request.asset {
            if !request.shape.isCustom,
               let v2 = SolverV3RuntimeWorld(settings: PhysicsSettings()).registeredAssetsV2[shape] {
                renderer.register(assetV2: v2)
            } else {
                renderer.register(asset: request.asset)
            }
            registeredAssets[shape] = request.asset
            settledByShape.removeValue(forKey: shape)
            interruptedSettling.removeAll { $0.shape == shape }
        }
        guard var snap = try settled(shape: request.shape, asset: request.asset, continueSettling: continueSettling),
              shouldDraw() else { return nil }
        guard let geo = OverlayCanvasGeometry(asset: request.asset, viewSize: request.viewSize) else { return nil }

        renderer.patternOverlaySettings = request.overlaySettings
        renderer.setPatternImages(request.images)
        renderer.setShapeOverlays([request.shape.rawValue: request.config],
                                  images: request.images, colorPresets: request.colorPresets)

        snap.color = request.color
        // 预览按配置顺序绘制已启用且载体可用的叠加位。出生时的选择策略不影响编辑预览。
        // 与 2D 回退一致，随机颜色列表预览第一个候选。
        let availableImages = Set(request.images.map(\.id))
        let slots = request.config.slots.enumerated().compactMap { index, slot in
            slot.enabled && availableImages.contains(slot.imageID) ? UInt8(clamping: index) : nil
        }
        snap.decor = slots.isEmpty
            ? .none
            : BalloonDecor(slots: slots, tints: [UInt8](repeating: 0, count: slots.count), seed: 0)

        let longSide = 640.0
        let scale = longSide / Swift.max(request.viewSize.width, request.viewSize.height, 1)
        let texW = Swift.max(1, Int((request.viewSize.width * scale).rounded()))
        let texH = Swift.max(1, Int((request.viewSize.height * scale).rounded()))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: texW,
                                                                   height: texH, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = renderer.device.makeTexture(descriptor: descriptor) else { return nil }
        guard renderer.render(texture: texture, balloons: [snap], windows: [],
                              origin: geo.origin, sizeMeters: geo.span) else { return nil }
        return Self.straightAlphaCGImage(from: texture, width: texW, height: texH)
    }

    /// 复刻`RenderPreview.writeStraightAlpha`的换算部分（预乘BGRA→直通RGBA），不写盘、直接建
    /// `CGImage`供`NSView.draw(_:)`用。透明背景，贴在画布上不会带一圈白底。
    private static func straightAlphaCGImage(from texture: MTLTexture, width: Int, height: Int) -> CGImage? {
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
            rgba[4 * i] = UInt8(Swift.max(0, Swift.min(255, r * 255)))
            rgba[4 * i + 1] = UInt8(Swift.max(0, Swift.min(255, g * 255)))
            rgba[4 * i + 2] = UInt8(Swift.max(0, Swift.min(255, b * 255)))
            rgba[4 * i + 3] = a
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: cs,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
