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
        /// 表面处理之一（决策162）：x窄瓣指数、y窄瓣增益、z宽瓣指数、w宽瓣增益。
        var surfaceA: SIMD4<Float>
        /// 表面处理之二（决策162）：x轮廓光指数、y轮廓光增益、z掺白量、w色偏增益（珠光是干涉、金属是Schlick染色）。
        var surfaceB: SIMD4<Float>
        /// 花纹之一（决策162）：xy条带频率向量、z噪声频率、w域扭曲强度。
        var patternA: SIMD4<Float>
        /// 花纹之二（决策162）：xy逐球随机种子、z条带锐度、w花纹类型（0无、1玛瑙、2彩云）。
        var patternB: SIMD4<Float>
        /// 花纹之三（决策167）：xy花纹的uv中心、z弧面映射强度、w未用。
        var patternC: SIMD4<Float>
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
            tint0 = .zero; tint1 = .zero; tint2 = .zero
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
    /// 逐形状的材料坐标系重心（决策167）。
    private var uvCentres: [String: SIMD2<Float>] = [:]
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
        float4 surfaceA;       // x窄瓣指数 y窄瓣增益 z宽瓣指数 w宽瓣增益
        float4 surfaceB;       // x轮廓光指数 y轮廓光增益 z掺白量 w色偏增益
        float4 patternA;       // xy条带频率 z噪声频率 w域扭曲强度
        float4 patternB;       // xy种子 z条带锐度 w花纹类型（0无 1玛瑙 2彩云）
        float4 patternC;       // xy花纹的uv中心 z弧面映射强度
        float4 tint0;          // 花纹色1
        float4 tint1;          // 花纹色2（彩云）
        float4 tint2;          // 花纹色3（彩云）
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
        /// 材料坐标系的uv（决策162）：花纹**必须在片元里**按它现算。
        /// 放在顶点里算会沿三角形线性插值，八百来个顶点的网格上条带边界会变成肉眼可见的阶梯（离屏出图实测）。
        float2 uvPattern;
        /// 未上花纹、未掺白的底色，以及邻球打来的散射光（两者分开，花纹只换底色、不该把光一起换掉）。
        float3 tintRGB;
        float3 lightAdd;
        /// 花纹随拉伸的淡出系数。
        float patFade;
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
        out.specExpN = u.surfaceA.x;
        out.specGainN = u.surfaceA.y;
        out.specExpW = u.surfaceA.z;
        out.specGainW = u.surfaceA.w;
        out.rimPow = u.surfaceB.x;
        out.rimGain = u.surfaceB.y;
        out.iridGain = u.surfaceB.w;
        return out;
    }

    fragment float4 balloonFragment(VertexOut in [[stage_in]],
                                    constant Uniforms &u [[buffer(1)]]) {
        // 面内法向由顶点属性插值而来（决策136）：它是 -∇boundaryDistance，
        // 外圈朝外、孔洞内圈朝内都对；片元里用dfdx现算会逐三角形常量化，表面出现三角面片感。
        // 花纹（决策162）：在**材料坐标系**里把体色换掉。`uv`是资产参考三角化的包围盒归一化坐标、
        // 逐顶点固定不变，所以纹路是「画在橡胶上」的，随形变被动拉伸，不需要任何额外状态。
        float3 base = in.tintRGB;
        int patternKind = int(u.patternB.w + 0.5);
        if (patternKind > 0) {
            // **弧面映射**（决策167，需求方2026-09-17「花纹仅仅是平面平铺，与真实世界中看到的弧面不一致」）。
            // `uv`是材料坐标系里的**平摊**坐标，直接拿它采样等于把花纹印在一张平纸上再剪成气球的形状；
            // 真实气球是鼓起来的曲面，正交投影下画在曲面上的花纹**在轮廓附近会被压缩**。
            //
            // 伪法线的z正好是「视线与表面法线夹角」的余弦：中心处1（正对观察者）、轮廓处0（掠射）。
            // 于是「曲面弧长 ÷ 投影半径」= θ/sin(θ)，θ = acos(nz)。把采样点沿「离开uv中心」的方向
            // 按这个比例**拉开**，采样就落在等弧长的位置上，画出来才像贴在球面上。
            // 中心处比例为1（不动），轮廓处为π/2≈1.571（拉开五成半），中间连续。
            float cn2 = clamp(in.boundary, 0.0, 1.0);
            float nzp = smoothstep(0.0, 1.0, sqrt(clamp(pow(cn2, 0.45), 0.0, 1.0)));
            float sinT = sqrt(max(1.0 - nzp * nzp, 0.0));
            // θ/sin(θ)在θ→0时的极限是1，但直接算是0/0，要显式挡住
            float stretch = sinT < 1e-3 ? 1.0 : acos(nzp) / sinT;
            float2 puv = u.patternC.xy + (in.uvPattern - u.patternC.xy)
                       * mix(1.0, stretch, clamp(u.patternC.z, 0.0, 1.0));
            float m = pMarble(puv, u.patternB.xy, u.patternA.xy,
                              u.patternA.z, u.patternA.w, u.patternB.z);
            // 玛瑙与彩云走**同一条**三段色带，三个色由Swift侧按不同规则推出来：
            // 玛瑙取「同色系更深、本色、接近白」，彩云取三个色相不同的兄弟色。
            // 实物照片里两者的纹路几何一样（同一道浸胶工艺），差别只在用了几种颜色的乳胶。
            float3 lo = mix(u.tint0.rgb, u.tint1.rgb, smoothstep(0.0, 0.58, m));
            float3 veined = mix(lo, u.tint2.rgb, smoothstep(0.42, 1.0, m));
            base = mix(base, veined, in.patFade);
        }
        // 掺白（决策162）：哑光与珠光的粉体与云母有遮盖力，把纯色抬亮抬灰。
        // 不做这一步，哑光出来像「暗的塑料」而不是「哑光乳胶」。
        base = min(mix(base, float3(1.0), clamp(u.surfaceB.z, 0.0, 1.0)) + in.lightAdd, float3(1.0));
        float3 n = normalize(float3(in.normal.xy, max(in.normal.z, 1e-3)));
        float3 l = normalize(in.lightDir);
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
        float gain = (spec + rim) * in.specular;
        // 色偏（决策162）：珠光是云母片的薄膜干涉，只在掠射处显现且必须很弱——
        // 乳胶球做强彩虹会立刻不像乳胶（那是铝箔球的观感）。用Fresnel当遮罩。
        float3 gainRGB = float3(gain);
        if (in.iridGain > 0.0) {
            float fres = pow(1.0 - clamp(n.z, 0.0, 1.0), 3.0);
            float3 shift = float3(0.5 + 0.5 * cos(6.2831853 * (fres * 1.6 + float3(0.0, 0.33, 0.67))));
            gainRGB = mix(gainRGB, gainRGB * shift * 1.6, clamp(in.iridGain * fres, 0.0, 1.0));
        }
        // 高光是加在已经预乘过的颜色上的加性光：它让球皮更亮，但不改变遮挡关系
        float a = in.color.a;
        float3 rgb = base * a + gainRGB * (0.35 + 0.65 * a);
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
        // 材料坐标系里的重心，弧面映射要用（决策167）。uv是参考三角化包围盒的归一化坐标，
        // 团块形状的重心在(0.5, 0.5)附近，但bunny这类有长附肢的会偏开，所以老老实实算一遍。
        if !asset.interior.uv.isEmpty {
            var sx = 0.0, sy = 0.0
            for p in asset.interior.uv { sx += p.x; sy += p.y }
            let n = Double(asset.interior.uv.count)
            uvCentres[asset.shape] = SIMD2(Float(sx / n), Float(sy / n))
        }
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
        var h = UInt64(bitPattern: Int64(id)) &* 0x9E3779B97F4A7C15
        h ^= h >> 30; h = h &* 0xBF58476D1CE4E5B9
        h ^= h >> 27; h = h &* 0x94D049BB133111EB
        h ^= h >> 31
        let x = Float(h & 0xFFFF) / Float(0xFFFF) * 64.0
        let y = Float((h >> 16) & 0xFFFF) / Float(0xFFFF) * 64.0
        return SIMD2(x, y)
    }

    /// 弧面映射强度（决策167）：1为完整的θ/sin(θ)，0退回决策162那种平面平铺。
    static var patternCurvature: Float = 1.0

    /// `uvCentre`是该形状在材料坐标系里的重心，弧面映射沿「离开它」的方向拉开采样点。
    /// 由`register(asset:)`算好存起来，团块形状约在(0.5, 0.5)附近。
    static func patternSurface(_ pattern: String, base: SIMD4<Float>, id: BalloonID,
                               uvCentre: SIMD2<Float> = SIMD2(0.5, 0.5)) -> PatternSurface {
        let none = PatternSurface(patternA: .zero, patternB: .zero, patternC: .zero,
                                  tints: (.zero, .zero, .zero))
        guard pattern == "agate" || pattern == "cloud" else { return none }
        let seed = patternSeed(for: id)
        let kind: Float = pattern == "agate" ? 1 : 2
        let a = SIMD4(agateBandFrequency.x, agateBandFrequency.y, agateNoiseFrequency, agateWarp)
        let b = SIMD4(seed.x, seed.y, agateSharpness, kind)
        let c = SIMD4(uvCentre.x, uvCentre.y, patternCurvature, 0)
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
                                surfaceA: SIMD4(40, 0.62, 8, 0.13),
                                surfaceB: SIMD4(3, 0.18, 0, 0),
                                patternA: .zero, patternB: .zero, patternC: .zero,
                                tint0: .zero, tint1: .zero, tint2: .zero,
                                lightPositions: BalloonRenderer.emptyLightSlots,
                                lightColors: BalloonRenderer.emptyLightSlots)
        var drew = false
        // 一帧一个顶点缓冲：所有气球的顶点先拼进暂存数组再一次上传，按偏移分别绘制。
        // 早先按气球轮转三个缓冲，一帧超过三只时后面的会覆盖前面还没被GPU读走的数据（既是竞态也白白上传）。
        scratch.removeAll(keepingCapacity: true)
        var draws: [(offset: Int, shape: String, selected: Bool, color: SIMD4<Float>,
                     surface: MaterialSurface, pattern: PatternSurface,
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
            let rgba = SIMD4(Float(b.color.red), Float(b.color.green), Float(b.color.blue),
                             b.isSelected ? Float(1.0) : Float(0.94))
            var surface = BalloonRenderer.materialSurface(b.color.material, alpha: b.color.alpha)
            let pattern = BalloonRenderer.patternSurface(b.color.pattern, base: rgba, id: b.id,
                                                        uvCentre: uvCentres[b.shape.rawValue] ?? SIMD2(0.5, 0.5))
            if pattern.isPatterned {
                // 花纹层是含色素的乳胶，遮盖力比透明球皮强：中心稍微收一点透，
                // 否则纹路会被后面的桌面透上来的光冲淡。只动中心那一档，轮廓不动。
                surface.opacity.z = Swift.min(surface.opacity.z * 1.25, surface.opacity.y)
            }
            draws.append((offset, b.shape.rawValue, b.isSelected, rgba, surface, pattern,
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
                    uniforms.material = d.surface.opacity
                    uniforms.surfaceA = d.surface.surfaceA
                    uniforms.surfaceB = d.surface.surfaceB
                    uniforms.patternA = d.pattern.patternA
                    uniforms.patternB = d.pattern.patternB
                    uniforms.patternC = d.pattern.patternC
                    uniforms.tint0 = d.pattern.tints.0
                    uniforms.tint1 = d.pattern.tints.1
                    uniforms.tint2 = d.pattern.tints.2
                    uniforms.centerAndLights = SIMD4(d.center.x, d.center.y, Float(d.lights.count),
                                                     lightingGain * BalloonRenderer.diffuseGainAtFullSlider)
                    uniforms.extra = SIMD4(d.surface.opacity.x * specularGain * d.surface.specularScale,
                                           BalloonRenderer.keyLightDirection.x,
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
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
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
                uniforms.makeNeutral()
                encoder.setVertexBuffer(vb, offset: 0, index: 0)
                // 外发光：同色、alpha由`selectionGlowAlpha`线性降到0（靠`uv.x`与`colorB`，见`selectionBand`）
                for r in glowRanges {
                    uniforms.color = r.color
                    uniforms.colorB = SIMD4(r.color.x, r.color.y, r.color.z, 0)
                    encoder.setVertexBufferOffset(r.start * stride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                }
                for r in outerRanges {
                    uniforms.color = r.color
                    uniforms.colorB = r.color
                    encoder.setVertexBufferOffset(r.start * stride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                }
                if innerCount > 0 {
                    uniforms.color = SIMD4(1, 1, 1, Float(BalloonRenderer.selectionInnerAlpha))
                    uniforms.colorB = uniforms.color
                    encoder.setVertexBufferOffset(innerStart * stride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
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
                uniforms.makeNeutral()
                uniforms.color = glow.color
                uniforms.colorB = glow.color
                encoder.setVertexBuffer(vb, offset: 0, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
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
