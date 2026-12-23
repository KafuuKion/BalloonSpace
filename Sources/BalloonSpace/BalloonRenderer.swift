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
    private var r141ReferenceContourIndices: [BalloonID: (buffer: MTLBuffer, count: Int)] = [:]
    /// 与着色器里的`Uniforms`逐字节对应。
    private struct Uniforms {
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

    private struct ShapeResources {
        var mesh: BalloonRenderMesh
        var indexBuffer: MTLBuffer
        var indexCount: Int
        /// 按材料UV生成的最近采样腔编号图。0为喉道或无腔，1到6对应资产chambers下标加1。
        var liquidRegionTexture: MTLTexture
    }

    /// 建`CAMetalLayer`的表面要用同一个设备（不设`device`时`nextDrawable()`直接返回nil，一帧都画不出来）。
    let device: MTLDevice
    private let queue: MTLCommandQueue
    /// 两条管线只有颜色附件的像素格式不同（其余描述符逐字段相同）。
    /// **像素格式的唯一事实来源是渲染目标本身**：`draw(texture:...)`按`texture.pixelFormat`
    /// 二选一，不读任何独立存的「EDR开关」——`LayerManager`的`CAMetalLayer.pixelFormat`
    /// 与这里的选择永远不可能对不上，因为两边看的是同一份`MTLTexture`（决策184EDR渲染侧待办）。
    private let pipelineSDR: MTLRenderPipelineState
    private let pipelineEDR: MTLRenderPipelineState
    /// 抗锯齿开启时用的4×MSAA管线（同一份描述符，只多设`rasterSampleCount`）。
    /// 1.1.0需求方反馈第9条：放气态气球即使没有描边，轮廓锯齿感也很严重——
    /// 管线原来完全没有多重采样（`rasterSampleCount`默认1），硬边三角形在贴近水平/垂直的浅角度
    /// 边缘上必然出现锯齿，深凹形状（放气态）的折痕、颈根这类浅角度边特别多，观感最明显。
    /// 见`data/investigations/outline-and-silhouette-aliasing/README.md`「归因(iii)」。
    private let pipelineSDR4x: MTLRenderPipelineState
    private let pipelineEDR4x: MTLRenderPipelineState
    private let flatEffectSDR: MTLRenderPipelineState
    private let flatEffectEDR: MTLRenderPipelineState
    private let flatEffectSDR4x: MTLRenderPipelineState
    private let flatEffectEDR4x: MTLRenderPipelineState
    /// 同一只选中气球的三层描边先写入此覆盖图，R/G/B依次是辉光、本色、白带。
    /// 通道内取最大覆盖，避免凹角或狭窄气嘴重复source-over；每只球单独清除，球与球之间仍按原顺序合成。
    private let selectionMaskPipeline: MTLRenderPipelineState
    private let selectionMaskPipeline4x: MTLRenderPipelineState
    private let selectionCompositeSDR: MTLRenderPipelineState
    private let selectionCompositeEDR: MTLRenderPipelineState
    private let selectionCompositeSDR4x: MTLRenderPipelineState
    private let selectionCompositeEDR4x: MTLRenderPipelineState
    /// 一个选中轮廓对应一个裁剪后的覆盖图。槽位按本帧轮廓顺序复用，避免每球整张屏幕的mask解析。
    private struct SelectionMaskTextures {
        var resolve: MTLTexture
        var multisample: MTLTexture?
        var width: Int
        var height: Int
        var sampleCount: Int
    }
    private struct PreparedSelectionMask {
        var texture: MTLTexture
        var destinationScissor: MTLScissorRect
        /// xy是小mask在主目标中的左上UV，zw是主目标UV到小maskUV的倍率。
        var sampleTransform: SIMD4<Float>
        var color: SIMD4<Float>
    }
    private var selectionMasksBySlot: [[SelectionMaskTextures?]] = [[], [], []]
    /// 抗锯齿采样数：1＝旧行为（关闭，逐位不变，供回归对照）、4＝默认（1.1.0新default）。
    /// 只支持这两个值，其余取值按最接近的一档处理。
    static var antialiasSampleCount: Int = 4
    private struct MultisampleKey: Hashable {
        var width: Int
        var height: Int
        var format: MTLPixelFormat
        var sampleCount: Int
    }
    /// 4×MSAA的中间纹理（Apple Silicon 上使用 `.memoryless` 留在片上 tile 内存）。
    private var multisampleCache: [MultisampleKey: MTLTexture] = [:]
    /// 每形状的索引缓冲与细分网格（资产注册时建一次）。
    private var shapes: [String: ShapeResources] = [:]
    /// 每形状的资产（供`BalloonMeshBuffers.build`用）。
    private var assets: [String: BalloonMeshAsset] = [:]
    private var assetsV2: [String: BalloonMeshAssetV2] = [:]
    /// Per-shape constants of `BalloonMeshBuffers.build`, made with the asset at registration.
    private var meshPlans: [String: BalloonMeshBuffers.Plan] = [:]
    /// Last prepared reference geometry per balloon with the exact inputs it was made from
    /// (`prepareGeometry` reuses it only for bit-identical inputs). Entries unused for 512
    /// `prepareGeometry` calls are dropped.
    private var referenceGeometryCache: [BalloonID: ReferenceGeometryCacheEntry] = [:]
    private var referenceGeometryClock = 0
    private struct ReferenceGeometryCacheEntry {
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
    private var scratch: [BalloonMeshBuffers.Vertex] = []
    private var selectionScratch: [BalloonMeshBuffers.Vertex] = []
    private var connectionScratch: [BalloonMeshBuffers.Vertex] = []
    private var glowScratch: [BalloonMeshBuffers.Vertex] = []
    private var wetOutletScratch: [SIMD2<Float>] = []
    private var ringBuffers: [MTLBuffer?] = [nil, nil, nil]
    private var ringSlot = 0
    private let inFlightSemaphore = DispatchSemaphore(value: 3)
    private(set) var lastFrameBufferAllocations: Int = 0
    /// 逐形状的材料坐标系重心（决策167）。
    private var uvCentres: [String: SIMD2<Float>] = [:]
    /// 逐形状的参考包围盒宽高比W/H（决策178）。
    private var bboxAspects: [String: Float] = [:]
    /// 图案纹理数组与「图像id到片索引」（决策178）。库为空时`inkTextures`是那张1×1全透明占位。
    ///
    /// **占位不能省**：Metal对未绑定纹理的采样是未定义行为，不同驱动上表现不同，
    /// 而着色器的层循环是运行时条件、编译器不保证不取纹理——不能赌「层数是0所以不会采样」。
    private(set) var inkTextures: MTLTexture?
    private(set) var inkSliceOf: [UUID: Int] = [:]
    /// 逐类型图案配置的**已解析**形式（图案批次4，方案§5.4末段）：锚点、半宽半高、旋转、片索引、
    /// 着色候选都算好，键是`BalloonShape.rawValue`、值按`ShapeOverlayConfig.slots`同序排列。
    /// 只在`setShapeOverlays`被调用时重建（设置变更时），不在渲染路径上翻字典查字符串或查颜色预设名。
    private var preparedOverlays: [String: [PreparedOverlaySlot]] = [:]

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

    private func prepareOverlaySlot(_ slot: OverlaySlot, imagesByID: [UUID: PatternImage],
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
    private struct PreparedOverlaySlot {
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
    private func resolvedOverlays(shape: String, decor: BalloonDecor, balloonColor: SIMD4<Float>) -> [TestOverlay] {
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
    private func ensureInkTexture() {
        guard inkTextures == nil else { return }
        setPatternImages([])
    }
    private let gpuMetricsLock = NSLock()
    private var lastCompletedGPUSeconds = 0.0
    private var pendingOnscreenGPUSeconds: Double?
    /// Recent GPU duration for timings, including offscreen captures.
    var lastGPUSeconds: Double { gpuMetricsLock.withLock { lastCompletedGPUSeconds } }

    // The alert monitor reads each sample at most once and only uses live drawable work.
    func takeOnscreenGPUSeconds() -> Double? {
        gpuMetricsLock.withLock {
            defer { pendingOnscreenGPUSeconds = nil }
            return pendingOnscreenGPUSeconds
        }
    }

    private func recordGPUCompletion(_ seconds: Double, onscreen: Bool) {
        guard seconds > 0, seconds.isFinite else { return }
        gpuMetricsLock.withLock {
            lastCompletedGPUSeconds = seconds
            if onscreen { pendingOnscreenGPUSeconds = seconds }
        }
    }
    private let pipelineObservationEnabled = ProcessInfo.processInfo.environment["BALLOON_R141_PIPELINE_OBSERVATION"] == "1"
    private(set) var pipelineOffscreenCompletion: (hostTime: Double, success: Bool)?

    /// 细分级别（决策65：一到两级）。
    var subdivisionLevel = 2
    /// 轮廓预平滑的遍数与权重（决策72：去掉颈根带末端的折角；插值样条本身穿过折角点，去不掉）。
    var smoothingPasses = 2
    var smoothingWeight: Float = 0.35

    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    inline float3 r141PressureVisualNormal(float3 n, float2 p, float4 request) {
        float radius = request.z, amplitude = request.w;
        if (radius <= 0.0 || amplitude == 0.0) return n;
        float2 d = p - request.xy;
        float rr = radius * radius, t = dot(d, d) / rr;
        if (t >= 1.0) return n;
        float q = 1.0 - t;
        float2 gradient = (6.0 * amplitude * q * q / rr) * d;
        float3 adjusted = float3(n.xy - n.z * gradient, n.z);
        float squared = dot(adjusted, adjusted);
        return squared > 0.0 ? adjusted * rsqrt(squared) : n;
    }

    struct Uniforms {
        float4 originAndScale;
        float4 color;
        float4 colorB;         // 渐变另一端（决策150）；非渐变路径与color相同
        float4 material;
        float4 centerAndLights;
        float4 extra;          // x = 镜面高光增益（辉光与连接线取0）
        float4 surfaceA;       // x窄瓣指数 y窄瓣增益 z宽瓣指数 w宽瓣增益
        float4 surfaceB;       // x轮廓光指数 y轮廓光增益 z掺白量 w色偏增益
        float4 patternA;       // xy条带频率 z噪声频率 w域扭曲强度
        float4 patternB;       // xy种子 z条带锐度 w花纹类型（0无 1玛瑙 2彩云）
        float4 patternC;       // xy花纹的uv中心 z弧面映射强度 w=EDR免钳位标记（非0时最后跳过min(rgb,1.0)）
        float4 overlayInfo;        // x层数 y遮盖力 z包围盒宽高比 w随拉伸淡出
        float4 overlayPlacement[4];// xy锚点 z半宽 w旋转
        float4 overlayShape[4];    // x半高 y片索引 z不透明度 w着色模式
        float4 overlayTint[4];     // rgb着色 a强度
        float4 tint0;          // 花纹色1；w=高光微闪开关（0关 1开）
        float4 tint1;          // 花纹色2（彩云）
        float4 tint2;          // 花纹色3（彩云）
        float4 lightPositions[8];
        float4 lightColors[8];
        float4 liquidOrigins[6]; // xy液面参考点 z驻波振幅 w有效标记
        float4 liquidNormals[6]; // xy液面法向 z波长 w充填比例
        float4 liquidSeal; // xy inward knot-seal normal, z offset, w nozzle slot+1
        float4 opticalGrid;
        float4 opticalFrame;
        float4 pressureVisualHeight; // xy centre, z support radius, w signed depth (metres)
    };

    struct VertexIn {
        float2 position;
        float2 uv;
        float lambda;
        float boundaryDistance;
        float regionShape;
        float2 inPlaneNormal;
    };

    struct VertexOut {
        float4 position [[position]];
        float4 color;
        float2 worldPosition;
        // 伪法线与向光方向（决策124）：把气球当成鼓起的曲面，轮廓处法线躺平朝外、中心处朝向观察者。
        // 放到片元里插值再算高光，放在顶点里算会因为网格分辨率而出现明显的刻面。
        float3 normal;
        float3 lightDir;
        float specular;
        /// 到边界的归一化距离，片元里用它的屏幕空间梯度求面内法向（决策136）。
        float boundary;
        /// 材料坐标系的uv（决策162）：花纹**必须在片元里**按它现算。
        /// 放在顶点里算会沿三角形线性插值，八百来个顶点的网格上条带边界会变成肉眼可见的阶梯（离屏出图实测）。
        float2 uvPattern;
        /// 未上花纹、未掺白的底色，以及邻球打来的散射光（两者分开，花纹只换底色、不该把光一起换掉）。
        float3 tintRGB;
        float3 lightAdd;
        /// 花纹随拉伸的淡出系数。
        float patFade;
        /// 拉伸比，墨层的淡出要用（与花纹同口径，需求方对Q50的定案）。
        float lambdaForInk;
        /// 逐材质的表面参数（决策162）：常量，放在这里只是为了片元里少读一次uniform。
        float specExpN;
        float specGainN;
        float specExpW;
        float specGainW;
        float rimPow;
        float rimGain;
        float iridGain;
    };

    // ---- 花纹（决策162）：全部在**材料坐标系**`uv`里算 ----
    // 玛瑙的色素是和乳胶一起硫化进球皮的，不是贴在表面，所以纹路必须随顶点位移被动拉伸。
    // `uv`是资产参考三角化的包围盒归一化坐标、逐顶点固定不变，正好就是「画在橡胶上」。
    float pHash(float2 p) {
        p = fract(p * float2(127.1, 311.7));
        p += dot(p, p + 34.23);
        return fract(p.x * p.y * 43758.5453);
    }

    float pNoise(float2 p) {
        float2 i = floor(p), f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);     // smoothstep插值，免得出现格子状折线
        float a = pHash(i), b = pHash(i + float2(1, 0));
        float c = pHash(i + float2(0, 1)), d = pHash(i + float2(1, 1));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    // 每层之间转一个不整齐的角：不转的话所有倍频共用同一条格子线，
    // 低频那一层的方格会整片透出来，观感是被子的绗缝格而不是石纹（离屏出图实测）。
    constant float2x2 pRot = float2x2(0.8038, 0.5951, -0.5951, 0.8038);   // 约36.5度

    float pFbm(float2 p) {
        float v = 0.0, amp = 0.5;
        for (int i = 0; i < 5; ++i) { v += amp * pNoise(p); p = pRot * p * 2.03; amp *= 0.5; }
        return v;
    }

    /// 湍流：取绝对值让脊线变尖。石纹的细丝就是这些脊线，纯fbm只会得到起伏的云。
    float pTurb(float2 p) {
        float v = 0.0, amp = 0.5;
        for (int i = 0; i < 5; ++i) { v += amp * abs(pNoise(p) * 2.0 - 1.0); p = pRot * p * 2.03; amp *= 0.5; }
        return v;
    }

    /// 玛瑙／大理石：条带相位 + 域扭曲后的湍流。
    /// **域扭曲是必须的**：只给相位加湍流，条带只会原地抖；先把采样点本身推开，
    /// 纹路才会「流」，也才有实物那种一条宽带旁边贴着几根细丝的形态。
    /// 返回[0,1]，`sharp`越小条带边界越锐。
    float pMarble(float2 uv, float2 seed, float2 bandFreq, float noiseFreq, float warp, float sharp) {
        float2 p = uv * noiseFreq + seed;
        float2 q = float2(pFbm(p), pFbm(p + float2(3.7, 8.3)));
        float2 w = p + 1.6 * (q - 0.5) * 2.0;
        float turb = pTurb(w);
        float e = max(sharp, 1e-3);
        // 宽带
        float wide = smoothstep(-e, e, sin((dot(uv, bandFreq) + turb * warp) * 6.2831853));
        // 细丝：频率高三倍、边界锐得多，但只占两成权重。
        // 两层叠加才同时有「大片的washes」与「几根线」，任何单层做不到——
        // 锐了整片posterize，软了糊成一团（离屏出图逐档试过）。
        float fine = smoothstep(-0.18, 0.18,
                                sin((dot(uv, bandFreq * 3.1) + turb * warp * 1.7) * 6.2831853));
        return clamp(wide * 0.78 + fine * 0.22, 0.0, 1.0);
    }

    vertex VertexOut balloonVertex(uint vid [[vertex_id]],
                                   const device VertexIn *vertices [[buffer(0)]],
                                   constant Uniforms &u [[buffer(1)]]) {
        VertexIn v = vertices[vid];
        float2 local = (v.position - u.originAndScale.xy) * u.originAndScale.zw;
        VertexOut out;
        out.position = float4(local * 2.0 - 1.0, 0.0, 1.0);
        out.worldPosition = v.position;
        // 球皮厚度t = t0 / λ²：越薄越透。λ_std≈4.35处约为0.6，极限处更透。
        float lambda = max(v.lambda, 1.0);
        float thickness = 1.0 / (lambda * lambda);
        // 与放气态减弱高光共用拉伸曲线：厚而未拉伸的球皮中心恢复遮盖力。
        float stretch = smoothstep(1.35, 3.0, lambda);
        // 基础不透明度随球皮厚度走（需求4.2.3.1：未充气几乎看不透、越拉伸越透）。曲线沿用首发口径。
        // 上限由0.92抬到1.00：完全放气的球皮厚而不透，真实气球未充气时几乎看不透（需求方2026-09-16）。
        // 两端渐变（决策150）：连接线把沿弧长的归一化参数写进uv.x，其余路径colorB与color相同、mix恒等
        float4 tint = mix(u.color, u.colorB, clamp(v.uv.x, 0.0, 1.0));
        float baseAlpha = clamp(0.18 + 11.0 * thickness, 0.20, 1.00) * tint.a * u.material.x;
        // 曲线加陡（需求方2026-09-16「透明度低的部分更接近边缘，让主体显得更鼓」）：
        // 0.45次幂让centerness离开轮廓后迅速升高，于是不透明的那圈变窄、主体大面积透亮。
        float cn = clamp(v.boundaryDistance, 0.0, 1.0);
        float centerness = pow(cn, 0.45);
        // 体积感由**不透明度**做，而不是把边缘的RGB调暗：
        // 调暗会让颜色发灰发脏（需求方2026-09-16「整体显得气球脏脏的」），而且与需求4.2.3.1的说法正好一致——
        // 靠近轮廓的球皮质量更集中，那里应当更不透明，中间更透。
        // 仅补足中心比边缘更透的材质；中心本就更不透明的材质及共用的窗口辉光保持原样。
        // λ>=3时仍使用原中心倍率，低拉伸时向已有边缘倍率平滑恢复。
        float centerOpacity = u.material.z + max(u.material.y - u.material.z, 0.0) * (1.0 - stretch);
        float alpha = baseAlpha * mix(u.material.y, centerOpacity, centerness);
        // 用户指定的透明度只作用于气球中间部分，轮廓边缘保持不透明（需求4.1.4.2）
        alpha *= mix(1.0, u.material.w, centerness);
        alpha = clamp(alpha, 0.0, 1.0);
        float3 rgb = tint.rgb;

        // 气球之间的反射与透射光（需求4.2.3.3）：邻近气球（与可选的窗口）作为面光源，
        // 朝向光源的一侧受光最强，近轮廓处最明显（球皮在那里最薄、也最贴近对方）。
        int lightCount = int(u.centerAndLights.z);
        float lightGain = u.centerAndLights.w;
        float3 lightAdd = float3(0.0);
        if (lightCount > 0 && lightGain > 0.0) {
            float2 outward = v.position - u.centerAndLights.xy;
            float outwardLength = max(length(outward), 1e-5);
            outward /= outwardLength;
            float3 received = float3(0.0);
            for (int i = 0; i < lightCount && i < 8; ++i) {
                float4 light = u.lightPositions[i];
                float2 toLight = light.xy - v.position;
                float distance = max(length(toLight), 1e-5);
                float radius = max(light.z, 1e-4);
                // 距离衰减：一个半径外约降到四分之一
                float falloff = 1.0 / (1.0 + (distance / radius) * (distance / radius));
                float facing = max(dot(outward, toLight / distance), 0.0);
                // 近轮廓处更亮：球皮薄、也更贴近对方
                float rim = mix(1.0, 0.35, centerness);
                received += u.lightColors[i].rgb * (falloff * facing * rim * light.w);
            }
            lightAdd = received * lightGain;
        }
        out.tintRGB = rgb;
        out.lightAdd = lightAdd;
        out.uvPattern = v.uv;
        // 花纹的对比度随拉伸下降：球皮被拉薄、色素被摊开，
        // 吹到极限的玛瑙球确实会变成淡色宽带（这一条是免费的真实感，λ本来就有）
        out.patFade = clamp(1.0 - 0.35 * (lambda - 1.0) / 4.0, 0.45, 1.0);
        out.lambdaForInk = lambda;
        out.color = float4(min(rgb, float3(1.0)), alpha);
        // 伪法线：nz随centerness升高，面内分量沿外向方向。轮廓处nz=0（掠射），中心处nz=1（正对观察者）。
        // nz用centerness的平方根再过一道smoothstep：平方根让法线离开轮廓后更快转向观察者、高光斑紧凑
        // （线性时会拖成彗尾），smoothstep抹掉网格插值带来的折痕（需求方2026-09-16「高光有涂抹感」）。
        float nz = smoothstep(0.0, 1.0, sqrt(clamp(centerness, 0.0, 1.0)));
        // 面内分量留到片元里按boundaryDistance的梯度求（决策136）：
        // 这里原来用「相对质心的外向」，孔洞内圈的外向恰好相反（指向质心），
        // 于是donut内圈的明暗整个翻过来，看着像气球内陷（需求方2026-09-16截图）。
        // Owned current-contour fields are interpolated before their radial
        // nonlinear response; z=-1 tags this draw without changing the ABI.
        // Ordinary/reference geometry retains its existing vertex response.
        out.normal = u.extra.w >= 2.0 ? float3(v.inPlaneNormal, -1.0)
            : float3(v.inPlaneNormal * sqrt(max(1.0 - nz * nz, 0.0)), nz);
        out.boundary = cn;
        // 向光方向取**固定的世界方向**（由全局光源给出，存在extra.yz）。
        // 原来取lightPositions[0]，而那个列表是按距离排序的**邻近气球**：最近的邻居一换，
        // 光源方向就翻，高光瞬移到气球另一边（需求方2026-09-16）。邻球的光仍然按漫射项参与，
        // 只是不再决定高光的位置。
        out.lightDir = normalize(float3(u.extra.y, u.extra.z, 0.63));
        // 高光强度随材质与**拉伸程度**走：未拉伸的乳胶厚而哑，反光本来就弱（需求方2026-09-16）。
        out.specular = u.extra.x * stretch;
        out.specExpN = u.surfaceA.x;
        out.specGainN = u.surfaceA.y;
        out.specExpW = u.surfaceA.z;
        out.specGainW = u.surfaceA.w;
        out.rimPow = u.surfaceB.x;
        out.rimGain = u.surfaceB.y;
        out.iridGain = u.surfaceB.w;
        return out;
    }

    constexpr sampler inkSampler(filter::linear, address::clamp_to_zero);
    constexpr sampler liquidRegionSampler(coord::normalized, filter::nearest, address::clamp_to_edge);

    // Only the finite nozzle-owned arc removed by Core is outside the water
    // domain. The retained concave body may cross the infinite seal line.
    bool sharedWetOutletContains(float2 point, device const float2 *outlet) {
        uint count=uint(outlet[0].x);
        bool inside=false;
        if (count<3) return false;
        for (uint i=0,j=count-1;i<count;j=i++) {
            float2 a=outlet[i+1],b=outlet[j+1];
            if ((a.y>point.y)!=(b.y>point.y) &&
                point.x<(b.x-a.x)*(point.y-a.y)/(b.y-a.y)+a.x) inside=!inside;
        }
        return inside;
    }

    fragment float4 balloonFragment(VertexOut in [[stage_in]],
                                    constant Uniforms &u [[buffer(1)]],
                                    device const float2 *wetOutlet [[buffer(2)]],
                                    texture2d_array<float> inkTextures [[texture(0)]],
                                    texture2d<float> liquidRegions [[texture(1)]]) {
        // 面内法向由顶点属性插值而来（决策136）：它是 -∇boundaryDistance，
        // 外圈朝外、孔洞内圈朝内都对；片元里用dfdx现算会逐三角形常量化，表面出现三角面片感。
        // 花纹（决策162）：在**材料坐标系**里把体色换掉。`uv`是资产参考三角化的包围盒归一化坐标、
        // 逐顶点固定不变，所以纹路是「画在橡胶上」的，随形变被动拉伸，不需要任何额外状态。
        float3 base = in.tintRGB;
        int patternKind = int(u.patternB.w + 0.5);
        int overlayCount = int(u.overlayInfo.x + 0.5);
        float2 puv = in.uvPattern;
        float nzShared = 1.0;
        bool hasLiquidSlot = false;
        for (int L = 0; L < 6; ++L) {
            if (u.liquidOrigins[L].w > 0.5) { hasLiquidSlot = true; break; }
        }
        if (patternKind > 0 || overlayCount > 0 || hasLiquidSlot) {
            float cnShared = clamp(in.boundary, 0.0, 1.0);
            nzShared = smoothstep(0.0, 1.0, sqrt(clamp(pow(cnShared, 0.45), 0.0, 1.0)));
            if (patternKind > 0 || overlayCount > 0) {
                float sinShared = sqrt(max(1.0 - nzShared * nzShared, 0.0));
                float stretchShared = sinShared < 1e-3 ? 1.0 : acos(nzShared) / sinShared;
                puv = u.patternC.xy + (in.uvPattern - u.patternC.xy)
                    * mix(1.0, stretchShared, clamp(u.patternC.z, 0.0, 1.0));
            }
        }
        if (patternKind > 0) {
            float m = pMarble(puv, u.patternB.xy, u.patternA.xy,
                              u.patternA.z, u.patternA.w, u.patternB.z);
            float3 lo = mix(u.tint0.rgb, u.tint1.rgb, smoothstep(0.0, 0.58, m));
            float3 veined = mix(lo, u.tint2.rgb, smoothstep(0.42, 1.0, m));
            base = mix(base, veined, in.patFade);
        }
        base = min(mix(base, float3(1.0), clamp(u.surfaceB.z, 0.0, 1.0)) + in.lightAdd, float3(1.0));

        if (overlayCount > 0) {
            float inkCoverage = u.overlayInfo.y;
            float bboxAspect = u.overlayInfo.z > 1e-6 ? u.overlayInfo.z : 1.0;
            float inkFade = clamp(1.0 - u.overlayInfo.w * (max(in.lambdaForInk, 1.0) - 1.0) / 4.0, 0.3, 1.0);
            for (int L = 0; L < 4; ++L) {
                if (L >= overlayCount) break;
                float4 place = u.overlayPlacement[L];
                float4 shape = u.overlayShape[L];
                float halfU = place.z, halfV = shape.x;
                if (halfU <= 0.0 || halfV <= 0.0) continue;
                float2 d = puv - place.xy;
                d.x *= bboxAspect;
                float cs = cos(-place.w), sn = sin(-place.w);
                float2 local = float2(d.x * cs - d.y * sn, d.x * sn + d.y * cs);
                float2 st = float2(local.x / halfU, local.y / halfV) * 0.5 + 0.5;
                if (st.x < 0.0 || st.x > 1.0 || st.y < 0.0 || st.y > 1.0) continue;
                float4 ink = inkTextures.sample(inkSampler, st, uint(shape.y + 0.5));
                if (ink.a <= 0.001) continue;
                float3 inkRGB = ink.rgb / max(ink.a, 1e-4);
                int mode = int(shape.w + 0.5);
                float4 tint = u.overlayTint[L];
                if (mode == 1) {
                    inkRGB = mix(inkRGB, inkRGB * tint.rgb, tint.a);
                } else if (mode == 2) {
                    inkRGB = mix(inkRGB, tint.rgb, tint.a);
                }
                float cover = clamp(ink.a * shape.z * inkCoverage * inkFade, 0.0, 1.0);
                base = mix(base, inkRGB, cover);
            }
        }

        float a = in.color.a;
        if (hasLiquidSlot) {
            bool sharedWetPlane = u.liquidOrigins[0].w > 1.5;
            int liquidRegion = sharedWetPlane ? 0 : int(round(liquidRegions.sample(liquidRegionSampler, in.uvPattern).r * 255.0)) - 1;
            if (liquidRegion >= 0 && liquidRegion < 6) {
                float4 liquid = u.liquidOrigins[liquidRegion];
                if (liquid.w > 0.5) {
                    float4 surface = u.liquidNormals[liquidRegion];
                    float2 normal = normalize(surface.xy);
                    float2 tangent = float2(-normal.y, normal.x);
                    float wavelength = max(surface.z, 1e-4);
                    float amplitude = clamp(liquid.z, -wavelength / 7.0, wavelength / 7.0);
                    float phase = 6.2831853 * dot(in.worldPosition - liquid.xy, tangent) / wavelength;
                    float d = dot(in.worldPosition - liquid.xy, normal) - amplitude * cos(phase);
                    float submerged = 1.0 - smoothstep(-0.002, 0.002, d);
                    if (sharedWetPlane) {
                        if (sharedWetOutletContains(in.worldPosition, wetOutlet)) submerged = 0.0;
                    } else if (u.liquidSeal.w > 0.0 && liquidRegion == int(round(u.liquidSeal.w)) - 1) {
                        submerged *= step(0.0, dot(in.worldPosition, u.liquidSeal.xy) + u.liquidSeal.z);
                    }
                    float thickness = clamp(nzShared, 0.0, 1.0);
                    float3 transmit = exp(-float3(0.755, 0.341, 0.171) * thickness);
                    base *= mix(float3(1.0), transmit, submerged);
                    a = mix(a, 1.0, 0.34 * submerged * thickness);
                }
            }
        }

        float3 radialNormal = in.normal;
        if (in.normal.z < 0.0) {
            float centerness = pow(clamp(in.boundary, 0.0, 1.0), 0.45);
            float nz = smoothstep(0.0, 1.0, sqrt(clamp(centerness, 0.0, 1.0)));
            radialNormal = float3(in.normal.xy * sqrt(max(1.0 - nz * nz, 0.0)), nz);
        }
        float3 n = normalize(float3(radialNormal.xy, max(radialNormal.z, 1e-3)));
        float3 unpressedNormal = n;
        n = r141PressureVisualNormal(n, in.worldPosition, u.pressureVisualHeight);
        float3 l = normalize(in.lightDir);
        if (any(n != unpressedNormal)) {
            float beforeDiffuse = 0.45 + 0.55 * max(dot(unpressedNormal, l), 0.0);
            float afterDiffuse = 0.45 + 0.55 * max(dot(n, l), 0.0);
            base *= afterDiffuse / beforeDiffuse;
        }
        float3 viewDir = float3(0.0, 0.0, 1.0);
        float3 h = normalize(l + viewDir);
        float nh = max(dot(n, h), 0.0);
        float spec = pow(nh, max(in.specExpN, 1.0)) * in.specGainN;
        spec += pow(nh, max(in.specExpW, 1.0)) * in.specGainW;
        float rim = pow(1.0 - clamp(n.z, 0.0, 1.0), max(in.rimPow, 1.0)) * in.rimGain
                  * max(dot(n, l) * 0.5 + 0.5, 0.0);
        float gain = (spec + rim) * in.specular;
        float3 gainRGB = float3(gain);
        if (in.iridGain > 0.0) {
            float fres = pow(1.0 - clamp(n.z, 0.0, 1.0), 3.0);
            float3 shift = float3(0.5 + 0.5 * cos(6.2831853 * (fres * 1.6 + float3(0.0, 0.33, 0.67))));
            gainRGB = mix(gainRGB, gainRGB * shift * 1.6, clamp(in.iridGain * fres, 0.0, 1.0));
        }
        float sparkleAdd = 0.0;
        if (u.tint0.w > 0.5) {
            float highlightMask = smoothstep(0.08, 0.45, spec + rim * 0.75) * clamp(in.specular, 0.0, 2.0);
            float2 grid = puv * 56.0;
            float2 cell = floor(grid);
            float2 f = fract(grid);
            float h1 = pHash(cell + float2(13.7, 29.3) + u.patternB.xy);
            float h2 = pHash(cell * 1.37 + float2(7.1, 19.3));
            float h3 = pHash(cell * 2.11 + float2(41.9, 5.7));
            float active = step(0.82, h1);
            float2 center = float2(0.2 + 0.6 * h2, 0.2 + 0.6 * h3);
            float2 delta = f - center;
            float aa = max(length(fwidth(grid)) * 0.75, 0.035);
            float dotGlint = 1.0 - smoothstep(0.06, 0.06 + aa, length(delta));
            float starAxis = (1.0 - smoothstep(0.015, 0.015 + aa * 0.5, abs(delta.x)))
                           * (1.0 - smoothstep(0.08, 0.24 + aa, abs(delta.y)))
                           + (1.0 - smoothstep(0.015, 0.015 + aa * 0.5, abs(delta.y)))
                           * (1.0 - smoothstep(0.08, 0.24 + aa, abs(delta.x)));
            float glint = clamp(dotGlint + starAxis * 0.45, 0.0, 1.0);
            float edrHeadroom = u.patternC.w > 0.5 ? 1.85 : 0.75;
            sparkleAdd = active * glint * highlightMask * (0.65 + 0.35 * h1) * edrHeadroom;
            gainRGB += float3(sparkleAdd);
        }
        float3 rgb = base * a + gainRGB * (0.35 + 0.65 * a);
        float alphaOut = min(a + (gain + sparkleAdd) * 0.35, 1.0);
        if (u.patternC.w > 0.5) {
            return float4(rgb, alphaOut);
        }
        return float4(min(rgb, float3(1.0)), alphaOut);
    }

    struct SimpleVertexOut {
        float4 position [[position]];
        float4 color;
    };

    vertex SimpleVertexOut selectionMaskVertex(uint vid [[vertex_id]],
                                               const device VertexIn *vertices [[buffer(0)]],
                                               constant Uniforms &u [[buffer(1)]]) {
        VertexIn v = vertices[vid];
        float2 local = (v.position - u.originAndScale.xy) * u.originAndScale.zw;
        float4 tint = mix(u.color, u.colorB, clamp(v.uv.x, 0.0, 1.0));
        SimpleVertexOut out;
        out.position = float4(local * 2.0 - 1.0, 0.0, 1.0);
        out.color = float4(tint.rgb * tint.a, tint.a);
        return out;
    }

    fragment float4 selectionMaskFragment(SimpleVertexOut in [[stage_in]]) {
        return in.color;
    }

    vertex SimpleVertexOut flatEffectVertex(uint vid [[vertex_id]],
                                            const device VertexIn *vertices [[buffer(0)]],
                                            constant Uniforms &u [[buffer(1)]]) {
        VertexIn v = vertices[vid];
        float2 local = (v.position - u.originAndScale.xy) * u.originAndScale.zw;
        float4 tint = mix(u.color, u.colorB, clamp(v.uv.x, 0.0, 1.0));
        float cn = clamp(v.boundaryDistance, 0.0, 1.0);
        float centerness = pow(cn, 0.45);
        float alpha = clamp(tint.a * mix(u.material.y, u.material.z, centerness), 0.0, 1.0);
        SimpleVertexOut out;
        out.position = float4(local * 2.0 - 1.0, 0.0, 1.0);
        out.color = float4(min(tint.rgb, float3(1.0)) * alpha, alpha);
        return out;
    }

    fragment float4 flatEffectFragment(SimpleVertexOut in [[stage_in]]) {
        return in.color;
    }

    struct SelectionCompositeOut { float4 position [[position]]; float2 uv; };

    vertex SelectionCompositeOut selectionCompositeVertex(uint vid [[vertex_id]]) {
        constexpr float2 positions[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
        constexpr float2 uvs[3] = { float2(0.0, 1.0), float2(2.0, 1.0), float2(0.0, -1.0) };
        SelectionCompositeOut out;
        out.position = float4(positions[vid], 0.0, 1.0);
        out.uv = uvs[vid];
        return out;
    }

    constexpr sampler selectionMaskSampler(coord::normalized, filter::nearest, address::clamp_to_zero);

    fragment float4 selectionCompositeFragment(SelectionCompositeOut in [[stage_in]],
                                                constant Uniforms &u [[buffer(1)]],
                                                texture2d<float> mask [[texture(2)]]) {
        // patternA由合成调用写为裁剪mask在主目标UV中的偏移和反向缩放。描边本身仍按世界坐标
        // 光栅化，只是不再为每只球解析整张屏幕。
        float2 maskUV = (in.uv - u.patternA.xy) * u.patternA.zw;
        float3 coverage = clamp(mask.sample(selectionMaskSampler, maskUV).rgb, 0.0, 1.0);
        float glow = coverage.r, outer = coverage.g, inner = coverage.b;
        float3 rgb = u.color.rgb * glow;
        float alpha = glow;
        rgb = u.color.rgb * outer + rgb * (1.0 - outer);
        alpha = outer + alpha * (1.0 - outer);
        rgb = float3(1.0) * inner + rgb * (1.0 - inner);
        alpha = inner + alpha * (1.0 - inner);
        return float4(rgb, alpha);
    }
    """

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
    private func liquidRegionTexture(for asset: BalloonMeshAsset) -> MTLTexture? {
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
    private enum GeometryStart {
        case ready(PreparedGeometry)
        case compute(GeometryJob)
    }

    private struct GeometryResult {
        var geometry: PreparedGeometry
        var contour: (buffer: MTLBuffer, count: Int)?
    }

    private func beginGeometry(snapshot: BalloonSnapshot, asset: BalloonMeshAsset,
                               mesh: BalloonRenderMesh, windows: [WindowObstacle]) -> GeometryStart {
        r141ReferenceContourIndices.removeValue(forKey: snapshot.id)
        var appearanceSnapshot = snapshot
        if (asset.shape == "donut" || asset.usesNC7OrdinaryExactBoundary),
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
        if (isV2 || asset.usesNC7OrdinaryExactBoundary), let plan, let cached = referenceGeometryCache[snapshot.id],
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

    private func finishGeometry(_ job: GeometryJob, _ result: GeometryResult) -> PreparedGeometry {
        let id = job.snapshot.id
        if let contour = result.contour { r141ReferenceContourIndices[id] = contour }
        if (job.isV2 || job.asset.usesNC7OrdinaryExactBoundary), result.geometry.renderFailure == nil, let plan = job.plan {
            referenceGeometryCache[id] = ReferenceGeometryCacheEntry(
                plan: plan, boundaryCount: job.mesh.boundaryCount, vertices: job.snapshot.vertices,
                lambda: job.appearanceSnapshot.lambdaPerVertex, regionShape: job.snapshot.regionShape,
                loopSizes: job.snapshot.loopSizes, refinesInterior: job.refinesInterior, geometry: result.geometry,
                contour: result.contour, lastUsed: job.clock)
        }
        return result.geometry
    }

    /// One balloon's geometry from its own inputs (no renderer state).
    private struct GeometryJob {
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
            // The exact-reference path below overwrites every normal using the current boundary,
            // after any wet sample insertion. Skip its otherwise discarded asset-gradient pass.
            let buildInPlaneNormals = !asset.usesNC7OrdinaryExactBoundary
            var vertices = BalloonMeshBuffers.build(snapshot: appearanceSnapshot, asset: asset, windows: windows,
                                                     indices: [], buildInPlaneNormals: buildInPlaneNormals,
                                                     plan: plan).vertices
            let physicalBoundary = Array(vertices.prefix(mesh.boundaryCount).map(\.position))
            if asset.usesNC7OrdinaryExactBoundary {
                var currentTriangles = asset.interior.triangles
                let addedInteriorSamples = refinesInterior &&
                    ReferenceInteriorSampling.refine(vertices: &vertices, triangles: &currentTriangles, asset: asset)
                // In-plane normals of the drawn (deformed asset atlas) mesh.
                r141ApplyCoherentReferenceNormals(to: &vertices, triangles: currentTriangles,
                                                   boundary: physicalBoundary, loopSizes: snapshot.loopSizes)
                var contour: (buffer: MTLBuffer, count: Int)?
                do {
                    // The asset atlas is triangulated once with the asset; every frame only moves its
                    // vertices (BalloonMeshBuffers.build). A flipped atlas triangle is drawn as it is:
                    // no horizontal-band contour rebuild on this reference path (D11-R, 2026-11-29).
                    if addedInteriorSamples || currentTriangles != asset.interior.triangles {
                        let indices = currentTriangles.flatMap { $0.map(UInt32.init) }
                        let storage = indices.isEmpty ? [UInt32(0)] : indices
                        guard let buffer = device.makeBuffer(bytes: storage,
                            length: storage.count * MemoryLayout<UInt32>.stride, options: .storageModeShared) else {
                            throw NSError(domain: "R141ReferenceContour", code: 1,
                                userInfo: [NSLocalizedDescriptionKey: "Current reference contour index allocation failed"])
                        }
                        contour = (buffer, indices.count)
                    }
                } catch {
                    NSLog("R141 current reference contour render failed for %@: %@", String(snapshot.id), String(describing: error))
                    return GeometryResult(geometry: PreparedGeometry(vertices: [], physicalBoundary: physicalBoundary,
                        outlineVertices: physicalBoundary, outlineLoopSizes: snapshot.loopSizes,
                        renderFailure: String(describing: error)), contour: nil)
                }
                precondition(mesh.level == 0 && mesh.inserted.isEmpty,
                             "NC7 ordinary candidate requires an unsubdivided mesh")
                // Same Float boundary as the physical snapshot and BalloonHitTest.
                return GeometryResult(geometry: PreparedGeometry(vertices: vertices, physicalBoundary: physicalBoundary,
                    outlineVertices: physicalBoundary, outlineLoopSizes: snapshot.loopSizes), contour: contour)
            }
            let strengths = Array(vertices.prefix(mesh.boundaryCount).map { min(max(-$0.regionShape, 0), 1) })
            let nozzle = Set(asset.nozzle.vertices)
            let fixed = nozzle.union(snapshot.contactNormals.map(\.vertex))
            mesh.smoothBoundary(&vertices, passes: smoothingPasses, weight: smoothingWeight,
                                skipping: nozzle)
            let activeStrength = DeflatedRenderSmoothing.apply(to: &vertices, from: 0, asset: asset, mesh: mesh,
                                                               physicalBoundary: physicalBoundary, fixed: fixed)
            if snapshot.shape.isCustom && snapshot.loopSizes.count > 2 {
                // At the ridges between holes, cancel opposing gradients instead of
                // normalizing their small residual into a full-strength highlight.
                let positions = vertices.map { Vector2(x: Double($0.position.x), y: Double($0.position.y)) }
                r141ApplyCoherentNormals(to: &vertices, positions: positions, triangles: asset.interior.triangles,
                    distance: vertices.map { Double($0.boundaryDistance) })
            }
            mesh.appendInserted(to: &vertices)
            let outline = activeStrength > 0
                ? DeflatedRenderSmoothing.orderedOutline(vertices: vertices, from: 0, mesh: mesh,
                                                         physicalBoundary: physicalBoundary, strengths: strengths)
                : (vertices: snapshot.vertices, loopSizes: snapshot.loopSizes)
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
            guard b.selectedHoleRenderPayload == nil,
                  let resources = shapes[b.shape.rawValue], let asset = assets[b.shape.rawValue],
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

    static let emptyLightSlots: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                                 SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) =
        (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)

    /// 一只气球看到的光源：最近的若干只其他气球，加上额外光源，按距离取前`maxLightsPerBalloon`个。
    /// 光源强度按对方的等效半径给出：大球照得更亮。
    func lights(for balloon: BalloonSnapshot, among others: [BalloonSnapshot], sourceRadii: [Float]? = nil)
        -> [(position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>)] {
        guard lightingGain > 0, maxLightsPerBalloon > 0 else { return [] }
        var candidates: [(distance: Float, value: (position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>))] = []
        for (index, other) in (interBalloonLightingEnabled ? others : []).enumerated() where other.id != balloon.id {
            // Body centres, not vertex means: a densely sampled neck pulls the vertex mean to the knot.
            let d = simd_distance(other.areaCentroid, balloon.areaCentroid)
            let radius = sourceRadii?[index] ?? BalloonRenderer.equivalentRadius(other)
            // 超过三倍半径基本看不出来，先剔掉，省得排序整张表
            if d > radius * 4 { continue }
            candidates.append((d, (other.areaCentroid, radius,
                                   Float(1.0), SIMD3(Float(other.color.red), Float(other.color.green), Float(other.color.blue)))))
        }
        for light in extraLights {
            let p = SIMD2(Float(light.position.x), Float(light.position.y))
            candidates.append((simd_distance(p, balloon.areaCentroid),
                               (p, Float(light.radius), Float(light.intensity), light.color)))
        }
        candidates.sort { $0.distance < $1.distance }
        return candidates.prefix(Swift.min(maxLightsPerBalloon, 8)).map { $0.value }
    }

    // MARK: 窗口光斑（需求4.2.3.3「窗口光照」，需求方1.0.0实机第11条「矩形块」）

    /// 光斑沿长轴与进深各切几刀。淡出曲线是四次的，顶点间线性插值的误差按格数平方下降；
    /// 16×10这一档实测（`LightingTests.testRenderedGlowHasNoHardEdge`）：峰值alpha 0.20 时，
    /// 窗口内相邻像素的最大alpha跳变是 0.00784 = **2/255**，也就是已经压到8位量化本身的量级，
    /// 再加密网格只会多画三角形、不会更平滑。
    static let spotColumns = 16
    static let spotRows = 10

    /// 光斑的衰减曲线：`s`是归一化距离（0心、1缘）。
    /// `(1 - s²)²`在`s = 1`处**值与一阶导都是0**，所以斑的外缘没有可见的收边——
    /// 这正是改前那块矩形缺的东西（它在四条边上直接从满不透明度掉到0）。
    static func spotFalloff(_ s: Double) -> Double {
        let x = Swift.max(0.0, 1.0 - Swift.min(s, 1.0) * Swift.min(s, 1.0))
        return x * x
    }

    /// 顶点着色器读的是`centerness = pow(boundaryDistance, 0.45)`，而我们要的是`alpha ∝ f`，
    /// 所以往`boundaryDistance`里写的是`f`的`1/0.45`次幂。这一行是整个修法的转译点。
    static func spotBoundaryDistance(fade: Double) -> Float {
        Float(pow(Swift.max(fade, 0.0), 1.0 / 0.45))
    }

    /// 向窗口外铺出的比例（相对`depth`，第三十批第14条「光照没有投在窗口边缘而是内部」的修法）：
    /// 改前`spotMesh`只往`+normal`方向铺（`v ∈ [0, depth]`），峰值虽然写在`v = 0`（入射点），
    /// 但那其实是斑的**起点**：整块可见面积100%落在窗口内部，从窗口外（气球那一侧）看不到任何
    /// 过渡，读出来像凭空出现在窗口内部一整块，而不是「光落在边缘」。这个常数让`v`跨过0向两侧铺，
    /// 边线本身仍是峰值所在、两侧各自归一化衰减，视觉上才读作「贴在边缘」。
    /// `WindowEdgeLighting.glows`返回的`halfWidth`字段含义没变（纯朝内的深度），这个比例只在
    /// 渲染时于本函数内部生效，不影响`glows`的返回值形状，`LayerManager`与
    /// `testGlowSpotIsFullyContainedInTheWindow`都不用跟着改。
    /// 数字来自离屏对照，`data/investigations/window-lighting-visibility/README.md`有取值过程。
    static let spotOutwardFraction = 0.5

    /// 铺一块光斑：长轴沿`tangent`、以窗口边（`center`）为心，向窗口内铺`depth`、向窗口外铺`outward`
    /// （默认0，纯朝内，与改前调用方式和既有测试`testSpotMeshPeaksAtTheIncidentEdgeAndFadesToZero`
    /// 逐位相同）。局部坐标`(u, v)`，`u ∈ [-halfLength, halfLength]`、`v ∈ [-outward, depth]`；
    /// 淡出按椭圆归一化的半径`sqrt((u/halfLength)² + (v/depth或outward)²)`算，`v`的两侧各自除以
    /// 自己那一侧的跨度归一化，于是斑仍然是圆的（不是菱形），且边线`v = 0`两侧对称过渡。
    static func spotMesh(center: Vector2, tangent: Vector2, normal: Vector2,
                         halfLength: Double, depth: Double, outward: Double = 0) -> [BalloonMeshBuffers.Vertex] {
        guard halfLength > 0, depth > 0 || outward > 0 else { return [] }
        let cols = BalloonRenderer.spotColumns, rows = BalloonRenderer.spotRows
        var grid: [BalloonMeshBuffers.Vertex] = []
        grid.reserveCapacity((cols + 1) * (rows + 1))
        for ci in 0...cols {
            let u = (Double(ci) / Double(cols) * 2.0 - 1.0) * halfLength
            for ri in 0...rows {
                // t从0到1；outward=0时v = t×depth，与改前完全一致
                let t = Double(ri) / Double(rows)
                let v = -outward + t * (depth + outward)
                let p = center + tangent * u + normal * v
                let vNorm = v >= 0 ? (depth > 1e-9 ? v / depth : 0) : (outward > 1e-9 ? v / outward : 0)
                let s = ((u / halfLength) * (u / halfLength) + vNorm * vNorm).squareRoot()
                grid.append(BalloonMeshBuffers.Vertex(position: SIMD2(Float(p.x), Float(p.y)),
                                                      uv: .zero, lambda: 1,
                                                      boundaryDistance: spotBoundaryDistance(fade: spotFalloff(s)),
                                                      regionShape: 0))
            }
        }
        var out: [BalloonMeshBuffers.Vertex] = []
        out.reserveCapacity(cols * rows * 6)
        for ci in 0..<cols {
            for ri in 0..<rows {
                let i00 = ci * (rows + 1) + ri, i01 = ci * (rows + 1) + ri + 1
                let i10 = (ci + 1) * (rows + 1) + ri, i11 = (ci + 1) * (rows + 1) + ri + 1
                out.append(contentsOf: [grid[i00], grid[i10], grid[i11], grid[i00], grid[i11], grid[i01]])
            }
        }
        return out
    }

    /// 拐角处理方案（1.1.0需求方实机反馈第7条：描边在拐角与尖角处甩出长刺、右下角甚至变成星形，
    /// 需要平滑；见`data/investigations/outline-and-silhouette-aliasing/README.md`）。
    /// 旧行为只有`miterCapped3x`一种：miter伸长量`1/cosHalf`封顶3倍带宽，锐角处这个封顶点仍会
    /// 沿角平分线冲出去一截，多个连续锐角叠加就是实机看到的「刺」与「星」。
    /// 三个候选连同旧行为一起留在这里，`cornerJoinStyle`选择生效的一种，改这个静态量就能复现
    /// 调查里的每一张对照图，不需要重新编译出四份二进制。
    enum CornerJoinStyle {
        /// 旧行为（决策148/150）：miter伸长上限3倍带宽。留作基线对照，不作为候选。
        case miterCapped3x
        /// 候选一：把上限降到1.5倍带宽，其余不变。
        case miterCapped1_5x
        /// 候选二（默认，1.1.0采用）：miter伸长量超过`roundJoinTriggerScale`时改铺圆角扇形，
        /// 扇形上每个点都精确落在半径处（不伸长），角度越尖分越多段，不会有单点甩出去的情况。
        case roundJoin
        /// 候选三：铺带前先对轮廓折线做`chaikinPreSmoothIterations`轮Chaikin角切细分，
        /// 磨掉尖角本身，再按`miterCapped3x`铺带（细分后残留的角已经很钝，旧上限足够）。
        case chaikinPreSmooth
    }
    /// 默认选`roundJoin`：三个候选的离屏对照与「顶点偏移/半带宽」数字见
    /// `data/investigations/outline-and-silhouette-aliasing/README.md`。
    static var cornerJoinStyle: CornerJoinStyle = .roundJoin
    /// miter伸长量超过这个倍数时，`roundJoin`改用圆角扇形；`miterCapped1_5x`直接拿它当封顶。
    /// 90度直角的miter伸长量是√2≈1.414，取1.5能让`SelectionOutlineTests`里那类直角矩形维持
    /// 逐位不变的旧行为（低于门限，仍走单点miter），只有更尖的角会被圆角化。
    static var roundJoinTriggerScale: Double = 1.5
    /// 圆角扇形每个尖角切成的三角形数（不含前后共用的边）。越大越圆滑，默认3段够用肉眼分辨不出棱。
    static var cornerJoinRoundSegments: Int = 3
    /// `chaikinPreSmooth`候选的细分轮数：每轮把每条边替换成1/4、3/4两个新点。
    static var chaikinPreSmoothIterations: Int = 1

    /// Chaikin角切细分（闭合折线）：新顶点`0.75a+0.25b`、`0.25a+0.75b`替代原来的`a`，
    /// 尖角被切成两个更钝的角，顶点数每轮翻倍。只用于`chaikinPreSmooth`候选。
    static func chaikinClosed(_ pts: [Vector2], iterations: Int) -> [Vector2] {
        var cur = pts
        for _ in 0..<Swift.max(0, iterations) {
            guard cur.count >= 3 else { break }
            var next: [Vector2] = []
            next.reserveCapacity(cur.count * 2)
            for k in 0..<cur.count {
                let a = cur[k], b = cur[(k + 1) % cur.count]
                next.append(a * 0.75 + b * 0.25)
                next.append(a * 0.25 + b * 0.75)
            }
            cur = next
        }
        return cur
    }

    /// 一个拐角在给定`style`下的偏移方向序列：多数情形只有一个方向（miter平分线，
    /// 配一个伸长倍数`scale`）；`roundJoin`在超过门限时返回`cornerJoinRoundSegments+1`个方向，
    /// 从`nPrev`到`nNext`按夹角均分，每个方向的`scale`恒为1（点精确落在半径处，不会甩刺）。
    /// `nPrev`／`nNext`是拐角前后两条边的材料侧单位法向；调用方把返回的`dir*scale`乘上
    /// 目标半径（`from`或`from+width`，`selectionBand`）或`halfWidth`（`polylineBand`）再用。
    static func cornerOffsets(nPrev: Vector2, nNext: Vector2,
                              style: CornerJoinStyle) -> [(dir: Vector2, scale: Double)] {
        var m = nPrev + nNext
        let mLen = m.length
        if mLen < 1e-9 { m = nNext } else { m = m * (1.0 / mLen) }
        let cosHalf = m.dot(nNext)
        let rawScale = cosHalf > 1e-3 ? 1.0 / cosHalf : Double.infinity
        switch style {
        case .miterCapped3x, .chaikinPreSmooth:
            return [(m, Swift.min(rawScale, 3.0))]
        case .miterCapped1_5x:
            return [(m, Swift.min(rawScale, roundJoinTriggerScale))]
        case .roundJoin:
            if rawScale <= roundJoinTriggerScale { return [(m, rawScale)] }
            let angPrev = atan2(nPrev.y, nPrev.x)
            let angNext0 = atan2(nNext.y, nNext.x)
            var delta = angNext0 - angPrev
            while delta > .pi { delta -= 2 * .pi }
            while delta < -.pi { delta += 2 * .pi }
            let steps = Swift.max(cornerJoinRoundSegments, 1)
            return (0...steps).map { i in
                let t = Double(i) / Double(steps)
                let ang = angPrev + delta * t
                return (Vector2(x: cos(ang), y: sin(ang)), 1.0)
            }
        }
    }

    /// 沿一条**开口折线**铺一条居中的带子（两侧各`halfWidth`），拐角处理按`cornerJoinStyle`（决策150、
    /// 1.1.0反馈第7条）。每个顶点的`uv.x`写沿弧长的归一化参数，着色器据此在两端颜色之间混合。
    /// 与`selectionBand`的区别：那条是单侧带、闭合环；这条居中、不闭合，两端点直接用相邻段法向、不参与圆角。
    static func polylineBand(_ pts: [Vector2], halfWidth: Double) -> [BalloonMeshBuffers.Vertex] {
        guard pts.count >= 2, halfWidth > 0 else { return [] }
        let style = cornerJoinStyle
        let n = pts.count
        var normal = [Vector2](repeating: .zero, count: n - 1)
        var arc = [Double](repeating: 0, count: n)
        for k in 0..<(n - 1) {
            let d = pts[k + 1] - pts[k]
            let len = d.length
            normal[k] = len < 1e-12 ? .zero : Vector2(x: -d.y / len, y: d.x / len)
            arc[k + 1] = arc[k] + len
        }
        let total = arc[n - 1]
        guard total > 1e-12 else { return [] }
        // 每个顶点的偏移方向列表：端点固定用相邻段法向（scale=1，单方向）；
        // 内部顶点按`style`可能是一个miter方向，也可能是圆角扇形的多个方向。
        var offsets: [[(dir: Vector2, scale: Double)]] = []
        offsets.reserveCapacity(n)
        offsets.append([(normal[0], 1.0)])
        for k in 1..<(n - 1) {
            offsets.append(cornerOffsets(nPrev: normal[k - 1], nNext: normal[k], style: style))
        }
        offsets.append([(normal[n - 2], 1.0)])
        var out: [BalloonMeshBuffers.Vertex] = []
        out.reserveCapacity((n - 1) * 6)
        func vertex(_ p: Vector2, _ t: Double) -> BalloonMeshBuffers.Vertex {
            BalloonMeshBuffers.Vertex(position: SIMD2(Float(p.x), Float(p.y)),
                                      uv: SIMD2(Float(t), 0), lambda: 1, boundaryDistance: 1, regionShape: 0)
        }
        func offsetVector(_ o: (dir: Vector2, scale: Double)) -> Vector2 { o.dir * (halfWidth * o.scale) }
        for k in 0..<(n - 1) {
            let t0 = arc[k] / total, t1 = arc[k + 1] / total
            let oK = offsets[k].last!, oJ = offsets[k + 1].first!
            let aOff = offsetVector(oK), bOff = offsetVector(oJ)
            let a0 = pts[k] - aOff, a1 = pts[k] + aOff
            let b0 = pts[k + 1] - bOff, b1 = pts[k + 1] + bOff
            out.append(contentsOf: [vertex(a0, t0), vertex(a1, t0), vertex(b0, t1),
                                    vertex(b0, t1), vertex(a1, t0), vertex(b1, t1)])
        }
        // 圆角扇形：只有内部顶点触发`roundJoin`时列表才会有超过一个方向，逐段铺极小的三角形
        // 填补miter留下的缺口（两侧各铺一份，因为居中带子两侧都要防甩刺）。
        for k in 1..<(n - 1) where offsets[k].count > 1 {
            let list = offsets[k]
            let t = arc[k] / total
            for i in 0..<(list.count - 1) {
                let d0 = offsetVector(list[i]), d1 = offsetVector(list[i + 1])
                out.append(contentsOf: [vertex(pts[k], t), vertex(pts[k] + d0, t), vertex(pts[k] + d1, t)])
                out.append(contentsOf: [vertex(pts[k], t), vertex(pts[k] - d1, t), vertex(pts[k] - d0, t)])
            }
        }
        return out
    }

    /// 选中描边（决策148、160）：内层白色的最终不透明度、外层（气球本色）的最终不透明度。
    /// 描边用全1材质，所以这两个数就是着色器算出来的alpha，不需要再除材质倍率。
    static var selectionInnerAlpha = 0.80
    static var selectionOuterAlpha = 0.80
    /// 外发光靠气球那一侧的不透明度（向外线性淡出到0）。
    static var selectionGlowAlpha = 0.65
    /// 内层白带相对等效半径的比例。决策148把它从单层0.028降到两层各0.018，
    /// 需求方2026-09-17实机验收后要求「白色描边还是需要宽一些」，于是内层单独加宽（决策160）。
    static var selectionInnerBandFraction = 0.032
    /// 外层本色实带的比例（决策148的值，未动）。
    static var selectionOuterBandFraction = 0.018
    /// 外发光的宽度比例：从**外层实带之外**再往外铺这么宽，一路淡出到全透明。
    static var selectionGlowFraction = 0.075

    /// 兼容旧名：单层带宽比例（= 外层实带）。
    static var selectionBandFraction: Double {
        get { selectionOuterBandFraction }
        set { selectionOuterBandFraction = newValue }
    }

    /// 单层带宽（米）。下限**逐层各自生效**，免得小气球上各层一起塌到下限、看不出层次。
    static func selectionBandWidth(_ b: BalloonSnapshot, fraction: Double, minimum: Double) -> Double {
        Swift.max(Double(BalloonRenderer.equivalentRadius(b)) * fraction, minimum)
    }

    /// 旧签名：取外层实带的宽度。
    static func selectionBandWidth(_ b: BalloonSnapshot, minimum: Double) -> Double {
        selectionBandWidth(b, fraction: selectionOuterBandFraction, minimum: minimum)
    }

    /// 沿气球的每个闭合环铺一条宽`width`的连续带。`side`为+1铺向材料侧（球内）、-1铺向球外。
    ///
    /// 方向不需要判绕向：资产约定外环逆时针、孔环顺时针（`MeshTypes`），而`(-dy, dx)`对两者
    /// 一律是材料侧法向（`Partitioner.materialNormal`），所以+1永远朝球内、-1永远朝球外。
    ///
    /// 拐角处理按`cornerJoinStyle`（1.1.0反馈第7条）：默认`roundJoin`用相邻两条边法向的角平分
    /// （miter）铺大多数拐角，超过`roundJoinTriggerScale`的尖角改铺圆角扇形，不再有单点miter那样
    /// 甩出一根长刺的可能——扇形上每个点都精确落在目标半径处。旧的`miterCapped3x`独立四边形在凸角
    /// 留楔形缺口、在凹角重叠，原来不透明度0.9856时看不出来，降到0.80之后凹角的双重混合会变成肉眼
    /// 可见的亮块，所以仍然按「同一个方向序列，近环与远环各自铺」处理，只是方向序列可能不止一个。
    /// `fadeOutward`为真时把「弧长参数」`uv.x`写成轮廓侧0、偏移侧1，
    /// 于是着色器里那条既有的`mix(color, colorB, uv.x)`（决策150的两端渐变）直接变成一条横跨带宽的淡出。
    /// 不需要新的管线或新的着色器分支；`fadeOutward`为假时`uv.x`恒为0、`mix`恒等，行为逐位不变。
    /// `from`是带子靠轮廓那一侧离轮廓的距离（米）：0就是贴着轮廓，正数是一条悬空的环带，
    /// 外发光用它让自己整条都在实带之外，于是实带的不透明度仍然精确等于`selectionOuterAlpha`。
    static func selectionBand(_ b: BalloonSnapshot, width: Double, side: Double,
                              from: Double = 0, fadeOutward: Bool = false) -> [BalloonMeshBuffers.Vertex] {
        let style = cornerJoinStyle
        var out: [BalloonMeshBuffers.Vertex] = []
        var start = 0
        for count in b.loopSizes {
            defer { start += count }
            guard count >= 3, start + count <= b.vertices.count else { continue }
            var pts = (0..<count).map { k -> Vector2 in
                let v = b.vertices[start + k]
                return Vector2(x: Double(v.x), y: Double(v.y))
            }
            // `chaikinPreSmooth`候选：铺带前先把这一圈轮廓做一轮角切细分，磨掉尖角本身
            // （之后仍按`miterCapped3x`铺带，见`cornerOffsets`），顶点数因此可能比原环多。
            if style == .chaikinPreSmooth { pts = chaikinClosed(pts, iterations: chaikinPreSmoothIterations) }
            let n = pts.count
            // 每条边的材料侧单位法向
            var edgeNormal = [Vector2](repeating: .zero, count: n)
            for k in 0..<n {
                let d = pts[(k + 1) % n] - pts[k]
                let len = d.length
                edgeNormal[k] = len < 1e-12 ? .zero : Vector2(x: -d.y / len, y: d.x / len)
            }
            // 每个顶点的偏移方向列表：通常只有一个（miter平分线，带一个伸长倍数）；
            // `roundJoin`触发时是从`nPrev`到`nNext`的圆角扇形，逐段铺两侧的近／远环。
            var offsets: [[(dir: Vector2, scale: Double)]] = []
            offsets.reserveCapacity(n)
            for k in 0..<n {
                let nPrev = edgeNormal[(k + n - 1) % n]
                let nNext = edgeNormal[k]
                offsets.append(cornerOffsets(nPrev: nPrev, nNext: nNext, style: style))
            }
            func nearFar(_ p: Vector2, _ o: (dir: Vector2, scale: Double)) -> (Vector2, Vector2) {
                (p + o.dir * (from * o.scale * side), p + o.dir * ((from + width) * o.scale * side))
            }
            func vtx(_ p: Vector2, _ t: Float) -> BalloonMeshBuffers.Vertex {
                BalloonMeshBuffers.Vertex(position: SIMD2(Float(p.x), Float(p.y)), uv: SIMD2(t, 0),
                                          lambda: 1, boundaryDistance: 1, regionShape: 0)
            }
            func quad(_ near0: Vector2, _ far0: Vector2, _ near1: Vector2, _ far1: Vector2) {
                let farT: Float = fadeOutward ? 1 : 0
                let a0 = vtx(near0, 0), a1 = vtx(far0, farT), b0 = vtx(near1, 0), b1 = vtx(far1, farT)
                out.append(contentsOf: [a0, a1, b0, b0, a1, b1])
            }
            out.reserveCapacity(out.count + n * 6)
            for k in 0..<n {
                let j = (k + 1) % n
                let (nearK, farK) = nearFar(pts[k], offsets[k].last!)
                let (nearJ, farJ) = nearFar(pts[j], offsets[j].first!)
                quad(nearK, farK, nearJ, farJ)
            }
            // 圆角扇形：只有触发`roundJoin`的顶点才会有超过一个方向，逐段铺极小的梯形
            // 填补miter留下的缺口（近环与远环同时铺，两环之间不会露出缝）。
            for k in 0..<n where offsets[k].count > 1 {
                let list = offsets[k]
                for i in 0..<(list.count - 1) {
                    let (near0, far0) = nearFar(pts[k], list[i])
                    let (near1, far1) = nearFar(pts[k], list[i + 1])
                    quad(near0, far0, near1, far1)
                }
            }
        }
        return out
    }

    /// 等效半径：顶点到质心的平均距离，够用且是O(n)。
    /// A size scale only (selection band width, light falloff), tuned against this reading; it stays
    /// on the vertex mean. On the NC7 Round it reads 127 mm (sqrt(area/pi) 160 mm; from the area
    /// centroid 177 mm), because the densely sampled neck biases any per-vertex mean.
    static func equivalentRadius(_ b: BalloonSnapshot) -> Float {
        guard !b.vertices.isEmpty else { return 0.1 }
        var sum: Float = 0
        for v in b.vertices { sum += simd_distance(v, b.centroid) }
        return sum / Float(b.vertices.count)
    }

    /// 一种表面处理的全部着色参数（决策162）。
    ///
    /// **材质与花纹是两个正交的轴**：这里只管表面处理（水晶、珠光、哑光、金属），
    /// 玛瑙与彩云是花纹、走`patternParameters`。工艺上是不同工序，
    /// 市面上确实有「哑光玛瑙」，所以两者必须能自由组合。
    struct MaterialSurface {
        /// 对应着色器的`material`：x不透明度倍率、y**轮廓处**倍率、z**中心**倍率、w用户透明度。
        /// y与z的差就是体积感的全部来源；越不透明的材质，这两个越接近。
        var opacity: SIMD4<Float>
        /// 对应`surfaceA`：窄瓣指数、窄瓣增益、宽瓣指数、宽瓣增益。
        var surfaceA: SIMD4<Float>
        /// 对应`surfaceB`：轮廓光指数、轮廓光增益、掺白量、色偏增益。
        var surfaceB: SIMD4<Float>
        /// 乘在`extra.x`（镜面高光增益）上。
        var specularScale: Float
    }

    /// 取值依据见`docs/research/balloon-materials-2026-09-17.md`（中英双语调研加实物图判读）。
    /// **水晶这一档与决策124到132的数值逐位相同**，所以不选材质的既有气球观感不变。
    static func materialSurface(_ material: String, alpha: Double) -> MaterialSurface {
        let a = Float(min(max(alpha, 0), 1))
        switch material {
        case "pearl":
            // 珠光：不透明的底色罩一层更亮的绸缎柔光。**宽瓣是主角**，窄瓣同时降指数与降增益，
            // 否则会变成一个锐利白核（那是水晶）。中心倍率抬到接近轮廓，珠光球背面不该透出来。
            // 干涉色只给0.10：乳胶球做强彩虹立刻不像乳胶，那是铝箔球的观感。
            return MaterialSurface(opacity: SIMD4(1.15, 1.16, 1.05, a),
                                   surfaceA: SIMD4(30, 0.42, 5, 0.26),
                                   surfaceB: SIMD4(2.2, 0.30, 0.08, 0.10),
                                   specularScale: 1.15)
        case "matte":
            // 哑光：磨砂雾面，没有刺眼反光点但有一层天鹅绒微光。两个坑都避开了——
            // (一)指数与增益**一起**降（只降指数会得到一坨发灰的大亮斑，像塑料）；
            // (二)**保留轮廓光**（Fresnel在掠射角升高与粗糙度无关，粗糙只是把它摊平）。
            // 掺白0.14是必须的：哑光的物理是往球皮里掺散射粉体，不掺白会像「暗的塑料」。
            return MaterialSurface(opacity: SIMD4(1.20, 1.10, 1.12, a),
                                   surfaceA: SIMD4(8, 0.07, 2.5, 0.05),
                                   surfaceB: SIMD4(1.8, 0.06, 0.14, 0),
                                   specularScale: 1.0)
        case "metal":
            // 金属：完全不透明、反光紧凑锐利。**2D无环境贴图下这一档做不好**，
            // 真金属的观感一多半来自它照出来的环境；这里只能给「很亮很紧的一个点加一圈强轮廓光」。
            return MaterialSurface(opacity: SIMD4(1.25, 1.15, 1.15, a),
                                   surfaceA: SIMD4(90, 1.10, 16, 0.30),
                                   surfaceB: SIMD4(4.5, 0.55, 0, 0.06),
                                   specularScale: 1.30)
        default:
            // 水晶：现状，一个数都没动
            return MaterialSurface(opacity: SIMD4(1.00, 1.22, 0.66, a),
                                   surfaceA: SIMD4(40, 0.62, 8, 0.13),
                                   surfaceB: SIMD4(3, 0.18, 0, 0),
                                   specularScale: 1.0)
        }
    }

    /// 旧签名：只取不透明度那四个分量。描边与辉光还在用它。
    static func materialParameters(_ material: String, alpha: Double) -> SIMD4<Float> {
        materialSurface(material, alpha: alpha).opacity
    }

    /// 一种花纹的全部着色参数（决策162）。
    struct PatternSurface {
        /// 对应`patternA`：xy条带频率向量、z噪声频率、w域扭曲强度。
        var patternA: SIMD4<Float>
        /// 对应`patternB`：xy种子、z条带锐度、w类型（0无、1玛瑙、2彩云）。
        var patternB: SIMD4<Float>
        /// 对应`patternC`：xy花纹的uv中心、z弧面映射强度。
        var patternC: SIMD4<Float>
        /// 三段色带。玛瑙是「同色系更深、本色、接近白」，彩云是三个色相不同的兄弟色。
        var tints: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var isPatterned: Bool { patternB.w > 0.5 }
    }

    /// 条带频率给成**向量**而不是标量：实物照片里玛瑙的纹路沿**经线**走（从结口往上越过球冠），
    /// 因为色素是随浸胶的流体拖曳出来的，再被充气沿拉伸方向拉长。
    /// `uv`是资产参考几何的包围盒归一化坐标、气嘴在下方，所以沿x取高频、沿y取低频就得到这个走向。
    static var agateBandFrequency = SIMD2<Float>(2.2, 0.35)
    static var agateNoiseFrequency: Float = 1.35
    static var agateWarp: Float = 2.4
    static var agateSharpness: Float = 0.78

    /// 逐**气球**给种子，不是逐颜色预设：真实玛瑙球每一只的花纹都不一样，
    /// 同一个预设出生的两只球长得一模一样会立刻露馅。用气球编号做确定性散列，
    /// 于是同一只球在重启与存档恢复后花纹不变。
    static func patternSeed(for id: BalloonID) -> SIMD2<Float> {
        hashToPatternSeed(UInt64(bitPattern: Int64(id)))
    }

    /// 图案批次4：`decor.seed`随世界快照持久化，不再靠`BalloonID`现算（`BalloonID`单调递增、不落盘，
    /// 决策162遗留的隐患见`BalloonDecor.seed`的文档）。同一套散列，只是喂进去的原始值换了来源。
    static func patternSeed(fromDecorSeed raw: UInt32) -> SIMD2<Float> {
        hashToPatternSeed(UInt64(raw))
    }

    private static func hashToPatternSeed(_ raw: UInt64) -> SIMD2<Float> {
        var h = raw &* 0x9E3779B97F4A7C15
        h ^= h >> 30; h = h &* 0xBF58476D1CE4E5B9
        h ^= h >> 27; h = h &* 0x94D049BB133111EB
        h ^= h >> 31
        let x = Float(h & 0xFFFF) / Float(0xFFFF) * 64.0
        let y = Float((h >> 16) & 0xFFFF) / Float(0xFFFF) * 64.0
        return SIMD2(x, y)
    }

    /// 弧面映射强度（决策167）：1为完整的θ/sin(θ)，0退回决策162那种平面平铺。
    /// 批次5起由`AppDelegate.applyOverlaySettings`按`AppSettings.patternCurvature`同步（与
    /// `lightingGain`/`specularGain`那两个实例属性不同，这三个仍是**静态**量——`patternSurface`
    /// 与花纹共用它们，且是在`draw`之外的纯函数里读取，改成实例属性要牵一批调用点，留到真正
    /// 需要多渲染器实例各自独立取值时再做）。
    static var patternCurvature: Float = 1.0
    /// 墨的遮盖力（需求方对Q50的定案：初值0.75，实机再看）。同上由设置同步。
    static var overlayInkCoverage: Float = 0.75
    /// 墨随拉伸淡出的系数，与花纹同口径（需求方对Q50的定案）。同上由设置同步。
    static var overlayStretchFade: Float = 0.35
    var patternOverlaySettings: PatternOverlayRenderSettings?

    /// `uvCentre`是该形状在材料坐标系里的重心，弧面映射沿「离开它」的方向拉开采样点。
    /// 由`register(asset:)`算好存起来，团块形状约在(0.5, 0.5)附近。
    /// 保留原签名不变（`id:`标签）：批次4之前的调用点与测试直接按`BalloonID`现算种子，不能破。
    /// 内部转发到按`seed:`取值的版本——两个重载的唯一差别是种子的来源。
    static func patternSurface(_ pattern: String, base: SIMD4<Float>, id: BalloonID,
                               uvCentre: SIMD2<Float> = SIMD2(0.5, 0.5)) -> PatternSurface {
        patternSurface(pattern, base: base, seed: patternSeed(for: id), uvCentre: uvCentre)
    }

    /// 图案批次4新增：种子由调用方给定，而不是从`BalloonID`现算。
    /// 渲染路径按`decor == .none`二选一喂哪个种子进来，见`draw(...)`里的调用点。
    static func patternSurface(_ pattern: String, base: SIMD4<Float>, seed: SIMD2<Float>,
                               uvCentre: SIMD2<Float> = SIMD2(0.5, 0.5)) -> PatternSurface {
        // **`patternC` 与有没有花纹无关**（决策178）：uv重心与弧面映射强度是**图案也要用**的，
        // 只在有花纹时才填的话，无花纹的球拿到的重心是(0,0)、曲率是0，
        // 图案就会按「以uv原点为中心、不做弧面映射」采样——离屏出图时表现为
        // 「平铺与弧面两张一模一样」，而且图案的弧面压缩方向是错的。
        let centre = SIMD4(uvCentre.x, uvCentre.y, patternCurvature, 0)
        let none = PatternSurface(patternA: .zero, patternB: .zero, patternC: centre,
                                  tints: (.zero, .zero, .zero))
        guard pattern == "agate" || pattern == "cloud" else { return none }
        let kind: Float = pattern == "agate" ? 1 : 2
        let a = SIMD4(agateBandFrequency.x, agateBandFrequency.y, agateNoiseFrequency, agateWarp)
        let b = SIMD4(seed.x, seed.y, agateSharpness, kind)
        let c = centre
        let rgb = SIMD3(base.x, base.y, base.z)
        func lighten(_ c: SIMD3<Float>, _ t: Float) -> SIMD4<Float> {
            let m = c + (SIMD3<Float>(1, 1, 1) - c) * t
            return SIMD4(m.x, m.y, m.z, 1)
        }
        if pattern == "agate" {
            // 玛瑙：同一颜色的深浅。实物是「底色 + 白／同色系更深」的宽带夹细丝，
            // 主色与纹路色是同色系而不是对比色，所以只动明度不动色相。
            return PatternSurface(patternA: a, patternB: b, patternC: c,
                                  tints: (SIMD4(rgb.x * 0.78, rgb.y * 0.78, rgb.z * 0.78, 1),
                                          SIMD4(rgb.x, rgb.y, rgb.z, 1),
                                          lighten(rgb, 0.72)))
        }
        // 彩云（多色玛瑙）：颜色从**用户选的那一个色**推出来，不另外要一张配色表——
        // 与决策153给预设配色用的是同一招（固定饱和度明度、只转色相）。
        let h0 = BalloonRenderer.hue(rgb)
        func sibling(_ delta: Float, _ light: Float) -> SIMD4<Float> {
            let c = BalloonRenderer.rotateHue(rgb, to: h0 + delta)
            return lighten(c, light)
        }
        return PatternSurface(patternA: a, patternB: b, patternC: c,
                              tints: (sibling(-0.08, 0.22), sibling(0.07, 0.42), sibling(0.17, 0.62)))
    }

    /// HSB的色相（0到1）。只为彩云推兄弟色用，够用且不引入AppKit依赖。
    static func hue(_ c: SIMD3<Float>) -> Float {
        let mx = max(c.x, max(c.y, c.z)), mn = min(c.x, min(c.y, c.z))
        let d = mx - mn
        guard d > 1e-6 else { return 0 }
        var h: Float
        if mx == c.x { h = (c.y - c.z) / d + (c.y < c.z ? 6 : 0) }
        else if mx == c.y { h = (c.z - c.x) / d + 2 }
        else { h = (c.x - c.y) / d + 4 }
        return h / 6
    }

    /// 保持饱和度与明度、只把色相转到`h`。
    static func rotateHue(_ c: SIMD3<Float>, to h: Float) -> SIMD3<Float> {
        let mx = max(c.x, max(c.y, c.z)), mn = min(c.x, min(c.y, c.z))
        let v = mx, sat = mx > 1e-6 ? (mx - mn) / mx : 0
        let hh = (h - floor(h)) * 6
        let i = Int(floor(hh)), f = hh - floor(hh)
        let p = v * (1 - sat), q = v * (1 - sat * f), t = v * (1 - sat * (1 - f))
        switch i % 6 {
        case 0: return SIMD3(v, t, p)
        case 1: return SIMD3(q, v, p)
        case 2: return SIMD3(p, v, t)
        case 3: return SIMD3(p, q, v)
        case 4: return SIMD3(t, p, v)
        default: return SIMD3(v, p, q)
        }
    }

    /// 画一张表面：`balloons`是该显示器该层的气球，`origin`为表面左下角世界坐标（米），`sizeMeters`为表面尺寸（米）。
    /// 返回true表示提交了绘制（没有气球时不提交，省电）。
    @discardableResult
    func render(layer: CAMetalLayer, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                origin: Vector2, sizeMeters: Vector2,
                connections: [ConnectionLine] = [], connectionHalfWidth: Double = 0.002,
                glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] = [],
                presentationMetrics: PresentationCadenceMeter? = nil) -> Bool {
        guard sizeMeters.x > 0, sizeMeters.y > 0, let drawable = layer.nextDrawable() else { return false }
        return draw(texture: drawable.texture, present: drawable, balloons: balloons, windows: windows,
                    origin: origin, sizeMeters: sizeMeters, connections: connections,
                    connectionHalfWidth: connectionHalfWidth, glows: glows, presentationMetrics: presentationMetrics)
    }

    /// 离屏渲染（验证与预览用）：画到给定纹理，不present。
    @discardableResult
    func render(texture: MTLTexture, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                origin: Vector2, sizeMeters: Vector2,
                connections: [ConnectionLine] = [], connectionHalfWidth: Double = 0.002,
                glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] = [],
                glowOutwardFraction: Double = BalloonRenderer.spotOutwardFraction) -> Bool {
        draw(texture: texture, present: nil, balloons: balloons, windows: windows,
             origin: origin, sizeMeters: sizeMeters,
             connections: connections, connectionHalfWidth: connectionHalfWidth, glows: glows,
             glowOutwardFraction: glowOutwardFraction)
    }

    @discardableResult
    private func draw(texture: MTLTexture, present: MTLDrawable?, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                      origin: Vector2, sizeMeters: Vector2, connections: [ConnectionLine] = [],
                      connectionHalfWidth: Double = 0.002,
                      glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] = [],
                      glowOutwardFraction: Double = BalloonRenderer.spotOutwardFraction,
                      presentationMetrics: PresentationCadenceMeter? = nil) -> Bool {
        guard sizeMeters.x > 0, sizeMeters.y > 0 else { return false }
        ensureInkTexture()
        let patternSettings = patternOverlaySettings ?? .current
        let sampleCount = patternSettings.antialiasSampleCount > 1 ? 4 : 1
        let edrTarget = texture.pixelFormat == .rgba16Float

        var uniforms = Uniforms(originAndScale: SIMD4(Float(origin.x), Float(origin.y),
                                                      Float(1.0 / sizeMeters.x), Float(1.0 / sizeMeters.y)),
                                color: SIMD4(1, 1, 1, 1),
                                colorB: SIMD4(1, 1, 1, 1),
                                material: BalloonRenderer.materialParameters("crystal", alpha: 1),
                                centerAndLights: SIMD4(0, 0, 0, 0),
                                extra: SIMD4(0, 0, 0, 0),
                                surfaceA: SIMD4(40, 0.62, 8, 0.13),
                                surfaceB: SIMD4(3, 0.18, 0, 0),
                                patternA: .zero, patternB: .zero, patternC: .zero,
                                overlayInfo: .zero,
                                overlayPlacement: (.zero, .zero, .zero, .zero),
                                overlayShape: (.zero, .zero, .zero, .zero),
                                overlayTint: (.zero, .zero, .zero, .zero),
                                tint0: .zero, tint1: .zero, tint2: .zero,
                                lightPositions: BalloonRenderer.emptyLightSlots,
                                lightColors: BalloonRenderer.emptyLightSlots,
                                liquidOrigins: (.zero, .zero, .zero, .zero, .zero, .zero),
                                liquidNormals: (.zero, .zero, .zero, .zero, .zero, .zero))

        scratch.removeAll(keepingCapacity: true)
        selectionScratch.removeAll(keepingCapacity: true)
        connectionScratch.removeAll(keepingCapacity: true)
        glowScratch.removeAll(keepingCapacity: true)
        wetOutletScratch.removeAll(keepingCapacity: true)
        r141ReferenceContourIndices.removeAll(keepingCapacity: true)

        var draws: [(offset: Int, shape: String, selected: Bool, color: SIMD4<Float>, id: BalloonID,
                     surface: MaterialSurface, pattern: PatternSurface,
                     center: SIMD2<Float>, decor: BalloonDecor,
                     lights: [(position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>)],
                     liquidSurfaces: [LiquidSurfaceSnapshot]?, liquidSeal: SIMD4<Float>,
                     wetOutletOffset: Int?)] = []
        var outlineBalloons: [(outline: BalloonSnapshot, widthSource: BalloonSnapshot)] = []
        let lightSourceRadii = interBalloonLightingEnabled && lightingGain > 0 && maxLightsPerBalloon > 0 && balloons.count > 2
            ? balloons.map(BalloonRenderer.equivalentRadius) : nil
        let preparedGeometries = prepareGeometries(balloons, windows: windows)
        for (balloonIndex, b) in balloons.enumerated() {
            guard b.selectedHoleRenderPayload == nil else { continue }
            guard shapes[b.shape.rawValue] != nil, let asset = assets[b.shape.rawValue] else { continue }
            guard b.vertices.count == asset.vertexCount, let geometry = preparedGeometries[balloonIndex] else { continue }
            guard geometry.renderFailure == nil else { return false }
            let offset = scratch.count
            scratch.append(contentsOf: geometry.vertices)
            if b.isSelected {
                var outline = b
                outline.vertices = geometry.outlineVertices
                outline.loopSizes = geometry.outlineLoopSizes
                outlineBalloons.append((outline, b))
            }
            let rgba = SIMD4(Float(b.color.red), Float(b.color.green), Float(b.color.blue),
                             b.isSelected ? Float(1.0) : Float(0.94))
            var surface = BalloonRenderer.materialSurface(b.color.material, alpha: b.color.alpha)
            let seed = b.decor == BalloonDecor.none ? BalloonRenderer.patternSeed(for: b.id)
                                                    : BalloonRenderer.patternSeed(fromDecorSeed: b.decor.seed)
            let pattern = BalloonRenderer.patternSurface(b.color.pattern, base: rgba, seed: seed,
                                                        uvCentre: uvCentres[b.shape.rawValue] ?? SIMD2(0.5, 0.5))
            if pattern.isPatterned {
                surface.opacity.z = Swift.min(surface.opacity.z * 1.25, surface.opacity.y)
            }
            let liquidSurfaces = liquidSurfaceVisible ? b.liquidSurfaces : nil
            var wetOffset: Int? = nil
            if liquidSurfaces?.isEmpty == false, let seal = sharedWetSealVertexIndices[b.id] {
                guard let polygon = ReferenceInteriorSampling.sharedWetOutlet(vertices: b.vertices, asset: asset, seal: seal) else {
                    return false
                }
                let byteBase = wetOutletScratch.count * MemoryLayout<SIMD2<Float>>.stride
                wetOutletScratch.append(SIMD2<Float>(Float(polygon.count), 0))
                wetOutletScratch.append(contentsOf: polygon)
                wetOffset = byteBase
            }
            draws.append((offset, b.shape.rawValue, b.isSelected, rgba, b.id, surface, pattern,
                          b.areaCentroid, b.decor,
                          lights(for: b, among: balloons, sourceRadii: lightSourceRadii), liquidSurfaces,
                          liquidSurfaces?.isEmpty == false ? ReferenceInteriorSampling.liquidSeal(vertices: b.vertices, asset: asset, effectiveIndices: sharedWetSealVertexIndices[b.id]) : .zero,
                          wetOffset))
        }

        // Build selection-mask CPU vertices & scissor regions before acquiring in-flight semaphore.
        struct SelectionMaskJob {
            var scissor: MTLScissorRect
            var layerRanges: [(color: SIMD4<Float>, colorB: SIMD4<Float>, start: Int, count: Int)]
            var sampleTransform: SIMD4<Float>
            var balloonColor: SIMD4<Float>
            var cropOrigin: SIMD2<Float>
            var cropInvSize: SIMD2<Float>
        }
        var selectionJobs: [SelectionMaskJob] = []
        if !outlineBalloons.isEmpty {
            selectionJobs.reserveCapacity(outlineBalloons.count)
            for pair in outlineBalloons {
                let solid = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionOuterBandFraction,
                                                               minimum: connectionHalfWidth)
                let glowWidth = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionGlowFraction,
                                                                   minimum: connectionHalfWidth * 3)
                let innerWidth = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionInnerBandFraction,
                                                                    minimum: connectionHalfWidth)
                let s0 = selectionScratch.count
                let gVerts = BalloonRenderer.selectionBand(pair.outline, width: glowWidth, side: -1, from: solid, fadeOutward: true)
                selectionScratch.append(contentsOf: gVerts)
                let s1 = selectionScratch.count
                let oVerts = BalloonRenderer.selectionBand(pair.outline, width: solid, side: -1)
                selectionScratch.append(contentsOf: oVerts)
                let s2 = selectionScratch.count
                let iVerts = BalloonRenderer.selectionBand(pair.outline, width: innerWidth, side: 1)
                selectionScratch.append(contentsOf: iVerts)
                let totalCount = selectionScratch.count - s0
                guard totalCount > 0 else { continue }
                var minX = Float.greatestFiniteMagnitude, maxX = -Float.greatestFiniteMagnitude
                var minY = Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
                for k in s0..<selectionScratch.count {
                    let p = selectionScratch[k].position
                    minX = Swift.min(minX, p.x); maxX = Swift.max(maxX, p.x)
                    minY = Swift.min(minY, p.y); maxY = Swift.max(maxY, p.y)
                }
                let x0 = Swift.max(0, Swift.min(texture.width - 1, Int(floor((Double(minX) - origin.x) / sizeMeters.x * Double(texture.width))) - 1))
                let x1 = Swift.max(x0 + 1, Swift.min(texture.width, Int(ceil((Double(maxX) - origin.x) / sizeMeters.x * Double(texture.width))) + 1))
                let y0 = Swift.max(0, Swift.min(texture.height - 1, Int(floor((origin.y + sizeMeters.y - Double(maxY)) / sizeMeters.y * Double(texture.height))) - 1))
                let y1 = Swift.max(y0 + 1, Swift.min(texture.height, Int(ceil((origin.y + sizeMeters.y - Double(minY)) / sizeMeters.y * Double(texture.height))) + 1))
                let scissor = MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                let cropOrigin = SIMD2<Float>(Float(origin.x + Double(x0) / Double(texture.width) * sizeMeters.x),
                                              Float(origin.y + Double(texture.height - y1) / Double(texture.height) * sizeMeters.y))
                let cropInvSize = SIMD2<Float>(Float(Double(texture.width) / (Double(scissor.width) * sizeMeters.x)),
                                               Float(Double(texture.height) / (Double(scissor.height) * sizeMeters.y)))
                selectionJobs.append(SelectionMaskJob(
                    scissor: scissor,
                    layerRanges: [
                        (SIMD4(1, 0, 0, Float(BalloonRenderer.selectionGlowAlpha)), SIMD4(1, 0, 0, 0), s0, gVerts.count),
                        (SIMD4(0, 1, 0, Float(BalloonRenderer.selectionOuterAlpha)), SIMD4(0, 1, 0, Float(BalloonRenderer.selectionOuterAlpha)), s1, oVerts.count),
                        (SIMD4(0, 0, 1, Float(BalloonRenderer.selectionInnerAlpha)), SIMD4(0, 0, 1, Float(BalloonRenderer.selectionInnerAlpha)), s2, iVerts.count)
                    ],
                    sampleTransform: SIMD4(Float(x0) / Float(texture.width), Float(y0) / Float(texture.height),
                                           Float(texture.width) / Float(scissor.width), Float(texture.height) / Float(scissor.height)),
                    balloonColor: SIMD4(Float(pair.outline.color.red), Float(pair.outline.color.green), Float(pair.outline.color.blue), 1),
                    cropOrigin: cropOrigin,
                    cropInvSize: cropInvSize
                ))
            }
        }

        // Build connection and glow vertices into reusable CPU scratch buffers.
        var lineRanges: [(a: SIMD4<Float>, b: SIMD4<Float>, start: Int, count: Int)] = []
        if !connections.isEmpty {
            for line in connections {
                let start = connectionScratch.count
                connectionScratch.append(contentsOf: BalloonRenderer.polylineBand(line.points, halfWidth: connectionHalfWidth))
                let n = connectionScratch.count - start
                if n > 0 { lineRanges.append((line.colorA, line.colorB, start, n)) }
            }
        }
        var spotRanges: [(color: SIMD4<Float>, start: Int, count: Int)] = []
        if !glows.isEmpty {
            for glow in glows {
                let axis = glow.b - glow.a
                let length = axis.length
                guard length > 1e-6, glow.halfWidth > 1e-6 else { continue }
                let tangent = axis * (1.0 / length)
                let normal = Vector2(x: -tangent.y, y: tangent.x)
                let start = glowScratch.count
                let outward = glow.halfWidth * glowOutwardFraction
                glowScratch.append(contentsOf:
                    BalloonRenderer.spotMesh(center: (glow.a + glow.b) * 0.5, tangent: tangent, normal: normal,
                                             halfLength: length * 0.5, depth: glow.halfWidth, outward: outward))
                let count = glowScratch.count - start
                if count > 0 { spotRanges.append((glow.color, start, count)) }
            }
        }

        // Compute aligned byte slices for the single per-frame arena upload.
        func align16(_ v: Int) -> Int { (v + 15) & ~15 }
        let vStride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
        let balloonBytes = align16(scratch.count * vStride)
        let selectionBytes = align16(selectionScratch.count * vStride)
        let connectionBytes = align16(connectionScratch.count * vStride)
        let glowBytes = align16(glowScratch.count * vStride)
        let wetBytes = align16(wetOutletScratch.count * MemoryLayout<SIMD2<Float>>.stride)
        let selectionBase = balloonBytes
        let connectionBase = selectionBase + selectionBytes
        let glowBase = connectionBase + connectionBytes
        let wetBase = glowBase + glowBytes
        let totalArenaBytes = wetBase + wetBytes

        inFlightSemaphore.wait()
        let currentSlot = ringSlot
        ringSlot = (ringSlot + 1) % 3
        var committed = false
        defer {
            if !committed { inFlightSemaphore.signal() }
        }

        var arenaAllocations = 0
        var arenaBuffer: MTLBuffer? = nil
        if totalArenaBytes > 0 {
            if let existing = ringBuffers[currentSlot], existing.length >= totalArenaBytes {
                arenaBuffer = existing
            } else {
                let allocLen = Swift.max(totalArenaBytes * 2, 1 << 20)
                guard let created = device.makeBuffer(length: allocLen, options: .storageModeShared) else { return false }
                ringBuffers[currentSlot] = created
                arenaBuffer = created
                arenaAllocations += 1
            }
            if let buf = arenaBuffer {
                let dst = buf.contents()
                if !scratch.isEmpty {
                    scratch.withUnsafeBytes { raw in
                        dst.copyMemory(from: raw.baseAddress!, byteCount: scratch.count * vStride)
                    }
                }
                if !selectionScratch.isEmpty {
                    selectionScratch.withUnsafeBytes { raw in
                        dst.advanced(by: selectionBase).copyMemory(from: raw.baseAddress!, byteCount: selectionScratch.count * vStride)
                    }
                }
                if !connectionScratch.isEmpty {
                    connectionScratch.withUnsafeBytes { raw in
                        dst.advanced(by: connectionBase).copyMemory(from: raw.baseAddress!, byteCount: connectionScratch.count * vStride)
                    }
                }
                if !glowScratch.isEmpty {
                    glowScratch.withUnsafeBytes { raw in
                        dst.advanced(by: glowBase).copyMemory(from: raw.baseAddress!, byteCount: glowScratch.count * vStride)
                    }
                }
                if !wetOutletScratch.isEmpty {
                    wetOutletScratch.withUnsafeBytes { raw in
                        dst.advanced(by: wetBase).copyMemory(from: raw.baseAddress!, byteCount: wetOutletScratch.count * MemoryLayout<SIMD2<Float>>.stride)
                    }
                }
            }
        }
        lastFrameBufferAllocations = arenaAllocations

        guard let commands = queue.makeCommandBuffer() else { return false }
        var drew = false

        // 1) Render cropped selection masks FIRST (before opening mainPass) so mainPass stays single-pass .memoryless MSAA!
        var preparedMasks: [PreparedSelectionMask] = []
        if !selectionJobs.isEmpty, let buf = arenaBuffer {
            preparedMasks.reserveCapacity(selectionJobs.count)
            for (maskIdx, job) in selectionJobs.enumerated() {
                guard let textures = selectionMaskTextures(ringSlot: currentSlot, maskIndex: maskIdx,
                                                           width: job.scissor.width, height: job.scissor.height,
                                                           sampleCount: sampleCount) else { continue }
                let maskPass = MTLRenderPassDescriptor()
                if let multisampleMask = textures.multisample {
                    maskPass.colorAttachments[0].texture = multisampleMask
                    maskPass.colorAttachments[0].resolveTexture = textures.resolve
                    maskPass.colorAttachments[0].storeAction = .multisampleResolve
                } else {
                    maskPass.colorAttachments[0].texture = textures.resolve
                    maskPass.colorAttachments[0].storeAction = .store
                }
                maskPass.colorAttachments[0].loadAction = .clear
                maskPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                guard let maskEncoder = commands.makeRenderCommandEncoder(descriptor: maskPass) else { return false }
                maskEncoder.setRenderPipelineState(textures.multisample == nil ? selectionMaskPipeline : selectionMaskPipeline4x)
                maskEncoder.setVertexBuffer(buf, offset: selectionBase, index: 0)
                var maskUniforms = uniforms
                maskUniforms.makeNeutral()
                maskUniforms.originAndScale = SIMD4(job.cropOrigin.x, job.cropOrigin.y, job.cropInvSize.x, job.cropInvSize.y)
                for layer in job.layerRanges where layer.count > 0 {
                    maskUniforms.color = layer.color
                    maskUniforms.colorB = layer.colorB
                    maskEncoder.setVertexBufferOffset(selectionBase + layer.start * vStride, index: 0)
                    maskEncoder.setVertexBytes(&maskUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    maskEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: layer.count)
                }
                maskEncoder.endEncoding()
                preparedMasks.append(PreparedSelectionMask(texture: textures.resolve, destinationScissor: job.scissor,
                                                           sampleTransform: job.sampleTransform, color: job.balloonColor))
                drew = true
            }
        }

        // 2) Single main render pass using .memoryless 4x MSAA resolving directly to `texture`.
        let mainPass = MTLRenderPassDescriptor()
        let useMS: Bool
        if sampleCount > 1, let ms = multisampleTexture(matching: texture, sampleCount: sampleCount) {
            useMS = true
            mainPass.colorAttachments[0].texture = ms
            mainPass.colorAttachments[0].resolveTexture = texture
            mainPass.colorAttachments[0].storeAction = .multisampleResolve
        } else {
            useMS = false
            mainPass.colorAttachments[0].texture = texture
            mainPass.colorAttachments[0].storeAction = .store
        }
        mainPass.colorAttachments[0].loadAction = .clear
        mainPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: mainPass) else { return false }

        if !draws.isEmpty, let buf = arenaBuffer {
            encoder.setRenderPipelineState(edrTarget ? (useMS ? pipelineEDR4x : pipelineEDR)
                                                     : (useMS ? pipelineSDR4x : pipelineSDR))
            encoder.setVertexBuffer(buf, offset: 0, index: 0)
            if let ink = inkTextures { encoder.setFragmentTexture(ink, index: 0) }
            var emptyWetOutlet = SIMD2<Float>.zero
            for d in draws {
                guard let resources = shapes[d.shape] else { continue }
                encoder.setFragmentTexture(resources.liquidRegionTexture, index: 1)
                uniforms.color = d.color
                uniforms.colorB = d.color
                uniforms.material = d.surface.opacity
                uniforms.surfaceA = d.surface.surfaceA
                uniforms.surfaceB = d.surface.surfaceB
                uniforms.patternA = d.pattern.patternA
                uniforms.patternB = d.pattern.patternB
                uniforms.patternC = d.pattern.patternC
                if edrTarget { uniforms.patternC.w = 1 }
                uniforms.tint0 = d.pattern.tints.0
                uniforms.tint0.w = sparkleHighlightsEnabled ? 1 : 0
                uniforms.tint1 = d.pattern.tints.1
                uniforms.tint2 = d.pattern.tints.2
                var liquidOrigins = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero,
                                     SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
                var liquidNormals = liquidOrigins
                if liquidSurfaceVisible, let surfaces = d.liquidSurfaces {
                    withUnsafeMutableBytes(of: &liquidOrigins) { originRaw in
                        withUnsafeMutableBytes(of: &liquidNormals) { normalRaw in
                            let origins = originRaw.bindMemory(to: SIMD4<Float>.self)
                            let normals = normalRaw.bindMemory(to: SIMD4<Float>.self)
                            for surface in surfaces where surface.region >= 0 && surface.region < 6 {
                                origins[surface.region] = SIMD4(surface.origin.x, surface.origin.y, surface.waveAmplitude, 1)
                                normals[surface.region] = SIMD4(surface.normal.x, surface.normal.y, surface.waveLength, surface.fillFraction)
                            }
                        }
                    }
                }
                if liquidSurfaceVisible, sharedWetPlaneEnabled, sharedWetSealVertexIndices[d.id] != nil,
                   let first = d.liquidSurfaces?.first,
                   d.liquidSurfaces?.allSatisfy({ $0.origin == first.origin && $0.normal == first.normal &&
                       $0.waveAmplitude == first.waveAmplitude && $0.waveLength == first.waveLength &&
                       $0.fillFraction == first.fillFraction }) == true {
                    liquidOrigins.0 = SIMD4(first.origin.x, first.origin.y, first.waveAmplitude, 2)
                    liquidNormals.0 = SIMD4(first.normal.x, first.normal.y, first.waveLength, first.fillFraction)
                }
                uniforms.liquidOrigins = liquidOrigins
                uniforms.liquidNormals = liquidNormals
                uniforms.liquidSeal = d.liquidSeal
                if let wetOff = d.wetOutletOffset {
                    encoder.setFragmentBuffer(buf, offset: wetBase + wetOff, index: 2)
                } else {
                    encoder.setFragmentBytes(&emptyWetOutlet, length: MemoryLayout<SIMD2<Float>>.stride, index: 2)
                }
                let overlays = resolvedOverlays(shape: d.shape, decor: d.decor, balloonColor: d.color)
                if overlays.isEmpty {
                    uniforms.overlayInfo = .zero
                } else {
                    let bbox = bboxAspects[d.shape] ?? 1
                    uniforms.overlayInfo = SIMD4(Float(Swift.min(overlays.count, 4)),
                                                 patternSettings.inkCoverage, bbox,
                                                 patternSettings.stretchFade)
                    var place = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
                    var shape4 = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
                    var tint4 = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
                    let centre = uvCentres[d.shape] ?? SIMD2(0.5, 0.5)
                    let curvature = d.decor == BalloonDecor.none
                        ? Double(BalloonRenderer.overlayCurvatureForTesting)
                        : Double(patternSettings.curvature)
                    withUnsafeMutableBytes(of: &place) { rp in
                        withUnsafeMutableBytes(of: &shape4) { rs in
                            withUnsafeMutableBytes(of: &tint4) { rt in
                                let p = rp.bindMemory(to: SIMD4<Float>.self)
                                let q = rs.bindMemory(to: SIMD4<Float>.self)
                                let t = rt.bindMemory(to: SIMD4<Float>.self)
                                for (i, o) in overlays.enumerated() where i < 4 {
                                    let k = Float(CurvedSurfaceMapping.stretch(
                                        boundaryDistance: Double(o.boundaryDistance), curvature: curvature))
                                    let arc = centre + (o.anchor - centre) * k
                                    let halfU = o.halfWidth * k
                                    let halfV = halfU / Swift.max(o.imageAspect, 1e-4)
                                    p[i] = SIMD4(arc.x, arc.y, halfU, o.rotation)
                                    q[i] = SIMD4(halfV, Float(o.slice), o.opacity, Float(o.tintMode))
                                    t[i] = o.tint
                                }
                            }
                        }
                    }
                    uniforms.overlayPlacement = place
                    uniforms.overlayShape = shape4
                    uniforms.overlayTint = tint4
                }
                uniforms.centerAndLights = SIMD4(d.center.x, d.center.y, Float(d.lights.count),
                                                 lightingGain * BalloonRenderer.diffuseGainAtFullSlider)
                uniforms.extra = SIMD4(d.surface.opacity.x * specularGain * d.surface.specularScale,
                                       BalloonRenderer.keyLightDirection.x,
                                       BalloonRenderer.keyLightDirection.y, d.selected ? 1 : 0)
                uniforms.opticalGrid = .zero; uniforms.opticalFrame = .zero
                uniforms.pressureVisualHeight = pressureVisualHeightRequests[d.id]?.uniform(now: ProcessInfo.processInfo.systemUptime) ?? .zero
                var positions = BalloonRenderer.emptyLightSlots
                var colors = BalloonRenderer.emptyLightSlots
                withUnsafeMutableBytes(of: &positions) { rawP in
                    withUnsafeMutableBytes(of: &colors) { rawC in
                        let p = rawP.bindMemory(to: SIMD4<Float>.self)
                        let c = rawC.bindMemory(to: SIMD4<Float>.self)
                        for (i, light) in d.lights.enumerated() where i < 8 {
                            p[i] = SIMD4(light.position.x, light.position.y, light.radius, light.intensity)
                            c[i] = SIMD4(light.color.x, light.color.y, light.color.z, 0)
                        }
                    }
                }
                uniforms.lightPositions = positions
                uniforms.lightColors = colors
                encoder.setVertexBufferOffset(d.offset * vStride, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                let contour = r141ReferenceContourIndices[d.id]
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: contour?.count ?? resources.indexCount,
                                              indexType: .uint32, indexBuffer: contour?.buffer ?? resources.indexBuffer, indexBufferOffset: 0)
            }
            drew = true
        }

        // Composite selection masks inside the SAME single mainPass!
        if !preparedMasks.isEmpty {
            encoder.setRenderPipelineState(edrTarget ? (useMS ? selectionCompositeEDR4x : selectionCompositeEDR)
                                                     : (useMS ? selectionCompositeSDR4x : selectionCompositeSDR))
            var compositeUniforms = uniforms
            compositeUniforms.makeNeutral()
            for mask in preparedMasks {
                encoder.setScissorRect(mask.destinationScissor)
                compositeUniforms.color = mask.color
                compositeUniforms.patternA = mask.sampleTransform
                encoder.setVertexBytes(&compositeUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentBytes(&compositeUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentTexture(mask.texture, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            encoder.setScissorRect(MTLScissorRect(x: 0, y: 0, width: texture.width, height: texture.height))
        }

        // Draw connections and window glows inside the SAME single mainPass using lightweight flatEffect PSOs!
        if (!lineRanges.isEmpty || !spotRanges.isEmpty), let buf = arenaBuffer {
            encoder.setRenderPipelineState(edrTarget ? (useMS ? flatEffectEDR4x : flatEffectEDR)
                                                     : (useMS ? flatEffectSDR4x : flatEffectSDR))
            encoder.setVertexBuffer(buf, offset: 0, index: 0)
            uniforms.makeNeutral()
            for r in lineRanges {
                uniforms.color = r.a
                uniforms.colorB = r.b
                encoder.setVertexBufferOffset(connectionBase + r.start * vStride, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                drew = true
            }
            if !spotRanges.isEmpty {
                uniforms.material = SIMD4(1, 0, 1, 1)
                for r in spotRanges {
                    uniforms.color = r.color
                    uniforms.colorB = r.color
                    encoder.setVertexBufferOffset(glowBase + r.start * vStride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                    drew = true
                }
            }
        }

        encoder.endEncoding()
        let presentsDrawable = present != nil
        commands.addCompletedHandler { [weak self] buffer in
            self?.inFlightSemaphore.signal()
            self?.recordGPUCompletion(buffer.gpuEndTime - buffer.gpuStartTime,
                                      onscreen: presentsDrawable && buffer.status == .completed)
        }
        if let present {
            if let meter = presentationMetrics {
                meter.recordSubmission()
                present.addPresentedHandler { drawable in
                    meter.recordPresented(time: drawable.presentedTime)
                }
            }
            commands.present(present)
        }
        let clearsEmptyFrame = balloons.isEmpty && connections.isEmpty && glows.isEmpty
        if present == nil && pipelineObservationEnabled { pipelineOffscreenCompletion = nil }
        commands.commit()
        committed = true
        if present == nil {
            commands.waitUntilCompleted()
            if pipelineObservationEnabled {
                pipelineOffscreenCompletion = (CACurrentMediaTime(), (drew || clearsEmptyFrame) && commands.status == .completed)
            }
            recordGPUCompletion(commands.gpuEndTime - commands.gpuStartTime, onscreen: false)
        }
        return drew || (clearsEmptyFrame && (present != nil || commands.status == .completed))
    }

    private func selectionMaskTextures(ringSlot: Int, maskIndex: Int, width: Int, height: Int, sampleCount: Int) -> SelectionMaskTextures? {
        while selectionMasksBySlot[ringSlot].count <= maskIndex { selectionMasksBySlot[ringSlot].append(nil) }
        if let existing = selectionMasksBySlot[ringSlot][maskIndex], existing.width == width, existing.height == height,
           existing.sampleCount == sampleCount { return existing }
        let resolveDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                                                                           width: width, height: height, mipmapped: false)
        resolveDescriptor.usage = [.renderTarget, .shaderRead]
        resolveDescriptor.storageMode = .private
        guard let resolve = device.makeTexture(descriptor: resolveDescriptor) else { return nil }
        var multisample: MTLTexture?
        if sampleCount > 1 {
            let descriptor = MTLTextureDescriptor()
            descriptor.textureType = .type2DMultisample
            descriptor.pixelFormat = .rgba8Unorm
            descriptor.width = width
            descriptor.height = height
            descriptor.sampleCount = sampleCount
            descriptor.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
            descriptor.usage = [.renderTarget]
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            multisample = texture
        }
        let textures = SelectionMaskTextures(resolve: resolve, multisample: multisample,
                                             width: width, height: height, sampleCount: sampleCount)
        selectionMasksBySlot[ringSlot][maskIndex] = textures
        return textures
    }

    private func multisampleTexture(matching resolveTarget: MTLTexture, sampleCount: Int) -> MTLTexture? {
        let key = MultisampleKey(width: resolveTarget.width, height: resolveTarget.height,
                                 format: resolveTarget.pixelFormat, sampleCount: sampleCount)
        if let existing = multisampleCache[key] {
            return existing
        }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DMultisample
        descriptor.pixelFormat = resolveTarget.pixelFormat
        descriptor.width = resolveTarget.width
        descriptor.height = resolveTarget.height
        descriptor.sampleCount = sampleCount
        descriptor.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
        descriptor.usage = [.renderTarget]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        if multisampleCache.count >= 8 { multisampleCache.removeAll(keepingCapacity: true) }
        multisampleCache[key] = texture
        return texture
    }
}


/// Match the existing owned renderer's gradient-coherence normal for the
/// unsubdivided reference mesh. Only normals change; positions, UVs, distances
/// and the physical boundary retain the accepted snapshot values.
private func r141ApplyCoherentReferenceNormals(to vertices: inout [BalloonMeshBuffers.Vertex],
                                              triangles: [[Int]], boundary: [SIMD2<Float>],
                                              loopSizes: [Int]) {
    let positions = vertices.map { Vector2(x: Double($0.position.x), y: Double($0.position.y)) }
    // Material boundaryDistance remains untouched for opacity/UV mapping.
    // The lighting direction must follow this frame's actual surface, rather
    // than an authored distance field carried through a folded reference grid.
    let distance = r141CurrentReferenceDistances(positions: positions, boundary: boundary, loopSizes: loopSizes)
    r141ApplyCoherentNormals(to: &vertices, positions: positions, triangles: triangles, distance: distance)
}

private func r141ApplyCoherentNormals(to vertices: inout [BalloonMeshBuffers.Vertex], positions: [Vector2],
                                      triangles: [[Int]], distance: [Double]) {
    var sum = [Vector2](repeating: .zero, count: positions.count)
    var magnitude = [Double](repeating: 0, count: positions.count)
    for t in triangles {
        let a = t[0], b = t[1], c = t[2]
        let e1 = positions[b] - positions[a], e2 = positions[c] - positions[a]
        let det = e1.cross(e2)
        guard abs(det) >= 1e-12 else { continue }
        let d1 = distance[b] - distance[a]
        let d2 = distance[c] - distance[a]
        let weight = abs(det) * 0.5
        let contribution = Vector2(x: (d1 * e2.y - d2 * e1.y) / det * weight,
                                   y: (d2 * e1.x - d1 * e2.x) / det * weight)
        for i in t { sum[i] += contribution; magnitude[i] += contribution.length }
    }
    for i in vertices.indices {
        vertices[i].inPlaneNormal = magnitude[i] > 0
            ? SIMD2(Float(-sum[i].x / magnitude[i]), Float(-sum[i].y / magnitude[i]))
            : .zero
    }
}

/// Signed distance to the current ordered material loops, for reference
/// lighting only. Boundary slots stay exactly zero; all other attributes and
/// the World geometry retain their existing values. Winding includes holes.
private func r141CurrentReferenceDistances(positions: [Vector2], boundary: [SIMD2<Float>],
                                           loopSizes: [Int]) -> [Double] {
    let points = boundary.map { Vector2(x: Double($0.x), y: Double($0.y)) }
    var edges: [(a: Vector2, e: Vector2, lengthSquared: Double)] = []
    edges.reserveCapacity(points.count)
    var start = 0
    for count in loopSizes {
        for j in 0..<count {
            let a = points[start + j], b = points[start + (j + 1) % count]
            let e = b - a
            edges.append((a, e, e.x * e.x + e.y * e.y))
        }
        start += count
    }
    var distances = [Double](repeating: 0, count: positions.count)
    // Same values as the all-edge loop below, without testing every edge for every vertex.
    if let index = R141ReferenceEdgeIndex(edges: edges, positions: positions, from: points.count) {
        index.signedDistances(positions, from: points.count, into: &distances)
        return distances
    }
    for i in points.count..<positions.count {
        let p = positions[i]
        var minimumSquared = Double.infinity, winding = 0
        for edge in edges {
            let delta = p - edge.a
            let t = edge.lengthSquared > 0
                ? min(1, max(0, (delta.x * edge.e.x + delta.y * edge.e.y) / edge.lengthSquared)) : 0
            let residual = delta - edge.e * t
            minimumSquared = min(minimumSquared, residual.x * residual.x + residual.y * residual.y)
            let bY = edge.a.y + edge.e.y, side = edge.e.cross(delta)
            if edge.a.y <= p.y && bY > p.y && side > 0 { winding += 1 }
            if edge.a.y > p.y && bY <= p.y && side < 0 { winding -= 1 }
        }
        distances[i] = minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)
    }
    return distances
}

/// Exact acceleration of the all-edge signed distance in `r141CurrentReferenceDistances`
/// (render main thread, every balloon, every frame). Per edge it evaluates the same
/// IEEE operations in the same order as the all-edge loop, so each tested value is
/// bit-identical. Only edges that cannot change the result are not tested:
/// - Winding: an edge contributes only if `min(a.y, bY) <= p.y < max(a.y, bY)`. Edges are
///   registered in every y bucket their span touches (monotone bucket index), so the
///   query bucket holds every contributing edge. The integer sum is order-free. In a grid
///   cell whose box meets no grown edge box, the segment between two cell vertices crosses
///   no edge, so they have the same winding number; each contributing edge is then at least
///   `margin` away from the vertex, far beyond the rounding of its side test, so every
///   computed count is that number and the cell counts it once, at `q`.
/// - Distance: vertices are grouped in small grid cells. For each cell, the exact nearest
///   edge of one vertex `q` (bounding-volume tree over runs of consecutive edges) bounds
///   every cell vertex `p`: its nearest distance is at most `d(q) + |p - q|`. Only edges whose
///   box comes within that reach of the cell box (plus margins) are candidates, and each
///   vertex tests a candidate only if its own box is within `sqrt(best) + margin`.
///   Boxes are grown by `margin`, about 1e5 times the rounding error of one edge
///   evaluation, so every skipped edge would evaluate above the final minimum; `min` over
///   the tested edges is the same Double as over all edges (order-free: no NaN, no -0).
/// `init` returns nil (the caller keeps the all-edge loop) for small or non-finite input.
private struct R141ReferenceEdgeIndex {
    private struct Edge { var ax, ay, ex, ey, lengthSquared, by: Double }
    private struct Node { var minX, minY, maxX, maxY: Double; var left, right, low, high: Int }
    private let edges: [Edge]
    /// Per-edge box grown by `margin`: (minX, minY, maxX, maxY). SIMD4 rather than a struct of
    /// four Doubles: the per-vertex candidate scan reads one box per candidate.
    private let boxes: [SIMD4<Double>]
    private let nodes: [Node]
    // y buckets for the winding test (CSR layout).
    private let bucketLow: Double, bucketHigh: Double, bucketScale: Double, bucketCount: Int
    private let bucketStart: [Int], bucketEdges: [Int]
    private let margin: Double
    private static let leafSize = 12
    /// Target number of vertices per grid cell.
    private static let verticesPerCell = 12.0

    init?(edges source: [(a: Vector2, e: Vector2, lengthSquared: Double)], positions: [Vector2], from first: Int) {
        let count = source.count
        guard count >= 32, first < positions.count else { return nil }
        var edges = [Edge]()
        edges.reserveCapacity(count)
        var largest = 1.0, finite = true
        for edge in source {
            let bY = edge.a.y + edge.e.y, bX = edge.a.x + edge.e.x
            edges.append(Edge(ax: edge.a.x, ay: edge.a.y, ex: edge.e.x, ey: edge.e.y,
                              lengthSquared: edge.lengthSquared, by: bY))
            if !(edge.a.x.isFinite && edge.a.y.isFinite && edge.e.x.isFinite && edge.e.y.isFinite
                 && edge.lengthSquared.isFinite && bX.isFinite && bY.isFinite) { finite = false }
            largest = max(largest, abs(edge.a.x), abs(edge.a.y), abs(edge.e.x), abs(edge.e.y), abs(bX), abs(bY))
        }
        for i in first..<positions.count {
            let p = positions[i]
            if !p.x.isFinite || !p.y.isFinite { finite = false }
            largest = max(largest, abs(p.x), abs(p.y))
        }
        guard finite, largest < 1e12 else { return nil }
        self.edges = edges
        let margin = 1e-9 * largest
        self.margin = margin
        boxes = edges.map { edge in
            let bX = edge.ax + edge.ex
            return SIMD4(min(edge.ax, bX) - margin, min(edge.ay, edge.by) - margin,
                         max(edge.ax, bX) + margin, max(edge.ay, edge.by) + margin)
        }

        // Winding buckets over the edges' y spans.
        var low = Double.infinity, high = -Double.infinity
        for edge in edges { low = min(low, edge.ay, edge.by); high = max(high, edge.ay, edge.by) }
        let buckets = max(8, min(256, count / 4))
        let scale = high > low ? Double(buckets) / (high - low) : 0
        bucketLow = low; bucketHigh = high; bucketCount = buckets; bucketScale = scale
        func bucket(_ y: Double) -> Int {
            min(buckets - 1, max(0, Int(((y - low) * scale).rounded(.down))))
        }
        var start = [Int](repeating: 0, count: buckets + 1)
        if scale > 0 {
            for edge in edges where edge.ay != edge.by {
                for b in bucket(min(edge.ay, edge.by))...bucket(max(edge.ay, edge.by)) { start[b + 1] += 1 }
            }
        }
        for b in 0..<buckets { start[b + 1] += start[b] }
        var fill = start, flat = [Int](repeating: 0, count: start[buckets])
        if scale > 0 {
            for (k, edge) in edges.enumerated() where edge.ay != edge.by {
                for b in bucket(min(edge.ay, edge.by))...bucket(max(edge.ay, edge.by)) { flat[fill[b]] = k; fill[b] += 1 }
            }
        }
        bucketStart = start; bucketEdges = flat

        // Tree over consecutive boundary edges (each loop is a connected chain).
        var nodes = [Node]()
        nodes.reserveCapacity(2 * (count / Self.leafSize + 1))
        @discardableResult
        func build(_ lo: Int, _ hi: Int) -> Int {
            var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity
            for k in lo..<hi {
                let edge = edges[k], bX = edge.ax + edge.ex
                x0 = min(x0, edge.ax, bX); x1 = max(x1, edge.ax, bX)
                y0 = min(y0, edge.ay, edge.by); y1 = max(y1, edge.ay, edge.by)
            }
            let node = nodes.count
            nodes.append(Node(minX: x0 - margin, minY: y0 - margin, maxX: x1 + margin, maxY: y1 + margin,
                              left: -1, right: -1, low: lo, high: hi))
            if hi - lo > Self.leafSize {
                let mid = (lo + hi) / 2
                let l = build(lo, mid), r = build(mid, hi)
                nodes[node].left = l; nodes[node].right = r
            }
            return node
        }
        build(0, count)
        self.nodes = nodes
    }

    /// Writes the all-edge loop's `minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)`
    /// for `positions[first...]`.
    func signedDistances(_ positions: [Vector2], from first: Int, into distances: inout [Double]) {
        let count = positions.count - first
        // Grid cells over the queried vertices (counting sort; serpentine cell order keeps
        // consecutive cells adjacent, so the previous cell's nearest edge is a good seed).
        var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity
        for i in first..<positions.count {
            let p = positions[i]
            x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y)
        }
        let width = max(x1 - x0, 1e-12), height = max(y1 - y0, 1e-12)
        let side = max((width * height * Self.verticesPerCell / Double(count)).squareRoot(), 1e-12)
        let gx = max(1, min(256, Int((width / side).rounded(.up))))
        let gy = max(1, min(256, Int((height / side).rounded(.up))))
        let sx = Double(gx) / width, sy = Double(gy) / height
        var cellOf = [Int](repeating: 0, count: count)
        var cellStart = [Int](repeating: 0, count: gx * gy + 1)
        for k in 0..<count {
            let p = positions[first + k]
            let cx = min(gx - 1, max(0, Int((p.x - x0) * sx))), cy = min(gy - 1, max(0, Int((p.y - y0) * sy)))
            let cell = cy * gx + (cy & 1 == 0 ? cx : gx - 1 - cx)
            cellOf[k] = cell; cellStart[cell + 1] += 1
        }
        for c in 0..<(gx * gy) { cellStart[c + 1] += cellStart[c] }
        var fill = cellStart, order = [Int](repeating: 0, count: count)
        for k in 0..<count { order[fill[cellOf[k]]] = first + k; fill[cellOf[k]] += 1 }
        var stackStore = [Int](repeating: 0, count: nodes.count + 1)
        var candidateStore = [Int](repeating: 0, count: edges.count)
        let margin = self.margin
        edges.withUnsafeBufferPointer { edges in
        boxes.withUnsafeBufferPointer { boxes in
        nodes.withUnsafeBufferPointer { nodes in
        bucketStart.withUnsafeBufferPointer { bucketStart in
        bucketEdges.withUnsafeBufferPointer { bucketEdges in
        positions.withUnsafeBufferPointer { positions in
        distances.withUnsafeMutableBufferPointer { distances in
        order.withUnsafeBufferPointer { order in
        cellStart.withUnsafeBufferPointer { cellStart in
        stackStore.withUnsafeMutableBufferPointer { stack in
        candidateStore.withUnsafeMutableBufferPointer { candidates in
            // Same operations as `p - edge.a`, the clamped `t`, `delta - edge.e * t` and the
            // squared length in the all-edge loop.
            @inline(__always) func evaluate(_ k: Int, _ px: Double, _ py: Double) -> Double {
                let edge = edges[k]
                let dx = px - edge.ax, dy = py - edge.ay
                let t = edge.lengthSquared > 0
                    ? min(1, max(0, (dx * edge.ex + dy * edge.ey) / edge.lengthSquared)) : 0
                let rx = dx - edge.ex * t, ry = dy - edge.ey * t
                return rx * rx + ry * ry
            }
            var seed = -1
            for c in 0..<(gx * gy) where cellStart[c] < cellStart[c + 1] {
                let cellVertices = cellStart[c]..<cellStart[c + 1]
                // Box of the cell's vertices; `q` is the vertex nearest its centre.
                var bx0 = Double.infinity, by0 = Double.infinity, bx1 = -Double.infinity, by1 = -Double.infinity
                for j in cellVertices {
                    let p = positions[order[j]]
                    bx0 = min(bx0, p.x); bx1 = max(bx1, p.x); by0 = min(by0, p.y); by1 = max(by1, p.y)
                }
                let mx = (bx0 + bx1) * 0.5, my = (by0 + by1) * 0.5
                var q = order[cellVertices.lowerBound], nearest = Double.infinity
                for j in cellVertices {
                    let p = positions[order[j]]
                    let d = (p.x - mx) * (p.x - mx) + (p.y - my) * (p.y - my)
                    if d < nearest { nearest = d; q = order[j] }
                }
                let qx = positions[q].x, qy = positions[q].y
                var spread = 0.0
                for j in cellVertices {
                    let p = positions[order[j]]
                    spread = max(spread, ((p.x - qx) * (p.x - qx) + (p.y - qy) * (p.y - qy)).squareRoot())
                }
                // Exact nearest edge of q, seeded with the previous cell's.
                var qBest = Double.infinity, qBound = Double.infinity, qEdge = -1
                if seed >= 0 {
                    qBest = evaluate(seed, qx, qy); qEdge = seed
                    let reach = qBest.squareRoot() + margin
                    qBound = reach * reach
                }
                var top = 1
                stack[0] = 0
                while top > 0 {
                    top -= 1
                    let node = nodes[stack[top]]
                    let ux = max(max(node.minX - qx, 0), qx - node.maxX), uy = max(max(node.minY - qy, 0), qy - node.maxY)
                    if ux * ux + uy * uy > qBound { continue }
                    if node.left >= 0 {
                        stack[top] = node.right; stack[top + 1] = node.left
                        top += 2
                        continue
                    }
                    for k in node.low..<node.high {
                        let value = evaluate(k, qx, qy)
                        if value < qBest {
                            qBest = value; qEdge = k
                            let reach = value.squareRoot() + margin
                            qBound = reach * reach
                        }
                    }
                }
                seed = qEdge
                // Candidates: every edge whose box is within the reach of the cell box; the cell is
                // clear when none of them meets the cell box (the others are farther away).
                let cellReach = qBest.squareRoot() + spread + 2 * margin
                let cellBound = cellReach * cellReach
                var candidateCount = 0
                var clear = true
                top = 1
                stack[0] = 0
                while top > 0 {
                    top -= 1
                    let node = nodes[stack[top]]
                    let ux = max(max(node.minX - bx1, 0), bx0 - node.maxX), uy = max(max(node.minY - by1, 0), by0 - node.maxY)
                    if ux * ux + uy * uy > cellBound { continue }
                    if node.left >= 0 {
                        stack[top] = node.right; stack[top + 1] = node.left
                        top += 2
                        continue
                    }
                    for k in node.low..<node.high {
                        let box = boxes[k]
                        let ux = max(max(box.x - bx1, 0), bx0 - box.z), uy = max(max(box.y - by1, 0), by0 - box.w)
                        let reach = ux * ux + uy * uy
                        if reach <= cellBound {
                            candidates[candidateCount] = k; candidateCount += 1
                            if reach == 0 { clear = false }
                        }
                    }
                }
                // Winding number of one vertex; in a clear cell (no grown edge box meets the cell
                // box) every cell vertex has the winding number of `q`.
                @inline(__always) func windingNumber(_ px: Double, _ py: Double) -> Int {
                    var winding = 0
                    if bucketScale > 0, py >= bucketLow, py < bucketHigh {
                        let b = min(bucketCount - 1, max(0, Int(((py - bucketLow) * bucketScale).rounded(.down))))
                        for e in bucketStart[b]..<bucketStart[b + 1] {
                            let edge = edges[bucketEdges[e]]
                            // Same operations as `p - edge.a`, `edge.a.y + edge.e.y` and `edge.e.cross(delta)`.
                            let dx = px - edge.ax, dy = py - edge.ay
                            let side = edge.ex * dy - edge.ey * dx
                            let up = edge.ay <= py && edge.by > py && side > 0
                            let down = edge.ay > py && edge.by <= py && side < 0
                            winding += (up ? 1 : 0) - (down ? 1 : 0)
                        }
                    }
                    return winding
                }
                let cellWinding = clear ? windingNumber(qx, qy) : 0
                var previous = qEdge
                for j in cellVertices {
                    let i = order[j]
                    let px = positions[i].x, py = positions[i].y
                    let winding = clear ? cellWinding : windingNumber(px, py)
                    // Evaluating the previous vertex's nearest edge first only tightens the bound early.
                    var minimumSquared = Double.infinity, bound = Double.infinity, best = previous
                    if previous >= 0 {
                        minimumSquared = evaluate(previous, px, py)
                        let reach = minimumSquared.squareRoot() + margin
                        bound = reach * reach
                    }
                    for e in 0..<candidateCount {
                        let k = candidates[e]
                        let box = boxes[k]
                        let ux = max(max(box.x - px, 0), px - box.z), uy = max(max(box.y - py, 0), py - box.w)
                        if ux * ux + uy * uy > bound { continue }
                        let value = evaluate(k, px, py)
                        if value < minimumSquared {   // `min(minimumSquared, value)`
                            minimumSquared = value; best = k
                            let reach = value.squareRoot() + margin
                            bound = reach * reach
                        }
                    }
                    previous = best
                    distances[i] = minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)
                }
            }
        }}}}}}}}}}}
    }
}

