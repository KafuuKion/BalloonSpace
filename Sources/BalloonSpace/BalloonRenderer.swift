import AppKit
import Metal
import QuartzCore
import simd
import BalloonCore

/// Metal渲染管线（P3外围）：消费`BalloonMeshBuffers`与`BalloonRenderMesh`，把每显示器每层的气球画进对应的`CAMetalLayer`。
///
/// 口径（算法设计5.10、开发指引第6节）：顶点位置是米制世界坐标，在顶点着色器里按相机换算到NDC；
/// 逐顶点透明度由拉伸比给出（球皮厚度t = t0/λ²，越薄越透），边缘再压暗一档做出体积感；
/// 轮廓的Catmull-Rom细分在`BalloonRenderMesh`里完成（决策65、72）。光照留到P7。
final class BalloonRenderer {
    // Inactive visual subfunction only; UI depth remains disabled until complete
    // gesture/volume/silhouette integration. Updated only by renderer's owner.
    var pressureVisualHeightRequests: [BalloonID: PressureVisualHeightRequest] = [:]
    // Same accepted tick as the snapshots, not a fresh geometry guess.
    var sharedWetSealVertexIndices: [BalloonID: [Int]] = [:]
    // Shared wet slots label one accepted world plane, not legacy asset chambers.
    var sharedWetPlaneEnabled = true
    var r141ReferenceContourIndices: [BalloonID: (buffer: MTLBuffer, count: Int)] = [:]
    /// 与着色器里的`Uniforms`逐字节对应。
    struct Uniforms {
        var originAndScale: SIMD4<Float>  // xy：该表面左下角的世界坐标（米）；zw：米到NDC的比例
        var color: SIMD4<Float>           // rgb：气球颜色；a：整体不透明度倍率
        /// 渐变的另一端颜色（决策150）：着色器按顶点`uv.x`在`color`与`colorB`之间混合。
        /// 除连接线外一律与`color`相同，此时`mix`恒等于`color`，其余路径逐位不变。
        var colorB: SIMD4<Float>
        /// 材质参数（IF-1）：x不透明度倍率、y边缘压暗下限、z中心提亮上限、w用户指定的透明度。
        var material: SIMD4<Float>
        /// xy：本只气球的质心（米）；z：有效光源数；w：光照总强度（0为关闭）。
        var centerAndLights: SIMD4<Float>
        /// x：镜面高光增益（决策124）。辉光与连接线取0，否则它们也会被打上高光。
        var extra: SIMD4<Float>
        /// 表面处理之一（决策162）：x窄瓣指数、y窄瓣增益、z宽瓣指数、w宽瓣增益。
        var surfaceA: SIMD4<Float>
        /// 表面处理之二（决策162）：x轮廓光指数、y轮廓光增益、z掺白量、w色偏增益（珠光是干涉、金属是Schlick染色）。
        var surfaceB: SIMD4<Float>
        /// 花纹之一（决策162）：xy条带频率向量、z噪声频率、w域扭曲强度。
        var patternA: SIMD4<Float>
        /// 花纹之二（决策162）：xy逐球随机种子、z条带锐度、w花纹类型（0无、1玛瑙、2彩云）。
        var patternB: SIMD4<Float>
        /// 花纹之三（决策167）：xy花纹的uv中心、z弧面映射强度。
        /// w：EDR高光免钳位标记（决策184渲染侧待办，非0时片元最后一步跳过`min(rgb,1.0)`）。
        /// 原文档写"未用"，这是当时唯一空着的分量；由`draw(texture:...)`按渲染目标的实际像素格式
        /// （`.rgba16Float`即EDR）逐draw填，不是一个常驻设置——像素格式才是唯一事实来源，
        /// 这个标记只是把它从「纹理格式」转译成着色器能读的一个数。
        var patternC: SIMD4<Float>
        /// 图案叠加（需求1下半，决策178）：x层数（0到4）、y墨的遮盖力、z参考包围盒宽高比W/H、w随拉伸淡出系数。
        var overlayInfo: SIMD4<Float>
        /// 逐层放置：xy弧面坐标系里的锚点、z贴片在u方向的半宽（uv单位）、w旋转（弧度）。
        ///
        /// **必须是定长元组，不能用数组**：`setFragmentBytes`拷的是内存快照，
        /// Swift数组在结构体里只是一个指针，GPU会读到垃圾。`lightPositions`已经是这个写法。
        var overlayPlacement: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        /// 逐层形态：x贴片在v方向的半高、y纹理数组的片索引、z整层不透明度、w着色模式（0原色、1乘色、2蒙版）。
        var overlayShape: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        /// 逐层颜色：rgb着色、a着色强度。
        var overlayTint: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        /// 花纹色：玛瑙用`tint0`（纹路色）；彩云三个都用。`tint0.w`用作高光微闪开关（0关、1开），`tint1.w`/`tint2.w`未使用。
        var tint0: SIMD4<Float>
        var tint1: SIMD4<Float>
        var tint2: SIMD4<Float>
        /// 光源位置与半径：xy位置（米）、z影响半径（米）、w强度。
        var lightPositions: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                             SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        /// 光源颜色（rgb）。
        var lightColors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                          SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        /// IF-10液面：xyz为世界坐标origin与驻波振幅，w为该腔是否有液面。
        var liquidOrigins: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        /// IF-10液面：xy为法向，z为波长，w为充填比例。
        var liquidNormals: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var liquidSeal: SIMD4<Float> = .zero
        var opticalGrid: SIMD4<Float> = .zero
        var opticalFrame: SIMD4<Float> = .zero
        var pressureVisualHeight: SIMD4<Float> = .zero

        /// 非气球路径（描边、外发光、连接线、窗口辉光）用：把材质与花纹一并归中性。
        /// **必须归零花纹与掺白**，否则最后一只气球的玛瑙纹与哑光的掺白会印到描边与连接线上——
        /// 这几处共用同一条管线、`uniforms`是逐draw覆盖的，漏一个字段就串色。
        mutating func makeNeutral() {
            material = SIMD4(1, 1, 1, 1)
            extra = SIMD4(0, 0, 0, 0)
            centerAndLights = SIMD4(0, 0, 0, 0)
            surfaceA = SIMD4(40, 0.62, 8, 0.13)
            surfaceB = SIMD4(3, 0.18, 0, 0)
            patternA = .zero
            patternB = .zero
            patternC = .zero
            // 图案也必须归零（决策162 已经在这一处栽过一次：漏掉花纹与掺白，
            // 最后一只气球的玛瑙纹印到了描边上）。`uniforms`是逐draw覆盖的，漏一项就串。
            overlayInfo = .zero
            opticalGrid = .zero; opticalFrame = .zero; pressureVisualHeight = .zero
            overlayPlacement = (.zero, .zero, .zero, .zero)
            overlayShape = (.zero, .zero, .zero, .zero)
            overlayTint = (.zero, .zero, .zero, .zero)
            tint0 = .zero; tint1 = .zero; tint2 = .zero
            liquidOrigins = (.zero, .zero, .zero, .zero, .zero, .zero)
            liquidNormals = (.zero, .zero, .zero, .zero, .zero, .zero)
            liquidSeal = .zero
        }
    }

    /// 一根连接线（决策150）：折线（含两端锚点）加两端颜色，着色器按弧长在两端之间渐变。
    struct ConnectionLine {
        var points: [Vector2]
        var colorA: SIMD4<Float>
        var colorB: SIMD4<Float>
    }

    /// 连接线的最终不透明度相对气球自身透明度的倍率（决策150）。
    /// 0.85贴近标准气球轮廓处的观感（约0.87），**是代理定的初值、待需求方确认**；
    /// 透明的气球拿到透明的绳子，这是「透明度与气球接近」的一种读法。
    static var connectionAlphaScale = 0.85

    struct ShapeResources {
        var mesh: BalloonRenderMesh
        var indexBuffer: MTLBuffer
        var indexCount: Int
        /// 按材料UV生成的最近采样腔编号图。0为喉道或无腔，1到6对应资产chambers下标加1。
        var liquidRegionTexture: MTLTexture
    }

    /// 建`CAMetalLayer`的表面要用同一个设备（不设`device`时`nextDrawable()`直接返回nil，一帧都画不出来）。
    let device: MTLDevice
    let queue: MTLCommandQueue
    /// 两条管线只有颜色附件的像素格式不同（其余描述符逐字段相同）。
    /// **像素格式的唯一事实来源是渲染目标本身**：`draw(texture:...)`按`texture.pixelFormat`
    /// 二选一，不读任何独立存的「EDR开关」——`LayerManager`的`CAMetalLayer.pixelFormat`
    /// 与这里的选择永远不可能对不上，因为两边看的是同一份`MTLTexture`（决策184EDR渲染侧待办）。
    let pipelineSDR: MTLRenderPipelineState
    let pipelineEDR: MTLRenderPipelineState
    /// 抗锯齿开启时用的4×MSAA管线（同一份描述符，只多设`rasterSampleCount`）。
    /// 1.1.0需求方反馈第9条：放气态气球即使没有描边，轮廓锯齿感也很严重——
    /// 管线原来完全没有多重采样（`rasterSampleCount`默认1），硬边三角形在贴近水平/垂直的浅角度
    /// 边缘上必然出现锯齿，深凹形状（放气态）的折痕、颈根这类浅角度边特别多，观感最明显。
    /// 见`data/investigations/outline-and-silhouette-aliasing/README.md`「归因(iii)」。
    let pipelineSDR4x: MTLRenderPipelineState
    let pipelineEDR4x: MTLRenderPipelineState
    let flatEffectSDR: MTLRenderPipelineState
    let flatEffectEDR: MTLRenderPipelineState
    let flatEffectSDR4x: MTLRenderPipelineState
    let flatEffectEDR4x: MTLRenderPipelineState
    /// 同一只选中气球的三层描边先写入此覆盖图，R/G/B依次是辉光、本色、白带。
    /// 通道内取最大覆盖，避免凹角或狭窄气嘴重复source-over；每只球单独清除，球与球之间仍按原顺序合成。
    let selectionMaskPipeline: MTLRenderPipelineState
    let selectionMaskPipeline4x: MTLRenderPipelineState
    let selectionCompositeSDR: MTLRenderPipelineState
    let selectionCompositeEDR: MTLRenderPipelineState
    let selectionCompositeSDR4x: MTLRenderPipelineState
    let selectionCompositeEDR4x: MTLRenderPipelineState
    /// 一个选中轮廓对应一个裁剪后的覆盖图。槽位按本帧轮廓顺序复用，避免每球整张屏幕的mask解析。
    struct SelectionMaskTextures {
        var resolve: MTLTexture
        var multisample: MTLTexture?
        var width: Int
        var height: Int
        var sampleCount: Int
    }
    struct PreparedSelectionMask {
        var texture: MTLTexture
        var destinationScissor: MTLScissorRect
        /// xy是小mask在主目标中的左上UV，zw是主目标UV到小maskUV的倍率。
        var sampleTransform: SIMD4<Float>
        var color: SIMD4<Float>
    }
    var selectionMasksBySlot: [[SelectionMaskTextures?]] = [[], [], []]
    /// 抗锯齿采样数：1＝旧行为（关闭，逐位不变，供回归对照）、4＝默认（1.1.0新default）。
    /// 只支持这两个值，其余取值按最接近的一档处理。
    static var antialiasSampleCount: Int = 4
    struct MultisampleKey: Hashable {
        var width: Int
        var height: Int
        var format: MTLPixelFormat
        var sampleCount: Int
    }
    /// 4×MSAA的中间纹理（Apple Silicon 上使用 `.memoryless` 留在片上 tile 内存）。
    var multisampleCache: [MultisampleKey: MTLTexture] = [:]
    /// 每形状的索引缓冲与细分网格（资产注册时建一次）。
    var shapes: [String: ShapeResources] = [:]
    /// 每形状的资产（供`BalloonMeshBuffers.build`用）。
    var assets: [String: BalloonMeshAsset] = [:]
    var assetsV2: [String: BalloonMeshAssetV2] = [:]
    /// Per-shape constants of `BalloonMeshBuffers.build`, made with the asset at registration.
    var meshPlans: [String: BalloonMeshBuffers.Plan] = [:]
    /// Last prepared reference geometry per balloon with the exact inputs it was made from
    /// (`prepareGeometry` reuses it only for bit-identical inputs). Entries unused for 512
    /// `prepareGeometry` calls are dropped.
    var referenceGeometryCache: [BalloonID: ReferenceGeometryCacheEntry] = [:]
    var referenceGeometryClock = 0
    struct ReferenceGeometryCacheEntry {
        let plan: BalloonMeshBuffers.Plan
        let boundaryCount: Int
        let vertices: [SIMD2<Float>]
        let lambda: [Float]
        let regionShape: [Float]
        let loopSizes: [Int]
        let refinesInterior: Bool
        let geometry: PreparedGeometry
        let contour: (buffer: MTLBuffer, count: Int)?
        var lastUsed: Int

        func matches(plan: BalloonMeshBuffers.Plan, boundaryCount: Int, snapshot: BalloonSnapshot,
                     refinesInterior: Bool) -> Bool {
            self.plan === plan && self.boundaryCount == boundaryCount && self.refinesInterior == refinesInterior
                && loopSizes == snapshot.loopSizes && Self.sameBits(vertices, snapshot.vertices)
                && Self.sameBits(lambda, snapshot.lambdaPerVertex) && Self.sameBits(regionShape, snapshot.regionShape)
        }

        /// Bitwise equality (`==` would equate -0 with +0, which reach the vertex buffer as they are).
        static func sameBits<T>(_ a: [T], _ b: [T]) -> Bool {
            a.count == b.count && a.withUnsafeBytes { x in
                b.withUnsafeBytes { y in x.count == 0 || memcmp(x.baseAddress!, y.baseAddress!, x.count) == 0 }
            }
        }
    }
    /// 轮转使用的三重动态顶点/数据缓冲与CPU暂存（稳态零 per-frame MTLBuffer 分配）。
    var scratch: [BalloonMeshBuffers.Vertex] = []
    var selectionScratch: [BalloonMeshBuffers.Vertex] = []
    var connectionScratch: [BalloonMeshBuffers.Vertex] = []
    var glowScratch: [BalloonMeshBuffers.Vertex] = []
    var wetOutletScratch: [SIMD2<Float>] = []
    var ringBuffers: [MTLBuffer?] = [nil, nil, nil]
    var ringSlot = 0
    let inFlightSemaphore = DispatchSemaphore(value: 3)

    deinit {
        // Drain all 3 in-flight command buffer slots before releasing the semaphore,
        // preventing Darwin `_dispatch_semaphore_dispose` SIGILL when value < initial count.
        for _ in 0..<3 { inFlightSemaphore.wait() }
        for _ in 0..<3 { inFlightSemaphore.signal() }
    }
    var lastFrameBufferAllocations: Int = 0
    var patternOverlaySettings: PatternOverlayRenderSettings?
    /// 逐形状的材料坐标系重心（决策167）。
    var uvCentres: [String: SIMD2<Float>] = [:]
    /// 逐形状的参考包围盒宽高比W/H（决策178）。
    var bboxAspects: [String: Float] = [:]
    /// 图案纹理数组与「图像id到片索引」（决策178）。库为空时`inkTextures`是那张1×1全透明占位。
    ///
    /// **占位不能省**：Metal对未绑定纹理的采样是未定义行为，不同驱动上表现不同，
    /// 而着色器的层循环是运行时条件、编译器不保证不取纹理——不能赌「层数是0所以不会采样」。
    private(set) var inkTextures: MTLTexture?
    private(set) var inkSliceOf: [UUID: Int] = [:]
    /// 逐类型图案配置的**已解析**形式（图案批次4，方案§5.4末段）：锚点、半宽半高、旋转、片索引、
    /// 着色候选都算好，键是`BalloonShape.rawValue`、值按`ShapeOverlayConfig.slots`同序排列。
    /// 只在`setShapeOverlays`被调用时重建（设置变更时），不在渲染路径上翻字典查字符串或查颜色预设名。
    var preparedOverlays: [String: [PreparedOverlaySlot]] = [:]

    /// 装配图案纹理。`images`为空时也会建出那张占位片。
    func setPatternImages(_ images: [PatternImage]) {
        guard let built = PatternImageLibrary.buildTextureArray(device: device, images: images) else { return }
        inkTextures = built.texture
        inkSliceOf = built.sliceOf
    }

    /// 只给离屏验证用（`--overlay-preview`）：直接塞一张纹理数组，绕过图像库。
    func setPatternTextureForTesting(_ texture: MTLTexture) { inkTextures = texture }

    /// 逐类型图案配置（图案批次4）：设置变更时调用一次（与`setPatternImages`同一节奏），
    /// 调用方须**先**调过一次`setPatternImages`（本方法要用`inkSliceOf`把`imageID`换成片索引）。
    ///
    /// `colorPresets`只用来解析`OverlayTintSource.randomList`里的`.preset(name)`——
    /// 与`BalloonColor.key`按名称找`ColorPreset`同一口径，预设改了色值、下次设置变更通知
    /// 重新调用本方法后，场上气球的图案颜色跟着变（方案§5.4末段）。
    func setShapeOverlays(_ configs: [String: ShapeOverlayConfig], images: [PatternImage], colorPresets: [ColorPreset]) {
        let imagesByID = Dictionary(uniqueKeysWithValues: images.map { ($0.id, $0) })
        var out: [String: [PreparedOverlaySlot]] = [:]
        for (shape, config) in configs {
            out[shape] = config.slots.map { prepareOverlaySlot($0, imagesByID: imagesByID, colorPresets: colorPresets) }
        }
        preparedOverlays = out
    }

    func prepareOverlaySlot(_ slot: OverlaySlot, imagesByID: [UUID: PatternImage],
                                    colorPresets: [ColorPreset]) -> PreparedOverlaySlot {
        let image = imagesByID[slot.imageID]
        let slice = image.flatMap { inkSliceOf[$0.id] } ?? 0
        var candidates: [SIMD4<Float>] = []
        var isFollowBalloon = false
        var followLighten: Float = 0.3
        switch slot.tint {
        case let .fixed(rgba):
            candidates = [SIMD4(Float(rgba.red), Float(rgba.green), Float(rgba.blue), 1)]
        case let .randomList(list):
            candidates = list.map { candidate -> SIMD4<Float> in
                switch candidate {
                case let .literal(rgba):
                    return SIMD4(Float(rgba.red), Float(rgba.green), Float(rgba.blue), 1)
                case let .preset(name):
                    guard let p = colorPresets.first(where: { $0.name == name }) else { return SIMD4(1, 1, 1, 1) }
                    return SIMD4(Float(p.red), Float(p.green), Float(p.blue), 1)
                }
            }
            if candidates.isEmpty { candidates = [SIMD4(1, 1, 1, 1)] }
        case let .followBalloon(lighten):
            isFollowBalloon = true
            followLighten = Float(lighten)
            candidates = [SIMD4(1, 1, 1, 1)]
        }
        return PreparedOverlaySlot(anchor: SIMD2(Float(slot.anchorU), Float(slot.anchorV)),
                                   boundaryDistance: Float(slot.boundaryDistance),
                                   halfWidth: Float(slot.halfWidth),
                                   imageAspect: Swift.max(Float(image?.aspect ?? 1), 1e-4),
                                   rotation: Float(slot.rotationDegrees) * .pi / 180,
                                   slice: slice, tintMode: Int(slot.tintMode.shaderIndex),
                                   opacity: Float(slot.opacity), tintCandidates: candidates,
                                   isFollowBalloon: isFollowBalloon, followLighten: followLighten)
    }

    /// 一个叠加位解析后的、渲染路径可以直接用的形态（图案批次4）。
    struct PreparedOverlaySlot {
        var anchor: SIMD2<Float>
        var boundaryDistance: Float
        var halfWidth: Float
        var imageAspect: Float
        var rotation: Float
        var slice: Int
        var tintMode: Int
        var opacity: Float
        /// 着色候选：按`BalloonDecor.tints[i]`取下标；`isFollowBalloon`时改用气球自身颜色，不看候选。
        var tintCandidates: [SIMD4<Float>]
        var isFollowBalloon: Bool
        var followLighten: Float
    }

    /// 把一只气球的`decor`换算成`draw(...)`要用的`[TestOverlay]`。
    ///
    /// **`decor == .none`时退回`overlayForTesting`**：这是批次2、3遗留的测试注入口，
    /// `--overlay-preview`与既有的`MaterialTests`／`RenderSurfaceTests`都靠它直接摆一层图案、
    /// 不经过设置与图像库。只要调用方没有给这只球解析过`decor`（没有配置，或者是走`--render-preview`
    /// 这类完全不知道图案系统存在的旧路径），行为与批次4之前逐字节相同。
    /// `decor`不是`.none`时才走真正的配置——即使解析结果是空（比如配置被删掉了），也不再退回
    /// `overlayForTesting`，否则「这只球明明没配图案」会被测试注入的图案污染。
    func resolvedOverlays(shape: String, decor: BalloonDecor, balloonColor: SIMD4<Float>) -> [TestOverlay] {
        guard decor != BalloonDecor.none else { return overlayForTesting }
        guard let prepared = preparedOverlays[shape], !prepared.isEmpty else { return [] }
        var result: [TestOverlay] = []
        for (i, raw) in decor.slots.enumerated() where result.count < 4 {
            let idx = Int(raw)
            guard idx >= 0, idx < prepared.count else { continue }
            let p = prepared[idx]
            let tint: SIMD4<Float>
            if p.isFollowBalloon {
                let base = SIMD3(balloonColor.x, balloonColor.y, balloonColor.z)
                let lightened = base + (SIMD3<Float>(1, 1, 1) - base) * p.followLighten
                tint = SIMD4(lightened.x, lightened.y, lightened.z, 1)
            } else {
                let tintIndex = i < decor.tints.count ? Int(decor.tints[i]) : 0
                let clamped = Swift.min(Swift.max(tintIndex, 0), p.tintCandidates.count - 1)
                tint = p.tintCandidates.isEmpty ? SIMD4(1, 1, 1, 1) : p.tintCandidates[clamped]
            }
            result.append(TestOverlay(anchor: p.anchor, halfWidth: p.halfWidth, slice: p.slice,
                                      boundaryDistance: p.boundaryDistance, imageAspect: p.imageAspect,
                                      rotation: p.rotation, tint: tint, tintMode: p.tintMode, opacity: p.opacity))
        }
        return result
    }
    /// 一层图案的**已解析**放置。批次3把它扩成完整的一层，批次4的逐类型配置会填同一个结构。
    ///
    /// **锚点与半宽存的是「平摊」量，不是弧面量。** 方案原文写的是存弧面坐标，我改了：
    /// 弧面换算要乘一个与`patternCurvature`有关的系数，而那是一个**用户可调的滑杆**——
    /// 把弧面坐标烘进存档，用户一动滑杆所有人的图案位置就跟着挪。
    /// 存平摊量加锚点处的`boundaryDistance`（编辑器一次点定位就一并拿到），
    /// 每次填`Uniforms`时现算，滑杆怎么动图案都待在用户摆的那块球皮上。
    struct TestOverlay {
        /// 平摊材料坐标（`uv`）里的锚点。
        var anchor: SIMD2<Float>
        /// u方向半宽，单位是「参考包围盒高度的比例」——与着色器里`d.x`乘过`bboxAspect`之后的尺度一致，
        /// 所以正方形的图给出的贴片就是正方形的。
        var halfWidth: Float
        /// 纹理数组的片索引。
        var slice: Int
        /// 锚点处的到边界归一化距离，弧面换算要用。默认1（重心处，k=1、不挪动）。
        var boundaryDistance: Float = 1
        /// 图像自身的宽高比（宽/高）。半高按它算，不乘的话非方图会被拉成方的。
        var imageAspect: Float = 1
        /// 贴片自转，弧度。
        var rotation: Float = 0
        /// 着色：`tintMode` 0原色、1乘色、2蒙版；`tint.w`是强度。
        var tint: SIMD4<Float> = .zero
        var tintMode: Int = 0
        /// 这一层自己的不透明度倍率。
        var opacity: Float = 1
    }
    var overlayForTesting: [TestOverlay] = []
    static var overlayCurvatureForTesting: Float = 1

    /// 兜底：`init`没建纹理时，第一次绘制前建一张最小的占位。
    func ensureInkTexture() {
        guard inkTextures == nil else { return }
        setPatternImages([])
    }
    let gpuMetricsLock = NSLock()
    var lastCompletedGPUSeconds = 0.0
    var pendingOnscreenGPUSeconds: Double?
    /// Recent GPU duration for timings, including offscreen captures.
    var lastGPUSeconds: Double { gpuMetricsLock.withLock { lastCompletedGPUSeconds } }

    // The alert monitor reads each sample at most once and only uses live drawable work.
    func takeOnscreenGPUSeconds() -> Double? {
        gpuMetricsLock.withLock {
            defer { pendingOnscreenGPUSeconds = nil }
            return pendingOnscreenGPUSeconds
        }
    }

    func recordGPUCompletion(_ seconds: Double, onscreen: Bool) {
        guard seconds > 0, seconds.isFinite else { return }
        gpuMetricsLock.withLock {
            lastCompletedGPUSeconds = seconds
            if onscreen { pendingOnscreenGPUSeconds = seconds }
        }
    }
    let pipelineObservationEnabled = ProcessInfo.processInfo.environment["BALLOON_R141_PIPELINE_OBSERVATION"] == "1"
    var pipelineOffscreenCompletion: (hostTime: Double, success: Bool)?

    /// 细分级别（决策65：一到两级）。
    var subdivisionLevel = 2
    /// 轮廓预平滑的遍数与权重（决策72：去掉颈根带末端的折角；插值样条本身穿过折角点，去不掉）。
    var smoothingPasses = 2
    var smoothingWeight: Float = 0.35

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let library = try device.makeLibrary(source: BalloonRenderer.shaderSource, options: nil)
            func makePipeline(vertex: String, fragment: String, pixelFormat: MTLPixelFormat, sampleCount: Int) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: vertex)
                descriptor.fragmentFunction = library.makeFunction(name: fragment)
                descriptor.rasterSampleCount = sampleCount
                let attachment = descriptor.colorAttachments[0]!
                attachment.pixelFormat = pixelFormat
                attachment.isBlendingEnabled = true
                attachment.rgbBlendOperation = .add
                attachment.alphaBlendOperation = .add
                attachment.sourceRGBBlendFactor = .one
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try device.makeRenderPipelineState(descriptor: descriptor)
            }
            self.pipelineSDR = try makePipeline(vertex: "balloonVertex", fragment: "balloonFragment", pixelFormat: .bgra8Unorm, sampleCount: 1)
            self.pipelineEDR = try makePipeline(vertex: "balloonVertex", fragment: "balloonFragment", pixelFormat: .rgba16Float, sampleCount: 1)
            self.pipelineSDR4x = try makePipeline(vertex: "balloonVertex", fragment: "balloonFragment", pixelFormat: .bgra8Unorm, sampleCount: 4)
            self.pipelineEDR4x = try makePipeline(vertex: "balloonVertex", fragment: "balloonFragment", pixelFormat: .rgba16Float, sampleCount: 4)
            self.flatEffectSDR = try makePipeline(vertex: "flatEffectVertex", fragment: "flatEffectFragment", pixelFormat: .bgra8Unorm, sampleCount: 1)
            self.flatEffectEDR = try makePipeline(vertex: "flatEffectVertex", fragment: "flatEffectFragment", pixelFormat: .rgba16Float, sampleCount: 1)
            self.flatEffectSDR4x = try makePipeline(vertex: "flatEffectVertex", fragment: "flatEffectFragment", pixelFormat: .bgra8Unorm, sampleCount: 4)
            self.flatEffectEDR4x = try makePipeline(vertex: "flatEffectVertex", fragment: "flatEffectFragment", pixelFormat: .rgba16Float, sampleCount: 4)
            func makeSelectionMaskPipeline(sampleCount: Int) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "selectionMaskVertex")
                descriptor.fragmentFunction = library.makeFunction(name: "selectionMaskFragment")
                descriptor.rasterSampleCount = sampleCount
                let attachment = descriptor.colorAttachments[0]!
                attachment.pixelFormat = .rgba8Unorm
                attachment.isBlendingEnabled = true
                attachment.rgbBlendOperation = .max
                attachment.alphaBlendOperation = .max
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = .one
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationAlphaBlendFactor = .one
                return try device.makeRenderPipelineState(descriptor: descriptor)
            }
            self.selectionMaskPipeline = try makeSelectionMaskPipeline(sampleCount: 1)
            self.selectionMaskPipeline4x = try makeSelectionMaskPipeline(sampleCount: 4)
            self.selectionCompositeSDR = try makePipeline(vertex: "selectionCompositeVertex", fragment: "selectionCompositeFragment", pixelFormat: .bgra8Unorm, sampleCount: 1)
            self.selectionCompositeEDR = try makePipeline(vertex: "selectionCompositeVertex", fragment: "selectionCompositeFragment", pixelFormat: .rgba16Float, sampleCount: 1)
            self.selectionCompositeSDR4x = try makePipeline(vertex: "selectionCompositeVertex", fragment: "selectionCompositeFragment", pixelFormat: .bgra8Unorm, sampleCount: 4)
            self.selectionCompositeEDR4x = try makePipeline(vertex: "selectionCompositeVertex", fragment: "selectionCompositeFragment", pixelFormat: .rgba16Float, sampleCount: 4)
        } catch {
            NSLog("BalloonRenderer: 管线创建失败 \\(error)")
            return nil
        }
    }

    /// IF-10的离散腔掩码只依赖资产不依赖物理快照，注册时建一次。材料UV已随顶点传给片元，
    /// 因此跨腔三角仍可按像素落点选腔，喉道不属于任何chamber，保持0。
    func liquidRegionTexture(for asset: BalloonMeshAsset) -> MTLTexture? {
        let side = 512
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        // Match MeshInstantiation.makeRegions: chambers, then all throats,
        // including the nozzle. Omitting throats leaves valid published slots
        // unreachable in the texture and makes a water-filled neck look dry.
        let materialRegions = asset.chambers.map(\.vertexIDs) + asset.throats.map(\.vertexIDs)
        let polygons: [[Vector2]] = materialRegions.prefix(6).map { vertexIDs in
            vertexIDs.compactMap { index in
                guard index < asset.interior.uv.count else { return nil }
                return asset.interior.uv[index]
            }
        }
        // 每行求交一次，填相邻交点间的像素。与逐像素奇偶射线采用相同的半开边界，
        // 避免每次注册七形状时做512²乘轮廓边数的重复遍历。
        var pixels = [UInt8](repeating: 0, count: side * side)
        for y in 0..<side {
            let v = (Double(y) + 0.5) / Double(side)
            for (region, polygon) in polygons.enumerated() {
                var crossings: [Double] = []
                for index in polygon.indices {
                    let a = polygon[index], b = polygon[(index + 1) % polygon.count]
                    if (a.y > v) != (b.y > v) {
                        crossings.append((b.x - a.x) * (v - a.y) / (b.y - a.y) + a.x)
                    }
                }
                crossings.sort()
                for index in stride(from: 0, to: crossings.count - 1, by: 2) {
                    let first = max(0, min(side, Int(ceil(crossings[index] * Double(side) - 0.5))))
                    let end = max(first, min(side, Int(ceil(crossings[index + 1] * Double(side) - 0.5))))
                    for x in first..<end where pixels[y * side + x] == 0 {
                        pixels[y * side + x] = UInt8(region + 1)
                    }
                }
            }
        }
        pixels.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: side) }
        return texture
    }

    /// 注册 Unified v2 资产（零细分、保留准确 uvCentroid 与零负权重调和内部网格）。
    func register(assetV2: BalloonMeshAssetV2) {
        assetsV2[assetV2.shape] = assetV2
        let legacy = assetV2.toLegacyAsset()
        register(asset: legacy, forcedSubdivisionLevel: 0)
        uvCentres[assetV2.shape] = SIMD2(Float(assetV2.uvCentroid.x), Float(assetV2.uvCentroid.y))
    }

    /// 注册资产（`WorldCommand.registerMesh`同时做）：建一次细分网格与索引缓冲。
    func register(asset: BalloonMeshAsset, forcedSubdivisionLevel: Int? = nil) {
        let level = assetsV2[asset.shape] != nil ? 0 : (forcedSubdivisionLevel ?? subdivisionLevel)
        let mesh = BalloonRenderMesh.build(asset: asset, level: level)
        let bytes = mesh.indices.count * MemoryLayout<UInt32>.stride
        guard bytes > 0, let buffer = device.makeBuffer(bytes: mesh.indices, length: bytes, options: .storageModeShared),
              let regionTexture = liquidRegionTexture(for: asset) else { return }
        shapes[asset.shape] = ShapeResources(mesh: mesh, indexBuffer: buffer, indexCount: mesh.indices.count,
                                              liquidRegionTexture: regionTexture)
        assets[asset.shape] = asset
        meshPlans[asset.shape] = BalloonMeshBuffers.Plan(asset: asset)
        var bminX = Double.infinity, bmaxX = -Double.infinity, bminY = Double.infinity, bmaxY = -Double.infinity
        for p in asset.keyframes.standard {
            bminX = Swift.min(bminX, p.x); bmaxX = Swift.max(bmaxX, p.x)
            bminY = Swift.min(bminY, p.y); bmaxY = Swift.max(bmaxY, p.y)
        }
        if bmaxY > bminY { bboxAspects[asset.shape] = Float((bmaxX - bminX) / (bmaxY - bminY)) }
        let uvC = asset.uvCentroid
        uvCentres[asset.shape] = SIMD2(Float(uvC.x), Float(uvC.y))
    }

    var registeredShapes: Set<String> { Set(assets.keys) }

    func setSubdivisionLevel(_ level: Int) {
        guard level != subdivisionLevel else { return }
        subdivisionLevel = level
        for asset in Array(assets.values) { register(asset: asset) }
    }

    struct PreparedGeometry {
        var vertices: [BalloonMeshBuffers.Vertex]
        var physicalBoundary: [SIMD2<Float>]
        var outlineVertices: [SIMD2<Float>]
        var outlineLoopSizes: [Int]
        var renderFailure: String? = nil
    }

    /// 单只气球从快照到生产渲染顶点的固定路径。A7回归直接调用这里，确保红绿使用同一个产品接口。
    func prepareGeometry(snapshot: BalloonSnapshot, asset: BalloonMeshAsset,
                         mesh: BalloonRenderMesh, windows: [WindowObstacle]) -> PreparedGeometry {
        switch beginGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: windows) {
        case .ready(let geometry): return geometry
        case .compute(let job): return finishGeometry(job, job.run())
        }
    }

    /// Prepare the geometry of several balloons (`draw`'s per-balloon `prepareGeometry` calls)
    /// on several threads. Default on; off runs the jobs one after another on this thread.
    static var parallelGeometryPreparation = true

    /// `prepareGeometry` split at the renderer state it touches: `beginGeometry` (contour reset,
    /// appearance input, reference cache clock and lookup) and `finishGeometry` (contour and cache
    /// store) read and write renderer state; `GeometryJob.run` in between reads only its own
    /// inputs, so jobs of different balloons can run concurrently and give the same bits.
    enum GeometryStart {
        case ready(PreparedGeometry)
        case compute(GeometryJob)
    }

    struct GeometryResult {
        var geometry: PreparedGeometry
        var contour: (buffer: MTLBuffer, count: Int)?
    }

    func beginGeometry(snapshot: BalloonSnapshot, asset: BalloonMeshAsset,
                               mesh: BalloonRenderMesh, windows: [WindowObstacle]) -> GeometryStart {
        r141ReferenceContourIndices.removeValue(forKey: snapshot.id)
        var appearanceSnapshot = snapshot
        if asset.shape == "donut",
           snapshot.opticalMembraneStretchPolicyIdentity == OpticalMembraneStretchPolicy.identity,
           let optical = snapshot.opticalMembraneStretchPerVertex,
           optical.count == snapshot.lambdaPerVertex.count,
           optical.allSatisfy({ $0.isFinite && $0 > 0 }) {
            appearanceSnapshot.lambdaPerVertex = optical
        }
        let plan = meshPlans[asset.shape].flatMap { $0.matches(asset) ? $0 : nil }
        let refinesInterior = snapshot.liquidSurfaces?.isEmpty == false
        referenceGeometryClock &+= 1
        if referenceGeometryClock % 512 == 0 {
            let clock = referenceGeometryClock
            referenceGeometryCache = referenceGeometryCache.filter { clock &- $0.value.lastUsed < 512 }
        }
        // The reference path reads only these inputs (and the asset): when they are
        // bit-identical to this balloon's last prepared frame (a resting or asleep balloon),
        // the same result is reused instead of recomputed.
        let isV2 = assetsV2[asset.shape] != nil
        if isV2, let plan, let cached = referenceGeometryCache[snapshot.id],
           cached.matches(plan: plan, boundaryCount: mesh.boundaryCount, snapshot: appearanceSnapshot,
                          refinesInterior: refinesInterior) {
            precondition(mesh.level == 0 && mesh.inserted.isEmpty,
                         "V2/NC7 ordinary candidate requires an unsubdivided mesh")
            referenceGeometryCache[snapshot.id]?.lastUsed = referenceGeometryClock
            if let contour = cached.contour { r141ReferenceContourIndices[snapshot.id] = contour }
            return .ready(cached.geometry)
        }
        return .compute(GeometryJob(snapshot: snapshot, appearanceSnapshot: appearanceSnapshot, asset: asset,
            mesh: mesh, windows: windows, plan: plan, isV2: isV2, refinesInterior: refinesInterior,
            smoothingPasses: smoothingPasses, smoothingWeight: smoothingWeight, device: device,
            clock: referenceGeometryClock))
    }

    func finishGeometry(_ job: GeometryJob, _ result: GeometryResult) -> PreparedGeometry {
        let id = job.snapshot.id
        if let contour = result.contour { r141ReferenceContourIndices[id] = contour }
        if job.isV2, result.geometry.renderFailure == nil, let plan = job.plan {
            referenceGeometryCache[id] = ReferenceGeometryCacheEntry(
                plan: plan, boundaryCount: job.mesh.boundaryCount, vertices: job.snapshot.vertices,
                lambda: job.appearanceSnapshot.lambdaPerVertex, regionShape: job.snapshot.regionShape,
                loopSizes: job.snapshot.loopSizes, refinesInterior: job.refinesInterior, geometry: result.geometry,
                contour: result.contour, lastUsed: job.clock)
        }
        return result.geometry
    }

    /// One balloon's geometry from its own inputs (no renderer state).
    struct GeometryJob {
        let snapshot: BalloonSnapshot
        let appearanceSnapshot: BalloonSnapshot
        let asset: BalloonMeshAsset
        let mesh: BalloonRenderMesh
        let windows: [WindowObstacle]
        let plan: BalloonMeshBuffers.Plan?
        let isV2: Bool
        let refinesInterior: Bool
        let smoothingPasses: Int
        let smoothingWeight: Float
        let device: MTLDevice
        /// `referenceGeometryClock` when this job began (the cache entry's `lastUsed`).
        let clock: Int

        func run() -> GeometryResult {
            if isV2 {
                let vertices = BalloonMeshBuffers.build(snapshot: appearanceSnapshot, asset: asset, windows: [],
                                                        indices: [], buildInPlaneNormals: true,
                                                        plan: plan).vertices
                let physicalBoundary = Array(vertices.prefix(mesh.boundaryCount).map(\.position))
                return GeometryResult(geometry: PreparedGeometry(vertices: vertices, physicalBoundary: physicalBoundary,
                    outlineVertices: physicalBoundary, outlineLoopSizes: snapshot.loopSizes), contour: nil)
            }
            var vertices = BalloonMeshBuffers.build(snapshot: appearanceSnapshot, asset: asset, windows: windows,
                                                     indices: [], buildInPlaneNormals: true,
                                                     plan: plan).vertices
            let physicalBoundary = Array(vertices.prefix(mesh.boundaryCount).map(\.position))
            let nozzle = Set(asset.nozzle.vertices)
            mesh.smoothBoundary(&vertices, passes: smoothingPasses, weight: smoothingWeight,
                                skipping: nozzle)
            if snapshot.shape.isCustom && snapshot.loopSizes.count > 2 {
                // At the ridges between holes, cancel opposing gradients instead of
                // normalizing their small residual into a full-strength highlight.
                let positions = vertices.map { Vector2(x: Double($0.position.x), y: Double($0.position.y)) }
                r141ApplyCoherentNormals(to: &vertices, positions: positions, triangles: asset.interior.triangles,
                    distance: vertices.map { Double($0.boundaryDistance) })
            }
            mesh.appendInserted(to: &vertices)
            let outline = (vertices: snapshot.vertices, loopSizes: snapshot.loopSizes)
            return GeometryResult(geometry: PreparedGeometry(vertices: vertices, physicalBoundary: physicalBoundary,
                outlineVertices: outline.vertices, outlineLoopSizes: outline.loopSizes), contour: nil)
        }
    }

    /// `prepareGeometry` for every balloon `draw` will draw, in balloon order (nil where `draw`
    /// skips the balloon). With `parallelGeometryPreparation` and distinct balloon ids, every
    /// balloon begins (in order), the jobs run concurrently (the calling thread is one of the
    /// workers), then every balloon finishes (in order). That leaves the renderer state and the
    /// results as consecutive `prepareGeometry` calls do: a balloon reads and writes only its
    /// own cache and contour entries, the clock advances once per balloon in the same order,
    /// and a purge between a begin and its finish only drops an entry the finish stores again.
    func prepareGeometries(_ balloons: [BalloonSnapshot], windows: [WindowObstacle]) -> [PreparedGeometry?] {
        var drawn: [(index: Int, asset: BalloonMeshAsset, mesh: BalloonRenderMesh)] = []
        drawn.reserveCapacity(balloons.count)
        for (index, b) in balloons.enumerated() {
            guard let resources = shapes[b.shape.rawValue], let asset = assets[b.shape.rawValue],
                  b.vertices.count == asset.vertexCount else { continue }
            drawn.append((index, asset, resources.mesh))
        }
        var prepared = [PreparedGeometry?](repeating: nil, count: balloons.count)
        guard Self.parallelGeometryPreparation, drawn.count >= 2,
              Set(drawn.map { balloons[$0.index].id }).count == drawn.count else {
            for d in drawn {
                prepared[d.index] = prepareGeometry(snapshot: balloons[d.index], asset: d.asset, mesh: d.mesh, windows: windows)
            }
            return prepared
        }
        let starts = drawn.map { beginGeometry(snapshot: balloons[$0.index], asset: $0.asset, mesh: $0.mesh, windows: windows) }
        var jobs: [(slot: Int, job: GeometryJob)] = []
        for (slot, start) in starts.enumerated() {
            if case .compute(let job) = start { jobs.append((slot, job)) }
        }
        var results = [GeometryResult?](repeating: nil, count: starts.count)
        results.withUnsafeMutableBufferPointer { out in
            DispatchQueue.concurrentPerform(iterations: jobs.count) { k in
                out[jobs[k].slot] = jobs[k].job.run()
            }
        }
        for (slot, start) in starts.enumerated() {
            switch start {
            case .ready(let geometry): prepared[drawn[slot].index] = geometry
            case .compute(let job): prepared[drawn[slot].index] = finishGeometry(job, results[slot]!)
            }
        }
        return prepared
    }

    /// 光照总强度（0关闭）。由设置注入。
    /// 散射光强度（滑块值0到1）。实际用的是`lightingGain * diffuseGainAtFullSlider`：
    /// 需求方2026-09-16实测0.18是合适的散射强度，因此把滑块0.5映射到0.18（决策132）。
    var lightingGain: Float = 0.5
    var interBalloonLightingEnabled = true
    /// 设置项`AppSettings.liquidSurfaceVisible`的渲染侧镜像。关掉后即使暂停帧仍持有旧快照也不画水位。
    var liquidSurfaceVisible = true
    /// 滑块打满时的散射增益。滑块0.5 → 0.18。
    static let diffuseGainAtFullSlider: Float = 0.36
    /// 镜面高光强度（滑块值0到1），与散射分开控制（需求方2026-09-16：高光过强且不受光照强度滑块控制）。
    var specularGain: Float = 0.45
    /// 高光微闪开关（R21）：默认关。
    var sparkleHighlightsEnabled = false
    /// 高光的主光方向（世界坐标的xy，屏幕左上方来光）。固定不变，否则气球一转高光就跳（决策128）。
    static let keyLightDirection = SIMD2<Float>(-0.62, 0.62)
    /// 每只气球最多参与光照演算的光源数（需求4.2.3.3要求可设置；着色器上限8）。
    var maxLightsPerBalloon = 4
    /// 额外光源（窗口作为光源，需求4.2.3.3的可选高级功能）：位置、半径、强度与颜色。
    var extraLights: [(position: Vector2, radius: Double, intensity: Double, color: SIMD3<Float>)] = []

}
