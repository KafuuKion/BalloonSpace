import Foundation

extension BalloonRenderer {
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

}
