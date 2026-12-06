# 图案叠加系统设计方案（需求1下半部分）

> 〔2026-12-07 状态注〕2026-09-17 的方案稿，之后已实现（data/investigations/pattern-batch-5、pattern-batch-6）；文中「不含代码改动」「本次没有任何代码改动」与末尾的 `~/…/.claude/worktrees/…` 绝对路径都是当时的状态。源码按节号引用本文，节号不要改。第 11 节 Q49–Q53 的裁决仍有效（亦见 requirements-open-questions.md）。

- 版本：v1.0，2026-09-17
- 依据：需求方2026-09-17「需求1」原文下半部分；决策162（材质与花纹两个正交轴）、决策163、决策166、决策167（弧面映射与三级菜单）；决策153与决策157的两个持久化坑
- 范围：只写方案。本文给出可直接照着实现的结构、数值、验收判据与分批计划，不含代码改动
- 权威顺序：需求原文 > 已确认口径清单 > 算法设计 > 技术架构 > 开发指引 > 本文

## 0. 需求拆条与本方案的对应

需求原文拆成六条可验收的事实：

| 编号 | 原文要点 | 本方案落在哪 |
|---|---|---|
| R1 | 新增勾选项「图案」，在各类气球上叠加数个自选图像 | §2、§5 |
| R2 | 支持导入透明底图像，类似印刷气球 | §2.1、§2.2 |
| R3 | 与形变匹配 | §3 |
| R4 | 为每类气球配置每个叠加图像的名称 | §5.1 |
| R5 | 可视化配置其位置与颜色，或指定随机颜色列表 | §3.3、§4、§6 |
| R6 | 单个气球种类可设置多个叠加图像，生成时可选随机或指定 | §5.2、§5.3 |
| R7 | 与材质选择不冲突，可自由组合 | §1、§7 |
| R8 | 决策167：图案也要用同一套弧面映射 | §3.4、§7 |

## 1. 三个正交的轴

决策162把材质与花纹分成两个正交轴，本方案把图案做成第三个：

| 轴 | 物理对应 | 数据位置 | 作用点 |
|---|---|---|---|
| 材质（表面处理） | 工厂配方与表面粗糙度 | `ColorPreset.material`、`BalloonColor.material` | 高光双瓣、轮廓光、掺白、色偏、不透明度倍率 |
| 花纹（体色分布） | 浸胶时多色乳胶混流，色素硫化进球皮 | `ColorPreset.pattern`、`BalloonColor.pattern` | 片元里换底色（程序化，无贴图） |
| 图案（表面印刷） | 丝印或热转印的油墨，印在硫化好的球皮外表面 | 新增，逐气球类型配置（§5） | 片元里在底色之上合成一层墨（贴图） |

三者自由组合的结构保证：三者都只改片元里的一个中间量，互不覆盖。合成顺序由「工艺顺序」决定，这是R7的实现依据，写死在着色器里（§7.2）：

```
体色（颜色预设） → 花纹换体色 → 掺白 → 邻球散射光 → 图案（墨层）合成 → 镜面高光与轮廓光
```

高光必须在图案之后：高光是球皮表面的反射，印刷的图案在它下面，所以「哑光玛瑙球上印一个白兔子，兔子上仍然有那一道宽而暗的高光」。反过来把高光放在图案下面，图案会像贴在高光上的一张纸。

## 2. 纹理从哪来、怎么进GPU

### 2.1 导入：一张图像库，不是逐气球的图片

用户导入的PNG进一个**全局图像库**，气球类型配置只引用库里的条目（`UUID`）。理由有三条：同一张图（例如一个logo）通常要给多个类型用，复制多份既费内存又让改图变成改N处；库里才有地方放「单色判定」这类导入时算一次的统计量（§4.1）；删图时能报出「还有哪些类型在用它」，而不是静默留下一个坏引用。

落盘位置与既有两份配置并列：

```
~/Library/Application Support/BalloonSpace/
  settings.json          ← 库的元数据与逐类型配置
  world.json             ← 每只气球解析后的图案选择（§5.4）
  patterns/<uuid>.png    ← 图像原文件（导入时拷进来，不引用用户原路径）
```

**必须拷进来而不是存路径**：用户把源文件挪走或删掉之后，气球不该突然变成白球。拷贝时记 `sha256`，同一张图重复导入直接复用已有条目。

导入管线（`PatternImageLibrary`，新文件 `Sources/BalloonSpace/PatternImageLibrary.swift`）：

1. `CGImageSource`读文件，只接受带alpha通道的位图（PNG、TIFF、HEIC、WebP由ImageIO一并支持）。不带alpha的照片也允许，但界面要提示「这张图没有透明底，会印成一个矩形贴片」。
2. 按长边缩放到不超过`slicePixels`（见§2.3），保持比例，**居中放进一张正方形画布**，空白处全透明。
3. 用`CGContext`以`premultipliedLast`画一遍，得到**预乘alpha**的RGBA8字节。预乘必须在CPU做完：不预乘的话线性插值会在透明边缘把「透明的黑」混进来，图案边上出现一圈黑边（这是贴图里最经典的halo）。
4. 生成mipmap链（`MTLBlitCommandEncoder.generateMipmaps`）。气球在屏幕上只有一两百像素、图案更小，不带mipmap的细笔画会闪。
5. 算单色判定统计量（§4.1）并存进库条目。
6. 记原始像素宽高（`pixelWidth`、`pixelHeight`），运行时算贴片的高宽比要用。

不用MetalKit的`MTKTextureLoader`：它对预乘、色彩空间与mipmap的控制不够直接，而这三件正是本方案的坑所在；手写`CGContext`一遍反而更短。

**色彩空间是一个必须写死的口径**：纹理用`.rgba8Unorm`，**不是**`.rgba8Unorm_srgb`。现在整条管线的目标格式是`bgra8Unorm`，`BalloonColor`的sRGB分量是被当线性值直接参与运算的（既有的高光、掺白、花纹色带全按这个口径标定过）。纹理若按sRGB格式采样，硬件会做一次到线性的转换，图案的明度立刻与旁边的颜色预设对不上。导入时用`CGColorSpace(name: .sRGB)`画进画布，采样时不做任何转换，与既有口径一致。

### 2.2 要不要纹理图集

**不要图集，用2D纹理数组（`texture2d_array`）。** 判据：

- 图集要打包（矩形装箱）、要留padding防mipmap串色、每条目要存uv矩形，换一张图就要重排并重传整张图集。
- 纹理数组每片独立，改一张只重传一片；采样时第三个参数就是片索引，着色器里少一次uv矩形换算；`address::clamp_to_zero`在片边界外直接返回全0，天然把贴片裁在自己的格子里。
- 代价是所有片同尺寸，非正方形图要留透明边。这一条用「原始像素宽高存在库条目里、运行时按它算贴片的高宽比」抵掉（§3.5），透明边不参与观感。

尺寸与容量（初值，代理定，待需求方确认）：

| 量 | 值 | 依据 |
|---|---|---|
| `slicePixels` | 512 | 12英寸气球在1:8缩放下屏幕直径约1.5英寸，Retina下约280 px；512留一倍余量给放大到4倍尺寸倍率的情形 |
| 库容量上限 | 64张 | 64×512×512×4×1.33（含mipmap）≈89 MB显存。超过时界面禁止再导入并提示 |
| 一只气球最多叠几张 | **4张**，硬上限8 | 与「每只气球最多参与光照的光源数」同一口径（默认4、着色器上限8）。片元里是一个定长循环，4次采样的代价与既有8个光源的循环同量级 |

纹理数组按「实际用到的片数」建，不是固定64片：库里有7张就建7片。库增删时重建整个纹理并重登记片索引（`imageID → slice`映射），这个动作只发生在设置界面操作时，不在渲染路径上。

### 2.3 怎么组织进`Uniforms`：一次draw、片元里多层采样

**不能逐图一次draw call。** 气球本身是半透明的（水晶球中心不透明度约0.47），第二次用同一份几何再画一遍，会把已经合成好的气球当背景再混一次，图案的alpha就乘在了球皮的alpha上，观感是「图案透出后面的桌面」；而且第二遍拿不到第一遍的高光与轮廓光，图案会浮在高光之上（§1说过这是错的合成顺序）。既有的描边与外发光能逐层画，是因为它们本来就是画在气球外面的独立带子。

所以：**一次draw，片元里对最多4层循环采样**，全部合成进`base`那一个中间量，再统一走高光。这也顺带把「与材质不冲突」变成结构性成立的事，而不是靠约定。

`Uniforms`新增4个`float4`（Swift与MSL逐字节对应，这是既有硬性规则）：

```swift
/// 图案叠加（需求1下半）：x层数（0到4）、y墨层对不透明度的提升系数、
/// z参考包围盒的宽高比W/H、w墨层随拉伸的淡出系数。
var overlayInfo: SIMD4<Float>
/// 逐层放置：xy弧面坐标系里的锚点、z贴片在u方向的半宽（uv单位）、w旋转（弧度）。
var overlayPlacement: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
/// 逐层形态：x贴片在v方向的半高（uv单位，已按图像与包围盒的宽高比算好）、
/// y纹理数组的片索引、z整层不透明度、w着色模式（0原色、1乘色、2蒙版）。
var overlayShape: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
/// 逐层颜色：rgb着色、a着色强度。
var overlayTint: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
```

**Swift侧必须用定长元组，不能用数组。** `lightPositions`已经是这个写法，原因是`setFragmentBytes`拷的是内存快照，Swift数组在结构体里只是一个指针，GPU读到的会是垃圾。MSL侧对应写成`float4 overlayPlacement[4];`。

尺寸核算：现有13个`float4`加16个光源`float4`共约720字节，新增12个`float4`后约912字节，远在`setFragmentBytes`的4 KB以内。**新增一条测试**钉住`MemoryLayout<Uniforms>.size`的期望值：这个结构一旦Swift与MSL对不上，表现是「花纹色乱掉」或「高光参数变成图案的锚点」，从画面上极难反推。

纹理与采样器的绑定：

- 纹理在encoder上**绑一次**（`encoder.setFragmentTexture(inkArray, index: 0)`），气球、描边、连接线、辉光全都共用这一次绑定。
- **必须有一张1×1全透明的占位纹理**，在`init`里建好：库为空时、以及任何时候都保证texture slot有东西。Metal对未绑定纹理的采样是未定义行为，不同驱动上表现不同，这一条不能靠「反正count是0所以不会采样」来赌（着色器循环是运行时条件，编译器不保证不取纹理）。
- 采样器不建对象，直接在着色器里写`constexpr sampler inkSampler(filter::linear, mip_filter::linear, address::clamp_to_zero);`。少一个状态对象，也少一个「忘记绑」的坑。

**非气球路径必须归零**：`Uniforms.makeNeutral()`里加`overlayInfo = .zero`。决策162已经在这一处栽过一次（漏掉花纹与掺白，最后一只气球的玛瑙纹印到了描边上），`uniforms`是逐draw覆盖的，漏一项就会把上一只气球的图案印到选中描边或连接线上。

## 3. 位置怎么定义、怎么随形变

### 3.1 锚点必须落在材料坐标系里

与花纹同一个理由：`uv`是资产参考三角化的包围盒归一化坐标、**逐顶点固定不变**，所以任何在`uv`里定义的东西都是「画在橡胶上」的，随形变被动拉伸，不需要任何额外状态、不需要每帧更新、也不会在充放气时跳变。图案的锚点、尺寸、旋转一律存成`uv`量。

三个必须记住的`uv`性质（都能在`Sources/BalloonMeshKit/Triangulator.swift`第253行读到）：

1. `uv`的y是**翻过来的**：`uv.y = 1 - (y - minY) / height`。界面上的拖拽换算必须翻这一下，不翻的话图案上下颠倒，而且颠倒在圆球上不明显、在bunny上才暴露。
2. `uv`是**包围盒**归一化，u与v方向的物理尺度不同（除非包围盒恰好是正方形）。直接把贴片画成uv空间的正方形，圆形图案会变成椭圆。修正量是参考包围盒的宽高比`W/H`，在`register(asset:)`里按`keyframes.standard`算一次存起来（与决策167那个`uvCentres`同一处）。
3. `uv`覆盖整个包围盒，含孔与附肢之间的空白。图案落在donut的孔上或bunny两耳之间时，那部分片元根本不存在，于是自然被裁掉，不需要额外裁剪。

### 3.2 用户看到的是哪一帧的形状：标准态

可视化配置时预览**标准态**（`asset.keyframes.standard`），理由是`uv`本身就是按标准形态的包围盒定义的，所以「用户拖到的位置」与「存下来的uv」是同一套坐标，中间不需要任何换算，也不会出现「在极限态上摆好、放空后全挤到一起」这种无法解释的错位。界面上写明一句：「位置按标准充气状态配置；气球充放气与受力变形时，图案随球皮一起拉伸。」

### 3.3 从拖拽到uv到采样的完整链条

```
① 用户在编辑器画布上按下并拖动，得到画布像素点 (px, py)
② 画布像素 → 标准态世界坐标：
   wx = originX + px / canvasWidth  * spanX
   wy = originY + (1 - py / canvasHeight) * spanY      // 画布y向下，世界y向上
   （origin与span就是离屏渲染这张预览时用的相机参数，编辑器与渲染共用同一组）
③ 标准态世界坐标 → 平摊uv：在资产的三角化上做点定位，取重心坐标插值
   BalloonMeshAsset.uv(atStandardPoint:) -> (uv, boundaryDistance)?
   （遍历 interior.triangles，用标准态顶点位置做点在三角形内判定，
     命中后用重心权重插 interior.uv 与 interior.boundaryDistance；
     落在球外时返回 nil，编辑器据此拒绝放置并把手柄吸回球内）
④ 平摊uv → 弧面坐标（存盘用的量）：见 §3.4 的 anchorArc
⑤ 存进 AppSettings：OverlaySlot.anchorU / anchorV（弧面坐标系）
⑥ 运行时逐draw：BalloonRenderer 把 anchor、尺寸、旋转、片索引、着色填进
   overlayPlacement / overlayShape / overlayTint
⑦ 片元：算出本片元的弧面采样坐标 puv（与花纹**同一个** puv），
   再按每层的锚点、尺寸、旋转反解出贴片内的局部坐标 t，
   t 在 [0,1]² 内则采样纹理数组并合成
```

第③步那个`uv(atStandardPoint:)`是本方案唯一需要新写的几何函数，纯`BalloonCore`、无GUI依赖，可以在无屏环境下单测（往返测试：取每个顶点的标准态位置，查回去应当得到它自己的`uv`，误差≤1e-6）。三角形数量在千级，线性扫描每次拖拽一遍完全够用，不需要加速结构。

### 3.4 弧面映射在哪一步介入

**片元里，与花纹同一处，共用同一个`puv`。** 决策167的映射是`uv`的一个**固定重参数化**，这一点很重要：`boundaryDistance`来自资产、逐顶点固定不变（`BalloonMeshBuffers.build`是从`asset.interior.boundaryDistance`取的，不随形变重算），所以拉开比例`k = θ/sin(θ)`只是材料点的函数，与气球当前形状无关。于是：

- 片元里只算一次：把现有那段（`BalloonRenderer.swift`第320到326行）从`if patternKind > 0`的块里**提到外面**，`float2 puv`同时给花纹与图案用。花纹关掉、只开图案时也要有这个量，所以提升是必须的，不是整理代码。
- **锚点要在CPU侧做同一个变换**。片元在平摊位置`x`处采样的是`y(x) = c + (x - c)·k(x)`。想让贴片的中心出现在用户拖到的平摊位置`p`，存盘的锚点就得是`anchorArc = c + (p - c)·k(p)`，其中`k(p)`用第③步一并拿到的`boundaryDistance`算：

```
nz  = smoothstep(0, 1, sqrt(pow(boundaryDistance, 0.45)))
sinT = sqrt(max(1 - nz*nz, 0))
k    = sinT < 1e-3 ? 1 : acos(nz) / sinT          // θ→0 时 0/0，极限是1，必须显式挡住
k    = mix(1, k, clamp(patternCurvature, 0, 1))   // 与花纹同一个强度开关
anchorArc = uvCentre + (p - uvCentre) * k
```

- 尺寸同理要乘`k(p)`：`halfWidthArc = halfWidthFlat · k(p)`。不乘的话，贴在轮廓附近的图案会比用户摆的时候小一大截（轮廓处`k`到π/2≈1.571，差五成半）。
- `uvCentre`沿用决策167已经算好的那一份（`register(asset:)`里按`interior.uv`老老实实算的重心，不是想当然的(0.5, 0.5)）。
- `patternCurvature`这一个开关同时管花纹与图案，设0就双双退回平面平铺。**不另加一个图案专用的强度**：需求方明确要求两者用同一套映射，两个开关只会让「为什么花纹是弧面的图案不是」变成一个新bug。

这样做的净效果：用户拖到哪，图案中心就出现在哪；贴片在轮廓附近被压缩，观感是「印在球面上」而不是「贴了一张纸」；而且CPU侧那一步是闭式解，不需要迭代求逆。

### 3.5 贴片内的局部坐标（片元，含高宽比修正）

```
float2 d = puv - place.xy;                        // 相对锚点
float  c = cos(-place.w), s = sin(-place.w);      // 反向旋转
float2 r = float2(c*d.x - s*d.y, s*d.x + c*d.y);
float2 t = float2(0.5 + 0.5 * r.x / place.z,      // place.z = u方向半宽
                  0.5 + 0.5 * r.y / shape.x);     // shape.x = v方向半高
if (t.x < 0 || t.x > 1 || t.y < 0 || t.y > 1) continue;
```

`shape.x`在CPU侧算好：

```
vHalf = uHalf * (W / H) * (imagePixelHeight / imagePixelWidth)
```

`W/H`是参考包围盒的宽高比（`overlayInfo.z`，也可逐层预乘进去），后一项是图像自身的宽高比。两项都乘上，圆的就是圆的。

`t`的屏幕空间导数在贴片边缘那一圈三角形上会因为early-out而不可靠，可能让mipmap选错一级、边缘出现一圈模糊。若离屏出图看到这个现象，改成显式LOD：`ink = inks.sample(inkSampler, t, slice, level(lod))`，`lod`按`log2(max(|dfdx(t)|, |dfdy(t)|) · slicePixels)`在**不early-out**的路径上算。先按自动LOD实现，出了问题再换，不要一上来就写复杂的。

### 3.6 已知会难看的位置

- **气嘴区**：气嘴在三帧关键形态之间缩放到标准态的约四分之一（决策163的真因就在这里）。摆在气嘴上的图案会随之缩放到四分之一再涨回来，这是物理上正确的（印在气嘴上的字被吹开就是这样），但用户可能当成bug。界面上把气嘴区域画成一块浅色的「不建议区」，允许摆但给提示。
- **喉道区**（哑铃形的颈部）：拉伸比按参考几何的`lambda_at_pressure`给，与腔不同步，跨过颈部的图案会在颈部被额外拉长。同样正确，同样提示。
- **放空态**：决策162的实测已经留档，放空那一段球皮皱缩自叠，跟踪点被另一层球皮盖住，带花纹与不带花纹的对照组**都跳**（0.482对0.259）。图案的稳定性实测要沿用同一个对照组口径，不要把这一段的跳变记到图案账上。

## 4. 颜色与随机颜色列表

### 4.1 透明底图像的「颜色」是什么意思：先判图，再定做法

需求原文只说「可视化配置其位置与颜色」，而「给一张图上色」在两种图上是两件不同的事。判据在导入时算一次，存进库条目：

对所有`alpha ≥ 0.5`的像素，算

- `meanSat`：HSB饱和度的均值
- `hueStd`：以`saturation × alpha`为权的色相圆周标准差（度）

分档与默认着色模式：

| 判定 | 含义 | 默认模式 | 做法 |
|---|---|---|---|
| `meanSat < 0.15` | 灰度或黑白的单色图（剪影、线稿、文字） | **蒙版** `stencil` | `rgb = tint.rgb`，`a = ink.a`。图像自身的RGB整份丢掉，只用它的alpha当形状。抗锯齿边缘由alpha携带，不需要动亮度 |
| `meanSat ≥ 0.15` 且 `hueStd < 15°` | 单一色相的彩色图（一个纯色logo） | **蒙版** `stencil` | 同上。这类图就是为了被换色而做的 |
| 其他 | 多色图（彩色插画、照片） | **原色** `original` | 原样合成，`tint`那一栏在界面上置灰并写明「多色图案不支持换色」 |

用户可以手动改模式，三档都开放，另外给第三档：

- **乘色** `multiply`：`rgb = ink.rgb × tint.rgb`。对多色图是「整体染一个色调」，对单色图等于把白色部分变成`tint`、黑色部分仍是黑（与蒙版不同，这是想要「保留图上明暗层次」时用的）。

强度`tint.a`在蒙版档上无意义（恒1），在乘色档上做`mix(ink.rgb, ink.rgb × tint.rgb, strength)`。

**不要做「替换某个通道」**（例如「把R通道当遮罩」）：那要求用户按约定制图，而需求写的是「导入透明底图像，类似印刷气球」，印刷厂给的就是一张带透明底的普通PNG。

墨层合成（片元，`ink`已预乘）：

```
float3 inkRGB;                                    // 预乘后的颜色
float  inkA = ink.a * shape.z;                    // 整层不透明度
switch (mode) {
  case 2: inkRGB = tint.rgb * inkA;                     break;   // 蒙版
  case 1: inkRGB = ink.rgb * mix(1, tint.rgb, tint.a);  break;   // 乘色
  default: inkRGB = ink.rgb;                                     // 原色
}
inkA  *= fade;                                    // overlayInfo.w，随拉伸淡出
inkRGB *= fade;
base = base * (1 - inkA) + inkRGB;                // 预乘的source-over
inkCoverage = inkCoverage + inkA * (1 - inkCoverage);   // 逐层累计，供下一步抬不透明度
```

两条需要留档的观感取舍（初值由代理定，**待需求方确认**）：

1. **墨层随拉伸淡出**：沿用花纹那一条`patFade`的口径（`overlayInfo.w`直接填`in.patFade`）。印在气球上的油墨被吹开时确实会变淡变薄，这是免费的真实感，λ本来就有。若需求方认为丝印的墨不该变淡，把系数改成1即可，不需要改结构。
2. **墨层抬不透明度**：油墨有遮盖力，图案那一块不该透出桌面。做法是`a = a + inkCoverage · (1 - a) · overlayInfo.y`，`overlayInfo.y`初值取**0.75**。花纹那边用的是另一招（`surface.opacity.z`整只球抬一档，见`draw`里`pattern.isPatterned`那段），对图案不适用：图案只占球皮的一小块，整只球抬一档会让没印图案的地方也变闷。

### 4.2 随机颜色列表

每个叠加位（slot）自己带一份候选色：

```swift
/// 一个叠加位的着色来源。
enum OverlayTintSource: Codable, Equatable {
    /// 固定颜色。
    case fixed(OverlayRGBA)
    /// 从列表里抽一个。列表项可以是颜色预设的名称（跟着预设改），也可以是写死的色值。
    case randomList([OverlayTintCandidate])
    /// 跟着气球自己的颜色走（印一个「同色系更深」的图案，实物上很常见）。
    case followBalloon(lighten: Double)
}

enum OverlayTintCandidate: Codable, Equatable {
    case preset(String)        // ColorPreset.name，与BalloonColor.key同一口径
    case literal(OverlayRGBA)
}
```

引用颜色预设用**名称**而不是`UUID`：与`BalloonColor.key`已经用名称的口径一致（`ColorPreset.balloonColor`就是这么做的），而且用户在颜色页签改了色值之后图案跟着变，符合直觉。预设被删掉时退回列表里下一个可用项，全都不可用时退回`followBalloon`。

**抽取时机与稳定性。** 这一条要比决策162的花纹种子更小心：

- 决策162的种子是`patternSeed(for: id)`，按气球编号做确定性散列。**这个口径对「花纹的随机纹路」够用，对「图案抽了哪一张、抽了什么颜色」不够**：`BalloonID`是世界分配的、单调递增、不复用，`world.json`里存的注释写得很清楚「ID每次启动都会变，不能存ID」。恢复顺序一致时ID序列恰好重合，所以决策162在日常使用里看不出问题，但用户手动删掉一只球再重启，后面所有球的ID就整体移位，花纹会集体换一遍。这是决策162留下的一个**未记录的隐患**，建议在本批次里一并处理：把花纹种子也改成「出生时解析、随世界快照持久化」。
- 本方案的口径：**离散选择在出生那一刻解析一次，随世界快照持久化**（§5.4）。解析用应用层的随机源，**不碰`BalloonCore`的`RandomSource`**，否则参考对照A到E的随机序列会移位、逐位比较全部失效。
- 存档里没有这一项时（老存档、或用户直接改配置）退回`patternSeed(for: id)`那套确定性散列，保证不会因为缺字段而每帧变一个样。

## 5. 配置的数据结构

### 5.1 图像库与逐类型的叠加位

```swift
/// 导入的图案图像（全局库）。
struct PatternImage: Codable, Equatable, Identifiable {
    var id = UUID()
    /// 用户可改的名称，长度≤100。默认取文件名（去扩展名）。
    var name: String
    /// 落盘文件名，`patterns/<uuid>.png`。
    var fileName: String
    var pixelWidth: Int
    var pixelHeight: Int
    var sha256: String
    var hasAlpha: Bool
    /// 导入时算一次的单色判定（§4.1）。
    var meanSaturation: Double
    var hueStdDegrees: Double
    /// 判定出来的建议着色模式，用户可覆盖；这里存的是**建议值**，实际用的在叠加位上。
    var suggestedTintMode: OverlayTintMode
}

enum OverlayTintMode: String, Codable, CaseIterable { case original, multiply, stencil }

/// 一个叠加位：一类气球上的一处图案。
struct OverlaySlot: Codable, Equatable, Identifiable {
    var id = UUID()
    /// 需求R4：「为每类气球配置每个叠加图像的名称」。默认取图像名，可改。
    var name: String
    var imageID: UUID
    /// 弧面坐标系里的锚点（§3.4）。
    var anchorU: Double
    var anchorV: Double
    /// u方向半宽（uv单位）。v方向由图像与包围盒的宽高比算出，不存。
    var halfWidth: Double
    /// 旋转，度。
    var rotationDegrees: Double
    /// 整层不透明度，0到1。
    var opacity: Double
    var tintMode: OverlayTintMode
    var tint: OverlayTintSource
    /// 这一位是否启用（需求R1的「勾选项」落在这里与类型级开关两处）。
    var enabled: Bool
}

/// 一类气球的图案配置。
struct ShapeOverlayConfig: Codable, Equatable {
    /// 需求R1的勾选项：这一类气球要不要叠图案。
    var enabled: Bool
    var slots: [OverlaySlot]
    /// 需求R6：生成时怎么挑。
    var selection: OverlaySelection
}

/// 生成时的选择策略（需求R6「生成时可选随机或指定」）。
enum OverlaySelection: Codable, Equatable {
    /// 全部启用的叠加位都叠上（印刷气球通常就是固定几处）。
    case all
    /// 随机挑一个。
    case randomOne
    /// 随机挑若干个，数量在[lower, upper]里均匀取。
    case randomSubset(lower: Int, upper: Int)
    /// 指定某几位（按叠加位的id）。右键菜单与菜单栏的「指定」走这一档。
    case fixed([UUID])
}
```

挂到`AppSettings`上：

```swift
// MARK: 图案（需求1下半部分）
/// 导入的图像库。
var patternImages: [PatternImage] = []
/// 逐气球类型的图案配置，键为`BalloonShape.rawValue`。
var shapeOverlays: [String: ShapeOverlayConfig] = [:]
/// 弧面映射强度（决策167）：同时作用于花纹与图案。原来是`BalloonRenderer`的静态量，
/// 借这一批收进设置，与「花纹」「图案」放在同一页签。
var patternCurvature: Double = 1.0
/// 墨层对不透明度的提升系数（§4.1，初值0.75，待需求方确认）。
var overlayInkCoverage: Double = 0.75
/// 一只气球上最多叠几层，1到8，默认4。
var maxOverlayLayers: Int = 4
```

### 5.2 三个持久化的坑，逐条对上

1. **每个新结构体都要手写容缺的`init(from:)`**（决策153、157）。合成的`Codable`要求每个键都在，属性默认值救不了解码。`PatternImage`、`OverlaySlot`、`ShapeOverlayConfig`三个都要逐字段`decodeIfPresent`。不写的话，下一次给`OverlaySlot`加字段（例如加一个「镜像」开关）就会让老配置里的`shapeOverlays`整份解不出来，再被`AppSettings.init(from:)`的`try?`吞掉，用户配了半天的图案全没了。这是`ColorPreset`与`WindowObstacleFilter`已经踩过两次的同一个坑。
2. **`AppSettings.init(from:)`里要逐个补`get(...)`行**。那个解码器是手写的、逐字段的，漏一行的表现是「这一项每次启动都回到默认值」，而且不报错。四个新字段都要加。
3. **不需要升`schemaVersion`**。新字段的默认值（空库、空配置）就是「没有图案」，与现状一致，不需要改写任何已有配置。反过来说：**如果后来要给某个类型预置出厂图案，那一次必须升版本并写迁移**，否则已有配置的用户永远看不到（决策108、144、153都栽在这一处）。
4. `enum OverlaySelection`带关联值，合成的`Codable`能编码但格式很脏（嵌套的单键对象）。建议手写`Codable`，编成`{"mode":"randomSubset","lower":1,"upper":2}`这种扁平形式，方便`balloonctl settings`查询输出与人工改配置。

### 5.3 选择怎么传给世界与渲染：为什么不能塞进`BalloonColor`

**不能。** 四条理由，从硬到软：

1. `BalloonColor`是开发指引10.1冻结的契约类型，住在`BalloonCore`里，并且是`Hashable`。往它里面加变长数组会让「同一颜色」的判等语义变成「同一颜色且同一套图案」，而`WorldPersistence.restoreCommands`正靠`colors.first { $0.key == b.color.key }`按键回指配置。
2. `BalloonColor`被**逐帧拷进每一只气球的快照**。200只气球密排是已经实测过的场景（`data/perf/`），每帧给每只球拷一份含`UUID`数组的结构，是白给的分配与拷贝；`WorldSnapshot`还要求「同一命令序列产生逐位相同的快照」，数组里的`UUID`会让这个断言变得脆弱。
3. **维度对不上**：颜色是一个正交轴，图案配置是**按气球类型**给的（需求R4原文就是「为每类气球配置」）。塞进颜色就变成「七种颜色×七种形状」四十九份配置，用户每加一个颜色都要重配一遍图案。
4. `BalloonColor`的语义是「渲染用的颜色」，`material`与`pattern`两个字符串已经是它能容纳的极限（两者都是枚举的rawValue、定长、无引用）。图案是资产引用加放置参数，本质是另一类东西。

**改用一个并列的窄通道**，登记为接口变更请求**IF-7**（按开发指引10.5的流程，不自行改核心）：

```swift
/// 气球身上的图案叠加（需求1下半）。世界只透传给渲染，不参与任何物理与判等以外的逻辑。
/// 定长、无引用、`Codable`、`Hashable`：与`BalloonColor`同一口径，快照仍然能逐位比较。
public struct BalloonDecor: Equatable, Hashable, Codable, Sendable {
    /// 生效的叠加位在该类型`slots`数组里的下标，最多8个。
    public var slots: [UInt8]
    /// 每一位抽到的颜色在它自己候选列表里的下标（固定色与跟随球色时填0）。
    public var tints: [UInt8]
    /// 花纹与图案共用的逐球随机种子（决策162那个散列的解析结果，见§4.2）。
    public var seed: UInt32

    public static let none = BalloonDecor(slots: [], tints: [], seed: 0)
}
```

改动面：

- `WorldCommand.addBalloon(shape:color:decor:count:)`与`restoreBalloon(...decor:...)`各加一个参数（有默认值`.none`，既有构造点不受影响）。
- `BalloonSnapshot`加`decor: BalloonDecor`，与`color`并列透传。
- `WorldPersistence.SavedBalloon`加`decor`（容缺解码），于是「重启后同一只球的图案与颜色一字不变」变成结构性成立。
- `PhysicsWorld`只做透传，不读内容。物理不受影响，参考对照逐位不变。

用下标而不是`UUID`：定长、小、`Hashable`便宜；下标越界或配置改过时渲染侧退回「没有图案」，不崩。代价是用户在设置里**重排**叠加位会让已有气球的图案对错位——所以界面上不提供拖拽重排，只提供上移下移，并且上移下移时同步修正世界里已有气球的`decor`（应用层遍历一次快照发`setDecor`命令即可，或者干脆在重排后重新解析一遍）。这一条必须在实现时写进注释，否则是一个很难查的偶发错位。

备选方案是传一个不透明字符串token（例如`"0:3,2:1"`）。放弃它的理由：每帧要解析或维护一份解析缓存，而定长结构体没有这个成本；而且字符串在`Hashable`快照里是堆分配。

### 5.4 生成时的解析（应用层）

`AppDelegate`发`addBalloon`之前解析：

```
resolveDecor(shape:, colorPreset:, rng:) -> BalloonDecor
  1. 取 settings.shapeOverlays[shape.rawValue]，不存在或 enabled == false → .none
  2. 按 selection 挑出 slots 下标（randomOne / randomSubset 用应用层 rng，不碰核心的 RandomSource）
  3. 逐位按 tint 来源挑颜色下标：
     - fixed / followBalloon → 0
     - randomList → rng 在候选数里均匀取
  4. seed = 应用层 rng 取一个 UInt32
  5. 上限裁到 settings.maxOverlayLayers
```

`restoreBalloon`时不解析，原样用存档里的`decor`。这就是「重启与存档恢复后不变」的全部机制，不依赖`BalloonID`。

渲染侧（`BalloonRenderer.draw`，逐球）：

```
decor → (settings.shapeOverlays[shape], settings.patternImages, imageID→slice映射)
      → overlayInfo / overlayPlacement / overlayShape / overlayTint
```

这一步每帧对每只球做几次数组索引与三角函数，代价可忽略；但`shapeOverlays`是设置里的结构，渲染器不该每帧去翻字典查字符串。做法与既有的`uvCentres`一致：设置变更通知里把它**预解析**成一份`[String: [PreparedOverlay]]`（锚点、半宽半高、旋转的sin/cos、片索引、着色都算好），渲染路径上只按下标取。

## 6. 设置界面

### 6.1 放在哪个页签

**新增第三个页签「图案配置」**，排在「颜色配置」之后、「气球配置」之前。理由：

- 「气球配置」那个`Form`已经有八个`Section`（数量与启动、气量、漏气与自动充气、退避与柔软程度、按压与拉扯、鼠标修饰键、气球类型配置，外加两个按钮段），再塞一个带画布的编辑器进去，滚动距离会长到不能用。
- 可视化编辑器需要一整块面积（画布至少360×360点），只有独立页签给得出来。
- 需求原文把「图案」与「材质」并列成气球外观的两个维度，独立页签在信息架构上与需求一致。

与另外两个页签的关系写在页签顶部的说明文字里（三语都要）：

> 图案与「颜色配置」里的材质、花纹互不冲突，可自由组合：材质决定球皮的光泽，花纹决定球皮里的体色分布，图案是印在球皮外面的图像。位置按每类气球配置，与颜色无关。

「气球配置」的「气球类型配置」那一段里，每个形状那一行后面加一个「图案…」按钮，点了直接切到图案页签并选中该形状。两处入口，一份数据。

### 6.2 页签的布局

左右两栏：

- 左栏上半「图像库」：一个列表，逐行是缩略图、名称（可改）、像素尺寸、单色判定结果（「单色，可换色」或「多色」）、被几个类型引用。底部「导入图像…」「移除」。移除时若仍被引用，弹确认并列出类型名。
- 左栏下半「气球类型」：七个形状一列，每个带「启用图案」勾选、`selection`选择器（全部叠加／随机一个／随机若干／指定）与叠加位列表（名称、图像、上移下移、删除）。
- 右栏「可视化配置」：画布加属性面板。画布上画选中形状的标准态渲染结果与各叠加位的手柄；属性面板是当前选中叠加位的名称、图像、位置（两个数字输入，与拖拽双向绑定）、大小、旋转、不透明度、着色模式、颜色或随机颜色列表。

数字输入一律走既有的`ValidatedDoubleField`（决策157起默认`%.2f`两位小数）与`SliderWithField`。每一段加`SectionResetButton`，逐段列出要还原哪些字段（决策157：**故意不做成反射或整份替换**，那样加了新字段忘记登记会把别的段一起改掉）。

### 6.3 可视化拖拽：用`NSView`，不用SwiftUI

决策167已经留下一条教训：那一行的「增加1只此颜色的气球」要区分左右键，SwiftUI的`Button`只认左键，于是用`NSViewRepresentable`包了个自绘的`NSView`。本方案的画布有四个同类需求，所以同样走`NSViewRepresentable`加自绘`NSView`（`OverlayCanvasView`）：

1. **右键**：在手柄上右键要出「置顶／置底／删除／复制到其他类型」菜单。`Button`与`DragGesture`都收不到`rightMouseDown`。
2. **修饰键与滚轮**：拖拽移动、`scrollWheel`缩放、option加拖拽旋转、shift约束到水平或垂直。SwiftUI要靠`NSEvent.modifierFlags`旁路读，时序不可靠。
3. **重叠手柄的命中测试**：多个叠加位重叠时要按「最上面的先命中」，并在拖动中保持抓住同一个。自己写`hitTest`几行就完了；用SwiftUI要给每个手柄一个`DragGesture`并处理竞争。
4. **背景是Metal渲染出来的图**：画布底图要走真管线（见下），`NSView`里直接`NSImage.draw(in:)`最省事。

**背景必须走真管线。** 复用已有的离屏重载`BalloonRenderer.render(texture:balloons:windows:origin:sizeMeters:)`，把标准态的气球画进一张`MTLTexture`，转`CGImage`（`RenderPreview`里已有这段代码）再给画布。这样编辑器就是所见即所得：材质、花纹、图案、弧面映射全部是运行时同一套着色器算出来的，不存在「编辑器里好看、跑起来不一样」。不要自己用`NSBezierPath`画一个近似的气球，那等于维护第二套渲染。

手柄画在图上：中心十字、一个外框（按`halfWidth`与算出来的`halfHeight`，**要按弧面映射反解回屏幕位置**）、一个旋转把手。反解的做法与§3.4互逆：手柄中心画在平摊位置`p`处，而`p`满足`c + (p - c)·k(p) = anchorArc`。`k`随`p`变，所以要解一次不动点；两三次迭代就够（`p₀ = anchorArc`，`pₙ₊₁ = c + (anchorArc - c)/k(pₙ)`，`k`由`boundaryDistance(atUV: pₙ)`算），收敛很快。也可以在编辑时**同时**存平摊锚点与弧面锚点，界面用前者、渲染用后者，代价是一个冗余字段；推荐这一种，简单且没有迭代，两者在存盘时一起更新，`patternCurvature`改变时按平摊锚点重算弧面锚点。

**离屏验证的限制要写明**：`--settings-preview`要挂真正的`NSWindow`才能让SwiftUI绘制，锁屏时拿不到窗口服务器（决策157的未验证项）。所以这一批的**视觉排版没法在无屏环境确认**，但可以确认两件事：`--overlay-preview`出的气球图（纯Metal，不需要窗口），以及「画布像素→uv→弧面锚点→再反解回画布像素」的往返单元测试。界面排版要等需求方在场时看一眼。

### 6.4 本地化

新增字串要进`Localization`的`english`与`japanese`两张表。**键重复会在首次使用时直接`fatalError`**（决策157，第一版用了「充气」「放气」「连接」「气嘴」四个已被右键菜单占用的键，整个测试进程当场signal 5）。所以每加一个键之前先查，已经存在的直接用，不要再加一份：

```bash
grep -c '"图案配置":' Sources/BalloonSpace/Localization.swift     # 必须是0才能新增
```

已核查：「图案」「名称」「位置」「导入」「图像」「大小」「旋转」「不透明度」「单色」目前都是0（可新增）；**「颜色」「预览」「随机颜色」已经在表里**（各自在两张表里各一次），要用就直接`L("随机颜色")`，绝对不要再加。

另外：决策167留了一条关于文本替换的教训，**任何按文本切片的批量改动都要先断言出现次数等于1再替换**。这一批要动`Uniforms`（Swift与MSL两处同名字段）、`makeNeutral`、`draw`，重名片段很多。

## 7. 着色器与渲染器的改动清单

### 7.1 `BalloonRenderer`（Swift侧）

1. `Uniforms`加§2.3那四个`float4`（定长元组）。
2. `makeNeutral()`加`overlayInfo = .zero`。
3. `init?`里建1×1全透明占位纹理；`shaderSource`的片元函数签名加纹理参数。
4. `register(asset:)`里除既有的`uvCentres`外，再算并存一份`bboxAspect`（`keyframes.standard`的包围盒`W/H`）。
5. 新增`PatternImageLibrary`持有的纹理数组与`imageID → slice`映射，由设置变更通知触发重建。
6. 新增`prepareOverlays(from: AppSettings)`：把逐类型配置预解析成渲染路径上按下标取的形式。
7. `draw`里逐球按`b.decor`填四个新`float4`；`encoder.setFragmentTexture`在encoder建好之后绑一次。
8. `patternCurvature`由静态量改为从设置注入（与`lightingGain`、`specularGain`同一口径）。

### 7.2 片元着色器

```
// 1) 弧面采样坐标：从 if(patternKind>0) 里**提出来**，花纹与图案共用
float cn2   = clamp(in.boundary, 0.0, 1.0);
float nzp   = smoothstep(0.0, 1.0, sqrt(clamp(pow(cn2, 0.45), 0.0, 1.0)));
float sinT  = sqrt(max(1.0 - nzp * nzp, 0.0));
float kArc  = sinT < 1e-3 ? 1.0 : acos(nzp) / sinT;        // θ→0 时 0/0，极限为1
float2 puv  = u.patternC.xy + (in.uvPattern - u.patternC.xy)
            * mix(1.0, kArc, clamp(u.patternC.z, 0.0, 1.0));

// 2) 花纹（决策162、167）：原样，只是改用外面算好的 puv
float3 base = in.tintRGB;
if (int(u.patternB.w + 0.5) > 0) { ... base = mix(base, veined, in.patFade); }

// 3) 掺白与邻球散射光：原样
base = min(mix(base, float3(1.0), clamp(u.surfaceB.z, 0.0, 1.0)) + in.lightAdd, float3(1.0));

// 4) 图案（新增）：最多4层，逐层在 puv 里反解贴片局部坐标并合成
float inkCoverage = 0.0;
int layers = int(u.overlayInfo.x + 0.5);
for (int i = 0; i < layers && i < 4; ++i) { ...§3.5 与 §4.1 的两段... }

// 5) 高光、轮廓光、色偏：原样，作用在已经印上图案的 base 上
...
float a = in.color.a;
a = a + inkCoverage * (1.0 - a) * clamp(u.overlayInfo.y, 0.0, 1.0);   // 墨的遮盖力
float3 rgb = base * a + gainRGB * (0.35 + 0.65 * a);
return float4(min(rgb, float3(1.0)), min(a + gain * 0.35, 1.0));
```

第4步的循环要用`for (int i = 0; i < layers && i < 4; ++i)`这种带常量上界的写法（与既有光照循环同一口径），编译器才能展开，也不会因为`layers`被写坏而越界读uniform。

### 7.3 顶点着色器

不用改。`in.uvPattern`与`in.boundary`已经在传，图案需要的量一个不多。

## 8. 验证（全部离屏，不启动`.app`、不开窗口）

| 项目 | 手段 | 判据 |
|---|---|---|
| `Uniforms`对齐 | 新增`OverlayUniformTests` | `MemoryLayout<Uniforms>.size`等于期望常量；每个新字段的`offset`等于期望值 |
| 既有观感逐位不变 | 扩`MaterialTests` | 库为空、`decor == .none`时，`overlayInfo`全0；水晶与既有花纹参数逐位不变（沿用`testCrystalIsUnchanged`的写法） |
| 非气球路径归中性 | 扩`MaterialTests` | `makeNeutral()`后`overlayInfo == .zero` |
| 单色判定 | 新增`PatternImageTests` | 合成图像：纯灰剪影判为单色；单一色相logo判为单色；三色渐变判为多色。边界值各给一例 |
| 导入与落盘 | 新增`PatternImageTests` | 同`sha256`重复导入复用条目；文件被删后加载退回「缺图像」而不是崩 |
| 配置容缺解码 | 扩`SettingsTests` | 去掉`OverlaySlot`任一键仍能解出（其余字段不丢）；去掉整个`shapeOverlays`键时其余设置不受影响（这一条钉死决策153那个坑） |
| 坐标链条往返 | 新增`OverlayPlacementTests` | 画布像素→世界→`uv`→弧面锚点→反解回画布像素，误差≤0.5 px；每个资产的每个顶点`uv(atStandardPoint:)`能查回自己，误差≤1e-6 |
| 随形变稳定 | 新增`OverlayStabilityTests` + `--overlay-stability`（照`--pattern-stability`，**带关掉图案的对照组**） | 充气、放空、按压、拉扯、抓住甩动五段，跟踪顶点处的逐帧颜色跳变相对图案自身对比度可忽略；放空那一段按决策162的口径只与对照组比，不单看绝对值 |
| 弧面映射生效 | `--overlay-preview` | 同一张方格图，`patternCurvature`取0与1各出一张：1那张在左右轮廓处明显收窄；圆形图案在各处都是圆的（高宽比修正生效） |
| 性能 | 既有`--render-bench 20,60,200` | GPU每帧增量在20只时≤0.3 ms；CPU每帧装配增量≤0.2 ms（4层、七形状混排）。超了就先降`maxOverlayLayers`默认值 |
| 持久化 | 扩`PersistenceAndIPCTests` | 存档往返后每只球的`decor`逐字段相同；`slots`下标越界时退回无图案 |
| `balloonctl` | 扩`PersistenceAndIPCTests` | `settings`查询能读到新字段（开发指引10.4：新增设置项必须同时出现在架构第5节映射表、`AppSettings`、持久化JSON、设置界面、`balloonctl`查询） |

`--overlay-preview`与`--overlay-stability`两个命令加进`AppDelegate`那份`--`参数白名单，并写进开发指引第11节命令速查。

## 9. 分批交付

每批自己能验收，顺序有依赖但不倒置。

**批次1：图像库与GPU纹理（无渲染变化）**
产出：`PatternImage`、`PatternImageLibrary`（导入、预乘、mipmap、单色判定、落盘、纹理数组与片映射）、`AppSettings.patternImages`与容缺解码、`--overlay-atlas`（打印库内容、片索引、显存占用）。
验收：`PatternImageTests`全绿；`--overlay-atlas`对一组测试图输出正确；既有69项测试逐项不变。

**批次2：渲染管线（位置先硬编码）**
产出：`Uniforms`四个新字段、片元多层循环、`puv`提升为共享、占位纹理、`makeNeutral`、`--overlay-preview`（图案位置写在命令行参数里）。
验收：`OverlayUniformTests`与`MaterialTests`全绿；`--overlay-preview`出图看到图案随弧面收窄；关掉图案的路径逐位不变。

**批次3：位置与形变**
产出：`BalloonMeshAsset.uv(atStandardPoint:)`、`bboxAspect`、平摊到弧面锚点的换算、高宽比修正、`--overlay-stability`（带对照组）。
验收：`OverlayPlacementTests`与`OverlayStabilityTests`全绿；稳定性实测数据落`data/tests/`，结论写进状态文件。

**批次4：配置数据结构与生成时选择**
产出：`OverlaySlot`、`ShapeOverlayConfig`、`OverlaySelection`、`OverlayTintSource`、`BalloonDecor`（IF-7登记）、命令与快照透传、`WorldPersistence`加字段、出生解析、花纹种子改为随存档持久化。
验收：`SettingsTests`、`PersistenceAndIPCTests`全绿；离屏跑一次「出生20只、存档、重启恢复」，逐球图案与颜色一字不变；参考对照A到E逐位不变（证明没有碰核心的随机源）。

**批次5：设置界面**
产出：「图案配置」页签、图像库列表、逐类型叠加位列表、`OverlayCanvasView`可视化拖拽、本地化三语、逐段恢复默认值、「气球配置」里的跳转入口。
验收：`--settings-preview`出图（需要`NSWindow`，无屏环境只能验编译与行为）；画布坐标往返单元测试；需求方在场时看排版。

**批次6：菜单与收尾**
产出：右键菜单与菜单栏的图案选择（见§11的Q49）、已有气球的「更换图案」、文档（开发指引4.1新增决策条目、技术架构第5节映射表、`PROJECT_MAP.md`、`PROJECT_STATUS.md`）。
验收：`ContextMenuTests`扩项；菜单深度不超过现有层级。

## 10. 风险、已知坑与只能做一半时先做哪一半

### 10.1 风险

| 风险 | 表现 | 预案 |
|---|---|---|
| `Uniforms`Swift与MSL错位 | 花纹色乱掉、或高光参数变成锚点。画面上无法反推 | 批次2的第一个测试就是`offset`逐项断言；Swift侧用元组不用数组 |
| 未绑定纹理 | 不同机器上表现不同（多数返回0，个别驱动异常） | `init`里建占位纹理，encoder上无条件绑一次 |
| sRGB搞反 | 图案比旁边的颜色偏亮或偏暗，说不清哪里不对 | 纹理格式写死`.rgba8Unorm`，导入时按sRGB画进画布，采样不转换；测试里对一张已知灰度值的图断言采样结果 |
| 预乘漏掉 | 图案透明边缘一圈黑边 | 导入时CPU预乘，着色器按预乘合成；测试里对半透明边缘像素断言 |
| 叠加位重排让已有气球错位 | 用户重排后场上的球图案换了 | 只给上移下移，重排后重新解析场上气球的`decor` |
| EDR待办会改像素格式 | 决策167待办的EDR要把目标改成`rgba16Float`加extended linear，图案的色彩空间口径要跟着变一次 | 把「纹理采样值直接当线性用」这一条写成一处常量与一段注释，EDR那一批只改这一处 |
| 性能 | 4层采样加mipmap，在200只密排时GPU时间上涨 | `maxOverlayLayers`是设置项；架构7.2的L1到L3降级里加一档「图案降到1层」 |
| 气嘴与喉道区的形变 | 摆在那里的图案被强烈缩放，用户当成bug | 界面上把这两处画成「不建议区」并提示；文档里写明这是正确行为 |
| 决策162的种子依赖`BalloonID` | 删掉一只球再重启，全场花纹集体换一遍 | 批次4把种子改成随存档持久化，缺字段时退回原散列 |

### 10.2 只能做一半时：先做「一张图、能印上、随形变、位置能配」

**先做（不可砍）：**

1. 图像库导入与纹理数组（§2）。这是整条链路的入口，没有它后面什么都验不了。
2. 单层图案的渲染与弧面映射（§7）。这一层把「与材质、花纹自由组合」和「与真实弧面一致」两条硬要求一次做完，也是技术上最容易出错、最值得先钉住的部分。
3. 材料坐标系的锚点与随形变的稳定性（§3）。这是需求R3，也是需求方2026-09-17明确要求验证的那一项（「是否存在跳变和不合逻辑的拉伸／错位」），必须带对照组出数据。
4. 逐类型的「一个叠加位、固定图像、固定颜色」配置与持久化（§5的最小子集）。

**可以先砍（按建议的砍掉顺序）：**

1. **可视化拖拽**。先给两个数字输入框配位置，加一张离屏出的预览图（不可拖，只看）。需求原文要「可视化配置」，但「先能配、后好配」不会让任何一条已交付的能力返工：编辑器写完之后只是往同一个字段上写值。
2. **旋转与缩放的手柄**。同上，先给数字输入。
3. **随机颜色列表**。先只做「固定颜色」与「跟随气球颜色」两档，随机列表的UI与抽取留到后面。抽取机制（§4.2）的结构先按最终形态写好，只是界面上暂时不给列表编辑。
4. **一只球多层**。先做1层，`maxOverlayLayers`默认1。着色器的循环按4层写好，只是默认值给1，这样加回来不改结构。
5. **`randomSubset`与`fixed`两档选择策略**。先只做「全部叠加」与「随机一个」。
6. **多色图的乘色档**。先只做原色与蒙版两档。

反过来，**不建议先砍**的两项，砍了会返工：弧面映射（后补要动已经存好的锚点的语义）、`BalloonDecor`透传通道（后补要改契约、改存档格式，并把已有气球的图案全丢一次）。

## 11. 待需求方确认（编号续Q48，从Q49起）

**Q49 新增气球菜单里要不要选图案。** 决策167刚把右键与菜单栏统一成「形状→颜色→花纹」，右键那边的实际深度已经是「新增气球→形状→颜色→花纹」四层。再加一层图案就是五层，按住鼠标横穿五级子菜单在实机上基本不可用。建议默认做法：图案**不进这条链**，改为两处，(一)「新增气球」子菜单顶部与「数量」那一行并列加一行「图案」，用`NSMenuItem.view`放一个`NSPopUpButton`（与「数量」同一招），选择是粘性的、作用于此后的新增；(二)已有气球的右键菜单加一项「图案」子菜单（按类型配置／无／逐叠加位）。按此默认继续实现，需求方若坚持要第五级再改。

**Q50 墨层的两个系数。** 「随拉伸淡出」是否与花纹同口径（默认是）、「墨的遮盖力」`overlayInkCoverage`初值0.75。两个都是观感取舍，代理定的初值，需要在实机上看一眼。

**Q51 多色图案能不能换色。** 本方案对多色图默认禁用换色（§4.1），只给「原色」与「乘色」。若需求方期望「任何图都能换色」，需要明确期望的观感（乘色会把浅色部分染上色、深色部分基本不动）。

**Q52 图像尺寸与容量上限。** 512像素的片、库64张、每球4层，三个数字都是代理按显存与像素密度反推的初值。

**Q53 气嘴与喉道区的图案。** 本方案允许摆但给提示。另一种口径是直接禁止（那两个区域的顶点排除在可放置范围外），实现更简单、也不会有人抱怨。

---

**改动摘要：本次没有任何代码改动（任务要求只出方案）。** 工作树`~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2`与检出时一致，未运行`swift build`（无代码可构建），未启动`.app`、未开窗口。

阅读过并作为依据的关键文件（绝对路径）：

- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/docs/development-guide.md`（§2.2排版、§3.2硬性规则、§4.1决策153、157、162、163、166、167、§10.1到10.6契约与IF-1到IF-6）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonSpace/BalloonRenderer.swift`（`Uniforms`第13到49行、`makeNeutral`第50行起、内联MSL第103到366行、`register(asset:)`与`uvCentres`第395到409行、`materialSurface`第617行起、`patternSurface`第697行起、`draw`第784行起）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonCore/WorldCommand.swift`（`BalloonColor`第23行起、`WorldCommand`第86行起）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonCore/MeshAsset.swift`（`InteriorMesh`第178到206行：`boundaryDistance`与`uv`逐顶点固定；`BalloonMeshAsset`第208行起）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonMeshKit/Triangulator.swift`第253行：`uv`是包围盒归一化且**y是翻转的**（`1.0 - (y - minY) / hgt`），这一条直接决定了§3.3的换算
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonCore/BalloonMeshBuffers.swift`（`Vertex`第8到31行、`build`第77与94行：`uv`与`boundaryDistance`都取自资产，不随帧变）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonSpace/AppSettings.swift`（`ColorPreset`第84行起含容缺解码、`AppSettings`第242行起与手写`init(from:)`）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonSpace/SettingsStore.swift`（`migrate`第53到96行）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonSpace/WorldPersistence.swift`（`SavedBalloon`与「ID每次启动都会变，不能存ID」，是§4.2那条隐患的证据）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonSpace/SettingsTabs.swift`（`ColorSettingsTab`第7行起、`BalloonSettingsTab`的「气球类型配置」第327行起、`AddOneBalloonButton`第585行起：决策167那条「右键要用NSView」的实例）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonSpace/ContextMenuController.swift`（`addBalloonMenu`第202行起、`colorAndPatternMenu`第261行起、`patternChoices`第292行：菜单深度现状，Q49的依据）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonSpace/RenderPreview.swift`（`--pattern-stability`第326行起：`--overlay-stability`照它写；第254行起的`MTLTexture`转PNG是编辑器底图要复用的那段）
- `~/Documents/Dev/BalloonBoard/.claude/worktrees/wf_1b6ef958-2fc-2/Sources/BalloonSpace/Localization.swift`（两张字典字面量，键重复会在首次使用时`fatalError`）

一处值得单独提请注意的既有隐患（本方案§4.2建议在批次4一并修掉）：`BalloonRenderer.patternSeed(for:)`按`BalloonID`散列，而`WorldPersistence`自己的注释写明「ID每次启动都会变，不能存ID」。决策162声称「重启与存档恢复后花纹不变」只在「恢复顺序与ID序列恰好重合」时成立；用户删掉一只球再重启会让后续ID整体移位，全场花纹集体改变。