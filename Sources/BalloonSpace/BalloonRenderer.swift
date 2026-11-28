#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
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
    #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
    var r141OwnedGeometry: [BalloonID: R141OwnedRenderGeometry] = [:]
    private var r141ReferenceContourIndices: [BalloonID: (buffer: MTLBuffer, count: Int)] = [:]
    #endif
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
        /// 花纹色：玛瑙用`tint0`（纹路色）；彩云三个都用。a未使用。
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

    private var selectedHoleAtlases: [String: SelectedHoleRegisteredAtlas] = [:]
    private(set) var selectedHoleRenderFailure: String?
    #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS
    struct SelectedHoleSubmission {
        let id: BalloonID
        let vertices: [BalloonMeshBuffers.Vertex], indices: [UInt32]
        let visualLoops: [[Int]], outlineVertices: [SIMD2<Float>]
        let inputDigest: String, visualDigest: String, worldCertificate: String, uvCertificate: String
        let vertexOffset: Int, vertexStride: Int
    }
    private(set) var selectedHoleSubmissions: [SelectedHoleSubmission] = []
    private(set) var selectedHoleCommandStatus: Int?
    var selectedHoleTestFailVertexAllocation = false
    var selectedHoleTestFailMaskAllocation = false
    #endif
    /// Explicit authenticated registration. Ordinary register(asset:) cannot invent this authority.
    @discardableResult
    func registerSelectedHole(prepared: PreparedApprovedHoleGeometry) throws -> BalloonMeshAsset {
        let registration = try SelectedHoleRegisteredAtlas(prepared: prepared)
        try registerSelectedHole(asset: registration.asset, prepared: prepared)
        return registration.asset
    }
    func registerSelectedHole(asset: BalloonMeshAsset, prepared: PreparedApprovedHoleGeometry) throws {
        let registration = try SelectedHoleRegisteredAtlas(asset: asset, prepared: prepared)
        register(asset: asset)
        guard assets[asset.shape] == asset, shapes[asset.shape] != nil else { throw SelectedHoleFinalRenderGeometry.Failure.allocation }
        selectedHoleAtlases[asset.shape] = registration
    }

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
    private var r141OpticalPipeline: MTLComputePipelineState?
    private var r141OpticalNormalizePipeline: MTLComputePipelineState?
    private var r141OpticalFallback: MTLTexture?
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
    private var selectionMasks: [SelectionMaskTextures?] = []
    /// 抗锯齿采样数：1＝旧行为（关闭，逐位不变，供回归对照）、4＝默认（1.1.0新default）。
    /// 只支持这两个值，其余取值按最接近的一档处理。
    static var antialiasSampleCount: Int = 4
    /// 4×MSAA的中间纹理（离屏也好、`CAMetalLayer`的drawable也好，最终都要`resolve`回调用方给的
    /// 单采样纹理）：尺寸或像素格式变化时重建，避免每帧都新分配一块显存。
    private var multisampleTexture: MTLTexture?
    private var multisampleKey: (Int, Int, MTLPixelFormat)?
    /// 每形状的索引缓冲与细分网格（资产注册时建一次）。
    private var shapes: [String: ShapeResources] = [:]
    /// 每形状的资产（供`BalloonMeshBuffers.build`用）。
    private var assets: [String: BalloonMeshAsset] = [:]
    /// 复用的顶点暂存与GPU缓冲（每帧重写，避免每帧分配）。
    private var scratch: [BalloonMeshBuffers.Vertex] = []
    private var vertexBuffers: [MTLBuffer] = []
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
    private var bufferIndex = 0
    /// 上一帧的GPU耗时（秒），供性能记录用。
    private(set) var lastGPUSeconds: Double = 0
    private let pipelineObservationEnabled = ProcessInfo.processInfo.environment["BALLOON_R141_PIPELINE_OBSERVATION"] == "1"
    private(set) var pipelineOffscreenCompletion: (hostTime: Double, success: Bool)?

    /// 细分级别（决策65：一到两级）。
    var subdivisionLevel = 2
    /// 轮廓预平滑的遍数与权重（决策72：去掉颈根带末端的折角；插值样条本身穿过折角点，去不掉）。
    var smoothingPasses = 2
    var smoothingWeight: Float = 0.35

    static let shaderSource = R141ContinuousOptics.shader + "\n" + """
    #include <metal_stdlib>
    using namespace metal;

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
        float4 tint0;          // 花纹色1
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
                                    texture2d<float> liquidRegions [[texture(1)]],
                                    texture2d<float, access::read> opticalField [[texture(3)]]) {
        // 面内法向由顶点属性插值而来（决策136）：它是 -∇boundaryDistance，
        // 外圈朝外、孔洞内圈朝内都对；片元里用dfdx现算会逐三角形常量化，表面出现三角面片感。
        // 花纹（决策162）：在**材料坐标系**里把体色换掉。`uv`是资产参考三角化的包围盒归一化坐标、
        // 逐顶点固定不变，所以纹路是「画在橡胶上」的，随形变被动拉伸，不需要任何额外状态。
        float3 base = in.tintRGB;
        bool continuousOptics = u.opticalFrame.z > 0.0;
        R141OpticalSample optical;
        optical.normal=float3(0,0,1); optical.cn=clamp(in.boundary,0.0,1.0);
        optical.lambda=max(in.lambdaForInk,1.0);
        if(continuousOptics) optical=r141SampleOpticalField(opticalField,in.worldPosition,u.opticalGrid,u.opticalFrame);
        float opticalStretch=smoothstep(1.35,3.0,optical.lambda);
        float opticalCenterness=pow(optical.cn,0.45);
        float patFade=continuousOptics ? clamp(1.0-0.35*(optical.lambda-1.0)/4.0,0.45,1.0) : in.patFade;
        // **弧面映射**（决策167，需求方2026-09-17「花纹仅仅是平面平铺，与真实世界中看到的弧面不一致」）。
        // `uv`是材料坐标系里的**平摊**坐标，直接拿它采样等于把花纹印在一张平纸上再剪成气球的形状；
        // 真实气球是鼓起来的曲面，正交投影下画在曲面上的花纹**在轮廓附近会被压缩**。
        //
        // 伪法线的z正好是「视线与表面法线夹角」的余弦：中心处1（正对观察者）、轮廓处0（掠射）。
        // 于是「曲面弧长 ÷ 投影半径」= θ/sin(θ)，θ = acos(nz)。把采样点沿「离开uv中心」的方向
        // 按这个比例**拉开**，采样就落在等弧长的位置上，画出来才像贴在球面上。
        // 中心处比例为1（不动），轮廓处为π/2≈1.571（拉开五成半），中间连续。
        //
        // **花纹与图案共用这一份**（决策178）：需求方明确要求图案也走同一套弧面映射，
        // 而两者都在材料坐标系里定义，算一次就够。
        float cnShared = optical.cn;
        float nzShared = smoothstep(0.0, 1.0, sqrt(clamp(pow(cnShared, 0.45), 0.0, 1.0)));
        float sinShared = sqrt(max(1.0 - nzShared * nzShared, 0.0));
        // θ/sin(θ)在θ→0时的极限是1，但直接算是0/0，要显式挡住
        float stretchShared = sinShared < 1e-3 ? 1.0 : acos(nzShared) / sinShared;
        float2 puv = u.patternC.xy + (in.uvPattern - u.patternC.xy)
                   * mix(1.0, stretchShared, clamp(u.patternC.z, 0.0, 1.0));
        int patternKind = int(u.patternB.w + 0.5);
        if (patternKind > 0) {
            // `uv`是材料坐标系里的**平摊**坐标，直接拿它采样等于把花纹印在一张平纸上再剪成气球的形状；
            // 真实气球是鼓起来的曲面，正交投影下画在曲面上的花纹**在轮廓附近会被压缩**。
            //
            // 伪法线的z正好是「视线与表面法线夹角」的余弦：中心处1（正对观察者）、轮廓处0（掠射）。
            // 于是「曲面弧长 ÷ 投影半径」= θ/sin(θ)，θ = acos(nz)。把采样点沿「离开uv中心」的方向
            // 按这个比例**拉开**，采样就落在等弧长的位置上，画出来才像贴在球面上。
            // 中心处比例为1（不动），轮廓处为π/2≈1.571（拉开五成半），中间连续。
            float m = pMarble(puv, u.patternB.xy, u.patternA.xy,
                              u.patternA.z, u.patternA.w, u.patternB.z);
            // 玛瑙与彩云走**同一条**三段色带，三个色由Swift侧按不同规则推出来：
            // 玛瑙取「同色系更深、本色、接近白」，彩云取三个色相不同的兄弟色。
            // 实物照片里两者的纹路几何一样（同一道浸胶工艺），差别只在用了几种颜色的乳胶。
            float3 lo = mix(u.tint0.rgb, u.tint1.rgb, smoothstep(0.0, 0.58, m));
            float3 veined = mix(lo, u.tint2.rgb, smoothstep(0.42, 1.0, m));
            base = mix(base, veined, patFade);
        }
        // 掺白（决策162）：哑光与珠光的粉体与云母有遮盖力，把纯色抬亮抬灰。
        // 不做这一步，哑光出来像「暗的塑料」而不是「哑光乳胶」。
        float3 lightAdd=in.lightAdd;
        if(continuousOptics) {
            lightAdd=float3(0.0);
            int lightCount=int(u.centerAndLights.z); float lightGain=u.centerAndLights.w;
            if(lightCount>0 && lightGain>0.0) {
                float2 outward=in.worldPosition-u.centerAndLights.xy;
                outward/=max(length(outward),1e-5);
                for(int i=0;i<lightCount && i<8;++i) {
                    float4 light=u.lightPositions[i];
                    float2 toLight=light.xy-in.worldPosition;
                    float distance=max(length(toLight),1e-5),radius=max(light.z,1e-4);
                    float falloff=1.0/(1.0+(distance/radius)*(distance/radius));
                    float facing=max(dot(outward,toLight/distance),0.0);
                    float rim=mix(1.0,0.35,opticalCenterness);
                    lightAdd+=u.lightColors[i].rgb*(falloff*facing*rim*light.w*lightGain);
                }
            }
        }
        base = min(mix(base, float3(1.0), clamp(u.surfaceB.z, 0.0, 1.0)) + lightAdd, float3(1.0));

        // **图案墨层**（需求1下半，决策178）。合成顺序按**工艺顺序**：
        // 体色 → 花纹换体色 → 掺白 → 邻球散射光 → **图案** → 镜面高光与轮廓光。
        // 高光必须在图案**之后**：印刷的墨在球皮表面之下，所以「哑光玛瑙球上印一只白兔子，
        // 兔子上仍然有那道宽而暗的高光」。反过来放，图案会像贴在高光上的一张纸。
        //
        // **一次draw、这里循环采样**，不逐图一次draw call：气球本身是半透明的，
        // 第二次用同一份几何再画一遍会把已经合成好的球当背景再混一次，
        // 图案的alpha就乘在了球皮的alpha上（观感是「图案透出后面的桌面」），
        // 而且第二遍拿不到第一遍的高光。
        int overlayCount = int(u.overlayInfo.x + 0.5);
        float inkCoverage = u.overlayInfo.y;
        float bboxAspect = u.overlayInfo.z > 1e-6 ? u.overlayInfo.z : 1.0;
        // 墨随拉伸淡出，与花纹同口径（需求方对Q50的定案）
        float inkFade = clamp(1.0 - u.overlayInfo.w * (optical.lambda - 1.0) / 4.0, 0.3, 1.0);
        for (int L = 0; L < 4; ++L) {
            if (L >= overlayCount) break;
            float4 place = u.overlayPlacement[L];
            float4 shape = u.overlayShape[L];
            float halfU = place.z, halfV = shape.x;
            if (halfU <= 0.0 || halfV <= 0.0) continue;
            // 贴片局部坐标：先平移到锚点，再按旋转转回贴片自己的轴。
            // **u方向要乘包围盒宽高比**：uv是包围盒归一化的，u与v的物理尺度不同，
            // 不修正的话一个圆形图案在宽扁形状上会被压成椭圆。
            float2 d = puv - place.xy;
            d.x *= bboxAspect;
            float cs = cos(-place.w), sn = sin(-place.w);
            float2 local = float2(d.x * cs - d.y * sn, d.x * sn + d.y * cs);
            float2 st = float2(local.x / halfU, local.y / halfV) * 0.5 + 0.5;
            if (st.x < 0.0 || st.x > 1.0 || st.y < 0.0 || st.y > 1.0) continue;
            float4 ink = inkTextures.sample(inkSampler, st, uint(shape.y + 0.5));
            if (ink.a <= 0.001) continue;
            // 纹理是预乘的，除回去再按着色模式处理
            float3 inkRGB = ink.rgb / max(ink.a, 1e-4);
            int mode = int(shape.w + 0.5);
            float4 tint = u.overlayTint[L];
            if (mode == 1) {
                inkRGB = mix(inkRGB, inkRGB * tint.rgb, tint.a);      // 乘色：浅处染上色、深处基本不动
            } else if (mode == 2) {
                inkRGB = mix(inkRGB, tint.rgb, tint.a);               // 蒙版：拿alpha当形状，整张换色
            }
            float cover = clamp(ink.a * shape.z * inkCoverage * inkFade, 0.0, 1.0);
            base = mix(base, inkRGB, cover);
        }

        // IF-10：region纹理是按资产腔多边形在材料UV里预生成并最近采样的离散编号，
        // 不把整数region作为顶点varying插值。这样donut跨腔三角与bunny喉道不会误取邻腔液面。
        // alpha提前取出来：水下那一段要用它（水比空气挡光），高光那边原样接着用。
        float a = in.color.a;
        if(continuousOptics) {
            float thickness=1.0/(optical.lambda*optical.lambda);
            float4 tint=mix(u.color,u.colorB,clamp(in.uvPattern.x,0.0,1.0));
            float baseAlpha=clamp(0.18+11.0*thickness,0.20,1.00)*tint.a*u.material.x;
            float centerOpacity=u.material.z+max(u.material.y-u.material.z,0.0)*(1.0-opticalStretch);
            a=baseAlpha*mix(u.material.y,centerOpacity,opticalCenterness);
            a*=mix(1.0,u.material.w,opticalCenterness);
            a=clamp(a,0.0,1.0);
        }
        bool sharedWetPlane = u.liquidOrigins[0].w > 1.5;
        int liquidRegion = sharedWetPlane ? 0 : int(round(liquidRegions.sample(liquidRegionSampler, in.uvPattern).r * 255.0)) - 1;
        if (liquidRegion >= 0 && liquidRegion < 6) {
            float4 liquid = u.liquidOrigins[liquidRegion];
            if (liquid.w > 0.5) {
                float4 surface = u.liquidNormals[liquidRegion];
                float2 normal = normalize(surface.xy);
                float2 tangent = float2(-normal.y, normal.x);
                float wavelength = max(surface.z, 1e-4);
                // **驻波陡度上限**（1.2.1现场问题2：随机高速闪烁）。
                // `SoftBalloon.liquidSurface`对满腔返回level = hMax，`liquidSurfaceWidth`在该高度
                // 找不到跨越交点而返回0，于是`PhysicsWorld.liquidSurfaces`发出的波长落到1 mm下限，
                // 而`surfaceWave`的上限仍是0.25×液深（round约25 mm）。直接代进去，水线的斜率
                // 2πA/λ能到一百多：它在一个像素宽度里上下穿越几十次，出图是一片逐像素花点，
                // 姿态或振幅每帧只动一点点，混叠结果就完全不同，观感正是随机高速闪烁。
                // 真实自由面陡到A/λ ≈ 1/7（Stokes破碎极限）就碎了，不会更陡，按这个比值夹住振幅：
                // 退化波长下振幅自动趋近0、液面回到平的，腔宽量级的正常波长下这一步不生效。
                float amplitude = clamp(liquid.z, -wavelength / 7.0, wavelength / 7.0);
                float phase = 6.2831853 * dot(in.worldPosition - liquid.xy, tangent) / wavelength;
                float d = dot(in.worldPosition - liquid.xy, normal) - amplitude * cos(phase);
                // 液面两侧只化开很小一点（需求方2026-09-19定案：不必大幅化开）。
                // 2 mm是观感取值不是算出来的，按产品里球的典型尺度约两三个像素，
                // 交界看着是一条干净的边而不是一段渐变。不取0只是让这条边有像素级的抗锯齿；
                // 它与闪烁无关：旋转探针在0.2 mm到4 mm之间量到的水线净增翻新像素都是0，
                // 本轮修掉的闪烁来自驻波陡度，不是来自这个过渡带的宽度。
                float submerged = 1.0 - smoothstep(-0.002, 0.002, d);
                // Do not tint the exit lip outside the same physical knot seal.
                // A UV mask cannot express this sub-texel cut reliably.
                if (sharedWetPlane) {
                    if (sharedWetOutletContains(in.worldPosition,wetOutlet)) submerged=0.0;
                } else if (u.liquidSeal.w > 0.0 && liquidRegion == int(round(u.liquidSeal.w))-1) {
                    submerged *= step(0.0, dot(in.worldPosition,u.liquidSeal.xy)+u.liquidSeal.z);
                }
                // **水下不换球皮的颜色，明暗跟着球自己的厚度走**
                // （1.2.1现场问题1，与需求方2026-09-19补充的观感指引；
                //  参考图读数见`data/investigations/liquid-surface-render-fix/user-input/`）。
                //
                // 水不是一层蓝漆。透过装水的球看见的仍是球皮自己的颜色，只是光穿过水的那一段
                // 被按波长吃掉一部分：红吃得最多，蓝最少（Beer-Lambert），于是偏冷、偏暗、更浓。
                // 所以这里按通道给**透射率**再乘到底色上，而不是mix到一个固定的蓝。
                //
                // 关键是**光程取什么**。光程是视线穿过水的长度，也就是该处球体的前后厚度：
                // 水在该高度填满整个截面，所以水下任意一点的光程都等于局部厚度，与它在液面下多深无关。
                // 需求方的参考图是一只装满水平摊的球，根本没有液面高度可言，却仍有完整的径向梯度：
                // 中央厚处最暗最浓、边缘薄处接近球皮本色。按液面以下深度驱动会把梯度方向
                // 固定成平行于液面，那是错的。
                //
                // 厚度用现成的伪法线z：正交投影下椭球的前后厚度正比于cosθ，轮廓处0、中央最大，
                // `nzShared`就是这个余弦（弧面映射已经算过一份，不另算）。
                //
                // 系数由参考图定标：薄处与厚处的球皮本色相同，两处通道值相除即得水的透射率，
                // 实测R为0.470、G为0.711、B为0.843，取负对数得(0.755, 0.341, 0.171)。
                float thickness = clamp(nzShared, 0.0, 1.0);
                float3 transmit = exp(-float3(0.755, 0.341, 0.171) * thickness);
                base *= mix(float3(1.0), transmit, submerged);
                // 水下更不透：空气球后面的桌面看得见，水球看不太见。同样按厚度给，完全不动色相。
                a = mix(a, 1.0, 0.34 * submerged * thickness);
            }
        }

        float3 radialNormal = in.normal;
        if (in.normal.z < 0.0) {
            float centerness = pow(clamp(in.boundary, 0.0, 1.0), 0.45);
            float nz = smoothstep(0.0, 1.0, sqrt(clamp(centerness, 0.0, 1.0)));
            radialNormal = float3(in.normal.xy * sqrt(max(1.0 - nz * nz, 0.0)), nz);
        }
        float3 n = normalize(float3(radialNormal.xy, max(radialNormal.z, 1e-3)));
        if (u.opticalFrame.z > 0.0) {
            n = optical.normal;
        }
        float3 unpressedNormal = n;
        n = r141PressureVisualNormal(n, in.worldPosition, u.pressureVisualHeight);
        float3 l = normalize(in.lightDir);
        // Relative illumination of the SAME displaced height-field normal.
        // Existing base tint has no directional diffuse response; relying only
        // on narrow specular lobes makes genuine relief invisible away from them.
        // Preserve OFF/outside-support exactly, without a radial dark decal.
        if (any(n != unpressedNormal)) {
            float beforeDiffuse = 0.45 + 0.55 * max(dot(unpressedNormal, l), 0.0);
            float afterDiffuse = 0.45 + 0.55 * max(dot(n, l), 0.0);
            base *= afterDiffuse / beforeDiffuse;
        }
        float3 viewDir = float3(0.0, 0.0, 1.0);
        float3 h = normalize(l + viewDir);
        // 双瓣高光，指数与增益都逐材质给（决策162）。
        // 粗糙度上升的物理后果是「更宽**并且**更暗」：只降指数会得到一坨发灰的大亮斑，像塑料。
        float nh = max(dot(n, h), 0.0);
        float spec = pow(nh, max(in.specExpN, 1.0)) * in.specGainN;
        spec += pow(nh, max(in.specExpW, 1.0)) * in.specGainW;
        // 边缘光：掠射处（nz小）更亮，真实气球的轮廓一圈就是这么亮起来的。
        // 哑光也保留它——Fresnel在掠射角升高是所有电介质共有的，粗糙只是把它摊平，不是把它删掉。
        float rim = pow(1.0 - clamp(n.z, 0.0, 1.0), max(in.rimPow, 1.0)) * in.rimGain
                  * max(dot(n, l) * 0.5 + 0.5, 0.0);
        float gain = (spec + rim) * (continuousOptics ? u.extra.x*opticalStretch : in.specular);
        // 色偏（决策162）：珠光是云母片的薄膜干涉，只在掠射处显现且必须很弱——
        // 乳胶球做强彩虹会立刻不像乳胶（那是铝箔球的观感）。用Fresnel当遮罩。
        float3 gainRGB = float3(gain);
        if (in.iridGain > 0.0) {
            float fres = pow(1.0 - clamp(n.z, 0.0, 1.0), 3.0);
            float3 shift = float3(0.5 + 0.5 * cos(6.2831853 * (fres * 1.6 + float3(0.0, 0.33, 0.67))));
            gainRGB = mix(gainRGB, gainRGB * shift * 1.6, clamp(in.iridGain * fres, 0.0, 1.0));
        }
        // 高光是加在已经预乘过的颜色上的加性光：它让球皮更亮，但不改变遮挡关系
        float3 rgb = base * a + gainRGB * (0.35 + 0.65 * a);
        // alpha永远不能超过1（无论SDR还是EDR，预乘alpha的source-over合成都要求这一条）；
        // rgb在EDR渲染目标（rgba16Float，u.patternC.w非0）上不钳到1.0，
        // 让决策124的镜面高光能亮过白色上限（EDR渲染侧待办）——
        // 关掉开关时u.patternC.w恒为0，这一分支不会被走到，输出与改前逐位相同。
        float alphaOut = min(a + gain * 0.35, 1.0);
        if (u.patternC.w > 0.5) {
            return float4(rgb, alphaOut);
        }
        return float4(min(rgb, float3(1.0)), alphaOut);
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
            if R141ContinuousOptics.enabled {
                guard let function = library.makeFunction(name: "r141PrepareOpticalField") else { return nil }
                r141OpticalPipeline = try device.makeComputePipelineState(function: function)
                guard let normalize = library.makeFunction(name: "r141NormalizeOpticalField") else { return nil }
                r141OpticalNormalizePipeline = try device.makeComputePipelineState(function: normalize)
            }
            let fieldPlaceholder = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float,
                width: 1, height: 1, mipmapped: false)
            fieldPlaceholder.usage = .shaderRead
            fieldPlaceholder.storageMode = .shared
            guard let fallback = device.makeTexture(descriptor: fieldPlaceholder) else { return nil }
            var zero: Float = 0
            fallback.replace(region: MTLRegionMake2D(0,0,1,1), mipmapLevel: 0,
                withBytes: &zero, bytesPerRow: MemoryLayout<Float>.stride)
            r141OpticalFallback = fallback
            // 两条管线共用同一份描述符，只在建管线状态前把颜色附件的像素格式换一下（决策184EDR渲染侧待办）。
            // `sampleCount`同理再展开一份4×MSAA变体（1.1.0反馈第9条，见类型顶注）。
            func makePipeline(pixelFormat: MTLPixelFormat, sampleCount: Int) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "balloonVertex")
                descriptor.fragmentFunction = library.makeFunction(name: "balloonFragment")
                descriptor.rasterSampleCount = sampleCount
                let attachment = descriptor.colorAttachments[0]!
                attachment.pixelFormat = pixelFormat
                // 预乘alpha的source-over：片元已经乘好alpha
                attachment.isBlendingEnabled = true
                attachment.rgbBlendOperation = .add
                attachment.alphaBlendOperation = .add
                attachment.sourceRGBBlendFactor = .one
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try device.makeRenderPipelineState(descriptor: descriptor)
            }
            self.pipelineSDR = try makePipeline(pixelFormat: .bgra8Unorm, sampleCount: 1)
            self.pipelineEDR = try makePipeline(pixelFormat: .rgba16Float, sampleCount: 1)
            self.pipelineSDR4x = try makePipeline(pixelFormat: .bgra8Unorm, sampleCount: 4)
            self.pipelineEDR4x = try makePipeline(pixelFormat: .rgba16Float, sampleCount: 4)
            func makeSelectionMaskPipeline(sampleCount: Int) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "balloonVertex")
                descriptor.fragmentFunction = library.makeFunction(name: "balloonFragment")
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
            func makeSelectionCompositePipeline(pixelFormat: MTLPixelFormat, sampleCount: Int) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "selectionCompositeVertex")
                descriptor.fragmentFunction = library.makeFunction(name: "selectionCompositeFragment")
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
            self.selectionMaskPipeline = try makeSelectionMaskPipeline(sampleCount: 1)
            self.selectionMaskPipeline4x = try makeSelectionMaskPipeline(sampleCount: 4)
            self.selectionCompositeSDR = try makeSelectionCompositePipeline(pixelFormat: .bgra8Unorm, sampleCount: 1)
            self.selectionCompositeEDR = try makeSelectionCompositePipeline(pixelFormat: .rgba16Float, sampleCount: 1)
            self.selectionCompositeSDR4x = try makeSelectionCompositePipeline(pixelFormat: .bgra8Unorm, sampleCount: 4)
            self.selectionCompositeEDR4x = try makeSelectionCompositePipeline(pixelFormat: .rgba16Float, sampleCount: 4)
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

    /// 注册资产（`WorldCommand.registerMesh`同时做）：建一次细分网格与索引缓冲。
    func register(asset: BalloonMeshAsset) {
        if let old = selectedHoleAtlases[asset.shape], old.asset != asset {
            selectedHoleAtlases.removeValue(forKey: asset.shape)
        }
        let mesh = BalloonRenderMesh.build(asset: asset, level: subdivisionLevel)
        let bytes = mesh.indices.count * MemoryLayout<UInt32>.stride
        guard bytes > 0, let buffer = device.makeBuffer(bytes: mesh.indices, length: bytes, options: .storageModeShared),
              let regionTexture = liquidRegionTexture(for: asset) else { return }
        shapes[asset.shape] = ShapeResources(mesh: mesh, indexBuffer: buffer, indexCount: mesh.indices.count,
                                              liquidRegionTexture: regionTexture)
        assets[asset.shape] = asset
        // 材料坐标系里的重心，弧面映射要用（决策167）。uv是参考三角化包围盒的归一化坐标，
        // 团块形状的重心在(0.5, 0.5)附近，但bunny这类有长附肢的会偏开，所以老老实实算一遍。
        // 参考包围盒的宽高比：贴片的u方向要按它修正，否则圆形图案在宽扁形状上会被压成椭圆
        var bminX = Double.infinity, bmaxX = -Double.infinity, bminY = Double.infinity, bmaxY = -Double.infinity
        for p in asset.keyframes.standard {
            bminX = Swift.min(bminX, p.x); bmaxX = Swift.max(bmaxX, p.x)
            bminY = Swift.min(bminY, p.y); bmaxY = Swift.max(bmaxY, p.y)
        }
        if bmaxY > bminY { bboxAspects[asset.shape] = Float((bmaxX - bminX) / (bmaxY - bminY)) }
        if !asset.interior.uv.isEmpty {
            var sx = 0.0, sy = 0.0
            for p in asset.interior.uv { sx += p.x; sy += p.y }
            let n = Double(asset.interior.uv.count)
            uvCentres[asset.shape] = SIMD2(Float(sx / n), Float(sy / n))
        }
    }

    var registeredShapes: Set<String> { Set(assets.keys) }
    private func r141OwnedIndexBuffer(_ id: BalloonID) -> MTLBuffer? {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        return r141OwnedGeometry[id]?.indexBuffer ?? r141ReferenceContourIndices[id]?.buffer
        #else
        return nil
        #endif
    }
    private func r141OwnedIndexCount(_ id: BalloonID) -> Int? {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        return r141OwnedGeometry[id]?.indexCount ?? r141ReferenceContourIndices[id]?.count
        #else
        return nil
        #endif
    }

    /// 节能模式「降低速率」附带降级之一：轮廓细分级别由2降到1（`docs/power-saving-design.md`§5，
    /// 决策定案默认关，用户手动开启）。**重建全部已注册资产的网格**——细分是"建一次"的产物
    /// （`register(asset:)`顶注），改`subdivisionLevel`本身不会让已经建好的`ShapeResources`
    /// 跟着变，必须对每个已注册资产重新走一遍`register(asset:)`。
    ///
    /// 先把`assets.values`拍成数组再遍历：`register(asset:)`会写`assets[asset.shape]`，
    /// 边遍历字典边改它的值有触发"字典在被遍历时改动"运行时错误的风险（即使只是覆盖同一个键），
    /// 拍一份快照更安全。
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
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        r141ReferenceContourIndices.removeValue(forKey: snapshot.id)
        if let owned = r141OwnedGeometry[snapshot.id] { return owned.geometry }
        #endif
        var appearanceSnapshot = snapshot
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        // Candidate surface opacity uses Core's smooth optical membrane field.
        // Keep mechanical lambda and the physical boundary untouched.
        if (asset.shape == "donut" || asset.usesNC7OrdinaryExactBoundary),
           snapshot.opticalMembraneStretchPolicyIdentity == OpticalMembraneStretchPolicy.identity,
           let optical = snapshot.opticalMembraneStretchPerVertex,
           optical.count == snapshot.lambdaPerVertex.count,
           optical.allSatisfy({ $0.isFinite && $0 > 0 }) {
            appearanceSnapshot.lambdaPerVertex = optical
        }
        #endif
        var vertices = BalloonMeshBuffers.build(snapshot: appearanceSnapshot, asset: asset, windows: windows, indices: []).vertices
        let physicalBoundary = Array(vertices.prefix(mesh.boundaryCount).map(\.position))
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        // Apply mouth alignment to a render-only position copy. The World
        // snapshot and physicalBoundary remain the exact accepted geometry.
        if asset.shape == "donut", snapshot.loopSizes == [195, 48], vertices.count == 1418 {
            let raw = vertices.map { Vector2(x: Double($0.position.x), y: Double($0.position.y)) }
            let adjusted = R140MouthEdgeRendererAdjustment.positions(shapeName: asset.shape,
                loopSizes: snapshot.loopSizes, drawToLogical: Array(vertices.indices),
                localVertices: vertices.map(\.position), triangles: asset.interior.triangles,
                source: raw)
            for index in vertices.indices {
                vertices[index].position = SIMD2(Float(adjusted[index].x), Float(adjusted[index].y))
            }
        }
        #endif
        if asset.usesNC7OrdinaryExactBoundary {
            #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
            var currentTriangles = asset.interior.triangles
            let addedInteriorSamples = snapshot.liquidSurfaces?.isEmpty == false &&
                ReferenceInteriorSampling.refine(vertices: &vertices, triangles: &currentTriangles, asset: asset)
            let currentAtlasUV = asset.interior.uv + vertices.dropFirst(asset.interior.uv.count).map {
                Vector2(x:Double($0.uv.x),y:Double($0.uv.y))
            }
            // Compute once on the original optical sampling atlas, then carry
            // this field through the existing material sampler to any new mesh.
            r141ApplyCoherentReferenceNormals(to: &vertices, triangles: currentTriangles,
                                               boundary: physicalBoundary, loopSizes: snapshot.loopSizes)
            do {
                if let current = try CurrentContourRenderData.rebuildingIfNeeded(boundary: physicalBoundary,
                    loopSizes: snapshot.loopSizes, atlasVertices: vertices, atlasTriangles: currentTriangles,
                    atlasUV: currentAtlasUV) {
                    vertices = current.renderVertices
                    currentTriangles = current.triangles
                }
                if addedInteriorSamples || currentTriangles != asset.interior.triangles {
                    let indices = currentTriangles.flatMap { $0.map(UInt32.init) }
                    let storage = indices.isEmpty ? [UInt32(0)] : indices
                    guard let buffer = device.makeBuffer(bytes: storage,
                        length: storage.count * MemoryLayout<UInt32>.stride, options: .storageModeShared) else {
                        throw NSError(domain: "R141ReferenceContour", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "Current reference contour index allocation failed"])
                    }
                    r141ReferenceContourIndices[snapshot.id] = (buffer, indices.count)
                }
            } catch {
                NSLog("R141 current reference contour render failed for %@: %@", String(snapshot.id), String(describing: error))
                return PreparedGeometry(vertices: [], physicalBoundary: physicalBoundary,
                    outlineVertices: physicalBoundary, outlineLoopSizes: snapshot.loopSizes,
                    renderFailure: String(describing: error))
            }
            #endif
            precondition(mesh.level == 0 && mesh.inserted.isEmpty,
                         "NC7 ordinary candidate requires an unsubdivided mesh")
            // Same Float boundary as the physical snapshot and BalloonHitTest.
            return PreparedGeometry(vertices: vertices, physicalBoundary: physicalBoundary,
                outlineVertices: physicalBoundary, outlineLoopSizes: snapshot.loopSizes)
        }
        let strengths = Array(vertices.prefix(mesh.boundaryCount).map { min(max(-$0.regionShape, 0), 1) })
        let nozzle = Set(asset.nozzle.vertices)
        let fixed = nozzle.union(snapshot.contactNormals.map(\.vertex))
        mesh.smoothBoundary(&vertices, passes: smoothingPasses, weight: smoothingWeight,
                            skipping: nozzle)
        let activeStrength = DeflatedRenderSmoothing.apply(to: &vertices, from: 0, asset: asset, mesh: mesh,
                                                           physicalBoundary: physicalBoundary, fixed: fixed)
        mesh.appendInserted(to: &vertices)
        let outline = activeStrength > 0
            ? DeflatedRenderSmoothing.orderedOutline(vertices: vertices, from: 0, mesh: mesh,
                                                     physicalBoundary: physicalBoundary, strengths: strengths)
            : (vertices: snapshot.vertices, loopSizes: snapshot.loopSizes)
        return PreparedGeometry(vertices: vertices, physicalBoundary: physicalBoundary,
                                outlineVertices: outline.vertices, outlineLoopSizes: outline.loopSizes)
    }

    /// 光照总强度（0关闭）。由设置注入。
    /// 散射光强度（滑块值0到1）。实际用的是`lightingGain * diffuseGainAtFullSlider`：
    /// 需求方2026-09-16实测0.18是合适的散射强度，因此把滑块0.5映射到0.18（决策132）。
    var lightingGain: Float = 0.5
    /// 设置项`AppSettings.liquidSurfaceVisible`的渲染侧镜像。关掉后即使暂停帧仍持有旧快照也不画水位。
    var liquidSurfaceVisible = true
    /// 滑块打满时的散射增益。滑块0.5 → 0.18。
    static let diffuseGainAtFullSlider: Float = 0.36
    /// 镜面高光强度（滑块值0到1），与散射分开控制（需求方2026-09-16：高光过强且不受光照强度滑块控制）。
    var specularGain: Float = 0.45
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
    func lights(for balloon: BalloonSnapshot, among others: [BalloonSnapshot])
        -> [(position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>)] {
        guard lightingGain > 0, maxLightsPerBalloon > 0 else { return [] }
        var candidates: [(distance: Float, value: (position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>))] = []
        for other in others where other.id != balloon.id {
            let d = simd_distance(other.centroid, balloon.centroid)
            let radius = BalloonRenderer.equivalentRadius(other)
            // 超过三倍半径基本看不出来，先剔掉，省得排序整张表
            if d > radius * 4 { continue }
            candidates.append((d, (other.centroid, radius,
                                   Float(1.0), SIMD3(Float(other.color.red), Float(other.color.green), Float(other.color.blue)))))
        }
        for light in extraLights {
            let p = SIMD2(Float(light.position.x), Float(light.position.y))
            candidates.append((simd_distance(p, balloon.centroid),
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
        // Complete selected preparation before any command encoder/target modification.
        // A failure preserves the caller's prior texture; never hide a selected owner or rebuild legacy geometry.
        selectedHoleRenderFailure = nil
        #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS
        selectedHoleSubmissions = []; selectedHoleCommandStatus = nil
        #endif
        var selectedGeometry: [BalloonID: SelectedHoleFinalRenderGeometry] = [:]
        for b in balloons {
            let required = b.selectedHoleRenderPayload != nil || b.selectedHoleRenderExpectedBinding != nil ||
                ((b.shape == .donut || b.shape == .treble) && b.nonpersistablePhysicalReferenceIdentity != nil)
            if !required { continue }
            guard subdivisionLevel == 2, smoothingPasses == 2, smoothingWeight == 0.35,
                  DeflatedRenderSmoothing.additionalIterations == 6, DeflatedRenderSmoothing.laplacianWeight == 0.35 else {
                selectedHoleRenderFailure = "unreviewed final visual policy settings"
                return false
            }
            do {
                guard selectedGeometry[b.id] == nil, let atlas = selectedHoleAtlases[b.shape.rawValue],
                      assets[b.shape.rawValue] == atlas.asset, shapes[b.shape.rawValue] != nil,
                      b.vertices.count == atlas.asset.vertexCount else { throw SelectedHoleFinalRenderGeometry.Failure.atlas }
                selectedGeometry[b.id] = try SelectedHoleFinalRenderGeometry(snapshot: b, atlas: atlas, device: device)
            } catch {
                selectedHoleRenderFailure = String(describing: error)
                return false
            }
        }
        ensureInkTexture()
        let pass = MTLRenderPassDescriptor()
        // 抗锯齿（1.1.0反馈第9条）：`antialiasSampleCount > 1`时画到一张私有的多重采样中间纹理，
        // 交给`storeAction = .multisampleResolve`在提交时解析回调用方给的这张单采样`texture`——
        // `CAMetalLayer`的drawable本身不支持多重采样，onscreen与offscreen两条路径因此必须共用
        // 这一套「画到MS纹理、resolve回真正的渲染目标」，不能只在其中一条路径上做。
        let patternSettings = patternOverlaySettings ?? .current
        let sampleCount = patternSettings.antialiasSampleCount > 1 ? 4 : 1
        // 无有效选中轮廓的帧继续走原先的单编码器路径。只有真实会绘制选中带时，才保留MS
        // 主目标供每球覆盖图合成。
        let needsSelectionMask = balloons.contains { balloon in
            balloon.isSelected && shapes[balloon.shape.rawValue] != nil && assets[balloon.shape.rawValue]?.vertexCount == balloon.vertices.count
        }
        let mainTarget: MTLTexture
        let useMS: Bool
        if sampleCount > 1, let ms = multisampleTexture(matching: texture, sampleCount: sampleCount) {
            mainTarget = ms
            useMS = true
            pass.colorAttachments[0].texture = ms
            if needsSelectionMask {
                pass.colorAttachments[0].storeAction = .store
            } else {
                pass.colorAttachments[0].resolveTexture = texture
                pass.colorAttachments[0].storeAction = .multisampleResolve
            }
        } else {
            mainTarget = texture
            useMS = false
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].storeAction = .store
        }
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let commands = queue.makeCommandBuffer(),
              let opticalFields = prepareR141OpticalFields(balloons: balloons, commands: commands),
              let initialEncoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        var emptyWetOutlet=SIMD2<Float>.zero
        initialEncoder.setFragmentBytes(&emptyWetOutlet,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
        // 像素格式唯一事实来源就是这张`texture`本身：CAMetalLayer的drawable纹理格式由
        // `LayerManager.makeMetalLayer`按EDR开关定，离屏预览/测试的纹理格式由调用方的
        // `MTLTextureDescriptor`定，这里只是照实读，不会有第二份「EDR开没开」的独立状态。
        let edrTarget = texture.pixelFormat == .rgba16Float
        var encoder = initialEncoder
        encoder.setFragmentTexture(r141OpticalFallback, index: 3)
        encoder.setRenderPipelineState(edrTarget ? (useMS ? pipelineEDR4x : pipelineEDR)
                                                  : (useMS ? pipelineSDR4x : pipelineSDR))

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
        var drew = false
        // 一帧一个顶点缓冲：所有气球的顶点先拼进暂存数组再一次上传，按偏移分别绘制。
        // 早先按气球轮转三个缓冲，一帧超过三只时后面的会覆盖前面还没被GPU读走的数据（既是竞态也白白上传）。
        scratch.removeAll(keepingCapacity: true)
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        r141ReferenceContourIndices.removeAll(keepingCapacity: true)
        #endif
        var draws: [(offset: Int, shape: String, selected: Bool, color: SIMD4<Float>,
                     balloonID: BalloonID, vertexCount: Int, indexBuffer: MTLBuffer, indexCount: Int,
                     surface: MaterialSurface, pattern: PatternSurface,
                     center: SIMD2<Float>, decor: BalloonDecor,
                     lights: [(position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>)],
                     liquidSurfaces: [LiquidSurfaceSnapshot]?, liquidSeal: SIMD4<Float>, wetOutlet: MTLBuffer?)] = []
        var outlineBalloons: [(outline: BalloonSnapshot, widthSource: BalloonSnapshot)] = []
        for b in balloons {
            guard let resources = shapes[b.shape.rawValue], let asset = assets[b.shape.rawValue] else { continue }
            guard b.vertices.count == asset.vertexCount else { continue }
            let offset = scratch.count
            let final = selectedGeometry[b.id]
            let geometry: PreparedGeometry
            if let final {
                geometry = PreparedGeometry(vertices: final.vertices, physicalBoundary: final.physicalBoundary,
                    outlineVertices: final.outlineVertices, outlineLoopSizes: final.outlineLoopSizes)
            } else {
                geometry = prepareGeometry(snapshot: b, asset: asset, mesh: resources.mesh, windows: windows)
                guard geometry.renderFailure == nil else { return false }
            }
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
            // 花纹与图案共用的随机种子（决策162、方案§4.2）：`decor`不是`.none`时说明这只球的类型
            // 配置了图案叠加，用它随存档持久化的种子；否则退回按`BalloonID`现算的散列——
            // 这正是「没有decor的旧存档／旧命令走原哈希」，既有PNG输出因此逐位不变。
            let seed = b.decor == BalloonDecor.none ? BalloonRenderer.patternSeed(for: b.id)
                                                    : BalloonRenderer.patternSeed(fromDecorSeed: b.decor.seed)
            let pattern = BalloonRenderer.patternSurface(b.color.pattern, base: rgba, seed: seed,
                                                        uvCentre: uvCentres[b.shape.rawValue] ?? SIMD2(0.5, 0.5))
            if pattern.isPatterned {
                // 花纹层是含色素的乳胶，遮盖力比透明球皮强：中心稍微收一点透，
                // 否则纹路会被后面的桌面透上来的光冲淡。只动中心那一档，轮廓不动。
                surface.opacity.z = Swift.min(surface.opacity.z * 1.25, surface.opacity.y)
            }
            var wetOutlet: MTLBuffer?
            if b.liquidSurfaces?.isEmpty == false, let seal=sharedWetSealVertexIndices[b.id] {
                guard let polygon=ReferenceInteriorSampling.sharedWetOutlet(vertices:b.vertices,asset:asset,seal:seal) else {
                    encoder.endEncoding(); return false
                }
                let points=[SIMD2<Float>(Float(polygon.count),0)]+polygon
                wetOutlet=points.withUnsafeBytes { raw in
                    device.makeBuffer(bytes:raw.baseAddress!,length:raw.count,options:.storageModeShared)
                }
                guard wetOutlet != nil else { encoder.endEncoding(); return false }
            }
            draws.append((offset, b.shape.rawValue, b.isSelected, rgba,
                          b.id, geometry.vertices.count, r141OwnedIndexBuffer(b.id) ?? final?.indexBuffer ?? resources.indexBuffer,
                          r141OwnedIndexCount(b.id) ?? final?.indices.count ?? resources.indexCount, surface, pattern,
                          b.centroid, b.decor,
                          lights(for: b, among: balloons), b.liquidSurfaces,
                          b.liquidSurfaces?.isEmpty == false ? ReferenceInteriorSampling.liquidSeal(vertices:b.vertices,asset:asset,effectiveIndices:sharedWetSealVertexIndices[b.id]) : .zero, wetOutlet))
        }
        if !draws.isEmpty {
            let stride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
            let bytes = scratch.count * stride
            var allocatedVertexBuffer = buffer(forBytes: bytes)
            #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS
            if !selectedGeometry.isEmpty && selectedHoleTestFailVertexAllocation { allocatedVertexBuffer = nil }
            #endif
            if !selectedGeometry.isEmpty && allocatedVertexBuffer == nil {
                encoder.endEncoding()
                selectedHoleRenderFailure = "selected vertex allocation failed before command commit"
                #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS
                selectedHoleSubmissions = []
                #endif
                return false
            }
            if let vertexBuffer = allocatedVertexBuffer {
                scratch.withUnsafeBytes { raw in
                    vertexBuffer.contents().copyMemory(from: raw.baseAddress!, byteCount: bytes)
                }
                encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
                // 纹理**绑一次**：气球、描边、连接线、辉光全都共用这一次绑定（决策178）
                if let ink = inkTextures { encoder.setFragmentTexture(ink, index: 0) }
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
                    // 只有气球本身允许高光免钳位（决策184EDR渲染侧待办）：`makeNeutral()`会把
                    // 连接线／辉光／描边的`patternC`整个清零，这个标记不会漏到那些路径上。
                    if edrTarget { uniforms.patternC.w = 1 }
                    uniforms.tint0 = d.pattern.tints.0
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
                    // The accepted shared cavity has ONE absolute world plane. Its
                    // Core material slots need not match an old asset's UV sectors.
                    // Current draw triangles retain holes; the accepted seal excludes
                    // the exterior lip. Legacy regional liquids keep their old path.
                    if liquidSurfaceVisible, sharedWetPlaneEnabled, sharedWetSealVertexIndices[d.balloonID] != nil,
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
                    var noOutlet=SIMD2<Float>.zero
                    encoder.setFragmentBytes(&noOutlet,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
                    if let outlet=d.wetOutlet { encoder.setFragmentBuffer(outlet,offset:0,index:2) }
                    // 图案（批次4：数据来源换成每只球的`decor`+图像库片映射；`decor == .none`时
                    // 退回`overlayForTesting`那个测试注入口，批次2/3的既有行为逐位不变）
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
                        // 曲率来源：走`overlayForTesting`兜底路径（`decor == .none`）时用批次2/3遗留的
                        // 测试专用开关`overlayCurvatureForTesting`，与既有`--overlay-preview`／单元测试
                        // 的既定行为逐位不变；走真正解析出的`decor`时用生产口径`patternCurvature`
                        // （方案§3.4：花纹与图案共用同一个强度开关，不能有第二个各管各的）。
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
                                        // 平摊 → 弧面：片元在平摊位置x处采样的是c + (x - c)·k(x)，
                                        // 要让贴片中心出现在用户拖到的那个平摊位置p，存盘的锚点就得先正向算一遍。
                                        // 闭式解，不需要迭代求逆。
                                        let k = Float(CurvedSurfaceMapping.stretch(
                                            boundaryDistance: Double(o.boundaryDistance), curvature: curvature))
                                        let arc = centre + (o.anchor - centre) * k
                                        // 尺寸同乘k：不乘的话贴在轮廓附近的图案会比摆的时候小一大截
                                        // （轮廓处k到π/2≈1.571，差五成半）
                                        let halfU = o.halfWidth * k
                                        // 半高按图像自身的高宽比算。贴片是正方的片、图原比例居中，
                                        // 两处都拉一次就会错两次，所以只在这里拉一次。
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
                    #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
                    // w bit0 keeps selection; bit1 selects owned field response.
                    if r141OwnedGeometry[d.balloonID] != nil { uniforms.extra.w += 2 }
                    #endif
                    uniforms.opticalGrid = .zero; uniforms.opticalFrame = .zero
                    uniforms.pressureVisualHeight = pressureVisualHeightRequests[d.balloonID]?.uniform(now: ProcessInfo.processInfo.systemUptime) ?? .zero
                    if let optical = opticalFields[d.balloonID] {
                        uniforms.opticalGrid = optical.parameters.grid
                        uniforms.opticalFrame = optical.parameters.frame
                        encoder.setFragmentTexture(optical.texture, index: 3)
                    } else { encoder.setFragmentTexture(r141OpticalFallback, index: 3) }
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
                    encoder.setVertexBufferOffset(d.offset * stride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS
                    if let final = selectedGeometry[d.balloonID] {
                        let vertexPointer = vertexBuffer.contents().advanced(by: d.offset * stride)
                            .bindMemory(to: BalloonMeshBuffers.Vertex.self, capacity: d.vertexCount)
                        let indexPointer = d.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: d.indexCount)
                        selectedHoleSubmissions.append(SelectedHoleSubmission(id: d.balloonID,
                            vertices: Array(UnsafeBufferPointer(start: vertexPointer, count: d.vertexCount)),
                            indices: Array(UnsafeBufferPointer(start: indexPointer, count: d.indexCount)),
                            visualLoops: final.visualLoops, outlineVertices: final.outlineVertices,
                            inputDigest: final.inputTransportDigest, visualDigest: final.visualDigest,
                            worldCertificate: final.worldCertificate.inputDigest, uvCertificate: final.uvCertificate.inputDigest,
                            vertexOffset: d.offset, vertexStride: stride))
                    }
                    #endif
                    encoder.drawIndexedPrimitives(type: .triangle, indexCount: d.indexCount,
                                                  indexType: .uint32, indexBuffer: d.indexBuffer, indexBufferOffset: 0)
                }
                drew = true
            }
        }
        // 同一只选中气球的三层描边在覆盖图中按通道取最大值，再一次合成。旧带片可以在凹角、
        // 孔边和气嘴相交，mask阻止的是同球同层的重复混合；不同球仍按遍历顺序source-over。
        if !outlineBalloons.isEmpty {
            encoder.endEncoding()
            let liquidRegion = shapes.values.first?.liquidRegionTexture
            var preparedMasks: [PreparedSelectionMask] = []
            for (slot, pair) in outlineBalloons.enumerated() {
                #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS
                if selectedGeometry[pair.outline.id] != nil && selectedHoleTestFailMaskAllocation {
                    selectedHoleRenderFailure = "selected mask allocation test failure before command commit"
                    selectedHoleSubmissions = []
                    return false
                }
                #endif
                if let mask = prepareSelectionMask(pair, slot: slot, target: texture, useMS: useMS,
                                                   connectionHalfWidth: connectionHalfWidth, origin: origin, sizeMeters: sizeMeters,
                                                   commands: commands, uniforms: uniforms, ink: inkTextures, liquidRegion: liquidRegion) {
                    preparedMasks.append(mask)
                    drew = true
                } else if selectedGeometry[pair.outline.id] != nil {
                    selectedHoleRenderFailure = "selected mask preparation failed before command commit"
                    #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS
                    selectedHoleSubmissions = []
                    #endif
                    return false
                }
            }
            if !preparedMasks.isEmpty {
                let compositePass = MTLRenderPassDescriptor()
                compositePass.colorAttachments[0].texture = mainTarget
                compositePass.colorAttachments[0].loadAction = .load
                compositePass.colorAttachments[0].storeAction = .store
                guard let compositeEncoder = commands.makeRenderCommandEncoder(descriptor: compositePass) else { return false }
                compositeEncoder.setRenderPipelineState(edrTarget ? (useMS ? selectionCompositeEDR4x : selectionCompositeEDR)
                                                                     : (useMS ? selectionCompositeSDR4x : selectionCompositeSDR))
                for mask in preparedMasks {
                    compositeEncoder.setScissorRect(mask.destinationScissor)
                    var compositeUniforms = uniforms
                    compositeUniforms.makeNeutral()
                    compositeUniforms.color = mask.color
                    compositeUniforms.patternA = mask.sampleTransform
                    compositeEncoder.setVertexBytes(&compositeUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    compositeEncoder.setFragmentBytes(&compositeUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    compositeEncoder.setFragmentTexture(mask.texture, index: 2)
                    compositeEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
                compositeEncoder.endEncoding()
            }
            let tailPass = MTLRenderPassDescriptor()
            tailPass.colorAttachments[0].texture = mainTarget
            tailPass.colorAttachments[0].loadAction = .load
            tailPass.colorAttachments[0].storeAction = .store
            guard let tailEncoder = commands.makeRenderCommandEncoder(descriptor: tailPass) else { return false }
            tailEncoder.setFragmentBytes(&emptyWetOutlet,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
            encoder = tailEncoder
            encoder.setFragmentTexture(r141OpticalFallback, index: 3)
            encoder.setRenderPipelineState(edrTarget ? (useMS ? pipelineEDR4x : pipelineEDR)
                                                      : (useMS ? pipelineSDR4x : pipelineSDR))
            if let ink = inkTextures { encoder.setFragmentTexture(ink, index: 0) }
        }
        if !connections.isEmpty {
            // 珠子链折线加两端渐变（决策150）。一次上传、按偏移逐根画：每根要自己的两个端点色。
            var lineVertices: [BalloonMeshBuffers.Vertex] = []
            var lineRanges: [(a: SIMD4<Float>, b: SIMD4<Float>, start: Int, count: Int)] = []
            for line in connections {
                let start = lineVertices.count
                lineVertices.append(contentsOf: BalloonRenderer.polylineBand(line.points, halfWidth: connectionHalfWidth))
                let n = lineVertices.count - start
                if n > 0 { lineRanges.append((line.colorA, line.colorB, start, n)) }
            }
            if !lineVertices.isEmpty {
                let stride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
                let bytes = lineVertices.count * stride
                if let vb = device.makeBuffer(bytes: lineVertices, length: bytes, options: .storageModeShared) {
                    // 与选中描边同一理由（决策148）：全1材质让着色器算出来的alpha就等于写进去的color.a，
                    // 不用再由材质倍率倒推魔数
                    uniforms.makeNeutral()               // 连接线不打高光、不带材质与花纹
                    encoder.setVertexBuffer(vb, offset: 0, index: 0)
                    for r in lineRanges {
                        uniforms.color = r.a
                        uniforms.colorB = r.b
                        encoder.setVertexBufferOffset(r.start * stride, index: 0)
                        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                    }
                    drew = true
                }
            }
        }
        // 窗口边缘辉光（需求4.2.3.3「窗口光照」）：以入射点为心、按距离衰减的柔和光斑，整块裁在窗口内。
        //
        // 改前画出来是一块**恒定不透明度**的实心矩形（需求方1.0.0实机第11条「照到窗口上的光是矩形块，
        // 截图为一条横跨窗口的硬边半透明带」）。真因不在上面那段3×3网格——它确实把淡出系数写进了
        // `boundaryDistance`——而在紧接着的`uniforms.makeNeutral()`：它把`material`置成(1,1,1,1)，
        // 于是顶点着色器里那两行
        //     alpha  = baseAlpha * mix(u.material.y, u.material.z, centerness)
        //     alpha *= mix(1.0, u.material.w, centerness)
        // 的`mix`两端都是1、**恒等于1**，写进去的淡出系数一个字节都没用上（`makeNeutral()`在
        // 描边与连接线那里是对的：那两处本来就要「写进去的alpha就是画出来的alpha」，决策148）。
        //
        // 修法**不动着色器**：动着色器就要重新验`--render-preview`／`--material-preview`的逐字节一致，
        // 而这里要的东西用现成的材质参数就能表达。把`material`摆成 (x=1, y=0, z=1, w=1)，上面两行化简成
        //     alpha = color.a * centerness，  centerness = pow(boundaryDistance, 0.45)
        // 所以想让某个顶点的淡出系数是`f`，往`boundaryDistance`里写`f^(1/0.45)`即可。逐顶点淡出这才接上。
        // （`extra`被`makeNeutral()`归零 ⇒ 高光增益为0 ⇒ 片元里`gain`恒为0，
        //   最终 rgb = 气球色 × alpha、alphaOut = alpha，正好是预乘的source-over。）
        if !glows.isEmpty {
            var spotVertices: [BalloonMeshBuffers.Vertex] = []
            var spotRanges: [(color: SIMD4<Float>, start: Int, count: Int)] = []
            for glow in glows {
                let axis = glow.b - glow.a
                let length = axis.length
                guard length > 1e-6, glow.halfWidth > 1e-6 else { continue }
                let tangent = axis * (1.0 / length)
                // 内法向：切向逆时针转90°。`WindowEdgeLighting.glows`按这个约定摆a→b的次序，
                // 所以渲染器不需要认识窗口矩形就知道该往哪一侧铺——「裁在窗口内」是那边构造出来的。
                let normal = Vector2(x: -tangent.y, y: tangent.x)
                let start = spotVertices.count
                // 第14条：往窗口外也铺一段，光斑跨在边线上而不是整块塞进窗口内部
                let outward = glow.halfWidth * glowOutwardFraction
                spotVertices.append(contentsOf:
                    BalloonRenderer.spotMesh(center: (glow.a + glow.b) * 0.5, tangent: tangent, normal: normal,
                                             halfLength: length * 0.5, depth: glow.halfWidth, outward: outward))
                let count = spotVertices.count - start
                if count > 0 { spotRanges.append((glow.color, start, count)) }
            }
            if !spotVertices.isEmpty {
                let stride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
                let bytes = spotVertices.count * stride
                if let vb = device.makeBuffer(bytes: spotVertices, length: bytes, options: .storageModeShared) {
                    uniforms.makeNeutral()
                    // 见上：y=0、z=1让`mix`退化成`centerness`本身，逐顶点淡出才真的作用在alpha上
                    uniforms.material = SIMD4(1, 0, 1, 1)
                    encoder.setVertexBuffer(vb, offset: 0, index: 0)
                    for r in spotRanges {
                        uniforms.color = r.color
                        uniforms.colorB = r.color
                        encoder.setVertexBufferOffset(r.start * stride, index: 0)
                        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                    }
                    drew = true
                }
            }
        }
        encoder.endEncoding()
        if useMS && needsSelectionMask {
            let resolvePass = MTLRenderPassDescriptor()
            resolvePass.colorAttachments[0].texture = mainTarget
            resolvePass.colorAttachments[0].resolveTexture = texture
            resolvePass.colorAttachments[0].loadAction = .load
            resolvePass.colorAttachments[0].storeAction = .multisampleResolve
            guard let resolveEncoder = commands.makeRenderCommandEncoder(descriptor: resolvePass) else { return false }
            resolveEncoder.endEncoding()
        }
        commands.addCompletedHandler { [weak self] buffer in
            let gpu = buffer.gpuEndTime - buffer.gpuStartTime
            if gpu > 0 { self?.lastGPUSeconds = gpu }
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
        if present == nil && pipelineObservationEnabled { pipelineOffscreenCompletion = nil }
        commands.commit()
        if present == nil {
            commands.waitUntilCompleted()
            if pipelineObservationEnabled {
                pipelineOffscreenCompletion = (CACurrentMediaTime(), drew && commands.status == .completed)
            }
            let gpu = commands.gpuEndTime - commands.gpuStartTime
            if gpu > 0 { lastGPUSeconds = gpu }
        }
        #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS
        selectedHoleCommandStatus = Int(commands.status.rawValue)
        #endif
        return drew
    }

    /// 轮转使用的顶点缓冲（三重缓冲，避免与GPU读取冲突）。
    private func buffer(forBytes bytes: Int) -> MTLBuffer? {
        if vertexBuffers.count < 3 {
            guard let b = device.makeBuffer(length: Swift.max(bytes, 1 << 16), options: .storageModeShared) else { return nil }
            vertexBuffers.append(b)
            return b
        }
        bufferIndex = (bufferIndex + 1) % vertexBuffers.count
        if vertexBuffers[bufferIndex].length < bytes {
            guard let b = device.makeBuffer(length: bytes * 2, options: .storageModeShared) else { return nil }
            vertexBuffers[bufferIndex] = b
        }
        return vertexBuffers[bufferIndex]
    }

    /// 槽位与本帧选中轮廓顺序一一对应。尺寸相同则跨帧复用，尺寸变化只替换那一只球的资源。
    private func selectionMaskTextures(slot: Int, width: Int, height: Int, sampleCount: Int) -> SelectionMaskTextures? {
        while selectionMasks.count <= slot { selectionMasks.append(nil) }
        if let existing = selectionMasks[slot], existing.width == width, existing.height == height,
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
            descriptor.storageMode = .memoryless
            descriptor.usage = [.renderTarget]
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            multisample = texture
        }
        let textures = SelectionMaskTextures(resolve: resolve, multisample: multisample,
                                             width: width, height: height, sampleCount: sampleCount)
        selectionMasks[slot] = textures
        return textures
    }

    /// 先把一只球的三层选中带写进裁剪后的RGB覆盖图。不同球的mask都完成后才打开一次主目标编码器合成，
    /// 避免每球整张MSAA目标store/load。mask局部投影与主目标像素网格严格对齐，保留原来的1px余量。
    private func prepareSelectionMask(_ pair: (outline: BalloonSnapshot, widthSource: BalloonSnapshot), slot: Int,
                                      target: MTLTexture, useMS: Bool, connectionHalfWidth: Double,
                                      origin: Vector2, sizeMeters: Vector2, commands: MTLCommandBuffer,
                                      uniforms: Uniforms, ink: MTLTexture?, liquidRegion: MTLTexture?) -> PreparedSelectionMask? {
        let solid = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionOuterBandFraction,
                                                       minimum: connectionHalfWidth)
        let glowWidth = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionGlowFraction,
                                                           minimum: connectionHalfWidth * 3)
        let layers: [(SIMD4<Float>, SIMD4<Float>, [BalloonMeshBuffers.Vertex])] = [
            (SIMD4(1, 0, 0, Float(BalloonRenderer.selectionGlowAlpha)), SIMD4(1, 0, 0, 0),
             BalloonRenderer.selectionBand(pair.outline, width: glowWidth, side: -1, from: solid, fadeOutward: true)),
            (SIMD4(0, 1, 0, Float(BalloonRenderer.selectionOuterAlpha)), SIMD4(0, 1, 0, Float(BalloonRenderer.selectionOuterAlpha)),
             BalloonRenderer.selectionBand(pair.outline, width: solid, side: -1)),
            (SIMD4(0, 0, 1, Float(BalloonRenderer.selectionInnerAlpha)), SIMD4(0, 0, 1, Float(BalloonRenderer.selectionInnerAlpha)),
             BalloonRenderer.selectionBand(pair.outline,
                                           width: BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionInnerBandFraction,
                                                                                    minimum: connectionHalfWidth), side: 1))
        ]
        let all = layers.flatMap(\.2)
        guard !all.isEmpty, let vertexBuffer = device.makeBuffer(bytes: all,
                                                                   length: all.count * MemoryLayout<BalloonMeshBuffers.Vertex>.stride,
                                                                   options: .storageModeShared) else { return nil }
        // 包围框走一次遍历、直接取分量。`map(\.x)`这种key path形式不会被特化，在这里的
        // 数万个带片顶点上比单次遍历慢一个数量级，而且每次`map`还要多分配一个中间数组。
        var minX = Float.greatestFiniteMagnitude, maxX = -Float.greatestFiniteMagnitude
        var minY = Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
        for vertex in all {
            let p = vertex.position
            minX = Swift.min(minX, p.x); maxX = Swift.max(maxX, p.x)
            minY = Swift.min(minY, p.y); maxY = Swift.max(maxY, p.y)
        }
        let x0 = Swift.max(0, Swift.min(target.width - 1, Int(floor((Double(minX) - origin.x) / sizeMeters.x * Double(target.width))) - 1))
        let x1 = Swift.max(x0 + 1, Swift.min(target.width, Int(ceil((Double(maxX) - origin.x) / sizeMeters.x * Double(target.width))) + 1))
        let y0 = Swift.max(0, Swift.min(target.height - 1, Int(floor((origin.y + sizeMeters.y - Double(maxY)) / sizeMeters.y * Double(target.height))) - 1))
        let y1 = Swift.max(y0 + 1, Swift.min(target.height, Int(ceil((origin.y + sizeMeters.y - Double(minY)) / sizeMeters.y * Double(target.height))) + 1))
        let scissor = MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        let maskSampleCount = useMS ? 4 : 1
        guard let textures = selectionMaskTextures(slot: slot, width: scissor.width, height: scissor.height,
                                                    sampleCount: maskSampleCount) else { return nil }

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
        guard let maskEncoder = commands.makeRenderCommandEncoder(descriptor: maskPass) else { return nil }
        var emptyWetOutlet=SIMD2<Float>.zero
        maskEncoder.setFragmentBytes(&emptyWetOutlet,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
        maskEncoder.setFragmentTexture(r141OpticalFallback, index: 3)
        maskEncoder.setRenderPipelineState(textures.multisample == nil ? selectionMaskPipeline : selectionMaskPipeline4x)
        maskEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        if let ink { maskEncoder.setFragmentTexture(ink, index: 0) }
        if let liquidRegion { maskEncoder.setFragmentTexture(liquidRegion, index: 1) }
        var maskUniforms = uniforms
        maskUniforms.makeNeutral()
        let cropOrigin = Vector2(x: origin.x + Double(x0) / Double(target.width) * sizeMeters.x,
                                 y: origin.y + Double(target.height - y1) / Double(target.height) * sizeMeters.y)
        let cropSize = Vector2(x: Double(scissor.width) / Double(target.width) * sizeMeters.x,
                               y: Double(scissor.height) / Double(target.height) * sizeMeters.y)
        maskUniforms.originAndScale = SIMD4(Float(cropOrigin.x), Float(cropOrigin.y),
                                            Float(1.0 / cropSize.x), Float(1.0 / cropSize.y))
        var offset = 0
        for layer in layers {
            maskUniforms.color = layer.0
            maskUniforms.colorB = layer.1
            maskEncoder.setVertexBufferOffset(offset * MemoryLayout<BalloonMeshBuffers.Vertex>.stride, index: 0)
            maskEncoder.setVertexBytes(&maskUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            maskEncoder.setFragmentBytes(&maskUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            maskEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: layer.2.count)
            offset += layer.2.count
        }
        maskEncoder.endEncoding()
        return PreparedSelectionMask(texture: textures.resolve, destinationScissor: scissor,
                                     sampleTransform: SIMD4(Float(x0) / Float(target.width), Float(y0) / Float(target.height),
                                                                Float(target.width) / Float(scissor.width), Float(target.height) / Float(scissor.height)),
                                     color: SIMD4(Float(pair.outline.color.red), Float(pair.outline.color.green), Float(pair.outline.color.blue), 1))
    }

    /// 与`resolveTarget`同尺寸、同像素格式的多重采样中间纹理，尺寸或格式变了才重建（1.1.0描边与轮廓渲染轨抗锯齿）。
    /// `CAMetalLayer`的drawable纹理不支持多重采样，所以这张纹理必须是独立分配的私有纹理，
    /// 渲染结束时由`storeAction = .multisampleResolve`解析回`resolveTarget`。
    private func multisampleTexture(matching resolveTarget: MTLTexture, sampleCount: Int) -> MTLTexture? {
        let key = (resolveTarget.width, resolveTarget.height, resolveTarget.pixelFormat)
        if let existing = multisampleTexture, let existingKey = multisampleKey, existingKey == key {
            return existing
        }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DMultisample
        descriptor.pixelFormat = resolveTarget.pixelFormat
        descriptor.width = resolveTarget.width
        descriptor.height = resolveTarget.height
        descriptor.sampleCount = sampleCount
        descriptor.storageMode = .private
        descriptor.usage = [.renderTarget]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        multisampleTexture = texture
        multisampleKey = key
        return texture
    }
}

#else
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
    #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
    var r141OwnedGeometry: [BalloonID: R141OwnedRenderGeometry] = [:]
    private var r141ReferenceContourIndices: [BalloonID: (buffer: MTLBuffer, count: Int)] = [:]
    #endif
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
        /// 花纹色：玛瑙用`tint0`（纹路色）；彩云三个都用。a未使用。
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
    private var r141OpticalPipeline: MTLComputePipelineState?
    private var r141OpticalNormalizePipeline: MTLComputePipelineState?
    private var r141OpticalFallback: MTLTexture?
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
    private var selectionMasks: [SelectionMaskTextures?] = []
    /// 抗锯齿采样数：1＝旧行为（关闭，逐位不变，供回归对照）、4＝默认（1.1.0新default）。
    /// 只支持这两个值，其余取值按最接近的一档处理。
    static var antialiasSampleCount: Int = 4
    /// 4×MSAA的中间纹理（离屏也好、`CAMetalLayer`的drawable也好，最终都要`resolve`回调用方给的
    /// 单采样纹理）：尺寸或像素格式变化时重建，避免每帧都新分配一块显存。
    private var multisampleTexture: MTLTexture?
    private var multisampleKey: (Int, Int, MTLPixelFormat)?
    /// 每形状的索引缓冲与细分网格（资产注册时建一次）。
    private var shapes: [String: ShapeResources] = [:]
    /// 每形状的资产（供`BalloonMeshBuffers.build`用）。
    private var assets: [String: BalloonMeshAsset] = [:]
    /// 复用的顶点暂存与GPU缓冲（每帧重写，避免每帧分配）。
    private var scratch: [BalloonMeshBuffers.Vertex] = []
    private var vertexBuffers: [MTLBuffer] = []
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
    private var bufferIndex = 0
    /// 上一帧的GPU耗时（秒），供性能记录用。
    private(set) var lastGPUSeconds: Double = 0
    private let pipelineObservationEnabled = ProcessInfo.processInfo.environment["BALLOON_R141_PIPELINE_OBSERVATION"] == "1"
    private(set) var pipelineOffscreenCompletion: (hostTime: Double, success: Bool)?

    /// 细分级别（决策65：一到两级）。
    var subdivisionLevel = 2
    /// 轮廓预平滑的遍数与权重（决策72：去掉颈根带末端的折角；插值样条本身穿过折角点，去不掉）。
    var smoothingPasses = 2
    var smoothingWeight: Float = 0.35

    static let shaderSource = R141ContinuousOptics.shader + "\n" + """
    #include <metal_stdlib>
    using namespace metal;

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
        float4 tint0;          // 花纹色1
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
                                    texture2d<float> liquidRegions [[texture(1)]],
                                    texture2d<float, access::read> opticalField [[texture(3)]]) {
        // 面内法向由顶点属性插值而来（决策136）：它是 -∇boundaryDistance，
        // 外圈朝外、孔洞内圈朝内都对；片元里用dfdx现算会逐三角形常量化，表面出现三角面片感。
        // 花纹（决策162）：在**材料坐标系**里把体色换掉。`uv`是资产参考三角化的包围盒归一化坐标、
        // 逐顶点固定不变，所以纹路是「画在橡胶上」的，随形变被动拉伸，不需要任何额外状态。
        float3 base = in.tintRGB;
        bool continuousOptics = u.opticalFrame.z > 0.0;
        R141OpticalSample optical;
        optical.normal=float3(0,0,1); optical.cn=clamp(in.boundary,0.0,1.0);
        optical.lambda=max(in.lambdaForInk,1.0);
        if(continuousOptics) optical=r141SampleOpticalField(opticalField,in.worldPosition,u.opticalGrid,u.opticalFrame);
        float opticalStretch=smoothstep(1.35,3.0,optical.lambda);
        float opticalCenterness=pow(optical.cn,0.45);
        float patFade=continuousOptics ? clamp(1.0-0.35*(optical.lambda-1.0)/4.0,0.45,1.0) : in.patFade;
        // **弧面映射**（决策167，需求方2026-09-17「花纹仅仅是平面平铺，与真实世界中看到的弧面不一致」）。
        // `uv`是材料坐标系里的**平摊**坐标，直接拿它采样等于把花纹印在一张平纸上再剪成气球的形状；
        // 真实气球是鼓起来的曲面，正交投影下画在曲面上的花纹**在轮廓附近会被压缩**。
        //
        // 伪法线的z正好是「视线与表面法线夹角」的余弦：中心处1（正对观察者）、轮廓处0（掠射）。
        // 于是「曲面弧长 ÷ 投影半径」= θ/sin(θ)，θ = acos(nz)。把采样点沿「离开uv中心」的方向
        // 按这个比例**拉开**，采样就落在等弧长的位置上，画出来才像贴在球面上。
        // 中心处比例为1（不动），轮廓处为π/2≈1.571（拉开五成半），中间连续。
        //
        // **花纹与图案共用这一份**（决策178）：需求方明确要求图案也走同一套弧面映射，
        // 而两者都在材料坐标系里定义，算一次就够。
        float cnShared = optical.cn;
        float nzShared = smoothstep(0.0, 1.0, sqrt(clamp(pow(cnShared, 0.45), 0.0, 1.0)));
        float sinShared = sqrt(max(1.0 - nzShared * nzShared, 0.0));
        // θ/sin(θ)在θ→0时的极限是1，但直接算是0/0，要显式挡住
        float stretchShared = sinShared < 1e-3 ? 1.0 : acos(nzShared) / sinShared;
        float2 puv = u.patternC.xy + (in.uvPattern - u.patternC.xy)
                   * mix(1.0, stretchShared, clamp(u.patternC.z, 0.0, 1.0));
        int patternKind = int(u.patternB.w + 0.5);
        if (patternKind > 0) {
            // `uv`是材料坐标系里的**平摊**坐标，直接拿它采样等于把花纹印在一张平纸上再剪成气球的形状；
            // 真实气球是鼓起来的曲面，正交投影下画在曲面上的花纹**在轮廓附近会被压缩**。
            //
            // 伪法线的z正好是「视线与表面法线夹角」的余弦：中心处1（正对观察者）、轮廓处0（掠射）。
            // 于是「曲面弧长 ÷ 投影半径」= θ/sin(θ)，θ = acos(nz)。把采样点沿「离开uv中心」的方向
            // 按这个比例**拉开**，采样就落在等弧长的位置上，画出来才像贴在球面上。
            // 中心处比例为1（不动），轮廓处为π/2≈1.571（拉开五成半），中间连续。
            float m = pMarble(puv, u.patternB.xy, u.patternA.xy,
                              u.patternA.z, u.patternA.w, u.patternB.z);
            // 玛瑙与彩云走**同一条**三段色带，三个色由Swift侧按不同规则推出来：
            // 玛瑙取「同色系更深、本色、接近白」，彩云取三个色相不同的兄弟色。
            // 实物照片里两者的纹路几何一样（同一道浸胶工艺），差别只在用了几种颜色的乳胶。
            float3 lo = mix(u.tint0.rgb, u.tint1.rgb, smoothstep(0.0, 0.58, m));
            float3 veined = mix(lo, u.tint2.rgb, smoothstep(0.42, 1.0, m));
            base = mix(base, veined, patFade);
        }
        // 掺白（决策162）：哑光与珠光的粉体与云母有遮盖力，把纯色抬亮抬灰。
        // 不做这一步，哑光出来像「暗的塑料」而不是「哑光乳胶」。
        float3 lightAdd=in.lightAdd;
        if(continuousOptics) {
            lightAdd=float3(0.0);
            int lightCount=int(u.centerAndLights.z); float lightGain=u.centerAndLights.w;
            if(lightCount>0 && lightGain>0.0) {
                float2 outward=in.worldPosition-u.centerAndLights.xy;
                outward/=max(length(outward),1e-5);
                for(int i=0;i<lightCount && i<8;++i) {
                    float4 light=u.lightPositions[i];
                    float2 toLight=light.xy-in.worldPosition;
                    float distance=max(length(toLight),1e-5),radius=max(light.z,1e-4);
                    float falloff=1.0/(1.0+(distance/radius)*(distance/radius));
                    float facing=max(dot(outward,toLight/distance),0.0);
                    float rim=mix(1.0,0.35,opticalCenterness);
                    lightAdd+=u.lightColors[i].rgb*(falloff*facing*rim*light.w*lightGain);
                }
            }
        }
        base = min(mix(base, float3(1.0), clamp(u.surfaceB.z, 0.0, 1.0)) + lightAdd, float3(1.0));

        // **图案墨层**（需求1下半，决策178）。合成顺序按**工艺顺序**：
        // 体色 → 花纹换体色 → 掺白 → 邻球散射光 → **图案** → 镜面高光与轮廓光。
        // 高光必须在图案**之后**：印刷的墨在球皮表面之下，所以「哑光玛瑙球上印一只白兔子，
        // 兔子上仍然有那道宽而暗的高光」。反过来放，图案会像贴在高光上的一张纸。
        //
        // **一次draw、这里循环采样**，不逐图一次draw call：气球本身是半透明的，
        // 第二次用同一份几何再画一遍会把已经合成好的球当背景再混一次，
        // 图案的alpha就乘在了球皮的alpha上（观感是「图案透出后面的桌面」），
        // 而且第二遍拿不到第一遍的高光。
        int overlayCount = int(u.overlayInfo.x + 0.5);
        float inkCoverage = u.overlayInfo.y;
        float bboxAspect = u.overlayInfo.z > 1e-6 ? u.overlayInfo.z : 1.0;
        // 墨随拉伸淡出，与花纹同口径（需求方对Q50的定案）
        float inkFade = clamp(1.0 - u.overlayInfo.w * (optical.lambda - 1.0) / 4.0, 0.3, 1.0);
        for (int L = 0; L < 4; ++L) {
            if (L >= overlayCount) break;
            float4 place = u.overlayPlacement[L];
            float4 shape = u.overlayShape[L];
            float halfU = place.z, halfV = shape.x;
            if (halfU <= 0.0 || halfV <= 0.0) continue;
            // 贴片局部坐标：先平移到锚点，再按旋转转回贴片自己的轴。
            // **u方向要乘包围盒宽高比**：uv是包围盒归一化的，u与v的物理尺度不同，
            // 不修正的话一个圆形图案在宽扁形状上会被压成椭圆。
            float2 d = puv - place.xy;
            d.x *= bboxAspect;
            float cs = cos(-place.w), sn = sin(-place.w);
            float2 local = float2(d.x * cs - d.y * sn, d.x * sn + d.y * cs);
            float2 st = float2(local.x / halfU, local.y / halfV) * 0.5 + 0.5;
            if (st.x < 0.0 || st.x > 1.0 || st.y < 0.0 || st.y > 1.0) continue;
            float4 ink = inkTextures.sample(inkSampler, st, uint(shape.y + 0.5));
            if (ink.a <= 0.001) continue;
            // 纹理是预乘的，除回去再按着色模式处理
            float3 inkRGB = ink.rgb / max(ink.a, 1e-4);
            int mode = int(shape.w + 0.5);
            float4 tint = u.overlayTint[L];
            if (mode == 1) {
                inkRGB = mix(inkRGB, inkRGB * tint.rgb, tint.a);      // 乘色：浅处染上色、深处基本不动
            } else if (mode == 2) {
                inkRGB = mix(inkRGB, tint.rgb, tint.a);               // 蒙版：拿alpha当形状，整张换色
            }
            float cover = clamp(ink.a * shape.z * inkCoverage * inkFade, 0.0, 1.0);
            base = mix(base, inkRGB, cover);
        }

        // IF-10：region纹理是按资产腔多边形在材料UV里预生成并最近采样的离散编号，
        // 不把整数region作为顶点varying插值。这样donut跨腔三角与bunny喉道不会误取邻腔液面。
        // alpha提前取出来：水下那一段要用它（水比空气挡光），高光那边原样接着用。
        float a = in.color.a;
        if(continuousOptics) {
            float thickness=1.0/(optical.lambda*optical.lambda);
            float4 tint=mix(u.color,u.colorB,clamp(in.uvPattern.x,0.0,1.0));
            float baseAlpha=clamp(0.18+11.0*thickness,0.20,1.00)*tint.a*u.material.x;
            float centerOpacity=u.material.z+max(u.material.y-u.material.z,0.0)*(1.0-opticalStretch);
            a=baseAlpha*mix(u.material.y,centerOpacity,opticalCenterness);
            a*=mix(1.0,u.material.w,opticalCenterness);
            a=clamp(a,0.0,1.0);
        }
        bool sharedWetPlane = u.liquidOrigins[0].w > 1.5;
        int liquidRegion = sharedWetPlane ? 0 : int(round(liquidRegions.sample(liquidRegionSampler, in.uvPattern).r * 255.0)) - 1;
        if (liquidRegion >= 0 && liquidRegion < 6) {
            float4 liquid = u.liquidOrigins[liquidRegion];
            if (liquid.w > 0.5) {
                float4 surface = u.liquidNormals[liquidRegion];
                float2 normal = normalize(surface.xy);
                float2 tangent = float2(-normal.y, normal.x);
                float wavelength = max(surface.z, 1e-4);
                // **驻波陡度上限**（1.2.1现场问题2：随机高速闪烁）。
                // `SoftBalloon.liquidSurface`对满腔返回level = hMax，`liquidSurfaceWidth`在该高度
                // 找不到跨越交点而返回0，于是`PhysicsWorld.liquidSurfaces`发出的波长落到1 mm下限，
                // 而`surfaceWave`的上限仍是0.25×液深（round约25 mm）。直接代进去，水线的斜率
                // 2πA/λ能到一百多：它在一个像素宽度里上下穿越几十次，出图是一片逐像素花点，
                // 姿态或振幅每帧只动一点点，混叠结果就完全不同，观感正是随机高速闪烁。
                // 真实自由面陡到A/λ ≈ 1/7（Stokes破碎极限）就碎了，不会更陡，按这个比值夹住振幅：
                // 退化波长下振幅自动趋近0、液面回到平的，腔宽量级的正常波长下这一步不生效。
                float amplitude = clamp(liquid.z, -wavelength / 7.0, wavelength / 7.0);
                float phase = 6.2831853 * dot(in.worldPosition - liquid.xy, tangent) / wavelength;
                float d = dot(in.worldPosition - liquid.xy, normal) - amplitude * cos(phase);
                // 液面两侧只化开很小一点（需求方2026-09-19定案：不必大幅化开）。
                // 2 mm是观感取值不是算出来的，按产品里球的典型尺度约两三个像素，
                // 交界看着是一条干净的边而不是一段渐变。不取0只是让这条边有像素级的抗锯齿；
                // 它与闪烁无关：旋转探针在0.2 mm到4 mm之间量到的水线净增翻新像素都是0，
                // 本轮修掉的闪烁来自驻波陡度，不是来自这个过渡带的宽度。
                float submerged = 1.0 - smoothstep(-0.002, 0.002, d);
                // Do not tint the exit lip outside the same physical knot seal.
                // A UV mask cannot express this sub-texel cut reliably.
                if (sharedWetPlane) {
                    if (sharedWetOutletContains(in.worldPosition,wetOutlet)) submerged=0.0;
                } else if (u.liquidSeal.w > 0.0 && liquidRegion == int(round(u.liquidSeal.w))-1) {
                    submerged *= step(0.0, dot(in.worldPosition,u.liquidSeal.xy)+u.liquidSeal.z);
                }
                // **水下不换球皮的颜色，明暗跟着球自己的厚度走**
                // （1.2.1现场问题1，与需求方2026-09-19补充的观感指引；
                //  参考图读数见`data/investigations/liquid-surface-render-fix/user-input/`）。
                //
                // 水不是一层蓝漆。透过装水的球看见的仍是球皮自己的颜色，只是光穿过水的那一段
                // 被按波长吃掉一部分：红吃得最多，蓝最少（Beer-Lambert），于是偏冷、偏暗、更浓。
                // 所以这里按通道给**透射率**再乘到底色上，而不是mix到一个固定的蓝。
                //
                // 关键是**光程取什么**。光程是视线穿过水的长度，也就是该处球体的前后厚度：
                // 水在该高度填满整个截面，所以水下任意一点的光程都等于局部厚度，与它在液面下多深无关。
                // 需求方的参考图是一只装满水平摊的球，根本没有液面高度可言，却仍有完整的径向梯度：
                // 中央厚处最暗最浓、边缘薄处接近球皮本色。按液面以下深度驱动会把梯度方向
                // 固定成平行于液面，那是错的。
                //
                // 厚度用现成的伪法线z：正交投影下椭球的前后厚度正比于cosθ，轮廓处0、中央最大，
                // `nzShared`就是这个余弦（弧面映射已经算过一份，不另算）。
                //
                // 系数由参考图定标：薄处与厚处的球皮本色相同，两处通道值相除即得水的透射率，
                // 实测R为0.470、G为0.711、B为0.843，取负对数得(0.755, 0.341, 0.171)。
                float thickness = clamp(nzShared, 0.0, 1.0);
                float3 transmit = exp(-float3(0.755, 0.341, 0.171) * thickness);
                base *= mix(float3(1.0), transmit, submerged);
                // 水下更不透：空气球后面的桌面看得见，水球看不太见。同样按厚度给，完全不动色相。
                a = mix(a, 1.0, 0.34 * submerged * thickness);
            }
        }

        float3 radialNormal = in.normal;
        if (in.normal.z < 0.0) {
            float centerness = pow(clamp(in.boundary, 0.0, 1.0), 0.45);
            float nz = smoothstep(0.0, 1.0, sqrt(clamp(centerness, 0.0, 1.0)));
            radialNormal = float3(in.normal.xy * sqrt(max(1.0 - nz * nz, 0.0)), nz);
        }
        float3 n = normalize(float3(radialNormal.xy, max(radialNormal.z, 1e-3)));
        if (u.opticalFrame.z > 0.0) {
            n = optical.normal;
        }
        float3 unpressedNormal = n;
        n = r141PressureVisualNormal(n, in.worldPosition, u.pressureVisualHeight);
        float3 l = normalize(in.lightDir);
        // Relative illumination of the SAME displaced height-field normal.
        // Existing base tint has no directional diffuse response; relying only
        // on narrow specular lobes makes genuine relief invisible away from them.
        // Preserve OFF/outside-support exactly, without a radial dark decal.
        if (any(n != unpressedNormal)) {
            float beforeDiffuse = 0.45 + 0.55 * max(dot(unpressedNormal, l), 0.0);
            float afterDiffuse = 0.45 + 0.55 * max(dot(n, l), 0.0);
            base *= afterDiffuse / beforeDiffuse;
        }
        float3 viewDir = float3(0.0, 0.0, 1.0);
        float3 h = normalize(l + viewDir);
        // 双瓣高光，指数与增益都逐材质给（决策162）。
        // 粗糙度上升的物理后果是「更宽**并且**更暗」：只降指数会得到一坨发灰的大亮斑，像塑料。
        float nh = max(dot(n, h), 0.0);
        float spec = pow(nh, max(in.specExpN, 1.0)) * in.specGainN;
        spec += pow(nh, max(in.specExpW, 1.0)) * in.specGainW;
        // 边缘光：掠射处（nz小）更亮，真实气球的轮廓一圈就是这么亮起来的。
        // 哑光也保留它——Fresnel在掠射角升高是所有电介质共有的，粗糙只是把它摊平，不是把它删掉。
        float rim = pow(1.0 - clamp(n.z, 0.0, 1.0), max(in.rimPow, 1.0)) * in.rimGain
                  * max(dot(n, l) * 0.5 + 0.5, 0.0);
        float gain = (spec + rim) * (continuousOptics ? u.extra.x*opticalStretch : in.specular);
        // 色偏（决策162）：珠光是云母片的薄膜干涉，只在掠射处显现且必须很弱——
        // 乳胶球做强彩虹会立刻不像乳胶（那是铝箔球的观感）。用Fresnel当遮罩。
        float3 gainRGB = float3(gain);
        if (in.iridGain > 0.0) {
            float fres = pow(1.0 - clamp(n.z, 0.0, 1.0), 3.0);
            float3 shift = float3(0.5 + 0.5 * cos(6.2831853 * (fres * 1.6 + float3(0.0, 0.33, 0.67))));
            gainRGB = mix(gainRGB, gainRGB * shift * 1.6, clamp(in.iridGain * fres, 0.0, 1.0));
        }
        // 高光是加在已经预乘过的颜色上的加性光：它让球皮更亮，但不改变遮挡关系
        float3 rgb = base * a + gainRGB * (0.35 + 0.65 * a);
        // alpha永远不能超过1（无论SDR还是EDR，预乘alpha的source-over合成都要求这一条）；
        // rgb在EDR渲染目标（rgba16Float，u.patternC.w非0）上不钳到1.0，
        // 让决策124的镜面高光能亮过白色上限（EDR渲染侧待办）——
        // 关掉开关时u.patternC.w恒为0，这一分支不会被走到，输出与改前逐位相同。
        float alphaOut = min(a + gain * 0.35, 1.0);
        if (u.patternC.w > 0.5) {
            return float4(rgb, alphaOut);
        }
        return float4(min(rgb, float3(1.0)), alphaOut);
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
            if R141ContinuousOptics.enabled {
                guard let function = library.makeFunction(name: "r141PrepareOpticalField") else { return nil }
                r141OpticalPipeline = try device.makeComputePipelineState(function: function)
                guard let normalize = library.makeFunction(name: "r141NormalizeOpticalField") else { return nil }
                r141OpticalNormalizePipeline = try device.makeComputePipelineState(function: normalize)
            }
            let fieldPlaceholder = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float,
                width: 1, height: 1, mipmapped: false)
            fieldPlaceholder.usage = .shaderRead
            fieldPlaceholder.storageMode = .shared
            guard let fallback = device.makeTexture(descriptor: fieldPlaceholder) else { return nil }
            var zero: Float = 0
            fallback.replace(region: MTLRegionMake2D(0,0,1,1), mipmapLevel: 0,
                withBytes: &zero, bytesPerRow: MemoryLayout<Float>.stride)
            r141OpticalFallback = fallback
            // 两条管线共用同一份描述符，只在建管线状态前把颜色附件的像素格式换一下（决策184EDR渲染侧待办）。
            // `sampleCount`同理再展开一份4×MSAA变体（1.1.0反馈第9条，见类型顶注）。
            func makePipeline(pixelFormat: MTLPixelFormat, sampleCount: Int) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "balloonVertex")
                descriptor.fragmentFunction = library.makeFunction(name: "balloonFragment")
                descriptor.rasterSampleCount = sampleCount
                let attachment = descriptor.colorAttachments[0]!
                attachment.pixelFormat = pixelFormat
                // 预乘alpha的source-over：片元已经乘好alpha
                attachment.isBlendingEnabled = true
                attachment.rgbBlendOperation = .add
                attachment.alphaBlendOperation = .add
                attachment.sourceRGBBlendFactor = .one
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try device.makeRenderPipelineState(descriptor: descriptor)
            }
            self.pipelineSDR = try makePipeline(pixelFormat: .bgra8Unorm, sampleCount: 1)
            self.pipelineEDR = try makePipeline(pixelFormat: .rgba16Float, sampleCount: 1)
            self.pipelineSDR4x = try makePipeline(pixelFormat: .bgra8Unorm, sampleCount: 4)
            self.pipelineEDR4x = try makePipeline(pixelFormat: .rgba16Float, sampleCount: 4)
            func makeSelectionMaskPipeline(sampleCount: Int) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "balloonVertex")
                descriptor.fragmentFunction = library.makeFunction(name: "balloonFragment")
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
            func makeSelectionCompositePipeline(pixelFormat: MTLPixelFormat, sampleCount: Int) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "selectionCompositeVertex")
                descriptor.fragmentFunction = library.makeFunction(name: "selectionCompositeFragment")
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
            self.selectionMaskPipeline = try makeSelectionMaskPipeline(sampleCount: 1)
            self.selectionMaskPipeline4x = try makeSelectionMaskPipeline(sampleCount: 4)
            self.selectionCompositeSDR = try makeSelectionCompositePipeline(pixelFormat: .bgra8Unorm, sampleCount: 1)
            self.selectionCompositeEDR = try makeSelectionCompositePipeline(pixelFormat: .rgba16Float, sampleCount: 1)
            self.selectionCompositeSDR4x = try makeSelectionCompositePipeline(pixelFormat: .bgra8Unorm, sampleCount: 4)
            self.selectionCompositeEDR4x = try makeSelectionCompositePipeline(pixelFormat: .rgba16Float, sampleCount: 4)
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

    /// 注册资产（`WorldCommand.registerMesh`同时做）：建一次细分网格与索引缓冲。
    func register(asset: BalloonMeshAsset) {
        let mesh = BalloonRenderMesh.build(asset: asset, level: subdivisionLevel)
        let bytes = mesh.indices.count * MemoryLayout<UInt32>.stride
        guard bytes > 0, let buffer = device.makeBuffer(bytes: mesh.indices, length: bytes, options: .storageModeShared),
              let regionTexture = liquidRegionTexture(for: asset) else { return }
        shapes[asset.shape] = ShapeResources(mesh: mesh, indexBuffer: buffer, indexCount: mesh.indices.count,
                                              liquidRegionTexture: regionTexture)
        assets[asset.shape] = asset
        // 材料坐标系里的重心，弧面映射要用（决策167）。uv是参考三角化包围盒的归一化坐标，
        // 团块形状的重心在(0.5, 0.5)附近，但bunny这类有长附肢的会偏开，所以老老实实算一遍。
        // 参考包围盒的宽高比：贴片的u方向要按它修正，否则圆形图案在宽扁形状上会被压成椭圆
        var bminX = Double.infinity, bmaxX = -Double.infinity, bminY = Double.infinity, bmaxY = -Double.infinity
        for p in asset.keyframes.standard {
            bminX = Swift.min(bminX, p.x); bmaxX = Swift.max(bmaxX, p.x)
            bminY = Swift.min(bminY, p.y); bmaxY = Swift.max(bmaxY, p.y)
        }
        if bmaxY > bminY { bboxAspects[asset.shape] = Float((bmaxX - bminX) / (bmaxY - bminY)) }
        if !asset.interior.uv.isEmpty {
            var sx = 0.0, sy = 0.0
            for p in asset.interior.uv { sx += p.x; sy += p.y }
            let n = Double(asset.interior.uv.count)
            uvCentres[asset.shape] = SIMD2(Float(sx / n), Float(sy / n))
        }
    }

    var registeredShapes: Set<String> { Set(assets.keys) }
    private func r141OwnedIndexBuffer(_ id: BalloonID) -> MTLBuffer? {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        return r141OwnedGeometry[id]?.indexBuffer ?? r141ReferenceContourIndices[id]?.buffer
        #else
        return nil
        #endif
    }
    private func r141OwnedIndexCount(_ id: BalloonID) -> Int? {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        return r141OwnedGeometry[id]?.indexCount ?? r141ReferenceContourIndices[id]?.count
        #else
        return nil
        #endif
    }

    /// 节能模式「降低速率」附带降级之一：轮廓细分级别由2降到1（`docs/power-saving-design.md`§5，
    /// 决策定案默认关，用户手动开启）。**重建全部已注册资产的网格**——细分是"建一次"的产物
    /// （`register(asset:)`顶注），改`subdivisionLevel`本身不会让已经建好的`ShapeResources`
    /// 跟着变，必须对每个已注册资产重新走一遍`register(asset:)`。
    ///
    /// 先把`assets.values`拍成数组再遍历：`register(asset:)`会写`assets[asset.shape]`，
    /// 边遍历字典边改它的值有触发"字典在被遍历时改动"运行时错误的风险（即使只是覆盖同一个键），
    /// 拍一份快照更安全。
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
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        r141ReferenceContourIndices.removeValue(forKey: snapshot.id)
        if let owned = r141OwnedGeometry[snapshot.id] { return owned.geometry }
        #endif
        var appearanceSnapshot = snapshot
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if (asset.shape == "donut" || asset.usesNC7OrdinaryExactBoundary),
           snapshot.opticalMembraneStretchPolicyIdentity == OpticalMembraneStretchPolicy.identity,
           let optical = snapshot.opticalMembraneStretchPerVertex,
           optical.count == snapshot.lambdaPerVertex.count,
           optical.allSatisfy({ $0.isFinite && $0 > 0 }) {
            appearanceSnapshot.lambdaPerVertex = optical
        }
        #endif
        var vertices = BalloonMeshBuffers.build(snapshot: appearanceSnapshot, asset: asset, windows: windows, indices: []).vertices
        let physicalBoundary = Array(vertices.prefix(mesh.boundaryCount).map(\.position))
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if asset.shape == "donut", snapshot.loopSizes == [195, 48], vertices.count == 1418 {
            let raw = vertices.map { Vector2(x: Double($0.position.x), y: Double($0.position.y)) }
            let adjusted = R140MouthEdgeRendererAdjustment.positions(shapeName: asset.shape,
                loopSizes: snapshot.loopSizes, drawToLogical: Array(vertices.indices),
                localVertices: vertices.map(\.position), triangles: asset.interior.triangles,
                source: raw)
            for index in vertices.indices {
                vertices[index].position = SIMD2(Float(adjusted[index].x), Float(adjusted[index].y))
            }
        }
        #endif
        if asset.usesNC7OrdinaryExactBoundary {
            #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
            var currentTriangles = asset.interior.triangles
            let addedInteriorSamples = snapshot.liquidSurfaces?.isEmpty == false &&
                ReferenceInteriorSampling.refine(vertices: &vertices, triangles: &currentTriangles, asset: asset)
            let currentAtlasUV = asset.interior.uv + vertices.dropFirst(asset.interior.uv.count).map {
                Vector2(x:Double($0.uv.x),y:Double($0.uv.y))
            }
            // Compute once on the original optical sampling atlas, then carry
            // this field through the existing material sampler to any new mesh.
            r141ApplyCoherentReferenceNormals(to: &vertices, triangles: currentTriangles,
                                               boundary: physicalBoundary, loopSizes: snapshot.loopSizes)
            do {
                if let current = try CurrentContourRenderData.rebuildingIfNeeded(boundary: physicalBoundary,
                    loopSizes: snapshot.loopSizes, atlasVertices: vertices, atlasTriangles: currentTriangles,
                    atlasUV: currentAtlasUV) {
                    vertices = current.renderVertices
                    currentTriangles = current.triangles
                }
                if addedInteriorSamples || currentTriangles != asset.interior.triangles {
                    let indices = currentTriangles.flatMap { $0.map(UInt32.init) }
                    let storage = indices.isEmpty ? [UInt32(0)] : indices
                    guard let buffer = device.makeBuffer(bytes: storage,
                        length: storage.count * MemoryLayout<UInt32>.stride, options: .storageModeShared) else {
                        throw NSError(domain: "R141ReferenceContour", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "Current reference contour index allocation failed"])
                    }
                    r141ReferenceContourIndices[snapshot.id] = (buffer, indices.count)
                }
            } catch {
                NSLog("R141 current reference contour render failed for %@: %@", String(snapshot.id), String(describing: error))
                return PreparedGeometry(vertices: [], physicalBoundary: physicalBoundary,
                    outlineVertices: physicalBoundary, outlineLoopSizes: snapshot.loopSizes,
                    renderFailure: String(describing: error))
            }
            #endif
            precondition(mesh.level == 0 && mesh.inserted.isEmpty,
                         "NC7 ordinary candidate requires an unsubdivided mesh")
            // Same Float boundary as the physical snapshot and BalloonHitTest.
            return PreparedGeometry(vertices: vertices, physicalBoundary: physicalBoundary,
                outlineVertices: physicalBoundary, outlineLoopSizes: snapshot.loopSizes)
        }
        let strengths = Array(vertices.prefix(mesh.boundaryCount).map { min(max(-$0.regionShape, 0), 1) })
        let nozzle = Set(asset.nozzle.vertices)
        let fixed = nozzle.union(snapshot.contactNormals.map(\.vertex))
        mesh.smoothBoundary(&vertices, passes: smoothingPasses, weight: smoothingWeight,
                            skipping: nozzle)
        let activeStrength = DeflatedRenderSmoothing.apply(to: &vertices, from: 0, asset: asset, mesh: mesh,
                                                           physicalBoundary: physicalBoundary, fixed: fixed)
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        if snapshot.shape.isCustom && snapshot.loopSizes.count > 2 {
            // At the ridges between holes, cancel opposing gradients instead of
            // normalizing their small residual into a full-strength highlight.
            let positions = vertices.map { Vector2(x: Double($0.position.x), y: Double($0.position.y)) }
            r141ApplyCoherentNormals(to: &vertices, positions: positions, triangles: asset.interior.triangles,
                distance: vertices.map { Double($0.boundaryDistance) })
        }
        #endif
        mesh.appendInserted(to: &vertices)
        let outline = activeStrength > 0
            ? DeflatedRenderSmoothing.orderedOutline(vertices: vertices, from: 0, mesh: mesh,
                                                     physicalBoundary: physicalBoundary, strengths: strengths)
            : (vertices: snapshot.vertices, loopSizes: snapshot.loopSizes)
        return PreparedGeometry(vertices: vertices, physicalBoundary: physicalBoundary,
                                outlineVertices: outline.vertices, outlineLoopSizes: outline.loopSizes)
    }

    /// 光照总强度（0关闭）。由设置注入。
    /// 散射光强度（滑块值0到1）。实际用的是`lightingGain * diffuseGainAtFullSlider`：
    /// 需求方2026-09-16实测0.18是合适的散射强度，因此把滑块0.5映射到0.18（决策132）。
    var lightingGain: Float = 0.5
    /// 设置项`AppSettings.liquidSurfaceVisible`的渲染侧镜像。关掉后即使暂停帧仍持有旧快照也不画水位。
    var liquidSurfaceVisible = true
    /// 滑块打满时的散射增益。滑块0.5 → 0.18。
    static let diffuseGainAtFullSlider: Float = 0.36
    /// 镜面高光强度（滑块值0到1），与散射分开控制（需求方2026-09-16：高光过强且不受光照强度滑块控制）。
    var specularGain: Float = 0.45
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
        for (index, other) in others.enumerated() where other.id != balloon.id {
            let d = simd_distance(other.centroid, balloon.centroid)
            let radius = sourceRadii?[index] ?? BalloonRenderer.equivalentRadius(other)
            // 超过三倍半径基本看不出来，先剔掉，省得排序整张表
            if d > radius * 4 { continue }
            candidates.append((d, (other.centroid, radius,
                                   Float(1.0), SIMD3(Float(other.color.red), Float(other.color.green), Float(other.color.blue)))))
        }
        for light in extraLights {
            let p = SIMD2(Float(light.position.x), Float(light.position.y))
            candidates.append((simd_distance(p, balloon.centroid),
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
        let pass = MTLRenderPassDescriptor()
        // 抗锯齿（1.1.0反馈第9条）：`antialiasSampleCount > 1`时画到一张私有的多重采样中间纹理，
        // 交给`storeAction = .multisampleResolve`在提交时解析回调用方给的这张单采样`texture`——
        // `CAMetalLayer`的drawable本身不支持多重采样，onscreen与offscreen两条路径因此必须共用
        // 这一套「画到MS纹理、resolve回真正的渲染目标」，不能只在其中一条路径上做。
        let patternSettings = patternOverlaySettings ?? .current
        let sampleCount = patternSettings.antialiasSampleCount > 1 ? 4 : 1
        // 无有效选中轮廓的帧继续走原先的单编码器路径。只有真实会绘制选中带时，才保留MS
        // 主目标供每球覆盖图合成。
        let needsSelectionMask = balloons.contains { balloon in
            balloon.isSelected && shapes[balloon.shape.rawValue] != nil && assets[balloon.shape.rawValue]?.vertexCount == balloon.vertices.count
        }
        let mainTarget: MTLTexture
        let useMS: Bool
        if sampleCount > 1, let ms = multisampleTexture(matching: texture, sampleCount: sampleCount) {
            mainTarget = ms
            useMS = true
            pass.colorAttachments[0].texture = ms
            if needsSelectionMask {
                pass.colorAttachments[0].storeAction = .store
            } else {
                pass.colorAttachments[0].resolveTexture = texture
                pass.colorAttachments[0].storeAction = .multisampleResolve
            }
        } else {
            mainTarget = texture
            useMS = false
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].storeAction = .store
        }
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let commands = queue.makeCommandBuffer(),
              let opticalFields = prepareR141OpticalFields(balloons: balloons, commands: commands),
              let initialEncoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        var emptyWetOutlet=SIMD2<Float>.zero
        initialEncoder.setFragmentBytes(&emptyWetOutlet,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
        // 像素格式唯一事实来源就是这张`texture`本身：CAMetalLayer的drawable纹理格式由
        // `LayerManager.makeMetalLayer`按EDR开关定，离屏预览/测试的纹理格式由调用方的
        // `MTLTextureDescriptor`定，这里只是照实读，不会有第二份「EDR开没开」的独立状态。
        let edrTarget = texture.pixelFormat == .rgba16Float
        var encoder = initialEncoder
        encoder.setFragmentTexture(r141OpticalFallback, index: 3)
        encoder.setRenderPipelineState(edrTarget ? (useMS ? pipelineEDR4x : pipelineEDR)
                                                  : (useMS ? pipelineSDR4x : pipelineSDR))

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
        var drew = false
        // 一帧一个顶点缓冲：所有气球的顶点先拼进暂存数组再一次上传，按偏移分别绘制。
        // 早先按气球轮转三个缓冲，一帧超过三只时后面的会覆盖前面还没被GPU读走的数据（既是竞态也白白上传）。
        scratch.removeAll(keepingCapacity: true)
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        r141ReferenceContourIndices.removeAll(keepingCapacity: true)
        #endif
        var draws: [(offset: Int, shape: String, selected: Bool, color: SIMD4<Float>, id: BalloonID,
                     surface: MaterialSurface, pattern: PatternSurface,
                     center: SIMD2<Float>, decor: BalloonDecor,
                     lights: [(position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>)],
                     liquidSurfaces: [LiquidSurfaceSnapshot]?, liquidSeal: SIMD4<Float>, wetOutlet: MTLBuffer?)] = []
        var outlineBalloons: [(outline: BalloonSnapshot, widthSource: BalloonSnapshot)] = []
        // Three or more balloons reuse each source radius within this surface submission.
        let lightSourceRadii = lightingGain > 0 && maxLightsPerBalloon > 0 && balloons.count > 2
            ? balloons.map(BalloonRenderer.equivalentRadius) : nil
        for b in balloons {
            // Selected payloads must use an explicitly admitted paired-buffer path.
            // Never silently reconstruct legacy geometry from their physical boundary.
            guard b.selectedHoleRenderPayload == nil else { continue }
            guard let resources = shapes[b.shape.rawValue], let asset = assets[b.shape.rawValue] else { continue }
            guard b.vertices.count == asset.vertexCount else { continue }
            let offset = scratch.count
            let geometry = prepareGeometry(snapshot: b, asset: asset, mesh: resources.mesh, windows: windows)
            guard geometry.renderFailure == nil else { return false }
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
            // 花纹与图案共用的随机种子（决策162、方案§4.2）：`decor`不是`.none`时说明这只球的类型
            // 配置了图案叠加，用它随存档持久化的种子；否则退回按`BalloonID`现算的散列——
            // 这正是「没有decor的旧存档／旧命令走原哈希」，既有PNG输出因此逐位不变。
            let seed = b.decor == BalloonDecor.none ? BalloonRenderer.patternSeed(for: b.id)
                                                    : BalloonRenderer.patternSeed(fromDecorSeed: b.decor.seed)
            let pattern = BalloonRenderer.patternSurface(b.color.pattern, base: rgba, seed: seed,
                                                        uvCentre: uvCentres[b.shape.rawValue] ?? SIMD2(0.5, 0.5))
            if pattern.isPatterned {
                // 花纹层是含色素的乳胶，遮盖力比透明球皮强：中心稍微收一点透，
                // 否则纹路会被后面的桌面透上来的光冲淡。只动中心那一档，轮廓不动。
                surface.opacity.z = Swift.min(surface.opacity.z * 1.25, surface.opacity.y)
            }
            var wetOutlet: MTLBuffer?
            if b.liquidSurfaces?.isEmpty == false, let seal=sharedWetSealVertexIndices[b.id] {
                guard let polygon=ReferenceInteriorSampling.sharedWetOutlet(vertices:b.vertices,asset:asset,seal:seal) else {
                    encoder.endEncoding(); return false
                }
                let points=[SIMD2<Float>(Float(polygon.count),0)]+polygon
                wetOutlet=points.withUnsafeBytes { raw in
                    device.makeBuffer(bytes:raw.baseAddress!,length:raw.count,options:.storageModeShared)
                }
                guard wetOutlet != nil else { encoder.endEncoding(); return false }
            }
            draws.append((offset, b.shape.rawValue, b.isSelected, rgba, b.id, surface, pattern,
                          b.centroid, b.decor,
                          lights(for: b, among: balloons, sourceRadii: lightSourceRadii), b.liquidSurfaces,
                          b.liquidSurfaces?.isEmpty == false ? ReferenceInteriorSampling.liquidSeal(vertices:b.vertices,asset:asset,effectiveIndices:sharedWetSealVertexIndices[b.id]) : .zero, wetOutlet))
        }
        if !draws.isEmpty {
            let stride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
            let bytes = scratch.count * stride
            if let vertexBuffer = buffer(forBytes: bytes) {
                scratch.withUnsafeBytes { raw in
                    vertexBuffer.contents().copyMemory(from: raw.baseAddress!, byteCount: bytes)
                }
                encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
                // 纹理**绑一次**：气球、描边、连接线、辉光全都共用这一次绑定（决策178）
                if let ink = inkTextures { encoder.setFragmentTexture(ink, index: 0) }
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
                    // 只有气球本身允许高光免钳位（决策184EDR渲染侧待办）：`makeNeutral()`会把
                    // 连接线／辉光／描边的`patternC`整个清零，这个标记不会漏到那些路径上。
                    if edrTarget { uniforms.patternC.w = 1 }
                    uniforms.tint0 = d.pattern.tints.0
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
                    // The accepted shared cavity has ONE absolute world plane. Its
                    // Core material slots need not match an old asset's UV sectors.
                    // Current draw triangles retain holes; the accepted seal excludes
                    // the exterior lip. Legacy regional liquids keep their old path.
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
                    var noOutlet=SIMD2<Float>.zero
                    encoder.setFragmentBytes(&noOutlet,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
                    if let outlet=d.wetOutlet { encoder.setFragmentBuffer(outlet,offset:0,index:2) }
                    // 图案（批次4：数据来源换成每只球的`decor`+图像库片映射；`decor == .none`时
                    // 退回`overlayForTesting`那个测试注入口，批次2/3的既有行为逐位不变）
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
                        // 曲率来源：走`overlayForTesting`兜底路径（`decor == .none`）时用批次2/3遗留的
                        // 测试专用开关`overlayCurvatureForTesting`，与既有`--overlay-preview`／单元测试
                        // 的既定行为逐位不变；走真正解析出的`decor`时用生产口径`patternCurvature`
                        // （方案§3.4：花纹与图案共用同一个强度开关，不能有第二个各管各的）。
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
                                        // 平摊 → 弧面：片元在平摊位置x处采样的是c + (x - c)·k(x)，
                                        // 要让贴片中心出现在用户拖到的那个平摊位置p，存盘的锚点就得先正向算一遍。
                                        // 闭式解，不需要迭代求逆。
                                        let k = Float(CurvedSurfaceMapping.stretch(
                                            boundaryDistance: Double(o.boundaryDistance), curvature: curvature))
                                        let arc = centre + (o.anchor - centre) * k
                                        // 尺寸同乘k：不乘的话贴在轮廓附近的图案会比摆的时候小一大截
                                        // （轮廓处k到π/2≈1.571，差五成半）
                                        let halfU = o.halfWidth * k
                                        // 半高按图像自身的高宽比算。贴片是正方的片、图原比例居中，
                                        // 两处都拉一次就会错两次，所以只在这里拉一次。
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
                    #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
                    // w bit0 keeps selection; bit1 selects owned field response.
                    if r141OwnedGeometry[d.id] != nil { uniforms.extra.w += 2 }
                    #endif
                    uniforms.opticalGrid = .zero; uniforms.opticalFrame = .zero
                    uniforms.pressureVisualHeight = pressureVisualHeightRequests[d.id]?.uniform(now: ProcessInfo.processInfo.systemUptime) ?? .zero
                    if let optical = opticalFields[d.id] {
                        uniforms.opticalGrid = optical.parameters.grid
                        uniforms.opticalFrame = optical.parameters.frame
                        encoder.setFragmentTexture(optical.texture, index: 3)
                    } else { encoder.setFragmentTexture(r141OpticalFallback, index: 3) }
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
                    encoder.setVertexBufferOffset(d.offset * stride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawIndexedPrimitives(type: .triangle, indexCount: r141OwnedIndexCount(d.id) ?? resources.indexCount,
                                                  indexType: .uint32, indexBuffer: r141OwnedIndexBuffer(d.id) ?? resources.indexBuffer, indexBufferOffset: 0)
                }
                drew = true
            }
        }
        // 同一只选中气球的三层描边在覆盖图中按通道取最大值，再一次合成。旧带片可以在凹角、
        // 孔边和气嘴相交，mask阻止的是同球同层的重复混合；不同球仍按遍历顺序source-over。
        if !outlineBalloons.isEmpty {
            encoder.endEncoding()
            let liquidRegion = shapes.values.first?.liquidRegionTexture
            var preparedMasks: [PreparedSelectionMask] = []
            for (slot, pair) in outlineBalloons.enumerated() {
                if let mask = prepareSelectionMask(pair, slot: slot, target: texture, useMS: useMS,
                                                   connectionHalfWidth: connectionHalfWidth, origin: origin, sizeMeters: sizeMeters,
                                                   commands: commands, uniforms: uniforms, ink: inkTextures, liquidRegion: liquidRegion) {
                    preparedMasks.append(mask)
                    drew = true
                }
            }
            if !preparedMasks.isEmpty {
                let compositePass = MTLRenderPassDescriptor()
                compositePass.colorAttachments[0].texture = mainTarget
                compositePass.colorAttachments[0].loadAction = .load
                compositePass.colorAttachments[0].storeAction = .store
                guard let compositeEncoder = commands.makeRenderCommandEncoder(descriptor: compositePass) else { return false }
                compositeEncoder.setRenderPipelineState(edrTarget ? (useMS ? selectionCompositeEDR4x : selectionCompositeEDR)
                                                                     : (useMS ? selectionCompositeSDR4x : selectionCompositeSDR))
                for mask in preparedMasks {
                    compositeEncoder.setScissorRect(mask.destinationScissor)
                    var compositeUniforms = uniforms
                    compositeUniforms.makeNeutral()
                    compositeUniforms.color = mask.color
                    compositeUniforms.patternA = mask.sampleTransform
                    compositeEncoder.setVertexBytes(&compositeUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    compositeEncoder.setFragmentBytes(&compositeUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    compositeEncoder.setFragmentTexture(mask.texture, index: 2)
                    compositeEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
                compositeEncoder.endEncoding()
            }
            let tailPass = MTLRenderPassDescriptor()
            tailPass.colorAttachments[0].texture = mainTarget
            tailPass.colorAttachments[0].loadAction = .load
            tailPass.colorAttachments[0].storeAction = .store
            guard let tailEncoder = commands.makeRenderCommandEncoder(descriptor: tailPass) else { return false }
            tailEncoder.setFragmentBytes(&emptyWetOutlet,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
            encoder = tailEncoder
            encoder.setFragmentTexture(r141OpticalFallback, index: 3)
            encoder.setRenderPipelineState(edrTarget ? (useMS ? pipelineEDR4x : pipelineEDR)
                                                      : (useMS ? pipelineSDR4x : pipelineSDR))
            if let ink = inkTextures { encoder.setFragmentTexture(ink, index: 0) }
        }
        if !connections.isEmpty {
            // 珠子链折线加两端渐变（决策150）。一次上传、按偏移逐根画：每根要自己的两个端点色。
            var lineVertices: [BalloonMeshBuffers.Vertex] = []
            var lineRanges: [(a: SIMD4<Float>, b: SIMD4<Float>, start: Int, count: Int)] = []
            for line in connections {
                let start = lineVertices.count
                lineVertices.append(contentsOf: BalloonRenderer.polylineBand(line.points, halfWidth: connectionHalfWidth))
                let n = lineVertices.count - start
                if n > 0 { lineRanges.append((line.colorA, line.colorB, start, n)) }
            }
            if !lineVertices.isEmpty {
                let stride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
                let bytes = lineVertices.count * stride
                if let vb = device.makeBuffer(bytes: lineVertices, length: bytes, options: .storageModeShared) {
                    // 与选中描边同一理由（决策148）：全1材质让着色器算出来的alpha就等于写进去的color.a，
                    // 不用再由材质倍率倒推魔数
                    uniforms.makeNeutral()               // 连接线不打高光、不带材质与花纹
                    encoder.setVertexBuffer(vb, offset: 0, index: 0)
                    for r in lineRanges {
                        uniforms.color = r.a
                        uniforms.colorB = r.b
                        encoder.setVertexBufferOffset(r.start * stride, index: 0)
                        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                    }
                    drew = true
                }
            }
        }
        // 窗口边缘辉光（需求4.2.3.3「窗口光照」）：以入射点为心、按距离衰减的柔和光斑，整块裁在窗口内。
        //
        // 改前画出来是一块**恒定不透明度**的实心矩形（需求方1.0.0实机第11条「照到窗口上的光是矩形块，
        // 截图为一条横跨窗口的硬边半透明带」）。真因不在上面那段3×3网格——它确实把淡出系数写进了
        // `boundaryDistance`——而在紧接着的`uniforms.makeNeutral()`：它把`material`置成(1,1,1,1)，
        // 于是顶点着色器里那两行
        //     alpha  = baseAlpha * mix(u.material.y, u.material.z, centerness)
        //     alpha *= mix(1.0, u.material.w, centerness)
        // 的`mix`两端都是1、**恒等于1**，写进去的淡出系数一个字节都没用上（`makeNeutral()`在
        // 描边与连接线那里是对的：那两处本来就要「写进去的alpha就是画出来的alpha」，决策148）。
        //
        // 修法**不动着色器**：动着色器就要重新验`--render-preview`／`--material-preview`的逐字节一致，
        // 而这里要的东西用现成的材质参数就能表达。把`material`摆成 (x=1, y=0, z=1, w=1)，上面两行化简成
        //     alpha = color.a * centerness，  centerness = pow(boundaryDistance, 0.45)
        // 所以想让某个顶点的淡出系数是`f`，往`boundaryDistance`里写`f^(1/0.45)`即可。逐顶点淡出这才接上。
        // （`extra`被`makeNeutral()`归零 ⇒ 高光增益为0 ⇒ 片元里`gain`恒为0，
        //   最终 rgb = 气球色 × alpha、alphaOut = alpha，正好是预乘的source-over。）
        if !glows.isEmpty {
            var spotVertices: [BalloonMeshBuffers.Vertex] = []
            var spotRanges: [(color: SIMD4<Float>, start: Int, count: Int)] = []
            for glow in glows {
                let axis = glow.b - glow.a
                let length = axis.length
                guard length > 1e-6, glow.halfWidth > 1e-6 else { continue }
                let tangent = axis * (1.0 / length)
                // 内法向：切向逆时针转90°。`WindowEdgeLighting.glows`按这个约定摆a→b的次序，
                // 所以渲染器不需要认识窗口矩形就知道该往哪一侧铺——「裁在窗口内」是那边构造出来的。
                let normal = Vector2(x: -tangent.y, y: tangent.x)
                let start = spotVertices.count
                // 第14条：往窗口外也铺一段，光斑跨在边线上而不是整块塞进窗口内部
                let outward = glow.halfWidth * glowOutwardFraction
                spotVertices.append(contentsOf:
                    BalloonRenderer.spotMesh(center: (glow.a + glow.b) * 0.5, tangent: tangent, normal: normal,
                                             halfLength: length * 0.5, depth: glow.halfWidth, outward: outward))
                let count = spotVertices.count - start
                if count > 0 { spotRanges.append((glow.color, start, count)) }
            }
            if !spotVertices.isEmpty {
                let stride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
                let bytes = spotVertices.count * stride
                if let vb = device.makeBuffer(bytes: spotVertices, length: bytes, options: .storageModeShared) {
                    uniforms.makeNeutral()
                    // 见上：y=0、z=1让`mix`退化成`centerness`本身，逐顶点淡出才真的作用在alpha上
                    uniforms.material = SIMD4(1, 0, 1, 1)
                    encoder.setVertexBuffer(vb, offset: 0, index: 0)
                    for r in spotRanges {
                        uniforms.color = r.color
                        uniforms.colorB = r.color
                        encoder.setVertexBufferOffset(r.start * stride, index: 0)
                        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                    }
                    drew = true
                }
            }
        }
        encoder.endEncoding()
        if useMS && needsSelectionMask {
            let resolvePass = MTLRenderPassDescriptor()
            resolvePass.colorAttachments[0].texture = mainTarget
            resolvePass.colorAttachments[0].resolveTexture = texture
            resolvePass.colorAttachments[0].loadAction = .load
            resolvePass.colorAttachments[0].storeAction = .multisampleResolve
            guard let resolveEncoder = commands.makeRenderCommandEncoder(descriptor: resolvePass) else { return false }
            resolveEncoder.endEncoding()
        }
        commands.addCompletedHandler { [weak self] buffer in
            let gpu = buffer.gpuEndTime - buffer.gpuStartTime
            if gpu > 0 { self?.lastGPUSeconds = gpu }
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
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        // An empty scene still submits a transparent clear, including offscreen startup.
        let clearsEmptyFrame = balloons.isEmpty && connections.isEmpty && glows.isEmpty
        #else
        let clearsEmptyFrame = false
        #endif
        if present == nil && pipelineObservationEnabled { pipelineOffscreenCompletion = nil }
        commands.commit()
        if present == nil {
            commands.waitUntilCompleted()
            if pipelineObservationEnabled {
                pipelineOffscreenCompletion = (CACurrentMediaTime(), (drew || clearsEmptyFrame) && commands.status == .completed)
            }
            let gpu = commands.gpuEndTime - commands.gpuStartTime
            if gpu > 0 { lastGPUSeconds = gpu }
        }
        return drew || (clearsEmptyFrame && (present != nil || commands.status == .completed))
    }

    /// 轮转使用的顶点缓冲（三重缓冲，避免与GPU读取冲突）。
    private func buffer(forBytes bytes: Int) -> MTLBuffer? {
        if vertexBuffers.count < 3 {
            guard let b = device.makeBuffer(length: Swift.max(bytes, 1 << 16), options: .storageModeShared) else { return nil }
            vertexBuffers.append(b)
            return b
        }
        bufferIndex = (bufferIndex + 1) % vertexBuffers.count
        if vertexBuffers[bufferIndex].length < bytes {
            guard let b = device.makeBuffer(length: bytes * 2, options: .storageModeShared) else { return nil }
            vertexBuffers[bufferIndex] = b
        }
        return vertexBuffers[bufferIndex]
    }

    /// 槽位与本帧选中轮廓顺序一一对应。尺寸相同则跨帧复用，尺寸变化只替换那一只球的资源。
    private func selectionMaskTextures(slot: Int, width: Int, height: Int, sampleCount: Int) -> SelectionMaskTextures? {
        while selectionMasks.count <= slot { selectionMasks.append(nil) }
        if let existing = selectionMasks[slot], existing.width == width, existing.height == height,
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
            descriptor.storageMode = .memoryless
            descriptor.usage = [.renderTarget]
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            multisample = texture
        }
        let textures = SelectionMaskTextures(resolve: resolve, multisample: multisample,
                                             width: width, height: height, sampleCount: sampleCount)
        selectionMasks[slot] = textures
        return textures
    }

    /// 先把一只球的三层选中带写进裁剪后的RGB覆盖图。不同球的mask都完成后才打开一次主目标编码器合成，
    /// 避免每球整张MSAA目标store/load。mask局部投影与主目标像素网格严格对齐，保留原来的1px余量。
    private func prepareSelectionMask(_ pair: (outline: BalloonSnapshot, widthSource: BalloonSnapshot), slot: Int,
                                      target: MTLTexture, useMS: Bool, connectionHalfWidth: Double,
                                      origin: Vector2, sizeMeters: Vector2, commands: MTLCommandBuffer,
                                      uniforms: Uniforms, ink: MTLTexture?, liquidRegion: MTLTexture?) -> PreparedSelectionMask? {
        let solid = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionOuterBandFraction,
                                                       minimum: connectionHalfWidth)
        let glowWidth = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionGlowFraction,
                                                           minimum: connectionHalfWidth * 3)
        let layers: [(SIMD4<Float>, SIMD4<Float>, [BalloonMeshBuffers.Vertex])] = [
            (SIMD4(1, 0, 0, Float(BalloonRenderer.selectionGlowAlpha)), SIMD4(1, 0, 0, 0),
             BalloonRenderer.selectionBand(pair.outline, width: glowWidth, side: -1, from: solid, fadeOutward: true)),
            (SIMD4(0, 1, 0, Float(BalloonRenderer.selectionOuterAlpha)), SIMD4(0, 1, 0, Float(BalloonRenderer.selectionOuterAlpha)),
             BalloonRenderer.selectionBand(pair.outline, width: solid, side: -1)),
            (SIMD4(0, 0, 1, Float(BalloonRenderer.selectionInnerAlpha)), SIMD4(0, 0, 1, Float(BalloonRenderer.selectionInnerAlpha)),
             BalloonRenderer.selectionBand(pair.outline,
                                           width: BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionInnerBandFraction,
                                                                                    minimum: connectionHalfWidth), side: 1))
        ]
        let all = layers.flatMap(\.2)
        guard !all.isEmpty, let vertexBuffer = device.makeBuffer(bytes: all,
                                                                   length: all.count * MemoryLayout<BalloonMeshBuffers.Vertex>.stride,
                                                                   options: .storageModeShared) else { return nil }
        // 包围框走一次遍历、直接取分量。`map(\.x)`这种key path形式不会被特化，在这里的
        // 数万个带片顶点上比单次遍历慢一个数量级，而且每次`map`还要多分配一个中间数组。
        var minX = Float.greatestFiniteMagnitude, maxX = -Float.greatestFiniteMagnitude
        var minY = Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
        for vertex in all {
            let p = vertex.position
            minX = Swift.min(minX, p.x); maxX = Swift.max(maxX, p.x)
            minY = Swift.min(minY, p.y); maxY = Swift.max(maxY, p.y)
        }
        let x0 = Swift.max(0, Swift.min(target.width - 1, Int(floor((Double(minX) - origin.x) / sizeMeters.x * Double(target.width))) - 1))
        let x1 = Swift.max(x0 + 1, Swift.min(target.width, Int(ceil((Double(maxX) - origin.x) / sizeMeters.x * Double(target.width))) + 1))
        let y0 = Swift.max(0, Swift.min(target.height - 1, Int(floor((origin.y + sizeMeters.y - Double(maxY)) / sizeMeters.y * Double(target.height))) - 1))
        let y1 = Swift.max(y0 + 1, Swift.min(target.height, Int(ceil((origin.y + sizeMeters.y - Double(minY)) / sizeMeters.y * Double(target.height))) + 1))
        let scissor = MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        let maskSampleCount = useMS ? 4 : 1
        guard let textures = selectionMaskTextures(slot: slot, width: scissor.width, height: scissor.height,
                                                    sampleCount: maskSampleCount) else { return nil }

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
        guard let maskEncoder = commands.makeRenderCommandEncoder(descriptor: maskPass) else { return nil }
        var emptyWetOutlet=SIMD2<Float>.zero
        maskEncoder.setFragmentBytes(&emptyWetOutlet,length:MemoryLayout<SIMD2<Float>>.stride,index:2)
        maskEncoder.setFragmentTexture(r141OpticalFallback, index: 3)
        maskEncoder.setRenderPipelineState(textures.multisample == nil ? selectionMaskPipeline : selectionMaskPipeline4x)
        maskEncoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        if let ink { maskEncoder.setFragmentTexture(ink, index: 0) }
        if let liquidRegion { maskEncoder.setFragmentTexture(liquidRegion, index: 1) }
        var maskUniforms = uniforms
        maskUniforms.makeNeutral()
        let cropOrigin = Vector2(x: origin.x + Double(x0) / Double(target.width) * sizeMeters.x,
                                 y: origin.y + Double(target.height - y1) / Double(target.height) * sizeMeters.y)
        let cropSize = Vector2(x: Double(scissor.width) / Double(target.width) * sizeMeters.x,
                               y: Double(scissor.height) / Double(target.height) * sizeMeters.y)
        maskUniforms.originAndScale = SIMD4(Float(cropOrigin.x), Float(cropOrigin.y),
                                            Float(1.0 / cropSize.x), Float(1.0 / cropSize.y))
        var offset = 0
        for layer in layers {
            maskUniforms.color = layer.0
            maskUniforms.colorB = layer.1
            maskEncoder.setVertexBufferOffset(offset * MemoryLayout<BalloonMeshBuffers.Vertex>.stride, index: 0)
            maskEncoder.setVertexBytes(&maskUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            maskEncoder.setFragmentBytes(&maskUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            maskEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: layer.2.count)
            offset += layer.2.count
        }
        maskEncoder.endEncoding()
        return PreparedSelectionMask(texture: textures.resolve, destinationScissor: scissor,
                                     sampleTransform: SIMD4(Float(x0) / Float(target.width), Float(y0) / Float(target.height),
                                                                Float(target.width) / Float(scissor.width), Float(target.height) / Float(scissor.height)),
                                     color: SIMD4(Float(pair.outline.color.red), Float(pair.outline.color.green), Float(pair.outline.color.blue), 1))
    }

    /// 与`resolveTarget`同尺寸、同像素格式的多重采样中间纹理，尺寸或格式变了才重建（1.1.0描边与轮廓渲染轨抗锯齿）。
    /// `CAMetalLayer`的drawable纹理不支持多重采样，所以这张纹理必须是独立分配的私有纹理，
    /// 渲染结束时由`storeAction = .multisampleResolve`解析回`resolveTarget`。
    private func multisampleTexture(matching resolveTarget: MTLTexture, sampleCount: Int) -> MTLTexture? {
        let key = (resolveTarget.width, resolveTarget.height, resolveTarget.pixelFormat)
        if let existing = multisampleTexture, let existingKey = multisampleKey, existingKey == key {
            return existing
        }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DMultisample
        descriptor.pixelFormat = resolveTarget.pixelFormat
        descriptor.width = resolveTarget.width
        descriptor.height = resolveTarget.height
        descriptor.sampleCount = sampleCount
        descriptor.storageMode = .private
        descriptor.usage = [.renderTarget]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        multisampleTexture = texture
        multisampleKey = key
        return texture
    }
}

#endif

#if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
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
#endif


// Render-only candidate: a current-snapshot signed optical-height field.
// No pose cache and no changes to physical or coverage geometry.
private struct R141OpticalParameters {
    var grid: SIMD4<Float> = .zero // local min.xy, grid step.zw
    var frame: SIMD4<Float> = .zero // world anchor.xy, depth scale.z, epsilon.w
}
private struct R141OpticalEdge {
    var endpoints: SIMD4<Float>
    var optical: SIMD4<Float> // endpoint optical lambdas; remaining lanes reserved
}
private struct R141OpticalField {
    let texture: MTLTexture
    let parameters: R141OpticalParameters
}
private enum R141ContinuousOptics {
    // Approved product optical path. Clean launches must retain it;
    // explicit 0 is the legacy diagnostic opt-out only.
    static let enabled = ProcessInfo.processInfo.environment["BALLOON_R141_CONTINUOUS_OPTICAL_FIELD"] != "0"
    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    // Same compact C2 scalar for every shape, applied after existing normal
    // construction. OFF/outside support returns the old normal exactly.
    inline float3 r141PressureVisualNormal(float3 n,float2 p,float4 request) {
        float radius=request.z, amplitude=request.w;
        if(radius<=0.0 || amplitude==0.0) return n;
        float2 d=p-request.xy;
        float rr=radius*radius,t=dot(d,d)/rr;
        if(t>=1.0) return n;
        float q=1.0-t;
        float2 gradient=(6.0*amplitude*q*q/rr)*d;
        float3 adjusted=float3(n.xy-n.z*gradient,n.z);
        float squared=dot(adjusted,adjusted);
        return squared>0.0 ? adjusted*rsqrt(squared):n;
    }
    struct R141OpticalParameters { float4 grid; float4 frame; };
    struct R141OpticalEdge { float4 endpoints; float4 optical; };
    struct R141OpticalSample { float3 normal; float cn; float lambda; };
    kernel void r141PrepareOpticalField(device const R141OpticalEdge *edges [[buffer(0)]],
        constant R141OpticalParameters &g [[buffer(1)]],
        constant uint &edgeCount [[buffer(2)]],
        texture2d<float, access::write> field [[texture(0)]],
        uint2 id [[thread_position_in_grid]]) {
        if (id.x>=field.get_width() || id.y>=field.get_height()) return;
        float2 p=g.grid.xy+float2(id)*g.grid.zw;
        float potential=0.0, opticalPotential=0.0; bool inside=false;
        for(uint i=0;i<edgeCount;++i) {
            float2 a=edges[i].endpoints.xy,b=edges[i].endpoints.zw,v=b-a;
            float len=length(v);
            if(len<=0.0) continue;
            float2 u=v/len,delta=p-a;
            float t=dot(delta,u);
            float2 perpendicular=delta-t*u;
            float r2=dot(perpendicular,perpendicular)+g.frame.w*g.frame.w;
            float r=sqrt(r2);
            float integral=atan2(len*r,r2+t*(t-len))/r;
            potential+=integral;
            float lambdaA=edges[i].optical.x, lambdaB=edges[i].optical.y;
            // Positive boundary-potential extension of optical lambda, not a
            // reconstruction of the old interior material samples.
            float weighted=lambdaA*integral;
            if(lambdaA!=lambdaB) {
                float moment=t*integral+0.5*log((r2+(len-t)*(len-t))/(r2+t*t));
                moment=clamp(moment,0.0,len*integral); // bound roundoff in first moment
                weighted+=(lambdaB-lambdaA)*moment/len;
            }
            opticalPotential+=weighted;
            if((a.y>p.y)!=(b.y>p.y)) {
                float crossing=a.x+(p.y-a.y)*(b.x-a.x)/(b.y-a.y);
                if(p.x<crossing) inside=!inside;
            }
        }
        float q=(inside ? 1.0 : -1.0)/max(potential,1e-20);
        field.write(float4(q,opticalPotential/max(potential,1e-20),0,1),id);
    }
    // One 64-thread workgroup, 4096 reads and writes. No CPU readback or
    // cross-frame state. Uniform normalization, never used for real coverage.
    kernel void r141NormalizeOpticalField(texture2d<float, access::read_write> field [[texture(0)]],
        uint lane [[thread_index_in_threadgroup]]) {
        threadgroup float maxima[64];
        float m=0.0;
        for(uint k=lane;k<4096;k+=64) m=max(m,field.read(uint2(k%64,k/64)).r);
        maxima[lane]=m;
        threadgroup_barrier(mem_flags::mem_threadgroup);
        for(uint stride=32;stride>0;stride>>=1) {
            if(lane<stride) maxima[lane]=max(maxima[lane],maxima[lane+stride]);
            threadgroup_barrier(mem_flags::mem_threadgroup);
        }
        float scale=max(maxima[0],1e-20);
        for(uint k=lane;k<4096;k+=64) {
            uint2 p=uint2(k%64,k/64); float4 value=field.read(p);
            value.z=scale; field.write(value,p);
        }
    }
    inline float4 r141Cubic(float t) {
        float t2=t*t,t3=t2*t;
        return float4(-.5*t+t2-.5*t3,1-2.5*t2+1.5*t3,
                      .5*t+2*t2-1.5*t3,-.5*t2+.5*t3);
    }
    inline float4 r141CubicDerivative(float t) {
        float t2=t*t;
        return float4(-.5+2*t-1.5*t2,-5*t+4.5*t2,.5+4*t-4.5*t2,-t+1.5*t2);
    }
    inline R141OpticalSample r141SampleOpticalField(texture2d<float, access::read> field,
        float2 worldPosition,float4 grid,float4 frame) {
        float2 s=(worldPosition-frame.xy-grid.xy)/grid.zw;
        int2 cell=int2(floor(s));float2 f=s-float2(cell);
        float4 wx=r141Cubic(f.x),wy=r141Cubic(f.y);
        float4 dx=r141CubicDerivative(f.x),dy=r141CubicDerivative(f.y);
        float q=0,qx=0,qy=0,lambda=0;
        float scale=max(field.read(uint2(0)).z,1e-20);
        int2 maximum=int2(field.get_width()-1,field.get_height()-1);
        for(int j=0;j<4;++j) for(int i=0;i<4;++i) {
            int2 c=clamp(cell+int2(i-1,j-1),int2(0),maximum);
            float4 value=field.read(uint2(c)); float z=value.r;
            lambda+=value.g*wx[i]*wy[j];
            q+=z*wx[i]*wy[j];qx+=z*dx[i]*wy[j];qy+=z*wx[i]*dy[j];
        }
        // h=depthScale*sqrt(q). Differentiate this SAME scalar, not a
        // separately interpolated normal. Coverage/mask do not read q.
        float3 raw=float3(-frame.z*qx/grid.z,-frame.z*qy/grid.w,2*sqrt(max(q,0.0)));
        float squared=dot(raw,raw);
        R141OpticalSample result;
        result.normal=squared>1e-20 ? raw*rsqrt(squared) : float3(0,0,1);
        result.cn=clamp(q/scale,0.0,1.0);
        result.lambda=max(lambda,1.0);
        return result;
    }
    """
}

extension BalloonRenderer {
    private func prepareR141OpticalFields(balloons: [BalloonSnapshot],
                                          commands: MTLCommandBuffer) -> [BalloonID: R141OpticalField]? {
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
        guard R141ContinuousOptics.enabled else { return [:] }
        let selected = balloons.filter { $0.shape == .donut && r141OwnedGeometry[$0.id] != nil }
        guard !selected.isEmpty else { return [:] }
        guard let pipeline = r141OpticalPipeline, let normalize = r141OpticalNormalizePipeline,
              let encoder = commands.makeComputeCommandEncoder() else { return nil }
        encoder.label = "R141 fixed 64x64 optical field"
        encoder.setComputePipelineState(pipeline)
        defer { encoder.endEncoding() }
        var result: [BalloonID: R141OpticalField] = [:]
        for b in selected {
            guard let geometry = r141OwnedGeometry[b.id]?.geometry else { return nil }
            let points = geometry.physicalBoundary
            guard !points.isEmpty, b.loopSizes.allSatisfy({ $0 >= 3 }),
                  b.loopSizes.reduce(0,+) == points.count,
                  points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
                  geometry.vertices.count >= points.count else { return nil }
            // Owned geometry places the physical contour first. Read the same
            // optical lambda lane uploaded to the vertex shader, not mechanical lambda.
            let lambdas = geometry.vertices.prefix(points.count).map { $0.lambda }
            guard lambdas.allSatisfy({ $0.isFinite }) else { return nil }
            var low = points[0], high = points[0]
            for p in points { low = simd_min(low,p); high = simd_max(high,p) }
            let span = high-low, maximum = Swift.max(span.x,span.y)
            guard span.x > 0, span.y > 0, maximum.isFinite else { return nil }
            // Body AABB lies at grid nodes 2...61, leaving two guard nodes.
            let step = span / Float(59)
            var parameters = R141OpticalParameters(
                grid: SIMD4(-2*step.x,-2*step.y,step.x,step.y),
                frame: SIMD4(low.x,low.y,0.69*sqrt(maximum),maximum/640))
            var edges: [R141OpticalEdge] = []
            edges.reserveCapacity(points.count)
            var offset = 0
            for count in b.loopSizes {
                for i in 0..<count {
                    let a = points[offset+i]-low, c = points[offset+(i+1)%count]-low
                    edges.append(R141OpticalEdge(endpoints: SIMD4(a.x,a.y,c.x,c.y),
                        optical: SIMD4(lambdas[offset+i],lambdas[offset+(i+1)%count],0,0)))
                }
                offset += count
            }
            guard let buffer = device.makeBuffer(bytes: edges,
                length: edges.count*MemoryLayout<R141OpticalEdge>.stride, options: .storageModeShared) else { return nil }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float,
                width: 64, height: 64, mipmapped: false)
            descriptor.storageMode = .private
            descriptor.usage = [.shaderRead,.shaderWrite]
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            texture.label = "R141 current optical q lambda normalization"
            encoder.setComputePipelineState(pipeline)
            var edgeCount = UInt32(edges.count)
            encoder.setBuffer(buffer, offset: 0, index: 0)
            encoder.setBytes(&parameters, length: MemoryLayout<R141OpticalParameters>.stride, index: 1)
            encoder.setBytes(&edgeCount, length: MemoryLayout<UInt32>.stride, index: 2)
            encoder.setTexture(texture, index: 0)
            encoder.dispatchThreadgroups(MTLSize(width: 8,height: 8,depth: 1),
                threadsPerThreadgroup: MTLSize(width: 8,height: 8,depth: 1))
            encoder.memoryBarrier(scope: .textures)
            encoder.setComputePipelineState(normalize)
            encoder.dispatchThreadgroups(MTLSize(width: 1,height: 1,depth: 1),
                threadsPerThreadgroup: MTLSize(width: 64,height: 1,depth: 1))
            result[b.id] = R141OpticalField(texture: texture, parameters: parameters)
        }
        return result
        #else
        return [:]
        #endif
    }
}
