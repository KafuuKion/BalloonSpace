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
        /// 光源位置与半径：xy位置（米）、z影响半径（米）、w强度。
        var lightPositions: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                             SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        /// 光源颜色（rgb）。
        var lightColors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                          SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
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
    }

    /// 建`CAMetalLayer`的表面要用同一个设备（不设`device`时`nextDrawable()`直接返回nil，一帧都画不出来）。
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    /// 每形状的索引缓冲与细分网格（资产注册时建一次）。
    private var shapes: [String: ShapeResources] = [:]
    /// 每形状的资产（供`BalloonMeshBuffers.build`用）。
    private var assets: [String: BalloonMeshAsset] = [:]
    /// 复用的顶点暂存与GPU缓冲（每帧重写，避免每帧分配）。
    private var scratch: [BalloonMeshBuffers.Vertex] = []
    private var vertexBuffers: [MTLBuffer] = []
    private var bufferIndex = 0
    /// 上一帧的GPU耗时（秒），供性能记录用。
    private(set) var lastGPUSeconds: Double = 0
    /// 细分级别（决策65：一到两级）。
    var subdivisionLevel = 2
    /// 轮廓预平滑的遍数与权重（决策72：去掉颈根带末端的折角；插值样条本身穿过折角点，去不掉）。
    var smoothingPasses = 2
    var smoothingWeight: Float = 0.35

    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4 originAndScale;
        float4 color;
        float4 colorB;         // 渐变另一端（决策150）；非渐变路径与color相同
        float4 material;
        float4 centerAndLights;
        float4 extra;          // x = 镜面高光增益（辉光与连接线取0）
        float4 lightPositions[8];
        float4 lightColors[8];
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
        // 伪法线与向光方向（决策124）：把气球当成鼓起的曲面，轮廓处法线躺平朝外、中心处朝向观察者。
        // 放到片元里插值再算高光，放在顶点里算会因为网格分辨率而出现明显的刻面。
        float3 normal;
        float3 lightDir;
        float specular;
        /// 到边界的归一化距离，片元里用它的屏幕空间梯度求面内法向（决策136）。
        float boundary;
    };

    vertex VertexOut balloonVertex(uint vid [[vertex_id]],
                                   const device VertexIn *vertices [[buffer(0)]],
                                   constant Uniforms &u [[buffer(1)]]) {
        VertexIn v = vertices[vid];
        float2 local = (v.position - u.originAndScale.xy) * u.originAndScale.zw;
        VertexOut out;
        out.position = float4(local * 2.0 - 1.0, 0.0, 1.0);
        // 球皮厚度t = t0 / λ²：越薄越透。λ_std≈4.35处约为0.6，极限处更透。
        float lambda = max(v.lambda, 1.0);
        float thickness = 1.0 / (lambda * lambda);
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
        float alpha = baseAlpha * mix(u.material.y, u.material.z, centerness);
        // 用户指定的透明度只作用于气球中间部分，轮廓边缘保持不透明（需求4.1.4.2）
        alpha *= mix(1.0, u.material.w, centerness);
        alpha = clamp(alpha, 0.0, 1.0);
        float3 rgb = tint.rgb;

        // 气球之间的反射与透射光（需求4.2.3.3）：邻近气球（与可选的窗口）作为面光源，
        // 朝向光源的一侧受光最强，近轮廓处最明显（球皮在那里最薄、也最贴近对方）。
        int lightCount = int(u.centerAndLights.z);
        float lightGain = u.centerAndLights.w;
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
            rgb += received * lightGain;
        }
        out.color = float4(min(rgb, float3(1.0)), alpha);
        // 伪法线：nz随centerness升高，面内分量沿外向方向。轮廓处nz=0（掠射），中心处nz=1（正对观察者）。
        // nz用centerness的平方根再过一道smoothstep：平方根让法线离开轮廓后更快转向观察者、高光斑紧凑
        // （线性时会拖成彗尾），smoothstep抹掉网格插值带来的折痕（需求方2026-09-16「高光有涂抹感」）。
        float nz = smoothstep(0.0, 1.0, sqrt(clamp(centerness, 0.0, 1.0)));
        // 面内分量留到片元里按boundaryDistance的梯度求（决策136）：
        // 这里原来用「相对质心的外向」，孔洞内圈的外向恰好相反（指向质心），
        // 于是donut内圈的明暗整个翻过来，看着像气球内陷（需求方2026-09-16截图）。
        out.normal = float3(v.inPlaneNormal * sqrt(max(1.0 - nz * nz, 0.0)), nz);
        out.boundary = cn;
        // 向光方向取**固定的世界方向**（由全局光源给出，存在extra.yz）。
        // 原来取lightPositions[0]，而那个列表是按距离排序的**邻近气球**：最近的邻居一换，
        // 光源方向就翻，高光瞬移到气球另一边（需求方2026-09-16）。邻球的光仍然按漫射项参与，
        // 只是不再决定高光的位置。
        out.lightDir = normalize(float3(u.extra.y, u.extra.z, 0.63));
        // 高光强度随材质与**拉伸程度**走：未拉伸的乳胶厚而哑，反光本来就弱（需求方2026-09-16）。
        float stretch = smoothstep(1.35, 3.0, max(v.lambda, 1.0));
        out.specular = u.extra.x * stretch;
        return out;
    }

    fragment float4 balloonFragment(VertexOut in [[stage_in]]) {
        // 面内法向由顶点属性插值而来（决策136）：它是 -∇boundaryDistance，
        // 外圈朝外、孔洞内圈朝内都对；片元里用dfdx现算会逐三角形常量化，表面出现三角面片感。
        float3 n = normalize(float3(in.normal.xy, max(in.normal.z, 1e-3)));
        float3 l = normalize(in.lightDir);
        float3 viewDir = float3(0.0, 0.0, 1.0);
        float3 h = normalize(l + viewDir);
        // 主高光：小而锐的亮斑
        float nh = max(dot(n, h), 0.0);
        float spec = pow(nh, 40.0) * 0.62;
        // 宽一档的次高光：让整个受光面有过渡，而不是一个孤立的点
        spec += pow(nh, 8.0) * 0.13;
        // 边缘光：掠射处（nz小）更亮，真实气球的轮廓一圈就是这么亮起来的
        float rim = pow(1.0 - clamp(n.z, 0.0, 1.0), 3.0) * 0.18 * max(dot(n, l) * 0.5 + 0.5, 0.0);
        float gain = (spec + rim) * in.specular;
        // 高光是加在已经预乘过的颜色上的加性光：它让球皮更亮，但不改变遮挡关系
        float a = in.color.a;
        float3 rgb = in.color.rgb * a + float3(gain) * (0.35 + 0.65 * a);
        return float4(min(rgb, float3(1.0)), min(a + gain * 0.35, 1.0));
    }
    """

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let library = try device.makeLibrary(source: BalloonRenderer.shaderSource, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "balloonVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "balloonFragment")
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            // 预乘alpha的source-over：片元已经乘好alpha
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("BalloonRenderer: 管线创建失败 \\(error)")
            return nil
        }
    }

    /// 注册资产（`WorldCommand.registerMesh`同时做）：建一次细分网格与索引缓冲。
    func register(asset: BalloonMeshAsset) {
        let mesh = BalloonRenderMesh.build(asset: asset, level: subdivisionLevel)
        let bytes = mesh.indices.count * MemoryLayout<UInt32>.stride
        guard bytes > 0, let buffer = device.makeBuffer(bytes: mesh.indices, length: bytes, options: .storageModeShared) else { return }
        shapes[asset.shape] = ShapeResources(mesh: mesh, indexBuffer: buffer, indexCount: mesh.indices.count)
        assets[asset.shape] = asset
    }

    var registeredShapes: Set<String> { Set(assets.keys) }

    /// 光照总强度（0关闭）。由设置注入。
    /// 散射光强度（滑块值0到1）。实际用的是`lightingGain * diffuseGainAtFullSlider`：
    /// 需求方2026-09-16实测0.18是合适的散射强度，因此把滑块0.5映射到0.18（决策132）。
    var lightingGain: Float = 0.5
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

    /// 沿一条**开口折线**铺一条居中的带子（两侧各`halfWidth`），拐角用miter（决策150）。
    /// 每个顶点的`uv.x`写沿弧长的归一化参数，着色器据此在两端颜色之间混合。
    /// 与`selectionBand`的区别：那条是单侧带、闭合环；这条居中、不闭合，所以两端顶点直接用相邻段法向。
    static func polylineBand(_ pts: [Vector2], halfWidth: Double) -> [BalloonMeshBuffers.Vertex] {
        guard pts.count >= 2, halfWidth > 0 else { return [] }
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
        var offset = [Vector2](repeating: .zero, count: n)
        for k in 0..<n {
            if k == 0 { offset[0] = normal[0] * halfWidth; continue }
            if k == n - 1 { offset[k] = normal[n - 2] * halfWidth; continue }
            var m = normal[k - 1] + normal[k]
            let mLen = m.length
            if mLen < 1e-9 { m = normal[k] } else { m = m * (1.0 / mLen) }
            let cosHalf = m.dot(normal[k])
            let scale = cosHalf > 1e-3 ? Swift.min(1.0 / cosHalf, 3.0) : 3.0
            offset[k] = m * (halfWidth * scale)
        }
        var out: [BalloonMeshBuffers.Vertex] = []
        out.reserveCapacity((n - 1) * 6)
        func vertex(_ p: Vector2, _ t: Double) -> BalloonMeshBuffers.Vertex {
            BalloonMeshBuffers.Vertex(position: SIMD2(Float(p.x), Float(p.y)),
                                      uv: SIMD2(Float(t), 0), lambda: 1, boundaryDistance: 1, regionShape: 0)
        }
        for k in 0..<(n - 1) {
            let t0 = arc[k] / total, t1 = arc[k + 1] / total
            let a0 = pts[k] - offset[k], a1 = pts[k] + offset[k]
            let b0 = pts[k + 1] - offset[k + 1], b1 = pts[k + 1] + offset[k + 1]
            out.append(contentsOf: [vertex(a0, t0), vertex(a1, t0), vertex(b0, t1),
                                    vertex(b0, t1), vertex(a1, t0), vertex(b1, t1)])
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
    /// 拐角用相邻两条边法向的角平分（miter），而不是逐段独立的四边形：独立四边形在凸角留楔形缺口、
    /// 在凹角重叠，原来不透明度0.9856时看不出来，降到0.80之后凹角的双重混合会变成肉眼可见的亮块。
    /// miter长度设上限，锐角处退化成斜接，免得尖角甩出一根长刺。
    /// `fadeOutward`为真时把「弧长参数」`uv.x`写成轮廓侧0、偏移侧1，
    /// 于是着色器里那条既有的`mix(color, colorB, uv.x)`（决策150的两端渐变）直接变成一条横跨带宽的淡出。
    /// 不需要新的管线或新的着色器分支；`fadeOutward`为假时`uv.x`恒为0、`mix`恒等，行为逐位不变。
    /// `from`是带子靠轮廓那一侧离轮廓的距离（米）：0就是贴着轮廓，正数是一条悬空的环带，
    /// 外发光用它让自己整条都在实带之外，于是实带的不透明度仍然精确等于`selectionOuterAlpha`。
    static func selectionBand(_ b: BalloonSnapshot, width: Double, side: Double,
                              from: Double = 0, fadeOutward: Bool = false) -> [BalloonMeshBuffers.Vertex] {
        var out: [BalloonMeshBuffers.Vertex] = []
        var start = 0
        for count in b.loopSizes {
            defer { start += count }
            guard count >= 3, start + count <= b.vertices.count else { continue }
            let pts = (0..<count).map { k -> Vector2 in
                let v = b.vertices[start + k]
                return Vector2(x: Double(v.x), y: Double(v.y))
            }
            // 每条边的材料侧单位法向
            var edgeNormal = [Vector2](repeating: .zero, count: count)
            for k in 0..<count {
                let d = pts[(k + 1) % count] - pts[k]
                let len = d.length
                edgeNormal[k] = len < 1e-12 ? .zero : Vector2(x: -d.y / len, y: d.x / len)
            }
            // 每个顶点的偏移：前后两条边法向的角平分，长度按1/cos(半角)伸长，上限3倍带宽
            var near = [Vector2](repeating: .zero, count: count)
            var far = [Vector2](repeating: .zero, count: count)
            for k in 0..<count {
                let nPrev = edgeNormal[(k + count - 1) % count]
                let nNext = edgeNormal[k]
                var m = nPrev + nNext
                let mLen = m.length
                if mLen < 1e-9 { m = nNext } else { m = m * (1.0 / mLen) }
                let cosHalf = m.dot(nNext)
                let scale = cosHalf > 1e-3 ? Swift.min(1.0 / cosHalf, 3.0) : 3.0
                near[k] = m * (from * scale * side)
                far[k] = m * ((from + width) * scale * side)
            }
            out.reserveCapacity(out.count + count * 6)
            for k in 0..<count {
                let j = (k + 1) % count
                let a0 = pts[k] + near[k], a1 = pts[k] + far[k]
                let b0 = pts[j] + near[j], b1 = pts[j] + far[j]
                // 轮廓上的点取0、偏移出去的点取1；三角形顺序是[a0, a1, b0, b0, a1, b1]
                let t: [Float] = fadeOutward ? [0, 1, 0, 0, 1, 1] : [0, 0, 0, 0, 0, 0]
                for (i, c) in [a0, a1, b0, b0, a1, b1].enumerated() {
                    out.append(BalloonMeshBuffers.Vertex(position: SIMD2(Float(c.x), Float(c.y)),
                                                         uv: SIMD2(t[i], 0), lambda: 1,
                                                         boundaryDistance: 1, regionShape: 0))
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

    /// 材质到着色参数（需求4.1.4.2的四选一；正式光照在P7）。
    /// 返回(不透明度倍率, **轮廓处**不透明度倍率, **中心**不透明度倍率, 用户透明度)。
    /// 后两项做体积感：轮廓更不透明、中心更透。早先这两项是RGB的明暗上下限，颜色因此发灰（决策109）。
    static func materialParameters(_ material: String, alpha: Double) -> SIMD4<Float> {
        let a = Float(min(max(alpha, 0), 1))
        switch material {
        // 边缘与中心的不透明度差就是体积感的全部来源：决策109只做了边缘更实，中心不够透，
        // 观感偏平（需求方2026-09-16「体积感降低了」）。这里把中心倍率进一步压低、边缘略抬。
        case "pearl":  return SIMD4(1.08, 1.16, 0.72, a)
        case "metal":  return SIMD4(1.20, 1.28, 0.74, a)
        case "matte":  return SIMD4(1.12, 1.08, 0.88, a)
        default:       return SIMD4(1.00, 1.22, 0.66, a)   // crystal
        }
    }

    /// 画一张表面：`balloons`是该显示器该层的气球，`origin`为表面左下角世界坐标（米），`sizeMeters`为表面尺寸（米）。
    /// 返回true表示提交了绘制（没有气球时不提交，省电）。
    @discardableResult
    func render(layer: CAMetalLayer, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                origin: Vector2, sizeMeters: Vector2,
                connections: [ConnectionLine] = [], connectionHalfWidth: Double = 0.002,
                glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] = []) -> Bool {
        guard sizeMeters.x > 0, sizeMeters.y > 0, let drawable = layer.nextDrawable() else { return false }
        return draw(texture: drawable.texture, present: drawable, balloons: balloons, windows: windows,
                    origin: origin, sizeMeters: sizeMeters, connections: connections,
                    connectionHalfWidth: connectionHalfWidth, glows: glows)
    }

    /// 离屏渲染（验证与预览用）：画到给定纹理，不present。
    @discardableResult
    func render(texture: MTLTexture, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                origin: Vector2, sizeMeters: Vector2,
                connections: [ConnectionLine] = [], connectionHalfWidth: Double = 0.002) -> Bool {
        draw(texture: texture, present: nil, balloons: balloons, windows: windows,
             origin: origin, sizeMeters: sizeMeters,
             connections: connections, connectionHalfWidth: connectionHalfWidth)
    }

    @discardableResult
    private func draw(texture: MTLTexture, present: MTLDrawable?, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                      origin: Vector2, sizeMeters: Vector2, connections: [ConnectionLine] = [],
                      connectionHalfWidth: Double = 0.002,
                      glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] = []) -> Bool {
        guard sizeMeters.x > 0, sizeMeters.y > 0 else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(pipeline)

        var uniforms = Uniforms(originAndScale: SIMD4(Float(origin.x), Float(origin.y),
                                                      Float(1.0 / sizeMeters.x), Float(1.0 / sizeMeters.y)),
                                color: SIMD4(1, 1, 1, 1),
                                colorB: SIMD4(1, 1, 1, 1),
                                material: BalloonRenderer.materialParameters("crystal", alpha: 1),
                                centerAndLights: SIMD4(0, 0, 0, 0),
                                extra: SIMD4(0, 0, 0, 0),
                                lightPositions: BalloonRenderer.emptyLightSlots,
                                lightColors: BalloonRenderer.emptyLightSlots)
        var drew = false
        // 一帧一个顶点缓冲：所有气球的顶点先拼进暂存数组再一次上传，按偏移分别绘制。
        // 早先按气球轮转三个缓冲，一帧超过三只时后面的会覆盖前面还没被GPU读走的数据（既是竞态也白白上传）。
        scratch.removeAll(keepingCapacity: true)
        var draws: [(offset: Int, shape: String, selected: Bool, color: SIMD4<Float>, material: SIMD4<Float>,
                     center: SIMD2<Float>,
                     lights: [(position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>)])] = []
        for b in balloons {
            guard let resources = shapes[b.shape.rawValue], let asset = assets[b.shape.rawValue] else { continue }
            guard b.vertices.count == asset.vertexCount else { continue }
            let offset = scratch.count
            let buffers = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: windows, indices: [])
            scratch.append(contentsOf: buffers.vertices)
            // 气嘴顶点不参与平滑（决策154）：平滑是为削掉颈根折角加的（决策72），
            // 但它会把打结后本就只剩1 mm高的小三角一起磨掉
            resources.mesh.smoothBoundary(&scratch, from: offset, passes: smoothingPasses,
                                          weight: smoothingWeight,
                                          skipping: Set(asset.nozzle.vertices))
            resources.mesh.appendInserted(to: &scratch, from: offset)
            draws.append((offset, b.shape.rawValue, b.isSelected,
                          SIMD4(Float(b.color.red), Float(b.color.green), Float(b.color.blue),
                                b.isSelected ? 1.0 : 0.94),
                          BalloonRenderer.materialParameters(b.color.material, alpha: b.color.alpha),
                          b.centroid,
                          lights(for: b, among: balloons)))
        }
        if !draws.isEmpty {
            let stride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
            let bytes = scratch.count * stride
            if let vertexBuffer = buffer(forBytes: bytes) {
                scratch.withUnsafeBytes { raw in
                    vertexBuffer.contents().copyMemory(from: raw.baseAddress!, byteCount: bytes)
                }
                encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
                for d in draws {
                    guard let resources = shapes[d.shape] else { continue }
                    uniforms.color = d.color
                    uniforms.colorB = d.color
                    uniforms.material = d.material
                    uniforms.centerAndLights = SIMD4(d.center.x, d.center.y, Float(d.lights.count),
                                                     lightingGain * BalloonRenderer.diffuseGainAtFullSlider)
                    uniforms.extra = SIMD4(d.material.x * specularGain, BalloonRenderer.keyLightDirection.x,
                                           BalloonRenderer.keyLightDirection.y, d.selected ? 1 : 0)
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
                    encoder.drawIndexedPrimitives(type: .triangle, indexCount: resources.indexCount,
                                                  indexType: .uint32, indexBuffer: resources.indexBuffer, indexBufferOffset: 0)
                }
                drew = true
            }
        }
        // 连接线（橡皮筋与气嘴绑定）：与气球同一管线，画成细长四边形
        // 选中描边（决策135）：沿轮廓画一圈线段，而不是在着色器里按boundaryDistance加亮——
        // 那个量在网格上本身是分面的，幂次一放大就是明显的锯齿（离屏出图实测）。
        // 线宽按气球自身尺寸给（连接线那条1.5 pt在气球尺度上不足一像素，画出来看不见）
        // 两层（决策148）：内层白色沿轮廓向**球内**铺，外层取该球当前颜色向**球外**铺。
        // 一次上传、按偏移分批：内层全是同一个白色画一次，外层逐球一次（要各自的颜色）。
        // 三层（决策160）：最外一层是气球本色的**外发光**（向外线性淡出到全透明），
        // 中间是气球本色的实带，最内是白带。发光画在最先，实带与白带压在它上面。
        var strokeVertices: [BalloonMeshBuffers.Vertex] = []
        var glowRanges: [(color: SIMD4<Float>, start: Int, count: Int)] = []
        var outerRanges: [(color: SIMD4<Float>, start: Int, count: Int)] = []
        for b in balloons where b.isSelected {
            let solid = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionOuterBandFraction,
                                                           minimum: connectionHalfWidth)
            let w = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionGlowFraction,
                                                       minimum: connectionHalfWidth * 3)
            let start = strokeVertices.count
            strokeVertices.append(contentsOf: BalloonRenderer.selectionBand(b, width: w, side: -1,
                                                                           from: solid, fadeOutward: true))
            let n = strokeVertices.count - start
            if n > 0 {
                glowRanges.append((SIMD4(Float(b.color.red), Float(b.color.green), Float(b.color.blue),
                                         Float(BalloonRenderer.selectionGlowAlpha)), start, n))
            }
        }
        for b in balloons where b.isSelected {
            let w = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionOuterBandFraction,
                                                       minimum: connectionHalfWidth)
            let start = strokeVertices.count
            strokeVertices.append(contentsOf: BalloonRenderer.selectionBand(b, width: w, side: -1))
            let n = strokeVertices.count - start
            if n > 0 {
                outerRanges.append((SIMD4(Float(b.color.red), Float(b.color.green), Float(b.color.blue),
                                          Float(BalloonRenderer.selectionOuterAlpha)), start, n))
            }
        }
        let innerStart = strokeVertices.count
        for b in balloons where b.isSelected {
            let w = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionInnerBandFraction,
                                                       minimum: connectionHalfWidth)
            strokeVertices.append(contentsOf: BalloonRenderer.selectionBand(b, width: w, side: 1))
        }
        let innerCount = strokeVertices.count - innerStart
        if !strokeVertices.isEmpty {
            let stride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
            let bytes = strokeVertices.count * stride
            if let vb = device.makeBuffer(bytes: strokeVertices, length: bytes, options: .storageModeShared) {
                // 描边不走`materialParameters`：那条会把不透明度乘上材质的边缘与中心倍率（matte是1.12×0.88＝0.9856），
                // 想要「白色80%」就得填0.8117这种魔数。全1的材质让着色器算出来的alpha恰好等于color.a。
                uniforms.material = SIMD4(1, 1, 1, 1)
                uniforms.extra = SIMD4(0, 0, 0, 0)
                uniforms.centerAndLights = SIMD4(0, 0, 0, 0)
                encoder.setVertexBuffer(vb, offset: 0, index: 0)
                // 外发光：同色、alpha由`selectionGlowAlpha`线性降到0（靠`uv.x`与`colorB`，见`selectionBand`）
                for r in glowRanges {
                    uniforms.color = r.color
                    uniforms.colorB = SIMD4(r.color.x, r.color.y, r.color.z, 0)
                    encoder.setVertexBufferOffset(r.start * stride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                }
                for r in outerRanges {
                    uniforms.color = r.color
                    uniforms.colorB = r.color
                    encoder.setVertexBufferOffset(r.start * stride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                }
                if innerCount > 0 {
                    uniforms.color = SIMD4(1, 1, 1, Float(BalloonRenderer.selectionInnerAlpha))
                    uniforms.colorB = uniforms.color
                    encoder.setVertexBufferOffset(innerStart * stride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: innerCount)
                }
                drew = true
            }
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
                    uniforms.material = SIMD4(1, 1, 1, 1)
                    uniforms.extra = SIMD4(0, 0, 0, 0)   // 连接线不打高光
                    uniforms.centerAndLights = SIMD4(0, 0, 0, 0)
                    encoder.setVertexBuffer(vb, offset: 0, index: 0)
                    for r in lineRanges {
                        uniforms.color = r.a
                        uniforms.colorB = r.b
                        encoder.setVertexBufferOffset(r.start * stride, index: 0)
                        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                    }
                    drew = true
                }
            }
        }
        // 窗口边缘辉光（需求4.2.3.3「窗口光照」）：与连接线同一条四边形路径，逐条自己的颜色与不透明度。
        if !glows.isEmpty {
            uniforms.centerAndLights = SIMD4(0, 0, 0, 0)
            uniforms.material = BalloonRenderer.materialParameters("matte", alpha: 1)
            for glow in glows {
                let d = glow.b - glow.a
                let length = d.length
                guard length > 1e-6 else { continue }
                let n = Vector2(x: -d.y / length, y: d.x / length) * glow.halfWidth
                let along = d * (1.0 / length) * glow.halfWidth
                // 3×3网格：边界上boundaryDistance为0、中心为1，于是辉光四周淡出、中间最亮。
                // 原来六个角点全取0，画出来是一块实心矩形——需求方2026-09-16「叠层都是块状的」（决策127）。
                // 两端也各外扩一个半宽，让长度方向同样有淡出，不再是被切齐的两道硬边。
                let u0 = glow.a - along, u1 = (glow.a + glow.b) * 0.5, u2 = glow.b + along
                let cols = [u0, u1, u2]
                let rows: [Double] = [1, 0, -1]
                var grid: [BalloonMeshBuffers.Vertex] = []
                for (ci, base) in cols.enumerated() {
                    for (ri, w) in rows.enumerated() {
                        let p = base + n * w
                        let fade = Float((1.0 - abs(Double(ci) - 1.0)) * (1.0 - abs(Double(ri) - 1.0)))
                        grid.append(BalloonMeshBuffers.Vertex(position: SIMD2(Float(p.x), Float(p.y)),
                                                              uv: .zero, lambda: 1,
                                                              boundaryDistance: fade, regionShape: 0))
                    }
                }
                var quad: [BalloonMeshBuffers.Vertex] = []
                for ci in 0..<2 {
                    for ri in 0..<2 {
                        let i00 = ci * 3 + ri, i01 = ci * 3 + ri + 1
                        let i10 = (ci + 1) * 3 + ri, i11 = (ci + 1) * 3 + ri + 1
                        quad.append(contentsOf: [grid[i00], grid[i10], grid[i11], grid[i00], grid[i11], grid[i01]])
                    }
                }
                let bytes = quad.count * MemoryLayout<BalloonMeshBuffers.Vertex>.stride
                guard let vb = device.makeBuffer(bytes: quad, length: bytes, options: .storageModeShared) else { continue }
                uniforms.color = glow.color
                uniforms.colorB = glow.color
                uniforms.extra = SIMD4(0, 0, 0, 0)
                encoder.setVertexBuffer(vb, offset: 0, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: quad.count)
                drew = true
            }
        }
        encoder.endEncoding()
        commands.addCompletedHandler { [weak self] buffer in
            let gpu = buffer.gpuEndTime - buffer.gpuStartTime
            if gpu > 0 { self?.lastGPUSeconds = gpu }
        }
        if let present { commands.present(present) }
        commands.commit()
        if present == nil { commands.waitUntilCompleted() }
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
}
